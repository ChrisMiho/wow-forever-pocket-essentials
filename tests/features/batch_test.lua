-- Rules for the 0.22.0 batch rows (Batch.lua): every row Off by default, the one login line,
-- "Turn all on / off", and the rows under the 0.22.0 heading of the Controller tab.
-- Sources: docs/superpowers/specs/2026-11-27-0.22.0-parked-batch.md, "How the batch is made
-- safe to test" (points 1, 3 and 5); CLAUDE.md "Features default off until device-tested".
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local KEYS = { "b22Empty", "b22Arrows", "b22Dpad", "b22Strip", "b22Marks", "b22Menu", "b22More", "b22Timers",
    "b22OwnLayout", "b22Panels", "b22Mount" }
-- The rows as the Controller tab shows them in a fresh install (Slim bars Off, so the timers'
-- row says what it needs: Task 8, spec item 8).
local LABELS = { "Empty slots, clean", "Menu arrows, always", "D-pad moves by direction", "Map name strip, tidy",
    "Round and square pictures", "Target menu above the tooltip (reload)", "Arrange: cast bar and focus frame (reload)",
    "Place the game's timers (reload): needs Slim bars", "A layout for each character (reload)", "Large spell panels, whole (reload)",
    "Mount square, live" }

local function opts(PE) return PE.db.options.ctrlLayout end

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

-- Every text drawn in the settings window, top to bottom.
local function settingsTexts(c)
    local out = {}
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.text and st.text ~= "" then out[#out + 1] = { text = st.text, top = select(5, r:GetPoint()) } end
        end
    end)
    table.sort(out, function(a, b) return (a.top or 0) > (b.top or 0) end)
    local texts = {}
    for i, t in ipairs(out) do texts[i] = t.text end
    return texts
end

local function indexOf(list, text)
    for i, t in ipairs(list) do if t == text then return i end end
    return nil
end

