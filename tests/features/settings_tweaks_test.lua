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
    eq(labels, { "Quests", "Bags", "Vendors", "Chat", "Quick Menu", "Screen layout", "Combat", "Game fixes", "Social", "General",
        "Help" })
    eq(tabById(PE, "combat").features, {})
    eq(tabById(PE, "combat").tweaks, { "spotTarget", "fadePlates", "noFightTips" })
    eq(tabById(PE, "quests").tweaks, { "questMarks", "xpPreview", "questTurnIn", "questAccept" })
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
    -- At the bottom: the heading is below the last full card's name, then the rows.
    -- 0.30.1 (spec 2026-12-19-0.30.1-experimental-sections.md): the experimental row is in the
    -- Experimental section's own Small tweaks card, below the proven one.
    check(order["Quest arrow"] and order["Small tweaks"], "texts missing")
    check(order["Small tweaks"] > order["Quest arrow"], "the Small tweaks card is not below the full cards")
    check(order["Second stand-in"] > order["Small tweaks"], "the proven row is not under the heading")
    check(order["Stand-in tweak"] > order["Second stand-in"], "the experimental row is not below the proven one")
    local _, _, top1 = c._rect(mine[1])
    local _, _, top2 = c._rect(other[1])
    check(top1 < top2, "the experimental row's switch is not below the proven one's")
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

---------------------------------------------------------------------------
-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42.md §4, §5): the Quick Menu tab after Chat, the
-- Chat tab keeps the game's chat, the chat test rows on the Help tab.
---------------------------------------------------------------------------

-- The tab buttons of the settings window, by id.
local function tabButtons(c)
    local out = {}
    walkAll(c, settingsPanel(c), function(w) if w.peTabId then out[w.peTabId] = w end end)
    return out
end

-- 0.30.0 (spec 2026-12-17-0.30.0-automation-and-backlog.md, section 3): the Social tab makes eleven,
-- and they still fit; otherwise the social switches would have gone to the General tab.
test("test_eleven_tabs_fit_at_720p", function()
    local c0, PE0 = T.new({})
    local labels = {}
    for i, t in ipairs(PE0.SETTINGS_TABS) do labels[i] = t.label end
    eq(labels, { "Quests", "Bags", "Vendors", "Chat", "Quick Menu", "Screen layout", "Combat", "Game fixes", "Social",
        "General", "Help" })
    eq(tabById(PE0, "chat").features, { "chatLook" })
    eq(tabById(PE0, "quickmenu").features, { "chat" })
    c0:assertClean()
    -- The stand-in's screen is 1280 by 720. At every button size each tab lies inside the window's
    -- content, and stays tall enough for its label with room round it.
    for _, size in ipairs({ "small", "medium", "large" }) do
        local c, PE = T.new({})
        PE:SetUISetting("size", size)
        PE:OpenSettings()
        c:advance(0.2)
        local M = PE.UI:Metrics()
        local _, _, contentTop, contentBottom = c._rect(settingsPanel(c).content)
        local buttons = tabButtons(c)
        for _, t in ipairs(PE.SETTINGS_TABS) do
            local b = buttons[t.id]
            check(b and b:IsVisible(), size .. ": no tab " .. t.id)
            local _, _, top, bottom = c._rect(b)
            check(top <= contentTop + 0.01 and bottom >= contentBottom - 0.01, size .. ": tab " .. t.id .. " is outside the window")
            check(top - bottom >= M.fontSize * 1.5, size .. ": tab " .. t.id .. " is " .. (top - bottom) .. " high, too low for its label")
        end
        c:assertClean(size)
    end
end)

