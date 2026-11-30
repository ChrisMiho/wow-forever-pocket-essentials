local ADDON_NAME, PE = ...

-- Pocket Essentials: an entry in the game's options (row b23Options, 0.23.0, Off by default).
-- Spec: docs/superpowers/specs/2026-11-30-0.23.0-batch.md, item 1.
--
-- With the row On (read once at login: the row needs a reload both ways), the game's options
-- get an AddOns tab with the page "Pocket Essentials": two lines and the button "Open Pocket
-- Essentials". The button closes and opens nothing itself. It keeps a wish, and once the game's
-- options and the game's Esc menu are both closed the settings window opens on the next frame.
-- In a fight nothing opens and one chat line says so. The wish is forgotten after two minutes,
-- or as soon as a Pocket Essentials window is opened another way (Forget, called from
-- PE:OpenSettings and PE:CloseSettings in Settings.lua; every other window calls
-- PE:CloseSettings just before it shows).
--
-- Game source (wow-ui-source, branch forever, Interface/AddOns; every file named loads for
-- camelot: Blizzard_Settings_Shared.toc:7 "AllowLoad: Both", Blizzard_GameMenu.toc:7 and :9):
--   Settings.RegisterVerticalLayoutCategory(name) -> category, layout: Blizzard_Settings_Shared/
--     Blizzard_Settings.lua:154-156 > Blizzard_SettingsInbound.lua:84-87, handler :176-180.
--   Settings.RegisterAddOnCategory(category): Blizzard_Settings.lua:134-138 >
--     Blizzard_SettingsInbound.lua:80-82, handler :173-175.
--   Settings.RegisterInitializer(category, initializer): Blizzard_Settings.lua:170-172 >
--     Blizzard_SettingsInbound.lua:152-154, handler :221-223.
--   These three hand their arguments to the game's own gateway (a forbidden frame's attribute,
--   Blizzard_SettingsInbound.lua:16, 279-280). The handlers of RegisterAddOnCategory and
--   RegisterInitializer (and of the two initializer makers below, :224-228) unpack theirs with
--   securecallfunction and refuse a function at the top level only (SecureUnpackArgs, :18-31);
--   the button's click function sits inside the initializer's data table, so it passes. The
--   handler of RegisterVerticalLayoutCategory takes the name as the attribute's value directly
--   (:176-180).
--   CreateSettingsListSectionHeaderInitializer(name, tooltip, newTagID): Blizzard_SettingControls.lua:131-134.
--     The game has no plain small-text line: a header is one large line.
--   CreateSettingsButtonInitializer(name, buttonText, buttonClick, tooltip, addSearchTags, ...):
--     Blizzard_SettingControls.lua:1040-1052; addSearchTags must not be nil (:1045); the
--     click function becomes the button's OnClick (:979).
--   SettingsPanel: Blizzard_SettingsPanel.xml:4, IsShown read as at Blizzard_SettingsPanel.lua:41.
--     Closing it runs HideUIPanel and then ToggleGameMenu (Blizzard_SettingsPanel.lua:295-302),
--     so its OnHide comes before the Esc menu shows: the check waits for the next frame.
--   GameMenuFrame: Blizzard_GameMenu/Shared/GameMenuFrame.xml:7. Showing it runs CloseAllWindows
--     (Blizzard_GameMenuEsc/Blizzard_GameMenuEsc.lua:109-112), which would close our window too:
--     that is why the wish waits for the Esc menu as well.
--   HookScript and IsShown are engine methods; no field is set on either frame and neither
--   frame is shown or hidden by this file. The game's EventRegistry event is not used.
--   Another game window: every Esc menu button hides the Esc menu and then runs its own action
--   (Blizzard_GameMenu/Shared/GameMenuFrame.lua:166-171): Edit Mode (:235), AddOns (:227),
--   Support (:250), Macros (:252-259), Log Out and Exit (:265-266). Closing the options can also go
--   back into Edit Mode (EditModeManagerFrame:ShowIfActive, Blizzard_SettingsPanel.lua:299).
--   So at the check, read only: EditModeManagerFrame:IsShown() (engine), GetUIPanel(key) for
--   the panel manager's five places (Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua:
--   946-948 > :596-602, keys :32-38; Edit Mode, AddOns and Support are "center", Macros is "left":
--   Mainline/UIPanelWindows.lua:5-6, Blizzard_AddOnList/AddonList.lua:32, Blizzard_MacroUI.lua:2)
--   and StaticPopup_Visible("CAMP" / "QUIT") for the log-out and exit countdowns
--   (Blizzard_StaticPopup/StaticPopup.lua:170-181). The shop is not read (its own window, not
--   held by the panel manager).
--
-- With the row Off this file makes no game call: nothing is registered and nothing is hooked.