local function loginLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find(" core: batch: ", 1, true) then out[#out + 1] = line end
    end
    return out
end

test("batch: every row is Off on a fresh login, and On reads only a saved 1", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION, "0.22.0")
    eq(#PE.Batch.ROWS, 11)
    for i, key in ipairs(KEYS) do
        eq(PE.Batch.ROWS[i].key, key)
        eq(PE.Batch.On(key), false, key)
    end
    eq(opts(PE).b22BarsSide, 0)
    for _, key in ipairs(KEYS) do
        opts(PE)[key] = 1
        eq(PE.Batch.On(key), true, key)
    end
    opts(PE).b22Empty = true
    eq(PE.Batch.On("b22Empty"), false, "only 1 counts")
    c:assertClean()
end)

-- (0.22.0 final fixes: b22Panels too, whose lift of the slim bars and the game's timers is
-- written into the layout and placed at the next reload.)
test("batch: the rows that need a reload are the five the spec names", function()
    local _, PE = T.new({})
    local reload = {}
    for _, r in ipairs(PE.Batch.ROWS) do if r.reload then reload[#reload + 1] = r.key end end
    eq(reload, { "b22Menu", "b22More", "b22Timers", "b22OwnLayout", "b22Panels" })
end)

test("batch: the login line lists the eleven rows in table order, all off", function()
    local _, PE = T.new({})
    local words = {}
    for _, key in ipairs(KEYS) do words[#words + 1] = key .. "=off" end
    eq(PE.Batch.Line(), "batch: 0.22.0 rows: " .. table.concat(words, " "))
    check(#PE.Batch.Line() <= 200, "longer than a debug line")
    opts(PE).b22Dpad = 1
    check(PE.Batch.Line():find("b22Dpad=on", 1, true), "an On row reads off")
end)

test("batch: SetAll flips every row and tells a listener only when its row changed", function()
    local c, PE = T.new({})
    local seen = {}
    PE.Batch.Listen("b22Empty", function(on) seen[#seen + 1] = on end)
    PE.Batch.Listen("b22Empty", function(on) seen[#seen + 1] = "second" end)
    PE.Batch.SetAll(true)
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 1, key) end
    eq(seen, { true, "second" })
    PE.Batch.SetAll(true)
    eq(seen, { true, "second" }, "a second Turn all on told a listener again")
    PE.Batch.SetAll(false)
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    eq(seen, { true, "second", false, "second" })
    c:assertClean()
end)

test("batch: a listener that fails is caught and the others still run", function()
    local c, PE = T.new({})
    local ran = false
    PE.Batch.Listen("b22Arrows", function() error("boom") end)
    PE.Batch.Listen("b22Arrows", function() ran = true end)
    PE.Batch.SetAll(true)
    check(ran, "the second listener did not run")
    check(#PE.errors >= 1, "the failure was not logged")
end)

test("batch: with the Debug log on, a login writes the batch line once, under core", function()
    local c, PE = T.new({ saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 }, options = { ctrlLayout = { b22Mount = 1 } } } })
    local lines = loginLines(c)
    eq(#lines, 4) -- 0.24.0 and 0.25.0: a line each, after these two
    check(lines[1]:match("^%d%d:%d%d:%d%d%.%d%d%d core: ") ~= nil, lines[1])
    check(lines[1]:find(PE.Batch.Line(), 1, true), "not the batch line: " .. lines[1])
    check(lines[2]:find(PE.Batch.Line23(), 1, true), "not the 0.23.0 line: " .. lines[2])
    check(lines[1]:find("b22Mount=on", 1, true), "the saved On row reads off")
    c:assertClean()
end)

test("batch: with the Debug log off, nothing is written", function()
    local c = T.new({})
    eq(rawget(c.env, "PocketEssentialsDB").debug.lines, {})
end)

test("batch: the Controller tab lists the 0.22.0 heading, Turn all on / off, the rows and Buff timer bars, also while Controller layout is Off", function()
    local c, PE = T.new({})
    PE:OpenSettings("controller")
    c:advance(0.2)
    check(PE:GetModuleState("ctrlLayout") ~= "on", "the layout is on")
    local texts = settingsTexts(c)
    local heading = indexOf(texts, "0.22.0")
    check(heading ~= nil, "no 0.22.0 heading: " .. table.concat(texts, " | "))
    local everything = indexOf(texts, "Everything in 0.22.0")
    check(everything and everything > heading, "no Everything in 0.22.0 row after the heading")
    local buttons = {}
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        if c._state(w).type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = true end
    end)
    check(buttons["Turn all on"] and buttons["Turn all off"], "no Turn all on / off buttons")
    local last = everything
    for i, label in ipairs(LABELS) do
        local at = indexOf(texts, label)
        check(at ~= nil, "no row " .. label .. ": " .. table.concat(texts, " | "))
        check(at > last, "row " .. label .. " is out of order")
        last = at
    end
    local bars = indexOf(texts, "Buff timer bars")
    check(bars and bars > last, "no Buff timer bars row after the rows")
    c:assertClean()
end)

test("batch: with Controller layout Off, Turn all on raises nothing and makes no game call a fresh login does not", function()
    local c, PE = T.new({})
    local before = #T.gameCalls(c)
    PE:OpenSettings("controller")
    c:advance(0.2)
    local opened = #T.gameCalls(c)
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.label == "Everything in 0.22.0" then row = o end end
    check(row ~= nil, "no Everything in 0.22.0 row")
    eq(row.buttons[1].label, "Turn all on")
    eq(row.buttons[2].label, "Turn all off")
    PE:Safe("ctrlLayout", row.buttons[1].action, mod)
    c:advance(0.2)
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 1, key) end
    eq(#T.gameCalls(c), opened, "Turn all on made game calls")
    PE:Safe("ctrlLayout", row.buttons[2].action, mod)
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    eq(#T.gameCalls(c), opened, "Turn all off made game calls")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("batch: Buff timer bars has two choices and Left, at the wall is the default", function()
    local _, PE = T.new({})
    local row
    for _, o in ipairs(PE:GetModule("ctrlLayout").options) do if o.key == "b22BarsSide" then row = o end end
    check(row ~= nil, "no row")
    eq(row.label, "Buff timer bars")
    eq({ row.choices[1].value, row.choices[1].label, row.choices[2].value, row.choices[2].label },
        { 0, "Left, at the wall", 1, "Right, by the target" })
    check(row.always, "not always")
end)

test("batch: the rows' line is written when the Debug log is switched on, not only at login", function()
    local c, PE = T.new({ gamepadUI = true, saved = { options = { ctrlLayout = { b22Empty = 1, b22Mount = 1 } } } })
    eq(#loginLines(c), 0, "a line with the log off")
    PE:SetDebug(true)
    local lines = loginLines(c)
    eq(#lines, 4)
    check(lines[1]:find("batch: 0.22.0 rows: b22Empty=on b22Arrows=off", 1, true) ~= nil, lines[1])
    local all = rawget(c.env, "PocketEssentialsDB").debug.lines
    check(all[#all - 4]:find("---- debug log switched on ----", 1, true) ~= nil, "not right after the header")
end)

local KEYS23 = { "b23Options", "b23Wheels", "b23Rest" }
local LABELS23 = { "Entry in the game's options (reload)", "Spell wheels inside the screen (reload)", "Resting zzz" }

test("batch 0.23: the three rows are Off on a fresh login, under a 0.23.0 heading after the 0.22.0 rows", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION23, "0.23.0")
    eq(#PE.Batch.ROWS23, 3)
    for i, key in ipairs(KEYS23) do
        eq(PE.Batch.ROWS23[i].key, key)
        eq(PE.Batch.On(key), false, key)
        eq(opts(PE)[key], 0, key)
    end
    eq({ PE.Batch.ROWS23[1].reload, PE.Batch.ROWS23[2].reload, PE.Batch.ROWS23[3].reload }, { true, true, false })
    PE:OpenSettings("controller")
    c:advance(0.2)
    local texts = settingsTexts(c)
    local last = indexOf(texts, LABELS[#LABELS])
    check(last ~= nil, "no last 0.22.0 row")
    local heading = indexOf(texts, "0.23.0")
    check(heading and heading > last, "no 0.23.0 heading after the 0.22.0 rows: " .. table.concat(texts, " | "))
    local everything = indexOf(texts, "Everything in 0.23.0")
    check(everything and everything > heading, "no Everything in 0.23.0 row")
    for _, label in ipairs(LABELS23) do
        local at = indexOf(texts, label)
        check(at ~= nil, "no row " .. label .. ": " .. table.concat(texts, " | "))
        check(at > everything, "row " .. label .. " is out of order")
        everything = at
    end
    c:assertClean()
end)

test("batch 0.23: Turn all on flips only the 0.23.0 rows", function()
    local c, PE = T.new({})
    PE:OpenSettings("controller")
    c:advance(0.2)
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.label == "Everything in 0.23.0" then row = o end end
    check(row ~= nil, "no Everything in 0.23.0 row")
    eq(row.buttons[1].label, "Turn all on")
    PE:Safe("ctrlLayout", row.buttons[1].action, mod)
    for _, key in ipairs(KEYS23) do eq(opts(PE)[key], 1, key) end
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    PE:Safe("ctrlLayout", row.buttons[2].action, mod)
    for _, key in ipairs(KEYS23) do eq(opts(PE)[key], 0, key) end
    PE.Batch.SetAll(true)
    PE:Safe("ctrlLayout", row.buttons[2].action, mod)
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 1, key) end
    eq(#PE.errors, 0)
end)

test("batch 0.23: the login writes both lines", function()
    local c, PE = T.new({ saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 }, options = { ctrlLayout = { b23Rest = 1 } } } })
    local lines = loginLines(c)
    eq(#lines, 4) -- 0.24.0 and 0.25.0: a third and a fourth line, after these two
    check(lines[1]:find(PE.Batch.Line(), 1, true), lines[1])
    check(lines[2]:find("batch: 0.23.0 rows: b23Options=off b23Wheels=off b23Rest=on", 1, true), lines[2])
    eq(PE.Batch.Line23(), "batch: 0.23.0 rows: b23Options=off b23Wheels=off b23Rest=on")
end)

local KEYS24 = { "b24Questie", "b24Combo", "b24Happy", "b24Aggro", "b24Elite", "b24PvP", "b24Marks", "b24Cast",
    "b24PetPower", "b24Totems", "b24States", "b24Debuffs", "b24BarsHigh", "b24StepAside" }
local LABELS24 = { "QuestieDB warning", "Combo points", "Pet happiness", "Aggro edge", "Elite, rare and level colour",
    "PvP flag", "Raid marker, quest boss, Dead", "Cast bar icon and shield", "Pet power and attacking", "Totems",
    "In combat and other states", "Your debuffs on the target", "The game's bars above the map (reload)",
    "Step aside without the Gamepad UI" }

test("batch 0.24: the fourteen rows are Off on a fresh login, under a 0.24.0 heading after the 0.23.0 rows", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION24, "0.24.0")
    eq(#PE.Batch.ROWS24, 14)
    for i, key in ipairs(KEYS24) do
        eq(PE.Batch.ROWS24[i].key, key)
        eq(PE.Batch.On(key), false, key)
        eq(opts(PE)[key], 0, key)
    end
    PE:OpenSettings("controller")
    c:advance(0.2)
    local texts = settingsTexts(c)
    local last = indexOf(texts, "Resting zzz")
    check(last ~= nil, "no last 0.23.0 row")
    local heading = indexOf(texts, "0.24.0")
    check(heading and heading > last, "no 0.24.0 heading after the 0.23.0 rows: " .. table.concat(texts, " | "))
    local everything = indexOf(texts, "Everything in 0.24.0")
    check(everything and everything > heading, "no Everything in 0.24.0 row")
    for _, label in ipairs(LABELS24) do
        local at = indexOf(texts, label)
        check(at ~= nil, "no row " .. label .. ": " .. table.concat(texts, " | "))
        check(at > everything, "row " .. label .. " is out of order")
        everything = at
    end
    c:assertClean()
end)

test("batch 0.24: Turn all on flips only the 0.24.0 rows", function()
    local c, PE = T.new({})
    PE:OpenSettings("controller")
    c:advance(0.2)
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.label == "Everything in 0.24.0" then row = o end end
    check(row ~= nil, "no Everything in 0.24.0 row")
    eq({ row.buttons[1].label, row.buttons[2].label }, { "Turn all on", "Turn all off" })
    opts(PE).b23Rest = 1
    PE:Safe("ctrlLayout", row.buttons[1].action, mod)
    for _, key in ipairs(KEYS24) do eq(opts(PE)[key], 1, key) end
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    eq({ opts(PE).b23Options, opts(PE).b23Wheels, opts(PE).b23Rest }, { 0, 0, 1 })
    PE:Safe("ctrlLayout", row.buttons[2].action, mod)
    for _, key in ipairs(KEYS24) do eq(opts(PE)[key], 0, key) end
    eq({ opts(PE).b23Options, opts(PE).b23Wheels, opts(PE).b23Rest }, { 0, 0, 1 })
    eq(#PE.errors, 0)
end)

test("batch 0.24: the login writes three lines", function()
    local c, PE = T.new({ saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 } } })
    local lines = loginLines(c)
    eq(#lines, 4) -- 0.25.0: a fourth line, after these three
    check(lines[1]:find(PE.Batch.Line(), 1, true), lines[1])
    check(lines[2]:find(PE.Batch.Line23(), 1, true), lines[2])
    local words = {}
    for _, key in ipairs(KEYS24) do words[#words + 1] = key .. "=off" end
    local want = "batch: 0.24.0 rows: " .. table.concat(words, " ")
    eq(PE.Batch.Line24(), want)
    check(lines[3]:find(want, 1, true), "not the whole 0.24.0 line: " .. lines[3])
    check(lines[3]:sub(-#want) == want, "something after the 0.24.0 line: " .. lines[3])
    c:assertClean()
end)

test("batch 0.24: only the game's bars above the map needs a reload", function()
    local _, PE = T.new({})
    local reload = {}
    for _, r in ipairs(PE.Batch.ROWS24) do
        check(r.reload == true or r.reload == false, r.key .. ": reload is not true or false")
        if r.reload then reload[#reload + 1] = r.key end
    end
    eq(reload, { "b24BarsHigh" })
    for i, r in ipairs(PE.Batch.ROWS24) do
        eq(r.label .. (r.reload and " (reload)" or ""), LABELS24[i])
    end
end)

local KEYS25 = { "b25Party", "b25Raid", "b25Timers", "b25Debuffs", "b25Quests", "b25Map", "b25Text", "b25Marks",
    "b25ChatFight" }
local LABELS25 = { "Teammate boxes", "Raid frames in the top corner", "Timers by side", "Your debuffs: bigger, with numbers",
    "Quest list off, quest timer", "Map size", "Text at 16 (reload)", "Marks at 16 (reload)", "Chat in a fight" }

test("batch 0.25: the nine rows are Off on a fresh login, under a 0.25.0 heading after the 0.24.0 rows", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION25, "0.25.0")
    eq(#PE.Batch.ROWS25, 9)
    for i, key in ipairs(KEYS25) do
        local r = PE.Batch.ROWS25[i]
        eq(r.key, key)
        eq(r.label .. (r.reload and " (reload)" or ""), LABELS25[i], key)
        check(r.reload == true or r.reload == false, key .. ": reload is not true or false")
        eq(PE.Batch.On(key), false, key)
        eq(opts(PE)[key], 0, key)
    end
    PE:OpenSettings("controller")
    c:advance(0.2)
    local texts = settingsTexts(c)
    local last = indexOf(texts, "Step aside without the Gamepad UI")
    check(last ~= nil, "no last 0.24.0 row")
    local heading = indexOf(texts, "0.25.0")
    check(heading and heading > last, "no 0.25.0 heading after the 0.24.0 rows: " .. table.concat(texts, " | "))
    local everything = indexOf(texts, "Everything in 0.25.0")
    check(everything and everything > heading, "no Everything in 0.25.0 row")
    for _, label in ipairs(LABELS25) do
        local at = indexOf(texts, label)
        check(at ~= nil, "no row " .. label .. ": " .. table.concat(texts, " | "))
        check(at > everything, "row " .. label .. " is out of order")
        everything = at
    end
    c:assertClean()
end)

test("batch 0.25: Turn all on flips only the 0.25.0 rows", function()
    local c, PE = T.new({})
    PE:OpenSettings("controller")
    c:advance(0.2)
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.label == "Everything in 0.25.0" then row = o end end
    check(row ~= nil, "no Everything in 0.25.0 row")
    eq({ row.buttons[1].label, row.buttons[2].label }, { "Turn all on", "Turn all off" })
    opts(PE).b24Totems = 1
    PE:Safe("ctrlLayout", row.buttons[1].action, mod)
    for _, key in ipairs(KEYS25) do eq(opts(PE)[key], 1, key) end
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    for _, key in ipairs(KEYS23) do eq(opts(PE)[key], 0, key) end
    for _, key in ipairs(KEYS24) do eq(opts(PE)[key], key == "b24Totems" and 1 or 0, key) end
    PE:Safe("ctrlLayout", row.buttons[2].action, mod)
    for _, key in ipairs(KEYS25) do eq(opts(PE)[key], 0, key) end
    eq(opts(PE).b24Totems, 1, "Turn all off for 0.25.0 changed a 0.24.0 row")
    eq(#PE.errors, 0)
end)

test("batch 0.25: the login writes four lines", function()
    local c, PE = T.new({ saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 } } })
    local lines = loginLines(c)
    eq(#lines, 4)
    check(lines[1]:find(PE.Batch.Line(), 1, true), lines[1])
    check(lines[2]:find(PE.Batch.Line23(), 1, true), lines[2])
    check(lines[3]:find(PE.Batch.Line24(), 1, true), lines[3])
    local words = {}
    for _, key in ipairs(KEYS25) do words[#words + 1] = key .. "=off" end
    local want = "batch: 0.25.0 rows: " .. table.concat(words, " ")
    eq(PE.Batch.Line25(), want)
    check(lines[4]:find(want, 1, true), "not the whole 0.25.0 line: " .. lines[4])
    check(lines[4]:sub(-#want) == want, "something after the 0.25.0 line: " .. lines[4])
    opts(PE).b25Map = 1
    check(PE.Batch.Line25():find("b25Map=on", 1, true), "an On row reads off")
    -- The same four when the Debug log is switched on later.
    local c2, PE2 = T.new({ gamepadUI = true, saved = { options = { ctrlLayout = { b25Text = 1 } } } })
    PE2:SetDebug(true)
    local later = loginLines(c2)
    eq(#later, 4)
    check(later[4]:find("b25Text=on", 1, true), later[4])
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
