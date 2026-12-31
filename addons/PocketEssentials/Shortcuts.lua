local ADDON_NAME, PE = ...

-- Pocket Essentials: Shortcuts (0.34.0, spec 2026-12-31-0.34.0-shortcuts.md).
-- Three ways to reach two things without opening the PE button's window first:
--   * the mount square on the screen: a square of our own under the PE button. One tap gets on
--     the mount or off it. It is the Quick Menu's square (QuickSlots.lua says which mount, what
--     the square shows and does the tap), drawn a second time on the screen.
--   * "Mount with a stick click": a stick pressed in does what a tap on the square does.
--   * "PE menu with a stick click": a stick pressed in does what a tap on the PE button does,
--     for playing with a controller alone (on a TV there is no touch screen). The window's
--     own d-pad keys take over from there (UI.lua, NavArm).
--
-- The game has no key of its own for getting on a mount (Bindings_Camelot.xml has only DISMOUNT
-- and the key that opens the Mounts window), so the stick is pointed at a hidden button of ours
-- with SetOverrideBindingClick, the way the bag's Sort stick is (Bags.lua). Unlike the bag's,
-- the stick is taken for as long as the row says so: its job in the game (left stick: auto-run
-- by default) is gone meanwhile and comes back with the row Off. The key is set and cleared
-- only out of a fight.
--
-- Cost: nothing ticks. The square is drawn again only when the game says a fight started or
-- ended, the player got on or off a mount, or a mount became usable or not (the events of the
-- Quick Menu's live square, Chat.lua). Each drawing reads the mount list once. The keys cost
-- nothing until pressed. With the card Off no event is registered and no stick is taken.

local type, pcall, ipairs, tostring = type, pcall, ipairs, tostring

local KEY = "shortcuts"
local MOVE_KEY = "mountSquare" -- its name in "Move on screen" (Move.lua)
-- Stick clicks (Blizzard_SharedXML/Shared/GamepadConstants.lua).
local STICKS = { l3 = "PADLSTICK", r3 = "PADRSTICK" }
local STICK_LABELS = { l3 = "left stick click", r3 = "right stick click" }
local MOUNT_KEY_NAME = "PocketEssentialsMountKey"
local MENU_KEY_NAME = "PocketEssentialsMenuKey"
local STICK_CHOICES = {
    { value = "off", label = "Off" },
    { value = "l3", label = "Left stick" },
    { value = "r3", label = "Right stick" },
}
-- UnitDocumentation.lua:3887, :3893, :3861; MountJournalDocumentation.lua:650 (see Chat.lua,
-- the row "Mount square, live").
local EVENT_FIGHT_ON, EVENT_FIGHT_OFF = "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED"
local EVENTS_MOUNT = { "PLAYER_MOUNT_DISPLAY_CHANGED", "MOUNT_JOURNAL_USABILITY_CHANGED" }
local EVENT_WORLD = "PLAYER_ENTERING_WORLD"
local NOTE_NONE = "Mount: no mount yet."
local NOTE_MISSING = "Mount: not available on this game version."
local NOTE_FIGHT = "Mount: not in a fight."

local Shortcuts = {}
PE.Shortcuts = Shortcuts

local mod
local on = false
local square               -- the square on the screen, made the first time it is wanted
local mountKey, menuKey    -- the hidden buttons the sticks are pointed at
local listening = false    -- the square's events are registered
local worldListening = false
local lastWord             -- what the square said at its last drawing, for the log

local function Say(text)
    if PE.debugOn then PE:Debug(KEY, text) end
end

local function Opts()
    return mod ~= nil and type(mod.opts) == "table" and mod.opts or nil
end

-- "l3", "r3" or nil (Off, or anything else in the saved file).
local function Stick(key)
    local opts = Opts()
    local value = opts and opts[key]
    if STICKS[value] then return value end
    return nil
end

local function SquareWanted()
    local opts = Opts()
    if not (on and opts ~= nil and opts.square == true) then return false end
    local QS, UI = PE.QuickSlots, PE.UI
    return QS ~= nil and UI ~= nil
end

---------------------------------------------------------------------------
-- The tap
---------------------------------------------------------------------------

-- by: "square" or "stick", for the log. The mount event draws the square again; a tap that did
-- nothing says why in chat, as there is no line of text beside the square.
local function Tap(by)
    local QS = PE.QuickSlots
    if not QS then return end
    local action = QS:Tap()
    Say("mount by the " .. by .. ": " .. tostring(action))
    if action == "combat" then mod:Print(NOTE_FIGHT)
    elseif action == "none" then mod:Print(NOTE_NONE)
    elseif action == "missing" then mod:Print(NOTE_MISSING) end
end

---------------------------------------------------------------------------
-- The square on the screen
---------------------------------------------------------------------------

-- Anchor point, x, y and size: under the PE button's spot, one small gap down, moved by the
-- offset saved in "Move on screen".
local function Placement()
    local UI, Hub = PE.UI, PE.Hub
    local size = UI:Metrics().hub
    local point, x, y = "LEFT", UI:Px(10), 0
    if Hub and Hub.Spot then
        local ok, hp, hx, hy, hs = pcall(Hub.Spot, Hub)
        if ok and type(hp) == "string" and type(hx) == "number" and type(hy) == "number" and type(hs) == "number" then
            point, x, y, size = hp, hx, hy, hs
        end
    end
    local dx, dy = 0, 0
    local Move = PE.Move
    if Move and Move.GetOffset then dx, dy = Move:GetOffset(MOVE_KEY) end
    return point, x + dx, y - size - UI:Px(6) + dy, size
end

local function Place()
    if not (square and square:IsShown()) then return end
    local point, x, y, size = Placement()
    square:SetSize(size, size)
    square:ClearAllPoints()
    square:SetPoint(point, UIParent, point, x, y)
    local inset = PE.UI:Metrics().border * 3
    local icon = square.peSlotIcon
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", square, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", square, "BOTTOMRIGHT", -inset, inset)
end
Shortcuts.Place = Place

