-- Rules for "Quiet red errors", "Smaller stun alert" and "No tooltips in fights" (Tweaks.lua, with the
-- stun alert's Edit Mode write in ControllerLayout.lua).
-- Sources: docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 6 and "Owner decisions" 1, 3, 4
-- (fight noise only: inventory full, quest log full and You are dead still show; stun alert at 70%).
-- Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local function start(keys, saved)
    local c, PE = T.new({ saved = saved })
    PE:SetDebug(true)
    for _, k in ipairs(keys or {}) do PE:SetModuleEnabled(k, true) end
    c:advance(0.1)
    return c, PE
end

local function debugLines(PE, key)
    local out = {}
    for _, line in ipairs(PE.db.debug.lines) do
        local text = line:match("^%S+ " .. key .. ": (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function has(list, part)
    for _, l in ipairs(list) do if l:find(part, 1, true) then return true end end
    return false
end

---------------------------------------------------------------------------
-- Quiet red errors
---------------------------------------------------------------------------

test("quiet hides fight noise and keeps inventory full, quest log full and You are dead", function()
    local c, PE = start({ "quietErrors" })
    local E = c.env
    c:uiError(E.LE_GAME_ERR_OUT_OF_RANGE, "Out of range.")
    c:uiError(E.LE_GAME_ERR_OUT_OF_ENERGY, "Not enough energy")
    c:uiError(E.LE_GAME_ERR_ABILITY_COOLDOWN, "Ability is not ready yet.")
    c:uiError(E.LE_GAME_ERR_GENERIC_NO_VALID_TARGETS, "No valid targets")
    eq(#c.errorsShown, 0, "fight noise showed")
    c:uiError(E.LE_GAME_ERR_INV_FULL, "Inventory is full.")
    c:uiError(E.LE_GAME_ERR_QUEST_LOG_FULL, "Your quest log is full.")
    c:uiError(E.LE_GAME_ERR_YOU_ARE_DEAD, "You are dead.")
    eq(#c.errorsShown, 3, "messages that matter must show")
    -- The three type names the Forever source does not name are skipped and logged.
    local on
    for _, l in ipairs(debugLines(PE, "quietErrors")) do
        if not on and l:sub(1, 4) == "on: " then on = l end
    end
    check(on and on:find("13 message kinds hidden, 3 not on this client (BADATTACKFACING, BADATTACKPOS, GENERIC_NO_TARGET)", 1, true),
        "the on line is wrong: " .. tostring(on))
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("quiet Off: every message shows, and the types are put back exactly as they were", function()
    local c, PE = start({})
    local E = c.env
    -- A type that was already hidden stays hidden after On and Off.
    E.UIErrorsFrame:SetMessageTypeEnabled(E.LE_GAME_ERR_ITEM_COOLDOWN, false)
    local before = {}
    for k, v in pairs(E.BLACK_LISTED_MESSAGE_TYPES) do before[k] = v end
    c:uiError(E.LE_GAME_ERR_OUT_OF_RANGE, "Out of range.")
    eq(#c.errorsShown, 1, "Off: shown")
    PE:SetModuleEnabled("quietErrors", true)
    c:uiError(E.LE_GAME_ERR_OUT_OF_RANGE, "Out of range.")
    eq(#c.errorsShown, 1, "On: hidden")
    PE:SetModuleEnabled("quietErrors", false)
    c:uiError(E.LE_GAME_ERR_OUT_OF_RANGE, "Out of range.")
    c:uiError(E.LE_GAME_ERR_OUT_OF_ENERGY, "Not enough energy")
    eq(#c.errorsShown, 3, "Off again: shown")
    local after = {}
    for k, v in pairs(E.BLACK_LISTED_MESSAGE_TYPES) do if v then after[k] = v end end
    local was = {}
    for k, v in pairs(before) do if v then was[k] = v end end
    eq(after, was, "the game's table is as it was (the hidden ITEM_COOLDOWN and the Camelot entry stay)")
    local writes = 0
    for _, call in ipairs(c.calls) do
        if call.name == "UIErrorsFrame:SetMessageTypeEnabled" and call.args[1] == E.LE_GAME_ERR_ITEM_COOLDOWN then writes = writes + 1 end
    end
    eq(writes, 1, "an already-hidden type was written (only the test's own hide may be there)")
    check(has(debugLines(PE, "quietErrors"), "off: put back 12"), "no off line")
    c:assertClean()
end)

test("quiet Off from the start: nothing is touched", function()
    local c = start({})
    local calls = 0
    for _, call in ipairs(c.calls) do
        if call.name == "UIErrorsFrame:SetMessageTypeEnabled" then calls = calls + 1 end
    end
    eq(calls, 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Smaller stun alert
---------------------------------------------------------------------------

local OWN = "Forgot Shards -PE"

-- A client with the Screen layout switched on (our own layout made), the stun switch as given.
local function layoutClient(stun, setup)
    local saved = { enabled = stun and { smallStun = true } or {}, options = { ctrlLayout = { slim = 1 } } }
    local c, PE = T.new({ gamepadUI = true, saved = saved, setup = function(c2)
        c2.world.layouts = { layouts = {}, activeLayout = 3 }
        c2.world.playerName, c2.world.playerSurname = "Forgot", "Shards"
        if setup then setup(c2) end
    end })
    PE:SetDebug(true)
    return c, PE
end

local function ours(c)
    for _, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == OWN then return l end
    end
end

-- The Size of the stun alert in our layout (system 28, setting 0), or nil.
local function stunSize(c)
    local l = ours(c)
    for _, entry in ipairs(l and l.systems or {}) do
        if entry.system == 28 then
            for _, s in ipairs(entry.settings or {}) do
                if s.setting == 0 then return s.value end
            end
        end
    end
end

local function reloadAsked(PE)
    local n = 0
    for _, r in ipairs(PE.reloadReasons) do
        if r.reason:find("layout", 1, true) then n = n + 1 end
    end
    return n
end

test("small stun writes 70 once: out of a fight, Edit Mode closed, one reload asked", function()
    local c, PE = layoutClient(false)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    eq(stunSize(c), 5, "the layout starts at the game's 100%")
    PE:GetModule("ctrlLayout"):CancelReload()
    PE:SetModuleEnabled("smallStun", true)
    c:advance(0.1)
    eq(stunSize(c), 2, "70% is step 2 of the slider")
    eq(reloadAsked(PE), 1, "one reload asked")
    eq(PE.db.options.ctrlLayout.locWrote, 1)
    -- A second switch-on tick or a repeat writes nothing more.
    local saves = 0
    for _, call in ipairs(c.calls) do if call.name == "C_EditMode.SaveLayouts" then saves = saves + 1 end end
    PE:GetModule("ctrlLayout"):StunChanged()
    c:advance(0.1)
    local saves2 = 0
    for _, call in ipairs(c.calls) do if call.name == "C_EditMode.SaveLayouts" then saves2 = saves2 + 1 end end
    eq(saves2, saves, "nothing written the second time")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("small stun waits for the fight to end and for Edit Mode to close", function()
    local c, PE = layoutClient(false)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    PE:GetModule("ctrlLayout"):CancelReload()
    c:enterCombat()
    PE:SetModuleEnabled("smallStun", true)
    c:advance(0.1)
    eq(stunSize(c), 5, "written in a fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(stunSize(c), 2, "written when the fight ended")
    -- Edit Mode open: the Off write waits until it is closed.
    PE:GetModule("ctrlLayout"):CancelReload()
    c.world.editMode = true
    PE:SetModuleEnabled("smallStun", false)
    c:advance(0.1)
    eq(stunSize(c), 2, "put back while Edit Mode was open")
    c.world.editMode = false
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.5)
    eq(stunSize(c), 5, "put back once Edit Mode closed")
    eq(PE.db.options.ctrlLayout.locWrote, nil)
    eq(PE.db.options.ctrlLayout.locBefore, nil)
    c:assertClean()
end)

test("small stun saved On: the layout is built with it, and a login writes nothing more", function()
    local c, PE = layoutClient(true)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    eq(stunSize(c), 2)
    local plan = PE.LayoutPlan.Pieces({})
    local found
    for _, p in ipairs(plan) do if p.system == "LossOfControl" then found = p end end
    check(found ~= nil, "no LossOfControl piece")
    eq(found.settings, { Size = 2 })
    eq(found.anchor, nil, "no spot, only the size")
    eq(PE.db.options.ctrlLayout.locWrote, 1)
    c:assertClean()
end)

test("small stun without the Screen layout: nothing written, the card points to Edit Mode", function()
    local c, PE = layoutClient(false)
    PE:SetModuleEnabled("smallStun", true)
    c:advance(0.1)
    eq(ours(c), nil, "no layout was made")
    eq(PE.db.options.ctrlLayout.locWrote, nil)
    eq(PE:GetModule("smallStun"):status(), "Uses your Screen layout. Without it: Edit Mode, Loss of Control, Size.")
    -- With the Screen layout on, the line is gone.
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    eq(PE:GetModule("smallStun"):status(), nil)
    eq(stunSize(c), 2)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("small stun Off puts back only the size: a box the player moved keeps its spot", function()
    local c, PE = layoutClient(false)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    PE:SetModuleEnabled("smallStun", true)
    c:advance(0.1)
    eq(stunSize(c), 2)
    local entry
    for _, e in ipairs(ours(c).systems) do if e.system == 28 then entry = e end end
    entry.anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 40, offsetY = 41 }
    PE:SetModuleEnabled("smallStun", false)
    c:advance(0.1)
    eq(stunSize(c), 5)
    for _, e in ipairs(ours(c).systems) do if e.system == 28 then entry = e end end
    eq(entry.anchorInfo.offsetX, 40, "the spot was put back")
    -- Nothing kept (locBefore nil) while the record says 70%: size 5.
    PE:SetModuleEnabled("smallStun", true)
    c:advance(0.1)
    eq(stunSize(c), 2)
    PE.db.options.ctrlLayout.locBefore = nil
    PE:SetModuleEnabled("smallStun", false)
    c:advance(0.1)
    eq(stunSize(c), 5)
    c:assertClean()
end)

test("small stun On then Off before the write runs: no save, no reload", function()
    local c, PE = layoutClient(false)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    PE:GetModule("ctrlLayout"):CancelReload()
    local function saves()
        local n = 0
        for _, call in ipairs(c.calls) do if call.name == "C_EditMode.SaveLayouts" then n = n + 1 end end
        return n
    end
    local before = saves()
    c:enterCombat()
    PE:SetModuleEnabled("smallStun", true)
    PE:SetModuleEnabled("smallStun", false)
    c:leaveCombat()
    c:advance(0.1)
    eq(saves(), before, "saved for nothing")
    eq(reloadAsked(PE), 0, "a reload was asked for nothing")
    eq(stunSize(c), 5)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- No tooltips in fights
---------------------------------------------------------------------------

local function hoverTip(c, text)
    c.env.GameTooltip:SetOwner(c.env.UIParent, "ANCHOR_RIGHT")
    c.env.GameTooltip:SetText(text or "tip")
    c.env.GameTooltip:Show()
end

test("no tips in a fight: shown in combat is closed, out of combat it stays", function()
    local c, PE = start({ "noFightTips" })
    hoverTip(c)
    check(c.env.GameTooltip:IsShown(), "closed out of a fight")
    c.env.GameTooltip:Hide()
    c:enterCombat()
    hoverTip(c)
    check(not c.env.GameTooltip:IsShown(), "stayed open in a fight")
    c:leaveCombat()
    c:advance(0.1)
    check(has(debugLines(PE, "noFightTips"), "1 tooltips closed in that fight"), "no count line")
    hoverTip(c)
    check(c.env.GameTooltip:IsShown(), "closed after the fight")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("no tips in a fight: a tooltip that is open when the fight starts is closed", function()
    local c = start({ "noFightTips" })
    hoverTip(c)
    check(c.env.GameTooltip:IsShown())
    c:enterCombat()
    check(not c.env.GameTooltip:IsShown(), "still open when the fight began")
    c:assertClean()
end)

test("no tips in a fight: the row Off hides nothing, and the hook is placed once", function()
    local c, PE = start({})
    c:enterCombat()
    hoverTip(c)
    check(c.env.GameTooltip:IsShown(), "hidden while the row was never On")
    c:leaveCombat()
    c.env.GameTooltip:Hide()
    PE:SetModuleEnabled("noFightTips", true)
    PE:SetModuleEnabled("noFightTips", false)
    PE:SetModuleEnabled("noFightTips", true)
    local hooks = c._state(c.env.GameTooltip).hooks.OnShow or {}
    eq(#hooks, 1, "one hook")
    PE:SetModuleEnabled("noFightTips", false)
    c:enterCombat()
    hoverTip(c)
    check(c.env.GameTooltip:IsShown(), "the hook acted while Off")
    eq(#PE.errors, 0)
    c:assertClean()
end)
return { known = KNOWN_FAILURES }
