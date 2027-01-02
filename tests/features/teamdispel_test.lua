-- Rules for "Show what you can dispel" of 0.32.0 (TeamDispel.lua, option teamDispel).
-- Source: docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md, §3 and §4.
-- Fresh client and addon per test; PE.SlimBars is started directly, as in teamboxes_test.lua.
-- The stand-in's aura box only records what it was given; c:drawAuraGroup does what the game's
-- own Lua does with it. 0.32.1: the stand-in draws by itself as the game does, at UNIT_AURA for
-- the box's unit and on the frame after UpdateAllAuras, and at no other time. Whether the game
-- tints and shows the textures like that in a fight only the device can show.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local D = {
    COLOUR = { Magic = { 0.2, 0.6, 1.0 }, Curse = { 0.6, 0.0, 1.0 }, Poison = { 0.0, 0.6, 0.0 }, Disease = { 0.6, 0.4, 0.0 } },
    ATLAS = { Magic = "RaidFrame-Icon-DebuffMagic", Curse = "RaidFrame-Icon-DebuffCurse", Poison = "RaidFrame-Icon-DebuffPoison",
        Disease = "RaidFrame-Icon-DebuffDisease" },
    READ = "C_UnitAuras.GetAuraDataByIndex",
}

function D.mate(name, auras)
    return { name = name, level = 10, health = 75, healthMax = 100, power = 40, powerMax = 100, powerToken = "MANA", auras = auras }
end

function D.aura(kind) return { name = kind, dispelName = kind, canDispel = true } end

-- A client in a party with `mates`, Teammate boxes On, the option as o.dispel says (default On),
-- the game's aura box there unless o.box == false, the Debug log on, Slim bars started.
-- Returns c, PE, Team, Dispel, Slim.
function D.new(o)
    o = o or {}
    local rows = { b25Party = o.boxes == false and 0 or 1, teamDispel = o.dispel == false and 0 or 1 }
    for k, v in pairs(o.rows or {}) do rows[k] = v end
    local c, PE = T.new({ saved = { options = { ctrlLayout = rows } }, setup = function(c)
        c:addUnitFrames()
        c.world.auraContainer = o.box ~= false
        c.world.group = o.group or "party"
        for i, u in ipairs(o.mates or { D.mate("Ana"), D.mate("Bo") }) do c.world.units["party" .. i] = u end
        if o.setup then o.setup(c) end
    end })
    PE:SetDebug(true)
    check(type(PE.TeamDispel) == "table", "PE.TeamDispel is missing")
    if o.before then o.before(c, PE) end
    if o.start ~= false then check(PE.SlimBars:Start() == true, "Slim bars did not start") end
    return c, PE, PE.TeamBoxes, PE.TeamDispel, PE.SlimBars
end

function D.set(PE, on)
    PE.db.options.ctrlLayout.teamDispel = on and 1 or 0
    local mod = PE:GetModule("ctrlLayout")
    if type(mod.opts) == "table" then mod.opts.teamDispel = on and 1 or 0 end
    PE.TeamDispel.Sync()
end

