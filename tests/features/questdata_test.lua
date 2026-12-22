-- Rules for the shared quest data (QuestData.lua), with real quests from QuestieDB.
-- Sources: QuestData.lua's header and comments; docs/superpowers/specs/2026-11-24-0.15.0-polish.md
-- part C (C1 debug line, C3 thinning per map). Fresh client and addon per test.
--
-- Skipped, with a notice, when the QuestieDB release is not available (offline).
local T = ...
if not T.questieDB then return { skip = "QuestieDB is not available" } end
local test, eq, check = T.test, T.eq, T.check
local QW = dofile(T.root .. "/tests/lib/questworld.lua")

local KNOWN_FAILURES = {
}

-- QuestieDB 1.1.1 (Alliance), at the default merge of 2 %:
--   889  "Spirit of the Wind": one loot objective, 1152 spots on 17 maps, one each on 1416 and 1420.
--   5150 "Dadanga is Hungry!": one loot objective, 565 spots, all on map 1449 (Un'Goro Crater).
local SPREAD, SPREAD_SMALL = 889, { 1416, 1420 }
local BUSY, BUSY_MAP = 5150, 1449
local MAX_PINS, MIN_PER_MAP = 300, 30

-- A fresh client with these quests in the log and the quest icons on (so the data is in use).
local function newData(ids)
    local quests = {}
    for i, id in ipairs(ids) do quests[i] = { id = id } end
    local c, PE = T.new({ quest = true, on = { "questIcons" }, setup = function(c)
        QW.setup(c, { quests = quests })
    end })
    c:advance(1.2)
    return c, PE
end

local function count(byMap, map) return type(byMap[map]) == "table" and #byMap[map] or 0 end

---------------------------------------------------------------------------
-- Thinning (C3): at most MAX_PINS spots per objective on each map
---------------------------------------------------------------------------

-- Spec C3: "Thinning to MAX_PINS works per map, not across all maps, so a zone with few spots keeps them."
test("quest data: a map with few spots keeps them when the objective has many on other maps", function()
    local _, PE = newData({ SPREAD })
    local byMap = PE.QuestData:GetPinsForQuest(SPREAD)
    local maps = 0
    for _, list in pairs(byMap) do
        maps = maps + 1
        check(#list <= MAX_PINS, "a map has " .. #list .. " spots of one objective, more than " .. MAX_PINS)
    end
    check(maps >= 10, "QuestieDB changed under the test: quest 889 should have spots on 10 or more maps")
    for _, map in ipairs(SPREAD_SMALL) do
        check(count(byMap, map) >= 1, "map " .. map .. " lost its spot of quest 889 to the busy maps")
    end
end)

-- QuestData.lua MAX_PINS and MIN_PER_MAP: keeping every map's spots must not let one objective keep
-- thousands; it keeps about MAX_PINS in all, plus at most MIN_PER_MAP for each map.
test("quest data: an objective spread over many maps keeps about 300 spots in all", function()
    local _, PE = newData({ SPREAD })
    local total, maps = 0, 0
    for _, list in pairs(PE.QuestData:GetPinsForQuest(SPREAD)) do
        total, maps = total + #list, maps + 1
    end
    check(total <= MAX_PINS + MIN_PER_MAP * maps,
        "quest 889 kept " .. total .. " spots on " .. maps .. " maps, more than its budget")
    check(total >= MAX_PINS * 0.8, "quest 889 kept only " .. total .. " spots")
end)

-- 0.15.0 review: a quest that fails half way (here an error inside Flush, after its pins were
-- made) must leave nothing behind for the next quest: no spots of its own in the next one's pins.
test("quest data: a quest that fails half way leaves none of its spots to the next quest", function()
    local c, PE = T.new({ quest = true, on = { "questIcons" }, setup = function(c)
        QW.setup(c, { quests = { { id = SPREAD }, { id = BUSY } } })
    end })
    local QD = PE.QuestData
    local failed = false
    QD._groupHook = function(questID)
        if questID == SPREAD and not failed then
            failed = true
            error("test: a quest that fails half way")
        end
    end
    c:advance(1.2)
    QD._groupHook = nil
    check(failed, "the failing quest was never built")
    for mapID, list in pairs(QD:GetPinsForQuest(BUSY)) do
        for _, pin in ipairs(list) do
            check(pin.questID == BUSY, "quest " .. BUSY .. " has a spot of quest " .. tostring(pin.questID) .. " on map " .. mapID)
        end
    end
end)

-- Spec C3 (the limit still holds on a busy map) and QuestData.lua MAX_PINS.
test("quest data: a map with more than 300 spots of one objective keeps 300", function()
    local _, PE = newData({ BUSY })
    eq(count(PE.QuestData:GetPinsForQuest(BUSY), BUSY_MAP), MAX_PINS, "spots of quest 5150 kept on map 1449")
end)

---------------------------------------------------------------------------
-- Debug line and the house rule for handlers (C1)
---------------------------------------------------------------------------

local function logLines(c, text)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find(text, 1, true) then out[#out + 1] = line end
    end
    return out
end

-- Spec C1: "The debug line reports the work time (summed per step) and the number of steps, so the
-- log stops showing waiting time as work." Each step reads the quest log count once; here that read
-- costs 7 ms on the profiling clock, and the 0.05 s waits between steps cost nothing.
test("quest data: the rebuild line counts the steps and only the time spent working", function()
    local c, PE = newData({ QW.MANY, QW.SEVEN, QW.ONE, QW.ELSEWHERE, 889 })
    PE:SetDebug(true)
    c.profileMs = 0
    local QL = rawget(c.env, "C_QuestLog")
    local count = QL.GetNumQuestLogEntries
    QL.GetNumQuestLogEntries = function(...)
        c.profileMs = c.profileMs + 7
        return count(...)
    end
    PE.QuestData.cluster = 5                               -- every quest is built again: 5 quests, 2 steps
    PE.QuestData:RequestRebuild()
    c:advance(1.5)
    local lines = logLines(c, "questData: rebuild:")
    eq(#lines, 1, "rebuild lines")
    check(lines[1]:find("5 quests in log, 5 rebuilt in 2 steps, %d+ icons on %d+ maps, 14 ms work$"), lines[1])
    QL.GetNumQuestLogEntries = count
    c:assertClean("rebuild line")
end)

-- 0.29.0 clean-up: the game's quest log event fires every second or two; a rebuild that changes
-- nothing is logged at most once a minute, with a count.
test("test_rebuild_nothing_changed_logged_once_a_minute", function()
    local c, PE = newData({ QW.MANY, QW.SEVEN, QW.ONE, QW.ELSEWHERE, 889 })
    PE:SetDebug(true)
    c:advance(2)
    local function quiet() return logLines(c, "nothing changed") end
    local before = #quiet()
    for _ = 1, 5 do
        PE.QuestData:RequestRebuild()
        c:advance(2)
    end
    eq(#quiet() - before, 1, "five quiet rebuilds in 10 s")
    c:advance(60)
    PE.QuestData:RequestRebuild()
    c:advance(1.5)
    local lines = quiet()
    check(lines[#lines]:find(", nothing changed x5$"), lines[#lines])
    c:assertClean("quiet rebuild lines")
end)

-- CLAUDE.md: "Event handlers and callbacks go through PE:Safe or PE:Wrap"; spec C1: "the performance
-- recorder can then see them".
test("quest data: its event handler and rebuild timer run through PE:Wrap (the recorder sees them)", function()
    local c, PE = newData({ QW.MANY })
    local counters = PE:StartMeasure()
    c:fire("QUEST_LOG_UPDATE")
    c:advance(1)
    local entry = counters.questData
    check(entry and entry.calls >= 2, "questData runs counted: " .. T.show(entry))
    PE:StopMeasure()
end)

---------------------------------------------------------------------------
-- 0.30.6 walking NPCs (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, section 1)
---------------------------------------------------------------------------

-- Quest 6601 "Ascension..." (Horde) is handed in to Rexxar (NPC 10182): one spawn (QuestieDB 1.1.16:
-- 55.31, 68.51; 1.1.7 had 54, 2) on
-- Desolace (map 1443) and waypoints there, 117 points down the road and the same back.
local WALKER_QUEST, WALKER_MAP, REXXAR = 6601, 1443, 10182
local ROUTE_STEP = 1.5   -- % of the map's width between route spots (QuestData.lua ROUTE_STEP)

local function newWalker(over)
    over = over or {}
    local c, PE = T.new({ quest = true, on = { "questIcons" }, setup = function(c)
        QW.setup(c, { quests = { { id = WALKER_QUEST, complete = true } }, focus = WALKER_QUEST })
        if over.setup then over.setup(c) end
    end })
    c:advance(1.2)
    return c, PE
end

local function routeSpots(list)
    local out = {}
    for _, p in ipairs(list or {}) do if p.route then out[#out + 1] = p end end
    return out
end

-- Runs fn(c, PE) in a client where Rexxar's waypoints are `waypoints` (QuestieDB is loaded once
-- per run and shared: the real reader is put back after).
local function withWaypoints(waypoints, fn)
    local L, real
    local ok, err = pcall(function()
        local c, PE = newWalker({ setup = function(c)
            L = rawget(c.env, "LibQuestieDB")
            real = L.Npc.waypoints
            L.Npc.waypoints = function(id)
                if id == REXXAR then
                    if type(waypoints) == "function" then return waypoints() end
                    return waypoints
                end
                return real(id)
            end
        end })
        fn(c, PE)
    end)
    if L and real then L.Npc.waypoints = real end
    if not ok then error(err, 0) end
end

test("walking npc: a walking hand-in gets route spots along its road, plus its spawn", function()
    local _, PE = newWalker()
    local list = PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP]
    check(list, "no spots of quest 6601 on Desolace")
    local route = routeSpots(list)
    check(#route >= 40, "only " .. #route .. " route spots on Desolace")
    local spawn = false
    for _, p in ipairs(list) do
        if not p.route and math.abs(p.x - 0.5531) < 1e-4 and math.abs(p.y - 0.6851) < 1e-4 then spawn = true end
    end
    check(spawn, "Rexxar's spawn at 55.31, 68.51 is no longer a spot")
    local r = route[1].route
    for _, p in ipairs(route) do
        check(rawequal(p.route, r), "the route spots of one NPC on one map share one route table")
        eq(p.kind, "turnin")
        eq(p.target, "Rexxar")
        check(not p.extra, "a route spot is marked extra")
    end
    check(r.mid and rawequal(r.mid.route, r), "the route has no middle spot")
    local inList = false
    for _, p in ipairs(list) do if rawequal(p, r.mid) then inList = true end end
    check(inList, "the route's middle spot is not one of the map's spots")
    eq(r.kind, "turnin")
    check(#r.paths >= 1, "the route has no line")
    for _, path in ipairs(r.paths) do
        check(#path >= 4 and #path % 2 == 0, "a line has fewer than 2 points: " .. #path)
    end
    -- Other zones of his road (Feralas, Stonetalon) get their own spots.
    local maps = 0
    for _, l in pairs(PE.QuestData:GetPinsForQuest(WALKER_QUEST)) do
        if #routeSpots(l) > 0 then maps = maps + 1 end
    end
    check(maps >= 2, "route spots on " .. maps .. " maps, expected Desolace and more")
end)

test("walking npc: the road back is dropped and the spots are spaced 1.5% apart", function()
    local _, PE = newWalker()
    local route = routeSpots(PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP])
    local seenAt = {}
    for _, p in ipairs(route) do
        local key = string.format("%.5f,%.5f", p.x, p.y)
        check(not seenAt[key], "two route spots at " .. key .. " (the road back was not dropped)")
        seenAt[key] = true
    end
    -- Neighbours along the road are about one step apart (x in % of width, y counted 1.5 shorter).
    local close = 0
    for i = 2, #route do
        local dx, dy = (route[i].x - route[i - 1].x) * 100, (route[i].y - route[i - 1].y) * 100 / 1.5
        local d = math.sqrt(dx * dx + dy * dy)
        check(d <= ROUTE_STEP + 1e-6, string.format("spots %d and %d are %.2f%% apart", i - 1, i, d))
        if d > ROUTE_STEP * 0.6 then close = close + 1 end
    end
    check(close >= #route * 0.8, "the spots are not evenly spaced: " .. close .. " of " .. #route)
end)

test("walking npc: route spots ignore Merge and Spots per objective; other spots keep both", function()
    local c, PE = newWalker()
    local before = #routeSpots(PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP])
    PE.QuestData.cluster = 10
    PE.QuestData.spotLimit = 1
    PE.QuestData:RequestRebuild()
    c:advance(1.5)
    local list = PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP]
    eq(#routeSpots(list), before, "route spots with Merge 10% and 1 spot per objective")
    for _, p in ipairs(list) do
        if p.route then check(not p.extra, "a route spot was marked extra") end
    end
    -- Negative case: a quest without walkers keeps the limit (quest 33, many loot spots).
    local c2, PE2 = newData({ QW.MANY })
    PE2.QuestData.spotLimit = 1
    PE2.QuestData:RequestRebuild()
    c2:advance(1.5)
    local limited = 0
    for _, p in ipairs(PE2.QuestData:GetPinsForQuest(QW.MANY)[QW.HOME]) do
        if not p.extra then limited = limited + 1 end
    end
    eq(limited, 1, "quest 33's unmarked spots on Elwynn with 1 spot per objective")
    for _, list2 in pairs(PE2.QuestData:GetPinsForQuest(QW.MANY)) do
        for _, p in ipairs(list2) do check(not p.route, "quest 33 has a route spot") end
    end
end)

test("walking npc: a path of one point is one spot and no line; out and back is drawn once", function()
    withWaypoints({ [405] = { { { 50, 50 } }, { { 10, 10 }, { 20, 10 }, { 10, 10 } } } }, function(c, PE)
        local route = routeSpots(PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP])
        -- 50, 50 alone; 10, 10 to 20, 10 is 10% long: spots at 10, 11.5, ... 19 and its end, 20.
        eq(#route, 1 + 7 + 1, "route spots")
        local lone, line
        for _, p in ipairs(route) do
            if p.x == 0.5 and p.y == 0.5 then lone = p else line = p end
        end
        check(lone, "the one-point path has no spot")
        eq(#line.route.paths, 1, "lines: the road back is the same line")
        eq(line.route.paths[1], { 0.1, 0.1, 0.2, 0.1 })
        c:assertClean("one point")
    end)
end)

test("walking npc: an npc without waypoints, or unreadable ones, makes no route", function()
    withWaypoints("not a table", function(c, PE)
        local list = PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP]
        eq(#routeSpots(list), 0, "route spots")
        eq(#list, 1, "only the spawn is left")
        c:assertClean("no waypoints")
    end)
    withWaypoints(function() error("broken") end, function(c, PE)
        eq(#routeSpots(PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP]), 0, "route spots of a failing read")
    end)
end)

-- 0.30.6 review: QuestieDB readers swapped for one client (`over` = { {table, field, fn}, ... }), put back after.
-- Overrides go in before the quest log is made (its objectives are read from QuestieDB).
local function withReaders(over, spec, fn)
    local L, saved = nil, {}
    local ok, err = pcall(function()
        local c, PE = T.new({ quest = true, on = { "questIcons" }, setup = function(c)
            L = rawget(c.env, "LibQuestieDB")
            for i, o in ipairs(over) do
                local tbl = L[o[1]]
                saved[i] = { tbl, o[2], tbl[o[2]] }
                local real = tbl[o[2]]
                tbl[o[2]] = function(id) return o[3](id, real) end
            end
            QW.setup(c, spec)
            if spec.after then spec.after(c) end
        end })
        c:advance(1.2)
        fn(c, PE)
    end)
    for i = #saved, 1, -1 do saved[i][1][saved[i][2]] = saved[i][3] end
    if not ok then error(err, 0) end
end

-- Review finding 5: one NPC in two roles of a quest (here Rexxar is both the kill target and the one who
-- drops the item) gets one road on a map, not one per objective (two lines, two icons).
test("walking npc 0.30.6 review: one npc in two roles of a quest gets one road per map", function()
    local ITEM = 990001
    withReaders({
        { "Quest", "objectives", function(id, real)
            if id == WALKER_QUEST then return { { { REXXAR, "Rexxar slain", 1 } }, nil, { { ITEM, "Rexxar's Token", 2 } } } end
            return real(id)
        end },
        { "Item", "npcDrops", function(id, real)
            if id == ITEM then return { REXXAR } end
            return real(id)
        end },
    }, { quests = { { id = WALKER_QUEST } }, focus = WALKER_QUEST }, function(c, PE)
        local list = PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP]
        local routes, n = {}, 0
        for _, p in ipairs(routeSpots(list)) do
            if not routes[p.route] then routes[p.route] = true n = n + 1 end
        end
        eq(n, 1, "road tables of Rexxar on Desolace")
        c:assertClean("two roles")
    end)
end)

-- Review finding 2: where the map's size in yards is known, route spots are never closer than 50 yards.
-- A map of 1000 by 667 yards: 1.5% of its width is 15 yards, so the step is 50 yards; the stretch from
-- 10, 10 to 20, 10 is 100 yards: spots at its start, 50 yards on and its end (3, not 9).
test("walking npc 0.30.6 review: on a small map route spots are at least 50 yards apart", function()
    withReaders({
        { "Npc", "waypoints", function(id, real)
            if id == REXXAR then return { [405] = { { { 10, 10 }, { 20, 10 } } } } end
            return real(id)
        end },
    }, { quests = { { id = WALKER_QUEST, complete = true } }, focus = WALKER_QUEST, after = function(c)
        c.world.maps[WALKER_MAP] = { name = "Desolace", width = 1000, height = 667 }
    end }, function(c, PE)
        local route = routeSpots(PE.QuestData:GetPinsForQuest(WALKER_QUEST)[WALKER_MAP])
        eq(#route, 3, "route spots")
        for i = 2, #route do
            local yd = math.abs(route[i].x - route[i - 1].x) * 1000
            check(yd >= 50 - 1e-6, string.format("spots %d and %d are %.1f yd apart", i - 1, i, yd))
        end
        c:assertClean("yards")
    end)
end)

-- Spec section 4: one Debug line per session per quest the data does not know, the id only.
test("quest data: a quest the data does not know is logged once, by id only", function()
    local c, PE = T.new({ quest = true, on = { "questIcons" }, setup = function(c)
        QW.setup(c, { quests = { { id = QW.ONE } } })
        local w = c.world.questLog.quests
        w[#w + 1] = { id = 987654, title = "A Secret Forever Quest", complete = false, objectives = {} }
    end })
    PE:SetDebug(true)
    c:advance(1.2)
    for _ = 1, 3 do
        PE.QuestData:RequestRebuild()
        c:advance(1.2)
    end
    local lines = logLines(c, "is not in the quest data")
    eq(#lines, 1, "lines")
    check(lines[1]:find("quest 987654 is not in the quest data", 1, true), lines[1])
    check(not lines[1]:find("Secret", 1, true), "the title is in the log line")
    c:assertClean("unknown quest")
end)

return { known = KNOWN_FAILURES }
