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
    eq(PE:GetModule("smallStun"):status(), "Works only with Screen layout on. Without it, use the game's Edit Mode: Loss of Control, Size.")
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

---------------------------------------------------------------------------
-- Reading text size (0.30.0, spec §7): a noSwitch module "readText" with one stepper row.
---------------------------------------------------------------------------

local READ_NAMES = { "QuestFont", "QuestFontNormalSmall", "MailTextFontNormal" }

local function readStart(size, extra)
    local readText = { size = size }
    for k, v in pairs(extra or {}) do readText[k] = v end
    local c, PE = T.new({ saved = { options = { readText = readText } } })
    PE:SetDebug(true)
    c:advance(0.1)
    return c, PE
end

local function fontOf(c, name)
    local f = c._state(c.env[name]).font
    return f and f[1], f and f[2], f and f[3]
end

-- Every game font object's current { file, size, flags }, to prove no other one is written.
local function allFonts(c)
    local out = {}
    for name, v in pairs(c.env) do
        if type(name) == "string" and type(v) == "table" and c._isWidget(v) and c._state(v).type == "Font" then
            local f = c._state(v).font
            out[name] = f and (f[1] .. "|" .. f[2] .. "|" .. tostring(f[3])) or "none"
        end
    end
    return out
end

local function sameExcept(a, b, names)
    local skip = {}
    for _, n in ipairs(names) do skip[n] = true end
    for k, v in pairs(a) do if not skip[k] and b[k] ~= v then return false, k end end
    for k in pairs(b) do if not skip[k] and a[k] == nil then return false, k end end
    return true
end

local function readRow(PE)
    local mod = PE:GetModule("readText")
    check(mod ~= nil, "module readText is missing")
    for _, opt in ipairs(mod.options or {}) do
        if opt.label == "Reading text size" then return mod, opt end
    end
    check(false, "row 'Reading text size' is missing")
end

local function pressUp(PE) local mod, opt = readRow(PE) opt.stepper(mod).up() end
local function pressDown(PE) local mod, opt = readRow(PE) opt.stepper(mod).down() end
local function stepText(PE) local mod, opt = readRow(PE) return opt.stepper(mod).text end

