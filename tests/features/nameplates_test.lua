-- Rules for "Quest mob marks" and "Spot your target" (Nameplates.lua).
-- Sources: docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 4 and "Owner decisions" (4: quest marks
-- in the open world only, arrow on the locked target only), and
-- docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md section 3 (a protected plate is tracked, only a
-- forbidden one is skipped, the anchor falls back to the plate, "Fade other nameplates" is gone).
-- Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local function start(opts)
    opts = opts or {}
    local c, PE = T.new({})
    PE:SetDebug(true)
    if opts.quest ~= false then PE:SetModuleEnabled("questMarks", true) end
    if opts.spot then PE:SetModuleEnabled("spotTarget", true) end
    c:advance(0.1)
    return c, PE
end

-- An attackable enemy plate; `quest` marks its unit as a quest mob.
local function enemy(c, unit, quest)
    c.world.units[unit] = { level = 10, health = 100, healthMax = 100, attackable = true }
    if quest then c.world.questMobs[unit] = true end
    return c:addNameplate(unit)
end

-- Our frames hung on a plate (children of the plate frame that are not a game UnitFrame; the pool can
-- leave a plate's first UnitFrame a child of it while it serves another plate).
local function ours(c, plate)
    local out = {}
    for _, ch in ipairs(c._state(plate).children) do
        if ch ~= plate.UnitFrame and rawget(ch, "healthBar") == nil then out[#out + 1] = ch end
    end
    return out
end

local function sword(c, plate)
    local f = ours(c, plate)[1]
    if not f or not f:IsShown() then return nil end
    for _, r in ipairs(c._state(f).regions) do
        local st = c._state(r)
        if st.type == "Texture" and st.texture and tostring(st.texture):find("slay_mono", 1, true) then
            return r:IsShown() and r:GetAlpha() > 0 and r or nil
        end
    end
end

local function arrow(c, plate)
    local f = ours(c, plate)[1]
    if not f or not f:IsShown() then return nil end
    for _, r in ipairs(c._state(f).regions) do
        local st = c._state(r)
        if st.type == "Texture" and st.texture and tostring(st.texture):find("arrow", 1, true) then
            return r:IsShown() and r or nil
        end
    end
end

-- Every changing call (Set..., Clear..., Hook..., Show, Hide) the addon made on a game plate, its
-- UnitFrame or its health bar (the stand-in logs them as "Nameplate...:<call>").
local function gameWrites(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if tostring(call.name):find("^Nameplate") then out[#out + 1] = call.name end
    end
    return out
end

local function forbid(frame)
    rawset(frame, "IsForbidden", function() return true end)
end

local function target(c, plate)
    c.world.nameplates.target = plate
    c:fire("PLAYER_TARGET_CHANGED")
end

test("quest mark on related mob: shown for a quest mob, none for others, none in an instance", function()
    local c = start()
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", false)
    check(sword(c, a), "no mark on the quest mob")
    check(not sword(c, b), "a mark on a mob that is not for a quest")
    c:assertClean()

    local c2 = start()
    c2.world.instance = true
    local d = enemy(c2, "nameplate1", true)
    check(not sword(c2, d), "a quest mark inside an instance")
end)

test("quest mark: players and friendly plates get none", function()
    local c = start()
    c.world.units.nameplate1 = { level = 10, health = 100, healthMax = 100, attackable = true, player = true }
    c.world.questMobs.nameplate1 = true
    local a = c:addNameplate("nameplate1", { units = false })
    check(not sword(c, a), "a mark on a player")
    c.world.units.nameplate2 = { level = 10, health = 100, healthMax = 100, attackable = false }
    c.world.questMobs.nameplate2 = true
    local b = c:addNameplate("nameplate2")
    check(not sword(c, b), "a mark on a friendly plate")
end)

test("quest mark follows a quest event 0.2 s later, in one pass", function()
    local c = start()
    local a = enemy(c, "nameplate1", false)
    local b = enemy(c, "nameplate2", false)
    local calls = 0
    local real = c.env.C_QuestLog.UnitIsRelatedToActiveQuest
    c.env.C_QuestLog.UnitIsRelatedToActiveQuest = function(u) calls = calls + 1 return real(u) end
    c.world.questMobs.nameplate1 = true
    c:fire("QUEST_LOG_UPDATE")
    c:fire("UNIT_QUEST_LOG_CHANGED", "player")
    c:fire("QUEST_LOG_UPDATE")
    check(not sword(c, a), "the pass ran at once")
    c:advance(0.3)
    check(sword(c, a), "no mark after the quest event")
    check(not sword(c, b))
    eq(calls, 2, "one pass over two plates")
    c.world.questMobs.nameplate1 = nil
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    check(not sword(c, a), "the mark stayed after the objective was done")
    c:assertClean()
end)

test("quest mark: a secret quest answer, in a fight, goes to SetAlphaFromBoolean and is never compared", function()
    -- UnitIsRelatedToActiveQuest is not marked as hidden (QuestLogDocumentation.lua:1287); this guards the
    -- case where the device hides it anyway.
    local c = start()
    c:enterCombat()
    c.env.C_QuestLog.UnitIsRelatedToActiveQuest = function(u)
        return c:secret(u == "nameplate1")
    end
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    check(sword(c, a), "no mark on the secret quest mob")
    check(not sword(c, b), "a mark on the secret non-quest mob")
    local used = false
    for _, r in ipairs(c._state(ours(c, a)[1]).regions) do
        if c._state(r).alphaBool then used = c._state(r).alphaBool.secret end
    end
    check(used, "the secret answer did not go through SetAlphaFromBoolean")
    c:assertClean()
end)

test("hidden enemy check in a fight: no mark on that plate, nothing compared, one log line", function()
    -- UnitCanAttack is not marked as hidden (UnitDocumentation.lua:763). If the device hides it on plates in
    -- a fight, the plate is treated as "not known to be an enemy": no sword.
    local c, PE = start({ spot = true })
    c:enterCombat()
    c.world.unitAnswerHidden.UnitCanAttack = true
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", true)
    target(c, a)
    check(not sword(c, a) and not sword(c, b), "a mark although the enemy check was hidden")
    check(arrow(c, a), "the arrow does not need the enemy check")
    local n = 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("enemy check hidden", 1, true) then n = n + 1 end
    end
    eq(n, 1, "the hidden enemy check is logged once")
    c:assertClean()
end)

test("quest mark: a missing quest answer shows no sword and raises nothing", function()
    -- No answer at all, a call that is not on this client, and a call that raises.
    local c, PE = start()
    c.env.C_QuestLog.UnitIsRelatedToActiveQuest = function() return nil end
    local a = enemy(c, "nameplate1", true)
    check(not sword(c, a), "a mark with no answer")
    eq(#PE.errors, 0)
    c:assertClean()

    local c2, PE2 = start()
    c2.env.C_QuestLog.UnitIsRelatedToActiveQuest = nil
    local b = enemy(c2, "nameplate1", true)
    check(not sword(c2, b), "a mark although the quest call is missing")
    eq(#PE2.errors, 0)

    local c3, PE3 = start()
    c3.env.C_QuestLog.UnitIsRelatedToActiveQuest = function() error("boom") end
    local d = enemy(c3, "nameplate1", true)
    c3:fire("QUEST_LOG_UPDATE")
    c3:advance(0.3)
    check(not sword(c3, d), "a mark although the quest call raised")
    eq(#PE3.errors, 0)
end)

test("quest mark: a refused SetAlphaFromBoolean is caught", function()
    local c, PE = start()
    c.world.alphaBoolRefused = true
    c.env.C_QuestLog.UnitIsRelatedToActiveQuest = function() return c:secret(true) end
    local a = enemy(c, "nameplate1")
    check(not sword(c, a), "a mark although the call was refused")
    eq(#PE.errors, 0)
end)

local function lines(c)
    return rawget(c.env, "PocketEssentialsDB").debug.lines
end

local function logged(c, text)
    for _, line in ipairs(lines(c)) do
        if line:find(text, 1, true) then return true end
    end
    return false
end

-- Hands plate `plate` a different UnitFrame, the way the game's pool does on the next
-- NAME_PLATE_UNIT_ADDED (Blizzard_NamePlateBase.lua:17-27, Blizzard_NamePlates.lua:158-181).
local function giveUnitFrame(plate, uf)
    rawset(plate, "UnitFrame", uf)
end

test("spot target: arrow on the target's plate only", function()
    local c = start({ quest = false, spot = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    target(c, a)
    check(arrow(c, a), "no arrow on the target")
    check(not arrow(c, b), "an arrow on another plate")
    target(c, b)
    check(arrow(c, b) and not arrow(c, a), "the arrow did not move")
    c.world.nameplates.target = nil
    c:fire("PLAYER_TARGET_CHANGED")
    check(not arrow(c, a) and not arrow(c, b), "an arrow with no target")
    c:assertClean()
end)

test("a protected plate is tracked: the sword and the arrow show, in a fight too", function()
    -- On this client every nameplate is protected (restriction probe, exp.plates): that only stops
    -- SetPoint and SetParent on the game's own frame in a fight, and we call neither.
    local c, PE = T.new({})
    PE:SetDebug(true)
    c.world.units.nameplate1 = { level = 10, health = 100, healthMax = 100, attackable = true }
    c.world.questMobs.nameplate1 = true
    local a = c:addNameplate("nameplate1")
    c._state(a).protected = true
    c._state(a.UnitFrame).protected = true
    PE:SetModuleEnabled("questMarks", true)
    PE:SetModuleEnabled("spotTarget", true)
    check(sword(c, a), "no sword on a protected plate at switch-on")
    target(c, a)
    check(arrow(c, a), "no arrow on a protected plate")
    c:enterCombat()
    c:fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    target(c, a)
    check(sword(c, a), "no sword on a protected plate in a fight")
    check(arrow(c, a), "no arrow on a protected plate in a fight")
    local skipped = false
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("plate skipped", 1, true) then skipped = true end
    end
    check(not skipped, "a protected plate was logged as skipped")
    eq(c._state(ours(c, a)[1]).parent, a, "our frame is not a child of the base plate")
    c:leaveCombat()
    c:assertClean()
end)

test("a forbidden plate is skipped: nothing of ours on it, one log line", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    c.world.units.nameplate1 = { level = 10, health = 100, healthMax = 100, attackable = true }
    c.world.questMobs.nameplate1 = true
    local a = c:addNameplate("nameplate1")
    forbid(a)
    PE:SetModuleEnabled("questMarks", true)
    PE:SetModuleEnabled("spotTarget", true)
    target(c, a)
    c:fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    eq(#ours(c, a), 0, "a frame of ours on a forbidden plate")
    local n = 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("plate skipped nameplate1 forbidden hostile", 1, true) then n = n + 1 end
    end
    eq(n, 1, "the skip is logged once")
    eq(gameWrites(c), {})
    c:assertClean()
end)

test("a forbidden UnitFrame, or a forbidden state that cannot be read, skips the plate too", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    local a = enemy(c, "nameplate1", true)
    forbid(a.UnitFrame)
    local b = enemy(c, "nameplate2", true)
    rawset(b, "IsForbidden", function() error("boom") end)
    local d = enemy(c, "nameplate3", true)
    rawset(d, "IsForbidden", function() return c:secret(false) end)
    PE:SetModuleEnabled("questMarks", true)
    PE:SetModuleEnabled("spotTarget", true)
    target(c, a)
    eq(#ours(c, a), 0, "a frame of ours on a plate whose UnitFrame is forbidden")
    eq(#ours(c, b), 0, "a frame of ours on a plate whose forbidden state raised")
    eq(#ours(c, d), 0, "a frame of ours on a plate whose forbidden state is hidden")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("anchor: the health bar is used when the game takes it, logged once", function()
    local c = start({ spot = true })
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", true)
    local _, rel = ours(c, a)[1]:GetPoint(1)
    check(rel == a.UnitFrame.healthBar, "not anchored to the health bar")
    local n, m = 0, 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("marks anchored to the health bar", 1, true) then n = n + 1 end
        if line:find("marks anchored to the plate", 1, true) then m = m + 1 end
    end
    eq(n, 1, "the anchor used is logged once per session")
    eq(m, 0)
    eq(gameWrites(c), {})
end)

for _, how in ipairs({ "anchorRefused", "anchorIgnored" }) do
    test("anchor: a refused health bar (" .. how .. ") falls back to the base plate, logged once", function()
        -- anchorRefused: the game's SetPoint raises. anchorIgnored: it returns and sets no point.
        local c, PE = T.new({})
        PE:SetDebug(true)
        c.world.units.nameplate1 = { level = 10, health = 100, healthMax = 100, attackable = true }
        c.world.units.nameplate2 = { level = 10, health = 100, healthMax = 100, attackable = true }
        c.world.questMobs.nameplate1 = true
        c.world.questMobs.nameplate2 = true
        local a, b = c:addNameplate("nameplate1"), c:addNameplate("nameplate2")
        c._state(a.UnitFrame.healthBar)[how] = true
        c._state(b.UnitFrame.healthBar)[how] = true
        c:enterCombat()
        PE:SetModuleEnabled("questMarks", true)
        PE:SetModuleEnabled("spotTarget", true)
        target(c, a)
        local f = ours(c, a)[1]
        check(f, "no frame of ours on the plate")
        eq(f:GetNumPoints(), 2)
        local _, rel = f:GetPoint(1)
        check(rel == a, "not anchored to the base plate after the refusal")
        check(sword(c, a) and sword(c, b), "no sword after the anchor fell back")
        check(arrow(c, a), "no arrow after the anchor fell back")
        c:fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
        c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        local n = 0
        for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
            if line:find("marks anchored to the plate", 1, true) then n = n + 1 end
        end
        eq(n, 1, "the fallback is logged once per session")
        -- 0.31.0 (review): the line carries the reason: the game's error text, or that nothing raised.
        local want = "marks anchored to the plate: the health bar refused the anchor: " .. (how == "anchorRefused"
            and "SetPoint(): refused, the relative region is restricted" or "no error, 0 points set")
        local said
        for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
            if line:find("marks anchored to the plate", 1, true) then said = line end
        end
        check(said and said:sub(-#want) == want, "the fallback's line: " .. tostring(said))
        eq(#PE.errors, 0)
        eq(gameWrites(c), {})
        c:leaveCombat()
        c:assertClean()
    end)
end

test("anchor: a plate that refuses the anchor too: one line with the reason, cut to 100 letters, the line under 200", function()
    for _, how in ipairs({ "anchorRefused", "anchorIgnored", "long" }) do
        local c, PE = T.new({})
        PE:SetDebug(true)
        c.world.units.nameplate1 = { level = 10, health = 100, healthMax = 100, attackable = true }
        c.world.units.nameplate2 = { level = 10, health = 100, healthMax = 100, attackable = true }
        c.world.questMobs.nameplate1 = true
        c.world.questMobs.nameplate2 = true
        local a, b = c:addNameplate("nameplate1"), c:addNameplate("nameplate2")
        local long = "refused,\n  " .. string.rep("a very long reason ", 20)
        if how == "long" then
            -- The game's error text of any length and over several lines: one line, 100 letters.
            local make = c.env.CreateFrame
            rawset(c.env, "CreateFrame", function(kind, name, parent, ...)
                local f = make(kind, name, parent, ...)
                if parent == a or parent == b then rawset(f, "SetPoint", function() error(long, 0) end) end
                return f
            end)
        else
            for _, plate in ipairs({ a, b }) do
                c._state(plate.UnitFrame.healthBar)[how] = true
                c._state(plate)[how] = true
            end
        end
        PE:SetModuleEnabled("questMarks", true)
        PE:SetModuleEnabled("spotTarget", true)
        local lines = {}
        for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
            if line:find("marks not anchored", 1, true) then lines[#lines + 1] = line end
            check(not line:find("marks anchored", 1, true), how .. ": " .. line)
        end
        eq(#lines, 1, how .. ": one line a session")
        local head = "marks not anchored: the plate refused the anchor too: "
        local at = lines[1]:find(head, 1, true)
        check(at, how .. ": " .. lines[1])
        local why = lines[1]:sub(at + #head)
        if how == "anchorRefused" then eq(why, "SetPoint(): refused, the relative region is restricted") end
        if how == "anchorIgnored" then eq(why, "no error, 0 points set") end
        if how == "long" then
            eq(#why, 100, why)
            eq(why, (long:gsub("%s+", " ")):sub(1, 100))
        end
        check(#lines[1] < 200, how .. ": the line is " .. #lines[1] .. " letters")
        eq(#PE.errors, 0, how)
    end
end)

test("nothing of the game's is changed: no Set, Clear, Show or Hide on a plate, its UnitFrame or its health bar", function()
    local c, PE = start({ spot = true })
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", true)
    target(c, a)
    c:enterCombat()
    target(c, b)
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    c:removeNameplate("nameplate1")
    enemy(c, "nameplate3", true)
    c.world.nameplates.target = nil
    c:fire("PLAYER_TARGET_CHANGED")
    PE:SetModuleEnabled("questMarks", false)
    PE:SetModuleEnabled("spotTarget", false)
    c:leaveCombat()
    eq(gameWrites(c), {})
    eq(a.UnitFrame:GetAlpha(), 1)
    eq(b.UnitFrame:GetAlpha(), 1)
    c:assertClean()
end)

test("plate removed: our pieces on that plate are hidden", function()
    local c = start({ spot = true })
    local a = enemy(c, "nameplate1", true)
    target(c, a)
    check(sword(c, a) and arrow(c, a), "pieces missing before the removal")
    c:removeNameplate("nameplate1")
    check(not ours(c, a)[1]:IsShown(), "our frame is still shown after the plate went")
    -- The game gives the plate to another unit: nothing of the old unit is left on it.
    c.world.nameplates.target = nil
    c.world.units.nameplate5 = { level = 10, health = 100, healthMax = 100, attackable = true }
    rawset(a, "unitToken", "nameplate5")
    c.world.nameplates.nameplate5 = a
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate5")
    check(not sword(c, a), "the old mark came back on a reused plate")
    c:assertClean()
end)


test("pooled UnitFrame: our pieces follow the plate's current UnitFrame on the next add", function()
    local c = start({ spot = true })
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", true)
    target(c, a)
    local f = ours(c, a)[1]
    local _, rel = f:GetPoint(1)
    check(rel == a.UnitFrame.healthBar, "not anchored to the first UnitFrame's health bar")
    -- Both plates go; the game hands their UnitFrames back crossed over when they come again.
    local ufA, ufB = a.UnitFrame, b.UnitFrame
    c:removeNameplate("nameplate1")
    c:removeNameplate("nameplate2")
    giveUnitFrame(a, ufB)
    giveUnitFrame(b, ufA)
    c.world.nameplates.nameplate1 = a
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    c.world.nameplates.nameplate2 = b
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    target(c, a)
    _, rel = f:GetPoint(1)
    check(rel == ufB.healthBar, "a's sword and arrow are drawn on b's health bar")
    eq(f:GetNumPoints(), 2)
    local fb = ours(c, b)[1]
    _, rel = fb:GetPoint(1)
    check(rel == ufA.healthBar, "b's sword is drawn on a's health bar")
    check(sword(c, a) and arrow(c, a))
    c:assertClean()
end)

test("pooled UnitFrame without a removal: a new UnitFrame on the same unit is picked up", function()
    local c = start({ spot = true })
    local a = enemy(c, "nameplate1", true)
    target(c, a)
    local f = ours(c, a)[1]
    local spare = c:addNameplate("nameplate9")
    local fresh = spare.UnitFrame
    c:removeNameplate("nameplate9")
    giveUnitFrame(a, fresh)
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    target(c, a)
    local _, rel = f:GetPoint(1)
    check(rel == fresh.healthBar, "our frame stays on the UnitFrame the plate gave back")
    check(sword(c, a) and arrow(c, a), "the pieces went with the old UnitFrame")
    c:assertClean()
end)

test("a plate handed to a new unit without a removal drops the old unit", function()
    local c = start({ spot = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2", true)
    target(c, a)
    check(sword(c, b), "no sword before the plate changed hands")
    -- The game reuses plate b for a friendly unit; no NAME_PLATE_UNIT_REMOVED came for nameplate2.
    c.world.units.nameplate6 = { level = 10, health = 100, healthMax = 100, attackable = false }
    c.world.nameplates.nameplate2 = nil
    rawset(b, "unitToken", "nameplate6")
    c.world.nameplates.nameplate6 = b
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate6")
    check(not sword(c, b), "the friendly unit's plate kept the old enemy's sword")
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    check(not sword(c, b), "the old unit is still in our list: its sword came back")
    c:assertClean()
end)

test("quest marks Off while Spot your target is On: plates stay looked after", function()
    local c, PE = start({ spot = true })
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2")
    target(c, a)
    PE:SetModuleEnabled("questMarks", false)
    check(not sword(c, a), "the sword stayed")
    target(c, b)
    check(arrow(c, b) and not arrow(c, a), "b lost from our list: the arrow did not move")
    PE:SetModuleEnabled("spotTarget", false)
    check(not arrow(c, b))
    c:assertClean()
end)

test("Spot your target Off while quest marks are On: plates without a sword are still checked", function()
    local c, PE = start({ spot = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    target(c, a)
    PE:SetModuleEnabled("spotTarget", false)
    check(not arrow(c, a))
    c.world.questMobs.nameplate2 = true
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    check(sword(c, b), "b was dropped when the arrow switch went Off")
    c:assertClean()
end)

-- Switching either one Off in a fight leaves nothing of it and blocks nothing.
for _, key in ipairs({ "questMarks", "spotTarget" }) do
    test("switch Off mid-fight leaves nothing: " .. key, function()
        local c, PE = start({ spot = true })
        local a = enemy(c, "nameplate1", true)
        local b = enemy(c, "nameplate2", true)
        target(c, a)
        c:enterCombat()
        PE:SetModuleEnabled(key, false)
        if key == "questMarks" then
            check(not sword(c, a) and not sword(c, b), "a sword left")
            check(arrow(c, a), "the arrow went with the quest switch")
        else
            check(not arrow(c, a), "the arrow is left")
            check(sword(c, a) and sword(c, b), "the swords went with the arrow switch")
        end
        -- Nothing of it comes back on the next events.
        target(c, b)
        enemy(c, "nameplate3", true)
        if key == "questMarks" then check(not sword(c, b)) end
        if key == "spotTarget" then check(not arrow(c, b)) end
        c:leaveCombat()
        eq(gameWrites(c), {})
        c:assertClean()
    end)
end

test("debug line: a plain false quest answer is logged as false, not secret", function()
    local c = start()
    enemy(c, "nameplate2", false)
    check(logged(c, "plate added nameplate2 quest=false idSecret=false"), "plain false logged wrong")
end)

test("Off leaves nothing: no nameplate events, no frames", function()
    local c, PE = T.new({})
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", true)
    eq(#ours(c, a), 0)
    for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED",
            "UNIT_QUEST_LOG_CHANGED" }) do
        local live = 0
        for _, f in ipairs(c:_eventOrder(event)) do
            if c._state(f).events[event] then live = live + 1 end
        end
        eq(live, 0, event .. " is registered with every switch Off")
    end
    -- Switch all on and off again: everything goes back.
    PE:SetModuleEnabled("questMarks", true)
    PE:SetModuleEnabled("spotTarget", true)
    c:advance(0.1)
    target(c, a)
    check(sword(c, a) and arrow(c, a))
    PE:SetModuleEnabled("spotTarget", false)
    check(not arrow(c, a))
    check(sword(c, a), "quest mark went with the other switches")
    PE:SetModuleEnabled("questMarks", false)
    check(not sword(c, a))
    for _, f in ipairs(ours(c, a)) do check(not f:IsShown(), "our frame is shown with every switch Off") end
    for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED" }) do
        for _, f in ipairs(c:_eventOrder(event)) do check(not c._state(f).events[event], event .. " still registered") end
    end
    c:assertClean()
end)

test("switching on with plates already up does a first pass", function()
    local c, PE = T.new({})
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2")
    target(c, a)
    PE:SetModuleEnabled("questMarks", true)
    PE:SetModuleEnabled("spotTarget", true)
    check(sword(c, a), "no mark on a plate that was already up")
    check(arrow(c, a))
end)

test("nameplates off: the status line says to turn on enemy health bars", function()
    local c, PE = start({ spot = true })
    local mod = PE:GetModule("questMarks")
    local status = mod:status()
    check(tostring(status):find("Turn on enemy nameplates (the health bars above enemies) in the game's options", 1, true), "no status line: " .. tostring(status))
    enemy(c, "nameplate1")
    check(not mod:status() or mod:status() == "", "a status line with plates up")
end)

test("both are experimental tweak rows, Off for an upgrader; Fade other nameplates is gone", function()
    local c, PE = T.new({})
    for _, key in ipairs({ "questMarks", "spotTarget" }) do
        local mod = PE:GetModule(key)
        check(mod and mod.tweak and mod.experimental, key .. " is not an experimental tweak")
        check(not PE:IsModuleEnabled(key))
    end
    eq(PE:GetModule("questMarks").label, "Quest mob marks")
    eq(PE:GetModule("spotTarget").label, "Spot your target")
    eq(PE:GetModule("fadePlates"), nil, "the fade row is still registered")
end)

test("a saved Fade other nameplates switch is dropped at load, the other two stay as saved", function()
    local c, PE = T.new({ saved = { setup = "skipped", enabled = { fadePlates = true, spotTarget = true, questMarks = false },
        options = { fadePlates = { strength = 50 }, chat = {} } } })
    eq(PE.db.enabled.fadePlates, nil, "the saved switch is still there")
    eq(PE.db.options.fadePlates, nil, "its saved options are still there")
    eq(PE.db.enabled.spotTarget, true)
    eq(PE.db.enabled.questMarks, false)
    check(PE:IsModuleSavedOn("spotTarget"), "Spot your target lost its saved On")
    check(type(PE.db.options.chat) == "table", "another feature's options went with it")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("log: the game's nameplate settings are logged at switch-on", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    c.world.cvars.nameplateShowEnemies = "1"
    c.world.cvars.nameplateShowAll = "0"
    PE:SetModuleEnabled("questMarks", true)
    check(logged(c, "nameplates: game settings enemies=1 all=0"), "no settings line")
    local c2, PE2 = T.new({})
    PE2:SetDebug(true)
    PE2:SetModuleEnabled("spotTarget", true)
    check(logged(c2, "game settings enemies=? all=?"), "a CVar that reads nil is not logged as ?")
end)

test("log: no settings line while the debug log is off", function()
    local c, PE = T.new({})
    PE:SetModuleEnabled("questMarks", true)
    check(not logged(c, "game settings"), "settings line with the debug log off")
end)

-- A plate the game lends again: removed, then added.
local function readd(c, unit)
    c:fire("NAME_PLATE_UNIT_REMOVED", unit)
    c:fire("NAME_PLATE_UNIT_ADDED", unit)
end

test("log: a skipped plate is logged once per plate with the check and the side", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    forbid(enemy(c, "nameplate1")) -- up before any switch is on: nothing of ours is on it
    local f = enemy(c, "nameplate2")
    forbid(f)
    c.world.units.nameplate2.attackable = false
    PE:SetModuleEnabled("questMarks", true)
    readd(c, "nameplate1")
    readd(c, "nameplate1")
    local n = 0
    for _, line in ipairs(lines(c)) do
        if line:find("plate skipped nameplate1 forbidden hostile", 1, true) then n = n + 1 end
    end
    eq(n, 1, "the skip is logged once per plate")
    check(logged(c, "plate skipped nameplate2 forbidden friendly"), "friendly side not logged")
end)

test("log: a side read that errors or hides is survived", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    c.env.UnitCanAttack = function() error("boom") end
    local a = enemy(c, "nameplate1")
    forbid(a)
    PE:SetModuleEnabled("questMarks", true)
    check(logged(c, "plate skipped nameplate1 forbidden unreadable"), "no 'unreadable' line")
    local c2, PE2 = T.new({})
    PE2:SetDebug(true)
    c2.world.unitAnswerHidden.UnitCanAttack = true
    local b = enemy(c2, "nameplate1")
    forbid(b)
    PE2:SetModuleEnabled("questMarks", true)
    check(logged(c2, "plate skipped nameplate1 forbidden side unknown"), "no 'side unknown' line")
end)

test("log: the watcher line shows both saved switches at login, and no fade switch", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    PE.db.enabled.questMarks = true
    PE.db.enabled.spotTarget = true
    for _, key in ipairs({ "questMarks", "spotTarget" }) do PE:SetModuleEnabled(key, true) end
    local last
    for _, line in ipairs(lines(c)) do
        if line:find("watcher on", 1, true) then last = line end
    end
    check(last and last:find("(questMobs=true, targetSpot=true)", 1, true), "last watcher line: " .. tostring(last))
end)

test("log: the target plate line says none or found, with no fade count", function()
    local c = start({ quest = false, spot = true })
    local a = enemy(c, "nameplate1")
    c:fire("PLAYER_TARGET_CHANGED")
    check(logged(c, "nameplates: target plate none"), "no 'target plate none' line")
    target(c, a)
    check(logged(c, "nameplates: target plate found"), "no 'target plate found' line")
    check(not logged(c, "faded"), "a fade count is still logged")
end)

local function count(c, text)
    local n = 0
    for _, line in ipairs(lines(c)) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, 6): the line only when the answer changes.
test("log: the target plate line is written only when its answer changes", function()
    local c = start({ quest = false, spot = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    for _ = 1, 3 do c:fire("PLAYER_TARGET_CHANGED") end
    eq(count(c, "nameplates: target plate none"), 1, "none, pass after pass")
    target(c, a)
    target(c, b)
    eq(count(c, "nameplates: target plate found"), 1, "found, target after target")
    target(c, nil)
    eq(count(c, "nameplates: target plate none"), 2, "none again after found is a change")
end)

test("log: enemy plates on in the game but none tracked yet is logged once, from the quest pass", function()
    local c = start({ quest = true })
    c.world.cvars.nameplateShowEnemies = "1"
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq(count(c, "nameplates: enemy plates are on in the game; none tracked yet"), 1)
end)

test("log: a target change with no plate near (the arrow's pass) writes no none-tracked line", function()
    local c = start({ quest = false, spot = true })
    c.world.cvars.nameplateShowEnemies = "1"
    c:fire("PLAYER_TARGET_CHANGED")
    c:fire("PLAYER_TARGET_CHANGED")
    eq(count(c, "none tracked yet"), 0, "the arrow's pass wrote the line")
    eq(count(c, "none reached us"), 0, "the arrow's pass wrote the old line")
    -- Its once-per-session slot is still free for the quest pass.
    local c2, PE2 = start({ quest = false, spot = true })
    c2.world.cvars.nameplateShowEnemies = "1"
    c2:fire("PLAYER_TARGET_CHANGED")
    PE2:SetModuleEnabled("questMarks", true)
    c2:fire("QUEST_LOG_UPDATE")
    c2:advance(0.3)
    eq(count(c2, "nameplates: enemy plates are on in the game; none tracked yet"), 1, "the quest pass after a target change")
end)

test("log: the first plate the game sends and the first plate tracked are logged once each", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    local a = enemy(c, "nameplate1") -- up before any switch is on: nothing hears it
    forbid(a)
    PE:SetModuleEnabled("questMarks", true)
    eq(count(c, "the game sent a plate"), 0, "the first pass at switch-on is not the game's event")
    readd(c, "nameplate1") -- the event reaches us; the plate is skipped
    eq(count(c, "nameplates: the game sent a plate (nameplate1)"), 1, "no line for the first plate sent")
    eq(count(c, "first plate tracked"), 0, "a skipped plate counted as tracked")
    enemy(c, "nameplate2")
    eq(count(c, "nameplates: first plate tracked (nameplate2)"), 1, "no line for the first plate tracked")
    PE:SetModuleEnabled("spotTarget", true)
    enemy(c, "nameplate3")
    readd(c, "nameplate2")
    eq(count(c, "the game sent a plate"), 1, "the sent line is once per session")
    eq(count(c, "first plate tracked"), 1, "the tracked line is once per session")
    c:assertClean()
end)

test("log: a plate skipped in the first pass at switch-on is logged", function()
    for _, key in ipairs({ "questMarks", "spotTarget" }) do
        local c, PE = T.new({})
        PE:SetDebug(true)
        local a = enemy(c, "nameplate1")
        forbid(a)
        PE:SetModuleEnabled(key, true)
        eq(count(c, "plate skipped nameplate1 forbidden hostile"), 1, key .. ": the first pass's skip")
    end
end)

-- 0.31.0 (§7): the plate-added line is written when its two answers differ from the last plate's,
-- and the quest pass line when "any plates" changes.
test("debug line: 20 plates with the same answers give at most 2 plate-added lines", function()
    local c = start()
    for i = 1, 20 do enemy(c, "nameplate" .. i, false) end
    local n = count(c, "nameplates: plate added")
    check(n >= 1 and n <= 2, "plate added lines: " .. n)
    -- A different answer is news, and so is the old answer after it.
    enemy(c, "nameplate21", true)
    check(logged(c, "plate added nameplate21 quest=true idSecret=false"), "the new answer is not logged")
    enemy(c, "nameplate22", false)
    check(logged(c, "plate added nameplate22 quest=false idSecret=false"), "the old answer after a new one is not logged")
    eq(count(c, "nameplates: plate added"), n + 2)
    c:assertClean()
end)

test("debug line: no plate-added work with the log off", function()
    local c, PE = start()
    PE:SetDebug(false)
    local asked = 0
    local secrets = c.env.C_Secrets
    local real = secrets.ShouldUnitIdentityBeSecret
    secrets.ShouldUnitIdentityBeSecret = function(...) asked = asked + 1 return real(...) end
    for i = 1, 5 do enemy(c, "nameplate" .. i, false) end
    secrets.ShouldUnitIdentityBeSecret = real
    eq(asked, 0, "the identity question was asked with the log off")
    eq(count(c, "nameplates: plate added"), 0)
end)

test("debug line: the quest pass is logged once per change of any plates", function()
    local c = start()
    local function pass()
        c:fire("QUEST_LOG_UPDATE")
        c:advance(0.3)
    end
    pass() pass() pass()
    eq(count(c, "nameplates: quest pass"), 1, "no plates, three passes")
    check(logged(c, "quest pass 0 plates"), "the count is missing")
    enemy(c, "nameplate1", false)
    enemy(c, "nameplate2", false)
    pass() pass()
    eq(count(c, "nameplates: quest pass"), 2, "plates came")
    check(logged(c, "quest pass 2 plates"), "the count with plates is missing")
    enemy(c, "nameplate3", false)
    pass()
    eq(count(c, "nameplates: quest pass"), 2, "one more plate is no change of any plates")
    c:removeNameplate("nameplate1")
    c:removeNameplate("nameplate2")
    c:removeNameplate("nameplate3")
    pass() pass()
    eq(count(c, "nameplates: quest pass"), 3, "plates went")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
