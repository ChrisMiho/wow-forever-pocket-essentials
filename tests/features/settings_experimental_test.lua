-- 0.30.1 (spec 2026-12-19-0.30.1-experimental-sections.md): on each feature tab the proven cards
-- first, then an "Experimental" section with the rest; inside a proven card its experimental rows
-- last, under an "Experimental" heading. Fresh client per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local SECTION = "Experimental"
local SECTION_LINE = "New, and not yet proven on the handheld. Off until you switch them on."
local TAG = "   |cffff9a33Experimental|r"
local ON_OFF = { { value = 0, label = "Off" }, { value = 1, label = "On" } }

-- 0.30.4: these tests are about the drawing with Show experimental features On (as in 0.30.3).
local function newAll(opts)
    local c, PE = T.new(opts)
    PE.db.ui.showExperimental = 1
    return c, PE
end

local function settingsPanel(c) return rawget(c.env, "PocketEssentialsSettingsPanel") end

local function walkAll(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walkAll(c, ch, fn, seen) end
    if st.scrollChild then walkAll(c, st.scrollChild, fn, seen) end
end

-- Every shown text of the settings window: { text, top } (a higher top is higher on the screen).
local function shownTexts(c)
    local out = {}
    walkAll(c, settingsPanel(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.text and st.text ~= "" and r:IsVisible() then
                local _, _, top = c._rect(r)
                out[#out + 1] = { text = st.text, top = top, region = r }
            end
        end
    end)
    return out
end

-- A label as drawn: the text itself, with a value after it ("label: text"), or with the orange tag
-- on a card's name.
local function matches(text, label)
    return text == label or text:sub(1, #label + 2) == label .. ": " or text == label .. TAG
end

-- The tops of every shown text that reads `label`, highest first.
local function topsOf(c, label)
    local out = {}
    for _, t in ipairs(shownTexts(c)) do
        if matches(t.text, label) then out[#out + 1] = t.top end
    end
    table.sort(out, function(a, b) return a > b end)
    return out
end

local function topOf(c, label) return topsOf(c, label)[1] end

-- Each label below the one before it. A label given as { label, n } is its n-th showing, from the top.
local function inOrder(c, labels, what)
    local last, lastName
    for _, item in ipairs(labels) do
        local label, n = item, 1
        if type(item) == "table" then label, n = item[1], item[2] end
        local top = topsOf(c, label)[n]
        check(top, (what or "") .. ": not drawn: " .. label .. " #" .. n)
        if last then check(top < last, (what or "") .. ": " .. label .. " is not below " .. lastName) end
        last, lastName = top, label .. " #" .. n
    end
end

local function count(c, text)
    local n = 0
    for _, t in ipairs(shownTexts(c)) do if t.text == text then n = n + 1 end end
    return n
end

local function tabById(PE, id)
    for _, t in ipairs(PE.SETTINGS_TABS) do if t.id == id then return t end end
end

local function addModule(PE, def)
    def.label = def.label or def.key
    def.desc = def.desc or "A stand-in for the test."
    return PE:RegisterModule(def)
end

local function open(c, PE, id)
    PE:OpenSettings(id)
    c:advance(0.2)
end

---------------------------------------------------------------------------
-- The section on a tab
---------------------------------------------------------------------------

test("test_tab_draws_proven_then_experimental_section", function()
    local c, PE = newAll({})
    local t = tabById(PE, "gameFixes")
    t.features = { "pA", "eA", "pB", "eB" }
    t.tweaks = { "tE", "tP" }
    addModule(PE, { key = "pA", label = "Proven A" })
    addModule(PE, { key = "eA", label = "Trial A", experimental = true })
    addModule(PE, { key = "pB", label = "Proven B" })
    addModule(PE, { key = "eB", label = "Trial B", experimental = true })
    addModule(PE, { key = "tE", label = "Trial tweak", tweak = true, experimental = true })
    addModule(PE, { key = "tP", label = "Proven tweak", tweak = true })
    open(c, PE, "gameFixes")
    inOrder(c, { "Fixes for the game's own interface", "Proven A", "Proven B", { "Small tweaks", 1 }, "Proven tweak",
        SECTION, SECTION_LINE, "Trial A", "Trial B", { "Small tweaks", 2 }, "Trial tweak" }, "game fixes")
    eq(count(c, SECTION), 1, "the section title shows more than once")
    eq(count(c, "Small tweaks"), 2)
    c:assertClean()
end)

test("test_all_experimental_tab_starts_with_the_section", function()
    local c, PE = newAll({ saved = { setup = "skipped", enabled = { eA = true } } })
    local t = tabById(PE, "combat")
    t.features = { "eA" }
    t.tweaks = { "tE" }
    -- An experimental card with an experimental row: no heading inside it (it sits in the section).
    addModule(PE, { key = "eA", label = "Trial A", experimental = true, options = {
        { key = "r1", label = "Row one", choices = ON_OFF },
        { key = "e1", label = "Trial row one", choices = ON_OFF, experimental = true },
    } })
    addModule(PE, { key = "tE", label = "Trial tweak", tweak = true, experimental = true })
    eq((PE:GetModuleState("eA")), "on")
    open(c, PE, "combat")
    inOrder(c, { SECTION, SECTION_LINE, "Trial A", "Row one", "Trial row one", "Small tweaks", "Trial tweak" }, "combat")
    eq(count(c, SECTION), 1, "a heading inside an experimental card")
    eq(count(c, "Small tweaks"), 1, "an empty proven Small tweaks card")
    check(#topsOf(c, "This part of the addon did not load. See Settings, Help tab.") == 0, "the did-not-load line shows")
    c:assertClean()
end)

test("test_tab_with_no_experimental_module_has_no_section", function()
    local c, PE = newAll({})
    local t = tabById(PE, "vendors")
    t.features = { "pA" }
    t.tweaks = { "tP" }
    addModule(PE, { key = "pA", label = "Proven A" })
    addModule(PE, { key = "tP", label = "Proven tweak", tweak = true })
    open(c, PE, "vendors")
    inOrder(c, { "Proven A", "Small tweaks", "Proven tweak" }, "vendors")
    eq(count(c, SECTION), 0)
    eq(count(c, SECTION_LINE), 0)
    eq(count(c, "Small tweaks"), 1)
    -- The real Bags tab: no experimental module.
    open(c, PE, "bags")
    eq(count(c, SECTION), 0)
    eq(count(c, SECTION_LINE), 0)
    c:assertClean()
end)

test("test_did_not_load_line_still_shows_with_nothing_drawn", function()
    local c, PE = newAll({})
    local t = tabById(PE, "vendors")
    t.features = { "missingOne" }
    t.tweaks = nil
    open(c, PE, "vendors")
    check(topOf(c, "This part of the addon did not load. See Settings, Help tab."), "no did-not-load line")
    eq(count(c, SECTION), 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The rows inside a card
---------------------------------------------------------------------------

local function drawer(c, PE)
    open(c, PE, "quests") -- the window's metrics and UI
    return PE:NewListDrawer({ child = c.env.CreateFrame("Frame", nil, c.env.UIParent), navList = {} })
end

local function keys(rows)
    local out = {}
    for i, r in ipairs(rows) do out[i] = r.key end
    return out
end

test("test_option_list_puts_experimental_rows_last", function()
    local c, PE = newAll({})
    local list = drawer(c, PE)
    local mod = { key = "standIn", options = {
        { key = "r1" }, { key = "e1", experimental = true }, { key = "r2" },
        { key = "e2", experimental = true }, { key = "r3" }, { key = "e3", experimental = false },
    } }
    local rows = list:OptionList(mod, { onlyAlways = false })
    eq(keys(rows), { "r1", "r2", "r3", "e3", "e1", "e2" })
    -- The same row tables, not copies.
    check(rows[1] == mod.options[1] and rows[5] == mod.options[2], "the rows are copies")
    -- The filters still apply first.
    eq(keys(list:OptionList(mod, { onlyAlways = false, only = { "e2", "r2" } })), { "r2", "e2" })
    -- A card with none: unchanged.
    local plain = { key = "plain", options = { { key = "a" }, { key = "b" }, { key = "c" } } }
    eq(keys(list:OptionList(plain, { onlyAlways = false })), { "a", "b", "c" })
    -- No heading row is added to the list.
    for _, r in ipairs(rows) do check(r.heading == nil, "a heading row in the list") end
    c:assertClean()
end)

-- The On button of a row: the one nearest the row's name, top to top.
local function onButtonOf(c, label)
    local labelTop = topOf(c, label)
    local found, best
    walkAll(c, settingsPanel(c), function(w)
        if w.GetLabel and w:IsVisible() and w:GetLabel() == "On" then
            local _, _, top = c._rect(w)
            local d = math.abs(top - labelTop)
            if not best or d < best then found, best = w, d end
        end
    end)
    return found
end

test("test_options_heading_before_first_experimental_row", function()
    local c, PE = newAll({ saved = { setup = "skipped", enabled = { pX = true, pY = true } } })
    local t = tabById(PE, "vendors")
    t.features = { "pX", "pY" }
    t.tweaks = nil
    addModule(PE, { key = "pX", label = "Proven X", options = {
        { key = "r1", label = "Row one", choices = ON_OFF },
        { key = "e1", label = "Trial row one", choices = ON_OFF, experimental = true },
        { key = "r2", label = "Row two", choices = ON_OFF },
        { key = "e2", label = "Trial row two", choices = ON_OFF, experimental = true },
    } })
    addModule(PE, { key = "pY", label = "Proven Y", options = {
        { key = "y1", label = "Plain row", choices = ON_OFF },
    } })
    open(c, PE, "vendors")
    inOrder(c, { "Proven X", "Row one", "Row two", SECTION, "Trial row one", "Trial row two", "Proven Y", "Plain row" },
        "card rows")
    eq(count(c, SECTION), 1, "the heading is not drawn exactly once")
    eq(count(c, SECTION_LINE), 0, "a section title on a tab with no experimental module")
    -- The controller: landing on the first experimental row brings the heading into view too.
    local first, second = onButtonOf(c, "Trial row one"), onButtonOf(c, "Trial row two")
    check(first and second and first.peScrollTop and second.peScrollTop, "no buttons on the experimental rows")
    check(first.peScrollBottom - first.peScrollTop > second.peScrollBottom - second.peScrollTop,
        "the first experimental row's scroll range does not take in the heading")
    -- Its On still saves the row.
    c:click(first)
    c:advance(0.2)
    eq(PE:GetModule("pX").opts.e1, 1)
    c:assertClean()
end)

test("test_options_no_heading_when_only_hidden_rows_are_experimental", function()
    local c, PE = newAll({})
    local t = tabById(PE, "vendors")
    t.features = { "pX" }
    t.tweaks = nil
    -- Off: only `always` rows show; the experimental row is not one of them.
    addModule(PE, { key = "pX", label = "Proven X", options = {
        { key = "r1", label = "Row one", choices = ON_OFF, always = true },
        { key = "e1", label = "Trial row one", choices = ON_OFF, experimental = true },
    } })
    open(c, PE, "vendors")
    check(topOf(c, "Row one"), "the always row is missing")
    eq(count(c, SECTION), 0, "a heading with no experimental row shown")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The real tabs
---------------------------------------------------------------------------

test("test_real_quests_tab_sections", function()
    local c, PE = newAll({})
    open(c, PE, "quests")
    inOrder(c, { "Quest icons", "Quest arrow", "Small tweaks", "Quest XP preview", SECTION, SECTION_LINE }, "quests")
    local section = topOf(c, SECTION)
    for _, label in ipairs({ "Reading text", "Auto turn-in", "Auto accept quests", "Quest mob marks" }) do
        local top = topOf(c, label)
        check(top and top < section, label .. " is not under the section")
    end
    inOrder(c, { SECTION, "Reading text", { "Small tweaks", 2 }, "Quest mob marks", "Auto turn-in", "Auto accept quests" },
        "quests section")
    c:assertClean()
end)

test("test_real_social_and_combat_start_with_the_section", function()
    local c, PE = newAll({})
    for _, id in ipairs({ "social" }) do
        open(c, PE, id)
        local section = topOf(c, SECTION)
        check(section, id .. ": no section title")
        eq(count(c, "Small tweaks"), 1, id)
        inOrder(c, { SECTION, SECTION_LINE, "Small tweaks" }, id)
        for _, key in ipairs(tabById(PE, id).tweaks) do
            local mod = PE:GetModule(key)
            local top = topOf(c, mod.label)
            check(top and top < section, id .. ": " .. mod.label .. " is not under the section")
        end
    end
    c:assertClean()
end)

-- 0.31.0 (§5): six rows left the Experimental section. On the Combat tab "No tooltips in fights"
-- is a proven Small tweaks row above the section and "Spot your target" stays under it; on the
-- Game fixes tab "Quiet red errors" and "Smaller stun alert" are above it and the queue alert
-- stays under it.
test("0.31.0: the promoted Small tweaks rows sit above the Experimental section", function()
    local c, PE = newAll({})
    for _, key in ipairs({ "noFightTips", "quietErrors", "smallStun" }) do
        eq(PE:GetModule(key).experimental, nil, key)
        eq(PE:GetModule(key).tweak, true, key)
    end
    for _, key in ipairs({ "spotTarget", "queueAlert", "questMarks", "questTurnIn", "questAccept" }) do
        eq(PE:GetModule(key).experimental, true, key)
    end
    open(c, PE, "combat")
    eq(count(c, "Small tweaks"), 2, "combat")
    inOrder(c, { "Small tweaks", "No tooltips in fights", SECTION, SECTION_LINE, { "Small tweaks", 2 }, "Spot your target" }, "combat")
    open(c, PE, "gameFixes")
    eq(count(c, "Small tweaks"), 2, "gameFixes")
    inOrder(c, { "Small tweaks", "Quiet red errors", "Smaller stun alert", SECTION, SECTION_LINE, { "Small tweaks", 2 },
        PE:GetModule("queueAlert").label }, "gameFixes")
    -- No promoted row says Experimental any more: not in its help line, not in its text.
    for _, key in ipairs({ "noFightTips", "quietErrors", "smallStun" }) do
        local mod = PE:GetModule(key)
        check(not (mod.desc or ""):lower():find("experimental", 1, true), key .. ": its text still says experimental")
    end
    for _, t in ipairs(shownTexts(c)) do
        if type(t.text) == "string" and t.text:find("Experimental.", 1, true) then
            check(not t.text:find("Hides red fight messages", 1, true) and not t.text:find("Shrinks the box", 1, true),
                "a promoted row's help line starts with Experimental: " .. t.text)
        end
    end
    c:assertClean()
end)

test("test_real_screen_layout_card_rows", function()
    -- The Gamepad UI on, no saved Edit Mode layouts, the layout on (as cleanup_test.lua).
    local c, PE = newAll({ gamepadUI = true, on = { "ctrlLayout" }, setup = function(cl)
        cl.world.layouts = { layouts = {}, activeLayout = 3 }
    end })
    local mod = PE:GetModule("ctrlLayout")
    open(c, PE, "controller")
    eq(count(c, SECTION), 0, "a heading while More settings is closed")
    local more
    for _, o in ipairs(mod.options) do if o.label == "More settings" then more = o end end
    PE:Safe("ctrlLayout", more.action, mod)
    PE:RefreshSettings()
    c:advance(0.2)
    eq(count(c, SECTION), 1, "the heading is not drawn exactly once")
    eq(count(c, SECTION_LINE), 0, "a section title on the Screen layout tab")
    inOrder(c, { "Slim bars", "More settings", "Names on the bars", "Ranged timer", "Controls reminder",
        "Pause without the Gamepad UI", SECTION, "Debuffs drawn by the game", "Low-health colour",
        "Fade teammates out of range", "Tap a teammate to target", "Show what you can dispel", "Class colours" }, "screen layout")
    -- The list itself: the experimental rows last, in their order.
    local list = PE:NewListDrawer({ child = c.env.CreateFrame("Frame", nil, c.env.UIParent), navList = {} })
    local rows = list:OptionList(mod, { onlyAlways = false })
    local tail = {}
    -- 0.30.6 (§3): Pet buffs, the fifth. 0.30.7 (§1): Buff icon size, the sixth. 0.31.0 (§5): Status
    -- icon size left the section and sits with the proven rows.
    -- 0.32.0 (§2, §3): Tap a teammate to target and Show what you can dispel, after the teammates' fade.
    -- 0.33.0 (§1): Ammo and shard count, after Class colours.
    for i = #rows - 8, #rows do tail[#tail + 1] = rows[i].key end
    eq(tail, { "gameDebuffs", "lowTint", "rangeFade", "teamTaps", "teamDispel", "classColour", "ammoCount", "petBuffs", "buffSize" })
    for i = 1, #rows - 9 do check(rows[i].experimental ~= true, "an experimental row before the last nine") end
    -- 0.30.8 (§2): under More settings, with the number control "- value +" from 100% to 250%.
    local status
    for i = 1, #rows - 6 do if rows[i].key == "statusSize" then status = rows[i] end end
    check(status, "Status icon size is not among the proven rows")
    eq(status.label, "Status icon size")
    eq(status.experimental, nil)
    eq(status.number, { min = 100, max = 250, step = 25, default = 150, suffix = "%", unit = "of normal" })
    local listed = false
    PE.LayoutPlan.moreOpen = false
    for _, o in ipairs(list:OptionList(mod, { onlyAlways = false })) do if o.key == "statusSize" then listed = true end end
    eq(listed, false, "shown with More settings closed")
    PE.LayoutPlan.moreOpen = true
    c:assertClean()
end)

test("test_debug_line_once_per_tab", function()
    local c, PE = newAll({})
    PE:SetDebug(true)
    open(c, PE, "quests")
    open(c, PE, "bags")
    open(c, PE, "quests")
    open(c, PE, "social")
    local seen = {}
    for _, line in ipairs(PE.db.debug.lines) do
        local text = line:match("^%S+ (.*)$")
        if text then seen[text] = (seen[text] or 0) + 1 end
    end
    eq(seen["settings: quests experimental 1 cards 3 tweak rows"], 1)
    eq(seen["settings: social experimental 0 cards 5 tweak rows"], 1)
    for text in pairs(seen) do
        check(not text:find("^settings: bags experimental"), "a line for a tab with no experimental module")
    end
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
