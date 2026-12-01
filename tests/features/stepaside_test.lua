-- Rules for 0.24.0 item 14, "Step aside without the Gamepad UI" (row b24StepAside): with the row
-- On and the game's Gamepad UI off, every screen part of Pocket Essentials stops for the session
-- without changing a saved switch; Controller layout puts back the layout remembered at switch-on
-- (or the game's keyboard-and-mouse preset when that one is a gamepad one); with the Gamepad UI on
-- again the parts start again.
-- Sources: docs/superpowers/specs/2026-11-30-0.24.0-batch.md, item 14; the plan's Task 8 and the
-- controller's rulings (decided at the first PLAYER_ENTERING_WORLD; charDB.ctrlAside; Review Focus 3).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local NAME = "Pocket Essentials"
local RELOAD = "Reload to finish the layout change."
local LINE = "the game's Gamepad UI is off, so the controller screen is put away. Turn the Gamepad UI on to bring it back."
local BLOCKED = "Stepped aside: the game's Gamepad UI is off. Turn it on to bring this back."
local MKB, GAMEPAD = 0, 1
local MODERN_INDEX = 1 -- the Modern preset counting from 1 (Enum.EditModePresetLayouts.Modern + 1)

-- The screen parts that start in a Gamepad UI client without QuestieDB, and the parts that keep running.
local SCREEN = { "ctrlLayout", "chat", "menuBg", "bags", "bagWindow" }
local KEEP = { "sellJunk", "repair", "errors", "sparkles" }

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

-- Saved layouts as the game stores them (Account 1, Character 2; style 0 keyboard, 1 Gamepad).
local function saved(name, layoutType, style)
    return { layoutName = name, layoutType = layoutType or 1, interfaceStyle = style or GAMEPAD, systems = {
        { system = 2, isInDefaultPosition = true, settings = {},
          anchorInfo = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 1, offsetY = 2 } },
    } }
end

local function opts(PE) return PE.db.options.ctrlLayout end
local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

local function prev(PE)
    local t = PE.charDB
    return type(t) == "table" and t.ctrlLayoutPrev or nil
end

local function reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

local function indexOf(c, name)
    for i, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == name then return 3 + i end
    end
    return nil
end

local function oursActive(c) return indexOf(c, NAME) ~= nil and c.world.layouts.activeLayout == indexOf(c, NAME) end

local function count(c, name) return #c:callsTo(name) end

local function addonEvents(c)
    local set = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then for e in pairs(rec.events) do set[e] = true end end
    end
    return set
end

