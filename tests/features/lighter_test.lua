-- Rules of the 0.33.1 performance round: work is done only when something changed, and what is
-- on screen ends the same as before for the same events.
-- Source: docs/superpowers/specs/2026-12-29-0.33.1-lighter.md, sections 1 to 7. Each test names
-- its section. Calls are counted through the stand-in client (tests/lib/fakeclient.lua): the
-- game's functions are wrapped by the test, and the runs inside the addon's error catcher are
-- counted with the measuring hook (PE:StartMeasure, one count per run of a PE:Wrap or PE:Safe).
--
-- These prove the logic offline. What the game spends on a frame only the device can show.
local T = ...
local test, eq, check = T.test, T.eq, T.check
local QW = dofile(T.root .. "/tests/lib/questworld.lua")

local KNOWN_FAILURES = {
}

-- The quest tests need QuestieDB; without it they are left out and the others still run.
local function questTest(name, fn)
    if T.questieDB then test(name, fn) end
end

-- Starts the measuring hook with a clock that stands still; returns a function that gives the
-- number of runs inside the error catcher counted for a feature so far.
local function catcherRuns(c, PE)
    c.profileMs = 0
    rawset(c.env, "debugprofilestop", function() return c.profileMs end)
    local counters = PE:StartMeasure()
    check(type(counters) == "table", "the measuring hook did not start")
    return function(key) return counters[key] and counters[key].calls or 0 end
end

-- Wraps one function of a table so its calls are counted; returns the counter { n = }.
local function count(tbl, name)
    local orig, counter = tbl[name], { n = 0 }
    check(type(orig) == "function", "nothing to count: " .. tostring(name))
    rawset(tbl, name, function(...)
        counter.n = counter.n + 1
        return orig(...)
    end)
    return counter
end

local MINI_YARDS = 466 + 2 / 3          -- minimap diameter at zoom 0 outdoors (QuestIcons.lua MINIMAP_YARDS)

local function newQuests(on, spec)
    spec = spec or { quests = { { id = QW.ONE } }, focus = QW.ONE, watched = {} }
    local c, PE = T.new({ quest = true, on = on, setup = function(c)
        QW.setup(c, spec)
        rawset(c.env, "IsResting", function() return false end)
    end })
    c:advance(1.2)
    QW.check(c, PE)
    return c, PE
end

