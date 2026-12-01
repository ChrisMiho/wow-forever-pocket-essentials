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

---------------------------------------------------------------------------
-- 0.24.0 Task 2: the pet row (rows b24Happy, b24PetPower, b24Totems; spec items 3, 9, 10)
---------------------------------------------------------------------------

local W_UI = 768 * 1280 / 720 -- the stand-in's screen in UI units

local function wolf()
    return { name = "Wolf", level = 10, health = 50, healthMax = 100, power = 40, powerMax = 100, powerToken = "FOCUS" }
end
local function imp()
    return { name = "Imp", level = 10, health = 60, healthMax = 90, power = 70, powerMax = 200, powerToken = "MANA" }
end

-- The world of a class: a hunter with a happy wolf, a warlock with an imp, a shaman with no pet.
local function classWorld(x, class)
    x.world.class = class
    if class == "HUNTER" then
        x.world.units.pet = wolf()
        x.world.petHappiness = { 3, 125, 1 }
        x.world.petFood = { "Meat", "Fish" }
    elseif class == "WARLOCK" then
        x.world.units.pet = imp()
    end
end

-- A client for a class with the rows given (saved), Slim bars not started yet.
local function petClient(class, rows, more)
    return new({ saved = saved(rows or {}), setup = function(x)
        classWorld(x, class)
        if more then more(x) end
    end })
end

local function stOf(c, w) return c._state(w) end
-- A region's rectangle { left, bottom, right, top } from the screen's bottom middle (as Plan.SlimRects).
local function placeOf(c, w)
    local l, r, t, b = c._rect(w)
    return { l - W_UI / 2, b, r - W_UI / 2, t }
