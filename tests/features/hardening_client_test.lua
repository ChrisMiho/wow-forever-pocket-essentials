-- Rules for 0.26.0 item H7, tests follow today's rules (docs/superpowers/specs/2026-12-15-0.26.0-hardening.md):
-- the stand-in's own stricter parts (a secret number says "number" to the addon; an Edit Mode
-- layout written in a fight fails the test), that the addon waits for a fight's end before it
-- writes its layout, and that the "game blocked an action" chat line is said once a session
-- while every block is still saved. Fresh client per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local BLOCK_LINE = "The game blocked an action of Pocket Essentials. Details in Settings, Help tab."

local function linesWith(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------------------
-- The stand-in
---------------------------------------------------------------------------

test("stand-in: a secret number says number to the addon, and sums with it still fail", function()
    local c = T.new()
    local addonType = c.env.type
    local s = c:secret(42)
    eq(addonType(s), "number", "type() of a secret number in the addon's world")
    eq(addonType(c:secret("Ogre")), "string", "type() of a secret text")
    eq(addonType(c:secret(nil)), "nil", "type() of a secret that stands for nothing")
    eq(addonType(5), "number")
    eq(addonType({}), "table")
    eq(type(s), "table", "the harness's own type() is Lua's")
    check(c.env.issecretvalue(s), "issecretvalue does not know the secret")
    check(not pcall(function() return s + 1 end), "a sum with a secret did not fail")
    check(not pcall(function() return s < 1 end), "a comparison with a secret did not fail")
    check(not pcall(function() return "x" .. s end), "joining a secret did not fail")
end)

test("stand-in: a type(v) == number guard no longer skips a secret", function()
    local c = T.new()
    -- Addon-style code, run in the addon's world.
    local chunk = assert(loadstring("local v = ... if type(v) == 'number' then return v + 1 end return 'skipped'"))
    setfenv(chunk, c.env)
    eq(chunk(3), 4)
    check(not pcall(chunk, c:secret(3)), "the guard let a secret through without the sum failing")
end)

test("stand-in: an Edit Mode layout written in a fight is recorded as a problem", function()
    local c = T.new()
    local EM = c.env.C_EditMode
    EM.SetActiveLayout(1)
    eq(c.combatWrites, {}, "out of a fight")
    eq(#c:problems(), 0, "out of a fight")
    c:enterCombat()
    EM.SetActiveLayout(1)
    eq(c.combatWrites, { "SetActiveLayout" })
    local p = c:problems()
    eq(#p, 1)
    check(p[1]:find("written in a fight", 1, true), "the problem does not say so: " .. tostring(p[1]))
    c:leaveCombat()
end)

test("stand-in: the restriction probe's clients have no combat write rule", function()
    local Client = T.Client
    local c = Client.new({ root = T.root, addonDir = T.addonDir, saved = { setup = "skipped" } })
    c:loadAddon()
    c:enterCombat()
    c.env.C_EditMode.SetActiveLayout(1)
    eq(c.combatWrites, {}, "recorded without opts.combatWriteRule")
    c:leaveCombat()
    c:destroy()
end)

---------------------------------------------------------------------------
-- The addon under the stricter stand-in
---------------------------------------------------------------------------

test("layout: switched on in a fight, the Edit Mode layout is written only when the fight ends", function()
    local c, PE = T.new({ gamepadUI = true, setup = function(x)
        x.world.layouts = { layouts = {}, activeLayout = 3 }
        x:addUnitFrames()
    end })
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.5)
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    c:enterCombat()
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(2)
    eq(c.combatWrites, {}, "Edit Mode written in the fight")
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 0, "layouts saved in the fight")
    c:leaveCombat()
    c:advance(1)
    eq(c.combatWrites, {})
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "the layout was not saved once when the fight ended")
    c:assertClean("switched on in a fight")
end)

---------------------------------------------------------------------------
-- Core.lua: the blocked-action chat line
---------------------------------------------------------------------------

test("core: the blocked-action line is said once a session; every block is saved and in the debug log", function()
    local c, PE = T.new({ testBuild = true })
    check(PE.debugOn, "a test build did not switch the Debug log on")
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", "UseContainerItem")
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "ClearAllPoints")
    eq(linesWith(c, BLOCK_LINE), 1, "chat lines for three blocks of three functions")
    local saved = {}
    for _, e in ipairs(PE.errors) do
        if e.module == "blocked" then saved[#saved + 1] = e.msg end
    end
    eq(#saved, 3, "saved blocks on the Help tab")
    local logged = 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        for _, func in ipairs({ "SetAttribute", "UseContainerItem", "ClearAllPoints" }) do
            if line:find("ERROR", 1, true) and line:find(func, 1, true) then logged = logged + 1 end
        end
    end
    eq(logged, 3, "blocks in the debug log")
    eq(PE.blockedSerial, 3)
end)

test("core: after a reload the blocked-action line is said again, once", function()
    local c = T.new()
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    eq(linesWith(c, BLOCK_LINE), 1)
    local saved = rawget(c.env, "PocketEssentialsDB")
    local c2 = T.new({ saved = saved })
    c2:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    c2:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetPoint")
    eq(linesWith(c2, BLOCK_LINE), 1, "chat lines in the new session")
end)

return { known = {} }