local function miniIcons(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "QuestIcons.lua" and rec.type == "Button" and rec.parent == c.minimap and rec.frame:IsVisible() then
            out[#out + 1] = rec.frame
        end
    end
    return out
end

local function offsetOf(icon)
    local _, _, _, dx, dy = icon:GetPoint(1)
    return dx, dy
end

-- Puts the player so that `spot` is dx right and dy up of the minimap's middle, in the map's units.
local function standSoThat(c, spot, dx, dy)
    local perYardUnits = c.minimap:GetWidth() / MINI_YARDS
    c.world.player.x = spot.x - dx / (QW.WIDTH * perYardUnits)
    c.world.player.y = spot.y + dy / (QW.HEIGHT * perYardUnits)
end

local function near(a, b, msg, tol)
    check(type(a) == "number" and math.abs(a - b) < (tol or 1e-6), (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

---------------------------------------------------------------------------
-- Section 1: the scripts that run every frame
---------------------------------------------------------------------------

questTest("lighter 1: the minimap icons' frame script enters the error catcher only when its interval is due", function()
    local c, PE = newQuests({ "questIcons" })
    local rec = c:find(function(r) return r.addonFile == "QuestIcons.lua" and r.type == "Frame" and r.parent == c.minimap end)
    check(rec and rec.scripts.OnUpdate, "the minimap icons are not ticking")
    local runs = catcherRuns(c, PE)
    local tick = rec.scripts.OnUpdate
    tick(rec.frame, 1)                                  -- due: the sum starts again at 0
    local before = runs("questIcons")
    check(before >= 1, "a due interval did not run the update")
    for _ = 1, 6 do tick(rec.frame, 0.016) end          -- 0.096 s: not due
    eq(runs("questIcons"), before, "the error catcher was entered before the interval was due")
    tick(rec.frame, 0.016)                              -- 0.112 s: due
    eq(runs("questIcons"), before + 1, "the update did not run once when due")
    c:assertClean("minimap tick")
end)

questTest("lighter 1: the quest arrow's frame script enters the error catcher only when its interval is due", function()
    local c, PE = newQuests({ "questArrow" })
    local rec = c:find(function(r) return r.addonFile == "QuestArrow.lua" and r.scripts.OnUpdate ~= nil end)
    check(rec, "the arrow is not ticking")
    local runs = catcherRuns(c, PE)
    local tick = rec.scripts.OnUpdate
    tick(rec.frame, 5)
    local before = runs("questArrow")
    check(before >= 1, "a due interval did not run the update")
    for _ = 1, 6 do tick(rec.frame, 0.016) end
    eq(runs("questArrow"), before, "the error catcher was entered before the interval was due")
    tick(rec.frame, 0.016)
    check(runs("questArrow") > before, "the update did not run when due")
    c:assertClean("arrow tick")
end)

-- An elapsed time that is not a number was an error inside the catcher before 0.33.1 (reported
-- on the Help tab, nothing raised into the game); it still is.
questTest("lighter 1: an elapsed time that is not a number still lands in the arrow's error catcher", function()
    local c, PE = newQuests({ "questArrow" })
    local rec = c:find(function(r) return r.addonFile == "QuestArrow.lua" and r.scripts.OnUpdate ~= nil end)
    local ok = pcall(rec.scripts.OnUpdate, rec.frame, nil)
    check(ok, "the frame script raised into the game")
    local found = false
    for _, e in ipairs(PE.errors) do if e.module == "questArrow" then found = true end end
    check(found, "the error was not reported under the arrow")
end)

test("lighter 1: the square map's words enter the error catcher only when the clock or the coordinates are due", function()
    local c, PE = T.new({ setup = function(c) c:addMapParts() end })
    PE.MapLook:Place({ mapLook = 1 }, false)
    check(PE.MapLook:IsSquare() == true, "the square map was not placed")
    local rec = c:find(function(r) return r.addonFile == "MapLook.lua" and r.scripts.OnUpdate ~= nil end)
    check(rec, "the words are not ticking")
    local runs = catcherRuns(c, PE)
    local tick = rec.scripts.OnUpdate
    tick(rec.frame, 30)                                 -- both due
    local before = runs("ctrlLayout")
    check(before >= 1, "a due interval did not run the refresh")
    for _ = 1, 20 do tick(rec.frame, 0.016) end         -- 0.32 s: neither due (coordinates every 0.5 s)
    eq(runs("ctrlLayout"), before, "the error catcher was entered with nothing due")
    for _ = 1, 12 do tick(rec.frame, 0.016) end         -- 0.512 s: the coordinates are due once
    eq(runs("ctrlLayout"), before + 1, "the coordinates were not refreshed once when due")
    c:assertClean("map words tick")
end)

---------------------------------------------------------------------------
-- Section 2: the player's position, the minimap icons
---------------------------------------------------------------------------

questTest("lighter 2: the position is read once per frame however many ask, and again in the next frame", function()
    local c, PE = newQuests({ "questIcons", "questArrow" })
    local QD = PE.QuestData
    local reads = count(rawget(c.env, "C_Map"), "GetPlayerMapPosition")
    c:advance(0.1)
    local frame = reads.n
    local m1, x1, y1 = QD:GetPlayerPosition()
    local m2, x2, y2 = QD:GetPlayerPosition()
    eq(reads.n, frame, "the position was read again in the same frame")
    eq({ m1, x1, y1 }, { QW.HOME, c.world.player.x, c.world.player.y })
    eq({ m2, x2, y2 }, { m1, x1, y1 })
    -- The icons and the arrow both tick every 0.1 s: one read per frame for the two.
    reads.n = 0
    c:advance(1)
    check(reads.n <= 10, "more than one read per frame: " .. reads.n .. " in 10 frames")
    check(reads.n >= 9, "the position was not read each frame: " .. reads.n)
    -- The next frame has the new answer.
    c.world.player.x, c.world.player.y = 0.30, 0.40
    c:advance(0.1)
    eq({ QD:GetPlayerPosition() }, { QW.HOME, 0.30, 0.40 })
    c:assertClean("position")
end)

questTest("lighter 2: a position that cannot be read is never kept", function()
    local c, PE = newQuests({ "questIcons" })
    local QD = PE.QuestData
    c:advance(0.1)
    check(QD:GetPlayerPosition() ~= nil, "test setup: no position")
    c.world.instance = true
    c:advance(0.1)
    local reads = count(rawget(c.env, "C_Map"), "GetBestMapForUnit")
    eq(QD:GetPlayerPosition(), nil)
    eq(QD:GetPlayerPosition(), nil)
    eq(reads.n, 2, "a not-readable position was answered from memory")
    c.world.instance = false
    check(QD:GetPlayerPosition() == QW.HOME, "readable again in the same frame, still nil")
    c:assertClean("position not readable")
end)

questTest("lighter 2: a hidden position is not kept and not handed out later as a plain one", function()
    local c, PE = newQuests({ "questIcons" })
    local QD = PE.QuestData
    c:advance(0.1)
    local map = rawget(c.env, "C_Map")
    local orig = map.GetPlayerMapPosition
    local hidden = true
    rawset(map, "GetPlayerMapPosition", function(...)
        if hidden then return c:secret({ x = 0.5, y = 0.5 }) end
        return orig(...)
    end)
    c:advance(0.1)
    eq(QD:GetPlayerPosition(), nil, "a hidden position was answered")
    eq(QD:GetPlayerPosition(), nil, "a hidden position was answered the second time")
    hidden = false
    eq({ QD:GetPlayerPosition() }, { QW.HOME, c.world.player.x, c.world.player.y }, "readable again")
    c:assertClean("hidden position")
end)

questTest("lighter 2: a minimap icon is placed again only when its spot moved half a pixel or more", function()
    local c, PE = newQuests({ "questIcons" })
    local spot = PE.QuestData:GetPinsForQuest(QW.ONE)[QW.HOME][1]
    standSoThat(c, spot, 20, 10)
    c:advance(0.5)
    local icons = miniIcons(c)
    eq(#icons, 1, "icons on the minimap")
    local icon = icons[1]
    local dx, dy = offsetOf(icon)
    near(dx, 20, "x") near(dy, 10, "y")
    local placed = count(icon, "SetPoint")
    -- A fifth of a unit (well under half a pixel) while walking: not placed again.
    standSoThat(c, spot, 20.2, 10)
    c:advance(0.1)
    eq(placed.n, 0, "placed again for a move under half a pixel")
    -- Standing still: the next update puts it on its exact spot, once, and then nothing more.
    c:advance(0.1)
    eq(placed.n, 1, "not put on its exact spot after the player stopped")
    dx, dy = offsetOf(icon)
    near(dx, 20.2, "x at rest") near(dy, 10, "y at rest")
    c:advance(1)
    eq(placed.n, 1, "placed again with nothing moving")
    -- A whole unit: placed at once.
    standSoThat(c, spot, 21.2, 10)
    c:advance(0.1)
    eq(placed.n, 2, "not placed for a move of a whole unit")
    dx = offsetOf(icon)
    near(dx, 21.2, "x after a whole unit")
    c:assertClean("minimap placing")
end)

questTest("lighter 2: after a walk in small steps every minimap icon rests on its exact spot", function()
    local c, PE = newQuests({ "questIcons" }, { quests = { { id = QW.MANY }, { id = QW.ONE }, { id = QW.SEVEN } }, focus = QW.MANY, watched = { QW.ONE } })
    for step = 1, 25 do
        c.world.player.x = 0.45 + step * 0.00003
        c.world.player.y = 0.62 - step * 0.00002
        c:advance(0.1)
    end
    c:advance(0.3)
    local px, py = c.world.player.x, c.world.player.y
    local perYardUnits = c.minimap:GetWidth() / MINI_YARDS
    local icons = miniIcons(c)
    check(#icons >= 2, "test setup: only " .. #icons .. " icons on the minimap")
    local pins = {}
    for _, id in ipairs({ QW.MANY, QW.ONE, QW.SEVEN }) do
        for _, p in ipairs(PE.QuestData:GetPinsForQuest(id)[QW.HOME] or {}) do pins[#pins + 1] = p end
    end
    local inside = 0
    for _, icon in ipairs(icons) do
        local dx, dy = offsetOf(icon)
        -- Icons held on the rim are slid along their direction; the ones inside are checked exactly.
        if icon:GetAlpha() == 1 then
            local found = false
            for _, p in ipairs(pins) do
                local wantX = (p.x - px) * QW.WIDTH * perYardUnits
                local wantY = (py - p.y) * QW.HEIGHT * perYardUnits
                if math.abs(wantX - dx) < 1e-9 and math.abs(wantY - dy) < 1e-9 then found = true break end
            end
            check(found, string.format("an icon rests at %.6f, %.6f, which is no spot's exact place", dx, dy))
            inside = inside + 1
        end
    end
    check(inside > 0, "test setup: no icon inside the minimap")
    c:assertClean("minimap walk")
end)

return { known = KNOWN_FAILURES }
