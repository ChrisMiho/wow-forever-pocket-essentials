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
    eq(Auto.RefusedText("k"), "Stopped: the game refused it. It tries again after the next Pocket Essentials update.")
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

-- Final review: a refusal can be caused by something else that ran inside the call; the debug line
-- names what the game blocked (the core's block record), so the log can tell. Debug line only.
test("test_auto_refusal_line_names_what_was_blocked", function()
    local c, PE, Auto, mod = setup()
    PE:SetDebug(true)
    eq(Auto.Call(mod, "k", function() c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "SomeFrame:Show()") end), false)
    eq(Auto.Refused("k"), true)
    local found, unknown = false, false
    local function scan()
        found, unknown = false, false
        for _, line in ipairs(PE.db.debug.lines) do
            if line:find("sellJunk: auto: refused (k): the game forbade SomeFrame:Show()", 1, true) then found = true end
            if line:find("sellJunk: auto: refused (k2): what the game blocked is not known", 1, true) then unknown = true end
        end
    end
    scan()
    check(found, "no line naming what was blocked")
    -- A block with no record of its own (the serial alone went up): the line says so.
    eq(Auto.Call(mod, "k2", function() PE.blockedSerial = PE.blockedSerial + 1 end), false)
    scan()
    check(unknown, "no line for a block without a record")
    -- The log off: no line, the refusal still remembered.
    PE:SetDebug(false)
    local n = #PE.db.debug.lines
    eq(Auto.Call(mod, "k3", function() c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "Other()") end), false)
    eq(Auto.Refused("k3"), true)
    eq(#PE.db.debug.lines, n, "a line with the log off")
end)

test("auto: a refusal survives a reload and is cleared when the addon's version changes", function()
    local db = { autoRefused = { same = "0.0.0-test", old = "0.0.1", junk = 5 } }
    local c, PE, Auto = setup({ saved = db })
    eq(Auto.Refused("same"), true)
    eq(Auto.Refused("old"), false)
    eq(PE.db.autoRefused.old, nil, "the old entry was not dropped")
    eq(PE.db.autoRefused.junk, nil, "a bad entry was not dropped")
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
    local function whyLines()
        local n = 0
        for _, line in ipairs(PE.db.debug.lines) do if line:find("sellJunk: tag: nothing", 1, true) then n = n + 1 end end
        return n
    end
    PE.debugOn = false
    Auto.Why(mod, "tag", "nothing")
    eq(whyLines(), 0, "wrote with the log off")
    PE.debugOn = true
    Auto.Why(mod, "tag", "nothing")
    eq(whyLines(), 1, "no line with the log on")
end)

test("auto: a blocked call through Call prints one chat line in all; a block outside Call still prints the core's", function()
    local c, PE, Auto, mod = setup()
    local function block() c.env.DisplayInterfaceActionBlockedMessage() c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "Fn") end
    local before = #T.chatLines(c)
    eq(Auto.Call(mod, "k", block), false)
    eq(#T.chatLines(c) - before, 1, "our chat lines for one refusal (the game's own popup text is not ours)")
    eq(T.chatLines(c)[#T.chatLines(c)], REFUSAL)
    eq(PE.autoCalling == nil or PE.autoCalling == false, true, "the mark was left set")
    check(PE.blockedSerial > 0, "the block was not counted")
    local saved = false
    for _, e in ipairs(PE.errors) do if e.module == "blocked" then saved = true end end
    check(saved, "the block was not saved for the Help tab")
    block()
    local said = false
    for _, line in ipairs(T.chatLines(c)) do if line:find("The game blocked an action of Pocket Essentials", 1, true) then said = true end end
    check(said, "the core's line is gone for a block outside Auto.Call")
end)

test("auto: the mark is cleared after an fn that raises", function()
    local c, PE, Auto, mod = setup()
    Auto.Call(mod, "k", function() error("boom") end)
    check(not PE.autoCalling, "the mark was left set")
end)

test("auto: a nil module does not error", function()
    local c, PE, Auto = setup()
    Auto.Say(nil, "Hello.")
    eq(T.chatLines(c), { "Hello." })
    local fn = function() PE.blockedSerial = PE.blockedSerial + 1 end
    eq(Auto.Call(nil, "knil", fn), false)
    local lines = T.chatLines(c)
    eq(lines[#lines], "Pocket Essentials: the game does not allow this here.")
end)

test("auto: with the version unreadable a refusal lasts the session, is not saved, and speaks once", function()
    local c, PE, Auto, mod = setup()
    PE.AddonVersion = function() return nil end
    local ran = 0
    local fn = function() ran = ran + 1 PE.blockedSerial = PE.blockedSerial + 1 end
    eq(Auto.Call(mod, "kv", fn), false)
    eq(Auto.Call(mod, "kv", fn), false)
    eq(ran, 1)
    eq(PE.db.autoRefused.kv, nil, "saved without a version")
    local said = 0
    for _, line in ipairs(T.chatLines(c)) do if line == REFUSAL then said = said + 1 end end
    eq(said, 1)
end)

return { known = KNOWN_FAILURES }
