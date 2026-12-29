-- Rules for the face pictures of Controller layout 0.13.0 and 0.14.0 (FaceBars.lua).
-- Source: docs/superpowers/specs/2026-11-23-controller-layout-0.13.0-face-bars.md
-- ("The face", "The real bars", "When the face cannot work", "Layers and taps",
-- "Tests"), the plan's contract (PE.FaceBars:Start / Stop / Status), and
-- docs/superpowers/specs/2026-11-23-controller-layout-0.14.0-console.md (one panel a
-- side, the triggers swap it; picture 42). Fresh client and addon per test;
-- PE.FaceBars is started directly (ControllerLayout calls it in the game).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local TEXT_NO_BARS = "the game's spell bars were not found"
local TEXT_NO_BUTTONS = "the game's spell buttons were not found"
local TEXT_NO_COOLDOWN = "this game version cannot draw cooldowns on our spell panels"
local TEXT_ERROR = "they hit an error"
local CHAT_ERROR = "Spell panels turned off after an error; the game's bars are back. Reload to try again."
local ANCHORS = { "TopCenteredAnchor", "LeftCenteredAnchor", "RightCenteredAnchor", "BottomCenteredAnchor" }

local function near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

-- A client with the addon loaded; opts.setup(c) runs before the load. Returns c, PE, Face.
-- opts.saved: the saved file at that login (0.23.0: a batch row saved On counts from it).
local function new(opts)
    opts = opts or {}
    local c, PE = T.new({ setup = opts.setup, saved = opts.saved })
    return c, PE, PE.FaceBars
end

-- A client with the face started (checked).
local function started(opts)
    local c, PE, Face = new(opts)
    local ok, why = Face:Start()
    check(ok == true, "Start failed: " .. tostring(why))
    return c, PE, Face
end

local function pu(c) return c.env.GamepadMainActionBarFrame.PageUnit end
local function anchor(c, key) return pu(c)[key] end
local function alphaOf(c, f) return c._state(f).alpha end
local function pic(Face, g, n) return Face.view[g].pics[n] end
local function half(Face, g, h) return Face.view[g].halves[h] end
-- The frame every half, and the frames that take a tap, sit in.
local function holderOf(c, Face) return c._state(half(Face, 1, 1)).parent end
local function st(c, region) return c._state(region) end
local function shown(c, region) return st(c, region).shown == true end

