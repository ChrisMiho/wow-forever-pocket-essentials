-- Rules for the marks' frame of 0.24.0 (SlimMarks.lua): what a mark part may make, hold and call,
-- and when. Source: docs/superpowers/specs/2026-11-30-0.24.0-batch.md ("How it is built and
-- tested", 4 to 6) and the plan's Task 0 (docs/superpowers/plans/2026-11-30-0.24.0-batch.md).
-- A test part registered through Marks.Part stands in for a mark; the marks of later tasks are
-- tested in their own files. Fresh client and addon per test; PE.SlimBars is started directly.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {}

-- (as slimbars_test.lua)
local function new(opts)
    opts = opts or {}
    local c, PE = T.new({ saved = opts.saved, gamepadUI = opts.gamepadUI, setup = function(c)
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

-- 0.29.0: a mark has no switch of its own any more (a part starts with Slim bars), so a test part
-- has a name that no mark has (TEST_ROW, TEST_ROW2).
local TEST_ROW, TEST_ROW2 = "peTestRow", "peTestRow2"

-- A test part: counts each of its calls; o.raise makes its event handler raise.
local function testPart(Marks, o)
    o = o or {}
    local p = { built = 0, on = 0, off = 0, events = {}, views = {} }
    Marks.Part({
        name = o.row or TEST_ROW,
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

-- (Second review of 0.26.0: the line is said only with the layout on; Slim bars saved Off.)
local function layoutOnSlimOff()
    local file = saved({ slim = 0 })
    file.enabled = { ctrlLayout = true }
    return { gamepadUI = true, saved = file, setup = function(c) c.world.layouts = { layouts = {}, activeLayout = 3 } end }
end

test("marks: with Slim bars Off a part makes nothing", function()
    local c, PE, Slim, Marks = new(layoutOnSlimOff())
    local p = testPart(Marks)
    eq(#markFrames(c), 0)
    eq({ p.built, p.on, p.off }, { 0, 0, 0 })
    c:assertClean()
end)

-- The events held by the mark frames made after the first `from` (a test part's own frame).
local function heldSince(c, from)
    local n, names = 0, {}
    for i, rec in ipairs(markFrames(c)) do
        if i > from then for event in pairs(rec.events) do n, names[event] = n + 1, true end end
    end
    return n, names
end

test("marks: a part is built the first time Slim bars run; its events are held only while they run; Stop drops them", function()
    local c, PE, Slim, Marks = new()
    check(Slim:Start() == true, "Slim bars did not start")
    eq(Slim.Running(), true)
    local base = #markFrames(c) -- the built-in marks' own frames
    local p = testPart(Marks)
    eq({ p.built, #markFrames(c) }, { 1, base + 1 }, "built when it was made, with Slim bars running")
    eq({ p.built, p.on, p.off }, { 1, 1, 0 })
    eq(#markFrames(c), base + 1, "one listening frame")
    check(p.views[1] == Slim.view, "build was not given the slim bars' view")
    local n, names = heldSince(c, base)
    eq(n, 2)
    check(names.PLAYER_TARGET_CHANGED and names.UNIT_HEALTH, "the part's events are not held")
    c.world.units.target = kobold()
    c:fire("PLAYER_TARGET_CHANGED")
    c:fire("UNIT_HEALTH", "target")
    c:fire("UNIT_HEALTH", "player") -- not its unit
    eq(p.events, { { "PLAYER_TARGET_CHANGED" }, { "UNIT_HEALTH", "target" } })
    -- Stop drops them with the bars (every part's); a new Start brings them back.
    Slim:Stop()
    eq(Slim.Running(), false)
    eq({ p.on, p.off }, { 1, 1 })
    eq(eventsHeld(c), 0)
    check(Slim:Start() == true, "Slim bars did not start again")
    eq({ p.built, p.on, p.off }, { 1, 2, 1 })
    eq(heldSince(c, base), 2)
    Slim:Stop()
    c:assertClean()
end)

test("marks: a part for another class is not built, and the log says so once", function()
    local warrior = { saved = saved({ [TEST_ROW] = 1, [TEST_ROW2] = 1 }), setup = function(c) c.world.class = "WARRIOR" end }
    -- The built-in marks a warrior gets, as a measure.
    local c0, _, Slim0 = new(warrior)
    check(Slim0:Start() == true, "Slim bars did not start")
    local base = #markFrames(c0)
    local c, PE, Slim, Marks = new(warrior)
    local rogue = testPart(Marks, { classes = { ROGUE = true, DRUID = true } })
    local anyone = testPart(Marks, { row = TEST_ROW2 })
    check(Slim:Start() == true, "Slim bars did not start")
    eq({ rogue.built, rogue.on }, { 0, 0 })
    eq({ anyone.built, anyone.on }, { 1, 1 }, "a part for every class")
    eq(noted(c, TEST_ROW .. ": not for a WARRIOR, nothing made"), 1)
    eq(#markFrames(c), base + 1, "only the part for every class has a frame")
    Slim:Stop()
    Slim:Start()
    eq(rogue.built, 0)
    eq(noted(c, TEST_ROW .. ": not for a WARRIOR, nothing made"), 1)
    eq(#c:callsTo("UnitClassBase"), 1, "the class is read once a session")
    eq(c:callsTo("UnitClassBase")[1].args[1], "player")
    -- A class that is right: built.
    local c2, PE2, Slim2, Marks2 = new({ saved = saved({ [TEST_ROW] = 1 }), setup = function(x) x.world.class = "ROGUE" end })
    local rogue2 = testPart(Marks2, { classes = { ROGUE = true, DRUID = true } })
    Slim2:Start()
    eq({ rogue2.built, rogue2.on }, { 1, 1 })
    -- A class the game does not tell (hidden or missing): no class part, one line.
    for _, hidden in ipairs({ true, false }) do
        local c3, PE3, Slim3, Marks3 = new({ saved = saved({ [TEST_ROW] = 1 }), setup = function(x)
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
    local c, PE, Slim, Marks = new({ saved = saved({ [TEST_ROW] = 1 }) })
    local p = testPart(Marks, { raise = true })
    local other = testPart(Marks, { row = TEST_ROW2 })
    Slim:Start()
    eq(p.on, 1)
    c:fire("PLAYER_TARGET_CHANGED")
    c:fire("PLAYER_TARGET_CHANGED")
    eq(noted(c, TEST_ROW .. ": turned off after 3 errors"), 0, "after two")
    c:fire("PLAYER_TARGET_CHANGED")
    eq(noted(c, TEST_ROW .. ": turned off after 3 errors"), 1)
    eq(p.off, 1, "off() was not called")
    local _, names = eventsHeld(c)
    eq(errorCount(PE), 3, "each error is in the error log")
    -- Its events are gone; the other part still holds its own.
    c:fire("PLAYER_TARGET_CHANGED")
    eq(errorCount(PE), 3, "a fourth error")
    check(names.PLAYER_TARGET_CHANGED, "the other part lost its events")
    eq(#other.events, 4)
    -- Stopped for the session: a Stop and a Start do not bring it back.
    Slim:Stop()
    Slim:Start()
    eq(p.on, 1)
    c:fire("PLAYER_TARGET_CHANGED")
    eq(errorCount(PE), 3)
    eq(noted(c, TEST_ROW .. ": turned off after 3 errors"), 1)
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
    -- A mark row On (the combo points; a warrior gets no part): the marks are not idle, so the
    -- bars call into them (with every mark row Off and no part built they are skipped).
    local c, PE, Slim, Marks = new({ saved = saved({ b24Combo = 1 }) })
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
    check(Slim:Start() == true, "Slim bars did not start")
    local realCreate = rawget(c.env, "CreateFrame")
    rawset(c.env, "CreateFrame", function() error("no frame today") end)
    local p = testPart(Marks)
    rawset(c.env, "CreateFrame", realCreate)
    check(loggedError(PE, "no frame today"), "the error is not in the error log")
    eq({ p.built, p.on }, { 0, 0 })
    -- Another part is not held up, and the first one starts at the next Start.
    local other = testPart(Marks, { row = TEST_ROW2 })
    eq({ other.built, other.on }, { 1, 1 })
    Slim:Stop()
    Slim:Start()
    eq({ p.built, p.on }, { 1, 1 })
end)

-- (Saved files with the Debug log on at login.)
local function loginSaved(rows, extra)
    local file = saved(rows)
    file.debug = { on = true, lines = {}, next = 1 }
    for k, v in pairs(extra or {}) do file.options.ctrlLayout[k] = v end
    return file
end

test("marks: each mark says once at login that Slim bars is off, with the layout on and Slim bars saved Off", function()
    -- (Second review of 0.26.0: with the layout on; Slim bars saved Off.)
    local file = loginSaved({}, { slim = 0 })
    file.enabled = { ctrlLayout = true }
    local c, PE = T.new({ gamepadUI = true, saved = file, setup = function(x) x.world.layouts = { layouts = {}, activeLayout = 3 } end })
    -- 0.29.0: every mark is built in, so each says it once, under its own name.
    for _, name in ipairs({ "combo", "happy", "aggro", "elite", "pvp", "marks", "cast", "petPower", "totems", "states", "debuffs" }) do
        eq(noted(c, name .. ": Slim bars is off, the game's own frame shows it"), 1, name)
    end
    -- After the login lines.
    local all = rawget(c.env, "PocketEssentialsDB").debug.lines
    local batch, mark
    for i, l in ipairs(all) do
        if l:find("core: layout settings:", 1, true) then batch = i end -- 0.26.0: it stands where the batch lines stood
        if l:find("combo: Slim bars is off", 1, true) then mark = i end
    end
    check(batch and mark and mark > batch, "not after the login lines")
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
    eq(noted(c3, "combo: Slim bars is off, the game's own frame shows it"), 0)
    c:assertClean()
    c3:assertClean()
end)

-- Final review 2 (A1): the login check looks at the rows first. With every mark row Off it asks
-- nothing of the layout (whose blocked check reads the Gamepad UI style): Slim bars saved On
-- makes the same game reads as Slim bars saved Off, as in 0.23.0.
test("marks: every mark row Off, Slim bars saved On without the layout reads no more at login than Slim bars Off", function()
    local function styleReads(slim, gamepadUI)
        local n = 0
        local c = T.new({ gamepadUI = gamepadUI, saved = loginSaved({}, { slim = slim }), setup = function(x)
            local ns = x.env.C_InputInterfaceStyle
            local real = ns.GetCurrentStyle
            ns.GetCurrentStyle = function(...) n = n + 1 return real(...) end
        end })
        c:advance(2)
        c:assertClean()
        return n
    end
    for _, gp in ipairs({ true, false }) do
        local off, on = styleReads(0, gp), styleReads(1, gp)
        eq(on, off, "style reads with Slim bars saved On, Gamepad UI " .. tostring(gp))
    end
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
    -- 0.26.0: the warlock's other pet marks (built in) run; nothing listens for happiness.
    local _, names = eventsHeld(c)
    eq(names.UNIT_HAPPINESS, nil, "the happiness event is held")
    Slim:Stop()
    Slim:Start()
    eq(marksOf(Slim).happy, nil)
    _, names = eventsHeld(c)
    eq(names.UNIT_HAPPINESS, nil, "the happiness event is held after a restart")
    eq(noted(c, "happy: not for a WARLOCK, nothing made"), 1)
    eq(#c:callsTo("C_PetInfo.GetPetHappiness"), 0, "the game was asked")
    eq(rowLines(c, "^happiness:"), 0)
    -- A shaman neither, and the hunter-only face is not in the totems' row.
    local c2, PE2, Slim2 = petClient("SHAMAN", { b24Happy = 1 })
    Slim2:Start()
    eq(marksOf(Slim2).happy, nil)
    eq(noted(c2, "happy: not for a SHAMAN, nothing made"), 1)
    c:assertClean()
    c2:assertClean()
end)

-- 0.35.0 (spec 2.1): the pet bar's name stands clear of the power strip, so a letter's tail (y, g)
-- is never covered. The name is centred on its point; its box is the font's height and the box's
-- bottom is where the tails end.
test("pet 0.35: the name's box clears the power strip at Text 13 and Text 16", function()
    for _, class in ipairs({ "HUNTER", "WARLOCK" }) do
        for _, size in ipairs({ 13, 16 }) do
            local c, PE, Slim = petClient(class, { b24PetPower = 1 })
            PE.LayoutPlan.B25.text.small = size
            check(Slim:Start() == true, class .. ": Slim bars did not start")
            local pet = petBar(Slim)
            local strip = marksOf(Slim).petPower
            check(strip ~= nil, class .. ": no strip")
            local stripTop = placeOf(c, strip)[4]
            local health = placeOf(c, pet.health)
            local s = stOf(c, pet.name)
            check(s.font[2] == size, class .. ": the text size is " .. tostring(s.font[2]))
            local p = s.points[1]
            eq(p.point, "LEFT", "the name hangs from its left middle")
            local bottom = (health[2] + health[4]) / 2 + (p.y or 0) - s.font[2] / 2
            local top = (health[2] + health[4]) / 2 + (p.y or 0) + s.font[2] / 2
            check(bottom >= stripTop - 1e-6, class .. " at " .. size .. ": the name's bottom " .. bottom .. " is under the strip's top " .. stripTop)
            check(top <= health[4] + 1e-6, class .. " at " .. size .. ": the name's top " .. top .. " is over the bar's fill " .. health[4])
            c:assertClean()
        end
    end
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
    eq(noted(c, "petPower: not for a SHAMAN, nothing made"), 1)
    c:assertClean()
end)

test("pet attack: the pulse plays only between start and stop; Stop ends it; no OnUpdate", function()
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
    -- A Stop of the bars ends it.
    c:fire("PET_ATTACK_START")
    Slim:Stop()
    eq(p.playing == true, false, "after Stop")
    eq(g.alpha, 0)
    eq(noted(c, "pet attack: start"), 3)
    eq(noted(c, "pet attack: stop"), 3)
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
    -- 0.26.0: Text at 16 is built in: the slots are 2 apart (Plan.TotemSpec), from the pet bar's
    -- bottom left. 0.31.0 (§2): 22, the bar's height (they were 24 and stood 2 above its top).
    local spec = PE.LayoutPlan.TotemSpec()
    eq({ spec.size, spec.gap }, { 22, 2 })
    local step = spec.size + spec.gap
    for i, slot in ipairs(slots) do
        local r = placeOf(c, slot)
        sameRect(r, { bar[1] + (i - 1) * step, bar[2], bar[1] + (i - 1) * step + 22, bar[2] + 22 }, "slot " .. i)
        within(r, { bar[1], bar[2], bar[3], bar[2] + 22 }, "slot " .. i)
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
    -- Cooldown:SetCooldown (documented as protected) is not called while the duration object works.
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
    for _, call in ipairs(c.cdCalls) do check(call.method ~= "SetCooldown", "SetCooldown was called") end
    -- A hunter or a warlock: nothing made.
    for _, class in ipairs({ "HUNTER", "WARLOCK" }) do
        local c2, PE2, Slim2 = petClient(class, { b24Totems = 1 })
        Slim2:Start()
        eq(marksOf(Slim2).totems, nil, class)
        eq(noted(c2, "totems: not for a " .. class .. ", nothing made"), 1, class)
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

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, 6): when the duration object cannot be used the
-- note says which step failed, and the time comes from GetTotemInfo's start time and length, out
-- of a fight and with plain numbers only.
local function totemTime(setup)
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, setup)
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    local slot = marksOf(Slim).totems[1]
    return c, cooldownOf(c, slot), slot, PE, Slim
end
local function lastCd(c, cd)
    local calls = cdCallsOf(c, cd)
    return calls[#calls]
end
local function numberCalls(c)
    local n = 0
    for _, call in ipairs(c.cdCalls) do if call.method == "SetCooldown" then n = n + 1 end end
    return n
end

test("totems: the duration call raised: the time from the start time and length, the note names the step", function()
    local c, cd, slot = totemTime(function(x)
        x.world.totems = { [1] = searing(), [3] = stoneskin() } -- up at login, not in a fight
        x.world.unitCallFails.GetTotemDuration = true
    end)
    local last = lastCd(c, cd)
    eq(last.method, "SetCooldown")
    eq({ last.args[1], last.args[2] }, { 1000, 60 }, "the start time and length GetTotemInfo gave")
    eq(cd:IsShown(), true)
    eq(stOf(c, slot).alpha, 1)
    eq(numberCalls(c), 2, "each totem")
    eq(rowLines(c, "^totems: a totem's time: the duration call raised; set from the start time and length; the error: .*GetTotemDuration failed$"), 1,
        "once a session, with the error's text")
    eq(rowLines(c, "^totems: a totem's time"), 1)
    totemsAt(c, { [1] = searing() })
    eq(rowLines(c, "^totems: a totem's time"), 1, "said again")
    eq(noted(c, "totems: 2 up"), 1)
    c:assertClean()
end)

test("totems: the duration call returned nothing: the time from the start time and length", function()
    local c, cd = totemTime(function(x)
        x.world.totems = { [1] = searing() }
        x.world.totemDurationNil = true
    end)
    eq(lastCd(c, cd).method, "SetCooldown")
    eq(cd:IsShown(), true)
    eq(noted(c, "totems: a totem's time: the duration call returned nothing; set from the start time and length"), 1)
    c:assertClean()
end)

test("totems: the cooldown call raised: the note has its error; the numbers refused too: cleared, no error", function()
    local c, cd, slot = totemTime(function(x)
        x.world.totems = { [1] = searing() }
        x.world.durationObjectRefused = true
    end)
    eq(lastCd(c, cd).method, "SetCooldown")
    eq(cd:IsShown(), true)
    eq(rowLines(c, "^totems: a totem's time: the cooldown call raised; set from the start time and length; the error: .*Secret values are only allowed"), 1)
    -- Both ways refused: the time is cleared, the totem still shows, another kind of note.
    c.world.cooldownNumbersRefused = true
    totemsAt(c, { [1] = searing() })
    eq(lastCd(c, cd).method, "Clear")
    eq(cd:IsShown(), false)
    eq(stOf(c, slot).alpha, 1)
    eq(rowLines(c, "^totems: a totem's time: the cooldown call raised; the start time and length were refused too; the error: .*Secret values"), 1)
    eq(rowLines(c, "^totems: a totem's time: the start time and length were refused: .*SetCooldown%(%): refused$"), 1)
    eq(rowLines(c, "^totems: a totem's time"), 3)
    totemsAt(c, { [1] = searing() })
    eq(rowLines(c, "^totems: a totem's time"), 3, "said again")
    c:assertClean()
end)

test("totems: a hidden start time or length is never given to the Cooldown", function()
    local c, cd, slot = totemTime(function(x)
        x.world.totems = { [1] = searing() }
        x.world.totemDurationNil = true
        x.world.totemNumbersHidden = true
    end)
    eq(numberCalls(c), 0, "SetCooldown was called with hidden numbers")
    eq(lastCd(c, cd).method, "Clear")
    eq(stOf(c, slot).alpha, 1)
    eq(noted(c, "totems: a totem's time: the duration call returned nothing; left unset, the start time and length are hidden"), 1)
    c:assertClean()
end)

test("totems: in a fight the numbers are not used; the read after the fight sets the time", function()
    local c, cd, slot = totemTime(function(x) x.world.unitCallFails.GetTotemDuration = true end)
    c:enterCombat()
    totemsAt(c, { [1] = searing() })
    eq(numberCalls(c), 0, "SetCooldown was called in a fight")
    eq(lastCd(c, cd).method, "Clear")
    eq(stOf(c, slot).alpha, 1, "the totem still shows")
    eq(rowLines(c, "^totems: a totem's time: the duration call raised; left unset in a fight; the error: "), 1)
    c:leaveCombat()
    local last = lastCd(c, cd)
    eq(last.method, "SetCooldown", "not read again after the fight")
    eq({ last.args[1], last.args[2] }, { 1000, 60 })
    eq(cd:IsShown(), true)
    eq(rowLines(c, "^totems: a totem's time: the duration call raised; set from the start time and length; the error: "), 1)
    c:assertClean()
end)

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

-- The layout on with Slim bars and Arrange (as arrange_test.lua's client), for a class.
local function arrangeClient(class, rows, more)
    local ctrl = { arrange = 1, slim = 1, arrangeBase = 2 }
    for k, v in pairs(rows) do ctrl[k] = v end
    local c, PE = T.new({ gamepadUI = true, saved = { options = { ctrlLayout = ctrl } }, setup = function(x)
        x.world.layouts = { layouts = {}, activeLayout = 3 }
        x:addUnitFrames()
        classWorld(x, class)
        if more then more(x) end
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
                -- 22 high on the 22 high bar (Text at 16; 0.31.0 §2): inside it, on its bottom.
                for i, slot in ipairs(m.totems) do
                    within(placeOf(c, slot), { bar[1], bar[2], bar[3], bar[2] + 22 }, what .. ": slot " .. i)
                end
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

-- 0.26.0: the three rows are built in; a Stop of the bars (the layout or Slim bars off) still
-- leaves nothing behind.
test("pet row: a Stop of the bars leaves no pulse, no strip and no guard behind", function()
    for _, class in ipairs({ "HUNTER", "SHAMAN" }) do
        local c, PE, Slim = petClient(class, ALL_PET_ROWS, function(x) x.world.totems = { [2] = searing() } end)
        c:layoutTotems()
        check(Slim:Start() == true, class .. ": Slim bars did not start")
        local m = marksOf(Slim)
        if class == "HUNTER" then
            c:fire("PET_ATTACK_START")
            eq(stOf(c, m.pulse).playing, true, class .. ": the pulse plays")
        else
            eq(m.totemGuard:IsShown(), true, class .. ": the guard")
        end
        local shown = 0
        for _, rec in ipairs(markFrames(c)) do
            if rec.parent ~= nil and rec.frame:IsVisible() then shown = shown + 1 end
        end
        check(shown > 0, class .. ": no mark shows before the Stop (nothing to check)")
        Slim:Stop()
        eq(eventsHeld(c), 0, class .. " Stop: events")
        for _, rec in ipairs(markFrames(c)) do
            if rec.parent ~= nil then check(not rec.frame:IsVisible(), class .. " Stop: a mark's frame still shows") end
        end
        if m.pulse then
            eq(stOf(c, m.pulse).playing == true, false, class .. " Stop: the pulse")
            eq(stOf(c, stOf(c, m.pulse).parent).alpha, 0, class .. " Stop: the glow")
        end
        if m.totemGuard then eq(m.totemGuard:IsShown(), false, class .. " Stop: the guard") end
        c:assertClean()
    end
end)

-- With Text at 16 (built in) the totems are 22 high (Plan.B25.totems, 0.31.0 §2), as the pet bar
-- is (Plan.B25.bars.small.h).
test("totems: the slots lie inside the pet bar", function()
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 })
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = placeOf(c, petBar(Slim).frame)
    for i, slot in ipairs(marksOf(Slim).totems) do within(placeOf(c, slot), bar, "slot " .. i) end
end)

---------------------------------------------------------------------------
-- The target bar's marks (Task 3): combo points (b24Combo), kind and level (b24Elite), raid
-- marker, quest boss and "Dead" (b24Marks)
---------------------------------------------------------------------------

local TARGET_ROWS = { b24Combo = 1, b24Elite = 1, b24Marks = 1 }
local ENEMY, TAPPED = { 0.80, 0.15, 0.15 }, { 0.50, 0.50, 0.50 }
local GOLD, SILVER = { 0.89, 0.73, 0.23, 1 }, { 0.79, 0.80, 0.82, 1 }

-- A client for a class (the player's power kind: MANA for a druid in caster form), Slim bars not
-- started yet.
local function targetClient(class, rows, more)
    return new({ saved = saved(rows or {}), setup = function(x)
        x.world.class = class
        if class == "ROGUE" then x.world.units.player.powerToken = "ENERGY" end
        if more then more(x) end
    end })
end

local function setTarget(c, u)
    c.world.units.target = u
    c:fire("PLAYER_TARGET_CHANGED")
end

local function hostile(o)
    local u = kobold()
    u.reaction = 2
    for k, v in pairs(o or {}) do u[k] = v end
    return u
end

local function targetBar(Slim) return Slim.view.bars.target end

-- The combo points' StatusBar (the one StatusBar child of the combo frame).
local function comboBar(c, frame)
    for _, child in ipairs(stOf(c, frame).children) do
        if stOf(c, child).type == "StatusBar" then return child end
    end
end

-- The combo frame's circle StatusBars of one size, in order of making (gems 16, glows 22).
-- 0.33.0: each gem has a second fill of gold on top (16 too, the range 4 to 5 like the glow's):
-- with size 16 the red fills are given, `gold` true gives the gold ones.
local COMBO_GOLD = { 1, 0.82, 0.2 }
local function circlesOf(c, frame, size, gold)
    local out = {}
    local function walk(w)
        for _, child in ipairs(stOf(c, w).children) do
            local st = stOf(c, child)
            if st.type == "StatusBar" then
                local r = placeOf(c, child)
                local isGold = size == 16 and st.barColor ~= nil and st.barColor[2] == COMBO_GOLD[2]
                if math.abs(r[3] - r[1] - size) < 1e-6 and isGold == (gold == true) then out[#out + 1] = child end
            end
            walk(child)
        end
    end
    walk(frame)
    return out
end

-- 0.26.0: Marks at 16 is built in, so a rogue's points are the five gems (their drawing: "marks
-- 0.25: combo gems are five 16 circles" below); here what fills them and when they show.
test("combo: a rogue's five gems fill from GetComboPoints, a hidden count goes in as it came", function()
    local c, PE, Slim = targetClient("ROGUE", { b24Combo = 1 }, function(x) x.world.units.player.comboPoints = 1 end)
    check(Slim:Start() == true, "Slim bars did not start")
    local frame = marksOf(Slim).combo
    check(frame ~= nil, "no combo frame")
    eq(frame:IsVisible(), false, "shown with no target")
    eq(noted(c, "combo: hidden (no target)"), 1)
    setTarget(c, hostile())
    eq(frame:IsVisible(), true, "hidden with a target")
    eq(noted(c, "combo: shown for rogue"), 1)
    sameRect(placeOf(c, frame), PE.LayoutPlan.SlimRects()["combo gems"], "the combo gems")
    local gems = circlesOf(c, frame, 16)
    eq(#gems, 5, "gems")
    local function value() return stOf(c, gems[1]).barValue end
    eq(value(), 1)
    -- Each change of the points, straight in.
    for n = 1, 5 do
        c.world.units.player.comboPoints = n
        c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
        for i, g in ipairs(gems) do eq(stOf(c, g).barValue, n, "points " .. n .. ", gem " .. i) end
    end
    c:fire("UNIT_POWER_FREQUENT", "target", "COMBO_POINTS") -- not the player's
    -- Read as the game's camelot combo frames read them, on their events.
    local asked = c:callsTo("GetComboPoints")
    check(#asked >= 6, "GetComboPoints was not asked")
    for _, call in ipairs(asked) do eq({ call.args[1], call.args[2] }, { "player", "target" }) end
    for i, ev in ipairs({ { "UNIT_POWER_UPDATE", "player", "COMBO_POINTS" }, { "UNIT_POWER_POINT_CHARGE", "player" },
        { "UNIT_MAXPOWER", "player", "COMBO_POINTS" }, { "COMBO_TARGET_CHANGED" }, { "PLAYER_ENTERING_WORLD" } }) do
        c.world.units.player.comboPoints = i
        c:fire(unpack(ev))
        eq(value(), i, ev[1])
    end
    eq(frame:IsVisible(), true, "after PLAYER_ENTERING_WORLD")
    -- A new target: read again.
    c.world.units.player.comboPoints = 2
    setTarget(c, hostile({ name = "Gnoll" }))
    eq(value(), 2, "after a new target")
    -- Hidden: the very same value.
    c.world.unitSecret = true
    c.world.units.player.comboPoints = 3
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    check(c.world.secrets[value()], "the count is not the game's hidden one")
    eq(c.secretValue[value()], 3)
    c.world.unitSecret = false
    -- No target: hidden, said once.
    setTarget(c, nil)
    eq(frame:IsVisible(), false, "shown with no target")
    eq(noted(c, "combo: hidden (no target)"), 2)
    eq(noted(c, "combo: shown for rogue"), 1, "said again")
    eq(addOnUpdates(c), 0, "an OnUpdate")
    c:assertClean()
end)
test("combo: a druid shows them only with energy (cat form), and hides them on the change back", function()
    local c, PE, Slim = targetClient("DRUID", { b24Combo = 1 }, function(x) x.world.units.player.comboPoints = 2 end)
    check(Slim:Start() == true, "Slim bars did not start")
    local frame = marksOf(Slim).combo
    setTarget(c, hostile())
    eq(frame:IsVisible(), false, "shown in caster form")
    eq(noted(c, "combo: hidden (not in cat form)"), 1)
    -- Cat form: the power is energy.
    c.world.units.player.powerToken = "ENERGY"
    c:fire("UNIT_DISPLAYPOWER", "player")
    eq(frame:IsVisible(), true, "hidden in cat form")
    eq(noted(c, "combo: shown for cat form"), 1)
    eq(stOf(c, comboBar(c, frame)).barValue, 2)
    -- Bear form: rage.
    c.world.units.player.powerToken = "RAGE"
    c:fire("UNIT_DISPLAYPOWER", "player")
    eq(frame:IsVisible(), false, "shown in bear form")
    eq(noted(c, "combo: hidden (not in cat form)"), 2)
    -- A hidden kind counts as not cat form.
    c.world.units.player.powerToken = "ENERGY"
    c.world.unitAnswerHidden.UnitPowerType = true
    c:fire("UNIT_DISPLAYPOWER", "player")
    eq(frame:IsVisible(), false, "shown for a hidden kind")
    c:assertClean()
end)

test("combo: a warrior gets nothing made", function()
    for _, class in ipairs({ "WARRIOR", "MAGE", "HUNTER" }) do
        local c, PE, Slim = targetClient(class, { b24Combo = 1 })
        check(Slim:Start() == true, class .. ": Slim bars did not start")
        setTarget(c, hostile())
        c:fire("UNIT_POWER_FREQUENT", "player", "RAGE")
        eq(marksOf(Slim).combo, nil, class)
        -- 0.26.0: the other marks (built in) run; nothing listens for the points.
        local _, names = eventsHeld(c)
        eq(names.COMBO_TARGET_CHANGED, nil, class .. ": the combo points' event is held")
        eq(names.UNIT_POWER_POINT_CHARGE, nil, class .. ": the combo points' event is held")
        eq(noted(c, "combo: not for a " .. class .. ", nothing made"), 1, class)
        eq(#c:callsTo("GetComboPoints"), 0, class .. ": GetComboPoints")
        eq(rowLines(c, "^combo:"), 1, class .. ": lines (the one that says it is not for the class)")
        c:assertClean()
    end
end)

-- The edge's four textures: each inside the bar's 1-unit line, w wide, in colour; together the
-- whole ring once.
local function edgeIs(c, Slim, w, colour, what)
    local edge = marksOf(Slim).kind
    eq(edge:IsVisible(), true, what .. ": the edge shows")
    local bar = placeOf(c, targetBar(Slim).frame)
    sameRect(placeOf(c, edge), bar, what .. ": the edge's frame")
    local ring = { bar[1] + 1, bar[2] + 1, bar[3] - 1, bar[4] - 1 }
    local inner = { bar[1] + 1 + w, bar[2] + 1 + w, bar[3] - 1 - w, bar[4] - 1 - w }
    local area = 0
    local regions = stOf(c, edge).regions
    eq(#regions, 4, what .. ": textures")
    for i, t in ipairs(regions) do
        eq(stOf(c, t).color, colour, what .. " " .. i .. ": colour")
        local r = placeOf(c, t)
        within(r, ring, what .. " " .. i)
        close(math.min(r[3] - r[1], r[4] - r[2]), w, what .. " " .. i .. ": width")
        area = area + (r[3] - r[1]) * (r[4] - r[2])
    end
    close(area, (ring[3] - ring[1]) * (ring[4] - ring[2]) - (inner[3] - inner[1]) * (inner[4] - inner[2]), what .. ": the ring")
    check(stOf(c, edge).level > stOf(c, targetBar(Slim).health).level, what .. ": under the health fill")
end

test("elite: gold for elite, silver for rare, thicker for a boss and a rare elite, drawn inside the target bar", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Elite = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local edge = marksOf(Slim).kind
    check(edge ~= nil, "no edge")
    setTarget(c, hostile())
    eq(edge:IsVisible(), false, "an edge for a normal monster")
    eq(noted(c, "elite: normal, level colour difficult, hostile"), 1)
    -- 0.26.0: Marks at 16 is built in: the edge is 3 on the target bar for every kind.
    setTarget(c, hostile({ classification = "elite" }))
    edgeIs(c, Slim, 3, GOLD, "elite")
    eq(noted(c, "elite: elite, level colour difficult, hostile"), 1)
    setTarget(c, hostile({ classification = "rare" }))
    edgeIs(c, Slim, 3, SILVER, "rare")
    setTarget(c, hostile({ classification = "rareelite" }))
    edgeIs(c, Slim, 3, SILVER, "rare elite")
    setTarget(c, hostile({ classification = "worldboss" }))
    edgeIs(c, Slim, 3, GOLD, "world boss")
    setTarget(c, hostile({ classification = "elite", boss = true }))
    edgeIs(c, Slim, 3, GOLD, "boss")
    eq(noted(c, "elite: elite (boss), level colour difficult, hostile"), 1)
    setTarget(c, hostile({ classification = "rareelite", boss = true }))
    edgeIs(c, Slim, 3, GOLD, "rare elite boss (the boss wins, as the game's)")
    -- A change of kind while targeted.
    c.world.units.target.classification = "normal"
    c.world.units.target.boss = nil
    c:fire("UNIT_CLASSIFICATION_CHANGED", "target")
    eq(edge:IsVisible(), false, "the edge after the change")
    -- A hidden kind: no edge.
    c.world.unitAnswerHidden.UnitClassification = true
    c.world.unitAnswerHidden.UnitIsBossMob = true
    setTarget(c, hostile({ classification = "elite", boss = true }))
    eq(edge:IsVisible(), false, "an edge for a hidden kind")
    eq(noted(c, "elite: unknown, level colour difficult, hostile"), 1)
    c.world.unitAnswerHidden = {}
    -- No target: no line.
    local n = rowLines(c, "^elite:")
    setTarget(c, nil)
    eq(rowLines(c, "^elite:"), n, "a line for no target")
    c:assertClean()
end)

local function overlaps(a, b)
    return math.min(a[3], b[3]) - math.max(a[1], b[1]) > 1e-6 and math.min(a[4], b[4]) - math.max(a[2], b[2]) > 1e-6
end

test("elite: the target's power strip draws above the edge; Stop gives the strip its own level back", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Elite = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    local strip, health, edge = stOf(c, bar.power), stOf(c, bar.health), marksOf(Slim).kind
    local own = 0
    local function stripOverEdge(what)
        local e = stOf(c, edge)
        check(strip.level > e.level, what .. ": the strip (" .. strip.level .. ") is not above the edge (" .. e.level .. ")")
        check(e.level > health.level, what .. ": the edge is under the health fill")
        -- Every edge texture that lies over the strip is on a frame below the strip's level.
        local s, over = placeOf(c, bar.power), 0
        for i, t in ipairs(e.regions) do
            if overlaps(placeOf(c, t), s) then
                over = over + 1
                check(stOf(c, stOf(c, t).parent).level < strip.level, what .. ": edge " .. i .. " is drawn over the strip")
            end
        end
        check(over >= 1, what .. ": no edge side crosses the strip (the check has nothing to check)")
    end
    for _, kind in ipairs({ { classification = "elite" }, { classification = "rare" }, { classification = "elite", boss = true } }) do
        setTarget(c, hostile(kind))
        eq(edge:IsVisible(), true, tostring(kind.classification))
        stripOverEdge(tostring(kind.classification) .. (kind.boss and " boss" or ""))
    end
    -- Stop: the strip's own level, under the edge's.
    setTarget(c, hostile({ classification = "rareelite" }))
    stripOverEdge("rare elite")
    local lifted = strip.level
    Slim:Stop()
    check(strip.level < lifted, "the strip is not back at its own level after Stop")
    c:assertClean()
end)

test("elite: the level takes the difficulty colour for an enemy and gold for a friend", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Elite = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local level = stOf(c, targetBar(Slim).level)
    local want = {
        [0] = { "trivial", { 0.50, 0.50, 0.50, 1 } }, [1] = { "standard", { 0.25, 0.75, 0.25, 1 } },
        [2] = { "difficult", { 1.00, 0.82, 0.00, 1 } }, [3] = { "verydifficult", { 1.00, 0.50, 0.25, 1 } },
        [4] = { "impossible", { 1.00, 0.10, 0.10, 1 } }, [9] = { "difficult", { 1.00, 0.82, 0.00, 1 } },
    }
    for d, w in pairs(want) do
        setTarget(c, hostile({ difficulty = d }))
        eq(level.textColor, w[2], "difficulty " .. d)
        eq(noted(c, "elite: normal, level colour " .. w[1] .. ", hostile") >= 1, true, "the line for " .. d)
    end
    eq(#c:callsTo("C_PlayerInfo.GetContentDifficultyCreatureForPlayer") >= 6, true)
    eq(c:callsTo("C_PlayerInfo.GetContentDifficultyCreatureForPlayer")[1].args[1], "target")
    -- A friend (cannot be attacked): gold, and no difficulty asked.
    local asked = #c:callsTo("C_PlayerInfo.GetContentDifficultyCreatureForPlayer")
    setTarget(c, { name = "Guard", level = 30, health = 500, healthMax = 500, reaction = 5, difficulty = 4 })
    eq(level.textColor, { 1, 0.82, 0, 1 }, "a friend")
    eq(noted(c, "elite: normal, level colour gold, friendly"), 1)
    eq(#c:callsTo("C_PlayerInfo.GetContentDifficultyCreatureForPlayer"), asked, "asked for a friend")
    -- The level changes while targeted.
    setTarget(c, hostile({ difficulty = 1 }))
    c.world.units.target.difficulty = 3
    c:fire("UNIT_LEVEL", "target")
    eq(level.textColor, { 1.00, 0.50, 0.25, 1 }, "after UNIT_LEVEL")
    c.world.units.target.difficulty = 2
    c:fire("PLAYER_LEVEL_UP", 11)
    eq(level.textColor, { 1.00, 0.82, 0.00, 1 }, "after PLAYER_LEVEL_UP")
    c:assertClean()
end)

test("elite: a neutral monster's bar is yellow; a tapped one stays grey", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Elite = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    setTarget(c, hostile())
    eq(bar.colour, ENEMY, "a hostile monster")
    setTarget(c, hostile({ reaction = 4 }))
    eq(bar.colour, { 1, 1, 0 }, "a neutral monster")
    eq(stOf(c, bar.health).barColor, { 1, 1, 0, 1 }, "the fill")
    eq(noted(c, "elite: normal, level colour difficult, neutral"), 1)
    -- The same table each time: not coloured again.
    local was = bar.colour
    c:fire("UNIT_FACTION", "target")
    check(bar.colour == was, "a new table for the same colour")
    -- Tapped: grey stays.
    setTarget(c, hostile({ reaction = 4, tapped = true }))
    eq(bar.colour, TAPPED, "a tapped neutral monster")
    -- A neutral one that cannot be attacked keeps the friend's green.
    setTarget(c, { name = "Critter", level = 1, health = 5, healthMax = 5, reaction = 4 })
    eq(bar.colour, { 0.10, 0.65, 0.20 }, "a neutral critter")
    -- A hidden selection colour: the red stays.
    setTarget(c, hostile({ reaction = 4 }))
    c.world.unitAnswerHidden.UnitSelectionColor = true
    c:fire("UNIT_FACTION", "target")
    eq(bar.colour, ENEMY, "a hidden selection colour")
    c.world.unitAnswerHidden = {}
    c:fire("UNIT_FACTION", "target")
    eq(bar.colour, { 1, 1, 0 })
    c:assertClean()
end)

test("marks: the raid marker is set from a secret index and hidden for a plain nil; nothing compared", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local raid = marksOf(Slim).raid
    check(raid ~= nil, "no raid marker")
    local tex = stOf(c, raid).regions[1]
    local t = stOf(c, tex)
    eq(t.texture, "Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    setTarget(c, hostile())
    eq(raid:IsVisible(), false, "a marker for none")
    eq(noted(c, "marks: quest boss no, dead no, marker none"), 1)
    setTarget(c, hostile({ raidMarker = 8 }))
    eq(raid:IsVisible(), true, "no marker for a skull")
    check(c.world.secrets[t.spriteCell], "the cell is not the game's hidden value")
    eq(c.secretValue[t.spriteCell], 8)
    eq(t.spriteGrid, { 4, 4 })
    eq(noted(c, "marks: quest boss no, dead no, marker set"), 1)
    eq(c:callsTo("GetRaidTargetIndex")[1].args[1], "target")
    -- Marked or cleared while targeted.
    c.world.units.target.raidMarker = 1
    c:fire("RAID_TARGET_UPDATE")
    eq(c.secretValue[t.spriteCell], 1)
    c.world.units.target.raidMarker = nil
    c:fire("RAID_TARGET_UPDATE")
    eq(raid:IsVisible(), false, "a marker after it was cleared")
    eq(noted(c, "marks: quest boss no, dead no, marker none"), 1) -- 0.31.0 (§6): each line once a session
    -- A hidden "nothing": the texture refuses it, the mark hides and the log says so once.
    c.world.raidMarkerHiddenNil = true
    c:fire("RAID_TARGET_UPDATE")
    c:fire("RAID_TARGET_UPDATE")
    eq(raid:IsVisible(), false, "a marker for a hidden nothing")
    eq(rowLines(c, "^marks: the raid marker could not be drawn"), 1)
    c:assertClean()
end)

test("marks: the quest-boss mark and \"Dead\" in place of the number", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local quest = marksOf(Slim).questBoss
    eq(stOf(c, stOf(c, quest).regions[1]).atlas, "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Quest")
    local bar = targetBar(Slim)
    setTarget(c, hostile({ questBoss = true }))
    eq(quest:IsVisible(), true, "no quest-boss mark")
    eq(tostring(bar.value:GetText()), "80")
    eq(noted(c, "marks: quest boss yes, dead no, marker none"), 1)
    -- Dies while targeted: the game's health event brings the word.
    c.world.units.target.health = 0
    c.world.units.target.dead = true
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "Dead")
    -- One line for the change, none for more health events, one for coming back.
    eq(noted(c, "marks: quest boss yes, dead yes, marker none"), 1, "the line for the death")
    c:fire("UNIT_HEALTH", "target")
    c:fire("UNIT_HEALTH", "player")
    eq(noted(c, "marks: quest boss yes, dead yes, marker none"), 1, "said again")
    c.world.units.target.health = 40
    c.world.units.target.dead = false
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "40")
    -- 0.31.0 (§6): "dead no" and "dead yes" take turns; each is written once a session.
    eq(noted(c, "marks: quest boss yes, dead no, marker none"), 1, "the line for coming back")
    c.world.units.target.health = 0
    c.world.units.target.dead = true
    c:fire("UNIT_HEALTH", "target")
    eq(noted(c, "marks: quest boss yes, dead yes, marker none"), 1)
    -- A dead one targeted: the word at once, and the line.
    setTarget(c, hostile({ health = 0, dead = true }))
    eq(tostring(bar.value:GetText()), "Dead")
    eq(quest:IsVisible(), false, "a quest-boss mark for a plain monster")
    eq(noted(c, "marks: quest boss no, dead yes, marker none"), 1)
    -- A hidden answer counts as alive (the number shows).
    c.world.unitAnswerHidden.UnitIsDeadOrGhost = true
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "0")
    c.world.unitAnswerHidden = {}
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "Dead")
    -- Not for the player's own bar.
    c.world.units.player.dead = true
    c:fire("UNIT_HEALTH", "player")
    eq(tostring(Slim.view.bars.player.value:GetText()), "100")
    c:assertClean()
end)

test("target marks: each lies on its rectangle and moves with the target bar in Arrange", function()
    -- 0.26.0: the gems hide at 0 points (Marks at 16), so the rogue has 3.
    local c, PE, Slim, A = arrangeClient("ROGUE", TARGET_ROWS, function(x)
        x.world.units.player.powerToken, x.world.units.player.comboPoints = "ENERGY", 3
    end)
    check(Slim.Running(), "Slim bars did not start")
    c.world.units.target = hostile({ classification = "elite", raidMarker = 8, questBoss = true })
    c:fire("PLAYER_TARGET_CHANGED")
    local Plan = PE.LayoutPlan
    local m = marksOf(Slim)
    local rects = Plan.SlimRects()
    sameRect(placeOf(c, m.combo), rects["combo gems"], "combo gems") -- 0.26.0: Marks at 16
    sameRect(placeOf(c, m.raid), rects["raid marker"], "raid marker")
    sameRect(placeOf(c, m.questBoss), rects["quest boss mark"], "quest boss mark")
    local bar = placeOf(c, targetBar(Slim).frame)
    within(placeOf(c, m.kind), bar, "the edge")
    for _, t in ipairs(stOf(c, m.kind).regions) do within(placeOf(c, t), bar, "an edge side") end
    for _, key in ipairs({ "combo", "raid", "questBoss" }) do eq(m[key]:IsVisible(), true, key .. " shows") end
    local was = {}
    for _, key in ipairs({ "combo", "raid", "questBoss", "kind" }) do was[key] = placeOf(c, m[key]) end
    eq(A:ToggleStep(), 10)
    eq(A:Step("target bar", 1, 0), true)
    eq(A:Step("target bar", 0, 1), true)
    local now = placeOf(c, targetBar(Slim).frame)
    sameRect(now, { bar[1] + 10, bar[2] + 10, bar[3] + 10, bar[4] + 10 }, "the target bar moved")
    for key, r in pairs(was) do
        sameRect(placeOf(c, m[key]), { r[1] + 10, r[2] + 10, r[3] + 10, r[4] + 10 }, key .. " moved")
    end
    c:assertClean()
end)

test("target marks: a Stop of the bars leaves no edge, colour, word or mark behind", function()
    local c, PE, Slim = targetClient("ROGUE", TARGET_ROWS, function(x) x.world.units.player.comboPoints = 4 end)
    check(Slim:Start() == true, "Slim bars did not start")
    setTarget(c, hostile({ classification = "worldboss", reaction = 4, raidMarker = 8, questBoss = true, dead = true,
        health = 0, difficulty = 4 }))
    local m, bar = marksOf(Slim), targetBar(Slim)
    local level = stOf(c, bar.level)
    local function allShow(what)
        for _, key in ipairs({ "combo", "raid", "questBoss", "kind" }) do eq(m[key]:IsVisible(), true, what .. ": " .. key) end
        eq(bar.colour, { 1, 1, 0 }, what .. ": yellow")
        eq(level.textColor, { 1.00, 0.10, 0.10, 1 }, what .. ": the level")
        eq(tostring(bar.value:GetText()), "Dead", what .. ": the word")
    end
    allShow("On")
    -- 0.26.0: the rows are built in; a Stop of the bars leaves nothing on the bar's own parts.
    Slim:Stop()
    eq(level.textColor, { 1, 1, 1, 1 }, "Stop: the level")
    for _, rec in ipairs(markFrames(c)) do
        if rec.parent ~= nil then check(not rec.frame:IsVisible(), "Stop: a mark's frame still shows") end
    end
    eq(eventsHeld(c), 0, "Stop: events")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Aggro, PvP and the small combat states (Task 4): the aggro edge on your bar and your pet's
-- (b24Aggro), the PvP mark (b24PvP), the swords, the target's states and a druid's mana (b24States)
---------------------------------------------------------------------------

local STATE_ROWS = { b24Aggro = 1, b24PvP = 1, b24States = 1 }
-- The stand-in's GetThreatStatusColor (the colour a shown edge must carry).
local THREAT_COLOUR = { [1] = { 1, 1, 0.47, 1 }, [2] = { 1, 0.6, 0, 1 }, [3] = { 1, 0, 0, 1 } }
local FRIEND = { 0.10, 0.65, 0.20 }
local OFFLINE, DEAD_TINT, GHOST_TINT = { 0.5, 0.5, 0.5 }, { 0.35, 0.35, 0.35 }, { 0.2, 0.2, 0.75 }
local ALLIANCE = "UI-HUD-UnitFrame-SmallCircle-Alliance"
local HORDE = "UI-HUD-UnitFrame-SmallCircle-Horde"
local FFA = "UI-HUD-UnitFrame-Player-PVP-FFAIcon"
local SWORDS = "UI-HUD-UnitFrame-Player-CombatIcon"

-- A player target (friendly unless o.attackable).
local function otherPlayer(o)
    local u = { name = "Ana", level = 10, health = 90, healthMax = 100, power = 20, powerMax = 100, powerToken = "MANA",
        player = true, faction = "Alliance" }
    for k, v in pairs(o or {}) do u[k] = v end
    return u
end

local function threat(c, unit, v)
    c.world.units[unit].threat = v
    c:fire("UNIT_THREAT_SITUATION_UPDATE", unit)
end

-- The aggro edge on a bar ("player" or "pet"): hidden for status nil or 0; else four sides just
-- inside the bar's line, in the game's colour for the status. 0.26.0: Marks at 16 is built in, so
-- the sides are 3 wide on your bar and 2 on the pet's (Plan.B25.edge).
local AGGRO_W = { player = 3, pet = 2 }
local function aggroIs(c, Slim, key, status, what)
    local edge = marksOf(Slim).aggro[key]
    check(edge ~= nil, what .. ": no edge")
    if not status or status == 0 then
        eq(edge:IsShown(), false, what .. ": an edge")
        return
    end
    eq(edge:IsShown(), true, what .. ": no edge")
    local bar = placeOf(c, Slim.view.bars[key].frame)
    sameRect(placeOf(c, edge), bar, what .. ": the edge's frame")
    local ring = { bar[1] + 1, bar[2] + 1, bar[3] - 1, bar[4] - 1 }
    local regions = stOf(c, edge).regions
    eq(#regions, 4, what .. ": sides")
    for i, t in ipairs(regions) do
        eq(stOf(c, t).color, THREAT_COLOUR[status], what .. " " .. i .. ": colour")
        local r = placeOf(c, t)
        within(r, ring, what .. " " .. i)
        close(math.min(r[3] - r[1], r[4] - r[2]), AGGRO_W[key], what .. " " .. i .. ": width")
    end
    check(stOf(c, edge).level > stOf(c, Slim.view.bars[key].health).level, what .. ": under the health fill")
end

test("aggro: the edge follows UNIT_THREAT_SITUATION_UPDATE for you and your pet, in the game's colours", function()
    local c, PE, Slim = petClient("HUNTER", { b24Aggro = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local m = marksOf(Slim)
    check(type(m.aggro) == "table", "no aggro edges")
    aggroIs(c, Slim, "player", nil, "at the start")
    aggroIs(c, Slim, "pet", nil, "the pet at the start")
    eq(rowLines(c, "^aggro:"), 0, "a line with no change")
    threat(c, "player", 1)
    aggroIs(c, Slim, "player", 1, "yellow")
    eq(noted(c, "aggro: player 1"), 1)
    threat(c, "player", 3)
    aggroIs(c, Slim, "player", 3, "red")
    eq(noted(c, "aggro: player 3"), 1)
    threat(c, "player", 3)
    eq(noted(c, "aggro: player 3"), 1, "said again with no change")
    aggroIs(c, Slim, "pet", nil, "the pet's with the player's change")
    threat(c, "pet", 2)
    aggroIs(c, Slim, "pet", 2, "the pet's orange")
    aggroIs(c, Slim, "player", 3, "the player's with the pet's change")
    eq(noted(c, "aggro: pet 2"), 1)
    -- Every colour asked for with a plain 1 to 3.
    for _, call in ipairs(c:callsTo("GetThreatStatusColor")) do
        local v = call.args[1]
        check(not c.world.secrets[v] and (v == 1 or v == 2 or v == 3), "GetThreatStatusColor asked with " .. tostring(v))
    end
    -- The player's power strip draws above the edge.
    local bar = Slim.view.bars.player
    check(stOf(c, bar.power).level > stOf(c, m.aggro.player).level, "the power strip is under the edge")
    -- 0 and nothing: no edge.
    threat(c, "player", 0)
    aggroIs(c, Slim, "player", 0, "0")
    eq(noted(c, "aggro: player 0"), 1)
    threat(c, "player", nil)
    aggroIs(c, Slim, "player", nil, "nil")
    eq(noted(c, "aggro: player 0"), 1, "nothing reads as 0")
    -- A new pet: read again.
    threat(c, "pet", 3)
    c.world.units.pet = wolf()
    c:fire("UNIT_PET", "player")
    aggroIs(c, Slim, "pet", nil, "a new pet")
    eq(noted(c, "aggro: pet 0"), 1)
    -- No pet: the edge goes with the pet bar.
    threat(c, "pet", 3)
    c.world.units.pet = nil
    c:fire("UNIT_PET", "player")
    eq(m.aggro.pet:IsVisible(), false, "an edge with no pet")
    -- Stop: no edge.
    threat(c, "player", 2)
    Slim:Stop()
    eq(m.aggro.player:IsShown(), false, "Stop: the player's edge")
    eq(m.aggro.pet:IsShown(), false, "Stop: the pet's edge")
    c:assertClean()
end)

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, 6): a lighter log.
test("aggro: each line once a session, the changes counted on the fight line", function()
    local c, PE, Slim = petClient("HUNTER", { b24Aggro = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    c:enterCombat()
    for _ = 1, 3 do
        threat(c, "player", 1)
        threat(c, "player", 0)
    end
    threat(c, "pet", 3)
    c:leaveCombat()
    eq(noted(c, "aggro: player 1"), 1)
    eq(noted(c, "aggro: player 0"), 1)
    eq(noted(c, "aggro: pet 3"), 1)
    aggroIs(c, Slim, "pet", 3, "the edge still follows every change")
    local ended = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ core: (fight ended.*)$")
        if text then ended[#ended + 1] = text end
    end
    eq(ended, { "fight ended: aggro changes 7" })
    -- A fight with no change: the plain line.
    c:enterCombat()
    c:leaveCombat()
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ core: (fight ended.*)$")
        if text then ended[#ended + 1] = text end
    end
    eq(ended[#ended], "fight ended")
    -- With the Debug log off nothing is counted or remembered.
    PE:SetDebug(false)
    threat(c, "player", 2)
    aggroIs(c, Slim, "player", 2, "with the log off")
    c:assertClean()
end)

test("elite, marks, pvp: a new target that reads as the last one writes no line again", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Elite = 1, b24PvP = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    for _ = 1, 3 do
        setTarget(c, hostile())
        setTarget(c, nil)
    end
    eq(noted(c, "elite: normal, level colour difficult, hostile"), 1)
    eq(noted(c, "marks: 16 or more; kind mark none (normal)"), 1)
    eq(noted(c, "pvp: target not"), 1)
    eq(rowLines(c, "^marks: quest boss no, dead no, marker none$"), 1)
    -- A different one is news, and so is the first kind again after it.
    setTarget(c, hostile({ classification = "elite" }))
    eq(noted(c, "elite: elite, level colour difficult, hostile"), 1)
    eq(rowLines(c, "^marks: 16 or more; kind mark .+ %(elite%)$"), 1)
    setTarget(c, hostile())
    eq(noted(c, "elite: normal, level colour difficult, hostile"), 2)
    eq(noted(c, "marks: 16 or more; kind mark none (normal)"), 2)
    eq(noted(c, "pvp: target not"), 1)
    c:assertClean()
end)

test("aggro: a secret threat value: no edge, no colour call, one line a session", function()
    local c, PE, Slim = petClient("HUNTER", { b24Aggro = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    threat(c, "player", 2)
    aggroIs(c, Slim, "player", 2, "plain")
    local asked = #c:callsTo("GetThreatStatusColor")
    c.world.threatSecret = true
    threat(c, "player", 3)
    aggroIs(c, Slim, "player", nil, "secret")
    threat(c, "pet", 3)
    aggroIs(c, Slim, "pet", nil, "the pet's secret")
    threat(c, "player", nil) -- a hidden nothing
    aggroIs(c, Slim, "player", nil, "a hidden nothing")
    eq(#c:callsTo("GetThreatStatusColor"), asked, "a colour was asked for a secret")
    eq(noted(c, "aggro: hidden by the game"), 1)
    -- Plain again: the edge and its line.
    c.world.threatSecret = false
    threat(c, "player", 2)
    aggroIs(c, Slim, "player", 2, "plain again")
    eq(noted(c, "aggro: player 2"), 1, "the line when it is plain again") -- 0.31.0 (§6): once a session
    c.world.threatSecret = true
    threat(c, "player", 1)
    eq(noted(c, "aggro: hidden by the game"), 1, "said again")
    c:assertClean()
end)

test("pvp: your flag through SetAlphaFromBoolean with a secret value; the free-for-all art; nothing compared", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24PvP = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local mark = marksOf(Slim).pvp
    check(mark ~= nil, "no PvP mark")
    local tex = stOf(c, mark).regions[1]
    local t = stOf(c, tex)
    eq(mark:IsShown(), true, "the frame stays shown")
    eq(t.atlas, ALLIANCE)
    eq(t.alpha, 0, "not flagged")
    eq(t.alphaBool and t.alphaBool.value, false)
    -- Final review 1 (B2): the alphas given, as the cast's shield does.
    eq({ t.alphaBool.ifTrue, t.alphaBool.ifFalse }, { 1, 0 }, "the alphas given")
    eq(noted(c, "pvp: player not"), 1)
    local shows = stOf(c, mark).showCalls
    c.world.units.player.pvp = true
    c:fire("PLAYER_PVP_FLAG_CHANGED", true)
    eq(t.alpha, 1, "flagged")
    eq(noted(c, "pvp: player flagged"), 1)
    -- Secret: straight into SetAlphaFromBoolean, the very same value; the frame is not touched.
    c.world.identitySecret = true
    c:fire("PLAYER_PVP_FLAG_CHANGED", true)
    eq(t.alphaBool.secret, true, "the value given is not the game's secret one")
    eq(c.secretValue[t.alphaBool.value], true)
    eq(t.alpha, 1)
    eq(noted(c, "pvp: player hidden by the game"), 1)
    c.world.units.player.pvp = false
    c:fire("UNIT_FACTION", "player")
    eq(t.alpha, 0, "a secret false")
    eq(c.secretValue[t.alphaBool.value], false)
    eq(noted(c, "pvp: player hidden by the game"), 1, "said again with no change")
    eq(stOf(c, mark).showCalls, shows, "the frame was shown or hidden for a flag")
    eq(mark:IsShown(), true)
    c.world.identitySecret = false
    -- Free-for-all: its own art, whatever the flag.
    c.world.units.player.ffa = true
    c:fire("UNIT_FACTION", "player")
    eq(t.atlas, FFA)
    eq(t.alpha, 1, "free-for-all")
    eq(noted(c, "pvp: player flagged"), 2)
    -- The other faction; a faction with no circle (no mark).
    c.world.units.player.ffa = nil
    c.world.units.player.faction = "Horde"
    c.world.units.player.pvp = true
    c:fire("UNIT_FACTION", "player")
    eq(t.atlas, HORDE)
    eq(t.alpha, 1, "Horde, flagged")
    c.world.units.player.faction = "Neutral"
    c:fire("UNIT_FACTION", "player")
    eq(t.alpha, 0, "Neutral")
    eq(noted(c, "pvp: player not"), 2)
    -- The widget refuses: the mark stays as it was, and the log says so once.
    c.world.units.player.faction = "Alliance"
    c.world.alphaBoolRefused = true
    c:fire("UNIT_FACTION", "player")
    c:fire("UNIT_FACTION", "player")
    eq(t.alpha, 0, "a refusal changed the mark")
    eq(rowLines(c, "^pvp: the mark could not take the flag"), 1)
    c.world.alphaBoolRefused = false
    -- Stop: the mark goes, no event.
    Slim:Stop()
    eq(mark:IsVisible(), false, "Stop")
    eq(eventsHeld(c), 0, "Stop: events")
    c:assertClean()
end)

test("pvp: a flagged player target gets the mark; a monster target does not", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24PvP = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local mark = marksOf(Slim).targetPvp
    check(mark ~= nil, "no target PvP mark")
    local t = stOf(c, stOf(c, mark).regions[1])
    eq(mark:IsVisible(), false, "a mark with no target")
    setTarget(c, otherPlayer({ faction = "Horde", pvp = true, attackable = true }))
    eq(mark:IsVisible(), true, "no mark for a flagged player")
    eq(t.atlas, HORDE)
    eq(t.alpha, 1)
    eq(noted(c, "pvp: target flagged"), 1)
    setTarget(c, hostile({ pvp = true, faction = "Horde" }))
    eq(mark:IsVisible(), false, "a mark for a monster")
    eq(noted(c, "pvp: target not"), 1)
    setTarget(c, otherPlayer())
    eq(mark:IsVisible(), true, "the mark's frame for a player")
    eq(t.atlas, ALLIANCE)
    eq(t.alpha, 0, "not flagged")
    c.world.units.target.pvp = true
    c:fire("UNIT_FACTION", "target")
    eq(t.alpha, 1, "flagged after UNIT_FACTION")
    c.world.units.target.ffa = true
    c:fire("UNIT_FACTION", "target")
    eq(t.atlas, FFA)
    -- A secret flag for the target: the same way as yours.
    c.world.units.target.ffa = nil
    c.world.identitySecret = true
    c:fire("UNIT_FACTION", "target")
    eq(t.alphaBool.secret, true)
    eq(noted(c, "pvp: target hidden by the game"), 1)
    c.world.identitySecret = false
    -- A hidden answer to "is it a player" counts as no.
    c.world.unitAnswerHidden.UnitIsPlayer = true
    c:fire("PLAYER_TARGET_CHANGED")
    eq(mark:IsVisible(), false, "a mark when UnitIsPlayer is hidden")
    c.world.unitAnswerHidden = {}
    setTarget(c, nil)
    eq(mark:IsVisible(), false, "a mark with no target")
    c:assertClean()
end)

test("states: in combat the swords show on the zzz's spot and the zzz hides; after the fight the zzz is back", function()
    local c, PE, Slim, Marks = new({ saved = saved({ b23Rest = 1, b24States = 1 }), setup = function(x) x.world.resting = true end })
    check(Slim:Start() == true, "Slim bars did not start")
    local swords, zzz = marksOf(Slim).swords, Slim.view.rest
    check(swords ~= nil and zzz ~= nil, "no swords or no zzz")
    eq(stOf(c, stOf(c, swords).regions[1]).atlas, SWORDS)
    eq({ swords:IsVisible(), zzz:IsVisible() }, { false, true }, "out of a fight")
    eq(Marks.SwordsShown(), false)
    c:enterCombat()
    eq({ swords:IsVisible(), zzz:IsVisible() }, { true, false }, "in a fight")
    eq(Marks.SwordsShown(), true)
    eq(noted(c, "states: combat on"), 1)
    eq(noted(c, "slim bars: rest: zzz hidden (in a fight)"), 1)
    c:leaveCombat()
    eq({ swords:IsVisible(), zzz:IsVisible() }, { false, true }, "after the fight")
    eq(Marks.SwordsShown(), false)
    eq(noted(c, "states: combat off"), 1)
    eq(noted(c, "slim bars: rest: zzz shown (resting yes)"), 2)
    -- Not resting: the swords alone, and no zzz line.
    c.world.resting = false
    c:fire("PLAYER_UPDATE_RESTING")
    local restLines = rowLines(c, "^slim bars: rest:")
    c:enterCombat()
    eq({ swords:IsVisible(), zzz:IsVisible() }, { true, false }, "a fight, not resting")
    eq(rowLines(c, "^slim bars: rest:"), restLines, "a zzz line in a fight while not resting")
    -- Resting starts in the fight: the zzz waits.
    c.world.resting = true
    c:fire("PLAYER_UPDATE_RESTING")
    eq(zzz:IsVisible(), false, "the zzz in a fight")
    eq(noted(c, "slim bars: rest: zzz hidden (in a fight)"), 2)
    c:leaveCombat()
    eq({ swords:IsVisible(), zzz:IsVisible() }, { false, true }, "after the second fight")
    c:assertClean()
end)

test("states: Unconscious, Ghost, Dead and an offline grey target", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24States = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    local function shows(text, colour, what)
        eq(tostring(bar.value:GetText()), text, what .. ": the number or word")
        eq(bar.colour, colour, what .. ": the colour")
        local f = stOf(c, bar.health).barColor
        eq({ f[1], f[2], f[3] }, colour, what .. ": the fill")
    end
    setTarget(c, otherPlayer())
    shows("90", FRIEND, "a living player")
    eq(rowLines(c, "^states: target"), 0, "a line for a living player")
    setTarget(c, otherPlayer({ health = 0, unconscious = true }))
    shows("Unconscious", FRIEND, "unconscious")
    eq(noted(c, "states: target unconscious"), 1)
    setTarget(c, otherPlayer({ health = 0, ghost = true }))
    shows("Ghost", GHOST_TINT, "a ghost")
    eq(noted(c, "states: target ghost"), 1)
    setTarget(c, otherPlayer({ health = 0, dead = true, attackable = true }))
    shows("Dead", DEAD_TINT, "a dead enemy player")
    eq(noted(c, "states: target dead"), 1)
    setTarget(c, otherPlayer({ offline = true }))
    shows("90", OFFLINE, "offline")
    eq(noted(c, "states: target offline"), 1)
    -- Back online: UNIT_CONNECTION brings the colour back.
    c.world.units.target.offline = nil
    c:fire("UNIT_CONNECTION", "target", true)
    shows("90", FRIEND, "online again")
    -- An offline enemy player keeps the red.
    setTarget(c, otherPlayer({ offline = true, attackable = true }))
    shows("90", ENEMY, "an offline enemy")
    -- A monster: no tint from this row; "Dead" from b24Marks (built in, as this row).
    setTarget(c, hostile({ health = 0, dead = true }))
    shows("Dead", ENEMY, "a dead monster")
    -- A player dies while targeted: the word and the tint at once, one line.
    setTarget(c, otherPlayer())
    c.world.units.target.health = 0
    c.world.units.target.dead = true
    c:fire("UNIT_HEALTH", "target")
    shows("Dead", DEAD_TINT, "died while targeted")
    eq(noted(c, "states: target dead"), 2)
    c:fire("UNIT_HEALTH", "target")
    eq(noted(c, "states: target dead"), 2, "said again")
    -- Released: a ghost.
    c.world.units.target.dead = nil
    c.world.units.target.ghost = true
    c:fire("UNIT_HEALTH", "target")
    shows("Ghost", GHOST_TINT, "released")
    -- Hidden answers count as no.
    c.world.unitAnswerHidden.UnitIsGhost = true
    c.world.unitAnswerHidden.UnitIsDeadOrGhost = true
    c:fire("UNIT_CONNECTION", "target", true)
    shows("0", FRIEND, "hidden answers")
    c.world.unitAnswerHidden = {}
    -- One word, and the states first (a ghost reads "Ghost", a dead monster "Dead").
    c:fire("UNIT_CONNECTION", "target", true)
    shows("Ghost", GHOST_TINT, "with b24Marks")
    c:assertClean()
end)

test("states: a druid's mana strip shows in cat and bear form, hides in caster form; a mage gets nothing made", function()
    local c, PE, Slim = targetClient("DRUID", { b24States = 1 }, function(x)
        local p = x.world.units.player
        p.mana, p.manaMax = 300, 500
    end)
    check(Slim:Start() == true, "Slim bars did not start")
    local strip = marksOf(Slim).druidMana
    check(strip ~= nil, "no druid mana strip")
    local s = stOf(c, strip)
    eq(s.type, "StatusBar")
    eq(s.barColor, { 0.20, 0.40, 1.00, 1 }, "the mana colour")
    eq(strip:IsShown(), false, "caster form")
    eq(rowLines(c, "^states: druid mana"), 0, "a line in caster form")
    local p = c.world.units.player
    for _, form in ipairs({ "ENERGY", "RAGE" }) do
        p.powerToken = form
        c:fire("UNIT_DISPLAYPOWER", "player")
        eq(strip:IsVisible(), true, form)
        eq({ s.barMin, s.barMax, s.barValue }, { 0, 500, 300 }, form .. ": fed")
    end
    eq(noted(c, "states: druid mana shown"), 1, "said for each form")
    p.mana = 250
    c:fire("UNIT_POWER_UPDATE", "player", "MANA")
    eq(s.barValue, 250, "after an update")
    p.manaMax = 600
    c:fire("UNIT_MAXPOWER", "player", "MANA")
    eq(s.barMax, 600, "a new most")
    -- Hidden values: straight into the widget, the very same value.
    c.world.unitSecret = true
    p.mana = 260
    c:fire("UNIT_POWER_UPDATE", "player", "MANA")
    check(c.world.secrets[s.barValue], "the value is not the game's hidden one")
    eq(c.secretValue[s.barValue], 260)
    c.world.unitSecret = false
    -- Caster form: hidden, and a hidden form counts as caster form.
    p.powerToken = "MANA"
    c:fire("UNIT_DISPLAYPOWER", "player")
    eq(strip:IsShown(), false, "back in caster form")
    eq(noted(c, "states: druid mana hidden"), 1)
    p.powerToken = "ENERGY"
    c.world.unitAnswerHidden.UnitPowerType = true
    c:fire("UNIT_DISPLAYPOWER", "player")
    eq(strip:IsShown(), false, "a hidden form")
    c.world.unitAnswerHidden = {}
    c:fire("UNIT_DISPLAYPOWER", "player")
    eq(strip:IsShown(), true, "cat form again")
    c:assertClean()
    -- A mage (and a warrior): no strip made, no power event held.
    for _, class in ipairs({ "MAGE", "WARRIOR" }) do
        local c2, _, Slim2 = targetClient(class, { b24States = 1 }, function(x) x.world.units.player.powerToken = "RAGE" end)
        check(Slim2:Start() == true, class .. ": Slim bars did not start")
        eq(marksOf(Slim2).druidMana, nil, class .. ": a strip")
        local _, names = eventsHeld(c2)
        check(not names.UNIT_POWER_UPDATE and not names.UNIT_DISPLAYPOWER, class .. ": a power event is held")
        c2:fire("UNIT_DISPLAYPOWER", "player")
        for _, rec in ipairs(markFrames(c2)) do check(rec.type ~= "StatusBar", class .. ": a StatusBar was made") end
        c2:assertClean()
    end
end)

test("states: each mark lies on its rectangle and moves with its bar", function()
    -- 0.30.8 (§2): at Status icon size 100%, the 0.30.7 spots (the swords level with the bar).
    local rows = { statusSize = 100 }
    for k, v in pairs(STATE_ROWS) do rows[k] = v end
    local c, PE, Slim, A = arrangeClient("DRUID", rows, function(x)
        x.world.units.pet = wolf()
        x.world.units.player.powerToken = "ENERGY"
        x.world.units.player.threat = 3
        x.world.units.pet.threat = 1
        x.world.units.player.pvp = true
    end)
    check(Slim.Running(), "Slim bars did not start")
    c.world.units.target = otherPlayer({ pvp = true })
    c:fire("PLAYER_TARGET_CHANGED")
    local Plan = PE.LayoutPlan
    local m = marksOf(Slim)
    local rects = Plan.SlimRects()
    -- 0.31.0 (§2): the swords' frame is the plan's resting mark rectangle; the swords drawn inside
    -- it stay Plan.StatusSpots' rise above the player bar's middle, where they were before.
    local function swordsOnTheirSpot(what)
        local sw, pb, rm = placeOf(c, m.swords), placeOf(c, Slim.view.bars.player.frame), Plan.SlimRects()["resting mark"]
        sameRect(sw, rm, what .. ": the frame on the plan's rectangle")
        local drawn = placeOf(c, stOf(c, m.swords).regions[1])
        close((drawn[2] + drawn[4]) / 2, (pb[2] + pb[4]) / 2 + Plan.StatusSpots().rise, what .. ": drawn where they were")
        close((drawn[1] + drawn[3]) / 2, (rm[1] + rm[3]) / 2, what .. ": drawn on the room's middle")
    end
    swordsOnTheirSpot("the swords")
    sameRect(placeOf(c, m.pvp), rects["pvp mark"], "your PvP mark")
    sameRect(placeOf(c, m.targetPvp), rects["target pvp mark"], "the target's PvP mark")
    sameRect(placeOf(c, m.druidMana), rects["druid mana"], "the druid mana")
    for _, key in ipairs({ "pvp", "targetPvp", "druidMana" }) do eq(m[key]:IsVisible(), true, key .. " shows") end
    for _, key in ipairs({ "player", "pet" }) do
        local bar = placeOf(c, Slim.view.bars[key].frame)
        eq(m.aggro[key]:IsVisible(), true, key .. "'s edge shows")
        within(placeOf(c, m.aggro[key]), bar, key .. "'s edge")
        for _, t in ipairs(stOf(c, m.aggro[key]).regions) do within(placeOf(c, t), bar, key .. "'s edge side") end
    end
    local was = {}
    for _, key in ipairs({ "swords", "pvp", "targetPvp", "druidMana" }) do was[key] = placeOf(c, m[key]) end
    was.playerEdge, was.petEdge = placeOf(c, m.aggro.player), placeOf(c, m.aggro.pet)
    local playerWas, targetWas = placeOf(c, Slim.view.bars.player.frame), placeOf(c, targetBar(Slim).frame)
    -- Each bar moved on its own (the other is moved back), so each mark must follow its own bar.
    eq(A:ToggleStep(), 10)
    eq(A:Step("player bar", -1, 0), true)
    eq(A:Step("player bar", 0, 1), true)
    local playerNow = placeOf(c, Slim.view.bars.player.frame)
    local dx, dy = playerNow[1] - playerWas[1], playerNow[2] - playerWas[2]
    check(math.abs(dx) > 1 and math.abs(dy) > 1, "the player bar did not move")
    local function moved(r, x, y) return { r[1] + x, r[2] + y, r[3] + x, r[4] + y } end
    for _, key in ipairs({ "swords", "pvp", "druidMana" }) do sameRect(placeOf(c, m[key]), moved(was[key], dx, dy), key .. " moved") end
    sameRect(placeOf(c, m.aggro.player), moved(was.playerEdge, dx, dy), "the player's edge moved")
    sameRect(placeOf(c, m.aggro.pet), moved(was.petEdge, dx, dy), "the pet's edge moved")
    local targetNow = placeOf(c, targetBar(Slim).frame)
    sameRect(placeOf(c, m.targetPvp), moved(was.targetPvp, targetNow[1] - targetWas[1], targetNow[2] - targetWas[2]),
        "the target's PvP mark followed the target bar")
    targetWas, was.targetPvp = targetNow, placeOf(c, m.targetPvp)
    eq(A:Step("target bar", 1, 0), true)
    eq(A:Step("target bar", 0, 1), true)
    targetNow = placeOf(c, targetBar(Slim).frame)
    check(math.abs(targetNow[1] - targetWas[1]) > 1, "the target bar did not move")
    sameRect(placeOf(c, m.targetPvp), moved(was.targetPvp, targetNow[1] - targetWas[1], targetNow[2] - targetWas[2]),
        "the target's PvP mark moved")
    -- Still on the plan's rectangles after the moves.
    rects = Plan.SlimRects()
    swordsOnTheirSpot("the swords after the move")
    sameRect(placeOf(c, m.targetPvp), rects["target pvp mark"], "the target's PvP mark after the move")
    c:assertClean()
end)

-- 0.17.0: the plan's rectangles are where the pieces are drawn (the overlap checks read them).
-- Plan.SlimRects puts "resting mark" on the player bar's bottom, Plan.REST.h (28) high: level
-- with 0.24.0's 28 high bar. With Text at 16 (built in) the bar is 34 and the swords and the zzz
-- are drawn level with it, 3 higher than the rectangle's middle.
-- 0.30.8 (§2): at Status icon size 100%, 0.30.7's spot (above 100% the swords stand in their room,
-- the status tests below).
-- 0.31.0 (§2): the swords' frame is the rectangle itself (states.SizeSwords); the swords are
-- lifted inside it, so they are drawn where they were.
test("states: the swords lie on the plan's resting mark rectangle", function()
    local c, PE, Slim = new({ saved = saved({ b24States = 1, statusSize = 100 }) })
    check(Slim:Start() == true, "Slim bars did not start")
    c:enterCombat()
    sameRect(placeOf(c, marksOf(Slim).swords), PE.LayoutPlan.SlimRects()["resting mark"], "the swords")
end)

test("states: a Stop of the bars in a fight leaves no swords, strip or edge behind", function()
    local rows = { b23Rest = 1 }
    for k, v in pairs(STATE_ROWS) do rows[k] = v end
    local c, PE, Slim, Marks = targetClient("DRUID", rows, function(x)
        x.world.resting = true
        x.world.units.pet = wolf()
        local p = x.world.units.player
        p.powerToken, p.mana, p.manaMax, p.threat, p.pvp = "ENERGY", 200, 400, 3, true
        x.world.units.pet.threat = 2
    end)
    check(Slim:Start() == true, "Slim bars did not start")
    setTarget(c, otherPlayer({ health = 0, ghost = true, pvp = true }))
    c:enterCombat()
    local m, bar, zzz = marksOf(Slim), targetBar(Slim), Slim.view.rest
    local function allShow(what)
        for _, key in ipairs({ "swords", "pvp", "targetPvp", "druidMana" }) do eq(m[key]:IsVisible(), true, what .. ": " .. key) end
        eq(m.aggro.player:IsVisible(), true, what .. ": the player's edge")
        eq(m.aggro.pet:IsVisible(), true, what .. ": the pet's edge")
        eq(zzz:IsVisible(), false, what .. ": the zzz in a fight")
        eq(Marks.SwordsShown(), true, what .. ": SwordsShown")
        eq(tostring(bar.value:GetText()), "Ghost", what .. ": the word")
        eq(bar.colour, GHOST_TINT, what .. ": the tint")
    end
    allShow("On")
    local lifted = stOf(c, Slim.view.bars.player.power).level
    -- 0.26.0: the rows are built in; a Stop of the bars leaves nothing behind.
    c:enterCombat()
    Slim:Stop() -- in a fight: waits for its end
    c:leaveCombat()
    eq(Slim.Running(), false, "Slim bars still run")
    for _, rec in ipairs(markFrames(c)) do
        if rec.parent ~= nil then check(not rec.frame:IsVisible(), "Stop: a mark's frame still shows") end
    end
    eq(Marks.SwordsShown(), false, "Stop: SwordsShown")
    check(stOf(c, Slim.view.bars.player.power).level < lifted, "Stop: the strip's level is its own again")
    eq(eventsHeld(c), 0, "Stop: events")
    c:assertClean()
end)

test("pet bar: the attack pulse draws above the aggro edge and the power strip above both", function()
    local c, PE, Slim = petClient("HUNTER", {})
    check(Slim:Start() == true, "Slim bars did not start")
    local m, pet = marksOf(Slim), petBar(Slim)
    local edge, strip, glow = m.aggro.pet, m.petPower, stOf(c, m.pulse).parent
    local health = stOf(c, pet.health).level
    local function order(what)
        local e, g, s = stOf(c, edge).level, stOf(c, glow).level, stOf(c, strip).level
        check(e > health, what .. ": the edge (" .. e .. ") is not over the health fill (" .. health .. ")")
        check(g > e, what .. ": the pulse (" .. g .. ") is not above the edge (" .. e .. ")")
        check(s > g, what .. ": the strip (" .. s .. ") is not above the pulse (" .. g .. ")")
    end
    threat(c, "pet", 3)
    c:fire("PET_ATTACK_START")
    eq({ edge:IsVisible(), glow:IsVisible(), strip:IsVisible() }, { true, true, true }, "edge, pulse and strip")
    eq(stOf(c, m.pulse).playing, true, "the pulse plays")
    order("the layers")
    c:assertClean()
end)

test("states: an offline player target shows no word, also with b24Marks On", function()
    for _, rows in ipairs({ { b24Marks = 1 }, { b24States = 1 }, { b24Marks = 1, b24States = 1 } }) do
        local what = (rows.b24Marks and "b24Marks " or "") .. (rows.b24States and "b24States" or "")
        local c, PE, Slim = targetClient("WARRIOR", rows)
        check(Slim:Start() == true, what .. ": Slim bars did not start")
        local bar = targetBar(Slim)
        setTarget(c, otherPlayer({ health = 0, dead = true, offline = true }))
        eq(tostring(bar.value:GetText()), "0", what .. ": an offline dead player")
        setTarget(c, otherPlayer({ health = 0, ghost = true, offline = true }))
        eq(tostring(bar.value:GetText()), "0", what .. ": an offline ghost")
        setTarget(c, otherPlayer({ health = 0, unconscious = true, offline = true }))
        eq(tostring(bar.value:GetText()), "0", what .. ": an offline unconscious player")
        -- Connected again: the word.
        setTarget(c, otherPlayer({ health = 0, dead = true }))
        eq(tostring(bar.value:GetText()), "Dead", what .. ": a dead player online")
        -- A hidden connection counts as connected (the word shows).
        c.world.unitAnswerHidden.UnitIsConnected = true
        c:fire("UNIT_HEALTH", "target")
        eq(tostring(bar.value:GetText()), "Dead", what .. ": a hidden connection")
        c.world.unitAnswerHidden = {}
        if rows.b24Marks then
            setTarget(c, hostile({ health = 0, dead = true }))
            eq(tostring(bar.value:GetText()), "Dead", what .. ": a dead monster")
        end
        c:assertClean()
    end
end)


---------------------------------------------------------------------------
-- The target cast bar's icon and the grey "cannot be interrupted" look (row b24Cast)
---------------------------------------------------------------------------

local function castOf(c, extra)
    local k = { text = "Fireball", startMs = c.now * 1000, endMs = c.now * 1000 + 3000 }
    for key, v in pairs(extra or {}) do k[key] = v end
    return k
end

-- Counts the asks of one of the game's functions: { n } (the stand-in does not log the unit reads).
local function watch(c, name)
    local real = rawget(c.env, name)
    local seen = { n = 0 }
    rawset(c.env, name, function(...)
        seen.n = seen.n + 1
        return real(...)
    end)
    return seen
end

-- A started client with a hostile target; extra (a table) makes it cast at once. Returns
-- c, PE, Slim, the cast view and the cast's table.
local function castClient(rows, extra)
    local seen
    local c, PE, Slim = targetClient("WARRIOR", rows, function(x) seen = watch(x, "UnitCastingInfo") end)
    check(Slim:Start() == true, "Slim bars did not start")
    setTarget(c, hostile())
    local k
    if extra then
        k = castOf(c, extra)
        c.world.units.target.cast = k
        c:fire("UNIT_SPELLCAST_START", "target", "Cast-3-0", 133)
    end
    return c, PE, Slim, Slim.view.cast, k, seen
end

local function textX(c, cast)
    return stOf(c, cast.text).points[1].x
end

local function barTex(c, cast) return stOf(c, cast.bar:GetStatusBarTexture()) end

local CAST_GOLD = { 0.90, 0.70, 0.10, 1 }

test("cast: the icon at the start and the text after it; a hidden texture goes in as it came", function()
    local c, PE, Slim, cast = castClient({ b24Cast = 1 }, { icon = 135812 })
    local icon = marksOf(Slim).castIcon
    check(icon ~= nil, "no icon")
    eq(icon:IsShown(), true, "icon hidden")
    eq(stOf(c, icon).texture, 135812, "the picture")
    -- 0.26.0: Marks at 16 and Text at 16 are built in: the icon is 18, as high as the bar.
    eq(textX(c, cast), 22, "the text starts after the icon (4 + 18)")
    -- The icon sits at the cast bar's left end, as high as the bar.
    local f, i = placeOf(c, cast.frame), placeOf(c, icon)
    close(i[1], f[1], "icon's left")
    close(i[3] - i[1], 18, "icon's width")
    close(i[4] - i[2], 18, "icon's height")
    close(f[4] - f[2], 18, "the bar's height")
    -- A hidden texture: the very same value goes into SetTexture.
    c.world.unitSecret = true
    c:fire("UNIT_SPELLCAST_DELAYED", "target", "Cast-3-0", 133)
    eq(c.world.secrets[stOf(c, icon).texture], true, "the texture is not the game's hidden one")
    eq(c.secretValue[stOf(c, icon).texture], 135812)
    eq(icon:IsShown(), true)
    -- A texture the widget refuses: said once, the icon hidden.
    c.world.textureRefusesSecrets = true
    c:fire("UNIT_SPELLCAST_DELAYED", "target", "Cast-3-0", 133)
    c:fire("UNIT_SPELLCAST_DELAYED", "target", "Cast-3-0", 133)
    eq(icon:IsShown(), false, "an icon with a refused texture")
    eq(rowLines(c, "^cast: the icon was refused"), 1)
    c:assertClean()
end)

test("cast: a cast that cannot be interrupted turns grey with the shield, through the two FromBoolean calls with a secret value", function()
    local c, PE, Slim, cast = castClient({ b24Cast = 1 }, { notInterruptible = true })
    local shield, tex = marksOf(Slim).castShield, barTex(c, cast)
    eq(stOf(c, shield).atlas, "ui-castingbar-shield")
    eq(stOf(c, shield).alpha, 1, "the shield")
    eq(tex.vertexColor[1], 0.55, "grey")
    eq(noted(c, "cast: icon set, interruptible no"), 1)
    -- Interruptible: gold, no shield (a plain nil counts as false).
    c.world.units.target.cast = castOf(c)
    c:fire("UNIT_SPELLCAST_START", "target", "Cast-3-0", 133)
    eq(stOf(c, shield).alpha, 0, "a shield on an interruptible cast")
    eq(tex.vertexColor, CAST_GOLD, "gold")
    eq(noted(c, "cast: icon set, interruptible yes"), 1)
    -- Hidden: the same secret value into both calls, nothing compared.
    c.world.unitSecret = true
    c.world.units.target.cast = castOf(c, { notInterruptible = true })
    c:fire("UNIT_SPELLCAST_START", "target", "Cast-3-0", 133)
    eq(stOf(c, shield).alphaBool.secret, true, "the shield did not get a hidden value")
    eq(tex.vertexBool.secret, true, "the bar did not get a hidden value")
    eq(c.secretValue[tex.vertexBool.value], true)
    eq(tex.vertexColor[1], 0.55, "grey")
    eq(stOf(c, shield).alpha, 1)
    eq(noted(c, "cast: icon set, interruptible hidden"), 1)
    -- A refused call: said once, the bar gold again.
    c.world.vertexBoolRefused = true
    c:fire("UNIT_SPELLCAST_DELAYED", "target", "Cast-3-0", 133)
    c:fire("UNIT_SPELLCAST_DELAYED", "target", "Cast-3-0", 133)
    eq(rowLines(c, "^cast: the bar's grey was refused"), 1)
    eq(stOf(c, cast.bar).barColor, CAST_GOLD, "gold when the grey is refused")
    c.world.alphaBoolRefused = true
    c:fire("UNIT_SPELLCAST_DELAYED", "target", "Cast-3-0", 133)
    eq(rowLines(c, "^cast: the shield's alpha was refused"), 1)
    eq(shield:IsShown(), false)
    c:assertClean()
end)

test("cast: the two interruptible events change it during the cast", function()
    local c, PE, Slim, cast, k, seen = castClient({ b24Cast = 1 }, { notInterruptible = false })
    local shield, tex = marksOf(Slim).castShield, barTex(c, cast)
    eq(stOf(c, shield).alpha, 0)
    k.notInterruptible = true
    c:fire("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "target")
    eq(stOf(c, shield).alpha, 1, "the shield after NOT_INTERRUPTIBLE")
    eq(tex.vertexColor[1], 0.55)
    k.notInterruptible = false
    c:fire("UNIT_SPELLCAST_INTERRUPTIBLE", "target")
    eq(stOf(c, shield).alpha, 0, "the shield after INTERRUPTIBLE")
    eq(tex.vertexColor, CAST_GOLD)
    -- A channel: its own seventh answer.
    c.world.units.target.cast = castOf(c, { channel = true, notInterruptible = true })
    c:fire("UNIT_SPELLCAST_CHANNEL_START", "target", "Cast-3-0", 133)
    eq(stOf(c, shield).alpha, 1, "a channel that cannot be interrupted")
    -- No cast on the bar: the event reads nothing.
    c.world.units.target.cast = nil
    c:fire("UNIT_SPELLCAST_CHANNEL_STOP", "target", "Cast-3-0", 133)
    eq(shield:IsShown(), false)
    local before = seen.n
    c:fire("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "target")
    eq(seen.n, before, "the cast was read with no cast bar")
    c:assertClean()
end)

-- 0.26.0 (Marks at 16 built in): the shield sits on the icon, so the text starts past both and
-- only the icon's width is taken from it.
test("cast: the text starts past the icon and the shield and ends inside the bar", function()
    local c, PE, Slim, cast = castClient({ b24Cast = 1 }, { notInterruptible = true })
    local W = PE.LayoutPlan.SlimSize().w
    local f = placeOf(c, cast.frame)
    local t, s, i = placeOf(c, cast.text), placeOf(c, marksOf(Slim).castShield), placeOf(c, marksOf(Slim).castIcon)
    check(t[1] >= s[3] - 1e-6 and t[1] >= i[3] - 1e-6, "the text starts at " .. t[1] .. ", the shield ends at " .. s[3])
    check(t[3] <= f[3] and t[1] >= f[1], "the text is outside the bar")
    close(stOf(c, cast.text).width, W - 10 - 18, "the width")
    c:assertClean()
end)
test("cast: icon and shield lie inside the cast bar's rectangle", function()
    local c, PE, Slim, cast = castClient({ b24Cast = 1 }, { notInterruptible = true })
    local frame = placeOf(c, cast.frame)
    within(placeOf(c, marksOf(Slim).castIcon), frame, "icon")
    within(placeOf(c, marksOf(Slim).castShield), frame, "shield")
    -- 0.26.0 (Marks at 16): the shield sits on the icon's right end.
    local s = placeOf(c, marksOf(Slim).castShield)
    close(s[3], placeOf(c, marksOf(Slim).castIcon)[3], "shield's right end")
    -- No rectangle of their own in the layout's list.
    for name in pairs(PE.LayoutPlan.SlimRects()) do
        check(not name:find("cast icon") and not name:find("shield"), "a rectangle of its own: " .. name)
    end
    c:assertClean()
end)

-- 0.26.0: the row is built in; an interruptible cast after one that was not, and the end of the
-- cast, leave gold and no shield.
test("cast: a plain cast after a shielded one, and the end of the cast, leave gold and no shield", function()
    local c, PE, Slim, cast = castClient({ b24Cast = 1 }, { notInterruptible = true })
    local icon, shield, tex = marksOf(Slim).castIcon, marksOf(Slim).castShield, barTex(c, cast)
    eq(stOf(c, shield).alpha, 1)
    eq(textX(c, cast), 22, "the text")
    -- An interruptible cast: plain.
    c.world.units.target.cast = castOf(c)
    c:fire("UNIT_SPELLCAST_START", "target", "Cast-3-0", 133)
    eq(stOf(c, shield).alpha, 0, "a shield on an interruptible cast")
    eq(tex.vertexColor, CAST_GOLD)
    -- The cast ends: nothing left.
    c.world.units.target.cast = nil
    c:fire("UNIT_SPELLCAST_STOP", "target", "Cast-3-0", 133)
    eq(shield:IsShown(), false)
    eq(icon:IsShown(), false)
    eq(stOf(c, cast.bar).barColor, CAST_GOLD)
    c:assertClean()
end)
---------------------------------------------------------------------------
-- Your debuffs on the target (Task 6, b24Debuffs), and every mark row together
---------------------------------------------------------------------------

-- 0.26.0: "Your debuffs: bigger, with numbers" (b25Debuffs) is built in: 40, 2 apart, one row of
-- six (Plan.B25.debuffs; 0.24.0's were 21, 2 apart, two rows of six).
local DEBUFF_SIZE, DEBUFF_STEP = 40, 42
local DEBUFF_FILTER = "HARMFUL|PLAYER"

-- One of your debuffs (the stand-in's aura table, see world.units in fakeclient.lua).
local function bite(n, o)
    local a = { icon = 132100 + n, id = 700 + n, duration = 12 + n, start = 1000, count = 1 }
    for k, v in pairs(o or {}) do a[k] = v end
    return a
end
local function bites(n)
    local out = {}
    for i = 1, n do out[i] = bite(i) end
    return out
end
local function aurasAre(c, list)
    c.world.units.target.auras = list
    c:fire("UNIT_AURA", "target", { isFullUpdate = true })
    c:advance(0) -- 0.26.0: the auras are read on the next frame
end
local function debuffButtons(Slim) return marksOf(Slim).debuffs or {} end
local function shownDebuffs(Slim)
    local n = 0
    for _, f in ipairs(debuffButtons(Slim)) do if f:IsVisible() then n = n + 1 end end
    return n
end
-- The count: the one FontString on the button or on a frame of its own.
local function countOf(c, f)
    for _, r in ipairs(stOf(c, f).regions) do
        if stOf(c, r).type == "FontString" then return r end
    end
    for _, ch in ipairs(stOf(c, f).children) do
        local found = countOf(c, ch)
        if found then return found end
    end
end
local function lastCd(c, f)
    local calls = cdCallsOf(c, cooldownOf(c, f))
    return calls[#calls]
end
local function auraReads(c) return c:callsTo("C_UnitAuras.GetAuraDataByIndex") end

-- A started warrior with the rows given and b24Debuffs.
local function debuffClient(rows, more)
    local all = { b24Debuffs = 1 }
    for k, v in pairs(rows or {}) do all[k] = v end
    local c, PE, Slim, Marks = targetClient("WARRIOR", all, more)
    check(Slim:Start() == true, "Slim bars did not start")
    return c, PE, Slim, Marks
end

test("debuffs: your three debuffs in one row with their sweep and count; a fourth adds a button", function()
    local c, PE, Slim = debuffClient()
    setTarget(c, hostile({ auras = { bite(1), bite(2, { count = 3 }), bite(9, { other = true }), bite(8, { helpful = true }),
        bite(3) } }))
    local buttons = debuffButtons(Slim)
    eq(#buttons, 3, "buttons made")
    eq(shownDebuffs(Slim), 3)
    local room = PE.LayoutPlan.SlimRects()["target debuffs"]
    local first = placeOf(c, buttons[1])
    sameRect(first, { room[1], room[2], room[1] + DEBUFF_SIZE, room[2] + DEBUFF_SIZE }, "the first button")
    for i, f in ipairs(buttons) do
        local r = placeOf(c, f)
        sameRect(r, { first[1] + (i - 1) * DEBUFF_STEP, first[2], first[1] + (i - 1) * DEBUFF_STEP + DEBUFF_SIZE, first[4] },
            "button " .. i)
        local cd = cooldownOf(c, f)
        check(cd ~= nil, "button " .. i .. ": no Cooldown")
        eq(stOf(c, cd).hideNumbers, false, "button " .. i .. ": the game's countdown numbers")
        eq(cd:IsShown(), true, "button " .. i .. ": no sweep")
        within(placeOf(c, countOf(c, f)), r, "button " .. i .. ": its count")
    end
    -- Your three in the game's order, the others' debuff and the buff left out by the filter.
    eq(stOf(c, iconOf(c, buttons[1])).texture, 132101)
    eq(stOf(c, iconOf(c, buttons[2])).texture, 132102)
    eq(stOf(c, iconOf(c, buttons[3])).texture, 132103)
    eq(lastCd(c, buttons[2]).method, "SetCooldownFromDurationObject")
    eq(lastCd(c, buttons[2]).args[1], { duration = 14, start = 1000 }, "the aura's duration object")
    eq(c:callsTo("C_UnitAuras.GetAuraDuration")[2].args[2], 702, "asked by the aura's instance ID")
    eq(tostring(countOf(c, buttons[1]):GetText()), "", "a count of 1")
    eq(tostring(countOf(c, buttons[2]):GetText()), "3")
    local reads = auraReads(c)
    eq(#reads, 4, "read up to the first nothing")
    for i, call in ipairs(reads) do eq({ call.args[1], call.args[2], call.args[3] }, { "target", i, DEBUFF_FILTER }) end
    eq(noted(c, "debuffs: 3 shown"), 1)
    for _, call in ipairs(c.cdCalls) do check(call.method ~= "SetCooldown", "SetCooldown was called") end
    for _, rec in ipairs(markFrames(c)) do check(rec.mouse ~= true, "a debuff frame takes a tap") end
    eq(addOnUpdates(c), 0, "an OnUpdate of ours")
    -- A fourth: one more button.
    aurasAre(c, bites(4))
    eq(#debuffButtons(Slim), 4)
    eq(shownDebuffs(Slim), 4)
    eq(noted(c, "debuffs: 4 shown"), 1)
    -- One left: the others hide, none is made again; the same list says nothing new.
    aurasAre(c, bites(1))
    eq(#debuffButtons(Slim), 4)
    eq(shownDebuffs(Slim), 1)
    aurasAre(c, bites(1))
    eq(noted(c, "debuffs: 1 shown"), 1)
    -- No target: none.
    setTarget(c, nil)
    eq(shownDebuffs(Slim), 0)
    eq(noted(c, "debuffs: 0 shown"), 2, "at the start (no target yet) and now")
    c:assertClean()
end)

test("debuffs: hidden fields go in as they came; a refused read shows none and says so once a fight", function()
    local c, PE, Slim = debuffClient()
    setTarget(c, hostile({ auras = { bite(1, { count = 4 }), bite(2) } }))
    eq(shownDebuffs(Slim), 2)
    -- The icon, the duration and the count hidden, the instance ID plain.
    c.world.auraSecret, c.world.auraIdPlain = true, true
    aurasAre(c, c.world.units.target.auras)
    local f = debuffButtons(Slim)[1]
    local tex = stOf(c, iconOf(c, f)).texture
    check(c.world.secrets[tex], "the icon is not the game's hidden value")
    eq(c.secretValue[tex], 132101)
    local last = lastCd(c, f)
    eq(last.method, "SetCooldownFromDurationObject")
    check(c.world.secrets[last.args[1]], "the duration object is not the game's hidden one")
    eq(c.secretValue[last.args[1]].duration, 13)
    local text = stOf(c, countOf(c, f)).text
    check(c.world.secrets[text], "the count is not the game's hidden value")
    eq(c.secretValue[text], "4")
    eq(shownDebuffs(Slim), 2)
    eq(noted(c, "debuffs: hidden by the game"), 0, "said with every call answered")
    -- The instance ID hidden too: the game refuses it from us; the icons show, no sweep, no count.
    c.world.auraIdPlain = false
    aurasAre(c, c.world.units.target.auras)
    eq(shownDebuffs(Slim), 2)
    eq(lastCd(c, f).method, "Clear", "a sweep left from before")
    eq(tostring(countOf(c, f):GetText()), "", "a count left from before")
    eq(noted(c, "debuffs: hidden by the game"), 1)
    -- The game's own error, once a session for each call (an API mismatch is not the restriction).
    eq(rowLines(c, "^debuffs: the time could not be read: .*Secret values are only allowed"), 1, "the time's error")
    eq(rowLines(c, "^debuffs: the count could not be read: .*Secret values are only allowed"), 1, "the count's error")
    aurasAre(c, c.world.units.target.auras)
    eq(noted(c, "debuffs: hidden by the game"), 1, "said twice")
    eq(rowLines(c, "^debuffs: the time could not be read:"), 1, "the time's error said twice")
    eq(rowLines(c, "^debuffs: the count could not be read:"), 1, "the count's error said twice")
    -- The whole aura hidden: nothing can be read, none.
    c.world.auraWhole = true
    aurasAre(c, c.world.units.target.auras)
    eq(shownDebuffs(Slim), 0)
    c.world.auraWhole, c.world.auraSecret = false, false
    -- A read refused: none; said once a fight.
    c.world.unitCallFails.GetAuraDataByIndex = true
    c:enterCombat()
    aurasAre(c, c.world.units.target.auras)
    eq(shownDebuffs(Slim), 0)
    eq(noted(c, "debuffs: hidden by the game"), 2, "a new fight")
    aurasAre(c, c.world.units.target.auras)
    eq(noted(c, "debuffs: hidden by the game"), 2, "said twice in one fight")
    c:leaveCombat()
    c:enterCombat()
    aurasAre(c, c.world.units.target.auras)
    eq(noted(c, "debuffs: hidden by the game"), 3, "the next fight")
    eq(rowLines(c, "^debuffs: the auras could not be read: .*GetAuraDataByIndex failed"), 1, "the read's error, once a session")
    eq(rowLines(c, "^debuffs: the auras could not be read:"), 1, "the read's error said again")
    -- Readable again.
    c.world.unitCallFails.GetAuraDataByIndex = nil
    aurasAre(c, c.world.units.target.auras)
    eq(shownDebuffs(Slim), 2)
    c:leaveCombat()
    eq(#c.secretShown, 0, "SetShown given a secret")
    eq(rowLines(c, "turned off after"), 0)
    c:assertClean()
end)

test("debuffs: a time the Cooldown refuses: pictures and counts still show, the sweep is cleared, said once", function()
    local c, PE, Slim = debuffClient()
    setTarget(c, hostile({ auras = { bite(1, { count = 2 }), bite(2, { count = 5 }) } }))
    eq(rowLines(c, "could not be read"), 0, "an error line with every call answered")
    c.world.durationObjectRefused = true
    aurasAre(c, c.world.units.target.auras)
    eq(shownDebuffs(Slim), 2)
    for i, f in ipairs(debuffButtons(Slim)) do
        eq(stOf(c, iconOf(c, f)).texture, 132100 + i, "button " .. i .. ": its picture")
        local calls = cdCallsOf(c, cooldownOf(c, f))
        eq(calls[#calls - 1].method, "SetCooldownFromDurationObject", "button " .. i .. ": the time was not given")
        eq(calls[#calls].method, "Clear", "button " .. i .. ": the sweep was not cleared")
        eq(cooldownOf(c, f):IsShown(), false, "button " .. i .. ": a sweep shows")
    end
    eq(tostring(countOf(c, debuffButtons(Slim)[1]):GetText()), "2")
    eq(tostring(countOf(c, debuffButtons(Slim)[2]):GetText()), "5")
    eq(rowLines(c, "^debuffs: the time was refused: "), 1)
    aurasAre(c, c.world.units.target.auras)
    eq(rowLines(c, "^debuffs: the time was refused: "), 1, "said twice")
    eq(noted(c, "debuffs: hidden by the game"), 0, "a widget's refusal is not the game hiding the auras")
    -- Taken again: the sweep is back.
    c.world.durationObjectRefused = false
    aurasAre(c, c.world.units.target.auras)
    eq(cooldownOf(c, debuffButtons(Slim)[1]):IsShown(), true)
    eq(#c.secretShown, 0)
    c:assertClean()
end)

test("debuffs: the buttons lie inside \"target debuffs\" and move with the target bar", function()
    local c, PE, Slim, A = arrangeClient("WARRIOR", { b24Debuffs = 1 })
    check(Slim.Running(), "Slim bars did not start")
    c.world.units.target = hostile({ auras = bites(12) })
    c:fire("PLAYER_TARGET_CHANGED")
    local room = PE.LayoutPlan.SlimRects()["target debuffs"]
    local buttons = debuffButtons(Slim)
    eq(#buttons, 6, "one row of six")
    for i, f in ipairs(buttons) do
        eq(f:IsVisible(), true, "button " .. i .. " shows")
        within(placeOf(c, f), room, "button " .. i)
    end
    sameRect(placeOf(c, buttons[1]), { room[1], room[2], room[1] + DEBUFF_SIZE, room[2] + DEBUFF_SIZE }, "the first")
    sameRect(placeOf(c, buttons[6]), { room[3] - DEBUFF_SIZE, room[4] - DEBUFF_SIZE, room[3], room[4] }, "the sixth")
    local was = {}
    for i, f in ipairs(buttons) do was[i] = placeOf(c, f) end
    eq(A:ToggleStep(), 10)
    eq(A:Step("target bar", 1, 0), true)
    eq(A:Step("target bar", 0, 1), true)
    for i, r in ipairs(was) do
        sameRect(placeOf(c, buttons[i]), { r[1] + 10, r[2] + 10, r[3] + 10, r[4] + 10 }, "button " .. i .. " moved")
    end
    c:assertClean()
end)

-- Every mark row (SlimMarks.ROWS), as saved rows; with b23Rest for the zzz the swords share.
local MARK_ROWS = { "b24Combo", "b24Happy", "b24Aggro", "b24Elite", "b24PvP", "b24Marks", "b24Cast", "b24PetPower",
    "b24Totems", "b24States", "b24Debuffs" }
local function allMarkRows(on)
    local rows = { b23Rest = 1 }
    if on then for _, key in ipairs(MARK_ROWS) do rows[key] = 1 end end
    return rows
end

-- The world of a class for the whole-set tests: a rogue and a druid in cat form with points, a
-- hunter with a happy wolf, a shaman with a totem down; threat, PvP and resting for everyone.
local function markWorld(x, class)
    classWorld(x, class)
    local p = x.world.units.player
    if class == "ROGUE" or class == "DRUID" then p.powerToken, p.comboPoints = "ENERGY", 3 end
    if class == "DRUID" then p.mana, p.manaMax = 200, 400 end
    if class == "SHAMAN" then x.world.totems = { [1] = searing() } end
    if x.world.units.pet then x.world.units.pet.threat = 1 end
    p.threat, p.pvp = 3, true
    x.world.resting = true
end
local MARK_CLASSES = { "ROGUE", "HUNTER", "SHAMAN", "DRUID" }

local function markClient(class, rows)
    local c, PE, Slim, Marks = targetClient(class, rows, function(x) markWorld(x, class) end)
    if class == "SHAMAN" then c:layoutTotems() end
    check(Slim:Start() == true, class .. ": Slim bars did not start")
    return c, PE, Slim, Marks
end

test("marks 0.24: every mark row On through a restricted fight", function()
    for _, class in ipairs(MARK_CLASSES) do
        local c, PE, Slim, Marks = markClient(class, allMarkRows(true))
        setTarget(c, hostile({ classification = "elite", raidMarker = 8, questBoss = true, auras = bites(7) }))
        -- Threat, PvP identity, auras, casts, power and the totems all hidden at once.
        c:restrict(true)
        c:enterCombat()
        c.world.units.target.cast = castOf(c, { notInterruptible = true })
        c:fire("UNIT_SPELLCAST_START", "target", "Cast-3-0", 133)
        c:fire("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "target")
        c:fire("UNIT_AURA", "target", {})
        threat(c, "player", 2)
        if c.world.units.pet then threat(c, "pet", 3) end
        c:fire("RAID_TARGET_UPDATE")
        c:fire("PLAYER_PVP_FLAG_CHANGED")
        c:fire("UNIT_FACTION", "player")
        c:fire("UNIT_FACTION", "target")
        c:fire("UNIT_HEALTH", "target")
        c:fire("UNIT_POWER_UPDATE", "player", "ENERGY")
        c:fire("UNIT_POWER_UPDATE", "player", "MANA")
        c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
        c:fire("UNIT_DISPLAYPOWER", "player")
        c:fire("COMBO_TARGET_CHANGED")
        c:fire("PLAYER_TOTEM_UPDATE", 1)
        c:fire("UNIT_CLASSIFICATION_CHANGED", "target")
        if c.world.units.pet then
            c:fire("PET_ATTACK_START")
            c:fire("UNIT_HAPPINESS", "pet")
            c:fire("UNIT_POWER_UPDATE", "pet", "FOCUS")
        end
        c:advance(0.5)
        -- A player target in the fight, then none, then another.
        setTarget(c, otherPlayer({ pvp = true, attackable = true, ghost = true, health = 0, auras = bites(2) }))
        c:fire("UNIT_AURA", "target", {})
        c:fire("UNIT_CONNECTION", "target", true)
        setTarget(c, nil)
        setTarget(c, hostile({ auras = bites(12), raidMarker = 2 }))
        c:fire("UNIT_AURA", "target", {})
        if c.world.units.pet then c:fire("PET_ATTACK_STOP") end
        c.world.units.target.cast = nil
        c:fire("UNIT_SPELLCAST_STOP", "target", "Cast-3-0", 133)
        c:leaveCombat()
        c:restrict(false)
        c:fire("UNIT_AURA", "target", {})
        eq(#c.errors, 0, class .. ": Lua errors")
        eq(errorCount(PE), 0, class .. ": errors in the error log")
        eq(#c.secretShown, 0, class .. ": SetShown given a secret")
        eq(rowLines(c, "turned off after"), 0, class .. ": a part stopped after errors")
        eq(noted(c, "debuffs: hidden by the game"), 1, class .. ": the debuffs' line")
        -- Every part still runs: the debuffs read again after the fight.
        eq(shownDebuffs(Slim), 6, class .. ": the debuffs after the fight (one row of six)")
        c:assertClean(class)
    end
end)

-- What the bars of 0.23.0 show: each bar's colour, number, level colour and power strip, the
-- cast bar's colour and text, and the zzz. Two things the stand-in keeps apart that the game
-- does not: a level text never coloured shows its font's white (GameFontHighlight, as
-- SlimMarks.lua's LEVEL_FONT); and the cast fill's colour is the StatusBar's colour, which in
-- the game is the fill texture's vertex colour (SetStatusBarColor sets it), so a vertex colour
-- set on the fill counts in its place.
local WHITE = { 1, 1, 1, 1 }
local function barsLook(c, Slim)
    local out = {}
    for _, key in ipairs({ "player", "pet", "target", "tot" }) do
        local b = Slim.view.bars[key]
        out[key] = { shown = b.frame:IsVisible(), colour = b.colour, fill = stOf(c, b.health).barColor,
            number = b.value and tostring(b.value:GetText()) or nil,
            level = b.level and (stOf(c, b.level).textColor or WHITE) or nil,
            strip = b.power and stOf(c, b.power).level or nil, stripColour = b.power and stOf(c, b.power).barColor or nil }
    end
    local cast = Slim.view.cast
    local tex = stOf(c, cast.bar:GetStatusBarTexture())
    local barColour = stOf(c, cast.bar).barColor
    out.cast = { shown = cast.frame:IsVisible(), colour = barColour, fill = tex.vertexColor or barColour,
        fromBoolean = tex.vertexBool ~= nil, x = stOf(c, cast.text).points[1].x, width = stOf(c, cast.text).width }
    out.rest = Slim.view.rest ~= nil and Slim.view.rest:IsVisible()
    return out
end

-- The same play on both clients: a dead, neutral world boss with a marker and your debuffs, a
-- cast that cannot be interrupted, a fight with threat and the pet attacking.
local function playMarks(c)
    setTarget(c, hostile({ classification = "worldboss", reaction = 4, raidMarker = 8, questBoss = true, dead = true,
        health = 0, difficulty = 4, auras = bites(8) }))
    c.world.units.target.cast = castOf(c, { notInterruptible = true })
    c:fire("UNIT_SPELLCAST_START", "target", "Cast-3-0", 133)
    c:enterCombat()
    threat(c, "player", 3)
    if c.world.units.pet then c:fire("PET_ATTACK_START") end
end

---------------------------------------------------------------------------
-- Final review (C1, C2): a failed read or a refused widget says so, apart from a hidden value
---------------------------------------------------------------------------

test("totems: a failed or missing GetTotemInfo has its own line, once, cut; a hidden one still reads hidden", function()
    local c, PE, Slim = petClient("SHAMAN", { b24Totems = 1 }, function(x)
        x.world.totems = { [1] = searing() }
    end)
    c:layoutTotems()
    check(Slim:Start() == true, "Slim bars did not start")
    local slots = marksOf(Slim).totems
    eq(stOf(c, slots[1]).alpha, 1)
    local long = "the stand-in's GetTotemInfo fails " .. string.rep("x", 200)
    rawset(c.env, "GetTotemInfo", function() error(long, 0) end)
    totemsAt(c, {})
    totemsAt(c, {})
    local failed = rowLines(c, "^totems: the totems could not be read: ")
    eq(failed, 1, "the failure's line")
    local line
    for _, l in ipairs(lines(c)) do if l:find("^totems: the totems could not be read: ") then line = l end end
    check(line and #line < 200 and line:sub(-3) == "...", "the error is not cut: " .. tostring(line))
    eq(noted(c, "totems: hidden by the game"), 0, "a failure read as hidden")
    eq(stOf(c, slots[1]).alpha, 1, "a slot changed on a failed read")
    -- Missing: the same line (said once a session).
    rawset(c.env, "GetTotemInfo", nil)
    totemsAt(c, {})
    eq(rowLines(c, "^totems: the totems could not be read: "), 1, "said again")
    eq(noted(c, "totems: hidden by the game"), 0)
    c:assertClean()
    -- A missing call in a fresh session: its own words.
    local c2, PE2, Slim2 = petClient("SHAMAN", { b24Totems = 1 }, function(x)
        x.world.totems = { [1] = searing() }
    end)
    c2:layoutTotems()
    rawset(c2.env, "GetTotemInfo", nil)
    check(Slim2:Start() == true, "Slim bars did not start")
    eq(noted(c2, "totems: the totems could not be read: the call is missing"), 1)
    eq(noted(c2, "totems: hidden by the game"), 0)
    c2:assertClean()
end)

test("pet power and druid mana: a refused strip says so once", function()
    local c, PE, Slim = petClient("HUNTER", { b24PetPower = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local strip = marksOf(Slim).petPower
    rawset(strip, "SetValue", function() error("refused by the test") end)
    c.world.units.pet.power = 10
    c:fire("UNIT_POWER_UPDATE", "pet", "FOCUS")
    c:fire("UNIT_POWER_UPDATE", "pet", "FOCUS")
    eq(noted(c, "pet power: the strip could not be shown"), 1)
    c:assertClean()
    local c2, PE2, Slim2 = targetClient("DRUID", { b24States = 1 }, function(x)
        local p = x.world.units.player
        p.mana, p.manaMax = 300, 500
    end)
    check(Slim2:Start() == true, "Slim bars did not start")
    local mana = marksOf(Slim2).druidMana
    rawset(mana, "SetMinMaxValues", function() error("refused by the test") end)
    c2.world.units.player.powerToken = "ENERGY"
    c2:fire("UNIT_DISPLAYPOWER", "player")
    c2:fire("UNIT_POWER_UPDATE", "player", "MANA")
    eq(noted(c2, "states: the druid mana could not be shown"), 1)
    c2:assertClean()
end)

test("marks 0.25: with Text at 16, the debuff count is 16 and the totems are 22", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Debuffs = 1, b25Text = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    setTarget(c, hostile({ auras = { bite(1, { count = 3 }) } }))
    local buttons = debuffButtons(Slim)
    eq(#buttons, 1)
    eq(stOf(c, countOf(c, buttons[1])).font[2], 16)
    c:assertClean()
    local c2, PE2, Slim2 = petClient("SHAMAN", { b24Totems = 1, b25Text = 1 })
    c2:layoutTotems()
    check(Slim2:Start() == true, "Slim bars did not start")
    local slots = marksOf(Slim2).totems
    for i, slot in ipairs(slots) do
        local r = placeOf(c2, slot)
        eq({ r[3] - r[1], r[4] - r[2] }, { 22, 22 }, "slot " .. i)
    end
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- 0.25.0 item 8: marks at 16 (row b25Marks) and the elite dragon
---------------------------------------------------------------------------

local COMBO_LIT = { 0.93, 0.16, 0.12, 1 }

local function barState(c, bar)
    local s = stOf(c, bar)
    return { s.barMin, s.barMax, s.barValue }
end

test("marks 0.25: combo gems are five 16 circles, 18 apart, lit 3 of 5, a glow only at 5, hidden at 0", function()
    local c, PE, Slim = targetClient("ROGUE", { b24Combo = 1, b25Marks = 1 }, function(x) x.world.units.player.comboPoints = 3 end)
    check(Slim:Start() == true, "Slim bars did not start")
    local frame = marksOf(Slim).combo
    setTarget(c, hostile())
    eq(frame:IsVisible(), true, "gems with 3 points")
    local f = placeOf(c, frame)
    sameRect(f, PE.LayoutPlan.SlimRects()["combo gems"], "the combo gems")
    for _, child in ipairs(stOf(c, frame).children) do
        local r = placeOf(c, child)
        check(r[3] - r[1] < f[3] - f[1] - 1, "the one wide 0.24.0 StatusBar is made")
    end
    local gems, glows = circlesOf(c, frame, 16), circlesOf(c, frame, 22)
    eq(#gems, 5, "gems")
    eq(#glows, 5, "glows")
    for i, g in ipairs(gems) do
        local r = placeOf(c, g)
        sameRect(r, { f[1] + (i - 1) * 18, f[2], f[1] + (i - 1) * 18 + 16, f[2] + 16 }, "gem " .. i)
        eq(stOf(c, g).barColor, COMBO_LIT, "gem " .. i .. " colour")
        eq(barState(c, g), { i - 1, i, 3 }, "gem " .. i .. " range and value")
        local gl = placeOf(c, glows[i])
        close((gl[1] + gl[3]) / 2, (r[1] + r[3]) / 2, "glow " .. i .. " centre x")
        close((gl[2] + gl[4]) / 2, (r[2] + r[4]) / 2, "glow " .. i .. " centre y")
        eq(stOf(c, glows[i]).barColor, { 1, 0.82, 0.2, 0.5 }, "glow " .. i .. " colour (0.33.0: gold)")
        eq(barState(c, glows[i]), { 4, 5, 3 }, "glow " .. i .. " range and value (empty below 5)")
    end
    c.world.units.player.comboPoints = 5
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    for i = 1, 5 do
        eq(barState(c, gems[i]), { i - 1, i, 5 }, "gem " .. i .. " at 5")
        eq(barState(c, glows[i]), { 4, 5, 5 }, "glow " .. i .. " at 5")
    end
    c.world.units.player.comboPoints = 0
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(frame:IsVisible(), false, "the row at 0 points")
    c.world.units.player.comboPoints = 2
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(frame:IsVisible(), true, "the row at 2 points")
    setTarget(c, nil)
    eq(frame:IsVisible(), false, "gems with no target")
    c:assertClean()
end)

test("marks 0.25: a fight that starts at 0 with a hidden count shows the row, and the hidden count goes straight into the bars", function()
    local c, PE, Slim = targetClient("ROGUE", { b24Combo = 1, b25Marks = 1 }, function(x) x.world.units.player.comboPoints = 0 end)
    check(Slim:Start() == true, "Slim bars did not start")
    local frame = marksOf(Slim).combo
    setTarget(c, hostile())
    eq(frame:IsVisible(), false, "plain 0 hides the row")
    c.world.unitSecret = true
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(frame:IsVisible(), true, "a hidden 0 shows the row (empty sockets)")
    c.world.units.player.comboPoints = 3
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(frame:IsVisible(), true, "a hidden 3")
    for i, g in ipairs(circlesOf(c, frame, 16)) do
        local v = stOf(c, g).barValue
        check(c.world.secrets[v], "gem " .. i .. " did not get the hidden value")
        eq(c.secretValue[v], 3, "gem " .. i .. " value")
    end
    for i, g in ipairs(circlesOf(c, frame, 22)) do
        check(c.world.secrets[stOf(c, g).barValue], "glow " .. i .. " did not get the hidden value")
    end
    c.world.unitSecret = false
    c:assertClean()
end)

-- 0.33.0 (spec 2026-12-29-0.33.0-count-and-combo-max.md, §2): at five points every gem turns gold.
-- Each gem carries a second fill, gold (1.00, 0.82, 0.20), exactly on the red one and one frame
-- level above it, with the range 4 to 5: the game fills it from the count as it came, so under
-- five nothing gold shows and nothing of ours compares the count.
test("combo 0.33: each gem has a gold fill on top with the range 4 to 5, empty under five and full at five", function()
    local c, PE, Slim = targetClient("ROGUE", {}, function(x) x.world.units.player.comboPoints = 1 end)
    check(Slim:Start() == true, "Slim bars did not start")
    local frame = marksOf(Slim).combo
    setTarget(c, hostile())
    local gems, golds, glows = circlesOf(c, frame, 16), circlesOf(c, frame, 16, true), circlesOf(c, frame, 22)
    eq({ #gems, #golds, #glows }, { 5, 5, 5 }, "red fills, gold fills, glows")
    for i = 1, 5 do
        sameRect(placeOf(c, golds[i]), placeOf(c, gems[i]), "gold fill " .. i .. " on its gem")
        eq(stOf(c, golds[i]).barColor, { 1, 0.82, 0.2, 1 }, "gold fill " .. i .. " colour")
        eq(stOf(c, gems[i]).barColor, COMBO_LIT, "gem " .. i .. " stays red underneath")
        eq(stOf(c, golds[i]).parent, stOf(c, gems[i]).parent, "gold fill " .. i .. " in its gem's socket")
        eq(golds[i]:GetFrameLevel(), gems[i]:GetFrameLevel() + 1, "gold fill " .. i .. " above the red one")
        eq(stOf(c, golds[i]).scripts.OnUpdate, nil, "an OnUpdate on a gold fill")
    end
    -- Under five: the gold fills hold the count and stay empty (a StatusBar under its range's start).
    for n = 1, 4 do
        c.world.units.player.comboPoints = n
        c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
        for i = 1, 5 do
            eq(barState(c, golds[i]), { 4, 5, n }, n .. " points, gold fill " .. i)
        end
    end
    -- Five: every gold fill is full, so the whole row is gold; the red ones are full underneath.
    c.world.units.player.comboPoints = 5
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    for i = 1, 5 do
        eq(barState(c, golds[i]), { 4, 5, 5 }, "five points, gold fill " .. i)
        eq(barState(c, gems[i]), { i - 1, i, 5 }, "five points, gem " .. i)
        eq(barState(c, glows[i]), { 4, 5, 5 }, "five points, glow " .. i)
    end
    -- The finisher: back to red.
    c.world.units.player.comboPoints = 0
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(frame:IsVisible(), false, "the row at 0 points")
    for i = 1, 5 do eq(barState(c, golds[i]), { 4, 5, 0 }, "after the finisher, gold fill " .. i) end
    -- No target: the strip hides as before.
    c.world.units.player.comboPoints = 5
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(frame:IsVisible(), true)
    setTarget(c, nil)
    eq(frame:IsVisible(), false, "five points and no target")
    c:assertClean()
end)

test("combo 0.33: a hidden count goes into the gold fills as it came, and a refused one is said once", function()
    local c, PE, Slim = targetClient("ROGUE", {}, function(x) x.world.units.player.comboPoints = 2 end)
    check(Slim:Start() == true, "Slim bars did not start")
    local frame = marksOf(Slim).combo
    setTarget(c, hostile())
    local golds = circlesOf(c, frame, 16, true)
    c.world.unitSecret = true
    c.world.units.player.comboPoints = 5
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    for i, g in ipairs(golds) do
        local v = stOf(c, g).barValue
        check(c.world.secrets[v], "gold fill " .. i .. " did not get the hidden value")
        eq(c.secretValue[v], 5, "gold fill " .. i .. " value")
    end
    eq(noted(c, "combo: the points could not be shown"), 0)
    -- The game refuses a hidden value for a bar: said once, as before, and nothing raises.
    c.world.barRefusesSecrets = true
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(noted(c, "combo: the points could not be shown"), 1)
    c.world.barRefusesSecrets = false
    c.world.unitSecret = false
    c:assertClean()
end)

test("combo 0.33: no gold fill is made for a class without combo points, and none of them listens or ticks", function()
    local c, PE, Slim = targetClient("WARRIOR", {})
    check(Slim:Start() == true, "Slim bars did not start")
    eq(marksOf(Slim).combo, nil, "a combo frame for a warrior")
    c:assertClean()
    -- A cat druid has them like a rogue.
    local d, PEd, SlimD = targetClient("DRUID", {}, function(x)
        x.world.units.player.powerToken = "ENERGY"
        x.world.units.player.comboPoints = 5
    end)
    check(SlimD:Start() == true, "Slim bars did not start")
    setTarget(d, hostile())
    local frame = marksOf(SlimD).combo
    local golds = circlesOf(d, frame, 16, true)
    eq(#golds, 5, "a cat's gold fills")
    for i = 1, 5 do
        eq(barState(d, golds[i]), { 4, 5, 5 }, "a cat at five, gold fill " .. i)
        local n = 0
        for _ in pairs(stOf(d, golds[i]).events) do n = n + 1 end
        eq(n, 0, "events on gold fill " .. i)
    end
    d:assertClean()
end)

-- The dragon frame's picture.
local function dragonOf(c, Slim)
    local frame = marksOf(Slim).kindMark
    check(frame ~= nil, "no kind mark frame")
    return frame, stOf(c, frame).regions[1]
end

test("marks 0.25: an elite shows the gold dragon, a rare elite the silver one, a rare none, a boss mob the gold one", function()
    local c, PE, Slim, Marks = targetClient("WARRIOR", { b24Elite = 1, b25Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local frame, tex = dragonOf(c, Slim)
    local function shows(kind, colour, what)
        eq(frame:IsVisible(), true, what .. ": shown")
        local t = stOf(c, tex)
        check(t.texture:find("elite_dragon_" .. colour .. "$") ~= nil, what .. ": picture " .. tostring(t.texture))
        eq({ tex:GetTexCoord() }, { 0, 0, 0, 1, 0.625, 0, 0.625, 1 }, what .. ": tex coord 0, 0.625, 0, 1")
        local r = placeOf(c, frame)
        close(r[3] - r[1], 20, what .. ": width")
        close(r[4] - r[2], 16, what .. ": height")
        sameRect(r, PE.LayoutPlan.SlimRects()["kind mark"], what .. ": the kind mark")
        local tr = placeOf(c, tex)
        sameRect(tr, r, what .. ": the picture fills it")
    end
    setTarget(c, hostile())
    eq(frame:IsVisible(), false, "a normal monster")
    setTarget(c, hostile({ classification = "elite" }))
    shows("elite", "gold", "elite")
    eq(noted(c, "marks: 16 or more; kind mark gold dragon (elite)"), 1)
    setTarget(c, hostile({ classification = "rareelite" }))
    shows("rareelite", "silver", "rare elite")
    setTarget(c, hostile({ classification = "rare" }))
    eq(frame:IsVisible(), false, "a rare")
    setTarget(c, hostile({ classification = "worldboss" }))
    shows("worldboss", "gold", "world boss")
    setTarget(c, hostile({ boss = true }))
    shows("boss", "gold", "a boss mob")
    setTarget(c, hostile({ classification = "rareelite", boss = true }))
    shows("boss", "gold", "a rare elite boss")
    setTarget(c, nil)
    eq(frame:IsVisible(), false, "no target")
    eq({ Marks.KindMark("elite"), Marks.KindMark("worldboss"), Marks.KindMark("boss"), Marks.KindMark("rareelite"),
        Marks.KindMark("rare"), Marks.KindMark("normal"), Marks.KindMark(nil) },
        { "gold", "gold", "gold", "silver" }, "KindMark")
    c:assertClean()
end)

test("marks 0.25: the kind edge is 3 on the target bar and 2 on the small bar, for every kind", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24Elite = 1, b24Aggro = 1, b25Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    for _, k in ipairs({ { "elite", GOLD }, { "rareelite", SILVER }, { "rare", SILVER }, { "worldboss", GOLD } }) do
        setTarget(c, hostile({ classification = k[1] }))
        edgeIs(c, Slim, 3, k[2], k[1])
    end
    setTarget(c, hostile({ boss = true }))
    edgeIs(c, Slim, 3, GOLD, "boss")
    -- The aggro edges: 3 on your bar, 2 on the pet's.
    local aggro = marksOf(Slim).aggro
    for unit, w in pairs({ player = 3, pet = 2 }) do
        local least
        for _, t in ipairs(stOf(c, aggro[unit]).regions) do
            local r = placeOf(c, t)
            local m = math.min(r[3] - r[1], r[4] - r[2])
            least = least and math.min(least, m) or m
        end
        close(least, w, unit .. "'s edge")
    end
    c:assertClean()
end)

test("marks 0.25: the PvP marks are 16, the target's beside the quest boss mark", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24PvP = 1, b24Marks = 1, b25Marks = 1, statusSize = 100 }) -- 0.30.8: 0.30.7's size
    check(Slim:Start() == true, "Slim bars did not start")
    local mine, theirs, quest = marksOf(Slim).pvp, marksOf(Slim).targetPvp, marksOf(Slim).questBoss
    local rects = PE.LayoutPlan.SlimRects()
    local m, t, q = placeOf(c, mine), placeOf(c, theirs), placeOf(c, quest)
    close(m[3] - m[1], 16, "yours, wide")
    close(m[4] - m[2], 16, "yours, high")
    close(t[3] - t[1], 16, "the target's, wide")
    close(t[4] - t[2], 16, "the target's, high")
    sameRect(m, rects["pvp mark"], "yours")
    sameRect(t, rects["target pvp mark"], "the target's")
    close(t[1], q[3] + 3, "the target's mark starts 3 past the quest boss mark")
    close((t[2] + t[4]) / 2, (q[2] + q[4]) / 2, "level with it")
    c:assertClean()
end)

test("marks 0.25: the cast icon is 18 and the shield sits on it", function()
    local c, PE, Slim, cast = castClient({ b24Cast = 1, b25Marks = 1, b25Text = 1 }, { icon = 135812, notInterruptible = true })
    local icon, shield = marksOf(Slim).castIcon, marksOf(Slim).castShield
    local f, i, s = placeOf(c, cast.frame), placeOf(c, icon), placeOf(c, shield)
    close(i[1], f[1], "the icon's left")
    close(i[3] - i[1], 18, "the icon's width")
    close(i[4] - i[2], 18, "the icon's height")
    close(f[4] - f[2], 18, "the cast bar's height")
    close(s[3] - s[1], 9, "the shield's width (half)")
    close(s[4] - s[2], 9, "the shield's height (half)")
    close(s[3], i[3], "the shield's right is the icon's")
    close(s[2], i[2], "the shield's bottom is the icon's")
    eq(textX(c, cast), 22, "the text starts after the icon (4 + 18)")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.25.0 item 3: your debuffs, bigger, with the game's numbers, Auto, On or Off (row b25Debuffs)
---------------------------------------------------------------------------

local AUTO_ON = "debuffs: Auto, Cooldown Manager on and its large row has 4 spells, ours step back"
local AUTO_OFF = "debuffs: Auto, Cooldown Manager off, ours show"
local AUTO_EMPTY = "debuffs: Auto, large row empty, ours show"

-- A started warrior with b25Debuffs On (b24Debuffs Off) and the Cooldown Manager as `cdm` says:
-- cdm.cvar (default "1"), cdm.available, cdm.set (the large row's spells, default four), cdm.fail.
local function modeClient(rows, cdm, more)
    cdm = cdm or {}
    -- Final review Important 2: the game's timers placed by side (Slim bars and "Place the game's
    -- timers" On), where Auto may step ours aside.
    local all = { b24Debuffs = 0, b25Debuffs = 1, b25Text = 1, b22Timers = 1, slim = 1 }
    for k, v in pairs(rows or {}) do all[k] = v end
    return debuffClient(all, function(x)
        if cdm.cvar ~= false then x.world.cvars.cooldownViewerEnabled = cdm.cvar or "1" end
        x.world.cdm.available = cdm.available ~= false
        x.world.cdm.failCall = cdm.fail
        x.world.cdm.sets[0] = cdm.set or { 11, 22, 33, 44 }
        if more then more(x) end
    end)
end

-- The mode row as the settings screen calls it: the option saved, then its OnChange.
local function chooseMode(PE, v)
    local mod = PE:GetModule("ctrlLayout")
    mod.opts.debuffMode = v
    for _, o in ipairs(mod.options) do
        if o.key == "debuffMode" then PE:Safe("ctrlLayout", o.OnChange, mod, v) end
    end
end

test("debuffs 0.25: icons are 40 in one row of six, with the game's numbers shown", function()
    local c, PE, Slim = modeClient({ debuffMode = 1 })
    setTarget(c, hostile({ auras = bites(8) }))
    local buttons = debuffButtons(Slim)
    eq(#buttons, 6, "one row of six at most")
    eq(shownDebuffs(Slim), 6)
    local rect = PE.LayoutPlan.SlimRects(PE.ControllerLayout.opts)["target debuffs"]
    local first = placeOf(c, buttons[1])
    sameRect(first, { rect[1], rect[2], rect[1] + 40, rect[2] + 40 }, "the first icon")
    for i, f in ipairs(buttons) do
        local r = placeOf(c, f)
        sameRect(r, { first[1] + (i - 1) * 42, first[2], first[1] + (i - 1) * 42 + 40, first[4] }, "icon " .. i)
        within(r, rect, "icon " .. i .. " in the rectangle")
        local cd = cooldownOf(c, f)
        eq(stOf(c, cd).hideNumbers, false, "icon " .. i .. ": the game's numbers")
        local font = stOf(c, cd).countdownFont
        eq(type(font), "string", "icon " .. i .. ": its number font")
        eq(stOf(c, c.env[font]).font[2], 16, "icon " .. i .. ": the number size")
    end
    eq(stOf(c, countOf(c, buttons[1])).font[2], 16, "the stack count")
    c:assertClean()
end)

test("debuffs 0.25: Auto steps back when the Cooldown Manager is on and its large row has spells, and says why", function()
    local c, PE, Slim = modeClient()
    setTarget(c, hostile({ auras = bites(3) }))
    eq(shownDebuffs(Slim), 0, "ours step back")
    eq(Slim.view and PE.SlimMarks.DebuffsShown(), false)
    eq(PE.SlimMarks.AutoReason(), "Cooldown Manager on and its large row has 4 spells, ours step back")
    eq(noted(c, AUTO_ON), 1)
    -- Said once for a decision: more events, the same line.
    aurasAre(c, bites(2))
    setTarget(c, hostile({ auras = bites(2) }))
    eq(noted(c, AUTO_ON), 1)
    -- The manager's data arrives with an empty row: ours show.
    c.world.cdm.sets[0] = {}
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    eq(shownDebuffs(Slim), 2)
    eq(PE.SlimMarks.DebuffsShown(), true)
    eq(noted(c, AUTO_EMPTY), 1)
    -- The game's switch goes off: still shown, said as the manager being off.
    c.world.cdm.sets[0] = { 1 }
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    eq(shownDebuffs(Slim), 0)
    eq(noted(c, "debuffs: Auto, Cooldown Manager on and its large row has 1 spells, ours step back"), 1)
    c.world.cvars.cooldownViewerEnabled = "0"
    c:fire("CVAR_UPDATE", "COOLDOWNVIEWERENABLED", "0")
    eq(shownDebuffs(Slim), 2)
    eq(noted(c, AUTO_OFF), 1)
    eq(PE.SlimMarks.AutoReason(), "Cooldown Manager off, ours show")
    c:assertClean()
end)

-- Final review Important 2: Auto steps ours aside only while the game's large icons stand by side
-- (above the target); with the timers not placed, or the large icons moved apart in Arrange, ours
-- show, and the log says why.
local AUTO_NOT_PLACED = "debuffs: Auto, the game's timers are not placed by the target, ours show"
local AUTO_MOVED = "debuffs: Auto, the large timer icons are moved apart in Arrange, ours show"
test("debuffs 0.25: Auto shows ours while the game's large icons are not above the target, and says why", function()
    for _, case in ipairs({
        { "Place the game's timers Off", { b22Timers = 0 } },
        { "Slim bars Off in the options", { slim = 0 } },
    }) do
        local c, PE, Slim = modeClient(case[2])
        setTarget(c, hostile({ auras = bites(2) }))
        eq(shownDebuffs(Slim), 2, case[1] .. ": ours show")
        eq(PE.SlimMarks.DebuffsShown(), true, case[1])
        eq(noted(c, AUTO_NOT_PLACED), 1, case[1] .. ": the line")
        eq(noted(c, AUTO_ON), 0, case[1] .. ": stepped back")
        c:assertClean()
    end
    -- By side and in use: ours step back. The large icons moved apart in Arrange (the session's
    -- offsets): ours show. Moved together with the target bar: back again.
    local c, PE, Slim = modeClient()
    setTarget(c, hostile({ auras = bites(2) }))
    eq(shownDebuffs(Slim), 0, "by side: ours step back")
    local Plan = PE.LayoutPlan
    Plan.session = { arrange = 1, offsets = { ["timer icons"] = { x = 0, y = 60 } }, charOffsets = {} }
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    eq(shownDebuffs(Slim), 2, "moved apart: ours show")
    eq(noted(c, AUTO_MOVED), 1, "the moved line")
    Plan.session.charOffsets["target bar"] = { x = 0, y = 60 }
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    eq(shownDebuffs(Slim), 0, "moved together: ours step back")
    eq(noted(c, AUTO_ON), 2, "stepped back twice")
    Plan.session = nil
    c:assertClean()
end)

test("debuffs 0.25: Auto shows ours when the manager is off, unavailable, empty or unreadable", function()
    local cases = {
        { "off", { cvar = "0" }, AUTO_OFF },
        { "no cvar", { cvar = false }, AUTO_OFF },
        { "unavailable", { available = false }, AUTO_OFF },
        { "empty", { set = {} }, AUTO_EMPTY },
        { "the call raises", { fail = true }, AUTO_EMPTY },
    }
    for _, case in ipairs(cases) do
        local c, PE, Slim = modeClient(nil, case[2])
        setTarget(c, hostile({ auras = bites(2) }))
        eq(shownDebuffs(Slim), 2, case[1])
        eq(PE.SlimMarks.DebuffsShown(), true, case[1])
        check(noted(c, case[3]) == 1, case[1] .. ": the line " .. case[3])
        c:assertClean()
    end
    -- A hidden answer is never read: ours show.
    local c, PE, Slim = modeClient()
    c.world.cdm.sets[0] = c:secret({ 1, 2 })
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    setTarget(c, hostile({ auras = bites(2) }))
    eq(shownDebuffs(Slim), 2, "a secret set")
    c:assertClean()
end)

test("debuffs 0.25: On and Off override Auto", function()
    local c, PE, Slim = modeClient({ debuffMode = 1 })
    setTarget(c, hostile({ auras = bites(2) }))
    eq(shownDebuffs(Slim), 2, "On with the manager's row full")
    eq(noted(c, "debuffs: On"), 1)
    chooseMode(PE, 2)
    eq(shownDebuffs(Slim), 0, "Off")
    eq(PE.SlimMarks.DebuffsShown(), false)
    eq(noted(c, "debuffs: Off"), 1)
    c.world.cvars.cooldownViewerEnabled = "0"
    c:fire("CVAR_UPDATE", "cooldownViewerEnabled", "0")
    eq(shownDebuffs(Slim), 0, "Off with the manager off")
    chooseMode(PE, 0)
    eq(shownDebuffs(Slim), 2, "Auto with the manager off")
    eq(noted(c, AUTO_OFF), 1)
    c.world.cvars.cooldownViewerEnabled = "1"
    c:fire("CVAR_UPDATE", "cooldownViewerEnabled", "1")
    eq(shownDebuffs(Slim), 0, "Auto, the manager on again")
    chooseMode(PE, 1)
    eq(shownDebuffs(Slim), 2)
    c:assertClean()
end)

test("debuffs 0.25: a change in a fight waits for the fight's end", function()
    local c, PE, Slim = modeClient()
    setTarget(c, hostile({ auras = bites(2) }))
    eq(shownDebuffs(Slim), 0)
    c:enterCombat()
    c.world.cvars.cooldownViewerEnabled = "0"
    c:fire("CVAR_UPDATE", "cooldownViewerEnabled", "0")
    c.world.cdm.sets[0] = {}
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    aurasAre(c, bites(3))
    eq(shownDebuffs(Slim), 0, "nothing changes in the fight")
    eq(PE.SlimMarks.DebuffsShown(), false)
    eq(noted(c, AUTO_OFF), 0)
    c:leaveCombat()
    eq(shownDebuffs(Slim), 3, "the fight's end brings it")
    eq(noted(c, AUTO_OFF) + noted(c, AUTO_EMPTY), 1, "one decision")
    c:assertClean()
end)

test("debuffs 0.25: the number size is 16 where the game allows it, and said once where it does not", function()
    local c, PE, Slim = modeClient({ debuffMode = 1 })
    setTarget(c, hostile({ auras = bites(3) }))
    local n = 0
    for _, call in ipairs(c.cdCalls) do
        if call.method == "SetCountdownFont" then n = n + 1 end
    end
    eq(n, 3, "one call for each icon")
    eq(noted(c, "debuffs: the game sets the number size"), 0)
    local c2, PE2, Slim2 = modeClient({ debuffMode = 1 }, nil, function(x) x.world.noCountdownFont = true end)
    setTarget(c2, hostile({ auras = bites(3) }))
    eq(shownDebuffs(Slim2), 3)
    eq(noted(c2, "debuffs: the game sets the number size"), 1)
    for i, f in ipairs(debuffButtons(Slim2)) do
        eq(stOf(c2, cooldownOf(c2, f)).hideNumbers, false, "icon " .. i .. ": the numbers still show")
    end
    c2:assertClean()
end)

-- Final review Minor 4: the countdown numbers are 16 with Text at 16 Off too (Plan.B25), while the
-- stack count keeps the text size.
test("debuffs 0.25: only HARMFUL|PLAYER is read", function()
    local c, PE, Slim = modeClient({ debuffMode = 1 })
    setTarget(c, hostile({ auras = bites(4) }))
    aurasAre(c, bites(2))
    local reads = auraReads(c)
    check(#reads > 0, "no read")
    for _, call in ipairs(reads) do eq(call.args[3], "HARMFUL|PLAYER") end
end)

-- 0.26.0: the rows are built in; the mode row (Auto, On, Off) is what a player changes. Off and On
-- again leave no button and bring them back, with no reload; a Stop of the bars leaves none.
test("debuffs 0.25: the mode Off, On, Off leaves no button; a Stop of the bars leaves none", function()
    local c, PE, Slim = modeClient({ debuffMode = 1 })
    setTarget(c, hostile({ auras = bites(8) }))
    eq(shownDebuffs(Slim), 6, "On: one row of six")
    aurasAre(c, bites(8)) -- an aura event makes its one next-frame reader
    eq(shownDebuffs(Slim), 6)
    local frames = #markFrames(c)
    local reloads = #PE.reloadReasons
    local function nothingShows(what)
        eq(shownDebuffs(Slim), 0, what .. ": a button shows")
        eq(PE.SlimMarks.DebuffsShown(), false, what .. ": DebuffsShown")
    end
    chooseMode(PE, 2)
    nothingShows("Off")
    aurasAre(c, bites(3))
    nothingShows("Off, an aura event")
    chooseMode(PE, 1)
    eq(#markFrames(c), frames, "made again")
    eq(shownDebuffs(Slim), 3, "On again reads the auras")
    chooseMode(PE, 2)
    nothingShows("Off again")
    eq(#PE.reloadReasons, reloads, "a reload was asked for")
    chooseMode(PE, 1)
    eq(shownDebuffs(Slim), 3)
    Slim:Stop()
    nothingShows("Stop")
    for _, rec in ipairs(markFrames(c)) do
        if rec.parent ~= nil then check(not rec.frame:IsVisible(), "Stop: a mark's frame still shows") end
    end
    eq(eventsHeld(c), 0, "Stop: events")
    c:assertClean()
end)
---------------------------------------------------------------------------
-- 0.28.0 (spec §2): "Debuffs drawn by the game" (option gameDebuffs, Screen layout, More settings).
-- On, the game's aura box (frame type AuraContainer, CustomAuraContainerTemplate) draws your
-- debuffs in our room; Off, or refused, our own icons as before.
---------------------------------------------------------------------------

local BOX_GROUP = "peDebuffs"

-- A started warrior with the 0.25.0 icons, the mode row as given (On unless given), the client's
-- aura box there unless noBox, and the option gameDebuffs saved as given (On unless given).
local function boxClient(rows, cdm, o)
    o = o or {}
    local all = { debuffMode = 1, gameDebuffs = 1 }
    for k, v in pairs(rows or {}) do all[k] = v end
    if all.gameDebuffs == false then all.gameDebuffs = nil end -- not saved: the default
    return modeClient(all, cdm, function(x)
        x.world.auraContainer = not o.noBox
        if o.more then o.more(x) end
    end)
end

local function boxes(c) return c.auraContainers end
local function boxGroup(c, i) return c.auraContainers[i or 1].groups[BOX_GROUP] end
local function lastBoxCall(c, name)
    local calls = c:callsTo("AuraContainer:" .. name)
    return calls[#calls]
end

-- The option as the settings screen sets it: saved, then its OnChange.
local function chooseGameDebuffs(PE, v)
    local mod = PE:GetModule("ctrlLayout")
    mod.opts.gameDebuffs = v
    for _, opt in ipairs(mod.options) do
        if opt.key == "gameDebuffs" then PE:Safe("ctrlLayout", opt.OnChange, mod, v) end
    end
end

test("debuffs 0.28: the option sits in More settings beside the parts it changes, Off, experimental", function()
    local c, PE = boxClient({ gameDebuffs = false })
    local mod = PE:GetModule("ctrlLayout")
    local row, i, moreAt
    for n, opt in ipairs(mod.options) do
        if opt.key == "gameDebuffs" then row, i = opt, n end
        if opt.label == "More settings" then moreAt = n end
    end
    check(row ~= nil, "no row gameDebuffs")
    eq(row.label, "Debuffs drawn by the game")
    eq(row.experimental, true)
    eq(row.choices, { { value = 0, label = "Off" }, { value = 1, label = "On" } })
    check(i > moreAt, "the row stands before More settings")
    PE.LayoutPlan.moreOpen = false
    eq(row.shown(mod), false, "shown with More settings closed")
    PE.LayoutPlan.moreOpen = true
    eq(row.shown(mod), true)
    eq(mod.opts.gameDebuffs, 0, "Off by default")
    eq(#boxes(c), 0, "a box was made with the option Off")
    c:assertClean()
end)

test("debuffs 0.28: Off makes no box and reads the debuffs itself", function()
    local c, PE, Slim = boxClient({ gameDebuffs = 0 })
    setTarget(c, hostile({ auras = bites(3) }))
    eq(#boxes(c), 0)
    eq(shownDebuffs(Slim), 3)
    check(#auraReads(c) > 0, "no read of our own")
    local _, names = eventsHeld(c)
    eq(names.UNIT_AURA, true, "UNIT_AURA held")
    c:assertClean()
end)

test("debuffs 0.28: On makes the game's box once, in our room, for your debuffs, six 40 icons 2 apart", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(3) }))
    eq(#boxes(c), 1, "one box")
    local st = boxes(c)[1]
    local box = st.frame
    -- The box hangs on our room: a frame of ours on the target bar.
    local room = stOf(c, box).parent
    check(room ~= nil and stOf(c, room).addonFile == "SlimMarks.lua", "the box is not in our room")
    eq(stOf(c, room).parent, targetBar(Slim).frame, "the room is not on the target bar")
    eq(st.unit, "target")
    eq(st.preview, false, "Edit Mode's stand-in icons")
    eq(st.flow.anchor, "BOTTOMLEFT")
    eq({ st.flow.h, st.flow.v }, { 1, 1 }, "grows right, then up")
    eq(st.flow.maxLine, 6 * 40 + 5 * 2)
    local g = boxGroup(c)
    check(g ~= nil, "no group " .. BOX_GROUP)
    eq(g.filter, DEBUFF_FILTER)
    eq(g.max, 6)
    eq(g.sort, { method = 0, direction = 0 }, "the game's own order")
    eq(g.layout.elementSpacing, 2)
    eq(g.layout.lineSpacing, 2)
    eq(g.layout.elementWidth, 40)
    eq(g.layout.elementHeight, 40)
    eq(g.enabled, true)
    eq(#c:callsTo("AuraContainer:AddAuraGroup"), 1)
    -- Every button styled once in initializeFrame: picture, sweep with the game's numbers in our
    -- font, count over the sweep; no taps, no click to cancel, no tooltip in a fight.
    check(#g.frames >= 6, "fewer buttons than icons")
    for i, button in ipairs(g.frames) do
        local a = stOf(c, button).aura
        check(a.icon ~= nil, "button " .. i .. ": no picture")
        check(a.cooldown ~= nil, "button " .. i .. ": no sweep")
        check(a.count ~= nil, "button " .. i .. ": no count")
        eq(stOf(c, a.cooldown).hideNumbers, false, "button " .. i .. ": the game's numbers")
        local font = stOf(c, a.cooldown).countdownFont
        eq(type(font), "string", "button " .. i .. ": the number font")
        eq(stOf(c, c.env[font]).font[2], 16, "button " .. i .. ": the number size")
        eq(stOf(c, a.count).font[2], 16, "button " .. i .. ": the count size")
        eq(a.hideTooltipInCombat, true, "button " .. i .. ": tooltip in a fight")
        eq(a.cancel, nil, "button " .. i .. ": a click cancels")
        check(stOf(c, button).mouse ~= true, "button " .. i .. " takes a tap")
        eq({ button:GetWidth(), button:GetHeight() }, { 40, 40 }, "button " .. i .. ": its size")
    end
    -- None of our own reading, none of our own aura event.
    eq(#auraReads(c), 0, "GetAuraDataByIndex was called")
    local _, names = eventsHeld(c)
    eq(names.UNIT_AURA, nil, "UNIT_AURA held")
    eq(shownDebuffs(Slim), 0, "our own icons show")
    eq(noted(c, "debuffs: drawn by the game (6 icons, 40)"), 1)
    -- A new target: the box rebuilds once.
    local before = #c:callsTo("AuraContainer:UpdateAllAuras")
    setTarget(c, hostile({ auras = bites(2) }))
    eq(#c:callsTo("AuraContainer:UpdateAllAuras"), before + 1)
    -- Mode Off and On again: the same box, no second group.
    chooseMode(PE, 2)
    chooseMode(PE, 1)
    eq(#boxes(c), 1)
    eq(#c:callsTo("AuraContainer:AddAuraGroup"), 1)
    eq(#auraReads(c), 0)
    eq(addOnUpdates(c), 0, "an OnUpdate of ours")
    c:assertClean()
end)

test("debuffs 0.28: the box sits on the room's bottom left, nothing of ours hangs on the box", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(3) }))
    local box = boxes(c)[1].frame
    local bst = stOf(c, box)
    eq(#bst.points, 1, "one point")
    local p = bst.points[1]
    eq(p.point, "BOTTOMLEFT")
    eq(p.rel or bst.parent, bst.parent, "anchored to the room")
    eq(p.relPoint or "BOTTOMLEFT", "BOTTOMLEFT")
    eq({ p.x or 0, p.y or 0 }, { 0, 0 })
    local rect = PE.LayoutPlan.SlimRects(PE.ControllerLayout.opts)["target debuffs"]
    sameRect(placeOf(c, bst.parent), { rect[1], rect[2], rect[1] + 250, rect[2] + 40 }, "the room")
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then
            for _, q in ipairs(rec.points) do
                check(q.rel ~= box, rec.addonFile .. ": a frame of ours hangs on the box")
            end
        end
    end
    c:assertClean()
end)

test("debuffs 0.28: Auto steps the box aside for the Cooldown Manager's large row, and back", function()
    local c, PE, Slim = boxClient({ debuffMode = 0 })
    setTarget(c, hostile({ auras = bites(3) }))
    eq(#boxes(c), 1)
    eq(boxGroup(c).enabled, false, "the group is on while the large row is used")
    eq(PE.SlimMarks.DebuffsShown(), false)
    eq(stOf(c, boxes(c)[1].frame).parent:IsShown(), false, "the room shows")
    c.world.cdm.sets[0] = {}
    c:fire("COOLDOWN_VIEWER_DATA_LOADED")
    eq(boxGroup(c).enabled, true, "the large row is empty: the group is on")
    eq(PE.SlimMarks.DebuffsShown(), true)
    eq(stOf(c, boxes(c)[1].frame).parent:IsShown(), true)
    eq(#auraReads(c), 0)
    c:assertClean()
end)

test("debuffs 0.28: the option Off goes back to our own icons; On again uses the same box", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(3) }))
    eq(#boxes(c), 1)
    chooseGameDebuffs(PE, 0)
    local st = boxes(c)[1]
    eq(st.unit, "none", "the box still follows the target")
    eq(boxGroup(c).enabled, false)
    eq(shownDebuffs(Slim), 3, "our own icons")
    check(#auraReads(c) > 0, "no read of our own")
    local _, names = eventsHeld(c)
    eq(names.UNIT_AURA, true, "UNIT_AURA held again")
    eq(noted(c, "debuffs: game container off"), 1)
    chooseGameDebuffs(PE, 1)
    eq(#boxes(c), 1, "a second box")
    eq(#c:callsTo("AuraContainer:AddAuraGroup"), 1)
    eq(st.unit, "target")
    eq(boxGroup(c).enabled, true)
    eq(shownDebuffs(Slim), 0, "our own icons stay")
    eq(noted(c, "debuffs: game container on"), 2)
    c:assertClean()
end)

test("debuffs 0.28: no target leaves no icon showing", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(3) }))
    setTarget(c, nil)
    local st = boxes(c)[1]
    check(st.unit == "none" or not stOf(c, st.frame).parent:IsVisible(), "the box can still show icons")
    eq(shownDebuffs(Slim), 0)
    c:assertClean()
end)

test("debuffs 0.28: a refused box says so once and our own icons show", function()
    local c, PE, Slim = boxClient(nil, nil, { noBox = true })
    setTarget(c, hostile({ auras = bites(3) }))
    eq(#boxes(c), 0)
    eq(noted(c, "debuffs: the game's aura box was refused"), 1)
    eq(shownDebuffs(Slim), 3)
    local _, names = eventsHeld(c)
    eq(names.UNIT_AURA, true)
    chooseMode(PE, 2)
    chooseMode(PE, 1)
    eq(noted(c, "debuffs: the game's aura box was refused"), 1, "said again")
    eq(shownDebuffs(Slim), 3)
    c:assertClean()
end)

test("debuffs 0.28: switched On in a fight, the box waits for the fight's end", function()
    local c, PE, Slim = boxClient({ gameDebuffs = 0 })
    setTarget(c, hostile({ auras = bites(2) }))
    c:enterCombat()
    chooseGameDebuffs(PE, 1)
    eq(#boxes(c), 0, "made in a fight")
    eq(noted(c, "debuffs: game container waits for the fight to end"), 1)
    c:leaveCombat()
    eq(#boxes(c), 1, "not made after the fight")
    eq(boxGroup(c).enabled, true)
    eq(shownDebuffs(Slim), 0)
    c:assertClean()
end)

test("debuffs 0.28: a Stop of the bars hands the box no target", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(2) }))
    Slim:Stop()
    eq(boxes(c)[1].unit, "none")
    eq(boxGroup(c).enabled, false)
    eq(eventsHeld(c), 0)
    c:assertClean()
end)

-- Task 5 review (parked): a start that uses the box must not switch its group off and on again.
test("debuffs 0.28: a start with the box never switches its group off first", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(3) }))
    eq(#boxes(c), 1)
    for _, call in ipairs(c:callsTo("AuraContainer:SetAuraGroupEnabled")) do
        check(call.args[2] ~= false, "the group was switched off during the start")
    end
    eq(boxGroup(c).enabled, true)
    -- Off and On again: one switch off, one switch on, nothing in between.
    chooseGameDebuffs(PE, 0)
    local before = #c:callsTo("AuraContainer:SetAuraGroupEnabled")
    chooseGameDebuffs(PE, 1)
    local calls = c:callsTo("AuraContainer:SetAuraGroupEnabled")
    eq(#calls - before, 1, "the group was switched more than once")
    eq(calls[#calls].args[2], true)
    c:assertClean()
end)

test("debuffs 0.28: switched Off in a fight, the log says our own icons wait, not the box", function()
    local c, PE, Slim = boxClient()
    setTarget(c, hostile({ auras = bites(2) }))
    eq(#boxes(c), 1)
    c:enterCombat()
    chooseGameDebuffs(PE, 0)
    eq(noted(c, "debuffs: game container waits for the fight to end"), 0, "says the box waits")
    eq(noted(c, "debuffs: back to our own icons after the fight"), 1)
    c:leaveCombat()
    eq(boxes(c)[1].unit, "none")
    eq(shownDebuffs(Slim), 2)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md §3): "Pet buffs" (option petBuffs,
-- Screen layout, More settings, Off). On, the game's aura box draws the pet's debuffs and buffs (two
-- of each) in the pet's four places right above the pet bar, the way "Debuffs drawn by the game" does.
---------------------------------------------------------------------------

local PET_DEBUFFS, PET_BUFFS = "pePetDebuffs", "pePetBuffs"

-- A started hunter with a wolf (or a warrior with no pet), the client's aura box there unless
-- noBox, the option petBuffs saved as given (On unless given; false: not saved).
local function petBoxClient(rows, o)
    o = o or {}
    local all = { slim = 1, petBuffs = 1 }
    for k, v in pairs(rows or {}) do all[k] = v end
    if all.petBuffs == false then all.petBuffs = nil end -- not saved: the default
    local c, PE, Slim, Marks = petClient(o.class or "HUNTER", all, function(x)
        x.world.auraContainer = not o.noBox
    end)
    check(Slim:Start() == true, "Slim bars did not start")
    return c, PE, Slim, Marks
end

local function choosePetBuffs(PE, v)
    local mod = PE:GetModule("ctrlLayout")
    mod.opts.petBuffs = v
    for _, opt in ipairs(mod.options) do
        if opt.key == "petBuffs" then PE:Safe("ctrlLayout", opt.OnChange, mod, v) end
    end
end

test("pet buffs 0.30.6: the row sits in More settings, Off, experimental, not in the setup guide", function()
    local c, PE = petBoxClient({ petBuffs = false })
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, opt in ipairs(mod.options) do if opt.key == "petBuffs" then row = opt end end
    check(row ~= nil, "no row petBuffs")
    eq(row.label, "Pet buffs")
    eq({ row.experimental, row.guide }, { true, false })
    eq(row.choices, { { value = 0, label = "Off" }, { value = 1, label = "On" } })
    PE.LayoutPlan.moreOpen = false
    eq(row.shown(mod), false, "shown with More settings closed")
    eq(mod.opts.petBuffs, 0, "Off by default")
    eq(#c.auraContainers, 0, "a box was made with the row Off")
    c:assertClean()
end)

test("pet buffs 0.30.6: Off makes nothing, calls nothing and holds no event", function()
    local function held(v)
        local c = petBoxClient({ petBuffs = v })
        local n = eventsHeld(c)
        return c, n
    end
    local cOff, off = held(0)
    local cOn, on = held(1)
    eq(#cOff.auraContainers, 0, "a box with the row Off")
    eq(#cOff:callsTo("AuraContainer:SetUnit"), 0)
    eq(on, off + 1, "the part's own UNIT_PET, only while On")
    eq(noted(cOff, "pet buffs: game container on"), 0)
    cOff:assertClean()
    cOn:assertClean()
end)

test("pet buffs 0.30.6: On makes the game's box once, at load, on the pet bar, two debuffs then two buffs of 21", function()
    local c, PE, Slim = petBoxClient()
    eq(#c.auraContainers, 1, "one box")
    local st = c.auraContainers[1]
    local room = stOf(c, st.frame).parent
    check(room ~= nil and stOf(c, room).addonFile == "SlimMarks.lua", "the box is not in our room")
    eq(stOf(c, room).parent, petBar(Slim).frame, "the room is not on the pet bar")
    eq(st.unit, "pet")
    eq(st.preview, false, "Edit Mode's stand-in icons")
    eq(st.flow.anchor, "BOTTOMLEFT")
    eq({ st.flow.h, st.flow.v }, { 1, 1 }, "grows right, then up")
    eq(st.flow.maxLine, 4 * 21 + 3 * 3)
    -- The room on the plan's four places, right above the pet bar.
    local q = PE.LayoutPlan.SlimRects(PE.ControllerLayout.opts)["pet buffs"]
    sameRect(placeOf(c, room), q, "the room")
    eq(room:IsVisible(), true, "the room shows with the pet out")
    local calls = c:callsTo("AuraContainer:AddAuraGroup")
    eq(#calls, 2)
    eq({ calls[1].args[1], calls[2].args[1] }, { PET_DEBUFFS, PET_BUFFS }, "debuffs first")
    for key, filter in pairs({ [PET_DEBUFFS] = "HARMFUL", [PET_BUFFS] = "HELPFUL" }) do
        local g = st.groups[key]
        check(g ~= nil, "no group " .. key)
        eq(g.filter, filter)
        eq(g.max, 2)
        eq(g.sort, { method = 0, direction = 0 }, "the game's own order")
        eq({ g.layout.elementWidth, g.layout.elementHeight, g.layout.elementSpacing, g.layout.groupSpacing }, { 21, 21, 3, 3 })
        eq(g.enabled, true)
        for i, button in ipairs(g.frames) do
            local a = stOf(c, button).aura
            check(a.icon ~= nil and a.cooldown ~= nil and a.count ~= nil, key .. " " .. i .. ": not styled")
            eq(stOf(c, a.cooldown).hideNumbers, true, key .. " " .. i .. ": the numbers on 21")
            eq(a.hideTooltipInCombat, true)
            eq(a.cancel, nil)
            check(stOf(c, button).mouse ~= true, key .. " " .. i .. " takes a tap")
            eq({ button:GetWidth(), button:GetHeight() }, { 21, 21 })
        end
    end
    eq(noted(c, "pet buffs at 166.7, 187 (four places of 21, debuffs first)"), 1)
    eq(noted(c, "pet buffs: game container on"), 1)
    -- Nothing of the pet read by us.
    eq(#auraReads(c), 0, "GetAuraDataByIndex was called")
    eq(addOnUpdates(c), 0, "an OnUpdate of ours")
    c:assertClean()
end)

test("pet buffs 0.30.6: hidden with no pet, back with a new one, which the box reads again", function()
    local c, PE, Slim = petBoxClient()
    local room = stOf(c, c.auraContainers[1].frame).parent
    c.world.units.pet = nil
    c:fire("UNIT_PET", "player")
    eq(room:IsVisible(), false, "shows with no pet")
    eq(c.auraContainers[1].frame:IsVisible(), false, "the box shows with no pet")
    c:enterCombat()
    local before = #c:callsTo("AuraContainer:UpdateAllAuras")
    c.world.units.pet = wolf()
    c:fire("UNIT_PET", "player")
    eq(room:IsVisible(), true, "a new pet in a fight: hidden")
    eq(#c:callsTo("AuraContainer:UpdateAllAuras"), before + 1, "the box was not asked once")
    eq(#c.auraContainers, 1)
    eq(#auraReads(c), 0)
    c:leaveCombat()
    c:assertClean()
end)

test("pet buffs 0.30.6: never made in a fight; a switch in one waits for its end", function()
    local c, PE = petBoxClient({ petBuffs = 0 })
    c:enterCombat()
    choosePetBuffs(PE, 1)
    eq(#c.auraContainers, 0, "made in a fight")
    eq(noted(c, "pet buffs: wait for the fight to end"), 1)
    c:leaveCombat()
    eq(#c.auraContainers, 1, "not made after the fight")
    eq(c.auraContainers[1].unit, "pet")
    -- Off in a fight: after it, the groups off and the room hidden.
    local room = stOf(c, c.auraContainers[1].frame).parent
    c:enterCombat()
    choosePetBuffs(PE, 0)
    eq(room:IsVisible(), true, "hidden in the fight")
    eq(noted(c, "pet buffs: off after the fight"), 1)
    c:leaveCombat()
    eq(room:IsVisible(), false)
    eq(c.auraContainers[1].groups[PET_BUFFS].enabled, false)
    eq(c.auraContainers[1].groups[PET_DEBUFFS].enabled, false)
    -- On again out of a fight: the same box, no new groups.
    choosePetBuffs(PE, 1)
    eq(#c.auraContainers, 1)
    eq(#c:callsTo("AuraContainer:AddAuraGroup"), 2)
    eq(room:IsVisible(), true)
    eq(c.auraContainers[1].groups[PET_BUFFS].enabled, true)
    c:assertClean()
end)

test("pet buffs 0.30.6: a refused box says so once; nothing else changes", function()
    local c, PE = petBoxClient(nil, { noBox = true })
    eq(#c.auraContainers, 0)
    eq(rowLines(c, "^pet buffs: the game's aura box was refused"), 1)
    choosePetBuffs(PE, 0)
    choosePetBuffs(PE, 1)
    eq(rowLines(c, "^pet buffs: the game's aura box was refused"), 1, "said again")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, §2): Status icon size. The swords (20 square
-- in the zzz's room, 26 by 28) and both PvP marks (16) times the step, each still on its rectangle
-- of the plan; PE.SlimMarks.StatusSize() sizes them again, once a fight is over.
---------------------------------------------------------------------------

local function statusClient(size)
    local rows = { b23Rest = 1, statusSize = size }
    for k, v in pairs(STATE_ROWS) do rows[k] = v end
    local c, PE, Slim, Marks = new({ saved = saved(rows), setup = function(x)
        x.world.resting = true
        x.world.units.player.pvp = true
    end })
    check(Slim:Start() == true, "Slim bars did not start")
    c.world.units.target = otherPlayer({ pvp = true })
    c:fire("PLAYER_TARGET_CHANGED")
    return c, PE, Slim, Marks
end

local function statusSizes(c, Slim)
    local m = marksOf(Slim)
    local function wh(f) local r = placeOf(c, f) return { r[3] - r[1], r[4] - r[2] } end
    return { room = wh(m.swords), swords = wh(stOf(c, m.swords).regions[1]), mine = wh(m.pvp), theirs = wh(m.targetPvp) }
end

-- The sizes as Plan.StatusSpots gives them for the saved step, and the drawn ones near them.
local function sizesAre(c, PE, Slim, want, what)
    local got = statusSizes(c, Slim)
    for _, key in ipairs({ "room", "swords", "mine", "theirs" }) do
        close(got[key][1], want[key][1], what .. ": " .. key .. " wide")
        close(got[key][2], want[key][2], what .. ": " .. key .. " high")
    end
end

-- Each on its rectangle of the plan: the swords' frame on the zzz's room (0.31.0 §2: the whole
-- rectangle), the swords inside it drawn Plan.StatusSpots' rise above the bar's middle, as before
-- 0.31.0, with the swords' size unchanged; both PvP marks on theirs.
local function statusOnPlan(c, PE, Slim, what)
    local m, Plan = marksOf(Slim), PE.LayoutPlan
    local rects = Plan.SlimRects()
    local sw, pb, rm = placeOf(c, m.swords), placeOf(c, Slim.view.bars.player.frame), rects["resting mark"]
    sameRect(sw, rm, what .. ": the swords' frame on the room")
    local drawn = placeOf(c, stOf(c, m.swords).regions[1])
    close((drawn[2] + drawn[4]) / 2, (pb[2] + pb[4]) / 2 + Plan.StatusSpots().rise, what .. ": swords drawn where they were")
    close((drawn[1] + drawn[3]) / 2, (rm[1] + rm[3]) / 2, what .. ": swords drawn on the room's middle")
    within(drawn, rm, what .. ": the swords in the room")
    sameRect(placeOf(c, m.pvp), rects["pvp mark"], what .. ": your PvP mark")
    sameRect(placeOf(c, m.targetPvp), rects["target pvp mark"], what .. ": the target's PvP mark")
end

-- At panels 100 (the stand-in's): the room 26 x k wide up to the column's 58, as high as the swords
-- (20 x k) but never under 28; your mark 16 x k, or what fits under the chat's edit box
-- (Plan.StatusPvpSize).
local SIZES = {
    [100] = { room = { 26, 28 }, swords = { 20, 20 }, mine = { 16, 16 }, theirs = { 16, 16 } },
    [125] = { room = { 32.5, 28 }, swords = { 25, 25 }, mine = { 20, 20 }, theirs = { 20, 20 } },
    [150] = { room = { 39, 30 }, swords = { 30, 30 }, mine = { 24, 24 }, theirs = { 24, 24 } },
    [200] = { room = { 52, 40 }, swords = { 40, 40 }, mine = { 32, 32 }, theirs = { 32, 32 } },
    [250] = { room = { 58, 50 }, swords = { 50, 50 }, mine = { 36.6, 36.6 }, theirs = { 40, 40 } },
}

test("status 0.30.8: the swords and both PvP marks at 100% and 250%, on their rectangles", function()
    local c, PE, Slim = statusClient(100)
    sizesAre(c, PE, Slim, SIZES[100], "100%")
    statusOnPlan(c, PE, Slim, "100%")
    c:assertClean()
    local c2, PE2, Slim2 = statusClient(250)
    sizesAre(c2, PE2, Slim2, SIZES[250], "250%")
    close(PE2.LayoutPlan.StatusPvpSize(nil, "player"), 36.6, "your mark as the plan says")
    statusOnPlan(c2, PE2, Slim2, "250%")
    c2:assertClean()
end)

test("status 0.30.8: StatusSize() sizes them again at once, and after the fight when asked in one", function()
    local c, PE, Slim, Marks = statusClient(100)
    local opts = PE:GetModule("ctrlLayout").opts
    opts.statusSize = 250
    Marks.StatusSize()
    sizesAre(c, PE, Slim, SIZES[250], "out of a fight")
    statusOnPlan(c, PE, Slim, "250%")
    eq(noted(c, "status size: 250%"), 1)
    -- In a fight: held until it ends.
    c:enterCombat()
    opts.statusSize = 150
    Marks.StatusSize()
    sizesAre(c, PE, Slim, SIZES[250], "in the fight")
    eq(noted(c, "status size: wait for the fight to end"), 1)
    c:leaveCombat()
    c:advance(0.1)
    sizesAre(c, PE, Slim, SIZES[150], "after the fight")
    statusOnPlan(c, PE, Slim, "150%")
    c:assertClean()
end)

test("status 0.30.8: the zzz and the swords still share one spot at 250%, the fight first", function()
    local c, PE, Slim, Marks = statusClient(250)
    local swords, zzz = marksOf(Slim).swords, Slim.view.rest
    check(swords ~= nil and zzz ~= nil, "no swords or no zzz")
    eq({ swords:IsVisible(), zzz:IsVisible() }, { false, true }, "out of a fight")
    local z, sw = placeOf(c, zzz), placeOf(c, swords)
    close(z[1], sw[1], "the same left edge")
    close((z[2] + z[4]) / 2, (sw[2] + sw[4]) / 2, "the same middle")
    c:enterCombat()
    eq({ swords:IsVisible(), zzz:IsVisible() }, { true, false }, "in a fight")
    c:leaveCombat()
    eq({ swords:IsVisible(), zzz:IsVisible() }, { false, true }, "after the fight")
    c:assertClean()
end)

-- 0.30.8 (§2): the row's change goes through PE:RunOutOfCombat: the zzz, the swords and the marks
-- at once out of a fight, after it in one.
test("status 0.30.8: the row sizes the zzz, the swords and the marks, after the fight when tapped in one", function()
    local c, PE, Slim = statusClient(100)
    local m = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(m.options) do if o.key == "statusSize" then row = o end end
    check(row ~= nil, "no row")
    local function tap(v) m.opts.statusSize = v; PE:Safe("ctrlLayout", row.OnChange, m, v); c:advance(0.1) end
    tap(200)
    sizesAre(c, PE, Slim, SIZES[200], "out of a fight")
    eq(c._state(Slim.view.rest).font[2], 32, "the zzz")
    c:enterCombat()
    tap(125)
    sizesAre(c, PE, Slim, SIZES[200], "in the fight")
    eq(c._state(Slim.view.rest).font[2], 32, "the zzz in the fight")
    c:leaveCombat()
    c:advance(0.1)
    sizesAre(c, PE, Slim, SIZES[125], "after the fight")
    eq(c._state(Slim.view.rest).font[2], 20, "the zzz after the fight")
    statusOnPlan(c, PE, Slim, "125%")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.33.1 (spec docs/superpowers/specs/2026-12-29-0.33.1-lighter.md, section 6): the target's
-- state is read once per health event and shared by the parts that need it. The target bar
-- (SlimBars.lua) hears the event first here and asks for the word; the states part and the
-- marks part, on their own frames, take what that question read.
---------------------------------------------------------------------------

-- Counts the calls of a game function for the target.
local function targetAsks(c, name)
    local orig, counter = rawget(c.env, name), { n = 0 }
    check(type(orig) == "function", "nothing to count: " .. name)
    rawset(c.env, name, function(unit, ...)
        if unit == "target" then counter.n = counter.n + 1 end
        return orig(unit, ...)
    end)
    return counter
end

test("lighter 6: one health event of the target reads its state once and its dead answer once", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24States = 1, b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    setTarget(c, otherPlayer())
    local unconscious, deadOrGhost = targetAsks(c, "UnitIsUnconscious"), targetAsks(c, "UnitIsDeadOrGhost")
    -- In the frame the parts started in, nothing is handed on: each asks for itself, as before.
    c.world.units.target.health = 85
    c:fire("UNIT_HEALTH", "target")
    eq({ unconscious.n, deadOrGhost.n }, { 2, 2 }, "reads in the frame the parts started in")
    c:advance(0.1)
    unconscious.n, deadOrGhost.n = 0, 0
    c.world.units.target.health = 80
    c:fire("UNIT_HEALTH", "target")
    eq(unconscious.n, 1, "state reads for one health event")
    eq(deadOrGhost.n, 1, "dead-or-ghost reads for one health event")
    eq(tostring(targetBar(Slim).value:GetText()), "80")
    -- A second and third event in the same frame: once each again.
    c:fire("UNIT_HEALTH", "target")
    c:fire("UNIT_HEALTH", "target")
    eq({ unconscious.n, deadOrGhost.n }, { 3, 3 }, "reads for three events of one frame")
    c:assertClean()
end)

test("lighter 6: a target that dies between two health events of one frame is seen, with its line and tint", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24States = 1, b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    setTarget(c, otherPlayer())
    c:advance(0.1)
    -- Two events with no time between them: alive, then dead.
    c.world.units.target.health = 10
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "10")
    c.world.units.target.health = 0
    c.world.units.target.dead = true
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "Dead", "the second event of the frame")
    eq(bar.colour, DEAD_TINT, "the tint")
    eq(noted(c, "states: target dead"), 1)
    -- And back, again in the same frame, through the other health event the bar hears.
    c.world.units.target.health = 50
    c.world.units.target.dead = nil
    c:fire("UNIT_MAXHEALTH", "target")
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "50", "alive again")
    eq(bar.colour, FRIEND, "the colour again")
    c:assertClean()
end)

test("lighter 6: a monster that dies is still said once by the marks, and reads Dead", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24States = 1, b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    setTarget(c, hostile())
    local before = #lines(c)
    c.world.units.target.health = 0
    c.world.units.target.dead = true
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "Dead")
    local said = 0
    for i = before + 1, #lines(c) do
        if lines(c)[i]:find("dead", 1, true) then said = said + 1 end
    end
    eq(said, 1, "lines about the death")
    c:fire("UNIT_HEALTH", "target")
    local again = 0
    for i = before + 1, #lines(c) do
        if lines(c)[i]:find("dead", 1, true) then again = again + 1 end
    end
    eq(again, 1, "said again")
    c:assertClean()
end)

test("lighter 6: a hidden answer is not handed on: each part asks for itself, and hidden counts as no", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24States = 1, b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    setTarget(c, otherPlayer({ health = 0, ghost = true }))
    eq(tostring(bar.value:GetText()), "Ghost")
    c:advance(0.1)
    c.world.unitAnswerHidden.UnitIsGhost = true
    c.world.unitAnswerHidden.UnitIsDeadOrGhost = true
    c:fire("UNIT_HEALTH", "target")   -- the state changes (a ghost no more): the bar is drawn again
    eq(tostring(bar.value:GetText()), "0", "hidden answers count as no")
    local unconscious, deadOrGhost = targetAsks(c, "UnitIsUnconscious"), targetAsks(c, "UnitIsDeadOrGhost")
    c:fire("UNIT_HEALTH", "target")
    eq(unconscious.n, 2, "state reads with a hidden answer (the bar's and the part's own)")
    eq(deadOrGhost.n, 2, "dead-or-ghost reads with a hidden answer")
    eq(tostring(bar.value:GetText()), "0", "hidden answers count as no")
    eq(bar.colour, FRIEND)
    c.world.unitAnswerHidden = {}
    c:fire("UNIT_HEALTH", "target")
    eq(tostring(bar.value:GetText()), "Ghost", "plain again")
    eq(bar.colour, GHOST_TINT)
    c:assertClean()
end)

-- The other order: the part's frame hears each health event before the bar's. Nothing kept is
-- used then (what the bar kept would be of the event before), so a death between two events of
-- one frame is still seen.
test("lighter 6: when a part hears the event before the bar, it asks for itself and misses nothing", function()
    local c, PE, Slim = targetClient("WARRIOR", { b24States = 1, b24Marks = 1 })
    check(Slim:Start() == true, "Slim bars did not start")
    local bar = targetBar(Slim)
    setTarget(c, otherPlayer())
    c:advance(0.1)
    local barFrame = c:find(function(r) return r.addonFile == "SlimBars.lua" and r.events.UNIT_HEALTH and r.scripts.OnEvent end)
    local partFrame = c:find(function(r) return r.addonFile == "SlimMarks.lua" and r.events.UNIT_CONNECTION and r.scripts.OnEvent end)
    check(barFrame and partFrame, "test setup: the two frames were not found")
    local function health()
        c:script(partFrame.frame, "OnEvent", "UNIT_HEALTH", "target")
        c:script(barFrame.frame, "OnEvent", "UNIT_HEALTH", "target")
    end
    local unconscious = targetAsks(c, "UnitIsUnconscious")
    c.world.units.target.health = 10
    health()
    eq(unconscious.n, 2, "reads with the part first (each asks for itself)")
    c.world.units.target.health = 0
    c.world.units.target.dead = true
    health()
    eq(noted(c, "states: target dead"), 1, "the death between two events of one frame")
    eq(tostring(bar.value:GetText()), "Dead")
    eq(bar.colour, DEAD_TINT, "the tint")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
