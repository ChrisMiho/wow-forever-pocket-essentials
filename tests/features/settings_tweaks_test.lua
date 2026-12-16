-- 0.28.0 Task 1 (spec 2026-12-15-0.28.0-qol.md section 8, owner decision 1): the Combat tab and the
-- "Small tweaks" card (one compact row per module marked `tweak = true`). Fresh client per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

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
            if st.type == "FontString" and st.text and r:IsVisible() then out[#out + 1] = st.text end
        end
    end)
    return out
end

local function hasText(c, needle)
    for _, t in ipairs(shownTexts(c)) do
        if t:find(needle, 1, true) then return true end
    end
    return false
end

local function shownSwitches(c)
    local out = {}
    walkAll(c, settingsPanel(c), function(w)
        if w.peSwitchState and w.peKey and w:IsVisible() then out[#out + 1] = w end
    end)
    return out
end

local function tabById(PE, id)
    for _, t in ipairs(PE.SETTINGS_TABS) do if t.id == id then return t end end
end

-- A stand-in tweak module on the Quests tab (the real ones come in later tasks).
local function addTweak(PE, def)
    local tab = tabById(PE, "quests")
    tab.tweaks[#tab.tweaks + 1] = def.key
    def.tweak = true
    def.label = def.label or "Stand-in tweak"
    def.desc = def.desc or "A stand-in for the test."
    return PE:RegisterModule(def)
end

test("tabs in order: Combat sits after Screen layout and before Game fixes", function()
    local c, PE = T.new({})
    local labels = {}
    for i, t in ipairs(PE.SETTINGS_TABS) do labels[i] = t.label end
    eq(labels, { "Quests", "Bags", "Vendors", "Chat", "Screen layout", "Combat", "Game fixes", "General", "Help" })
    eq(tabById(PE, "combat").features, {})
    eq(tabById(PE, "combat").tweaks, { "spotTarget", "fadePlates", "noFightTips" })
    eq(tabById(PE, "quests").tweaks, { "questMarks", "xpPreview" })
    eq(tabById(PE, "gameFixes").tweaks, { "quietErrors", "smallStun", "queueAlert" })
    c:assertClean()
end)

test("tweak keys with no module yet are skipped; every tab still opens", function()
    local c, PE = T.new({})
    for _, t in ipairs(PE.SETTINGS_TABS) do
        PE:OpenSettings(t.id)
        c:advance(0.2)
        local real = false
        for _, key in ipairs(t.tweaks or {}) do
            local mod = PE:GetModule(key)
            if mod and mod.tweak then real = true end
        end
        -- Tabs whose tweak modules exist (questMarks, spotTarget from 0.28.0 Task 7) do draw the card.
        if not real then check(not hasText(c, "Small tweaks"), t.id .. " drew a Small tweaks card with no tweak module") end
    end
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("tweak row is one line: label, Experimental at the start of the help line, one switch, under a Small tweaks heading", function()
    local c, PE = T.new({})
    addTweak(PE, { key = "tTest", experimental = true })
    addTweak(PE, { key = "tTest2", label = "Second stand-in", desc = "The second row." })
    PE:OpenSettings("quests")
    c:advance(0.2)
    check(hasText(c, "Small tweaks"), "no Small tweaks heading")
    -- Spec §8, "Experimental tag": the name keeps its width; the orange word starts the grey help line.
    local order = {}
    for i, t in ipairs(shownTexts(c)) do order[t] = order[t] or i end
    check(order["Stand-in tweak"], "no plain label")
    check(not hasText(c, "Stand-in tweak   "), "the Experimental word is on the name")
    check(order["|cffff9a33Experimental.|r A stand-in for the test."], "the help line does not start with the Experimental word")
    -- A row that is not experimental has no word.
    check(order["Second stand-in"] and order["The second row."], "the second row is missing")
    local mine, other = {}, {}
    for _, sw in ipairs(shownSwitches(c)) do
        if sw.peKey == "tTest" then mine[#mine + 1] = sw end
        if sw.peKey == "tTest2" then other[#other + 1] = sw end
    end
    eq(#mine, 1, "the row should have exactly one switch")
    eq(#other, 1, "the second row should have exactly one switch")
    eq(mine[1].peSwitchState, "off")
    -- At the bottom: the heading is below the last full card's name, then the rows in list order.
    check(order["Quest arrow"] and order["Small tweaks"], "texts missing")
    check(order["Small tweaks"] > order["Quest arrow"], "the Small tweaks card is not below the full cards")
    check(order["Stand-in tweak"] > order["Small tweaks"], "the first row is not under the heading")
    check(order["Second stand-in"] > order["Stand-in tweak"], "the rows are not in list order")
    local _, _, top1 = c._rect(mine[1])
    local _, _, top2 = c._rect(other[1])
    check(top2 < top1, "the second row's switch is not below the first one's")
    -- The switch works: On saves, the row shows On.
    c:click(mine[1])
    c:advance(0.2)
    check(PE:IsModuleSavedOn("tTest"), "the switch did not save On")
    c:assertClean()
end)

test("tweak row shows the amber failed line", function()
    local c, PE = T.new({ saved = { setup = "skipped", enabled = { tTest = true } } })
    addTweak(PE, { key = "tTest", experimental = true, OnEnable = function() error("tweak broke", 0) end })
    eq((PE:GetModuleState("tTest")), "failed")
    PE:OpenSettings("quests")
    c:advance(0.2)
    check(hasText(c, "Switched on, but it hit a problem. See Settings, Help tab."), "no amber failed line")
end)

test("tweak row shows the blocked reason", function()
    local c, PE = T.new({})
    addTweak(PE, { key = "tTest", blocked = function() return "Needs something first." end })
    PE:OpenSettings("quests")
    c:advance(0.2)
    check(hasText(c, "Needs something first."), "no blocked line")
end)

test("upgrade from 0.27.0: every new module key and option row reads Off, the old settings stay", function()
    -- A 0.27.0-shaped save: Menu background and the Chat picker On, debuffs Auto, none of the 0.28.0 keys.
    local c, PE = T.new({ saved = { setup = "skipped", enabled = { menuBg = true, chat = true },
        options = { chat = {}, ctrlLayout = { debuffMode = 0 } } } })
    for _, key in ipairs({ "questMarks", "xpPreview", "quietErrors", "smallStun", "queueAlert", "spotTarget",
            "fadePlates", "noFightTips" }) do
        check(not PE:IsModuleSavedOn(key), key .. " is saved on after an upgrade")
        check(not PE:IsModuleEnabled(key), key .. " is on after an upgrade")
    end
    check(PE:IsModuleSavedOn("menuBg"), "menuBg lost its saved On")
    check(PE:IsModuleEnabled("menuBg"), "menuBg is not running")
    check(PE:IsModuleSavedOn("chat"), "the Chat picker lost its saved On")
    -- The new option rows: Off (nil or 0 reads Off; only 1 is On), the chat background Off (nil).
    local chat = PE.db.options.chat
    for _, key in ipairs({ "c28Trace", "c28Fight", "c28Stuck", "c28AOnly", "c28Quick" }) do
        check(chat[key] ~= 1, "chat row " .. key .. " is On after an upgrade")
    end
    eq(chat.chatDark, nil, "the chat background is On after an upgrade")
    local layout = PE.db.options.ctrlLayout
    for _, key in ipairs({ "gameDebuffs", "lowTint", "rangeFade" }) do
        check(layout[key] ~= 1, "layout row " .. key .. " is On after an upgrade")
    end
    eq(layout.debuffMode, 0, "debuffs are no longer Auto")
    eq(PE.LayoutPlan.DebuffMode(layout), 0, "debuffs do not read Auto")
    for _, t in ipairs(PE.SETTINGS_TABS) do PE:OpenSettings(t.id) c:advance(0.2) end
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- Spec §8, "Debug log lines": the switch line in PE:SetModuleEnabled, and the Small tweaks card
-- once per tab per session.
test("debug lines: a switch says it moved in the settings; a Small tweaks card is logged once per tab", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    addTweak(PE, { key = "tTest", experimental = true })
    PE:SetModuleEnabled("tTest", true)
    PE:SetModuleEnabled("tTest", false)
    PE:OpenSettings("quests")
    c:advance(0.2)
    PE:OpenSettings("bags")
    c:advance(0.2)
    PE:OpenSettings("quests")
    c:advance(0.2)
    local seen = {}
    for _, line in ipairs(PE.db.debug.lines) do
        local text = line:match("^%S+ (.*)$")
        if text then seen[text] = (seen[text] or 0) + 1 end
    end
    eq(seen["tTest: switched on in the settings"], 1)
    eq(seen["tTest: switched off in the settings"], 1)
    local n = 0
    for text, count in pairs(seen) do
        if text:find("^settings: quests tweaks %d+ rows$") then n = n + count end
    end
    eq(n, 1, "the quests tweaks line is not logged exactly once")
    -- Nothing while the log is off.
    PE:SetDebug(false)
    local before = #PE.db.debug.lines
    PE:SetModuleEnabled("tTest", true)
    eq(#PE.db.debug.lines, before)
end)

-- 0.29.0 clean-up: the Combat tab names each of its rows once (as a tweak), so the tab's own list of
-- helper cards is empty (an empty list still keeps the tab's dot).
test("test_combat_tab_lists_each_row_once", function()
    local c, PE = T.new({})
    local combat = tabById(PE, "combat")
    eq(combat.features, {})
    local seen = {}
    for _, key in ipairs(combat.tweaks) do
        check(not seen[key], key .. " is listed twice")
        seen[key] = true
    end
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
