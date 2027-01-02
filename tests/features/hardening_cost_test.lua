-- Rules for 0.26.0 item H4, less work in fights (docs/superpowers/specs/2026-12-15-0.26.0-hardening.md):
-- your debuffs on the target are read once on the next frame however many UNIT_AURA came in one
-- frame; the combo points are read only for a change of the combo points (or a power event whose
-- name cannot be read); the face pictures copy the sweep and the checked colour only onto pictures
-- in view, and a hidden half copies what it missed when it shows. Fresh client per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

---------------------------------------------------------------------------
-- Slim bars' marks (as slimmarks_test.lua)
---------------------------------------------------------------------------

local function saved(rows)
    local ctrl = {}
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    return { options = { ctrlLayout = ctrl } }
end

local function markClient(class, rows, more)
    local c, PE = T.new({ saved = saved(rows), setup = function(x)
        x:addUnitFrames()
        x.world.class = class
        if class == "ROGUE" then x.world.units.player.powerToken = "ENERGY" end
        if more then more(x) end
    end })
    PE:SetDebug(true)
    local Slim = PE.SlimBars
    check(Slim:Start() == true, "Slim bars did not start")
    return c, PE, Slim
end

local function hostile(o)
    local u = { name = "Kobold", level = 7, health = 80, healthMax = 120, power = 30, powerMax = 60, powerToken = "MANA",
        attackable = true, reaction = 2 }
    for k, v in pairs(o or {}) do u[k] = v end
    return u
end

local function setTarget(c, u)
    c.world.units.target = u
    c:fire("PLAYER_TARGET_CHANGED")
end

local function bites(n)
    local out = {}
    for i = 1, n do out[i] = { icon = 132100 + i, id = 700 + i, duration = 12 + i, start = 1000, count = 1 } end
    return out
end

local function shownDebuffs(Slim)
    local n = 0
    for _, f in ipairs(Slim.view.marks.debuffs or {}) do if f:IsVisible() then n = n + 1 end end
    return n
end

local function markOnUpdates(c)
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "SlimMarks.lua" and rec.scripts.OnUpdate then n = n + 1 end
    end
    return n
end

local function auraReads(c) return #c:callsTo("C_UnitAuras.GetAuraDataByIndex") end

test("hardening debuffs: many UNIT_AURA in one frame are read once, on the next frame", function()
    local c, PE, Slim = markClient("WARRIOR", { b24Debuffs = 1 })
    eq(markOnUpdates(c), 0, "nothing waits before an aura changes")
    setTarget(c, hostile({ auras = bites(2) }))
    eq(shownDebuffs(Slim), 2, "a new target is read at once")
    local before = auraReads(c)
    c.world.units.target.auras = bites(5)
    for _ = 1, 10 do c:fire("UNIT_AURA", "target", {}) end
    eq(auraReads(c), before, "nothing read inside the events")
    eq(shownDebuffs(Slim), 2, "not drawn before the next frame")
    eq(markOnUpdates(c), 1, "one OnUpdate waiting")
    c:advance(0)
    eq(shownDebuffs(Slim), 5, "drawn on the next frame")
    -- One pass over the auras: five found and the sixth asked for (the end of the list).
    eq(auraReads(c) - before, 6, "one read of the list")
    eq(markOnUpdates(c), 0, "the OnUpdate removed itself")
    c:advance(1)
    eq(auraReads(c) - before, 6, "nothing more while nothing changes")
    -- A change of target while a read waits: read at once, the waiting read dropped.
    c.world.units.target.auras = bites(3)
    c:fire("UNIT_AURA", "target", {})
    setTarget(c, hostile({ auras = bites(1) }))
    eq(shownDebuffs(Slim), 1)
    eq(markOnUpdates(c), 0, "the waiting read was dropped")
    c:assertClean()
end)

-- The combo bar's StatusBar value (0.24.0 combo points: one StatusBar in the combo frame).
local function comboValue(c, Slim)
    local frame = Slim.view.marks.combo
    for _, child in ipairs(c._state(frame).children) do
        local s = c._state(child)
        if s.type == "StatusBar" then return s.barValue end
    end
end

