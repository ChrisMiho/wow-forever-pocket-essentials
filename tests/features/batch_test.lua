-- Rules for the batch rows (Batch.lua): the four lists, reading a row, the listeners and SetAll.
-- Sources: docs/superpowers/specs/2026-11-27-0.22.0-parked-batch.md, "How the batch is made
-- safe to test" (points 1, 3 and 5).
-- 0.26.0 (docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, Part A): the rows are folded in.
-- This file runs with today's rules: 33 keys built in (saved 1 at every load, Batch.Force), four
-- kept as settings (b25Party and b22Timers On for a new player, b25Quests and b24StepAside Off).
-- More on the built-in keys is in cleanup_test.lua. Removed with what they tested: the four login
-- lines ("batch: ... rows:"), the version headings and "Turn all on / off" rows of the Controller
-- tab, the row "Buff timer bars", and the "every row Off on a fresh login" tests (no player can
-- reach a built-in row's Off any more).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local KEYS = { "b22Empty", "b22Arrows", "b22Dpad", "b22Strip", "b22Marks", "b22Menu", "b22More", "b22Timers",
    "b22OwnLayout", "b22Panels", "b22Mount" }
local KEYS23 = { "b23Options", "b23Wheels", "b23Rest" }
local KEYS24 = { "b24Questie", "b24Combo", "b24Happy", "b24Aggro", "b24Elite", "b24PvP", "b24Marks", "b24Cast",
    "b24PetPower", "b24Totems", "b24States", "b24Debuffs", "b24BarsHigh", "b24StepAside" }
local KEYS25 = { "b25Party", "b25Raid", "b25Timers", "b25Debuffs", "b25Quests", "b25Map", "b25Text", "b25Marks",
    "b25ChatFight" }
