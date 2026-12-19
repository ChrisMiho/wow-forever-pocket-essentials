-- Rules for "Quest mob marks", "Spot your target" and "Fade other nameplates" (Nameplates.lua).
-- Sources: docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 4 and "Owner decisions" (4: other enemy
-- plates at 50%, quest marks in the open world only, arrow on the locked target only; 7: the fade is a
-- switch of its own).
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
    if opts.fade then PE:SetModuleEnabled("fadePlates", true) end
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

test("hidden enemy check in a fight: no mark and no fade on that plate, nothing compared, one log line", function()
    -- UnitCanAttack is not marked as hidden (UnitDocumentation.lua:763). If the device hides it on plates in
    -- a fight, the plate is treated as "not known to be an enemy": no sword, never faded.
    local c, PE = start({ spot = true, fade = true })
    c:enterCombat()
    c.world.unitAnswerHidden.UnitCanAttack = true
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2", true)
    target(c, a)
    check(not sword(c, a) and not sword(c, b), "a mark although the enemy check was hidden")
    eq(b.UnitFrame:GetAlpha(), 1, "a plate faded although the enemy check was hidden")
    check(arrow(c, a), "the arrow does not need the enemy check")
    local n = 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("enemy check hidden", 1, true) then n = n + 1 end
    end
    eq(n, 1, "the hidden enemy check is logged once")
    c:assertClean()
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

test("spot target: arrow on the target's plate only, no plate faded", function()
    local c = start({ quest = false, spot = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    target(c, a)
    check(arrow(c, a), "no arrow on the target")
    check(not arrow(c, b), "an arrow on another plate")
    eq(b.UnitFrame:GetAlpha(), 1, "Spot your target faded a plate (the fade is its own switch)")
    target(c, b)
    check(arrow(c, b) and not arrow(c, a), "the arrow did not move")
    c.world.nameplates.target = nil
    c:fire("PLAYER_TARGET_CHANGED")
    check(not arrow(c, a) and not arrow(c, b), "an arrow with no target")
    c:assertClean()
end)

test("fade plates: other enemies at 50%, friends never, no arrow, cleared puts everything back", function()
    local c = start({ quest = false, fade = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    local friend = c:addNameplate("nameplate3")
    target(c, a)
    check(not arrow(c, a), "the fade switch drew an arrow")
    eq(a.UnitFrame:GetAlpha(), 1)
    eq(b.UnitFrame:GetAlpha(), 0.5)
    eq(friend.UnitFrame:GetAlpha(), 1, "a friendly plate was faded")
    target(c, b)
    eq(a.UnitFrame:GetAlpha(), 0.5)
    eq(b.UnitFrame:GetAlpha(), 1)
    c.world.nameplates.target = nil
    c:fire("PLAYER_TARGET_CHANGED")
    eq(a.UnitFrame:GetAlpha(), 1)
    eq(b.UnitFrame:GetAlpha(), 1)
    c:assertClean()
end)

test("fade plates: alpha 1 is written only to plates we faded", function()
    local c = start({ quest = false, fade = true })
    local a = enemy(c, "nameplate1")
    local friend = c:addNameplate("nameplate3")
    friend.UnitFrame:SetAlpha(0.7) -- the game's own choice for this plate
    target(c, a)
    c.world.nameplates.target = nil
    c:fire("PLAYER_TARGET_CHANGED")
    eq(friend.UnitFrame:GetAlpha(), 0.7, "we wrote an alpha on a plate we never faded")
    eq(a.UnitFrame:GetAlpha(), 1)
    c:assertClean()
end)

test("fade plates: a plate added while a target is set is faded; a reset by the game is put back and logged", function()
    local c = start({ quest = false, fade = true })
    local a = enemy(c, "nameplate1")
    target(c, a)
    local b = enemy(c, "nameplate2")
    eq(b.UnitFrame:GetAlpha(), 0.5)
    b.UnitFrame:SetAlpha(1) -- the game puts it back
    target(c, a)
    eq(b.UnitFrame:GetAlpha(), 0.5)
    check(logged(c, "alpha reset seen on nameplate2"), "no 'alpha reset seen' line")
end)

test("fade plates: a protected plate is left alone", function()
    local c = start({ quest = false, fade = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    c._state(b.UnitFrame).protected = true
    target(c, a)
    eq(b.UnitFrame:GetAlpha(), 1)
end)

test("plate removed: our pieces on that plate are hidden", function()
    local c = start({ spot = true, fade = true })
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

-- Every order of switches: quest marks run first on removal (order 90), so the faded plate must still
-- get its alpha back and leave our list.
for _, combo in ipairs({ { quest = true, fade = true }, { quest = false, fade = true },
        { quest = true, spot = true, fade = true }, { quest = false, spot = true, fade = true } }) do
    local name = (combo.quest and "quest+" or "") .. (combo.spot and "spot+" or "") .. "fade"
    test("plate removed (" .. name .. "): a faded plate gets alpha 1 back and is forgotten", function()
        local c = start(combo)
        local a = enemy(c, "nameplate1")
        local b = enemy(c, "nameplate2")
        target(c, a)
        eq(b.UnitFrame:GetAlpha(), 0.5, "b not faded before the removal")
        local uf = b.UnitFrame
        c:removeNameplate("nameplate2")
        eq(uf:GetAlpha(), 1, "the faded UnitFrame went back to the game at 50%")
        -- Forgotten: a later target change does not fade the old UnitFrame again.
        target(c, a)
        eq(uf:GetAlpha(), 1, "the removed plate is still in our list")
        c:assertClean()
    end)
end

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
    local c = start({ quest = false, fade = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    target(c, a)
    local old = b.UnitFrame
    eq(old:GetAlpha(), 0.5)
    local spare = c:addNameplate("nameplate9")
    local fresh = spare.UnitFrame
    c:removeNameplate("nameplate9")
    giveUnitFrame(b, fresh)
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    eq(old:GetAlpha(), 1, "the UnitFrame b gave back stays at 50%")
    eq(fresh:GetAlpha(), 0.5, "b's new UnitFrame is not faded")
    c:assertClean()
end)

test("a plate handed to a new unit without a removal drops the old unit", function()
    local c = start({ quest = false, fade = true })
    local a = enemy(c, "nameplate1")
    local b = enemy(c, "nameplate2")
    target(c, a)
    eq(b.UnitFrame:GetAlpha(), 0.5)
    -- The game reuses plate b for a friendly unit; no NAME_PLATE_UNIT_REMOVED came for nameplate2.
    c.world.units.nameplate6 = { level = 10, health = 100, healthMax = 100, attackable = false }
    c.world.nameplates.nameplate2 = nil
    rawset(b, "unitToken", "nameplate6")
    c.world.nameplates.nameplate6 = b
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate6")
    eq(b.UnitFrame:GetAlpha(), 1, "the friendly unit's plate kept the old enemy's fade")
    c:assertClean()
end)

test("quest marks Off while the fade is On: faded plates stay looked after", function()
    local c, PE = start({ fade = true })
    local a = enemy(c, "nameplate1", true)
    local b = enemy(c, "nameplate2")
    target(c, a)
    eq(b.UnitFrame:GetAlpha(), 0.5)
    PE:SetModuleEnabled("questMarks", false)
    target(c, b)
    eq(b.UnitFrame:GetAlpha(), 1, "b lost from our list: kept at 50% as the target")
    eq(a.UnitFrame:GetAlpha(), 0.5)
    PE:SetModuleEnabled("fadePlates", false)
    eq(a.UnitFrame:GetAlpha(), 1)
    eq(b.UnitFrame:GetAlpha(), 1)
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

-- Switching any one of the three Off in a fight leaves nothing of it and blocks nothing.
for _, key in ipairs({ "questMarks", "spotTarget", "fadePlates" }) do
    test("switch Off mid-fight leaves nothing: " .. key, function()
        local c, PE = start({ spot = true, fade = true })
        local a = enemy(c, "nameplate1", true)
        local b = enemy(c, "nameplate2", true)
        target(c, a)
        c:enterCombat()
        PE:SetModuleEnabled(key, false)
        if key == "questMarks" then
            check(not sword(c, a) and not sword(c, b), "a sword left")
            check(arrow(c, a), "the arrow went with the quest switch")
            eq(b.UnitFrame:GetAlpha(), 0.5, "the fade went with the quest switch")
        elseif key == "spotTarget" then
            check(not arrow(c, a), "the arrow is left")
            check(sword(c, a) and sword(c, b), "the swords went with the arrow switch")
            eq(b.UnitFrame:GetAlpha(), 0.5, "the fade went with the arrow switch")
        else
            eq(a.UnitFrame:GetAlpha(), 1)
            eq(b.UnitFrame:GetAlpha(), 1, "a plate left faded")
            check(arrow(c, a) and sword(c, b), "the other switches' pieces went")
        end
        -- Nothing of it comes back on the next events.
        target(c, b)
        enemy(c, "nameplate3", true)
        if key == "questMarks" then check(not sword(c, b)) end
        if key == "spotTarget" then check(not arrow(c, b)) end
        if key == "fadePlates" then eq(a.UnitFrame:GetAlpha(), 1) end
        c:leaveCombat()
        c:assertClean()
    end)
end

test("debug line: a plain false quest answer is logged as false, not secret", function()
    local c = start()
    enemy(c, "nameplate2", false)
    check(logged(c, "plate added nameplate2 quest=false idSecret=false"), "plain false logged wrong")
end)

test("Off leaves nothing: no nameplate events, no frames, every plate at 1", function()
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
    PE:SetModuleEnabled("fadePlates", true)
    c:advance(0.1)
    target(c, a)
    check(sword(c, a) and arrow(c, a))
    eq(b.UnitFrame:GetAlpha(), 0.5)
    PE:SetModuleEnabled("spotTarget", false)
    check(not arrow(c, a))
    eq(b.UnitFrame:GetAlpha(), 0.5, "the fade went with the arrow switch")
    PE:SetModuleEnabled("fadePlates", false)
    eq(b.UnitFrame:GetAlpha(), 1)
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
    PE:SetModuleEnabled("fadePlates", true)
    check(sword(c, a), "no mark on a plate that was already up")
    check(arrow(c, a))
    eq(b.UnitFrame:GetAlpha(), 0.5)
end)

test("nameplates off: the status line says to turn on enemy health bars", function()
    local c, PE = start({ spot = true })
    local mod = PE:GetModule("questMarks")
    local status = mod:status()
    check(tostring(status):find("Turn on enemy nameplates (the health bars above enemies) in the game's options", 1, true), "no status line: " .. tostring(status))
    enemy(c, "nameplate1")
    check(not mod:status() or mod:status() == "", "a status line with plates up")
end)

test("all three are experimental tweak rows, Off for an upgrader", function()
    local c, PE = T.new({})
    for _, key in ipairs({ "questMarks", "spotTarget", "fadePlates" }) do
        local mod = PE:GetModule(key)
        check(mod and mod.tweak and mod.experimental, key .. " is not an experimental tweak")
        check(not PE:IsModuleEnabled(key))
    end
    eq(PE:GetModule("questMarks").label, "Quest mob marks")
    eq(PE:GetModule("spotTarget").label, "Spot your target")
    eq(PE:GetModule("fadePlates").label, "Fade other nameplates")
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

-- A plate the game lends again after it was protected: removed, then added.
local function readd(c, unit)
    c:fire("NAME_PLATE_UNIT_REMOVED", unit)
    c:fire("NAME_PLATE_UNIT_ADDED", unit)
end

test("log: a refused plate is logged once per plate with the check and the side", function()
    local c = start({ quest = true })
    local a = enemy(c, "nameplate1")
    c._state(a.UnitFrame).protected = true
    c:fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    c:fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    c:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    local n = 0
    for _, line in ipairs(lines(c)) do
        if line:find("plate skipped nameplate1 protected hostile", 1, true) then n = n + 1 end
    end
    eq(n, 1, "the refusal is logged once per plate")
    local f = enemy(c, "nameplate2")
    c.world.units.nameplate2.attackable = false
    c._state(f.UnitFrame).protected = true
    readd(c, "nameplate2")
    check(logged(c, "plate skipped nameplate2 protected friendly"), "friendly side not logged")
end)

test("log: a side read that errors or hides is survived", function()
    local c = start({ quest = true })
    c.env.UnitCanAttack = function() error("boom") end
    local a = enemy(c, "nameplate1")
    c._state(a.UnitFrame).protected = true
    readd(c, "nameplate1")
    check(logged(c, "plate skipped nameplate1 protected unreadable"), "no 'unreadable' line")
    local c2 = start({ quest = true })
    c2.world.unitAnswerHidden.UnitCanAttack = true
    local b = enemy(c2, "nameplate1")
    c2._state(b.UnitFrame).protected = true
    c2:fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    c2:fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    check(logged(c2, "plate skipped nameplate1 protected side unknown"), "no 'side unknown' line")
end)

test("log: the watcher line shows all three saved switches at login", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    PE.db.enabled.questMarks = true
    PE.db.enabled.spotTarget = true
    PE.db.enabled.fadePlates = true
    for _, key in ipairs({ "questMarks", "spotTarget", "fadePlates" }) do PE:SetModuleEnabled(key, true) end
    local last
    for _, line in ipairs(lines(c)) do
        if line:find("watcher on", 1, true) then last = line end
    end
    check(last and last:find("questMobs=true, targetSpot=true, fadePlates=true", 1, true), "last watcher line: " .. tostring(last))
end)

local function count(c, text)
    local n = 0
    for _, line in ipairs(lines(c)) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

test("log: enemy plates on in the game but none tracked yet is logged once, from the quest pass", function()
    local c = start({ quest = true })
    c.world.cvars.nameplateShowEnemies = "1"
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    c:fire("QUEST_LOG_UPDATE")
    c:advance(0.3)
    eq(count(c, "nameplates: enemy plates are on in the game; none tracked yet"), 1)
end)

test("log: a target change with no plate near (the fade's pass) writes no none-tracked line", function()
    local c = start({ quest = false, fade = true })
    c.world.cvars.nameplateShowEnemies = "1"
    c:fire("PLAYER_TARGET_CHANGED")
    c:fire("PLAYER_TARGET_CHANGED")
    eq(count(c, "none tracked yet"), 0, "the fade's pass wrote the line")
    eq(count(c, "none reached us"), 0, "the fade's pass wrote the old line")
    -- Its once-per-session slot is still free for the quest pass.
    local c2, PE2 = start({ quest = false, fade = true })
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
    c._state(a.UnitFrame).protected = true
    PE:SetModuleEnabled("questMarks", true)
    eq(count(c, "the game sent a plate"), 0, "the first pass at switch-on is not the game's event")
    readd(c, "nameplate1") -- the event reaches us; the plate is refused
    eq(count(c, "nameplates: the game sent a plate (nameplate1)"), 1, "no line for the first plate sent")
    eq(count(c, "first plate tracked"), 0, "a refused plate counted as tracked")
    enemy(c, "nameplate2")
    eq(count(c, "nameplates: first plate tracked (nameplate2)"), 1, "no line for the first plate tracked")
    PE:SetModuleEnabled("spotTarget", true)
    PE:SetModuleEnabled("fadePlates", true)
    enemy(c, "nameplate3")
    readd(c, "nameplate2")
    eq(count(c, "the game sent a plate"), 1, "the sent line is once per session")
    eq(count(c, "first plate tracked"), 1, "the tracked line is once per session")
    c:assertClean()
end)

test("log: a plate refused in the first pass at switch-on is logged", function()
    for _, key in ipairs({ "questMarks", "fadePlates" }) do
        local c, PE = T.new({})
        PE:SetDebug(true)
        local a = enemy(c, "nameplate1")
        c._state(a.UnitFrame).protected = true
        PE:SetModuleEnabled(key, true)
        eq(count(c, "plate skipped nameplate1 protected hostile"), 1, key .. ": the first pass's refusal")
    end
end)

return { known = KNOWN_FAILURES }