test("test_chat_tab_rows", function()
    local c, PE = T.new({})
    PE:OpenSettings("chat")
    c:advance(0.2)
    check(hasText(c, "Chat text size"), "no Chat text size on the Chat tab")
    check(hasText(c, "Chat background"), "no Chat background on the Chat tab")
    eq(#shownSwitches(c), 0, "the Chat tab has a switch")
    for _, label in ipairs({ "Talk in", "Whispers", "Quick messages", "Mount square", "Window size", "Chat trace", "Chat: A only" }) do
        check(not hasText(c, label), "the Chat tab shows " .. label)
    end
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    check(hasText(c, "Quick Menu"), "no Quick Menu card")
    check(hasText(c, "A small window that opens when you tap the PE button. Switch on the pieces you want in it."), "no Quick Menu description")
    eq(#shownSwitches(c), 0, "the Quick Menu card has a master switch")
    -- With every piece off: the four pieces only.
    check(hasText(c, "Talk in") and hasText(c, "Mount square"), "a piece's row is missing with every piece off")
    check(not hasText(c, "Window size"), "Window size shows with every piece off")
    -- A piece on: the rows for the window too, in order.
    PE.Chat.SetPiece("talk", true)
    c:advance(0.2)
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    local order = {}
    for i, t in ipairs(shownTexts(c)) do order[t] = order[t] or i end
    local last = 0
    -- 0.30.1 (spec 2026-12-19-0.30.1-experimental-sections.md): Mount square (experimental) last, with
    -- its Mount row (experimental too) right under it.
    for _, label in ipairs({ "Talk in", "Quick messages", "Whispers", "Window size", "Mount square", "Mount" }) do
        local at
        for t, i in pairs(order) do if t == label or t:sub(1, #label + 1) == label .. ":" then at = (at and math.min(at, i)) or i end end
        check(at, "the Quick Menu tab has no row " .. label)
        check(at > last, label .. " is out of order")
        last = at
    end
    -- On the screen, the card's Experimental heading between Window size and Mount square.
    local tops = {}
    walkAll(c, settingsPanel(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            local name = st.text and st.text:match("^(Window size)") or st.text
            if st.type == "FontString" and r:IsVisible()
                    and (name == "Experimental" or name == "Mount square" or name == "Window size") then
                local _, _, top = c._rect(r)
                check(not tops[name], "more than one " .. name)
                tops[name] = top
            end
        end
    end)
    check(tops["Experimental"] and tops["Window size"] and tops["Mount square"], "the heading or a row is missing")
    check(tops["Window size"] > tops["Experimental"] and tops["Experimental"] > tops["Mount square"],
        "the Experimental heading is not between Window size and Mount square")
    check(not hasText(c, "Chat text size") and not hasText(c, "Chat background"), "the game's chat rows are on the Quick Menu tab")
    check(not hasText(c, "Chat stuck check"), "the stuck check still has a row")
    c:assertClean()
end)

test("test_help_has_trace_and_a_only", function()
    local c, PE = T.new({})
    PE:OpenSettings("help")
    c:advance(0.2)
    check(hasText(c, "Report a problem"), "no Report a problem card")
    check(hasText(c, "Chat trace"), "no Chat trace row on the Help tab")
    check(hasText(c, "Chat: A only"), "no Chat: A only row on the Help tab")
    check(hasText(c, "For testing"), "no For testing heading over the test rows")
    check(hasText(c, "A test for chat problems. With the Gamepad UI on, a pick sets no channel: press A, then X to choose it in the game's chat box."),
        "the A only row's help line is wrong")
    check(not hasText(c, "Test:"), "a help line still starts with Test:")
    -- On saves the row, from the Help tab, with no Quick Menu piece on.
    -- The On button on the Chat trace row: the one nearest the row's name, top to top.
    local label
    walkAll(c, settingsPanel(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.text == "Chat trace" and r:IsVisible() then label = r end
        end
    end)
    local _, _, labelTop = c._rect(label)
    local found, best
    walkAll(c, settingsPanel(c), function(w)
        if w.GetLabel and w:IsVisible() and w:GetLabel() == "On" then
            local _, _, top = c._rect(w)
            local d = math.abs(top - labelTop)
            if not best or d < best then found, best = w, d end
        end
    end)
    check(found, "no On button on the Help tab")
    c:click(found)
    c:advance(0.2)
    eq(PE.db.options.chat.c28Trace, 1, "the first On is not Chat trace")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