-- What a new player gets for each kept row (ControllerLayout.lua, the module's defaults).
local KEPT_NEW = { b25Party = 1, b25Quests = 0, b22Timers = 1, b24StepAside = 0 }
local function opts(PE) return PE.db.options.ctrlLayout end

-- Every key of the four lists saved 0, as a test's starting point for SetAll.
local function AllOff(PE)
    for _, list in ipairs({ KEYS, KEYS23, KEYS24, KEYS25 }) do
        for _, key in ipairs(list) do opts(PE)[key] = 0 end
    end
end

-- A row's value on a fresh login: 1 for a built-in key, the default for a kept one.
local function Fresh(key) return KEPT_NEW[key] or 1 end

test("batch: on a fresh login every built-in row is On, the kept rows as a new player has them, and On reads only a saved 1", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION, "0.22.0")
    eq(#PE.Batch.ROWS, 11)
    for i, key in ipairs(KEYS) do
        eq(PE.Batch.ROWS[i].key, key)
        eq(opts(PE)[key], Fresh(key), key)
        eq(PE.Batch.On(key), Fresh(key) == 1, key)
    end
    eq(opts(PE).b22BarsSide, 0)
    for _, key in ipairs(KEYS) do
        opts(PE)[key] = 0
        eq(PE.Batch.On(key), false, key)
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

test("batch: SetAll flips every row and tells a listener only when its row changed", function()
    local c, PE = T.new({})
    AllOff(PE)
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
    PE.Batch.Listen("b24StepAside", function() error("boom") end)
    PE.Batch.Listen("b24StepAside", function() ran = true end)
    opts(PE).b24StepAside = 1
    PE.Batch.Changed("b24StepAside")
    check(ran, "the second listener did not run")
    check(#PE.errors >= 1, "the failure was not logged")
end)

test("batch: with the Debug log off, nothing is written", function()
    local c = T.new({})
    eq(rawget(c.env, "PocketEssentialsDB").debug.lines, {})
end)

test("batch 0.23: the three rows are built in and On on a fresh login", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION23, "0.23.0")
    eq(#PE.Batch.ROWS23, 3)
    for i, key in ipairs(KEYS23) do
        eq(PE.Batch.ROWS23[i].key, key)
        eq(PE.Batch.BUILT_IN[key], true, key)
        eq(PE.Batch.On(key), true, key)
        eq(opts(PE)[key], 1, key)
    end
    eq({ PE.Batch.ROWS23[1].reload, PE.Batch.ROWS23[2].reload, PE.Batch.ROWS23[3].reload }, { true, true, false })
    c:assertClean()
end)

test("batch 0.23: SetAll with the 0.23.0 list flips only those rows", function()
    local c, PE = T.new({})
    AllOff(PE)
    PE.Batch.SetAll(true, PE.Batch.ROWS23)
    for _, key in ipairs(KEYS23) do eq(opts(PE)[key], 1, key) end
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    PE.Batch.SetAll(false, PE.Batch.ROWS23)
    for _, key in ipairs(KEYS23) do eq(opts(PE)[key], 0, key) end
    PE.Batch.SetAll(true)
    PE.Batch.SetAll(false, PE.Batch.ROWS23)
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 1, key) end
    eq(#PE.errors, 0)
end)

local LABELS24 = { "QuestieDB warning", "Combo points", "Pet happiness", "Aggro edge", "Elite, rare and level colour",
    "PvP flag", "Raid marker, quest boss, Dead", "Cast bar icon and shield", "Pet power and attacking", "Totems",
    "In combat and other states", "Your debuffs on the target", "The game's bars above the map (reload)",
    "Step aside without the Gamepad UI" }

test("batch 0.24: on a fresh login the thirteen built-in rows are On and Step aside is Off", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION24, "0.24.0")
    eq(#PE.Batch.ROWS24, 14)
    for i, key in ipairs(KEYS24) do
        eq(PE.Batch.ROWS24[i].key, key)
        eq(PE.Batch.BUILT_IN[key], (KEPT_NEW[key] == nil) or nil, key)
        eq(PE.Batch.On(key), Fresh(key) == 1, key)
        eq(opts(PE)[key], Fresh(key), key)
    end
    c:assertClean()
end)

test("batch 0.24: SetAll with the 0.24.0 list flips only those rows", function()
    local c, PE = T.new({})
    AllOff(PE)
    opts(PE).b23Rest = 1
    PE.Batch.SetAll(true, PE.Batch.ROWS24)
    for _, key in ipairs(KEYS24) do eq(opts(PE)[key], 1, key) end
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    eq({ opts(PE).b23Options, opts(PE).b23Wheels, opts(PE).b23Rest }, { 0, 0, 1 })
    PE.Batch.SetAll(false, PE.Batch.ROWS24)
    for _, key in ipairs(KEYS24) do eq(opts(PE)[key], 0, key) end
    eq({ opts(PE).b23Options, opts(PE).b23Wheels, opts(PE).b23Rest }, { 0, 0, 1 })
    eq(#PE.errors, 0)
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

local LABELS25 = { "Teammate boxes", "Raid frames in the top corner", "Timers by side", "Your debuffs: bigger, with numbers",
    "Quest list off, quest timer", "Map size", "Text at 16 (reload)", "Marks at 16 (reload)", "Chat in a fight" }

test("batch 0.25: on a fresh login the seven built-in rows and Teammate boxes are On, the quest list row Off", function()
    local c, PE = T.new({})
    eq(PE.Batch.VERSION25, "0.25.0")
    eq(#PE.Batch.ROWS25, 9)
    for i, key in ipairs(KEYS25) do
        local r = PE.Batch.ROWS25[i]
        eq(r.key, key)
        eq(r.label .. (r.reload and " (reload)" or ""), LABELS25[i], key)
        check(r.reload == true or r.reload == false, key .. ": reload is not true or false")
        eq(PE.Batch.BUILT_IN[key], (KEPT_NEW[key] == nil) or nil, key)
        eq(PE.Batch.On(key), Fresh(key) == 1, key)
        eq(opts(PE)[key], Fresh(key), key)
    end
    c:assertClean()
end)

test("batch 0.25: SetAll with the 0.25.0 list flips only those rows", function()
    local c, PE = T.new({})
    AllOff(PE)
    opts(PE).b24Totems = 1
    PE.Batch.SetAll(true, PE.Batch.ROWS25)
    for _, key in ipairs(KEYS25) do eq(opts(PE)[key], 1, key) end
    for _, key in ipairs(KEYS) do eq(opts(PE)[key], 0, key) end
    for _, key in ipairs(KEYS23) do eq(opts(PE)[key], 0, key) end
    for _, key in ipairs(KEYS24) do eq(opts(PE)[key], key == "b24Totems" and 1 or 0, key) end
    PE.Batch.SetAll(false, PE.Batch.ROWS25)
    for _, key in ipairs(KEYS25) do eq(opts(PE)[key], 0, key) end
    eq(opts(PE).b24Totems, 1, "Turn all off for 0.25.0 changed a 0.24.0 row")
    eq(#PE.errors, 0)
end)

return { known = KNOWN_FAILURES }