local function Word(state)
    if state.action == "none" then return "no mount" end
    if state.bright then return "mounted" end
    if state.action == "combat" then return "in a fight" end
    if state.greyed then return "cannot mount here" end
    return "ready"
end

-- fight: true or false when the caller knows (the fight events), nil asks the game.
local function Draw(fight)
    if not (square and square:IsShown()) then return end
    local QS = PE.QuickSlots
    local ok, state = mod:Safe(QS.Line, QS, fight)
    if not ok or type(state) ~= "table" then return end
    square:SetStyle(state.greyed and "disabled" or "normal")
    square:SetSelected(state.bright and true or false) -- the bright edge while mounted
    local icon = square.peSlotIcon
    if state.icon ~= nil then
        icon:SetTexture(state.icon)
        icon:SetDesaturated(state.greyed and true or false)
        local shade = state.greyed and 0.45 or 1
        icon:SetVertexColor(shade, shade, shade, 1)
        icon:Show()
        square:SetLabel("")
    else
        icon:Hide()
        square:SetLabel("?")
    end
    local word = Word(state)
    if word ~= lastWord then
        lastWord = word
        Say("square: " .. word)
    end
end

local function Listen(want)
    if want == listening then return end
    listening = want
    if want then
        mod:RegisterEvent(EVENT_FIGHT_ON, function() Draw(true) end)
        mod:RegisterEvent(EVENT_FIGHT_OFF, function() Draw(false) end)
        for _, event in ipairs(EVENTS_MOUNT) do
            mod:RegisterEvent(event, function() Draw(nil) end)
        end
    else
        mod:UnregisterEvent(EVENT_FIGHT_ON)
        mod:UnregisterEvent(EVENT_FIGHT_OFF)
        for _, event in ipairs(EVENTS_MOUNT) do mod:UnregisterEvent(event) end
    end
end

local function SyncSquare()
    local want = SquareWanted()
    if want and not square then
        local btn = PE.UI:CreateButton(UIParent, "")
        btn:Hide()
        btn:SetFrameStrata("MEDIUM") -- under the game's windows opened later and our own panels
        btn:SetClampedToScreen(true)
        -- Above the button's fill, under its pressed flash.
        btn.peSlotIcon = btn:CreateTexture(nil, "BORDER", nil, 1)
        btn:SetScript("OnClick", mod:Wrap(function() Tap("square") end))
        square = btn
    end
    if not square then return end
    Listen(want)
    if want then
        if not square:IsShown() then
            square:Show()
            lastWord = nil
            Say("square shown")
        end
        Place()
        Draw(nil)
    elseif square:IsShown() then
        square:Hide()
        Say("square hidden")
    end
end

---------------------------------------------------------------------------
-- The stick clicks
---------------------------------------------------------------------------

-- True when the click is not ours: a shoulder "modifier" button is held (that press belongs to
-- the game), or the bag is open and holds this stick for Sort (the bag sorts, as it always did).
local function LeftAlone(stick)
    if IsModifierKeyDown and IsModifierKeyDown() then
        Say("stick click left to the game: a modifier is held")
        return true
    end
    if stick ~= nil and type(PE.BagSortStick) == "function" and PE.BagSortStick() == stick
            and type(PE.BagSortPress) == "function" then
        PE.BagSortPress()
        return true
    end
    return false
end

local function OnMountKey(_, _, down)
    if down or not on then return end
    if LeftAlone(Stick("mountKey")) then return end
    Tap("stick")
end