function D.frames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "TeamDispel.lua" then out[#out + 1] = rec end
    end
    return out
end

function D.events(c)
    local names = {}
    for _, rec in ipairs(D.frames(c)) do
        for event in pairs(rec.events) do names[#names + 1] = event end
    end
    table.sort(names)
    return names
end

function D.onUpdates(c)
    local n = 0
    for _, rec in ipairs(D.frames(c)) do if rec.scripts.OnUpdate then n = n + 1 end end
    return n
end

function D.lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ party: dispel: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

function D.said(c, text)
    local n = 0
    for _, l in ipairs(D.lines(c)) do if l == text then n = n + 1 end end
    return n
end

function D.rect(c, region)
    local l, r, t, b = c._rect(region)
    return { l, b, r - l, t - b }
end

-- The stand-in's record of box i's aura container.
function D.container(c, Dispel, i)
    local f = Dispel.view.game.frames[i]
    for _, a in ipairs(c.auraContainers) do if a.frame == f then return a end end
    return nil
end

-- Our own drawing over box i: nil while hidden, else { r, g, b of the edges, the wash's alpha, the sign's atlas or false }.
function D.ours(c, Dispel, i)
    local o = Dispel.view.ours[i]
    if not o or not o.frame:IsShown() then return nil end
    local edge = c._state(o.edges[1]).color
    for n = 2, 4 do eq(c._state(o.edges[n]).color, edge, "edge " .. n) end
    local wash = c._state(o.wash).color
    eq({ wash[1], wash[2], wash[3] }, { edge[1], edge[2], edge[3] }, "the wash's colour")
    return { edge[1], edge[2], edge[3], wash[4], o.sign:IsShown() and c._state(o.sign).atlas or false }
end

-- An aura change on a party unit, as the game says it, and the next frame.
function D.changed(c, unit)
    c:fire("UNIT_AURA", unit, {})
    c:advance(0.1)
end

---------------------------------------------------------------------------
-- Off
---------------------------------------------------------------------------

test("dispel: Off since login, no aura box, no frame, no event, no read", function()
    local c, PE, Team, Dispel = D.new({ dispel = false, mates = { D.mate("Ana", { D.aura("Magic") }) } })
    c:fire("GROUP_ROSTER_UPDATE")
    Team.Place()
    c:fire("UNIT_AURA", "party1", {})
    c:advance(0.3)
    c:enterCombat()
    c:leaveCombat()
    eq(#D.frames(c), 0, "frames made")
    eq(#c.auraContainers, 0, "aura boxes made")
    eq(#c:callsTo(D.READ), 0, "aura reads")
    eq(#D.lines(c), 0, "a dispel line")
    eq({ Dispel.Status() }, { false, nil, nil })
    c:assertClean()
    local d, PEd = T.new({})
    eq(PEd:GetModule("ctrlLayout").defaults.teamDispel, 0)
    eq(PEd.LayoutPlan.DEFAULTS.teamDispel, 0)
    d:assertClean()
end)

test("dispel: On without Teammate boxes makes nothing", function()
    local c, PE, Team, Dispel = D.new({ boxes = false })
    eq(#D.frames(c), 0)
    eq(#c.auraContainers, 0)
    eq({ Dispel.Status() }, { false, nil, nil })
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Drawn by the game
---------------------------------------------------------------------------

test("dispel: On makes four aura boxes of the game's on the teammate boxes, each with the filter and six textures in the right styles", function()
    local c, PE, Team, Dispel = D.new({})
    eq(#c.auraContainers, 4)
    eq({ Dispel.Status() }, { true, "game", nil })
    eq(D.said(c, "drawn by the game"), 1)
    for i = 1, 4 do
        local a = D.container(c, Dispel, i)
        local box = Team.view.boxes[i].frame
        check(a, "no aura box " .. i)
        eq(a.unit, "party" .. i)
        eq(a.preview, false)
        eq(c._state(a.frame).parent, box, "aura box " .. i .. " is a child of its teammate box")
        eq({ a.frame:GetPoint(1) }, { "BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0 })
        eq(a.frame:GetFrameLevel(), box:GetFrameLevel() + 5, "over the fills and the guard, under the tap buttons")
        local g = a.groups.peDispel
        check(g, "no group")
        eq(g.filter, "HARMFUL|RAID")
        eq(g.max, 1)
        eq(g.layout, { elementSpacing = 0, lineSpacing = 0, elementWidth = 66, elementHeight = 62 })
        for n, button in ipairs(g.frames) do
            local rec = c._state(button)
            local what = "box " .. i .. " button " .. n
            eq({ button:GetWidth(), button:GetHeight() }, { 66, 62 }, what .. " size")
            local styles = {}
            for k, d in ipairs(rec.aura.dispel) do
                styles[k] = d.options.style
                eq(c._state(d.texture).parent, button, what .. ": a texture that is not the button's own")
            end
            eq(styles, { 3, 3, 3, 3, 3, 2 }, what .. ": four edges and the wash keep their asset, the sign is the game's picture")
            for k = 1, 4 do
                eq(c._state(rec.aura.dispel[k].texture).color, { 1, 1, 1, 1 }, what .. " edge " .. k .. " is white")
            end
            eq(c._state(rec.aura.dispel[5].texture).color, { 1, 1, 1, 0.25 }, what .. ": the wash")
            local sign = rec.aura.dispel[6].texture
            eq({ sign:GetWidth(), sign:GetHeight() }, { 14, 14 })
            -- The edges are 2 wide along the button's sides.
            eq(c._state(rec.aura.dispel[1].texture).height, 2)
            eq(c._state(rec.aura.dispel[3].texture).width, 2)
            -- No icon, count or time; no taps, no cancel click, no tooltip in a fight.
            eq({ rec.aura.icon, rec.aura.cooldown, rec.aura.count }, {})
            eq(rec.mouse, false, what .. " takes taps")
            eq(rec.aura.cancel, nil)
            eq(rec.aura.hideTooltipInCombat, true)
        end
        -- The teammate box stays a plain frame of ours.
        eq({ box:IsProtected() }, { false, false })
    end
    -- 0.32.1: what the button answers after EnableMouse(false), once a session.
    eq(D.said(c, "the sign takes no taps"), 1)
    -- Our own listener: the two events, UNIT_AURA for the four party units only.
    eq(D.events(c), { "PLAYER_REGEN_ENABLED", "UNIT_AURA" })
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dispel: the game draws edge, wash and sign in the kind's colour, in a fight too, and takes them away when dispelled", function()
    local c, PE, Team, Dispel = D.new({})
    local function drawn(i)
        local a = D.container(c, Dispel, i)
        c:drawAuraGroup(a.frame, "peDispel")
        local button = a.groups.peDispel.frames[1]
        if not button:IsShown() then return nil end
        local d = c._state(button).aura.dispel
        local v = c._state(d[1].texture).vertexColor
        return { v[1], v[2], v[3], c._state(d[5].texture).vertexColor[1], c._state(d[6].texture).atlas, d[6].texture:IsShown() }
    end
    eq(drawn(1), nil, "nothing to dispel")
    for _, kind in ipairs({ "Magic", "Curse", "Poison", "Disease" }) do
        c.world.units.party1.auras = { { name = "Wound" }, D.aura(kind) }
        local col = D.COLOUR[kind]
        eq(drawn(1), { col[1], col[2], col[3], col[1], D.ATLAS[kind], true }, kind)
        eq(drawn(2), nil, "the other teammate")
    end
    c:enterCombat()
    c.world.units.party2.auras = { D.aura("Poison") }
    eq(drawn(2)[5], "RaidFrame-Icon-DebuffPoison", "in a fight")
    c.world.units.party2.auras = {}
    eq(drawn(2), nil, "dispelled in a fight")
    -- An effect this character cannot remove draws nothing.
    c.world.units.party2.auras = { { name = "Hex", dispelName = "Curse" } }
    eq(drawn(2), nil, "not removable by this character")
    eq(#c.blocked, 0)
    c:leaveCombat()
    -- Our own drawing stays out of it.
    eq(D.ours(c, Dispel, 1), nil)
    c:assertClean()
end)

test("dispel: switched On in a fight, the game's boxes are made when it ends; switched Off, they are switched off out of a fight", function()
    local c, PE, Team, Dispel = D.new({ dispel = false })
    c:enterCombat()
    D.set(PE, true)
    D.set(PE, true)
    eq(#c.auraContainers, 0, "made in a fight")
    eq(D.said(c, "waits for the fight to end (the game's boxes are made then)"), 1)
    eq(D.events(c), { "PLAYER_REGEN_ENABLED", "UNIT_AURA" }, "our own read starts at once")
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(#c.auraContainers, 4)
    eq(D.said(c, "drawn by the game"), 1)
    -- Off in a fight: our events go at once, the game's boxes after the fight.
    c:enterCombat()
    D.set(PE, false)
    eq(D.events(c), {})
    eq(D.container(c, Dispel, 1).groups.peDispel.enabled, true)
    eq(D.said(c, "waits for the fight to end (the signs stop then)"), 1)
    c:leaveCombat()
    for i = 1, 4 do eq(D.container(c, Dispel, i).groups.peDispel.enabled, false, "box " .. i) end
    -- On again: the same four boxes, switched on.
    D.set(PE, true)
    eq(#c.auraContainers, 4)
    for i = 1, 4 do eq(D.container(c, Dispel, i).groups.peDispel.enabled, true, "box " .. i) end
    eq(#c.blocked, 0)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dispel: a raid, Teammate boxes Off, an Arrange move and a new screen size in a fight refuse nothing; a new width is taken after it", function()
    local c, PE, Team, Dispel = D.new({})
    local Plan = PE.LayoutPlan
    c:enterCombat()
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.view.boxes[1].frame:IsShown(), false, "the box hides, and its aura box with it")
    eq(D.container(c, Dispel, 1).frame:IsVisible(), false)
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    Plan.SetScreen(1241.21, 698.18)
    Team.Place()
    eq(D.said(c, "waits for the fight to end (the signs move then)"), 1)
    local button = D.container(c, Dispel, 1).groups.peDispel.frames[1]
    eq(button:GetWidth(), 66, "sized in a fight")
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(button:GetWidth(), 51)
    eq(D.container(c, Dispel, 3).groups.peDispel.layout.elementWidth, 51)
    eq(D.rect(c, D.container(c, Dispel, 2).frame)[1], D.rect(c, Team.view.boxes[2].frame)[1], "the aura box moved with its box")
    c:enterCombat()
    PE.db.options.ctrlLayout.b25Party = 0
    PE.Batch.Changed("b25Party")
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(D.events(c), {})
    eq(D.said(c, "off: the teammate boxes are off"), 1)
    Plan.SetScreen()
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dispel: with the constant the other way the aura boxes stand on UIParent at the boxes' spots and are off in a raid", function()
    local c, PE, Team, Dispel = D.new({ before = function(_, PE) PE.TeamDispel.ON_BOX = false end })
    for i = 1, 4 do
        local a = D.container(c, Dispel, i)
        eq(c._state(a.frame).parent, c.UIParent)
        local l, bottom = Team.Spot(i)
        eq({ a.frame:GetPoint(1) }, { "BOTTOMLEFT", c.UIParent, "BOTTOMLEFT", l, bottom })
    end
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(D.container(c, Dispel, 1).groups.peDispel.enabled, false)
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(D.container(c, Dispel, 1).groups.peDispel.enabled, true)
    PE.LayoutPlan.session = { arrange = 1, offsets = {}, charOffsets = { ["teammate 2"] = { x = 6, y = 3 } } }
    Team.Place()
    local l, bottom = Team.Spot(2)
    eq({ select(4, D.container(c, Dispel, 2).frame:GetPoint(1)) }, { l, bottom })
    PE.LayoutPlan.session = nil
    c:assertClean()
end)

test("dispel: an aura button that still takes the mouse after EnableMouse(false) is said once, hidden answers never printed", function()
    local c, PE, Team, Dispel = D.new({ setup = function(c) c.world.auraButtonKeepsMouse = true end })
    eq(D.said(c, "the sign may take taps: true"), 1)
    eq(D.said(c, "the sign takes no taps"), 0)
    local d = D.new({ setup = function(d)
        d.world.auraButtonKeepsMouse = true
        local secret = d:secret(true)
        d.world.auraButtonMouseAnswer = secret
    end })
    eq(D.said(d, "the sign may take taps: hidden"), 1)
    c:assertClean()
    d:assertClean()
end)

-- 0.32.1: the game's aura box hears UNIT_AURA for its unit only; nobody tells it that another
-- teammate now stands behind "party1". So at a group change each box is asked to draw again.
test("dispel: a teammate who moves up into a place that left does not keep the sign of the one before, in a fight too", function()
    local c, PE, Team, Dispel = D.new({ mates = { D.mate("Ana", { D.aura("Curse") }), D.mate("Bo") } })
    -- What the game shows on box i now (nothing is drawn by the test): the sign's picture, or nil.
    local function sign(i)
        local button = D.container(c, Dispel, i).groups.peDispel.frames[1]
        if not button:IsShown() then return nil end
        return c._state(c._state(button).aura.dispel[6].texture).atlas
    end
    c:advance(0.1)
    eq(sign(1), D.ATLAS.Curse, "Ana's curse")
    eq(sign(2), nil)
    eq(D.container(c, Dispel, 1).drawnFor.name, "Ana")
    -- Ana leaves: Bo is party1 now, box 1 stays shown, and no aura of Bo's changes.
    local before = #c:callsTo("AuraContainer:UpdateAllAuras")
    c.world.units.party1, c.world.units.party2 = c.world.units.party2, nil
    c:fire("GROUP_ROSTER_UPDATE")
    eq(#c:callsTo("AuraContainer:UpdateAllAuras"), before + 4, "each of the four boxes is asked once")
    c:advance(0.1)
    eq(Team.view.boxes[1].frame:IsShown(), true)
    eq(D.container(c, Dispel, 1).drawnFor.name, "Bo", "box 1 still shows the auras of the one who left")
    eq(sign(1), nil, "Bo carries Ana's sign")
    -- In a fight: Cy joins poisoned as party2, then Bo leaves and Cy moves up.
    c:enterCombat()
    c.world.units.party2 = D.mate("Cy", { D.aura("Poison") })
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq({ sign(1), sign(2) }, { nil, D.ATLAS.Poison })
    c.world.units.party1, c.world.units.party2 = c.world.units.party2, nil
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq({ sign(1), sign(2) }, { D.ATLAS.Poison, nil }, "in a fight")
    eq(#c.blocked, 0)
    c:leaveCombat()
    -- A placing asks nothing: only a group change does.
    before = #c:callsTo("AuraContainer:UpdateAllAuras")
    Team.Place()
    eq(#c:callsTo("AuraContainer:UpdateAllAuras"), before, "asked at a placing")
    -- Switched Off: the boxes are not asked.
    D.set(PE, false)
    before = #c:callsTo("AuraContainer:UpdateAllAuras")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(#c:callsTo("AuraContainer:UpdateAllAuras"), before, "asked while Off")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dispel: a refused UpdateAllAuras is said once and nothing else stops", function()
    local c, PE, Team, Dispel = D.new({ mates = { D.mate("Ana", { D.aura("Curse") }), D.mate("Bo") } })
    for i = 1, 4 do
        rawset(Dispel.view.game.frames[i], "UpdateAllAuras", function() error("not now") end)
    end
    c:fire("GROUP_ROSTER_UPDATE")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(D.said(c, "the game's boxes could not be asked to draw again: not now"), 1)
    eq(#PE.errors, 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Our own read: the log, and the fallback
---------------------------------------------------------------------------

test("dispel: the game's box refused, our read draws each of the four kinds on the box and clears it when dispelled", function()
    local c, PE, Team, Dispel = D.new({ box = false })
    local want, mode, why = Dispel.Status()
    eq({ want, mode }, { true, "ours" })
    check(type(why) == "string" and #why > 0, "no reason")
    local refusedLines = 0
    for _, l in ipairs(D.lines(c)) do
        if l:find("^the game's box refused: ") and l:find(", drawn by us$") then refusedLines = refusedLines + 1 end
    end
    eq(refusedLines, 1)
    c:advance(0.1)
    eq(D.ours(c, Dispel, 1), nil, "nothing to dispel")
    for _, kind in ipairs({ "Magic", "Curse", "Poison", "Disease" }) do
        c.world.units.party1.auras = { { name = "Wound" }, D.aura(kind) }
        D.changed(c, "party1")
        local col = D.COLOUR[kind]
        eq(D.ours(c, Dispel, 1), { col[1], col[2], col[3], 0.25, D.ATLAS[kind] }, kind)
        eq(D.ours(c, Dispel, 2), nil)
    end
    -- Our drawing is a plain frame of ours on the box, over its fills, that takes no taps.
    local o = Dispel.view.ours[1]
    local box = Team.view.boxes[1].frame
    eq(c._state(o.frame).parent, box)
    eq(D.rect(c, o.frame), D.rect(c, box))
    eq(o.frame:GetFrameLevel(), box:GetFrameLevel() + 5)
    eq(c._state(o.frame).mouse, nil)
    eq(c._state(o.edges[1]).height, 2)
    eq({ o.sign:GetWidth(), o.sign:GetHeight() }, { 14, 14 })
    -- A kind that is none of the four: the game's colour, no picture.
    c.world.units.party1.auras = { { name = "Cut", dispelName = "Bleed", canDispel = true } }
    D.changed(c, "party1")
    eq(D.ours(c, Dispel, 1), { 0.8, 0.0, 0.0, 0.25, false })
    -- Dispelled.
    c.world.units.party1.auras = {}
    D.changed(c, "party1")
    eq(D.ours(c, Dispel, 1), nil)
    -- A client without the game's colours: our own.
    c.env.AuraUtil.GetAuraBorderColor = nil
    c.world.units.party2.auras = { D.aura("Curse") }
    D.changed(c, "party2")
    eq(D.ours(c, Dispel, 2), { 0.6, 0.0, 1.0, 0.25, D.ATLAS.Curse })
    eq(#PE.errors, 0, "an error for the player")
    eq(T.chatLines(c), {})
    c:assertClean()
end)

test("dispel: a read refused in a fight clears the sign, is said once, and that teammate is not read again until the fight ends", function()
    local c, PE, Team, Dispel = D.new({ box = false, mates = { D.mate("Ana", { D.aura("Magic") }), D.mate("Bo") },
        setup = function(c) c.world.auraFightRaises = true end })
    c:advance(0.1)
    eq(D.ours(c, Dispel, 1)[5], D.ATLAS.Magic, "shown out of a fight")
    eq(D.said(c, "party1 read plain, out of one"), 1)
    eq(D.said(c, "party2 read none, out of one"), 1)
    c:enterCombat()
    local before = #c:callsTo(D.READ)
    D.changed(c, "party1")
    eq(#c:callsTo(D.READ), before + 1)
    eq(D.ours(c, Dispel, 1), nil, "the sign stayed after a refused read")
    eq(D.said(c, "party1 read refused, in a fight"), 1)
    -- No more reads of party1 in this fight; party2 is still tried once.
    D.changed(c, "party1")
    D.changed(c, "party1")
    eq(#c:callsTo(D.READ), before + 1, "read again in the same fight")
    D.changed(c, "party2")
    D.changed(c, "party2")
    eq(#c:callsTo(D.READ), before + 2)
    eq(D.said(c, "party2 read refused, in a fight"), 1)
    local errorLines = 0
    for _, l in ipairs(D.lines(c)) do if l:find("^the read's error: ") then errorLines = errorLines + 1 end end
    eq(errorLines, 1)
    eq(#PE.errors, 0)
    -- The fight ends: read again, and the sign is back.
    c:leaveCombat()
    c:advance(0.1)
    eq(D.ours(c, Dispel, 1)[5], D.ATLAS.Magic)
    -- The next fight tries again, once.
    c:enterCombat()
    D.changed(c, "party1")
    eq(D.ours(c, Dispel, 1), nil)
    eq(D.said(c, "party1 read refused, in a fight"), 1, "said once a session")
    c:leaveCombat()
    c:assertClean()
end)

test("dispel: hidden aura values clear the sign, are never compared or printed, and stop the reads for that fight", function()
    local c, PE, Team, Dispel = D.new({ box = false, mates = { D.mate("Ana", { D.aura("Curse") }) } })
    c:advance(0.1)
    eq(D.ours(c, Dispel, 1)[5], D.ATLAS.Curse)
    c:enterCombat()
    c:restrict(true)
    local before = #c:callsTo(D.READ)
    D.changed(c, "party1")
    eq(D.ours(c, Dispel, 1), nil, "a hidden kind left the sign")
    eq(D.said(c, "party1 read hidden, in a fight"), 1)
    D.changed(c, "party1")
    eq(#c:callsTo(D.READ), before + 1)
    -- The aura itself hidden, and a hidden unit in the event.
    c:restrict(false)
    c:leaveCombat()
    c:advance(0.1)
    eq(D.ours(c, Dispel, 1)[5], D.ATLAS.Curse)
    c.world.auraWhole = true
    c:fire("UNIT_AURA", c:secret("party1"), {})
    c:advance(0.1)
    eq(D.ours(c, Dispel, 1), nil)
    eq(D.said(c, "party1 read hidden, out of one"), 1)
    c.world.auraWhole = false
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not line:find("<secret>", 1, true) and not line:find("table: ", 1, true), "a hidden value in the log: " .. line)
    end
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- Reading the source, as teamboxes_test.lua does: a value the game may hide may be compared only
-- after a test of it with IsSecret, Nothing or PlainNumber earlier in the same function.
test("dispel: TeamDispel.lua never compares a value the game may hide before testing it", function()
    local f = assert(io.open(T.addonDir .. "/TeamDispel.lua", "rb"))
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = " " .. (line:gsub("%-%-.*$", "")) .. " " end
    f:close()
    local WATCHED = { "aura", "name", "unit", "colour", "r", "g", "b" }
    local OPS = { "==", "~=", "<=", ">=", "<", ">", "%+", "%*", "/", "%.%." }
    local bad = {}
    for i, line in ipairs(lines) do
        for _, v in ipairs(WATCHED) do
            local hit = false
            for _, op in ipairs(OPS) do
                if line:find("[^%.%w_\"]" .. v .. "%s*" .. op) or line:find(op .. "%s*" .. v .. "[^%w_\"]") then hit = true end
            end
            if hit then
                local tested = false
                for k = i, 1, -1 do
                    for _, guard in ipairs({ "IsSecret%(", "Nothing%(", "PlainNumber%(" }) do
                        if lines[k]:find(guard .. v .. "%)") then tested = true end
                    end
                    if tested or lines[k]:find("[^%w_]function[^%w_]") then break end
                end
                if not tested then bad[#bad + 1] = "TeamDispel.lua:" .. i .. ": " .. v .. " in" .. line end
            end
        end
    end
    eq(bad, {}, "a value the game may hide is compared before it is tested")
end)

test("dispel: many aura events in one frame are one read for each teammate, and nothing ticks in between", function()
    local c, PE, Team, Dispel = D.new({ mates = { D.mate("Ana"), D.mate("Bo"), D.mate("Cy") } })
    c:advance(0.1)
    eq(D.onUpdates(c), 0, "an OnUpdate while nothing waits")
    local before = #c:callsTo(D.READ)
    for _ = 1, 5 do c:fire("UNIT_AURA", "party1", {}) end
    for _ = 1, 3 do c:fire("UNIT_AURA", "party3", {}) end
    c:fire("UNIT_AURA", "player", {})
    c:fire("UNIT_AURA", "target", {})
    eq(#c:callsTo(D.READ), before, "read before the next frame")
    eq(D.onUpdates(c), 1)
    c:advance(0.1)
    eq(#c:callsTo(D.READ), before + 2)
    local calls = c:callsTo(D.READ)
    eq({ calls[#calls - 1].args[1], calls[#calls].args[1], calls[#calls].args[2], calls[#calls].args[3] },
        { "party1", "party3", 1, "HARMFUL|RAID" })
    eq(D.onUpdates(c), 0)
    local ticks = c.stats.addonOnUpdate
    c:advance(2)
    local mine = 0
    for _, rec in ipairs(D.frames(c)) do if rec.scripts.OnUpdate then mine = mine + 1 end end
    eq(mine, 0, "an OnUpdate of ours stays")
    eq(#c:callsTo(D.READ), before + 2, "a read without an event")
    -- A group change reads every teammate again, once.
    c:fire("GROUP_ROSTER_UPDATE")
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq(#c:callsTo(D.READ), before + 5, "the three who are there, and not the empty place")
    check(ticks ~= nil)
    c:assertClean()
end)

-- 0.32.1: our own read only where it can matter.
test("dispel: in a raid no teammate is read, and back in a party they are read again", function()
    local c, PE, Team, Dispel = D.new({ group = "raid", mates = { D.mate("Ana", { D.aura("Magic") }), D.mate("Bo") } })
    c:advance(0.1)
    c:fire("UNIT_AURA", "party1", {})
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    c:enterCombat()
    D.changed(c, "party2")
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo(D.READ), 0, "read in a raid")
    for _, l in ipairs(D.lines(c)) do check(not l:find(" read ", 1, true), "a read line in a raid: " .. l) end
    eq(Dispel.view.counts.Magic, 0)
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq(#c:callsTo(D.READ), 2)
    eq(Dispel.view.counts.Magic, 1)
    -- Alone (not in a group): nothing is read either.
    c.world.group = "none"
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq(#c:callsTo(D.READ), 2, "read while not in a group")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dispel: an empty place is not read and gets no log line; a teammate who leaves loses his sign", function()
    local c, PE, Team, Dispel = D.new({ box = false, mates = { D.mate("Ana"), D.mate("Bo", { D.aura("Poison") }) } })
    c:advance(0.1)
    eq(#c:callsTo(D.READ), 2, "only the two who are there")
    c:fire("UNIT_AURA", "party3", {})
    c:fire("UNIT_AURA", "party4", {})
    c:advance(0.1)
    eq(#c:callsTo(D.READ), 2, "an empty place was read")
    eq(D.said(c, "party1 read none, out of one"), 1)
    eq(D.said(c, "party2 read plain, out of one"), 1)
    for _, l in ipairs(D.lines(c)) do
        check(not l:find("^party[34] "), "a line for an empty place: " .. l)
    end
    eq(D.ours(c, Dispel, 2)[5], D.ATLAS.Poison)
    -- Bo leaves: his place is not read, and what was seen there goes.
    c.world.units.party2 = nil
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq(#c:callsTo(D.READ), 3, "party1 again, and nobody else")
    eq(Dispel.view.seen[2], nil)
    eq(D.ours(c, Dispel, 2), nil)
    -- An answer of UnitExists that is hidden or refused: the read is made as before.
    c.world.unitAnswerHidden.UnitExists = true
    D.changed(c, "party3")
    eq(#c:callsTo(D.READ), 4, "not read while it is not known whether the teammate is there")
    c.world.unitAnswerHidden.UnitExists = nil
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dispel: the session's signs are counted from plain reads and said when the boxes stop", function()
    local c, PE, Team, Dispel, Slim = D.new({})
    c:advance(0.1)
    c.world.units.party1.auras = { D.aura("Magic") }
    D.changed(c, "party1")
    D.changed(c, "party1") -- the same sign again is not counted again
    c.world.units.party1.auras = {}
    D.changed(c, "party1")
    c.world.units.party1.auras = { D.aura("Magic") }
    D.changed(c, "party1")
    c.world.units.party2.auras = { D.aura("Disease") }
    D.changed(c, "party2")
    eq(Dispel.view.counts, { Magic = 2, Curse = 0, Poison = 0, Disease = 1 })
    eq(D.ours(c, Dispel, 1), nil, "drawn by us although the game draws")
    Slim:Stop()
    eq(D.said(c, "signs this session: magic 2, curse 0, poison 0, disease 1"), 1)
    eq(D.events(c), {})
    eq(D.onUpdates(c), 0)
    -- Nothing new since: not said again.
    check(Slim:Start() == true)
    Slim:Stop()
    eq(D.said(c, "signs this session: magic 2, curse 0, poison 0, disease 1"), 1)
    c:assertClean()
end)

test("dispel: the row sits after Tap a teammate to target, experimental, and says what it needs", function()
    local c, PE = T.new({ saved = { options = { ctrlLayout = { slim = 1, b25Party = 1 } } } })
    local mod = PE:GetModule("ctrlLayout")
    local at, row
    for i, o in ipairs(mod.options) do if o.key == "teamDispel" then at, row = i, o end end
    check(row, "no row")
    eq(mod.options[at - 1].key, "teamTaps")
    eq(row.label, "Show what you can dispel")
    eq(row.help, "A teammate's box takes the colour of a harmful effect your character can remove "
        .. "(magic blue, curse purple, poison green, disease brown), with a small sign in its corner. Needs Teammate boxes.")
    eq({ row.experimental, row.guide }, { true, false })
    eq(row.value(mod), nil)
    PE.db.options.ctrlLayout.b25Party = 0
    eq(row.value(mod), "Needs Teammate boxes")
    c:assertClean()
end)

test("dispel and taps together: the tap button lies over the sign, and both follow the boxes", function()
    local c, PE, Team, Dispel = D.new({ rows = { teamTaps = 1 } })
    local Taps = PE.TeamTaps
    eq(#Taps.view.buttons, 4)
    for i = 1, 4 do
        local tap = Taps.view.buttons[i].frame
        local a = D.container(c, Dispel, i)
        check(tap:GetFrameLevel() > a.frame:GetFrameLevel() + 1, "the sign lies over the tap button")
        eq({ Team.view.boxes[i].frame:IsProtected() }, { false, false }, "box " .. i)
        eq({ a.frame:IsProtected() }, { false, false }, "aura box " .. i)
    end
    c:enterCombat()
    c.world.units.party3 = D.mate("Cy", { D.aura("Poison") })
    c:fire("GROUP_ROSTER_UPDATE")
    c:click(Taps.view.buttons[3].frame)
    eq(c.targeted, "party3")
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- 0.33.1 (spec docs/superpowers/specs/2026-12-29-0.33.1-lighter.md, section 6): the read's log
-- line is built once for each teammate, result and fight state; the log has the same lines.
test("lighter 6: a sign that comes and goes many times writes each read line once, in and out of a fight", function()
    local c, PE = D.new({ mates = { D.mate("Ana"), D.mate("Bo") } })
    c:advance(0.1)
    for _ = 1, 4 do
        c.world.units.party1.auras = { D.aura("Magic") }
        c:fire("UNIT_AURA", "party1")
        c:advance(0.1)
        c.world.units.party1.auras = nil
        c:fire("UNIT_AURA", "party1")
        c:advance(0.1)
    end
    eq(D.said(c, "party1 read plain, out of one"), 1)
    eq(D.said(c, "party1 read none, out of one"), 1)
    c:enterCombat()
    for _ = 1, 3 do
        c.world.units.party1.auras = { D.aura("Curse") }
        c:fire("UNIT_AURA", "party1")
        c:advance(0.1)
        c.world.units.party1.auras = nil
        c:fire("UNIT_AURA", "party1")
        c:advance(0.1)
    end
    eq(D.said(c, "party1 read plain, in a fight"), 1)
    eq(D.said(c, "party1 read none, in a fight"), 1)
    eq(D.said(c, "party1 read plain, out of one"), 1, "the earlier line was written again")
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- 0.35.0 (1.5, review): lifted over a second row of the game's small timer icons, boxes 3 and 4 are
-- shorter (they end a gap under the ammo and shard count); each box's aura buttons take that box's
-- own size, and take the full size again when the boxes drop. Once synced, nothing is pending.
function D.viewer(c, n)
    local v = c.env.CreateFrame("Frame", "UtilityCooldownViewer", c.env.UIParent)
    rawset(c.env, "UtilityCooldownViewer", v)
    D.icons = {}
    D.icon(c, v, n, true)
    return v
end

function D.icon(c, v, n, quiet)
    for i = 1, math.max(n, #D.icons) do
        local icon = D.icons[i]
        if not icon then
            icon = c.env.CreateFrame("Frame", nil, v)
            D.icons[i] = icon
        end
        rawset(icon, "layoutIndex", i <= n and i or nil)
        if i <= n then icon:Show() else icon:Hide() end
    end
    if not quiet then c:script(v, "OnSizeChanged", 258, 24) end
end

-- The sizes box i's aura buttons have, each size once.
function D.sizes(Dispel, i)
    local out, seenSize = {}, {}
    for _, b in ipairs(Dispel.view.game.buttons[i]) do
        local key = b:GetWidth() .. "x" .. b:GetHeight()
        if not seenSize[key] then
            seenSize[key] = true
            out[#out + 1] = { b:GetWidth(), b:GetHeight() }
        end
    end
    return out
end

test("dispel 0.35: lifted boxes of their own height keep their aura buttons at that size, and full size again when they drop", function()
    local v
    local c, PE, Team, Dispel = D.new({ mates = { D.mate("Ana"), D.mate("Bo"), D.mate("Cy"), D.mate("Di") },
        rows = { ammoCount = 1 }, setup = function(c2) v = D.viewer(c2, 0) end })
    local Plan = PE.LayoutPlan
    local T = Plan.B25.team
    eq(D.sizes(Dispel, 3), { { 66, T.h } })
    D.icon(c, v, Plan.UtilityLimit() + 1)
    local _, _, w3, h3 = Team.Spot(3)
    check(h3 < T.h, "box 3 is not shorter while lifted: " .. tostring(h3))
    eq(D.sizes(Dispel, 1), { { 66, T.h } }, "box 1 keeps the full size")
    eq(D.sizes(Dispel, 3), { { w3, h3 } }, "box 3's buttons")
    eq(D.container(c, Dispel, 3).groups.peDispel.layout.elementHeight, h3)
    eq(D.container(c, Dispel, 1).groups.peDispel.layout.elementHeight, T.h)
    -- Synced: nothing waits any more (in a fight a pending move would be said).
    c:enterCombat()
    Dispel.Sync()
    Team.Place()
    eq(D.said(c, "waits for the fight to end (the signs move then)"), 0, "a move still pending once synced")
    c:leaveCombat()
    -- The drop: every box's buttons at the full size again.
    D.icon(c, v, Plan.UtilityLimit())
    for i = 1, 4 do
        eq(D.sizes(Dispel, i), { { 66, T.h } }, "box " .. i .. " after the drop")
        eq(D.container(c, Dispel, i).groups.peDispel.layout.elementHeight, T.h, "box " .. i .. " layout")
    end
    eq(#c.blocked, 0)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