end
local function close(a, b, what)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (what or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end
local function sameRect(got, want, what)
    for i = 1, 4 do close(got[i], want[i], what .. " " .. i) end
end
local function within(inner, outer, what)
    local e = 1e-6
    check(inner[1] >= outer[1] - e and inner[2] >= outer[2] - e and inner[3] <= outer[3] + e and inner[4] <= outer[4] + e,
        what .. ": " .. table.concat(inner, ", ") .. " is not inside " .. table.concat(outer, ", "))
end
local function marksOf(Slim) return Slim.view.marks end
local function petBar(Slim) return Slim.view.bars.pet end
local function rowLines(c, pattern)
    local n = 0
    for _, l in ipairs(lines(c)) do if l:find(pattern) then n = n + 1 end end
    return n
end
local function totemsAt(c, list)
    c.world.totems = list
    c:fire("PLAYER_TOTEM_UPDATE", 1)
end
local function addOnUpdates(c)
    local n = 0
    for _, rec in ipairs(markFrames(c)) do if rec.scripts.OnUpdate then n = n + 1 end end
    return n
end

local ALL_PET_ROWS = { b24Happy = 1, b24PetPower = 1, b24Totems = 1 }

test("pet row: rows Off, nothing made for a hunter, a warlock or a shaman", function()
    for _, class in ipairs({ "HUNTER", "WARLOCK", "SHAMAN" }) do
        local c, PE, Slim = petClient(class)
        c.world.totems = { [1] = { name = "Searing Totem", start = 1000, duration = 60, icon = 135825 } }
        c:layoutTotems()
        check(Slim:Start() == true, class .. ": Slim bars did not start")
        c:fire("UNIT_HAPPINESS", "pet")
        c:fire("PET_ATTACK_START")
        c:fire("UNIT_POWER_UPDATE", "pet", "FOCUS")
        c:fire("PLAYER_TOTEM_UPDATE", 1)
        eq(#markFrames(c), 0, class .. ": frames")
        eq(eventsHeld(c), 0, class .. ": events")
        eq(next(marksOf(Slim)), nil, class .. ": marks")
        for _, name in ipairs({ "UnitClassBase", "C_PetInfo.GetPetHappiness", "C_PetInfo.GetPetFoodTypes", "GetTotemInfo",
            "GameTooltip:SetOwner" }) do
            eq(#c:callsTo(name), 0, class .. ": " .. name)
        end
        eq(rowLines(c, "^happiness:") + rowLines(c, "^pet ") + rowLines(c, "^totems:") + rowLines(c, "^b24"), 0, class .. ": lines")
        Slim:Stop()
        c:assertClean()
    end
end)

test("happiness: a hunter's pet face follows UNIT_HAPPINESS, the tooltip has its lines, and the log says each change", function()
    local c, PE, Slim = petClient("HUNTER", { b24Happy = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local face = marksOf(Slim).happy
    check(face ~= nil, "no face made")
    local tex = stOf(c, face).regions[1]
    eq(stOf(c, tex).atlas, "UI-PetHappiness")
    eq(face:IsVisible(), true, "the face shows with the pet bar")
    eq(stOf(c, face).mouse, true, "the face takes the pointer (its tooltip)")
    close(face:GetWidth(), 17, "width") close(face:GetHeight(), 17, "height")
    sameRect(placeOf(c, face), PE.LayoutPlan.SlimRects()["pet happiness"], "the face's spot")
    eq(noted(c, "happiness: happy"), 1)
    c.world.petHappiness = { 1, 75, -1 }
    c:fire("UNIT_HAPPINESS", "pet")
    eq(stOf(c, tex).atlas, "UI-PetMad")
    eq(noted(c, "happiness: mad"), 1)
    c:fire("UNIT_HAPPINESS", "pet") -- no change, no line
    eq(noted(c, "happiness: mad"), 1)
    c.world.petHappiness = { 2, 100, 0 }
    c:fire("UNIT_HAPPINESS", "player") -- not the pet: not heard
    eq(stOf(c, tex).atlas, "UI-PetMad")
    c:fire("UNIT_HAPPINESS", "pet")
    eq(stOf(c, tex).atlas, "UI-PetNeutral")
    eq(noted(c, "happiness: neutral"), 1)
    -- The tooltip: the game's own lines, through the tooltip's engine methods only.
    c.world.petHappiness = { 1, 75, -1 }
    c:fire("UNIT_HAPPINESS", "pet")
    c._runScript(face, "OnEnter")
    local tip = c.tooltip
    check(tip.owner == face, "the tooltip's owner is not the face")
    eq(tip.anchor, "ANCHOR_RIGHT")
    eq(tip.shown, true)
    local texts = {}
    for i, l in ipairs(tip.lines) do texts[i] = l.text end
    eq(texts, { "Unhappy", "Pet is doing 75% damage", "Losing loyalty", "Diet: Meat, Fish" })
    eq({ tip.lines[1].r, tip.lines[1].g, tip.lines[1].b }, { 1, 1, 1 }, "the title's colour")
    eq({ tip.lines[2].r, tip.lines[2].g, tip.lines[2].b }, { 1, 0.82, 0 }, "a line's colour")
    c._runScript(face, "OnLeave")
    eq(tip.shown, false, "the tooltip stays after the pointer left")
    c.world.petHappiness, c.world.petFood = { 3, 125, 2 }, {}
    c:fire("UNIT_HAPPINESS", "pet")
    c._runScript(face, "OnEnter")
    texts = {}
    for i, l in ipairs(tip.lines) do texts[i] = l.text end
    eq(texts, { "Happy", "Pet is doing 125% damage", "Gaining loyalty", "Diet: None" })
    c._runScript(face, "OnLeave")
    c.world.petHappiness = { 2, 100, 0 }
    c:fire("UNIT_HAPPINESS", "pet")
    c._runScript(face, "OnEnter")
    eq(#tip.lines, 3, "no loyalty line while it neither grows nor falls")
    c._runScript(face, "OnLeave")
    -- No happiness to show (the game answers nothing): hidden, said.
    c.world.petHappiness = nil
    c:fire("UNIT_HAPPINESS", "pet")
    eq(face:IsShown(), false)
    eq(noted(c, "happiness: none"), 1)
    -- The pet goes: the face goes with the pet bar.
    c.world.petHappiness = { 3, 125, 1 }
    c:fire("UNIT_HAPPINESS", "pet")
    eq(face:IsVisible(), true)
    c.world.units.pet, c.world.petHappiness = nil, nil
    c:fire("UNIT_PET", "player")
    eq(face:IsVisible(), false, "the face shows without a pet")
    -- Only the tooltip's own methods were called on GameTooltip, and no Blizzard tooltip helper.
    for _, call in ipairs(c.calls) do
        if call.name:find("^GameTooltip:") then
            check(({ ["GameTooltip:SetOwner"] = 1, ["GameTooltip:SetText"] = 1, ["GameTooltip:AddLine"] = 1,
                ["GameTooltip:Show"] = 1, ["GameTooltip:Hide"] = 1 })[call.name], "a call: " .. call.name)
        end
    end
    Slim:Stop()
    c:assertClean()
end)

test("happiness: a warlock gets nothing made, and the log says so once", function()
    local c, PE, Slim = petClient("WARLOCK", { b24Happy = 1 }, function(x) x.world.petHappiness = { 3, 100, 0 } end)
    check(Slim:Start() == true, "Slim bars did not start")
    eq(marksOf(Slim).happy, nil)
    eq(#markFrames(c), 0)
    eq(eventsHeld(c), 0)
    setRow(PE, "b24Happy", false)
    setRow(PE, "b24Happy", true)
    Slim:Stop()
    Slim:Start()
    eq(#markFrames(c), 0)
    eq(noted(c, "b24Happy: not for a WARLOCK, nothing made"), 1)
    eq(#c:callsTo("C_PetInfo.GetPetHappiness"), 0, "the game was asked")
    eq(rowLines(c, "^happiness:"), 0)
    -- A shaman neither, and the hunter-only face is not in the totems' row.
    local c2, PE2, Slim2 = petClient("SHAMAN", { b24Happy = 1 })
    Slim2:Start()
    eq(marksOf(Slim2).happy, nil)
    eq(noted(c2, "b24Happy: not for a SHAMAN, nothing made"), 1)
    c:assertClean()
    c2:assertClean()
end)

test("pet power: a hunter's focus strip and a warlock's mana strip, fed as the game gave them (a hidden value goes in as it came)", function()
    local POWER_FOCUS, POWER_MANA = { 1.00, 0.50, 0.25, 1 }, { 0.20, 0.40, 1.00, 1 }
    for _, case in ipairs({ { "HUNTER", "FOCUS", POWER_FOCUS, 40, 100 }, { "WARLOCK", "MANA", POWER_MANA, 70, 200 } }) do
        local class, token, colour, now, most = case[1], case[2], case[3], case[4], case[5]
        local c, PE, Slim = petClient(class, { b24PetPower = 1 })
        check(Slim:Start() == true, class .. ": Slim bars did not start")
        local strip = marksOf(Slim).petPower
        check(strip ~= nil, class .. ": no strip")
        local s = stOf(c, strip)
        eq(s.type, "StatusBar")
        eq(s.barColor, colour, class .. ": colour")
        eq({ s.barMin, s.barMax, s.barValue }, { 0, most, now }, class .. ": fed")
        eq(strip:IsVisible(), true, class .. ": shown with the pet bar")
        -- Inside the pet bar's bottom, above its line, the bar's width less 2, 3 tall.
        local bar = placeOf(c, petBar(Slim).frame)
        sameRect(placeOf(c, strip), { bar[1] + 1, bar[2] + 1, bar[3] - 1, bar[2] + 4 }, class .. ": strip spot")
        check(s.level > stOf(c, petBar(Slim).health).level, class .. ": the strip is under the health fill")
        eq(noted(c, "pet power: " .. token), 1, class)
        c.world.units.pet.power = now - 10
        c:fire("UNIT_POWER_UPDATE", "pet", token)
        eq(s.barValue, now - 10, class .. ": after an update")
        c:fire("UNIT_POWER_UPDATE", "player", token) -- not the pet's
        c.world.units.pet.powerMax = most + 50
        c:fire("UNIT_MAXPOWER", "pet", token)
        eq(s.barMax, most + 50, class .. ": a new most")
        -- Hidden values: straight into the widget, the very same value.
        c.world.unitSecret = true
        c.world.units.pet.power = 33
        c:fire("UNIT_POWER_UPDATE", "pet", token)
        check(c.world.secrets[s.barValue], class .. ": the value is not the game's hidden one")
        eq(c.secretValue[s.barValue], 33, class)
        c.world.unitSecret = false
        -- A new kind of power: the colour follows, said once.
        c.world.units.pet.powerToken = "RAGE"
        c:fire("UNIT_DISPLAYPOWER", "pet")
        eq(s.barColor, { 1, 0, 0, 1 }, class .. ": rage")
        eq(noted(c, "pet power: RAGE"), 1, class)
        eq(noted(c, "pet power: " .. token), 1, class .. ": said again")
        Slim:Stop()
        eq(strip:IsVisible(), false, class .. ": after Stop")
        c:assertClean()
    end
    -- A shaman: nothing.
    local c, PE, Slim = petClient("SHAMAN", { b24PetPower = 1 })
    Slim:Start()
    eq(marksOf(Slim).petPower, nil)
    eq(noted(c, "b24PetPower: not for a SHAMAN, nothing made"), 1)
    c:assertClean()
end)

test("pet attack: the pulse plays only between start and stop; Off and Stop end it; no OnUpdate", function()
    local c, PE, Slim = petClient("HUNTER", { b24PetPower = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local pulse = marksOf(Slim).pulse
    local p = stOf(c, pulse)
    local glow = p.parent -- the edge's frame, whose see-through the animation moves
    local g = stOf(c, glow)
    eq(g.alpha, 0, "see-through while the pet does not attack")
    eq(p.looping, "BOUNCE")
    eq(#p.anims, 1)
    local a = stOf(c, p.anims[1])
    eq({ a.type, a.fromAlpha, a.toAlpha, a.duration }, { "Alpha", 0, 0.75, 0.5 })
    -- A red edge 2 wide just inside the bar's 1-unit line: four textures, each in that ring, so
    -- nothing lies over the inside of the bar (the name, the health); the strip is drawn over it.
    local bar = placeOf(c, petBar(Slim).frame)
    sameRect(placeOf(c, glow), bar, "the edge's frame")
    local ring = { bar[1] + 1, bar[2] + 1, bar[3] - 1, bar[4] - 1 }
    local inner = { bar[1] + 3, bar[2] + 3, bar[3] - 3, bar[4] - 3 }
    eq(#g.regions, 4, "the edge's textures")
    local area = 0
    for i, t in ipairs(g.regions) do
        local ts = stOf(c, t)
        eq(ts.color, { 1, 0.16, 0.16, 1 }, "edge " .. i .. ": red")
        local r = placeOf(c, t)
        within(r, ring, "edge " .. i)
        close(math.min(r[3] - r[1], r[4] - r[2]), 2, "edge " .. i .. ": 2 wide")
        -- No part of it inside the inner rectangle.
        local overlapW = math.min(r[3], inner[3]) - math.max(r[1], inner[1])
        local overlapH = math.min(r[4], inner[4]) - math.max(r[2], inner[2])
        check(overlapW <= 1e-6 or overlapH <= 1e-6, "edge " .. i .. " lies over the inside of the bar")
        area = area + (r[3] - r[1]) * (r[4] - r[2])
    end
    -- The four make the whole ring once (no gap, no overlap).
    close(area, (ring[3] - ring[1]) * (ring[4] - ring[2]) - (inner[3] - inner[1]) * (inner[4] - inner[2]), "the ring's area")
    -- Layers: the health fill, then the edge, then the power strip.
    check(stOf(c, marksOf(Slim).petPower).level > g.level, "the edge lies over the power strip")
    check(g.level > stOf(c, petBar(Slim).health).level, "the edge is under the health fill")
    eq(p.playing == true, false, "playing before the attack")
    c:fire("PET_ATTACK_START")
    eq(p.playing == true, true)
    eq(noted(c, "pet attack: start"), 1)
    local before = c.stats.addonOnUpdate
    c:advance(3)
    eq(p.playing == true, true, "the pulse ended by itself in the attack")
    check((p.loops or 0) >= 5, "the pulse does not go back and forth")
    eq(c.stats.addonOnUpdate, before, "an OnUpdate of ours ran")
    eq(addOnUpdates(c), 0)
    c:fire("PET_ATTACK_START") -- again: no second line
    eq(noted(c, "pet attack: start"), 1)
    c:fire("PET_ATTACK_STOP")
    eq(p.playing == true, false)
    eq(g.alpha, 0)
    eq(noted(c, "pet attack: stop"), 1)
    c:fire("PET_ATTACK_STOP")
    eq(noted(c, "pet attack: stop"), 1, "a stop without a start")
    -- A new pet (or none) ends it.
    c:fire("PET_ATTACK_START")
    c:fire("UNIT_PET", "player")
    eq(p.playing == true, false, "after UNIT_PET")
    eq(g.alpha, 0)
    -- The row Off ends it, and On again does not start it.
    c:fire("PET_ATTACK_START")
    setRow(PE, "b24PetPower", false)
    eq(p.playing == true, false, "after Off")
    eq(g.alpha, 0)
    c:fire("PET_ATTACK_START")
    eq(p.playing == true, false, "heard while Off")
    setRow(PE, "b24PetPower", true)
    eq(p.playing == true, false, "after On")
    -- A Stop of the bars ends it.
    c:fire("PET_ATTACK_START")
    Slim:Stop()
    eq(p.playing == true, false, "after Stop")
    eq(g.alpha, 0)
    eq(noted(c, "pet attack: start"), 4)
    eq(noted(c, "pet attack: stop"), 4)
    c:assertClean()
end)

-- Totems: a slot with one and one without, as the game's TotemFrame lays them out.
local function searing() return { name = "Searing Totem", start = 1000, duration = 60, icon = 135825 } end
local function stoneskin() return { name = "Stoneskin Totem", start = 1005, duration = 120, icon = 136098 } end
local function cdCallsOf(c, cd)
    local out = {}
    for _, call in ipairs(c.cdCalls) do if call.frame == cd then out[#out + 1] = call end end
    return out
end
local function cooldownOf(c, slot)
    for _, ch in ipairs(stOf(c, slot).children) do
        if stOf(c, ch).type == "Cooldown" then return ch end
    end
end
local function iconOf(c, slot)
    for _, r in ipairs(stOf(c, slot).regions) do
        if stOf(c, r).layer == "ARTWORK" then return r end
    end
end

test("totems: a shaman's four slots, faint without a totem, each cooldown set from GetTotemInfo; none takes a tap", function()
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, function(x)
        x.world.totems = { [1] = searing(), [3] = stoneskin() }
    end)
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    local slots = marksOf(Slim).totems
    eq(#slots, 4)
    local bar = placeOf(c, petBar(Slim).frame)
    for i, slot in ipairs(slots) do
        local r = placeOf(c, slot)
        sameRect(r, { bar[1] + (i - 1) * 19, bar[2], bar[1] + (i - 1) * 19 + 17, bar[2] + 17 }, "slot " .. i)
        within(r, bar, "slot " .. i)
        eq(slot:IsVisible(), true, "slot " .. i .. " shows (no pet)")
        local cd = cooldownOf(c, slot)
        check(cd ~= nil, "slot " .. i .. ": no Cooldown")
        eq(stOf(c, cd).hideNumbers, false, "slot " .. i .. ": its numbers")
    end
    eq(stOf(c, slots[1]).alpha, 1)
    eq(stOf(c, iconOf(c, slots[1])).texture, 135825)
    local cd1 = cooldownOf(c, slots[1])
    local calls = cdCallsOf(c, cd1)
    eq(calls[#calls].method, "SetCooldownFromDurationObject")
    eq(calls[#calls].args[1], { duration = 60, start = 1000 }, "the slot's duration object")
    eq(#c:callsTo("GetTotemDuration"), 2, "asked for each totem")
    eq(c:callsTo("GetTotemDuration")[1].args[1], 1)
    eq(cd1:IsShown(), true)
    -- Cooldown:SetCooldown (documented as protected) is never called.
    for _, call in ipairs(c.cdCalls) do check(call.method ~= "SetCooldown", "SetCooldown was called") end
    eq(stOf(c, slots[2]).alpha, 0.25, "an empty slot is faint")
    eq(stOf(c, iconOf(c, slots[2])).texture, nil)
    eq(cooldownOf(c, slots[2]):IsShown(), false)
    eq(stOf(c, slots[3]).alpha, 1)
    eq(stOf(c, iconOf(c, slots[3])).texture, 136098)
    eq(noted(c, "totems: 2 up"), 1)
    -- No tap: only the guard takes the pointer.
    for _, rec in ipairs(markFrames(c)) do
        if rec.frame ~= marksOf(Slim).totemGuard then check(rec.mouse ~= true, "a frame of the totems takes a tap") end
    end
    -- No OnUpdate of ours: the game counts the time.
    eq(addOnUpdates(c), 0)
    -- A totem dropped, one gone.
    totemsAt(c, { [1] = searing(), [2] = stoneskin(), [4] = searing() })
    eq(noted(c, "totems: 3 up"), 1)
    eq(stOf(c, slots[3]).alpha, 0.25)
    eq(stOf(c, slots[2]).alpha, 1)
    totemsAt(c, { [1] = searing(), [2] = stoneskin(), [4] = searing() })
    eq(noted(c, "totems: 3 up"), 1, "said again without a change")
    -- A shown pet bar wins the row; gone again, the totems are back.
    c.world.units.pet = imp()
    c:fire("UNIT_PET", "player")
    eq(petBar(Slim).frame:IsVisible(), true)
    eq(slots[1]:IsVisible(), false, "the totems show over a shown pet bar")
    c.world.units.pet = nil
    c:fire("UNIT_PET", "player")
    eq(slots[1]:IsVisible(), true)
    -- Hidden by the game: the slots stay, one line.
    c.world.totemsHidden = true
    totemsAt(c, { [1] = searing() })
    eq(noted(c, "totems: hidden by the game"), 1)
    eq(stOf(c, slots[2]).alpha, 1, "a hidden slot changed")
    c.world.totemsHidden = false
    -- A hidden duration object goes in as it came, the very same value.
    c.world.totemDurationHidden = true
    totemsAt(c, { [1] = searing() })
    local last = cdCallsOf(c, cd1)
    last = last[#last]
    eq(last.method, "SetCooldownFromDurationObject")
    check(c.world.secrets[last.args[1]], "the duration object is not the game's hidden one")
    eq(c.secretValue[last.args[1]].duration, 60)
    eq(cd1:IsShown(), true)
    c.world.totemDurationHidden = false
    -- No duration object at all: the time is cleared, said once; the totem still shows.
    c.world.totemDurationNil = true
    local before = #cdCallsOf(c, cd1)
    totemsAt(c, { [1] = searing() })
    local after = cdCallsOf(c, cd1)
    eq(#after, before + 1)
    eq(after[#after].method, "Clear", "a nil was passed on")
    eq(stOf(c, slots[1]).alpha, 1)
    eq(noted(c, "totems: a totem's time could not be shown"), 1)
    c.world.totemDurationNil = false
    for _, call in ipairs(c.cdCalls) do check(call.method ~= "SetCooldown", "SetCooldown was called") end
    -- A hunter or a warlock: nothing made.
    for _, class in ipairs({ "HUNTER", "WARLOCK" }) do
        local c2, PE2, Slim2 = petClient(class, { b24Totems = 1 })
        Slim2:Start()
        eq(marksOf(Slim2).totems, nil, class)
        eq(noted(c2, "b24Totems: not for a " .. class .. ", nothing made"), 1, class)
        eq(#c2:callsTo("GetTotemInfo"), 0, class)
        c2:assertClean()
    end
    Slim:Stop()
    c:assertClean()
end)

-- Every point (each 2 units, and the far edges) of a rectangle { l, b, r, t } in UIParent units,
-- inside the guard's rectangle or one of the others given.
local function covered(rect, guards, what)
    local function under(x, y)
        for _, g in ipairs(guards) do
            if x >= g[1] - 1e-6 and x <= g[3] + 1e-6 and y >= g[2] - 1e-6 and y <= g[4] + 1e-6 then return true end
        end
        return false
    end
    local xs, ys = {}, {}
    local x = rect[1]
    while x < rect[3] do xs[#xs + 1] = x x = x + 2 end
    xs[#xs + 1] = rect[3]
    local y = rect[2]
    while y < rect[4] do ys[#ys + 1] = y y = y + 2 end
    ys[#ys + 1] = rect[4]
    for _, px in ipairs(xs) do
        for _, py in ipairs(ys) do
            if not under(px, py) then
                check(false, what .. ": the point " .. px .. ", " .. py .. " is not under the guard")
                return
            end
        end
    end
end
local function uiRect(c, w)
    local l, r, t, b = c._rect(w)
    return { l, b, r, t }
end

test("totems: every point of the game's totem buttons lies under the guard", function()
    local full = { [1] = searing(), [2] = stoneskin(), [3] = searing(), [4] = stoneskin() }
    local function some(n)
        local t = {}
        for i = 1, n do t[i] = full[i] end
        return t
    end
    local function check4(c, Slim, n, what)
        local guard = marksOf(Slim).totemGuard
        eq(guard:IsVisible(), true, what .. ": the guard shows")
        local gs = stOf(c, guard)
        eq({ gs.strata, gs.mouse }, { "MEDIUM", true }, what)
        eq(gs.level, stOf(c, gs.parent).level + 1, what .. ": the guard's level")
        local g = uiRect(c, guard)
        -- The buttons rise 2 above their frame (TotemFrame.xml:61, topPadding -2), into the player
        -- frame, whose own guard is there.
        local player = uiRect(c, Slim.view.guards.player)
        eq(Slim.view.guards.player:IsVisible(), true, what .. ": the player frame's guard")
        covered(uiRect(c, c.env.TotemFrame), { g }, what .. ": TotemFrame")
        local shown = 0
        for i, b in ipairs(c.totemButtons) do
            if b:IsShown() then
                shown = shown + 1
                covered(uiRect(c, b), { g, player }, what .. ": button " .. i)
                local r = uiRect(c, b)
                covered({ r[1], r[2], r[3], r[4] - 2 }, { g }, what .. ": button " .. i .. " below its frame's top")
            end
        end
        eq(shown, n, what .. ": buttons laid out")
    end
    -- Placed with the totems already down.
    for n = 1, 4 do
        local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, function(x) x.world.totems = some(n) end)
        c:layoutTotems()
        check(Slim:Start() == true, "Slim bars did not start")
        check4(c, Slim, n, n .. " at the start")
        eq(rowLines(c, "^totems: guard placed: BOTTOMLEFT x %d"), 1, "the guard's line")
        c:assertClean()
    end
    -- Placed out of a fight with no totem, then dropped one by one in a fight: the guard keeps
    -- its place and covers each.
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local guard = marksOf(Slim).totemGuard
    local before = uiRect(c, guard)
    c.world.inCombat = true
    c:fire("PLAYER_REGEN_DISABLED")
    for n = 1, 4 do
        totemsAt(c, some(n))
        eq(uiRect(c, guard), before, n .. " in a fight: the guard moved")
        check4(c, Slim, n, n .. " in a fight")
    end
    c.world.inCombat = false
    c:fire("PLAYER_REGEN_ENABLED")
    eq(noted(c, "totems: 4 up"), 1)
    eq(rowLines(c, "^totems: guard placed"), 1, "the guard's line is said once a session")
    -- Out of the fight it is placed again at the next update (with the frame's own place).
    totemsAt(c, some(4))
    check4(c, Slim, 4, "after the fight")
    c:assertClean()
end)

-- Every point of the game's TotemFrame and of each shown totem button under the totem guard or
-- the player frame's guard (the buttons rise 2 into the player frame).
local function totemsGuarded(c, Slim, what)
    local g = uiRect(c, marksOf(Slim).totemGuard)
    local player = uiRect(c, Slim.view.guards.player)
    eq(marksOf(Slim).totemGuard:IsVisible(), true, what .. ": the guard shows")
    covered(uiRect(c, c.env.TotemFrame), { g }, what .. ": TotemFrame")
    for i, b in ipairs(c.totemButtons) do
        if b:IsShown() then covered(uiRect(c, b), { g, player }, what .. ": button " .. i) end
    end
end

-- Moves the game's player frame (as Edit Mode or a new Spell panel size does), straight in the
-- stand-in's state: the addon itself never moves it.
local function movePlayerFrame(c, dy)
    local p = stOf(c, c.env.PlayerFrame).points[1]
    p.y = p.y + dy
end

test("totems: the guard follows the player frame when the layout places the guards again", function()
    local full = { [1] = searing(), [2] = stoneskin(), [3] = searing(), [4] = stoneskin() }
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, function(x) x.world.totems = full end)
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    totemsGuarded(c, Slim, "at the start")
    local before = uiRect(c, marksOf(Slim).totemGuard)
    -- A new placement by the layout (an Edit Mode layout update, a new Spell panel size): the
    -- layout calls Start again while the bars run.
    movePlayerFrame(c, 60)
    check(Slim:Start() == true, "Start while running")
    local after = uiRect(c, marksOf(Slim).totemGuard)
    close(after[2] - before[2], 60, "the guard moved up with the player frame")
    totemsGuarded(c, Slim, "after the layout placed again")
    -- The world loaded again: the slim bars' check out of a fight places it again too.
    movePlayerFrame(c, -30)
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(0.1)
    close(uiRect(c, marksOf(Slim).totemGuard)[2] - after[2], -30, "the guard after the world loaded")
    totemsGuarded(c, Slim, "after the world loaded")
    -- Row Off: placing the guards again does not bring the totem guard back.
    setRow(PE, "b24Totems", false)
    movePlayerFrame(c, 10)
    Slim:Start()
    eq(marksOf(Slim).totemGuard:IsShown(), false, "the guard came back while the row is Off")
    c:assertClean()
end)

-- Makes the player's power bar raise when it is coloured, n times (as slimbars_test.lua).
local function breakBars(c, Slim, n)
    rawset(Slim.view.bars.player.power, "SetStatusBarColor", function() error("boom") end)
    local kinds = { "RAGE", "ENERGY", "FOCUS", "RAGE" }
    for i = 1, n do
        c.world.units.player.powerToken = kinds[i]
        c:fire("UNIT_DISPLAYPOWER", "player")
    end
end

test("totems: after Slim bars' third error in a fight the guard stays up until the game's frames are back", function()
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, function(x) x.world.totems = { [1] = searing(), [2] = stoneskin() } end)
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    local guard = marksOf(Slim).totemGuard
    c:enterCombat()
    breakBars(c, Slim, 3)
    eq(noted(c, "slim bars: turned off after 3 errors"), 1)
    eq(c._state(c.env.PlayerFrame).alpha, 0, "the game's frame is still invisible")
    eq(Slim.view.guards.player:IsVisible(), true, "the player frame's guard")
    eq(guard:IsVisible(), true, "the totem guard went while the totem buttons are invisible")
    eq(marksOf(Slim).totems[1]:IsVisible(), false, "the totems still show")
    eq(eventsHeld(c), 0, "the totems still hold events")
    totemsGuarded(c, Slim, "in the fight")
    -- The fight ends: the game's frames come back, and every guard goes.
    c:leaveCombat()
    c:advance(0.1)
    eq(c._state(c.env.PlayerFrame).alpha, 1)
    eq(Slim.view.guards.player:IsShown(), false)
    eq(guard:IsShown(), false, "the totem guard stayed after the game's frames came back")
    -- The ordinary Stop (no error) takes it down at once.
    local c2, PE2, Slim2 = petClient("SHAMAN", { b24Totems = 1 })
    Slim2:Start()
    Slim2:Stop()
    eq(marksOf(Slim2).totemGuard:IsShown(), false)
    c2:assertClean()
end)

test("totems: row Off hides the guard and holds no event", function()
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, function(x) x.world.totems = { [1] = searing() } end)
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    local guard, slots = marksOf(Slim).totemGuard, marksOf(Slim).totems
    eq(guard:IsVisible(), true)
    local _, names = eventsHeld(c)
    check(names.PLAYER_TOTEM_UPDATE and names.PLAYER_ENTERING_WORLD, "the totems' events are not held")
    setRow(PE, "b24Totems", false)
    eq(guard:IsShown(), false, "the guard after Off")
    eq(slots[1]:IsVisible(), false, "the totems after Off")
    eq(eventsHeld(c), 0)
    local calls = #c:callsTo("GetTotemInfo")
    c:fire("PLAYER_TOTEM_UPDATE", 1)
    eq(#c:callsTo("GetTotemInfo"), calls, "asked while Off")
    -- Stop hides it too.
    setRow(PE, "b24Totems", true)
    eq(guard:IsShown(), true)
    Slim:Stop()
    eq(guard:IsShown(), false, "the guard after Stop")
    eq(eventsHeld(c), 0)
    c:assertClean()
    -- The row first turned On in a fight: the guard is placed when the fight ends.
    local c2, PE2, Slim2 = petClient("SHAMAN", {}, function(x) x.world.totems = { [1] = searing() } end)
    c2:layoutTotems()
    check(Slim2:Start() == true, "Slim bars did not start")
    c2.world.inCombat = true
    c2:fire("PLAYER_REGEN_DISABLED")
    setRow(PE2, "b24Totems", true)
    local guard2 = marksOf(Slim2).totemGuard
    eq(guard2:IsShown(), false, "a guard with no place shows")
    eq(rowLines(c2, "^totems: guard placed"), 0)
    c2.world.inCombat = false
    c2:fire("PLAYER_REGEN_ENABLED")
    c2:advance(0.1)
    eq(guard2:IsVisible(), true, "the guard after the fight")
    eq(rowLines(c2, "^totems: guard placed"), 1)
    c2:assertClean()
end)

-- The layout on with Slim bars and Arrange (as arrange_test.lua's client), for a class.
local function arrangeClient(class, rows)
    local ctrl = { arrange = 1, slim = 1, arrangeBase = 2 }
    for k, v in pairs(rows) do ctrl[k] = v end
    local c, PE = T.new({ gamepadUI = true, saved = { options = { ctrlLayout = ctrl } }, setup = function(x)
        x.world.layouts = { layouts = {}, activeLayout = 3 }
        x:addUnitFrames()
        classWorld(x, class)
    end })
    PE:SetDebug(true)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE, PE.SlimBars, PE.Arrange
end

test("pet row: each mark lies inside the pet bar or on \"pet happiness\", and moves with the player bar in Arrange", function()
    for _, class in ipairs({ "HUNTER", "SHAMAN" }) do
        local c, PE, Slim, A = arrangeClient(class, ALL_PET_ROWS)
        check(Slim.Running(), class .. ": Slim bars did not start")
        local Plan = PE.LayoutPlan
        local m = marksOf(Slim)
        local function inPet(what)
            local bar = placeOf(c, petBar(Slim).frame)
            if class == "HUNTER" then
                sameRect(placeOf(c, m.happy), Plan.SlimRects()["pet happiness"], what .. ": the face")
                within(placeOf(c, m.petPower), bar, what .. ": the strip")
                within(placeOf(c, stOf(c, m.pulse).parent), bar, what .. ": the glow")
            else
                for i, slot in ipairs(m.totems) do within(placeOf(c, slot), bar, what .. ": slot " .. i) end
            end
            return bar
        end
        local was = inPet(class)
        local face = class == "HUNTER" and placeOf(c, m.happy) or placeOf(c, m.totems[1])
        local guard = uiRect(c, m.totemGuard or Slim.view.guards.player)
        eq(A:ToggleStep(), 10)
        eq(A:Step("player bar", -1, 0), true)
        eq(A:Step("player bar", 0, 1), true)
        local now = inPet(class .. " moved")
        sameRect(now, { was[1] - 10, was[2] + 10, was[3] - 10, was[4] + 10 }, class .. ": the pet bar moved")
        local after = class == "HUNTER" and placeOf(c, m.happy) or placeOf(c, m.totems[1])
        sameRect(after, { face[1] - 10, face[2] + 10, face[3] - 10, face[4] + 10 }, class .. ": the mark moved")
        if class == "SHAMAN" then eq(uiRect(c, m.totemGuard), guard, "the guard is over the game's buttons, not ours") end
        c:assertClean()
    end
end)

test("pet row: On, Off, On leaves no pulse, no strip and no guard behind", function()
    for _, class in ipairs({ "HUNTER", "SHAMAN" }) do
        local c, PE, Slim = petClient(class, ALL_PET_ROWS, function(x) x.world.totems = { [2] = searing() } end)
        c:layoutTotems()
        check(Slim:Start() == true, class .. ": Slim bars did not start")
        local m = marksOf(Slim)
        if class == "HUNTER" then c:fire("PET_ATTACK_START") end
        local frames = #markFrames(c)
        for _, row in ipairs({ "b24Happy", "b24PetPower", "b24Totems" }) do setRow(PE, row, false) end
        local function nothingShows(what)
            eq(eventsHeld(c), 0, what .. ": events")
            for _, rec in ipairs(markFrames(c)) do
                if rec.parent ~= nil then check(not rec.frame:IsVisible(), what .. ": a mark's frame still shows") end
            end
            if m.pulse then
                eq(stOf(c, m.pulse).playing == true, false, what .. ": the pulse")
                eq(stOf(c, stOf(c, m.pulse).parent).alpha, 0, what .. ": the glow")
            end
        end
        nothingShows(class .. " Off")
        for _, row in ipairs({ "b24Happy", "b24PetPower", "b24Totems" }) do setRow(PE, row, true) end
        eq(#markFrames(c), frames, class .. ": made again")
        if m.pulse then eq(stOf(c, m.pulse).playing == true, false, class .. ": the pulse after On") end
        if m.totemGuard then eq(m.totemGuard:IsShown(), true, class .. ": the guard after On") end
        for _, row in ipairs({ "b24Happy", "b24PetPower", "b24Totems" }) do setRow(PE, row, false) end
        nothingShows(class .. " Off again")
        -- With the rows On, a Stop of the bars leaves nothing either.
        for _, row in ipairs({ "b24Happy", "b24PetPower", "b24Totems" }) do setRow(PE, row, true) end
        if class == "HUNTER" then c:fire("PET_ATTACK_START") end
        Slim:Stop()
        nothingShows(class .. " Stop")
        c:assertClean()
    end
end)

return { known = KNOWN_FAILURES }