-- The debug log's core lines that start with "step aside:".
local function stepLines(c)
    local out = {}
    local db = rawget(c.env, "PocketEssentialsDB")
    for _, line in ipairs(db and db.debug and db.debug.lines or {}) do
        local at = line:find(" core: step aside: ", 1, true)
        if at then out[#out + 1] = line:sub(at + #" core: ") end
    end
    return out
end

local function chatCount(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line == text then n = n + 1 end end
    return n
end

local function setRow(c, PE, on)
    opts(PE).b24StepAside = on and 1 or 0
    PE.Batch.Changed("b24StepAside")
    c:advance(0.1)
end

-- The Gamepad UI box switched (the change is read a frame later).
local function setStyle(c, style)
    c:setStyle(style)
    c:advance(0.1)
end

local function enabledSet(PE, list)
    local out = {}
    for _, key in ipairs(list) do out[key] = PE:IsModuleEnabled(key) end
    return out
end

local function allTrue(list)
    local out = {}
    for _, key in ipairs(list) do out[key] = true end
    return out
end

local function allFalse(list)
    local out = {}
    for _, key in ipairs(list) do out[key] = false end
    return out
end

-- A Gamepad UI client with the player's own layouts `list` (`active` counting the three presets),
-- Controller layout switched on in the session (ours built from what was active, which is then
-- remembered), every screen part and keep part on, the reload request cleared.
-- extra.row: the row On from the start; extra.keep = false: the keep parts stay off.
local function start(list, active, extra)
    extra = extra or {}
    local c, PE = T.new({ gamepadUI = true, setup = function(cl)
        cl.world.layouts = { layouts = deepCopy(list or {}), activeLayout = active or 3 }
    end })
    for _, key in ipairs(SCREEN) do PE:SetModuleEnabled(key, true) end
    if extra.keep ~= false then
        for _, key in ipairs(KEEP) do PE:SetModuleEnabled(key, true) end
    end
    c:advance(0.1)
    check(oursActive(c), "setup: ours is not active")
    PE:GetModule("ctrlLayout"):CancelReload()
    if extra.row then setRow(c, PE, true) end
    return c, PE
end

-- The next login of the same character: the saved files and the layouts the game keeps.
local function relog(c, gamepadUI, extra)
    extra = extra or {}
    local layouts = deepCopy(c.world.layouts)
    local file = deepCopy(rawget(c.env, "PocketEssentialsDB"))
    local char = deepCopy(charDB(c))
    return T.new({ gamepadUI = gamepadUI, saved = file, savedChar = char, setup = function(cl)
        cl.world.layouts = layouts
        if extra.setup then extra.setup(cl) end
    end })
end

---------------------------------------------------------------------------

test("step aside: row Off, no CVAR_UPDATE listener and nothing changes when the style changes", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { keep = false })
    check(not addonEvents(c).CVAR_UPDATE, "CVAR_UPDATE is listened for with the row Off")
    local layoutsBefore = deepCopy(c.world.layouts)
    local calls = count(c, "C_EditMode.SetActiveLayout") + count(c, "C_EditMode.SaveLayouts")
    setStyle(c, MKB)
    c:advance(1)
    eq(enabledSet(PE, SCREEN), allTrue(SCREEN), "parts on")
    eq(c.world.layouts, layoutsBefore, "the layouts")
    eq(count(c, "C_EditMode.SetActiveLayout") + count(c, "C_EditMode.SaveLayouts"), calls, "layout calls")
    eq(chatCount(c, LINE), 0, "chat line")
    check(not PE:SteppedAside(), "stepped aside with the row Off")
    c:assertClean()
end)

test("step aside: row On, Gamepad UI switched off: every screen part saved On stops, the saved switches are unchanged, one chat line, the log line", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4)
    PE:SetDebug(true)
    setRow(c, PE, true)
    check(addonEvents(c).CVAR_UPDATE, "CVAR_UPDATE is not listened for with the row On")
    local enabledBefore = deepCopy(PE.db.enabled)
    local optsBefore = deepCopy(opts(PE))
    local prevBefore = deepCopy(prev(PE))
    setStyle(c, MKB)
    check(PE:SteppedAside(), "not stepped aside")
    eq(enabledSet(PE, SCREEN), allFalse(SCREEN), "screen parts")
    eq(PE.db.enabled, enabledBefore, "saved switches")
    eq(opts(PE), optsBefore, "Controller layout options")
    eq(prev(PE), prevBefore, "the remembered layout")
    eq(chatCount(c, LINE), 1, "chat line")
    eq(stepLines(c), { "step aside: Gamepad UI off, 5 parts stopped" }, "log lines")
    c:advance(2)
    eq(chatCount(c, LINE), 1, "chat line said once")
    c:assertClean()
end)

test("step aside: ours active, the remembered layout the Gamepad preset: the Modern preset is set and a reload is asked", function()
    local c, PE = start({}, 3, { row = true })
    eq(prev(PE).preset, 2, "remembered: the Gamepad preset")
    local saves = count(c, "C_EditMode.SaveLayouts")
    setStyle(c, MKB)
    eq(c.world.layouts.activeLayout, MODERN_INDEX, "active layout")
    eq(reloadReason(PE), RELOAD, "reload asked")
    eq(prev(PE).preset, 2, "still remembered")
    eq(PE.charDB.ctrlAside, true, "the state mark")
    eq(count(c, "C_EditMode.SaveLayouts"), saves, "nothing saved")
    c:assertClean()
end)