local function OnMenuKey(_, _, down)
    if down or not on then return end
    if LeftAlone(Stick("menuKey")) then return end
    local Hub = PE.Hub
    if Hub and Hub.Press then
        Say("PE menu by the stick")
        Hub:Press()
    end
end

local function KeyButton(name, handler)
    local btn = CreateFrame("Button", name, UIParent)
    btn:SetSize(1, 1)
    btn:RegisterForClicks("AnyUp")
    btn:SetScript("OnClick", mod:Wrap(handler))
    return btn
end

local keysLine

-- Hands back whatever was taken before, then takes what the rows say now. Out of a fight only.
local function ApplyKeys()
    if not (SetOverrideBindingClick and ClearOverrideBindings) then return end
    if mountKey then ClearOverrideBindings(mountKey) end
    if menuKey then ClearOverrideBindings(menuKey) end
    local mount = on and Stick("mountKey") or nil
    local menu = on and Stick("menuKey") or nil
    if menu == mount then menu = nil end -- one stick, one job: the mount keeps it
    if mount then
        mountKey = mountKey or KeyButton(MOUNT_KEY_NAME, OnMountKey)
        SetOverrideBindingClick(mountKey, true, STICKS[mount], MOUNT_KEY_NAME, "LeftButton")
    end
    if menu then
        menuKey = menuKey or KeyButton(MENU_KEY_NAME, OnMenuKey)
        SetOverrideBindingClick(menuKey, true, STICKS[menu], MENU_KEY_NAME, "LeftButton")
    end
    local line = "sticks: mount " .. (mount and STICK_LABELS[mount] or "off")
        .. ", PE menu " .. (menu and STICK_LABELS[menu] or "off")
    if line ~= keysLine then
        keysLine = line
        Say(line)
    end
end

local function SyncKeys()
    PE:RunOutOfCombat("shortcuts:keys", ApplyKeys)
    -- Set again after every loading screen while a stick is chosen, in case the game dropped it.
    local want = on and (Stick("mountKey") ~= nil or Stick("menuKey") ~= nil)
    if want == worldListening then return end
    worldListening = want
    if want then
        mod:RegisterEvent(EVENT_WORLD, function() PE:RunOutOfCombat("shortcuts:keys", ApplyKeys) end)
    else
        mod:UnregisterEvent(EVENT_WORLD)
    end
end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------

-- A stick has one job: choosing it for one row sets the other row Off.
local function StickChanged(key, other)
    local opts = Opts()
    if opts and STICKS[opts[key]] and opts[other] == opts[key] then opts[other] = "off" end
    if on then SyncKeys() end
end

mod = PE:RegisterModule({
    key = KEY,
    label = "Shortcuts",
    desc = "Your mount and the PE menu without opening a window first: a mount square on the screen, and stick clicks for a controller.",
    order = 61,
    experimental = true,
    defaults = { square = true, mountKey = "off", menuKey = "off" },

    options = {
        { key = "square", label = "Mount square on screen", guide = false,
          help = "A square under the PE button. One tap gets you on or off your mount. Pick the mount in the Mount row above (with Mount square On). Move it with Move on screen.",
          choices = {
              { value = true, label = "Show" },
              { value = false, label = "Hide" },
          },
          OnChange = function() if on then SyncSquare() end end },
        { key = "mountKey", label = "Mount with a stick click", guide = false,
          help = "Press this stick in to get on or off your mount. The stick stops doing its usual job (left stick: auto-run) until this is Off. With the bag open it still sorts.",
          choices = STICK_CHOICES,
          OnChange = function() StickChanged("mountKey", "menuKey") end },
        { key = "menuKey", label = "PE menu with a stick click", guide = false,
          help = "Press this stick in to open or close the PE button's window, for playing with a controller alone. The stick stops doing its usual job until this is Off.",
          choices = STICK_CHOICES,
          OnChange = function() StickChanged("menuKey", "mountKey") end },
    },

    OnLoad = function(self)
        local opts = self.opts
        if type(opts) ~= "table" then return end
        if type(opts.square) ~= "boolean" then opts.square = true end
        if not STICKS[opts.mountKey] then opts.mountKey = "off" end
        if not STICKS[opts.menuKey] or opts.menuKey == opts.mountKey then opts.menuKey = "off" end
    end,

    OnEnable = function()
        on = true
        SyncSquare()
        SyncKeys()
    end,

    OnDisable = function()
        on = false
        SyncSquare()
        SyncKeys()
    end,
})

-- Movable from "Move on screen" while the square shows.
if PE.Move and PE.Move.Register then
    PE.Move:Register({
        key = MOVE_KEY,
        label = "Mount square",
        order = 31,
        available = function() return SquareWanted() end,
        apply = Place,
        outline = function(box)
            local point, x, y, size = Placement()
            box:ClearAllPoints()
            box:SetPoint(point, UIParent, point, x, y)
            box:SetSize(size, size)
        end,
    })
end