-- Every frame FaceBars.lua made.
local function faceFrames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "FaceBars.lua" then out[#out + 1] = rec end
    end
    return out
end

local function onUpdates(c)
    local n = 0
    for _, rec in ipairs(faceFrames(c)) do if rec.scripts.OnUpdate then n = n + 1 end end
    return n
end

local function cdCalls(c, method)
    local n = 0
    for _, call in ipairs(c.cdCalls) do if call.method == method then n = n + 1 end end
    return n
end

local function hookCount(c)
    return #c:callsTo("hooksecurefunc")
end

-- The spec's four spots and states (0.14.0, "The new arrangement"). 0.20.0: the spots are 50
-- up, 16 lower than until 0.19.0 (the built-in arrangement, ControllerLayout.lua Plan.BASE_2).
local SPOT_XY = { innerLeft = { -170, 50 }, outerLeft = { -316, 50 }, innerRight = { 170, 50 }, outerRight = { 316, 50 } }
local GROUP_N = { main = 1, lt = 2, rt = 3, both = 4 }
local HALF_N = { dpad = 1, face = 2 }
local REST = { { "main", "dpad", "innerLeft" }, { "main", "face", "innerRight" } }
local LT = { { "lt", "dpad", "outerLeft" }, { "lt", "face", "innerLeft" }, { "main", "face", "innerRight", true } }
local RT = { { "main", "dpad", "innerLeft", true }, { "rt", "dpad", "innerRight" }, { "rt", "face", "outerRight" } }
local BOTH = { { "both", "dpad", "innerLeft" }, { "both", "face", "innerRight" } }

-- Every half against a state: the listed ones shown, CENTER on the screen's bottom at
-- their spot, quiet (true) at 0.3 or else 1; every other half hidden.
local function checkState(c, Face, want, what)
    local wanted = {}
    for _, w in ipairs(want) do wanted[GROUP_N[w[1]] * 10 + HALF_N[w[2]]] = w end
    for g = 1, 4 do
        for h = 1, 2 do
            local f = half(Face, g, h)
            local w = wanted[g * 10 + h]
            local label = what .. ": group " .. g .. " half " .. h
            if w then
                eq(f:IsShown(), true, label .. " shown")
                eq(f:GetNumPoints(), 1, label .. " points")
                local point, rel, relPoint, x, y = f:GetPoint(1)
                eq({ point, rel == c.UIParent, relPoint }, { "CENTER", true, "BOTTOM" }, label .. " anchor")
                near(x, SPOT_XY[w[3]][1], label .. " x")
                near(y, SPOT_XY[w[3]][2], label .. " y")
                near(alphaOf(c, f), w[4] and 0.3 or 1, label .. " see-through")
            else
                eq(f:IsShown(), false, label .. " hidden")
            end
        end
    end
end

---------------------------------------------------------------------------
-- Off until started
---------------------------------------------------------------------------

test("face: nothing is made, hooked or registered before Start", function()
    local c, PE, Face = new()
    eq(#faceFrames(c), 0, "frames made at load")
    -- 0.26.0: the entry in the game's options (b23Options, built in) is made at every load; its
    -- calls are not the pictures'. Every other game call is.
    local calls = {}
    for _, call in ipairs(T.gameCalls(c)) do
        if not (call.name:find("^Settings%.") or call.name:find("^CreateSettings")) then calls[#calls + 1] = call end
    end
    eq(#calls, 0, "game calls at load")
    eq(Face:Status(), nil)
    eq(alphaOf(c, anchor(c, "TopCenteredAnchor")), 1)
    c:advance(1)
    eq(#faceFrames(c), 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The pictures
---------------------------------------------------------------------------

test("face: Start builds 32 pictures, four per half, placed on their half's centre, then makes the four anchors invisible", function()
    local c, PE, Face = started()
    eq(Face:Status(), nil)
    eq(#Face.view, 4)
    -- Picture 42; a diamond's buttons 46 left / right and 28 up / down of its centre.
    local steps = { { -46, 0 }, { 0, 28 }, { 46, 0 }, { 0, -28 } }
    for g = 1, 4 do
        eq(#Face.view[g].pics, 8, "group " .. g)
        eq(#Face.view[g].halves, 2, "group " .. g .. " halves")
        for h = 1, 2 do
            near(half(Face, g, h):GetWidth(), 134, "half width")
            near(half(Face, g, h):GetHeight(), 98, "half height")
        end
        for n = 1, 8 do
            local p = pic(Face, g, n)
            local h = n <= 4 and 1 or 2
            local q = (n - 1) % 4 + 1
            eq(st(c, p.frame).parent, half(Face, g, h), "group " .. g .. " picture " .. n .. " in its half")
            local point, rel, relPoint, x, y = p.frame:GetPoint(1)
            eq({ point, rel == half(Face, g, h), relPoint }, { "CENTER", true, "CENTER" }, "group " .. g .. " picture " .. n)
            near(x, steps[q][1], "x of " .. g .. "/" .. n)
            near(y, steps[q][2], "y of " .. g .. "/" .. n)
            near(p.frame:GetWidth(), 42)
        end
    end
    -- At rest: only the main bar, d-pad inner-left and face inner-right.
    checkState(c, Face, REST, "rest")
    for _, key in ipairs(ANCHORS) do eq(alphaOf(c, anchor(c, key)), 0, key .. " see-through") end
    eq(onUpdates(c), 0, "no OnUpdate left after Start")
    c:assertClean()
end)

test("face: the trigger tags sit in each diamond's centre, none on the main bar", function()
    local c, PE, Face = started()
    eq(#Face.view[1].tags, 0)
    local want = { nil, "LT", "RT", "LT+RT" }
    for g = 2, 4 do
        eq(#Face.view[g].tags, 2, "group " .. g)
        for _, tag in ipairs(Face.view[g].tags) do eq(tag:GetText(), want[g]) end
    end
    local point, rel, relPoint, x, y = Face.view[4].tags[2]:GetPoint(1)
    eq({ point, rel == half(Face, 4, 2), relPoint, x, y }, { "CENTER", true, "CENTER", 0, 0 })
end)

test("face: the glyph, range dot and count grow with the picture (drawn for 28, now 42)", function()
    local c, PE, Face = started()
    local p = pic(Face, 2, 1)
    near(p.range:GetWidth(), 6, "range dot")
    local _, size = p.count:GetFont()
    eq(size, 14, "count font")
    -- 0.26.0: Text at 16 (b25Text) is built in: the tags are 16 (8 grown with the picture before).
    local _, tagSize = Face.view[2].tags[1]:GetFont()
    eq(tagSize, 16, "tag font")
end)

test("face: strata MEDIUM, between the bars (LOW) and the wheels (DIALOG)", function()
    local c, PE, Face = started()
    eq(holderOf(c, Face):GetFrameStrata(), "MEDIUM")
end)

test("face: taps are taken and do nothing (mouse on, no click handler)", function()
    local c, PE, Face = started()
    for g = 1, 4 do
        for n = 1, 8 do
            local rec = st(c, pic(Face, g, n).frame)
            eq(rec.mouse, true, "mouse on " .. g .. "/" .. n)
            for name in pairs(rec.scripts) do error("picture " .. g .. "/" .. n .. " has a " .. name .. " script") end
        end
    end
end)

test("face: icon, usable colour and empty slots are copied from the real buttons", function()
    local c, PE, Face = started()
    local p1, p2, p3 = pic(Face, 1, 1), pic(Face, 1, 2), pic(Face, 1, 3)
    eq(st(c, p1.icon).texture, 135274)
    eq(shown(c, p1.icon), true)
    eq(st(c, p1.icon).vertexColor, { 1, 1, 1, 1 })
    eq(st(c, p2.icon).texture, 136096)
    eq(st(c, p2.icon).vertexColor, { 0.4, 0.4, 0.4, 1 }, "not usable: the game's grey")
    eq(p3.empty, true, "slot 3 holds nothing")
    eq(shown(c, p3.icon), false)
    eq(st(c, p3.back).color, { 1, 1, 1, 0.12 }, "a faint outline")
    -- The game greys a button and changes its colour: the hooks bring both across.
    local real = c.barButtons.TopCenteredAnchor[1]
    real.icon:SetDesaturated(true)
    real.icon:SetVertexColor(0.5, 0.5, 1)
    eq(st(c, p1.icon).desaturated, false, "not before the next frame")
    c:advance(0.1)
    eq(st(c, p1.icon).desaturated, true)
    eq(st(c, p1.icon).vertexColor, { 0.5, 0.5, 1, 1 })
    -- A slot that gets a spell.
    c:setAction(3, { texture = 777, duration = 0, count = "" })
    c:advance(0.1)
    eq(p3.empty, false)
    eq(st(c, p3.icon).texture, 777)
    eq(onUpdates(c), 0)
    c:assertClean()
end)

test("face: the main bar's face buttons show the game's own pictures, no cooldown, never checked", function()
    local c, PE, Face = started()
    local x, y, b, a = pic(Face, 1, 5), pic(Face, 1, 6), pic(Face, 1, 7), pic(Face, 1, 8)
    eq(x.special, true)
    eq(st(c, x.icon).texture, "Interface\\Cursor\\Interact")
    eq(st(c, y.icon).atlas, "crosshair_unableinspect_32")
    eq(st(c, b.icon).atlas, "128-redbutton-exit")
    eq(st(c, a.icon).atlas, "gamepad-ability-icon-jump")
    -- Slot 5 has a spell in the stand-in's world, but the button is reserved: no sweep.
    for _, call in ipairs(c.cdCalls) do check(call.frame ~= x.cd, "a cooldown was set on X") end
    c.world.actions[5].checked = true
    c:fire("ACTIONBAR_UPDATE_STATE")
    c:advance(0.1)
    eq(shown(c, x.checked), false)
    -- The game changes Y's picture (a target to inspect).
    c.barButtons.TopCenteredAnchor[6].SpecialActionIcon:SetAtlas("crosshair_inspect_32")
    c:advance(0.1)
    eq(st(c, y.icon).atlas, "crosshair_inspect_32")
    c:assertClean()
end)

test("face: cooldown from the duration object, the icon darkened while on cooldown, never SetCooldown", function()
    local c, PE, Face = started()
    local p1, p2 = pic(Face, 1, 1), pic(Face, 1, 2)
    eq(shown(c, p2.cd), true, "slot 2 is on cooldown (8 s)")
    eq(st(c, p2.cd).cooldown.duration, 8)
    eq(shown(c, p2.dim), true)
    eq(shown(c, p1.cd), false)
    eq(shown(c, p1.dim), false)
    -- A cast puts slot 1 on cooldown; the events are collected into one update.
    c.world.actions[1].duration = 5
    local before = cdCalls(c, "SetCooldownFromDurationObject")
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:fire("SPELL_UPDATE_COOLDOWN")
    eq(cdCalls(c, "SetCooldownFromDurationObject"), before, "nothing before the next frame")
    eq(onUpdates(c), 1, "one OnUpdate waiting")
    c:advance(0.1)
    local after = cdCalls(c, "SetCooldownFromDurationObject")
    check(after > before and after - before <= 32, "one pass over the pictures, got " .. (after - before) .. " calls")
    eq(st(c, p1.cd).cooldown.duration, 5)
    eq(shown(c, p1.dim), true)
    eq(onUpdates(c), 0, "the OnUpdate removed itself")
    -- The global cooldown: the sweep runs, the icon is not darkened.
    c.world.actions[1].duration, c.world.actions[1].gcd = 1.5, true
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    eq(shown(c, p1.cd), true)
    eq(shown(c, p1.dim), false)
    eq(cdCalls(c, "SetCooldown"), 0, "SetCooldown is never used")
    c:assertClean()
end)

test("face: range dot copies the real RangeIndicator (shown, colour)", function()
    local c, PE, Face = started()
    local real, p = c.barButtons.LeftCenteredAnchor[2], pic(Face, 2, 2)
    -- 0.33.1: a picture out of view copies its dot only when its half shows (lighter_test.lua),
    -- so the left trigger is held: the left group's pictures are on screen.
    c:pressTriggers(true, false)
    -- 0.26.0: an empty slot shows no dot (b22Empty, built in), so the slot holds a spell.
    c:setAction(10, { texture = 4321, duration = 0, count = "" })
    c:advance(0.1)
    eq(p.empty, false)
    eq(shown(c, p.range), false)
    c:setRange(real, true, false)
    c:advance(0.1)
    eq(shown(c, p.range), true)
    eq(st(c, p.range).vertexColor, { 1, 0.1, 0.1, 1 })
    c:setRange(real, true, true)
    c:advance(0.1)
    eq(st(c, p.range).vertexColor, { 0.6, 0.6, 0.6, 1 })
    c:setRange(real, false)
    c:advance(0.1)
    eq(shown(c, p.range), false)
end)

test("face: the count text is passed on as it is, a secret one too", function()
    local c, PE, Face = started()
    -- 0.33.1: a picture out of view copies its count only when its half shows (lighter_test.lua),
    -- so the left trigger is held: the left group's pictures are on screen.
    c:pressTriggers(true, false)
    c:setAction(9, { texture = 5, duration = 0, count = "5" })
    c:advance(0.1)
    eq(pic(Face, 2, 1).count:GetText(), "5")
    local secret = "12"
    c.world.secrets[secret] = true
    c.barButtons.LeftCenteredAnchor[1].Count:SetText(secret)
    c:advance(0.1)
    eq(pic(Face, 2, 1).count:GetText(), "12")
    c:assertClean()
end)

test("face: checked is read on ACTIONBAR_UPDATE_STATE and after UpdateState", function()
    local c, PE, Face = started()
    local p = pic(Face, 1, 1)
    eq(shown(c, p.checked), false)
    c.world.actions[1].checked = true
    c:fire("ACTIONBAR_UPDATE_STATE")
    c:advance(0.1)
    eq(shown(c, p.checked), true)
    c.world.actions[1].checked = false
    c.barButtons.TopCenteredAnchor[1]:UpdateState()
    c:advance(0.1)
    eq(shown(c, p.checked), false)
end)

test("face: the proc glow follows the game's alert on that button only", function()
    local c, PE, Face = started()
    local p = pic(Face, 3, 4)
    -- 0.33.1: a picture out of view copies its glow only when its half shows (lighter_test.lua),
    -- so the right trigger is held: the right group's pictures are on screen.
    c:pressTriggers(false, true)
    -- 0.26.0: an empty slot shows no glow (b22Empty, built in), so both slots hold a spell.
    c:setAction(20, { texture = 4321, duration = 0, count = "" })
    c:setAction(19, { texture = 4322, duration = 0, count = "" })
    c:advance(0.1)
    eq(p.empty, false)
    c:spellAlert(c.barButtons.RightCenteredAnchor[4], true)
    c:advance(0.1)
    eq(shown(c, p.glow), true)
    eq(shown(c, pic(Face, 3, 3).glow), false)
    c:spellAlert(c.barButtons.RightCenteredAnchor[4], false)
    c:advance(0.1)
    eq(shown(c, p.glow), false)
    -- A button that is not on our bars: nothing happens.
    c:spellAlert({}, true)
    c:advance(0.1)
    c:assertClean()
end)

test("face: a stance bar swapped into an anchor is mirrored, and the normal bar again when it leaves", function()
    local c, PE, Face = started()
    c:setAction(201, { texture = 4444, duration = 0, count = "" })
    local stance = c.actionBars.stanceBar
    c:showOverrideBar("stanceBar", "TopCenteredAnchor")
    c:advance(0.1)
    eq(pic(Face, 1, 1).button, stance:GetActionButtonByIndex(1))
    eq(st(c, pic(Face, 1, 1).icon).texture, 4444)
    eq(pic(Face, 1, 5).special, false, "the stance bar's face buttons are spells")
    c:hideOverrideBar("stanceBar")
    c:advance(0.1)
    eq(pic(Face, 1, 1).button, c.barButtons.TopCenteredAnchor[1])
    eq(st(c, pic(Face, 1, 1).icon).texture, 135274)
    -- The stance bar in the LT anchor (GamepadStanceBarOverride Page1LeftBar).
    c:showOverrideBar("stanceBar", "LeftCenteredAnchor")
    c:advance(0.1)
    eq(pic(Face, 2, 1).button, stance:GetActionButtonByIndex(1))
    eq(pic(Face, 1, 1).button, c.barButtons.TopCenteredAnchor[1], "the main group keeps its own bar")
    c:assertClean()
end)

test("face: a targeting bar held in the top anchor is mirrored by the main group, which stays the active one", function()
    local c, PE, Face = started({ setup = function(cl) cl:addTargetingBars() end })
    local friendly = c.actionBars.friendlyTargetingBar
    c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    eq(pic(Face, 1, 2).button, friendly:GetActionButtonByIndex(2))
    checkState(c, Face, REST, "targeting bar")
    c:hideOverrideBar("friendlyTargetingBar")
    c:advance(0.1)
    eq(pic(Face, 1, 2).button, c.barButtons.TopCenteredAnchor[2])
end)

test("face: the triggers swap the halves: rest, LT, RT, both, rest", function()
    local c, PE, Face = started()
    checkState(c, Face, REST, "rest")
    c:pressTriggers(true, false)
    checkState(c, Face, REST, "LT, before the next frame")
    c:advance(0.1)
    checkState(c, Face, LT, "LT")
    c:pressTriggers(false, true)
    c:advance(0.1)
    checkState(c, Face, RT, "RT")
    c:pressTriggers(true, true)
    c:advance(0.1)
    checkState(c, Face, BOTH, "LT+RT")
    -- The game calls back on every trigger check: no change, no work.
    c:pressTriggers(true, true)
    eq(onUpdates(c), 0, "an unchanged bar asks for nothing")
    c:pressTriggers(false, false)
    c:advance(0.1)
    checkState(c, Face, REST, "released")
    -- The pictures follow their own bar wherever its half is drawn.
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq(pic(Face, 2, 1).button, c.barButtons.LeftCenteredAnchor[1])
    eq(pic(Face, 2, 5).button, c.barButtons.LeftCenteredAnchor[5])
    c:assertClean()
end)

test("face: the swap works in a fight and changes no frame of the game's", function()
    local c, PE, Face = started()
    c:enterCombat()
    eq(c.env.InCombatLockdown(), true)
    local from = #c.calls
    for _, step in ipairs({ { true, false, LT, "LT" }, { false, true, RT, "RT" }, { true, true, BOTH, "LT+RT" }, { false, false, REST, "rest" } }) do
        c:pressTriggers(step[1], step[2])
        c:advance(0.1)
        checkState(c, Face, step[3], "in a fight, " .. step[4])
    end
    for i = from + 1, #c.calls do
        local name = c.calls[i].name
        check(not (name:match("^GamepadBar%.") and (name:match(":Set") or name:match(":Clear"))), "a game bar frame was changed in a fight: " .. name)
    end
    eq(#c.blocked, 0, "a blocked action")
    c:assertClean()
end)

test("face: without the active-bar callback the main bar shows (the nothing-held state)", function()
    local c, PE, Face = started({ setup = function(cl)
        rawset(cl.env.GamepadMainActionBarFrame.PageUnit, "RegisterActiveActionBarUpdatedCallback", nil)
    end })
    checkState(c, Face, REST, "no callback")
    c:assertClean()
end)

-- The triggers are followed with the game's own callback list, as up to 0.16.3 (device-proven
-- on 2026-11-24). 0.20.0 removed the other way 0.16.4 had added and never tried on a device
-- (a hook on PageUnit.SetActiveActionBar, picked by Start's third argument).
local function countRegister(cl, counter)
    local pageUnit = cl.env.GamepadMainActionBarFrame.PageUnit
    local real = rawget(pageUnit, "RegisterActiveActionBarUpdatedCallback")
    rawset(pageUnit, "RegisterActiveActionBarUpdatedCallback", function(...)
        counter.n = counter.n + 1
        return real(...)
    end)
end

local function activeHooks(c)
    local n = 0
    for _, call in ipairs(c:callsTo("hooksecurefunc")) do
        if call.args[1] == c.env.GamepadMainActionBarFrame.PageUnit and call.args[2] == "SetActiveActionBar" then n = n + 1 end
    end
    return n
end

local function startNote(c)
    local found
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: spell pictures: (on .*)$")
        if text then found = text end
    end
    return found
end

test("0.20.0 face: the triggers are followed with the game's callback, registered once; SetActiveActionBar is never hooked, whatever Start is given", function()
    local counter = { n = 0 }
    local c, PE, Face = new({ setup = function(cl) countRegister(cl, counter) end })
    PE:SetDebug(true)
    check(Face:Start() == true, "Start failed")
    eq(counter.n, 1)
    eq(activeHooks(c), 0)
    eq(startNote(c), "on (triggers followed with the game's callback)")
    c:pressTriggers(true, false)
    c:advance(0.1)
    checkState(c, Face, LT, "LT held")
    -- Stopped and started again with what 0.16.4 took as "use the hook": still the callback, still one.
    Face:Stop()
    check(Face:Start(nil, nil, true) == true, "second Start failed")
    eq(counter.n, 1, "registered twice")
    eq(activeHooks(c), 0, "SetActiveActionBar was hooked")
    c:pressTriggers(false, true)
    c:advance(0.1)
    checkState(c, Face, RT, "RT held")
    -- And a first Start given it.
    local counter2 = { n = 0 }
    local c2, PE2, Face2 = new({ setup = function(cl) countRegister(cl, counter2) end })
    check(Face2:Start(nil, nil, true) == true, "Start failed")
    eq(counter2.n, 1)
    eq(activeHooks(c2), 0)
    c:assertClean()
    c2:assertClean()
end)

test("face: GetActiveBar raising or missing: the main bar shows, no error", function()
    local c, PE, Face = started({ setup = function(cl) cl.world.activeBarError = true end })
    checkState(c, Face, REST, "raising")
    c:pressTriggers(true, false)
    c:advance(0.1)
    checkState(c, Face, REST, "raising, LT held")
    c:assertClean()
    local c2, PE2, Face2 = started({ setup = function(cl) rawset(cl.env.GamepadMainActionBarFrame.PageUnit, "GetActiveBar", nil) end })
    checkState(c2, Face2, REST, "missing")
    c2:assertClean()
end)

test("face: a page change re-reads every picture", function()
    local c, PE, Face = started()
    c.world.actions[101] = { texture = 9001, duration = 0, count = "" }
    c:setPage(2)
    eq(st(c, pic(Face, 1, 1).icon).texture, 135274, "not before the next frame")
    c:advance(0.1)
    eq(st(c, pic(Face, 1, 1).icon).texture, 9001)
    eq(pic(Face, 1, 2).empty, true, "slot 102 holds nothing")
    eq(onUpdates(c), 0)
end)

test("face: hidden while the game hides its bars (binding editor, Gamepad UI off)", function()
    local c, PE, Face = started()
    local holder = holderOf(c, Face)
    eq(holder:IsShown(), true)
    c.env.GamepadMainActionBarFrame:Hide()
    eq(holder:IsShown(), false)
    c.env.GamepadMainActionBarFrame:Show()
    eq(holder:IsShown(), true)
    c:assertClean()
end)

test("face: started while the game's bars are hidden, the pictures wait for them", function()
    local c, PE, Face = new({ setup = function(cl) cl.env.GamepadMainActionBarFrame:Hide() end })
    eq(Face:Start(), true)
    local holder = holderOf(c, Face)
    eq(holder:IsShown(), false)
    c.env.GamepadMainActionBarFrame:Show()
    eq(holder:IsShown(), true)
end)

test("face: something else setting an anchor's see-through while on gets 0 back; after Stop it stays", function()
    local c, PE, Face = started()
    local top = anchor(c, "TopCenteredAnchor")
    top:SetAlpha(1)
    eq(alphaOf(c, top), 0)
    Face:Stop()
    eq(alphaOf(c, top), 1)
    top:SetAlpha(0.7)
    eq(alphaOf(c, top), 0.7)
    c:assertClean()
end)

test("face: Stop puts the bars back, hides the pictures, drops the events, and the hooks go idle", function()
    local c, PE, Face = started()
    local hooks = hookCount(c)
    c:fire("SPELL_UPDATE_COOLDOWN") -- an update waiting
    Face:Stop()
    for _, key in ipairs(ANCHORS) do eq(alphaOf(c, anchor(c, key)), 1, key) end
    local holder = holderOf(c, Face)
    eq(holder:IsShown(), false)
    eq(onUpdates(c), 0, "the waiting update was dropped")
    for _, rec in ipairs(faceFrames(c)) do eq(next(rec.events), nil, "events left on a frame") end
    eq(Face:Status(), nil)
    -- Everything the hooks watch changes: nothing runs.
    local calls = #c.cdCalls
    c:setAction(1, { texture = 1, duration = 3, count = "2" })
    c.barButtons.TopCenteredAnchor[1].icon:SetVertexColor(0.4, 0.4, 0.4)
    c:spellAlert(c.barButtons.TopCenteredAnchor[1], true)
    c:pressTriggers(true, false)
    c:setPage(2)
    eq(onUpdates(c), 0)
    c:advance(1)
    eq(#c.cdCalls, calls)
    -- Started again: the same hooks (none added), the bars invisible again.
    eq(Face:Start(), true)
    eq(hookCount(c), hooks, "hooks are installed once")
    eq(alphaOf(c, anchor(c, "TopCenteredAnchor")), 0)
    eq(holder:IsShown(), true)
    c:assertClean()
end)

test("face: Stop in a fight puts the bars back at once", function()
    local c, PE, Face = started()
    c:enterCombat()
    Face:Stop()
    for _, key in ipairs(ANCHORS) do eq(alphaOf(c, anchor(c, key)), 1, key) end
    c:assertClean()
end)

test("face: Start twice keeps one set of pictures", function()
    local c, PE, Face = started()
    local frames, hooks = #faceFrames(c), hookCount(c)
    eq(Face:Start(), true)
    c:advance(0.1)
    eq(#faceFrames(c), frames)
    eq(hookCount(c), hooks)
end)

test("face: Start in a fight waits (the game's bars stay, no reason is kept)", function()
    local c, PE, Face = new()
    c:enterCombat()
    local ok, why = Face:Start()
    eq(ok, false)
    eq(why, "waiting for the fight to end")
    eq(Face:Status(), nil)
    eq(#faceFrames(c), 0)
    eq(alphaOf(c, anchor(c, "TopCenteredAnchor")), 1)
end)

---------------------------------------------------------------------------
-- When the face cannot work
---------------------------------------------------------------------------

local function refused(opts, reason, what)
    local c, PE, Face = new(opts)
    local ok, why = Face:Start()
    eq(ok, false, what)
    eq(why, reason, what)
    eq(Face:Status(), reason, what)
    for _, key in ipairs(ANCHORS) do
        local a = c.barParts[c.barParts[c.env.GamepadMainActionBarFrame].PageUnit or {}]
        if a and a[key] then eq(alphaOf(c, a[key]), 1, what .. ": " .. key .. " stays visible") end
    end
    c:assertClean(what)
    return c, PE, Face
end

test("face: not built when the bars, the buttons or the cooldown call are missing; the bars stay", function()
    refused({ setup = function(cl) cl.barParts[cl.env.GamepadMainActionBarFrame].PageUnit = nil end }, TEXT_NO_BARS, "no PageUnit")
    refused({ setup = function(cl)
        local bar = cl.env.GamepadMainActionBarFrame.PageUnit.RightCenteredAnchor.Bar
        rawset(bar, "GetActionButtonByIndex", function() return nil end)
    end }, TEXT_NO_BUTTONS, "no buttons")
    refused({ setup = function(cl) rawset(cl.env.C_ActionBar, "GetActionCooldownDuration", nil) end }, TEXT_NO_COOLDOWN, "no duration call")
    local c = refused({ setup = function(cl) cl.world.noCooldownFrames = true end }, TEXT_NO_COOLDOWN, "no Cooldown frames")
    -- Not tried again: the same reason, still no pictures showing.
    local Face = c.PE.FaceBars
    eq(select(2, Face:Start()), TEXT_NO_COOLDOWN)
    for _, rec in ipairs(faceFrames(c)) do
        -- (the one frame with no parent is the event frame, which draws nothing)
        check(rec.parent == nil or not rec.frame:IsVisible(), "a picture frame is showing")
    end
end)

test("face: the bars' own button list is used when GetActionButtonByIndex is missing", function()
    local c, PE, Face = started({ setup = function(cl)
        for _, key in ipairs(ANCHORS) do rawset(cl.env.GamepadMainActionBarFrame.PageUnit[key].Bar, "GetActionButtonByIndex", nil) end
    end })
    eq(pic(Face, 1, 1).button, c.barButtons.TopCenteredAnchor[1])
    c:assertClean()
end)

test("face: without CooldownFrameTemplate a plain Cooldown frame is used", function()
    local c, PE, Face = started({ setup = function(cl) cl.world.noCooldownTemplate = true end })
    eq(st(c, pic(Face, 1, 2).cd).cooldown.duration, 8)
    c:assertClean()
end)

test("face: Stop clears a not-built reason", function()
    local c, PE, Face = refused({ setup = function(cl) rawset(cl.env.C_ActionBar, "GetActionCooldownDuration", nil) end }, TEXT_NO_COOLDOWN, "no duration call")
    Face:Stop()
    eq(Face:Status(), nil)
end)

test("face: after 3 errors the pictures turn off, the bars come back, one chat line, Start refused", function()
    local c, PE, Face = started()
    rawset(pic(Face, 1, 1).icon, "SetVertexColor", function() error("broken picture") end)
    local real = c.barButtons.TopCenteredAnchor[1]
    for i = 1, 2 do
        real.icon:SetVertexColor(0.5, 0.5, 0.5)
        c:advance(0.1)
        eq(Face:Status(), nil, "still on after error " .. i)
        eq(alphaOf(c, anchor(c, "TopCenteredAnchor")), 0)
    end
    real.icon:SetVertexColor(0.5, 0.5, 0.5)
    c:advance(0.1)
    eq(Face:Status(), TEXT_ERROR)
    for _, key in ipairs(ANCHORS) do eq(alphaOf(c, anchor(c, key)), 1, key) end
    eq(holderOf(c, Face):IsShown(), false)
    local lines = 0
    for _, line in ipairs(T.chatLines(c)) do if line == CHAT_ERROR then lines = lines + 1 end end
    eq(lines, 1)
    local ok, why = Face:Start()
    eq({ ok, why }, { false, TEXT_ERROR })
    Face:Stop()
    eq(Face:Status(), TEXT_ERROR, "the reason stays until a reload")
    check(#PE.errors > 0 and PE.errors[1].module == "ctrlLayout", "the errors are in the log under Controller layout")
end)

---------------------------------------------------------------------------
-- A difficult game: each call missing, nil, raising, secret
---------------------------------------------------------------------------

test("face: cooldown calls that raise, return nil or are refused clear the sweep without an error", function()
    for _, case in ipairs({
        { what = "duration raises", set = function(w) w.durationFails = true end },
        { what = "duration nil", set = function(w) w.durationNil = true end },
        { what = "duration object refused", set = function(w) w.durationObjectRefused = true end },
    }) do
        local c, PE, Face = started()
        eq(shown(c, pic(Face, 1, 2).cd), true, case.what .. ": on cooldown first")
        case.set(c.world)
        c:fire("ACTIONBAR_UPDATE_COOLDOWN")
        c:advance(0.1)
        eq(shown(c, pic(Face, 1, 2).cd), false, case.what)
        eq(cdCalls(c, "SetCooldown"), 0, case.what)
        c:assertClean(case.what)
    end
end)

test("face: a secret or missing GetActionCooldown answer leaves the icon undarkened", function()
    local c, PE, Face = started({ setup = function(cl) cl.world.cooldownInfoSecret = true end })
    eq(shown(c, pic(Face, 1, 2).dim), false)
    eq(shown(c, pic(Face, 1, 2).cd), true, "the sweep still comes from the duration object")
    c:assertClean()
    local c2, PE2, Face2 = started({ setup = function(cl) rawset(cl.env.C_ActionBar, "GetActionCooldown", nil) end })
    eq(shown(c2, pic(Face2, 1, 2).dim), false)
    c2:assertClean()
end)

test("face: a secret colour shows white; a texture that cannot be read shows the empty picture", function()
    local c, PE, Face = started()
    local real = c.barButtons.TopCenteredAnchor[1]
    c.world.secrets[0.25] = true
    real.icon:SetVertexColor(0.25, 0.25, 0.25)
    c:advance(0.1)
    eq(st(c, pic(Face, 1, 1).icon).vertexColor, { 1, 1, 1, 1 })
    rawset(real.icon, "GetTexture", function() error("no texture now") end)
    real.icon:SetTexture(1234)
    c:advance(0.1)
    eq(pic(Face, 1, 1).empty, true)
    c:assertClean()
end)

test("face: a secret texture is passed on as it is", function()
    local c, PE, Face = started()
    local secret = 424242
    c.world.secrets[secret] = true
    c.barButtons.TopCenteredAnchor[1].icon:SetTexture(secret)
    c:advance(0.1)
    eq(st(c, pic(Face, 1, 1).icon).texture, secret)
    eq(pic(Face, 1, 1).empty, false)
    c:assertClean()
end)

test("face: GetChecked secret, raising or missing: not checked", function()
    local c, PE, Face = started()
    local real = c.barButtons.TopCenteredAnchor[1]
    local secret = {}
    c.world.secrets[secret] = true
    for _, fn in ipairs({ function() return secret end, function() error("no") end }) do
        rawset(real, "GetChecked", fn)
        c:fire("ACTIONBAR_UPDATE_STATE")
        c:advance(0.1)
        eq(shown(c, pic(Face, 1, 1).checked), false)
    end
    c:assertClean()
end)

test("face: the alert manager missing or raising: no glow, no error", function()
    local c, PE, Face = started({ setup = function(cl) rawset(cl.env, "ActionButtonSpellAlertManager", nil) end })
    eq(shown(c, pic(Face, 1, 1).glow), false)
    c:assertClean()
    local c2, PE2, Face2 = started()
    rawset(c2.env.ActionButtonSpellAlertManager, "HasAlert", function() error("no") end)
    c2:spellAlert(c2.barButtons.TopCenteredAnchor[1], true)
    c2:advance(0.1)
    eq(shown(c2, pic(Face2, 1, 1).glow), false)
    c2:assertClean()
end)

test("face: SetCurrentPage missing: it still starts", function()
    local c, PE, Face = started({ setup = function(cl) rawset(cl.env.GamepadMainActionBarFrame.PageUnit, "SetCurrentPage", nil) end })
    eq(Face:Status(), nil)
    c:assertClean()
end)

test("face: the possess bar's pet buttons (no action slot, no UpdateAction) show without a cooldown", function()
    local c, PE, Face = started()
    c:showOverrideBar("possessBar", "TopCenteredAnchor")
    c:advance(0.1)
    local possess = c.actionBars.possessBar
    eq(pic(Face, 1, 1).button, possess:GetActionButtonByIndex(1))
    eq(pic(Face, 1, 1).empty, true)
    eq(shown(c, pic(Face, 1, 1).cd), false)
    c:assertClean()
end)

test("face: the contract's numbers come from PE.LayoutPlan when it has them", function()
    local c, PE, Face = new()
    local plan = PE.LayoutPlan
    rawset(plan, "FACE", { button = 20, dx = 25, dy = 15 })
    rawset(plan, "FaceSpots", function() return {
        inner = { left = { x = -100, y = 50 }, right = { x = 100, y = 50 } },
        outer = { left = { x = -200, y = 50 }, right = { x = 200, y = 50 } },
    } end)
    rawset(plan, "FaceStates", function() return {
        rest = { { group = "rt", half = "face", spot = "outerLeft", quiet = true } },
        lt = {}, rt = {}, both = {},
    } end)
    eq(Face:Start(), true)
    local _, _, _, x, y = pic(Face, 1, 1).frame:GetPoint(1)
    eq({ x, y }, { -25, 0 })
    near(pic(Face, 1, 1).frame:GetWidth(), 20)
    local f = half(Face, 3, 2)
    eq(f:IsShown(), true)
    local _, _, _, hx, hy = f:GetPoint(1)
    eq({ hx, hy }, { -200, 50 })
    near(alphaOf(c, f), 0.3)
    eq(half(Face, 1, 1):IsShown(), false)
    c:assertClean()
end)

test("face: an unusable FaceStates or FaceSpots answer falls back to the built-in copies", function()
    for _, case in ipairs({
        { what = "states missing", set = function(plan) rawset(plan, "FaceStates", nil) end },
        { what = "states with an unknown spot", set = function(plan) rawset(plan, "FaceStates", function()
            return { rest = { { group = "main", half = "dpad", spot = "middle" } }, lt = {}, rt = {}, both = {} } end) end },
        { what = "states raising", set = function(plan) rawset(plan, "FaceStates", function() error("no") end) end },
        { what = "spots with the old 0.13.0 shape", set = function(plan) rawset(plan, "FaceSpots", function()
            return { main = { dpad = { x = -199, y = 39 }, face = { x = 199, y = 39 } } } end) end },
    }) do
        local c, PE, Face = new()
        case.set(PE.LayoutPlan)
        eq(Face:Start(), true, case.what)
        checkState(c, Face, REST, case.what)
        c:pressTriggers(false, true)
        c:advance(0.1)
        checkState(c, Face, RT, case.what .. ", RT")
        c:assertClean(case.what)
    end
end)

---------------------------------------------------------------------------
-- Taps between the pictures (the frames under them)
---------------------------------------------------------------------------

-- A frame's rectangle { left, bottom, right, top } from the screen's bottom centre;
-- the frames under the pictures are set by their BOTTOMLEFT on UIParent's BOTTOM.
local function rectOf(f)
    local point, rel, relPoint, x, y = f:GetPoint(1)
    check(point == "BOTTOMLEFT" and relPoint == "BOTTOM", "placed by BOTTOMLEFT on BOTTOM, got " .. tostring(point) .. " " .. tostring(relPoint))
    return { x, y, x + f:GetWidth(), y + f:GetHeight() }
end

local function inside(inner, outer)
    local e = 1e-6
    return inner[1] >= outer[1] - e and inner[2] >= outer[2] - e and inner[3] <= outer[3] + e and inner[4] <= outer[4] + e
end

local function overlaps(a, b)
    return math.min(a[3], b[3]) - math.max(a[1], b[1]) > 1e-6 and math.min(a[4], b[4]) - math.max(a[2], b[2]) > 1e-6
end

-- Every rectangle of the game's that takes a tap under the face, worked out from
-- Blizzard's numbers rather than ours. 0.26.0: "Spell wheels inside the screen" (b23Wheels) is
-- built in, so the real bars stand at 100 up, x -170 (main, LT) and +170 (RT, LT+RT), at bar
-- scale k = 0.6 * Spell panel size: each bar (208 by 68, enableMouse,
-- Blizzard_GamepadActionBars/ActionBarTemplates.xml:606-699; ActionBarStyles.lua:172) and its
-- eight buttons where the collapsed style puts them (ActionBarStyles.lua:158-195: the d-pad group
-- square, 32; the face group round, 30). A pressed button sits 2 lower (ActionBarStyles.lua:11-12,
-- 140-143: anchor y round(-4 * 0.5), size -4); it is counted at its full size there too.
local function realTapRects(k)
    k = k or 0.6
    local out = {}
    local buttons = {
        { -92, 0, 32 }, { -58, 17, 32 }, { -24, 0, 32 }, { -58, -17, 32 },
        { 25, 0, 30 }, { 55, 18, 30 }, { 85, 0, 30 }, { 55, -18, 30 },
    }
    for _, bar in ipairs({ { "main and LT", -170 }, { "RT and LT+RT", 170 } }) do
        local cx, cy = bar[2], 100
        out[#out + 1] = { name = bar[1] .. " bar", r = { cx - 104 * k, cy - 34 * k, cx + 104 * k, cy + 34 * k } }
        for i, b in ipairs(buttons) do
            local x, y, h = cx + b[1] * k, cy + b[2] * k, b[3] / 2 * k
            out[#out + 1] = { name = bar[1] .. " button " .. i, r = { x - h, y - h, x + h, y + h } }
            local py = y - 2 * k
            out[#out + 1] = { name = bar[1] .. " button " .. i .. " pressed", r = { x - h, py - h, x + h, py + h } }
        end
    end
    return out
end

-- The pieces the frames under the pictures must leave alone: the map, the two
-- sub-menu buttons (138 either side, 188 up, about 19 round), the outer diamonds (249 to 383
-- either side, 1 to 99 up since 0.20.0: their pictures take a tap themselves) and the player
-- and target frames (from 395 either side outwards).
-- The LB / RB targeting pictures are no longer among them: 0.20.0's built-in arrangement has
-- them in beside the map (84 to 120 either side, 99 to 131 up), level with the panels' top,
-- and the 4 unit margin over a panel lies under the lower edge of its side's picture: 21 by 4
-- (TOUCHED). The frame draws nothing and the picture takes no tap. The frames over the real
-- bars (3 and 4) reach further under them; DRAWN_ONLY are the other pieces that take no tap and
-- that those two frames may touch at their edge (the cast bar and the druid mana bar, under the
-- big bars: SlimBars.lua's frames do not take the mouse). 0.30.8 (§2): and the zzz's room above 100%,
-- whose bottom may come down to the real bars' top (Plan.StatusSpots), into the frame's margin of 4
-- over them (the swords and the zzz take no tap either).
local TOUCHED = { ["LB targeting picture"] = 1, ["RB targeting picture"] = 2 } -- [name] = the side whose frame reaches it
local DRAWN_ONLY = { ["LB targeting picture"] = true, ["RB targeting picture"] = true, ["cast bar"] = true, ["druid mana"] = true,
    ["resting mark"] = true }
local KEEP_CLEAR = {
    { name = "LB+LT button", r = { -138 - 19, 188 - 19, -138 + 19, 188 + 19 } },
    { name = "RB+RT button", r = { 138 - 19, 188 - 19, 138 + 19, 188 + 19 } },
    { name = "LB targeting picture", r = { -120, 99, -84, 131 } },
    { name = "RB targeting picture", r = { 84, 99, 120, 131 } },
    { name = "outer left diamond", r = { -383, 1, -249, 99 } },
    { name = "outer right diamond", r = { 249, 1, 383, 99 } },
    { name = "player frame", r = { -395 - 232, 56, -395, 156 } },
    { name = "target frame", r = { 395, 56, 395 + 232, 156 } },
}

-- Today's four frames under the pictures (0.23.0 wheels row, built in): [1] and [2] each inner
-- panel, [3] and [4] each side's real bars. size: the Spell panel size (100 when nil).
local function checkBacking(c, PE, Face, what, size)
    size = size or 100
    eq(#Face.backing, 4, what .. ": four frames, two per side")
    local holder = holderOf(c, Face)
    local lowestPicture = math.huge
    for g = 1, 4 do
        for h = 1, 2 do lowestPicture = math.min(lowestPicture, half(Face, g, h):GetFrameLevel()) end
        for n = 1, 8 do lowestPicture = math.min(lowestPicture, pic(Face, g, n).frame:GetFrameLevel()) end
    end
    local rects = {}
    for i, f in ipairs(Face.backing) do
        local rec = st(c, f)
        eq(rec.parent, holder, what .. ": in the holder")
        eq(rec.mouse, true, what .. ": takes a tap")
        eq(f:GetFrameStrata(), "MEDIUM", what .. ": the pictures' strata")
        check(f:GetFrameLevel() < lowestPicture, what .. ": under the pictures")
        eq(#rec.regions, 0, what .. ": draws nothing")
        for name in pairs(rec.scripts) do error(what .. ": the frame under the pictures has a " .. name .. " script") end
        check(f:IsVisible(), what .. ": shown with the pictures")
        rects[i] = rectOf(f)
    end
    -- Every real bar and button, whole, pressed or not, lies under one frame of ours.
    local tapped = 0
    for _, t in ipairs(realTapRects(0.6 * size / 100)) do
        local under = false
        for _, r in ipairs(rects) do if inside(t.r, r) then under = true end end
        check(under, what .. ": " .. t.name .. " is not under a frame of ours that takes a tap")
        tapped = tapped + 1
    end
    check(tapped == 2 * (1 + 16), what .. ": the game's bars and buttons were checked")
    local clear = {}
    if size == 100 then for _, k in ipairs(KEEP_CLEAR) do clear[#clear + 1] = k end end
    for name, r in pairs(PE.LayoutPlan.Rects(size)) do
        if name ~= "inner left diamond" and name ~= "inner right diamond" then clear[#clear + 1] = { name = name, r = r } end
    end
    local compared = 0
    for i, r in ipairs(rects) do
        for _, k in ipairs(clear) do
            compared = compared + 1
            if i <= 2 and size == 100 and TOUCHED[k.name] == i then
                local w = math.min(r[3], k.r[3]) - math.max(r[1], k.r[1])
                local h = math.min(r[4], k.r[4]) - math.max(r[2], k.r[2])
                near(w, 21, what .. ": the frame on side " .. i .. " under the " .. k.name .. ", width")
                near(h, 4, what .. ": the frame on side " .. i .. " under the " .. k.name .. ", height")
            elseif i > 2 and k.name:find("^outer .* diamond$") then
                -- At 80% the game's d-pad left button reaches the outer diamond's inner edge
                -- (-170 - 108 * 0.48 = -221.8, the diamond from -222.2): the 4 margin round it may
                -- lie under that diamond's pictures (they take their own taps), never more.
                local w = math.min(r[3], k.r[3]) - math.max(r[1], k.r[1])
                check(not overlaps(r, k.r) or w <= 4 + 1e-6, what .. ": frame " .. i .. " reaches " .. w .. " into the " .. k.name)
            elseif not (DRAWN_ONLY[k.name] and (i > 2 or size ~= 100)) then
                check(not overlaps(r, k.r), what .. ": frame " .. i .. " covers the " .. k.name)
            end
        end
    end
    check(compared > 4 * #KEEP_CLEAR, what .. ": the pieces to keep clear were compared")
    return rects
end

test("face: a tap between the pictures never reaches a hidden button; the frames under them clear the map, sub-menus, outer diamonds and unit frames", function()
    local c, PE, Face = started()
    local rects = checkBacking(c, PE, Face, "with the layout's numbers")
    -- The inner diamond (with the main and LT bars under it), 4 more each way; the right side its mirror.
    -- (0.20.0: 16 lower than until 0.19.0, with the panels: -3 to 103, was 13 to 119.)
    for i, want in ipairs({ -241, -3, -99, 103 }) do near(rects[1][i], want, "left " .. i) end
    for i, want in ipairs({ 99, -3, 241, 103 }) do near(rects[2][i], want, "right " .. i) end
    -- The frames under the pictures stay put whatever trigger is held.
    for _, held in ipairs({ { true, false }, { false, true }, { true, true } }) do
        c:pressTriggers(held[1], held[2])
        c:advance(0.1)
        for side = 1, 2 do for i = 1, 4 do near(rectOf(Face.backing[side])[i], rects[side][i], "held " .. side .. "/" .. i) end end
    end
    c:assertClean()
    -- Without ControllerLayout's numbers the fallback gives the same frames and states.
    local c2, PE2, Face2 = new()
    rawset(PE2.LayoutPlan, "RealBarRects", nil)
    rawset(PE2.LayoutPlan, "FaceSpots", nil)
    rawset(PE2.LayoutPlan, "FaceStates", nil)
    rawset(PE2.LayoutPlan, "FACE", nil)
    eq(Face2:Start(), true)
    local rects2 = checkBacking(c2, PE2, Face2, "with the fallback numbers")
    for side = 1, 2 do for i = 1, 4 do near(rects2[side][i], rects[side][i], "fallback " .. side .. "/" .. i) end end
    checkState(c2, Face2, REST, "fallback rest")
    c2:pressTriggers(true, false)
    c2:advance(0.1)
    checkState(c2, Face2, LT, "fallback LT")
    for _, n in ipairs({ 1, 8 }) do near(pic(Face2, 1, n).frame:GetWidth(), 42, "fallback picture size") end
    c2:assertClean()
end)

test("face: the frames under the pictures hide with them", function()
    local c, PE, Face = started()
    c.env.GamepadMainActionBarFrame:Hide()
    for _, f in ipairs(Face.backing) do eq(f:IsVisible(), false) end
    c.env.GamepadMainActionBarFrame:Show()
    for _, f in ipairs(Face.backing) do eq(f:IsVisible(), true) end
    Face:Stop()
    for _, f in ipairs(Face.backing) do eq(f:IsVisible(), false) end
end)

---------------------------------------------------------------------------
-- Cooldown looks
---------------------------------------------------------------------------

test("face: our cooldowns draw no star flash and no edge, as the game's buttons", function()
    for _, opts in ipairs({ {}, { setup = function(cl) cl.world.noCooldownTemplate = true end } }) do
        local c, PE, Face = started(opts)
        for g = 1, 4 do
            for n = 1, 8 do
                local rec = st(c, pic(Face, g, n).cd)
                eq(rec.drawBling, false, "star flash on " .. g .. "/" .. n)
                eq(rec.drawEdge, false, "edge on " .. g .. "/" .. n)
            end
        end
        c:assertClean()
    end
end)

-- Counts C_ActionBar.GetActionCooldown calls; returns a function giving the count so far.
local function countCooldownReads(c)
    local api = c.env.C_ActionBar
    local orig = rawget(api, "GetActionCooldown")
    local n = 0
    rawset(api, "GetActionCooldown", function(...) n = n + 1 return orig(...) end)
    return function() return n end
end

test("face: the darkening is read inside SPELL_UPDATE_COOLDOWN; the next frame only shows it", function()
    local c, PE, Face = started()
    local p1 = pic(Face, 1, 1)
    local reads = countCooldownReads(c)
    eq(shown(c, p1.dim), false)
    -- ACTIONBAR_UPDATE_COOLDOWN: the sweep again, the darkening not read.
    c.world.actions[1].duration = 5
    c:fire("ACTIONBAR_UPDATE_COOLDOWN")
    c:advance(0.1)
    eq(st(c, p1.cd).cooldown.duration, 5, "the sweep follows")
    eq(shown(c, p1.dim), false, "not read outside SPELL_UPDATE_COOLDOWN")
    eq(reads(), 0, "no GetActionCooldown on a flush outside the event")
    -- SPELL_UPDATE_COOLDOWN: read at once, in the handler.
    c:fire("SPELL_UPDATE_COOLDOWN")
    local inEvent = reads()
    check(inEvent > 0, "GetActionCooldown not read in the event")
    -- What the game says after the event does not count: the frame shows what was read.
    c.world.actions[1].duration = 0
    c:advance(0.1)
    eq(reads(), inEvent, "the flush only shows what was read")
    eq(shown(c, p1.dim), true)
    -- The global cooldown alone: the sweep runs, no darkening.
    c.world.actions[1].duration, c.world.actions[1].gcd = 1.5, true
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    eq(shown(c, p1.cd), true)
    eq(shown(c, p1.dim), false, "the global cooldown alone does not darken")
    c:assertClean()
end)

test("face: the darkening ends when our cooldown frame says the cooldown is done, not at the next cast", function()
    local c, PE, Face = started()
    local p2 = pic(Face, 1, 2)
    eq(shown(c, p2.dim), true, "slot 2 is on cooldown (8 s)")
    -- The cooldown runs out: no SPELL_UPDATE_COOLDOWN comes (that fires when one starts).
    c.world.actions[2].duration = 0
    c._runScript(p2.cd, "OnCooldownDone")
    eq(shown(c, p2.dim), true, "not before the next frame")
    eq(onUpdates(c), 1, "one OnUpdate waiting")
    c:advance(0.1)
    eq(shown(c, p2.dim), false, "still dark after its cooldown ended")
    eq(onUpdates(c), 0)
    -- While stopped it does nothing.
    Face:Stop()
    c._runScript(p2.cd, "OnCooldownDone")
    eq(onUpdates(c), 0, "an OnUpdate while stopped")
    c:assertClean()
end)

test("face: a slot whose icon turns into another spell reads that spell's cooldown again", function()
    local c, PE, Face = started()
    local p1 = pic(Face, 1, 1)
    eq(shown(c, p1.dim), false)
    local before = cdCalls(c, "SetCooldownFromDurationObject")
    -- The game puts another spell in slot 1 (on cooldown) and only changes the icon.
    c.world.actions[1].duration, c.world.actions[1].texture = 6, 999
    c.barButtons.TopCenteredAnchor[1].icon:SetTexture(999)
    c:advance(0.1)
    eq(st(c, p1.icon).texture, 999)
    check(cdCalls(c, "SetCooldownFromDurationObject") > before, "the sweep was not read again")
    eq(st(c, p1.cd).cooldown.duration, 6)
    eq(shown(c, p1.dim), true, "the new spell's cooldown not read")
    -- The same icon again (a colour change): nothing read.
    local calls = cdCalls(c, "SetCooldownFromDurationObject")
    c.barButtons.TopCenteredAnchor[1].icon:SetVertexColor(0.5, 0.5, 0.5)
    c:advance(0.1)
    eq(cdCalls(c, "SetCooldownFromDurationObject"), calls, "a colour change read the cooldown")
    c:assertClean()
end)

test("face: a secret or missing isActive / isOnGCD reads as not darkened", function()
    local c, PE, Face = started()
    local secret = {}
    c.world.secrets[secret] = true
    local api = c.env.C_ActionBar
    for _, case in ipairs({
        { what = "isActive secret", info = { isActive = secret, isOnGCD = false } },
        { what = "isActive missing", info = { isOnGCD = false } },
        { what = "raises", raise = true },
    }) do
        rawset(api, "GetActionCooldown", function()
            if case.raise then error("no") end
            return case.info
        end)
        c:fire("SPELL_UPDATE_COOLDOWN")
        c:advance(0.1)
        eq(shown(c, pic(Face, 1, 2).dim), false, case.what)
    end
    -- isOnGCD secret: only isActive counts.
    rawset(api, "GetActionCooldown", function() return { isActive = true, isOnGCD = secret } end)
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    eq(shown(c, pic(Face, 1, 2).dim), true, "isOnGCD secret")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Only the part that changed is copied
---------------------------------------------------------------------------

-- Counts calls to a method of a Blizzard region or frame (wrapped in place).
local function counter(obj, name)
    local orig = obj[name]
    local n = 0
    rawset(obj, name, function(...) n = n + 1 return orig(...) end)
    return function() return n end
end

local function watchButton(b)
    return {
        checked = counter(b, "GetChecked"),
        icon = counter(b.icon, "GetTexture"),
        count = counter(b.Count, "GetText"),
        range = counter(b.RangeIndicator, "IsShown"),
    }
end

local function counts(w)
    return { checked = w.checked(), icon = w.icon(), count = w.count(), range = w.range() }
end

test("face: UpdateState on a button reads only its checked state", function()
    local c, PE, Face = started()
    local b1, b2 = c.barButtons.TopCenteredAnchor[1], c.barButtons.TopCenteredAnchor[2]
    local w1, w2 = watchButton(b1), watchButton(b2)
    local cd = #c.cdCalls
    b1:UpdateState()
    c:advance(0.1)
    eq(counts(w1), { checked = 1, icon = 0, count = 0, range = 0 })
    eq(counts(w2), { checked = 0, icon = 0, count = 0, range = 0 })
    eq(#c.cdCalls, cd, "no cooldown work")
    c:assertClean()
end)

test("face: a real icon's colour re-copies only that icon; the count and range dot alone likewise", function()
    local c, PE, Face = started()
    local b1, b2 = c.barButtons.TopCenteredAnchor[1], c.barButtons.TopCenteredAnchor[2]
    local w1, w2 = watchButton(b1), watchButton(b2)
    local p1 = pic(Face, 1, 1)
    local setTexture = counter(p1.icon, "SetTexture")
    local cd = #c.cdCalls
    b1.icon:SetVertexColor(0.5, 0.5, 1)
    c:advance(0.1)
    eq(counts(w1), { checked = 0, icon = 1, count = 0, range = 0 })
    eq(counts(w2), { checked = 0, icon = 0, count = 0, range = 0 })
    eq(st(c, p1.icon).vertexColor, { 0.5, 0.5, 1, 1 })
    eq(setTexture(), 0, "the texture is the same: not set again")
    eq(#c.cdCalls, cd, "no cooldown work")
    -- A new texture is set once.
    b1.icon:SetTexture(31337)
    c:advance(0.1)
    eq(setTexture(), 1)
    eq(st(c, p1.icon).texture, 31337)
    -- The count text alone.
    b1.Count:SetText("3")
    c:advance(0.1)
    eq(counts(w1), { checked = 0, icon = 2, count = 1, range = 0 })
    eq(p1.count:GetText(), "3")
    -- The range dot alone.
    c:setRange(b1, true, false)
    c:advance(0.1)
    local after = counts(w1)
    eq({ after.checked, after.icon, after.count }, { 0, 2, 1 })
    check(after.range > 0, "the range dot was not read")
    eq(shown(c, p1.range), true)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- While the game hides its bars
---------------------------------------------------------------------------

test("face: while the game hides its bars nothing is drawn; all is drawn again when they come back", function()
    local c, PE, Face = started()
    local root = c.env.GamepadMainActionBarFrame
    local p1, p2 = pic(Face, 1, 1), pic(Face, 1, 2)
    root:Hide()
    local reads = countCooldownReads(c)
    local cd = #c.cdCalls
    c:setAction(1, { texture = 5555, duration = 4, count = "" })
    c.world.actions[2].duration = 0
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:fire("ACTIONBAR_UPDATE_STATE")
    c:pressTriggers(true, false)
    eq(onUpdates(c), 0, "nothing waits for a frame while hidden")
    c:advance(0.5)
    eq(st(c, p1.icon).texture, 135274, "not drawn while hidden")
    eq(#c.cdCalls, cd, "no cooldown work while hidden")
    eq(reads(), 0, "the darkening is not read while hidden")
    root:Show()
    eq(st(c, p1.icon).texture, 5555, "drawn at once when the bars come back")
    checkState(c, Face, LT, "LT active")
    eq(onUpdates(c), 0)
    -- 0.26.0: the main bar's d-pad half is out of view with LT held: its sweep and darkening
    -- wait for it to show, then are copied in the same update.
    eq(#c.cdCalls, cd, "no cooldown work for the hidden half")
    c:pressTriggers(false, false)
    c:advance(0.1)
    eq(st(c, p1.cd).cooldown.duration, 4)
    eq(shown(c, p1.dim), true)
    eq(shown(c, p2.dim), false)
    eq(onUpdates(c), 0)
    c:assertClean()
end)

test("face: started while the whole interface is hidden, the pictures wait for it (IsVisible)", function()
    local c, PE, Face = new()
    c.UIParent:Hide()
    eq(Face:Start(), true)
    local holder = holderOf(c, Face)
    eq(holder:IsShown(), false)
    c.UIParent:Show()
    eq(holder:IsShown(), true)
    eq(st(c, pic(Face, 1, 1).icon).texture, 135274)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.15.0: Spell panel size (spec 2026-11-24-controller-layout-0.15.0-panel-size.md):
-- built at the size the first Start is given
---------------------------------------------------------------------------

test("face: built at the Spell panel size given; every half scaled and on its spot, the frames under them to match", function()
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        local c, PE = new()
        local Face = PE.FaceBars
        local ok, why = Face:Start(nil, size)
        check(ok == true, "Start failed: " .. tostring(why))
        local s, what = size / 100, size .. "%"
        local spots = PE.LayoutPlan.FaceSpots(size)
        local want = { innerLeft = spots.inner.left, outerLeft = spots.outer.left, innerRight = spots.inner.right, outerRight = spots.outer.right }
        local function at(f, spot, label)
            near(f:GetScale(), s, label .. " scale")
            local _, _, _, x, y = f:GetPoint(1)
            near(x * s, want[spot].x, label .. " x")
            near(y * s, want[spot].y, label .. " y")
        end
        -- Every picture is made at 42 in its half, so on screen it is 42 times the size.
        near(pic(Face, 1, 1).frame:GetWidth(), 42, what .. " picture")
        at(half(Face, 1, 1), "innerLeft", what .. " rest d-pad")
        at(half(Face, 1, 2), "innerRight", what .. " rest face")
        c:pressTriggers(true, false)
        c:advance(0.1)
        at(half(Face, 2, 1), "outerLeft", what .. " LT d-pad")
        at(half(Face, 2, 2), "innerLeft", what .. " LT face")
        c:pressTriggers(false, true)
        c:advance(0.1)
        at(half(Face, 3, 2), "outerRight", what .. " RT face")
        c:pressTriggers(false, false)
        c:advance(0.1)
        -- The frames under the pictures: each side's inner diamond plus 4 (cut at 112: 0.15.0's
        -- guard of 128, 16 lower with the panels), and each side's real bars under a frame of
        -- their own, clear of everything else (checkBacking).
        local real = PE.LayoutPlan.RealBarRects(size)
        local rects = PE.LayoutPlan.Rects(size)
        local frames = checkBacking(c, PE, Face, what, size)
        for side = 1, 2 do
            local r = frames[side]
            local d = rects[side == 1 and "inner left diamond" or "inner right diamond"]
            near(r[2], d[2] - 4, what .. " backing bottom")
            near(r[4], math.min(d[4] + 4, 112), what .. " backing top")
            near(side == 1 and r[1] or r[3], side == 1 and d[1] - 4 or d[3] + 4, what .. " backing outer edge")
            for _, bar in ipairs(side == 1 and { "main", "lt" } or { "rt", "both" }) do
                check(inside(real[bar], frames[side + 2]), what .. ": the " .. bar .. " bar is not under its side's bar frame")
            end
        end
        c:assertClean()
    end
    -- A size that is not one of the five builds at 100%.
    local c, PE, Face = new()
    eq(Face:Start(nil, 85), true)
    near(half(Face, 1, 1):GetScale(), 1, "unknown size")
    checkState(c, Face, REST, "unknown size")
    -- Only the first Start builds: a later one with another size changes nothing.
    Face:Stop()
    eq(Face:Start(nil, 120), true)
    near(half(Face, 1, 1):GetScale(), 1, "built once")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.16.4 (spec 2026-11-24-0.16.4-cleanup.md, 2 to 4)
---------------------------------------------------------------------------

local RIM, FACE_GREY, BLACK = { 0.55, 0.55, 0.60, 1 }, { 0.30, 0.30, 0.33, 1 }, { 0, 0, 0, 0.75 }

test("0.16.4 face: a special icon sits on a grey button face with a rim; a spell keeps the black backing, an empty slot the faint one", function()
    local c, PE, Face = started()
    -- Inspect (Y): a glyph on a see-through ground, the one that read as a black square.
    for n = 5, 8 do
        local p = pic(Face, 1, n)
        eq(p.special, true, "picture " .. n)
        eq(shown(c, p.face), true, "picture " .. n .. " has no button face")
        eq(st(c, p.face).color, FACE_GREY)
        eq(st(c, p.back).color, RIM)
    end
    eq(st(c, pic(Face, 1, 6).icon).atlas, "crosshair_unableinspect_32", "the game's own glyph is kept")
    -- The face is at the icon's place, under it.
    local face = st(c, pic(Face, 1, 6).face)
    eq(face.points[1].rel, pic(Face, 1, 6).icon)
    -- A spell picture and an empty one are as before.
    local spell, empty = pic(Face, 1, 1), pic(Face, 1, 3)
    eq(shown(c, spell.face), false)
    eq(st(c, spell.back).color, BLACK)
    eq(empty.empty, true)
    eq(shown(c, empty.face), false)
    eq(st(c, empty.back).color, { 1, 1, 1, 0.12 })
    -- The game hides a special icon (no target of target): the face goes with it.
    c.barButtons.TopCenteredAnchor[6].SpecialActionIcon:Hide()
    c:advance(0.1)
    eq(pic(Face, 1, 6).empty, true)
    eq(shown(c, pic(Face, 1, 6).face), false)
    c:assertClean()
end)

-- A targeting bar's button the way the game sets one up for a unit (Shared.lua:95-119).
local function targetButton(c, bar, n, unit, has)
    local b = bar:GetActionButtonByIndex(n)
    c._state(b).attributes = { type = "target", unit = unit }
    local icon = b.SpecialActionIcon
    if has then
        c.env.SetPortraitTexture(icon, unit)
        icon:Show()
    else
        icon:Hide()
    end
    return b
end

local function portraitCalls(c, texture)
    local n = 0
    for _, call in ipairs(c:callsTo("SetPortraitTexture")) do
        if call.args[1] == texture then n = n + 1 end
    end
    return n
end

test("0.16.4 face: a button that targets a unit gets that unit's portrait drawn on our own texture; with no such unit the square is empty, as the game's is", function()
    local c, PE, Face = started({ setup = function(cl) cl:addTargetingBars() end })
    local hostile = c.actionBars.hostileTargetingBar
    targetButton(c, hostile, 7, "targettarget", false) -- B: no target of target
    c:showOverrideBar("hostileTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    local b = pic(Face, 1, 7)
    eq(b.button, hostile:GetActionButtonByIndex(7))
    eq(b.empty, true, "the game shows no picture there (Shared.lua:95-105), and neither do we")
    eq(portraitCalls(c, b.icon), 0)
    -- A target of target appears: the game draws its portrait and shows the icon.
    targetButton(c, hostile, 7, "targettarget", true)
    c:advance(0.1)
    eq(b.empty, false)
    eq(st(c, b.icon).portrait, "targettarget")
    eq(portraitCalls(c, b.icon), 1)
    eq(shown(c, b.face), true)
    eq(st(c, b.icon).texCoord, { 0, 1, 0, 1 })
    -- Nothing was written on the game's button or icon.
    c:assertClean()
end)

test("0.16.4 face: when the portrait cannot be drawn the icon is copied as before", function()
    local c, PE, Face = started({ setup = function(cl) cl:addTargetingBars() end })
    local friendly = c.actionBars.friendlyTargetingBar
    c.world.portraitError = false
    targetButton(c, friendly, 8, "player", true) -- A: yourself
    c.world.portraitError = true
    c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    local a = pic(Face, 1, 8)
    eq(a.empty, false)
    eq(st(c, a.icon).portrait, nil)
    eq(st(c, a.icon).texture, "Portrait:player", "the copy of what the game's icon holds")
    -- A button with no unit (the raid mark on Y) is never given a portrait.
    c.world.portraitError = false
    local y = friendly:GetActionButtonByIndex(6)
    y.SpecialActionIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    y.SpecialActionIcon:Show()
    c:advance(0.1)
    eq(st(c, pic(Face, 1, 6).icon).texture, "Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    eq(portraitCalls(c, pic(Face, 1, 6).icon), 0)
    c:assertClean()
end)

local function drawnLines(c, what)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: spell pictures: (" .. what .. ": .*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

-- 0.31.0 (§7): the "group follows" lines (one per group and per kind of bar, each once a session).
local function groupLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: spell pictures: (%a+ group follows .*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

test("0.31.0 face: a group's follows line is written once per kind of bar, not on a repeated bar swap", function()
    local c, PE, Face = new({ setup = function(cl) cl:addTargetingBars() end })
    PE:SetDebug(true)
    check(Face:Start() == true, "Start failed")
    c:advance(0.1)
    local function of(lines, text)
        local n = 0
        for _, line in ipairs(lines) do if line == text then n = n + 1 end end
        return n
    end
    eq(of(groupLines(c), "main group follows its own bar"), 1, "the first line")
    eq(of(groupLines(c), "main group follows another bar"), 0)
    c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    eq(of(groupLines(c), "main group follows another bar"), 1, "the real change")
    local n = #groupLines(c)
    for _ = 1, 5 do
        c:hideOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
        c:advance(0.1)
        c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
        c:advance(0.1)
    end
    eq(#groupLines(c), n, "a line on a repeated bar swap")
    -- Switched off and on: the memories start again, and the next swap is written.
    PE:SetDebug(false)
    PE:SetDebug(true)
    c:hideOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    eq(of(groupLines(c), "main group follows its own bar"), 2, "the line again after the log was switched off and on")
    -- With the log off nothing is asked and nothing is written.
    PE:SetDebug(false)
    c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    c:assertClean()
end)

test("0.16.4 face: the debug log says which state, active bar and halves were drawn, once per change", function()
    local c, PE, Face = new({ setup = function(cl) cl:addTargetingBars() end })
    PE:SetDebug(true)
    check(Face:Start() == true, "Start failed")
    c:advance(0.1)
    -- At rest: the main bar's two halves; slots 1 and 2 hold spells, the four face buttons their special icons.
    eq(drawnLines(c, "drawn"), { "drawn: state=rest active=topBar; main dpad@innerLeft 2/4, main face@innerRight 4/4" })
    eq(drawnLines(c, "follows"), { "follows: main=topBar lt=leftBar rt=rightBar both=bottomBar" })
    -- LB held: the friendly targeting bar takes the main bar's place and is the active bar.
    c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    local drawn, follows = drawnLines(c, "drawn"), drawnLines(c, "follows")
    eq(drawn[#drawn], "drawn: state=rest active=friendlyTargetingBar; main dpad@innerLeft 0/4, main face@innerRight 0/4")
    eq(follows[#follows], "follows: main=friendlyTargetingBar lt=leftBar rt=rightBar both=bottomBar")
    -- RT held as well: the right bar is the active one (PageUnit.lua:565-567); the main
    -- group's d-pad goes quiet and still follows the friendly bar.
    c:pressTriggers(false, true)
    c:advance(0.1)
    drawn = drawnLines(c, "drawn")
    eq(drawn[#drawn], "drawn: state=rt active=rightBar; main dpad@innerLeft quiet 0/4, rt dpad@innerRight 0/4, rt face@outerRight 0/4")
    eq(#drawnLines(c, "follows"), #follows, "nothing follows another bar, yet a line was written")
    -- The same trigger check again (the game calls back on every check): no new line.
    local n = #drawn
    c:pressTriggers(false, true)
    c:pressTriggers(false, true)
    c:advance(0.1)
    eq(#drawnLines(c, "drawn"), n)
    -- A cooldown event draws nothing new: no line.
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    eq(#drawnLines(c, "drawn"), n)
    -- 0.31.0 (§6): the triggers pressed and let go, over and over: the lines seen this session
    -- are not written again, nor are the "follows" and "group follows" ones.
    local f = #drawnLines(c, "follows")
    local g = #drawnLines(c, "%a+ group follows")
    for _ = 1, 4 do
        c:pressTriggers(false, false)
        c:advance(0.1)
        c:pressTriggers(false, true)
        c:advance(0.1)
    end
    eq(#drawnLines(c, "drawn"), n)
    eq(#drawnLines(c, "follows"), f)
    eq(#drawnLines(c, "%a+ group follows"), g)
    -- Another icon count is a line not seen before.
    c:pressTriggers(false, false)
    c:advance(0.1)
    c:hideOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    c:advance(0.1)
    eq(#drawnLines(c, "drawn"), n, "back to the first line of the session")
    eq(#drawnLines(c, "follows"), f)
    -- Switched off and on: the memories start again.
    PE:SetDebug(false)
    PE:SetDebug(true)
    c:pressTriggers(false, true)
    c:advance(0.1)
    eq(#drawnLines(c, "drawn"), n + 1, "a line seen before the log was switched off and on")
    c:assertClean()
end)

test("0.16.4 face: with the debug log off no drawn line is written", function()
    local c, PE, Face = started()
    c:pressTriggers(true, false)
    c:advance(0.1)
    eq(#rawget(c.env, "PocketEssentialsDB").debug.lines, 0)
end)

-- 0.22.0 item 1 (spec 2026-11-27-0.22.0-parked-batch.md): empty spell slots drawn cleanly (built in
-- at 0.26.0).

-- What a button the game leaves behind on an empty slot can carry: a range dot, a proc glow, a
-- count, a checked edge and a cooldown. Slot 3 is the top bar's third button, empty.
local function lingerOn(c, button, slot)
    c:setAction(slot, { checked = true, count = "7", duration = 5 })
    c:setRange(button, true, false)
    c:spellAlert(button, true)
end

local function overlaysOf(c, p)
    return { glow = shown(c, p.glow), checked = shown(c, p.checked), range = shown(c, p.range), dim = shown(c, p.dim),
        cd = shown(c, p.cd), count = p.count:GetText() or "", icon = shown(c, p.icon), face = shown(c, p.face) }
end

local function emptyLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (empty slots: .*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

test("0.22.0 empty slots: with the row On an empty picture shows only the faint outline, in every state", function()
    local c, PE, Face = new({ setup = function(cl) cl:addTargetingBars() end })
    check(Face:Start() == true, "Start failed")
    local linger = {}
    for _, g in ipairs(Face.view) do
        for _, p in ipairs(g.pics) do
            if p.button and type(p.button.action) == "number" and not p.special and c.world.actions[p.button.action] == nil then
                linger[#linger + 1] = p
                lingerOn(c, p.button, p.button.action)
            end
        end
    end
    check(#linger >= 4, "there are empty pictures to look at")
    local EMPTY = { glow = false, checked = false, range = false, dim = false, cd = false, count = "", icon = false, face = false }
    local function look(what)
        c:advance(0.1)
        local seen = 0
        for _, g in ipairs(Face.view) do
            for _, p in ipairs(g.pics) do
                if p.empty and p.frame:IsVisible() then
                    seen = seen + 1
                    eq(overlaysOf(c, p), EMPTY, what)
                    eq(st(c, p.back).color, { 1, 1, 1, 0.12 }, what .. " backing")
                end
            end
        end
        check(seen > 0, what .. ": an empty picture was drawn")
    end
    look("rest")
    c:pressTriggers(true, false)
    look("lt")
    c:pressTriggers(false, true)
    look("rt")
    c:pressTriggers(true, true)
    look("both")
    c:pressTriggers(false, false)
    c:showOverrideBar("friendlyTargetingBar", "TopCenteredAnchor")
    look("a targeting bar")
    c:assertClean()
end)

test("0.22.0 empty slots: a spell that arrives gets its glow, edge, dot and count back; one that leaves loses them", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    local real, p = c.barButtons.TopCenteredAnchor[3], pic(Face, 1, 3)
    lingerOn(c, real, 3)
    c:advance(0.1)
    eq(overlaysOf(c, p).glow, false)
    c:setAction(3, { texture = 777, duration = 0, count = "7", checked = true })
    c:advance(0.1)
    eq(p.empty, false)
    eq(overlaysOf(c, p), { glow = true, checked = true, range = true, dim = false, cd = false, count = "7", icon = true, face = false })
    c:setAction(3, { checked = true, count = "7" })
    c:advance(0.1)
    eq(p.empty, true)
    eq(overlaysOf(c, p).glow, false)
    eq(overlaysOf(c, p).count, "")
    c:assertClean()
end)

test("0.22.0 empty slots: the game's empty-slot art counts as empty", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    local real, p = c.barButtons.TopCenteredAnchor[3], pic(Face, 1, 3)
    c:setAction(3, { texture = "Interface\\Buttons\\UI-EmptySlot", duration = 0, count = "" })
    c:advance(0.1)
    eq(p.empty, true)
    eq(shown(c, p.icon), false)
    local q = pic(Face, 1, 1) -- a spell stays a spell
    eq(q.empty, false)
    -- an atlas name the game uses for empty slots, read from the real icon
    real.icon:SetAtlas("gamepad-actionbar-slot-bg-empty")
    rawset(real.icon, "GetTexture", function() return 4242 end)
    c:setAction(3, { texture = 4242, duration = 0, count = "" })
    c:advance(0.1)
    eq(p.empty, true)
    c:assertClean()
end)

test("0.22.0 empty slots: one log line per picture when its emptiness or its reason changes, with the row On only", function()
    local c, PE, Face = new()
    PE:SetDebug(true)
    check(Face:Start() == true, "Start failed")
    c:advance(0.1)
    local lines = emptyLines(c)
    check(#lines > 0, "empty pictures were logged")
    local seen = {}
    for _, l in ipairs(lines) do
        check(#l <= 200, "a line fits")
        check(l:match("^empty slots: %a+ %a+ %a+: empty because .+$"), "the form: " .. l)
        check(not seen[l], "once: " .. l)
        seen[l] = true
    end
    check(seen["empty slots: main right dpad: empty because no icon shown"], "slot 3 is the d-pad's right picture")
    local n = #lines
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    eq(#emptyLines(c), n, "a second look at the same state writes nothing")
    -- A spell arrives and leaves again: 0.31.0 (§6), the same reason is not written a second
    -- time in a session.
    c:setAction(3, { texture = 777, duration = 0, count = "" })
    c:advance(0.1)
    eq(#emptyLines(c), n)
    c:setAction(3, nil)
    c:advance(0.1)
    eq(#emptyLines(c), n, "the same reason again in one session")
    -- Another reason: the real icon shows with no texture.
    local real = c.barButtons.TopCenteredAnchor[3]
    rawset(real.icon, "GetTexture", function() return nil end)
    real.icon:Show()
    c:advance(0.1)
    local all = emptyLines(c)
    eq(all[#all], "empty slots: main right dpad: empty because no texture")
    eq(#all, n + 1, "the new reason is one line")
    -- Switched off and on: the log's memories start again, and so do the pictures'.
    PE:SetDebug(false)
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    PE:SetDebug(true)
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    check(#emptyLines(c) > n + 1, "nothing written after the log was switched on again")
    c:assertClean()
end)

test("0.22.0 empty slots: pictures already empty when the Debug log is switched on log their reason then", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    c:advance(0.1)
    eq(#emptyLines(c), 0, "logged while the log was off")
    PE:SetDebug(true)
    c:fire("SPELL_UPDATE_COOLDOWN")
    c:advance(0.1)
    local seen = {}
    for _, l in ipairs(emptyLines(c)) do seen[l] = true end
    check(seen["empty slots: main right dpad: empty because no icon shown"], "an empty picture's reason is missing once the log is on")
    c:assertClean()
end)

-- 0.23.0 item 6 (spec 2026-11-30-0.23.0-batch.md): round face pictures, square d-pad pictures and no
-- small marks ("Round and square pictures", built in at 0.26.0).

local function shapeLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (shapes: .*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function smallShown(c, p)
    local n = 0
    for _, t in ipairs(p.small) do if shown(c, t) then n = n + 1 end end
    return n
end

local PARTS = { "back", "checked", "icon", "face", "dim", "glow" }
local SWIPE_ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- How many masks a picture's textures carry in all.
local function maskCount(c, p)
    local n = 0
    for _, part in ipairs(PARTS) do n = n + #(st(c, p[part]).masks or {}) end
    return n
end

local function everyPic(Face, fn)
    for g, group in ipairs(Face.view) do
        for n, p in ipairs(group.pics) do fn(p, g, n) end
    end
end

-- A picture is round when each of its textures carries one mask with its own rect.
local function isRound(c, p)
    if p.round ~= true then return false end
    for _, part in ipairs(PARTS) do
        local masks = st(c, p[part]).masks or {}
        if #masks ~= 1 then return false end
        local ml, mr, mt, mb = c._rect(masks[1])
        local tl, tr, tt, tb = c._rect(p[part])
        if not (math.abs(ml - tl) < 1e-6 and math.abs(mr - tr) < 1e-6 and math.abs(mt - tt) < 1e-6 and math.abs(mb - tb) < 1e-6) then
            return false
        end
    end
    return st(c, p.cd).swipeTexture == SWIPE_ROUND
end

local function isSquare(c, p)
    return p.round ~= true and maskCount(c, p) == 0 and (st(c, p.cd).swipeTexture or "") == ""
end

test("shapes: row On, face pictures round, d-pad square, no marks", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    everyPic(Face, function(p, g, n)
        if n >= 5 then
            eq(isRound(c, p), true, "group " .. g .. " face picture " .. n .. " round")
            eq(st(c, p.cd).swipeColor, { 0, 0, 0, 0.64 })
            eq(p.masks.pic ~= nil and p.masks.icon ~= nil and p.masks.glow ~= nil, true)
            eq(st(c, p.masks.pic).atlas, "CircleMask")
            eq(st(c, p.masks.pic).atlasWrap, { "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE" })
        else
            eq(isSquare(c, p), true, "group " .. g .. " d-pad picture " .. n .. " square")
            eq(p.masks, nil)
        end
        eq(smallShown(c, p), 0, "no mark on any picture")
    end)
    -- The glow is drawn outside the picture: its mask is its own rect, not the picture's.
    local p = pic(Face, 1, 5)
    local gl, gr = c._rect(p.masks.glow)
    local pl, pr = c._rect(p.masks.pic)
    check(gr - gl > pr - pl, "the glow's mask is bigger than the picture's")
    c:assertClean()
end)

-- Every shown half's pictures are round when they are on the face half, square when on the d-pad half.
local function checkShapes(c, Face, what)
    local seen = 0
    for g, group in ipairs(Face.view) do
        for h = 1, 2 do
            if group.halves[h]:IsShown() then
                for q = 1, 4 do
                    local p = group.pics[(h - 1) * 4 + q]
                    local face = p.spot:sub(-5) == " face"
                    eq(isRound(c, p), face, what .. ": " .. g .. "/" .. p.spot .. " round")
                    eq(isSquare(c, p), not face, what .. ": " .. g .. "/" .. p.spot .. " square")
                    seen = seen + 1
                end
            end
        end
    end
    check(seen >= 8, what .. ": pictures were checked")
end

test("shapes: each trigger state shows face buttons round and d-pad square", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    checkShapes(c, Face, "rest")
    c:pressTriggers(true, false)
    c:advance(0.1)
    checkState(c, Face, LT, "LT")
    checkShapes(c, Face, "LT")
    eq(isRound(c, pic(Face, 2, 5)), true, "inner left is round while LT is held")
    c:pressTriggers(false, true)
    c:advance(0.1)
    checkState(c, Face, RT, "RT")
    checkShapes(c, Face, "RT")
    eq(isSquare(c, pic(Face, 3, 1)), true, "inner right is square while RT is held")
    c:pressTriggers(true, true)
    c:advance(0.1)
    checkShapes(c, Face, "both")
    c:pressTriggers(false, false)
    c:advance(0.1)
    checkShapes(c, Face, "released")
    c:assertClean()
end)

test("shapes: the count and the range dot sit as the game's round buttons place them", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    local round, square = pic(Face, 1, 5), pic(Face, 1, 1)
    local cp, rp = st(c, round.count).points[1], st(c, round.range).points[1]
    eq({ cp.point, cp.x, cp.y }, { "BOTTOMRIGHT", -11, 11 }, "round count, 7 units drawn for 28 at 42 (10.5 rounds up)")
    eq({ rp.point, rp.x, rp.y }, { "CENTER", 11, 11 }, "round range dot, the game's +10,+10 at 40")
    cp, rp = st(c, square.count).points[1], st(c, square.range).points[1]
    eq({ cp.point, cp.x, cp.y }, { "BOTTOMRIGHT", -2, 2 })
    eq({ rp.point, rp.x, rp.y }, { "TOPRIGHT", -3, -3 })
    c:assertClean()
end)

-- Final review: the glow, checked, face and dimming colours are set again after the masks go on, as
-- the game orders it (MainActionBarFrame.lua:415-419); the backing is set by the redraw (see the rim
-- test below).
test("shapes: the four colours are the template's after the masks", function()
    local c, PE, Face = new()
    -- The order: note how many masks a texture carries each time it takes a colour.
    local methods = c.typeMethods.Texture
    local orig = methods.SetColorTexture
    local masksAtColour = setmetatable({}, { __mode = "k" })
    methods.SetColorTexture = function(self, ...)
        masksAtColour[self] = #(st(c, self).masks or {})
        return orig(self, ...)
    end
    check(Face:Start() == true, "Start failed")
    methods.SetColorTexture = orig
    local p = pic(Face, 2, 5)
    eq(st(c, p.glow).color, { 1, 0.82, 0.2, 0.6 })
    eq(st(c, p.checked).color, { 1, 0.82, 0, 1 })
    eq(st(c, p.face).color, { 0.30, 0.30, 0.33, 1 })
    eq(st(c, p.dim).color, { 0, 0, 0, 0.55 })
    eq(maskCount(c, p), 6, "the six textures take a mask")
    for _, part in ipairs({ "glow", "checked", "face", "dim" }) do
        eq(masksAtColour[p[part]], 1, part .. ": its last colour was set before its mask went on")
    end
    c:assertClean()
end)

test("shapes: a special icon on the main bar keeps its rim backing", function()
    local c, PE, Face = started()
    local RIMC = { 0.55, 0.55, 0.60, 1 }
    local p = pic(Face, 1, 6)
    eq(p.special, true)
    eq(st(c, p.back).color, RIMC, "before")
    c:advance(0.1)
    eq(st(c, p.back).color, RIMC, "after a redraw")
    c:assertClean()
end)

-- 0.26.0: the row is built in and can no longer change; a restart (the layout off and on again)
-- reuses the pictures and their masks and gives each its shape again.
test("shapes: a restart reuses the masks built at the first Start and keeps the shapes", function()
    local c, PE, Face = started()
    local function regionsMade()
        local n = 0
        for _, rec in ipairs(faceFrames(c)) do n = n + #rec.regions end
        return n
    end
    local r0 = regionsMade()
    local first = {}
    local n = 0
    everyPic(Face, function(p, g, i)
        if i >= 5 then
            check(p.masks ~= nil, "group " .. g .. " face picture " .. i .. " has no masks")
            first[p] = p.masks.pic
            n = n + 1
        end
    end)
    eq(n, 16, "the 16 face pictures")
    for round = 1, 3 do
        Face:Stop()
        check(Face:Start() == true, "restart failed")
        c:advance(0.1)
        eq(regionsMade(), r0, "restart " .. round .. ": nothing new made")
        everyPic(Face, function(p, g, i)
            local what = "restart " .. round .. ": group " .. g .. " picture " .. i
            if i >= 5 then
                eq(p.masks.pic, first[p], what .. " mask kept")
                eq(isRound(c, p), true, what .. " round")
            else
                eq(isSquare(c, p), true, what .. " square")
            end
            eq(smallShown(c, p), 0, what .. " marks")
        end)
    end
    c:assertClean()
end)

test("shapes: the log line counts the pictures", function()
    local c, PE, Face = new()
    PE:SetDebug(true)
    check(Face:Start() == true, "Start failed")
    eq(shapeLines(c), { "shapes: 16 face pictures round, 16 d-pad pictures square, marks hidden" })
    c:assertClean()
end)

test("shapes: an empty picture keeps its round shape and its mark stays hidden", function()
    local c, PE, Face = new()
    check(Face:Start() == true, "Start failed")
    c:advance(0.1)
    local p = pic(Face, 1, 7)
    eq(isRound(c, p), true)
    eq(smallShown(c, p), 0)
    c:assertClean()
end)

local function panelLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (panels: .*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

test("0.22.0 panels: the pictures say their size and the lowest bottom", function()
    local c, PE, Face = new()
    PE:SetDebug(true)
    check(Face:Start(nil, 120) == true, "Start failed")
    local lines = panelLines(c)
    eq(#lines, 1)
    eq(lines[1], "panels: size 120%, lowest button's bottom at 1.0")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.23.0 (spec 2026-11-30-0.23.0-batch.md, item 2; row b23Wheels, counts from the next reload):
-- the real bars at 100 up, x -170 and +170, with frames of their own that take a tap
---------------------------------------------------------------------------

local WF = {}
function WF.new(on)
    return new({ saved = { options = { ctrlLayout = { b23Wheels = on and 1 or 0 } } } })
end
-- Every rectangle of the game's that takes a tap with the row On, from Blizzard's numbers as in
-- realTapRects: each bar (208 by 68) and its eight collapsed buttons, at bar scale k. A pressed
-- button sits 2 lower (ActionBarStyles.lua:11-12, 140-143: anchor y round(-4 * 0.5), size -4); it
-- is counted at its full size there too, the larger of the two.
function WF.tapRects(k)
    local out = {}
    local buttons = {
        { -92, 0, 32 }, { -58, 17, 32 }, { -24, 0, 32 }, { -58, -17, 32 },
        { 25, 0, 30 }, { 55, 18, 30 }, { 85, 0, 30 }, { 55, -18, 30 },
    }
    for _, bar in ipairs({ { "main and LT", -170 }, { "RT and LT+RT", 170 } }) do
        local cx, cy = bar[2], 100
        out[#out + 1] = { name = bar[1] .. " bar", r = { cx - 104 * k, cy - 34 * k, cx + 104 * k, cy + 34 * k } }
        for i, b in ipairs(buttons) do
            local x, y, h = cx + b[1] * k, cy + b[2] * k, b[3] / 2 * k
            out[#out + 1] = { name = bar[1] .. " button " .. i, r = { x - h, y - h, x + h, y + h } }
            local py = y - 2 * k
            out[#out + 1] = { name = bar[1] .. " button " .. i .. " pressed", r = { x - h, py - h, x + h, py + h } }
        end
    end
    return out
end

test("wheels: row On, four frames that take a tap: each inner panel alone under the cap, and each side's real bars", function()
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        local c, PE, Face = WF.new(true)
        eq(Face:Start(nil, size), true)
        local what = size .. "%"
        eq(#Face.backing, 4, what .. ": four frames")
        local holder = holderOf(c, Face)
        local lowestPicture = math.huge
        for g = 1, 4 do for n = 1, 8 do lowestPicture = math.min(lowestPicture, pic(Face, g, n).frame:GetFrameLevel()) end end
        local rects = {}
        for i, f in ipairs(Face.backing) do
            local rec = st(c, f)
            eq(rec.parent, holder, what .. ": in the holder")
            eq(rec.mouse, true, what .. ": takes a tap")
            eq(f:GetFrameStrata(), "MEDIUM", what .. ": the pictures' strata")
            check(f:GetFrameLevel() < lowestPicture, what .. ": under the pictures")
            eq(#rec.regions, 0, what .. ": draws nothing")
            for name in pairs(rec.scripts) do error(what .. ": a frame that takes a tap has a " .. name .. " script") end
            check(f:IsVisible(), what .. ": shown with the pictures")
            rects[i] = rectOf(f)
        end
        local plan = PE.LayoutPlan
        local d, real = plan.Rects(size), plan.RealBarRects(size)
        -- [1] and [2]: the inner panels, 4 more each way, cut at 112 (as in 0.22.0, without the bars).
        for side = 1, 2 do
            local p = d[side == 1 and "inner left diamond" or "inner right diamond"]
            local want = { p[1] - 4, p[2] - 4, p[3] + 4, math.min(p[4] + 4, 112) }
            for i = 1, 4 do near(rects[side][i], want[i], what .. " panel frame " .. side .. "/" .. i) end
        end
        -- [3] and [4]: the two bars of a side (one spot), and the d-pad's left button, which pokes
        -- 4 at bar scale past the bar's left edge (92 + 32 / 2 = 108 from the centre, the bar 104),
        -- grown by the margin (4) on every side: a pressed face button reaches 1 at bar scale
        -- past the bar's top or bottom (18 + 2 + 15 = 35, the bar's half-height 34).
        local k = 0.6 * size / 100
        for i, bar in ipairs({ "main", "rt" }) do
            local b = real[bar]
            local want = { b[1] - 4 * k - 4, b[2] - 4, b[3] + 4, b[4] + 4 }
            for j = 1, 4 do near(rects[i + 2][j], want[j], what .. " bar frame " .. i .. "/" .. j) end
        end
        eq(real.main, real.lt)
        eq(real.rt, real.both)
        -- Every bar and button of the game's lies under a frame of ours.
        for _, t in ipairs(WF.tapRects(k)) do
            local under = false
            for _, r in ipairs(rects) do if inside(t.r, r) then under = true end end
            check(under, what .. ": " .. t.name .. " is not under a frame of ours that takes a tap")
        end
        -- The frames stay put whatever trigger is held.
        c:pressTriggers(true, true)
        c:advance(0.1)
        for i, f in ipairs(Face.backing) do for j = 1, 4 do near(rectOf(f)[j], rects[i][j], what .. " held " .. i .. "/" .. j) end end
        c:assertClean()
    end
end)

test("wheels: row On, without ControllerLayout's numbers the fallback gives the same four frames", function()
    local c, PE, Face = WF.new(true)
    eq(Face:Start(), true)
    local want = {}
    for i, f in ipairs(Face.backing) do want[i] = rectOf(f) end
    local c2, PE2, Face2 = WF.new(true)
    rawset(PE2.LayoutPlan, "RealBarRects", nil)
    eq(Face2:Start(), true)
    eq(#Face2.backing, 4)
    for i, f in ipairs(Face2.backing) do
        local r = rectOf(f)
        for j = 1, 4 do near(r[j], want[i][j], "fallback " .. i .. "/" .. j) end
    end
    c:assertClean()
    c2:assertClean()
end)

test("faces 0.25: with Text at 16, the LB + LT and RB + RT prompts' text is 16 and fits its box", function()
    local c, PE, Face = started({ saved = { options = { ctrlLayout = { b25Text = 1 } } } })
    local face = PE.LayoutPlan.FACE
    for g = 2, 4 do
        for _, tag in ipairs(Face.view[g].tags) do
            local _, size = tag:GetFont()
            eq(size, 16, "tag font, group " .. g)
            -- The empty middle of the diamond: the gap between the left and right pictures wide,
            -- one picture high.
            check(tag:GetUnboundedStringWidth() <= 2 * face.dx - face.button, "tag " .. tag:GetText() .. " too wide")
            check(tag:GetStringHeight() <= face.button, "tag " .. tag:GetText() .. " too high")
        end
    end
end)

---------------------------------------------------------------------------
-- 0.30.2 (spec 2026-12-20-0.30.2-button-style.md): Button style
---------------------------------------------------------------------------

-- Where picture n of group g is drawn, in steps from its half's centre: { -1, 0 } is left.
local function stepOf(PE, Face, g, n)
    local _, _, _, x, y = pic(Face, g, n).frame:GetPoint(1)
    local F = PE.LayoutPlan.FACE
    return { x / F.dx, y / F.dy }
end
local LEFT, UP, RIGHT, DOWN = { -1, 0 }, { 0, 1 }, { 1, 0 }, { 0, -1 }

test("button style: Xbox (the default) draws every picture at the game's own spot", function()
    local c, PE, Face = started()
    eq(Face.switchStyle, nil)
    for g = 1, #Face.view do
        for h = 0, 1 do
            eq({ stepOf(PE, Face, g, h * 4 + 1), stepOf(PE, Face, g, h * 4 + 2), stepOf(PE, Face, g, h * 4 + 3), stepOf(PE, Face, g, h * 4 + 4) },
                { LEFT, UP, RIGHT, DOWN }, "group " .. g .. " half " .. (h + 1))
        end
    end
    c:assertClean()
end)

test("button style: Switch draws the face half where the hand presses (A right, B down, X up, Y left); the d-pad half stays", function()
    local c, PE, Face = new()
    PE:SetDebug(true)
    PE.LayoutPlan.buttons = 1
    check(Face:Start() == true, "Start failed")
    eq(Face.switchStyle, true)
    for g = 1, #Face.view do
        -- The d-pad: left, up, right, down, as ever.
        eq({ stepOf(PE, Face, g, 1), stepOf(PE, Face, g, 2), stepOf(PE, Face, g, 3), stepOf(PE, Face, g, 4) }, { LEFT, UP, RIGHT, DOWN }, "d-pad " .. g)
        -- The face buttons in the game's press order X, Y, B, A.
        eq({ stepOf(PE, Face, g, 5), stepOf(PE, Face, g, 6), stepOf(PE, Face, g, 7), stepOf(PE, Face, g, 8) }, { UP, LEFT, DOWN, RIGHT }, "face " .. g)
        -- Each picture still copies the same real button, and no two share a spot.
        eq(pic(Face, g, 8).spot, "right face")
        eq(pic(Face, g, 5).spot, "up face")
    end
    -- The style is read when the pictures are built: a later change draws nothing anew.
    PE.LayoutPlan.buttons = nil
    Face:Stop()
    check(Face:Start() == true, "second Start failed")
    eq(stepOf(PE, Face, 1, 8), RIGHT, "built once")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