test("reading text: Normal changes nothing and writes no font", function()
    local c, PE = readStart(nil)
    local before = allFonts(c)
    c:advance(1)
    eq(select(2, fontOf(c, "QuestFont")), 13)
    check(sameExcept(before, allFonts(c), {}), "a font was written at Normal")
    eq(stepText(PE), "Normal")
    eq(PE.db.options.readText.readTextWas, nil, "originals saved without a change")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: each step sets size x k rounded, with the debug line, and nothing else is touched", function()
    local c, PE = readStart(nil)
    local before = allFonts(c)
    local want = { { 115, 15, 13, 16 }, { 130, 17, 14, 18 }, { 150, 20, 17, 21 } }
    for _, w in ipairs(want) do
        pressUp(PE)
        eq(select(2, fontOf(c, "QuestFont")), w[2], "QuestFont at " .. w[1])
        eq(select(2, fontOf(c, "QuestFontNormalSmall")), w[3], "small at " .. w[1])
        eq(select(2, fontOf(c, "MailTextFontNormal")), w[4], "mail at " .. w[1])
    end
    eq(stepText(PE), "Largest")
    eq(PE.db.options.readText.size, 150)
    check(sameExcept(before, allFonts(c), READ_NAMES), "another font object was written")
    check(has(debugLines(PE, "readText"), "QuestFont 13 -> 15"), "no 13 -> 15 line")
    check(has(debugLines(PE, "readText"), "QuestFont 13 -> 20"), "no 13 -> 20 line")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: the originals are saved once, before the first change", function()
    local c, PE = readStart(nil)
    pressUp(PE)
    pressUp(PE)
    local was = PE.db.options.readText.readTextWas
    check(type(was) == "table", "no saved originals")
    eq(was.QuestFont[2], 13, "the saved size is the game's, not a changed one")
    eq(was.QuestFont[1], "Fonts\\FRIZQT__.TTF")
    eq(was.MailTextFontNormal[2], 14)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: Normal puts the saved fonts back and clears them", function()
    local c, PE = readStart(nil)
    local before = allFonts(c)
    pressUp(PE)
    pressUp(PE)
    pressDown(PE)
    pressDown(PE)
    check(sameExcept(before, allFonts(c), {}), "the fonts are not back")
    eq(PE.db.options.readText.readTextWas, nil, "the saved originals stay")
    eq(stepText(PE), "Normal")
    local mod, opt = readRow(PE)
    check(opt.stepper(mod).downDim == true, "the lower end is not dimmed at Normal")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: applied at login when not Normal", function()
    local c, PE = T.new({ saved = { debug = { on = true, lines = {}, next = 1 }, options = { readText = { size = 130 } } } })
    c:advance(0.1)
    eq(select(2, fontOf(c, "QuestFont")), 17)
    eq(select(2, fontOf(c, "MailTextFontNormal")), 18)
    check(has(debugLines(PE, "readText"), "QuestFont 13 -> 17"), "no login line")
    eq(PE.db.options.readText.readTextWas.QuestFont[2], 13)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: Normal in a later session restores from the saved originals", function()
    -- The game's fonts were changed before this session's login apply could see them (as a reload
    -- without ours would leave them): the saved table is all that is left of the originals.
    local c, PE = T.new({ saved = { options = { readText = { size = 100,
            readTextWas = { QuestFont = { "Fonts\\X.TTF", 11, "OUTLINE" } } } } }, setup = function(c)
        c._state(c.env.QuestFont).font = { "Fonts\\X.TTF", 22, "OUTLINE" }
    end })
    PE:SetDebug(true)
    c:advance(0.1)
    local _, size, flags = fontOf(c, "QuestFont")
    eq(size, 11, "restored from the saved table")
    eq(flags, "OUTLINE")
    eq(PE.db.options.readText.readTextWas, nil)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: a bad saved original is never written", function()
    for _, bad in ipairs({ { 1, 11, "" }, { "Fonts\\X.TTF", -3, "" }, { "Fonts\\X.TTF", "big", "" },
            { "Fonts\\X.TTF", 11, 5 }, "text" }) do
        local c, PE = T.new({ saved = { options = { readText = { size = 100, readTextWas = { QuestFont = bad } } } },
            setup = function(c) c._state(c.env.QuestFont).font = { "Fonts\\Y.TTF", 22, "" } end })
        PE:SetDebug(true)
        c:advance(0.1)
        local file, size = fontOf(c, "QuestFont")
        eq(file, "Fonts\\Y.TTF")
        eq(size, 22, "a bad saved original was written")
        eq(PE.db.options.readText.readTextWas, nil)
        eq(#PE.errors, 0)
        c:assertClean()
    end
end)

test("reading text: a font that is missing, user-scaled or hidden is skipped, the rest are set", function()
    local c, PE = T.new({ saved = { debug = { on = true, lines = {}, next = 1 }, options = { readText = { size = 130 } } }, setup = function(c)
        c.world.fontUserScaled["QuestFontNormalSmall"] = true
        rawset(c.env, "MailTextFontNormal", nil)
    end })
    c:advance(0.1)
    eq(select(2, fontOf(c, "QuestFont")), 17)
    eq(select(2, fontOf(c, "QuestFontNormalSmall")), 11, "a user-scaled font was written")
    check(has(debugLines(PE, "readText"), "QuestFontNormalSmall skipped"), "no skip line for the scaled font")
    check(has(debugLines(PE, "readText"), "MailTextFontNormal skipped"), "no skip line for the missing font")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: a hidden or odd answer from GetFont skips that font", function()
    local c, PE = T.new({ saved = { debug = { on = true, lines = {}, next = 1 }, options = { readText = { size = 130 } } }, setup = function(c)
        c._state(c.env.QuestFont).font = { c:secret("Fonts\\S.TTF"), c:secret(13), "" }
        c._state(c.env.QuestFontNormalSmall).font = { "Fonts\\S.TTF", 0, "" }
        c._state(c.env.MailTextFontNormal).font = { "Fonts\\S.TTF", 14, c:secret("OUTLINE") }
    end })
    c:advance(0.1)
    eq(select(2, fontOf(c, "QuestFontNormalSmall")), 0, "written with a bad size")
    check(has(debugLines(PE, "readText"), "QuestFont skipped"), "no skip line")
    eq(PE.db.options.readText.readTextWas, nil, "originals saved from fonts that were skipped")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: in a fight the change waits and runs once at its end", function()
    local c, PE = readStart(nil)
    c:enterCombat()
    pressUp(PE)
    pressUp(PE)
    eq(select(2, fontOf(c, "QuestFont")), 13, "written in a fight")
    local mod, opt = readRow(PE)
    check(opt.value(mod) ~= nil, "the row does not say it waits")
    c:leaveCombat()
    c:advance(0.1)
    eq(select(2, fontOf(c, "QuestFont")), 17, "130 after the fight")
    eq(opt.value(mod), nil)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: a saved size that is not one of the four counts as Normal", function()
    for _, bad in ipairs({ 99, "big", -5, 1e9, true }) do
        local c, PE = readStart(bad)
        eq(select(2, fontOf(c, "QuestFont")), 13)
        eq(stepText(PE), "Normal")
        eq(#PE.errors, 0)
    end
end)

-- PRD rule 8 and the 0.30.0 changelog: every new row of the round is tagged Experimental. The card
-- has no switch, so the word sits on its title (Settings.lua FeatureCard reads mod.experimental).
test("test_reading_text_is_experimental", function()
    local c, PE = readStart(100)
    local mod = PE:GetModule("readText")
    eq(mod.experimental, true)
    PE.db.ui.showExperimental = 1 -- 0.30.4: drawn as in 0.30.3
    PE:OpenSettings("quests")
    c:advance(0.2)
    local found = false
    local seen = {}
    local function walk(w)
        if seen[w] then return end
        seen[w] = true
        local st = c._state(w)
        for _, r in ipairs(st.regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and rs.text and r:IsVisible()
                    and rs.text:find("Reading text   |cffff9a33Experimental|r", 1, true) then
                found = true
            end
        end
        for _, ch in ipairs(st.children) do walk(ch) end
        if st.scrollChild then walk(st.scrollChild) end
    end
    walk(rawget(c.env, "PocketEssentialsSettingsPanel"))
    check(found, "the Reading text card has no Experimental word on its title")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("reading text: the module has no switch and registers nothing", function()
    local c, PE = readStart(130)
    local mod = PE:GetModule("readText")
    check(mod.noSwitch == true, "has a switch")
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "Tweaks.lua" then for _ in pairs(rec.events) do n = n + 1 end end
    end
    eq(n, 0, "a Tweaks.lua frame holds events")
end)

return { known = KNOWN_FAILURES }
