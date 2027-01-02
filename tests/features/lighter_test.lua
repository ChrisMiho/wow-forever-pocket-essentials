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

---------------------------------------------------------------------------
-- Section 3: quest log reads
---------------------------------------------------------------------------

local function debugLines(c)
    return rawget(c.env, "PocketEssentialsDB").debug.lines
end

local function lastLine(c, pattern)
    local found
    for _, line in ipairs(debugLines(c)) do
        if line:find(pattern) then found = line end
    end
    return found
end

-- The table of a quest's parts is shared by every quest now: a quest with few parts read after
-- one with many must not pick up the longer one's leftovers, so a change in the long quest
-- rebuilds that quest alone.
questTest("lighter 3: with one table for every quest's parts, a change in one quest rebuilds only that quest", function()
    local c, PE = T.new({ quest = true, on = { "questIcons" }, setup = function(c)
        QW.setup(c, { quests = { { id = QW.MANY }, { id = QW.ONE } }, focus = QW.MANY, watched = {} })
        local long = c.world.questLog.quests[1].objectives
        for i = 1, 4 do long[#long + 1] = { text = "Extra part " .. i .. ": 0/1", type = "event", finished = false } end
    end })
    PE:SetDebug(true)
    c:advance(1.2)
    local QD = PE.QuestData
    local function spots(id)
        local n = 0
        for _, list in pairs(QD:GetPinsForQuest(id)) do n = n + #list end
        return n
    end
    local many, one = spots(QW.MANY), spots(QW.ONE)
    check(many > 0 and one > 0, "test setup: no spots")
    local long = c.world.questLog.quests[1].objectives
    long[#long].text = "Extra part 4: 1/1"
    c:fire("QUEST_LOG_UPDATE")
    c:advance(1.5)
    local line = lastLine(c, "questData: rebuild: ")
    check(line and line:find("2 quests in log, 1 rebuilt", 1, true), "the rebuild line says: " .. tostring(line))
    -- The short quest alone.
    c.world.questLog.quests[2].objectives[1].text = "Changed: 0/1"
    c:fire("QUEST_LOG_UPDATE")
    c:advance(1.5)
    line = lastLine(c, "questData: rebuild: ")
    check(line and line:find("2 quests in log, 1 rebuilt", 1, true), "the rebuild line after the short quest says: " .. tostring(line))
    eq({ spots(QW.MANY), spots(QW.ONE) }, { many, one }, "the spots changed")
    c:assertClean("quest parts")
end)

local function plateClient(quest, spot, debug)
    local c, PE = T.new({})
    if debug ~= false then PE:SetDebug(true) end
    if quest then PE:SetModuleEnabled("questMarks", true) end
    if spot then PE:SetModuleEnabled("spotTarget", true) end
    c:advance(0.1)
    return c, PE
end

local function enemy(c, unit, quest)
    c.world.units[unit] = { level = 10, health = 100, healthMax = 100, attackable = true }
    if quest then c.world.questMobs[unit] = true end
    return c:addNameplate(unit)
end

-- Our frames hung on a plate (children of the plate that are not a game UnitFrame).
local function ours(c, plate)
    local out = {}
    for _, ch in ipairs(c._state(plate).children) do
        if ch ~= plate.UnitFrame and rawget(ch, "healthBar") == nil then out[#out + 1] = ch end
    end
    return out
end

local function texture(c, plate, word)
    local f = ours(c, plate)[1]
    if not f or not f:IsShown() then return nil end
    for _, r in ipairs(c._state(f).regions) do
        local st = c._state(r)
        if st.type == "Texture" and st.texture and tostring(st.texture):find(word, 1, true) then
            return r:IsShown() and r:GetAlpha() > 0 and r or nil
        end
    end
end
local function sword(c, plate) return texture(c, plate, "slay_mono") end
local function arrow(c, plate) return texture(c, plate, "arrow") end

test("lighter 3: a quest pass with no plate tracked asks the game nothing; with a plate it asks as before", function()
    local c = plateClient(true, false, false)
    local inInstance = count(c.env, "IsInInstance")
    local related = count(rawget(c.env, "C_QuestLog"), "UnitIsRelatedToActiveQuest")
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq({ inInstance.n, related.n }, { 0, 0 }, "asked with no plate tracked")
    local a = enemy(c, "nameplate1", false)
    inInstance.n, related.n = 0, 0
    c.world.questMobs.nameplate1 = true
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq({ inInstance.n, related.n }, { 1, 1 }, "one pass over one plate")
    check(sword(c, a), "no mark after the quest event")
    c:assertClean("quest pass")
end)

test("lighter 3: three quest events in a row are still one pass, and the next event gets its own", function()
    local c = plateClient(true, false, false)
    enemy(c, "nameplate1", false)
    local related = count(rawget(c.env, "C_QuestLog"), "UnitIsRelatedToActiveQuest")
    c:fire("QUEST_LOG_UPDATE")
    c:fire("UNIT_QUEST_LOG_CHANGED", "player")
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq(related.n, 1, "passes for three events in a row")
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq(related.n, 2, "the next event got no pass")
end)

---------------------------------------------------------------------------
-- Section 4: nameplates
---------------------------------------------------------------------------

-- Counts the questions for a plate other than the target's.
local function plateLookups(c)
    local ns = rawget(c.env, "C_NamePlate")
    local orig, counter = ns.GetNamePlateForUnit, { n = 0 }
    rawset(ns, "GetNamePlateForUnit", function(unit)
        if unit ~= "target" then counter.n = counter.n + 1 end
        return orig(unit)
    end)
    return counter
end

test("lighter 4: with both rows on, a plate that appears is tracked once per event", function()
    local c = plateClient(true, true)
    local lookups = plateLookups(c)
    local a = enemy(c, "nameplate1", true)
    eq(lookups.n, 1, "plate lookups for one plate-added event")
    check(sword(c, a), "no quest mark")
    c.world.nameplates.target = a
    c:fire("PLAYER_TARGET_CHANGED")
    check(arrow(c, a), "no arrow on the target")
    c:assertClean("tracked once")
end)

test("lighter 4: with one row on, every plate-added event still tracks", function()
    for _, rows in ipairs({ { true, false }, { false, true } }) do
        local c = plateClient(rows[1], rows[2])
        local lookups = plateLookups(c)
        enemy(c, "nameplate1", true)
        c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")   -- the same unit again, in the same frame
        eq(lookups.n, 2, "plate lookups for two events")
    end
end)

test("lighter 4: a plate that goes and comes back in the same frame is tracked anew, on its new plate", function()
    local c = plateClient(true, true)
    local a = enemy(c, "nameplate1", true)
    c.world.nameplates.target = a
    c:fire("PLAYER_TARGET_CHANGED")
    check(sword(c, a) and arrow(c, a), "test setup: no marks on the first plate")
    local lookups = plateLookups(c)
    c:removeNameplate("nameplate1")
    local b = c:addNameplate("nameplate1")
    c.world.nameplates.target = b
    c:fire("PLAYER_TARGET_CHANGED")
    eq(lookups.n, 1, "plate lookups for the plate that came back")
    check(sword(c, b), "no quest mark on the new plate")
    check(arrow(c, b), "no arrow on the new plate")
    check(not sword(c, a) and not arrow(c, a), "marks left on the plate that went")
    -- The game lends the unit another plate without a removal: both rows get the new plate.
    local d = c:addNameplate("nameplate1")
    check(sword(c, d), "no quest mark after the unit changed plates without a removal")
    check(not sword(c, b), "a mark left on the plate the unit left")
    c:assertClean("back in the same frame")
end)

test("lighter 4: a plate the game closes to addons is refused once per event for both rows, and nothing is drawn", function()
    local c = plateClient(true, true)
    local plate
    local ns = rawget(c.env, "C_NamePlate")
    local orig, n = ns.GetNamePlateForUnit, 0
    rawset(ns, "GetNamePlateForUnit", function(unit)
        local p = orig(unit)
        if unit ~= "target" then
            n = n + 1
            if p then rawset(p, "IsForbidden", function() return true end) end
        end
        return p
    end)
    c.world.units.nameplate1 = { level = 10, health = 100, healthMax = 100, attackable = true }
    c.world.questMobs.nameplate1 = true
    plate = c:addNameplate("nameplate1")
    eq(n, 1, "plate lookups for a closed plate")
    eq(#ours(c, plate), 0, "a frame of ours on a closed plate")
    c:assertClean("closed plate")
end)

test("lighter 4: a new plate is compared with the target's plate alone; a change of target still settles every plate", function()
    local c = plateClient(false, true)
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    c.world.nameplates.target = a
    c:fire("PLAYER_TARGET_CHANGED")
    check(arrow(c, a) and not arrow(c, b), "test setup: the arrow is not on the target alone")
    local pieceA = ours(c, a)[1]
    local shows, hides = count(pieceA, "Show"), count(pieceA, "Hide")
    local d = enemy(c, "nameplate3")
    eq({ shows.n, hides.n }, { 0, 0 }, "the target's plate was settled again for a plate that is not the target")
    check(arrow(c, a) and not arrow(c, b) and not arrow(c, d), "the arrows changed with a new plate")
    -- A change of target: every plate.
    c.world.nameplates.target = d
    c:fire("PLAYER_TARGET_CHANGED")
    check(arrow(c, d) and not arrow(c, a) and not arrow(c, b), "the arrow did not follow the target")
    check(hides.n >= 1, "the old target's plate was not settled at the change of target")
    c:assertClean("new plate and target")
end)

test("lighter 4: the target's plate coming up after the target was chosen gets the arrow", function()
    local c = plateClient(false, true)
    local a = enemy(c, "nameplate1")
    c:fire("PLAYER_TARGET_CHANGED")         -- a target whose plate is not up yet
    check(not arrow(c, a), "an arrow with no target plate")
    c.world.units.nameplate2 = { level = 10, health = 100, healthMax = 100, attackable = true }
    -- The plate is the target's from the moment it is there: the stand-in's answer for "target"
    -- is set by the lookup of the new unit, which is asked first.
    local ns = rawget(c.env, "C_NamePlate")
    local orig = ns.GetNamePlateForUnit
    rawset(ns, "GetNamePlateForUnit", function(unit)
        if unit == "target" then return orig("nameplate2") end
        return orig(unit)
    end)
    local b = c:addNameplate("nameplate2")
    check(arrow(c, b), "no arrow on the target's plate when it came up")
    check(not arrow(c, a), "an arrow on another plate")
    c:assertClean("target plate comes up")
end)

test("lighter 4: our frame on a plate is made when the quest answer is yes or hidden, not for a no", function()
    local c = plateClient(true, false)
    local no = enemy(c, "nameplate1", false)
    eq(#ours(c, no), 0, "a frame was made for a plate that is no quest mob")
    local yes = enemy(c, "nameplate2", true)
    eq(#ours(c, yes), 1, "no frame for a quest mob")
    check(sword(c, yes), "no mark on the quest mob")
    -- The answer becomes yes later: the frame is made then.
    c.world.questMobs.nameplate1 = true
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq(#ours(c, no), 1, "no frame after the answer became yes")
    check(sword(c, no), "no mark after the answer became yes")
    -- And back to no: the frame stays, hidden.
    c.world.questMobs.nameplate1 = nil
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    check(not sword(c, no), "the mark stayed")
    check(not ours(c, no)[1]:IsShown(), "our frame stayed shown with nothing on it")
    c:assertClean("frame when needed")
end)

test("lighter 4: a hidden quest answer makes the frame and goes to the game unread, for a new plate with the log on", function()
    local c = plateClient(true, false)
    c:enterCombat()
    local asked = 0
    c.env.C_QuestLog.UnitIsRelatedToActiveQuest = function(u)
        asked = asked + 1
        return c:secret(u == "nameplate1")
    end
    local a = enemy(c, "nameplate1")
    eq(asked, 1, "questions for one new plate")
    eq(#ours(c, a), 1, "no frame for a hidden answer")
    check(sword(c, a), "no mark for a hidden yes")
    local found = false
    for _, line in ipairs(debugLines(c)) do
        if line:find("plate added nameplate1 quest=secret idSecret=false", 1, true) then found = true end
    end
    check(found, "the log line of the new plate is missing or changed")
    c:assertClean("hidden answer")
end)

test("lighter 4: the quest question is asked once for a new plate, with the log on or off, and the line is the same", function()
    for _, debug in ipairs({ true, false }) do
        local c = plateClient(true, false, debug)
        local related = count(rawget(c.env, "C_QuestLog"), "UnitIsRelatedToActiveQuest")
        local a = enemy(c, "nameplate1", true)
        eq(related.n, 1, "questions for a new enemy plate, log " .. tostring(debug))
        check(sword(c, a), "no mark, log " .. tostring(debug))
        if debug then
            local found = false
            for _, line in ipairs(debugLines(c)) do
                if line:find("plate added nameplate1 quest=true idSecret=false", 1, true) then found = true end
            end
            check(found, "the log line of the new plate is missing or changed")
        end
        -- A friendly plate: the mark never asks; the log line (log on) still does, as before.
        related.n = 0
        c.world.units.nameplate2 = { level = 10, health = 100, healthMax = 100, attackable = false }
        local b = c:addNameplate("nameplate2")
        eq(related.n, debug and 1 or 0, "questions for a friendly plate, log " .. tostring(debug))
        check(not sword(c, b), "a mark on a friendly plate")
        c:assertClean("asked once")
    end
end)

test("lighter 4: a quest question that fails for a new plate leaves the mark as it was, with the log on", function()
    local c = plateClient(true, false)
    local a = enemy(c, "nameplate1", true)
    check(sword(c, a), "test setup: no mark")
    c.world.unitCallFails.UnitIsRelatedToActiveQuest = true
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    check(sword(c, a), "the mark went when the question failed")
    c.world.unitCallFails.UnitIsRelatedToActiveQuest = nil
end)

---------------------------------------------------------------------------
-- Section 5: spell pictures
---------------------------------------------------------------------------

local function faceClient()
    local c, PE = T.new({})
    local Face = PE.FaceBars
    local ok, why = Face:Start()
    check(ok == true, "Start failed: " .. tostring(why))
    return c, PE, Face
end

local function pic(Face, g, n) return Face.view[g].pics[n] end
local function shown(c, region) return c._state(region).shown == true end

local function faceOnUpdates(c)
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "FaceBars.lua" and rec.scripts.OnUpdate then n = n + 1 end
    end
    return n
end

-- Everything of one picture a player can see.
local function looks(c, p)
    local icon = c._state(p.icon)
    local cd = c._state(p.cd).cooldown
    return {
        empty = p.empty, icon = shown(c, p.icon), texture = icon.texture, colour = icon.vertexColor,
        grey = icon.desaturated and true or false,
        range = shown(c, p.range), rangeColour = shown(c, p.range) and c._state(p.range).vertexColor or nil,
        count = p.count:GetText() or "", glow = shown(c, p.glow), checked = shown(c, p.checked),
        dim = shown(c, p.dim), sweep = cd and cd.duration or 0,
    }
end

-- The same things happen to the real button of a picture of the left-trigger bar.
local function busyButton(c, real)
    local slot = real.action
    c:setAction(slot, { texture = 4321, start = 0, duration = 7, count = "3", usable = true })
    c:advance(0.1)
    real.icon:SetVertexColor(0.5, 0.5, 1)
    real.icon:SetDesaturated(true)
    c:setRange(real, true, false)
    real.Count:SetText("7")
    c:spellAlert(real, true)
    c.world.actions[slot].checked = true
    real:UpdateState()
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    real.icon:SetVertexColor(1, 1, 0.5)
    c:setRange(real, true, true)
    c:advance(0.1)
end

test("lighter 5: a picture out of view copies the colour, range dot, count and glow only when its half shows", function()
    local c, PE, Face = faceClient()
    local real, p = c.barButtons.LeftCenteredAnchor[2], pic(Face, 2, 2)
    eq(shown(c, Face.view[2].halves[1]), false, "test setup: the left-trigger half shows at rest")
    -- Another spell in the slot is copied at once, as before (the cooldown goes by it).
    c:setAction(real.action, { texture = 4321, duration = 0, count = "" })
    c:advance(0.1)
    eq(p.empty, false, "the new spell was not copied while out of view")
    eq(c._state(p.icon).texture, 4321)
    local textureReads = count(real.icon, "GetTexture")
    local rangeReads = count(real.RangeIndicator, "IsShown")
    local countReads = count(real.Count, "GetText")
    real.icon:SetVertexColor(0.5, 0.5, 1)
    c:setRange(real, true, false)
    real.Count:SetText("7")
    c:spellAlert(real, true)
    eq(faceOnUpdates(c), 0, "an update was set for a picture out of view")
    c:advance(0.3)
    eq({ textureReads.n, rangeReads.n, countReads.n }, { 0, 0, 0 }, "the real button was read for a picture out of view")
    eq(shown(c, p.glow), false, "the glow was copied while out of view")
    -- The half shows: everything is right in the same update.
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq(shown(c, Face.view[2].halves[1]), true, "the half did not show")
    eq(c._state(p.icon).vertexColor, { 0.5, 0.5, 1, 1 }, "the colour after showing")
    eq(shown(c, p.range), true, "the range dot after showing")
    eq(c._state(p.range).vertexColor, { 1, 0.1, 0.1, 1 })
    eq(p.count:GetText(), "7", "the count after showing")
    eq(shown(c, p.glow), true, "the glow after showing")
    -- In view it follows at once, as before.
    real.icon:SetVertexColor(1, 1, 1)
    c:advance(0.1)
    eq(c._state(p.icon).vertexColor, { 1, 1, 1, 1 }, "the colour in view")
    c:assertClean("out of view")
end)

test("lighter 5: a picture that was out of view ends the same as one that was in view all along", function()
    -- A: the left trigger is pressed only after everything happened. B: held from the start.
    local a, _, faceA = faceClient()
    busyButton(a, a.barButtons.LeftCenteredAnchor[2])
    a:pressTriggers(true, false)
    a:advance(0.1)
    local b, _, faceB = faceClient()
    b:pressTriggers(true, false)
    b:advance(0.1)
    busyButton(b, b.barButtons.LeftCenteredAnchor[2])
    local la, lb = looks(a, pic(faceA, 2, 2)), looks(b, pic(faceB, 2, 2))
    eq(lb.texture, 4321, "test setup: the picture in view did not follow")
    eq(lb.colour, { 1, 1, 0.5, 1 }, "test setup: the colour in view")
    eq(lb.count, "7") eq(lb.glow, true) eq(lb.checked, true) eq(lb.range, true)
    eq(la, lb, "out of view, then shown")
    -- And every other picture of the half too.
    for n = 1, 8 do eq(looks(a, pic(faceA, 2, n)), looks(b, pic(faceB, 2, n)), "picture " .. n) end
    a:assertClean("A") b:assertClean("B")
end)

test("lighter 5: a picture that empties while out of view loses its overlays, and gets them back with a spell", function()
    local c, PE, Face = faceClient()
    local real, p = c.barButtons.LeftCenteredAnchor[2], pic(Face, 2, 2)
    c:pressTriggers(true, false)
    c:setAction(real.action, { texture = 4321, duration = 0, count = "4" })
    c:setRange(real, true, false)
    c:spellAlert(real, true)
    c:advance(0.1)
    eq({ p.empty, p.count:GetText(), shown(c, p.range), shown(c, p.glow) }, { false, "4", true, true }, "test setup")
    c:pressTriggers(false, false)
    c:advance(0.1)
    c:setAction(real.action, nil)
    c:advance(0.1)
    eq(p.empty, true, "the emptied slot was not seen while out of view")
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq({ shown(c, p.icon), p.count:GetText() or "", shown(c, p.range), shown(c, p.glow) }, { false, "", false, false }, "an empty picture kept an overlay")
    c:pressTriggers(false, false)
    c:advance(0.1)
    c:setAction(real.action, { texture = 4322, duration = 0, count = "9" })
    c:advance(0.1)
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq({ p.empty, c._state(p.icon).texture, p.count:GetText(), shown(c, p.range), shown(c, p.glow) }, { false, 4322, "9", true, true },
        "the spell that arrived while out of view")
    c:assertClean("empties out of view")
end)

test("lighter 5: the hooks on the game's buttons stay out of the error catcher while stopped, and when the mark is set already", function()
    local c, PE, Face = faceClient()
    local real, hid = c.barButtons.TopCenteredAnchor[1], c.barButtons.LeftCenteredAnchor[1]
    local runs = catcherRuns(c, PE)
    c:advance(0.1)
    -- In view: five colour changes in one frame are one mark and one update.
    local before = runs("ctrlLayout")
    for i = 1, 5 do real.icon:SetVertexColor(i / 5, 1, 1) end
    eq(runs("ctrlLayout"), before + 1, "runs for five changes of one picture in one frame")
    c:advance(0.1)
    eq(c._state(pic(Face, 1, 1).icon).vertexColor, { 1, 1, 1, 1 }, "the last colour was not copied")
    -- Out of view: the first change sets the mark (when it is not set since the start), the
    -- others find it set, in this frame and in later ones.
    before = runs("ctrlLayout")
    hid.icon:SetVertexColor(0.1, 1, 1)
    c:setRange(hid, true, false)
    check(runs("ctrlLayout") <= before + 2, "more than one run per part for a picture out of view")
    before = runs("ctrlLayout")
    for i = 1, 5 do hid.icon:SetVertexColor(i / 5, 1, 1) end
    for _ = 1, 5 do c:setRange(hid, true, false) end
    c:advance(0.3)
    for i = 1, 5 do hid.icon:SetVertexColor(i / 5, 1, 1) end
    eq(runs("ctrlLayout"), before, "runs for marks already set on a picture out of view")
    -- Stopped: nothing at all.
    Face:Stop()
    before = runs("ctrlLayout")
    real.icon:SetVertexColor(0.2, 0.2, 0.2)
    real.Count:SetText("1")
    real:UpdateState()
    c:setRange(real, true, true)
    c:spellAlert(real, true)
    c:setAction(real.action, { texture = 99, duration = 0, count = "" })
    eq(runs("ctrlLayout"), before, "a hook entered the error catcher while stopped")
    eq(faceOnUpdates(c), 0, "an update was set while stopped")
    c:assertClean("hooks")
end)

test("lighter 5: the game's alert for a button that is not ours stays out of the error catcher", function()
    local c, PE, Face = faceClient()
    local runs = catcherRuns(c, PE)
    local before = runs("ctrlLayout")
    c:spellAlert({}, true)
    c:spellAlert({}, false)
    eq(runs("ctrlLayout"), before, "runs for a button that is not ours")
    c:spellAlert(c.barButtons.TopCenteredAnchor[1], true)
    eq(runs("ctrlLayout"), before + 1, "our button's alert was not marked")
    c:advance(0.1)
    eq(shown(c, pic(Face, 1, 1).glow), true, "no glow")
    c:assertClean("alerts")
end)

-- The names are searched for "empty" (string.lower, then find) only when the texture or the
-- atlas is another one; the answer for the same pair is the one found before.
test("lighter 5: the empty-art names are searched only when the texture or the atlas changed", function()
    local c, PE, Face = faceClient()
    local real, p = c.barButtons.TopCenteredAnchor[3], pic(Face, 1, 3)
    local NAME, ATLAS = "Interface\\Icons\\Spell_Test_One", "some-spell-atlas"
    local searched = { [NAME] = 0, [ATLAS] = 0 }
    local strings = getmetatable("").__index
    local lower = strings.lower
    strings.lower = function(s)
        if searched[s] then searched[s] = searched[s] + 1 end
        return lower(s)
    end
    local ok, err = pcall(function()
        rawset(real.icon, "GetAtlas", function() return ATLAS end)
        c:setAction(3, { texture = NAME, duration = 0, count = "" })
        c:advance(0.1)
        eq(p.empty, false, "a spell reads as empty")
        local first = { searched[NAME], searched[ATLAS] }
        check(first[1] >= 1 and first[2] >= 1, "the names were not searched for a new texture")
        for i = 1, 4 do
            real.icon:SetVertexColor(i / 4, 1, 1)
            c:advance(0.1)
        end
        eq({ searched[NAME], searched[ATLAS] }, first, "the names were searched again for the same texture and atlas")
        eq(c._state(p.icon).vertexColor, { 1, 1, 1, 1 }, "the colour was not copied")
        -- The same texture with the game's empty-slot atlas: empty, as before.
        rawset(real.icon, "GetAtlas", function() return "gamepad-actionbar-slot-bg-empty" end)
        real.icon:SetVertexColor(1, 1, 1)
        c:advance(0.1)
        eq(p.empty, true, "the empty-slot atlas on the same texture was not seen")
        -- And back.
        rawset(real.icon, "GetAtlas", function() return ATLAS end)
        real.icon:SetVertexColor(1, 1, 1)
        c:advance(0.1)
        eq(p.empty, false, "the spell did not come back")
        eq(c._state(p.icon).texture, NAME)
        -- A hidden atlas is never searched and never kept: the texture alone decides, as before.
        rawset(real.icon, "GetAtlas", function() return c:secret("gamepad-actionbar-slot-bg-empty") end)
        real.icon:SetVertexColor(1, 1, 1)
        c:advance(0.1)
        eq(p.empty, false, "a hidden atlas emptied the picture")
        rawset(real.icon, "GetAtlas", function() return "gamepad-actionbar-slot-bg-empty" end)
        real.icon:SetVertexColor(1, 1, 1)
        c:advance(0.1)
        eq(p.empty, true, "the empty-slot atlas after a hidden one was not seen")
    end)
    strings.lower = lower
    if not ok then error(err, 0) end
    c:assertClean("empty art")
end)

---------------------------------------------------------------------------
-- Section 7: the log line's time
---------------------------------------------------------------------------

local function logLines(c, text)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find(text, 1, true) then out[#out + 1] = line end
    end
    return out
end

test("lighter 7: the clock is asked once for all the lines of one second, and every stamp is the one it was before", function()
    local c, PE = T.new({})
    local realDate = c.env.date
    local asked = 0
    rawset(c.env, "date", function(fmt, t)
        if t ~= nil then asked = asked + 1 end
        return realDate(fmt, t)
    end)
    c.now = 2000.05
    asked = 0
    PE:SetDebug(true)       -- writes its own first line at the same moment as line 1 below
    local want = {}
    local wall = rawget(c.env, "time")()
    local start = c.now
    -- 25 lines, 0.03 s apart: 0.75 s, so they lie in one second or two.
    local seconds = {}
    for i = 1, 25 do
        PE:Debug("stampTest", "line " .. i)
        local stamp = wall + (c.now - start)
        local whole = math.floor(stamp)
        seconds[whole] = true
        want[i] = realDate("%H:%M:%S", whole) .. string.format(".%03d", math.floor((stamp - whole) * 1000))
        c.now = c.now + 0.03
    end
    local got = logLines(c, "stampTest: line ")
    eq(#got, 25)
    for i = 1, 25 do eq(got[i]:sub(1, 12), want[i], "the stamp of line " .. i) end
    local n = 0
    for _ in pairs(seconds) do n = n + 1 end
    eq(asked, n, "clock questions for " .. n .. " seconds of lines")
    -- A new second asks again; a new session of the log (off and on) starts from the clock again.
    c.now = c.now + 5
    PE:Debug("stampTest", "later")
    eq(asked, n + 1, "a later second did not ask the clock")
    local before = asked
    PE:SetDebug(false)
    PE:SetDebug(true)
    PE:Debug("stampTest", "new session")
    check(asked > before, "the new session did not ask the clock")
    eq(c:problems(), {})
end)

test("lighter 7: a clock that starts to raise in the middle of a session still stops no line and raises nothing", function()
    local c, PE = T.new({})
    local realDate = c.env.date
    local broken = false
    rawset(c.env, "date", function(fmt, t)
        if broken and t ~= nil then error("date: no second argument here") end
        return realDate(fmt, t)
    end)
    c.now = 3000.2
    PE:SetDebug(true)
    PE:Debug("stampTest", "one")
    PE:Debug("stampTest", "two")
    broken = true
    PE:Debug("stampTest", "three")          -- the same second: the kept text
    c.now = c.now + 2
    PE:Debug("stampTest", "four")           -- a new second: the clock raises, the plain form takes over
    c.now = c.now + 2
    PE:Debug("stampTest", "five")
    local got = logLines(c, "stampTest: ")
    eq(#got, 5)
    for _, l in ipairs(got) do check(l:find("^%d%d:%d%d:%d%d%.%d%d%d "), "bad line format: " .. l) end
    eq(c:problems(), {})
end)

---------------------------------------------------------------------------
-- 0.35.0: the minimap tick keeps the turning setting, the zoom and the indoors answer
---------------------------------------------------------------------------

-- Counts the reads of the tick: GetCVar, Minimap:GetZoom, IsIndoors and GetPlayerFacing.
local function countMiniReads(c)
    local n = { cvar = 0, indoors = 0, facing = 0 }
    local getCVar, isIndoors, facing = rawget(c.env, "GetCVar"), rawget(c.env, "IsIndoors"), rawget(c.env, "GetPlayerFacing")
    rawset(c.env, "GetCVar", function(...) n.cvar = n.cvar + 1 return getCVar(...) end)
    rawset(c.env, "IsIndoors", function(...) n.indoors = n.indoors + 1 return isIndoors(...) end)
    rawset(c.env, "GetPlayerFacing", function(...) n.facing = n.facing + 1 return facing(...) end)
    n.zoom = count(c.minimap, "GetZoom")
    return n
end

questTest("lighter 0.35: ten idle minimap ticks ask the game for the spot, the facing and the zoom only", function()
    local c, PE = newQuests({ "questIcons" })
    local spot = PE.QuestData:GetPinsForQuest(QW.ONE)[QW.HOME][1]
    standSoThat(c, spot, 20, 10)
    c:advance(0.5)
    c:advance(0.5)
    local n = countMiniReads(c)
    for _ = 1, 10 do c:advance(0.11) end
    eq(n.cvar, 0, "GetCVar in ten idle ticks")
    eq(n.indoors, 0, "IsIndoors in ten idle ticks")
    -- The zoom is still read every tick, as in 0.34.1: the game's zoom buttons may send no event.
    eq(n.zoom.n, 10, "Minimap:GetZoom once in each of ten idle ticks")
    -- Indoors: each event the file holds for a change of place marks the kept values stale.
    for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        local before = n.indoors
        c:fire(event)
        c:advance(0.11)
        check(n.indoors > before, "IsIndoors was not read again after " .. event)
    end
    -- The turning setting: its own CVAR_UPDATE reads again, another setting's does not.
    local before = n.cvar
    c:fire("CVAR_UPDATE", "someOtherSetting", "1")
    c:advance(0.11)
    eq(n.cvar, before, "read again for another setting")
    c.world.cvars.rotateMinimap = "1"
    c:fire("CVAR_UPDATE", "rotateMinimap", "1")
    c:advance(0.11)
    eq(n.cvar, before + 1, "not read again for the turning setting")
    check(n.facing > 0, "the facing was not asked while the map turns")
    c:assertClean("kept minimap reads")
end)

questTest("lighter 0.35: what shows is the same as reading the three every tick", function()
    local function run(everyTick)
        local c, PE = newQuests({ "questIcons" })
        local spot = PE.QuestData:GetPinsForQuest(QW.ONE)[QW.HOME][1]
        local out = {}
        local function step(label)
            -- The reference forces a fresh read before the tick, as the 0.34.1 code did every time.
            if everyTick then c:fire("ZONE_CHANGED") end
            c:advance(0.11)
            local icon = miniIcons(c)[1]
            local dx, dy = 0, 0
            if icon then dx, dy = offsetOf(icon) end
            out[#out + 1] = { label = label, n = #miniIcons(c), dx = dx, dy = dy }
        end
        standSoThat(c, spot, 20, 10)
        step("stand")
        standSoThat(c, spot, 35, -12)
        step("walk")
        c.world.minimapZoom = 2
        step("zoom")
        c.world.cvars.rotateMinimap = "1"
        c.world.player.facing = 1.3
        if not everyTick then c:fire("CVAR_UPDATE", "rotateMinimap", "1") end
        step("turn on")
        c.world.player.facing = 2.1
        step("turn")
        c.world.indoors = true
        if not everyTick then c:fire("ZONE_CHANGED_INDOORS") end
        step("indoors")
        c.world.cvars.rotateMinimap = "0"
        if not everyTick then c:fire("CVAR_UPDATE", "rotateMinimap", "0") end
        step("turn off")
        return out
    end
    local kept, every = run(false), run(true)
    for i = 1, #every do
        eq(kept[i].n, every[i].n, "icons at " .. every[i].label)
        near(kept[i].dx, every[i].dx, "x at " .. every[i].label)
        near(kept[i].dy, every[i].dy, "y at " .. every[i].label)
    end
    check(every[3].dx ~= every[2].dx, "test setup: the zoom step changed nothing")
end)

questTest("lighter 0.35: a zoom change with no event at all is seen on the next tick", function()
    local c, PE = newQuests({ "questIcons" })
    local spot = PE.QuestData:GetPinsForQuest(QW.ONE)[QW.HOME][1]
    standSoThat(c, spot, 20, 10)
    c:advance(0.5)
    c:advance(0.5)
    for _ = 1, 3 do c:advance(0.11) end
    local icon = miniIcons(c)[1]
    check(icon, "test setup: no minimap icon")
    local dx0, dy0 = offsetOf(icon)
    -- The game's zoom buttons call Minimap:SetZoom; no event is fired here.
    c.world.minimapZoom = 2
    c:advance(0.11)
    local dx1, dy1 = offsetOf(icon)
    check(dx1 ~= dx0 or dy1 ~= dy0, "the icon kept the old spacing after a zoom with no event")
    c:assertClean("zoom with no event")
end)

test("lighter 0.35: an event reaches only its listeners, in module order", function()
    local c, PE = T.new({})
    local seen = {}
    local function probe(key, order, event)
        local mod = PE:RegisterModule({ key = key, label = key, order = order })
        PE:SetModuleEnabled(key, true)
        if event then mod:RegisterEvent(event, function() seen[#seen + 1] = key end) end
        return mod
    end
    -- Registered out of order on purpose: the visit follows the module order (order 1, 2, 3).
    local third = probe("lightC", 3, "UNIT_HEALTH")
    local first = probe("lightA", 1, "UNIT_HEALTH")
    probe("lightB", 2, "UNIT_POWER_UPDATE")
    local second = probe("lightD", 2.5, "UNIT_HEALTH")
    c:fire("UNIT_HEALTH", "player")
    eq(seen, { "lightA", "lightD", "lightC" }, "the listeners of the event, in module order")
    -- After one event the visit reads the list of modules no more: a proxy counts every access.
    local real, reads = PE.moduleList, 0
    PE.moduleList = setmetatable({}, { __index = function(_, k) reads = reads + 1 return real[k] end,
        __len = function() reads = reads + 1 return #real end })
    seen = {}
    c:fire("UNIT_HEALTH", "player")
    eq(seen, { "lightA", "lightD", "lightC" })
    eq(reads, 0, "the whole list of modules was walked for an event")
    c:fire("MERCHANT_SHOW") -- nobody holds it
    eq(reads, 0, "a loop for an event nobody holds")
    PE.moduleList = real
    -- A module that lets go inside a handler is skipped from then on; one that joins is heard from the next event.
    seen = {}
    first:RegisterEvent("UNIT_HEALTH", function()
        seen[#seen + 1] = "lightA"
        second:UnregisterEvent("UNIT_HEALTH")
        if not PE.modules.lightE then probe("lightE", 4, "UNIT_HEALTH") end
    end)
    c:fire("UNIT_HEALTH", "player")
    eq(seen, { "lightA", "lightC" }, "the module that let go was still visited, or the new one came early")
    seen = {}
    c:fire("UNIT_HEALTH", "player")
    eq(seen, { "lightA", "lightC", "lightE" }, "the new module is heard from the next event")
    -- A module that is switched off hears nothing.
    PE:SetModuleEnabled("lightC", false)
    seen = {}
    c:fire("UNIT_HEALTH", "player")
    eq(seen, { "lightA", "lightE" }, "a switched-off module heard the event")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
