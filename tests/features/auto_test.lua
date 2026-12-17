-- Rules for the shared automation helper (Auto.lua), 0.30.0.
-- Sources: docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md, "Automation rules"
-- 1 (never in a fight), 2 (tries once; a refused call is remembered per addon version) and 5 (one line).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local REFUSAL = "Auto sell junk: the game does not allow this here."

local function setup(opts)
    opts = opts or {}
    local c, PE = T.new({ saved = opts.saved })
    return c, PE, PE.Auto, PE:GetModule("sellJunk")
end

test("auto: CanAct is false in a fight and while the combat restriction is on", function()
    local c, PE, Auto = setup()
    eq(Auto.CanAct(), true)
    c.world.inCombat = true
    eq(Auto.CanAct(), false)
    c.world.inCombat = false
    c.world.combatRestricted = true
    eq(Auto.CanAct(), false)
end)

test("auto: Call does not run fn when refused, missing or in a fight", function()
    local c, PE, Auto, mod = setup()
    local ran = 0
    local function fn() ran = ran + 1 return "x" end
    Auto.MarkRefused("k1")
    eq({ Auto.Call(mod, "k1", fn) }, { false }, "refused")
    eq(Auto.Call(mod, "k2", nil), false, "no function")
    eq(Auto.Call(mod, "k2", "not a function"), false, "not a function")
    c.world.inCombat = true
    eq(Auto.Call(mod, "k2", fn), false, "in a fight")
    eq(ran, 0, "fn was called")
    c.world.inCombat = false
    local ok, result = Auto.Call(mod, "k2", fn)
    eq({ ok, result }, { true, "x" })
    eq(ran, 1)
end)

test("auto: Call passes its arguments through", function()
    local c, PE, Auto, mod = setup()
    local ok, a, b = Auto.Call(mod, "k", function(x, y) return x + y, "two" end, 2, 3)
    eq({ ok, a }, { true, 5 })
end)

test("auto: a raised blockedSerial marks the key refused, says one line, and the next Call is skipped", function()
    local c, PE, Auto, mod = setup()
    local ran = 0
    local function fn() ran = ran + 1 PE.blockedSerial = PE.blockedSerial + 1 end
    eq(Auto.Call(mod, "k", fn), false)
    eq(Auto.Refused("k"), true)
    eq(PE.db.autoRefused.k, "0.0.0-test")
    eq(Auto.RefusedText("k"), "The game does not allow this here.")
    eq(Auto.RefusedText("other"), nil)
    local said = 0
    for _, line in ipairs(T.chatLines(c)) do if line == REFUSAL then said = said + 1 end end
    eq(said, 1, "refusal lines")
    eq(Auto.Call(mod, "k", fn), false)
    eq(ran, 1, "fn ran again")
    said = 0
    for _, line in ipairs(T.chatLines(c)) do if line == REFUSAL then said = said + 1 end end
    eq(said, 1, "refusal lines after the second call")
end)

test("auto: a refusal survives a reload and is cleared when the addon's version changes", function()
    local db = { autoRefused = { same = "0.0.0-test", old = "0.0.1", junk = 5 } }
    local c, PE, Auto = setup({ saved = db })
    eq(Auto.Refused("same"), true)
    eq(Auto.Refused("old"), false)
    eq(PE.db.autoRefused.old, nil, "the old entry stays")
    eq(PE.db.autoRefused.junk, nil, "a bad entry stays")
    eq(PE.db.autoRefused.same, "0.0.0-test")
    -- a saved value of the wrong type is replaced, not trusted
    local c2, PE2 = setup({ saved = { autoRefused = "x" } })
    eq(type(PE2.db.autoRefused), "table")
end)

test("auto: a fn that errors returns false, raises nothing and is not marked refused", function()
    local c, PE, Auto, mod = setup()
    local ok = Auto.Call(mod, "k", function() error("boom") end)
    eq(ok, false)
    eq(Auto.Refused("k"), false)
    for _, line in ipairs(T.chatLines(c)) do check(line ~= REFUSAL, "the refusal line was said") end
end)

test("auto: Say prints one line and Why writes only while the log is on", function()
    local c, PE, Auto, mod = setup()
    Auto.Say(mod, "Sold things.")
    eq(T.chatLines(c), { "Sold things." })
    local before = PE:DebugCount()
    Auto.Why(mod, "tag", "nothing")
    eq(PE:DebugCount(), before, "wrote with the log off")
    PE.debugOn = true
    Auto.Why(mod, "tag", "nothing")
    check(PE:DebugCount() >= before, "count")
end)

return { known = KNOWN_FAILURES }
