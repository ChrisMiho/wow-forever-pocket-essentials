-- Tests for the restriction probe (probe/PocketProbe), a separate test addon.
--
--   luajit tests/probe/run.lua <repo root>
--
-- Loads the probe from its TOC into the stand-in client (tests/lib/fakeclient.lua)
-- and checks its rules: when passes run, what gets recorded and under which
-- situation key, how blocks are noticed, the clean series across reloads, the
-- vendor trials, and that nothing read from the game ends up in the saved table.
--
-- The stand-in only knows the game names Pocket Essentials uses, so the names
-- only the probe uses are added here (install, below), each as the source
-- describes it. Passing here means "passes offline": the probe's own logic
-- holds, not that the game answers the same way.
--
-- Prints "Probe: N tests" on pass; exit 1 and FAIL: lines otherwise.

local root = arg[1]
if not root then
    io.stderr:write("usage: luajit tests/probe/run.lua <repo root>\n")
    os.exit(2)
end

local Client = dofile(root .. "/tests/lib/fakeclient.lua")
local ADDON_DIR = root .. "/probe/PocketProbe"

local PLAYER = "Zugzug"
local WHISPERER = "Whisperer"
-- Text that exists only in the stand-in's world: none of it may be saved.
local WORLD_TEXT = { PLAYER, WHISPERER, "Broken Fang", "Wolf Pelt", "Good Sword", "Kill Ten Rats", "Rats slain",
    "Elwynn", "psst hello" }

local KEY_AUTO = "gp=on fight=no rest=------ where=world trig=auto"
local KEY_FIGHT = "gp=on fight=yes rest=c----- where=world trig=auto"
local KEY_PRESS = "gp=on fight=no rest=------ where=world trig=press"
local KEY_CLEAN = "gp=on fight=no rest=------ where=world trig=clean"
local KEY_FIGHT_PRESS = "gp=on fight=yes rest=c----- where=world trig=press"

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local clients = {}

local function check(cond, msg)
    if not cond then error(msg or "check failed", 2) end
end

local function eq(actual, expected, msg)
    if actual ~= expected then
        error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

-- The game names only the probe uses, added to one stand-in client.
local function install(c)
    local env, world = c.env, c.world

    -- Enum.AddOnRestrictionType: RestrictedActionsConstantsDocumentation.lua
    local kinds = env.Enum.AddOnRestrictionType
    rawset(kinds, "Encounter", 1); rawset(kinds, "ChallengeMode", 2); rawset(kinds, "PvPMatch", 3)
    rawset(kinds, "Map", 4); rawset(kinds, "Chat", 5)
    world.restrictions = {}
    rawset(env.C_RestrictedActions, "IsAddOnRestrictionActive", function(kind)
        if kind == 0 then return (world.combatRestricted or world.inCombat) and true or false end
        return world.restrictions[kind] and true or false
    end)

    rawset(env, "UnitName", function(unit)                      -- UnitDocumentation.lua:2489
        if unit == "player" then return PLAYER, nil end
        return nil
    end)
    rawset(env, "canaccessvalue", function(v) return not (v ~= nil and world.secrets[v] == true) end)

    -- Bags: Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua:2153, 2235, 2282
    rawset(env, "IsAnyBagOpen", function() return c.bagFrame:IsShown() end)
    rawset(env, "OpenAllBags", function() c:openBag() end)
    rawset(env, "CloseAllBags", function() c:closeBag() end)

    -- Bindings: in a fight the game refuses and says so with the event.
    local bind = env.SetOverrideBindingClick
    rawset(env, "SetOverrideBindingClick", function(...)
        if world.inCombat then
            c:fire("ADDON_ACTION_BLOCKED", "PocketProbe", "SetOverrideBindingClick()")
            return
        end
        return bind(...)
    end)
    local clear = env.ClearOverrideBindings
    rawset(env, "ClearOverrideBindings", function(...)
        if world.inCombat then return end
        return clear(...)
    end)
    rawset(env, "GetBindingAction", function(key)
        for _, rec in ipairs(c:frames()) do
            local b = rawget(rec, "bindings")
            if b and b[key] then return "CLICK " .. b[key] .. ":LeftButton" end
        end
        return ""
    end)

    -- Controller: FrameControlsManager.lua:834, 1012; Blizzard_GamepadSmartNavigation/Utility.lua:46, 54
    rawset(env, "GamepadMode", { FrameControlsManager = { GetActiveFrame = function() return world.focusFrame end } })
    rawset(env, "SmartNavigation_MarkFrameIgnored", function(frame) rawset(frame, "smartNavigationIgnored", true) end)
    rawset(env, "SmartNavigation_ClearIgnoreStatus", function(frame) rawset(frame, "smartNavigationIgnored", nil) end)

    -- Vendor: MerchantFrameDocumentation.lua:53, 77, 86
    local function junk()
        local n = 0
        for _, bag in pairs(world.bags) do
            for _, it in pairs(bag) do
                if type(it) == "table" and it.quality == 0 and (it.price or 0) > 0 then n = n + 1 end
            end
        end
        return n
    end
    rawset(env, "C_MerchantFrame", {
        GetNumJunkItems = function() return junk() end,
        IsSellAllJunkEnabled = function() return world.sellAllJunk ~= false end,
        SellAllJunkItems = function()
            c.sellAllCalls = (c.sellAllCalls or 0) + 1
            if not world.merchant.open then return end
            for _, bag in pairs(world.bags) do
                for slot, it in pairs(bag) do
                    if type(it) == "table" and it.quality == 0 and (it.price or 0) > 0 then bag[slot] = nil end
                end
            end
        end,
    })

    -- Widget methods: SetParent (SimpleScriptRegionAPIDocumentation.lua:653), GetName, edit box focus.
    local function SetParent(self, parent)
        local st = c._state(self)
        if st.parent then
            local list = c._state(st.parent).children
            for i = #list, 1, -1 do if list[i] == self then table.remove(list, i) end end
        end
        st.parent = parent
        if parent then
            local list = c._state(parent).children
            list[#list + 1] = self
        end
    end
    local function GetName(self) return c._state(self).name end
    for _, kind in ipairs({ "Frame", "Button", "EditBox", "ScrollingMessageFrame" }) do
        c.typeMethods[kind].SetParent = SetParent
        c.typeMethods[kind].GetName = GetName
    end
    -- The stand-in has RegisterUnitEvent since Pocket Essentials 0.17.0 (its slim bars use it).
    -- The probe's tests were written against a client without it, where the probe registers the
    -- plain event and sorts the units itself (Trials.lua, CountCasts): kept that way here, so
    -- these tests still cover that path and its count of unreadable units.
    for kind, methods in pairs(c.typeMethods) do
        if type(methods) == "table" then methods.RegisterUnitEvent = nil end
    end
    local focused
    c.typeMethods.EditBox.SetFocus = function(self) focused = self end
    c.typeMethods.EditBox.ClearFocus = function(self) if focused == self then focused = nil end end
    c.typeMethods.EditBox.HasFocus = function(self) return focused == self end

    -- Chat: ChatFrameEditBox.lua:14, ChatFrameUtil.lua:564
    rawset(c.editBox, "GetChatType", function() return c.chatBox.chatType end)
    env.ChatFrameUtil.DeactivateChat = function() c.closeChat() end

    -- The game's error path (Blizzard_ScriptErrors.lua:71-101, Blizzard_ScriptErrorsFrame.lua:88-141):
    -- the handler set with seterrorhandler gets the message; Blizzard's works out the stack and
    -- passes message, type, stack and locals to the error box, which shows itself when the
    -- "scriptErrors" setting is on. The stand-in's script errors (c.onError) take this path.
    world.cvars.scriptErrors = "1"
    local box = { errorData = {}, shown = false }
    function box:IsShown() return self.shown end
    function box:Hide() if not self.stuck then self.shown = false end end
    function box:DisplayMessageInternal(message, messageType, stack, locals)
        self.errorData[#self.errorData + 1] = { message = message, messageType = messageType, stack = stack, locals = locals }
        if not self.shown and world.cvars.scriptErrors ~= "0" then self.shown = true end
    end
    c.errorBox = box
    rawset(env, "ScriptErrorsFrame", box)
    local function Blizzard(message)
        local text = tostring(message)
        local stack = c.nextStack
        c.nextStack = nil
        if not stack then
            stack = text:find("PocketProbe", 1, true) and "Interface/AddOns/PocketProbe/Errors.lua:150: in function <...>\n"
                or "[string \"/run x()\"]:1: in main chunk\n"
        end
        box:DisplayMessageInternal(message, 0, stack, "secret locals " .. text)
    end
    local handler = Blizzard
    rawset(env, "geterrorhandler", function() return handler end)
    rawset(env, "seterrorhandler", function(fn) handler = fn end)
    c.onError = function(e) handler(e) end
    -- Another addon's error, as the game would pass it on.
    c.otherError = function(_, source, text)
        c.nextStack = "Interface/AddOns/" .. source .. "/Main.lua:12: in function <Interface/AddOns/" .. source .. "/Main.lua:10>\n"
        handler(text)
    end

    -- Settings: CVarDocumentation.lua:66, 82; VideoDocumentation.lua:78, 105; ConsoleDocumentation.lua:59.
    for name, value in pairs({ graphicsOutlineMode = "2", raidGraphicsOutlineMode = "2", graphicsSpellDensity = "1",
        graphicsParticleDensity = "3", SoftTargetLowPriorityIcons = "0", SoftTargetInteract = "1" }) do
        world.cvars[name] = value
    end
    world.secureCVars = { scriptErrors = true }
    rawset(env.C_CVar, "GetCVarDefault", function(name) return world.cvars[name] and "0" or nil end)
    rawset(env.C_CVar, "GetCVarInfo", function(name)
        local v = world.cvars[name]
        if v == nil then return nil end
        return v, "0", false, false, false, world.secureCVars[name] and true or false, false
    end)
    rawset(env, "C_VideoOptions", {
        IsOutlineModeSupported = function() return world.outlineSupported ~= false end,
        IsSpellVisualDensitySystemSupported = function() return false end,
    })
    rawset(env, "ConsoleGetAllCommands", function()
        return { { command = "graphicsOutlineMode", help = "" }, { command = "outlineModeShowLootEffectWhenDisabled", help = "" },
            { command = "lootUnderMouse", help = "" }, { command = "maxFPS", help = "" }, { command = "spellClutter", help = "" } }
    end)

    -- Probe 0.5.0. Screenshot: ClientDocumentation.lua:95 (c.shots counts the pictures taken).
    rawset(env, "Screenshot", function()
        if world.shotFails then error("no screenshot now") end
        c.shots = (c.shots or 0) + 1
    end)
    -- C_ActionBar.GetActionCooldownDuration (ActionBarFrameDocumentation.lua:181): a duration object.
    c.durations = {}
    rawset(env.C_ActionBar, "GetActionCooldownDuration", function(slot)
        if type(slot) ~= "number" or slot < 1 then error("C_ActionBar: invalid action slot " .. tostring(slot), 2) end
        if world.durationFails then error("no duration now") end
        c.durations[slot] = c.durations[slot] or { durationObject = true }
        return c.durations[slot]
    end)
    -- Cooldown frames (FrameAPICooldownDocumentation.lua; CooldownFrameTemplate starts hidden,
    -- Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3). world.cooldownModes[method] = "blocked" |
    -- "forbidden" | "error" makes that call be refused; world.noCooldown: no such frame type;
    -- world.cooldownNoObject: no SetCooldownFromDurationObject; world.cooldownStaysHidden: setting
    -- a cooldown does not show the frame.
    world.cooldownModes = {}
    c.cooldowns, c.cooldownCalls = {}, {}
    local create = env.CreateFrame
    local function Refused(method)
        local mode = world.cooldownModes[method]
        if mode == "blocked" then c:fire("ADDON_ACTION_BLOCKED", "PocketProbe", method .. "()") return true end
        if mode == "forbidden" then c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", method .. "()") return true end
        if mode == "error" then error(method .. "(): secret values are not allowed here", 3) end
        return false
    end
    rawset(env, "CreateFrame", function(kind, name, parent, template)
        if kind ~= "Cooldown" then return create(kind, name, parent, template) end
        if world.noCooldown or template ~= "CooldownFrameTemplate" then error("CreateFrame(): Unknown frame type 'Cooldown'", 2) end
        local f = create("Frame", name, parent)
        f:Hide()
        local state = { frame = f }
        c.cooldowns[#c.cooldowns + 1] = state
        rawset(f, "SetHideCountdownNumbers", function(_, hide) state.hideNumbers = hide end)
        rawset(f, "GetCooldownDuration", function() return (state.duration or 0) * 1000 end)
        rawset(f, "SetCooldown", function(self, start, duration)
            c.cooldownCalls[#c.cooldownCalls + 1] = { frame = self, method = "SetCooldown", args = { start, duration } }
            if Refused("SetCooldown") then return end
            state.duration = duration
            if not world.cooldownStaysHidden then self:Show() end
        end)
        if not world.cooldownNoObject then
            rawset(f, "SetCooldownFromDurationObject", function(self, object)
                c.cooldownCalls[#c.cooldownCalls + 1] = { frame = self, method = "SetCooldownFromDurationObject", args = { object } }
                if Refused("SetCooldownFromDurationObject") then return end
                state.duration = 8
                if not world.cooldownStaysHidden then self:Show() end
            end)
        end
        return f
    end)
    -- The bars riding on the top anchor (PageUnit.lua:115-121): possess and stance on the anchor,
    -- shortcuts on PageUnit, all hidden. The two targeting bars are left out here (the code says
    -- they may not be there).
    local gamepadBar = rawget(env, "GamepadMainActionBarFrame")
    local pageUnit = gamepadBar and gamepadBar.PageUnit
    if pageUnit then
        local top = pageUnit.TopCenteredAnchor
        for _, spec in ipairs({ { top, "PossessBar" }, { top, "StanceBar" }, { pageUnit, "ShortcutsActionBar" } }) do
            local bar = create("Frame", nil, top)
            bar:SetSize(208, 68)
            bar:SetPoint("CENTER", top, "CENTER", 0, 0)
            bar:Hide()
            c.barParts[spec[1]][spec[2]] = bar
        end
        -- Probe 0.7.0. PageUnit's active bar: SetActiveActionBar keeps it and fires the callback
        -- registered with RegisterActiveActionBarUpdatedCallback, which calls func(owner)
        -- (PageUnit.lua:527-542, 705; CallbackRegistry.lua:112, 184). c:setActiveBar(bar) is a
        -- trigger pressed or let go; world.activeBarError makes GetActiveBar raise.
        local callbacks = {}
        c.barCallbacks = callbacks
        world.activeBar = top.Bar
        rawset(pageUnit, "RegisterActiveActionBarUpdatedCallback", function(_, fn, owner)
            if type(fn) ~= "function" then error("CallbackRegistryMixin::RegisterCallback 'func' requires function type.") end
            if type(owner) == "number" then error("'owner' as number is reserved internally.") end
            callbacks[#callbacks + 1] = { fn = fn, owner = owner }
        end)
        rawset(pageUnit, "GetActiveBar", function()
            if world.activeBarError then error("GetActiveBar failed") end
            return world.activeBar
        end)
        function c:setActiveBar(bar)
            world.activeBar = bar
            for _, cb in ipairs(callbacks) do self._protect("active bar callback", cb.fn, cb.owner) end
        end
        -- Each spell button carries the mixin's ApplyPressedStyle (ActionBarButton.lua:421, mixed in at
        -- creation: ActionBarButton.xml:4); the game calls it on a press and a release (:1111-1114).
        c.pressedStyles = 0
        for _, list in pairs(c.barButtons) do
            for _, b in ipairs(list) do
                rawset(b, "ApplyPressedStyle", function() c.pressedStyles = c.pressedStyles + 1 end)
            end
        end
        function c:pressButton(anchorKey, i, pressed)
            local b = self.barButtons[anchorKey][i]
            self._protect("press", function() b:ApplyPressedStyle(pressed) end)
        end
        -- The wheels. A spell wheel on a bar button calls PageUnit:OnFlyoutOpened(button) with the
        -- button's .popup (PageUnit.lua:719-726, ActionBarButton.lua:737-742); the popup is re-parented
        -- to UIParent and centred on the button (FlyoutRadial.lua:200-224). The two sub-menu wheels
        -- (LB+LT, RB+RT) are the frames GamepadPetActionFlyout and GamepadPetSpellFlyout
        -- (Camelot/PetClassFlyouts.xml:18, 72); their buttons are not on a bar, so they never reach
        -- PageUnit:OnFlyoutOpened (ActionBarButton.lua:738-742, set only at ActionBar.lua:34-35).
        rawset(pageUnit, "OnFlyoutOpened", function() end)
        local spellPopup = create("Frame", nil, env.UIParent)
        spellPopup:SetSize(175, 175)
        spellPopup:SetPoint("CENTER", env.UIParent, "BOTTOMLEFT", 683, 250)
        spellPopup:Hide()
        local flyoutButton = create("Button", nil, env.UIParent)
        rawset(flyoutButton, "popup", spellPopup)
        local petSpell = create("Frame", "GamepadPetSpellFlyout", env.UIParent)
        petSpell:SetSize(175, 175)
        petSpell:SetPoint("CENTER", env.UIParent, "BOTTOMLEFT", 820, 189)
        petSpell:Hide()
        rawset(env, "GamepadPetSpellFlyout", petSpell)
        local petAction = env.GamepadPetActionFlyout
        petAction:ClearAllPoints()
        petAction:SetPoint("CENTER", env.UIParent, "BOTTOMLEFT", 544, 189)
        c.wheels = { spell = spellPopup, pet = petAction, petspell = petSpell }
        function c:openWheel(kind)
            local popup = self.wheels[kind]
            popup:Show()
            if kind == "spell" then
                self._protect("OnFlyoutOpened", function() pageUnit:OnFlyoutOpened(flyoutButton) end)
            end
        end
        function c:closeWheel(kind) self.wheels[kind]:Hide() end
    end
    -- Region:GetEffectiveAlpha (SimpleFrameAPIDocumentation.lua:366): its own alpha times its parents'.
    c.typeMethods.Frame.GetEffectiveAlpha = function(self)
        local a, f = 1, self
        while f do
            a = a * (f:GetAlpha() or 1)
            f = f:GetParent()
        end
        return a
    end
    -- MinimapCluster.MinimapContainer (Minimap.xml:47); Edit Mode's map size is its scale.
    local container = create("Frame", nil, env.MinimapCluster)
    container:SetSize(200, 200)
    container:SetPoint("CENTER", env.MinimapCluster, "CENTER", 0, 0)
    container:SetScale(0.8)
    rawset(env.MinimapCluster, "MinimapContainer", container)

    -- Probe 0.7.0, the watchers: the six action bar events (ActionBarFrameDocumentation.lua:1085-1119,
    -- SpellBookDocumentation.lua:927) and the cast event (UnitDocumentation.lua:4847).
    for _, event in ipairs({ "ACTIONBAR_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_USABLE", "ACTIONBAR_UPDATE_STATE",
        "ACTIONBAR_SLOT_CHANGED", "SPELL_UPDATE_COOLDOWN", "UPDATE_BONUS_ACTIONBAR", "UNIT_SPELLCAST_SUCCEEDED" }) do
        c.snapshot.event[event] = true
    end

    -- A small world with names in it.
    world.bags[0][1] = { itemID = 101, quality = 0, price = 50, count = 1, name = "Broken Fang" }
    world.bags[0][2] = { itemID = 102, quality = 0, price = 5, count = 1, name = "Wolf Pelt" }
    world.bags[0][3] = { itemID = 103, quality = 1, price = 500, count = 1, name = "Good Sword" }
    world.money = 10000
    world.player = { map = 1429, x = 0.4, y = 0.6, facing = 1.5 }
    world.maps[1429] = { name = "Elwynn Forest", width = 3000, height = 2000 }
    world.questLog.quests = {
        { header = true, title = "Elwynn Forest" },
        { id = 7, title = "Kill Ten Rats", objectives = { { text = "Rats slain: 3/10", numFulfilled = 3, numRequired = 10 } } },
    }
end

local function riskyOn() return { options = { risky = true } } end

-- The panel's buttons and the hidden d-pad button.
local function openPanel(c)
    c:click(rawget(c.env, "PocketProbeButton"))
    assert(rawget(c.env, "PocketProbePanel"):IsShown(), "the panel did not open")
end

-- Opens the panel on the tab that holds this trial and returns its row.
local function showTrial(c, P, id)
    if not rawget(c.env, "PocketProbePanel"):IsShown() then openPanel(c) end
    for _, t in ipairs(P.panelTabs) do
        if t:IsShown() then
            c:click(t)
            for _, r in ipairs(P.panelRows) do
                if r:IsShown() and r.ppEntry and r.ppEntry.id == id then return r end
            end
        end
    end
    error("no row on the panel for " .. id, 2)
end

-- A tap on a trial's own Run button (probe 0.11.3: the only way the chat box trials and the bag
-- toggle run outside Check everything). Its result is under trig=press.
local function tapTrial(c, P, id)
    c:click(showTrial(c, P, id).ppRun)
    c:advance(1)
end

-- A d-pad key, as the game sends it through the override binding: down, then up.
local function pad(c, key)
    local nav = rawget(c.env, "PocketProbeNavButton")
    c:script(nav, "OnClick", key, true)
    c:script(nav, "OnClick", key, false)
end

-- The place of a log line that starts (after the time) with this text.
local function logAt(db, text)
    for i, line in ipairs(db.log) do
        if line:sub(10, 9 + #text) == text then return i end
    end
end

-- 0.11.1: the game refuses a reload that no tap asked for. Each reload of a client is counted
-- by where it came from: c.tapReloads (inside c:click or a script's OnClick, the way a touch or
-- the A key arrives) and c.timerReloads (inside c:advance or c:fire: a timer or an event).
-- The run at the end of this file fails any test that left a timerReloads above 0.
local function watchReloads(c)
    c.tapReloads, c.timerReloads = 0, 0
    local outer                             -- "tap" | "timer": what the game is doing at the outermost call
    local function wrap(name, kind, when)
        local inner = c[name]
        c[name] = function(self, ...)
            if outer or (when and not when(...)) then return inner(self, ...) end
            outer = kind
            local ok, err = pcall(inner, self, ...)
            outer = nil
            if not ok then error(err, 0) end
        end
    end
    wrap("click", "tap")
    wrap("script", "tap", function(_, name) return name == "OnClick" end)
    wrap("advance", "timer")
    wrap("fire", "timer")
    local function reload()
        c.reloads = c.reloads + 1
        if outer == "tap" then c.tapReloads = c.tapReloads + 1 end
        if outer == "timer" then c.timerReloads = c.timerReloads + 1 end
    end
    rawset(c.env.C_UI, "Reload", reload)
    rawset(c.env, "ReloadUI", reload)
end

-- A fresh client with the probe loaded. opts.saved: the saved table (a
-- reload is a new client with the same table). opts.setup(c) runs after the
-- names above are installed and before the probe loads.
-- The automatic passes (probe 0.2.0) start off in 0.3.0; most tests below are
-- about them, so their saved table has the Auto switch on unless it says
-- otherwise or opts.auto is false.
local function new(opts)
    opts = opts or {}
    local gamepad = opts.gamepadUI
    if gamepad == nil then gamepad = true end
    local saved = opts.saved
    if opts.auto ~= false then
        saved = saved or {}
        saved.options = saved.options or {}
        if saved.options.auto == nil then saved.options.auto = true end
    end
    local c = Client.new({ root = root, addonDir = ADDON_DIR, addonName = "PocketProbe", saved = saved, gamepadUI = gamepad, screen = opts.screen })
    clients[#clients + 1] = c
    install(c)
    watchReloads(c)
    if opts.setup then opts.setup(c) end
    local P = c:loadAddon()
    return c, P, c.env.PocketProbeDB
end

local function noErrors(c, where)
    for _, e in ipairs(c.errors) do
        -- The probe's own test errors (area Errors) are meant.
        if not e.msg:find("PocketProbe test error", 1, true) then
            error((where or "client") .. ": Lua error in " .. e.where .. ": " .. e.msg, 2)
        end
    end
    for _, line in ipairs(c.env.PocketProbeDB.log) do
        if line:find("error in the probe", 1, true) then error((where or "client") .. ": " .. line, 2) end
    end
end

local function button(c, name)
    local b = rawget(c.env, name)
    check(b, "no button named " .. name)
    return b
end

local function cell(db, id, key)
    local r = db.results[id]
    return r and r[key]
end

-- The newest detail entry of a trial (optionally in one situation).
local function detail(db, id, key)
    for i = #db.details, 1, -1 do
        local d = db.details[i]
        if d.trial == id and (not key or d.situation == key) then return d end
    end
end

-- Probe 0.11.3: the chat box trials and the bag toggle are never in an automatic pass.
local TAP_ONLY = { ["chat.open"] = true, ["chat.openframe"] = true, ["chat.focus"] = true, ["chat.close"] = true,
    ["bag.toggle"] = true }

local function countLog(db, text)
    local n = 0
    for _, line in ipairs(db.log) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end

-- Everything in a table as one text (keys and values).
local function dump(v, out, seen)
    out, seen = out or {}, seen or {}
    if type(v) == "table" then
        if seen[v] then return out end
        seen[v] = true
        for k, x in pairs(v) do
            dump(k, out, seen)
            dump(x, out, seen)
        end
    else
        out[#out + 1] = tostring(v)
    end
    return out
end

-- Trials an ordinary pass must give a result for.
local function passTrials(db)
    local out = {}
    for _, t in ipairs(db.trials) do
        -- The Errors and Graphics areas only run from the panel.
        -- Guided and "info" trials (bars.park, bars.prompts) only run from the panel too,
        -- and so do the three cooldown trials (probe 0.6.0).
        if not t.id:find("^vendor%.") and t.id ~= "val.whisper" and t.area ~= "Errors" and t.area ~= "Graphics" and t.area ~= "Handheld questions"
            and t.kind ~= "guided" and t.kind ~= "info" and not t.id:find("^cd%.") then
            out[#out + 1] = t
        end
    end
    return out
end

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

---------------------------------------------------------------------------
-- Tests
---------------------------------------------------------------------------

test("saved table has the fixed shape", function()
    local c, P, db = new()
    eq(db.version, 1)
    eq(db.game, "1.16.0 (60000)")
    eq(db.probe, "0.12.0")
    eq(db.options.vendor, true)
    eq(db.options.risky, false)
    eq(type(db.spoiled), "table")
    eq(db.trials[1].id, "chat.open", "the saved list keeps the display order")
    eq(db.clean.index, 0); eq(db.clean.running, false)
    check(#db.trials >= 40, "trial list too short")
    local seen = {}
    for _, t in ipairs(db.trials) do
        check(type(t.id) == "string" and type(t.area) == "string" and type(t.label) == "string", "trial entry fields")
        check(t.kind == "action" or t.kind == "value" or t.kind == "info" or t.kind == "guided", "trial kind " .. tostring(t.kind))
        check(not seen[t.id], "trial id twice: " .. t.id)
        seen[t.id] = true
    end
    for _, id in ipairs({ "err.handler", "err.box", "err.hook", "err.others", "err.hide", "err.chain", "err.blocked",
        "gfx.read", "gfx.write", "gfx.names", "gfx.outlines", "gfx.icons",
        "bars.spells", "bars.alpha", "bars.park", "bars.prompts",
        "bars.fade", "bars.fadecast", "cd.duration", "cd.sweep.object", "cd.sweep.numbers" }) do
        check(seen[id], "new trial missing: " .. id)
    end
    for _, key in ipairs({ "situations", "results", "details", "log", "last", "guided" }) do eq(type(db[key]), "table", key) end
    noErrors(c)
end)

test("nothing runs by itself in 0.3.0: Auto starts off, the listeners still record", function()
    local c, P, db = new({ auto = false, setup = function(cl) cl:openBag(); cl:closeBag() end })
    eq(db.options.auto, false)
    c:advance(60)
    c:enterCombat(); c:advance(30); c:leaveCombat(); c:advance(30)
    c:openMerchant(); c:advance(10); c:closeMerchant()
    noErrors(c)
    eq(next(db.results), nil, "no trial ran")
    eq(countLog(db, "pass started"), 0)
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the panel does not open by itself")
    -- The listeners: a whisper and a refusal in the probe's name are still recorded.
    c:whisperIn(WHISPERER .. "-Camelot", "psst hello")
    eq(cell(db, "val.whisper", KEY_AUTO), "readable")
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "InteractUnit()")
    eq(cell(db, "after.InteractUnit", KEY_AUTO), "forbidden")
    -- Auto on: the passes of 0.2.0 run again.
    openPanel(c)
    c:click(button(c, "PocketProbeAutoButton"))
    eq(db.options.auto, true)
    eq(button(c, "PocketProbeAutoButton").ppLabel:GetText(), "Auto: On")
    c:advance(30)
    eq(db.situations[KEY_AUTO].passes, 1)
    eq(cell(db, "own.show", KEY_AUTO), "allowed")
    check(not db.results["err.hook"], "the Errors trials are never in an automatic pass")
    check(not db.results["gfx.write"], "the Graphics trials are never in an automatic pass")
    -- Auto off again stops the next automatic pass.
    c:click(button(c, "PocketProbeAutoButton"))
    c:enterCombat(); c:advance(30)
    check(not db.situations[KEY_FIGHT], "no fight pass with Auto off")
    noErrors(c)
end)

local RISKY = { "chat.open", "chat.openframe", "chat.focus", "chat.close", "bag.toggle", "layout.set",
    "bars.move", "bars.scale", "layout.save", "bars.alpha", "bars.park", "bars.fade", "bars.fadecast", "aura.ignore",
    "exp.errors", "exp.font" } -- the last two: probe 0.10.0, Experimental.lua (exp.platealpha left in probe 0.10.4)

test("with the risky switch off (the default) a pass leaves the risky trials out", function()
    local c, P, db = new()
    c:advance(25)
    noErrors(c)
    for _, id in ipairs(RISKY) do check(not db.results[id], id .. " ran with the switch off") end
    eq(#c:callsTo("ChatFrameUtil.OpenChat"), 0)
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 0)
    eq(cell(db, "own.show", KEY_AUTO), "allowed")
    eq(cell(db, "chat.type", KEY_AUTO), "allowed")
    eq(cell(db, "val.money", KEY_AUTO), "readable")
    eq(countLog(db, "risky trials off"), 1)
    eq(db.situations[KEY_AUTO].passes, 1)
    -- Switching them on makes the situation count as not covered yet.
    openPanel(c)
    local switch = button(c, "PocketProbeRiskyButton")
    eq(switch.ppLabel:GetText(), "Risky: Off")
    c:click(switch)
    eq(db.options.risky, true)
    eq(switch.ppLabel:GetText(), "Risky: On")
    c:click(button(c, "PocketProbeCloseButton"))
    c:enterCombat(); c:advance(0.5); c:leaveCombat(); c:advance(30)
    eq(cell(db, "layout.set", KEY_AUTO), "allowed")
    check(not cell(db, "chat.open", KEY_AUTO), "chat.open ran in an automatic pass (probe 0.11.3)")
    eq(db.situations[KEY_AUTO].passes, 2)
end)

test("risky trials run last: other actions, then values, then the risky ones", function()
    local c, P, db = new({ saved = riskyOn() })
    c:advance(30)
    noErrors(c)
    local lastSafe, firstValue, lastValue, firstRisky = 0, math.huge, 0, math.huge
    for _, t in ipairs(db.trials) do
        local at = logAt(db, t.id .. ": ")
        if at then
            local risky = false
            for _, id in ipairs(RISKY) do if id == t.id then risky = true end end
            if risky then firstRisky = math.min(firstRisky, at)
            elseif t.kind == "value" then firstValue, lastValue = math.min(firstValue, at), math.max(lastValue, at)
            else lastSafe = math.max(lastSafe, at) end
        end
    end
    check(lastSafe > 0 and lastSafe < firstValue, "safe actions come before the values")
    check(lastValue < firstRisky and firstRisky < math.huge, "risky trials come after the values")
    eq(countLog(db, "risky trials off"), 0)
end)

test("an automatic pass after login records every trial under trig=auto", function()
    -- The bag has been opened once before, so it has a position to move.
    local c, P, db = new({ saved = riskyOn(), setup = function(cl) cl:openBag(); cl:closeBag() end })
    c:advance(2.5)
    eq(next(db.results), nil, "nothing runs in the first seconds")
    c:advance(30)
    noErrors(c)
    for _, t in ipairs(passTrials(db)) do
        if TAP_ONLY[t.id] then
            check(not cell(db, t.id, KEY_AUTO), t.id .. " ran in an automatic pass (probe 0.11.3)")
        else
            check(cell(db, t.id, KEY_AUTO), "no result for " .. t.id)
        end
    end
    eq(#c:callsTo("ChatFrameUtil.OpenChat"), 0, "the chat box was opened by an automatic pass")
    local s = db.situations[KEY_AUTO]
    check(s, "situation missing")
    eq(s.gamepad, true); eq(s.lockdown, false); eq(s.where, "world"); eq(s.trigger, "auto"); eq(s.passes, 1)
    for _, r in ipairs({ "combat", "encounter", "challenge", "pvp", "map", "chat" }) do eq(s.restrictions[r], false, r) end
    check(s.first:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$"), "first is a date and time")
    for _, id in ipairs({ "chat.type", "own.show", "own.escape",
        "own.create", "win.map.create", "win.map.attach", "win.bag.create", "win.chat.create", "bag.move",
        "bag.scale", "pad.bind", "pad.mark", "bags.sort", "cvar.write", "layout.set", "bars.move", "bars.scale",
        "layout.save", "bars.alpha", "bars.fade" }) do
        eq(cell(db, id, KEY_AUTO), "allowed", id)
    end
    for _, id in ipairs({ "layout.read", "layout.sizes", "bars.protected", "bars.settings", "bars.spells", "val.position", "val.facing", "val.map", "val.questlog", "val.objectives",
        "val.bagitem", "val.money", "val.repaircost", "val.name.player" }) do
        eq(cell(db, id, KEY_AUTO), "readable", id)
    end
    eq(cell(db, "val.name.target", KEY_AUTO), "nil")
    check(P.status:find("pass done", 1, true), "status: " .. tostring(P.status))
    check(db.log[1]:match("^%d%d:%d%d:%d%d "), "log lines start with the time")
    -- Everything is put back.
    check(not c.editBox:IsShown(), "chat box left open")
    check(not c.bagFrame:IsShown(), "bag left open")
    eq(c.chatBox.chatType, "SAY")
    eq(c.world.cvars.combinedBags, "0")
    for _, rec in ipairs(c:frames()) do check(not rawget(rec, "bindings"), "a key is still taken") end
    -- No vendor trial without a vendor.
    eq(#c:callsTo("C_Container.UseContainerItem"), 0)
    check(not db.results["vendor.sell1"], "vendor trial ran without a vendor")
end)

test("Gamepad UI off and a dungeon give their own keys", function()
    local c, P, db = new({ gamepadUI = false, setup = function(cl) cl.world.instance = true end })
    c:advance(25)
    noErrors(c)
    local key = "gp=off fight=no rest=------ where=party trig=auto"
    check(db.situations[key], "situation key")
    eq(db.situations[key].where, "party")
    eq(db.situations[key].gamepad, false)
end)

test("a fight gets its own situation, one second after it starts", function()
    local c, P, db = new()
    c:advance(25)
    c:enterCombat()
    c:advance(0.8)
    check(not db.situations[KEY_FIGHT], "the fight pass started too early")
    c:advance(25)
    noErrors(c)
    local s = db.situations[KEY_FIGHT]
    check(s, "no fight situation")
    eq(s.lockdown, true); eq(s.restrictions.combat, true); eq(s.passes, 1)
    eq(cell(db, "own.show", KEY_FIGHT), "allowed")
    -- The game refuses the key in a fight and names the function.
    eq(cell(db, "pad.bind", KEY_FIGHT), "blocked")
    local d = detail(db, "pad.bind", KEY_FIGHT)
    eq(d.func, "SetOverrideBindingClick()")
    check(d.stack and d.stack:find("Trials.lua", 1, true), "stack names our trial line")
    -- One button per Blizzard window per session: made in the first pass, reused here.
    check(not cell(db, "win.map.create", KEY_FIGHT), "a second button was made under the world map")
    eq(cell(db, "win.map.attach", KEY_FIGHT), "allowed")
end)

test("a pass in a situation already covered this session is skipped", function()
    local c, P, db = new()
    c:advance(25)
    c:enterCombat(); c:advance(25)
    c:leaveCombat(); c:advance(25)
    c:enterCombat(); c:advance(25)
    c:fire("PLAYER_ENTERING_WORLD", false, false); c:advance(25)
    noErrors(c)
    eq(db.situations[KEY_AUTO].passes, 1)
    eq(db.situations[KEY_FIGHT].passes, 1)
    eq(countLog(db, "pass started"), 2)
end)

test("a fight starting mid-pass stops it; the pass runs again afterwards", function()
    local c, P, db = new()
    c:advance(4.5)
    check(cell(db, "own.show", KEY_AUTO), "the pass had begun")
    c:enterCombat()
    c:advance(30)
    noErrors(c)
    eq(db.situations[KEY_AUTO].passes, 0, "the stopped pass does not count")
    check(not cell(db, "val.money", KEY_AUTO), "the stopped pass went on")
    eq(db.situations[KEY_FIGHT].passes, 1)
    check(countLog(db, "the situation changed") >= 1, "log says why")
    c:leaveCombat()
    c:advance(30)
    eq(db.situations[KEY_AUTO].passes, 1)
    check(cell(db, "val.money", KEY_AUTO), "the pass was run again")
end)

test("Run all safe starts inside the tap; Run on a row runs that trial inside the tap", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        -- Setting the chat type makes the game print its line (no event).
        rawset(cl.editBox, "SetChatType", function() cl.env.DisplayInterfaceActionBlockedMessage() end)
    end })
    c:advance(5)
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton"))
    -- Before any timer: the first safe trial already has its result.
    local first = P.SafeList(false)[1]
    eq(first.id, "chat.type")
    eq(cell(db, "chat.type", KEY_PRESS), "blocked")
    local d = detail(db, "chat.type", KEY_PRESS)
    eq(d.inPress, true)
    eq(d.result, "blocked"); eq(d.func, nil)
    check(d.stack and d.stack:find("Trials.lua", 1, true), "stack")
    check(not d.stack:match("^[^\n]*Run%.lua"), "our own listening lines are left off the top of the stack")
    check(d.at:match("^%d%d%d%d%-"), "at")
    check(not cell(db, "own.show", KEY_PRESS), "the rest waits for the timers")
    c:advance(40)
    noErrors(c)
    for _, t in ipairs(P.SafeList(false)) do
        if not t.id:find("^win%.") or t.id:find("create$") then
            check(cell(db, t.id, KEY_PRESS), "no result for " .. t.id)
        end
    end
    for _, id in ipairs(RISKY) do check(not db.results[id], id .. " ran in Run all safe") end
    check(not db.results["err.chain"], "the risky Errors trial is not safe")
    check(not db.results["gfx.outlines"], "guided trials are not in Run all safe")
    eq(db.situations[KEY_PRESS].trigger, "press")
    eq(detail(db, "err.handler", KEY_PRESS).inPress, false, "later trials of the pass ran on timers")
    -- One row's Run: that trial alone, inside the tap.
    local row = showTrial(c, P, "own.escape")
    local before = countLog(db, "own.escape: allowed (straight from the press)")
    c:click(row.ppRun)
    eq(countLog(db, "own.escape: allowed (straight from the press)"), before + 1)
    eq(row.ppChipText:GetText(), "Allowed")
    check(P.status:find("own.escape done", 1, true), "status: " .. tostring(P.status))
    -- /probe run is Run all safe; /probe opens and closes the panel.
    c.env.SlashCmdList.POCKETPROBE("")
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "/probe closes the open panel")
    c.env.SlashCmdList.POCKETPROBE("")
    check(rawget(c.env, "PocketProbePanel"):IsShown(), "/probe opens it")
    c.env.SlashCmdList.POCKETPROBE("run")
    check(P.status:find("pass 1/", 1, true), "/probe run starts a pass: " .. tostring(P.status))
    c.env.SlashCmdList.POCKETPROBE("stop")
    check(P.status:find("stopped", 1, true), "status after /probe stop")
    local logged = countLog(db, ": ")
    c:advance(25)
    eq(countLog(db, ": "), logged, "nothing runs after Stop")
    noErrors(c)
end)

test("a risky trial's Run is dimmed and does nothing until Risky is on", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local row = showTrial(c, P, "chat.open")
    eq(row.ppLabel:GetText(), "Open the chat box (risky)")
    eq(row.ppRun.ppDisabled, true)
    c:click(row.ppRun)
    check(not db.results["chat.open"], "a dimmed Run ran")
    eq(#c:callsTo("ChatFrameUtil.OpenChat"), 0)
    c:click(button(c, "PocketProbeRiskyButton"))
    row = showTrial(c, P, "chat.open")
    eq(row.ppRun.ppDisabled, false)
    c:click(row.ppRun)
    eq(cell(db, "chat.open", KEY_PRESS), "allowed")
    eq(countLog(db, "chat.open: allowed (straight from the press)"), 1)
    c:advance(5)
    check(not cell(db, "own.show", KEY_PRESS), "Run runs that one trial only")
    check(not c.editBox:IsShown(), "the chat box is closed again")
    noErrors(c)
end)

test("a forbidden call and a blocked message are recorded with function and stack", function()
    local c, P, db = new({ setup = function(cl)
        rawset(cl.env.C_Container, "SortBags", function()
            cl:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "C_Container.SortBags()")
        end)
        -- Another addon's block during one of our trials is not ours.
        local set = cl.env.C_CVar.SetCVar
        rawset(cl.env.C_CVar, "SetCVar", function(...)
            cl:fire("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "SetCVar()")
            return set(...)
        end)
        cl.env.ChatFrameUtil.OpenChat = function() cl.env.DisplayInterfaceActionBlockedMessage() end
        -- A trial that raises.
        rawset(cl.env.C_EditMode, "SetActiveLayout", function() error("layout exploded") end)
        cl.world.focusFrame = cl.env.WorldMapFrame
    end, saved = riskyOn() })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "bags.sort", KEY_AUTO), "forbidden")
    local d = detail(db, "bags.sort")
    eq(d.result, "forbidden"); eq(d.func, "C_Container.SortBags()"); eq(d.situation, KEY_AUTO)
    check(type(d.stack) == "string" and d.stack:find("Trials.lua", 1, true), "forbidden: stack")
    local lines = 0
    for _ in d.stack:gmatch("[^\n]+") do lines = lines + 1 end
    check(lines >= 1 and lines <= 14, "stack has " .. lines .. " lines")
    eq(d.focus, "WorldMapFrame")
    eq(cell(db, "cvar.write", KEY_AUTO), "allowed")
    -- The message hook: both chat trials that open the box, though the game's
    -- function swapped itself out after the first call.
    tapTrial(c, P, "chat.open")
    tapTrial(c, P, "chat.openframe")
    eq(cell(db, "chat.open", KEY_PRESS), "blocked")
    eq(cell(db, "chat.openframe", KEY_PRESS), "blocked")
    local b = detail(db, "chat.openframe")
    eq(b.func, nil)
    check(b.message:find("interface action failed", 1, true), "blocked: message")
    check(b.stack:find("Trials.lua", 1, true), "blocked: stack")
    eq(cell(db, "layout.set", KEY_AUTO), "error")
    check(detail(db, "layout.set").message:find("layout exploded", 1, true), "error message kept")
    -- One failing trial never stops the pass.
    eq(db.situations[KEY_AUTO].passes, 1)
    eq(cell(db, "val.money", KEY_AUTO), "readable")
end)

test("an action that does nothing is 'no effect'; Edit Mode open is left alone", function()
    local c, P, db = new({ setup = function(cl)
        cl.env.ChatFrameUtil.OpenChat = function() end
        cl.world.editMode = true
    end, saved = riskyOn() })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "layout.set", KEY_AUTO), "no effect")
    tapTrial(c, P, "chat.open")
    eq(cell(db, "chat.open", KEY_PRESS), "no effect")
    eq(detail(db, "layout.set").message, "Edit Mode open")
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 0)
end)

test("layout.sizes notes each frame's width, height and scale; a missing frame says missing", function()
    local c, P, db = new({ saved = riskyOn() })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "layout.sizes", KEY_AUTO), "readable")
    local msg = db.last["layout.sizes"].message
    check(msg, "no numbers noted")
    check(msg:find("MinimapCluster w=230 h=230 scale=1", 1, true), "MinimapCluster size: " .. msg)
    check(msg:find("PlayerFrame missing", 1, true), "a missing frame: " .. msg)
    check(msg:find("GamepadMainActionBarFrame w=656", 1, true), "bar frame: " .. msg)
    check(msg:find("LeftCenteredAnchor w=50", 1, true), "anchor: " .. msg)
    check(msg:find("TopCenteredAnchor.Bar w=208", 1, true), "bar: " .. msg)
    check(msg:find("UIParent w=", 1, true), "UIParent: " .. msg)
    -- Probe 0.5.0: the map's container (its scale is the Edit Mode map size), the map, the other three bars.
    for _, part in ipairs({ "MinimapCluster.MinimapContainer w=200 h=200 scale=0.8", "Minimap w=198 h=198 scale=1",
        "LeftCenteredAnchor.Bar w=208 h=68", "RightCenteredAnchor.Bar w=208 h=68", "BottomCenteredAnchor.Bar w=208 h=68" }) do
        check(msg:find(part, 1, true), part .. ": " .. msg)
    end
    for _, part in ipairs({ "BuffFrame w=260 h=80", "DebuffFrame w=260", "ObjectiveTrackerFrame w=250 h=400",
        "MainStatusTrackingBarContainer w=800", "LeftClassAction w=40", "RightClassAction w=40",
        "GamepadPetActionFlyout w=160", "TopCenteredAnchor.Bar button 1 w=46 h=46" }) do
        check(msg:find(part, 1, true), part .. ": " .. msg)
    end
    check(detail(db, "layout.sizes"), "the numbers are kept in a detail entry")
end)

test("bars.protected and bars.settings are readable and bars.settings counts layouts by type", function()
    local c, P, db = new({ saved = riskyOn(), setup = function(cl)
        cl.world.layouts = { activeLayout = 1, layouts = {
            { layoutName = "A", layoutType = 1 }, { layoutName = "B", layoutType = 2 }, { layoutName = "C", layoutType = 2 } } }
    end })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "bars.protected", KEY_AUTO), "readable")
    eq(cell(db, "bars.settings", KEY_AUTO), "readable")
    local msg = db.last["bars.settings"].message
    check(msg:find("account layouts=1", 1, true), msg)
    check(msg:find("character layouts=2", 1, true), msg)
end)

test("bars.move sets the left anchor to its own point; missing frame, combat", function()
    local c, P, db = new({ saved = riskyOn() })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "bars.move", KEY_AUTO), "allowed")
    eq(cell(db, "bars.scale", KEY_AUTO), "allowed")
    check(#c:callsTo("GamepadBar.LeftCenteredAnchor:SetPoint") >= 1, "SetPoint was called")
    check(#c:callsTo("GamepadBar.LeftCenteredAnchor:SetScale") >= 1, "SetScale was called")
    local c2, P2, db2 = new({ saved = riskyOn(), setup = function(cl) rawset(cl.env, "GamepadMainActionBarFrame", nil) end })
    c2:advance(30)
    noErrors(c2)
    eq(cell(db2, "bars.move", KEY_AUTO), "no effect")
    check(detail(db2, "bars.move").message, "a reason is given")
    local c3, P3, db3 = new({ saved = riskyOn() })
    c3:advance(30)
    c3:enterCombat(); c3:advance(30)
    noErrors(c3)
    -- Refused for combat: not tried and nothing saved (not a result that reads as "no effect").
    for _, id in ipairs({ "bars.move", "bars.scale", "layout.save" }) do
        eq(cell(db3, id, KEY_FIGHT), nil, id .. " saved a result in combat")
    end
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 1, "layout.save ran only out of combat")
    check(countLog(db3, "bars.move: not tried, in combat") >= 1, "the refusal is logged")
    -- Two anchor points (Compact on): left alone.
    local c4, P4, db4 = new({ saved = riskyOn(), setup = function(cl)
        local anchor = cl.env.GamepadMainActionBarFrame.PageUnit.LeftCenteredAnchor
        anchor:SetPoint("TOP", cl.env.UIParent, "TOP", 0, 0)
    end })
    c4:advance(30)
    noErrors(c4)
    eq(cell(db4, "bars.move", KEY_AUTO), "no effect")
    eq(detail(db4, "bars.move").message, "more than one anchor point")
    eq(#c4:callsTo("GamepadBar.LeftCenteredAnchor:ClearAllPoints"), 0)
end)

test("layout.save sends the presets and the saved layouts once, unchanged", function()
    local c, P, db = new({ saved = riskyOn(), setup = function(cl)
        cl.world.layouts = { activeLayout = 4, layouts = { { layoutName = "Mine", layoutType = 1, layoutIndex = 3, systems = {} } } }
    end })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "layout.save", KEY_AUTO), "allowed")
    local calls = c:callsTo("C_EditMode.SaveLayouts")
    eq(#calls, 1)
    local info = calls[1].args and calls[1].args[1] or calls[1][1]
    eq(info.activeLayout, 4)
    eq(#info.layouts, 4)
    eq(info.layouts[4].layoutName, "Mine")
    eq(c.world.layouts.activeLayout, 4)
    eq(#c.world.layouts.layouts, 1)
end)

test("layout.save refuses with Edit Mode open and says so without a preset list", function()
    local c, P, db = new({ saved = riskyOn(), setup = function(cl) cl.world.editMode = true end })
    c:advance(30)
    eq(cell(db, "layout.save", KEY_AUTO), "no effect")
    eq(detail(db, "layout.save").message, "Edit Mode open")
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 0)
    local c2, P2, db2 = new({ saved = riskyOn(), setup = function(cl) rawset(cl.env, "EditModePresetLayoutManager", nil) end })
    c2:advance(30)
    noErrors(c2)
    eq(cell(db2, "layout.save", KEY_AUTO), "no effect")
    eq(detail(db2, "layout.save").message, "no preset list")
end)

test("a missing function is 'missing'", function()
    local c, P, db = new({ setup = function(cl)
        rawset(cl.env.C_Container, "SortBags", nil)
        rawset(cl.env, "SmartNavigation_MarkFrameIgnored", nil)
        rawset(cl.env, "UnitName", nil)
        cl.typeMethods.EditBox.SetFocus = nil
        rawset(cl.env, "WorldMapFrame", nil)
    end, saved = riskyOn() })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "bags.sort", KEY_AUTO), "missing")
    check(detail(db, "bags.sort").message:find("C_Container.SortBags", 1, true), "message names it")
    eq(cell(db, "pad.mark", KEY_AUTO), "missing")
    eq(cell(db, "val.name.player", KEY_AUTO), "missing")
    eq(cell(db, "win.map.create", KEY_AUTO), "missing")
    eq(db.situations[KEY_AUTO].passes, 1)
    tapTrial(c, P, "chat.focus")
    eq(cell(db, "chat.focus", KEY_PRESS), "missing")
end)

test("two different answers for one cell are both kept, across sessions", function()
    local saved = {}
    local c1, _, db = new({ saved = saved })
    c1:advance(25)
    eq(cell(db, "bags.sort", KEY_AUTO), "allowed")
    local forbid = function(cl)
        rawset(cl.env.C_Container, "SortBags", function()
            cl:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "C_Container.SortBags()")
        end)
    end
    local c2 = new({ saved = saved, setup = forbid })
    c2:advance(25)
    eq(cell(saved, "bags.sort", KEY_AUTO), "allowed / forbidden")
    eq(cell(saved, "own.show", KEY_AUTO), "allowed", "the same answer is not repeated")
    eq(saved.situations[KEY_AUTO].passes, 2)
    local c3 = new({ saved = saved, setup = forbid })
    c3:advance(25)
    eq(cell(saved, "bags.sort", KEY_AUTO), "allowed / forbidden")
    noErrors(c3)
end)

test("the clean series runs one trial per reload, watches, and ends", function()
    local saved = {}
    local c, P, db = new({ saved = saved })
    c:advance(25)
    local n = #P.cleanList
    local order = {}
    for i, t in ipairs(P.cleanList) do order[i] = t.id end
    eq(table.concat(order, " "), "chat.type chat.open chat.openframe chat.focus chat.close bag.toggle win.map.create "
        .. "win.bag.create win.chat.create pad.bind pad.mark layout.set layout.save vendor.sell1")
    openPanel(c)
    eq(button(c, "PocketProbeCleanButton").ppLabel:GetText(), "Clean run (reloads)")
    c:click(button(c, "PocketProbeCleanButton"))
    eq(c.reloads, 1, "Clean run reloads from the tap")
    eq(saved.clean.running, true); eq(saved.clean.index, 0)
    eq(saved.options.risky, false, "the series runs the risky trials whatever the switch says")
    local started = countLog(saved, "pass started")

    for i = 1, n do
        c, P = new({ saved = saved })
        local trial = P.cleanList[i]
        local resultsBefore = #dump(saved.results)
        c:advance(2.5)
        eq(#dump(saved.results), resultsBefore, "nothing before the clean trial")
        if trial.vendor then
            c:advance(2)
            check(P.status:find("open a vendor", 1, true), "status asks for a vendor: " .. tostring(P.status))
            eq(saved.clean.index, i - 1)
            c:openMerchant()
        end
        c:advance(3)
        noErrors(c, "clean trial " .. i)
        eq(saved.clean.index, i, "index after trial " .. i)
        check(cell(saved, trial.id, KEY_CLEAN), "no clean result for " .. trial.id)
        eq(countLog(saved, "pass started"), started, "no pass in a clean session")
        local ran = 0
        for _, cells in pairs(saved.results) do
            if cells[KEY_CLEAN] then ran = ran + 1 end
        end
        eq(ran, i, "only that one trial ran")
        -- The watch: Next is not offered yet.
        local nextButton = button(c, "PocketProbeNextButton")
        check(P.status:find("watching for after-effects… ", 1, true) and P.status:match("%d$"),
            "status during the watch: " .. tostring(P.status))
        check(not nextButton:IsShown(), "Next waits for the watch")
        -- A fight in a clean session starts no pass either.
        c:enterCombat(); c:advance(2); c:leaveCombat(); c:advance(8)
        eq(countLog(saved, "pass started"), started, "no pass while the series runs")
        if i < n then
            eq(saved.clean.running, true)
            eq(P.status, "clean trial " .. i .. " of " .. n .. ": tap Next")
            check(nextButton:IsShown(), "Next is showing")
            c:click(nextButton)
            eq(c.reloads, 1, "Next reloads from the tap")
        else
            eq(saved.clean.running, false)
            eq(P.status, "clean trials done")
            check(not nextButton:IsShown(), "Next is hidden at the end")
        end
    end
    eq(saved.situations[KEY_CLEAN].trigger, "clean")
    eq(#c:callsTo("C_Container.UseContainerItem"), 1)
    eq(next(saved.spoiled), nil, "nothing was refused afterwards")
    -- The next login is an ordinary one again.
    c = new({ saved = saved })
    c:advance(25)
    eq(countLog(saved, "pass started"), started + 1)
end)

test("a refusal during a clean trial's watch is pinned on that trial", function()
    local saved = { clean = { running = true, index = 1 } }
    local c, P = new({ saved = saved })
    c:advance(4)
    eq(saved.clean.index, 2)
    check(cell(saved, "chat.open", KEY_CLEAN), "the clean trial ran")
    check(not P.warning, "no warning yet")
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "InteractUnit()")
    c:advance(2)
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "InteractUnit()")
    eq(saved.spoiled[KEY_CLEAN], "chat.open")
    eq(cell(saved, "after.InteractUnit", KEY_CLEAN), "forbidden")
    eq(detail(saved, "after.InteractUnit").message, "seen 2 times this session; first seen after: chat.open")
    eq(P.warning, "controls may misbehave until a reload — tap Save")
    c:advance(8)
    eq(P.status, "clean trial 2 of " .. #P.cleanList .. ": tap Next")
    noErrors(c)
end)

test("refusals outside a trial are counted once per situation, with a quiet log", function()
    local saved = {}
    local c, P, db = new({ saved = saved })
    c:advance(25)
    local trialCount = #db.trials
    check(not P.warning, "no warning before anything was refused")
    c:fire("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "InteractUnit()")
    eq(next(db.spoiled), nil, "another addon's refusal is not ours")
    -- The player presses interact and cancel for a minute.
    for _ = 1, 60 do
        c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "InteractUnit()")
        c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "ClearTarget()")
        c:advance(1)
    end
    c.env.DisplayInterfaceActionBlockedMessage()
    noErrors(c)
    eq(db.spoiled[KEY_AUTO], "text.line", "the last trial of the pass (probe 0.11.0: the last value in Survey.lua)")
    eq(cell(db, "after.InteractUnit", KEY_AUTO), "forbidden")
    eq(cell(db, "after.ClearTarget", KEY_AUTO), "forbidden")
    eq(cell(db, "after.message", KEY_AUTO), "blocked")
    eq(#db.trials, trialCount + 3)
    local entry = db.trials[trialCount + 1]
    eq(entry.id, "after.InteractUnit"); eq(entry.kind, "action")
    eq(entry.area, "Afterwards (the game's own actions refused in the probe's name)")
    eq(entry.label, "InteractUnit refused afterwards")
    local entries = 0
    for _, d in ipairs(db.details) do if d.trial == "after.InteractUnit" then entries = entries + 1 end end
    eq(entries, 1, "one detail entry per refused function and situation")
    local d = detail(db, "after.InteractUnit")
    eq(d.result, "forbidden"); eq(d.func, "InteractUnit()"); eq(d.situation, KEY_AUTO)
    eq(d.message, "seen 60 times this session; first seen after: text.line")
    check(type(d.stack) == "string" and d.stack ~= "", "stack kept")
    eq(countLog(db, "after.InteractUnit: forbidden"), 1, "one log line on first sight")
    local summaries = countLog(db, "more refusal")
    check(summaries >= 3 and summaries <= 7, "about one summary line per ten seconds, got " .. summaries)
    eq(P.warning, "controls may misbehave until a reload — tap Save")
    -- A fight is another situation: counted there too.
    c:enterCombat(); c:advance(30)
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "InteractUnit()")
    eq(cell(db, "after.InteractUnit", KEY_FIGHT), "forbidden")
    eq(db.spoiled[KEY_FIGHT], nil, "only the first refusal of a session names a trial")
    -- The next session: the list keeps its extra entries once, and a second answer is merged.
    local c2, P2 = new({ saved = saved, setup = function(cl) rawset(cl.env, "UnitName", nil) end })
    eq(#saved.trials, trialCount + 3)
    c2:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "InteractUnit()")
    eq(saved.spoiled[KEY_AUTO], "text.line / no trial yet")
    eq(#saved.trials, trialCount + 3)
    eq(detail(saved, "after.InteractUnit").message, "seen 1 time this session; first seen after: no trial yet")
    noErrors(c2)
end)

test("results from another probe version are cleared at load", function()
    local saved = {
        version = 1, probe = "0.1.0", options = { vendor = false },
        results = { ["chat.open"] = { [KEY_AUTO] = "allowed" } }, details = { { trial = "chat.open" } },
        situations = { [KEY_AUTO] = { passes = 3 } }, spoiled = { [KEY_AUTO] = "chat.open" },
        log = { "00:00:00 old line" }, clean = { index = 5, running = true }, pressIndex = 9,
        trials = { { id = "after.InteractUnit", area = "x", label = "y", kind = "action" } },
        last = { ["chat.open"] = { result = "allowed" } },
        guided = { ["gfx.icons"] = { stage = "ask", old = { SoftTargetLowPriorityIcons = "0" } } },
    }
    local c, P, db = new({ saved = saved })
    eq(db, saved)
    eq(db.probe, "0.12.0")
    eq(next(db.last), nil, "the panel's newest results are cleared too")
    eq(db.guided["gfx.icons"].stage, "ask", "a guided trial's old values are kept, to be put back")
    eq(next(db.results), nil); eq(#db.details, 0); eq(next(db.situations), nil); eq(next(db.spoiled), nil)
    eq(db.clean.running, false); eq(db.clean.index, 0); eq(db.pressIndex, 0)
    eq(db.options.vendor, false, "the switches are kept")
    eq(countLog(db, "old line"), 0)
    eq(countLog(db, "results from probe 0.1.0 cleared"), 1)
    for _, t in ipairs(db.trials) do check(not t.id:find("^after%."), "old extra entries are dropped too") end
    c:advance(25)
    eq(db.situations[KEY_AUTO].passes, 1)
    -- The same version again: nothing is cleared.
    local c2 = new({ saved = saved })
    eq(saved.situations[KEY_AUTO].passes, 1)
    eq(countLog(saved, "cleared"), 1)
    noErrors(c2)
end)

test("Stop ends the clean series; Next skips a trial waiting for a vendor", function()
    local saved = {}
    local c, P = new({ saved = saved })
    local n = #P.cleanList
    saved.clean.running, saved.clean.index = true, n - 1
    c, P = new({ saved = saved })
    c:advance(5)
    check(P.status:find("open a vendor", 1, true), "waiting for a vendor")
    c:click(button(c, "PocketProbeNextButton"))
    eq(saved.clean.index, n)
    eq(c.reloads, 1)
    c, P = new({ saved = saved })
    c:advance(5)
    eq(saved.clean.running, false)
    eq(P.status, "clean trials done")

    saved.clean.running, saved.clean.index = true, 2
    c, P = new({ saved = saved })
    c:click(button(c, "PocketProbeStopButton"))
    eq(saved.clean.running, false)
    c:advance(10)
    eq(saved.clean.index, 2, "no clean trial after Stop")
    noErrors(c)
end)

test("vendor trials run only with a vendor open and the switch on", function()
    local c, P, db = new({ setup = function(cl)
        cl.world.merchant.canRepair, cl.world.merchant.repairCost = true, 300
    end })
    c:advance(25)
    eq(#c:callsTo("C_Container.UseContainerItem"), 0)
    -- Switch off: a vendor changes nothing.
    openPanel(c)
    local switch = button(c, "PocketProbeVendorButton")
    c:click(switch)
    eq(db.options.vendor, false)
    eq(switch.ppLabel:GetText(), "Vendor: Off")
    eq(showTrial(c, P, "vendor.sell1").ppRun.ppDisabled, true, "vendor Run is dimmed while Vendor is off")
    c:openMerchant(); c:advance(10); c:closeMerchant()
    eq(#c:callsTo("C_Container.UseContainerItem"), 0)
    eq(c.sellAllCalls, nil)
    eq(#c:callsTo("RepairAllItems"), 0)
    check(not db.results["vendor.sell1"], "vendor trial ran with the switch off")
    -- Switch on.
    c:click(switch)
    eq(switch.ppLabel:GetText(), "Vendor: On")
    -- Run with no vendor open says so and tries nothing.
    c:click(showTrial(c, P, "vendor.sell1").ppRun)
    eq(P.status, "open a vendor first")
    c:click(button(c, "PocketProbeCloseButton"))
    c:openMerchant()
    c:advance(0.5)
    local sold = c:callsTo("C_Container.UseContainerItem")
    eq(#sold, 1)
    eq(sold[1].args[1], 0); eq(sold[1].args[2], 2, "the cheapest grey item goes first")
    check(not cell(db, "vendor.sell1", KEY_AUTO), "the result waits a second")
    c:advance(10)
    noErrors(c)
    eq(cell(db, "vendor.sell1", KEY_AUTO), "allowed")
    eq(cell(db, "vendor.sellall", KEY_AUTO), "allowed")
    eq(cell(db, "vendor.repair", KEY_AUTO), "allowed")
    eq(c.sellAllCalls, 1)
    eq(#c:callsTo("RepairAllItems"), 1)
    eq(c:callsTo("RepairAllItems")[1].args[1], false, "never the guild's money")
    check(c.world.bags[0][3], "the white item is kept")
    eq(c.world.merchant.repairCost, 0)
    c:closeMerchant()
    -- A second visit in the same situation tries nothing again.
    c.world.bags[0][5] = { itemID = 105, quality = 0, price = 7, count = 1, name = "Wolf Pelt" }
    c:openMerchant(); c:advance(10)
    eq(#c:callsTo("C_Container.UseContainerItem"), 1)
    -- Run all safe with the vendor open does.
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton")); c:advance(40)
    eq(#c:callsTo("C_Container.UseContainerItem"), 2)
    eq(cell(db, "vendor.sell1", KEY_PRESS), "allowed")
    noErrors(c)
end)

test("a refused sale is 'forbidden' or 'no effect'; nothing to sell tries nothing", function()
    local c, P, db = new({ setup = function(cl)
        cl.world.forbidUse = function() cl:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", "UseContainerItem()") end
        cl.world.sellAllJunk = false
    end })
    c:advance(25)
    c:openMerchant(); c:advance(10)
    eq(cell(db, "vendor.sell1", KEY_AUTO), "forbidden")
    eq(detail(db, "vendor.sell1").func, "UseContainerItem()")
    check(not db.results["vendor.sellall"], "sell-all is off on this client: not called")
    eq(c.sellAllCalls, nil)
    check(not db.results["vendor.repair"], "nothing damaged: not called")
    eq(#c:callsTo("RepairAllItems"), 0)

    local c2, _, db2 = new({ setup = function(cl)
        cl.world.forbidUse = function() end            -- the call does nothing
    end })
    c2:advance(25); c2:openMerchant(); c2:advance(10)
    eq(cell(db2, "vendor.sell1", KEY_AUTO), "no effect")

    local c3, _, db3 = new({ setup = function(cl) cl.world.bags[0] = { [3] = cl.world.bags[0][3] } end })
    c3:advance(25); c3:openMerchant(); c3:advance(10)
    eq(#c3:callsTo("C_Container.UseContainerItem"), 0)
    check(not db3.results["vendor.sell1"], "no junk: no result")
    noErrors(c3)
end)

test("a whisper's payload is classed, once per situation, with no text kept", function()
    local c, P, db = new()
    c:advance(25)
    check(not db.results["val.whisper"], "no whisper yet")
    c:whisperIn(WHISPERER .. "-Camelot", "psst hello")
    eq(cell(db, "val.whisper", KEY_AUTO), "readable")
    local text = "psst hello again"
    c.world.secrets[text] = true
    c:whisperIn(WHISPERER .. "-Camelot", text)
    eq(cell(db, "val.whisper", KEY_AUTO), "readable", "one per situation per session")
    c:enterCombat()
    c:whisperIn(WHISPERER .. "-Camelot", text)
    c:advance(1)
    eq(cell(db, "val.whisper", KEY_FIGHT), "secret")
    check(detail(db, "val.whisper").message:find("1=secret 2=readable", 1, true), "classes by position")
    noErrors(c)
end)

test("secret values are classed 'secret' and never compared", function()
    local c, P, db = new({ setup = function(cl)
        cl.world.secrets[PLAYER] = true
        cl.world.money = 123456
        cl.world.secrets[123456] = true
        cl.world.cvars.combinedBags = "1"
        cl.world.secrets["1"] = true
    end })
    c:advance(25)
    noErrors(c)
    eq(cell(db, "val.name.player", KEY_AUTO), "secret")
    eq(detail(db, "val.name.player").message, "name=secret")
    eq(cell(db, "val.money", KEY_AUTO), "secret")
    eq(cell(db, "cvar.write", KEY_AUTO), "no effect")
    eq(#c:callsTo("C_CVar.SetCVar"), 0, "a secret is never passed to SetCVar")
end)

test("nothing from the game world is saved", function()
    local saved = {}
    local c, P, db = new({ saved = saved, setup = function(cl)
        cl.world.merchant.canRepair, cl.world.merchant.repairCost = true, 300
        cl.world.focusFrame = cl.env.WorldMapFrame
        rawset(cl.env.C_Container, "SortBags", function() error("could not sort for " .. "someone") end)
    end })
    c:advance(25)
    c:whisperIn(WHISPERER .. "-Camelot", "psst hello")
    -- Another addon's error carries world text in its message and its locals.
    c:otherError("SomeAddon", "Broken Fang: attempt to index a nil value")
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton")); c:advance(40)
    c:click(button(c, "PocketProbeRiskyButton"))
    c:click(showTrial(c, P, "err.chain").ppRun); c:advance(3)
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    c:click(showTrial(c, P, "gfx.icons").ppAnswer[1])
    c:click(button(c, "PocketProbeCloseButton"))
    c:enterCombat(); c:advance(25)
    c:whisperIn(WHISPERER .. "-Camelot", "psst hello")
    c:leaveCombat(); c:advance(5)
    c:openMerchant(); c:advance(10); c:closeMerchant()
    noErrors(c)
    check(#saved.details > 0 and #saved.log > 50, "something was recorded")
    local text = table.concat(dump(saved), "\n")
    for _, word in ipairs(WORLD_TEXT) do
        check(not text:find(word, 1, true), "the saved table contains \"" .. word .. "\"")
    end
    -- Values read (money, position, item ids) are not in it either.
    for _, v in ipairs(dump(saved.results)) do
        check(not tonumber(v), "a number in the results: " .. v)
    end
    for _, d in ipairs(saved.details) do
        for k in pairs(d) do
            check(({ trial = 1, situation = 1, result = 1, func = 1, message = 1, stack = 1, focus = 1, at = 1, inPress = 1 })[k],
                "unknown detail field " .. tostring(k))
        end
    end
end)

test("details stop at 400 and the log at 2000", function()
    local saved = { details = {}, log = {} }
    for i = 1, 400 do saved.details[i] = { trial = "old", situation = "old", result = "blocked", at = "old " .. i } end
    for i = 1, 2000 do saved.log[i] = "00:00:00 old " .. i end
    local c, P, db = new({ saved = saved })
    c:advance(25)
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton")); c:advance(40)
    noErrors(c)
    eq(#db.details, 400)
    eq(db.details[400].trial, "text.line", "newest last (probe 0.11.0: the last value in Survey.lua)")
    check(db.details[1].at ~= "old 1", "oldest dropped")
    check(#db.log <= 2000, "log has " .. #db.log .. " lines")
    check(#db.log >= 1700, "the log drops its oldest lines in blocks, not everything")
    check(db.log[#db.log]:find("pass done", 1, true), "newest log line last")
end)

test("the probe's frames are made at load and nothing ticks", function()
    local c, P, db = new()
    local atLoad = #c:frames()
    for _, name in ipairs({ "PocketProbeButton", "PocketProbeStopButton", "PocketProbeNextButton" }) do
        local b = button(c, name)
        local st = c._state(b)
        eq(st.strata, "HIGH", name .. " strata")
        eq(st.parent, c.UIParent, name .. " parent")
        check(b:GetHeight() >= 40, name .. " is big enough for a finger")
        check(not b:IsProtected(), name .. " is a plain frame")
    end
    local panel = button(c, "PocketProbePanel")
    eq(c._state(panel).strata, "DIALOG")
    for _, name in ipairs({ "PocketProbeRunAllButton", "PocketProbeFightButton", "PocketProbeCleanButton", "PocketProbeRiskyButton",
        "PocketProbeVendorButton", "PocketProbeAutoButton", "PocketProbeSaveButton", "PocketProbeCloseButton" }) do
        eq(c._state(button(c, name)).parent, panel, name .. " is on the panel")
        check(not button(c, name):IsProtected(), name .. " is a plain frame")
    end
    check(not button(c, "PocketProbeNextButton"):IsShown(), "Next is hidden")
    -- Probe 0.5.0: the big message and the sweep squares are made at load too, hidden.
    for _, name in ipairs({ "PocketProbeBigMessage", "PocketProbeSweep" }) do
        local f = button(c, name)
        check(not f:IsShown(), name .. " is hidden at load")
        eq(c._state(f).type, "Frame", name .. " is a plain frame, not a button")
        check(c._state(f).mouse ~= true, name .. " takes no clicks")
        check(not c._state(f).bindings, name .. " takes no keys")
    end
    eq(#c.cooldowns, 3, "the two sweep frames and the buff box's cooldown are made at load")
    openPanel(c)
    c:advance(25)
    c:enterCombat(); c:advance(25)
    c:leaveCombat(); c:click(button(c, "PocketProbeCloseButton")); openPanel(c); c:advance(2)
    -- Only the trial buttons were added: three under Blizzard windows and one
    -- under our own window per pass.
    eq(#c:frames() - atLoad, 5)
    eq(c.stats.addonOnUpdate, 0, "no OnUpdate")
    for _, rec in ipairs(c:frames()) do check(not rec.scripts.OnUpdate, "a frame has an OnUpdate script") end
    local _, _, top = c._rect(button(c, "PocketProbeButton"))
    check(top > 700, "Probe sits at the top of the screen")
    eq(button(c, "PocketProbeSaveButton").ppLabel:GetText(), "Save (reloads)")
    c:click(button(c, "PocketProbeSaveButton"))
    eq(c.reloads, 1, "Save reloads from the tap")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- The panel (0.3.0)
---------------------------------------------------------------------------

-- The labels of the tabs on show, in order.
local function tabLabels(P)
    local out = {}
    for _, t in ipairs(P.panelTabs) do
        if t:IsShown() then out[#out + 1] = t.ppName:GetText() end
    end
    return out
end

test("the panel: Settings-sized, area tabs with counts, no scroll bar (big areas split)", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local panel = button(c, "PocketProbePanel")
    check(not panel:IsShown(), "closed at login")
    openPanel(c)
    -- Settings.lua PanelSize: min(screenW*0.96, Px(1180)) x screenH*0.92 (UIParent is 768 units tall here).
    local uiW, uiH = c.UIParent:GetWidth(), c.UIParent:GetHeight()
    local px = 768 / 720
    check(math.abs(panel:GetWidth() - math.min(uiW * 0.96, 1180 * px)) < 0.01, "width " .. panel:GetWidth())
    check(math.abs(panel:GetHeight() - uiH * 0.92) < 0.01, "height " .. panel:GetHeight())
    local titleText
    for _, rec in ipairs(c:frames()) do
        if rec.frame == panel then
            for _, region in ipairs(rec.regions or {}) do
                if region.GetText and region:GetText() == "Pocket Probe 0.12.0" then titleText = true end
            end
        end
    end
    check(titleText, "titled Pocket Probe 0.12.0")
    local labels = tabLabels(P)
    eq(labels[1], "Errors"); eq(labels[2], "Graphics")
    local joined = table.concat(labels, "|")
    for _, area in ipairs({ "Our own windows", "Chat box", "Bags and vendor", "Controller and layout" }) do
        check(joined:find(area, 1, true), "no tab for " .. area .. ": " .. joined)
    end
    -- More trials than fit: two tabs, never a scroll bar.
    local m = P.panelSizes
    check(m.rowsFit >= 4 and m.rowsFit <= 12, "rows that fit: " .. m.rowsFit)
    check(joined:find("Values 1|Values 2", 1, true), "Values is split in two: " .. joined)
    check(joined:find("Blizzard windows 1|Blizzard windows 2", 1, true), "Blizzard windows is split in two: " .. joined)
    local shown, total = 0, 0
    for _, page in ipairs(P.BuildPages(m.rowsFit)) do
        check(#page.entries <= m.rowsFit, page.label .. " has more rows than fit")
        total = total + #page.entries
    end
    -- Every trial, and the two rows of probe 0.7.0 (Watch my next fights, Clear saved results).
    local rowless = 0
    for _, t in ipairs(db.trials) do if P.trialById[t.id] and P.trialById[t.id].noRow then rowless = rowless + 1 end end
    -- Probe 0.10.0: also the Experimental trials (15 in probe 0.10.3, 14 since 0.10.4) and the two snapshots (the tabs are full).
    -- Probe 0.11.0: also the survey, the eight trials for open questions and the six situation trials.
    eq(rowless, 37 + 12, "the six buff trials, the 14 Experimental trials, the two snapshots, the fifteen of probe 0.11.0 and the twelve of probe 0.12.0 have no row")
    eq(total, #db.trials + 3 - rowless, "every other trial is on a tab (+3: the two rows of probe 0.7.0 and the New row of probe 0.12.0)")
    for _, rec in ipairs(c:frames()) do
        check(rec.type ~= "ScrollFrame" or not rec.addonFile or not rec.addonFile:find("Panel", 1, true), "the panel made a scroll frame")
    end
    -- Every row and the tabs fit inside the panel.
    local _, _, panelTop, panelBottom = c._rect(panel)
    for _, r in ipairs(P.panelRows) do
        if r:IsShown() then
            local _, _, top, bottom = c._rect(r)
            check(top <= panelTop + 0.01 and bottom >= panelBottom - 0.01, "a row is outside the panel")
        end
    end
    for _, t in ipairs(P.panelTabs) do
        if t:IsShown() then
            local _, _, _, bottom = c._rect(t)
            local _, _, footTop = c._rect(button(c, "PocketProbeRunAllButton"))
            check(bottom > footTop, "a tab reaches into the footer")
        end
    end
    -- Counts: "N / M run", and a row's chip after Run.
    eq(P.panelTabs[1].ppCount:GetText(), "0 / 7 run")
    local row = showTrial(c, P, "err.handler")
    eq(row.ppChipText:GetText(), "Not run")
    c:click(row.ppRun)
    eq(row.ppChipText:GetText(), "function")
    eq(P.panelTabs[1].ppCount:GetText(), "1 / 7 run")
    -- Tapping a row shows its details in one line under the list.
    c:click(row)
    local detailsText
    for _, rec in ipairs(c:frames()) do
        if rec.frame == panel then
            for _, region in ipairs(rec.regions or {}) do
                local t = region.GetText and region:GetText()
                if type(t) == "string" and t:find("Details:", 1, true) then detailsText = t end
            end
        end
    end
    check(detailsText and detailsText:find("geterrorhandler function", 1, true), "details: " .. tostring(detailsText))
    -- Close and /probe.
    c:click(button(c, "PocketProbeCloseButton"))
    check(not panel:IsShown(), "Close closes")
    noErrors(c)
end)

test("at 1280x720 and Medium: at most 12 tabs (compact, one line each), each at least 0.7 of a button tall, no page scrolls", function()
    local c, P, db = new({ auto = false })
    openPanel(c)
    local m = P.panelSizes
    local shown = {}
    for _, t in ipairs(P.panelTabs) do
        if t:IsShown() then
            shown[#shown + 1] = t
            -- Probe 0.9.0: twelve tabs (the two "Game calls" ones), so they are one line each.
            check(t:GetHeight() >= 0.7 * m.button - 0.01,
                t.ppName:GetText() .. " is " .. t:GetHeight() .. " tall, button " .. m.button)
            eq((t.ppCount:GetPoint(1)), "RIGHT", t.ppName:GetText() .. ": the count sits right of the name, on one line")
        end
    end
    check(#shown <= 12, #shown .. " tabs: " .. table.concat(tabLabels(P), "|"))
    eq(table.concat(tabLabels(P), "|"), "Errors|Graphics|Game calls 1|Game calls 2|Our own windows|Blizzard windows 1|Blizzard windows 2|"
        .. "Chat box|Bags and vendor|Controller and layout|Values 1|Values 2")
    for _, page in ipairs(P.BuildPages(m.rowsFit)) do
        check(#page.entries <= m.rowsFit, page.label .. " has more rows than fit")
    end
    -- Every row of every page lies inside the list area (above the Details line).
    local _, _, panelTop = c._rect(button(c, "PocketProbePanel"))
    for _, t in ipairs(shown) do
        c:click(t)
        for _, r in ipairs(P.panelRows) do
            if r:IsShown() then
                local _, _, top, bottom = c._rect(r)
                check(top <= panelTop + 0.01, "a row above the panel")
                check(panelTop - bottom <= m.cy + m.listH + 0.01, t.ppName:GetText() .. ": a row reaches below the list")
            end
        end
    end
    noErrors(c)
end)

test("the d-pad drives the panel; its keys are given back on close and in a fight", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local panel = button(c, "PocketProbePanel")
    local function bound()
        return c._state(panel).bindings
    end
    check(not bound(), "no keys taken while closed")
    openPanel(c)
    local keys = bound()
    check(keys, "keys taken while open")
    for _, key in ipairs({ "PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PAD1", "PAD2" }) do
        eq(keys[key], "PocketProbeNavButton", key)
    end
    -- The first press puts the highlight on the tabs; Down moves to Graphics.
    pad(c, "DOWN")
    eq(P.Nav.zone, "tabs")
    pad(c, "DOWN")
    local graphics = P.panelRows[1].ppEntry
    eq(graphics and graphics.id, "gfx.read", "Down selects the next tab")
    -- Right: the first row, then its Run; A runs it.
    pad(c, "RIGHT")
    eq(P.Nav.zone, "rows")
    pad(c, "RIGHT")
    eq(P.Nav.Target(), P.panelRows[1].ppRun)
    pad(c, "A")
    eq(cell(db, "gfx.read", KEY_PRESS), "sparkle 0 · outline 2")
    -- Down along the rows, past the last one to the footer; Left / Right along it.
    for _ = 1, 10 do pad(c, "DOWN") end
    eq(P.Nav.zone, "footer")
    pad(c, "RIGHT")
    eq(P.Nav.Target(), button(c, "PocketProbeFightButton"), "Fight tests is the second footer button")
    pad(c, "RIGHT"); pad(c, "RIGHT")
    eq(P.Nav.Target(), button(c, "PocketProbeRiskyButton"))
    pad(c, "A")
    eq(db.options.risky, true, "A pressed Risky")
    pad(c, "UP")
    eq(P.Nav.zone, "rows")
    pad(c, "LEFT"); pad(c, "LEFT")
    eq(P.Nav.zone, "tabs")
    -- A release with no press seen is not ours.
    c:script(button(c, "PocketProbeNavButton"), "OnClick", "B", false)
    check(panel:IsShown(), "a lone release closed the panel")
    -- A fight: the keys go back; after it they are taken again.
    c:enterCombat()
    check(not bound(), "keys given back in a fight")
    c:leaveCombat()
    check(bound(), "keys taken again after the fight")
    -- B closes and gives them back.
    pad(c, "B")
    check(not panel:IsShown(), "B closes")
    check(not bound(), "keys given back on close")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Area Errors
---------------------------------------------------------------------------

test("Errors: handler, box, hook, others' errors by source, blocked actions of others", function()
    local c, P, db = new({ auto = false, setup = function(cl) cl.world.addons = { BugSack = true } end })
    c:advance(5)
    -- Before any trial: other addons' errors and blocks are counted from load.
    c:otherError("SomeAddon", "Kill Ten Rats: attempt to call a nil value")
    c:otherError("SomeAddon", "Kill Ten Rats: attempt to call a nil value")
    c:otherError("Blizzard_QuestLog", "Elwynn: bad argument")
    c:fire("ADDON_ACTION_BLOCKED", "SomeAddon", "CastSpellByName()")
    c:fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "UseAction()")
    c:fire("LUA_WARNING", "a warning")
    local function run(id)
        local row = showTrial(c, P, id)
        c:click(row.ppRun)
        return row
    end
    run("err.handler")
    eq(cell(db, "err.handler", KEY_PRESS), "function")
    check(db.last["err.handler"].message:find("error addons loaded: BugSack", 1, true), "BugSack noticed")
    run("err.box")
    eq(cell(db, "err.box", KEY_PRESS), "readable")
    check(db.last["err.box"].message:find("entries in the box 3", 1, true), db.last["err.box"].message)
    run("err.hook")
    check(not cell(db, "err.hook", KEY_PRESS), "the hook trial waits a second")
    c:advance(1.5)
    eq(cell(db, "err.hook", KEY_PRESS), "allowed")
    local msg = db.last["err.hook"].message
    check(msg:find("message readable; stack readable; box shown yes", 1, true), msg)
    run("err.others")
    eq(cell(db, "err.others", KEY_PRESS), "3 (SomeAddon 2, Blizzard 1)")
    msg = db.last["err.others"].message
    check(msg:find("warnings (LUA_WARNING) 1", 1, true), msg)
    check(msg:find("the probe's own 1", 1, true), msg)
    run("err.blocked")
    eq(cell(db, "err.blocked", KEY_PRESS), "2 seen")
    check(db.last["err.blocked"].message:find("OtherAddon 1, SomeAddon 1", 1, true), db.last["err.blocked"].message)
    -- Run again: the cell keeps the newest count only.
    c:otherError("SomeAddon", "again")
    run("err.others")
    eq(cell(db, "err.others", KEY_PRESS), "4 (SomeAddon 3, Blizzard 1)")
    -- Others' error text and the locals are never kept.
    local text = table.concat(dump(db), "\n")
    for _, word in ipairs({ "Kill Ten Rats", "Elwynn", "secret locals", "attempt to call" }) do
        check(not text:find(word, 1, true), "the saved table holds \"" .. word .. "\"")
    end
    noErrors(c)
end)

test("Errors: hiding the box, and a chained handler (risky); both put things back", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local handlerBefore = c.env.geterrorhandler()
    local row = showTrial(c, P, "err.hide")
    c:click(row.ppRun)
    eq(c.world.cvars.scriptErrors, "0", "set to 0 for the test")
    c:advance(1.5)
    eq(cell(db, "err.hide", KEY_PRESS), "allowed")
    local msg = db.last["err.hide"].message
    check(msg:find("value 1, default 0, isSecure yes, isReadOnly no, locked no", 1, true), msg)
    check(msg:find("written back unchanged: ok", 1, true), msg)
    check(msg:find("box shown no", 1, true), msg)
    eq(c.world.cvars.scriptErrors, "1", "the old value is put back")
    eq(c.errorBox.shown, false)
    -- A box left open is closed first, so the test still tells.
    c.errorBox.shown = true
    c:click(showTrial(c, P, "err.hide").ppRun); c:advance(1.5)
    eq(db.last["err.hide"].result, "allowed", "the open box was closed before the test")
    eq(c.errorBox.shown, false)
    -- A box that will not close: "can't tell", never Allowed.
    c.errorBox.shown, c.errorBox.stuck = true, true
    c:click(showTrial(c, P, "err.hide").ppRun); c:advance(1.5)
    eq(db.last["err.hide"].result, "can't tell")
    eq(cell(db, "err.hide", KEY_PRESS), "allowed / can't tell")
    check(db.last["err.hide"].message:find("still open after closing it", 1, true), db.last["err.hide"].message)
    eq(showTrial(c, P, "err.hide").ppChipText:GetText(), "Can't tell")
    eq(c.world.cvars.scriptErrors, "1", "put back")
    c.errorBox.shown, c.errorBox.stuck = false, nil
    -- scriptErrors already 0: "can't tell", and nothing is written.
    c.world.cvars.scriptErrors = "0"
    local writes = #c:callsTo("C_CVar.SetCVar")
    c:click(showTrial(c, P, "err.hide").ppRun)
    eq(db.last["err.hide"].result, "can't tell")
    check(db.last["err.hide"].message:find("already 0", 1, true), db.last["err.hide"].message)
    eq(#c:callsTo("C_CVar.SetCVar"), writes, "nothing written")
    eq(c.world.cvars.scriptErrors, "0")
    c.world.cvars.scriptErrors = "1"
    -- The chained handler is risky: inert until Risky is on.
    row = showTrial(c, P, "err.chain")
    eq(row.ppRun.ppDisabled, true)
    c:click(button(c, "PocketProbeRiskyButton"))
    row = showTrial(c, P, "err.chain")
    c:click(row.ppRun)
    check(c.env.geterrorhandler() ~= handlerBefore, "our handler is on during the trial")
    c:advance(1.5)
    eq(cell(db, "err.chain", KEY_PRESS), "allowed")
    check(db.last["err.chain"].message:find("our handler saw the test error yes; Blizzard's box still got it yes", 1, true),
        db.last["err.chain"].message)
    eq(c.env.geterrorhandler(), handlerBefore, "the old handler is put back")
    noErrors(c)
end)

test("Errors: no error box on this client is 'missing', not a Lua error", function()
    local c, P, db = new({ auto = false, setup = function(cl) rawset(cl.env, "ScriptErrorsFrame", nil) end })
    c:advance(5)
    for _, id in ipairs({ "err.box", "err.hook", "err.others" }) do
        c:click(showTrial(c, P, id).ppRun)
    end
    eq(cell(db, "err.box", KEY_PRESS), "missing")
    eq(cell(db, "err.hook", KEY_PRESS), "missing")
    eq(cell(db, "err.others", KEY_PRESS), "no listener")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Area Graphics
---------------------------------------------------------------------------

test("Graphics: read, write (put back) and the setting names", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:click(showTrial(c, P, "gfx.read").ppRun)
    eq(cell(db, "gfx.read", KEY_PRESS), "sparkle 0 · outline 2")
    local msg = db.last["gfx.read"].message
    check(msg:find("IsOutlineModeSupported true", 1, true), msg)
    check(msg:find("IsSpellVisualDensitySystemSupported false", 1, true), msg)
    check(msg:find("graphicsOutlineMode 2 (default 0)", 1, true), msg)
    check(msg:find("OutlineEngineMode not on this client", 1, true), msg)
    check(msg:find("SoftTargetInteract 1 (default 0)", 1, true), msg)
    c:click(showTrial(c, P, "gfx.write").ppRun)
    eq(cell(db, "gfx.write", KEY_PRESS), "allowed")
    check(db.last["gfx.write"].message:find("set to 1, read back 1", 1, true), db.last["gfx.write"].message)
    eq(c.world.cvars.outlineModeShowLootEffectWhenDisabled, "0", "the old value is put back")
    c:click(showTrial(c, P, "gfx.names").ppRun)
    eq(cell(db, "gfx.names", KEY_PRESS), "4 found")
    eq(db.last["gfx.names"].message, "graphicsOutlineMode, lootUnderMouse, outlineModeShowLootEffectWhenDisabled, spellClutter")
    -- A client without the sparkle setting.
    local c2, P2, db2 = new({ auto = false, setup = function(cl) cl.world.cvars.outlineModeShowLootEffectWhenDisabled = nil end })
    c2:click(showTrial(c2, P2, "gfx.write").ppRun)
    eq(cell(db2, "gfx.write", KEY_PRESS), "missing")
    noErrors(c); noErrors(c2)
end)

test("Graphics, guided: Outlines off waits for a full restart, asks, then puts the old values back", function()
    local saved = { options = { auto = false } }
    local c, P = new({ saved = saved })
    c:advance(5)
    local row = showTrial(c, P, "gfx.outlines")
    eq(row.ppRun.ppLabel:GetText(), "Start")
    eq(row.ppChipText:GetText(), "Not run")
    c:click(row.ppRun)
    eq(c.world.cvars.graphicsOutlineMode, "0"); eq(c.world.cvars.raidGraphicsOutlineMode, "0")
    eq(c.world.cvars.outlineModeShowLootEffectWhenDisabled, "1")
    local g = saved.guided["gfx.outlines"]
    eq(g.stage, "restart")
    eq(g.old.graphicsOutlineMode, "2"); eq(g.old.outlineModeShowLootEffectWhenDisabled, "0")
    row = showTrial(c, P, "gfx.outlines")
    eq(row.ppChipText:GetText(), "Restart the game")
    eq(row.ppRun.ppLabel:GetText(), "Cancel", "Cancel in place of Start while it waits")
    eq(row.ppRun.ppDisabled, false)
    check(not row.ppAnswer[1]:IsShown(), "no answers before the restart")
    check(P.status:find("Close the game app completely and open it again", 1, true), "status: " .. tostring(P.status))
    check(P.status:find("logging out to character select", 1, true), "says logging out is not enough")
    check(P.status:find("Outlines off is waiting for a game restart, or Cancel", 1, true), "status: " .. tostring(P.status))
    -- A reload is not a restart, and logging out keeps a trial that needs one.
    c:fire("PLAYER_LOGOUT")
    c:fire("PLAYER_ENTERING_WORLD", false, true)
    eq(saved.guided["gfx.outlines"].stage, "restart")
    eq(c.world.cvars.graphicsOutlineMode, "0", "kept across the logout")
    -- A full restart: a new session whose login is the first.
    local c2, P2 = new({ saved = saved, setup = function(cl)
        cl.world.cvars.graphicsOutlineMode, cl.world.cvars.raidGraphicsOutlineMode = "0", "0"
        cl.world.cvars.outlineModeShowLootEffectWhenDisabled = "1"
    end })
    eq(saved.guided["gfx.outlines"].stage, "ask")
    check(P2.status:find("Outlines off is waiting: answer or Cancel", 1, true), "status: " .. tostring(P2.status))
    row = showTrial(c2, P2, "gfx.outlines")
    check(row.ppAnswer[1]:IsShown() and row.ppAnswer[2]:IsShown(), "the two answers show")
    check(not row.ppChip:IsShown(), "in place of the chip")
    eq(row.ppRun.ppLabel:GetText(), "Cancel")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Sparkles seen"); eq(row.ppAnswer[2].ppLabel:GetText(), "No sparkles")
    c2:click(row.ppAnswer[2])
    eq(cell(saved, "gfx.outlines", KEY_PRESS), "no sparkles")
    eq(saved.guided["gfx.outlines"], nil)
    eq(c2.world.cvars.graphicsOutlineMode, "2"); eq(c2.world.cvars.raidGraphicsOutlineMode, "2")
    eq(c2.world.cvars.outlineModeShowLootEffectWhenDisabled, "0")
    check(saved.last["gfx.outlines"].message:find("old values put back", 1, true), saved.last["gfx.outlines"].message)
    check(not P2.status:find("waiting", 1, true), "the status no longer says it waits")
    row = showTrial(c2, P2, "gfx.outlines")
    eq(row.ppChipText:GetText(), "no sparkles")
    noErrors(c); noErrors(c2)
end)

test("Graphics, guided: Interact icons asks at once, notes and sets the icon settings, puts them back", function()
    local saved = { options = { auto = false } }
    local c, P = new({ saved = saved, setup = function(cl)
        cl.world.cvars.SoftTargetIconInteract, cl.world.cvars.SoftTargetIconGameObject = "0", "1"
        cl.world.cvars.SoftTargetIconEnemy = "0"
    end })
    c:advance(5)
    c:click(showTrial(c, P, "gfx.read").ppRun)
    local msg = saved.last["gfx.read"].message
    for _, part in ipairs({ "SoftTargetIconInteract 0", "SoftTargetIconGameObject 1", "SoftTargetIconEnemy 0" }) do
        check(msg:find(part, 1, true), "gfx.read notes " .. part .. ": " .. msg)
    end
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    eq(c.world.cvars.SoftTargetLowPriorityIcons, "1")
    eq(c.world.cvars.SoftTargetIconInteract, "1", "0 is set to 1 for the trial")
    eq(c.world.cvars.SoftTargetIconGameObject, "1")
    local g = saved.guided["gfx.icons"]
    eq(g.stage, "ask")
    eq(g.old.SoftTargetIconInteract, "0"); eq(g.old.SoftTargetIconGameObject, nil, "a 1 is left alone")
    check(g.notes:find("SoftTargetIconInteract 0 -> 1", 1, true), g.notes)
    check(g.notes:find("SoftTargetIconGameObject 1", 1, true) and g.notes:find("SoftTargetIconEnemy 0", 1, true), g.notes)
    local row = showTrial(c, P, "gfx.icons")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Icon seen")
    c:click(row.ppAnswer[1])
    eq(cell(saved, "gfx.icons", KEY_PRESS), "icon seen")
    check(saved.last["gfx.icons"].message:find("SoftTargetIconEnemy 0", 1, true), "the answer keeps the notes")
    eq(c.world.cvars.SoftTargetLowPriorityIcons, "0", "put back")
    eq(c.world.cvars.SoftTargetIconInteract, "0", "put back")
    noErrors(c)
end)

test("Guided: Cancel, Stop and logging out put the old values back", function()
    local saved = { options = { auto = false } }
    local c, P = new({ saved = saved })
    c:advance(5)
    -- Cancel while waiting for the restart.
    c:click(showTrial(c, P, "gfx.outlines").ppRun)
    c:click(showTrial(c, P, "gfx.outlines").ppRun)
    eq(saved.guided["gfx.outlines"], nil)
    eq(c.world.cvars.graphicsOutlineMode, "2"); eq(c.world.cvars.outlineModeShowLootEffectWhenDisabled, "0")
    eq(countLog(saved, "gfx.outlines: cancelled"), 1)
    eq(showTrial(c, P, "gfx.outlines").ppRun.ppLabel:GetText(), "Start")
    -- Cancel while asking.
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    eq(saved.guided["gfx.icons"], nil); eq(c.world.cvars.SoftTargetLowPriorityIcons, "0")
    check(not saved.results["gfx.icons"], "a cancelled trial has no answer")
    -- Stop and /probe stop call off every waiting trial.
    c:click(showTrial(c, P, "gfx.outlines").ppRun)
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    c.env.SlashCmdList.POCKETPROBE("stop")
    eq(next(saved.guided), nil)
    eq(c.world.cvars.graphicsOutlineMode, "2"); eq(c.world.cvars.SoftTargetLowPriorityIcons, "0")
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    P.Stop()
    eq(next(saved.guided), nil)
    -- Logging out (or reloading) puts back a trial that needs no restart.
    c:click(showTrial(c, P, "gfx.icons").ppRun)
    eq(c.world.cvars.SoftTargetLowPriorityIcons, "1")
    c:fire("PLAYER_LOGOUT")
    eq(saved.guided["gfx.icons"], nil)
    eq(c.world.cvars.SoftTargetLowPriorityIcons, "0")
    eq(countLog(saved, "gfx.icons: put back at logout"), 1)
    noErrors(c)
end)

test("Guided: an answer whose put-back fails keeps what failed; Cancel retries", function()
    local saved = { options = { auto = false } }
    local c, P = new({ saved = saved })
    c:advance(5)
    c:click(showTrial(c, P, "gfx.outlines").ppRun)
    saved.guided["gfx.outlines"].stage = "ask"
    -- The game refuses one of the writes back.
    local set = c.env.C_CVar.SetCVar
    rawset(c.env.C_CVar, "SetCVar", function(name, value)
        if name == "raidGraphicsOutlineMode" then return false end
        return set(name, value)
    end)
    c:click(showTrial(c, P, "gfx.outlines").ppAnswer[1])
    eq(cell(saved, "gfx.outlines", KEY_PRESS), "sparkles seen", "the answer is kept")
    local g = saved.guided["gfx.outlines"]
    check(g, "the entry is kept while something is not put back")
    eq(g.stage, "putback")
    eq(g.old.raidGraphicsOutlineMode, "2"); eq(g.old.graphicsOutlineMode, nil, "only what failed is kept")
    eq(c.world.cvars.graphicsOutlineMode, "2")
    check(P.status:find("could not put back raidGraphicsOutlineMode: tap Cancel to retry", 1, true), P.status)
    check(saved.last["gfx.outlines"].message:find("could not put back raidGraphicsOutlineMode", 1, true), "said in the answer")
    local row = showTrial(c, P, "gfx.outlines")
    eq(row.ppChipText:GetText(), "Not put back")
    eq(row.ppRun.ppLabel:GetText(), "Cancel")
    -- Still refused: kept. Then the game takes it.
    c:click(row.ppRun)
    check(saved.guided["gfx.outlines"], "still kept")
    rawset(c.env.C_CVar, "SetCVar", set)
    c:click(showTrial(c, P, "gfx.outlines").ppRun)
    eq(saved.guided["gfx.outlines"], nil)
    eq(c.world.cvars.raidGraphicsOutlineMode, "2")
    noErrors(c)
end)

test("Guided: a trial a later version removed is put back and dropped at load", function()
    local saved = { options = { auto = false }, guided = {
        ["gfx.gone"] = { stage = "ask", old = { graphicsOutlineMode = "3", NoSuchSetting = false } },
        ["gfx.icons"] = { stage = "ask", old = { SoftTargetLowPriorityIcons = "0" } },
    } }
    local c, P = new({ saved = saved, setup = function(cl) cl.world.cvars.graphicsOutlineMode = "0" end })
    eq(saved.guided["gfx.gone"], nil)
    eq(c.world.cvars.graphicsOutlineMode, "3", "its setting is put back")
    check(saved.guided["gfx.icons"], "a trial that still exists is kept")
    eq(countLog(saved, "gfx.gone: no such trial any more; settings put back"), 1)
    noErrors(c)
end)

test("a reload while a trial waits for its check puts it back first", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:click(showTrial(c, P, "err.hide").ppRun)
    eq(c.world.cvars.scriptErrors, "0")
    c:click(button(c, "PocketProbeSaveButton"))
    eq(c.reloads, 1)
    eq(c.world.cvars.scriptErrors, "1", "Save put scriptErrors back before reloading")
    eq(countLog(db, "err.hide: put back before the reload"), 1)
    c:advance(1.5)
    eq(c.world.cvars.scriptErrors, "1", "the check does not undo twice")
    -- Clean run reloads too.
    local c2, P2, db2 = new({ auto = false })
    c2:advance(5)
    c2:click(showTrial(c2, P2, "err.hide").ppRun)
    c2:click(button(c2, "PocketProbeCleanButton"))
    eq(c2.world.cvars.scriptErrors, "1")
    -- And a logout.
    local c3, P3 = new({ auto = false })
    c3:advance(5)
    c3:click(showTrial(c3, P3, "err.hide").ppRun)
    c3:fire("PLAYER_LOGOUT")
    eq(c3.world.cvars.scriptErrors, "1")
    noErrors(c); noErrors(c2); noErrors(c3)
end)

test("Run all safe ends with the two error-box trials, and the box is closed after the hook test", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local list = P.SafeList(false)
    eq(list[#list - 1].id, "err.hook"); eq(list[#list].id, "err.hide")
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton")); c:advance(40)
    eq(cell(db, "err.hook", KEY_PRESS), "allowed")
    check(db.last["err.hook"].message:find("box shown yes", 1, true), "the box showed for the hook test")
    eq(cell(db, "err.hide", KEY_PRESS), "allowed", "the box was closed again, so Hide could tell")
    eq(c.errorBox.shown, false)
    noErrors(c)
end)


---------------------------------------------------------------------------
-- Probe 0.4.0, second round: main bar spells, fading, parking, pictures
---------------------------------------------------------------------------

-- The main bar's top anchor and its first point.
local function topAnchor(c) return c.env.GamepadMainActionBarFrame.PageUnit.TopCenteredAnchor end
local function topPoint(c)
    local point, rel, relPoint, x, y = topAnchor(c):GetPoint(1)
    return point, rel, relPoint, x, y
end

test("bars.spells counts what can be read of the main bar's 8 spells, in and out of a fight", function()
    local c, P, db = new()
    c:advance(30)
    c:enterCombat(); c:advance(30)
    noErrors(c)
    eq(cell(db, "bars.spells", KEY_AUTO), "readable")
    eq(cell(db, "bars.spells", KEY_FIGHT), "readable", "it runs in a fight too")
    local msg = db.last["bars.spells"].message
    for _, part in ipairs({ "buttons 8, with a spell 3", "slot readable 8", "has readable 8", "icon readable 3",
        "cd start readable 3", "cd duration readable 3", "count readable 3", "usable readable 3",
        "issecretvalue on this client" }) do
        check(msg:find(part, 1, true), part .. ": " .. msg)
    end
    check(not msg:find("135274", 1, true), "a texture id was saved")
    check(detail(db, "bars.spells"), "the counts are kept in a detail entry")
end)

test("bars.spells: a secret cooldown makes the result secret; an error and a missing bar are said", function()
    local c, P, db = new({ setup = function(cl) cl.world.secrets[100] = true end })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "bars.spells", KEY_AUTO), "secret")
    local msg = db.last["bars.spells"].message
    check(msg:find("cd start=secret", 1, true), msg)
    check(msg:find("cd start readable 2 secret 1", 1, true), msg)
    check(msg:find("cd duration readable 3", 1, true), msg)
    local c2, P2, db2 = new({ setup = function(cl)
        rawset(cl.env.C_ActionBar, "GetActionTexture", function() error("no texture") end)
    end })
    c2:advance(30)
    noErrors(c2)
    check(db2.last["bars.spells"].message:find("icon error 3", 1, true), db2.last["bars.spells"].message)
    local c3, P3, db3 = new({ setup = function(cl) rawset(cl.env, "GamepadMainActionBarFrame", nil) end })
    c3:advance(30)
    noErrors(c3)
    eq(cell(db3, "bars.spells", KEY_AUTO), "nil")
    check(db3.last["bars.spells"].message:find("the main bar's buttons are not there", 1, true), "said")
end)

---------------------------------------------------------------------------
-- 0.8.0: what a fight leaves readable of the target's and the pet's buffs
---------------------------------------------------------------------------

local AURA_IDS = { "aura.count", "aura.fields", "aura.show", "aura.blizzard" }

-- Stand-in for C_UnitAuras: the target has two buffs, the pet one debuff.
-- GetAuraDataByAuraInstanceID: UnitAuraDocumentation.lua:190;
-- GetUnitAuraInstanceIDs: UnitAuraDocumentation.lua:475;
-- GetAuraDuration: :286 (a duration object); GetAuraApplicationDisplayCount: :128 (text).
-- opts.durations / opts.counts: also offer those two ("refuse": they raise).
local function installAuras(cl, opts)
    opts = opts or {}
    local data = {
        [11] = { icon = 135000, applications = 2, duration = 30, expirationTime = 130 },
        [12] = { icon = 135001, applications = 1, duration = 0, expirationTime = 0 },
        [21] = { icon = 135002, applications = 1, duration = 10, expirationTime = 110 },
    }
    if opts.secretField then cl.world.secrets[135000] = true end
    local api = {
        GetUnitAuraInstanceIDs = function(unit, filter)
            if opts.refuse then error("restricted") end
            if opts.none then return {} end
            if unit == "target" and filter == "HELPFUL" then return { 11, 12 } end
            if unit == "pet" and filter == "HARMFUL" then return { 21 } end
            return {}
        end,
        GetAuraDataByAuraInstanceID = function(unit, id) return data[id] end,
    }
    if opts.durations then
        api.GetAuraDuration = function(unit, id)
            if opts.durations == "refuse" then error("restricted") end
            cl.durationAsked = { unit, id }
            return { duration = true }
        end
    end
    if opts.counts then
        api.GetAuraApplicationDisplayCount = function(unit, id, least)
            if opts.counts == "refuse" then error("restricted") end
            cl.countAsked = { unit, id, least }
            return "2"
        end
    end
    rawset(cl.env, "C_UnitAuras", api)
end

-- A target frame with the game's key path to its aura container, one icon in it.
-- The stand-in has no :GetChildren, :IsIgnoringParentAlpha or :SetIgnoreParentAlpha;
-- the game has (SimpleFrameAPIDocumentation.lua:323, 823, 1364).
local function installTargetAuras(cl, opts)
    opts = opts or {}
    local E = cl.env
    local tf = E.CreateFrame("Frame", "TargetFrame", E.UIParent)
    local content = E.CreateFrame("Frame", nil, tf)
    local ctx = E.CreateFrame("Frame", nil, content)
    local auras = E.CreateFrame("Frame", nil, ctx)
    tf.TargetFrameContent = content
    content.TargetFrameContentContextual = ctx
    ctx.Auras = auras
    auras:SetAlpha(opts.alpha or 1)
    local icon = E.CreateFrame("Button", nil, auras)
    icon.Icon = icon:CreateTexture()
    if opts.childrenRefused then
        rawset(auras, "GetChildren", function() error("forbidden") end)
    else
        rawset(auras, "GetChildren", function() return icon end)
    end
    if opts.alphaRefused then rawset(auras, "GetAlpha", function() error("forbidden") end) end
    local ignoring = false
    cl.ignoreCalls = {}
    rawset(auras, "IsIgnoringParentAlpha", function() return ignoring end)
    if not opts.noSetter then
        rawset(auras, "SetIgnoreParentAlpha", function(_, v)
            cl.ignoreCalls[#cl.ignoreCalls + 1] = v
            if opts.setRefused and v == true then error("SetIgnoreParentAlpha(): forbidden") end
            if opts.putBackRefusedOnce and v == false then
                opts.putBackRefusedOnce = nil
                error("SetIgnoreParentAlpha(): busy")
            end
            ignoring = v
        end)
    end
    rawset(icon, "IsIgnoringParentAlpha", function() return false end)
    cl.tfAlpha = auras
    cl.tfIgnoring = function() return ignoring end
    return auras, icon
end

-- The game's CustomAuraContainerTemplate (Blizzard_CustomAuraContainer.xml:5) on an
-- AuraContainer frame, with AddAuraGroup, GetAuraGroupFrameCount, GetAuraGroupFrame
-- (Blizzard_CustomAuraContainer.lua:286, 348, 335) and SetUnit (Blizzard_AuraContainer.lua:40),
-- and C_XMLUtil.GetTemplateInfo (XMLUtilDocumentation.lua:11). opts.missing: no template;
-- opts.refuseUnit: SetUnit raises.
local function installCustomAuras(cl, opts)
    opts = opts or {}
    local E = cl.env
    rawset(E, "C_XMLUtil", { GetTemplateInfo = function(name)
        if name == "CustomAuraContainerTemplate" and not opts.missing then return { type = "AuraContainer" } end
        return nil
    end })
    local create = E.CreateFrame
    cl.customCalls = {}
    rawset(E, "CreateFrame", function(kind, name, parent, template)
        if kind == "AuraContainer" and template == "CustomAuraContainerTemplate" and not opts.missing then
            local f = create("Frame", name, parent)
            local groups, unit = {}, "none"
            rawset(f, "AddAuraGroup", function(self, key, filter, options)
                cl.customCalls[#cl.customCalls + 1] = "AddAuraGroup " .. key .. " " .. filter .. " " .. tostring(options.maxFrameCount)
                groups[key] = {}
                for i = 1, 10 do groups[key][i] = create("Button", nil, self) groups[key][i]:Hide() end
            end)
            -- SetUnit only marks it for an update (Blizzard_AuraContainer.lua:40-47); the icons
            -- are given out in the template's OnUpdate on a later frame while it is shown
            -- (Blizzard_ManagedAuraContainer.lua:98-106).
            local dirty = false
            rawset(f, "SetUnit", function(self, u)
                if opts.refuseUnit then error("SetUnit(): forbidden") end
                cl.customCalls[#cl.customCalls + 1] = "SetUnit " .. u
                unit, dirty = u, true
            end)
            f:SetScript("OnUpdate", function()
                if not dirty then return end
                dirty = false
                for key, list in pairs(groups) do
                    for i, b in ipairs(list) do if unit == "target" and i <= 2 then b:Show() else b:Hide() end end
                end
            end)
            rawset(f, "GetAuraGroupFrameCount", function(self, key) return groups[key] and #groups[key] or 0 end)
            rawset(f, "GetAuraGroupFrame", function(self, key, i) return groups[key] and groups[key][i] end)
            cl.customContainer = f
            return f
        end
        return create(kind, name, parent, template)
    end)
end

test("aura trials: four value trials in 'Buffs in a fight', for a fight, not risky", function()
    local c, P = new()
    for _, id in ipairs(AURA_IDS) do
        local t = P.trialById[id]
        check(t, id .. " missing")
        eq(t.area, "Buffs in a fight"); eq(t.kind, "value")
        eq(t.fight, true, id .. " fight"); check(not t.risky, id .. " risky")
    end
    -- The one that changes a frame of the game's follows the rules for that: risky, never in a fight.
    local t = P.trialById["aura.ignore"]
    check(t, "aura.ignore missing")
    eq(t.area, "Buffs in a fight"); eq(t.kind, "action"); eq(t.risky, true)
    check(not t.fight, "aura.ignore is marked for a fight")
    -- The game's container for addons waits for the game's next frames: an action that waits.
    local t2 = P.trialById["aura.custom"]
    check(t2, "aura.custom missing")
    eq(t2.area, "Buffs in a fight"); eq(t2.kind, "action"); eq(t2.fight, true); check(not t2.risky, "aura.custom risky")
    check(t2.wait and t2.wait <= 1, "aura.custom waits about half a second")
    noErrors(c)
end)

test("aura trials: every buff trial for a fight is in the Fight tests pass, the frame changer is not", function()
    local c, P = new({ auto = false })
    local at = {}
    for i, t in ipairs(P.FightList()) do at[t.id] = i end
    for _, id in ipairs(AURA_IDS) do check(at[id], id .. " is not in the Fight tests pass") end
    check(at["aura.custom"], "aura.custom is not in the Fight tests pass")
    check(not at["aura.ignore"], "aura.ignore is in the Fight tests pass")
    local c2, P2 = new({ saved = { options = { auto = false, risky = true } } })
    for _, t in ipairs(P2.FightList()) do check(t.id ~= "aura.ignore", "aura.ignore is in the risky Fight tests pass") end
    noErrors(c); noErrors(c2)
end)

local function runAura(setup)
    local c, P, db = new({ setup = setup })
    c:advance(30)
    c:enterCombat(); c:advance(30)
    noErrors(c)
    return c, P, db
end

test("aura trials: with buffs they count, read fields, and feed the box; the box stays hidden", function()
    local c, P, db = runAura(function(cl) installAuras(cl) end)
    local msg = db.last["aura.count"].message
    for _, part in ipairs({ "target buffs 2", "target debuffs 0", "pet buffs 0", "pet debuffs 1" }) do
        check(msg:find(part, 1, true), part .. ": " .. tostring(msg))
    end
    eq(cell(db, "aura.count", KEY_FIGHT), "readable")
    local f = db.last["aura.fields"].message or ""
    eq(cell(db, "aura.fields", KEY_FIGHT), "readable")
    for _, part in ipairs({ "target icon plain", "target applications plain", "target duration plain", "target expirationTime plain", "pet icon plain" }) do
        check(f:find(part, 1, true), part .. ": " .. f)
    end
    local s = db.last["aura.show"].message or ""
    check(s:find("SetTexture accepted", 1, true), s)
    check(not s:find("135000", 1, true), "an icon id was saved")
    local box = P.auraBox
    check(box and not box:IsShown(), "the box is hidden again")
    check(P.auraBox.cooldown == nil or not P.auraBox.cooldown:IsShown(), "cooldown hidden")
end)

test("aura.fields: a field that is false is read as false, not as missing", function()
    local c, P, db = runAura(function(cl)
        installAuras(cl)
        local get = cl.env.C_UnitAuras.GetAuraDataByAuraInstanceID
        rawset(cl.env.C_UnitAuras, "GetAuraDataByAuraInstanceID", function(unit, id)
            local d = get(unit, id)
            if d then d.applications = false end
            return d
        end)
    end)
    local f = db.last["aura.fields"].message or ""
    check(f:find("target applications plain", 1, true), f)
end)

test("aura.show: the duration object and the stack text are tried, each accepted, refused or missing", function()
    local c, P, db = runAura(function(cl) installAuras(cl, { durations = true, counts = true }) end)
    local s = db.last["aura.show"].message or ""
    for _, part in ipairs({ "GetAuraDuration accepted", "SetCooldownFromDurationObject accepted",
        "GetAuraApplicationDisplayCount accepted", "stack text SetText accepted" }) do
        check(s:find(part, 1, true), part .. ": " .. s)
    end
    eq(c.durationAsked[1], "target"); eq(c.durationAsked[2], 11, "asked for the first buff's id")
    eq(c.countAsked[3], 2, "the least number shown is the game's default, 2")
    eq(P.auraBox.count:GetText(), "", "our stack text is emptied again")
    check(not P.auraBox:IsShown(), "box hidden")
    local c2, P2, db2 = runAura(function(cl)
        cl.world.cooldownModes.SetCooldownFromDurationObject = "error"
        installAuras(cl, { durations = true, counts = "refuse" })
    end)
    local s2 = db2.last["aura.show"].message or ""
    check(s2:find("SetCooldownFromDurationObject refused", 1, true), s2)
    check(s2:find("GetAuraApplicationDisplayCount refused", 1, true), s2)
    local c3, P3, db3 = runAura(function(cl) installAuras(cl, { durations = "refuse" }) end)
    local s3 = db3.last["aura.show"].message or ""
    check(s3:find("GetAuraDuration refused", 1, true), s3)
    check(s3:find("GetAuraApplicationDisplayCount missing", 1, true), s3)
    local c4, P4, db4 = runAura(function(cl) installAuras(cl) end)
    local s4 = db4.last["aura.show"].message or ""
    check(s4:find("GetAuraDuration missing", 1, true), s4)
end)

test("aura trials: no aura, a secret field, a refusal and a missing C_UnitAuras all give a result", function()
    local c, P, db = runAura(function(cl) installAuras(cl, { none = true }) end)
    check(db.last["aura.count"].message:find("target buffs 0", 1, true), "none counted")
    check(db.last["aura.show"], "show has a result")
    check(not P.auraBox:IsShown(), "box hidden")
    local c2, P2, db2 = runAura(function(cl) installAuras(cl, { secretField = true }) end)
    eq(cell(db2, "aura.fields", KEY_FIGHT), "secret")
    check(db2.last["aura.fields"].message:find("target icon secret", 1, true), db2.last["aura.fields"].message)
    check(not P2.auraBox:IsShown(), "box hidden")
    local c3, P3, db3 = runAura(function(cl) installAuras(cl, { refuse = true }) end)
    check(db3.last["aura.count"].message:find("refused", 1, true), db3.last["aura.count"].message)
    local c4, P4, db4 = runAura(function() end)
    eq(cell(db4, "aura.count", KEY_FIGHT), "missing")
    eq(cell(db4, "aura.show", KEY_FIGHT), "missing")
    eq(cell(db4, "aura.fields", KEY_FIGHT), "missing")
end)

test("aura.blizzard: no change; says where the target's aura icons hang and their see-through", function()
    local c, P, db = runAura(function() end)
    eq(cell(db, "aura.blizzard", KEY_FIGHT), "nil")
    check(db.last["aura.blizzard"].message:find("no aura container", 1, true), db.last["aura.blizzard"].message)
    local c1, P1, db1 = runAura(function(cl) rawset(cl.env, "TargetFrame", nil) end)
    check(db1.last["aura.blizzard"].message:find("TargetFrame is not there", 1, true), db1.last["aura.blizzard"].message)
    local c2, P2, db2 = runAura(function(cl) installTargetAuras(cl, { alpha = 0.5 }) end)
    local m = db2.last["aura.blizzard"].message
    check(m:find("Auras", 1, true) and m:find("TargetFrame", 1, true), m)
    check(m:find("own see-through", 1, true), m)
    check(m:find("children of the container", 1, true), m)
    check(m:find("GetChildren accepted, children 1", 1, true), m)
    check(m:find("Auras (alpha 50%, ignores the parent's no)", 1, true), m)
    check(m:find("first icon alpha 100%, ignores the parent's no, forbidden no", 1, true), m)
    eq(cell(db2, "aura.blizzard", KEY_FIGHT), "readable", "the container is noted as a plain word")
    check(not m:find("table:", 1, true), "a frame was saved: " .. m)
    eq(c2.tfAlpha:GetAlpha(), 0.5, "nothing changed")
end)

test("aura.blizzard: a refused read is said as refused, never as a value", function()
    local c, P, db = runAura(function(cl) installTargetAuras(cl, { alphaRefused = true, childrenRefused = true }) end)
    local m = db.last["aura.blizzard"].message
    check(m:find("GetChildren refused", 1, true), m)
    check(m:find("Auras (alpha refused, ignores the parent's no)", 1, true), m)
    check(not m:find("Auras (alpha 100%", 1, true), m)
    check(m:find("icons not found", 1, true), m)
    -- A frame without the method says missing.
    local c2, P2, db2 = runAura(function(cl)
        local auras = installTargetAuras(cl)
        rawset(auras, "IsIgnoringParentAlpha", nil)
    end)
    check(db2.last["aura.blizzard"].message:find("Auras (alpha 100%, ignores the parent's missing)", 1, true), db2.last["aura.blizzard"].message)
end)

test("aura.ignore: out of a fight with Risky on, the container ignores its parents' see-through, then is put back", function()
    local c, P, db = new({ saved = riskyOn(), setup = function(cl) installTargetAuras(cl) end })
    c:advance(30)
    noErrors(c)
    eq(cell(db, "aura.ignore", KEY_AUTO), "allowed")
    local m = db.last["aura.ignore"].message or ""
    check(m:find("SetIgnoreParentAlpha(true) accepted", 1, true), m)
    check(m:find("then IsIgnoringParentAlpha reads yes", 1, true), m)
    check(m:find("put back to false, then reads the same", 1, true), m)
    eq(table.concat(c.ignoreCalls and (function() local o = {} for i, v in ipairs(c.ignoreCalls) do o[i] = tostring(v) end return o end)() or {}, " "),
        "true false", "set, then put back at once")
    eq(c.tfIgnoring(), false, "put back")
    -- In a fight it is never tried.
    c:enterCombat(); c:advance(30)
    noErrors(c)
    eq(cell(db, "aura.ignore", KEY_FIGHT), nil, "tried in a fight")
    eq(#c.ignoreCalls, 2, "called in a fight")
end)

test("aura.ignore: Risky off leaves it out; a refusal, a missing method and no container each give a result", function()
    local c, P, db = new({ setup = function(cl) installTargetAuras(cl) end })
    c:advance(30)
    eq(cell(db, "aura.ignore", KEY_AUTO), nil, "ran with Risky off")
    eq(#c.ignoreCalls, 0)
    local c2, P2, db2 = new({ saved = riskyOn(), setup = function(cl) installTargetAuras(cl, { setRefused = true }) end })
    c2:advance(30)
    eq(cell(db2, "aura.ignore", KEY_AUTO), "error")
    eq(c2.tfIgnoring(), false, "left changed after a refusal")
    local c3, P3, db3 = new({ saved = riskyOn(), setup = function(cl) installTargetAuras(cl, { noSetter = true }) end })
    c3:advance(30)
    noErrors(c3)
    eq(cell(db3, "aura.ignore", KEY_AUTO), "missing")
    local c4, P4, db4 = new({ saved = riskyOn() })
    c4:advance(30)
    noErrors(c4)
    eq(cell(db4, "aura.ignore", KEY_AUTO), "missing")
    check(db4.last["aura.ignore"].message:find("no aura container", 1, true), db4.last["aura.ignore"].message)
end)

test("aura.ignore: a put-back that fails once is tried again by undo", function()
    local c, P, db = new({ saved = riskyOn(), setup = function(cl) installTargetAuras(cl, { putBackRefusedOnce = true }) end })
    c:advance(30)
    eq(cell(db, "aura.ignore", KEY_AUTO), "error", "the failed put-back is said")
    eq(c.tfIgnoring(), false, "undo did not put it back")
    local calls = {}
    for i, v in ipairs(c.ignoreCalls) do calls[i] = tostring(v) end
    eq(table.concat(calls, " "), "true false false", "set, a failed put-back, then undo's")
end)

test("aura.custom: made at load, pointed at the target in a fight, each call recorded, hidden again", function()
    local c, P, db = new({ setup = function(cl) installCustomAuras(cl) end })
    c:advance(30)
    -- Frames under the container (its icons) and containers: made at load only.
    local function ours()
        local n = 0
        for _, rec in ipairs(c:frames()) do
            if rec.frame == c.customContainer or rec.frame:GetParent() == c.customContainer then n = n + 1 end
        end
        return n
    end
    local before = ours()
    eq(before, 11, "the container and its ten icons, at load")
    c:enterCombat(); c:advance(30)
    noErrors(c)
    eq(ours(), before, "a frame was made in a fight")
    eq(cell(db, "aura.custom", KEY_FIGHT), "allowed")
    local m = db.last["aura.custom"].message or ""
    for _, part in ipairs({ "made at load accepted", "AddAuraGroup at load accepted", "SetUnit target accepted",
        "GetAuraGroupFrameCount accepted, group frames 10", "icons shown 2 after half a second", "SetUnit none accepted" }) do
        check(m:find(part, 1, true), part .. ": " .. m)
    end
    eq(c.customCalls[1], "AddAuraGroup buffs HELPFUL 10", "one group of at most ten buffs, at load")
    check(not c.customContainer:IsShown(), "the container is hidden again")
    local c2, P2, db2 = runAura(function(cl) installCustomAuras(cl, { refuseUnit = true }) end)
    local m2 = db2.last["aura.custom"].message or ""
    check(m2:find("SetUnit target refused", 1, true), m2)
    check(not c2.customContainer:IsShown(), "hidden after a refusal")
    local c3, P3, db3 = runAura(function(cl) installCustomAuras(cl, { missing = true }) end)
    eq(cell(db3, "aura.custom", KEY_FIGHT), "missing")
    check(db3.last["aura.custom"].message:find("CustomAuraContainerTemplate is not on this client", 1, true), db3.last["aura.custom"].message)
    local c4, P4, db4 = runAura(function() end)
    eq(cell(db4, "aura.custom", KEY_FIGHT), "missing", "no template on the plain stand-in")
end)

test("aura.custom from the one-tap Fight tests: the icons are counted after the game's next frames, nothing made in the fight", function()
    local c, P, db = new({ auto = false, setup = function(cl) installCustomAuras(cl) end })
    c:advance(5)
    c:enterCombat(); c:advance(2)
    P.RunFightTests(); c:advance(60)
    noErrors(c)
    local m = db.last["aura.custom"].message or ""
    check(m:find("icons shown 2", 1, true), "counted in the same frame: " .. m)
    check(m:find("after half a second", 1, true), m)
    eq(cell(db, "aura.custom", KEY_FIGHT_PRESS), "allowed")
    check(not c.customContainer:IsShown(), "the container is hidden again")
    eq(c.customCalls[#c.customCalls], "SetUnit none", "pointed at nothing at the end")
    local function underContainer()
        local n = 0
        for _, rec in ipairs(c:frames()) do
            if rec.frame == c.customContainer or rec.frame:GetParent() == c.customContainer then n = n + 1 end
        end
        return n
    end
    eq(underContainer(), 11, "only the container and its ten icons from load")
end)

test("bars.alpha sets the left bar's see-through to its own value, out of and in a fight; a block is recorded", function()
    local c, P, db = new({ saved = riskyOn() })
    c:advance(30)
    c:enterCombat(); c:advance(30)
    noErrors(c)
    eq(cell(db, "bars.alpha", KEY_AUTO), "allowed")
    eq(cell(db, "bars.alpha", KEY_FIGHT), "allowed", "tried in a fight too")
    check(#c:callsTo("GamepadBar.LeftCenteredAnchor:SetAlpha") >= 2, "SetAlpha was called")
    -- bars.alpha only ever writes the value the bar had; the one 0 per pass is bars.fade (0.5.0).
    local zeros = 0
    for _, call in ipairs(c:callsTo("GamepadBar.LeftCenteredAnchor:SetAlpha")) do
        if call.args[1] == 0 then zeros = zeros + 1 else eq(call.args[1], 1, "always the value it already had") end
    end
    eq(zeros, 2, "bars.fade set it to nothing once in each pass")
    local c2, P2, db2 = new({ saved = riskyOn(), setup = function(cl) cl.world.barAlphaBlocked = true end })
    c2:advance(30)
    c2:enterCombat(); c2:advance(30)
    noErrors(c2)
    eq(cell(db2, "bars.alpha", KEY_AUTO), "allowed")
    eq(cell(db2, "bars.alpha", KEY_FIGHT), "blocked")
    eq(detail(db2, "bars.alpha", KEY_FIGHT).func, "SetAlpha()")
    eq(topAnchor(c2):GetAlpha(), 1)
    -- Risky off: never tried.
    local c3, P3, db3 = new()
    c3:advance(30)
    check(not db3.results["bars.alpha"], "ran with Risky off")
    eq(#c3:callsTo("GamepadBar.LeftCenteredAnchor:SetAlpha"), 0)
end)

test("bars.park: refused with Risky off or in a fight; parks the main bar, asks, then puts it back exactly", function()
    local saved = { options = { auto = false } }
    local c, P = new({ saved = saved })
    c:advance(5)
    local p1, r1, rp1, x1, y1 = topPoint(c)
    local row = showTrial(c, P, "bars.park")
    eq(row.ppRun.ppLabel:GetText(), "Start")
    check(row.ppRun.ppDisabled, "Start is dimmed while Risky is off")
    P.StartGuided(P.trialById["bars.park"])
    eq(saved.guided["bars.park"], nil, "not started with Risky off")
    check(P.status:find("risky trials are off", 1, true), P.status)
    c:click(button(c, "PocketProbeRiskyButton"))
    c:enterCombat()
    c:click(showTrial(c, P, "bars.park").ppRun)
    eq(saved.guided["bars.park"], nil, "not started in a fight")
    check(P.status:find("not started, in combat", 1, true), P.status)
    c:leaveCombat(); c:advance(2)
    -- Start: parked far above the screen (after the timed steps, see the 0.5.0 tests below).
    c:click(showTrial(c, P, "bars.park").ppRun)
    c:advance(1.7)
    local g = saved.guided["bars.park"]
    check(g and g.stage == "ask", "waiting for the answer")
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the panel closed, so a press reaches the game")
    local p2, r2, rp2, x2, y2 = topPoint(c)
    eq(p2, p1); eq(r2, r1); eq(rp2, rp1); eq(x2, x1); eq(y2, y1 + 3000)
    check(g.notes:find("main bar off screen yes", 1, true), g.notes)
    local bar = topAnchor(c).Bar
    check(bar:GetBottom() > c.env.UIParent:GetTop(), "the bar is above the screen")
    for _, v in pairs(g) do check(type(v) ~= "table" or v == g.old, "no frame is kept in the saved table") end
    row = showTrial(c, P, "bars.park")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Spell cast")
    eq(row.ppAnswer[2].ppLabel:GetText(), "Nothing happened")
    c:click(row.ppAnswer[1])
    eq(cell(saved, "bars.park", KEY_PRESS), "spell cast")
    check(saved.last["bars.park"].message:find("main bar off screen yes", 1, true), "the answer keeps the notes")
    eq(saved.guided["bars.park"], nil)
    local p3, r3, rp3, x3, y3 = topPoint(c)
    eq(p3, p1); eq(r3, r1); eq(rp3, rp1); eq(x3, x1); eq(y3, y1)
    eq(topAnchor(c):GetNumPoints(), 1)
    noErrors(c)
end)

test("bars.park: an answer in a fight leaves it parked until the fight ends; a reload calls it off", function()
    local saved = { options = { auto = false, risky = true } }
    local c, P = new({ saved = saved })
    c:advance(5)
    local _, _, _, _, y1 = topPoint(c)
    c:click(showTrial(c, P, "bars.park").ppRun)
    c:advance(1.7)
    c:enterCombat()
    local moves = #c:callsTo("GamepadBar.TopCenteredAnchor:SetPoint")
    c:click(showTrial(c, P, "bars.park").ppAnswer[2])
    eq(cell(saved, "bars.park", KEY_PRESS), nil, "recorded under the fight's situation")
    eq(#c:callsTo("GamepadBar.TopCenteredAnchor:SetPoint"), moves, "nothing moved in the fight")
    local g = saved.guided["bars.park"]
    eq(g.stage, "putback")
    check(g.held:find("the main bar", 1, true) and g.held:find("fight ends", 1, true), g.held)
    local row = showTrial(c, P, "bars.park")
    eq(row.ppChipText:GetText(), "Not put back")
    c:leaveCombat(); c:advance(2)
    eq(saved.guided["bars.park"], nil, "put back after the fight")
    eq(select(5, topPoint(c)), y1)
    eq(countLog(saved, "bars.park: put back after the fight"), 1)
    noErrors(c)
    -- Waiting when the interface reloads: the reload puts the bar back; the trial is called off.
    local c2, P2 = new({ saved = saved })
    c2:advance(5)
    c2:click(showTrial(c2, P2, "bars.park").ppRun)
    c2:advance(1.7)
    check(saved.guided["bars.park"], "waiting")
    c2:enterCombat()
    c2:fire("PLAYER_LOGOUT")
    local c3 = new({ saved = saved })
    eq(saved.guided["bars.park"], nil)
    eq(countLog(saved, "bars.park: called off; the reload put the main bar back"), 1)
    noErrors(c3)
end)

test("bars.park: two anchor points are left alone; a spot the game set meanwhile is kept", function()
    local saved = { options = { auto = false, risky = true } }
    local c, P = new({ saved = saved, setup = function(cl)
        cl.env.GamepadMainActionBarFrame.PageUnit.TopCenteredAnchor:SetPoint("TOP", cl.env.UIParent, "TOP", 0, 0)
    end })
    c:advance(5)
    c:click(showTrial(c, P, "bars.park").ppRun)
    c:advance(1.7)
    eq(saved.guided["bars.park"], nil, "nothing to ask")
    eq(cell(saved, "bars.park", KEY_PRESS), "no effect")
    check(saved.last["bars.park"].message:find("more than one anchor point", 1, true), saved.last["bars.park"].message)
    eq(#c:callsTo("GamepadBar.TopCenteredAnchor:ClearAllPoints"), 0)
    noErrors(c)
    local saved2 = { options = { auto = false, risky = true } }
    local c2, P2 = new({ saved = saved2 })
    c2:advance(5)
    c2:click(showTrial(c2, P2, "bars.park").ppRun)
    c2:advance(1.7)
    local anchor = topAnchor(c2)
    local pageUnit = c2.env.GamepadMainActionBarFrame.PageUnit
    anchor:ClearAllPoints(); anchor:SetPoint("CENTER", pageUnit, "CENTER", 0, 99)
    c2:click(showTrial(c2, P2, "bars.park").ppAnswer[1])
    eq(select(5, topPoint(c2)), 99, "the game's spot is kept")
    eq(saved2.guided["bars.park"], nil)
    check(saved2.last["bars.park"].message:find("left where the game had put it since", 1, true), saved2.last["bars.park"].message)
    noErrors(c2)
    -- Left with no point at all: put back.
    local saved3 = { options = { auto = false, risky = true } }
    local c3, P3 = new({ saved = saved3 })
    c3:advance(5)
    local _, _, _, _, y0 = topPoint(c3)
    c3:click(showTrial(c3, P3, "bars.park").ppRun)
    c3:advance(1.7)
    topAnchor(c3):ClearAllPoints()
    c3:click(showTrial(c3, P3, "bars.park").ppRun)
    eq(saved3.guided["bars.park"], nil)
    eq(select(5, topPoint(c3)), y0)
    noErrors(c3)
end)

test("bars.prompts reads the 8 button pictures and shows them on a texture of ours", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:click(showTrial(c, P, "bars.prompts").ppRun)
    noErrors(c)
    eq(cell(db, "bars.prompts", KEY_PRESS), "8 of 8 copied · Xbox")
    local msg = db.last["bars.prompts"].message
    for _, part in ipairs({ "icon set Xbox", "1 PADDLEFT=gamepad-xbox-PADDLEFT", "5 PAD3=gamepad-xbox-PAD3",
        "8 PAD1=gamepad-xbox-PAD1", "same picture for 8 of 8" }) do
        check(msg:find(part, 1, true), part .. ": " .. msg)
    end
    local c2, P2, db2 = new({ auto = false, setup = function(cl)
        rawset(cl.env, "InputDeviceIconSetManager", nil)
        rawset(cl.env, "InputIconTextureSetUtility", nil)
    end })
    c2:advance(5)
    c2:click(showTrial(c2, P2, "bars.prompts").ppRun)
    noErrors(c2)
    eq(cell(db2, "bars.prompts", KEY_PRESS), "8 of 8 copied")
    check(db2.last["bars.prompts"].message:find("icon set unknown", 1, true), "said")
    check(db2.last["bars.prompts"].message:find("same picture for 0 of 8", 1, true), "said")
    local c3, P3, db3 = new({ auto = false, setup = function(cl) rawset(cl.env, "GamepadMainActionBarFrame", nil) end })
    c3:advance(5)
    c3:click(showTrial(c3, P3, "bars.prompts").ppRun)
    noErrors(c3)
    eq(cell(db3, "bars.prompts", KEY_PRESS), "missing")
end)


---------------------------------------------------------------------------
-- Probe 0.5.0: the Fight tests button, the big message, the clearer park
-- test, the fade tests, the cooldown sweep
---------------------------------------------------------------------------

local PARK_BIG = "Main bar parked. Press a spell, then tap Probe."
local FADE_BIG = "Main bar is invisible. Press a spell, then tap Probe."

-- The text on one of our frames while it shows, or nil while it is hidden.
local function shownText(c, name)
    local f = button(c, name)
    if not f:IsShown() then return nil end
    local texts = {}
    for _, rec in ipairs(c:frames()) do
        if rec.frame == f then
            for _, region in ipairs(rec.regions or {}) do
                local t = region.GetText and region:GetText()
                if type(t) == "string" and t ~= "" then texts[#texts + 1] = t end
            end
        end
    end
    return table.concat(texts, "|")
end

local function ids(list)
    local out, at = {}, {}
    for i, t in ipairs(list) do out[i], at[t.id] = t.id, i end
    return out, at
end

local function riskySaved() return { options = { auto = false, risky = true } } end

test("Fight tests: second in the footer; out of a fight it only says to start one", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    openPanel(c)
    local b = button(c, "PocketProbeFightButton")
    eq(b.ppLabel:GetText(), "Fight tests")
    eq(P.panelFooter[1], button(c, "PocketProbeRunAllButton"))
    eq(P.panelFooter[2], b, "placed second, after Run all safe")
    eq(#P.panelFooter, 7)
    local _, _, panelTop, panelBottom = c._rect(button(c, "PocketProbePanel"))
    local left, right = c._rect(button(c, "PocketProbePanel"))
    for _, f in ipairs(P.panelFooter) do
        local l, r, top, bottom = c._rect(f)
        check(l >= left and r <= right and top <= panelTop and bottom >= panelBottom, "a footer button is outside the panel")
    end
    c:click(b)
    eq(P.status, "Fight tests: start a fight first, then tap this.")
    c:advance(10)
    eq(next(db.results), nil, "nothing ran")
    eq(countLog(db, "pass started"), 0)
    noErrors(c)
end)

test("Fight tests: the list has the fight trials first and nothing known to be refused in a fight", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local list, at = ids(P.FightList())
    eq(table.concat(list, " ", 1, 4), "bars.spells cd.duration cd.sweep.object cd.sweep.numbers", "the fight trials come first, in file order")
    for _, t in ipairs(P.FightList()) do
        check(not t.noFight, t.id .. " is marked noFight")
        check(not t.last, t.id .. " raises a test error")
        check(not t.manual or t.fight, t.id .. " is a manual trial")
        check(not t.vendor, t.id .. " is a vendor trial")
        check(not t.risky, t.id .. " is risky and Risky is off")
        check(t.kind ~= "guided" and not t.event, t.id .. " cannot run in a pass")
    end
    for _, id in ipairs({ "pad.bind", "pad.mark", "err.hook", "err.hide", "err.handler", "gfx.read", "bars.prompts",
        "vendor.sell1", "chat.open", "bag.toggle", "bars.alpha", "bars.fade", "bars.park", "bars.fadecast" }) do
        check(not at[id], id .. " is in the fight list")
    end
    for _, id in ipairs({ "own.show", "chat.type", "cvar.write", "layout.read", "layout.sizes", "val.money" }) do
        check(at[id] and at[id] > 4, id .. " is in the rest of the list")
    end
    local seen = {}
    for _, id in ipairs(list) do
        check(not seen[id], id .. " is in the list twice")
        seen[id] = true
    end
    -- Run all safe is unchanged: it still runs the two controller trials.
    local _, safe = ids(P.SafeList(false))
    check(safe["pad.bind"] and safe["pad.mark"], "Run all safe lost the controller trials")
    -- Risky on: the risky fight trials come last.
    local c2, P2 = new({ saved = riskySaved() })
    c2:advance(5)
    local list2 = ids(P2.FightList())
    -- Probe 0.10.4: Experimental.lua has no risky fight trial any more (exp.platealpha is gone).
    eq(list2[#list2 - 1], "bars.alpha"); eq(list2[#list2], "bars.fade")
    eq(#list2, #list + 2, "only the two risky fight trials are added")
    noErrors(c); noErrors(c2)
end)

test("Fight tests in a fight: starts inside the tap, says what ran, and the summary counts right", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    openPanel(c)
    c:enterCombat(); c:advance(2)
    c:click(button(c, "PocketProbeFightButton"))
    eq(cell(db, "bars.spells", KEY_FIGHT_PRESS), "readable", "the first trial ran inside the tap")
    eq(countLog(db, "bars.spells: readable (straight from the press)"), 1)
    check(P.status:find("^pass 1/%d+ bars.spells"), "status while running: " .. tostring(P.status))
    check(not cell(db, "cd.duration", KEY_FIGHT_PRESS), "the rest waits for the timers")
    c:advance(40)
    noErrors(c)
    eq(db.situations[KEY_FIGHT_PRESS].trigger, "press")
    for _, id in ipairs({ "pad.bind", "pad.mark", "bars.alpha", "bars.fade", "err.hook" }) do
        check(not db.results[id], id .. " ran in the fight tests")
    end
    eq(cell(db, "cd.sweep.object", KEY_FIGHT_PRESS), "allowed")
    eq(cell(db, "own.show", KEY_FIGHT_PRESS), "allowed")
    -- One log line with every trial and its result; the status counts them.
    local line
    for _, l in ipairs(db.log) do
        if l:find("fight tests: ", 1, true) and not l:find("pass started", 1, true) then line = l end
    end
    check(line, "no log line with the results")
    local run, good, refused = 0, 0, 0
    for _, t in ipairs(P.FightList()) do
        local result = line:match(" " .. t.id:gsub("%.", "%%.") .. " ([^,]+)")
        check(result, t.id .. " is not in the log line: " .. line)
        if result ~= "not tried" then
            run = run + 1
            eq(result, tostring(db.last[t.id].result), t.id)
            if result == "allowed" or result == "readable" then good = good + 1 end
            if result == "blocked" or result == "forbidden" or result == "error" then refused = refused + 1 end
        end
    end
    check(run > 20 and good > 15, "run " .. run .. ", good " .. good)
    eq(P.status, "Fight tests done: " .. run .. " run, " .. good .. " allowed or readable, " .. refused .. " refused")
    -- A trial the game refuses is counted as refused.
    local c2, P2, db2 = new({ auto = false, setup = function(cl) cl.world.cooldownModes.SetCooldown = "blocked" end })
    c2:advance(5)
    c2:enterCombat(); c2:advance(2)
    P2.RunFightTests(); c2:advance(40)
    noErrors(c2)
    eq(cell(db2, "cd.sweep.numbers", KEY_FIGHT_PRESS), "blocked")
    check(P2.status:find(", 1 refused$"), P2.status)
    -- Risky on: the two fades run too, last.
    local c3, P3, db3 = new({ saved = riskySaved() })
    c3:advance(5)
    c3:enterCombat(); c3:advance(2)
    P3.RunFightTests(); c3:advance(40)
    noErrors(c3)
    eq(cell(db3, "bars.alpha", KEY_FIGHT_PRESS), "allowed")
    eq(cell(db3, "bars.fade", KEY_FIGHT_PRESS), "allowed")
    check(logAt(db3, "bars.fade: ") > logAt(db3, "val.name.target: "), "the risky fight trials run last")
end)

test("Fight tests: the fight ending part-way stops the pass and the status says how many ran", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:enterCombat(); c:advance(2)
    P.RunFightTests()
    c:advance(1)
    c:leaveCombat(); c:advance(3)
    noErrors(c)
    local n = tonumber(P.status:match("^Fight tests stopped, the fight ended: (%d+) run, %d+ allowed or readable, %d+ refused$"))
    check(n and n >= 2 and n <= 6, "status: " .. tostring(P.status))
    eq(countLog(db, "fight tests stopped, the fight ended: "), 1)
    local logged = countLog(db, ": ")
    c:advance(20)
    eq(countLog(db, ": "), logged, "nothing runs after the fight")
end)

test("bars.park 0.5.0: closes the panel, takes a picture, parks, takes a picture, then shows the big message", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local _, _, _, _, y1 = topPoint(c)
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    c:click(showTrial(c, P, "bars.park").ppRun)
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the panel closes at Start")
    eq(saved.guided["bars.park"].stage, "prepare")
    eq(c.shots, nil); eq(select(5, topPoint(c)), y1)
    c:advance(0.6)
    eq(c.shots, 1, "the first picture, before parking")
    eq(select(5, topPoint(c)), y1, "not parked yet")
    c:advance(0.5)
    eq(select(5, topPoint(c)), y1 + 3000, "parked")
    eq(c.shots, 1)
    eq(shownText(c, "PocketProbeBigMessage"), nil, "the message waits for the second picture")
    eq(saved.guided["bars.park"].stage, "prepare")
    c:advance(0.5)
    eq(c.shots, 2, "the second picture, parked")
    eq(shownText(c, "PocketProbeBigMessage"), PARK_BIG)
    local g = saved.guided["bars.park"]
    eq(g.stage, "ask")
    eq(P.status, "bars.park: started — Park the main bar is waiting: answer or Cancel")
    -- The bars snapshot, before and after, and the pictures taken.
    local before, after = g.notes:match("before: (.-); after: (.-), screenshots")
    check(before and after, g.notes)
    check(before:find("^top shown %d+,%d+ on screen; left shown %d+,%d+ on screen; right shown %d+,%d+ on screen; bottom shown"), before)
    check(before:find("possess hidden %d+,%d+ on screen; stance hidden", 1) and before:find("shortcuts hidden", 1, true), before)
    check(before:find("friendly missing; hostile missing", 1, true), before)
    check(before:find("bars shown and on screen: 4", 1, true), before)
    check(after:find("^top shown %d+,%d+ off screen; left shown %d+,%d+ on screen"), after)
    check(after:find("possess hidden %d+,%d+ off screen", 1), after)
    check(after:find("bars shown and on screen: 3", 1, true), after)
    check(g.notes:find("screenshots: 2", 1, true), g.notes)
    -- The answer keeps all of it; the message goes away and the bar goes back.
    local row = showTrial(c, P, "bars.park")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Spell cast"); eq(row.ppAnswer[2].ppLabel:GetText(), "Nothing happened")
    c:click(row.ppAnswer[2])
    eq(cell(saved, "bars.park", KEY_PRESS), "nothing happened")
    local msg = saved.last["bars.park"].message
    for _, part in ipairs({ "before: top shown", "after: top shown", "bars shown and on screen: 3", "screenshots: 2", "old values put back" }) do
        check(msg:find(part, 1, true), part .. ": " .. msg)
    end
    eq(shownText(c, "PocketProbeBigMessage"), nil, "hidden on the answer")
    eq(select(5, topPoint(c)), y1)
    noErrors(c)
end)

test("bars.park 0.5.0: a fight before the park moves nothing; Cancel and Stop in the first second call it off", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local _, _, _, _, y1 = topPoint(c)
    c:click(showTrial(c, P, "bars.park").ppRun)
    c:advance(0.6)
    c:enterCombat()
    c:advance(2)
    noErrors(c)
    eq(#c:callsTo("GamepadBar.TopCenteredAnchor:SetPoint"), 0, "nothing moved")
    eq(saved.guided["bars.park"], nil)
    eq(saved.results["bars.park"], nil, "not tried: nothing saved")
    eq(countLog(saved, "bars.park: not tried, in combat"), 1)
    check(P.status:find("bars.park: not tried, in combat", 1, true), P.status)
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    eq(c.shots, 1, "only the first picture")
    c:leaveCombat(); c:advance(2)
    -- Cancel before the park.
    c:click(showTrial(c, P, "bars.park").ppRun)
    c:advance(0.6)
    local row = showTrial(c, P, "bars.park")
    eq(row.ppRun.ppLabel:GetText(), "Cancel"); eq(row.ppChipText:GetText(), "Waiting")
    check(not row.ppAnswer[1]:IsShown(), "no answers before the question")
    c:click(row.ppRun)
    eq(saved.guided["bars.park"], nil)
    c:advance(3)
    eq(#c:callsTo("GamepadBar.TopCenteredAnchor:SetPoint"), 0, "nothing moved after Cancel")
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    -- Stop before the park.
    P.StartGuided(P.trialById["bars.park"])
    c:advance(0.6)
    P.Stop()
    c:advance(3)
    eq(#c:callsTo("GamepadBar.TopCenteredAnchor:SetPoint"), 0, "nothing moved after Stop")
    eq(select(5, topPoint(c)), y1)
    noErrors(c)
end)

test("bars.park 0.5.0: the message hides on Cancel, Stop and logout; no Screenshot changes nothing else", function()
    for _, way in ipairs({ "cancel", "stop", "logout" }) do
        local saved = riskySaved()
        local c, P = new({ saved = saved })
        c:advance(5)
        local _, _, _, _, y1 = topPoint(c)
        P.StartGuided(P.trialById["bars.park"]); c:advance(1.7)
        eq(shownText(c, "PocketProbeBigMessage"), PARK_BIG, way)
        if way == "cancel" then P.CancelGuided(P.trialById["bars.park"])
        elseif way == "stop" then P.Stop()
        else c:fire("PLAYER_LOGOUT") end
        eq(shownText(c, "PocketProbeBigMessage"), nil, "hidden on " .. way)
        eq(saved.guided["bars.park"], nil, way)
        eq(select(5, topPoint(c)), y1, "put back on " .. way)
        noErrors(c, way)
    end
    -- No Screenshot on this client, or one that raises: the rest is the same.
    for _, how in ipairs({ "missing", "raises" }) do
        local saved = riskySaved()
        local c, P = new({ saved = saved, setup = function(cl)
            if how == "missing" then rawset(cl.env, "Screenshot", nil) else cl.world.shotFails = true end
        end })
        c:advance(5)
        local _, _, _, _, y1 = topPoint(c)
        P.StartGuided(P.trialById["bars.park"]); c:advance(1.7)
        local g = saved.guided["bars.park"]
        eq(g and g.stage, "ask", how)
        eq(select(5, topPoint(c)), y1 + 3000, how)
        eq(shownText(c, "PocketProbeBigMessage"), PARK_BIG, how)
        check(g.notes:find(how == "missing" and "screenshots: none (not on this client)" or "screenshots: none (the call failed)", 1, true), g.notes)
        P.AnswerGuided(P.trialById["bars.park"], 1)
        eq(cell(saved, "bars.park", KEY_PRESS), "spell cast", how)
        eq(select(5, topPoint(c)), y1, how)
        noErrors(c, how)
    end
    -- An answer in a fight: the bar stays parked until the fight ends, but the message goes.
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.StartGuided(P.trialById["bars.park"]); c:advance(1.7)
    c:enterCombat()
    P.AnswerGuided(P.trialById["bars.park"], 1)
    eq(saved.guided["bars.park"].stage, "putback")
    eq(shownText(c, "PocketProbeBigMessage"), nil, "hidden once answered, though the bar is still held")
    noErrors(c)
end)

local function mainBar(c) return topAnchor(c).Bar end

test("bars.fadecast: fades the main bar to nothing, asks, notes 'still invisible', and puts the old value back", function()
    local saved = { options = { auto = false } }
    local c, P = new({ saved = saved })
    c:advance(5)
    local row = showTrial(c, P, "bars.fadecast")
    eq(row.ppLabel:GetText(), "Fade the main bar to nothing, then press a spell button (risky)")
    eq(row.ppRun.ppLabel:GetText(), "Start")
    check(row.ppRun.ppDisabled, "Start is dimmed while Risky is off")
    c:click(button(c, "PocketProbeRiskyButton"))
    c:click(showTrial(c, P, "bars.fadecast").ppRun)
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the panel closes at Start")
    eq(mainBar(c):GetAlpha(), 1, "not faded yet")
    c:advance(0.6); eq(c.shots, 1)
    c:advance(0.5); eq(mainBar(c):GetAlpha(), 0, "faded")
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    c:advance(0.5); eq(c.shots, 2)
    eq(shownText(c, "PocketProbeBigMessage"), FADE_BIG)
    local g = saved.guided["bars.fadecast"]
    eq(g.stage, "ask")
    check(g.notes:find("main bar see-through 1 -> 0", 1, true) and g.notes:find("screenshots: 2", 1, true), g.notes)
    eq(P.status, "bars.fadecast: started — Fade the main bar is waiting: answer or Cancel")
    for _, v in pairs(g) do check(type(v) ~= "table" or v == g.old, "no frame is kept in the saved table") end
    row = showTrial(c, P, "bars.fadecast")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Spell cast"); eq(row.ppAnswer[2].ppLabel:GetText(), "Nothing happened")
    c:click(row.ppAnswer[1])
    eq(cell(saved, "bars.fadecast", KEY_PRESS), "spell cast")
    local msg = saved.last["bars.fadecast"].message
    check(msg:find("still invisible at the answer: yes", 1, true), msg)
    check(msg:find("old values put back", 1, true), msg)
    eq(mainBar(c):GetAlpha(), 1, "put back")
    eq(saved.guided["bars.fadecast"], nil)
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    -- The game showed the bar again by itself before the answer: noted, and the old value still goes back.
    P.StartGuided(P.trialById["bars.fadecast"]); c:advance(1.7)
    mainBar(c):SetAlpha(0.5)
    P.AnswerGuided(P.trialById["bars.fadecast"], 2)
    eq(saved.last["bars.fadecast"].result, "nothing happened")
    check(saved.last["bars.fadecast"].message:find("still invisible at the answer: no", 1, true), saved.last["bars.fadecast"].message)
    eq(mainBar(c):GetAlpha(), 1)
    noErrors(c)
end)

test("bars.fadecast: Cancel, Stop and logout put the see-through back; a start in a fight is allowed", function()
    for _, way in ipairs({ "cancel", "stop", "logout", "cancel early" }) do
        local saved = riskySaved()
        local c, P = new({ saved = saved })
        c:advance(5)
        P.StartGuided(P.trialById["bars.fadecast"])
        c:advance(way == "cancel early" and 0.6 or 1.7)
        if way ~= "cancel early" then
            eq(mainBar(c):GetAlpha(), 0, way)
            eq(shownText(c, "PocketProbeBigMessage"), FADE_BIG, way)
        end
        if way == "stop" then P.Stop()
        elseif way == "logout" then c:fire("PLAYER_LOGOUT")
        else P.CancelGuided(P.trialById["bars.fadecast"]) end
        c:advance(3)
        eq(mainBar(c):GetAlpha(), 1, "put back on " .. way)
        eq(saved.guided["bars.fadecast"], nil, way)
        eq(saved.results["bars.fadecast"], nil, way .. ": no answer")
        eq(shownText(c, "PocketProbeBigMessage"), nil, way)
        if way == "logout" then eq(countLog(saved, "bars.fadecast: put back at logout"), 1) end
        noErrors(c, way)
    end
    -- In a fight: started, faded, answered and put back, all in the fight.
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    c:enterCombat(); c:advance(2)
    P.StartGuided(P.trialById["bars.fadecast"]); c:advance(1.7)
    eq(mainBar(c):GetAlpha(), 0, "faded in the fight")
    P.AnswerGuided(P.trialById["bars.fadecast"], 1)
    eq(cell(saved, "bars.fadecast", KEY_FIGHT_PRESS), "spell cast")
    eq(mainBar(c):GetAlpha(), 1)
    noErrors(c)
    -- A reload while it waits: the trial is called off (the reload resets the bar).
    local saved2 = riskySaved()
    local c2, P2 = new({ saved = saved2 })
    c2:advance(5)
    P2.StartGuided(P2.trialById["bars.fadecast"]); c2:advance(1.7)
    saved2.guided["bars.fadecast"].applied = true      -- as if the logout could not put it back
    local c3 = new({ saved = saved2 })
    eq(saved2.guided["bars.fadecast"], nil)
    eq(countLog(saved2, "bars.fadecast: called off; the reload put the main bar's see-through back"), 1)
    noErrors(c3)
end)

test("bars.fadecast: a refused fade is the result at once; a refused put-back is held until the fight ends", function()
    -- The game refuses the fade in a fight: stored as the result, nothing asked, nothing left changed.
    local saved = riskySaved()
    local c, P = new({ saved = saved, setup = function(cl) cl.world.barAlphaBlocked = true end })
    c:advance(5)
    c:enterCombat(); c:advance(2)
    P.StartGuided(P.trialById["bars.fadecast"]); c:advance(1.7)
    noErrors(c)
    eq(cell(saved, "bars.fadecast", KEY_FIGHT_PRESS), "blocked")
    eq(detail(saved, "bars.fadecast").func, "SetAlpha()")
    eq(saved.guided["bars.fadecast"], nil, "nothing to ask")
    eq(mainBar(c):GetAlpha(), 1)
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    check(P.status:find("bars.fadecast: blocked", 1, true), P.status)
    -- The write does nothing and says nothing: "no effect".
    local saved2 = riskySaved()
    local c2, P2 = new({ saved = saved2, setup = function(cl)
        rawset(cl.env.GamepadMainActionBarFrame.PageUnit.TopCenteredAnchor.Bar, "SetAlpha", function() end)
    end })
    c2:advance(5)
    P2.StartGuided(P2.trialById["bars.fadecast"]); c2:advance(1.7)
    eq(cell(saved2, "bars.fadecast", KEY_PRESS), "no effect")
    check(saved2.last["bars.fadecast"].message:find("still 1 after setting it to 0", 1, true), saved2.last["bars.fadecast"].message)
    eq(saved2.guided["bars.fadecast"], nil)
    noErrors(c2)
    -- Faded out of a fight; the put-back is refused in the fight and done when it ends.
    local saved3 = riskySaved()
    local c3, P3 = new({ saved = saved3 })
    c3:advance(5)
    P3.StartGuided(P3.trialById["bars.fadecast"]); c3:advance(1.7)
    c3.world.barAlphaBlocked = true
    c3:enterCombat()
    P3.AnswerGuided(P3.trialById["bars.fadecast"], 1)
    eq(cell(saved3, "bars.fadecast", KEY_FIGHT_PRESS), "spell cast", "the answer is kept")
    local g = saved3.guided["bars.fadecast"]
    eq(g and g.stage, "putback")
    check(g.held:find("the main bar's see-through", 1, true), g.held)
    eq(mainBar(c3):GetAlpha(), 0, "still faded in the fight")
    eq(showTrial(c3, P3, "bars.fadecast").ppChipText:GetText(), "Not put back")
    eq(shownText(c3, "PocketProbeBigMessage"), nil)
    c3:leaveCombat(); c3:advance(2)
    eq(saved3.guided["bars.fadecast"], nil, "put back after the fight")
    eq(mainBar(c3):GetAlpha(), 1)
    eq(countLog(saved3, "bars.fadecast: put back after the fight"), 1)
    noErrors(c3)
    -- No main bar on this client.
    local saved4 = riskySaved()
    local c4, P4 = new({ saved = saved4, setup = function(cl) rawset(cl.env, "GamepadMainActionBarFrame", nil) end })
    c4:advance(5)
    P4.StartGuided(P4.trialById["bars.fadecast"]); c4:advance(1.7)
    eq(cell(saved4, "bars.fadecast", KEY_PRESS), "missing")
    noErrors(c4)
end)

test("bars.fade: the left bar to nothing and back; no change is 'no effect'; a block is recorded; always undone", function()
    local c, P, db = new({ saved = riskySaved() })
    c:advance(5)
    local row = showTrial(c, P, "bars.fade")
    eq(row.ppLabel:GetText(), "Fade the left bar to nothing and back (run it in a fight) (risky)")
    c:click(row.ppRun)
    eq(cell(db, "bars.fade", KEY_PRESS), "allowed")
    local calls = c:callsTo("GamepadBar.LeftCenteredAnchor:SetAlpha")
    eq(#calls, 2); eq(calls[1].args[1], 0, "set to nothing"); eq(calls[2].args[1], 1, "and back")
    local left = c.env.GamepadMainActionBarFrame.PageUnit.LeftCenteredAnchor
    eq(left:GetAlpha(), 1)
    -- In a fight too.
    c:enterCombat(); c:advance(2)
    c:click(showTrial(c, P, "bars.fade").ppRun)
    eq(cell(db, "bars.fade", KEY_FIGHT_PRESS), "allowed")
    eq(left:GetAlpha(), 1)
    noErrors(c)
    -- Refused in a fight: blocked, and the bar is as it was.
    local c2, P2, db2 = new({ saved = riskySaved(), setup = function(cl) cl.world.barAlphaBlocked = true end })
    c2:advance(5)
    c2:enterCombat(); c2:advance(2)
    P2.RunOne(P2.trialById["bars.fade"])
    eq(cell(db2, "bars.fade", KEY_FIGHT_PRESS), "blocked")
    eq(detail(db2, "bars.fade").func, "SetAlpha()")
    eq(c2.env.GamepadMainActionBarFrame.PageUnit.LeftCenteredAnchor:GetAlpha(), 1)
    noErrors(c2)
    -- A write that changes nothing.
    local c3, P3, db3 = new({ saved = riskySaved(), setup = function(cl)
        rawset(cl.env.GamepadMainActionBarFrame.PageUnit.LeftCenteredAnchor, "SetAlpha", function() end)
    end })
    c3:advance(5)
    P3.RunOne(P3.trialById["bars.fade"])
    eq(cell(db3, "bars.fade", KEY_PRESS), "no effect")
    noErrors(c3)
    -- A half-faded bar goes back to its own value, not to 1.
    local c4, P4, db4 = new({ saved = riskySaved(), setup = function(cl)
        cl.env.GamepadMainActionBarFrame.PageUnit.LeftCenteredAnchor:SetAlpha(0.5)
    end })
    c4:advance(5)
    P4.RunOne(P4.trialById["bars.fade"])
    eq(cell(db4, "bars.fade", KEY_PRESS), "allowed")
    eq(c4.env.GamepadMainActionBarFrame.PageUnit.LeftCenteredAnchor:GetAlpha(), 0.5)
    noErrors(c4)
end)

test("cd.duration counts what can be read of the main bar's cooldown duration objects", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    P.RunOne(P.trialById["cd.duration"])
    eq(cell(db, "cd.duration", KEY_PRESS), "readable")
    local msg = db.last["cd.duration"].message
    check(msg:find("buttons 8, with a spell 3", 1, true) and msg:find("duration readable 3", 1, true), msg)
    local c2, P2, db2 = new({ auto = false, setup = function(cl) cl.world.durationFails = true end })
    c2:advance(5)
    P2.RunOne(P2.trialById["cd.duration"])
    eq(cell(db2, "cd.duration", KEY_PRESS), "nil")
    check(db2.last["cd.duration"].message:find("duration error 3", 1, true), db2.last["cd.duration"].message)
    local c3, P3, db3 = new({ auto = false, setup = function(cl) rawset(cl.env.C_ActionBar, "GetActionCooldownDuration", nil) end })
    c3:advance(5)
    P3.RunOne(P3.trialById["cd.duration"])
    P3.RunOne(P3.trialById["cd.sweep.object"])
    eq(cell(db3, "cd.duration", KEY_PRESS), "missing")
    eq(cell(db3, "cd.sweep.object", KEY_PRESS), "missing")
    noErrors(c); noErrors(c2); noErrors(c3)
end)

test("the sweep trials: allowed, with the slot on cooldown preferred; the squares show for 8 seconds, one picture", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local holder = button(c, "PocketProbeSweep")
    eq(c.cooldowns[1].hideNumbers, true, "no countdown numbers on square 1")
    eq(c.cooldowns[2].hideNumbers, true, "no countdown numbers on square 2")
    local row = showTrial(c, P, "cd.sweep.object")
    eq(row.ppLabel:GetText(), "Cooldown sweep on a square of ours, from the game's duration object")
    eq(row.ppRun.ppDisabled, false, "not risky")
    c:click(row.ppRun)
    eq(cell(db, "cd.sweep.object", KEY_PRESS), "allowed")
    local msg = db.last["cd.sweep.object"].message
    for _, part in ipairs({ "slot on cooldown yes", "sweep frame shown by itself yes", "duration afterwards readable" }) do
        check(msg:find(part, 1, true), part .. ": " .. msg)
    end
    eq(#c.cooldownCalls, 1)
    eq(c.cooldownCalls[1].frame, c.cooldowns[1].frame, "square 1")
    eq(c.cooldownCalls[1].args[1], c.durations[2], "the game's duration object of the slot on cooldown, passed straight in")
    check(holder:IsShown(), "the squares show")
    eq(c.shots, nil)
    c:advance(1.1)
    eq(c.shots, 1, "one picture a second later")
    -- The numbers trial on square 2, five seconds on: the 8 seconds start again.
    c:advance(4)
    P.RunOne(P.trialById["cd.sweep.numbers"])
    eq(cell(db, "cd.sweep.numbers", KEY_PRESS), "allowed")
    eq(c.cooldownCalls[2].frame, c.cooldowns[2].frame, "square 2")
    eq(c.cooldownCalls[2].method, "SetCooldown")
    eq(c.cooldownCalls[2].args[1], 100); eq(c.cooldownCalls[2].args[2], 8)
    c:advance(4)
    check(holder:IsShown(), "a second run restarts the 8 seconds")
    c:advance(4.5)
    check(not holder:IsShown(), "hidden 8 seconds after the last run")
    eq(c.shots, 1, "no second picture while it was already showing")
    noErrors(c)
    -- Nothing read from the game is stored: no texture, no start time.
    local text = table.concat(dump(db), "\n")
    for _, value in ipairs({ "135274", "136096", "135952" }) do
        check(not text:find(value, 1, true), "a texture id was saved: " .. value)
    end
    check(not db.last["cd.sweep.numbers"].message:find("100", 1, true), "a start time was saved")
    -- No slot on cooldown: the first with a spell; a frame that does not show itself is shown by us.
    local c2, P2, db2 = new({ auto = false, setup = function(cl)
        cl.world.actions[2].duration = 0
        cl.world.cooldownStaysHidden = true
    end })
    c2:advance(5)
    P2.RunOne(P2.trialById["cd.sweep.object"])
    eq(cell(db2, "cd.sweep.object", KEY_PRESS), "allowed")
    msg = db2.last["cd.sweep.object"].message
    check(msg:find("slot on cooldown no", 1, true) and msg:find("sweep frame shown by itself no", 1, true), msg)
    eq(c2.cooldownCalls[1].args[1], c2.durations[1], "the first slot with a spell")
    check(c2.cooldowns[1].frame:IsShown(), "shown by the probe so a sweep could be seen")
    noErrors(c2)
    -- No spell on the main bar: nothing to try.
    local c3, P3, db3 = new({ auto = false, setup = function(cl) cl.world.actions = {} end })
    c3:advance(5)
    P3.RunOne(P3.trialById["cd.sweep.object"]); P3.RunOne(P3.trialById["cd.sweep.numbers"])
    eq(cell(db3, "cd.sweep.object", KEY_PRESS), "no effect")
    eq(cell(db3, "cd.sweep.numbers", KEY_PRESS), "no effect")
    eq(#c3.cooldownCalls, 0)
    noErrors(c3)
end)

test("the sweep trials: blocked, forbidden and error are told apart; a missing method or frame is 'missing'", function()
    for _, mode in ipairs({ "blocked", "forbidden", "error" }) do
        local c, P, db = new({ auto = false, setup = function(cl)
            cl.world.cooldownModes.SetCooldownFromDurationObject = mode
            cl.world.cooldownModes.SetCooldown = mode
        end })
        c:advance(5)
        c:enterCombat(); c:advance(2)
        P.RunOne(P.trialById["cd.sweep.object"]); P.RunOne(P.trialById["cd.sweep.numbers"])
        noErrors(c, mode)
        eq(cell(db, "cd.sweep.object", KEY_FIGHT_PRESS), mode)
        eq(cell(db, "cd.sweep.numbers", KEY_FIGHT_PRESS), mode)
        local d = detail(db, "cd.sweep.object")
        if mode ~= "error" then
            eq(d.func, "SetCooldownFromDurationObject()", mode)
            eq(detail(db, "cd.sweep.numbers").func, "SetCooldown()", mode)
        else
            check(d.message:find("secret values are not allowed here", 1, true), d.message)
        end
        check(d.message:find("slot on cooldown yes", 1, true), mode .. ": " .. tostring(d.message))
        check(d.message:find("sweep frame shown by itself no", 1, true), mode .. ": " .. tostring(d.message))
        check(button(c, "PocketProbeSweep"):IsShown(), "the squares still show, so the player sees no sweep came")
    end
    local c2, P2, db2 = new({ auto = false, setup = function(cl) cl.world.cooldownNoObject = true end })
    c2:advance(5)
    P2.RunOne(P2.trialById["cd.sweep.object"]); P2.RunOne(P2.trialById["cd.sweep.numbers"])
    eq(cell(db2, "cd.sweep.object", KEY_PRESS), "missing")
    eq(detail(db2, "cd.sweep.object").message, "Cooldown:SetCooldownFromDurationObject is not on this client")
    eq(cell(db2, "cd.sweep.numbers", KEY_PRESS), "allowed")
    noErrors(c2)
    local c3, P3, db3 = new({ auto = false, setup = function(cl) cl.world.noCooldown = true end })
    c3:advance(5)
    P3.RunOne(P3.trialById["cd.sweep.object"]); P3.RunOne(P3.trialById["cd.sweep.numbers"])
    eq(cell(db3, "cd.sweep.object", KEY_PRESS), "missing")
    eq(cell(db3, "cd.sweep.numbers", KEY_PRESS), "missing")
    eq(detail(db3, "cd.sweep.numbers").message, "CooldownFrameTemplate is not on this client")
    check(not button(c3, "PocketProbeSweep"):IsShown(), "nothing to show")
    noErrors(c3)
    -- A secret cooldown table: the numbers trial has nothing it may pass on.
    local c4, P4, db4 = new({ auto = false, setup = function(cl)
        local get = cl.env.C_ActionBar.GetActionCooldown
        rawset(cl.env.C_ActionBar, "GetActionCooldown", function(slot)
            local info = get(slot)
            cl.world.secrets[info] = true
            return info
        end)
    end })
    c4:advance(5)
    P4.RunOne(P4.trialById["cd.sweep.numbers"])
    eq(cell(db4, "cd.sweep.numbers", KEY_PRESS), "no effect")
    eq(#c4.cooldownCalls, 0)
    noErrors(c4)
end)

test("the new rows are on the tabs said, and every area still fits the tabs (twelve since probe 0.9.0)", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local area = {}
    for _, t in ipairs(db.trials) do area[t.id] = t.area end
    eq(area["bars.fadecast"], "Blizzard windows"); eq(area["bars.fade"], "Blizzard windows")
    for _, id in ipairs({ "cd.duration", "cd.sweep.object", "cd.sweep.numbers" }) do eq(area[id], "Our own windows", id) end
    eq(area["bag.toggle"], "Bags and vendor", "moved to make room on the Blizzard windows tabs")
    openPanel(c)
    local shown = 0
    for _, t in ipairs(P.panelTabs) do if t:IsShown() then shown = shown + 1 end end
    eq(shown, 12)
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.6.0: three fixes to 0.5.0
---------------------------------------------------------------------------

test("Fight tests: a change of place mid-pass does not stop them; the results stay under the key they started with", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:enterCombat(); c:advance(2)
    P.RunFightTests()
    c:advance(1)
    c.world.instance = true                 -- where=world becomes where=party; the fight goes on
    c:advance(40)
    noErrors(c)
    check(P.status:find("^Fight tests done: %d+ run, "), "status: " .. tostring(P.status))
    eq(countLog(db, "pass stopped"), 0)
    eq(countLog(db, "fight tests stopped"), 0)
    for id, row in pairs(db.results) do
        for key in pairs(row) do eq(key, KEY_FIGHT_PRESS, id .. " is filed under the key the pass started with") end
    end
    eq(cell(db, "val.money", KEY_FIGHT_PRESS), "readable", "the last trials of the list ran")
    -- An ordinary pass still stops when the key changes.
    local c2, P2, db2 = new()
    c2:advance(3.5)
    c2.world.instance = true
    c2:advance(2)
    eq(countLog(db2, "pass stopped: the situation changed"), 1)
    noErrors(c2)
end)

test("the three cooldown trials are not in the automatic passes; Fight tests, Run all safe and Run still run them", function()
    local c, P, db = new()
    c:advance(30)
    c:enterCombat(); c:advance(30)
    noErrors(c)
    eq(db.situations[KEY_AUTO].passes, 1); eq(db.situations[KEY_FIGHT].passes, 1)
    for _, id in ipairs({ "cd.duration", "cd.sweep.object", "cd.sweep.numbers" }) do
        check(not db.results[id], id .. " ran in an automatic pass")
        check(P.trialById[id].manual, id .. " is marked manual")
    end
    eq(c.shots, nil, "no screenshot in an automatic pass")
    check(not button(c, "PocketProbeSweep"):IsShown(), "no squares in an automatic pass")
    eq(#c.cooldownCalls, 0)
    local _, fight = ids(P.FightList())
    local _, safe = ids(P.SafeList(false))
    for _, id in ipairs({ "cd.duration", "cd.sweep.object", "cd.sweep.numbers" }) do
        check(fight[id] and fight[id] <= 4, id .. " is still among the first of the fight tests")
        check(safe[id], id .. " is still in Run all safe")
    end
    c:leaveCombat(); c:advance(30)
    P.RunOne(P.trialById["cd.sweep.object"])
    eq(cell(db, "cd.sweep.object", KEY_PRESS), "allowed", "its Run button still runs it")
    noErrors(c)
end)

test("one big message: a second guided trial that has one is refused while another waits", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.StartGuided(P.trialById["bars.park"])
    c:advance(0.6)
    -- Refused while the first is still going through its timed steps ...
    P.StartGuided(P.trialById["bars.fadecast"])
    check(P.status:find("^Park the main bar is waiting: answer or Cancel it first"), "status: " .. tostring(P.status))
    eq(saved.guided["bars.fadecast"], nil)
    c:advance(1.1)
    eq(shownText(c, "PocketProbeBigMessage"), PARK_BIG)
    -- ... and while it shows its question.
    P.StartGuided(P.trialById["bars.fadecast"])
    check(P.status:find("^Park the main bar is waiting: answer or Cancel it first"), "status: " .. tostring(P.status))
    eq(saved.guided["bars.fadecast"], nil, "the second trial did not start")
    c:advance(3)
    eq(mainBar(c):GetAlpha(), 1, "nothing was faded")
    eq(shownText(c, "PocketProbeBigMessage"), PARK_BIG, "the first trial's message stays")
    eq(c.shots, 2, "no pictures for the refused trial")
    -- Once the first is answered the second starts.
    P.AnswerGuided(P.trialById["bars.park"], 1)
    P.StartGuided(P.trialById["bars.fadecast"]); c:advance(1.7)
    eq(shownText(c, "PocketProbeBigMessage"), FADE_BIG)
    -- The other way round too.
    P.StartGuided(P.trialById["bars.park"])
    check(P.status:find("^Fade the main bar is waiting: answer or Cancel it first"), "status: " .. tostring(P.status))
    eq(saved.guided["bars.park"], nil)
    P.CancelGuided(P.trialById["bars.fadecast"])
    -- A waiting trial that has no big message is not in the way.
    P.StartGuided(P.trialById["gfx.icons"])
    check(saved.guided["gfx.icons"], "the trial without a big message waits")
    P.StartGuided(P.trialById["bars.park"]); c:advance(1.7)
    eq(shownText(c, "PocketProbeBigMessage"), PARK_BIG)
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.6.0: the performance recorder (Perf.lua)
--
-- Pocket Essentials is a stand-in here: a table with the measuring hook's
-- three functions and counters in the agreed shape
-- (docs/superpowers/specs/2026-11-21-perf-recorder.md, ruling 4), and a
-- button named PocketEssentialsHubButton. This is also the "both addons
-- loaded" check: the real Pocket Essentials is not loaded in this suite.
---------------------------------------------------------------------------

local Reader = dofile(root .. "/scripts/read-probe.lua")

local METRIC = { SessionAverageTime = 0, RecentAverageTime = 1, EncounterAverageTime = 2, LastTime = 3, PeakTime = 4,
    CountTimeOver1Ms = 5, CountTimeOver5Ms = 6, CountTimeOver10Ms = 7, CountTimeOver50Ms = 8, CountTimeOver100Ms = 9,
    CountTimeOver500Ms = 10, CountTimeOver1000Ms = 11 }

-- The game's performance calls, as the source describes them. world.perf holds what they answer.
local function installPerf(c, opts)
    local env, world = c.env, c.world
    opts = opts or {}
    c.snapshot.event.PLAYER_STARTED_MOVING = true           -- UnitDocumentation.lua:3946, 3964
    c.snapshot.event.PLAYER_STOPPED_MOVING = true
    world.perf = {
        enabled = true, fps = 60, moving = false,
        memory = { PocketEssentials = 800, QuestieDB = 10000, PocketProbe = 300 },
        shown = { PocketEssentials = 800, QuestieDB = 10000, PocketProbe = 300 },   -- as of the last update
        pe = { [0] = 0.05, [1] = 0.04, [4] = 3.5, [5] = 0, [6] = 0, [7] = 0, [8] = 0, [9] = 0, [10] = 0, [11] = 0 },
        all = { [0] = 0.5, [1] = 0.4, [4] = 20, [5] = 0, [6] = 0, [7] = 0 },
        app = { [0] = 16.6, [1] = 16.7, [4] = 250 },
    }
    c.memoryUpdates, c.tickers = {}, {}
    if not opts.noProfiler then
        rawset(env.Enum, "AddOnProfilerMetric", METRIC)      -- AddOnProfilerConstantsDocumentation.lua:19
        rawset(env, "C_AddOnProfiler", {                     -- AddOnProfilerDocumentation.lua:45, 62, 78, 121
            IsEnabled = function() return world.perf.enabled end,
            GetAddOnMetric = function(name, metric)
                if type(name) ~= "string" or type(metric) ~= "number" then error("bad argument", 2) end
                return name == "PocketEssentials" and world.perf.pe[metric] or 0
            end,
            GetOverallMetric = function(metric) return world.perf.all[metric] or 0 end,
            GetApplicationMetric = function(metric) return world.perf.app[metric] or 0 end,
        })
    end
    -- PerformanceDocumentation.lua:94, 25: the memory numbers only change when the game is asked to count again.
    rawset(env, "UpdateAddOnMemoryUsage", function()
        c.memoryUpdates[#c.memoryUpdates + 1] = c.now
        for name, kb in pairs(world.perf.memory) do world.perf.shown[name] = kb end
    end)
    rawset(env, "GetAddOnMemoryUsage", function(name) return world.perf.shown[name] or 0 end)
    rawset(env, "GetFramerate", function() return world.perf.fps end)          -- ClientDocumentation.lua:44
    rawset(env, "IsPlayerMoving", function() return world.perf.moving end)     -- PlayerScriptDocumentation.lua:1453
    -- C_Timer.NewTicker (UITimerDocumentation.lua:22): calls back every `seconds` until cancelled.
    rawset(env.C_Timer, "NewTicker", function(seconds, fn)
        local t = { cancelled = false, seconds = seconds }
        function t:Cancel() self.cancelled = true end
        local function tick()
            if t.cancelled then return end
            fn(t)
            if not t.cancelled then env.C_Timer.After(seconds, tick) end
        end
        env.C_Timer.After(seconds, tick)
        c.tickers[#c.tickers + 1] = t
        return t
    end)
    world.addons.PocketProbe = true
    world.addons.QuestieDB = true
end

-- The stand-in Pocket Essentials. opts.old: one without the measuring hook.
-- opts.noButton: no PE button. c.pe:work(key, event, ms, calls) is what its hook would count.
local function installPE(c, opts)
    opts = opts or {}
    c.world.addons.PocketEssentials = true
    local pe = { measuring = false, starts = 0, stops = 0, counters = {} }
    if not opts.old then
        function pe:StartMeasure()
            self.starts = self.starts + 1
            self.measuring = true
            return self.counters
        end
        function pe:StopMeasure()
            self.stops = self.stops + 1
            self.measuring = false
        end
        function pe:MeasureCounters() return self.counters end
    end
    function pe:work(key, event, ms, calls, outer)
        if not self.measuring then return end
        calls = calls or 1
        local function add(k)
            local t = self.counters[k]
            if not t then
                t = { ms = 0, calls = 0, max = 0 }
                self.counters[k] = t
            end
            t.ms, t.calls, t.max = t.ms + ms, t.calls + calls, math.max(t.max, ms / calls)
            return t
        end
        local t = add(key)
        if event then
            t.events = t.events or {}
            local e = t.events[event] or { ms = 0, calls = 0 }
            t.events[event] = e
            e.ms, e.calls = e.ms + ms, e.calls + calls
        end
        if outer ~= false then add("*") end
    end
    rawset(c.env, "PocketEssentials", pe)
    c.pe = pe
    if not opts.noButton then
        local hub = c.env.CreateFrame("Button", "PocketEssentialsHubButton", c.env.UIParent)
        hub:SetFrameStrata("HIGH")
        hub:SetSize(70, 70)
        hub:SetPoint("TOPRIGHT", c.env.UIParent, "TOPRIGHT", -20, -200)
        c.hub = hub
    end
end

-- A client with the probe and the stand-in Pocket Essentials. opts.reload: the
-- game says this load is a reload (PLAYER_ENTERING_WORLD false, true).
-- opts.pe = false: Pocket Essentials is not loaded.
local function newPerf(opts)
    opts = opts or {}
    local inner = opts.setup
    local c, P, db = new({ saved = opts.saved, auto = opts.auto == true, screen = opts.screen, setup = function(c)
        installPerf(c, opts)
        if opts.pe ~= false then installPE(c, opts) end
        if opts.reload then
            local fire = c.fire
            c.fire = function(self, event, ...)
                if event == "PLAYER_ENTERING_WORLD" then return fire(self, event, false, true) end
                return fire(self, event, ...)
            end
        end
        if inner then inner(c) end
    end })
    -- Probe 0.11.2: a recording starts only from its own button. The tests below are about a
    -- recording that runs, so after a fresh login the helper starts one the way the button does
    -- (P.StartRecording). opts.idle = true leaves it alone; after a reload (opts.reload) nothing
    -- is started here either: a running recording carries on by itself, any other stays off.
    if opts.pe ~= false and not opts.reload and not opts.idle then P.StartRecording() end
    return c, P, db
end


-- One sample line as a table of its fields (text).
local function fields(line)
    local out = {}
    for name, value in line:gmatch("(%a+)=([^;]*)") do out[name] = value end
    return out
end

local function lastRun(db) return db.perf.runs[#db.perf.runs] end
local function lastSample(db) local r = lastRun(db) return fields(r.samples[#r.samples]) end

test("recorder: without Pocket Essentials nothing starts, shows or ticks, and the panel has no recording line", function()
    local c, P, db = newPerf({ pe = false })
    c:advance(60)
    noErrors(c)
    eq(P.Recording(), false)
    eq(#db.perf.runs, 0); eq(db.perf.on, false)
    eq(#c.tickers, 0, "no ticker")
    eq(#c.memoryUpdates, 0, "the memory is never counted")
    check(not button(c, "PocketProbeRecDot"):IsShown(), "no dot")
    check(not button(c, "PocketProbeRecStopButton"):IsShown(), "no Stop button")
    eq(countLog(db, "recording"), 0, "nothing about recording in the log")
    openPanel(c)
    check(not button(c, "PocketProbeRecordButton"):IsShown(), "no recording button on the panel")
    check(not P.panelRecordText:IsShown(), "no recording text on the panel")
    -- The panel is as wide for its status line as it was in 0.5.0, and trials run as before.
    P.StartRecording()
    eq(P.status, "Recording needs Pocket Essentials switched on.")
    eq(P.Recording(), false)
    P.RunOne(P.trialById["own.show"])
    eq(cell(db, "own.show", KEY_PRESS), "allowed")
    -- Probe 0.10.0: the panel opens on the Check everything button (the card); Down goes to the
    -- tabs and Up from the first tab goes back to the card.
    eq(P.Nav.zone, "card", "opens on Check everything")
    pad(c, "DOWN")
    eq(P.Nav.zone, "tabs")
    pad(c, "UP")
    eq(P.Nav.zone, "card", "Up from the first tab goes to the card")
    noErrors(c)
end)

-- Probe 0.11.2 (spec 2026-12-29-0.33.1-lighter.md, section 8): until 0.11.1 it started by itself
-- at login. Now nothing of it runs until Start recording is tapped: no run, no ticker, no dot,
-- and Pocket Essentials' measuring hook is never switched on (PE:StartMeasure is not called).
test("recorder 0.11.2: nothing starts by itself at login and the hook stays off; Start recording starts it; the dot takes no touch; Stop sits beside the PE button", function()
    local c, P, db = newPerf({ idle = true })
    c:advance(60)
    c:enterCombat(); c:advance(5); c:leaveCombat(); c:advance(5)
    eq(P.Recording(), false, "recording by itself after a login")
    eq(c.pe.starts, 0, "PE:StartMeasure was called while idle"); eq(c.pe.measuring, false)
    eq(#db.perf.runs, 0); eq(db.perf.on, false)
    eq(#c.tickers, 0, "a ticker while idle")
    check(not button(c, "PocketProbeRecDot"):IsShown(), "the dot shows while idle")
    check(not button(c, "PocketProbeRecStopButton"):IsShown(), "Stop shows while idle")
    eq(countLog(db, "recording"), 0, "something about recording in the log")
    -- The window says so, and its button starts it.
    openPanel(c)
    local rec = button(c, "PocketProbeRecordButton")
    eq(rec.ppLabel:GetText(), "Start recording")
    eq(P.panelRecordText:GetText(), "Not recording: starts only with this button")
    c:click(rec)
    c:click(button(c, "PocketProbeCloseButton"))
    eq(P.Recording(), true, "recording after the tap")
    eq(c.pe.starts, 1); eq(c.pe.measuring, true)
    eq(db.perf.on, true); eq(db.perf.stopped, false)
    eq(#db.perf.runs, 1)
    local r = lastRun(db)
    check(r.started:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$"), "started is a date and time")
    eq(r.interval, 15); eq(r.profiler, "on"); eq(r.features, true); eq(r.reloads, 0); eq(r.ended, nil)
    eq(#r.samples, 1, "one sample to start from")
    eq(fields(r.samples[1]).dt, "0")
    eq(#c.tickers, 1); eq(c.tickers[1].seconds, 15)
    -- The dot: bottom-right corner, HIGH, no mouse.
    local dot = button(c, "PocketProbeRecDot")
    check(dot:IsShown(), "the dot shows")
    local st = c._state(dot)
    eq(st.type, "Frame"); eq(st.mouse, false, "the dot takes no mouse or touch"); eq(dot:GetFrameStrata(), "HIGH")
    check(not st.bindings and not st.scripts.OnMouseDown and not st.scripts.OnClick, "the dot has no click script")
    local sl, sr, stop_, sb = c._rect(c.env.UIParent)
    local l, rgt, top, bottom = c._rect(dot)
    check(sr - rgt > 0 and sr - rgt < 20 and bottom - sb > 0 and bottom - sb < 20, "the dot is in the bottom-right corner")
    check(rgt - l > 10 and rgt - l < 30, "the dot is small: " .. (rgt - l))
    -- Stop: round button as big as the PE button, on its side facing the middle of the screen.
    local stopB = button(c, "PocketProbeRecStopButton")
    check(stopB:IsShown(), "Stop shows")
    eq(stopB:GetFrameStrata(), "HIGH")
    eq(stopB:GetWidth(), 70); eq(stopB:GetHeight(), 70)
    local hl, hr, ht, hb = c._rect(c.hub)
    local bl, br, bt, bb = c._rect(stopB)
    check(br < hl and hl - br < 20, "Stop is just left of the PE button (which is on the right of the screen)")
    eq(bt, ht, "level with the PE button")
    eq(shownText(c, "PocketProbeRecStopButton"), "Stop")
    -- It follows the PE button: on the left half of the screen Stop goes to its right.
    c.hub:ClearAllPoints()
    c.hub:SetPoint("TOPLEFT", c.env.UIParent, "TOPLEFT", 30, -100)
    c:advance(16)
    hl, hr, ht = c._rect(c.hub)
    bl, br, bt = c._rect(stopB)
    check(bl > hr and bl - hr < 20, "Stop is just right of the PE button now")
    eq(bt, ht)
    -- Nothing in the way of the game: no keys taken while recording.
    for _, rec in ipairs(c:frames()) do check(not rawget(rec, "bindings"), "a key is taken while recording") end
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the probe window stays closed")
    noErrors(c)
end)

test("recorder: a sample every 15 seconds with time, frame rate, memory, the hook's change and the profiler's change", function()
    local c, P, db = newPerf()
    local r = lastRun(db)
    eq(#c.memoryUpdates, 1, "memory counted once for the first sample")
    eq(fields(r.samples[1]).mem, "800,10000,300")
    eq(fields(r.samples[1]).fps, "60")
    eq(fields(r.samples[1]).pe, nil, "the first sample only notes where the counters stand")
    eq(fields(r.samples[1]).p, nil)
    -- 15 seconds of work.
    c.pe:work("questicons", "QUEST_LOG_UPDATE", 6, 3)
    c.pe:work("questicons", "OnUpdate", 1.5, 100)
    c.pe:work("core", "BAG_UPDATE", 0.25, 5)
    c.pe:work("bags", nil, 2, 1, false)                 -- a nested run: not in the total
    c.world.perf.memory.PocketEssentials = 850
    c.world.perf.fps = 50
    c.world.perf.pe[1] = 0.031
    c.world.perf.pe[5], c.world.perf.pe[6] = 12, 2
    c.world.perf.all[5] = 40
    c:advance(15.3)
    eq(#r.samples, 2)
    local s = fields(r.samples[2])
    eq(s.t, "15"); eq(s.dt, "15"); eq(s.fps, "50")
    eq(s.mem, "850,10000,300")
    eq(s.pe, "7.75,108,2", "the whole addon: ms, runs, slowest run")
    eq(s.p, "0.031,12,2,0,0,0,0,0", "profiler: recent ms, then frames over 1, 5, 10, ... ms since the last sample")
    eq(s.all, "0.4,40,0,0"); eq(s.app, "16.7")
    -- Per feature: key number:ms:runs:slowest.
    local byKey = {}
    for part in s.f:gmatch("[^,]+") do
        local k, ms, runs, slowest = part:match("^(%d+):([%d%.]+):(%d+):([%d%.]+)$")
        check(k, "a feature entry reads key:ms:runs:slowest: " .. part)
        byKey[r.keys[tonumber(k)]] = { ms = ms, runs = runs, slowest = slowest }
    end
    eq(byKey.questicons.ms, "7.5"); eq(byKey.questicons.runs, "103"); eq(byKey.questicons.slowest, "2")
    eq(byKey.core.ms, "0.25"); eq(byKey.bags.runs, "1")
    check(not byKey["*"], "the total is not listed as a feature")
    -- The run's totals, with the events.
    eq(r.feat["*"].ms, 7.75); eq(r.feat["*"].calls, 108); eq(r.feat["*"].max, 2)
    eq(r.feat.questicons.events.QUEST_LOG_UPDATE.ms, 6); eq(r.feat.questicons.events.OnUpdate.calls, 100)
    eq(r.feat.bags.events, nil, "no events for a key the dispatcher did not time")
    eq(r.session.pe.avg, 0.05); eq(r.session.pe.peak, 3.5); eq(r.session.app.peak, 250)
    -- A quiet 15 seconds: nothing ran, counts did not move.
    c:advance(15)
    eq(#r.samples, 3)
    s = fields(r.samples[3])
    eq(s.pe, nil); eq(s.f, nil)
    eq(s.p, "0.031,0,0,0,0,0,0,0", "counts are the change, not the total")
    -- More work: only the change is stored, and a slower run shows.
    c.pe:work("questicons", "QUEST_LOG_UPDATE", 9, 1)
    c:advance(15)
    s = fields(r.samples[4])
    eq(s.pe, "9,1,9")
    eq(r.feat["*"].ms, 16.75); eq(r.feat["*"].max, 9); eq(r.feat.questicons.events.QUEST_LOG_UPDATE.calls, 4)
    -- Memory: counted once per sample, never closer than 15 seconds.
    eq(#c.memoryUpdates, 4)
    for i = 2, #c.memoryUpdates do
        check(c.memoryUpdates[i] - c.memoryUpdates[i - 1] >= 14.9, "memory counted twice within 15 seconds")
    end
    -- Stop and Start within the same 15 seconds do not count it again.
    P.StopRecording(); P.StartRecording()
    eq(#c.memoryUpdates, 4, "no extra memory count on Stop or a quick Start")
    eq(#c.tickers, 2); eq(c.tickers[1].cancelled, true, "the first run's ticker is cancelled")
    -- Every sample line is numbers and our own letters only.
    for _, run in ipairs(db.perf.runs) do
        for _, line in ipairs(run.samples) do
            check(line:match("^[%a%d=;:,%.]+$"), "a sample line holds something else: " .. line)
        end
    end
    local text = table.concat(dump(db), "\n")
    for _, word in ipairs(WORLD_TEXT) do
        check(not text:find(word, 1, true), "text from the world was saved: " .. word)
    end
    noErrors(c)
end)

test("recorder: activity tags come from events and show / hide hooks, and cover the whole stretch", function()
    local c, P, db = newPerf()
    local r = lastRun(db)
    local function tagsAfter(seconds)
        c:advance(seconds or 15.3)
        return fields(r.samples[#r.samples]).a
    end
    eq(fields(r.samples[1]).a, "s", "standing still at the start")
    eq(tagsAfter(), "s")
    -- Moving for part of a stretch: both.
    c:fire("PLAYER_STARTED_MOVING")
    eq(tagsAfter(), "ms")
    eq(tagsAfter(15), "m", "moving all the way through")
    c:fire("PLAYER_STOPPED_MOVING")
    eq(tagsAfter(15), "ms")
    eq(tagsAfter(15), "s")
    -- A fight that starts and ends inside one stretch is still seen.
    c:enterCombat(); c:advance(3); c:leaveCombat()
    eq(tagsAfter(12), "cs")
    eq(tagsAfter(15), "s")
    -- Vendor, world map, bags.
    c:openMerchant(); c:advance(2); c:closeMerchant()
    c:openWorldMap(1429); c:advance(2); c:closeWorldMap()
    c:openBag()
    eq(tagsAfter(11), "vwbs")
    eq(tagsAfter(15), "bs", "the bag is still open")
    c:closeBag()
    eq(tagsAfter(15), "bs", "open for the first moment of this stretch")
    eq(tagsAfter(15), "s")
    -- A dungeon, entered through a loading screen.
    c.world.instance = true
    c:fire("PLAYER_ENTERING_WORLD", false, false)
    eq(tagsAfter(15), "ds")
    eq(#db.perf.runs, 1, "a loading screen is not a new run")
    -- Nothing here ran every frame, and stopping takes the listeners off.
    eq(c.stats.addonOnUpdate, 0, "no OnUpdate script of the probe ran")
    P.StopRecording()
    local n = #r.samples
    c:fire("PLAYER_STARTED_MOVING"); c:enterCombat(); c:openBag(); c:advance(40)
    eq(#r.samples, n, "nothing is recorded after Stop")
    noErrors(c)
    -- What is true when a recording starts is read once.
    local c2, P2, db2 = newPerf({ setup = function(cl)
        cl.world.perf.moving = true
        cl.world.instance = true
    end })
    eq(fields(lastRun(db2).samples[1]).a, "dm")
    noErrors(c2)
end)

test("recorder: Stop ends the run and stays stopped over a reload; Start recording records again; a fresh login does not (0.11.2)", function()
    local saved = {}
    local c, P, db = newPerf({ saved = saved })
    c.pe:work("core", "BAG_UPDATE", 1, 2)
    c:advance(20)
    c.pe:work("core", "BAG_UPDATE", 3, 1)
    c:click(button(c, "PocketProbeRecStopButton"))
    eq(P.Recording(), false)
    eq(c.pe.stops, 1); eq(c.pe.measuring, false)
    eq(db.perf.on, false); eq(db.perf.stopped, true)
    local r = lastRun(db)
    eq(r.why, "stopped")
    check(r.ended:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$"), "ended is a date and time")
    eq(r.prev, nil, "the working numbers are not kept")
    eq(#r.samples, 3, "the last few seconds are a sample of their own")
    eq(fields(r.samples[3]).dt, "5"); eq(fields(r.samples[3]).pe, "3,1,3")
    eq(r.feat["*"].ms, 4)
    check(not button(c, "PocketProbeRecDot"):IsShown(), "the dot is gone")
    check(not button(c, "PocketProbeRecStopButton"):IsShown(), "Stop is gone")
    eq(c.tickers[1].cancelled, true)
    check(P.status:find("^Recording stopped"), P.status)
    c:advance(60)
    eq(#r.samples, 3)
    noErrors(c)
    -- A reload: still stopped.
    local c2, P2 = newPerf({ saved = saved, reload = true })
    check(math.abs(saved.perf.memAt - 1015) < 0.2, "the time of the last memory count is kept over the reload")
    c2:advance(30)
    eq(P2.Recording(), false); eq(#saved.perf.runs, 1); eq(c2.pe.starts, 0)
    check(not button(c2, "PocketProbeRecDot"):IsShown(), "no dot after the reload")
    eq(countLog(saved, "recording not started"), 0, "0.11.2: nothing was to start, so nothing is said")
    -- Start recording, in the probe window.
    openPanel(c2)
    local rec = button(c2, "PocketProbeRecordButton")
    eq(rec.ppLabel:GetText(), "Start recording")
    eq(P2.panelRecordText:GetText(), "Not recording: starts only with this button")
    c2:click(rec)
    eq(P2.Recording(), true); eq(#saved.perf.runs, 2); eq(c2.pe.starts, 1)
    eq(rec.ppLabel:GetText(), "Stop")
    eq(P2.panelRecordText:GetText(), "Recording 0 min")
    check(P2.status:find("^Recording started"), P2.status)
    check(button(c2, "PocketProbeRecDot"):IsShown(), "the dot is back")
    -- Close leaves it recording; the window's Stop ends it.
    c2:click(button(c2, "PocketProbeCloseButton"))
    eq(P2.Recording(), true, "Close does not stop the recording")
    c2:advance(125)
    openPanel(c2)
    eq(P2.panelRecordText:GetText(), "Recording 2 min")
    c2:click(rec)
    eq(P2.Recording(), false); eq(saved.perf.runs[2].why, "stopped")
    eq(rec.ppLabel:GetText(), "Start recording")
    noErrors(c2)
    -- 0.11.2: a fresh login does not record (until 0.11.1 it did, though the last session ended stopped).
    local c3, P3 = newPerf({ saved = saved, idle = true })
    c3:advance(30)
    eq(P3.Recording(), false); eq(#saved.perf.runs, 2); eq(c3.pe.starts, 0)
    noErrors(c3)
end)

test("recorder 0.11.2: a recording left running at a logout is closed at the next login, and none starts", function()
    local saved = {}
    local c, P = newPerf({ saved = saved })
    c:advance(20)
    eq(P.Recording(), true)
    c:fire("PLAYER_LOGOUT")
    eq(saved.perf.on, true, "test setup: the run was not left running")
    local c2, P2 = newPerf({ saved = saved, idle = true })
    c2:advance(40)
    eq(P2.Recording(), false, "recording by itself after a login")
    eq(c2.pe.starts, 0, "PE:StartMeasure was called at the login")
    eq(saved.perf.on, false)
    eq(#saved.perf.runs, 1, "a new run was made")
    eq(saved.perf.runs[1].why, "ended at a reload or a logout")
    eq(#c2.tickers, 0)
    noErrors(c2)
end)

test("recorder 0.11.2: a reload with no recording running starts none", function()
    local saved = {}
    local c, P = newPerf({ saved = saved, idle = true })
    c:advance(20)
    c:fire("PLAYER_LOGOUT")
    local c2, P2 = newPerf({ saved = saved, reload = true })
    c2:advance(40)
    eq(P2.Recording(), false, "recording by itself after a reload")
    eq(c2.pe.starts, 0)
    eq(#saved.perf.runs, 0)
    eq(countLog(saved, "recording"), 0)
    noErrors(c2)
end)

test("recorder: a recording carries on over a reload as the same run; counters that start again are not counted twice", function()
    local saved = {}
    local c, P = newPerf({ saved = saved })
    c.pe:work("core", "BAG_UPDATE", 5, 10)
    c.world.perf.pe[5] = 7
    c:advance(15.3)
    c.pe:work("core", "BAG_UPDATE", 2, 1)
    c:advance(4)
    c:fire("PLAYER_LOGOUT")
    local r = saved.perf.runs[1]
    eq(#r.samples, 3, "the stretch before the reload is kept")
    eq(fields(r.samples[3]).pe, "2,1,2")
    eq(saved.perf.on, true, "still recording when the game writes the file")
    eq(r.ended, nil)
    noErrors(c)
    -- The reload: Pocket Essentials' counters start from zero, the profiler's go on.
    local c2, P2 = newPerf({ saved = saved, reload = true, setup = function(cl)
        cl.now = 1100
        cl.world.perf.pe[5] = 9
    end })
    eq(P2.Recording(), true)
    eq(#saved.perf.runs, 1, "the same run")
    eq(r.reloads, 1)
    eq(c2.pe.starts, 1, "the hook is switched on again")
    eq(#r.samples, 4); eq(fields(r.samples[4]).dt, "0")
    eq(#c2.memoryUpdates, 1, "100 seconds on: the memory is counted again")
    eq(countLog(saved, "recording carries on after the reload"), 1)
    c2.pe:work("core", "BAG_UPDATE", 1, 4)      -- 1 ms in all since the reload: less than before it
    c2.world.perf.pe[5] = 12
    c2:advance(15.3)
    local s = fields(r.samples[5])
    eq(s.pe, "1,4,0.25", "counted from zero, not as a negative change")
    eq(s.p:match("^[^,]+,(%d+)"), "3", "the profiler's count goes on from where the reload left it")
    eq(tonumber(s.t) > 100, true, "time runs on from the start of the run")
    eq(r.feat["*"].ms, 8); eq(r.feat["*"].calls, 15)
    eq(r.feat.core.events.BAG_UPDATE.ms, 8)
    -- The hook starting again inside one session is handled the same way.
    c2.pe.counters["*"].ms, c2.pe.counters["*"].calls, c2.pe.counters["*"].max = 0.5, 1, 0.5
    c2.pe.counters.core = nil
    c2:advance(15)
    eq(fields(r.samples[6]).pe, "0.5,1,0.5")
    eq(r.feat["*"].ms, 8.5)
    noErrors(c2)
    -- A fresh login after a logout while recording: the old run is closed, a new one starts.
    c2:fire("PLAYER_LOGOUT")
    local c3, P3 = newPerf({ saved = saved })
    eq(#saved.perf.runs, 2)
    eq(saved.perf.runs[1].why, "ended at a reload or a logout")
    eq(saved.perf.runs[1].prev, nil)
    eq(P3.Recording(), true)
    noErrors(c3)
end)

test("recorder: 480 samples, then it stops by itself and says so; the last three runs are kept", function()
    local samples = {}
    for i = 1, 478 do samples[i] = "t=" .. (i * 15) .. ";dt=15;a=s;fps=60" end
    local saved = { probe = "0.12.0", perf = { on = true, runs = {
        { started = "2026-11-20 10:00:00", why = "stopped", samples = { "t=0;dt=0;a=s" }, keys = {}, feat = {} },
        { started = "2026-11-21 10:00:00", why = "stopped", samples = { "t=0;dt=0;a=s" }, keys = {}, feat = {} },
        { started = "2026-11-21 11:00:00", why = "stopped", samples = { "t=0;dt=0;a=s" }, keys = {}, feat = {} },
        { started = "2026-11-22 10:00:00", t0 = 900, interval = 15, reloads = 0, samples = samples, keys = {}, feat = {} },
    } } }
    local c, P, db = newPerf({ saved = saved, reload = true })
    eq(#db.perf.runs, 3, "the oldest run is removed at load")
    eq(db.perf.runs[1].started, "2026-11-21 10:00:00")
    local r = lastRun(db)
    eq(P.Recording(), true); eq(#r.samples, 479)
    c:advance(15.3)
    eq(#r.samples, 480)
    eq(P.Recording(), false, "it stops at 480 samples")
    eq(r.why, "full")
    eq(P.status:match("^[^—]+"), "Recording stopped by itself: 2 hours reached")
    eq(countLog(db, "recording stopped by itself: 2 hours reached, 480 samples"), 1)
    eq(c.pe.stops, 1)
    check(not button(c, "PocketProbeRecDot"):IsShown(), "the dot is gone")
    openPanel(c)
    eq(P.panelRecordText:GetText(), "Stopped at 2 hours")
    c:advance(60)
    eq(#r.samples, 480)
    noErrors(c)
    -- It does not start again by itself at the next reload; a new run drops the oldest.
    local c2, P2 = newPerf({ saved = saved, reload = true })
    eq(P2.Recording(), false)
    P2.StartRecording()
    eq(#saved.perf.runs, 3)
    eq(saved.perf.runs[1].started, "2026-11-21 11:00:00")
    eq(saved.perf.runs[2], r)
    noErrors(c2)
    -- Recordings of another probe version go with its other results.
    saved.probe = "0.5.9"
    local c3 = newPerf({ saved = saved, pe = false })
    eq(#saved.perf.runs, 0)
    noErrors(c3)
end)

test("recorder: trials are refused while it records, and it is refused while a trial or a guided trial is under way", function()
    local saved = { options = { auto = true, risky = true } }
    local c, P, db = newPerf({ saved = saved, auto = true })
    c:advance(30)
    eq(P.Recording(), true)
    eq(countLog(db, "pass started"), 0, "no automatic pass while recording")
    c:enterCombat(); c:advance(5)
    c:leaveCombat(); c:advance(5)
    c:openMerchant(); c:advance(5); c:closeMerchant()
    P.RunOne(P.trialById["own.show"]); eq(P.status, "Recording: tap Stop first.")
    P.status = nil
    P.StartGuided(P.trialById["bars.park"]); eq(P.status, "Recording: tap Stop first.")
    P.status = nil
    P.BeginClean(); eq(P.status, "Clean run: stop the recording first (tap Stop).")
    eq(c.reloads, 0, "no clean run, no reload")
    eq(db.clean.running, false)
    c:advance(30)
    eq(next(db.results), nil, "no trial ran")
    eq(next(db.guided), nil)
    eq(countLog(db, "pass started"), 0)
    -- The panel: the buttons that start trials are dim, with the reason.
    local row = showTrial(c, P, "own.show")
    eq(row.ppRun.ppDisabled, true, "Run is dim while recording")
    P.status = nil
    c:click(row.ppRun)
    eq(next(db.results), nil)
    eq(P.status, "Recording: tap Stop first.", "0.11.1: a tap on the dim Run says why")
    eq(showTrial(c, P, "bars.park").ppRun.ppDisabled, true, "Start is dim while recording")
    -- 0.11.1: Run all safe and Fight tests pause the recording, so only Clean run is dim.
    eq(button(c, "PocketProbeCleanButton").ppDisabled, true, "Clean run is dim while recording")
    c:click(button(c, "PocketProbeCleanButton"))
    eq(P.status, "Clean run: stop the recording first (tap Stop).")
    eq(c.reloads, 0)
    for _, name in ipairs({ "PocketProbeRunAllButton", "PocketProbeFightButton", "PocketProbeRiskyButton", "PocketProbeVendorButton", "PocketProbeAutoButton", "PocketProbeSaveButton",
        "PocketProbeCloseButton", "PocketProbeRecordButton" }) do
        eq(button(c, name).ppDisabled, false, name .. " still works")
    end
    showTrial(c, P, "own.show")     -- 0.11.1: choosing a tab brings the row's details back to the wide line
    local note
    for _, rec in ipairs(c:frames()) do
        if rec.frame == rawget(c.env, "PocketProbePanel") then
            for _, region in ipairs(rec.regions or {}) do
                local t = region.GetText and region:GetText()
                if type(t) == "string" and t:find("Recording: tap Stop first.", 1, true) then note = t end
            end
        end
    end
    check(note, "the panel says why the trial buttons are dim")
    -- Stop: everything works again.
    c:click(button(c, "PocketProbeRecordButton"))
    eq(P.Recording(), false)
    eq(showTrial(c, P, "own.show").ppRun.ppDisabled, false)
    eq(button(c, "PocketProbeRunAllButton").ppDisabled, false)
    c:click(showTrial(c, P, "own.show").ppRun)
    eq(cell(db, "own.show", KEY_PRESS), "allowed")
    -- The other way round: no recording while a pass runs ...
    P.RunAllSafe()
    P.StartRecording()
    eq(P.status:match("^[^—]+"), "A trial is running: let it finish or tap Stop first.")
    eq(P.Recording(), false); eq(c.pe.starts, 1)
    P.Stop()
    -- ... or while a guided trial waits.
    P.StartGuided(P.trialById["bars.park"]); c:advance(1.7)
    P.StartRecording()
    check(P.status:find("^Park the main bar is waiting: answer or Cancel it first"), P.status)
    eq(P.Recording(), false)
    P.AnswerGuided(P.trialById["bars.park"], 1)
    P.StartRecording()
    eq(P.Recording(), true)
    noErrors(c)
    -- A clean run going at a reload ends the recording that was running (it cannot carry on beside
    -- a trial); so does a guided trial waiting for its answer. 0.11.2: no new one is started.
    local saved2 = { probe = "0.12.0", clean = { index = 0, running = true }, perf = { on = true, runs = {
        { started = "2026-01-01 10:00:00", t0 = 0, interval = 15, reloads = 0, keys = {}, feat = {}, samples = {} } } } }
    local c2, P2, db2 = newPerf({ saved = saved2, reload = true })
    eq(P2.Recording(), false)
    eq(countLog(db2, "recording ended at the reload: A trial is running"), 1)
    eq(db2.perf.on, false); eq(#db2.perf.runs, 1); eq(db2.perf.runs[1].why, "ended at a reload or a logout")
    eq(c2.pe.starts, 0)
    noErrors(c2)
end)

test("recorder: the probe window reaches Stop with the d-pad", function()
    local c, P, db = newPerf()
    c:advance(5)
    openPanel(c)
    local rec, close, panel = button(c, "PocketProbeRecordButton"), button(c, "PocketProbeCloseButton"), button(c, "PocketProbePanel")
    check(rec:IsShown() and P.panelRecordText:IsShown(), "the recording line shows with Pocket Essentials loaded")
    eq(rec.ppLabel:GetText(), "Stop")
    -- In the title bar, left of Close, inside the panel, not over the text beside it.
    local pl, pr, pt, pb = c._rect(panel)
    local l, r, t, b = c._rect(rec)
    local cl = c._rect(close)
    local _, _, closeTop, closeBottom = c._rect(close)
    check(l > pl and r < cl and t == closeTop and b == closeBottom, "the recording button is in the title bar, left of Close")
    local tl, tr = c._rect(P.panelRecordText)
    check(tr <= l and tl > pl, "the recording text is left of its button")
    -- Twelve tabs (probe 0.9.0): the line takes no room from the list.
    local shown = 0
    for _, tab in ipairs(P.panelTabs) do if tab:IsShown() then shown = shown + 1 end end
    eq(shown, 12)
    -- Probe 0.10.0: the panel opens on the card (Check everything); Right goes to the recording
    -- button, Down from there to the tabs, Up from the first tab back to the card; A stops.
    eq(P.Nav.zone, "card")
    pad(c, "RIGHT")
    eq(P.Nav.zone, "top"); eq(P.Nav.Target(), rec)
    pad(c, "DOWN")
    eq(P.Nav.zone, "tabs")
    pad(c, "UP")
    eq(P.Nav.zone, "card")
    pad(c, "RIGHT")
    pad(c, "LEFT")
    eq(P.Nav.zone, "card", "Left from the recording button goes to the card")
    pad(c, "RIGHT")
    pad(c, "A")
    eq(P.Recording(), false, "A on the recording button stops the recording")
    eq(rec.ppLabel:GetText(), "Start recording")
    check(panel:IsShown(), "the window stays open")
    pad(c, "A")
    eq(P.Recording(), true, "and A again starts one")
    -- No key is taken outside the window.
    c:click(close)
    for _, frameRec in ipairs(c:frames()) do check(not rawget(frameRec, "bindings"), "a key is taken with the window closed") end
    noErrors(c)
end)

test("recorder: profiler off or missing, an older Pocket Essentials, and missing game calls all record what they can", function()
    -- The profiler is switched off: memory, frame rate and the hook's numbers only.
    local c, P, db = newPerf({ setup = function(cl) cl.world.perf.enabled = false end })
    c.pe:work("core", "BAG_UPDATE", 1, 1)
    c:advance(15.3)
    local r = lastRun(db)
    eq(r.profiler, "off")
    local s = fields(r.samples[2])
    eq(s.p, nil); eq(s.all, nil); eq(s.app, nil); eq(r.session, nil)
    eq(s.pe, "1,1,1"); eq(s.mem, "800,10000,300"); eq(s.fps, "60")
    noErrors(c)
    -- No profiler on this client at all.
    local c2, P2, db2 = newPerf({ noProfiler = true })
    c2:advance(15.3)
    eq(lastRun(db2).profiler, "missing")
    eq(fields(lastRun(db2).samples[2]).p, nil)
    noErrors(c2)
    -- An older Pocket Essentials, with no measuring hook: the game's numbers only.
    local c3, P3, db3 = newPerf({ old = true })
    eq(P3.Recording(), true)
    c3:advance(15.3)
    local r3 = lastRun(db3)
    eq(r3.features, false)
    local s3 = fields(r3.samples[2])
    eq(s3.pe, nil); eq(s3.f, nil)
    eq(s3.p, "0.04,0,0,0,0,0,0,0"); eq(s3.mem, "800,10000,300")
    eq(next(r3.feat), nil)
    P3.StopRecording()
    noErrors(c3)
    -- A hook that raises, or hands over something odd, is the same as none.
    local c4, P4, db4 = newPerf({ setup = function(cl)
        cl.pe.StartMeasure = function() error("not today") end
        cl.pe.MeasureCounters = function() return "junk" end
        cl.pe.StopMeasure = function() error("nor now") end
    end })
    c4:advance(15.3)
    eq(lastRun(db4).features, false)
    P4.StopRecording()
    eq(P4.Recording(), false)
    noErrors(c4)
    -- Counters with odd things in them are left out, not saved.
    local c5, P5, db5 = newPerf()
    c5.pe.measuring = true
    c5.pe.counters["core"] = { ms = "a lot", calls = 2, max = 1, events = { ["Zugzug says hi"] = { ms = 1, calls = 1 }, [5] = { ms = 1, calls = 1 }, EVENT = "x" } }
    c5.pe.counters[7] = { ms = 1, calls = 1, max = 1 }
    c5.pe.counters["Zugzug's key!"] = { ms = 1, calls = 1, max = 1 }
    c5.pe.counters["junk"] = "text"
    c5:advance(15.3)
    local r5 = lastRun(db5)
    eq(#r5.keys, 1); eq(r5.keys[1], "core")
    eq(r5.feat.core.calls, 2); eq(r5.feat.core.ms, 0)
    eq(r5.feat.core.events["Zugzug says hi"].calls, 1, "plain words are kept as an event name")
    check(not table.concat(dump(db5), "\n"):find("Zugzug's key", 1, true), "a key that is not plain was saved")
    noErrors(c5)
    -- Game calls this client lacks: their numbers are left out and the run says which.
    local c6, P6, db6 = newPerf({ setup = function(cl)
        rawset(cl.env, "GetFramerate", nil)
        rawset(cl.env, "UpdateAddOnMemoryUsage", nil)
        rawset(cl.env, "IsPlayerMoving", nil)
        rawset(cl.env.C_Timer, "NewTicker", nil)
    end })
    c6:advance(40)
    local r6 = lastRun(db6)
    eq(#r6.samples, 1, "no ticker: only the first sample until Stop")
    check(r6.missing.GetFramerate and r6.missing.UpdateAddOnMemoryUsage and r6.missing["C_Timer.NewTicker"], "the run says what was missing")
    eq(fields(r6.samples[1]).fps, nil)
    P6.StopRecording()
    eq(#r6.samples, 2); eq(fields(r6.samples[2]).dt, "40")
    noErrors(c6)
    local c7, P7, db7 = newPerf({ setup = function(cl) rawset(cl.env, "GetAddOnMemoryUsage", nil) end })
    c7:advance(15.3)
    eq(fields(lastRun(db7).samples[2]).mem, nil)
    check(lastRun(db7).missing.GetAddOnMemoryUsage, "missing memory call noted")
    noErrors(c7)
end)

test("recorder: with the PE button hidden or not there, Stop sits just above the red dot", function()
    local c, P, db = newPerf({ noButton = true })
    local dot, stopB = button(c, "PocketProbeRecDot"), button(c, "PocketProbeRecStopButton")
    check(stopB:IsShown(), "Stop shows without a PE button")
    local dl, dr, dt, db_ = c._rect(dot)
    local l, r, t, b = c._rect(stopB)
    check(b > dt and b - dt < 20, "Stop is just above the dot")
    eq(r, dr, "in the same corner")
    check(r - l > 40, "big enough to tap: " .. (r - l))
    noErrors(c)
    -- The PE button made a moment after login is found.
    local hub = c.env.CreateFrame("Button", "PocketEssentialsHubButton", c.env.UIParent)
    hub:SetSize(64, 64)
    hub:SetPoint("TOPRIGHT", c.env.UIParent, "TOPRIGHT", -20, -200)
    c:advance(1.2)
    local hl = c._rect(hub)
    l, r = c._rect(stopB)
    check(r < hl and hl - r < 20, "Stop moved beside the PE button")
    eq(stopB:GetWidth(), 64)
    -- Hidden: back above the dot at once; shown: beside it again.
    hub:Hide()
    l, r, t, b = c._rect(stopB)
    check(b > dt and b - dt < 20 and r == dr, "Stop is above the dot while the PE button is hidden")
    hub:Show()
    l, r = c._rect(stopB)
    check(r < hl, "and beside it again")
    -- The round picture is Pocket Essentials' own file; the frames are made at load.
    noErrors(c)
    local c2, P2 = newPerf({ pe = false })
    check(rawget(c2.env, "PocketProbeRecDot") and rawget(c2.env, "PocketProbeRecStopButton"), "the frames are made at load, not when a recording starts")
    noErrors(c2)
end)

test("recorder with Pocket Essentials loaded: a play session records and stops cleanly, and the report reads it", function()
    local c, P, db = newPerf()
    c.world.perf.memory.PocketEssentials = 1200
    local minute = 0
    for step = 1, 40 do
        c.pe:work("questicons", "QUEST_LOG_UPDATE", 0.6, 3)
        c.pe:work("core", "BAG_UPDATE", 0.2, 4)
        if step == 5 then c:fire("PLAYER_STARTED_MOVING") end
        if step == 10 then c:enterCombat() end
        if step == 14 then c:leaveCombat() end
        if step == 20 then c:openMerchant() end
        if step == 22 then c:closeMerchant() end
        if step == 30 then c:openWorldMap(1429) end
        if step == 31 then c:closeWorldMap() end
        c.world.perf.pe[5] = c.world.perf.pe[5] + 2
        c:advance(15)
    end
    c:click(button(c, "PocketProbeRecStopButton"))
    noErrors(c)
    eq(P.Recording(), false); eq(c.pe.measuring, false)
    local r = lastRun(db)
    check(#r.samples >= 40 and #r.samples <= 42, "samples: " .. #r.samples)
    -- The reader takes the saved table as the device would write it.
    local out = table.concat(Reader.formatPerf(db), "\n")
    for _, part in ipairs({ "Performance recording", "Run 1 of 1", "10 min", "questicons", "QUEST_LOG_UPDATE", "in a fight", "at a vendor",
        "world map open", "moving", "In plain words" }) do
        check(out:find(part, 1, true), "the report lacks \"" .. part .. "\":\n" .. out)
    end
    check(not out:find("no per-feature numbers", 1, true), "the report has the per-feature numbers")
    -- An older Pocket Essentials: the report says the per-feature numbers are not there.
    local c2, P2, db2 = newPerf({ old = true })
    c2:advance(60)
    P2.StopRecording()
    noErrors(c2)
    check(table.concat(Reader.formatPerf(db2), "\n"):find("no per-feature numbers", 1, true), "the report says there are no per-feature numbers")
end)

---------------------------------------------------------------------------
-- Probe 0.7.0: the watchers (Watch.lua) and Clear saved results
---------------------------------------------------------------------------

local WATCH_EVENTS = { "ACTIONBAR_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_USABLE", "ACTIONBAR_UPDATE_STATE",
    "ACTIONBAR_SLOT_CHANGED", "SPELL_UPDATE_COOLDOWN", "UPDATE_BONUS_ACTIONBAR" }

-- The frame of Watch.lua that listens for the action bar events, or nil.
local function watchFrame(c)
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile and rec.addonFile:find("Watch.lua", 1, true) and rec.scripts.OnEvent then return rec end
    end
end

local function watchSaved() return { options = { auto = false } } end

test("watch: arm refused in a fight", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    local ok = P.WatchArm()
    eq(ok, false)
    eq(P.WatchArmed(), false)
    eq(P.WatchCurrent(), nil)
    eq(#saved.watch, 0, "nothing stored")
    check(P.status:find("out of a fight", 1, true), P.status)
    local rec = watchFrame(c)
    check(rec, "the watch frame is made at load")
    eq(next(rec.events), nil, "no event registered")
    noErrors(c)
end)

test("watch: arm and disarm", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local rec = watchFrame(c)
    eq(next(rec.events), nil, "nothing is registered before Arm")
    local changed = 0
    P.OnWatchChanged = function() changed = changed + 1 end
    eq(P.WatchArm(), true)
    eq(P.WatchArmed(), true)
    local cur = P.WatchCurrent()
    eq(cur, saved.watch[1])
    eq(#saved.watch, 1)
    check(type(cur.started) == "string" and cur.started ~= "", "started is stored")
    eq(cur.ended, nil)
    for _, key in ipairs({ "bar", "press", "events", "sweep" }) do eq(type(cur[key]), "table", key) end
    for _, event in ipairs(WATCH_EVENTS) do check(rec.events[event], event .. " registered while armed") end
    check(changed >= 1, "the panel is told")
    eq(P.WatchArm(), true, "a second Arm changes nothing")
    eq(#saved.watch, 1)
    c:fire("ACTIONBAR_UPDATE_USABLE")
    P.WatchDisarm()
    eq(P.WatchArmed(), false)
    eq(P.WatchCurrent(), nil)
    eq(cur.why, "disarmed")
    check(type(cur.ended) == "string" and cur.ended ~= "", "ended is stored")
    eq(next(rec.events), nil, "every event unregistered on Disarm")
    eq(cur.events.ACTIONBAR_UPDATE_USABLE.o, 1)
    c:fire("PLAYER_REGEN_DISABLED")
    eq(cur.events.ACTIONBAR_UPDATE_USABLE.o, 1, "nothing counted after Disarm")
    noErrors(c)
end)

test("watch: events counted in and out of a fight", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.WatchArm()
    for _, event in ipairs(WATCH_EVENTS) do c:fire(event); c:fire(event) end
    c:advance(10)
    c:enterCombat()
    for _, event in ipairs(WATCH_EVENTS) do c:fire(event); c:fire(event); c:fire(event) end
    c:advance(20)
    c:leaveCombat()
    c:advance(5)
    local cur = P.WatchCurrent()
    P.WatchDisarm()
    for _, event in ipairs(WATCH_EVENTS) do
        eq(cur.events[event].o, 2, event .. " out of a fight")
        eq(cur.events[event].c, 3, event .. " in a fight")
    end
    check(math.abs(cur.events._secs.c - 20) < 0.3, "seconds in a fight: " .. tostring(cur.events._secs.c))
    check(math.abs(cur.events._secs.o - 15) < 0.3, "seconds out of a fight: " .. tostring(cur.events._secs.o))
    noErrors(c)
end)

test("watch: reload ends it", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.WatchArm()
    c:advance(3)
    c:fire("PLAYER_LOGOUT")
    eq(saved.watch[1].why, "reload")
    check(saved.watch[1].ended, "ended at the logout")
    local c2, P2 = new({ saved = saved })
    c2:advance(5)
    eq(P2.WatchArmed(), false, "not armed again after the reload")
    eq(next(watchFrame(c2).events), nil)
    eq(#saved.watch, 1)
    -- An arming the logout never closed (the game stopped): closed at the next load.
    saved.watch[2] = { started = "2026-11-23 12:00:00", bar = {}, press = {}, events = {}, sweep = {} }
    local c3 = new({ saved = saved })
    eq(saved.watch[2].why, "reload")
    noErrors(c); noErrors(c2); noErrors(c3)
end)

test("watch: old file and trim to 3", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    eq(type(saved.watch), "table", "an old file gets an empty watch table")
    eq(#saved.watch, 0)
    noErrors(c)
    local list = {}
    for i = 1, 5 do list[i] = { started = "arming " .. i, ended = "x", why = "disarmed", bar = {}, press = {}, events = {}, sweep = {} } end
    local saved2 = { options = { auto = false }, watch = list }
    local c2, P2 = new({ saved = saved2 })
    eq(#saved2.watch, 3, "trimmed to 3")
    eq(saved2.watch[1].started, "arming 3", "the oldest are dropped")
    c2:advance(5)
    P2.WatchArm()
    eq(#saved2.watch, 3, "still 3 after a new arming")
    eq(saved2.watch[1].started, "arming 4")
    eq(saved2.watch[3], P2.WatchCurrent())
    noErrors(c2)
    local saved3 = { options = { auto = false }, watch = "broken" }
    local c3 = new({ saved = saved3 })
    eq(type(saved3.watch), "table")
    noErrors(c3)
end)

test("clear: refused in a fight", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.RunOne(P.trialById["own.show"])
    eq(cell(saved, "own.show", KEY_PRESS), "allowed")
    c:enterCombat(); c:advance(1)
    eq(P.ClearSaved(), false)
    eq(P.ClearSaved(), false, "a second tap in a fight is refused too")
    eq(cell(saved, "own.show", KEY_PRESS), "allowed", "nothing cleared")
    check(P.status:find("out of a fight", 1, true), P.status)
    noErrors(c)
end)

test("clear: first tap only arms, second within 5 s clears, after 5 s starts over", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.RunOne(P.trialById["own.show"])
    local changed = 0
    P.OnWatchChanged = function() changed = changed + 1 end
    eq(P.ClearSaved(), false, "the first tap only arms")
    eq(P.ClearPending(), true)
    eq(cell(saved, "own.show", KEY_PRESS), "allowed", "nothing cleared yet")
    c:advance(5.5)
    eq(P.ClearPending(), false, "after 5 seconds it starts over")
    check(changed >= 2, "the panel is told when it starts over")
    eq(P.ClearSaved(), false, "a tap after the 5 seconds arms again")
    c:advance(3)
    local ok = P.ClearSaved()
    eq(ok, true, "the second tap within 5 seconds clears")
    eq(P.ClearPending(), false)
    eq(next(saved.results), nil, "results emptied")
    eq(next(saved.last), nil)
    eq(next(saved.details), nil)
    eq(next(saved.situations), nil)
    eq(#saved.watch, 0)
    eq(#saved.perf.runs, 0)
    check(#saved.trials >= 40, "the trial list stays")
    eq(countLog(saved, "saved results cleared"), 1)
    noErrors(c)
end)

test("clear: options kept", function()
    local saved = { options = { auto = false, risky = true, vendor = false } }
    local c, P = new({ saved = saved })
    c:advance(5)
    P.RunOne(P.trialById["own.show"])
    P.ClearSaved(); c:advance(1); P.ClearSaved()
    eq(next(saved.results), nil)
    eq(saved.options.risky, true); eq(saved.options.vendor, false); eq(saved.options.auto, false)
    noErrors(c)
end)

test("clear: stops recording and watchers first", function()
    local c, P, db = newPerf()
    c:advance(20)
    eq(P.Recording(), true)
    P.WatchArm()
    local cur = P.WatchCurrent()
    eq(#db.perf.runs, 1)
    P.ClearSaved(); c:advance(1); P.ClearSaved()
    eq(P.Recording(), false, "the recording stopped first")
    eq(P.WatchArmed(), false, "the watchers stopped first")
    eq(cur.why, "cleared")
    eq(#db.perf.runs, 0)
    eq(#db.watch, 0)
    c:advance(60)
    eq(#db.perf.runs, 0, "no sample writes into the cleared table")
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    eq(#db.watch, 0)
    -- A guided trial waiting: called off and its frame put back before the clear.
    local saved = riskySaved()
    local c2, P2 = new({ saved = saved })
    c2:advance(5)
    P2.StartGuided(P2.trialById["bars.fadecast"]); c2:advance(1.7)
    eq(mainBar(c2):GetAlpha(), 0)
    P2.ClearSaved(); c2:advance(1); P2.ClearSaved()
    eq(mainBar(c2):GetAlpha(), 1, "put back first")
    eq(next(saved.guided), nil)
    noErrors(c); noErrors(c2)
end)

local function anchorBar(c, key) return c.env.GamepadMainActionBarFrame.PageUnit[key].Bar end

test("watch: bar callback names each anchor's bar", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    eq(#c.barCallbacks, 0, "no callback before Arm")
    P.WatchArm()
    eq(#c.barCallbacks, 1, "the callback is set on the first Arm")
    check(type(c.barCallbacks[1].owner) == "table", "the owner is a table of ours")
    local pageUnit = c.env.GamepadMainActionBarFrame.PageUnit
    c:setActiveBar(anchorBar(c, "LeftCenteredAnchor")); c:advance(1)
    c:setActiveBar(anchorBar(c, "RightCenteredAnchor"))
    c:setActiveBar(anchorBar(c, "BottomCenteredAnchor"))
    c:setActiveBar(pageUnit.TopCenteredAnchor.PossessBar)
    c:setActiveBar(anchorBar(c, "TopCenteredAnchor"))
    c:enterCombat()
    c:setActiveBar(anchorBar(c, "LeftCenteredAnchor"))
    c:setActiveBar(anchorBar(c, "TopCenteredAnchor"))
    c:leaveCombat()
    local cur = P.WatchCurrent()
    eq(cur.bar.left.o, 1); eq(cur.bar.left.c, 1)
    eq(cur.bar.right.o, 1); eq(cur.bar.both.o, 1); eq(cur.bar.other.o, 1)
    eq(cur.bar.main.o, 1); eq(cur.bar.main.c, 1)
    eq(#cur.bar.first, 7)
    eq(cur.bar.first[1], "t=0;left;o")
    eq(cur.bar.first[2], "t=1;right;o")
    eq(cur.bar.first[6], "t=1;left;c")
    -- At most 20 kept in order; the counts go on.
    for _ = 1, 30 do c:setActiveBar(anchorBar(c, "RightCenteredAnchor")) end
    eq(#cur.bar.first, 20)
    eq(cur.bar.right.o, 31)
    -- A second arming in the same session: the callback is not set twice, and counts go to the new one.
    P.WatchDisarm()
    c:setActiveBar(anchorBar(c, "LeftCenteredAnchor"))
    eq(cur.bar.left.o, 1, "nothing counted while not armed")
    P.WatchArm()
    eq(#c.barCallbacks, 1)
    c:setActiveBar(anchorBar(c, "LeftCenteredAnchor"))
    eq(P.WatchCurrent().bar.left.o, 1)
    eq(cur.bar.left.o, 1)
    for _, v in ipairs(dump(saved.watch)) do check(not v:find("table: ", 1, true), "no frame stored: " .. v) end
    eq(c:callsTo("GamepadBar.PageUnit:SetAlpha")[1], nil, "PageUnit's alpha is never written")
    noErrors(c)
end)

test("watch: GetActiveBar secret and error told apart", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.WatchArm()
    local hidden = {}
    c.world.secrets[hidden] = true
    c:setActiveBar(hidden)
    c.world.activeBarError = true
    c:setActiveBar(anchorBar(c, "LeftCenteredAnchor"))
    c.world.activeBarError = false
    c:setActiveBar(nil)
    local cur = P.WatchCurrent()
    eq(cur.bar.secret.o, 1)
    eq(cur.bar.error.o, 1)
    eq(cur.bar.other.o, 1, "no bar at all is 'other'")
    eq(cur.bar.left, nil)
    noErrors(c)
end)

test("watch: no PageUnit", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved, setup = function(cl) rawset(cl.env, "GamepadMainActionBarFrame", nil) end })
    c:advance(5)
    eq(P.WatchArm(), true, "Arm still works")
    local cur = P.WatchCurrent()
    eq(cur.bar.missing, "PageUnit")
    eq(cur.press.missing, "the bars' buttons")
    eq(cur.sweep.missing, "the main bar")
    c:enterCombat()
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    c:advance(2)
    eq(cur.events.ACTIONBAR_UPDATE_COOLDOWN.c, 1, "the events are still counted")
    eq(cur.sweep.result, nil)
    c:leaveCombat()
    P.WatchDisarm()
    noErrors(c)
    -- PageUnit there, without the callback method.
    local saved2 = watchSaved()
    local c2, P2 = new({ saved = saved2, setup = function(cl)
        rawset(cl.env.GamepadMainActionBarFrame.PageUnit, "RegisterActiveActionBarUpdatedCallback", nil)
    end })
    c2:advance(5)
    P2.WatchArm()
    eq(P2.WatchCurrent().bar.missing, "RegisterActiveActionBarUpdatedCallback")
    eq(P2.WatchCurrent().press.missing, nil)
    noErrors(c2)
end)

test("watch: press hook counts down and up per bar, in and out of a fight", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    c:pressButton("TopCenteredAnchor", 5, true)
    P.WatchArm()
    local cur = P.WatchCurrent()
    eq(cur.press.hooked, 32, "the eight buttons of each of the four bars")
    c:pressButton("TopCenteredAnchor", 5, true); c:pressButton("TopCenteredAnchor", 5, false)
    c:pressButton("BottomCenteredAnchor", 1, true)
    c:enterCombat()
    c:pressButton("LeftCenteredAnchor", 8, true); c:pressButton("LeftCenteredAnchor", 8, false)
    c:pressButton("TopCenteredAnchor", 2, true)
    c:leaveCombat()
    eq(cur.press.main.down.o, 1); eq(cur.press.main.up.o, 1); eq(cur.press.main.down.c, 1)
    eq(cur.press.both.down.o, 1)
    eq(cur.press.left.down.c, 1); eq(cur.press.left.up.c, 1)
    eq(cur.press.right, nil)
    eq(cur.press.kind, "boolean")
    eq(c.pressedStyles, 7, "the game's own style still runs")
    -- A secret or other value is counted apart, never compared.
    local hidden = {}
    c.world.secrets[hidden] = true
    c:pressButton("RightCenteredAnchor", 1, hidden)
    c:pressButton("RightCenteredAnchor", 1, 1)
    eq(cur.press.right.other.o, 2)
    eq(cur.press.kind, "boolean / secret / other")
    noErrors(c)
end)

test("watch: press hooks installed once", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    eq(P.WatchInstallPressHooks(), 32)
    eq(P.WatchInstallPressHooks(), 32, "a second call hooks nothing more")
    P.WatchArm(); P.WatchDisarm(); P.WatchArm()
    c:pressButton("TopCenteredAnchor", 1, true)
    eq(P.WatchCurrent().press.main.down.o, 1, "one press counts once")
    -- A button without the method is left alone.
    local saved2 = watchSaved()
    local c2, P2 = new({ saved = saved2, setup = function(cl)
        rawset(cl.barButtons.TopCenteredAnchor[1], "ApplyPressedStyle", nil)
    end })
    c2:advance(5)
    eq(P2.WatchInstallPressHooks(), 31)
    noErrors(c); noErrors(c2)
end)

test("watch: sweep runs once per arming, only in a fight, at most one check per second, stores no value", function()
    local saved = watchSaved()
    local checks = 0
    local c, P = new({ saved = saved, setup = function(cl)
        local get = cl.env.C_ActionBar.GetActionCooldown
        rawset(cl.env.C_ActionBar, "GetActionCooldown", function(...) checks = checks + 1 return get(...) end)
    end })
    c:advance(5)
    P.WatchArm()
    local cur = P.WatchCurrent()
    -- Out of a fight: nothing.
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    eq(checks, 0, "no check out of a fight")
    eq(#c.cooldownCalls, 0)
    -- In a fight, nothing on cooldown: checked, nothing done.
    c.world.actions[2].duration = 0
    c:enterCombat()
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    check(checks > 0, "checked in a fight")
    eq(#c.cooldownCalls, 0)
    local after = checks
    c.world.actions[2].duration = 8
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    eq(checks, after, "a second event within a second is not checked")
    c:advance(1.1)
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    eq(#c.cooldownCalls, 1, "the sweep ran")
    eq(c.cooldownCalls[1].method, "SetCooldownFromDurationObject")
    eq(c.cooldownCalls[1].frame, c.cooldowns[1].frame, "on square 1")
    check(button(c, "PocketProbeSweep"):IsShown(), "the squares show")
    eq(cur.sweep.result, "allowed")
    eq(cur.sweep.shownByItself, "yes")
    eq(cur.sweep.durClass, "readable")
    eq(cur.sweep.screenshot, "none", "not yet")
    c:advance(1.2)
    eq(c.shots, 1)
    eq(cur.sweep.screenshot, "taken")
    c:advance(8)
    check(not button(c, "PocketProbeSweep"):IsShown(), "hidden after 8 seconds")
    after = checks
    c:fire("ACTIONBAR_UPDATE_COOLDOWN"); c:advance(1.5); c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    eq(#c.cooldownCalls, 1, "once per arming")
    eq(checks, after, "done until the next Arm")
    for k, v in pairs(cur.sweep) do check(type(v) == "string" or k == "t", "only words are stored: " .. k) end
    c:leaveCombat()
    -- The next arming runs it again; a refusal is the result.
    P.WatchDisarm()
    c.world.cooldownModes.SetCooldownFromDurationObject = "blocked"
    P.WatchArm()
    c:enterCombat()
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    eq(#c.cooldownCalls, 2)
    eq(P.WatchCurrent().sweep.result, "blocked")
    eq(cell(saved, "after.SetCooldownFromDurationObject", KEY_FIGHT), nil, "not counted as an afterwards refusal")
    noErrors(c)
end)

test("watch: screenshot missing changes nothing else", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved, setup = function(cl) rawset(cl.env, "Screenshot", nil) end })
    c:advance(5)
    P.WatchArm()
    c:enterCombat()
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    c:advance(2)
    local cur = P.WatchCurrent()
    eq(cur.sweep.result, "allowed")
    eq(cur.sweep.shownByItself, "yes")
    eq(cur.sweep.screenshot, "none")
    eq(c.shots, nil)
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.7.0: the two guided bar trials
---------------------------------------------------------------------------

local NEXT_START = "Main bar will vanish in your next fight. Just play."
local NEXT_BIG = "Did your spells cast while the bar was invisible?"
local WHEELS_BIG = "Bars faded. Open the pet wheel (LB+LT), then a spell wheel. Then tap Probe."
local FOUR = { "TopCenteredAnchor", "LeftCenteredAnchor", "RightCenteredAnchor", "BottomCenteredAnchor" }

local function startFadeNext(c, P)
    P.StartGuided(P.trialById["bars.fadenext"])
    c:advance(0.5)
end

test("fadenext: refused in a fight", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local t = P.trialById["bars.fadenext"]
    eq(t.area, "Blizzard windows"); eq(t.kind, "guided"); check(t.manual and t.risky, "manual and risky")
    eq(t.short, "Fade for next fight")
    c:enterCombat(); c:advance(1)
    P.StartGuided(t)
    eq(saved.guided["bars.fadenext"], nil)
    check(P.status:find("bars.fadenext: not started, in combat", 1, true), P.status)
    eq(mainBar(c):GetAlpha(), 1)
    noErrors(c)
end)

test("fadenext: fades on fight start, reads back, puts back on fight end, then asks", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    c:click(showTrial(c, P, "bars.fadenext").ppRun)
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the panel closes at Start")
    local g = saved.guided["bars.fadenext"]
    eq(g.stage, "waitfight")
    eq(shownText(c, "PocketProbeBigMessage"), NEXT_START)
    check(P.status:find("Fade for next fight is waiting for your next fight", 1, true), P.status)
    c:advance(3.5)
    eq(shownText(c, "PocketProbeBigMessage"), NEXT_START, "still up before 4 seconds")
    c:advance(0.6)
    eq(shownText(c, "PocketProbeBigMessage"), nil, "gone after 4 seconds")
    eq(mainBar(c):GetAlpha(), 1, "nothing faded before the fight")
    local row = showTrial(c, P, "bars.fadenext")
    eq(row.ppRun.ppLabel:GetText(), "Cancel")
    check(not row.ppAnswer[1]:IsShown(), "no answers while it waits")
    c:click(button(c, "PocketProbeCloseButton"))
    c:advance(30)
    c:enterCombat()
    eq(mainBar(c):GetAlpha(), 0, "faded as the fight starts")
    eq(g.stage, "infight")
    c:advance(8)
    eq(mainBar(c):GetAlpha(), 0, "still faded in the fight")
    c:leaveCombat()
    eq(mainBar(c):GetAlpha(), 1, "put back as the fight ends")
    eq(g.stage, "ask")
    eq(shownText(c, "PocketProbeBigMessage"), NEXT_BIG)
    row = showTrial(c, P, "bars.fadenext")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Yes, they cast"); eq(row.ppAnswer[2].ppLabel:GetText(), "No")
    c:click(row.ppAnswer[1])
    eq(cell(saved, "bars.fadenext", KEY_PRESS), "yes, they cast")
    local msg = saved.last["bars.fadenext"].message
    for _, part in ipairs({ "main bar see-through 1 -> 0", "still invisible at the end: yes", "main bar presses in the fight: 0",
        "casts in the fight: 0", "old values put back" }) do
        check(msg:find(part, 1, true), "message lacks " .. part .. ": " .. msg)
    end
    eq(saved.guided["bars.fadenext"], nil)
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    -- The game showed the bar again by itself in the fight: noted.
    startFadeNext(c, P)
    c:enterCombat(); mainBar(c):SetAlpha(0.4); c:leaveCombat()
    P.AnswerGuided(P.trialById["bars.fadenext"], 2)
    eq(saved.last["bars.fadenext"].result, "no")
    check(saved.last["bars.fadenext"].message:find("still invisible at the end: no", 1, true), saved.last["bars.fadenext"].message)
    eq(mainBar(c):GetAlpha(), 1)
    noErrors(c)
end)

test("fadenext: refused write stored at once and put back when the fight ends", function()
    -- The game refuses the fade: the result at once, nothing asked, nothing left changed.
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    startFadeNext(c, P)
    local bar = mainBar(c)
    local set = bar.SetAlpha
    rawset(bar, "SetAlpha", function(self, a)
        if a == 0 then c:fire("ADDON_ACTION_BLOCKED", "PocketProbe", "SetAlpha()") return end
        return set(self, a)
    end)
    c:enterCombat()
    eq(saved.last["bars.fadenext"].result, "blocked")
    eq(detail(saved, "bars.fadenext").func, "SetAlpha()")
    eq(saved.guided["bars.fadenext"], nil, "nothing to ask")
    eq(bar:GetAlpha(), 1)
    c:leaveCombat(); c:advance(2)
    eq(shownText(c, "PocketProbeBigMessage"), nil)
    noErrors(c)
    -- The write leaves it at 0.5: "no effect", and it goes back.
    local saved2 = riskySaved()
    local c2, P2 = new({ saved = saved2 })
    c2:advance(5)
    startFadeNext(c2, P2)
    local bar2 = mainBar(c2)
    local set2 = bar2.SetAlpha
    rawset(bar2, "SetAlpha", function(self, a) return set2(self, a == 0 and 0.5 or a) end)
    c2:enterCombat()
    eq(saved2.last["bars.fadenext"].result, "no effect")
    check(saved2.last["bars.fadenext"].message:find("still 0.5 after setting it to 0", 1, true), saved2.last["bars.fadenext"].message)
    eq(bar2:GetAlpha(), 1, "put back")
    eq(saved2.guided["bars.fadenext"], nil)
    noErrors(c2)
    -- Faded; a put-back the game refuses in the fight is held and done when the fight ends.
    local saved3 = riskySaved()
    local c3, P3 = new({ saved = saved3 })
    c3:advance(5)
    startFadeNext(c3, P3)
    c3:enterCombat()
    eq(mainBar(c3):GetAlpha(), 0)
    c3.world.barAlphaBlocked = true
    P3.CancelGuided(P3.trialById["bars.fadenext"])
    eq(saved3.guided["bars.fadenext"].stage, "putback")
    eq(mainBar(c3):GetAlpha(), 0, "held in the fight")
    c3.world.barAlphaBlocked = false
    c3:leaveCombat(); c3:advance(2)
    eq(mainBar(c3):GetAlpha(), 1, "put back when the fight ends")
    eq(saved3.guided["bars.fadenext"], nil)
    noErrors(c3)
end)

test("fadenext: counts presses and casts", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    startFadeNext(c, P)
    c:pressButton("TopCenteredAnchor", 5, true); c:pressButton("TopCenteredAnchor", 5, false)
    c:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 133)
    c:enterCombat()
    c:pressButton("TopCenteredAnchor", 5, true); c:pressButton("TopCenteredAnchor", 5, false)
    c:pressButton("TopCenteredAnchor", 6, true); c:pressButton("TopCenteredAnchor", 6, false)
    c:pressButton("LeftCenteredAnchor", 1, true)
    c:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 133)
    c:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 133)
    c:fire("UNIT_SPELLCAST_SUCCEEDED", "target", "Cast-4", 99)
    local hidden = {}
    c.world.secrets[hidden] = true
    c:fire("UNIT_SPELLCAST_SUCCEEDED", hidden, "Cast-5", 1)
    c:leaveCombat()
    c:pressButton("TopCenteredAnchor", 5, true)
    c:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-6", 133)
    P.AnswerGuided(P.trialById["bars.fadenext"], 1)
    local msg = saved.last["bars.fadenext"].message
    check(msg:find("main bar presses in the fight: 2", 1, true), msg)
    check(msg:find("casts in the fight: 2", 1, true), msg)
    check(msg:find("casts unreadable: 1", 1, true), msg)
    check(not msg:find("Cast-", 1, true) and not msg:find("133", 1, true), "no cast or spell is stored: " .. msg)
    local rec
    for _, r in ipairs(c:frames()) do if r.events and r.events.UNIT_SPELLCAST_SUCCEEDED then rec = r end end
    eq(rec, nil, "the cast event is only listened to during the fight")
    noErrors(c)
end)

test("fadenext: Cancel, Stop, logout put back", function()
    for _, way in ipairs({ "cancel", "stop", "logout" }) do
        for _, when in ipairs({ "before", "in" }) do
            local saved = riskySaved()
            local c, P = new({ saved = saved })
            c:advance(5)
            startFadeNext(c, P)
            if when == "in" then c:enterCombat(); eq(mainBar(c):GetAlpha(), 0) end
            if way == "stop" then P.Stop()
            elseif way == "logout" then c:fire("PLAYER_LOGOUT")
            else P.CancelGuided(P.trialById["bars.fadenext"]) end
            eq(mainBar(c):GetAlpha(), 1, way .. " " .. when)
            eq(saved.guided["bars.fadenext"], nil, way .. " " .. when)
            eq(saved.results["bars.fadenext"], nil, way .. ": no answer")
            eq(shownText(c, "PocketProbeBigMessage"), nil, way .. " " .. when)
            if when == "in" then c:leaveCombat() end
            c:advance(2)
            eq(mainBar(c):GetAlpha(), 1, way .. " " .. when .. ": nothing faded afterwards")
            eq(shownText(c, "PocketProbeBigMessage"), nil, way .. " " .. when .. ": no question afterwards")
            noErrors(c, way .. " " .. when)
        end
    end
end)

test("fadenext: reload during fight puts back on next login", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    startFadeNext(c, P)
    c:enterCombat()
    eq(mainBar(c):GetAlpha(), 0)
    -- The reload: the logout could not put it back (the game went down); the next load calls it off.
    local c2, P2 = new({ saved = saved })
    eq(saved.guided["bars.fadenext"], nil)
    eq(countLog(saved, "bars.fadenext: called off; the reload put the main bar's see-through back"), 1)
    eq(mainBar(c2):GetAlpha(), 1)
    c2:enterCombat(); c2:leaveCombat(); c2:advance(2)
    eq(mainBar(c2):GetAlpha(), 1, "nothing waits for a fight after the reload")
    eq(shownText(c2, "PocketProbeBigMessage"), nil)
    noErrors(c2)
    -- A reload before any fight: called off too ("until a reload").
    local saved3 = riskySaved()
    local c3, P3 = new({ saved = saved3 })
    c3:advance(5)
    startFadeNext(c3, P3)
    local c4 = new({ saved = saved3 })
    eq(saved3.guided["bars.fadenext"], nil)
    eq(countLog(saved3, "bars.fadenext: called off by the reload"), 1)
    noErrors(c4)
end)

test("fadenext: never touches PageUnit", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    startFadeNext(c, P)
    c:enterCombat(); c:advance(3); c:leaveCombat()
    P.AnswerGuided(P.trialById["bars.fadenext"], 1)
    check(#c:callsTo("GamepadBar.TopCenteredAnchor.Bar:SetAlpha") >= 2, "the main bar was faded and put back")
    eq(#c:callsTo("GamepadBar.PageUnit:SetAlpha"), 0, "PageUnit's alpha is never written")
    eq(#c:callsTo("GamepadBar.TopCenteredAnchor:SetAlpha"), 0, "nor the anchor's")
    noErrors(c)
end)

test("wheels: refused in a fight", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local t = P.trialById["bars.wheels"]
    eq(t.area, "Blizzard windows"); eq(t.short, "Wheels on a faded bar"); check(t.closePanel and t.risky and t.manual, "flags")
    c:enterCombat(); c:advance(1)
    P.StartGuided(t)
    eq(saved.guided["bars.wheels"], nil)
    for _, key in ipairs(FOUR) do eq(anchorBar(c, key):GetAlpha(), 1) end
    noErrors(c)
end)

test("wheels: fades four and reads back", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    c:click(showTrial(c, P, "bars.wheels").ppRun)
    check(not rawget(c.env, "PocketProbePanel"):IsShown(), "the panel closes at Start")
    for _, key in ipairs(FOUR) do eq(anchorBar(c, key):GetAlpha(), 0, key) end
    local g = saved.guided["bars.wheels"]
    eq(g.stage, "ask")
    check(g.notes:find("four bars' see-through 1, 1, 1, 1 -> 0", 1, true), g.notes)
    eq(shownText(c, "PocketProbeBigMessage"), WHEELS_BIG)
    local row = showTrial(c, P, "bars.wheels")
    eq(row.ppAnswer[1].ppLabel:GetText(), "Wheel visible"); eq(row.ppAnswer[2].ppLabel:GetText(), "Wheel hidden")
    eq(#c:callsTo("GamepadBar.PageUnit:SetAlpha"), 0, "PageUnit's alpha is never written")
    noErrors(c)
    -- One bar does not take the fade: "no effect", the others go back.
    local saved2 = riskySaved()
    local c2, P2 = new({ saved = saved2, setup = function(cl)
        rawset(cl.env.GamepadMainActionBarFrame.PageUnit.RightCenteredAnchor.Bar, "SetAlpha", function() end)
    end })
    c2:advance(5)
    P2.StartGuided(P2.trialById["bars.wheels"])
    eq(saved2.last["bars.wheels"].result, "no effect")
    check(saved2.last["bars.wheels"].message:find("right bar still 1", 1, true), saved2.last["bars.wheels"].message)
    for _, key in ipairs(FOUR) do eq(anchorBar(c2, key):GetAlpha(), 1, key .. " put back") end
    eq(saved2.guided["bars.wheels"], nil)
    noErrors(c2)
end)

test("wheels: records up to two wheels (centre, size, effective alpha, shown) 0.2 s after open", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    c:openWheel("pet"); c:advance(1); c:closeWheel("pet")       -- before Start: not recorded
    P.StartGuided(P.trialById["bars.wheels"])
    c:openWheel("pet")
    c:advance(0.3)
    c:closeWheel("pet")
    c:openWheel("spell")
    c:advance(0.3)
    c:openWheel("petspell")                                      -- a third: not recorded
    c:advance(1)
    P.AnswerGuided(P.trialById["bars.wheels"], 1)
    eq(cell(saved, "bars.wheels", KEY_PRESS), "wheel visible")
    local msg = saved.last["bars.wheels"].message
    for _, part in ipairs({ "wheels seen: 2", "wheel 1 (pet wheel): centre 544,189, size 160 x 160, effective alpha 1, shown yes",
        "wheel 2 (bar wheel): centre 683,250, size 175 x 175, effective alpha 1, shown yes", "screenshot: taken",
        "bars still invisible at the answer: 4 of 4", "old values put back" }) do
        check(msg:find(part, 1, true), "message lacks " .. part .. ": " .. msg)
    end
    check(not msg:find("wheel 3", 1, true), msg)
    for _, key in ipairs(FOUR) do eq(anchorBar(c, key):GetAlpha(), 1, key .. " put back") end
    -- After the answer the hooks do nothing.
    c:openWheel("spell"); c:advance(1)
    noErrors(c)
    -- No wheel opened: said so.
    P.StartGuided(P.trialById["bars.wheels"])
    P.AnswerGuided(P.trialById["bars.wheels"], 2)
    check(saved.last["bars.wheels"].message:find("wheels seen: 0", 1, true), saved.last["bars.wheels"].message)
    noErrors(c)
end)

test("wheels: one screenshot 0.5 s after the first wheel", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.StartGuided(P.trialById["bars.wheels"])
    eq(c.shots, nil, "no picture at Start")
    c:openWheel("pet")
    c:advance(0.3)
    eq(c.shots, nil)
    c:advance(0.3)
    eq(c.shots, 1, "one picture half a second after the first wheel")
    c:openWheel("spell"); c:advance(2)
    eq(c.shots, 1, "none for the second wheel")
    noErrors(c)
    -- Without Screenshot nothing else changes.
    local saved2 = riskySaved()
    local c2, P2 = new({ saved = saved2, setup = function(cl) rawset(cl.env, "Screenshot", nil) end })
    c2:advance(5)
    P2.StartGuided(P2.trialById["bars.wheels"])
    c2:openWheel("pet"); c2:advance(1)
    P2.AnswerGuided(P2.trialById["bars.wheels"], 1)
    local msg = saved2.last["bars.wheels"].message
    check(msg:find("wheels seen: 1", 1, true) and msg:find("screenshot: none", 1, true), msg)
    noErrors(c2)
end)

test("wheels: puts four back on answer, Cancel, Stop, logout", function()
    for _, way in ipairs({ "answer", "cancel", "stop", "logout" }) do
        local saved = riskySaved()
        local c, P = new({ saved = saved })
        c:advance(5)
        P.StartGuided(P.trialById["bars.wheels"])
        for _, key in ipairs(FOUR) do eq(anchorBar(c, key):GetAlpha(), 0) end
        if way == "answer" then P.AnswerGuided(P.trialById["bars.wheels"], 2)
        elseif way == "stop" then P.Stop()
        elseif way == "logout" then c:fire("PLAYER_LOGOUT")
        else P.CancelGuided(P.trialById["bars.wheels"]) end
        for _, key in ipairs(FOUR) do eq(anchorBar(c, key):GetAlpha(), 1, way .. ": " .. key) end
        eq(saved.guided["bars.wheels"], nil, way)
        eq(shownText(c, "PocketProbeBigMessage"), nil, way)
        noErrors(c, way)
    end
    -- A reload while it waits: called off (the reload resets the bars).
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.StartGuided(P.trialById["bars.wheels"])
    local c2 = new({ saved = saved })
    eq(saved.guided["bars.wheels"], nil)
    eq(countLog(saved, "bars.wheels: called off; the reload put the four bars' see-through back"), 1)
    noErrors(c2)
end)

---------------------------------------------------------------------------
-- Probe 0.7.0: the floating Fight button and the recording's pause
---------------------------------------------------------------------------

local function floatFight(c) return button(c, "PocketProbeFloatFight") end

-- Advances until no pass runs (at most a minute).
local function untilIdle(c, P)
    for _ = 1, 600 do
        if not P.Busy() then return end
        c:advance(0.1)
    end
    error("the pass did not end", 2)
end

test("fight button: hidden out of a fight", function()
    local c, P, db = newPerf()
    c:advance(5)
    eq(P.Recording(), true)
    P.WatchArm()
    local f = floatFight(c)
    check(not f:IsShown(), "hidden out of a fight while recording and armed")
    eq(c._state(f).strata, "HIGH")
    eq(c._state(f).parent, c.UIParent)
    check(not f:IsProtected(), "a plain frame")
    c:enterCombat(); c:advance(1)
    check(f:IsShown(), "shown in the fight")
    c:leaveCombat()
    check(not f:IsShown(), "hidden as the fight ends")
    noErrors(c)
end)

test("fight button: hidden in a fight when not armed and not recording", function()
    local c, P = new({ saved = watchSaved() })
    c:advance(5)
    eq(P.Recording(), false)
    c:enterCombat(); c:advance(1)
    check(not floatFight(c):IsShown(), "never shown in normal play")
    c:leaveCombat()
    -- Armed, then disarmed in the fight: it goes.
    P.WatchArm()
    c:enterCombat()
    check(floatFight(c):IsShown())
    P.WatchDisarm()
    check(not floatFight(c):IsShown(), "hidden once neither armed nor recording")
    noErrors(c)
end)

test("fight button: shown in a fight when armed, and when recording", function()
    local c, P = new({ saved = watchSaved() })
    c:advance(5)
    P.WatchArm()
    c:enterCombat()
    local f = floatFight(c)
    check(f:IsShown(), "shown when armed")
    eq(P.floatFight.label:GetText(), "Fight")
    check(f:GetHeight() >= 40, "big enough for a finger")
    noErrors(c)
    local c2, P2 = newPerf()
    c2:advance(5)
    eq(P2.WatchArmed(), false)
    c2:enterCombat()
    check(floatFight(c2):IsShown(), "shown when recording")
    P2.StopRecording()
    check(not floatFight(c2):IsShown(), "hidden when the recording stops in the fight")
    noErrors(c2)
end)

test("fight button: placed beside Stop away from the PE button, or in Stop's spot", function()
    local c, P = newPerf()
    c:advance(5)
    c:enterCombat()
    local f, stop = floatFight(c), button(c, "PocketProbeRecStopButton")
    local fl, fr, ft, fb = c._rect(f)
    local sl, sr, st, sb = c._rect(stop)
    local hl = c._rect(c.hub)
    check(sl < hl, "Stop is left of the PE button (the PE button is on the right)")
    check(fr <= sl + 0.01, "Fight is left of Stop, away from the PE button")
    check(math.abs((ft + fb) / 2 - (st + sb) / 2) < 0.5, "on the same line")
    check(math.abs((fr - fl) - (sr - sl)) < 0.5 and math.abs((ft - fb) - (st - sb)) < 0.5, "as big as Stop")
    noErrors(c)
    -- No recording (armed only): Fight takes Stop's spot.
    local c2, P2 = newPerf()
    c2:advance(5)
    P2.StopRecording()
    P2.WatchArm()
    c2:enterCombat()
    local f2 = floatFight(c2)
    local l2, r2, t2, b2 = c2._rect(f2)
    eq(math.floor(l2 + 0.5), math.floor(sl + 0.5), "in Stop's spot: left")
    eq(math.floor(t2 + 0.5), math.floor(st + 0.5), "in Stop's spot: top")
    noErrors(c2)
    -- The PE button on the left: Fight right of Stop.
    local c3 = newPerf({ setup = function(cl)
        local hub = rawget(cl.env, "PocketEssentialsHubButton")
        hub:ClearAllPoints(); hub:SetPoint("TOPLEFT", cl.env.UIParent, "TOPLEFT", 20, -200)
    end })
    c3:advance(5)
    c3:enterCombat()
    local a = c3._rect(floatFight(c3))
    local _, sr3 = c3._rect(button(c3, "PocketProbeRecStopButton"))
    check(a >= sr3 - 0.01, "Fight is right of Stop when the PE button is on the left")
    noErrors(c3)
    -- No PE button: Stop above the red dot, Fight left of Stop.
    local c4 = newPerf({ noButton = true })
    c4:advance(5)
    c4:enterCombat()
    local _, r4 = c4._rect(floatFight(c4))
    local l4 = c4._rect(button(c4, "PocketProbeRecStopButton"))
    check(r4 <= l4 + 0.01, "Fight left of Stop above the dot")
    noErrors(c4)
end)

test("probe: Stop and Fight stay clear of every piece while the controller layout is placed", function()
    -- Pocket Essentials' own plan, from its addon folder in a client of its own.
    local pc = Client.new({ root = root, addonDir = root .. "/addons/PocketEssentials" })
    clients[#clients + 1] = pc
    local Plan = pc:loadAddon().LayoutPlan
    local SW, SH = 1365.33, 768
    local function overlap(a, b) return a[1] < b[3] and b[1] < a[3] and a[2] < b[4] and b[2] < a[4] end
    local function standIn(cl, size, placed)
        local layout = { opts = { panelSize = size } }
        function layout:HubSpot()
            if not placed then return nil end
            return Plan.HubSpot(size)
        end
        rawget(cl.env, "PocketEssentials").ControllerLayout = layout
        rawget(cl.env, "PocketEssentials").LayoutPlan = Plan
    end
    local function boxes(c)
        local out = {}
        for name, f in pairs({ Stop = button(c, "PocketProbeRecStopButton"), Fight = floatFight(c) }) do
            local l, r, t, b = c._rect(f)
            out[name] = { l = l, r = r, t = t, b = b, box = { l - SW / 2, b, r - SW / 2, t }, shown = f:IsShown() }
        end
        return out
    end
    -- The spot as the probe ran before this change (no controller layout).
    local base = newPerf({ screen = { SW, SH } })
    base:advance(5); base:enterCombat()
    local was = boxes(base)
    for _, size in ipairs(Plan.PANEL_SIZES) do
        local point, hx, hy = Plan.HubSpot(size)
        eq(point, "BOTTOMLEFT")
        -- slim = 0: the spots Plan.HubSpot(size) goes with (0.26.0: Slim bars are On when not said).
        local rects = Plan.Rects({ panelSize = size, slim = 0 })
        local c = newPerf({ screen = { SW, SH }, setup = function(cl)
            standIn(cl, size, true)
            cl.hub:ClearAllPoints()
            cl.hub:SetSize(76.8, 76.8)
            cl.hub:SetPoint(point, cl.env.UIParent, point, hx, hy)
        end })
        c:advance(5)
        c:enterCombat()
        local got = boxes(c)
        for name, g in pairs(got) do
            check(g.shown, name .. " is not showing at size " .. size)
            check(g.l >= 0 and g.r <= SW and g.b >= 0 and g.t <= SH, name .. " is off the screen at size " .. size)
            for piece, rect in pairs(rects) do
                -- Pocket Essentials 0.29.0: the game's Battle.net notification is a room only its
                -- PE button keeps clear of; nothing else moves for it.
                if piece ~= "Battle.net notification room" then
                    check(not overlap(g.box, rect), name .. " overlaps the " .. piece .. " at size " .. size)
                end
            end
        end
        check(got.Fight.l > got.Stop.r, "Fight is right of Stop")
        noErrors(c)
    end
    -- No spot: where it was before.
    local c2 = newPerf({ screen = { SW, SH }, setup = function(cl) standIn(cl, 100, false) end })
    c2:advance(5); c2:enterCombat()
    local now = boxes(c2)
    for _, name in ipairs({ "Stop", "Fight" }) do
        for _, k in ipairs({ "l", "r", "t", "b" }) do
            check(math.abs(now[name][k] - was[name][k]) < 0.01, name .. " moved without a spot")
        end
    end
    -- Pocket Essentials without the plan or the layout: also where it was.
    local c3 = newPerf({ screen = { SW, SH }, setup = function(cl)
        rawget(cl.env, "PocketEssentials").ControllerLayout = { HubSpot = function() return "BOTTOMLEFT", 10, 10 end }
    end })
    c3:advance(5); c3:enterCombat()
    eq(boxes(c3).Stop.l, was.Stop.l)
    noErrors(c3)
end)

test("fight button: tap during a recording pauses, runs the pass, resumes; next sample has dt=0 and p", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(20)
    local r = lastRun(db)
    c:enterCombat(); c:advance(12)
    -- The ticker's next turn (45 s after the start) falls inside the pass. (Probe 0.11.0: the pass is
    -- longer, so it starts 3 s later; its end no longer falls on a turn of the ticker.)
    local n0, at = #r.samples, c.now
    c:click(floatFight(c))
    eq(P.Recording(), true, "still recording")
    check(P.Busy(), "the pass runs")
    check(cell(db, "bars.spells", KEY_FIGHT_PRESS), "the first trial ran inside the tap")
    while P.Busy() do
        c:advance(0.1)
        if P.Busy() then eq(#r.samples, n0, "no sample while the pass runs") end
        check(c.now - at < 60, "the pass ends")
    end
    check(c.now - at > 2, "the pass took a while")
    -- No sample while the pass ran; then one that marks the pause.
    eq(#r.samples, n0 + 1, "one sample: the one after the pause")
    local s = fields(r.samples[#r.samples])
    eq(s.dt, "0")
    check(s.a:find("p", 1, true), "the pause's letter: " .. s.a)
    check(s.a:find("c", 1, true), "still in the fight: " .. s.a)
    eq(s.pe, nil, "no work counted for the pause")
    c:advance(16)
    local s2 = fields(r.samples[#r.samples])
    eq(#r.samples, n0 + 2)
    check(tonumber(s2.dt) > 0 and tonumber(s2.dt) <= 15.05, "the next sample covers only the time after the pause: " .. s2.dt)
    check(not s2.a:find("p", 1, true), "only the one sample has p")
    check(countLog(db, "recording paused for a pass"), "logged")
    noErrors(c)
end)

test("0.11.1: Run all safe and the panel's Fight tests run during a recording, which pauses and goes on", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    eq(P.Recording(), true)
    openPanel(c)
    eq(button(c, "PocketProbeRunAllButton").ppDisabled, false, "Run all safe is lit while recording")
    eq(button(c, "PocketProbeFightButton").ppDisabled, false, "Fight tests is lit while recording")
    c:click(button(c, "PocketProbeRunAllButton"))
    check(P.Busy(), "Run all safe runs: " .. tostring(P.status))
    eq(countLog(db, "recording paused"), 1)
    local r = db.perf.runs[#db.perf.runs]
    local n = #r.samples
    c:advance(4)
    eq(#r.samples, n, "no sample while the pass runs")
    untilIdle(c, P)
    eq(P.Recording(), true, "the recording goes on")
    eq(countLog(db, "recording goes on after"), 1)
    eq(cell(db, "own.show", KEY_PRESS), "allowed")
    -- The panel's Fight tests, in a fight.
    c:enterCombat(); c:advance(1)
    c:click(button(c, "PocketProbeFightButton"))
    check(P.Busy(), "Fight tests run: " .. tostring(P.status))
    eq(countLog(db, "recording paused"), 2)
    untilIdle(c, P)
    eq(P.Recording(), true)
    eq(countLog(db, "recording goes on after"), 2)
    check(P.status:find("^Fight tests done"), tostring(P.status))
    -- Stop in the middle of a pass: the recording goes on too.
    c:leaveCombat(); c:advance(3)
    P.RunAllSafe(); c:advance(1)
    P.Stop()
    eq(countLog(db, "recording goes on after"), 3)
    eq(c.reloads, 0)
    noErrors(c)
end)

test("fight button: second tap during a pass is ignored", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    c:click(floatFight(c))
    c:advance(0.5)
    c:click(floatFight(c))
    c:advance(0.5)
    c:click(floatFight(c))
    eq(countLog(db, "pass started"), 1, "one pass")
    untilIdle(c, P)
    noErrors(c)
    -- A pass the panel started (no recording): the tap does not take over.
    local c2, P2, db2 = new({ saved = watchSaved() })
    c2:advance(5)
    P2.WatchArm()
    c2:enterCombat(); c2:advance(1)
    P2.RunFightTests()
    c2:advance(0.5)
    c2:click(floatFight(c2))
    eq(countLog(db2, "pass started"), 1, "the running pass is left alone")
    eq(countLog(db2, "pass stopped"), 0)
    noErrors(c2)
    -- A guided trial in its timed steps (screenshots): not cut into.
    local saved3 = riskySaved()
    local c3, P3 = new({ saved = saved3 })
    c3:advance(5)
    P3.WatchArm()
    c3:enterCombat(); c3:advance(1)
    P3.StartGuided(P3.trialById["bars.fadecast"])
    eq(saved3.guided["bars.fadecast"].stage, "prepare")
    c3:click(floatFight(c3))
    eq(countLog(saved3, "pass started"), 0, "no pass during the timed steps")
    c3:advance(2)
    eq(saved3.guided["bars.fadecast"].stage, "ask")
    c3:click(floatFight(c3))
    eq(countLog(saved3, "pass started"), 1, "a guided trial waiting for its answer does not stop it")
    untilIdle(c3, P3)
    noErrors(c3)
end)

test("fight button: tick shown 3 s then usable again", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    local f = P.floatFight
    check(not f.tick:IsShown(), "no tick before")
    c:click(floatFight(c))
    untilIdle(c, P)
    check(f.tick:IsShown(), "the tick shows after the pass")
    eq(f.tick:GetAtlas(), "common-icon-checkmark")
    check(not f.label:IsShown(), "the label makes room for it")
    c:click(floatFight(c))
    eq(countLog(db, "pass started"), 1, "a tap while the tick shows does nothing")
    c:advance(3.1)
    check(not f.tick:IsShown(), "gone after 3 seconds")
    check(f.label:IsShown())
    c:click(floatFight(c))
    eq(countLog(db, "pass started"), 2, "a second tap in the same fight runs the pass again")
    untilIdle(c, P)
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.7.0: recorder fixes
---------------------------------------------------------------------------

test("perf: memory 0 stored as missing", function()
    local c, P, db = newPerf()
    c.world.perf.memory.PocketEssentials = 0
    c:advance(15.3)
    local r = lastRun(db)
    eq(fields(r.samples[#r.samples]).mem, ",10000,300", "a reading of 0 leaves the field empty")
    c.world.perf.memory.PocketEssentials, c.world.perf.memory.QuestieDB, c.world.perf.memory.PocketProbe = 0, 0, 0
    c:advance(15)
    eq(fields(r.samples[#r.samples]).mem, nil, "no reading at all: no mem field")
    noErrors(c)
end)

test("perf: first sample after a reload has r", function()
    local saved = {}
    local c = newPerf({ saved = saved })
    c:advance(20)
    c:fire("PLAYER_LOGOUT")
    local r = saved.perf.runs[1]
    for _, line in ipairs(r.samples) do check(not fields(line).a:find("r", 1, true), "no r before the reload") end
    local c2 = newPerf({ saved = saved, reload = true, setup = function(cl) cl.now = 1100 end })
    local n = #r.samples
    local s = fields(r.samples[n])
    eq(s.dt, "0")
    check(s.a:find("r", 1, true), "the first sample after the reload has r: " .. s.a)
    c2:advance(15.3)
    check(not fields(r.samples[n + 1]).a:find("r", 1, true), "only that one")
    -- A fresh run (not carried on) has no r.
    local c3, P3, db3 = newPerf()
    check(not fields(lastRun(db3).samples[1]).a:find("r", 1, true), "a new run's first sample has no r")
    noErrors(c); noErrors(c2); noErrors(c3)
end)

---------------------------------------------------------------------------
-- Probe 0.7.0: the panel's new rows, the Probe button out of the XP bar's way
---------------------------------------------------------------------------

test("panel: watch row arms and shows Watching", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local row = showTrial(c, P, "ctl.watch")
    eq(row.ppLabel:GetText(), "Watch my next fights")
    eq(row.ppChipText:GetText(), "Not watching")
    eq(row.ppRun.ppLabel:GetText(), "Arm")
    eq(row.ppRun.ppDisabled, false)
    c:click(row.ppRun)
    eq(P.WatchArmed(), true)
    eq(row.ppChipText:GetText(), "Watching, 0 min")
    eq(row.ppRun.ppLabel:GetText(), "Disarm")
    c:advance(125)
    c:click(button(c, "PocketProbeCloseButton"))
    row = showTrial(c, P, "ctl.watch")
    eq(row.ppChipText:GetText(), "Watching, 2 min", "the minutes as of the redraw")
    c:click(row)
    local detailsText
    for _, rec in ipairs(c:frames()) do
        if rec.frame == rawget(c.env, "PocketProbePanel") then
            for _, region in ipairs(rec.regions or {}) do
                local t = region.GetText and region:GetText()
                if type(t) == "string" and t:find("Details:", 1, true) then detailsText = t end
            end
        end
    end
    check(detailsText and detailsText:find("until Disarm or a reload", 1, true), "details: " .. tostring(detailsText))
    c:click(row.ppRun)
    eq(P.WatchArmed(), false)
    eq(row.ppRun.ppLabel:GetText(), "Arm")
    -- In a fight Arm is dim (it is refused there); a tab's count leaves the row out.
    c:enterCombat()
    eq(showTrial(c, P, "ctl.watch").ppRun.ppDisabled, true)
    noErrors(c)
end)

test("panel: clear row two taps", function()
    local saved = watchSaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    P.RunOne(P.trialById["own.show"])
    local row = showTrial(c, P, "ctl.clear")
    eq(row.ppLabel:GetText(), "Clear saved results")
    eq(row.ppRun.ppLabel:GetText(), "Clear")
    eq(row.ppChipText:GetText(), "1 result saved")
    c:click(row.ppRun)
    eq(row.ppRun.ppLabel:GetText(), "Tap again to clear")
    check(saved.results["own.show"], "not cleared by one tap")
    c:advance(5.5)
    eq(row.ppRun.ppLabel:GetText(), "Clear", "back after 5 seconds")
    c:click(row.ppRun)
    c:advance(1)
    c:click(row.ppRun)
    eq(next(saved.results), nil, "two taps clear")
    eq(row.ppRun.ppLabel:GetText(), "Clear")
    eq(row.ppChipText:GetText(), "Nothing saved")
    -- With the d-pad: A on the row's button.
    P.RunOne(P.trialById["own.show"])
    c:enterCombat()
    eq(showTrial(c, P, "ctl.clear").ppRun.ppDisabled, true, "dim in a fight")
    noErrors(c)
end)

test("panel: still fits its tabs at 1365 by 768 with the new rows and trials", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    local area = {}
    for _, t in ipairs(db.trials) do area[t.id] = t.area end
    eq(area["bars.fadenext"], "Blizzard windows"); eq(area["bars.wheels"], "Blizzard windows")
    eq(area["bars.spells"], "Blizzard windows", "moved to make room")
    eq(area["win.chat.create"], "Chat box", "moved to make room"); eq(area["win.chat.attach"], "Chat box")
    eq(area["bag.move"], "Bags and vendor", "moved to make room"); eq(area["bag.scale"], "Bags and vendor")
    openPanel(c)
    eq(math.floor(c.UIParent:GetWidth() + 0.5), 1365); eq(c.UIParent:GetHeight(), 768)
    eq(table.concat(tabLabels(P), "|"), "Errors|Graphics|Game calls 1|Game calls 2|Our own windows|Blizzard windows 1|Blizzard windows 2|"
        .. "Chat box|Bags and vendor|Controller and layout|Values 1|Values 2")
    local m = P.panelSizes
    local where = {}
    for _, page in ipairs(P.BuildPages(m.rowsFit)) do
        check(#page.entries <= m.rowsFit, page.label .. " has more rows than fit")
        for _, e in ipairs(page.entries) do where[e.id] = page.label end
    end
    eq(where["ctl.watch"], "Blizzard windows 2", "the watch row sits with the bar trials")
    eq(where["ctl.clear"], "Controller and layout")
    eq(where["bars.fadenext"], "Blizzard windows 2"); eq(where["bars.wheels"], "Blizzard windows 2")
    -- The tab counts leave the two rows out: they are not trials.
    for _, t in ipairs(P.panelTabs) do
        if t:IsShown() and t.ppName:GetText() == "Controller and layout" then eq(t.ppCount:GetText(), "0 / 6 run") end
    end
    noErrors(c)
end)

-- Probe 0.11.3: idle, the line under the Probe button is hidden (it sat over the game's windows).
test("the status line shows only while a pass runs; idle it is hidden", function()
    local c, P = new({ auto = false })
    c:advance(5)
    local line = button(c, "PocketProbeStatus")
    eq(line:IsShown(), false, "shown at login with nothing running")
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton"))
    c:advance(0.5)
    eq(line:IsShown(), true, "hidden while a pass runs")
    eq(button(c, "PocketProbeStopButton"):IsShown(), true)
    c:advance(120)
    eq(button(c, "PocketProbeStopButton"):IsShown(), false, "the pass did not end")
    eq(line:IsShown(), false, "still shown after the pass")
    noErrors(c)
end)

test("probe button at TOP 0,-28; big message and sweep squares follow it", function()
    local saved = riskySaved()
    local c, P = new({ saved = saved })
    c:advance(5)
    local point, rel, relPoint, x, y = button(c, "PocketProbeButton"):GetPoint(1)
    eq(point, "TOP"); eq(rel, c.UIParent); eq(relPoint, "TOP"); eq(x, 0); eq(y, -28)
    local _, _, statusTop = c._rect(button(c, "PocketProbeStatus"))
    local _, _, buttonTop, buttonBottom = c._rect(button(c, "PocketProbeButton"))
    eq(math.floor(768 - buttonTop + 0.5), 28, "24 lower than before")
    check(statusTop <= buttonBottom + 0.01, "the status line still sits under the button")
    local sp, srel, srelPoint, sx, sy = button(c, "PocketProbeSweep"):GetPoint(1)
    eq(sp, "TOPLEFT"); eq(srel, c.UIParent); eq(srelPoint, "TOP"); eq(sx, 230); eq(sy, -28)
    P.StartGuided(P.trialById["bars.wheels"])
    local _, _, bigTop = c._rect(button(c, "PocketProbeBigMessage"))
    eq(math.floor(768 - bigTop + 0.5), math.floor(768 * 0.19 + 24 + 0.5), "the big message 24 lower too")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.7.0, review fixes: the recording never stays paused, the Fight
-- button after a reload in a fight, Clear forgets the covered situations
---------------------------------------------------------------------------

-- The recording takes samples again: one more sample with dt > 0 within 16 s.
local function recordsAgain(c, r, where)
    local n = #r.samples
    c:advance(16)
    check(#r.samples > n, where .. ": no sample after the pause")
    local s = fields(r.samples[#r.samples])
    check(tonumber(s.dt) > 0, where .. ": the new sample covers time (" .. s.dt .. ")")
end

test("fight button: the recording resumes when RunFightTests raises", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    local real = P.RunFightTests
    P.RunFightTests = function() error("broken on purpose") end
    c:click(floatFight(c))
    check(countLog(db, "error in the probe: ") >= 1, "the error is logged")
    eq(P.floatFight.label:GetText(), "Fight", "the button is usable again")
    recordsAgain(c, lastRun(db), "raised")
    P.RunFightTests = real
    c:click(floatFight(c))
    eq(countLog(db, "pass started"), 1, "the next tap runs the pass")
    untilIdle(c, P)
    -- Remove the logged error so noErrors does not count it.
    for i = #db.log, 1, -1 do if db.log[i]:find("broken on purpose", 1, true) then table.remove(db.log, i) end end
    noErrors(c)
end)

test("fight button: the recording resumes when the fight ends mid-pass", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    local r = lastRun(db)
    c:click(floatFight(c))
    c:advance(2)
    c:leaveCombat()
    untilIdle(c, P)
    check(fields(r.samples[#r.samples]).a:find("p", 1, true), "the sample after the pause")
    recordsAgain(c, r, "fight ended")
    noErrors(c)
    -- A pass that never calls back (stand-in): the fight's end ends the pause.
    local c2, P2, db2 = newPerf({ saved = { options = { auto = false } } })
    c2:advance(5)
    c2:enterCombat(); c2:advance(1)
    P2.RunFightTests = function() return true end
    c2:click(floatFight(c2))
    local r2 = lastRun(db2)
    local n = #r2.samples
    c2:advance(16)
    eq(#r2.samples, n, "paused while it thinks the pass runs")
    c2:leaveCombat()
    recordsAgain(c2, r2, "no call back")
    noErrors(c2)
end)

test("fight button: the recording resumes when Stop is tapped during the pass", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    local r = lastRun(db)
    c:click(floatFight(c))
    c:advance(1)
    c:click(button(c, "PocketProbeStopButton"))
    eq(P.Busy(), false)
    check(fields(r.samples[#r.samples]).a:find("p", 1, true), "the sample after the pause")
    recordsAgain(c, r, "probe Stop")
    c:advance(3)
    c:click(floatFight(c))
    eq(countLog(db, "pass started"), 2, "the button works again")
    untilIdle(c, P)
    noErrors(c)
end)

test("fight button: the recorder's Stop during the pause ends cleanly", function()
    local c, P, db = newPerf({ saved = { options = { auto = false } } })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    local r = lastRun(db)
    c:click(floatFight(c))
    local n = #r.samples
    c:click(button(c, "PocketProbeRecStopButton"))
    eq(P.Recording(), false)
    eq(#r.samples, n, "no last sample for the pause")
    eq(r.why, "stopped")
    untilIdle(c, P)
    eq(#r.samples, n, "nothing written when the pass ends")
    check(not floatFight(c):IsShown(), "hidden: neither recording nor armed")
    -- A new recording records normally.
    P.StartRecording()
    recordsAgain(c, lastRun(db), "new recording")
    noErrors(c)
end)

test("fight button: a reload during the pass, in a fight, records and shows the button again", function()
    local saved = { options = { auto = false } }
    local c, P = newPerf({ saved = saved })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    c:click(floatFight(c))
    c:advance(1)
    local r = saved.perf.runs[1]
    local n = #r.samples
    c:fire("PLAYER_LOGOUT")
    eq(#r.samples, n, "no last sample for the pause at the logout")
    local c2, P2 = newPerf({ saved = saved, reload = true, setup = function(cl)
        cl.now = 1100
        cl.world.inCombat = true
    end })
    eq(P2.Recording(), true, "the run carries on")
    check(fields(r.samples[#r.samples]).a:find("r", 1, true), "marked as after a reload")
    check(floatFight(c2):IsShown(), "the button shows: the fight goes on after the reload")
    recordsAgain(c2, r, "after the reload")
    c2:click(floatFight(c2))
    eq(countLog(saved, "pass started"), 2, "it runs the pass")
    untilIdle(c2, P2)
    c2:leaveCombat()
    check(not floatFight(c2):IsShown())
    noErrors(c2)
end)

test("clear: the automatic passes run again after Clear", function()
    local saved = { options = { auto = true } }
    local c, P = new({ saved = saved })
    c:advance(25)
    eq(saved.situations[KEY_AUTO].passes, 1)
    P.ClearSaved(); c:advance(1); P.ClearSaved()
    eq(next(saved.situations), nil)
    c:enterCombat(); c:advance(0.5); c:leaveCombat(); c:advance(30)
    eq(saved.situations[KEY_AUTO] and saved.situations[KEY_AUTO].passes, 1, "the situation is covered again")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.9.0: the graphics list, "may an addon call this?", name shapes
---------------------------------------------------------------------------

-- Everything saved by the probe, as one text (to look for names in).
local function savedText(db)
    local parts = {}
    local function walk(v, depth)
        if depth > 8 then return end
        if type(v) == "table" then for k, x in pairs(v) do walk(k, depth + 1); walk(x, depth + 1) end
        elseif v ~= nil then parts[#parts + 1] = tostring(v) end
    end
    walk(db, 0)
    return table.concat(parts, "\n")
end

local function runOne(P, id) P.RunOne(P.trialById[id]) end

test("graphics list: value, default, flags and where stored for a present setting; 'not on this client' for an absent one", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        local info = {
            graphicsViewDistance = { "5", "3", true, false, false, false, false },
            graphicsSSAO = { "2", "1", false, true, true, true, true },
            maxFPS = { "0", "0", false, false, false, false, false },
        }
        rawset(cl.env.C_CVar, "GetCVarInfo", function(name)
            local i = info[name]
            if i then return unpack(i) end
            return nil
        end)
    end })
    c:advance(5)
    runOne(P, "gfx.list")
    local msg = db.last["gfx.list"].message
    check(msg:find("graphicsViewDistance 5 (default 3, per account)", 1, true), msg)
    check(msg:find("graphicsSSAO 2 (default 1, per character, secure, read-only, locked)", 1, true), msg)
    check(msg:find("maxFPS 0 (default 0)", 1, true), msg)
    check(msg:find("graphicsShadowQuality not on this client", 1, true), msg)
    for _, name in ipairs({ "graphicsGroundClutter", "graphicsViewDistance", "graphicsShadowQuality", "graphicsParticleDensity",
        "graphicsSpellDensity", "graphicsSSAO", "graphicsLiquidDetail", "maxFPS", "useMaxFPS", "raidGraphicsGroundClutter",
        "raidGraphicsViewDistance", "raidGraphicsShadowQuality", "raidGraphicsParticleDensity", "raidGraphicsSpellDensity",
        "raidGraphicsSSAO", "raidGraphicsLiquidDetail", "RAIDsettingsEnabled", "groundEffectDensity", "groundEffectDist",
        "weatherDensity", "farclip", "shadowMode", "particleDensity" }) do
        check(msg:find(name, 1, true), name .. " missing from the list")
    end
    check(not msg:find("%.%.%.$"), "the list was cut short")
    eq(cell(db, "gfx.list", KEY_PRESS), "3 found, 20 not on this client")
    noErrors(c)
end)

test("graphics list: a secret value is 'unreadable'; a client without GetCVarInfo says so", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        local s = cl:secret("4")
        rawset(cl.env.C_CVar, "GetCVarInfo", function(name)
            if name == "farclip" then return s, "1", false, false, false, false, false end
            return nil
        end)
    end })
    c:advance(5)
    runOne(P, "gfx.list")
    check(db.last["gfx.list"].message:find("farclip unreadable", 1, true), db.last["gfx.list"].message)
    local c2, P2, db2 = new({ auto = false, setup = function(cl) rawset(cl.env.C_CVar, "GetCVarInfo", nil) end })
    c2:advance(5)
    runOne(P2, "gfx.list")
    eq(cell(db2, "gfx.list", KEY_PRESS), "missing")
    noErrors(c); noErrors(c2)
end)

-- A client where the nine calls exist, each logging when it is called; world.refuse[name] = "forbidden" | "blocked"
-- makes that call raise the game's refusal inside it.
local CALLS = {
    { id = "call.decline", name = "DeclineGroup" }, { id = "call.accept", name = "AcceptGroup" },
    { id = "call.duel", name = "CancelDuel" }, { id = "call.res", name = "AcceptResurrect" },
    { id = "call.summon", name = "C_SummonInfo.ConfirmSummon" }, { id = "call.complete", name = "CompleteQuest" },
    { id = "call.reward", name = "GetQuestReward" }, { id = "call.acceptquest", name = "AcceptQuest" },
    { id = "call.repair", name = "RepairAllItems" },
}

local function callClient(opts)
    opts = opts or {}
    local made, refuse = {}, opts.refuse or {}
    local c, P, db = new({ auto = false, setup = function(cl)
        local env = cl.env
        local function make(name)
            return function(...)
                local args = {}
                for i = 1, select("#", ...) do args[i] = tostring((select(i, ...))) end
                made[#made + 1] = name .. "(" .. table.concat(args, ",") .. ")"
                if refuse[name] == "forbidden" then cl:fire("ADDON_ACTION_FORBIDDEN", "PocketProbe", name .. "()") end
                if refuse[name] == "blocked" then cl:fire("ADDON_ACTION_BLOCKED", "PocketProbe", name .. "()") end
                if refuse[name] == "error" then error("boom") end
            end
        end
        for _, spec in ipairs(CALLS) do
            if opts.without and opts.without[spec.name] then
                if spec.name:find("%.") then rawset(env.C_SummonInfo, "ConfirmSummon", nil) else rawset(env, spec.name, nil) end
            else
                if spec.name:find("%.") then
                    local ns, fn = spec.name:match("^(.-)%.(.*)$")
                    env[ns] = env[ns] or {}
                    rawset(env[ns], fn, make(spec.name))
                else
                    rawset(env, spec.name, make(spec.name))
                end
            end
        end
        rawset(env.C_SummonInfo, "GetSummonConfirmTimeLeft", function() return opts.summonLeft or 0 end)
        rawset(env, "UnitIsDeadOrGhost", function() return opts.dead or false end)
        rawset(env, "IsInGroup", function() return opts.grouped or false end)
        rawset(env, "ResurrectGetOfferer", function() return nil end)
        if opts.setup then opts.setup(cl) end
    end })
    c:advance(5)
    return c, P, db, made
end

test("may an addon call this: with nothing to act on, each call is made once and reads 'allowed'", function()
    local c, P, db, made = callClient()
    for _, spec in ipairs(CALLS) do
        runOne(P, spec.id)
        eq(cell(db, spec.id, KEY_PRESS), "allowed", spec.id)
    end
    eq(table.concat(made, " "), "DeclineGroup() AcceptGroup() CancelDuel() AcceptResurrect() C_SummonInfo.ConfirmSummon() "
        .. "CompleteQuest() GetQuestReward(0) AcceptQuest() RepairAllItems(false)")
    noErrors(c)
end)

test("may an addon call this: a refusal by the game reads 'forbidden' or 'blocked' and says so", function()
    local c, P, db = callClient({ refuse = { DeclineGroup = "forbidden", CancelDuel = "blocked" } })
    runOne(P, "call.decline")
    eq(cell(db, "call.decline", KEY_PRESS), "forbidden")
    check(db.last["call.decline"].message:find("refused by the game", 1, true), db.last["call.decline"].message)
    runOne(P, "call.duel")
    eq(cell(db, "call.duel", KEY_PRESS), "blocked")
    runOne(P, "call.res")
    eq(cell(db, "call.res", KEY_PRESS), "allowed")
    noErrors(c)
end)

test("may an addon call this: an error in the call reads 'error: <message>'", function()
    local c, P, db = callClient({ refuse = { CompleteQuest = "error" } })
    runOne(P, "call.complete")
    check(tostring(cell(db, "call.complete", KEY_PRESS)):find("^error: .*boom"), tostring(cell(db, "call.complete", KEY_PRESS)))
    noErrors(c)
end)

test("may an addon call this: a function the client does not have is 'missing'", function()
    local c, P, db, made = callClient({ without = { RepairAllItems = true, ["C_SummonInfo.ConfirmSummon"] = true } })
    runOne(P, "call.repair")
    eq(cell(db, "call.repair", KEY_PRESS), "missing")
    check(db.last["call.repair"].message:find("not on this client", 1, true), db.last["call.repair"].message)
    runOne(P, "call.summon")
    eq(cell(db, "call.summon", KEY_PRESS), "missing")
    eq(#made, 0, "nothing was called")
    noErrors(c)
end)

test("may an addon call this: each call refuses to run while there is something for it to act on", function()
    local function notRun(id, opts, reason, spec)
        local c, P, db, made = callClient(opts)
        runOne(P, id)
        local got = tostring(cell(db, id, KEY_PRESS))
        check(got:find("^not run: ") and got:find(reason, 1, true), id .. ": " .. got)
        eq(#made, 0, id .. " must not call anything")
        noErrors(c)
    end
    local function popup(which) return { setup = function(cl) cl.world.popups[which] = true end } end
    notRun("call.decline", popup("PARTY_INVITE"), "invite")
    notRun("call.accept", popup("PARTY_INVITE"), "invite")
    notRun("call.accept", { grouped = true }, "group")
    notRun("call.duel", popup("DUEL_REQUESTED"), "duel")
    notRun("call.res", { dead = true }, "dead")
    notRun("call.res", popup("RESURRECT"), "resurrect")
    notRun("call.res", popup("RESURRECT_NO_TIMER"), "resurrect")
    notRun("call.summon", { summonLeft = 40 }, "summon")
    notRun("call.summon", popup("CONFIRM_SUMMON"), "summon")
    for _, id in ipairs({ "call.complete", "call.reward", "call.acceptquest" }) do
        notRun(id, { setup = function(cl) cl.env.QuestFrame:Show() end }, "quest window")
        notRun(id, { setup = function(cl) cl.env.GossipFrame:Show() end }, "quest window")
    end
    notRun("call.repair", { setup = function(cl) cl.env.MerchantFrame:Show() end }, "vendor")
end)

test("may an addon call this: a guard state that cannot be read is 'not run'", function()
    local function notRun(id, opts)
        local c, P, db, made = callClient(opts)
        runOne(P, id)
        check(tostring(cell(db, id, KEY_PRESS)):find("^not run: "), id .. ": " .. tostring(cell(db, id, KEY_PRESS)))
        eq(#made, 0, id .. " must not call anything")
    end
    notRun("call.decline", { setup = function(cl) rawset(cl.env, "StaticPopup_Visible", nil) end })
    notRun("call.res", { setup = function(cl) rawset(cl.env, "UnitIsDeadOrGhost", function() return cl:secret(false) end) end })
    notRun("call.summon", { setup = function(cl) rawset(cl.env.C_SummonInfo, "GetSummonConfirmTimeLeft", function() return cl:secret(0) end) end })
    notRun("call.accept", { setup = function(cl) rawset(cl.env, "IsInGroup", function() return cl:secret(false) end) end })
    notRun("call.repair", { setup = function(cl) rawset(cl.env, "MerchantFrame", nil) end })
end)

test("read-only trials: BackFillMessage is only looked for; the quest answers are read with no quest window", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        cl.world.backfilled = 0
        rawset(cl.env, "QuestGetAutoAccept", function() return nil end)
        rawset(cl.env, "QuestFlagsPVP", function() return false end)
    end })
    c:advance(5)
    local frame = c.env.ChatFrame1
    check(frame, "the stand-in has ChatFrame1")
    local called = 0
    frame.BackFillMessage = function() called = called + 1 end
    runOne(P, "read.backfill")
    eq(cell(db, "read.backfill", KEY_PRESS), "exists")
    eq(called, 0, "BackFillMessage is never called")
    frame.BackFillMessage = nil
    runOne(P, "read.backfill")
    eq(cell(db, "read.backfill", KEY_PRESS), "missing")
    runOne(P, "read.quest")
    eq(cell(db, "read.quest", KEY_PRESS), "auto-accept nil, PvP flag false")
    c.env.QuestFrame:Show()
    runOne(P, "read.quest")
    check(tostring(cell(db, "read.quest", KEY_PRESS)):find("^not run: a quest window"), tostring(cell(db, "read.quest", KEY_PRESS)))
    noErrors(c)
end)

test("name shapes: lengths and the places of spaces and dashes, never the name", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        rawset(cl.env, "UnitName", function(unit)
            if unit == "player" then return "Zugzug Mcname", nil end
            if unit == "party1" then return "Whisperer Longer", "Realmish" end
            return nil
        end)
        rawset(cl.env, "UnitIsUnit", function(a, b) return a == b end)
        rawset(cl.env, "IsInGroup", function() return true end)
        rawset(cl.env, "IsInRaid", function() return false end)
        rawset(cl.env, "IsInGuild", function() return true end)
        cl.world.social.friends = { { name = "Broken Fang-Realmish", guid = "G1" } }
        cl.world.social.guild = { { name = "Wolf Pelt-Realmish", guid = "G2" } }
        cl.world.guild = "Guild"
    end })
    c:advance(5)
    runOne(P, "read.names")
    local msg = db.last["read.names"].message
    check(msg:find("player: 13 bytes, space at 7, no dash, no realm return", 1, true), msg)
    check(msg:find("group member: 16 bytes, space at 10, no dash, realm returned separately", 1, true), msg)
    check(msg:find("friend: 20 bytes, space at 7, dash at 12", 1, true), msg)
    check(msg:find("guild member: 18 bytes, space at 5, dash at 10", 1, true), msg)
    local text = savedText(db)
    for _, word in ipairs({ "Zugzug", "Mcname", "Whisperer", "Longer", "Broken", "Fang", "Wolf", "Pelt", "Realmish" }) do
        check(not text:find(word, 1, true), "the saved file holds the name part " .. word)
    end
    noErrors(c)
end)

test("name shapes: nobody to look at is said, not guessed", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        rawset(cl.env, "IsInGroup", function() return false end)
        rawset(cl.env, "IsInGuild", function() return false end)
        cl.world.social.friends = {}
    end })
    c:advance(5)
    runOne(P, "read.names")
    local msg = db.last["read.names"].message
    check(msg:find("group member: none", 1, true) and msg:find("friend: no friends", 1, true)
        and msg:find("guild member: not in a guild", 1, true), msg)
    check(msg:find("BNConnected: true", 1, true), msg)
    noErrors(c)
end)

-- Final review: "function missing" is not "nobody there"; what BNConnected() answers.
test("name shapes: a missing function is said apart from an empty list; BNConnected's answer", function()
    local c, P, db = new({ auto = false, setup = function(cl)
        rawset(cl.env, "IsInGroup", function() return false end)
        rawset(cl.env, "IsInGuild", function() return true end)
        rawset(cl.env, "GetGuildRosterInfo", nil)
        rawset(cl.env.C_FriendList, "GetNumFriends", nil)
        rawset(cl.env, "BNConnected", function() return false end)
    end })
    c:advance(5)
    runOne(P, "read.names")
    local msg = db.last["read.names"].message
    check(msg:find("friend: function missing", 1, true), msg)
    check(msg:find("guild member: function missing", 1, true), msg)
    check(msg:find("BNConnected: false", 1, true), msg)
    local c2, P2, db2 = new({ auto = false, setup = function(cl) rawset(cl.env, "BNConnected", nil) end })
    c2:advance(5)
    runOne(P2, "read.names")
    check(db2.last["read.names"].message:find("BNConnected: missing", 1, true), db2.last["read.names"].message)
    local c3, P3, db3 = new({ auto = false, setup = function(cl)
        rawset(cl.env, "BNConnected", function() return cl:secret(true) end)
    end })
    c3:advance(5)
    runOne(P3, "read.names")
    check(db3.last["read.names"].message:find("BNConnected: unreadable", 1, true), db3.last["read.names"].message)
    noErrors(c); noErrors(c2); noErrors(c3)
end)

-- Final review: a press in a fight could read "blocked" for a reason that has nothing to do with
-- the call, so the call trials refuse in a fight (or when that cannot be read).
test("may an addon call this: in a fight, or when that cannot be read, no call is made", function()
    for _, how in ipairs({ "fight", "unreadable", "missing" }) do
        local c, P, db, made = callClient({ setup = function(cl)
            if how == "unreadable" then rawset(cl.env, "InCombatLockdown", function() return cl:secret(false) end) end
            if how == "missing" then rawset(cl.env, "InCombatLockdown", nil) end
        end })
        if how == "fight" then c:enterCombat() end
        for _, spec in ipairs(CALLS) do
            runOne(P, spec.id)
            eq(db.last[spec.id] and db.last[spec.id].result, "not run: in a fight", how .. ": " .. spec.id)
        end
        eq(#made, 0, how .. ": called " .. table.concat(made, " "))
        if how == "fight" then
            c:leaveCombat()
            runOne(P, "call.decline")
            eq(db.last["call.decline"].result, "allowed", "after the fight")
        end
    end
end)

test("may an addon call this: every kind of duel box stops CancelDuel", function()
    for _, which in ipairs({ "DUEL_REQUESTED", "DUEL_TO_THE_DEATH_REQUESTED", "DUEL_TO_THE_DEATH_REQUESTED_CONFIRM",
        "DUEL_TO_THE_DEATH_CHALLENGE_CONFIRM" }) do
        local c, P, db, made = callClient({ setup = function(cl) cl.world.popups[which] = true end })
        runOne(P, "call.duel")
        check(tostring(cell(db, "call.duel", KEY_PRESS)):find("^not run: a duel box"), which .. ": " .. tostring(cell(db, "call.duel", KEY_PRESS)))
        eq(#made, 0, which)
    end
    local c, P, db, made = callClient({ setup = function(cl) rawset(cl.env, "StaticPopup_Visible", function(w)
        if w == "DUEL_TO_THE_DEATH_REQUESTED_CONFIRM" then return cl:secret("x") end end) end })
    runOne(P, "call.duel")
    check(tostring(cell(db, "call.duel", KEY_PRESS)):find("^not run: "), "an unreadable box is not run")
    eq(#made, 0)
end)

test("may an addon call this: a duel requested and not finished stops CancelDuel even with no box", function()
    local c, P, db, made = callClient()
    c:fire("DUEL_REQUESTED", "Someone")
    runOne(P, "call.duel")
    check(tostring(cell(db, "call.duel", KEY_PRESS)):find("^not run: a duel was requested"), tostring(cell(db, "call.duel", KEY_PRESS)))
    eq(#made, 0)
    c:fire("DUEL_FINISHED")
    runOne(P, "call.duel")
    eq(cell(db, "call.duel", KEY_PRESS), "allowed")
    eq(#made, 1)
    c:fire("DUEL_REQUESTED", c:secret("x")); c:fire("DUEL_REQUESTED")
    noErrors(c)
end)

test("may an addon call this: a resurrection offered with no box shown stops AcceptResurrect", function()
    local c, P, db, made = callClient({ setup = function(cl) rawset(cl.env, "ResurrectGetOfferer", function() return "Someone" end) end })
    runOne(P, "call.res")
    check(tostring(cell(db, "call.res", KEY_PRESS)):find("^not run: someone is offering"), tostring(cell(db, "call.res", KEY_PRESS)))
    eq(#made, 0)
    local c2, P2, db2, made2 = callClient({ setup = function(cl) rawset(cl.env, "ResurrectGetOfferer", nil) end })
    runOne(P2, "call.res")
    check(tostring(cell(db2, "call.res", KEY_PRESS)):find("^not run: "), "a missing offerer function is not run")
    local c3, P3, db3 = callClient({ setup = function(cl) rawset(cl.env, "ResurrectGetOfferer", function() return cl:secret("x") end) end })
    runOne(P3, "call.res")
    check(tostring(cell(db3, "call.res", KEY_PRESS)):find("^not run: "), "an unreadable offerer is not run")
    eq(#made2, 0)
end)

test("may an addon call this: an invite that arrived stops both group calls until it is cancelled, joined or old", function()
    local c, P, db, made = callClient()
    c:fire("PARTY_INVITE_REQUEST", "Inviter")
    for _, id in ipairs({ "call.decline", "call.accept" }) do
        runOne(P, id)
        check(tostring(cell(db, id, KEY_PRESS)):find("^not run: a group invite arrived"), id .. ": " .. tostring(cell(db, id, KEY_PRESS)))
    end
    eq(#made, 0)
    c:fire("PARTY_INVITE_CANCEL")
    runOne(P, "call.decline")
    eq(cell(db, "call.decline", KEY_PRESS), "allowed")
    -- Joined: the roster update with the player now grouped clears it.
    c:fire("PARTY_INVITE_REQUEST", "Inviter")
    c:fire("GROUP_ROSTER_UPDATE")
    runOne(P, "call.decline")
    check(tostring(cell(db, "call.decline", KEY_PRESS)):find("^not run"), "still grouped-less: still waiting")
    -- Old: 70 seconds on.
    c:advance(71)
    runOne(P, "call.decline")
    eq(cell(db, "call.decline", KEY_PRESS), "allowed")
    c:fire("PARTY_INVITE_REQUEST", c:secret("x")); c:fire("PARTY_INVITE_CANCEL", nil)
    noErrors(c)
    local c2, P2, db2 = callClient({ grouped = true })
    c2:fire("PARTY_INVITE_REQUEST", "Inviter"); c2:fire("GROUP_ROSTER_UPDATE")
    runOne(P2, "call.decline")
    eq(cell(db2, "call.decline", KEY_PRESS), "allowed", "joining clears the mark")
end)

test("may an addon call this: a summon that arrived stops ConfirmSummon until cancelled; a missing reader is named", function()
    local c, P, db, made = callClient()
    c:fire("CONFIRM_SUMMON")
    runOne(P, "call.summon")
    check(tostring(cell(db, "call.summon", KEY_PRESS)):find("^not run: a summon arrived"), tostring(cell(db, "call.summon", KEY_PRESS)))
    c:fire("CANCEL_SUMMON")
    runOne(P, "call.summon")
    eq(cell(db, "call.summon", KEY_PRESS), "allowed")
    local c2, P2, db2 = callClient({ without = {}, setup = function(cl) rawset(cl.env.C_SummonInfo, "GetSummonConfirmTimeLeft", nil) end })
    runOne(P2, "call.summon")
    eq(cell(db2, "call.summon", KEY_PRESS), "missing")
    check(db2.last["call.summon"].message:find("GetSummonConfirmTimeLeft", 1, true), db2.last["call.summon"].message)
end)

test("may an addon call this: a vendor that can repair stops RepairAllItems; the allowed detail says what was seen", function()
    local c, P, db, made = callClient({ setup = function(cl) rawset(cl.env, "CanMerchantRepair", function() return true end) end })
    runOne(P, "call.repair")
    check(tostring(cell(db, "call.repair", KEY_PRESS)):find("^not run: a vendor can repair"), tostring(cell(db, "call.repair", KEY_PRESS)))
    eq(#made, 0)
    local c2, P2, db2, made2 = callClient({ setup = function(cl) rawset(cl.env, "CanMerchantRepair", function() return cl:secret(false) end) end })
    runOne(P2, "call.repair")
    check(tostring(cell(db2, "call.repair", KEY_PRESS)):find("^not run: "), "unreadable is not run")
    local c3, P3, db3, made3 = callClient({ setup = function(cl) rawset(cl.env, "CanMerchantRepair", nil) end })
    runOne(P3, "call.repair")
    eq(cell(db3, "call.repair", KEY_PRESS), "allowed", "an absent CanMerchantRepair does not stop it")
    check(db3.last["call.repair"].message:find("no refusal seen (a silent refusal would look the same)", 1, true), db3.last["call.repair"].message)
end)

test("Run all safe and the fight tests never make one of the nine calls", function()
    local c, P, db, made = callClient()
    openPanel(c)
    c:click(button(c, "PocketProbeRunAllButton")); c:advance(40)
    eq(#made, 0, "called: " .. table.concat(made, " "))
    for _, spec in ipairs(CALLS) do check(not db.results[spec.id], spec.id .. " ran in a pass") end
    check(db.results["gfx.list"] ~= nil or db.results["read.names"] ~= nil, "the read-only ones do run")
    for _, t in ipairs(P.FightList()) do check(not t.callTest, t.id .. " is in the fight tests") end
    noErrors(c)
end)

test("the new trials are manual only, on the Graphics and Game calls tabs, and nothing runs at login", function()
    local c, P, db = new({ auto = true })
    c:advance(30)
    for _, id in ipairs({ "gfx.list", "call.decline", "call.accept", "call.duel", "call.res", "call.summon", "call.complete",
        "call.reward", "call.acceptquest", "call.repair", "read.backfill", "read.quest", "read.names" }) do
        check(P.trialById[id], id .. " is not declared")
        check(P.trialById[id].manual, id .. " must be manual")
        check(not db.results[id], id .. " ran by itself")
    end
    eq(P.trialById["gfx.list"].area, "Graphics")
    eq(P.trialById["call.repair"].area, "Game calls")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- probe 0.10.0: Experimental trials (Experimental.lua)
---------------------------------------------------------------------------

-- id -> kind, fight, risky, as the spec's table says.
local EXP = {
    { "exp.bagfree", "value", true, false }, { "exp.mount", "value", true, false },
    { "exp.chatalpha", "action", false, false }, { "exp.hp", "action", true, false },
    { "exp.range", "action", true, false }, { "exp.class", "value", true, false },
    { "exp.plates", "value", true, false },
    { "exp.errors", "action", false, true }, { "exp.tooltip", "action", true, false },
    { "exp.font", "action", false, true }, { "exp.queue", "value", true, false },
    { "exp.graphics", "value", false, false }, { "exp.cdmlayout", "value", false, false },
    { "exp.stun", "value", false, false },
}

-- The game's Cooldown Settings layout call (CooldownViewerDocumentation.lua:51), which the
-- stand-in client does not offer: answer() gives what it returns (or raises). SetLayoutData
-- is offered too, so a test can see it is never called (cl.layoutWrites).
local function offerLayout(cl, answer)
    cl.layoutReads, cl.layoutWrites = 0, 0
    rawset(cl.env.C_CooldownViewer, "GetLayoutData", function()
        cl.layoutReads = cl.layoutReads + 1
        return answer()
    end)
    rawset(cl.env.C_CooldownViewer, "SetLayoutData", function() cl.layoutWrites = cl.layoutWrites + 1 end)
end

-- A world with something for each trial to read: two mounts, one battleground slot, the
-- graphics settings, a saved layout holding the stun piece, and (opts.target) an enemy target
-- with a nameplate (opts.target = "friend": a target that cannot be attacked).
local function expClient(opts)
    opts = opts or {}
    local saved = opts.saved or { options = { auto = false, risky = opts.risky ~= false } }
    local c, P, db = new({ saved = saved, auto = false, setup = function(cl)
        local w = cl.world
        w.mounts = { { id = 7, name = "Good Horse" }, { id = 9, name = "Slow Horse" } }
        w.battlefields = { { status = "queued", expires = 0 } }
        for _, name in ipairs({ "graphicsGroundClutter", "graphicsViewDistance", "graphicsShadowQuality", "maxFPS" }) do
            w.cvars[name] = "3"
        end
        w.layouts = { activeLayout = 4, layouts = { { layoutName = "Mine", layoutType = 1,
            systems = { { system = 28, systemIndex = nil, settings = { { setting = 0, value = 2 } } } } } } }
        offerLayout(cl, opts.layout or function() return "Wikipedia" end)
        if opts.target then
            w.units.target = { level = 12, health = 300, healthMax = 400, attackable = opts.target ~= "friend" }
        end
        if opts.setup then opts.setup(cl) end
    end })
    c:advance(5)
    if opts.target then c:addNameplate("target") end
    return c, P, db
end

test("Experimental: the 15 trials are declared in their own area with the spec's kind, fight and risky", function()
    local c, P, db = expClient()
    for _, e in ipairs(EXP) do
        local t = P.trialById[e[1]]
        check(t, e[1] .. " is not declared")
        eq(t.area, "Experimental", e[1])
        eq(t.kind, e[2], e[1] .. " kind")
        eq(t.fight and true or false, e[3], e[1] .. " fight")
        eq(t.risky and true or false, e[4], e[1] .. " risky")
        check(not t.manual, e[1] .. " runs in the passes")
        if not e[3] then check(t.noFight, e[1] .. " is kept out of the fight list") end
    end
    noErrors(c)
end)

test("Experimental out of a fight: each trial records a result, and every write is put back", function()
    local fontSets = {}
    local c, P, db = expClient({ target = true, setup = function(cl)
        for _, name in ipairs({ "QuestFont", "QuestFontNormalSmall", "MailTextFontNormal" }) do
            local obj = cl.env[name]
            local base = obj.SetFont
            rawset(obj, "SetFont", function(self, file, size, flags)
                fontSets[#fontSets + 1] = { name = name, file = file, size = size, flags = flags }
                return base(self, file, size, flags)
            end)
        end
    end })
    local plateFrame = c.env.C_NamePlate.GetNamePlateForUnit("target").UnitFrame
    local plateAlphas = {}
    local baseAlpha = plateFrame.SetAlpha
    rawset(plateFrame, "SetAlpha", function(self, a) plateAlphas[#plateAlphas + 1] = a return baseAlpha(self, a) end)
    local fontsBefore = {}
    for _, name in ipairs({ "QuestFont", "QuestFontNormalSmall", "MailTextFontNormal" }) do
        fontsBefore[name] = { c.env[name]:GetFont() }
    end
    local errKind = c.env.LE_GAME_ERR_OUT_OF_RANGE
    for _, e in ipairs(EXP) do
        runOne(P, e[1])
        c:advance(1)
        check(cell(db, e[1], KEY_PRESS), "no result for " .. e[1] .. " (" .. tostring(P.status) .. ")")
    end
    noErrors(c)
    for _, id in ipairs({ "exp.bagfree", "exp.mount", "exp.class", "exp.plates", "exp.queue", "exp.graphics", "exp.cdmlayout", "exp.stun" }) do
        eq(cell(db, id, KEY_PRESS), "readable", id)
    end
    for _, id in ipairs({ "exp.chatalpha", "exp.hp", "exp.range", "exp.errors", "exp.tooltip", "exp.font" }) do
        eq(cell(db, id, KEY_PRESS), "allowed", id .. ": " .. tostring(db.last[id].message))
    end
    -- Chat background: saved back with the value read (the game's default 0.25 here).
    local saves = c:callsTo("SetChatWindowAlpha")
    eq(#saves, 1, "one save")
    eq(saves[1].args[1], 1); eq(saves[1].args[2], 0.25)
    eq(c.chatAlphas[1], 0.25)
    -- Probe 0.10.4: no trial writes the plate's see-through any more; exp.plates only reads.
    eq(#plateAlphas, 0, "a trial wrote the target plate's see-through")
    eq(plateFrame:GetAlpha(), 1)
    check(not P.trialById["exp.platealpha"], "the plate fade trial is still there")
    -- Quiet red errors: off, then straight back on; the game's list is as it was.
    local types = c:callsTo("UIErrorsFrame:SetMessageTypeEnabled")
    eq(#types, 2)
    eq(types[1].args[1], errKind); eq(types[1].args[2], false)
    eq(types[2].args[1], errKind); eq(types[2].args[2], true)
    eq(c.env.BLACK_LISTED_MESSAGE_TYPES[errKind], false)
    -- Tooltip: shown on our frame, hidden again.
    eq(#c:callsTo("GameTooltip:SetOwner"), 1)
    eq(c.tooltip.shown, false)
    -- Reading text: each font set with exactly what it read, and unchanged.
    eq(#fontSets, 3)
    for _, f in ipairs(fontSets) do
        local b = fontsBefore[f.name]
        eq(f.file, b[1], f.name); eq(f.size, b[2], f.name); eq(f.flags, b[3], f.name)
        eq(select(2, c.env[f.name]:GetFont()), b[2], f.name .. " size")
    end
    check(db.last["exp.stun"].message:find("holds the stun alert piece, size setting 2", 1, true), db.last["exp.stun"].message)
    check(db.last["exp.mount"].message:find("mounts=2", 1, true), db.last["exp.mount"].message)
    check(db.last["exp.graphics"].message:find("graphicsViewDistance 3;", 1, true), db.last["exp.graphics"].message)
    check(db.last["exp.graphics"].message:find("raidGraphicsSSAO not on this client", 1, true), db.last["exp.graphics"].message)
    -- Nothing from the game's world (mount names) is saved.
    local text = savedText(db)
    check(not text:find("Good Horse", 1, true), "a mount name was saved")
end)

test("Experimental in a fight: the fight-marked trials run in Fight tests; no risky one runs there", function()
    local c, P, db = expClient({ risky = false, target = true })
    local _, at = ids(P.FightList())
    for _, e in ipairs(EXP) do
        if e[3] and not e[4] then check(at[e[1]], e[1] .. " is not in the fight list")
        else check(not at[e[1]], e[1] .. " is in the fight list with Risky off") end
    end
    openPanel(c)
    c:enterCombat(); c:advance(2)
    c:click(button(c, "PocketProbeFightButton"))
    c:advance(60)
    noErrors(c)
    for _, e in ipairs(EXP) do
        if e[3] and not e[4] then check(cell(db, e[1], KEY_FIGHT_PRESS), "no fight result for " .. e[1]) end
    end
    for _, id in ipairs({ "exp.errors", "exp.font", "exp.chatalpha", "exp.graphics", "exp.cdmlayout", "exp.stun" }) do
        check(not db.results[id], id .. " ran in the fight tests")
    end
    -- Risky on: no Experimental trial joins the fight list (probe 0.10.4: the plate fade is gone).
    local c2, P2, db2 = expClient({ target = true })
    local list2 = ids(P2.FightList())
    check(not tostring(list2[#list2]):find("^exp%."), "a risky Experimental trial is last in the fight list: " .. tostring(list2[#list2]))
    openPanel(c2)
    c2:enterCombat(); c2:advance(2)
    c2:click(button(c2, "PocketProbeFightButton"))
    c2:advance(90)
    noErrors(c2)
    check(not db2.results["exp.errors"] and not db2.results["exp.font"], "a risky non-fight trial ran in the fight")
    eq(c2.env.C_NamePlate.GetNamePlateForUnit("target").UnitFrame:GetAlpha(), 1, "the plate was written to")
end)

test("Experimental: risky trials wait for Risky", function()
    local c, P, db = expClient({ risky = false, target = true })
    for _, id in ipairs({ "exp.errors", "exp.font" }) do
        runOne(P, id); c:advance(1)
        check(not db.results[id], id .. " ran with Risky off")
    end
    eq(#c:callsTo("UIErrorsFrame:SetMessageTypeEnabled"), 0)
    noErrors(c)
end)

test("Experimental: a secret answer is recorded as secret without an error; a refused save is not tried again", function()
    local c, P, db = expClient({ setup = function(cl)
        local s = cl:secret(5)
        rawset(cl.env.C_Container, "CalculateTotalNumberOfFreeBagSlots", function() return s end)
        cl.world.unitSecret = true
        rawset(cl.env, "SetChatWindowAlpha", function() cl.saveTries = (cl.saveTries or 0) + 1 error("refused") end)
    end })
    for _, id in ipairs({ "exp.bagfree", "exp.hp", "exp.class", "exp.chatalpha" }) do runOne(P, id); c:advance(1) end
    noErrors(c)
    eq(cell(db, "exp.bagfree", KEY_PRESS), "secret")
    eq(cell(db, "exp.hp", KEY_PRESS), "allowed", "a hidden health value is taken by SetAlpha")
    check(db.last["exp.hp"].message:find("player 0-1 secret", 1, true), db.last["exp.hp"].message)
    eq(cell(db, "exp.chatalpha", KEY_PRESS), "no effect")
    eq(c.saveTries, 1, "the refused save was tried once")
    check(not savedText(db):find("^5$"), "the hidden number was saved")
end)

---------------------------------------------------------------------------
-- probe 0.10.3: Cooldown Settings layout reader (exp.cdmlayout)
---------------------------------------------------------------------------

local LAYOUT_TEXT = "1|SecretLayoutContents|Mine"     -- what the game would hand over; never saved

test("Cooldown Settings layout: length and a stable checksum, the class and spec tag, never the data, never a write", function()
    local c, P, db = expClient({ layout = function() return LAYOUT_TEXT end, setup = function(cl)
        rawset(cl.env, "C_SpecializationInfo", { GetSpecialization = function() return 2 end })
    end })
    runOne(P, "exp.cdmlayout"); c:advance(1)
    noErrors(c)
    eq(cell(db, "exp.cdmlayout", KEY_PRESS), "readable")
    local message = db.last["exp.cdmlayout"].message
    local sum = P.LayoutChecksum(LAYOUT_TEXT)
    eq(message, "tag=12 (class 1, spec 2); length=" .. #LAYOUT_TEXT .. "; checksum=" .. sum)
    -- Adler-32 as the reference gives it, and the same answer every time.
    eq(P.LayoutChecksum("Wikipedia"), "11e60398")
    eq(P.LayoutChecksum(""), "00000001")
    eq(P.LayoutChecksum(LAYOUT_TEXT), sum)
    check(P.LayoutChecksum(LAYOUT_TEXT .. "x") ~= sum, "a different layout gives a different checksum")
    runOne(P, "exp.cdmlayout"); c:advance(1)
    eq(db.last["exp.cdmlayout"].message, message, "the second read gives the same line")
    eq(c.layoutReads, 2); eq(c.layoutWrites, 0, "SetLayoutData was called")
    -- Neither the data nor the character's name is in the saved file.
    local text = savedText(db)
    check(not text:find("SecretLayoutContents", 1, true), "the layout data was saved")
    local name = c.env.UnitName and c.env.UnitName("player")
    if type(name) == "string" and name ~= "" then check(not message:find(name, 1, true), "the character's name is in the line") end
    -- The reader prints it under the readings.
    local out = table.concat(Reader.format(db), "\n")
    check(out:find("Cooldown Settings layout: read its saved data's size and checksum (changes nothing) (exp.cdmlayout)", 1, true), out)
    check(out:find("message: " .. message, 1, true), out)
    -- In Check everything (step 1), not in the fight list.
    local _, at = ids(P.CheckOutList())
    check(at["exp.cdmlayout"], "exp.cdmlayout is not in Check everything")
    local _, fightAt = ids(P.FightList(true))
    check(not fightAt["exp.cdmlayout"], "exp.cdmlayout is in the fight list")
end)

test("Cooldown Settings layout: no spec answer gives the class file name; nothing readable gives our own words", function()
    local c, P, db = expClient()
    runOne(P, "exp.cdmlayout"); c:advance(1)
    noErrors(c)
    eq(db.last["exp.cdmlayout"].message, "class=WARRIOR; length=9; checksum=11e60398")
    local c2, P2, db2 = expClient({ setup = function(cl) cl.world.class = nil end })
    runOne(P2, "exp.cdmlayout"); c2:advance(1)
    noErrors(c2)
    eq(db2.last["exp.cdmlayout"].message, "class unreadable; length=9; checksum=11e60398")
end)

test("Cooldown Settings layout: a missing call, a raised call and a secret answer are recorded without an error", function()
    -- Missing: the stand-in client has no GetLayoutData of its own.
    local c, P, db = new({ auto = false })
    c:advance(5)
    runOne(P, "exp.cdmlayout"); c:advance(1)
    noErrors(c)
    eq(cell(db, "exp.cdmlayout", KEY_PRESS), "missing")
    check(db.last["exp.cdmlayout"].message:find("C_CooldownViewer.GetLayoutData is not on this client", 1, true),
        db.last["exp.cdmlayout"].message)
    -- Raised.
    local c2, P2, db2 = expClient({ layout = function() error("not now") end })
    runOne(P2, "exp.cdmlayout"); c2:advance(1)
    noErrors(c2)
    eq(cell(db2, "exp.cdmlayout", KEY_PRESS), "nil")
    eq(db2.last["exp.cdmlayout"].message, "layout data=nil | class=WARRIOR; GetLayoutData raised")
    eq(c2.layoutReads, 1, "asked once, not again in a loop")
    -- Secret: recorded as secret, no length or checksum, the hidden text never saved.
    local c3, P3, db3
    c3, P3, db3 = expClient({ setup = function(cl)
        local s = cl:secret(LAYOUT_TEXT)
        offerLayout(cl, function() return s end)
    end })
    runOne(P3, "exp.cdmlayout"); c3:advance(1)
    noErrors(c3)
    eq(cell(db3, "exp.cdmlayout", KEY_PRESS), "secret")
    eq(db3.last["exp.cdmlayout"].message,
        "layout data=secret | class=WARRIOR; the layout data is secret (no length or checksum)")
    check(not savedText(db3):find("SecretLayoutContents", 1, true), "the hidden layout was saved")
    eq(c3.layoutWrites, 0)
end)

---------------------------------------------------------------------------
-- probe 0.10.0: Check everything (Run.lua; the card's button on the panel, the round Fight button)
---------------------------------------------------------------------------

local function checkButton(c) return button(c, "PocketProbeCheckButton") end

test("Check everything out of a fight: the out list whatever Risky says, then stage out, the button reads Save and its tap reloads once", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    eq(db.options.risky, false)
    eq(P.CheckStage(), nil)
    -- The list: Run all safe's list without the trials that pop the error box (probe 0.10.2),
    -- then the risky actions (the chat box ones last of those).
    local list, at = ids(P.CheckOutList())
    local _, safeAt = ids(P.SafeList(false))
    for id in pairs(safeAt) do
        if not P.trialById[id].last then check(at[id], id .. " from Run all safe is missing") end
    end
    for _, id in ipairs({ "chat.open", "chat.focus", "chat.close", "bag.toggle", "bars.fade", "exp.errors", "exp.font" }) do
        check(at[id], id .. " (risky) is missing")
    end
    check(at["bag.toggle"] < at["chat.open"] and at["exp.font"] < at["chat.open"], "the chat box trials come after the other risky ones")
    -- Probe 0.10.2: the trials that raise a test error on purpose are not in it.
    for _, id in ipairs(list) do
        check(not P.trialById[id].last, id .. " (it pops the error box) is in Check everything")
    end
    for _, id in ipairs(list) do
        local t = P.trialById[id]
        check(not t.vendor and t.kind ~= "guided" and not t.event and not t.callTest, id .. " cannot run in this pass")
    end
    openPanel(c)
    c:click(checkButton(c))
    untilIdle(c, P)
    noErrors(c)
    eq(cell(db, "chat.open", KEY_PRESS), "allowed", "a risky trial ran with Risky off")
    eq(cell(db, "own.show", KEY_PRESS), "allowed")
    eq(P.CheckStage(), "out")
    eq(db.check.stage, "out")
    -- 0.11.1: no reload without a tap. The button reads Save, the status says to tap it.
    check(P.status:find("Out of a fight: done. Tap Save, then start a fight.", 1, true) == 1, "status: " .. tostring(P.status))
    eq(countLog(db, "check: stage out"), 1)
    c:advance(30)
    eq(c.reloads, 0, "no reload by itself")
    eq(checkButton(c).ppLabel:GetText(), "Save")
    eq(checkButton(c).ppDisabled, false)
    eq(P.NextAction(), "Tap Save")
    eq(P.panelStatusLine:GetText(), "Tap Save", "the few words beside the button")
    eq(P.CheckUnsaved(), true)
    c:click(checkButton(c))
    eq(c.reloads, 1, "the tap reloads")
    eq(c.tapReloads, 1, "from inside the tap")
    eq(P.CheckStage(), "out", "the stage is kept")
    eq(countLog(db, "check: saving (step 1)"), 1)
    c:advance(10)
    eq(c.reloads, 1, "only one")
    -- After the reload: Check again, and the status says a fight is next.
    local c2, P2 = new({ saved = db, auto = false })
    c2:advance(5)
    openPanel(c2)
    eq(checkButton(c2).ppLabel:GetText(), "Check again")
    eq(P2.CheckUnsaved(), false)
    eq(P2.NextAction(), "Start a fight")
    check(P2.status:find("Out of a fight: done. Start a fight: the fight check starts by itself.", 1, true) == 1, tostring(P2.status))
    noErrors(c2)
end)

test("0.11.1: Save with the A key reloads from the tap; in a fight Save only says to tap again afterwards", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    openPanel(c)
    pad(c, "A")                 -- the panel opens on Check everything
    check(P.Busy(), "the A key started step 1: " .. tostring(P.status))
    -- While it runs the button is dim, and a tap on it says why.
    eq(checkButton(c).ppDisabled, true)
    c:click(checkButton(c))
    eq(P.status:match("^[^—]+"), "Something is running: wait for it to finish.")
    untilIdle(c, P)
    eq(checkButton(c).ppLabel:GetText(), "Save")
    -- A fight: the fight check starts by itself; Save tapped in the fight does not reload.
    c:enterCombat(); c:advance(1)
    P.CheckButton()
    eq(c.reloads, 0)
    eq(P.status, "In a fight: tap Save when it is over.")
    P.Stop()
    c:leaveCombat(); c:advance(10)
    eq(c.reloads, 0, "nothing waited for the fight's end to reload")
    eq(P.CheckStage(), "out")
    eq(checkButton(c).ppLabel:GetText(), "Save", "Stop keeps the stage and the Save button")
    pad(c, "UP"); pad(c, "UP")
    eq(P.Nav.zone, "card")
    pad(c, "A")
    eq(c.reloads, 1); eq(c.tapReloads, 1)
    noErrors(c)
end)

test("Check everything in a fight: says so, runs nothing, keeps the stage, no reload", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:enterCombat(); c:advance(2)
    P.CheckButton()
    eq(P.status, "Check everything: out of a fight first.")
    c:advance(10)
    eq(next(db.results), nil, "nothing ran")
    eq(P.CheckStage(), nil)
    eq(c.reloads, 0)
    noErrors(c)
end)

test("Check everything: a fight starting during step 1 cuts it; stage unchanged, tap again, no reload", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    P.CheckButton()
    c:advance(1)
    check(P.Busy(), "step 1 is running")
    c:enterCombat()
    c:advance(30)
    check(not P.Busy(), "the pass stopped")
    check(P.status:find("tap Check everything again", 1, true), "status: " .. tostring(P.status))
    eq(P.CheckStage(), nil)
    eq(countLog(db, "check: stage"), 0, "no stage was set")
    c:leaveCombat(); c:advance(10)
    eq(c.reloads, 0)
    noErrors(c)
end)

test("Check everything with a recording running: it runs (the recording pauses and goes on)", function()
    local c, P, db = newPerf()
    c:advance(5)
    eq(P.Recording(), true)
    P.CheckButton()
    check(P.Busy(), "not refused: " .. tostring(P.status))
    untilIdle(c, P)
    noErrors(c)
    eq(P.CheckStage(), "out")
    eq(P.Recording(), true, "the recording goes on")
    eq(cell(db, "own.show", KEY_PRESS), "allowed")
end)

test("Check everything step 2: the round Fight button shows in a fight, runs the fight list, then Save results", function()
    local saved = { options = { auto = false }, check = { stage = "out" } }
    local c, P, db = new({ saved = saved, auto = false })
    c:advance(5)
    eq(P.CheckStage(), "out", "the stage survives the reload")
    local f = floatFight(c)
    check(not f:IsShown(), "hidden out of a fight")
    -- The fight list: the ordinary one with its risky fight trials, then the chat ones.
    local list, at = ids(P.CheckFightList())
    local _, fightAt = ids(P.FightList(true))
    for id in pairs(fightAt) do check(at[id], id .. " from the fight list is missing") end
    check(at["snap.chat"] and at["chat.type"], "the chat snapshot and chat type are in it")
    eq(table.concat(list, " ", #list - 2), "chat.open chat.focus chat.close", "the chat box trials come last")
    c:enterCombat(); c:advance(1)
    check(f:IsShown(), "shown in the fight")
    c:click(f)
    check(P.Busy(), "the fight check runs: " .. tostring(P.status))
    untilIdle(c, P)
    noErrors(c)
    eq(P.CheckStage(), "fight")
    eq(cell(db, "exp.bagfree", KEY_FIGHT_PRESS), "readable")
    check(cell(db, "chat.open", KEY_FIGHT_PRESS), "the chat box trial ran in the fight")
    eq(button(c, "PocketProbeButton").label:GetText(), "Save results")
    -- Save results in the fight: no reload, and none by itself when the fight ends (0.11.1).
    c:click(button(c, "PocketProbeButton"))
    eq(c.reloads, 0, "no reload in a fight")
    eq(P.status, "In a fight: tap Save results when it is over.")
    eq(P.CheckStage(), "fight")
    c:advance(5)
    c:leaveCombat()
    c:advance(10)
    eq(c.reloads, 0, "no reload without a tap after the fight")
    eq(P.CheckStage(), "fight")
    c:click(button(c, "PocketProbeButton"))
    eq(c.reloads, 1, "the tap reloads")
    eq(c.tapReloads, 1)
    eq(P.CheckStage(), "done")
end)

test("Check everything: Save results out of a fight reloads at once; Start over after done", function()
    local c, P, db = new({ saved = { options = { auto = false }, check = { stage = "fight" } }, auto = false })
    c:advance(5)
    eq(button(c, "PocketProbeButton").label:GetText(), "Save results")
    c:click(button(c, "PocketProbeButton"))
    eq(c.reloads, 1)
    eq(P.CheckStage(), "done")
    -- The next load: done; the card's button starts over and runs nothing.
    local c2, P2, db2 = new({ saved = { options = { auto = false }, check = { stage = "done" } }, auto = false })
    c2:advance(5)
    eq(button(c2, "PocketProbeButton").label:GetText(), "Probe")
    P2.CheckButton()
    eq(P2.CheckStage(), nil)
    eq(P2.status, "Started over: tap Check everything.")
    check(not P2.Busy(), "nothing runs")
    eq(next(db2.results), nil)
    eq(c2.reloads, 0)
    noErrors(c); noErrors(c2)
end)

test("Check everything step 2: the snapshot comes first; a fight that ends early leaves step 2 open", function()
    local c, P, db = new({ saved = { options = { auto = false }, check = { stage = "out" } }, auto = false })
    c:advance(5)
    eq(P.CheckFightList()[1].id, "snap.chat", "the chat snapshot first")
    local f = floatFight(c)
    c:enterCombat(); c:advance(1)
    c:click(f)
    c:advance(2)
    check(P.Busy(), "still running")
    c:leaveCombat()
    c:advance(10)
    check(not P.Busy(), "the pass stopped")
    eq(P.CheckStage(), "out", "step 2 stays open")
    check(P.status:find("it runs again in your next fight", 1, true), "status: " .. tostring(P.status))
    check(cell(db, "snap.chat", KEY_FIGHT_PRESS), "the snapshot was recorded")
    eq(button(c, "PocketProbeButton").label:GetText(), "Probe")
    eq(c.reloads, 0)
    c:enterCombat(); c:advance(1)
    check(f:IsShown(), "the round button shows again in the next fight")
    noErrors(c)
end)

-- 0.11.1: the fight check starts by itself

local CHAT_START = "Pocket Probe: fight check running, about 20 seconds."
local CHAT_DONE = "Pocket Probe: fight check done. Tap Save results when the fight is over."
local function chatCount(c, text)
    local n = 0
    for _, line in ipairs(c.chat) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end
local function fightPasses(db) return countLog(db, "(check everything: fight") end

test("0.11.1: a fight after step 1 starts the fight check by itself after 1.5 s, once in that fight", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    P.CheckButton()
    untilIdle(c, P)
    eq(P.CheckStage(), "out")
    -- No Save tap, no reload: the fight half runs in this same session.
    c:advance(20)
    c:enterCombat()
    c:advance(1.3)
    check(not P.Busy(), "not before the wait is over")
    eq(chatCount(c, CHAT_START), 0)
    c:advance(0.3)
    check(P.Busy(), "the fight check runs with no tap: " .. tostring(P.status))
    eq(chatCount(c, CHAT_START), 1, "one chat line at the start")
    eq(countLog(db, "check: the fight check starts by itself"), 1)
    eq(P.NextAction():match("^Running %d+ of %d+$") ~= nil, true, P.NextAction())
    untilIdle(c, P)
    noErrors(c)
    eq(P.CheckStage(), "fight")
    eq(chatCount(c, CHAT_DONE), 1, "one chat line at the end")
    eq(fightPasses(db), 1)
    eq(cell(db, "exp.bagfree", KEY_FIGHT_PRESS), "readable")
    eq(detail(db, "snap.chat", KEY_FIGHT_PRESS).inPress, false, "its first trial is not counted as run inside a press")
    eq(button(c, "PocketProbeButton").label:GetText(), "Save results")
    eq(P.NextAction(), "Save results after fight")
    -- The fight goes on: never a second one.
    c:advance(60)
    eq(fightPasses(db), 1)
    eq(chatCount(c, CHAT_START), 1)
    c:leaveCombat(); c:advance(10)
    eq(c.reloads, 0, "no reload by itself after the fight")
    eq(P.NextAction(), "Tap Save results")
    -- The next fight: nothing more to do, nothing starts.
    c:enterCombat(); c:advance(10)
    eq(fightPasses(db), 1)
    c:leaveCombat(); c:advance(3)
    c:click(button(c, "PocketProbeButton"))
    eq(c.reloads, 1); eq(c.tapReloads, 1)
    eq(P.CheckStage(), "done")
end)

test("0.11.1: a fight check cut short runs again in the next fight; after Stop not again in the same fight", function()
    local c, P, db = new({ saved = { options = { auto = false }, check = { stage = "out" } }, auto = false })
    c:advance(5)
    c:enterCombat(); c:advance(2.5)
    check(P.Busy(), "running")
    c:leaveCombat(); c:advance(10)
    check(not P.Busy(), "stopped with the fight")
    eq(P.CheckStage(), "out", "the stage stays")
    check(P.status:find("it runs again in your next fight", 1, true), tostring(P.status))
    eq(chatCount(c, "Pocket Probe: fight check cut short after "), 1)
    check(c.chat[#c.chat]:find("^Pocket Probe: fight check cut short after %d+: it runs again in your next fight%.$"), c.chat[#c.chat])
    eq(chatCount(c, CHAT_DONE), 0)
    -- The next fight: again, by itself. Stop in the middle: not a third time in this fight.
    c:enterCombat(); c:advance(2.5)
    check(P.Busy(), "it runs again in the next fight")
    eq(fightPasses(db), 2)
    P.Stop()
    c:advance(30)
    eq(fightPasses(db), 2, "never twice in one fight")
    eq(P.CheckStage(), "out")
    c:leaveCombat(); c:advance(5)
    -- A third fight, long enough: done.
    c:enterCombat(); c:advance(2)
    untilIdle(c, P)
    eq(fightPasses(db), 3)
    eq(P.CheckStage(), "fight")
    eq(chatCount(c, CHAT_DONE), 1)
    eq(c.reloads, 0)
    noErrors(c)
end)

test("0.11.1: no fight check by itself when step 1 is not done, when it is all done, or while a guided trial waits", function()
    -- Step 1 not done.
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:enterCombat(); c:advance(30)
    eq(countLog(db, "pass started"), 0)
    eq(#c.chat, 0, "no chat line")
    eq(next(db.results), nil)
    -- A fight that starts during step 1 cuts step 1 and starts nothing.
    c:leaveCombat(); c:advance(5)
    P.CheckButton(); c:advance(1)
    c:enterCombat(); c:advance(30)
    eq(P.CheckStage(), nil)
    eq(fightPasses(db), 0)
    -- The fight half done, and all done.
    for _, stage in ipairs({ "fight", "done" }) do
        local c2, _, db2 = new({ saved = { options = { auto = false }, check = { stage = stage } }, auto = false })
        c2:advance(5)
        c2:enterCombat(); c2:advance(30)
        eq(countLog(db2, "pass started"), 0, stage)
        noErrors(c2)
    end
    -- A guided trial waits for its answer.
    local c3, P3, db3 = new({ saved = { options = { auto = false, risky = true }, check = { stage = "out" } }, auto = false })
    c3:advance(5)
    P3.StartGuided(P3.trialById["gfx.icons"])
    check(db3.guided["gfx.icons"], "the guided trial waits: " .. tostring(P3.status))
    c3:enterCombat(); c3:advance(30)
    eq(fightPasses(db3), 0, "not while a guided trial waits")
    eq(countLog(db3, "check: the fight check did not start by itself: a guided trial waits"), 1)
    eq(#c3.chat, 0)
    noErrors(c); noErrors(c3)
end)

test("0.11.1: the fight check by itself pauses a recording and lets it go on; a reload in a fight starts it too", function()
    local c, P, db = newPerf({ saved = { options = { auto = false }, check = { stage = "out" } } })
    c:advance(5)
    eq(P.Recording(), true)
    c:enterCombat(); c:advance(2)
    check(P.Busy(), "running: " .. tostring(P.status))
    check(floatFight(c):IsShown(), "the round button shows while it runs")
    eq(countLog(db, "recording paused"), 1)
    c:click(floatFight(c))
    eq(fightPasses(db), 1, "a tap on the round button while it runs starts no second pass")
    untilIdle(c, P)
    eq(P.CheckStage(), "fight")
    eq(P.Recording(), true)
    eq(countLog(db, "recording goes on after"), 1)
    noErrors(c)
    -- A reload in a fight: no fight-start event comes, the check starts after the login wait.
    local c2, P2, db2 = new({ saved = { options = { auto = false }, check = { stage = "out" } }, auto = false,
        setup = function(cl) cl.world.inCombat = true end })
    c2:advance(2.5)
    check(not P2.Busy(), "not before the login wait")
    c2:advance(1)
    check(P2.Busy(), "started in the fight the reload happened in: " .. tostring(P2.status))
    untilIdle(c2, P2)
    eq(P2.CheckStage(), "fight")
    eq(fightPasses(db2), 1)
    noErrors(c2)
end)

test("0.11.1: a tap on a dim button says why in the status line, by touch and with the A key", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    -- A risky trial with Risky off.
    local row = showTrial(c, P, "chat.open")
    eq(row.ppRun.ppDisabled, true)
    c:click(row.ppRun)
    eq(P.status, "Risky trials are off: switch Risky on first.")
    eq(next(db.results), nil)
    -- The wide line under the rows shows it; the few words in the title bar stay short.
    local wide
    for _, rec in ipairs(c:frames()) do
        if rec.frame == rawget(c.env, "PocketProbePanel") then
            for _, region in ipairs(rec.regions or {}) do
                local t = region.GetText and region:GetText()
                if type(t) == "string" and t:find("Status:", 1, true) then wide = t end
            end
        end
    end
    check(wide and wide:find("Risky trials are off: switch Risky on first.", 1, true), "the wide line: " .. tostring(wide))
    eq(P.panelStatusLine:GetText(), "Tap Check everything")
    -- A trial that waits for its event.
    P.status = nil
    local whisper = showTrial(c, P, "val.whisper")
    eq(whisper.ppRun.ppDisabled, true)
    c:click(whisper.ppRun)
    eq(P.status, "Nothing to run: it is recorded when its event arrives.")
    -- A vendor trial with Vendor off, with the A key.
    db.options.vendor = false
    local vendorId
    for _, t in ipairs(P.trials) do if t.vendor and not t.risky and t.kind ~= "guided" then vendorId = t.id break end end
    local vendor = showTrial(c, P, vendorId)
    eq(vendor.ppRun.ppDisabled, true)
    P.Nav.zone, P.Nav.sub = "rows", 99
    c:click(vendor)                     -- choose the row; the d-pad then stands on its last button, Run
    P.Nav.zone, P.Nav.sub = "rows", 99
    eq(P.Nav.Target(), vendor.ppRun)
    pad(c, "A")
    eq(P.status, "Vendor trials are off: switch Vendor on first.")
    -- In a fight: Arm and Clear.
    c:enterCombat(); c:advance(1)
    local watch = showTrial(c, P, "ctl.watch")
    eq(watch.ppRun.ppDisabled, true)
    c:click(watch.ppRun)
    eq(P.status, "In a fight: arm it when the fight is over.")
    local clear = showTrial(c, P, "ctl.clear")
    c:click(clear.ppRun)
    eq(P.status, "In a fight: clear when the fight is over.")
    eq(c.reloads, 0)
    noErrors(c)
end)

test("0.11.1: the few words beside the Check button are 28 letters at most at every step", function()
    local seen = {}
    local function look(P) local t = P.NextAction(); seen[t] = true; check(#t <= 28, t .. " is " .. #t .. " letters") end
    for _, stage in ipairs({ "none", "out", "fight", "done" }) do
        local saved = { options = { auto = false }, check = stage ~= "none" and { stage = stage } or nil }
        local c, P = new({ saved = saved, auto = false })
        c:advance(5)
        look(P)
        c:enterCombat(); c:advance(1); look(P); c:advance(1); look(P)
        P.Stop()
        c:leaveCombat(); c:advance(3); look(P)
        if stage == "none" then
            P.CheckButton(); look(P); c:advance(1); look(P)
            untilIdle(c, P); look(P)
            c:enterCombat(); look(P); P.Stop(); c:leaveCombat(); c:advance(3)
            P.RunOne(P.trialById["own.show"]); look(P); c:advance(2)
            P.StartGuided(P.trialById["gfx.icons"]); look(P)
        end
        noErrors(c)
    end
    for _, text in ipairs({ "Tap Check everything", "Tap Save", "Start a fight", "Tap Save results", "All done",
        "Save after the fight", "Fight check starts soon" }) do
        check(seen[text], text .. " was never shown")
    end
end)

test("Check everything: with no stage the round Fight button stays hidden in a fight; Fight tests are unchanged", function()
    local c, P, db = new({ auto = false })
    c:advance(5)
    c:enterCombat(); c:advance(1)
    check(not floatFight(c):IsShown(), "not shown in normal play")
    c:leaveCombat()
    -- The ordinary Fight tests list has no chat box trials, with Risky off or on.
    local _, at = ids(P.FightList())
    local c2, P2 = new({ saved = riskySaved() })
    c2:advance(5)
    local _, at2 = ids(P2.FightList())
    for _, id in ipairs({ "chat.open", "chat.focus", "chat.close" }) do
        check(not at[id] and not at2[id], id .. " is in the ordinary fight list")
    end
    noErrors(c); noErrors(c2)
end)

---------------------------------------------------------------------------
-- probe 0.11.0 (spec 2026-12-28-0.31.0-stabilise.md, section 9): the survey, the trials for
-- open questions, the situation trials, what the status line says is left
---------------------------------------------------------------------------

local SURVEY_KINDS = { plain = true, hidden = true, nothing = true, raised = true, missing = true, no = true,
    none = true, the = true, blocked = true, forbidden = true }
local NEW_TRIALS = { "survey.read", "plate.child", "plate.friendly", "plate.settings", "secure.button", "unit.button",
    "quick.slot", "bar.fill", "text.line" }
local SITUATIONS = { "sit.vendor", "sit.quest", "sit.invite", "sit.summon", "sit.duel", "sit.res" }
local MOMENT_EVENTS = "CONFIRM_SUMMON DUEL_REQUESTED GOSSIP_SHOW MERCHANT_SHOW PARTY_INVITE_REQUEST QUEST_COMPLETE "
    .. "QUEST_DETAIL QUEST_GREETING QUEST_PROGRESS RESURRECT_REQUEST"

-- The pieces the stand-in client lacks for probe 0.11.0, each as the source describes it:
-- * SecureActionButtonTemplate / SecureUnitButtonTemplate (Blizzard_FrameXML/SecureTemplates.xml:4, :21):
--   a protected button. In a fight Show, Hide, SetPoint and SetAttribute on it are refused with
--   the game's "blocked" event and change nothing (world.secureSilent: no event, nothing changes).
-- * SetAttribute / GetAttribute on every button (SimpleFrameAPIDocumentation.lua:1169, :290).
-- * StatusBar:GetValue (SimpleStatusBarAPIDocumentation.lua:162), FontString:GetLineHeight
--   (SimpleFontStringAPIDocumentation.lua:203), UnitIsFriend (UnitDocumentation.lua:1977),
--   C_Secrets.ShouldAurasBeSecret (SecretPredicateAPIDocumentation.lua:119).
-- cl.acted counts every call that would act; a test checks it stays empty.
local function install11(cl, opts)
    opts = opts or {}
    local env, world = cl.env, cl.world
    local attrs = setmetatable({}, { __mode = "k" })
    cl.buttonAttributes = attrs
    cl.typeMethods.Button.SetAttribute = function(self, name, value)
        attrs[self] = attrs[self] or {}
        attrs[self][name] = value
    end
    cl.typeMethods.Button.GetAttribute = function(self, name) return attrs[self] and attrs[self][name] or nil end
    -- ScriptRegion:IsMouseEnabled (SimpleScriptRegionAPIDocumentation.lua:467). opts.mouseStays: a
    -- protected button answers that its mouse is still on (true), or hides the answer ("hidden").
    cl.typeMethods.Button.IsMouseEnabled = function(self)
        local st = cl._state(self)
        if opts.mouseStays and st.protected then
            if opts.mouseStays == "hidden" then return cl:secret(false) end
            return true
        end
        return st.mouse == true
    end
    cl.typeMethods.StatusBar.GetValue = function(self)
        local v = cl._state(self).barValue
        if world.barReadsHidden and v ~= nil and not world.secrets[v] then return cl:secret(v) end
        return v
    end
    cl.typeMethods.FontString.GetLineHeight = function() return 14 end
    rawset(env, "UnitIsFriend", function(_, unit)
        local u = world.units[unit]
        return u ~= nil and u.attackable ~= true
    end)
    rawset(env.C_Secrets, "ShouldAurasBeSecret", function() return world.inCombat and true or false end)
    cl.secureButtons = {}
    local create = env.CreateFrame
    rawset(env, "CreateFrame", function(kind, name, parent, template)
        if template ~= "SecureActionButtonTemplate" and template ~= "SecureUnitButtonTemplate" then
            return create(kind, name, parent, template)
        end
        if opts.noSecure then error("CreateFrame(): Couldn't find inherited node: " .. template, 2) end
        local f = create(kind, name, parent)
        cl._state(f).protected = true
        cl.secureButtons[#cl.secureButtons + 1] = f
        for _, method in ipairs({ "Show", "Hide", "SetPoint", "SetAttribute", "ClearAllPoints" }) do
            local base = f[method]
            rawset(f, method, function(self, ...)
                if world.inCombat then
                    if not world.secureSilent then cl:fire("ADDON_ACTION_BLOCKED", "PocketProbe", method .. "()") end
                    return
                end
                return base(self, ...)
            end)
        end
        return f
    end)
    -- Everything that would act. None of it may be called by the two taps or a situation trial.
    cl.acted = {}
    local function acts(tbl, key, label)
        rawset(tbl, key, function() cl.acted[#cl.acted + 1] = label end)
    end
    for _, name in ipairs({ "AcceptGroup", "DeclineGroup", "CancelDuel", "AcceptDuel", "AcceptResurrect", "DeclineResurrect",
        "RepairAllItems", "AcceptQuest", "CompleteQuest", "GetQuestReward", "BuyMerchantItem", "TargetUnit", "ClearTarget",
        "CastSpellByName", "UseAction" }) do
        acts(env, name, name)
    end
    acts(env.C_SummonInfo, "ConfirmSummon", "C_SummonInfo.ConfirmSummon")
    acts(env.C_SummonInfo, "CancelSummon", "C_SummonInfo.CancelSummon")
    acts(env.C_Container, "UseContainerItem", "C_Container.UseContainerItem")
    acts(env.C_MerchantFrame, "SellAllJunkItems", "C_MerchantFrame.SellAllJunkItems")
    acts(env.C_MountJournal, "SummonByID", "C_MountJournal.SummonByID")
    acts(env.C_ChatInfo, "SendChatMessage", "C_ChatInfo.SendChatMessage")
end

-- A client for probe 0.11.0: an enemy target with a nameplate unless opts.alone.
local function client11(opts)
    opts = opts or {}
    local c, P, db = new({ saved = opts.saved or { options = { auto = false } }, auto = false, setup = function(cl)
        install11(cl, opts)
        if not opts.alone then
            cl.world.units.target = { level = 12, health = 300, healthMax = 400, attackable = true, name = "Broken Fang" }
        end
        if opts.setup then opts.setup(cl) end
    end })
    c:advance(5)
    if not opts.alone then c:addNameplate("target") end
    return c, P, db
end

local function settingsText(c)
    local names, out = {}, {}
    for name in pairs(c.world.cvars) do names[#names + 1] = name end
    table.sort(names)
    for i, name in ipairs(names) do out[i] = name .. "=" .. tostring(c.world.cvars[name]) end
    return table.concat(out, ";")
end

local function plateCalls(c)
    local n = 0
    for _, call in ipairs(c.calls) do
        if type(call.name) == "string" and call.name:find("^Nameplate") then n = n + 1 end
    end
    return n
end

test("0.11.0 tap one: the survey and the new trials are in Check everything; kinds only are saved; nothing acts", function()
    local c, P, db = client11()
    local list, at = ids(P.CheckOutList())
    for _, id in ipairs(NEW_TRIALS) do
        check(at[id], id .. " is not in Check everything")
        check(P.trialById[id].noRow, id .. " has a row")
    end
    for _, id in ipairs(SITUATIONS) do
        check(P.trialById[id] and P.trialById[id].event, id .. " is not a waiting trial")
        check(not at[id], id .. " is in the pass")
    end
    check(#P.survey >= 150, "the survey has " .. #P.survey .. " rows")
    local seen = {}
    for _, e in ipairs(P.survey) do
        check(type(e.id) == "string" and type(e.area) == "string" and type(e.label) == "string", "a row lacks id, area or label")
        check(not seen[e.id], e.id .. " is listed twice")
        seen[e.id] = true
        check((type(e.call) == "string") ~= (type(e.fn) == "function"), e.id .. " needs one call or one function")
    end
    local before, platesBefore = settingsText(c), plateCalls(c)
    openPanel(c)
    c:click(checkButton(c))
    untilIdle(c, P)
    noErrors(c)
    eq(P.CheckStage(), "out")
    -- The survey: every row has an answer of a known kind under "out"; nothing under "fight" yet.
    eq(#db.survey.list, #P.survey)
    eq(db.survey.fight, nil)
    check(type(db.survey.out.at) == "string" and db.survey.out.at ~= "", "no time on the survey")
    for _, e in ipairs(db.survey.list) do
        local cellText = db.survey.out.cells[e.id]
        check(type(cellText) == "string", e.id .. " has no answer")
        check(SURVEY_KINDS[cellText:match("^(%a+)")], e.id .. ": " .. cellText)
    end
    local cells = db.survey.out.cells
    eq(cells["unit.player.health"], "plain number")
    eq(cells["unit.player.name"], "plain string")
    eq(cells["unit.target.health"], "plain number")
    eq(cells["unit.pet.health"], "no pet")
    eq(cells["unit.party1.health"], "no party member")
    eq(cells["dispel.party1.raid"], "no party member")
    eq(cells["dispel.player.raid"], "nothing", "alone, the rows for the player still answer")
    eq(cells["plate.health"], "plain number")
    eq(cells["rule.auras"], "plain boolean (no)", "the game's own yes / no answers keep their value")
    eq(cells["rule.any"], "missing")
    eq(cells["bag.money"], "plain number")
    -- Each new trial stored a result.
    for _, id in ipairs(NEW_TRIALS) do
        check(cell(db, id, KEY_PRESS), "no result for " .. id .. " (" .. tostring(P.status) .. ")")
    end
    eq(cell(db, "plate.child", KEY_PRESS), "allowed", tostring(db.last["plate.child"].message))
    eq(cell(db, "secure.button", KEY_PRESS), "all allowed", tostring(db.last["secure.button"].message))
    eq(cell(db, "unit.button", KEY_PRESS), "all allowed", tostring(db.last["unit.button"].message))
    check(db.last["unit.button"].message:find("move allowed, the button went with it", 1, true), db.last["unit.button"].message)
    eq(cell(db, "quick.slot", KEY_PRESS), "all allowed", tostring(db.last["quick.slot"].message))
    check(db.last["quick.slot"].message:find("the stack in the bag plain", 1, true), db.last["quick.slot"].message)
    eq(cell(db, "bar.fill", KEY_PRESS), "accepted · reads back plain", tostring(db.last["bar.fill"].message))
    eq(cell(db, "text.line", KEY_PRESS), "readable")
    check(db.last["text.line"].message:find("line height 14", 1, true), db.last["text.line"].message)
    eq(cell(db, "plate.friendly", KEY_PRESS), "none in view")
    check(db.last["plate.friendly"].message:find("in the open world; 1 nameplates handed over: friendly players 0", 1, true),
        db.last["plate.friendly"].message)
    eq(cell(db, "plate.settings", KEY_PRESS), "nil")
    -- Nothing acted, no game frame was changed, no setting is left changed, nothing personal is saved.
    eq(#c.acted, 0, "a call that acts was made: " .. table.concat(c.acted, ", "))
    eq(plateCalls(c), platesBefore, "a nameplate frame of the game's was changed")
    eq(settingsText(c), before, "a setting is left changed")
    eq(c.env.UnitExists("target"), true, "the target is kept")
    local text = savedText(db)
    for _, word in ipairs(WORLD_TEXT) do check(not text:find(word, 1, true), word .. " was saved") end
    -- Our frame is off the plate again, and no button of ours holds an action.
    for _, b in ipairs(c.secureButtons) do
        local a = c.buttonAttributes[b] or {}
        check(a.type == nil and a.item == nil and a.spell == nil, "a cast button of ours still holds an action")
    end
    local children = c._state(c.env.C_NamePlate.GetNamePlateForUnit("target")).children
    for _, child in ipairs(children) do
        check(child == c.env.C_NamePlate.GetNamePlateForUnit("target").UnitFrame, "a frame of ours is still on the plate")
    end
end)

test("0.11.0 tap two: the survey comes second in the fight check; hidden values are 'hidden'; cast buttons are refused and read back", function()
    local c, P, db = client11({ saved = { options = { auto = false }, check = { stage = "out", armed = true } } })
    local list, at = ids(P.CheckFightList())
    eq(list[1], "snap.chat")
    eq(list[2], "survey.read", "a short fight still gets the survey")
    for _, id in ipairs({ "plate.child", "plate.friendly", "secure.button", "unit.button", "quick.slot", "bar.fill", "plate.settings", "text.line" }) do
        check(at[id], id .. " is not in the fight check")
    end
    local seen = {}
    for _, id in ipairs(list) do check(not seen[id], id .. " is twice in the fight check") seen[id] = true end
    local platesBefore = plateCalls(c)
    c.world.unitSecret = true
    c:enterCombat(); c:advance(1)
    c:click(floatFight(c))
    untilIdle(c, P)
    noErrors(c)
    eq(P.CheckStage(), "fight")
    local cells = db.survey.fight.cells
    eq(cells["unit.player.health"], "hidden number")
    eq(cells["unit.target.healthmax"], "hidden number")
    eq(cells["unit.player.level"], "plain number")
    eq(cells["rule.auras"], "plain boolean (yes)")
    eq(cells["rule.lockdown"], "plain boolean (yes)")
    eq(db.survey.out, nil, "the other side is left alone")
    -- A cast button of ours in a fight: every step refused by the game; the plain button is not.
    eq(cell(db, "secure.button", KEY_FIGHT_PRESS), "all blocked", tostring(db.last["secure.button"].message))
    check(db.last["secure.button"].message:find("a plain button of ours: all allowed", 1, true), db.last["secure.button"].message)
    eq(cell(db, "unit.button", KEY_FIGHT_PRESS), "all blocked")
    check(db.last["unit.button"].message:find("carrying a unit button", 1, true), db.last["unit.button"].message)
    eq(cell(db, "quick.slot", KEY_FIGHT_PRESS), "all blocked")
    eq(cell(db, "bar.fill", KEY_FIGHT_PRESS), "accepted · reads back hidden", tostring(db.last["bar.fill"].message))
    eq(cell(db, "plate.child", KEY_FIGHT_PRESS), "allowed")
    -- The refusals were pinned on their trials: none counts as an after-effect.
    for _, t in ipairs(db.trials) do check(not t.id:find("^after%."), t.id .. " was recorded") end
    eq(#c.acted, 0, "a call that acts was made: " .. table.concat(c.acted, ", "))
    eq(plateCalls(c), platesBefore, "a nameplate frame of the game's was changed")
    eq(c.env.UnitExists("target"), true)
end)

test("0.11.0 survey: a raised call, a missing one, a secret that is a whole table and a silent refusal each have their own word", function()
    local c, P, db = client11({ setup = function(cl)
        cl.world.unitCallFails.UnitLevel = true
        cl.world.secureSilent = true
        rawset(cl.env, "GetMoney", function() return cl:secret(12345) end)
        rawset(cl.env.C_NamePlate, "GetNamePlateForUnit", function() return cl:secret({}) end)
    end })
    runOne(P, "survey.read"); c:advance(1)
    noErrors(c)
    local cells = db.survey.out.cells
    check(cells["unit.player.level"]:find("^raised: .*UnitLevel failed"), cells["unit.player.level"])
    check(#cells["unit.player.level"] <= 110, "the error text is cut short")
    eq(cells["bag.money"], "hidden number")
    eq(cells["plate.target"], "hidden table")
    eq(cells["cd.spell"], "missing")
    check(db.results["survey.read"][KEY_PRESS]:find("^%d+ plain · 2 hidden · %d+ raised$"), db.results["survey.read"][KEY_PRESS])
    check(not savedText(db):find("12345", 1, true), "a hidden value was saved")
    -- A refusal with no word from the game: nothing changed, so the step reads "ignored".
    c:enterCombat(); c:advance(2)
    runOne(P, "secure.button"); c:advance(1)
    eq(cell(db, "secure.button", KEY_FIGHT_PRESS), "all ignored", tostring(db.last["secure.button"].message))
    noErrors(c)
end)

test("0.11.0 open questions: no nameplate, no cast button template and a friendly player's plate each give a plain answer", function()
    local c, P, db = client11({ alone = true, noSecure = true })
    for _, id in ipairs({ "plate.child", "plate.friendly", "secure.button", "unit.button", "quick.slot" }) do
        runOne(P, id); c:advance(1)
    end
    noErrors(c)
    eq(cell(db, "plate.child", KEY_PRESS), "none in view")
    eq(cell(db, "plate.friendly", KEY_PRESS), "none in view")
    eq(cell(db, "secure.button", KEY_PRESS), "no cast button")
    eq(cell(db, "unit.button", KEY_PRESS), "no unit button")
    eq(cell(db, "quick.slot", KEY_PRESS), "no cast button")
    -- A friendly player in view: the plate is handed over and our frame goes on it and off again.
    local c2, P2, db2 = client11({ alone = true })
    c2.world.units.nameplate1 = { level = 20, health = 100, healthMax = 100, isPlayer = true, name = WHISPERER }
    rawset(c2.env, "UnitIsPlayer", function(unit) local u = c2.world.units[unit] return u ~= nil and u.isPlayer == true end)
    local plate = c2:addNameplate("nameplate1")
    local before = plateCalls(c2)
    runOne(P2, "plate.friendly"); c2:advance(1)
    noErrors(c2)
    eq(cell(db2, "plate.friendly", KEY_PRESS), "allowed", tostring(db2.last["plate.friendly"].message))
    check(db2.last["plate.friendly"].message:find("friendly players 1", 1, true), db2.last["plate.friendly"].message)
    eq(plateCalls(c2), before, "the game's plate was changed")
    for _, child in ipairs(c2._state(plate).children) do check(child == plate.UnitFrame, "our frame is still on the plate") end
    check(not savedText(db2):find(WHISPERER, 1, true), "a name was saved")
end)

-- 0.31.0 (review): the probe's own buttons. One whose mouse cannot be read as off stays hidden, and
-- the trials say so; what a fight kept from being put back is put back once the fight is over.
test("0.11.0 own buttons: a protected button whose mouse does not read as off is hidden and stays hidden; the trials say so", function()
    for _, how in ipairs({ true, "hidden" }) do
        local c, P, db = client11({ mouseStays = how })
        check(#c.secureButtons >= 5, "the stand-in made " .. #c.secureButtons .. " protected buttons")
        for i, f in ipairs(c.secureButtons) do eq(f:IsShown(), false, "protected button " .. i .. " shows at load") end
        openPanel(c)
        c:click(checkButton(c))
        untilIdle(c, P)
        noErrors(c)
        for i, f in ipairs(c.secureButtons) do eq(f:IsShown(), false, "protected button " .. i .. " shows after the pass") end
        for _, id in ipairs({ "secure.button", "unit.button", "quick.slot" }) do
            local message = db.last[id].message
            check(message:find("the mouse does not read as off on " .. (#c.secureButtons - 1) .. " of our buttons: kept hidden", 1, true),
                id .. ": " .. message)
        end
        eq(#c.acted, 0)
    end
    -- The usual client: the answer is a plain no, one button of each pair shows, nothing is noted.
    local c, P, db = client11()
    local shown = 0
    for _, f in ipairs(c.secureButtons) do if f:IsShown() then shown = shown + 1 end end
    eq(shown, 3, "the shown half of the cast pair and of the unit pair, and the unit button on our carrier frame")
    openPanel(c)
    c:click(checkButton(c))
    untilIdle(c, P)
    for _, id in ipairs({ "secure.button", "unit.button", "quick.slot" }) do
        check(not db.last[id].message:find("the mouse", 1, true), id .. ": " .. db.last[id].message)
    end
end)

test("0.11.0 own buttons: what a fight kept from being put back is put back once, when the fight is over, and then nothing listens", function()
    local c, P, db = client11()
    eq(P.SurveyTidyWaiting(), false)
    local own = P.SurveyButtons()
    local slot, pair = own.slot, own.secure
    check(slot and pair and own.plain, "the probe's own buttons are not handed out")
    -- Out of a fight the two trials leave their marks; the fight begins before they are undone.
    P.trialById["quick.slot"].run({})
    P.trialById["secure.button"].run({})
    eq(slot:GetAttribute("type"), "spell")
    eq(pair.a:IsShown(), true)
    eq(pair.b:IsShown(), false)
    c:enterCombat(); c:advance(0.1)
    P.trialById["quick.slot"].undo({})
    P.trialById["secure.button"].undo({})
    eq(slot:GetAttribute("type"), "spell", "cleared in a fight")
    eq(pair.a:IsShown(), true, "put back in a fight")
    eq(P.SurveyTidyWaiting(), true, "nothing waits for the fight's end")
    noErrors(c)
    c:leaveCombat(); c:advance(0.1)
    eq(slot:GetAttribute("type"), nil, "the slot's settings linger after the fight")
    eq(slot:GetAttribute("item"), nil)
    eq(slot:GetAttribute("spell"), nil)
    eq(pair.a:IsShown(), false, "the pair lingers after the fight")
    eq(pair.b:IsShown(), true)
    eq(own.plain.a:IsShown(), false)
    eq(own.plain.b:IsShown(), true)
    eq(P.SurveyTidyWaiting(), false, "still listening")
    -- Once only: a later fight's end touches nothing.
    P.trialById["quick.slot"].run({})
    c:enterCombat(); c:advance(0.1); c:leaveCombat(); c:advance(0.1)
    eq(slot:GetAttribute("type"), "spell", "a later fight's end cleared the slot though nothing waited")
    P.trialById["quick.slot"].undo({})
    eq(slot:GetAttribute("type"), nil)
    eq(P.SurveyTidyWaiting(), false)
    noErrors(c)
end)

test("0.11.0 situations: armed by the tap, each looks once when its moment comes, never acts, and then stops listening", function()
    local c, P, db = client11()
    -- Not armed: a vendor records nothing and nothing listens.
    eq(#P.MomentsListening(), 0)
    c:openMerchant(); c:advance(2); c:closeMerchant()
    eq(db.results["sit.vendor"], nil, "it ran without Check everything")
    eq(P.MomentsWaiting(), nil)
    openPanel(c)
    c:click(checkButton(c))
    eq(table.concat(P.MomentsListening(), " "), MOMENT_EVENTS, "armed at the tap")
    untilIdle(c, P)
    eq(db.check.armed, true)
    eq(P.MomentsWaiting(), "vendor, quest window, invite, summon, duel, resurrection")
    -- The game reloads (step 1's save): still armed, and the status line says what is left.
    local c2, P2, db2 = client11({ saved = db })
    eq(P2.status, "Out of a fight: done. Start a fight: the fight check starts by itself. "
        .. "Waiting for: vendor, quest window, invite, summon, duel, resurrection.")
    eq(table.concat(P2.MomentsListening(), " "), MOMENT_EVENTS)
    local before = settingsText(c2)
    c2:openMerchant()
    eq(db2.results["sit.vendor"], nil, "it looks a moment after the event")
    c2:advance(1)
    eq(cell(db2, "sit.vendor", KEY_AUTO), "readable", tostring(db2.last["sit.vendor"] and db2.last["sit.vendor"].message))
    local message = db2.last["sit.vendor"].message
    check(message:find("came with MERCHANT_SHOW", 1, true) and message:find("MerchantFrame shown", 1, true), message)
    check(message:find("there, not called: RepairAllItems", 1, true), message)
    check(not table.concat(P2.MomentsListening(), " "):find("MERCHANT_SHOW", 1, true), "it still listens for a vendor")
    check(P2.status:find("Waiting for: quest window, invite, summon, duel, resurrection.", 1, true), P2.status)
    -- Once only: a second vendor adds nothing.
    local details = #db2.details
    c2:closeMerchant(); c2:openMerchant(); c2:advance(2); c2:closeMerchant()
    eq(#db2.details, details, "the vendor was looked at twice")
    -- The other five.
    c2:inviteFrom(WHISPERER, "Player-1-0000ABCD"); c2:advance(1)
    c2:duelFrom(WHISPERER); c2:advance(1)
    c2:summonFrom(WHISPERER); c2:advance(1)
    c2:resurrectFrom(WHISPERER); c2:advance(1)
    c2:questGiver({ kind = "gossip", quests = { { id = 7, title = "Kill Ten Rats" } } })
    c2:talkToQuestGiver(); c2:advance(1)
    noErrors(c2)
    for _, id in ipairs(SITUATIONS) do
        local result = cell(db2, id, KEY_AUTO) or cell(db2, id, KEY_FIGHT)
        local seenIn
        for key in pairs(db2.results[id] or {}) do seenIn = key end
        check(seenIn, id .. " was not recorded (" .. tostring(P2.status) .. ")")
        check(db2.results[id][seenIn] == "readable", id .. ": " .. tostring(db2.results[id][seenIn]))
    end
    check(db2.last["sit.invite"].message:find("the box PARTY_INVITE shown", 1, true), db2.last["sit.invite"].message)
    check(db2.last["sit.invite"].message:find("there, not called: AcceptGroup, DeclineGroup", 1, true), db2.last["sit.invite"].message)
    check(db2.last["sit.summon"].message:find("who summons readable", 1, true), db2.last["sit.summon"].message)
    check(db2.last["sit.res"].message:find("dead or ghost yes", 1, true), db2.last["sit.res"].message)
    -- All met: nothing listens, nothing is waited for, nothing acted, nothing personal is saved.
    eq(#P2.MomentsListening(), 0, "still listening: " .. table.concat(P2.MomentsListening(), " "))
    eq(P2.MomentsWaiting(), nil)
    eq(P2.status, "Out of a fight: done. Start a fight: the fight check starts by itself.")
    eq(#c2.acted, 0, "a call that acts was made: " .. table.concat(c2.acted, ", "))
    eq(settingsText(c2), before)
    eq(c2.world.popups.PARTY_INVITE, true, "the invite box is left as it was")
    local text = savedText(db2)
    for _, word in ipairs(WORLD_TEXT) do check(not text:find(word, 1, true), word .. " was saved") end
    check(not text:find("Goldshire", 1, true), "the summon's place was saved")
end)

-- 0.31.0 (review): GOSSIP_SHOW comes at every innkeeper and flight master, and a window can close
-- within the short wait: the quest window's moment is kept for a quest window.
test("0.11.0 situations: a talk with no quests, or a window gone before the look, leaves the quest window waiting; a quest window records it once", function()
    local saved = { options = { auto = false }, check = { stage = "done", armed = true } }
    local c, P, db = client11({ saved = saved })
    check(P.MomentsWaiting():find("quest window", 1, true), P.MomentsWaiting())
    -- An innkeeper: a talk window that offers no quest.
    c:questGiver({ kind = "gossip" })
    c:talkToQuestGiver(); c:advance(1)
    eq(db.results["sit.quest"], nil, "a talk with no quests used the moment up")
    check(P.MomentsWaiting():find("quest window", 1, true), P.MomentsWaiting())
    check(table.concat(P.MomentsListening(), " "):find("GOSSIP_SHOW", 1, true), "no longer listening for a talk")
    check(table.concat(P.MomentsListening(), " "):find("QUEST_DETAIL", 1, true), "no longer listening for a quest window")
    c:closeQuestGiver(); c:advance(1)
    -- A second one right after: the look is tried again, and waits again.
    c:talkToQuestGiver(); c:advance(1)
    eq(db.results["sit.quest"], nil)
    c:closeQuestGiver(); c:advance(1)
    -- A quest giver whose window closes within the wait.
    local giver = c:questGiver({ kind = "gossip", offers = { { id = 9, title = "Kill Ten Rats" } } })
    c:talkToQuestGiver(); c:closeQuestGiver(); c:advance(1)
    eq(db.results["sit.quest"], nil, "a window that had closed used the moment up")
    check(P.MomentsWaiting():find("quest window", 1, true), P.MomentsWaiting())
    -- The quest's own window: recorded, once.
    c:talkToQuestGiver(); c:advance(0.1)
    c:openQuestDetail(giver.offers[1]); c:advance(1)
    eq(cell(db, "sit.quest", KEY_AUTO), "readable", tostring(db.last["sit.quest"] and db.last["sit.quest"].message))
    local message = db.last["sit.quest"].message
    check(message:find("QuestFrame shown", 1, true) or message:find("talk: quests offered", 1, true), message)
    check(not P.MomentsWaiting():find("quest window", 1, true), P.MomentsWaiting())
    check(not table.concat(P.MomentsListening(), " "):find("GOSSIP_SHOW", 1, true), "still listening for a talk")
    local details = #db.details
    c:closeQuestGiver(); c:advance(1)
    c:talkToQuestGiver(); c:advance(1)
    c:openQuestDetail(giver.offers[1]); c:advance(1)
    eq(#db.details, details, "the quest window was looked at twice")
    eq(#c.acted, 0, "a call that acts was made: " .. table.concat(c.acted, ", "))
    noErrors(c)
end)

test("0.11.0 situations: Start over stops the waiting; Clear saved results makes a met one wait again", function()
    local saved = { options = { auto = false }, check = { stage = "done", armed = true } }
    local c, P, db = client11({ saved = saved })
    eq(P.status, "Both checks saved: send PocketProbe.lua now, or after: vendor, quest window, invite, summon, duel, resurrection.")
    c:openMerchant(); c:advance(1); c:closeMerchant()
    check(cell(db, "sit.vendor", KEY_AUTO), "the vendor was recorded")
    check(not P.MomentsWaiting():find("vendor", 1, true), P.MomentsWaiting())
    -- Clear saved results (two taps): the vendor's result is gone, so it is waited for again.
    P.ClearSaved(); P.ClearSaved()
    eq(db.results["sit.vendor"], nil)
    eq(db.survey, nil, "the survey's answers go with the results")
    check(P.MomentsWaiting():find("^vendor"), P.MomentsWaiting())
    check(table.concat(P.MomentsListening(), " "):find("MERCHANT_SHOW", 1, true), "not listening for a vendor again")
    -- Start over: nothing waits and nothing listens; a vendor records nothing.
    P.CheckButton()
    eq(P.CheckStage(), nil)
    eq(db.check.armed, false)
    eq(#P.MomentsListening(), 0)
    c:openMerchant(); c:advance(2)
    eq(db.results["sit.vendor"], nil)
    noErrors(c)
end)

test("0.11.0 status: the nine calls that need their own button are named until they have an answer; all done says so", function()
    local c, P, db, made = callClient({ setup = function(cl) install11(cl) end })
    eq(#P.CallsLeft(), 9)
    eq(table.concat(P.CallsLeft(), " "), "DeclineGroup AcceptGroup CancelDuel AcceptResurrect ConfirmSummon CompleteQuest "
        .. "GetQuestReward AcceptQuest RepairAllItems")
    -- Before the first tap the line only says how to start.
    eq(P.PanelStatus(), "Out of a fight: tap Check everything. Then start a fight: the fight check starts by itself.")
    openPanel(c)
    c:click(checkButton(c))
    untilIdle(c, P)
    eq(#P.CallsLeft(), 9, "the two taps never make one of the nine calls")
    c:advance(4)
    eq(#c.acted, 0, "a call that acts was made: " .. table.concat(c.acted, ", "))
    -- A saved table after both taps, with every situation met and one call answered.
    local saved = { options = { auto = false }, check = { stage = "done", armed = true }, results = {} }
    for _, id in ipairs(SITUATIONS) do saved.results[id] = { [KEY_AUTO] = "readable" } end
    saved.results["call.decline"] = { [KEY_PRESS] = "allowed" }
    local c3, P3, db3 = client11({ saved = saved })
    eq(P3.status, "All done: send PocketProbe.lua.")
    eq(#P3.MomentsListening(), 0, "nothing listens once all six are met")
    local line = P3.PanelStatus()
    check(line:find("^All done: send PocketProbe.lua. Own buttons, Game calls tab: AcceptGroup, CancelDuel, "), line)
    check(not line:find("DeclineGroup", 1, true), "an answered call is still named: " .. line)
    check(#line <= 190, "the line is " .. #line .. " letters")
    -- With little room the names are cut and counted, never dropped without a word.
    eq(P3.CallsLeftText(60), "Own buttons, Game calls tab: AcceptGroup and 7 more.")
    -- The panel opens on Check everything, and the wide line under the rows says what is left.
    openPanel(c3)
    local wide
    for _, rec in ipairs(c3:frames()) do
        if rec.frame == rawget(c3.env, "PocketProbePanel") then
            for _, region in ipairs(rec.regions or {}) do
                local t = region.GetText and region:GetText()
                if type(t) == "string" and t:find("What is left:", 1, true) then wide = t end
            end
        end
    end
    check(wide and wide:find("Own buttons, Game calls tab: AcceptGroup", 1, true), "the wide line: " .. tostring(wide))
    noErrors(c); noErrors(c3)
end)

test("0.11.0: results from another probe version take the survey and the steps of Check everything with them", function()
    local saved = { probe = "0.10.4", options = { auto = false }, check = { stage = "out", armed = true },
        survey = { list = { { id = "old", area = "Old", label = "old" } }, out = { cells = { old = "plain number" } } },
        results = { ["sit.vendor"] = { [KEY_AUTO] = "readable" } } }
    local c, P, db = client11({ saved = saved })
    eq(db.survey, nil)
    eq(P.CheckStage(), nil)
    eq(#P.MomentsListening(), 0, "nothing listens until Check everything is tapped again")
    eq(P.status, "Out of a fight: tap Check everything. Then start a fight: the fight check starts by itself.")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Probe 0.12.0: the handheld questions
---------------------------------------------------------------------------

local HANDHELD_IDS = { "pad-labels-read", "pad-labels-set", "macro-make-remove", "totem-sets-read",
    "gear-set-save-wear-remove", "team-roles-read", "tank-dpad-rewrite", "team-key-bind", "invite-named",
    "minimap-zoom", "weapon-coating-read", "own-buff-read" }
local HANDHELD_RISKY = { ["pad-labels-set"] = true, ["tank-dpad-rewrite"] = true }

-- The game names these trials use, as the source describes them; one table
-- of what the "game" holds so a test can read it back after a trial.
local function installHandheld(c, opts)
    opts = opts or {}
    local env, world = c.env, c.world
    local g = { style = "Generic", macros = {}, sets = {}, zoom = 2, invites = {}, keys = 0,
        units = { top = "party1", right = "party2", bottom = "party3", left = "party4" }, roster = {},
        friends = { { name = "Brann", connected = true } } }
    env.__handheld = g
    -- Controller: GamePadDocumentation.lua:28, 108, 153, 168, 183, 241
    local pending
    rawset(env, "C_GamePad", {
        GetActiveDeviceID = function() return 7 end,
        GetDeviceRawState = function(id) return { vendorID = 1, productID = id } end,
        GetDeviceMappedState = function() return { labelStyle = g.style } end,
        GetConfig = function(id) return { configID = id, labelStyle = g.style } end,
        SetConfig = function(cfg)
            if opts.padRefuses then error("SetConfig refused") end
            pending = cfg.labelStyle
        end,
        ApplyConfigs = function() g.style = pending or g.style end,
    })
    -- Macros: Blizzard_MacroUI.lua:317, Blizzard_MacroIconSelector.lua:109
    rawset(env, "CreateMacro", function(name, icon, body, perChar)
        if world.inCombat then error("CreateMacro refused in a fight") end
        g.macros[#g.macros + 1] = { name = name, icon = icon, body = body, perChar = perChar }
        return #g.macros
    end)
    rawset(env, "DeleteMacro", function(i) table.remove(g.macros, i) end)
    -- Gear sets: EquipmentManagerDocumentation.lua
    rawset(env, "C_EquipmentSet", {
        CanUseEquipmentSets = function() return opts.noSets ~= true end,
        CreateEquipmentSet = function(name) g.sets[name] = { id = #g.sets + 100, saved = false, worn = false } end,
        GetEquipmentSetID = function(name) return g.sets[name] and g.sets[name].id or nil end,
        SaveEquipmentSet = function(id) for _, s in pairs(g.sets) do if s.id == id then s.saved = true end end end,
        UseEquipmentSet = function(id)
            if world.inCombat then error("UseEquipmentSet refused in a fight") end
            for _, s in pairs(g.sets) do if s.id == id then s.worn = true end end
        end,
        DeleteEquipmentSet = function(id) for name, s in pairs(g.sets) do if s.id == id then g.sets[name] = nil end end end,
    })
    -- Spells, totems, roles
    rawset(env, "C_SpellBook", { IsSpellKnown = function(id) return id == 66842 or id == 36936 end })
    rawset(env, "GetMultiCastTotemSpells", function(slot) return 1000 + slot, 2000 + slot end)
    rawset(env, "MultiCastActionBarFrame", { IsShown = function() return true end })
    rawset(env, "UnitGroupRolesAssigned", function(unit)
        return ({ player = "DAMAGER", party1 = "TANK", party2 = "HEALER" })[unit] or "NONE"
    end)
    if not opts.noPartyAssignment then
        rawset(env, "GetPartyAssignment", function(kind, unit) return kind == "MAINTANK" and unit == "party1" end)
    end
    -- The party and the bar
    world.group = opts.group or "party"
    rawset(env, "IsInGroup", function() return world.group ~= "none" end)
    rawset(env, "IsInRaid", function() return world.group == "raid" end)
    rawset(env, "UnitExists", function(unit) return unit == "party1" or unit == "player" end)
    if opts.bar ~= false then
        local function button(which)
            local attributes = { unit = g.units[which], type = "target" }
            return {
                GetAttribute = function(_, name) return attributes[name] end,
                SetAttribute = function(_, name, value)
                    if world.inCombat then
                        c:fire("ADDON_ACTION_BLOCKED", "PocketProbe", "SetAttribute()")
                        return
                    end
                    attributes[name] = value
                end,
            }
        end
        rawset(env, "GamepadMainActionBarFrameFriendlyTargetingActionBar", {
            dpadTopButton = button("top"), dpadRightButton = button("right"),
            dpadBottomButton = button("bottom"), dpadLeftButton = button("left"),
        })
    end
    -- Inviting, friends
    rawset(env, "C_PartyInfo", { InviteUnit = function(name) g.invites[#g.invites + 1] = name end })
    rawset(env, "C_FriendList", {
        GetNumFriends = function() return #g.friends end,
        GetFriendInfoByIndex = function(i) return g.friends[i] end,
    })
    -- Minimap
    rawset(env, "Minimap", {
        GetZoom = function() return g.zoom end,
        GetZoomLevels = function() return 5 end,
        SetZoom = function(_, z) g.zoom = z end,
    })
    -- Coatings and buffs
    rawset(env, "Enum", setmetatable({ WeaponSlot = { MainHand = 0, OffHand = 1, Ranged = 2 } }, { __index = env.Enum }))
    rawset(env, "C_Item", { GetWeaponEnchantInfo = function() return { hasEnchant = true, timeLeft = 120000, charges = 0 } end })
    rawset(env, "C_UnitAuras", {
        GetAuraDataByIndex = function() return { spellId = 1459 } end,
        GetPlayerAuraBySpellID = function(id) return { spellId = id } end,
    })
    rawset(env, "C_Secrets", { HasSecretRestrictions = function() return true end, ShouldAurasBeSecret = function() return false end })
    return g
end

local function newHandheld(opts)
    opts = opts or {}
    local holder = {}
    local saved = opts.saved or { options = { auto = false, risky = true } }
    local c, P, db = new({ saved = saved, auto = false, setup = function(cl) holder.g = installHandheld(cl, opts) end })
    c:advance(5)
    return c, P, db, holder.g
end

local function runHandheld(c, P, id, wait)
    P.RunOne(P.trialById[id])
    c:advance(wait or 2)
end

test("handheld: the twelve trials exist, manual and without a row; the risky ones are marked", function()
    local c, P, db = new({ auto = false })
    for _, id in ipairs(HANDHELD_IDS) do
        local t = P.trialById[id]
        check(t, id .. " is missing")
        eq(t.manual, true, id .. " manual")
        eq(t.noRow, true, id .. " noRow")
        eq(t.risky == true, HANDHELD_RISKY[id] == true, id .. " risky flag")
    end
    eq(P.trialById["invite-named"].own, true, "invite has its own button")
    eq(P.trialById["tank-dpad-rewrite"].kind, "action")
    noErrors(c)
end)

test("handheld: none of them is in an automatic pass, Run all safe, Check everything or the Fight tests", function()
    local c, P, db = newHandheld({ saved = { options = { auto = true, risky = true } } })
    c:advance(40)
    for _, id in ipairs(HANDHELD_IDS) do check(not db.results[id], id .. " ran in an automatic pass") end
    local lists = { safe = P.SafeList(false), out = P.CheckOutList(), fight = P.FightList(true), checkFight = P.CheckFightList() }
    for name, list in pairs(lists) do
        for _, t in ipairs(list) do check(not t.handheld, t.id .. " is in the " .. name .. " list") end
    end
    noErrors(c)
end)

test("handheld: on a client without the names each trial says so and nothing errors", function()
    local c, P, db = new({ saved = { options = { auto = false, risky = true } }, auto = false })
    c:advance(5)
    local missing = { "pad-labels-read", "pad-labels-set", "macro-make-remove", "gear-set-save-wear-remove",
        "team-roles-read", "invite-named" }
    for _, id in ipairs(missing) do
        P.RunOne(P.trialById[id]); c:advance(2)
        local r = cell(db, id, KEY_PRESS)
        check(r == "missing" or db.log[#db.log]:find(id, 1, true), id .. " answered " .. tostring(r))
    end
    for _, id in ipairs({ "totem-sets-read", "minimap-zoom", "weapon-coating-read", "own-buff-read" }) do
        P.RunOne(P.trialById[id]); c:advance(2)
        check(cell(db, id, KEY_PRESS) ~= nil, id .. " recorded nothing")
    end
    eq(cell(db, "pad-labels-read", KEY_PRESS), "missing")
    check(db.last["pad-labels-read"].message:find("not on this client", 1, true), db.last["pad-labels-read"].message)
    noErrors(c)
end)

test("handheld: button pictures are read as one of four words", function()
    local c, P, db, g = newHandheld()
    runHandheld(c, P, "pad-labels-read")
    eq(cell(db, "pad-labels-read", KEY_PRESS), "allowed")
    check(db.last["pad-labels-read"].message:find("label style Generic", 1, true), db.last["pad-labels-read"].message)
    g.style = "Something odd"
    runHandheld(c, P, "pad-labels-read")
    check(db.last["pad-labels-read"].message:find("label style other", 1, true), db.last["pad-labels-read"].message)
    noErrors(c)
end)

test("handheld: the label style is set to Reverse and put back; a refusal is recorded and it is put back too", function()
    local c, P, db, g = newHandheld()
    local seen
    local real = c.env.C_GamePad.ApplyConfigs
    rawset(c.env.C_GamePad, "ApplyConfigs", function() real(); seen = seen or g.style end)
    g.style = "Shapes"
    runHandheld(c, P, "pad-labels-set")
    eq(cell(db, "pad-labels-set", KEY_PRESS), "allowed")
    eq(seen, "Reverse", "Reverse was applied")
    eq(g.style, "Shapes", "put back")
    local c2, P2, db2, g2 = newHandheld({ padRefuses = true })
    runHandheld(c2, P2, "pad-labels-set")
    eq(cell(db2, "pad-labels-set", KEY_PRESS), "error")
    eq(g2.style, "Generic")
    noErrors(c); noErrors(c2, "refuse")
end)

test("handheld: the risky pair is refused while the Risky switch is off", function()
    local c, P, db, g = newHandheld({ saved = { options = { auto = false, risky = false } } })
    runHandheld(c, P, "pad-labels-set")
    runHandheld(c, P, "tank-dpad-rewrite")
    check(not db.results["pad-labels-set"] and not db.results["tank-dpad-rewrite"], "a risky trial ran with Risky off")
    eq(g.style, "Generic")
    noErrors(c)
end)

test("handheld: the macro is made with the asked words and deleted again", function()
    local c, P, db, g = newHandheld()
    local made
    local create = c.env.CreateMacro
    rawset(c.env, "CreateMacro", function(...) local i = create(...); made = { ... }; return i end)
    runHandheld(c, P, "macro-make-remove")
    eq(cell(db, "macro-make-remove", KEY_PRESS), "allowed")
    eq(made[1], "PEprobe"); eq(made[2], "INV_MISC_QUESTIONMARK"); eq(made[3], "/cast !Shoot"); eq(made[4], true)
    eq(#g.macros, 0, "deleted")
    -- Not tried in a fight (ready check); nothing made.
    c:enterCombat(); c:advance(2)
    runHandheld(c, P, "macro-make-remove")
    check(not cell(db, "macro-make-remove", KEY_FIGHT_PRESS), "tried in a fight")
    eq(#g.macros, 0)
    noErrors(c)
end)

test("handheld: the totem trial answers for the four calls, the four slots and the bar", function()
    local c, P, db = newHandheld()
    runHandheld(c, P, "totem-sets-read")
    eq(cell(db, "totem-sets-read", KEY_PRESS), "allowed")
    local m = db.last["totem-sets-read"].message
    check(m:find("66842 yes", 1, true) and m:find("66843 no", 1, true) and m:find("36936 yes", 1, true), m)
    check(m:find("spells per slot 2/2/2/2", 1, true) and m:find("totem bar shown yes", 1, true), m)
    noErrors(c)
end)

test("handheld: the gear set is made, saved, worn and deleted; no sets allowed, and a fight, are recorded", function()
    local c, P, db, g = newHandheld()
    runHandheld(c, P, "gear-set-save-wear-remove")
    eq(cell(db, "gear-set-save-wear-remove", KEY_PRESS), "allowed")
    eq(next(g.sets), nil, "the set PE probe is deleted")
    -- A set left by an earlier cut-short run does not stop it.
    g.sets["PE probe"] = { id = 55 }
    runHandheld(c, P, "gear-set-save-wear-remove")
    eq(cell(db, "gear-set-save-wear-remove", KEY_PRESS), "allowed")
    eq(next(g.sets), nil)
    c:enterCombat(); c:advance(2)
    runHandheld(c, P, "gear-set-save-wear-remove")
    check(not cell(db, "gear-set-save-wear-remove", KEY_FIGHT_PRESS), "tried in a fight")
    eq(next(g.sets), nil)
    local c2, P2, db2, g2 = newHandheld({ noSets = true })
    runHandheld(c2, P2, "gear-set-save-wear-remove")
    eq(cell(db2, "gear-set-save-wear-remove", KEY_PRESS), "no effect")
    eq(next(g2.sets), nil)
    noErrors(c); noErrors(c2, "nosets")
end)

test("handheld: roles of the player and the party are read as words, and GetPartyAssignment is optional", function()
    local c, P, db = newHandheld()
    runHandheld(c, P, "team-roles-read")
    eq(cell(db, "team-roles-read", KEY_PRESS), "allowed")
    local m = db.last["team-roles-read"].message
    check(m:find("you DAMAGER, main tank no", 1, true) and m:find("party1 TANK, main tank yes", 1, true), m)
    local c2, P2, db2 = newHandheld({ noPartyAssignment = true })
    runHandheld(c2, P2, "team-roles-read")
    check(db2.last["team-roles-read"].message:find("party1 TANK, no call", 1, true), db2.last["team-roles-read"].message)
    noErrors(c); noErrors(c2, "two")
end)

test("handheld: the tank trial swaps two party buttons, watches the events, and puts them back", function()
    local c, P, db, g = newHandheld()
    local bar = c.env.GamepadMainActionBarFrameFriendlyTargetingActionBar
    P.RunOne(P.trialById["tank-dpad-rewrite"])
    c:advance(1)
    eq(bar.dpadTopButton:GetAttribute("unit"), "party2", "swapped")
    eq(bar.dpadRightButton:GetAttribute("unit"), "party1", "swapped")
    c:fire("GROUP_ROSTER_UPDATE")
    -- The game undoes the swap at the fight's start.
    c:enterCombat(); c:advance(1)
    c:leaveCombat(); c:advance(40)
    eq(bar.dpadTopButton:GetAttribute("unit"), "party1", "put back")
    eq(bar.dpadRightButton:GetAttribute("unit"), "party2", "put back")
    eq(cell(db, "tank-dpad-rewrite", KEY_PRESS), "allowed")
    local m = db.last["tank-dpad-rewrite"].message
    check(m:find("after roster change: still there", 1, true) and m:find("after fight start: still there", 1, true)
        and m:find("after fight end: still there", 1, true), m)
    eq(c.frameEvents and 0 or 0, 0)
    noErrors(c)
end)

test("handheld: the tank trial records a swap the game undid, and a blocked change in a fight", function()
    local c, P, db = newHandheld()
    local bar = c.env.GamepadMainActionBarFrameFriendlyTargetingActionBar
    P.RunOne(P.trialById["tank-dpad-rewrite"])
    c:advance(1)
    -- The game's own refresh writes the units back.
    bar.dpadTopButton:SetAttribute("unit", "party1"); bar.dpadRightButton:SetAttribute("unit", "party2")
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(40)
    eq(cell(db, "tank-dpad-rewrite", KEY_PRESS), "no effect")
    check(db.last["tank-dpad-rewrite"].message:find("after roster change: undone", 1, true), db.last["tank-dpad-rewrite"].message)
    -- Nobody in the party, a raid and a fight: nothing is tried.
    local c2, P2, db2 = newHandheld({ group = "none" })
    runHandheld(c2, P2, "tank-dpad-rewrite")
    check(not db2.results["tank-dpad-rewrite"], "ran without a party")
    local c3, P3, db3, g3 = newHandheld({ bar = false })
    runHandheld(c3, P3, "tank-dpad-rewrite")
    eq(cell(db3, "tank-dpad-rewrite", KEY_PRESS), "missing")
    noErrors(c); noErrors(c2, "two"); noErrors(c3, "three")
end)

test("handheld: a swap that cannot be put back in a fight is put back when it ends", function()
    local c, P, db = newHandheld()
    local bar = c.env.GamepadMainActionBarFrameFriendlyTargetingActionBar
    P.RunOne(P.trialById["tank-dpad-rewrite"])
    c:advance(1)
    c:enterCombat(); c:advance(1)
    -- The game writes the saved file while the fight goes on: everything is put back, as far as it can be.
    c:fire("PLAYER_LOGOUT"); c:advance(1)
    eq(bar.dpadTopButton:GetAttribute("unit"), "party2", "cannot be put back in the fight")
    c:leaveCombat(); c:advance(1)
    eq(bar.dpadTopButton:GetAttribute("unit"), "party1", "put back after the fight")
    eq(bar.dpadRightButton:GetAttribute("unit"), "party2", "put back after the fight")
    noErrors(c)
end)

test("handheld: the team key is bound, counts target changes in and out of a fight, and is cleared", function()
    local c, P, db = newHandheld()
    P.teamKey = "PADLSHOULDER"
    P.RunOne(P.trialById["team-key-bind"])
    c:advance(1)
    eq(c.env.GetBindingAction("PADLSHOULDER", true):find("PocketProbeTeamButton", 1, true) ~= nil, true, "bound")
    c:fire("PLAYER_TARGET_CHANGED")
    c:enterCombat(); c:advance(1)
    c:fire("PLAYER_TARGET_CHANGED")
    c:leaveCombat()
    c:advance(40)
    eq(cell(db, "team-key-bind", KEY_PRESS), "allowed")
    local m = db.last["team-key-bind"].message
    check(m:find("out of a fight 1, in a fight 1", 1, true), m)
    eq(c.env.GetBindingAction("PADLSHOULDER", true), "", "cleared")
    -- No press: the answer is "can't tell", and the key is cleared too.
    local c2, P2, db2 = newHandheld()
    P2.RunOne(P2.trialById["team-key-bind"])
    c2:advance(40)
    eq(cell(db2, "team-key-bind", KEY_PRESS), P2.CANT_TELL)
    eq(c2.env.GetBindingAction("PADRSTICK", true), "")
    noErrors(c); noErrors(c2, "nopress")
end)

test("handheld: the team key in a fight stays until the fight is over, then is cleared", function()
    local c, P, db = newHandheld()
    P.RunOne(P.trialById["team-key-bind"])
    c:advance(1)
    c:enterCombat(); c:advance(40)
    -- The trial's time is over while the fight goes on: clearing waits.
    c:leaveCombat(); c:advance(1)
    eq(c.env.GetBindingAction("PADRSTICK", true), "", "cleared after the fight")
    noErrors(c)
end)

test("handheld: the typed name goes in one step, the bare command takes two, and no name is remembered or saved", function()
    local c, P, db, g = newHandheld()
    local slash = c.env.SlashCmdList["POCKETPROBE"]
    -- The trial alone, with no name chosen, invites nobody.
    runHandheld(c, P, "invite-named")
    eq(#g.invites, 0)
    slash("invite Whisperer"); c:advance(2)
    eq(g.invites[1], "Whisperer", "a typed name is one step")
    eq(cell(db, "invite-named", KEY_PRESS), "allowed")
    eq(P.inviteName, nil, "the typed name is not remembered")
    -- The bare command: the first use only shows the name (not the typed one from before).
    slash("invite"); c:advance(1)
    eq(#g.invites, 1, "the bare command asks first")
    check(P.status:find("Invite Brann? Tap Invite again", 1, true), P.status)
    slash("invite"); c:advance(2)
    eq(g.invites[2], "Brann", "the second use sends it")
    local text = table.concat(dump(db), " ")
    for _, name in ipairs({ "Brann", "Whisperer" }) do
        check(not text:find(name, 1, true), name .. " was saved")
    end
    noErrors(c)
end)


test("handheld: the macro, gear set and zoom trials are not tried in a fight (like the others)", function()
    local c, P, db, g = newHandheld()
    c:enterCombat(); c:advance(2)
    for _, id in ipairs({ "macro-make-remove", "gear-set-save-wear-remove", "minimap-zoom" }) do
        runHandheld(c, P, id)
        check(not cell(db, id, KEY_FIGHT_PRESS), id .. " was tried in a fight")
    end
    eq(#g.macros, 0); eq(next(g.sets), nil); eq(g.zoom, 2)
    noErrors(c)
end)

test("handheld: the invite skips friends who are not online; nobody online sends nothing and says so", function()
    local c, P, db, g = newHandheld()
    g.friends = { { name = "Offliner", connected = false }, { name = "Brann", connected = true } }
    eq(P.InviteTarget(), "Brann")
    g.friends = { { name = "Offliner", connected = false } }
    eq(P.InviteTarget(), nil)
    c:click(showTrial(c, P, "ctl.new").ppAnswer[2])
    c:advance(1)
    eq(#g.invites, 0, "nobody was invited")
    check(P.status:find("No friend is online", 1, true), P.status)
    runHandheld(c, P, "invite-named")
    check(not cell(db, "invite-named", KEY_PRESS), "the trial ran with nobody online")
    noErrors(c)
end)

test("handheld: the name shown is the name invited: a friend who went offline between the taps gets nobody invited", function()
    local c, P, db, g = newHandheld()
    g.friends = { { name = "Brann", connected = true }, { name = "Mekka", connected = true } }
    local invite = function() return showTrial(c, P, "ctl.new").ppAnswer[2] end
    c:click(invite()); c:advance(1)
    check(P.status:find("Invite Brann?", 1, true), P.status)
    g.friends[1].connected = false      -- Brann left; Mekka would now be the first online friend
    c:click(invite()); c:advance(2)
    eq(#g.invites, 0, "nobody was invited, not even the next friend")
    check(not table.concat(g.invites, " "):find("Mekka", 1, true))
    eq(cell(db, "invite-named", KEY_PRESS), "no effect")
    check(db.last["invite-named"].message:find("no longer online", 1, true), db.last["invite-named"].message)
    noErrors(c)
end)

test("handheld: the Invite button needs a second tap within five seconds", function()
    local c, P, db, g = newHandheld()
    local invite = function() return showTrial(c, P, "ctl.new").ppAnswer[2] end
    c:click(invite()); c:advance(1)
    eq(#g.invites, 0, "the first tap only asks")
    check(P.status:find("Invite Brann? Tap Invite again within 5 seconds", 1, true), P.status)
    c:click(invite()); c:advance(2)
    eq(#g.invites, 1, "the second tap sends it")
    eq(g.invites[1], "Brann")
    -- A second tap that comes too late asks again and sends nothing.
    c:click(invite()); c:advance(7)
    c:click(invite()); c:advance(1)
    eq(#g.invites, 1, "too late: nothing sent")
    check(P.status:find("Invite Brann?", 1, true), P.status)
    -- No second tap at all.
    c:advance(30)
    eq(#g.invites, 1)
    check(not table.concat(dump(db), " "):find("Brann", 1, true), "the name was saved")
    noErrors(c)
end)

test("handheld: the D-pad swap is put back the moment the fight that began during it ends; one refusal does not skip the other", function()
    local c, P, db = newHandheld()
    local bar = c.env.GamepadMainActionBarFrameFriendlyTargetingActionBar
    P.RunOne(P.trialById["tank-dpad-rewrite"])
    c:advance(1)
    c:enterCombat(); c:advance(2)
    eq(bar.dpadTopButton:GetAttribute("unit"), "party2", "still swapped in the fight")
    c:leaveCombat(); c:advance(0.5)
    eq(bar.dpadTopButton:GetAttribute("unit"), "party1", "put back at the end of the fight, long before 30 seconds")
    eq(bar.dpadRightButton:GetAttribute("unit"), "party2")
    c:advance(40)
    local m = db.last["tank-dpad-rewrite"].message
    check(m:find("put back at the end of the fight", 1, true), m)
    eq(cell(db, "tank-dpad-rewrite", KEY_PRESS), "allowed")
    -- One button refuses the put back: the other still goes back.
    local c2, P2 = newHandheld()
    local bar2 = c2.env.GamepadMainActionBarFrameFriendlyTargetingActionBar
    P2.RunOne(P2.trialById["tank-dpad-rewrite"])
    c2:advance(1)
    local real = bar2.dpadTopButton.SetAttribute
    bar2.dpadTopButton.SetAttribute = function() error("refused") end
    c2:advance(40)
    eq(bar2.dpadRightButton:GetAttribute("unit"), "party2", "the second button went back although the first refused")
    noErrors(c); noErrors(c2, "refusal")
end)

test("handheld: the New button stops with a plain line when a fight starts partway", function()
    local c, P, db = newHandheld()
    c:click(showTrial(c, P, "ctl.new").ppRun)
    c:advance(1.5)
    c:enterCombat()
    c:advance(60)
    check(P.status:find("New in 0.12.0 stopped: a fight started after", 1, true), P.status)
    check(not db.results["own-buff-read"], "it carried on into the fight")
    noErrors(c)
end)

test("handheld: the minimap zoom goes one step and back, at the top it goes down", function()
    local c, P, db, g = newHandheld()
    local steps = {}
    local set = c.env.Minimap.SetZoom
    rawset(c.env.Minimap, "SetZoom", function(m, z) steps[#steps + 1] = z; set(m, z) end)
    runHandheld(c, P, "minimap-zoom")
    eq(cell(db, "minimap-zoom", KEY_PRESS), "allowed")
    eq(steps[1], 3); eq(steps[2], 2); eq(g.zoom, 2, "put back")
    g.zoom = 4; steps = {}
    runHandheld(c, P, "minimap-zoom")
    eq(steps[1], 3); eq(steps[2], 4); eq(g.zoom, 4)
    noErrors(c)
end)

test("handheld: the coating and the own buff are read as classes and words", function()
    local c, P, db = newHandheld()
    runHandheld(c, P, "weapon-coating-read")
    eq(cell(db, "weapon-coating-read", KEY_PRESS), "allowed")
    check(db.last["weapon-coating-read"].message:find("coating readable, time left readable", 1, true), db.last["weapon-coating-read"].message)
    runHandheld(c, P, "own-buff-read")
    eq(cell(db, "own-buff-read", KEY_PRESS), "allowed")
    local m = db.last["own-buff-read"].message
    check(m:find("by spell number found", 1, true) and m:find("secret restrictions yes", 1, true) and m:find("auras secret no", 1, true), m)
    -- The older coating call is used when the new one is missing.
    local c2, P2, db2 = newHandheld()
    rawset(c2.env, "C_Item", nil)
    rawset(c2.env, "C_PaperDollInfo", { GetTemporaryEnchantmentInfo = function() return { hasEnchant = true, expiration = 5 } end })
    runHandheld(c2, P2, "weapon-coating-read")
    check(db2.last["weapon-coating-read"].message:find("GetTemporaryEnchantmentInfo", 1, true), db2.last["weapon-coating-read"].message)
    noErrors(c); noErrors(c2, "old")
end)

test("handheld: /probe new runs every one but the key and the invite, risky ones only with Risky on", function()
    local c, P, db = newHandheld({ saved = { options = { auto = false, risky = false } } })
    c.env.SlashCmdList["POCKETPROBE"]("new")
    c:advance(100)
    for _, id in ipairs(HANDHELD_IDS) do
        local ran = db.results[id] ~= nil
        local want = id ~= "invite-named" and id ~= "team-key-bind" and not HANDHELD_RISKY[id]
        eq(ran, want, id .. (want and " did not run" or " ran"))
    end
    c.env.SlashCmdList["POCKETPROBE"]("invite Brann")
    c:advance(5)
    eq(cell(db, "invite-named", KEY_PRESS), "allowed")
    noErrors(c)
end)

test("handheld: one row on the Graphics tab runs the set, and its two small buttons the key and the invite, without typing", function()
    local c, P, db, g = newHandheld({ saved = { options = { auto = false, risky = true } } })
    local row = showTrial(c, P, "ctl.new")
    check(row.ppEntry.control == "new", "the row is the New button")
    check(not row.ppRun.ppDisabled, "New is enabled out of a fight")
    c:click(row.ppRun)
    c:advance(100)
    for _, id in ipairs(HANDHELD_IDS) do
        local ran = db.results[id] ~= nil
        local want = id ~= "invite-named" and id ~= "team-key-bind"
        eq(ran, want, id .. (want and " did not run" or " ran"))
    end
    -- The key and the invite have their own rows, each one tap.
    c:click(showTrial(c, P, "ctl.new").ppAnswer[2])
    c:advance(1)
    eq(#g.invites, 0, "one tap only asks")
    c:click(showTrial(c, P, "ctl.new").ppAnswer[2])
    c:advance(3)
    eq(cell(db, "invite-named", KEY_PRESS), "allowed")
    eq(g.invites[1], "Brann", "the first friend is the default")
    c:click(showTrial(c, P, "ctl.new").ppAnswer[1])
    c:advance(40)
    eq(cell(db, "team-key-bind", KEY_PRESS), P.CANT_TELL)
    eq(c.env.GetBindingAction("PADRSTICK", true), "", "cleared again")
    eq(showTrial(c, P, "ctl.new").ppChipText:GetText(), "12 / 12 run")
    noErrors(c)
end)

test("handheld: the New button leaves the two risky ones out with Risky off, and /probe key sets the key", function()
    local c, P, db, g = newHandheld({ saved = { options = { auto = false, risky = false } } })
    c:click(showTrial(c, P, "ctl.new").ppRun)
    c:advance(100)
    check(not db.results["pad-labels-set"] and not db.results["tank-dpad-rewrite"], "a risky one ran with Risky off")
    check(db.results["minimap-zoom"], "a safe one did not run")
    c.env.SlashCmdList["POCKETPROBE"]("key padltrigger")
    eq(P.teamKey, "PADLTRIGGER")
    noErrors(c)
end)

---------------------------------------------------------------------------
-- Run
---------------------------------------------------------------------------

local failures = {}
for _, t in ipairs(tests) do
    local ok, err = xpcall(t.fn, debug.traceback)
    for i = #clients, 1, -1 do
        -- 0.11.1: in no test may a timer or an event ask for a reload.
        if ok and (clients[i].timerReloads or 0) > 0 then
            ok, err = false, "a reload was asked for from a timer or an event, not from a tap"
        end
        clients[i]:destroy()
        clients[i] = nil
    end
    if not ok then failures[#failures + 1] = t.name .. ": " .. tostring(err) end
end

if #failures > 0 then
    for _, f in ipairs(failures) do print("FAIL: " .. f) end
    os.exit(1)
end
print(string.format("Probe: %d tests", #tests))
