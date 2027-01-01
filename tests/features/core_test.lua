-- Rules for the core (Core.lua): saved settings, the feature registry, the
-- error log, the combat queue and /pe reset.
-- Sources: Core.lua's comments; docs/DECISIONS.md "General" ("Errors are logged
-- quietly ...", "/pe reset ..."); CLAUDE.md "Conventions" (features default off,
-- handlers go through PE:Safe or PE:Wrap); PRD.md goals 3 and 4.
-- The debug log: docs/superpowers/specs/2026-11-17-debug-log.md and Core.lua "Debug log".
-- Each test names its source in a comment. Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local FEATURES = { "questIcons", "questArrow", "bags", "bagWindow", "sellJunk", "repair", "chat", "menuBg", "sparkles" }

local function saved(enabled, options)
    return { version = 1, enabled = enabled or {}, options = options or {}, ui = { size = "medium", hubPos = "LEFT" }, errors = {} }
end

local function errorsOf(PE, key)
    local out = {}
    for _, e in ipairs(PE.errors) do
        if e.module == key then out[#out + 1] = e end
    end
    return out
end

-- How many chat lines the addon printed that contain `text`.
local function linesWith(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------

-- CLAUDE.md "Features default off until device-tested"; Core.lua Login: only `== true` enables.
-- Core.lua InitCharDB; the TOC's SavedVariablesPerCharacter line (0.11.2).
test("core: this character's saved table is the game's per-character one, or a new one", function()
    local mine = { ctrlLayoutPrev = { preset = 0 } }
    local c, PE = T.new({ savedChar = mine })
    check(PE.charDB == mine, "not the saved per-character table")
    check(rawget(c.env, "PocketEssentialsCharDB") == mine, "the global was replaced")
    local c2, PE2 = T.new({})
    eq(type(PE2.charDB), "table")
    check(rawget(c2.env, "PocketEssentialsCharDB") == PE2.charDB, "a new table the game would not save")
    c:assertClean()
    c2:assertClean()
end)

-- 0.26.0: the built-in row b23Options (GameOptions.lua) adds the addon's page to the game's
-- Options at every load. These eight calls, in this order, are the only game calls a first
-- install makes (the map hooks of the round button aside, T.gameCalls).
local OPTIONS_PAGE_CALLS = {
    "Settings.RegisterVerticalLayoutCategory", "Settings.RegisterAddOnCategory",
    "CreateSettingsListSectionHeaderInitializer", "Settings.RegisterInitializer",
    "CreateSettingsListSectionHeaderInitializer", "Settings.RegisterInitializer",
    "CreateSettingsButtonInitializer", "Settings.RegisterInitializer",
}

test("core: every feature is off on first install", function()
    -- (T.new marks Quest XP preview as already handled; the 0.29.0 tests below load without it.)
    local c, PE = T.new({})
    eq(PE.db.enabled, {})
    for _, key in ipairs(FEATURES) do
        check(PE:GetModule(key) ~= nil, "feature " .. key .. " did not register")
        check(not PE:IsModuleEnabled(key), key .. " is on at first install")
        check(not PE:IsModuleSavedOn(key), key .. " is saved on at first install")
    end
    local names = {}
    for _, call in ipairs(T.gameCalls(c)) do names[#names + 1] = call.name end
    eq(names, OPTIONS_PAGE_CALLS, "the addon called game functions other than the Options page's at first install")
    eq(c.gameOptions.pages[1] and c.gameOptions.pages[1].name, "Pocket Essentials")
end)

-- Core.lua Login line 714: `PE.db.enabled[mod.key] == true`.
test("core: only a saved true switches a feature on", function()
    local c, PE = T.new({ saved = saved({ sellJunk = true, repair = "true", chat = 1, bags = false, questArrow = {} }) })
    check(PE:IsModuleEnabled("sellJunk"), "sellJunk saved as true is not on")
    check(not PE:IsModuleEnabled("repair"), "repair saved as the text \"true\" is on")
    check(not PE:IsModuleEnabled("chat"), "chat saved as 1 is on")
    check(not PE:IsModuleEnabled("bags"), "bags saved as false is on")
    check(not PE:IsModuleEnabled("questArrow"), "questArrow saved as a table is on")
    c:assertClean("login")
end)

-- 0.3.0 removed the Layout helper; a 0.2.1 save that still has "layout" on must not break anything.
test("core: a saved Layout helper from 0.2.1 is ignored: no module, no row, no error", function()
    local c, PE = T.new({ saved = saved({ layout = true, sellJunk = true }) })
    eq(PE:GetModule("layout"), nil)
    check(PE:IsModuleEnabled("sellJunk"), "sell junk did not come back on")
    PE:OpenSettings()
    c:advance(0.2)
    c:assertClean("0.2.1 saved layout")
end)

-- Core.lua AttachOptions lines 314-328: a default is added only where the key is nil.
test("core: new default options are added to old saved options without overwriting chosen values", function()
    local old = saved({}, {
        questIcons = { show = "all", size = "large", map = false },           -- an older version: no spots, cluster, mini ...
        chat = { scale = 120 },
    })
    local c, PE = T.new({ saved = old })
    local opts = PE:GetModule("questIcons").opts
    check(opts == rawget(c.env, "PocketEssentialsDB").options.questIcons, "the saved table was not the one used")
    eq(opts.show, "all"); eq(opts.size, "large"); eq(opts.map, false)    -- chosen values kept (false is a choice too)
    eq(opts.spots, 5); eq(opts.cluster, 2); eq(opts.mini, true); eq(opts.hideHaze, true)  -- defaults added
    eq(PE:GetModule("chat").opts.scale, 120)
    eq(PE:GetModule("bagWindow").opts.size, "normal", "a feature with no saved options gets its defaults")
    eq(PE.db.ui, { size = "medium", hubPos = "LEFT", moved = {} })
end)

---------------------------------------------------------------------------
-- A feature that fails
---------------------------------------------------------------------------

-- Core.lua EnableModule lines 419-442: a failed OnEnable marks the feature failed, calls its
-- OnDisable, keeps the error; other features still enable (Login loop).
test("core: an error in one feature's OnEnable marks it failed, calls OnDisable, logs one error; others still enable", function()
    local disabled = 0
    local c, PE = T.new({ saved = saved({ probe = true, sellJunk = true, repair = true }) })
    check(not PE:GetModule("probe"), "probe should not exist yet")
    PE:RegisterModule({
        key = "probe", label = "Probe feature", order = 5,
        OnEnable = function(self)
            self:RegisterEvent("ZONE_CHANGED", function() end)
            error("probe broke", 0)
        end,
        OnDisable = function() disabled = disabled + 1 end,
    })
    eq(disabled, 1, "OnDisable calls")
    eq((PE:GetModuleState("probe")), "failed")
    check(not PE:IsModuleEnabled("probe"), "a failed feature reports itself as on")
    local errs = errorsOf(PE, "probe")
    eq(#errs, 1)
    eq(errs[1].msg, "probe broke")
    eq(errs[1].count, 1)
    eq(#PE.errors, 1, "no other error was recorded")
    eq(linesWith(c, "Probe feature hit a problem"), 1)
    -- its event registration was dropped, and the others work
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then check(not rec.events.ZONE_CHANGED, "ZONE_CHANGED is still registered after the failed enable") end
    end
    check(PE:IsModuleEnabled("sellJunk") and PE:IsModuleEnabled("repair"), "the other features did not enable")
end)

-- The same through a real feature at login: sell junk cannot enable without UseContainerItem
-- (Vendor.lua OnEnable raises); repair and chat saved on still come up.
test("core: at login a feature that cannot enable does not stop the features after it", function()
    local c, PE = T.new({
        saved = saved({ sellJunk = true, repair = true, chat = true }),
        setup = function(c)
            local orig, partial = c.env.C_Container, {}
            for _, k in ipairs({ "GetContainerNumSlots", "GetContainerItemInfo", "SortBags", "GetBackpackSellJunkDisabled", "GetBagSlotFlag" }) do
                partial[k] = orig[k]
            end
            rawset(c.env, "C_Container", partial)   -- no UseContainerItem
        end,
    })
    eq((PE:GetModuleState("sellJunk")), "failed")
    eq((PE:GetModuleState("repair")), "on")
    eq((PE:GetModuleState("chat")), "on")
    local errs = errorsOf(PE, "sellJunk")
    eq(#errs, 1)
    eq(errs[1].msg, "This game version does not have the functions needed to sell items.")
    eq(#PE.errors, 1)
end)

---------------------------------------------------------------------------
-- Errors inside handlers
---------------------------------------------------------------------------

-- A feature made in the test: ZONE_CHANGED handlers that raise `msg`, plus a second feature
-- that counts its calls (it must still run after the first one failed).
local function twoProbes(PE)
    local state = { msg = "boom", second = 0 }
    PE:RegisterModule({
        key = "probe", label = "Probe feature", order = 1,
        OnEnable = function(self)
            self:RegisterEvent("ZONE_CHANGED", function() error(state.msg, 0) end)
        end,
    })
    PE:RegisterModule({
        key = "probe2", label = "Probe two", order = 2,
        OnEnable = function(self)
            self:RegisterEvent("ZONE_CHANGED", function() state.second = state.second + 1 end)
        end,
    })
    PE:SetModuleEnabled("probe", true)
    PE:SetModuleEnabled("probe2", true)
    return state
end

-- Core.lua LogErrorBody lines 79-92: the same message from the same feature counts up.
-- DECISIONS "General": "Errors are logged quietly with one chat line per feature per session".
test("core: an error in an event handler is recorded once per message with a count, and does not propagate", function()
    local c, PE = T.new({})
    local state = twoProbes(PE)
    for _ = 1, 3 do c:fire("ZONE_CHANGED") end
    eq(c.errors, {}, "the error reached the game's error list")
    local errs = errorsOf(PE, "probe")
    eq(#errs, 1)
    eq(errs[1].msg, "boom")
    eq(errs[1].count, 3)
    eq(state.second, 3, "the next feature's handler did not run after the first failed")
    state.msg = "a different message"
    c:fire("ZONE_CHANGED")
    eq(#errorsOf(PE, "probe"), 2)
    eq(PE.errors[1].msg, "a different message", "newest first")
    eq(PE.errors[2].count, 3)
    eq(linesWith(c, "Probe feature hit a problem"), 1, "one chat line per feature per session")
end)

-- Core.lua ERROR_CAP = 30 (line 21), LogErrorBody line 95.
test("core: at most 30 errors are kept, the newest", function()
    local c, PE = T.new({})
    local state = twoProbes(PE)
    for i = 1, 35 do
        state.msg = "problem " .. i
        c:fire("ZONE_CHANGED")
    end
    eq(#PE.errors, 30)
    eq(PE.errors[1].msg, "problem 35")
    eq(PE.errors[30].msg, "problem 6")
    eq(rawget(c.env, "PocketEssentialsDB").errors, PE.errors, "the kept list is the saved one")
end)

---------------------------------------------------------------------------
-- /pe reset
---------------------------------------------------------------------------

-- DECISIONS "General": "/pe reset puts the round button and button size back to default."
-- Spec 2026-11-20-0.9.0-ui-redesign removes the folded sections: a fresh save has no
-- ui.folded, and one left in an older save loads without trouble.
test("core: no ui.folded in a fresh save; an old one is left alone and harmless", function()
    local c, PE = T.new({})
    eq(PE.db.ui.folded, nil, "a fresh save got ui.folded")
    local c2, PE2 = T.new({ saved = { version = 1, enabled = {}, options = {},
        ui = { size = "large", hubPos = "LEFT", folded = { bags = true } }, errors = {} } })
    eq(PE2.db.ui.size, "large")
    PE2:OpenSettings()
    c2:advance(0.2)
    c:assertClean("fresh save")
    c2:assertClean("old folded")
end)

-- Core.lua SlashCommand lines 816-819.
test("core: /pe reset restores the round button position and the button size", function()
    local c, PE = T.new({})
    local hub = PE.Hub.button
    local widthMedium = hub:GetWidth()
    local pointMedium = hub:GetPoint(1)
    PE:SetUISetting("size", "large")
    PE:SetUISetting("hubPos", "RIGHT")
    check(hub:GetWidth() ~= widthMedium, "the large size did not change the round button")
    check(hub:GetPoint(1) ~= pointMedium, "the round button did not move")
    eq(PE.db.ui, { size = "large", hubPos = "RIGHT", moved = {} })
    c.env.SlashCmdList.POCKETESSENTIALS("reset")
    eq(PE.db.ui, { size = "medium", hubPos = "LEFT", moved = {} })
    eq(hub:GetWidth(), widthMedium)
    eq(hub:GetPoint(1), pointMedium)
    eq(T.chatLines(c), { "Button size and PE button position were reset." })
    c:assertClean("/pe reset")
end)

---------------------------------------------------------------------------
-- The combat queue
---------------------------------------------------------------------------

-- Core.lua RunOutOfCombat lines 200-211 and FlushCombatQueue lines 213-227.
test("core: PE:RunOutOfCombat runs at once out of combat", function()
    local c, PE = T.new({})
    local ran = 0
    PE:RunOutOfCombat("probe:once", function() ran = ran + 1 end)
    eq(ran, 1)
end)

test("core: PE:RunOutOfCombat defers while in combat and runs once after PLAYER_REGEN_ENABLED", function()
    local c, PE = T.new({})
    local ran = {}
    c:enterCombat()
    PE:RunOutOfCombat("probe:job", function() ran[#ran + 1] = "first" end)
    PE:RunOutOfCombat("probe:job", function() ran[#ran + 1] = "second" end)  -- same key: the latest one is kept
    c:advance(5)
    eq(ran, {}, "ran during combat")
    c:leaveCombat()
    eq(ran, { "second" })
    c:fire("PLAYER_REGEN_ENABLED")
    c:advance(2)
    eq(ran, { "second" }, "ran a second time")
    c:assertClean("combat queue")
end)

-- Spec 0.15.0 A2: a job queued twice under one key runs once. The lockdown can end
-- before PLAYER_REGEN_ENABLED, so a call in between runs at once while its key is
-- still in the queue's order; a second fight then lists that key again.
test("core: PE:RunOutOfCombat runs a key once even when it was listed twice", function()
    local c, PE = T.new({})
    local ran = {}
    c:enterCombat()
    PE:RunOutOfCombat("probe:job", function() ran[#ran + 1] = "first" end)
    c.world.inCombat = false                  -- the lockdown is over, the event has not come yet
    PE:RunOutOfCombat("probe:job", function() ran[#ran + 1] = "now" end)
    eq(ran, { "now" })
    c.world.inCombat = true                   -- a new fight before the event
    PE:RunOutOfCombat("probe:job", function() ran[#ran + 1] = "after" end)
    c:leaveCombat()
    c:advance(2)
    eq(ran, { "now", "after" }, "the job ran a second time")
    c:assertClean("combat queue")
end)


---------------------------------------------------------------------------
-- /pe, saved errors, one line per feature
---------------------------------------------------------------------------

local function settingsShown(c)
    local p = rawget(c.env, "PocketEssentialsSettingsPanel")
    return p ~= nil and p:IsShown()
end

-- Core.lua SlashCommand lines 812-823.
test("core: /pe errors opens the settings on the Help page", function()
    local c, PE = T.new({})
    local asked = {}
    local open = PE.OpenSettings
    PE.OpenSettings = function(self, which) asked[#asked + 1] = which or "main" return open(self, which) end
    c.env.SlashCmdList.POCKETESSENTIALS("errors")
    eq(asked, { "help" })
    check(settingsShown(c), "the settings window did not open")
    c.env.SlashCmdList.POCKETESSENTIALS("  ERRORS ")   -- spaces and capitals are ignored
    eq(asked, { "help", "help" })
end)

test("core: bare /pe, and /pe with an unknown word, toggle the settings window", function()
    local c, PE = T.new({})
    local slash = c.env.SlashCmdList.POCKETESSENTIALS
    slash("")
    check(settingsShown(c), "/pe did not open the settings")
    slash("")
    check(not settingsShown(c), "a second /pe did not close the settings")
    slash("bogus")
    check(settingsShown(c), "/pe bogus did not open the settings")
    c:assertClean("/pe")
end)

-- Core.lua MergeErrors lines 330-357 and ERROR_CAP.
test("core: saved errors are merged at load: same message counts add up, damaged ones drop, 30 kept", function()
    local list = {
        { module = "chat", msg = "old trouble", count = 2, last = 5, stack = "" },
        { module = "chat", msg = "old trouble", count = 3, last = 6, stack = "" },
        { module = "bags", msg = "other", count = 1, last = 7, stack = "" },
        { module = "bags", count = 9 },       -- no message: dropped
        "junk",
    }
    for i = 1, 40 do list[#list + 1] = { module = "core", msg = "saved " .. i, count = 1, last = i, stack = "" } end
    local c, PE = T.new({ saved = { version = 1, enabled = {}, options = {}, ui = {}, errors = list } })
    eq(#PE.errors, 30)
    eq(PE.errors[1].msg, "old trouble"); eq(PE.errors[1].count, 5)
    eq(PE.errors[2].msg, "other")
    eq(PE.errors[30].msg, "saved 28")
    -- new errors go on top and the cap still holds across the reload
    for i = 1, 4 do PE:LogError("core", "new " .. i) end
    eq(#PE.errors, 30)
    eq(PE.errors[1].msg, "new 4")
    eq(PE.errors[30].msg, "saved 24")
    eq(rawget(c.env, "PocketEssentialsDB").errors, PE.errors)
end)

-- Core.lua LogErrorBody lines 98-101: announced per module key.
test("core: each failing feature gets its own chat line, once", function()
    local c, PE = T.new({})
    local state = { a = "first", b = "second" }
    PE:RegisterModule({ key = "pa", label = "Probe A", order = 1, OnEnable = function(self)
        self:RegisterEvent("ZONE_CHANGED", function() error(state.a, 0) end) end })
    PE:RegisterModule({ key = "pb", label = "Probe B", order = 2, OnEnable = function(self)
        self:RegisterEvent("ZONE_CHANGED", function() error(state.b, 0) end) end })
    PE:SetModuleEnabled("pa", true)
    PE:SetModuleEnabled("pb", true)
    c:fire("ZONE_CHANGED")
    state.a, state.b = "third", "fourth"
    c:fire("ZONE_CHANGED")
    eq(linesWith(c, "Probe A hit a problem"), 1)
    eq(linesWith(c, "Probe B hit a problem"), 1)
    eq(#PE.errors, 4)
end)

---------------------------------------------------------------------------
-- The on/off switch is saved; a switched-off feature's timers
---------------------------------------------------------------------------

-- Core.lua SetModuleEnabled (line 640: db.enabled[key] = on); Settings.lua calls it from the switch;
-- Login enables on a saved true. A copy of the saved table is loaded into a fresh client.
test("core: switching a feature on is saved, and a fresh client with that saved table has it on; off is saved too", function()
    local c, PE = T.new({})
    PE:SetModuleEnabled("sellJunk", true)
    local db = rawget(c.env, "PocketEssentialsDB")
    eq(db.enabled.sellJunk, true)
    local c2, PE2 = T.new({ saved = { version = 1, enabled = { sellJunk = db.enabled.sellJunk }, options = {}, ui = db.ui, errors = {} } })
    check(PE2:IsModuleEnabled("sellJunk"), "the feature is off after a restart")
    PE2:SetModuleEnabled("sellJunk", false)
    local db2 = rawget(c2.env, "PocketEssentialsDB")
    eq(db2.enabled.sellJunk, false)
    local _, PE3 = T.new({ saved = { version = 1, enabled = { sellJunk = db2.enabled.sellJunk }, options = {}, ui = db2.ui, errors = {} } })
    check(not PE3:IsModuleEnabled("sellJunk"), "the feature came back on after being switched off")
end)

-- Core.lua Methods:After (line 506): "Skipped if the module was switched off ... meanwhile."
test("core: a feature's pending timer does not fire after the feature is switched off", function()
    local c, PE = T.new({})
    local fired = {}
    local mod = PE:RegisterModule({ key = "probe", label = "Probe", order = 99 })
    PE:SetModuleEnabled("probe", true)
    mod:After(5, function() fired[#fired + 1] = "before" end)
    PE:SetModuleEnabled("probe", false)
    c:advance(6)
    eq(fired, {}, "a timer fired after its feature was switched off")
    PE:SetModuleEnabled("probe", true)
    mod:After(1, function() fired[#fired + 1] = "after" end)
    c:advance(2)
    eq(fired, { "after" }, "a timer set after switching on did not fire")
    c:assertClean("timer")
end)

-- Spec 2026-11-16-blocked-action-report: a block of ours goes on the Errors page with the function's
-- name and the features that were on. 0.26.0 (H7): the chat line names no function, so it is
-- said once a session; every block is still saved.
test("core: a block of ours is logged with its function, and announced once a session", function()
    local c, PE = T.new({ on = { "chat" } })
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "UseContainerItem")
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "UseContainerItem")
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    local errs = errorsOf(PE, "blocked")
    eq(#errs, 2, "one entry per function")
    local forbade
    for _, e in ipairs(errs) do if e.msg:find("UseContainerItem", 1, true) then forbade = e end end
    check(forbade, "no entry names UseContainerItem")
    eq(forbade.count, 2, "the repeat was counted")
    check(forbade.msg:find("forbade", 1, true), "entry does not say forbade: " .. forbade.msg)
    check(forbade.msg:find("Quick Menu", 1, true), "entry does not list the features on: " .. forbade.msg)
    -- 0.26.0 (H6): the chat line names no function; the saved entry above keeps it.
    eq(linesWith(c, "The game blocked an action of Pocket Essentials. Details in Settings, Help tab."), 1,
        "the chat line once a session, though two functions were blocked")
    eq(linesWith(c, "UseContainerItem"), 0, "a function's name in chat")
    eq(linesWith(c, "hit a problem"), 0, "the generic problem line is not added for blocks")
    eq(PE.blockedSerial, 3)
end)

-- Spec 2026-11-16-blocked-action-report: another addon's block is none of ours.
test("core: another addon's block is ignored", function()
    local c, PE = T.new({ on = { "chat" } })
    c:fire("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "CastSpellByName")
    c:fire("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "CastSpellByName")
    eq(#errorsOf(PE, "blocked"), 0)
    eq(PE.blockedSerial, 0)
    c:assertClean("other addon")
end)

-- Spec 2026-11-16-blocked-action-report: Blizzard's own "Interface action failed" message is
-- recorded only when our code is on the stack.
test("core: Blizzard's blocked message with none of our code on the stack is not ours", function()
    local c, PE = T.new({ on = { "chat" } })
    c.env.DisplayInterfaceActionBlockedMessage()
    eq(#errorsOf(PE, "blocked"), 0)
    c:assertClean("blizzard message")
end)

-- 0.16.1 (plan 2026-11-24-blocked-action-0.16.1, Task 0). The stack the device gave on
-- 2026-11-24 for a refused SetPreferredGamepadInteractTarget, with six caller lines added.
local DEVICE_STACK = table.concat({
    "[PocketEssentials/Core.lua]:1242: in function <PocketEssentials/Core.lua:1240>",
    "[PocketEssentials/Core.lua]:1262: in function <PocketEssentials/Core.lua:1259>",
    "[C]: ?",
    "[PocketEssentials/Core.lua]:1353: in function <PocketEssentials/Core.lua:1310>",
    "[C]: in function 'SetPreferredGamepadInteractTarget'",
    "[Blizzard_GamepadActionBars/MainActionBarFrame.lua]:373: in function 'UpdateInteractIcons'",
    "[Blizzard_Gamepad/X.lua]:1: in function 'A'",
    "[Blizzard_Gamepad/X.lua]:2: in function 'B'",
    "[Blizzard_Gamepad/X.lua]:3: in function 'C'",
    "[Blizzard_Gamepad/X.lua]:4: in function 'D'",
    "[Blizzard_Gamepad/X.lua]:5: in function 'E'",
    "[Blizzard_Gamepad/X.lua]:6: in function 'F'",
}, "\n")

test("core 0.16.1: a blocked stack leaves out the recorder's own lines and keeps the game's callers", function()
    local c, PE = T.new({ on = { "chat" } })
    rawset(c.env, "debugstack", function() return DEVICE_STACK end)
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "SetPreferredGamepadInteractTarget()")
    local entry = errorsOf(PE, "blocked")[1]
    check(entry, "the block was not recorded")
    eq(entry.stack:find("PocketEssentials/Core.lua", 1, true), nil, "the recorder's own lines are kept")
    eq(entry.stack:find("[C]: ?", 1, true), nil, "the bare C line is kept")
    check(entry.stack:find("'UpdateInteractIcons'", 1, true), "the game's first line is missing")
    check(entry.stack:find("in function 'F'", 1, true), "the game's callers are cut off: " .. entry.stack)
    check(not entry.msg:find("(from", 1, true), "the recorder named itself as the source: " .. entry.msg)
    -- An entry saved by 0.16.0 holds the recorder's lines: the next refusal replaces them.
    entry.stack = "[PocketEssentials/Core.lua]:1242: in function <PocketEssentials/Core.lua:1240>"
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "SetPreferredGamepadInteractTarget()")
    eq(entry.count, 2)
    check(entry.stack:find("in function 'F'", 1, true), "a repeat kept the old stack: " .. entry.stack)
end)

---------------------------------------------------------------------------
-- The debug log
---------------------------------------------------------------------------

local LINE = "^%d%d:%d%d:%d%d%.%d%d%d "   -- HH:MM:SS.mmm and a space

local function debugOf(c) return rawget(c.env, "PocketEssentialsDB").debug end

-- The stored lines containing `text` (plain match), in slot order.
local function debugLines(c, text)
    local out = {}
    for _, line in ipairs(debugOf(c).lines) do
        if line:find(text, 1, true) then out[#out + 1] = line end
    end
    return out
end

-- Addon frames that listen for `event`.
local function listeners(c, event)
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile and rec.events[event] then n = n + 1 end
    end
    return n
end

-- Spec "Cost while off": "No text is built, nothing is stored"; "off by default".
test("debug: off on first install, and nothing is stored while off", function()
    local c, PE = T.new({})
    eq(PE.debugOn, false)
    eq(debugOf(c), { on = false, lines = {}, next = 1, told = 0 })
    PE:Debug("probe", "a line while off")
    PE:SetModuleEnabled("sellJunk", true)
    PE:SetModuleEnabled("sellJunk", false)
    PE:LogError("core", "an error while off")
    c:enterCombat()
    c:leaveCombat()
    eq(debugOf(c), { on = false, lines = {}, next = 1, told = 0 })
    eq(PE:DebugCount(), 0)
end)

-- Spec "What it does": "a timestamped line for each thing"; Core.lua PE:Debug builds
-- "HH:MM:SS.mmm key: text"; SetDebug writes the "switched on" header first, then (0.26.0) the
-- one "layout settings:" line, as at login.
test("debug: while on, lines are stored in order as HH:MM:SS.mmm key: text", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    eq(PE.debugOn, true)
    eq(debugOf(c).on, true)
    PE:Debug("probe", "first")
    PE:Debug("probe", "second")
    local lines = debugOf(c).lines
    eq(#lines, 4)
    eq(PE:DebugCount(), 4)
    eq(debugOf(c).next, 5)
    check(lines[1]:find(LINE .. "core: %-%-%-%- debug log switched on %-%-%-%- "), "no header line: " .. lines[1])
    check(lines[1]:find("addon=0.0.0-test", 1, true), "the header does not give the addon version: " .. lines[1])
    check(lines[1]:find("features=none", 1, true), "the header does not list the features on: " .. lines[1])
    check(lines[2]:find(LINE .. "core: layout settings: slim=%d map=%a+ size=%d+ panels=%d+ team=%a+ quests=%a+ debuffs=%a+ timers=%a+ aside=%a+$"),
        "no layout settings line: " .. lines[2])
    check(lines[3]:find(LINE .. "probe: first$"), "unexpected line: " .. lines[3])
    check(lines[4]:find(LINE .. "probe: second$"), "unexpected line: " .. lines[4])
end)

-- Spec "Size": "each cut at 200 characters" (Core.lua DEBUG_LINE_MAX).
test("debug: a line is cut at 200 characters", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    PE:Debug("probe", string.rep("x", 500))
    PE:Debug("probe", "short")
    local lines = debugOf(c).lines -- the header and the layout settings line first
    eq(#lines[3], 200)
    check(lines[3]:find(LINE .. "probe: x+$"), "the cut line lost its start: " .. lines[3]:sub(1, 40))
    check(#lines[4] < 200, "a short line was padded")
end)

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, 4): 120,000 lines in a plain ring. Each
-- line goes in slot `next`; past the cap `next` goes back to 1, so the newest line takes the
-- place of the oldest. The device does no tidying (no dropped-lines notes); the reader folds
-- repeats (scripts/read-log.lua). Chat lines at 50%, 75%, 90% full and full, once each.
local CAP = 120000
local FULL_TEXT = "The debug log is full: the oldest lines are now being replaced. Save a copy of it, then clear it on the Help tab."
local function stepText(pct) return "The debug log is " .. pct .. "% full. Save a copy of it, then clear it on the Help tab." end

-- The addon's chat lines about how full the log is, in order.
local function fullLines(c)
    local out = {}
    for _, line in ipairs(T.chatLines(c)) do
        if line:find("^The debug log is ") then out[#out + 1] = line end
    end
    return out
end

-- Plain lines put straight into the store until it holds `upTo` (below the cap), as that many
-- writes would leave it: one PE:Debug call per line would take far longer.
local function fillTo(c, upTo)
    local store = debugOf(c)
    local lines = store.lines
    for i = #lines + 1, upTo do lines[i] = "10:00:00.000 probe: f" end
    store.next = upTo + 1
end

-- `n` plain saved lines, oldest first.
local function savedLines(n)
    local lines = {}
    for i = 1, n do lines[i] = "10:00:00.000 probe: s" end
    return lines
end

test("debug 0.30.8: the cap is 120,000, the 120,001st line takes the oldest one's place, and 130,000 writes are quick", function()
    local c, PE = T.new({})
    eq(PE.DEBUG_CAP, CAP)
    PE:SetDebug(true) -- the header and the layout settings line
    local store = debugOf(c)
    eq(#store.lines, 2)
    eq(store.next, 3)
    local started = os.clock()
    for i = 3, CAP do PE:Debug("probe", "n") end
    eq(#store.lines, CAP)
    eq(store.next, 1, "full: the next line goes in slot 1")
    PE:Debug("probe", "the newest")
    eq(#store.lines, CAP)
    eq(store.next, 2)
    check(store.lines[1]:find(LINE .. "probe: the newest$"), "slot 1 is not the newest line: " .. store.lines[1])
    check(store.lines[2]:find("core: layout settings: ", 1, true), "slot 2 is not the oldest line kept: " .. store.lines[2])
    for i = CAP + 2, 130000 do PE:Debug("probe", "n") end
    local took = os.clock() - started
    check(took < 1, string.format("130,000 writes took %.2f s", took))
    eq(#store.lines, CAP)
    eq(store.next, 130000 - CAP + 1)
    for i = 1, CAP do
        if store.lines[i]:find("lines dropped", 1, true) then error("a dropped-lines note at slot " .. i) end
    end
end)

test("debug 0.30.8: a 6,000 line log saved by 0.30.7 keeps every line, its old notes too, and goes on at 6,001", function()
    local NOTE = "10:00:00.000 core: ---- 1299 lines dropped here: the log was full ----"
    local lines = savedLines(6000)
    lines[100] = NOTE
    lines[6000] = "10:00:00.000 probe: the newest saved"
    local db = saved()
    db.debug = { on = false, lines = lines, next = 6001 }
    local c, PE = T.new({ saved = db })
    local store = debugOf(c)
    eq(#store.lines, 6000)
    eq(store.next, 6001)
    eq(store.lines[100], NOTE)
    eq(store.lines[6000], "10:00:00.000 probe: the newest saved")
    PE:SetDebug(true)
    check(store.lines[6001]:find("---- debug log switched on ----", 1, true), "the next write did not land at 6,001")
    eq(store.next, 6003)
    eq(fullLines(c), {}, "a chat line below 50%")
end)

test("debug 0.30.8: a saved next that is not a slot is put right", function()
    for _, bad in ipairs({ "x", 0, 999999, 1.5, -3, 9 }) do
        local db = saved()
        db.debug = { on = false, lines = { "a", "b", "c" }, next = bad }
        local c = T.new({ saved = db })
        eq(debugOf(c).next, 4, "next " .. tostring(bad))
        eq(debugOf(c).lines, { "a", "b", "c" }, "next " .. tostring(bad) .. ": the lines")
    end
    -- Full with a bad next: 1, past the cap.
    local db = saved()
    db.debug = { on = false, lines = savedLines(CAP), next = "x" }
    local c = T.new({ saved = db })
    eq(#debugOf(c).lines, CAP)
    eq(debugOf(c).next, 1)
end)

test("debug 0.30.8: a full log that wrapped loads as it is, the oldest line at next", function()
    local lines = savedLines(CAP)
    lines[4999] = "10:00:00.000 probe: the newest"
    lines[5000] = "10:00:00.000 probe: the oldest"
    local db = saved()
    db.debug = { on = false, lines = lines, next = 5000 }
    local c, PE = T.new({ saved = db })
    local store = debugOf(c)
    eq(store.next, 5000)
    eq(store.lines[4999], "10:00:00.000 probe: the newest")
    eq(store.lines[5000], "10:00:00.000 probe: the oldest")
    eq(store.told, 4)
    PE:SetDebug(true)
    check(store.lines[5000]:find("debug log switched on", 1, true), "the oldest line was not the one replaced")
    eq(fullLines(c), {}, "the full line again after a reload")
end)

test("debug 0.16.4: a ring saved by an older version is put in order at login", function()
    -- 3,000 lines in a ring that wrapped: the oldest is at next (slot 1201).
    local n, nextSlot = 3000, 1201
    local lines = {}
    for i = 1, n do lines[i] = "line " .. ((i - nextSlot) % n + 1) end   -- "line 1" is the oldest
    local db = saved()
    db.debug = { on = false, lines = lines, next = nextSlot }
    local c, PE = T.new({ saved = db })
    local store = debugOf(c)
    eq(#store.lines, n)
    eq(store.next, n + 1)
    for i = 1, n do
        if store.lines[i] ~= "line " .. i then error("out of order at " .. i .. ": " .. tostring(store.lines[i])) end
    end
end)

-- Never longer than the cap: a saved list that is (by a mistake) keeps its newest lines.
test("debug 0.30.8: a saved log longer than the cap keeps its newest 120,000 lines in order", function()
    local lines = savedLines(CAP + 5)
    for i = 1, 6 do lines[i] = "10:00:00.000 probe: line " .. i end
    lines[CAP + 5] = "10:00:00.000 probe: the newest"
    local db = saved()
    db.debug = { on = false, lines = lines, next = CAP + 6 }
    local c = T.new({ saved = db })
    local store = debugOf(c)
    eq(#store.lines, CAP)
    eq(store.lines[1], "10:00:00.000 probe: line 6")
    eq(store.lines[CAP], "10:00:00.000 probe: the newest")
    eq(store.next, 1)
end)

-- Spec 4, "A chat line when the log fills up".
test("debug 0.30.8: a chat line at 50%, 75% and 90% full and when full, once each, none below 50%", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    local store = debugOf(c)
    eq(store.told, 0)
    fillTo(c, 59990)
    for i = 59991, 59999 do PE:Debug("probe", "x") end
    eq(#store.lines, 59999)
    eq(fullLines(c), {}, "a chat line below 50%")
    PE:Debug("probe", "the 60,000th")
    eq(fullLines(c), { stepText(50) })
    eq(store.told, 1)
    PE:Debug("probe", "x")
    eq(#fullLines(c), 1, "the 50% line twice")
    fillTo(c, 89999)
    PE:Debug("probe", "the 90,000th")
    PE:Debug("probe", "x")
    eq(fullLines(c), { stepText(50), stepText(75) })
    fillTo(c, 107999)
    PE:Debug("probe", "the 108,000th")
    PE:Debug("probe", "x")
    eq(fullLines(c), { stepText(50), stepText(75), stepText(90) })
    eq(store.told, 3)
    fillTo(c, CAP - 1)
    PE:Debug("probe", "the 120,000th")
    eq(store.next, 1)
    eq(fullLines(c), { stepText(50), stepText(75), stepText(90), FULL_TEXT })
    eq(store.told, 4)
    PE:Debug("probe", "replaces the oldest")
    eq(store.next, 2)
    -- A second wrap says nothing.
    store.next = CAP
    PE:Debug("probe", "wraps again")
    eq(store.next, 1)
    eq(#fullLines(c), 4, "a chat line on the second wrap")
    c:assertClean("log full lines")
end)

test("debug 0.30.8: after the log is emptied the steps start again", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    fillTo(c, 59999)
    PE:Debug("probe", "x")
    eq(fullLines(c), { stepText(50) })
    PE:ClearDebug()
    eq(debugOf(c).told, 0)
    fillTo(c, 59999)
    eq(#fullLines(c), 1)
    PE:Debug("probe", "the 60,000th again")
    eq(fullLines(c), { stepText(50), stepText(50) })
end)

test("debug 0.30.8: with the debug log Off no chat line at any count, at login or after", function()
    local db = saved()
    db.debug = { on = false, lines = savedLines(CAP - 1), next = CAP }
    local c, PE = T.new({ saved = db })
    eq(fullLines(c), {}, "a reminder at login with the log off")
    for i = 1, 5 do PE:Debug("probe", "while off") end
    eq(#debugOf(c).lines, CAP - 1)
    eq(fullLines(c), {})
end)

test("debug 0.30.8: a step reached in a fight is said when the fight ends, once, the newest only", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    c:enterCombat() -- its own lines first ("fight started"), so the step is reached in the fight
    fillTo(c, 59999)
    PE:Debug("probe", "the 60,000th, in a fight")
    eq(fullLines(c), {}, "said in the fight")
    c:leaveCombat()
    eq(fullLines(c), { stepText(50) })
    c:fire("PLAYER_REGEN_ENABLED")
    c:advance(2)
    eq(fullLines(c), { stepText(50) }, "said twice")
    -- Two steps in one fight: the newest is said.
    c:enterCombat()
    fillTo(c, 89999)
    PE:Debug("probe", "the 90,000th, in a fight")
    fillTo(c, 107999)
    PE:Debug("probe", "the 108,000th, in a fight")
    c:leaveCombat()
    eq(fullLines(c), { stepText(50), stepText(90) })
    c:assertClean("log full lines in a fight")
end)

test("debug 0.30.8: at login a log 75% full or more says so once; less says nothing", function()
    local db = saved()
    db.debug = { on = true, lines = savedLines(95000), next = 95001 }
    local c, PE = T.new({ saved = db })
    eq(fullLines(c), { stepText(79) })
    eq(debugOf(c).told, 2, "the saved told was not put right from the lines held")
    for i = 1, 10 do PE:Debug("probe", "x") end
    c:advance(1)
    eq(#fullLines(c), 1, "the reminder twice")
    -- 10,000 lines: nothing.
    local db2 = saved()
    db2.debug = { on = true, lines = savedLines(10000), next = 10001 }
    local c2 = T.new({ saved = db2 })
    eq(fullLines(c2), {})
    -- Full: the full text.
    local db3 = saved()
    db3.debug = { on = true, lines = savedLines(CAP), next = 700, told = 4 }
    local c3 = T.new({ saved = db3 })
    eq(fullLines(c3), { FULL_TEXT })
    eq(debugOf(c3).told, 4)
end)

test("debug 0.30.8: a damaged saved told is put right from the lines held", function()
    for _, bad in ipairs({ "x", 7, -1, 2.5 }) do
        local db = saved()
        db.debug = { on = false, lines = savedLines(100000), next = 100001, told = bad }
        local c = T.new({ saved = db })
        eq(debugOf(c).told, 2, "told " .. tostring(bad))
    end
    local db = saved()
    db.debug = { on = false, lines = savedLines(100000), next = 100001, told = "x" }
    local c, PE = T.new({ saved = db })
    PE:SetDebug(true)
    fillTo(c, 107999)
    eq(fullLines(c), {})
    PE:Debug("probe", "the 108,000th")
    eq(fullLines(c), { stepText(90) })
    -- A log from 0.30.7 has no told: 0 for a few lines.
    local db2 = saved()
    db2.debug = { on = false, lines = savedLines(10), next = 11 }
    eq(debugOf(T.new({ saved = db2 })).told, 0)
end)

-- Core.lua InitDB: a damaged saved log is put right instead of being trusted.
test("debug: a damaged saved log is repaired at load", function()
    local db = saved()
    db.debug = { on = "yes", lines = { "a", "b", "c" }, next = 9 }   -- next points past the lines; on is not true
    local c, PE = T.new({ saved = db })
    eq(PE.debugOn, false)
    eq(debugOf(c), { on = false, lines = { "a", "b", "c" }, next = 4, told = 0 })
    local db2 = saved()
    db2.debug = "junk"
    local c2 = T.new({ saved = db2 })
    eq(debugOf(c2), { on = false, lines = {}, next = 1, told = 0 })
end)

-- Spec "Size": "Switching the log off keeps the lines; only Clear log removes them."
test("debug: switching off keeps the lines, ClearDebug empties the log", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    PE:Debug("probe", "kept")
    PE:SetDebug(false)
    eq(PE.debugOn, false)
    eq(#debugLines(c, "probe: kept"), 1)
    eq(#debugLines(c, "core: debug log switched off"), 1)
    local held = PE:DebugCount()
    PE:Debug("probe", "not stored")
    eq(PE:DebugCount(), held)
    PE:ClearDebug()
    eq(PE:DebugCount(), 0)
    eq(debugOf(c), { on = false, lines = {}, next = 1, told = 0 })
    -- clearing while on keeps the switch on and starts again at slot 1
    PE:SetDebug(true)
    PE:ClearDebug()
    eq(debugOf(c), { on = true, lines = {}, next = 1, told = 0 })
    PE:Debug("probe", "after the clear")
    eq(#debugOf(c).lines, 1)
end)

-- Spec "What it does": "/pe debug on and /pe debug off do the same from chat".
test("debug: /pe debug on and /pe debug off switch the log and say so", function()
    local c, PE = T.new({})
    local slash = c.env.SlashCmdList.POCKETESSENTIALS
    slash("debug on")
    eq(PE.debugOn, true)
    eq(debugOf(c).on, true)
    eq(#debugLines(c, "---- debug log switched on ----"), 1)
    eq(linesWith(c, "Debug log on."), 1)
    slash("  DEBUG ON ")                                  -- already on: no second header
    eq(#debugLines(c, "---- debug log switched on ----"), 1)
    slash("debug off")
    eq(PE.debugOn, false)
    eq(debugOf(c).on, false)
    eq(linesWith(c, "Debug log off."), 1)
    check(not settingsShown(c), "/pe debug opened the settings window")
    c:assertClean("/pe debug")
end)

-- Spec "What it does": "It stays as it was left across logins"; "Each session starts with a
-- header: addon version, game build, which features are on, Gamepad UI on or off, screen size".
test("debug: a saved on survives a reload, and the new session starts with a header line", function()
    local db = saved({ sellJunk = true })
    db.debug = { on = true, lines = { "12:00:00.000 probe: from the last session" }, next = 2 }
    local c, PE = T.new({ saved = db })
    eq(PE.debugOn, true)
    local store = debugOf(c)
    eq(store.lines[1], "12:00:00.000 probe: from the last session", "the earlier line was lost")
    local headers = debugLines(c, "---- session ----")
    eq(#headers, 1)
    local header = headers[1]
    check(header:find(LINE .. "core: "), "the header has no time and key: " .. header)
    for _, part in ipairs({ "addon=0.0.0-test", "game=1.16.0 (60000)", "gamepadUI=", "screen=", "features=sellJunk" }) do
        check(header:find(part, 1, true), "the header has no " .. part .. ": " .. header)
    end
    eq(#debugLines(c, "sellJunk: feature on"), 1)
    eq(listeners(c, "PLAYER_REGEN_DISABLED"), 1, "the start of a fight is not listened for")
    -- and a saved off stays off
    local db2 = saved()
    db2.debug = { on = false, lines = { "12:00:00.000 probe: old" }, next = 2 }
    local c2, PE2 = T.new({ saved = db2 })
    eq(PE2.debugOn, false)
    eq(debugOf(c2).lines, { "12:00:00.000 probe: old" })
end)

-- Spec 0.15.0 A10: the header lists the features that are running, not the ones saved on.
-- Catch all errors saved on beside BugSack stands aside, so it is not running. The
-- session header stays the first line of its session.
test("debug: the header lists the running features, not the ones saved on", function()
    local db = saved({ sellJunk = true, errors = true })
    db.debug = { on = true, lines = { "12:00:00.000 probe: from the last session" }, next = 2 }
    local c, PE = T.new({ saved = db, setup = function(cl) cl.world.addons.BugSack = true end })
    eq(PE:IsModuleEnabled("errors"), false, "Catch all errors runs beside BugSack")
    eq(PE:IsModuleEnabled("sellJunk"), true)
    local store = debugOf(c)
    check(store.lines[2]:find("---- session ----", 1, true), "the session header is not the session's first line: " .. store.lines[2])
    check(store.lines[2]:find("features=sellJunk$"), "the session header does not list the running features: " .. store.lines[2])
    check(store.lines[2]:find(LINE .. "core: "), "the session header lost its time: " .. store.lines[2])
    eq(#debugLines(c, "---- session ----"), 1)
    PE:SetDebug(false)
    PE:SetDebug(true)
    local header = debugLines(c, "---- debug log switched on ----")[1]
    check(header and header:find("features=sellJunk$"), "the switched-on header does not list the running features: " .. tostring(header))
    c:assertClean("header")
end)

-- Spec table, Core: "every error and every blocked action (the same text as the Errors page)".
test("debug: a caught error and a blocked action each produce a line", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    twoProbes(PE)
    c:fire("ZONE_CHANGED")
    local errs = debugLines(c, "probe: ERROR boom")
    eq(#errs, 1)
    check(errs[1]:find(LINE .. "probe: ERROR boom$"), "unexpected line: " .. errs[1])
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "UseContainerItem")
    local entry = errorsOf(PE, "blocked")[1]
    check(entry, "the block was not recorded")
    local blocks = debugLines(c, "UseContainerItem")
    eq(#blocks, 1)
    check(blocks[1]:find(("blocked: ERROR " .. entry.msg):sub(1, 60), 1, true),
        "the line does not carry the Errors page text: " .. blocks[1])
    c:fire("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "CastSpellByName")
    eq(#debugLines(c, "CastSpellByName"), 0, "another addon's block was written")
end)

-- 0.16.1: 127 refusals in two minutes filled the 1000-line log with their stacks. The stack is
-- written for the first three refusals of each function in a session; later ones only get
-- their one line.
test("debug 0.16.1: the stack is written three times per blocked function, not every time", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    rawset(c.env, "debugstack", function() return DEVICE_STACK end)
    for _ = 1, 10 do c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "UseAction()") end
    eq(#debugLines(c, "blocked:   at "), 3 * 8, "eight game lines for each of the first three")
    eq(#debugLines(c, "PocketEssentials/Core.lua"), 0, "the recorder's own lines were written")
    eq(#debugLines(c, "blocked: ERROR The game forbade UseAction()"), 10, "each refusal keeps its one line")
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "ClearTarget()")
    eq(#debugLines(c, "blocked:   at "), 4 * 8, "another function starts its own count")
end)

-- Spec rules: "A value the game hides is written as <secret>; it is never read."
-- The stand-in's issecretvalue is true for values listed in c.world.secrets.
test("debug: PE.Plain writes a hidden value as <secret>, and a hidden line text is not stored", function()
    local c, PE = T.new({})
    local hidden = "a hidden value"
    c.world.secrets[hidden] = true
    eq(PE.Plain(hidden), "<secret>")
    eq(PE.Plain("plain"), "plain")
    eq(PE.Plain(42), "42")
    eq(PE.Plain(nil), "nil")
    eq(PE.Plain(false), "false")
    PE:SetDebug(true)
    PE:Debug("probe", "cost " .. PE.Plain(hidden))
    PE:Debug("probe", hidden)
    eq(#debugLines(c, "probe: cost <secret>"), 1)
    eq(#debugLines(c, "probe: <secret>"), 1)
    eq(#debugLines(c, hidden), 0, "the hidden value was stored")
end)

-- Spec table, Core: "feature switched on / off / failed to start".
test("debug: switching a feature on or off, and a failed start, each write a line", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    PE:SetModuleEnabled("sellJunk", true)
    PE:SetModuleEnabled("sellJunk", false)
    PE:RegisterModule({ key = "probe", label = "Probe feature", order = 5, OnEnable = function() error("probe broke", 0) end })
    PE:SetModuleEnabled("probe", true)
    local got = {}
    for _, line in ipairs(debugOf(c).lines) do
        local text = line:match(LINE .. "(.+)$")
        if text and (text:find("^sellJunk: feature") or text:find("^probe: ")) then got[#got + 1] = text end
    end
    eq(got, { "sellJunk: feature on", "sellJunk: feature off", "probe: switched on in the settings", "probe: ERROR probe broke", "probe: feature failed to start" })
end)

-- Spec table, Core: "fight started / ended; work held back for after a fight and when it ran".
-- Spec 7: seconds and milliseconds come from one clock, so stamps never go backwards even
-- when the wall clock and the game timer have unaligned fractions (a real log read
-- 16:02:45.760 then 16:02:45.686).
local function stampMs(line)
    local h, m, s, ms = line:match("^(%d%d):(%d%d):(%d%d)%.(%d%d%d) ")
    return ((tonumber(h) * 60 + tonumber(m)) * 60 + tonumber(s)) * 1000 + tonumber(ms)
end

test("debug: stamps do not go backwards across second boundaries when the clocks are offset", function()
    local c, PE = T.new({})
    c.wallOffset = -0.3
    c.now = 1000.55
    PE:SetDebug(true)
    for _ = 1, 40 do
        PE:Debug("probe", "tick")
        c:advance(0.1)
    end
    local lines = debugOf(c).lines
    check(#lines >= 41, "lines missing: " .. #lines)
    for i = 2, #lines do
        check(stampMs(lines[i]) >= stampMs(lines[i - 1]),
            "stamp went back: " .. lines[i - 1] .. " then " .. lines[i])
    end
    check(stampMs(lines[#lines]) - stampMs(lines[1]) > 3500, "the stamps did not move with the timer")
end)

test("debug: a time() that returns nothing does not stop the log or raise errors", function()
    local c, PE = T.new({})
    rawset(c.env, "time", function() return nil end)
    PE:SetDebug(true)
    PE:Debug("probe", "one")
    PE:Debug("probe", "two")
    local lines = debugLines(c, "probe: ")
    eq(#lines, 2)
    for _, l in ipairs(lines) do check(l:find(LINE), "bad line format: " .. l) end
    eq(c:problems(), {})
end)

test("debug: a date() that raises when given a time does not stop the log or raise errors", function()
    local c, PE = T.new({})
    local realDate = c.env.date
    rawset(c.env, "date", function(fmt, t)
        if t ~= nil then error("date: no second argument here") end
        return realDate(fmt)
    end)
    PE:SetDebug(true)
    PE:Debug("probe", "one")
    PE:Debug("probe", "two")
    local lines = debugLines(c, "probe: ")
    eq(#lines, 2)
    for _, l in ipairs(lines) do check(l:find(LINE), "bad line format: " .. l) end
    eq(c:problems(), {})
end)

test("debug: the fight legend is written with the first restriction line of a session only", function()
    local db = saved()
    db.debug = { on = true, lines = {}, next = 1 }
    local c, PE = T.new({ saved = db })
    c:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    c:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 2)
    local got = debugLines(c, "addon restriction")
    eq(#got, 2)
    check(got[1]:find("(kinds: 0 combat", 1, true), "first line has no legend: " .. got[1])
    check(not got[2]:find("kinds", 1, true), "second line repeats the legend: " .. got[2])
    check(got[2]:find("addon restriction 0 is now 2", 1, true), "second line text: " .. got[2])
    -- switching the log off and on starts a new session
    PE:SetDebug(false)
    PE:SetDebug(true)
    c:fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    got = debugLines(c, "addon restriction")
    check(got[3]:find("(kinds: 0 combat", 1, true), "no legend after switching on again: " .. got[3])
    -- a reload is a new session
    local db2 = rawget(c.env, "PocketEssentialsDB")
    local c2 = T.new({ saved = db2 })
    c2:fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
    got = debugLines(c2, "addon restriction 1 is now 1")
    check(got[1]:find("(kinds: 0 combat", 1, true), "no legend in a new session: " .. tostring(got[1]))
end)

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, 6): the lighter log's three helpers.
test("debug: a line without news is not written again, and the fight line carries the counts", function()
    local c, PE = T.new({})
    local function core()
        local got = {}
        for _, line in ipairs(debugOf(c).lines) do
            local text = line:match(LINE .. "core: (.+)$")
            if text and not text:find("^%-%-%-%-") and not text:find("^layout settings: ") then got[#got + 1] = text end
        end
        return got
    end
    -- Off: nothing is news, nothing is counted.
    eq(PE:DebugNews("k", "a"), false)
    eq(PE:DebugFirst("a line"), false)
    PE:DebugTally("aggro")
    PE:SetDebug(true)
    eq(PE:DebugNews("k", "a"), true, "the first of a session")
    eq(PE:DebugNews("k", "a"), false, "the same again")
    eq(PE:DebugNews("k", "b"), true)
    eq(PE:DebugNews("k", "a"), true, "back to an earlier value is a change")
    eq(PE:DebugNews("other", "a"), true, "another key")
    eq(PE:DebugNews("flag", false), true, "false is a value")
    eq(PE:DebugNews("flag", false), false)
    eq(PE:DebugFirst("a line"), true)
    eq(PE:DebugFirst("a line"), false)
    eq(PE:DebugFirst("another line"), true)
    -- The counts are a fight's own: what was counted before it started is dropped.
    PE:DebugTally("aggro")
    c:enterCombat()
    PE:DebugTally("aggro"); PE:DebugTally("aggro"); PE:DebugTally("target")
    PE:DebugTally("no such count")
    PE:RunOutOfCombat("probe:job", function() end)
    PE:RunOutOfCombat("probe:job", function() end) -- asked again while it waits: no second line
    c:leaveCombat()
    c:enterCombat()
    PE:RunOutOfCombat("probe:job", function() end) -- the same key as the last such line
    PE:RunOutOfCombat("probe:other", function() end)
    c:leaveCombat()
    c:enterCombat()
    PE:RunOutOfCombat("probe:job", function() end) -- another key came between
    c:leaveCombat()
    eq(core(), {
        "fight started", "held for after the fight: probe:job",
        "fight ended: aggro changes 2, target changes 1", "fight over, running: probe:job",
        "fight started", "held for after the fight: probe:other",
        "fight ended", "fight over, running: probe:job", "fight over, running: probe:other",
        "fight started", "held for after the fight: probe:job",
        "fight ended", "fight over, running: probe:job",
    })
    -- Switched off and on: the memories start again.
    PE:SetDebug(false)
    PE:SetDebug(true)
    eq(PE:DebugNews("k", "a"), true)
    eq(PE:DebugFirst("a line"), true)
    -- The texts are capped; past the cap a text counts as new each time (it is written as before).
    for i = 1, 400 do PE:DebugFirst("filler " .. i) end
    eq(PE:DebugFirst("filler 1"), false)
    eq(PE:DebugFirst("filler 400"), true)
    eq(PE:DebugFirst("filler 400"), true)
end)

-- CLAUDE.md "Nothing ticks while its feature is off": the start of a fight is only listened
-- for while the log is on (Core.lua DebugWatchFights).
test("debug: fights are written only while on, and PLAYER_REGEN_DISABLED is not listened for while off", function()
    local c, PE = T.new({})
    eq(listeners(c, "PLAYER_REGEN_DISABLED"), 0, "listening for the start of a fight with the log off")
    c:enterCombat()
    c:leaveCombat()
    eq(PE:DebugCount(), 0)
    PE:SetDebug(true)
    eq(listeners(c, "PLAYER_REGEN_DISABLED"), 1, "not listening for the start of a fight with the log on")
    c:enterCombat()
    PE:RunOutOfCombat("probe:job", function() end)
    c:leaveCombat()
    local got = {}
    for _, line in ipairs(debugOf(c).lines) do
        local text = line:match(LINE .. "core: (.+)$")
        if text and not text:find("^%-%-%-%-") and not text:find("^layout settings: ") then got[#got + 1] = text end
    end
    eq(got, { "fight started", "held for after the fight: probe:job", "fight ended", "fight over, running: probe:job" })
    PE:SetDebug(false)
    eq(listeners(c, "PLAYER_REGEN_DISABLED"), 0, "still listening for the start of a fight after switching off")
    local held = PE:DebugCount()
    c:enterCombat()
    c:leaveCombat()
    eq(PE:DebugCount(), held, "a fight was written with the log off")
    c:assertClean("fights")
end)

---------------------------------------------------------------------------
-- The debug log on Settings > Help (0.26.0: the Help tab, with the error viewer under it; it had
-- its own tab since spec 2026-11-20-error-catcher-and-probe-panel, Part 2; the card is unchanged)
---------------------------------------------------------------------------

local function debugPage(c, PE, tab)
    PE:OpenSettings(tab or "debug")
    c:advance(0.1)
    return rawget(c.env, "PocketEssentialsSettingsPanel")
end

-- The visible buttons under `top`, by label, and every visible text.
local function pageOf(c, top)
    local buttons, texts = {}, {}
    local function walk(w)
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = w end
        for _, r in ipairs(st.regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and rs.text and rs.text ~= "" and r:IsVisible() then texts[#texts + 1] = rs.text end
        end
        for _, child in ipairs(st.children) do walk(child) end
        if st.scrollChild then walk(st.scrollChild) end
    end
    walk(top)
    return buttons, texts
end

-- 0.26.0: the Debug log's switch on the Help page. Catch all errors' card above it has a switch
-- too, so it is the lowest switch (0.29.0: the chat test rows under it are On / Off choices, not
-- switches).
local function debugSwitch(c, top)
    local found, lowest
    local function walk(w)
        local st = c._state(w)
        local label = st.type == "Button" and w:IsVisible() and w.peSwitchState ~= nil and T.labelOf(w)
        if label == "On" or label == "Off" then
            local _, _, t = c._rect(w)
            if lowest == nil or t < lowest then found, lowest = w, t end
        end
        for _, child in ipairs(st.children) do walk(child) end
        if st.scrollChild then walk(st.scrollChild) end
    end
    walk(top)
    return found
end

local function hasText(texts, text)
    for _, t in ipairs(texts) do
        if t:find(text, 1, true) then return true end
    end
    return false
end

-- Spec "What it does": "A Debug log switch on Settings > Help, off by default"; "Next to the
-- switch: how many lines are held, a Save log now button ... and a Clear log button".
test("debug: the Help tab's Debug log card has the switch (off), the line count, Save and Empty", function()
    local c, PE = T.new({})
    local panel = debugPage(c, PE)
    local buttons, texts = pageOf(c, panel)
    eq({ PE:SettingsPage() }, { "help", "main" }, "the old tab id opens Help")
    eq(T.labelOf(debugSwitch(c, panel)), "Off", "the Debug log's switch on the Help page")
    check(buttons["Save"], "no Save button")
    check(buttons["Empty"], "no Empty button")
    check(hasText(texts, "Debug log"), "no Debug log title")
    check(hasText(texts, "0 of 120,000 lines"), "no line count")
    check(hasText(texts, "to whoever gave you the addon."), "the page does not say who gets the file")
    check(hasText(texts, "SavedVariables/PocketEssentials.lua"), "the page does not name the file to send")
    check(hasText(texts, "No errors recorded."), "the error viewer is not on the Help page")
    check(hasText(texts, "Save the log (reloads)") and hasText(texts, "Empty the log"), "the debug rows are missing")
    c:click(debugSwitch(c, panel))
    c:advance(0.1)
    eq(PE.debugOn, true)
    eq(debugOf(c).on, true)
    buttons, texts = pageOf(c, panel)
    eq(T.labelOf(debugSwitch(c, panel)), "On", "the switch does not read On after the tap")
    check(hasText(texts, "2 of 120,000 lines"), "the count was not redrawn after the switch") -- the header and the layout settings line
    c:click(debugSwitch(c, panel))
    c:advance(0.1)
    eq(PE.debugOn, false)
    eq(T.labelOf(debugSwitch(c, panel)), "Off", "the switch does not read Off after the second tap")
    c:assertClean("debug switch")
end)

-- Spec: "a Save log now button (a reload, straight from the tap ...)" and "only Clear log removes them".
test("debug: Save reloads once; Empty empties the log and the count, and leaves the errors", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    PE:Debug("probe", "one")
    PE:LogError("bags", "a recorded problem")
    local panel = debugPage(c, PE)
    local buttons, texts = pageOf(c, panel)
    check(hasText(texts, PE:DebugCount() .. " of 120,000 lines"), "the count is not the number of lines held")
    eq(PE:DebugCount(), 4) -- the header, the layout settings line, "one" and the error's line
    local before = #c:callsTo("C_UI.Reload")
    c:click(buttons["Save"])
    eq(#c:callsTo("C_UI.Reload") - before, 1, "reloads from one tap")
    c:click(buttons["Empty"])
    c:advance(0.1)
    eq(PE:DebugCount(), 0)
    eq(PE.debugOn, true, "Clear log switched the log off")
    eq(#PE.errors, 1, "Clear log removed the errors")
    buttons, texts = pageOf(c, panel)
    check(hasText(texts, "0 of 120,000 lines"), "the count was not redrawn after Clear log")
    panel = debugPage(c, PE, "errors")
    check(hasText(select(2, pageOf(c, panel)), "a recorded problem"), "the error is no longer shown")
end)

-- Settings.lua DebugCard: the count is read when the page is drawn, never per logged line.
test("debug: a logged line does not redraw the settings window; the count is fresh when the page is opened again", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    local panel = debugPage(c, PE)
    check(hasText(select(2, pageOf(c, panel)), "2 of 120,000 lines"), "unexpected count at first")
    local asked = 0
    local refresh = PE.RefreshSettings
    PE.RefreshSettings = function(...) asked = asked + 1 return refresh(...) end
    for i = 1, 20 do PE:Debug("probe", "line " .. i) end
    c:advance(1)
    eq(asked, 0, "PE:Debug asked for a redraw")
    check(hasText(select(2, pageOf(c, panel)), "2 of 120,000 lines"), "the page was redrawn for a logged line")
    PE:CloseSettings()
    panel = debugPage(c, PE)
    check(hasText(select(2, pageOf(c, panel)), "22 of 120,000 lines"), "the count is stale after reopening the page")
end)

---------------------------------------------------------------------------
-- 0.24.0: the missing-QuestieDB warning (row b24Questie)
-- Source: docs/superpowers/specs/2026-11-30-0.24.0-batch.md item 1 and
-- docs/superpowers/specs/2026-11-29-questiedb-1.1.7.md part 5.
---------------------------------------------------------------------------

local MISSING_LINE = "Quest icons and the Quest arrow need the QuestieDB addon, which is not installed or not switched on. Get QuestieDB from CurseForge or from the Questie team's GitHub."
local UNUSABLE_LINE = "Quest icons and the Quest arrow need a newer QuestieDB (or a newer Pocket Essentials). Update whichever is older."

-- Saved settings with the row set, and the Debug log on.
local function questieSaved(row, on)
    local s = saved(on or {}, { ctrlLayout = { b24Questie = row and 1 or 0 } })
    s.debug = { on = true, lines = {}, next = 1 }
    return s
end

-- A QuestieDB stand-in that refuses the contract the addon asks for.
local function oldQuestieDB(c)
    rawset(c.env, "LibQuestieDB", { Quest = {}, contractVersion = 3, RequireContract = function(n) return n <= 3 end })
    c.world.addons.QuestieDB = true
    c.world.questieVersion = "0.9.0"
end

test("questie 0.24: row On, Quest icons On, QuestieDB missing: the chat line once a login, the reason with where to get it, and the log line", function()
    local c, PE = T.new({ saved = questieSaved(true, { questIcons = true }) })
    eq(linesWith(c, MISSING_LINE), 1)
    eq(#debugLines(c, "questie: warned (missing)"), 1)
    local _, reason = PE:GetModuleState("questIcons")
    eq(reason, "Needs the QuestieDB addon, which is not installed or did not load." .. PE.QUESTIE_TEXT.where)
    eq((PE:QuestieDBState()), "missing")
    c:assertClean()
end)

test("questie 0.24: row On, the Quest arrow On, a QuestieDB that refuses contract 4: the unusable line and the log line", function()
    local c, PE = T.new({ saved = questieSaved(true, { questArrow = true }), setup = oldQuestieDB })
    eq(linesWith(c, UNUSABLE_LINE), 1)
    eq(linesWith(c, "not installed"), 0)
    eq(#debugLines(c, "questie: warned (unusable version)"), 1)
    local state, version, contract = PE:QuestieDBState()
    eq(state, "unusable")
    eq(version, "0.9.0")
    eq(contract, 3)
    c:assertClean()
end)

-- The version is the one the run loaded (the pinned release, or PE_QUESTIEDB_ZIP's for a look ahead).
test("questie 0.24: row On, QuestieDB found: no chat line; the log says which QuestieDB was found and its contract", function()
    local c, PE = T.new({ saved = questieSaved(true, { questIcons = true, questArrow = true }), quest = true })
    eq(linesWith(c, "QuestieDB addon"), 0)
    eq(linesWith(c, "newer QuestieDB"), 0)
    local found = 0
    for _, line in ipairs(debugLines(c, "questie: QuestieDB ")) do
        if line:find("questie: QuestieDB [%d%.]+ found, contract %d+$") then found = found + 1 end
    end
    eq(found, 1)
    eq(#debugLines(c, "questie: warned"), 0)
    eq((PE:QuestieDBState()), "found")
    c:assertClean()
end)

test("questie 0.24: row On, neither helper On: no chat line", function()
    local c = T.new({ saved = questieSaved(true, {}) })
    eq(linesWith(c, "QuestieDB"), 0)
    eq(#debugLines(c, "questie: warned"), 0)
    c:assertClean()
end)

test("questie 0.24: the row turned On with QuestieDB found prints nothing", function()
    local c, PE = T.new({ saved = questieSaved(false, { questIcons = true }), quest = true })
    PE.db.options.ctrlLayout.b24Questie = 1
    PE.Batch.Changed("b24Questie")
    eq(linesWith(c, "QuestieDB addon"), 0)
    c:assertClean()
end)

-- Final review 1 (B1): a hidden style is never compared, not even with nil. The stand-in's secret
-- cannot catch an equality test (a Lua table's __eq never runs against nil), so this one is an FFI
-- value whose __eq raises for any comparison, and issecretvalue knows it.
test("gamepad UI: a hidden style is tested as hidden before anything compares it", function()
    local c, PE = T.new()
    local ffi = require("ffi")
    pcall(ffi.cdef, "typedef struct { int v; } pe_test_hidden_style;")
    local Hidden = ffi.metatype("pe_test_hidden_style", { __eq = function() error("a hidden style was compared") end })
    local style = Hidden(1)
    local realIs = c.env.issecretvalue
    rawset(c.env, "issecretvalue", function(v)
        if type(v) == "cdata" then return true end
        return realIs(v)
    end)
    rawset(c.env.C_InputInterfaceStyle, "GetCurrentStyle", function() return style end)
    local ok, on = pcall(PE.GamepadUI, PE)
    check(ok, "PE:GamepadUI raised: " .. tostring(on))
    eq(on, false, "PE:GamepadUI")
    local ok2, state = pcall(PE.GamepadUIState, PE)
    check(ok2, "PE:GamepadUIState raised: " .. tostring(state))
    eq(state, "unknown", "PE:GamepadUIState")
    rawset(c.env, "issecretvalue", realIs)
end)

-- 0.29.0 spec section 5: PE:DefaultOnOnce(key, marker) switches a never-touched key On once.
test("core 0.29.0: DefaultOnOnce switches a never-touched key on, once, and records the marker", function()
    local c, PE = T.new({ saved = saved({}), defaultOn = true })
    eq(PE.db.defaultsApplied["0.29.0:xpPreview"], true)
    eq(PE.db.enabled, { xpPreview = true }, "a first install: Quest XP preview is the only one On")
    check(PE:IsModuleEnabled("xpPreview"), "Quest XP preview did not start")
    eq(PE:DefaultOnOnce("someKey", "m1"), true)
    eq(PE.db.enabled.someKey, true)
    eq(PE:DefaultOnOnce("someKey", "m1"), false, "the second call switched it again")
    c:assertClean()
end)

-- 0.35.0 (spec 5.1): PE:DefaultValueOnce moves a saved `old` to `new` once, and only that value.
test("core 0.35: DefaultValueOnce moves a saved 100 to 90 once, keeps other values, and the marker holds", function()
    local c, PE = T.new({ saved = saved({}, { questArrow = { scale = 100 } }) })
    eq(PE.db.options.questArrow.scale, 90)
    eq(PE.db.defaultsApplied["0.35.0:arrow90"], true)
    PE.db.options.questArrow.scale = 100
    eq(PE:DefaultValueOnce("questArrow", "scale", 100, 90, "0.35.0:arrow90"), false, "applied a second time")
    eq(PE.db.options.questArrow.scale, 100)
    local _, PE2 = T.new({ saved = saved({}, { questArrow = { scale = 50 } }) })
    eq(PE2.db.options.questArrow.scale, 50)
    local _, PE3 = T.new({ saved = saved({}) })
    eq(PE3.db.options.questArrow.scale, 90, "a new player")
    c:assertClean()
end)

test("core 0.29.0: a saved Off stays Off, at this login and the next", function()
    local db = saved({ xpPreview = false })
    local c, PE = T.new({ saved = db, defaultOn = true })
    eq(PE.db.enabled.xpPreview, false)
    eq(PE.db.defaultsApplied["0.29.0:xpPreview"], true)
    check(not PE:IsModuleEnabled("xpPreview"), "an explicit Off was overridden")
    c:assertClean()
    -- Next login: a player who had it On switches it Off; the marker is already there.
    local db2 = saved({ xpPreview = false })
    db2.defaultsApplied = { ["0.29.0:xpPreview"] = true }
    local c2, PE2 = T.new({ saved = db2 })
    eq(PE2.db.enabled.xpPreview, false)
    c2:assertClean()
end)

test("core 0.29.0: the marker alone keeps an unset key unset (it was handled once already)", function()
    local db = saved({})
    db.defaultsApplied = { ["0.29.0:xpPreview"] = true }
    local c, PE = T.new({ saved = db })
    eq(PE.db.enabled.xpPreview, nil)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
