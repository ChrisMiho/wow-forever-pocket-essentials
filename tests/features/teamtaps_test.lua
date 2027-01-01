-- Rules for "Tap a teammate to target" of 0.32.0 (TeamTaps.lua, option teamTaps).
-- Source: docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md, §2 and §4.
-- Fresh client and addon per test; PE.SlimBars is started directly, as in teamboxes_test.lua.
-- The stand-in refuses every protected call on a unit button in a fight (and on a frame that
-- carries one or that one is anchored to) and keeps it in c.blocked, so "c.blocked stays empty"
-- is the proof that nothing protected is touched in a fight. Whether the game's unit watch and
-- click do on the device what its source says only the device can show.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local Tp = {}

function Tp.saved(rows)
    local ctrl = {}
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    return { options = { ctrlLayout = ctrl } }
end

function Tp.mate(name)
    return { name = name, level = 10, health = 75, healthMax = 100, power = 40, powerMax = 100, powerToken = "MANA" }
end

-- A client in a party with `mates`, Teammate boxes On, the option as o.taps says (default On),
-- the Debug log on, Slim bars started. Returns c, PE, Team, Taps, Slim.
function Tp.new(o)
    o = o or {}
    local rows = { b25Party = o.boxes == false and 0 or 1, teamTaps = o.taps == false and 0 or 1 }
    local c, PE = T.new({ saved = Tp.saved(rows), setup = function(c)
        c:addUnitFrames()
        c.world.group = o.group or "party"
        for i, u in ipairs(o.mates or { Tp.mate("Ana"), Tp.mate("Bo") }) do c.world.units["party" .. i] = u end
        if o.setup then o.setup(c) end
    end })
    PE:SetDebug(true)
    check(type(PE.TeamTaps) == "table", "PE.TeamTaps is missing")
    if o.start ~= false then check(PE.SlimBars:Start() == true, "Slim bars did not start") end
    return c, PE, PE.TeamBoxes, PE.TeamTaps, PE.SlimBars
end

-- The option's row changed, as its OnChange does it.
function Tp.set(PE, key, on)
    PE.db.options.ctrlLayout[key] = on and 1 or 0
    local mod = PE:GetModule("ctrlLayout")
    if type(mod.opts) == "table" then mod.opts[key] = on and 1 or 0 end
    PE.TeamTaps.Sync()
end

function Tp.row(PE, key, on)
    PE.db.options.ctrlLayout[key] = on and 1 or 0
    PE.Batch.Changed(key)
end

