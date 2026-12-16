-- Rules for the four switches kept from the batch (Batch.lua): reading a switch, the listeners, and
-- what a new player gets for each.
-- Sources: docs/superpowers/specs/2026-11-27-0.22.0-parked-batch.md, "How the batch is made
-- safe to test" (points 1, 3 and 5).
-- 0.26.0 (docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, Part A): the rows are folded in; four
-- are kept as settings (b25Party and b22Timers On for a new player, b25Quests and b24StepAside Off).
-- 0.29.0 (docs/superpowers/specs/2026-12-16-0.29.0-after-test-42.md, section 7): the lists of
-- switches, the version headings, Batch.SetAll and Batch.Force are gone with the other 33 switches;
-- cleanup_test.lua has the saved values they left behind.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local KEPT = { "b25Party", "b25Quests", "b22Timers", "b24StepAside" }
-- What a new player gets for each kept row (ControllerLayout.lua, the module's defaults).
local KEPT_NEW = { b25Party = 1, b25Quests = 0, b22Timers = 1, b24StepAside = 0 }
local function opts(PE) return PE.db.options.ctrlLayout end

test("batch: on a fresh login the kept rows are as a new player has them, and On reads only a saved 1", function()
    local c, PE = T.new({})
    for _, key in ipairs(KEPT) do
        eq(opts(PE)[key], KEPT_NEW[key], key)
        eq(PE.Batch.On(key), KEPT_NEW[key] == 1, key)
        opts(PE)[key] = 0
        eq(PE.Batch.On(key), false, key)
        opts(PE)[key] = 1
        eq(PE.Batch.On(key), true, key)
    end
    opts(PE).b25Party = true
    eq(PE.Batch.On("b25Party"), false, "only 1 counts")
    c:assertClean()
end)

test("batch: the lists, the versions, Turn all and the forced load are gone", function()
    local _, PE = T.new({})
    for _, name in ipairs({ "ROWS", "ROWS23", "ROWS24", "ROWS25", "VERSION", "VERSION23", "VERSION24", "VERSION25",
        "SetAll", "Force", "BUILT_IN", "KEPT" }) do
        eq(PE.Batch[name], nil, name)
    end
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

test("batch: Changed tells every listener of that row, with the row's value", function()
    local c, PE = T.new({})
    local seen = {}
    PE.Batch.Listen("b25Party", function(on) seen[#seen + 1] = on end)
    PE.Batch.Listen("b25Party", function(on) seen[#seen + 1] = "second" end)
    opts(PE).b25Party = 0
    PE.Batch.Changed("b25Party")
    opts(PE).b25Party = 1
    PE.Batch.Changed("b25Party")
    eq(seen, { false, "second", true, "second" })
    PE.Batch.Changed("b25Quests") -- no listener of ours here: nothing happens
    c:assertClean()
end)

test("batch: with the Debug log off, nothing is written", function()
    local c = T.new({})
    eq(rawget(c.env, "PocketEssentialsDB").debug.lines, {})
end)

return { known = KNOWN_FAILURES }
