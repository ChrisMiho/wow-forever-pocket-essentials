-- Rules for the marks' frame of 0.24.0 (SlimMarks.lua): what a mark part may make, hold and call,
-- and when. Source: docs/superpowers/specs/2026-11-30-0.24.0-batch.md ("How it is built and
-- tested", 4 to 6) and the plan's Task 0 (docs/superpowers/plans/2026-11-30-0.24.0-batch.md).
-- A test part registered through Marks.Part stands in for a mark; the marks of later tasks are
-- tested in their own files. Fresh client and addon per test; PE.SlimBars is started directly.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

-- (as slimbars_test.lua)
local function new(opts)
    opts = opts or {}
    local c, PE = T.new({ saved = opts.saved, setup = function(c)
        c:addUnitFrames()
        if opts.setup then opts.setup(c) end
    end })
    PE:SetDebug(true)
    return c, PE, PE.SlimBars, PE.SlimMarks
end

local function saved(rows)
    local ctrl = {}
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    return { options = { ctrlLayout = ctrl } }
end

local function setRow(PE, key, on)
    PE.db.options.ctrlLayout[key] = on and 1 or 0
    PE.Batch.Changed(key)
end

-- Every frame SlimMarks.lua made.
local function markFrames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "SlimMarks.lua" then out[#out + 1] = rec end
    end
    return out
end

local function eventsHeld(c)
    local n, names = 0, {}
    for _, rec in ipairs(markFrames(c)) do
        for event in pairs(rec.events) do
            n = n + 1
            names[event] = true
        end
    end
    return n, names
end

-- The marks' debug lines (after "ctrlLayout: "), in order.
local function lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function noted(c, text)
    local n = 0
    for _, l in ipairs(lines(c)) do if l == text then n = n + 1 end end
    return n
end

-- A test part: counts each of its calls; o.raise makes its event handler raise.
local function testPart(Marks, o)
    o = o or {}
    local p = { built = 0, on = 0, off = 0, events = {}, views = {} }
    Marks.Part({
        row = o.row or "b24Combo",
        classes = o.classes,
        build = function(view) p.built = p.built + 1 p.views[#p.views + 1] = view end,
        on = function(view) p.on = p.on + 1 p.views[#p.views + 1] = view end,
        off = function() p.off = p.off + 1 end,
        events = o.events or { "PLAYER_TARGET_CHANGED" },
        unitEvents = o.unitEvents or { target = { "UNIT_HEALTH" } },
        onEvent = function(event, ...)
            if o.raise then error("a test part's error") end
            p.events[#p.events + 1] = { event, ... }
        end,
    })
    return p
end

-- The errors in the error log, a repeated one counted each time.
local function errorCount(PE)
    local n = 0
    for _, e in ipairs(PE.errors) do n = n + (tonumber(e.count) or 1) end
    return n
end

local function kobold()
    return { name = "Kobold", level = 7, health = 80, healthMax = 120, power = 30, powerMax = 60, powerToken = "MANA", attackable = true }
end

test("marks: every row Off, SlimMarks makes no frame, holds no event and makes no game call", function()
    local c, PE, Slim, Marks = new()
    check(type(Marks) == "table", "PE.SlimMarks is missing")
    eq(#markFrames(c), 0, "frames at load")
    local p = testPart(Marks)
    local ok = Slim:Start()
    check(ok == true, "Slim bars did not start")
    eq(#markFrames(c), 0, "frames after Start")
    eq(eventsHeld(c), 0)
    c.world.units.target = kobold()
    c:fire("PLAYER_TARGET_CHANGED")
    Slim:Stop()
    eq(#markFrames(c), 0, "frames after Stop")
    eq(#c:callsTo("UnitClassBase"), 0, "the class was read")
    -- Called by themselves: no game call at all.
    local before = #c.calls
    Marks.Start()
    Marks.Stop()
    eq(#c.calls, before, "Start and Stop made game calls")
    eq({ p.built, p.on, p.off, #p.events }, { 0, 0, 0, 0 })
    for _, l in ipairs(lines(c)) do check(not l:find("^b24") and not l:find("^marks:"), "a marks line: " .. l) end
    c:assertClean()
end)

test("marks: a row On with Slim bars Off makes nothing and says so once", function()
    local c, PE, Slim, Marks = new()
    local p = testPart(Marks)
    setRow(PE, "b24Combo", true)
    setRow(PE, "b24Combo", false)
    setRow(PE, "b24Combo", true)
    eq(noted(c, "b24Combo: Slim bars is off, the game's own frame shows it"), 1)
    eq(#markFrames(c), 0)
    eq({ p.built, p.on, p.off }, { 0, 0, 0 })
    c:assertClean()
end)

test("marks: a part is built the first time its row is On with Slim bars running; its events are held only while On; Stop and Off drop them", function()
    local c, PE, Slim, Marks = new()
    local p = testPart(Marks)
    check(Slim:Start() == true, "Slim bars did not start")
    eq(Slim.Running(), true)
    eq({ p.built, #markFrames(c) }, { 0, 0 }, "built while the row is Off")
    setRow(PE, "b24Combo", true)
    eq({ p.built, p.on, p.off }, { 1, 1, 0 })
    eq(#markFrames(c), 1, "one listening frame")
    check(p.views[1] == Slim.view, "build was not given the slim bars' view")
    local n, names = eventsHeld(c)
    eq(n, 2)
    check(names.PLAYER_TARGET_CHANGED and names.UNIT_HEALTH, "the part's events are not held")
    c.world.units.target = kobold()
    c:fire("PLAYER_TARGET_CHANGED")
    c:fire("UNIT_HEALTH", "target")
    c:fire("UNIT_HEALTH", "player") -- not its unit
    eq(p.events, { { "PLAYER_TARGET_CHANGED" }, { "UNIT_HEALTH", "target" } })
    -- Off: the events go, off() runs, no reload.
    setRow(PE, "b24Combo", false)
    eq({ p.on, p.off }, { 1, 1 })
    eq(eventsHeld(c), 0)
    c:fire("PLAYER_TARGET_CHANGED")
    eq(#p.events, 2)
    -- On again: not built again.
    setRow(PE, "b24Combo", true)
    eq({ p.built, p.on, p.off }, { 1, 2, 1 })
    eq(eventsHeld(c), 2)
    eq(#markFrames(c), 1, "a second frame")
    -- Stop drops them with the bars; a new Start brings them back.
    Slim:Stop()
    eq(Slim.Running(), false)
    eq({ p.on, p.off }, { 2, 2 })
    eq(eventsHeld(c), 0)
    check(Slim:Start() == true, "Slim bars did not start again")
    eq({ p.built, p.on, p.off }, { 1, 3, 2 })
    eq(eventsHeld(c), 2)
    -- The row saved On at a Start: started by the Start itself.
    Slim:Stop()
    c:assertClean()
end)

test("marks: a part for another class is not built, and the log says so once", function()
    local c, PE, Slim, Marks = new({ saved = saved({ b24Combo = 1, b24Happy = 1 }), setup = function(c) c.world.class = "WARRIOR" end })
    local rogue = testPart(Marks, { classes = { ROGUE = true, DRUID = true } })
    local anyone = testPart(Marks, { row = "b24Happy" })
    check(Slim:Start() == true, "Slim bars did not start")
    eq({ rogue.built, rogue.on }, { 0, 0 })
    eq({ anyone.built, anyone.on }, { 1, 1 }, "a part for every class")
    eq(noted(c, "b24Combo: not for a WARRIOR, nothing made"), 1)
    eq(#markFrames(c), 1, "only the part for every class has a frame")
    setRow(PE, "b24Combo", false)
    setRow(PE, "b24Combo", true)
    Slim:Stop()
    Slim:Start()
    eq(rogue.built, 0)
    eq(noted(c, "b24Combo: not for a WARRIOR, nothing made"), 1)
    eq(#c:callsTo("UnitClassBase"), 1, "the class is read once a session")
    eq(c:callsTo("UnitClassBase")[1].args[1], "player")
    -- A class that is right: built.
    local c2, PE2, Slim2, Marks2 = new({ saved = saved({ b24Combo = 1 }), setup = function(x) x.world.class = "ROGUE" end })
    local rogue2 = testPart(Marks2, { classes = { ROGUE = true, DRUID = true } })
    Slim2:Start()
    eq({ rogue2.built, rogue2.on }, { 1, 1 })
    -- A class the game does not tell (hidden or missing): no class part, one line.
    for _, hidden in ipairs({ true, false }) do
        local c3, PE3, Slim3, Marks3 = new({ saved = saved({ b24Combo = 1 }), setup = function(x)
            x.world.class = "ROGUE"
            if hidden then x.world.unitAnswerHidden.UnitClassBase = true else x.world.class = nil end
        end })
        local part = testPart(Marks3, { classes = { ROGUE = true } })
        Slim3:Start()
        eq(part.built, 0, tostring(hidden))
        eq(noted(c3, "marks: class unknown, no class marks"), 1, tostring(hidden))
        c3:assertClean()
    end
    c:assertClean()
    c2:assertClean()
end)

test("marks: a part that raises three times stops for the session, said once", function()
    local c, PE, Slim, Marks = new({ saved = saved({ b24Combo = 1 }) })
    local p = testPart(Marks, { raise = true })
    local other = testPart(Marks, { row = "b24Happy" })
    Slim:Start()
    setRow(PE, "b24Happy", true)
    eq(p.on, 1)
    c:fire("PLAYER_TARGET_CHANGED")
    c:fire("PLAYER_TARGET_CHANGED")
    eq(noted(c, "b24Combo: turned off after 3 errors"), 0, "after two")
    c:fire("PLAYER_TARGET_CHANGED")
    eq(noted(c, "b24Combo: turned off after 3 errors"), 1)
    eq(p.off, 1, "off() was not called")
    local _, names = eventsHeld(c)
    eq(errorCount(PE), 3, "each error is in the error log")
    -- Its events are gone; the other part still holds its own.
    c:fire("PLAYER_TARGET_CHANGED")
    eq(errorCount(PE), 3, "a fourth error")
    check(names.PLAYER_TARGET_CHANGED, "the other part lost its events")
    eq(#other.events, 4)
    -- Stopped for the session: the row, a Stop and a Start do not bring it back.
    setRow(PE, "b24Combo", false)
    setRow(PE, "b24Combo", true)
    Slim:Stop()
    Slim:Start()
    eq(p.on, 1)
    c:fire("PLAYER_TARGET_CHANGED")
    eq(errorCount(PE), 3)
    eq(noted(c, "b24Combo: turned off after 3 errors"), 1)
end)

test("marks: Word and Colour make no game call while their rows are Off", function()
    local c, PE, Slim, Marks = new()
    Slim:Start()
    c.world.units.target = kobold()
    c:fire("PLAYER_TARGET_CHANGED")
    -- Every game function counts its calls from here.
    local count, real = 0, {}
    for name, v in pairs(c.env) do
        if type(v) == "function" then real[name] = v end
    end
    for name, v in pairs(real) do rawset(c.env, name, function(...) count = count + 1 return v(...) end) end
    local missing = 0
    for _, n in pairs(c.missing) do missing = missing + n end
    local colour = { 0.8, 0.15, 0.15 }
    for _, unit in ipairs({ "player", "pet", "target", "targettarget" }) do
        eq(Marks.Word(unit), nil, unit)
        check(Marks.Colour(unit, colour) == colour, unit .. ": not the colour it was given")
    end
    for name, v in pairs(real) do rawset(c.env, name, v) end
    eq(count, 0, "game calls")
    local after = 0
    for _, n in pairs(c.missing) do after = after + n end
    eq(after, missing, "a game name was looked up")
    c:assertClean()
end)

-- The error log's entries under Controller layout whose text holds `text` (the Errors page lists
-- PE.errors).
local function loggedError(PE, text)
    for _, e in ipairs(PE.errors) do
        if e.module == "ctrlLayout" and tostring(e.msg):find(text, 1, true) then return e end
    end
    return nil
end

test("marks: an error in a mark's function is in the error log, under Controller layout", function()
    local c, PE, Slim, Marks = new()
    check(Slim:Start() == true, "Slim bars did not start")
    local realWord, realColour = Marks.Word, Marks.Colour
    Marks.Word = function() error("a broken word") end
    Marks.Colour = function() error("a broken colour") end
    c.world.units.target = kobold()
    c:fire("PLAYER_TARGET_CHANGED")
    check(loggedError(PE, "a broken word"), "the word's error is not in the error log")
    check(loggedError(PE, "a broken colour"), "the colour's error is not in the error log")
    -- The bar still shows the number and its colour.
    local bar = Slim.view.bars.target
    eq(tostring(bar.value:GetText()), "80")
    eq(bar.colour, { 0.80, 0.15, 0.15 })
    Marks.Word, Marks.Colour = realWord, realColour
    -- Start and Stop too.
    local realStart = Marks.Start
    Marks.Start = function() error("a broken start") end
    Slim:Stop()
    check(Slim:Start() == true, "Slim bars did not start with a broken Start of the marks")
    check(loggedError(PE, "a broken start"), "the start's error is not in the error log")
    Marks.Start = realStart
end)

test("marks: an error while a part is started (its frame, its events) is logged and counted", function()
    local c, PE, Slim, Marks = new()
    local p = testPart(Marks)
    local other = testPart(Marks, { row = "b24Happy" })
    check(Slim:Start() == true, "Slim bars did not start")
    local realCreate = rawget(c.env, "CreateFrame")
    rawset(c.env, "CreateFrame", function() error("no frame today") end)
    setRow(PE, "b24Combo", true)
    rawset(c.env, "CreateFrame", realCreate)
    check(loggedError(PE, "no frame today"), "the error is not in the error log")
    eq({ p.built, p.on }, { 0, 0 })
    -- The other part is not held up, and the first one starts at its next On.
    setRow(PE, "b24Happy", true)
    eq({ other.built, other.on }, { 1, 1 })
    setRow(PE, "b24Combo", false)
    setRow(PE, "b24Combo", true)
    eq({ p.built, p.on }, { 1, 1 })
end)

-- (Saved files with the Debug log on at login.)
local function loginSaved(rows, extra)
    local file = saved(rows)
    file.debug = { on = true, lines = {}, next = 1 }
    for k, v in pairs(extra or {}) do file.options.ctrlLayout[k] = v end
    return file
end

test("marks: a mark row saved On in a session without Slim bars says so once at login", function()
    local c, PE = T.new({ saved = loginSaved({ b24Combo = 1, b24Debuffs = 1, b24Questie = 1, b24BarsHigh = 1 }) })
    eq(noted(c, "b24Combo: Slim bars is off, the game's own frame shows it"), 1)
    eq(noted(c, "b24Debuffs: Slim bars is off, the game's own frame shows it"), 1)
    -- Not for the rows that are not marks, nor for the marks' rows that are Off.
    for _, l in ipairs(lines(c)) do
        check(not l:find("^b24Questie") and not l:find("^b24BarsHigh") and not l:find("^b24Happy"), "a line: " .. l)
    end
    -- After the login lines.
    local all = rawget(c.env, "PocketEssentialsDB").debug.lines
    local batch, mark
    for i, l in ipairs(all) do
        if l:find("core: batch: 0.24.0 rows:", 1, true) then batch = i end
        if l:find("b24Combo: Slim bars is off", 1, true) then mark = i end
    end
    check(batch and mark and mark > batch, "not after the login lines")
    -- Once: a change of the row says nothing more.
    PE.Batch.Changed("b24Combo")
    eq(noted(c, "b24Combo: Slim bars is off, the game's own frame shows it"), 1)
    c:assertClean()
end)

test("marks: no line at login with every row Off, with the Debug log off, or with Slim bars on", function()
    local c = T.new({ saved = loginSaved({}) })
    for _, l in ipairs(lines(c)) do check(not l:find("Slim bars is off", 1, true), "a line: " .. l) end
    local c2 = T.new({ saved = saved({ b24Combo = 1 }) })
    eq(rawget(c2.env, "PocketEssentialsDB").debug.lines, {}, "lines with the Debug log off")
    -- The layout on with Slim bars at login: the marks start with the bars, no line.
    local c3, PE3 = T.new({ gamepadUI = true, saved = (function()
        local f = loginSaved({ b24Combo = 1 }, { slim = 1 })
        f.enabled = { ctrlLayout = true }
        return f
    end)(), setup = function(x)
        x:addUnitFrames()
        x.world.layouts = { layouts = {}, activeLayout = 3 }
    end })
    c3:advance(1)
    eq(PE3.SlimBars.Running(), true, "Slim bars did not start")
    eq(noted(c3, "b24Combo: Slim bars is off, the game's own frame shows it"), 0)
    c:assertClean()
    c3:assertClean()
end)

return { known = KNOWN_FAILURES }