local GameOptions = { state = "off", wish = nil }
PE.GameOptions = GameOptions

local PAGE = "Pocket Essentials"
local LINES = { "Press Open, then close the menus.", "/pe and the PE button open the same window." }
local BUTTON = "Open Pocket Essentials"
local FIGHT_LINE = "not during a fight. Press the button again afterwards."
local WISH_SECONDS = 120

local hooked = false      -- the two OnHide hooks are on (made once, the first time a wish is kept)
local checkPending = false -- a next-frame check is waiting
local optionsClosed = false -- the options closed since the last check (for its log line)

local function Debug(text)
    if PE.debugOn then PE:Debug("options entry", text) end
end

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

-- Whether a game menu is shown; only read (an engine method on the game's frame).
local function Shown(frame)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and shown and true or false
end

local function MenusShown()
    return Shown(SettingsPanel) or Shown(GameMenuFrame)
end

local PANEL_PLACES = { "left", "center", "right", "doublewide", "fullscreen" }
local COUNTDOWNS = { "CAMP", "QUIT" }

-- Whether a game window opened from the Esc menu (or by closing the options) is showing now.
-- Only read; each name looked up when used and called under pcall.
local function OtherWindowShown()
    if Shown(EditModeManagerFrame) then return true end
    if type(GetUIPanel) == "function" then
        for _, place in ipairs(PANEL_PLACES) do
            local ok, frame = pcall(GetUIPanel, place)
            if ok and frame ~= nil then return true end
        end
    end
    if type(StaticPopup_Visible) == "function" then
        for _, which in ipairs(COUNTDOWNS) do
            local ok, name = pcall(StaticPopup_Visible, which)
            if ok and name then return true end
        end
    end
    return false
end

function GameOptions.Forget(reason)
    if not GameOptions.wish then return end
    GameOptions.wish = nil
    optionsClosed = false
    Debug("the wish was forgotten (" .. tostring(reason) .. ")")
end

-- The next frame after a menu closed: the Esc menu shows only after the options' OnHide has
-- run (Blizzard_SettingsPanel.lua:295-302), so the menus are read here, not in the hook.
local function Check()
    checkPending = false
    if not GameOptions.wish then return end
    if optionsClosed then
        optionsClosed = false
        Debug("the options closed, the Esc menu " .. (Shown(GameMenuFrame) and "is open: waiting" or "is closed"))
    end
    if MenusShown() then return end
    GameOptions.wish = nil
    if PE:InCombat() then
        Debug("the menus closed in a fight: nothing done")
        PE:Print(FIGHT_LINE)
        return
    end
    -- An Esc menu button opened another game window: ours would open on top of it.
    if OtherWindowShown() then
        Debug("the wish was forgotten (another game window opened)")
        return
    end
    Debug("the menus closed: the settings window opened")
    PE:OpenSettings()
end

local function OnMenuHidden(isOptions)
    if not GameOptions.wish then return end
    if isOptions then optionsClosed = true end
    if checkPending then return end
    checkPending = true
    C_Timer.After(0, PE:Wrap("options", Check))
end

-- Engine hooks on the game's two menus, once each (HookScript runs ours after the game's own).
-- Both frames were read at login (Missing).
local function Hook()
    if hooked then return end
    hooked = true
    local ok, err = pcall(SettingsPanel.HookScript, SettingsPanel, "OnHide", PE:Wrap("options", function() OnMenuHidden(true) end))
    if not ok then Debug("hook refused: " .. tostring(err)) end
    ok, err = pcall(GameMenuFrame.HookScript, GameMenuFrame, "OnHide", PE:Wrap("options", function() OnMenuHidden(false) end))
    if not ok then Debug("hook refused: " .. tostring(err)) end