test("step aside: the player's own keyboard layout is set, not changed, and is still remembered after the step back", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    eq(prev(PE), { name = "Mine", layoutType = 1 }, "remembered at switch-on")
    local saves = count(c, "C_EditMode.SaveLayouts")
    local enabledBefore = deepCopy(PE.db.enabled)
    local layoutsBefore = deepCopy(c.world.layouts.layouts)
    setStyle(c, MKB)
    eq(c.world.layouts.activeLayout, indexOf(c, "Mine"), "the player's layout is the active one")
    eq(count(c, "C_EditMode.SaveLayouts"), saves, "no SaveLayouts while stepping aside")
    eq(c.world.layouts.layouts, layoutsBefore, "the layouts as they were")
    eq(prev(PE), { name = "Mine", layoutType = 1 }, "still remembered while stepped aside")
    setStyle(c, GAMEPAD)
    check(not PE:SteppedAside(), "still stepped aside")
    check(oursActive(c), "ours is not active after the step back")
    eq(prev(PE), { name = "Mine", layoutType = 1 }, "still remembered after the step back")
    eq(PE.charDB.ctrlAside, nil, "the state mark is cleared")
    eq(count(c, "C_EditMode.SaveLayouts"), saves, "no SaveLayouts after the step back")
    eq(c.world.layouts.layouts, layoutsBefore, "the layouts as they were after the step back")
    eq(PE.db.enabled, enabledBefore, "saved switches")
    c:assertClean()

    -- The same with a reload between: stepped aside, reload with the Gamepad UI still off, then a
    -- reload with it on.
    local c2, PE2 = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    setStyle(c2, MKB)
    local c3, PE3 = relog(c2, false)
    c3:advance(1)
    check(PE3:SteppedAside(), "a login with the Gamepad UI off did not step aside")
    eq(c3.world.layouts.activeLayout, indexOf(c3, "Mine"), "after a reload: the player's layout still active")
    eq(prev(PE3), { name = "Mine", layoutType = 1 }, "after a reload: still remembered")
    eq(PE3.charDB.ctrlAside, true, "after a reload: the state mark")
    eq(count(c3, "C_EditMode.SaveLayouts") + count(c3, "C_EditMode.SetActiveLayout"), 0, "after a reload: no layout call")
    eq(reloadReason(PE3), nil, "after a reload: no new reload asked")
    eq(c3.world.layouts.layouts, layoutsBefore, "after a reload: the layouts as they were")
    local c4, PE4 = relog(c3, true)
    c4:advance(1)
    check(not PE4:SteppedAside(), "a login with the Gamepad UI on stepped aside")
    check(oursActive(c4), "a login with the Gamepad UI on did not bring ours back")
    eq(prev(PE4), { name = "Mine", layoutType = 1 }, "after the second reload: still remembered")
    eq(PE4.charDB.ctrlAside, nil, "after the second reload: the state mark cleared")
    eq(count(c4, "C_EditMode.SaveLayouts"), 0, "after the second reload: nothing saved")
    eq(c4.world.layouts.layouts, layoutsBefore, "after the second reload: the layouts as they were")
    eq(PE4.db.enabled, enabledBefore, "after the second reload: saved switches")
    c3:assertClean()
    c4:assertClean()
end)

test("step aside: a remembered saved layout of Gamepad style: the Modern preset is set", function()
    local c, PE = start({ saved("Pad", 1, GAMEPAD) }, 4, { row = true })
    eq(prev(PE), { name = "Pad", layoutType = 1 }, "remembered at switch-on")
    setStyle(c, MKB)
    eq(c.world.layouts.activeLayout, MODERN_INDEX, "the Modern preset")
    eq(prev(PE), { name = "Pad", layoutType = 1 }, "still remembered")
    c:assertClean()
end)

test("step aside: Gamepad UI on again: the parts start and ours is active again", function()
    local c, PE = start({}, 3, { row = true })
    PE:SetDebug(true)
    setStyle(c, MKB)
    PE:GetModule("ctrlLayout"):CancelReload()
    setStyle(c, GAMEPAD)
    check(not PE:SteppedAside(), "still stepped aside")
    eq(enabledSet(PE, SCREEN), allTrue(SCREEN), "screen parts")
    check(oursActive(c), "ours is not active again")
    eq(reloadReason(PE), RELOAD, "reload asked for the way back")
    eq(stepLines(c), { "step aside: Gamepad UI off, 5 parts stopped", "step aside: Gamepad UI on, 5 parts started" }, "log lines")
    c:assertClean()
end)

