-- Rules for "Graphics steps" (Graphics.lua), spec 2026-12-17-0.30.0-automation-and-backlog.md section 9.
-- Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local START = {
    graphicsGroundClutter = "9", graphicsViewDistance = "9", graphicsShadowQuality = "3",
    graphicsParticleDensity = "4", graphicsSpellDensity = "2", graphicsSSAO = "4",
    graphicsLiquidDetail = "3", useMaxFPS = "0", maxFPS = "144",
    raidGraphicsGroundClutter = "5", raidGraphicsViewDistance = "5", raidGraphicsShadowQuality = "2",
    raidGraphicsParticleDensity = "3", raidGraphicsSpellDensity = "1", raidGraphicsSSAO = "2",
    raidGraphicsLiquidDetail = "1", RAIDsettingsEnabled = "0",
}

local function start(opts)
    opts = opts or {}
    return T.new({
        saved = opts.saved,
        setup = function(c)
            for k, v in pairs(START) do c.world.cvars[k] = v end
            if opts.setup then opts.setup(c) end
        end,
        on = opts.on,
    })
end

local function on(opts)
    opts = opts or {}
    opts.on = { "graphics" }
    local c, PE = start(opts)
    return c, PE, PE.Graphics
end

local function row(G, key)
    for _, r in ipairs(G.ROWS) do if r.key == key then return r end end
    error("no row " .. key)
end