test("hardening combo: energy, rage or mana changes read nothing; COMBO_POINTS, none or a hidden name do", function()
    local c, PE, Slim = markClient("ROGUE", { b24Combo = 1 }, function(x) x.world.units.player.comboPoints = 0 end)
    setTarget(c, hostile())
    local reads = function() return #c:callsTo("GetComboPoints") end
    local before = reads()
    c.world.units.player.comboPoints = 2
    for _ = 1, 20 do
        c:fire("UNIT_POWER_FREQUENT", "player", "ENERGY")
        c:fire("UNIT_POWER_UPDATE", "player", "ENERGY")
    end
    c:fire("UNIT_POWER_UPDATE", "player", "MANA")
    c:fire("UNIT_POWER_FREQUENT", "player", "RAGE")
    eq(reads(), before, "points read for another power")
    eq(comboValue(c, Slim), 0)
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    eq(reads(), before + 1)
    eq(comboValue(c, Slim), 2)
    -- No name, or a hidden one: read to be safe.
    c.world.units.player.comboPoints = 3
    c:fire("UNIT_POWER_UPDATE", "player")
    eq(comboValue(c, Slim), 3, "no name")
    c.world.units.player.comboPoints = 4
    local secret = "ENERGY"
    c.world.secrets[secret] = true
    c:fire("UNIT_POWER_UPDATE", "player", secret)
    eq(comboValue(c, Slim), 4, "a hidden name")
    -- The other events carry no power name and still read.
    c.world.units.player.comboPoints = 5
    c:fire("UNIT_POWER_POINT_CHARGE", "player")
    eq(comboValue(c, Slim), 5, "UNIT_POWER_POINT_CHARGE")
    c:assertClean()
end)

-- 0.35.0: an energy tick is turned away before the error catcher; the combo kinds still enter.
test("lighter 0.35: an energy tick never enters the guard", function()
    local c, PE, Slim = markClient("ROGUE", { b24Combo = 1 }, function(x) x.world.units.player.comboPoints = 0 end)
    setTarget(c, hostile())
    c.profileMs = 0
    rawset(c.env, "debugprofilestop", function() return c.profileMs end)
    local counters = PE:StartMeasure()
    local function runs() return counters.ctrlLayout and counters.ctrlLayout.calls or 0 end
    local before = runs()
    for _ = 1, 100 do c:fire("UNIT_POWER_FREQUENT", "player", "ENERGY") end
    eq(runs(), before, "the catcher was entered for energy")
    c.world.units.player.comboPoints = 3
    c:fire("UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
    check(runs() > before, "a combo point change did not enter")
    eq(comboValue(c, Slim), 3, "the gems did not update")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The face pictures (as facebars_test.lua)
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

-- Cooldown calls on one picture's sweep.
local function cdCallsOn(c, p)
    local n = 0
    for _, call in ipairs(c.cdCalls) do if call.frame == p.cd then n = n + 1 end end
    return n
end

test("hardening face: a cooldown or state change while a half is hidden reads only the pictures in view", function()
    local c, PE, Face = faceClient()
    -- At rest the main bar shows; the LT bar's pictures (group 2) are hidden.
    local hid, inView = pic(Face, 2, 1), pic(Face, 1, 1)
    local real = c.barButtons.LeftCenteredAnchor[1]
    local slot = real.action
    eq(shown(c, Face.view[2].halves[1]), false, "the LT d-pad half hidden at rest")
    local checkedReads = 0
    local origChecked = real.GetChecked
    rawset(real, "GetChecked", function(...) checkedReads = checkedReads + 1 return origChecked(...) end)
    c:setAction(slot, { texture = 4321, start = 0, duration = 7, count = "", usable = true })
    c.world.actions[slot].checked = true
    c.world.actions[1].duration = 5
    local hidBefore, viewBefore = cdCallsOn(c, hid), cdCallsOn(c, inView)
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:fire("ACTIONBAR_UPDATE_STATE")
    c:advance(0.1)
    eq(faceOnUpdates(c), 0, "the OnUpdate removed itself")
    check(cdCallsOn(c, inView) > viewBefore, "the picture in view was not drawn")
    eq(c._state(inView.cd).cooldown.duration, 5)
    eq(cdCallsOn(c, hid), hidBefore, "a hidden picture's sweep was read")
    eq(checkedReads, 0, "a hidden picture's checked state was read")
    eq(shown(c, hid.checked), false, "not copied while hidden")
    -- LT held: the half shows, and its pictures are right in the same update.
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq(shown(c, Face.view[2].halves[1]), true, "the LT d-pad half shows")
    eq(c._state(hid.cd).cooldown.duration, 7, "the sweep after showing")
    eq(shown(c, hid.dim), true, "darkened after showing")
    eq(shown(c, hid.checked), true, "checked after showing")
    check(checkedReads > 0, "checked was not read on showing")
    eq(faceOnUpdates(c), 0)
    -- Released: the next change reads only the main bar again.
    c:pressTriggers(false, false)
    c:advance(0.1)
    local reads = checkedReads
    c.world.actions[slot].checked = false
    c:fire("ACTIONBAR_UPDATE_STATE")
    c:advance(0.1)
    eq(checkedReads, reads, "read again while hidden")
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq(shown(c, hid.checked), false, "the change copied on showing")
    c:assertClean()
end)