function Tp.frames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "TeamTaps.lua" then out[#out + 1] = rec end
    end
    return out
end

-- The "taps:" debug lines, in order.
function Tp.lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ party: taps: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

function Tp.said(c, text)
    local n = 0
    for _, l in ipairs(Tp.lines(c)) do if l == text then n = n + 1 end end
    return n
end

function Tp.rect(c, region)
    local l, r, t, b = c._rect(region)
    return { l, b, r - l, t - b }
end

function Tp.button(Taps, i) return Taps.view.buttons[i] end

function Tp.shown(Taps)
    local out = {}
    for i = 1, 4 do out[i] = Tp.button(Taps, i).frame:IsShown() end
    return out
end

-- No box, guard or holder of TeamBoxes.lua or SlimBars.lua counts as protected, and nothing of
-- ours is a child of a button or anchored to one.
function Tp.plain(c, Taps)
    local isButton = {}
    for i = 1, #Taps.view.buttons do isButton[Tp.button(Taps, i).frame] = true end
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile and not isButton[rec.frame] then
            eq({ rec.frame:IsProtected() }, { false, false }, "a frame of " .. rec.addonFile .. " counts as protected")
            check(not isButton[rec.parent], "a frame of " .. rec.addonFile .. " is a child of a button")
            for _, p in ipairs(rec.points) do
                check(not isButton[p.rel], "a frame of " .. rec.addonFile .. " is anchored to a button")
            end
        end
    end
end

---------------------------------------------------------------------------
-- Off
---------------------------------------------------------------------------

test("taps: Off since login, no frame is made, nothing is registered, and a tap on a box targets nobody", function()
    local c, PE, Team, Taps = Tp.new({ taps = false })
    eq(Team.Shown(), 2)
    c:fire("GROUP_ROSTER_UPDATE")
    Team.Place()
    c:enterCombat()
    c:fire("GROUP_ROSTER_UPDATE")
    c:leaveCombat()
    eq(#Tp.frames(c), 0, "frames made")
    eq(#Taps.view.buttons, 0)
    eq(#c:callsTo("RegisterUnitWatch"), 0)
    eq(#c:callsTo("UnregisterUnitWatch"), 0)
    eq(next(c.unitWatch), nil)
    eq(#Tp.lines(c), 0, "a taps line")
    eq({ Taps.Status() }, { false, false })
    -- The boxes as before: plain frames with their guards.
    for i = 1, 4 do
        local b = Team.view.boxes[i]
        eq({ b.frame:IsProtected() }, { false, false })
        eq(c._state(b.guard).mouse, true)
    end
    eq(#c:callsTo("TargetUnit"), 0)
    c:assertClean()
    -- The default is Off, and the option is saved with the layout's others.
    local d, PEd = T.new({})
    eq(PEd:GetModule("ctrlLayout").defaults.teamTaps, 0)
    eq(PEd.LayoutPlan.DEFAULTS.teamTaps, 0)
    d:assertClean()
end)

test("taps: On without Teammate boxes, or without Slim bars running, makes nothing", function()
    local c, PE, Team, Taps = Tp.new({ boxes = false })
    eq(#Tp.frames(c), 0)
    eq({ Taps.Status() }, { false, false })
    local c2, PE2, _, Taps2 = Tp.new({ start = false })
    Taps2.Sync()
    eq(#Tp.frames(c2), 0)
    eq(#c2:callsTo("RegisterUnitWatch"), 0)
    c:assertClean()
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- On
---------------------------------------------------------------------------

test("taps: On makes four protected buttons on UIParent at the boxes' rectangles, with the unit, the target action and left clicks", function()
    local c, PE, Team, Taps = Tp.new({})
    local recs = Tp.frames(c)
    eq(#recs, 4, "frames made by TeamTaps.lua")
    eq(#Taps.view.buttons, 4)
    for i = 1, 4 do
        local b = Tp.button(Taps, i)
        local f, rec = b.frame, c._state(b.frame)
        local box = Team.view.boxes[i]
        eq(rec.type, "Button")
        eq({ f:IsProtected() }, { true, true }, "button " .. i)
        eq(rec.parent, c.UIParent, "button " .. i .. " parent")
        -- One anchor: UIParent's BOTTOMLEFT with the plan's numbers.
        eq(#rec.points, 1)
        local l, bottom, w, h = Team.Spot(i)
        eq({ f:GetPoint(1) }, { "BOTTOMLEFT", c.UIParent, "BOTTOMLEFT", l, bottom }, "button " .. i .. " anchor")
        eq({ f:GetWidth(), f:GetHeight() }, { w, h })
        eq(Tp.rect(c, f), Tp.rect(c, box.frame), "button " .. i .. " covers its box")
        eq(rec.attributes.unit, "party" .. i)
        eq(rec.attributes["*type1"], "target")
        eq(rec.attributes.menu, nil, "no menu")
        eq(rec.attributes.type2, nil)
        eq(rec.attributes["*type2"], nil)
        eq(rec.clicks, { "LeftButtonUp" })
        eq(f:GetFrameStrata(), "MEDIUM")
        eq(f:GetFrameLevel(), box.frame:GetFrameLevel() + 10, "above the box and its guard")
        check(f:GetFrameLevel() > box.guard:GetFrameLevel(), "under the box's guard")
        check(f:GetFrameLevel() > PE.SlimBars.view.guards.party:GetFrameLevel(), "under the party frames' guard")
        eq(rec.scripts.PreClick, nil, "no PreClick")
        eq(rec.scripts.OnClick, nil, "the click is the game's")
        check(type(rec.scripts.PostClick) == "function", "no PostClick")
        eq(c.unitWatch[f], true, "button " .. i .. " is with the unit watch")
    end
    -- Shown by the game: two teammates, two buttons.
    eq(Tp.shown(Taps), { true, true, false, false })
    eq(#c:callsTo("RegisterUnitWatch"), 4)
    eq({ Taps.Status() }, { true, true })
    eq(Tp.said(c, "4 buttons made"), 1)
    eq(Tp.said(c, "on: a tap on a box targets that teammate"), 1)
    Tp.plain(c, Taps)
    -- The guards stay.
    for i = 1, 4 do eq(c._state(Team.view.boxes[i].guard).mouse, true) end
    c:assertClean()
end)

test("taps: a tap targets that teammate, out of a fight and in one, and is counted in the log", function()
    local c, PE, Team, Taps = Tp.new({})
    c:click(Tp.button(Taps, 2).frame)
    eq(#c:callsTo("TargetUnit"), 1)
    eq(c:callsTo("TargetUnit")[1].args[1], "party2")
    eq(Tp.said(c, "tap on party2 (1), out of one, target changed"), 1)
    c:enterCombat()
    c:click(Tp.button(Taps, 1).frame)
    c:click(Tp.button(Taps, 2).frame)
    eq(c.targeted, "party2")
    eq(#c:callsTo("TargetUnit"), 3)
    eq(Tp.said(c, "tap on party1 (1), in a fight"), 1)
    eq(Tp.said(c, "tap on party2 (2), in a fight"), 1)
    eq(#c.blocked, 0)
    c:leaveCombat()
    -- The first twenty taps on a unit are each said, then every tenth.
    for _ = 1, 30 do c:click(Tp.button(Taps, 1).frame) end
    eq(Tp.button(Taps, 1).taps, 31)
    eq(Tp.said(c, "tap on party1 (20), out of one, target changed"), 1)
    eq(Tp.said(c, "tap on party1 (21), out of one, target changed"), 0)
    eq(Tp.said(c, "tap on party1 (30), out of one, target changed"), 1)
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- 0.32.1: the line also says whether the tap did its work, out of a fight only (in a fight the
-- comparison of two units may be hidden, so it is not asked).
test("taps: out of a fight the line says whether the target is that teammate now; in a fight nothing is compared", function()
    local c, PE, Team, Taps = Tp.new({})
    c:click(Tp.button(Taps, 1).frame)
    eq(Tp.said(c, "tap on party1 (1), out of one, target changed"), 1)
    -- 0.35.0: the teammate boxes' gold edge asks the same about each shown box when the target
    -- changes (TeamBoxes.lua); the tap's own question is the last one.
    local last = c:callsTo("UnitIsUnit")
    eq({ last[#last].args[1], last[#last].args[2] }, { "target", "party1" })
    -- The click arrived and the target stayed: said.
    c.world.tapTargetsNobody = true
    c:click(Tp.button(Taps, 2).frame)
    eq(Tp.said(c, "tap on party2 (1), out of one, target not changed"), 1)
    c.world.tapTargetsNobody = nil
    -- In a fight: no comparison, and the line ends as before.
    c:enterCombat()
    c:restrict(true)
    local before = #c:callsTo("UnitIsUnit")
    c:click(Tp.button(Taps, 2).frame)
    eq(#c:callsTo("UnitIsUnit"), before, "units compared in a fight")
    eq(Tp.said(c, "tap on party2 (2), in a fight"), 1)
    c:restrict(false)
    c:leaveCombat()
    -- A hidden or refused answer out of a fight is never compared or printed.
    c.world.unitAnswerHidden.UnitIsUnit = true
    c:click(Tp.button(Taps, 2).frame)
    eq(Tp.said(c, "tap on party2 (3), out of one, target not known"), 1)
    c.world.unitAnswerHidden.UnitIsUnit = nil
    c.world.unitCallFails.UnitIsUnit = true
    c:click(Tp.button(Taps, 2).frame)
    eq(Tp.said(c, "tap on party2 (4), out of one, target not known"), 1)
    c.world.unitCallFails.UnitIsUnit = nil
    for _, l in ipairs(Tp.lines(c)) do check(not l:find("<secret>", 1, true), "a hidden value in the log: " .. l) end
    -- Past the first twenty only every tenth tap is said, and only then are the units compared.
    for _ = 1, 16 do c:click(Tp.button(Taps, 2).frame) end
    before = #c:callsTo("UnitIsUnit")
    for _ = 1, 9 do c:click(Tp.button(Taps, 2).frame) end
    eq(#c:callsTo("UnitIsUnit"), before, "compared for a tap that is not said")
    c:click(Tp.button(Taps, 2).frame)
    eq(Tp.said(c, "tap on party2 (30), out of one, target changed"), 1)
    -- With the Debug log off nothing is compared.
    PE:SetDebug(false)
    before = #c:callsTo("UnitIsUnit")
    c:click(Tp.button(Taps, 1).frame)
    eq(#c:callsTo("UnitIsUnit"), before, "compared with the log off")
    eq(#PE.errors, 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- In a fight nothing protected is touched
---------------------------------------------------------------------------

test("taps: switched On in a fight, nothing is made until the fight ends", function()
    local c, PE, Team, Taps = Tp.new({ taps = false })
    c:enterCombat()
    Tp.set(PE, "teamTaps", true)
    Tp.set(PE, "teamTaps", true)
    eq(#Tp.frames(c), 0, "made in a fight")
    eq(#c:callsTo("RegisterUnitWatch"), 0)
    eq(Tp.said(c, "waits for the fight to end (the buttons are made then)"), 1)
    eq({ Taps.Status() }, { true, false })
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(#Tp.frames(c), 4)
    eq(Tp.shown(Taps), { true, true, false, false })
    eq(Tp.said(c, "4 buttons made"), 1)
    Tp.plain(c, Taps)
    c:assertClean()
end)

test("taps: switched Off in a fight, a tap still targets until the fight ends; then the buttons are hidden and unwatched", function()
    local c, PE, Team, Taps = Tp.new({})
    c:enterCombat()
    Tp.set(PE, "teamTaps", false)
    eq(Tp.shown(Taps), { true, true, false, false }, "hidden in a fight")
    eq(#c:callsTo("UnregisterUnitWatch"), 0)
    c:click(Tp.button(Taps, 1).frame)
    eq(#c:callsTo("TargetUnit"), 1)
    eq(Tp.said(c, "waits for the fight to end (switched Off)"), 1)
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(Tp.shown(Taps), { false, false, false, false })
    eq(#c:callsTo("UnregisterUnitWatch"), 4)
    eq(next(c.unitWatch), nil)
    eq(Tp.said(c, "off: switched Off"), 1)
    -- Our own Hide is not said as the game's doing.
    for _, l in ipairs(Tp.lines(c)) do check(not l:find("hidden by the game", 1, true), "our Hide was said as the game's: " .. l) end
    -- A teammate joins while Off: nothing shows.
    c.world.units.party3 = Tp.mate("Cy")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Tp.shown(Taps), { false, false, false, false })
    -- On again: the same four buttons, no new frame.
    Tp.set(PE, "teamTaps", true)
    eq(#Tp.frames(c), 4)
    eq(Tp.shown(Taps), { true, true, true, false })
    eq(Tp.said(c, "4 buttons made"), 1)
    c:assertClean()
end)

test("taps: a teammate who joins or leaves in a fight is shown or hidden by the game, and the log says so once", function()
    local c, PE, Team, Taps = Tp.new({})
    c:enterCombat()
    c.world.units.party3 = Tp.mate("Cy")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Tp.shown(Taps), { true, true, true, false })
    eq(Team.Shown(), 3, "the box shows too")
    eq(Tp.rect(c, Tp.button(Taps, 3).frame), Tp.rect(c, Team.view.boxes[3].frame))
    c:click(Tp.button(Taps, 3).frame)
    eq(c.targeted, "party3")
    c.world.units.party3 = nil
    c:fire("GROUP_ROSTER_UPDATE")
    c.world.units.party3 = Tp.mate("Cy")
    c:fire("GROUP_ROSTER_UPDATE")
    c.world.units.party3 = nil
    c:advance(0.3)
    eq(Tp.shown(Taps), { true, true, false, false })
    eq(Tp.said(c, "party3 shown by the game (in a fight)"), 1)
    eq(Tp.said(c, "party3 hidden by the game (in a fight)"), 1)
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("taps: a raid formed in a fight leaves the buttons until it ends; out of a fight a raid hides them and a party brings them back", function()
    local c, PE, Team, Taps = Tp.new({})
    c:enterCombat()
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 0, "the boxes hide in a raid, in a fight too")
    eq(Tp.shown(Taps), { true, true, false, false }, "the buttons stay")
    eq(Tp.said(c, "waits for the fight to end (in a raid)"), 1)
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(Tp.shown(Taps), { false, false, false, false })
    eq(next(c.unitWatch), nil)
    eq(Tp.said(c, "off: in a raid"), 1)
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Tp.shown(Taps), { true, true, false, false })
    eq(#c:callsTo("RegisterUnitWatch"), 8)
    -- A raid out of a fight: at once.
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Tp.shown(Taps), { false, false, false, false })
    Tp.plain(c, Taps)
    c:assertClean()
end)

test("taps: Teammate boxes Off, or Slim bars stopping, in a fight: nothing is touched until it ends", function()
    local c, PE, Team, Taps, Slim = Tp.new({})
    c:enterCombat()
    Tp.row(PE, "b25Party", false)
    eq(Team.Active(), false)
    eq(Tp.shown(Taps), { true, true, false, false })
    eq(Tp.said(c, "waits for the fight to end (the teammate boxes are off)"), 1)
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(Tp.shown(Taps), { false, false, false, false })
    eq(Tp.said(c, "off: the teammate boxes are off"), 1)
    Tp.row(PE, "b25Party", true)
    eq(Tp.shown(Taps), { true, true, false, false })
    -- Slim bars stop (out of a fight): the buttons go with the boxes.
    Slim:Stop()
    eq(Tp.shown(Taps), { false, false, false, false })
    eq(next(c.unitWatch), nil)
    c:assertClean()
end)

test("taps: an Arrange move and a new screen size in a fight leave the buttons until it ends, then they stand on the boxes again", function()
    local c, PE, Team, Taps = Tp.new({})
    local Plan = PE.LayoutPlan
    local offsets = {}
    Plan.session = { arrange = 1, offsets = {}, charOffsets = offsets }
    local before = Tp.rect(c, Tp.button(Taps, 1).frame)
    c:enterCombat()
    offsets["teammate 1"] = { x = -4, y = 12 }
    Team.Place()
    eq(Tp.rect(c, Team.view.boxes[1].frame), { 13, 49, 66, 62 }, "the box moved (our own plain frame)")
    eq(Tp.rect(c, Tp.button(Taps, 1).frame), before, "the button moved in a fight")
    eq(Tp.said(c, "waits for the fight to end (the buttons move then)"), 1)
    -- The screen gets narrower in the same fight: the boxes are 51 wide.
    Plan.SetScreen(1241.21, 698.18)
    Team.Place()
    eq(Tp.rect(c, Team.view.boxes[2].frame)[3], 51)
    eq(Tp.rect(c, Tp.button(Taps, 2).frame)[3], 66, "the button was sized in a fight")
    eq(#c.blocked, 0)
    c:leaveCombat()
    for i = 1, 4 do
        eq(Tp.rect(c, Tp.button(Taps, i).frame), Tp.rect(c, Team.view.boxes[i].frame), "button " .. i .. " after the fight")
        eq(#c._state(Tp.button(Taps, i).frame).points, 1)
    end
    eq(Tp.rect(c, Tp.button(Taps, 1).frame), { 13, 49, 51, 62 })
    -- Out of a fight a move is followed at once.
    offsets["teammate 2"] = { x = 3, y = 0 }
    Team.Place()
    eq(Tp.rect(c, Tp.button(Taps, 2).frame), Tp.rect(c, Team.view.boxes[2].frame))
    Plan.SetScreen()
    Plan.session = nil
    Tp.plain(c, Taps)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Refused
---------------------------------------------------------------------------

test("taps: a client that refuses the template makes nothing, says why once, and shows the player nothing", function()
    local c, PE, Team, Taps = Tp.new({ setup = function(c) c.world.noSecureTemplate = true end })
    eq(#Taps.view.buttons, 0)
    local want, made, why = Taps.Status()
    eq({ want, made }, { true, false })
    check(type(why) == "string" and why:find("CreateFrame", 1, true), "no reason: " .. tostring(why))
    local refusedLines = 0
    for _, l in ipairs(Tp.lines(c)) do if l:find("^CreateFrame refused: ") then refusedLines = refusedLines + 1 end end
    eq(refusedLines, 1)
    -- Not tried again this session.
    c:fire("GROUP_ROSTER_UPDATE")
    Team.Place()
    eq(#c:callsTo("RegisterUnitWatch"), 0)
    eq(#PE.errors, 0, "an error for the player")
    eq(T.chatLines(c), {})
    eq(Team.Shown(), 2, "the boxes go on")
    c:assertClean()
end)

test("taps: the row sits after Fade teammates out of range, experimental, and says what it needs", function()
    local c, PE = T.new({ saved = Tp.saved({ slim = 1, b25Party = 1 }) })
    local mod = PE:GetModule("ctrlLayout")
    local at, row
    for i, o in ipairs(mod.options) do if o.key == "teamTaps" then at, row = i, o end end
    check(row, "no row")
    eq(mod.options[at - 1].key, "rangeFade")
    eq(row.label, "Tap a teammate to target")
    eq(row.help, "Tap a teammate's box to target that player, also in a fight. Needs Teammate boxes. "
        .. "Switched during a fight, it changes when the fight ends.")
    eq({ row.experimental, row.guide }, { true, false })
    eq(#row.choices, 2)
    eq(row.value(mod), nil)
    PE.db.options.ctrlLayout.b25Party = 0
    eq(row.value(mod), "Needs Teammate boxes")
    -- The Teammate boxes row no longer says a tap does not target.
    for _, o in ipairs(mod.options) do
        if o.key == "b25Party" then check(not o.help:find("does not target", 1, true), "the old help text: " .. o.help) end
    end
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
