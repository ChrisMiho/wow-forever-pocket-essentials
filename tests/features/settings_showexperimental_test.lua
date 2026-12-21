-- 0.30.4 (spec 2026-12-21-0.30.4-experimental-switch-and-fight-picks.md §1): the General tab's
-- "Show experimental features" row. Off (the default): experimental cards, rows, Small tweaks lines
-- and their headings are not drawn, except one that is On now. On: everything as in 0.30.3. The
-- row only decides what is drawn. Fresh client per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local SECTION = "Experimental"
local SECTION_LINE = "New, and not yet proven on the handheld. Off until you switch them on."
local TAG = "   |cffff9a33Experimental|r"
local HINT = "Nothing here yet. Switch on Show experimental features on the General tab to see more."
local ROW = "Show experimental features"
local HELP = "Shows the features that are not yet proven on the handheld. A feature you already switched on always shows."
local ON_OFF = { { value = 0, label = "Off" }, { value = 1, label = "On" } }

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

local function shownTexts(c)
    local out = {}
    walkAll(c, settingsPanel(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.text and st.text ~= "" and r:IsVisible() then
                local _, _, top = c._rect(r)
                out[#out + 1] = { text = st.text, top = top }
            end
        end
    end)
    return out
end

local function count(c, text)
    local n = 0
    for _, t in ipairs(shownTexts(c)) do if t.text == text then n = n + 1 end end
    return n
end

local function topOf(c, text)
    for _, t in ipairs(shownTexts(c)) do if t.text == text then return t.top end end
end

-- A shown button labelled `label`, nearest the line `near` (top to top).
local function buttonNear(c, label, near)
    local nearTop = topOf(c, near)
    local found, best
    walkAll(c, settingsPanel(c), function(w)
        if w.GetLabel and w:IsVisible() and w:GetLabel() == label then
            local _, _, top = c._rect(w)
            local d = math.abs(top - (nearTop or 0))
            if not best or d < best then found, best = w, d end
        end
    end)
    return found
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

local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end

-- A tab with a proven card (with one experimental row), an experimental card, a proven tweak and
-- an experimental tweak. `on`: the keys switched on before loading; `opts`: saved row values.
local function standIns(on, opts)
    local enabled = {}
    for _, k in ipairs(on or {}) do enabled[k] = true end
    local c, PE = T.new({ saved = { setup = "skipped", enabled = enabled, options = opts } })
    local t = tabById(PE, "gameFixes")
    t.features = { "pA", "eA" }
    t.tweaks = { "tP", "tE" }
    addModule(PE, { key = "pA", label = "Proven A", defaults = { r1 = 0, e1 = 0 }, options = {
        { key = "r1", label = "Row one", choices = ON_OFF, always = true },
        { key = "e1", label = "Trial row", choices = ON_OFF, experimental = true, always = true },
    } })
    addModule(PE, { key = "eA", label = "Trial A", experimental = true })
    addModule(PE, { key = "tP", label = "Proven tweak", tweak = true })
    addModule(PE, { key = "tE", label = "Trial tweak", tweak = true, experimental = true })
    return c, PE
end

test("show experimental: Off by default hides experimental cards, rows, tweak lines and headings", function()
    local c, PE = standIns()
    eq(PE.db.ui.showExperimental, nil)
    eq(PE:ShowsExperimental(), false)
    open(c, PE, "gameFixes")
    check(topOf(c, "Proven A"), "the proven card is missing")
    check(topOf(c, "Row one"), "the proven row is missing")
    check(topOf(c, "Proven tweak"), "the proven tweak is missing")
    eq(count(c, "Trial A" .. TAG), 0, "the experimental card is drawn")
    eq(count(c, "Trial row"), 0, "the experimental row is drawn")
    eq(count(c, "Trial tweak"), 0, "the experimental tweak is drawn")
    eq(count(c, SECTION), 0, "an Experimental heading is drawn")
    eq(count(c, SECTION_LINE), 0, "the section line is drawn")
    eq(count(c, "Small tweaks"), 1)
    eq(count(c, HINT), 0, "the hint on a tab with proven cards")
    c:assertClean()
end)

test("show experimental: an experimental one that is On now stays drawn with its tag", function()
    local c, PE = standIns({ "eA", "tE" }, { pA = { e1 = 1 } })
    open(c, PE, "gameFixes")
    check(topOf(c, "Trial A" .. TAG), "the enabled experimental card is not drawn with its tag")
    check(topOf(c, "Trial tweak"), "the enabled experimental tweak is not drawn")
    check(topOf(c, "|cffff9a33Experimental.|r A stand-in for the test."), "the tweak's tag is missing")
    check(topOf(c, "Trial row"), "the experimental row with a value other than Off is not drawn")
    check(topOf(c, "|cffff9a33Experimental.|r"), "the row's tag is missing")
    eq(count(c, SECTION), 2, "the section title and the heading in the card")
    eq(count(c, SECTION_LINE), 1)
    -- Off and reopening hides each one; the saved settings say what the player chose.
    PE:SetModuleEnabled("eA", false)
    PE:SetModuleEnabled("tE", false)
    PE:GetModule("pA").opts.e1 = 0
    open(c, PE, "gameFixes")
    eq(count(c, "Trial A" .. TAG), 0)
    eq(count(c, "Trial tweak"), 0)
    eq(count(c, "Trial row"), 0)
    eq(count(c, SECTION), 0)
    c:assertClean()
end)

test("show experimental: the General tab row saves the choice; On draws everything as before", function()
    local c, PE = standIns()
    open(c, PE, "general")
    check(topOf(c, ROW), "no Show experimental features row on the General tab")
    check(topOf(c, HELP), "the help line is missing")
    local before = { enabled = copy(PE.db.enabled), options = copy(PE.db.options) }
    c:click(buttonNear(c, "On", ROW))
    c:advance(0.2)
    eq(PE.db.ui.showExperimental, 1)
    open(c, PE, "gameFixes")
    check(topOf(c, "Trial A" .. TAG), "the experimental card is not drawn while On")
    check(topOf(c, "Trial row"), "the experimental row is not drawn while On")
    check(topOf(c, "Trial tweak"), "the experimental tweak is not drawn while On")
    eq(count(c, SECTION), 2)
    eq(count(c, SECTION_LINE), 1)
    eq(count(c, "Small tweaks"), 2)
    -- Nothing switched on or off, no row value changed.
    eq(PE.db.enabled, before.enabled)
    eq(PE.db.options, before.options)
    open(c, PE, "general")
    c:click(buttonNear(c, "Off", ROW))
    c:advance(0.2)
    eq(PE.db.ui.showExperimental, 0)
    eq(PE.db.enabled, before.enabled)
    eq(PE.db.options, before.options)
    open(c, PE, "gameFixes")
    eq(count(c, "Trial A" .. TAG), 0)
    c:assertClean()
end)

test("show experimental: the row is not on any feature tab or in the setup guide", function()
    local c, PE = T.new({})
    for _, t in ipairs(PE.SETTINGS_TABS) do
        if t.id ~= "general" then
            open(c, PE, t.id)
            eq(count(c, ROW), 0, t.id)
        end
    end
    local setup = io.open(T.addonDir .. "/Setup.lua"):read("*a")
    check(not setup:find(ROW, 1, true) and not setup:find("showExperimental", 1, true), "the setup guide has the row")
    c:assertClean()
end)

test("show experimental: a tab with only experimental features shows the hint", function()
    local c, PE = T.new({})
    -- The real Social tab: every line is experimental, none on.
    open(c, PE, "social")
    check(topOf(c, HINT), "no hint on the Social tab")
    eq(count(c, SECTION), 0)
    eq(count(c, "Small tweaks"), 0)
    eq(count(c, "This part of the addon did not load. See Settings, Help tab."), 0)
    -- One switched on: drawn, no hint.
    local key = tabById(PE, "social").tweaks[1]
    PE:SetModuleEnabled(key, true)
    open(c, PE, "social")
    eq(count(c, HINT), 0, "the hint with a feature on")
    check(topOf(c, PE:GetModule(key).label), "the switched-on line is not drawn")
    eq(count(c, SECTION), 1)
    -- With the row On: the whole tab, no hint.
    PE.db.ui.showExperimental = 1
    PE:SetModuleEnabled(key, false)
    open(c, PE, "social")
    eq(count(c, HINT), 0)
    for _, k in ipairs(tabById(PE, "social").tweaks) do
        check(topOf(c, PE:GetModule(k).label), k .. " is not drawn while On")
    end
    c:assertClean()
end)

test("show experimental: On now for rows of each kind", function()
    local c, PE = T.new({})
    PE:OpenSettings("quests")
    c:advance(0.2)
    local list = PE:NewListDrawer({ child = c.env.CreateFrame("Frame", nil, c.env.UIParent), navList = {} })
    local got = 1
    local mod = { key = "standIn", defaults = { b = false }, opts = { a = 0, b = true, n = 5, m = 3 }, options = {
        { key = "a", choices = ON_OFF, experimental = true },                       -- Off: hidden
        { key = "b", choices = { { value = true, label = "Yes" }, { value = false, label = "No" } },
          experimental = true },                                                    -- not its default: shown
        { label = "g", choices = ON_OFF, get = function() return got end, set = function() end,
          experimental = true },                                                    -- get says On: shown
        { key = "n", number = { min = 0, max = 10, default = 5 }, experimental = true }, -- default: hidden
        { key = "m", number = { min = 0, max = 10, default = 5 }, experimental = true }, -- not default: shown
        { label = "s", stepper = function() return { text = "x" } end, experimental = true }, -- no value: hidden
        { key = "p", choices = ON_OFF },                                            -- proven: always
    } }
    local function names(rows)
        local out = {}
        for i, r in ipairs(rows) do out[i] = r.key or r.label end
        return out
    end
    eq(names(list:OptionList(mod, { onlyAlways = false })), { "p", "b", "g", "m" })
    got = 0
    eq(names(list:OptionList(mod, { onlyAlways = false })), { "p", "b", "m" })
    -- The setup guide and an experimental module's own card are not filtered.
    eq(#list:OptionList(mod, { onlyAlways = false, setup = true }), 7)
    mod.experimental = true
    eq(#list:OptionList(mod, { onlyAlways = false }), 7)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