local function writes(c, name)
    local out = {}
    for _, call in ipairs(c:callsTo("C_CVar.SetCVar")) do
        if name == nil or call.args[1] == name then out[#out + 1] = call.args end
    end
    return out
end

local function listeners(c, event)
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.events and rec.events[event] then n = n + 1 end
    end
    return n
end

local function lines(c) return T.chatLines(c) end

test("graphics: registered, off by default, experimental, on the Game fixes tab", function()
    local c, PE = start()
    local mod = PE:GetModule("graphics")
    check(mod ~= nil, "not registered")
    eq(mod.label, "Graphics steps")
    eq(mod.experimental, true)
    check(not PE:IsModuleEnabled("graphics"), "on at first install")
    local found = false
    for _, t in ipairs(PE.SETTINGS_TABS) do
        if t.id == "gameFixes" then
            for _, k in ipairs(t.features) do if k == "graphics" then found = true end end
        end
    end
    check(found, "not on the Game fixes tab")
    c:assertClean()
end)

test("graphics: nothing read or registered while off", function()
    local c, PE = start()
    eq(listeners(c, "CVAR_UPDATE"), 0)
    eq(#c:callsTo("C_CVar.GetCVarInfo"), 0, "a CVar read while off")
    eq(#writes(c), 0)
    PE:SetModuleEnabled("graphics", true)
    c:advance(0.1)
    eq(listeners(c, "CVAR_UPDATE"), 1)
    PE:SetModuleEnabled("graphics", false)
    c:advance(0.1)
    eq(listeners(c, "CVAR_UPDATE"), 0)
    c:assertClean()
end)

test("graphics: the rows are the spec's", function()
    local c, PE, G = on()
    local want = {
        { "clutter", "graphicsGroundClutter", "raidGraphicsGroundClutter", { 0, 3, 6, 9 } },
        { "view", "graphicsViewDistance", "raidGraphicsViewDistance", { 0, 2, 4, 6, 9 } },
        { "shadows", "graphicsShadowQuality", "raidGraphicsShadowQuality", { 0, 1, 2, 3 } },
        { "particles", "graphicsParticleDensity", "raidGraphicsParticleDensity", { 1, 2, 3, 4 } },
        { "spells", "graphicsSpellDensity", "raidGraphicsSpellDensity", { 0, 1, 2 } },
        { "ssao", "graphicsSSAO", "raidGraphicsSSAO", { 0, 2, 4 } },
        { "water", "graphicsLiquidDetail", "raidGraphicsLiquidDetail", { 0, 1, 3 } },
        { "fps", "maxFPS", nil, { 30, 40, 60 } },
    }
    eq(#G.ROWS, #want)
    for i, w in ipairs(want) do
        local r = G.ROWS[i]
        eq(r.key, w[1]); eq(r.cvar, w[2]); eq(r.raid, w[3])
        local vals = {}
        for j, s in ipairs(r.steps) do vals[j] = s.value end
        eq(vals, w[4], w[1])
    end
    eq(row(G, "fps").extra.cvar, "useMaxFPS")
    c:assertClean()
end)

test("graphics: a row is not offered when the setting is missing, secure, read-only, locked or hidden", function()
    local c, PE, G = on({ setup = function(c)
        c.world.cvars.graphicsGroundClutter = nil
        c.world.cvarInfo = {
            graphicsViewDistance = { secure = true },
            graphicsShadowQuality = { readOnly = true },
            graphicsParticleDensity = { locked = true },
        }
    end })
    c.world.cvars.graphicsSpellDensity = c:secret("2")
    c.world.cvars.graphicsSSAO = "abc"
    for _, k in ipairs({ "clutter", "view", "shadows", "particles", "spells", "ssao" }) do
        eq(G.Offered(row(G, k)), false, k)
    end
    eq(G.Offered(row(G, "water")), true)
    eq(G.Offered(row(G, "fps")), true)
    -- The preset skips them and writes nothing for them.
    G.Lighter()
    eq(#writes(c, "graphicsViewDistance"), 0)
    eq(#writes(c, "graphicsSpellDensity"), 0)
    c:assertClean()
end)

test("graphics: the first write saves the previous value once", function()
    local c, PE, G = on()
    local r = row(G, "clutter")
    G.Set(r, 3)
    eq(c.world.cvars.graphicsGroundClutter, "3")
    eq(PE.db.options.graphics.gfxWas.graphicsGroundClutter, "9")
    eq(PE.db.options.graphics.gfxWrote.graphicsGroundClutter, 3)
    G.Set(r, 6)
    eq(c.world.cvars.graphicsGroundClutter, "6")
    eq(PE.db.options.graphics.gfxWas.graphicsGroundClutter, "9", "the saved value was overwritten")
    eq(PE.db.options.graphics.gfxWrote.graphicsGroundClutter, 6)
    c:assertClean()
end)

test("graphics: writes only when different, and reads back", function()
    local c, PE, G = on()
    local r = row(G, "shadows")
    G.Set(r, 3) -- already 3
    eq(#writes(c, "graphicsShadowQuality"), 0, "wrote the value it already had")
    -- Nothing was written, so nothing is ours to put back: the row reads "Game's setting".
    eq(PE.db.options.graphics.gfxWas.graphicsShadowQuality, nil, "a value never written was kept")
    eq(PE.db.options.graphics.gfxWrote.graphicsShadowQuality, nil)
    eq(G.Current(r), "game")
    G.Set(r, 1)
    G.Set(r, 1)
    eq(#writes(c, "graphicsShadowQuality"), 1)
    -- The game ignores a write: the row says so, nothing is retried, the saved value is dropped.
    c.world.cvarIgnore = { graphicsViewDistance = true }
    local v = row(G, "view")
    G.Set(v, 2)
    eq(#writes(c, "graphicsViewDistance"), 1, "retried")
    eq(G.Failed(v), true)
    eq(G.HelpText(v), "The game did not take this.")
    eq(PE.db.options.graphics.gfxWas.graphicsViewDistance, nil)
    eq(PE.db.options.graphics.gfxWrote.graphicsViewDistance, nil)
    c:assertClean()
end)

test("graphics: the raid twin is written when the raid settings are on", function()
    local c, PE, G = on({ setup = function(c) c.world.cvars.RAIDsettingsEnabled = "1" end })
    G.Set(row(G, "clutter"), 3)
    eq(c.world.cvars.raidGraphicsGroundClutter, "3")
    eq(c.world.cvars.graphicsGroundClutter, "9")
    eq(PE.db.options.graphics.gfxWas.raidGraphicsGroundClutter, "5")
    eq(PE.db.options.graphics.gfxWas.graphicsGroundClutter, nil)
    c:assertClean()
end)

test("graphics: an unreadable raid switch uses the normal name", function()
    local c, PE, G = on()
    c.world.cvars.RAIDsettingsEnabled = c:secret("1")
    G.Set(row(G, "clutter"), 3)
    eq(c.world.cvars.graphicsGroundClutter, "3")
    c:assertClean()
end)

test("graphics: frame cap writes both settings", function()
    local c, PE, G = on()
    G.Set(row(G, "fps"), 40)
    eq(c.world.cvars.maxFPS, "40")
    eq(c.world.cvars.useMaxFPS, "1")
    eq({ G.Back() }, { 1, 0 }, "the frame cap is one row")
    eq(c.world.cvars.maxFPS, "144")
    eq(c.world.cvars.useMaxFPS, "0")
    local l = lines(c)
    eq(l[#l], "Put back 1 setting.")
    c:assertClean()
end)

test("graphics: the lighter preset writes each setting once", function()
    local c, PE, G = on()
    G.Lighter()
    eq(c.world.cvars.graphicsGroundClutter, "3")
    eq(c.world.cvars.graphicsViewDistance, "4")
    eq(c.world.cvars.graphicsShadowQuality, "1")
    eq(c.world.cvars.graphicsParticleDensity, "2")
    eq(c.world.cvars.graphicsSpellDensity, "1")
    eq(c.world.cvars.graphicsSSAO, "0")
    eq(c.world.cvars.maxFPS, "40")
    eq(c.world.cvars.useMaxFPS, "1")
    eq(#writes(c, "graphicsGroundClutter"), 1)
    -- water has no step in the preset
    eq(c.world.cvars.graphicsLiquidDetail, "3")
    local l = lines(c)
    eq(l[#l], "Lighter settings applied (7).")
    G.Lighter()
    eq(#writes(c, "graphicsGroundClutter"), 1, "written again")
    c:assertClean()
end)

test("graphics: back restores only values still ours", function()
    local c, PE, G = on()
    G.Lighter()
    c.world.cvars.graphicsShadowQuality = "2" -- changed since
    local restored, left = G.Back()
    eq(restored, 6, "restored count") -- seven rows (the frame cap is one row of two settings), less shadows
    eq(left, 1)
    eq(c.world.cvars.graphicsShadowQuality, "2", "a changed value was overwritten")
    eq(c.world.cvars.graphicsGroundClutter, "9")
    eq(c.world.cvars.maxFPS, "144")
    eq(next(PE.db.options.graphics.gfxWas), nil, "gfxWas not cleared")
    eq(next(PE.db.options.graphics.gfxWrote), nil)
    local l = lines(c)
    eq(l[#l], "Put back 6 settings; left 1 the game or you changed since.")
    c:assertClean()
end)

test("graphics: switching the master off runs back", function()
    local c, PE, G = on()
    G.Set(row(G, "clutter"), 0)
    PE:SetModuleEnabled("graphics", false)
    c:advance(0.1)
    eq(c.world.cvars.graphicsGroundClutter, "9")
    eq(listeners(c, "CVAR_UPDATE"), 0)
    c:assertClean()
end)

test("graphics: in a fight nothing is written until it ends", function()
    local c, PE, G = on()
    c:enterCombat()
    G.Lighter()
    G.Set(row(G, "clutter"), 0)
    eq(#writes(c), 0, "wrote in a fight")
    c:leaveCombat()
    eq(#writes(c) > 0, true, "never ran")
    c:assertClean()
end)

test("graphics: a change by the game is forgotten and never re-applied", function()
    local c, PE, G = on()
    local r = row(G, "clutter")
    G.Set(r, 3)
    c.world.cvars.graphicsGroundClutter = "6"
    c:fire("CVAR_UPDATE", "graphicsGroundClutter", "6")
    eq(PE.db.options.graphics.gfxWrote.graphicsGroundClutter, nil)
    eq(G.Current(r), "game")
    eq(c.world.cvars.graphicsGroundClutter, "6")
    eq(#writes(c, "graphicsGroundClutter"), 1, "re-applied")
    -- other names are ignored
    c:fire("CVAR_UPDATE", "somethingElse", "1")
    c:assertClean()
end)

test("graphics: our own write does not count as a change by the game", function()
    local c, PE, G = on()
    local r = row(G, "clutter")
    G.Set(r, 3)
    G.Set(r, 6)
    eq(PE.db.options.graphics.gfxWrote.graphicsGroundClutter, 6)
    eq(G.Current(r), 6)
    c:assertClean()
end)

test("graphics: Game's setting on a row puts back what we saved", function()
    local c, PE, G = on()
    local r = row(G, "view")
    G.Set(r, 2)
    G.Set(r, nil)
    eq(c.world.cvars.graphicsViewDistance, "9")
    eq(PE.db.options.graphics.gfxWas.graphicsViewDistance, nil)
    c:assertClean()
end)

test("graphics: the settings page draws with the rows and the two buttons", function()
    local c, PE, G = on()
    PE:OpenSettings("gameFixes")
    c:advance(0.2)
    c:assertClean()
end)

test("graphics: the file never names render scale, anti-aliasing or the quality slider", function()
    local f = assert(io.open(T.addonDir .. "/Graphics.lua"))
    local text = f:read("*a"):lower()
    f:close()
    for _, bad in ipairs({ "renderscale", "ffxantialiasingmode", "msaaquality", "graphicsquality" }) do
        check(not text:find(bad, 1, true), "names " .. bad)
    end
end)

---------------------------------------------------------------------------
-- Final review: what is counted, and what Back puts back across a reload and a raid-settings flip
---------------------------------------------------------------------------

test("graphics: the preset on a value that already matches writes nothing and does not count it", function()
    local c, PE, G = on({ setup = function(c) c.world.cvars.graphicsShadowQuality = "1" end })
    G.Lighter()
    eq(#writes(c, "graphicsShadowQuality"), 0, "wrote the value it already had")
    eq(PE.db.options.graphics.gfxWas.graphicsShadowQuality, nil)
    eq(G.Current(row(G, "shadows")), "game")
    local l = lines(c)
    eq(l[#l], "Lighter settings applied (6).")
    eq({ G.Back() }, { 6, 0 })
    l = lines(c)
    eq(l[#l], "Put back 6 settings.")
    eq(c.world.cvars.graphicsShadowQuality, "1")
    c:assertClean()
end)

test("graphics: a change by the game, then Back: left alone and counted as left", function()
    local c, PE, G = on()
    local r = row(G, "clutter")
    G.Set(r, 3)
    G.Set(row(G, "view"), 2)
    c.world.cvars.graphicsGroundClutter = "6"
    c:fire("CVAR_UPDATE", "graphicsGroundClutter", "6")
    eq({ G.Back() }, { 1, 1 })
    eq(c.world.cvars.graphicsGroundClutter, "6", "the game's change was overwritten")
    eq(c.world.cvars.graphicsViewDistance, "9")
    local l = lines(c)
    eq(l[#l], "Put back 1 setting; left 1 the game or you changed since.")
    eq(next(PE.db.options.graphics.gfxWas), nil, "gfxWas not cleared")
    -- Written again after the change: the value kept is the one the game had then.
    G.Set(r, 0)
    eq(PE.db.options.graphics.gfxWas.graphicsGroundClutter, "6")
    G.Back()
    eq(c.world.cvars.graphicsGroundClutter, "6")
    -- Switching the card off when nothing is left to put back says nothing.
    G.Set(r, 3)
    c.world.cvars.graphicsGroundClutter = "9"
    c:fire("CVAR_UPDATE", "graphicsGroundClutter", "9")
    local before = #lines(c)
    PE:SetModuleEnabled("graphics", false)
    c:advance(0.1)
    eq(#lines(c), before, "a line at switch-off with nothing put back")
    eq(next(PE.db.options.graphics.gfxWas), nil)
    c:assertClean()
end)

test("graphics: a reload between our write and Back keeps the saved values; Back restores only what is still ours", function()
    local c, PE, G = on()
    G.Lighter()
    local cvars = {}
    for k, v in pairs(c.world.cvars) do cvars[k] = v end
    cvars.graphicsViewDistance = "6" -- changed while the addon was not looking
    local c2, PE2 = T.new({ saved = rawget(c.env, "PocketEssentialsDB"), savedChar = rawget(c.env, "PocketEssentialsCharDB"),
        setup = function(cl) for k, v in pairs(cvars) do cl.world.cvars[k] = v end end })
    check(PE2:IsModuleEnabled("graphics"), "the switch did not survive the reload")
    eq(PE2.db.options.graphics.gfxWas.graphicsGroundClutter, "9", "the saved value was lost")
    eq(PE2.db.options.graphics.gfxWrote.graphicsGroundClutter, 3)
    local G2 = PE2.Graphics
    eq(G2.Current(row(G2, "clutter")), 3)
    eq(G2.Current(row(G2, "view")), "game", "a changed setting still reads as ours")
    eq({ G2.Back() }, { 6, 1 })
    eq(c2.world.cvars.graphicsGroundClutter, "9")
    eq(c2.world.cvars.graphicsViewDistance, "6", "a changed setting was overwritten")
    eq(c2.world.cvars.maxFPS, "144")
    eq(c2.world.cvars.useMaxFPS, "0")
    eq(next(PE2.db.options.graphics.gfxWas), nil)
    c2:assertClean()
end)

test("graphics: after the game's raid settings flip, the row restores its current twin and Back restores both", function()
    local c, PE, G = on()
    local r = row(G, "clutter")
    G.Set(r, 3)
    eq(c.world.cvars.graphicsGroundClutter, "3")
    c.world.cvars.RAIDsettingsEnabled = "1"
    c:fire("CVAR_UPDATE", "RAIDsettingsEnabled", "1")
    eq(G.Current(r), "game", "the raid twin is not ours")
    G.Set(r, 6) -- now writes the raid twin
    eq(c.world.cvars.raidGraphicsGroundClutter, "6")
    eq(c.world.cvars.graphicsGroundClutter, "3")
    G.Set(r, nil) -- the row's own "Game's setting": the current twin only
    eq(c.world.cvars.raidGraphicsGroundClutter, "5")
    eq(c.world.cvars.graphicsGroundClutter, "3", "the other twin was put back by the row")
    eq(PE.db.options.graphics.gfxWas.graphicsGroundClutter, "9")
    eq({ G.Back() }, { 1, 0 })
    eq(c.world.cvars.graphicsGroundClutter, "9", "Back left the other twin")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