test("step aside: with a reload between (if the game reloads on the change): a login with the Gamepad UI off steps aside at PLAYER_ENTERING_WORLD; a login with it on brings ours back", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    -- The game reloads at once: our step aside never ran in the old session.
    local layoutsBefore = deepCopy(c.world.layouts.layouts)
    local c2, PE2 = relog(c, false)
    c2:advance(0.1)
    check(PE2:SteppedAside(), "not stepped aside at the login")
    eq(enabledSet(PE2, SCREEN), allFalse(SCREEN), "screen parts")
    eq(c2.world.layouts.activeLayout, indexOf(c2, "Mine"), "the player's layout")
    eq(PE2.charDB.ctrlAside, true, "the state mark")
    eq(chatCount(c2, LINE), 1, "chat line")
    eq(count(c2, "C_EditMode.SaveLayouts"), 0, "nothing saved")
    local c3, PE3 = relog(c2, true)
    c3:advance(0.1)
    check(not PE3:SteppedAside(), "stepped aside with the Gamepad UI on")
    eq(enabledSet(PE3, SCREEN), allTrue(SCREEN), "screen parts")
    check(oursActive(c3), "ours not back")
    eq(prev(PE3), { name = "Mine", layoutType = 1 }, "still remembered")
    eq(c3.world.layouts.layouts, layoutsBefore, "the layouts as they were")
    c2:assertClean()
    c3:assertClean()
end)

test("step aside: the Gamepad UI reads off at PLAYER_LOGIN and on at PLAYER_ENTERING_WORLD: nothing stops", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    local active = c.world.layouts.activeLayout
    local c2, PE2 = relog(c, false, { setup = function(cl)
        cl.beforeWorld = function(x) x.world.gamepadUI = true end
    end })
    c2:advance(1)
    check(not PE2:SteppedAside(), "stepped aside")
    eq(chatCount(c2, LINE), 0, "chat line")
    eq(c2.world.layouts.activeLayout, active, "the active layout")
    eq(PE2.db.enabled.ctrlLayout, true, "saved switch")
    for _, key in ipairs({ "chat", "menuBg", "bags", "bagWindow", "ctrlLayout" }) do
        check(PE2:IsModuleEnabled(key), key .. " is not on")
    end
    c2:assertClean()
end)

test("step aside: in a fight nothing changes until it ends, then once", function()
    local c, PE = start({}, 3, { row = true })
    c:enterCombat()
    setStyle(c, MKB)
    setStyle(c, GAMEPAD)
    setStyle(c, MKB)
    check(not PE:SteppedAside(), "stepped aside in a fight")
    eq(enabledSet(PE, SCREEN), allTrue(SCREEN), "screen parts in the fight")
    check(oursActive(c), "the layout changed in the fight")
    c:leaveCombat()
    c:advance(0.1)
    check(PE:SteppedAside(), "not stepped aside after the fight")
    eq(enabledSet(PE, SCREEN), allFalse(SCREEN), "screen parts after the fight")
    eq(c.world.layouts.activeLayout, MODERN_INDEX, "the Modern preset after the fight")
    eq(chatCount(c, LINE), 1, "one chat line")
    c:assertClean()
end)

test("step aside: the CVar's name in another case works; another CVar's name does nothing", function()
    local c, PE = start({}, 3, { row = true })
    c.world.gamepadUI = false
    c:fire("CVAR_UPDATE", "SomeOtherSetting", "0")
    c:advance(0.1)
    check(not PE:SteppedAside(), "another CVar stepped aside")
    eq(enabledSet(PE, SCREEN), allTrue(SCREEN), "screen parts")
    c:fire("CVAR_UPDATE", "inputdeviceinterfacestyle", "0")
    c:advance(0.1)
    check(PE:SteppedAside(), "the name in lower case did not step aside")
    c:assertClean()
end)