end

local function OnClick()
    if PE:InCombat() then
        Debug("pressed in a fight: nothing done")
        PE:Print(FIGHT_LINE)
        -- "Press the button again afterwards": a wish kept before the fight goes too.
        GameOptions.Forget("pressed in a fight")
        return
    end
    Debug("pressed: waiting for the menus to close")
    -- Pressed again while a wish is kept: the same wish, one window.
    if GameOptions.wish then return end
    Hook()
    local at = Now()
    GameOptions.wish = { at = at }
    C_Timer.After(WISH_SECONDS, PE:Wrap("options", function()
        local wish = GameOptions.wish
        if wish and wish.at == at then GameOptions.Forget("two minutes passed") end
    end))
end

-- The first game name this file needs that the client does not have, or nil.
local function Missing()
    if type(Settings) ~= "table" then return "Settings" end
    if type(Settings.RegisterVerticalLayoutCategory) ~= "function" then return "Settings.RegisterVerticalLayoutCategory" end
    if type(Settings.RegisterAddOnCategory) ~= "function" then return "Settings.RegisterAddOnCategory" end
    if type(Settings.RegisterInitializer) ~= "function" then return "Settings.RegisterInitializer" end
    if type(CreateSettingsListSectionHeaderInitializer) ~= "function" then return "CreateSettingsListSectionHeaderInitializer" end
    if type(CreateSettingsButtonInitializer) ~= "function" then return "CreateSettingsButtonInitializer" end
    if type(SettingsPanel) ~= "table" or type(SettingsPanel.HookScript) ~= "function" then return "SettingsPanel" end
    if type(GameMenuFrame) ~= "table" or type(GameMenuFrame.HookScript) ~= "function" then return "GameMenuFrame" end
    return nil
end

local function Refused(err)
    GameOptions.state = "refused"
    Debug("not added: the game refused: " .. tostring(err))
end

-- Each name is looked up here, when used, and called under pcall.
local function Add()
    local missing = Missing()
    if missing then
        GameOptions.state = "missing"
        Debug("not added: the game has no " .. missing)
        return
    end
    local ok, category = pcall(Settings.RegisterVerticalLayoutCategory, PAGE)
    if not ok or category == nil then return Refused(ok and "no page was made" or category) end
    local okAdd, errAdd = pcall(Settings.RegisterAddOnCategory, category)
    if not okAdd then return Refused(errAdd) end
    for _, text in ipairs(LINES) do
        local okLine, line = pcall(CreateSettingsListSectionHeaderInitializer, text)
        if not okLine or line == nil then return Refused(okLine and "no line was made" or line) end
        local okReg, errReg = pcall(Settings.RegisterInitializer, category, line)
        if not okReg then return Refused(errReg) end
    end
    local okButton, button = pcall(CreateSettingsButtonInitializer, "", BUTTON, PE:Wrap("options", OnClick), nil, false)
    if not okButton or button == nil then return Refused(okButton and "no button was made" or button) end
    local okReg, errReg = pcall(Settings.RegisterInitializer, category, button)
    if not okReg then return Refused(errReg) end
    GameOptions.state = "added"
    Debug("the page was added to the game's options")
end

PE:OnLogin(function()
    local batch = PE.Batch
    if type(batch) ~= "table" or batch.On("b23Options") ~= true then return end
    Add()
end)