test("step aside: a screen part switched On while stepped aside is saved On, does not start, the panel says why, and it starts at the step back", function()
    local c, PE = start({}, 3, { row = true })
    PE:SetModuleEnabled("menuBg", false)
    setStyle(c, MKB)
    PE:SetModuleEnabled("menuBg", true)
    c:advance(0.1)
    eq(PE.db.enabled.menuBg, true, "saved On")
    check(not PE:IsModuleEnabled("menuBg"), "it started")
    local state, detail = PE:GetModuleState("menuBg")
    eq({ state, detail }, { "blocked", BLOCKED }, "the panel's state")
    eq(PE:ModuleBlockedReason(PE:GetModule("menuBg")), BLOCKED)
    check(PE:ModuleBlockedReason(PE:GetModule("sellJunk")) == nil, "a keep part is refused")
    setStyle(c, GAMEPAD)
    check(PE:IsModuleEnabled("menuBg"), "it did not start at the step back")
    c:assertClean()
end)

test("step aside: the row turned Off while stepped aside brings everything back", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    setStyle(c, MKB)
    check(PE:SteppedAside(), "not stepped aside")
    setRow(c, PE, false)
    check(not PE:SteppedAside(), "still stepped aside")
    eq(enabledSet(PE, SCREEN), allTrue(SCREEN), "screen parts")
    check(oursActive(c), "ours not back")
    eq(prev(PE), { name = "Mine", layoutType = 1 }, "still remembered")
    check(not addonEvents(c).CVAR_UPDATE or PE:IsModuleEnabled("sparkles"), "CVAR_UPDATE still held for the row")
    c:assertClean()
end)

test("step aside: the row turned On while the Gamepad UI is off steps aside at once", function()
    local c, PE = start({}, 3)
    c.world.gamepadUI = false
    setRow(c, PE, true)
    check(PE:SteppedAside(), "not stepped aside")
    eq(enabledSet(PE, SCREEN), allFalse(SCREEN), "screen parts")
    c:assertClean()
end)

test("step aside: Auto sell junk, Auto repair, Catch all errors and Loot sparkles keep running", function()
    local c, PE = start({}, 3, { row = true })
    eq(enabledSet(PE, KEEP), allTrue(KEEP), "before")
    setStyle(c, MKB)
    check(PE:SteppedAside(), "not stepped aside")
    eq(enabledSet(PE, KEEP), allTrue(KEEP), "while stepped aside")
    c:assertClean()
end)

test("step aside: flipping back and forth twice ends in the right state", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    local saves = count(c, "C_EditMode.SaveLayouts")
    for _ = 1, 2 do
        setStyle(c, MKB)
        setStyle(c, GAMEPAD)
    end
    check(not PE:SteppedAside(), "stepped aside")
    eq(enabledSet(PE, SCREEN), allTrue(SCREEN), "on: screen parts")
    check(oursActive(c), "on: ours")
    eq(prev(PE), { name = "Mine", layoutType = 1 }, "on: remembered")
    eq(PE.charDB.ctrlAside, nil, "on: the state mark")
    for _ = 1, 2 do
        setStyle(c, GAMEPAD)
        setStyle(c, MKB)
    end
    check(PE:SteppedAside(), "off: not stepped aside")
    eq(enabledSet(PE, SCREEN), allFalse(SCREEN), "off: screen parts")
    eq(c.world.layouts.activeLayout, indexOf(c, "Mine"), "off: the player's layout")
    eq(prev(PE), { name = "Mine", layoutType = 1 }, "off: remembered")
    eq(chatCount(c, LINE), 4, "one chat line per step aside (four of them)")
    eq(count(c, "C_EditMode.SaveLayouts"), saves, "nothing saved")
    c:assertClean()
end)

test("step aside: at a login before Edit Mode has its layouts, the step aside and the way back wait for them", function()
    -- The game reloads at once on the change (our step aside never ran); Edit Mode not ready at login.
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    local layoutsBefore = deepCopy(c.world.layouts.layouts)
    local c2, PE2 = relog(c, false, { setup = function(cl) cl.world.editModeReady = false end })
    c2:advance(0.1)
    check(PE2:SteppedAside(), "not stepped aside")
    check(oursActive(c2), "the layout changed before Edit Mode had its layouts")
    eq(count(c2, "C_EditMode.SetActiveLayout"), 0, "a layout call before Edit Mode had its layouts")
    c2.world.editModeReady = true
    c2:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c2:advance(0.1)
    eq(c2.world.layouts.activeLayout, indexOf(c2, "Mine"), "the player's layout once Edit Mode is ready")
    eq(PE2.charDB.ctrlAside, true, "the state mark")
    eq(prev(PE2), { name = "Mine", layoutType = 1 }, "still remembered")
    -- The next login with the Gamepad UI on, Edit Mode again not ready at first.
    local c3, PE3 = relog(c2, true, { setup = function(cl) cl.world.editModeReady = false end })
    c3:advance(0.1)
    eq(c3.world.layouts.activeLayout, indexOf(c3, "Mine"), "the way back ran before Edit Mode had its layouts")
    c3.world.editModeReady = true
    c3:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c3:advance(0.1)
    check(oursActive(c3), "ours did not come back once Edit Mode was ready")
    eq(prev(PE3), { name = "Mine", layoutType = 1 }, "still remembered after the way back")
    eq(PE3.charDB.ctrlAside, nil, "the state mark cleared")
    eq(count(c2, "C_EditMode.SaveLayouts") + count(c3, "C_EditMode.SaveLayouts"), 0, "nothing saved")
    eq(c3.world.layouts.layouts, layoutsBefore, "the layouts as they were")
    c2:assertClean()
    c3:assertClean()
end)

test("step aside: a login while stepped aside, in a fight: nothing changes until it ends, then the step aside without the way back first", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    setStyle(c, MKB)
    local c2, PE2 = relog(c, false, { setup = function(cl) cl.world.inCombat = true end })
    c2:advance(0.1)
    eq(count(c2, "C_EditMode.SetActiveLayout"), 0, "a layout call in the fight")
    c2:leaveCombat()
    c2:advance(0.1)
    check(PE2:SteppedAside(), "not stepped aside after the fight")
    eq(count(c2, "C_EditMode.SetActiveLayout"), 0, "the way back ran before the step aside")
    eq(c2.world.layouts.activeLayout, indexOf(c2, "Mine"), "the player's layout")
    eq(PE2.charDB.ctrlAside, true, "the state mark")
    c2:assertClean()
end)

test("step aside: the step back starts Controller layout as a login does: a refused switch-on leaves the saved switch On", function()
    -- Saved On, never switched on for this character, a login without the Gamepad UI (blocked).
    local c, PE = T.new({ gamepadUI = false, saved = { enabled = { ctrlLayout = true, chat = true },
        options = { ctrlLayout = { b24StepAside = 1 } } }, setup = function(cl)
        cl.world.layouts = { layouts = { saved("Mine", 1, MKB) }, activeLayout = 4 }
    end })
    c:advance(0.1)
    check(PE:SteppedAside(), "not stepped aside")
    check(not PE:IsModuleEnabled("ctrlLayout"), "Controller layout ran without the Gamepad UI")
    c.world.editMode = true -- the switch-on is refused: Edit Mode is open
    setStyle(c, GAMEPAD)
    c:advance(0.5)
    check(not PE:SteppedAside(), "still stepped aside")
    eq(PE.db.enabled.ctrlLayout, true, "the saved switch")
    eq(c.world.layouts.activeLayout, 4, "the player's layout")
    check(PE:IsModuleEnabled("chat"), "chat did not start")
    c:assertClean()
end)

test("step aside: a normal switch-off after a step back forgets the remembered layout and the state mark", function()
    local c, PE = start({ saved("Mine", 1, MKB) }, 4, { row = true })
    setStyle(c, MKB)
    setStyle(c, GAMEPAD)
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    eq(c.world.layouts.activeLayout, indexOf(c, "Mine"), "the player's layout")
    eq(prev(PE), nil, "forgotten")
    eq(PE.charDB.ctrlAside, nil, "the state mark")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
