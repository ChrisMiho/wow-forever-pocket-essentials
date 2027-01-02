-- Rules for the teammate boxes of 0.25.0 (TeamBoxes.lua, row b25Party).
-- Source: docs/superpowers/specs/2026-12-03-0.25.0-layout.md, item 1, and the plan's Task 5.
-- Fresh client and addon per test; PE.SlimBars is started directly (it starts the boxes at the
-- end of its own start, as it starts the marks). These prove the logic against the stand-in
-- client; whether the game's party frames take the see-through only the device can show.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local GREEN, GREY = { 0.10, 0.65, 0.20, 1 }, { 0.50, 0.50, 0.50, 1 }
local MANA, RAGE, ENERGY = { 0.20, 0.40, 1.00, 1 }, { 1.00, 0.00, 0.00, 1 }, { 1.00, 1.00, 0.00, 1 }
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_CONNECTION", "UNIT_NAME_UPDATE" }

local function near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

local function saved(rows)
    local ctrl = {}
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    return { options = { ctrlLayout = ctrl } }
end

local function setRow(PE, key, on)
    PE.db.options.ctrlLayout[key] = on and 1 or 0
    PE.Batch.Changed(key)
end

local function mate(name, extra)
    local u = { name = name, level = 10, health = 75, healthMax = 100, power = 40, powerMax = 100, powerToken = "MANA" }
    for k, v in pairs(extra or {}) do u[k] = v end
    return u
end

-- A client with the game's unit frames, in a party with `mates` (party1, party2, ...), the row
-- as `on` says (default On), the Debug log on. Returns c, PE, Slim, Team.
local function new(o)
    o = o or {}
    local rows = { b25Party = o.on == false and 0 or 1 }
    for k, v in pairs(o.rows or {}) do rows[k] = v end
    local c, PE = T.new({ saved = saved(rows), setup = function(c)
        c:addUnitFrames()
        c.world.group = o.group or "party"
        for i, u in ipairs(o.mates or {}) do c.world.units["party" .. i] = u end
        if o.setup then o.setup(c) end
    end })
    PE:SetDebug(true)
    return c, PE, PE.SlimBars, PE.TeamBoxes
end

local function started(o)
    local c, PE, Slim, Team = new(o)
    check(type(Team) == "table", "PE.TeamBoxes is missing")
    local ok, why = Slim:Start()
    check(ok == true, "Slim bars did not start: " .. tostring(why))
    return c, PE, Slim, Team
end

local function st(c, region) return c._state(region) end
local function shown(c, region) return st(c, region).shown == true end
local function box(Team, i) return Team.view.boxes[i] end

-- What a widget was given: the plain value, or what a secret one stands for (and that it was secret).
local function given(c, v)
    if c.world.secrets[v] then return c.secretValue[v], true end
    return v, false
end

-- A region's rectangle from the screen's bottom left: { left, bottom, width, height }.
local function rectOf(c, region)
    local l, r, t, b = c._rect(region)
    return { l, b, r - l, t - b }
end

-- Every frame TeamBoxes.lua made.
local function teamFrames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "TeamBoxes.lua" then out[#out + 1] = rec end
    end
    return out
end

local function eventsHeld(c)
    local n, names = 0, {}
    for _, rec in ipairs(teamFrames(c)) do
        for event in pairs(rec.events) do
            n = n + 1
            names[event] = true
        end
    end
    return n, names
end

-- The boxes' debug lines (after "party: "), in order.
local function lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ party: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function noted(c, text)
    local n = 0
    for _, l in ipairs(lines(c)) do if l == text then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------
-- Off does nothing
---------------------------------------------------------------------------

test("party: row Off, nothing made and no event held", function()
    local asked = 0
    local c, PE, Slim, Team = new({ on = false, mates = { mate("Ana"), mate("Bo") }, setup = function(c)
        for _, name in ipairs({ "IsInGroup", "IsInRaid", "UnitIsConnected", "UnitIsDeadOrGhost" }) do
            local real = rawget(c.env, name)
            rawset(c.env, name, function(...) asked = asked + 1 return real(...) end)
        end
    end })
    check(type(Team) == "table", "PE.TeamBoxes is missing")
    check(Slim:Start() == true, "Slim bars did not start")
    eq(#teamFrames(c), 0, "frames made")
    eq(eventsHeld(c), 0, "events held")
    eq(Team.Shown(), 0)
    c:fire("GROUP_ROSTER_UPDATE")
    c:fire("UNIT_HEALTH", "party1")
    eq(#teamFrames(c), 0, "frames made after the events")
    -- Nothing of the game's party frames is read or written, and no guard is made for them.
    eq(#c:callsTo("PartyFrame:GetAlpha"), 0)
    eq(#c:callsTo("PartyFrame:SetAlpha"), 0)
    eq(Slim.view.guards.party, nil)
    eq(asked, 0, "the group or a teammate's state was asked")
    eq(#c:callsTo("UnitHealthPercent"), 0)
    eq(#lines(c), 0, "a party line")
    Slim:Stop()
    eq(#teamFrames(c), 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Where and what
---------------------------------------------------------------------------

test("party: three teammates show three boxes in the lower left, 66 by 62, 4 apart", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo"), mate("Cy") } })
    eq(Team.Shown(), 3)
    local T25 = PE.LayoutPlan.B25.team
    eq({ T25.w, T25.h, T25.gap, T25.left, T25.bottom }, { 66, 62, 4, 17, 37 })
    for i = 1, 3 do
        local b = box(Team, i)
        check(b ~= nil, "no box " .. i)
        eq(shown(c, b.frame), true, "box " .. i)
        check(b.frame:IsVisible(), "box " .. i .. " is not visible")
        local r = rectOf(c, b.frame)
        near(r[1], 17 + (i - 1) * 70, "box " .. i .. " left")
        near(r[2], 37, "box " .. i .. " bottom")
        near(r[3], 66, "box " .. i .. " width")
        near(r[4], 62, "box " .. i .. " height")
        eq(b.frame:GetFrameStrata(), "MEDIUM", "box " .. i)
        local point, rel, relPoint = b.frame:GetPoint(1)
        eq({ point, rel == c.UIParent, relPoint }, { "BOTTOMLEFT", true, "BOTTOMLEFT" }, "box " .. i .. " anchor")
    end
    eq(shown(c, box(Team, 4).frame), false, "box 4 with no fourth teammate")
    eq(noted(c, "3 teammates shown"), 1)
    -- The fourth joins: four boxes, one line.
    c.world.units.party4 = mate("Di")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 4)
    near(rectOf(c, box(Team, 4).frame)[1], 17 + 3 * 70, "box 4 left")
    eq(noted(c, "4 teammates shown"), 1)
    -- The party ends: every box hides.
    c.world.group = "none"
    for i = 1, 4 do c.world.units["party" .. i] = nil end
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 0)
    for i = 1, 4 do eq(shown(c, box(Team, i).frame), false, "box " .. i .. " alone") end
    c:assertClean()
end)

test("party: names cut to the box, health percent and power strip in the power's colour", function()
    local c, PE, Slim, Team = started({ mates = {
        mate("Bartholomew the Unbelievably Long", { health = 80, healthMax = 120, powerToken = "RAGE", power = 20 }),
        mate("Bo", { powerToken = "ENERGY" }),
        mate("Cy"),
    } })
    local B = PE.LayoutPlan.B25
    for i = 1, 3 do
        local b = box(Team, i)
        local name = st(c, b.name)
        eq(name.font[2], B.text.small, "box " .. i .. " name size")
        eq(B.text.small, 16)
        eq(name.wordWrap, false, "box " .. i .. " name wraps")
        near(b.name:GetWidth(), B.team.w - 8, "box " .. i .. " name width")
        eq(b.name:GetParent() ~= b.health, true, "box " .. i .. " name is not inside the fill")
        eq(st(c, b.value).font[2], 16, "box " .. i .. " percent size")
        near(rectOf(c, b.power)[4], 4, "box " .. i .. " power strip height")
        near(rectOf(c, b.power)[3], B.team.w - 2, "box " .. i .. " power strip width")
        eq(st(c, b.guard).mouse, true, "box " .. i .. " guard")
    end
    -- 0.35.0: the first word only, cut to whole letters that fit the name's width (58 at 8 a letter: 7).
    eq(box(Team, 1).name:GetText(), "Barthol", "the first name, cut to the box's width")
    eq(box(Team, 2).name:GetText(), "Bo")
    eq(box(Team, 1).value:GetText(), "67%", "80 of 120")
    eq(box(Team, 2).value:GetText(), "75%")
    eq(st(c, box(Team, 1).health).barColor, GREEN)
    eq(st(c, box(Team, 1).health).barValue, 80)
    eq(st(c, box(Team, 1).health).barMax, 120)
    eq(st(c, box(Team, 1).power).barColor, RAGE)
    eq(st(c, box(Team, 2).power).barColor, ENERGY)
    eq(st(c, box(Team, 3).power).barColor, MANA)
    eq(st(c, box(Team, 1).power).barValue, 20)
    -- The game's events for each unit: health, power, the power's kind, the name.
    c.world.units.party1.health = 30
    c:fire("UNIT_HEALTH", "party1")
    eq(box(Team, 1).value:GetText(), "25%")
    eq(st(c, box(Team, 1).health).barValue, 30)
    c.world.units.party2.power = 70
    c:fire("UNIT_POWER_UPDATE", "party2", "ENERGY")
    eq(st(c, box(Team, 2).power).barValue, 70)
    c.world.units.party3.powerToken = "RAGE"
    c:fire("UNIT_DISPLAYPOWER", "party3")
    eq(st(c, box(Team, 3).power).barColor, RAGE)
    c.world.units.party3.name = "Cyra"
    c:fire("UNIT_NAME_UPDATE", "party3")
    eq(box(Team, 3).name:GetText(), "Cyra")
    -- The events are held for the four teammates only, and an update writes no debug line.
    local n, names = eventsHeld(c)
    check(n > 0, "no event held")
    eq(names.GROUP_ROSTER_UPDATE, true)
    for _, event in ipairs(UNIT_EVENTS) do eq(names[event], true, event) end
    local before = #lines(c)
    c:fire("UNIT_HEALTH", "player")
    c:fire("UNIT_HEALTH", "party2")
    eq(#lines(c), before, "a health update wrote a line")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.35.0: health top to bottom, and the first name (spec 1.1, 1.2)
---------------------------------------------------------------------------
test("party 0.35: health stands upright by default", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") } })
    local T25 = PE.LayoutPlan.B25.team
    local high = T25.h - 2 - T25.power - 1 -- inside the two borders, above the power strip and its gap
    for i = 1, 2 do
        local b = box(Team, i)
        eq(st(c, b.health).orientation, "VERTICAL", "box " .. i .. " orientation")
        local fr, hr = rectOf(c, b.frame), rectOf(c, b.health)
        near(hr[4], high, "box " .. i .. " fill height")
        near(hr[2] + hr[4], fr[2] + fr[4] - 1, "box " .. i .. " the fill's top is the box's inner top")
        near(hr[2], fr[2] + 1 + T25.power + 1, "box " .. i .. " the fill stands on the power strip")
        near(hr[3], T25.w - 2, "box " .. i .. " fill width")
        -- The name lies on a frame over the fill's, so it is drawn in front of the fill.
        check(b.name:GetParent():GetFrameLevel() > b.health:GetFrameLevel(), "box " .. i .. " name is not in front of the fill")
        local point, rel = b.value:GetPoint(1)
        eq({ point, rel == b.health }, { "CENTER", true }, "box " .. i .. " percent centred on the fill")
        check(st(c, b.power).orientation ~= "VERTICAL", "box " .. i .. " power strip stays sideways")
        near(rectOf(c, b.power)[4], 4, "box " .. i .. " power strip height")
    end
    c:assertClean()
end)

test("party 0.35: Sideways is 0.34.0", function()
    local c, PE, Slim, Team = started({ rows = { teamHealth = 1 }, mates = { mate("Ana") } })
    local T25 = PE.LayoutPlan.B25.team
    local b = box(Team, 1)
    eq(st(c, b.health).orientation, "HORIZONTAL")
    near(rectOf(c, b.health)[4], 35, "sideways fill height")
    eq(T25.h - 2 - T25.power - 1 - T25.name, 35)
    check(b.name:GetParent():GetFrameLevel() > b.health:GetFrameLevel(), "the name is in front in this row too")
    -- The row changed while the box shows: the fill changes at once, both ways.
    PE.db.options.ctrlLayout.teamHealth = 0
    Team.Health()
    eq(st(c, b.health).orientation, "VERTICAL")
    near(rectOf(c, b.health)[4], 55, "upright fill height")
    PE.db.options.ctrlLayout.teamHealth = 1
    Team.Health()
    eq(st(c, b.health).orientation, "HORIZONTAL")
    near(rectOf(c, b.health)[4], 35, "sideways again")
    eq(st(c, b.health).barValue, 75, "the health is kept")
    c:assertClean()
end)

test("party 0.35: first name only, whole letters, no dots", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana") } })
    local fs = box(Team, 1).name
    fs:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE") -- 7 wide a letter in the stand-in
    eq(Team.CutName("Badass Bull", 47, fs), "Badass")
    eq(Team.CutName("Bo", 47, fs), "Bo")
    local cut = Team.CutName("Bartholomew the Long", 47, fs)
    check(cut:sub(-1) ~= ".", "ends in a dot: " .. cut)
    eq(cut, "Bartho")
    fs:SetText(cut)
    check(fs:GetUnboundedStringWidth() <= 47, "the cut is too wide")
    fs:SetText("Bartholomew")
    fs:SetText(("Bartholomew"):sub(1, #cut + 1))
    check(fs:GetUnboundedStringWidth() > 47, "one more letter would still have fitted")
    eq(Team.CutName("Dr. Who", 20, fs):sub(-1) ~= ".", true, "no trailing dot")
    -- Whole letters: a two byte letter is never split.
    local wide = Team.CutName(string.rep("\195\169", 7) .. " x", 21, fs)
    eq(#wide % 2, 0, "a letter was split")
    c:assertClean()
end)

test("party 0.35: a hidden measured width leaves the first word uncut, with no error", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana") } })
    local fs = box(Team, 1).name
    fs.GetUnboundedStringWidth = function() return c:secret(500) end
    local ok, cut = pcall(Team.CutName, "Bartholomew the Long", 47, fs)
    check(ok, "CutName raised on a hidden width: " .. tostring(cut))
    eq(cut, "Bartholomew")
    c:assertClean()
end)

test("party 0.35: a hidden name keeps the last readable cut", function()
    local c, PE, Slim, Team = started({ mates = { mate("Badass Bull") } })
    local b = box(Team, 1)
    eq(b.name:GetText(), "Badass")
    c:enterCombat()
    c.world.unitSecret = true
    c:fire("UNIT_NAME_UPDATE", "party1")
    eq({ given(c, st(c, b.name).text) }, { "Badass", false }, "the last readable cut stays")
    -- A teammate first seen in the fight with a hidden name: the raw value goes to SetText.
    c.world.units.party2 = mate("Zed Zee")
    c:fire("GROUP_ROSTER_UPDATE")
    eq({ given(c, st(c, box(Team, 2).name).text) }, { "Zed Zee", true }, "the hidden name goes in as it came")
    eq(#PE.errors, 0)
    c:leaveCombat()
    c.world.unitSecret = false
    c:fire("UNIT_NAME_UPDATE", "party2")
    eq(box(Team, 2).name:GetText(), "Zed")
    c:assertClean()
end)

test("party 0.35: a roster update in a fight keeps the cut of a teammate whose GUID cannot be read", function()
    local c, PE, Slim, Team = started({ mates = { mate("Badass Bull"), mate("Cy") } })
    c:enterCombat()
    c.world.unitSecret = true
    c:fire("GROUP_ROSTER_UPDATE")
    eq({ given(c, st(c, box(Team, 1).name).text) }, { "Badass", false })
    eq({ given(c, st(c, box(Team, 2).name).text) }, { "Cy", false })
    c:leaveCombat()
    c.world.unitSecret = false
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("party 0.35: outside a fight a roster update drops a cut that belongs to another GUID, and the new name shows", function()
    local c, PE, Slim, Team = started({ mates = { mate("Badass Bull", { guid = "G1" }) } })
    local b = box(Team, 1)
    eq(b.cutGuid, "G1")
    c.world.units.party1 = mate("Zed Zee", { guid = "G2" })
    c:fire("GROUP_ROSTER_UPDATE")
    eq(b.name:GetText(), "Zed")
    eq(b.cutGuid, "G2")
    c:assertClean()
end)

test("party 0.35: a hidden name with a readable other GUID gets no kept cut", function()
    local c, PE, Slim, Team = started({ mates = { mate("Badass Bull", { guid = "G1" }) } })
    local b = box(Team, 1)
    c:enterCombat()
    c.world.unitSecret = true
    c.world.units.party1.guid = "G2"
    c:fire("UNIT_NAME_UPDATE", "party1")
    eq({ given(c, st(c, b.name).text) }, { "Badass Bull", true }, "another player: the raw name")
    c.world.units.party1.guid = "G1"
    c:fire("UNIT_NAME_UPDATE", "party1")
    eq({ given(c, st(c, b.name).text) }, { "Badass", false }, "the same GUID: the kept cut")
    c:leaveCombat()
    c:assertClean()
end)

test("party 0.35: a width change cuts the shown name again", function()
    local c, PE, Slim, Team = started({ mates = { mate("Bartholomew") } })
    local b = box(Team, 1)
    eq(b.name:GetText(), "Barthol")
    local T25 = PE.LayoutPlan.B25.team
    PE.LayoutPlan.TeamWidth = function() return 40 end
    Team.Place()
    eq(b.nameW, 40 - 2 * 2)
    eq(b.name:GetText(), "Bart", "cut to the narrower room (4 letters at 8 wide in 36)")
    PE.LayoutPlan.TeamWidth = function() return T25.w end
    Team.Place()
    eq(b.name:GetText(), "Barthol")
    c:assertClean()
end)

test("party: a dead and an offline teammate are grey with the word", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana", { dead = true, health = 0 }), mate("Bo", { offline = true }), mate("Cy") } })
    eq(st(c, box(Team, 1).health).barColor, GREY)
    eq(box(Team, 1).value:GetText(), "Dead")
    eq(st(c, box(Team, 2).health).barColor, GREY)
    eq(box(Team, 2).value:GetText(), "Offline")
    eq(st(c, box(Team, 3).health).barColor, GREEN)
    eq(box(Team, 3).value:GetText(), "75%")
    -- Bo comes back, Ana is raised, Cy dies.
    c.world.units.party2.offline = nil
    c:fire("UNIT_CONNECTION", "party2", true)
    eq(st(c, box(Team, 2).health).barColor, GREEN)
    eq(box(Team, 2).value:GetText(), "75%")
    c.world.units.party1.dead, c.world.units.party1.health = nil, 50
    c:fire("UNIT_HEALTH", "party1")
    eq(st(c, box(Team, 1).health).barColor, GREEN)
    eq(box(Team, 1).value:GetText(), "50%")
    c.world.units.party3.ghost, c.world.units.party3.health = true, 1
    c:fire("UNIT_HEALTH", "party3")
    eq(st(c, box(Team, 3).health).barColor, GREY)
    eq(box(Team, 3).value:GetText(), "Dead")
    c:assertClean()
end)

test("party: in a raid the boxes hide, and the log says so", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") } })
    eq(Team.Shown(), 2)
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 0)
    for i = 1, 4 do eq(shown(c, box(Team, i).frame), false, "box " .. i) end
    eq(noted(c, "hidden, in a raid"), 1)
    c:fire("GROUP_ROSTER_UPDATE")
    eq(noted(c, "hidden, in a raid"), 1, "said once per change")
    -- Starting in a raid shows nothing either.
    local c2, PE2, Slim2, Team2 = started({ group = "raid", mates = { mate("Ana") } })
    eq(Team2.Shown(), 0)
    eq(noted(c2, "hidden, in a raid"), 1)
    -- Back to a party of two.
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 2)
    eq(noted(c, "2 teammates shown"), 2)
    c:assertClean()
    c2:assertClean()
end)

-- Review Focus 3: hidden values in a fight, and a teammate who leaves mid-fight.
test("party: a secret teammate and one who leaves in a fight", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo"), mate("Cy") } })
    c:enterCombat()
    c.world.unitSecret = true
    c.world.units.party1.health = 40
    c:fire("UNIT_HEALTH", "party1")
    local b = box(Team, 1)
    eq({ given(c, st(c, b.health).barValue) }, { 40, true })
    eq({ given(c, st(c, b.health).barMax) }, { 100, true })
    eq({ given(c, st(c, b.value).text) }, { "40%", true }, "the percent, worked out by the game")
    c:fire("UNIT_NAME_UPDATE", "party1")
    -- 0.35.0: the name was read before the fight: the box keeps that cut, plain.
    eq({ given(c, st(c, b.name).text) }, { "Ana", false })
    c:fire("UNIT_POWER_UPDATE", "party1", "MANA")
    eq({ given(c, st(c, b.power).barValue) }, { 40, true })
    -- A hidden dead or offline state changes nothing: Bo, dead before the answer was hidden, stays grey.
    c.world.units.party2.dead = true
    c:fire("UNIT_HEALTH", "party2")
    eq(box(Team, 2).value:GetText(), "Dead")
    c.world.unitAnswerHidden.UnitIsDeadOrGhost = true
    c.world.unitAnswerHidden.UnitIsConnected = true
    c.world.units.party2.dead = nil
    c:fire("UNIT_HEALTH", "party2")
    eq(box(Team, 2).value:GetText(), "Dead", "the last plain state stays")
    eq(st(c, box(Team, 2).health).barColor, GREY)
    c.world.unitAnswerHidden.UnitIsDeadOrGhost = nil
    c.world.unitAnswerHidden.UnitIsConnected = nil
    -- Bo leaves in the fight: box 2 hides, no error, nothing of the game's changed in the fight.
    c.world.units.party2 = nil
    c.world.units.party2, c.world.units.party3 = c.world.units.party3, nil
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 2)
    eq(shown(c, box(Team, 3).frame), false, "box 3 hides: two teammates left")
    eq({ given(c, st(c, box(Team, 2).name).text) }, { "Bo", false }, "in a fight nothing tells a teammate changed: the cut stays")
    eq(#PE.errors, 0)
    eq(#c.blocked, 0, "a call the game refuses in a fight")
    c:leaveCombat()
    c.world.unitSecret = false
    -- The last teammate of box 2 leaves too.
    c.world.units.party2 = nil
    c:fire("GROUP_ROSTER_UPDATE")
    eq(shown(c, box(Team, 2).frame), false, "box 2 hides")
    eq(Team.Shown(), 1)
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- 0.32.0: this is so with "Tap a teammate to target" Off (the default), and the boxes themselves
-- stay like this with it On too: the unit buttons are TeamTaps.lua's own frames on UIParent
-- (teamtaps_test.lua).
test("party: the boxes take taps and never target", function()
    for _, taps in ipairs({ 0, 1 }) do
    local c, PE, Slim, Team = started({ mates = { mate("Ana") }, rows = { teamTaps = taps } })
    for i = 1, 4 do
        local b = box(Team, i)
        for _, region in ipairs({ b.frame, b.guard, b.health, b.power }) do
            local rec = st(c, region)
            check(rec.type ~= "Button", "box " .. i .. ": a button")
            eq(rec.addonFile, "TeamBoxes.lua")
            for _, s in ipairs({ "OnClick", "OnMouseDown", "OnMouseUp", "PreClick", "PostClick" }) do
                eq(rec.scripts[s], nil, "box " .. i .. " " .. s)
            end
            eq(region:IsProtected(), false, "box " .. i .. " protected")
        end
        eq(st(c, b.guard).mouse, true, "box " .. i .. " guard takes the tap")
        local l1, r1, t1, b1 = c._rect(b.guard)
        local l2, r2, t2, b2 = c._rect(b.frame)
        eq({ l1, r1, t1, b1 }, { l2, r2, t2, b2 }, "box " .. i .. " guard covers the box")
        eq(st(c, b.frame).mouse, nil, "box " .. i .. " frame")
    end
    eq(#c:callsTo("TargetUnit"), 0)
    eq(#PE.TeamTaps.view.buttons, taps == 1 and 4 or 0, "the unit buttons")
    c:assertClean()
    end
end)

-- The guard ruling: the party frames' guard covers only the teammate boxes that show (their
-- union), never the game's party frames' own rectangle, which can reach the chat.
local function union(c, Team)
    local L, B, R, Tp
    for i = 1, 4 do
        local b = box(Team, i)
        if shown(c, b.frame) then
            local l, r, t, bt = c._rect(b.frame)
            L, B = math.min(L or l, l), math.min(B or bt, bt)
            R, Tp = math.max(R or r, r), math.max(Tp or t, t)
        end
    end
    return { L, R, Tp, B }
end

local function sameGuard(c, Slim, Team, what)
    local g = Slim.view.guards.party
    check(g ~= nil, what .. ": no guard")
    eq(shown(c, g), true, what .. ": the guard is not up")
    local got, want = { c._rect(g) }, union(c, Team)
    for i = 1, 4 do near(got[i], want[i], what .. " " .. i) end
end

-- The chat's rectangle (Plan.Rects, from the bottom centre) and the guard's, in the same units.
local function clearOfChat(c, PE, Slim, what)
    local W = 768 * 1280 / 720
    local chat = PE.LayoutPlan.Rects({ slim = 1, group = "party" }).chat
    local l, r, t, b = c._rect(Slim.view.guards.party)
    l, r = l - W / 2, r - W / 2
    local w = math.min(r, chat[3]) - math.max(l, chat[1])
    local h = math.min(t, chat[4]) - math.max(b, chat[2])
    check(not (w > 0 and h > 0), what .. ": the guard reaches the chat")
end

test("party: the game's party frames are see-through and guarded only while the row is On", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") } })
    local party = c.env.PartyFrame
    eq(st(c, party).alpha, 0, "made invisible")
    eq(#c:callsTo("PartyFrame:GetAlpha"), 1)
    eq(#c:callsTo("PartyFrame:SetAlpha"), 1)
    local guard = Slim.view.guards.party
    check(guard ~= nil, "no guard over the game's party frames")
    eq(st(c, guard).mouse, true)
    sameGuard(c, Slim, Team, "two boxes")
    local l, r, t, b = c._rect(guard)
    eq({ l, b, r - l, t - b }, { 17, 37, 66 * 2 + 4, 62 }, "the guard over the two boxes")
    eq(#c.errors, 0, "an Edit Mode method of the party frame was called")
    -- The debug line gives the guard's rectangle and the game frame's own.
    local found = false
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("slim bars: tap guard over the game's party frames: over the teammate boxes, BOTTOMLEFT x 17.0 y 37.0, 136.0 by 62.0 (the game's party frames: BOTTOMLEFT x 30.0 y ", 1, true) then found = true end
    end
    check(found, "no guard line with both rectangles")
    -- Row Off: the see-through back as it was read, the guard and the boxes gone, the events dropped.
    setRow(PE, "b25Party", false)
    eq(st(c, party).alpha, 1, "see-through back")
    eq(shown(c, guard), false, "guard after Off")
    eq(Team.Shown(), 0)
    eq(eventsHeld(c), 0, "events after Off")
    -- The other three frames stay invisible.
    eq(st(c, c.env.PlayerFrame).alpha, 0)
    -- On again: invisible again, guarded again, the boxes back.
    setRow(PE, "b25Party", true)
    eq(st(c, party).alpha, 0)
    sameGuard(c, Slim, Team, "On again")
    eq(Team.Shown(), 2)
    -- Off in a fight: nothing of the game's in the fight, the see-through back once it ends; the
    -- boxes and their guard (our own frames) go at once.
    c:enterCombat()
    setRow(PE, "b25Party", false)
    eq(st(c, party).alpha, 0, "still invisible in the fight")
    eq(shown(c, guard), false, "no box shows, so no guard")
    eq(Team.Shown(), 0, "our own boxes hide at once")
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(st(c, party).alpha, 1, "back after the fight")
    eq(shown(c, guard), false)
    -- Slim bars stop: the party frames back with the others.
    setRow(PE, "b25Party", true)
    eq(st(c, party).alpha, 0)
    Slim:Stop()
    eq(st(c, party).alpha, 1)
    eq(shown(c, guard), false)
    eq(eventsHeld(c), 0)
    c:assertClean()
end)

test("party: the guard covers the shown boxes only, with 1, 3 and 4 teammates, in a fight too, and never the chat", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana") } })
    local party, guard = c.env.PartyFrame, Slim.view.guards.party
    -- The game's party frames as a tall upright column reaching the chat: the guard ignores them.
    party:SetHeight(400)
    sameGuard(c, Slim, Team, "one teammate")
    clearOfChat(c, PE, Slim, "one teammate")
    c.world.units.party2, c.world.units.party3 = mate("Bo"), mate("Cy")
    c:fire("GROUP_ROSTER_UPDATE")
    sameGuard(c, Slim, Team, "three teammates")
    clearOfChat(c, PE, Slim, "three teammates")
    c:enterCombat()
    c.world.units.party4 = mate("Di")
    c:fire("GROUP_ROSTER_UPDATE")
    sameGuard(c, Slim, Team, "four teammates, joined in a fight")
    clearOfChat(c, PE, Slim, "four teammates")
    local l, r, t, b = c._rect(guard)
    eq({ l, b, r - l, t - b }, { 17, 37, 66 * 4 + 4 * 3, 62 }, "the four boxes")
    eq(#c.blocked, 0)
    -- Everyone leaves in the fight: no box, no guard.
    c.world.group = "none"
    for i = 1, 4 do c.world.units["party" .. i] = nil end
    c:fire("GROUP_ROSTER_UPDATE")
    eq(shown(c, guard), false, "no box, no guard")
    c:leaveCombat()
    eq(shown(c, guard), false)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("party: after an Arrange move of one box the guard is the union of the boxes where they stand", function()
    local c, PE, Slim, Team = new({ mates = { mate("Ana"), mate("Bo"), mate("Cy") } })
    local Plan = PE.LayoutPlan
    local offsets = {}
    Plan.session = { arrange = 1, offsets = {}, charOffsets = offsets }
    check(Slim:Start() == true)
    sameGuard(c, Slim, Team, "before the move")
    offsets["teammate 3"] = { x = 20, y = 10 }
    Team.Place()
    near(rectOf(c, box(Team, 3).frame)[1], 17 + 2 * 70 + 20, "box 3 moved")
    sameGuard(c, Slim, Team, "after the move")
    local l, r, t, b = c._rect(Slim.view.guards.party)
    eq({ l, b, r, t }, { 17, 37, 17 + 2 * 70 + 20 + 66, 37 + 10 + 62 })
    clearOfChat(c, PE, Slim, "after the move")
    Plan.session = nil
    c:assertClean()
end)

test("party: each box stands at its rectangle plus its own Arrange offset", function()
    local c, PE, Slim, Team = new({ mates = { mate("Ana"), mate("Bo") } })
    local Plan = PE.LayoutPlan
    local offsets = { ["teammate 2"] = { x = 10, y = 5 } }
    Plan.session = { arrange = 1, offsets = {}, charOffsets = offsets }
    check(Slim:Start() == true)
    local r1, r2 = rectOf(c, box(Team, 1).frame), rectOf(c, box(Team, 2).frame)
    near(r1[1], 17, "box 1 left")
    near(r1[2], 37, "box 1 bottom")
    near(r2[1], 17 + 70 + 10, "box 2 left")
    near(r2[2], 37 + 5, "box 2 bottom")
    -- A step in Arrange: placed again at once.
    offsets["teammate 1"] = { x = -4, y = 12 }
    Team.Place()
    r1 = rectOf(c, box(Team, 1).frame)
    near(r1[1], 13, "box 1 left after the step")
    near(r1[2], 49, "box 1 bottom after the step")
    -- The plan's own rectangles say the same (Arrange's overlap check reads those).
    local rects = Plan.Rects({ slim = 1, group = "party", arrange = 1, offsets = {}, charOffsets = offsets })
    near(rects["teammate 1"][1], -Plan.SCREEN.w / 2 + 13, "the plan's box 1 left")
    near(rects["teammate 1"][2], 49, "the plan's box 1 bottom")
    Plan.session = nil
    c:assertClean()
end)

test("party: the layout puts the game's party frames at the first box's corner, not raid style, only with the row On", function()
    local _, PE = T.new({ saved = saved({ b25Party = 1 }) })
    local Plan = PE.LayoutPlan
    local function party(o)
        for _, p in ipairs(Plan.Pieces(o)) do
            if p.system == "UnitFrame" and p.index == "Party" then return p end
        end
        return nil
    end
    local p = party({ slim = 1 })
    check(p ~= nil, "no Party piece with the row On")
    eq({ p.anchor.point, p.anchor.relativeTo, p.anchor.relativePoint, p.anchor.x, p.anchor.y },
        { "BOTTOMLEFT", "UIParent", "BOTTOMLEFT", 17, 37 })
    eq(p.settings, { UseRaidStylePartyFrames = 0 })
    eq(p.moved, true)
    eq(party({ slim = 0 }), nil, "without Slim bars the game's party frames stay where the game has them")
    PE.db.options.ctrlLayout.b25Party = 0
    eq(party({ slim = 1 }), nil, "row Off")
end)

-- 0.26.0: the raid frames' row (b25Raid) is built in and also needs the group, so the view knows the
-- group with this row Off too; with it Off no teammate piece is listed.
test("party: the layout's view knows the group, and Arrange lists the four boxes in a party only while the row is On", function()
    -- Slim bars On: the boxes run on them, and so do their Arrange pieces (final review Minor 6).
    local c, PE = new({ mates = { mate("Ana") }, rows = { slim = 1 } })
    local mod = PE:GetModule("ctrlLayout")
    local view = mod:View()
    check(type(view) == "table", "no view")
    eq(view.group, "party")
    eq(PE.LayoutPlan.TeamShown(view), true)
    local noSlim = {}
    for k, v in pairs(view) do noSlim[k] = v end
    noSlim.slim = 0
    eq(PE.LayoutPlan.TeamShown(noSlim), false, "Slim bars Off: no teammate piece")
    c.world.group = "raid"
    eq(mod:View().group, "raid")
    eq(PE.LayoutPlan.TeamShown(mod:View()), false)
    local c2, PE2 = new({ on = false, mates = { mate("Ana") }, rows = { slim = 1 } })
    local view2 = PE2:GetModule("ctrlLayout"):View()
    eq(view2.group, "party", "row Off: the group is still known (b25Raid is built in)")
    eq(PE2.LayoutPlan.TeamShown(view2), false, "row Off: a teammate piece is listed")
    c:assertClean()
    c2:assertClean()
end)

-- Review fix 1: the stand-in cannot catch an equality compare on a secret value, so this reads the
-- file itself. A value the game may hide (health, power, the percent, a name, the state answers)
-- may be compared or used in a sum only after a test of it with PlainNumber or IsSecret earlier in
-- the same function (that line or above it, back to the function's first line).
test("party: TeamBoxes.lua never compares or adds a value the game may hide", function()
    local f = assert(io.open(T.addonDir .. "/TeamBoxes.lua", "rb"))
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = " " .. (line:gsub("%-%-.*$", "")) .. " " end
    f:close()
    -- 0.35.0 (1.5): and what is read off the game's timer viewer (its row length, its visible
    -- setting, an icon's keep-when-hidden flag, the shown answers, the viewer's rectangle).
    local WATCHED = { "most", "now", "percent", "name", "connected", "dead", "there", "inRaid", "inGroup", "token", "alpha", "guid", "kept", "is",
        "stride", "setting", "keep", "up", "vl", "vb", "vw", "vh" }
    local OPS = { "==", "~=", "<=", ">=", "<", ">", "%+", "%-", "%*", "/", "%.%." }
    local bad = {}
    for i, line in ipairs(lines) do
        for _, v in ipairs(WATCHED) do
            local hit = false
            for _, op in ipairs(OPS) do
                if line:find("[^%.%w_]" .. v .. "%s*" .. op) or line:find(op .. "%s*" .. v .. "[^%w_]") then hit = true end
            end
            if hit then
                local guard = "PlainNumber%(" .. v .. "%)"
                local secret = "IsSecret%(" .. v .. "%)"
                local tested = false
                for k = i, 1, -1 do
                    if lines[k]:find(guard) or lines[k]:find(secret) then tested = true break end
                    if lines[k]:find("[^%w_]function[^%w_]") then break end
                end
                if not tested then
                    bad[#bad + 1] = "TeamBoxes.lua:" .. i .. ": " .. v .. " in" .. line
                end
            end
        end
    end
    eq(bad, {}, "a value the game may hide is compared or used in a sum")
end)

-- Review fix 2: broken boxes give the game's party frames back.
test("party: three errors in a fight bring the game's party frames back when the fight ends", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") } })
    local party, guard = c.env.PartyFrame, Slim.view.guards.party
    eq(st(c, party).alpha, 0)
    c:enterCombat()
    PE.SlimBars["HealthOf"] = function() error("a test error in the boxes") end
    for _ = 1, 3 do c:fire("UNIT_HEALTH", "party1") end
    eq(Team.Broken(), true)
    eq(Team.Shown(), 0, "the boxes go")
    eq(shown(c, guard), false, "the guard over the boxes goes at once")
    eq(st(c, party).alpha, 0, "nothing of the game's in the fight")
    eq(#c.blocked, 0)
    c:leaveCombat()
    eq(st(c, party).alpha, 1, "the game's party frames are back")
    eq(shown(c, guard), false)
    eq(eventsHeld(c), 0)
    -- The bars placed again (a new placement, the world loaded): the party frames stay as the game has them.
    check(Slim:Start() == true)
    eq(st(c, party).alpha, 1, "not hidden again")
    eq(shown(c, guard), false)
    eq(noted(c, "turned off after 3 errors; the game's party frames come back"), 1)
end)

test("party: boxes that cannot be made leave the game's party frames as the game has them, at once", function()
    -- Made at the start of the bars with the row On.
    local c, PE, Slim, Team = new({ mates = { mate("Ana") } })
    PE.LayoutPlan.B25.team = {}
    check(Slim:Start() == true, "the bars still start")
    eq(Team.Broken(), true)
    eq(Team.Shown(), 0)
    eq(st(c, c.env.PartyFrame).alpha, 1, "not made invisible")
    eq(Slim.view.guards.party == nil or not shown(c, Slim.view.guards.party), true, "no guard")
    eq(st(c, c.env.PlayerFrame).alpha, 0, "the other frames as before")
    check(#PE.errors > 0, "the error is in the error log")
    -- Made when the row is turned On while the bars run: given back at once.
    local c2, PE2, Slim2, Team2 = new({ on = false, mates = { mate("Ana") } })
    check(Slim2:Start() == true)
    PE2.LayoutPlan.B25.team = {}
    setRow(PE2, "b25Party", true)
    eq(Team2.Broken(), true)
    eq(st(c2, c2.env.PartyFrame).alpha, 1)
    eq(Slim2.view.guards.party == nil or not shown(c2, Slim2.view.guards.party), true, "no guard")
end)

-- Task 6 (row b25Raid): a raid shows no teammate boxes, with the raid row On too; the layout's view
-- knows the group while either row is On.
test("raid: a raid shows no teammate boxes; leaving it brings them back", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") } })
    setRow(PE, "b25Raid", true)
    eq(Team.Shown(), 2)
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 0)
    for i = 1, 4 do eq(shown(c, box(Team, i).frame), false, "box " .. i) end
    eq(PE.LayoutPlan.RaidShown(PE:GetModule("ctrlLayout"):View()), true, "the raid corner")
    eq(PE.LayoutPlan.TeamShown(PE:GetModule("ctrlLayout"):View()), false)
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 2, "back in a party")
    eq(PE.LayoutPlan.RaidShown(PE:GetModule("ctrlLayout"):View()), false)
    -- The raid row alone: the view knows the group.
    local c2, PE2 = new({ on = false, group = "raid", mates = { mate("Ana") } })
    PE2.db.options.ctrlLayout.b25Raid = 1
    eq(PE2:GetModule("ctrlLayout"):View().group, "raid", "the raid row alone")
    eq(#PE.errors, 0)
    c:assertClean()
    c2:assertClean()
end)

-- Carried from Task 5's review: a dead or offline teammate's bar is full and grey (its health is 0),
-- and a percent the game cannot work out leaves no old percent behind.
test("party: a dead or offline box is full grey; a failed hidden percent clears the text", function()
    local c, PE, Slim, Team = started({ mates = { mate("Ana", { dead = true, health = 0 }), mate("Bo", { offline = true, health = 0 }), mate("Cy") } })
    for i = 1, 2 do
        local s = st(c, box(Team, i).health)
        eq(s.barColor, GREY, "box " .. i)
        eq({ s.barMin, s.barMax, s.barValue }, { 0, 1, 1 }, "box " .. i .. " full")
    end
    -- Ana is raised: her health counts again.
    c.world.units.party1.dead, c.world.units.party1.health = nil, 50
    c:fire("UNIT_HEALTH", "party1")
    eq({ st(c, box(Team, 1).health).barMax, st(c, box(Team, 1).health).barValue }, { 100, 50 })
    -- Cy's percent, then hidden health and a percent the game cannot give.
    eq(box(Team, 3).value:GetText(), "75%")
    c:enterCombat()
    c.world.unitSecret = true
    rawset(c.env, "UnitHealthPercent", function() error("not now") end)
    c.world.units.party3.health = 40
    c:fire("UNIT_HEALTH", "party3")
    eq(box(Team, 3).value:GetText(), "", "no old percent")
    c:leaveCombat()
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- 0.28.0 (spec §5, row rangeFade): a teammate out of range is drawn at 0.5
---------------------------------------------------------------------------

local function rangeClient(on)
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") },
        rows = { rangeFade = on == false and 0 or 1 } })
    return c, PE, Team
end

local function boxAlpha(c, Team, i) return c._state(Team.view.boxes[i].frame).alpha end

test("range 0.28: row Off, no event held, no range call, alpha 1", function()
    local c, PE, Team = rangeClient(false)
    c.world.inRange.party2 = false
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    local _, names = eventsHeld(c)
    eq(names.UNIT_IN_RANGE_UPDATE, nil)
    eq(#c:callsTo("UnitInRange"), 0)
    eq(boxAlpha(c, Team, 2), 1)
    c:assertClean()
end)

test("range 0.28: party2 out of range is 0.5, back in range is 1", function()
    local c, PE, Team = rangeClient()
    local _, names = eventsHeld(c)
    eq(names.UNIT_IN_RANGE_UPDATE, true)
    eq(boxAlpha(c, Team, 2), 1)
    c.world.inRange.party2 = false
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    near(boxAlpha(c, Team, 2), 0.5)
    eq(boxAlpha(c, Team, 1), 1, "party1 untouched")
    c.world.inRange.party2 = true
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    eq(boxAlpha(c, Team, 2), 1)
    eq(noted(c, "party2 out of range"), 1)
    eq(noted(c, "party2 back in range"), 1)
    c:assertClean()
end)

test("range 0.28: a box shown late is checked when it is read", function()
    local c, PE, Team = rangeClient()
    c.world.inRange.party3 = false
    c.world.units.party3 = mate("Cy")
    c:fire("GROUP_ROSTER_UPDATE")
    near(boxAlpha(c, Team, 3), 0.5)
    c:assertClean()
end)

test("range 0.28: a hidden answer goes to SetAlphaFromBoolean and raises nothing", function()
    local c, PE, Team = rangeClient()
    local real = rawget(c.env, "UnitInRange")
    rawset(c.env, "UnitInRange", function(unit)
        local inRange, checked = real(unit)
        return c:secret(inRange), checked
    end)
    c.world.inRange.party2 = false
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    local s = c._state(Team.view.boxes[2].frame)
    eq(s.alphaBool.secret, true)
    near(s.alpha, 0.5)
    -- A hidden unit checks every shown box again.
    c.world.inRange.party1 = false
    c:fire("UNIT_IN_RANGE_UPDATE", c:secret("party1"))
    near(boxAlpha(c, Team, 1), 0.5)
    check(noted(c, "range answer hidden: the game fades the box") == 1, "said once")
    c:assertClean()
end)

-- Final review finding 10: a plain "not checked" (another zone) keeps the box at 1 even when the
-- in-range answer is hidden, the same as out of a fight.
test("range 0.28: a hidden in-range answer with a plain not-checked keeps alpha 1", function()
    local c, PE, Team = rangeClient()
    rawset(c.env, "UnitInRange", function(unit)
        return c:secret(false), false
    end)
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    eq(boxAlpha(c, Team, 2), 1)
    local s = c._state(Team.view.boxes[2].frame)
    check(s.alphaBool == nil, "went through SetAlphaFromBoolean")
    c:assertClean()
end)

test("range 0.28: the row Off again unregisters the event and restores alpha 1", function()
    local c, PE, Team = rangeClient()
    c.world.inRange.party2 = false
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    near(boxAlpha(c, Team, 2), 0.5)
    PE.db.options.ctrlLayout.rangeFade = 0
    Team.RangeFade()
    eq(boxAlpha(c, Team, 2), 1)
    local _, names = eventsHeld(c)
    eq(names.UNIT_IN_RANGE_UPDATE, nil)
    local n = #c:callsTo("UnitInRange")
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    eq(#c:callsTo("UnitInRange"), n)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.30.0 (spec §8, row classColour): a friendly player's box fill in the class colour
---------------------------------------------------------------------------

local MAGE = { 0.25, 0.78, 0.92 }

local function classClient(on)
    local c, PE, Slim, Team = started({ mates = {
            mate("Ana", { player = true, class = "MAGE" }),
            mate("Bo", { class = "MAGE" }),                                  -- not a player
            mate("Cy", { player = true, class = "WARRIOR", offline = true }),
            mate("Di", { player = true, class = "PRIEST", dead = true, health = 0 }) },
        rows = { b25Party = 1, classColour = on == false and 0 or 1 } })
    return c, PE, Slim, Team
end

local function boxFill(c, Team, i) return c._state(Team.view.boxes[i].health).barColor end

test("class colours 0.30: a player teammate is in the class colour, the others keep green or grey", function()
    local c, PE, Slim, Team = classClient()
    local f = boxFill(c, Team, 1)
    near(f[1], MAGE[1]); near(f[2], MAGE[2]); near(f[3], MAGE[3])
    eq(boxFill(c, Team, 2), GREEN, "a teammate who is not a player (a bot, a follower)")
    eq(boxFill(c, Team, 3), GREY, "offline wins")
    eq(boxFill(c, Team, 4), GREY, "dead wins")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("class colours 0.30: a hidden class keeps green and no hidden value is used as a key", function()
    local c, PE, Slim, Team = classClient()
    c.world.unitAnswerHidden.UnitClassBase = true
    c:fire("UNIT_CONNECTION", "party1")
    eq(boxFill(c, Team, 1), GREEN)
    c.world.unitAnswerHidden.UnitClassBase = nil
    c.world.unitAnswerHidden.UnitIsPlayer = true
    c:fire("UNIT_CONNECTION", "party1")
    eq(boxFill(c, Team, 1), GREEN)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("class colours 0.30: Off is green and makes no class call; turning it On and Off moves the boxes at once", function()
    local c, PE, Slim, Team = classClient(false)
    eq(boxFill(c, Team, 1), GREEN)
    for _, call in ipairs(c:callsTo("UnitClassBase")) do
        check(call.args[1] == "player", "UnitClassBase asked about " .. tostring(call.args[1]) .. " with the row Off")
    end
    PE.db.options.ctrlLayout.classColour = 1
    Slim.ClassColour()
    local f = boxFill(c, Team, 1)
    near(f[1], MAGE[1])
    PE.db.options.ctrlLayout.classColour = 0
    Slim.ClassColour()
    eq(boxFill(c, Team, 1), GREEN)
    eq(#PE.errors, 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.32.0 (spec 2026-12-28-0.32.0-healer-taps-and-dispel.md, §2 and §3): what the boxes tell the
-- two files that sit on them (TeamTaps.lua, TeamDispel.lua)
---------------------------------------------------------------------------

test("hooks 0.32: Active and Spot are plain plan numbers, and Sync is called after a start, a stop, a placing and a group change", function()
    local c, PE, Slim, Team = new({ mates = { mate("Ana"), mate("Bo") } })
    local calls = { taps = 0, dispel = 0 }
    local real = { taps = PE.TeamTaps, dispel = PE.TeamDispel }
    PE.TeamTaps = { Sync = function() calls.taps = calls.taps + 1 end }
    PE.TeamDispel = { Sync = function() calls.dispel = calls.dispel + 1 end }
    eq(Team.Active(), false)
    eq(Team.Spot(1), nil, "no spot before the boxes run")
    check(Slim:Start() == true, "Slim bars did not start")
    eq(Team.Active(), true)
    eq(calls, { taps = 1, dispel = 1 }, "after the start")
    local T25 = PE.LayoutPlan.B25.team
    for i = 1, 4 do
        local l, b, w, h, level = Team.Spot(i)
        eq({ l, b, w, h }, { T25.left + (i - 1) * (66 + T25.gap), T25.bottom, 66, T25.h }, "spot " .. i)
        eq(rectOf(c, box(Team, i).frame), { l, b, w, h }, "box " .. i .. " stands at its spot")
        eq(level, box(Team, i).frame:GetFrameLevel(), "level " .. i)
    end
    eq(Team.Spot(5), nil)
    eq(Team.Group(), "party")
    c:fire("GROUP_ROSTER_UPDATE")
    eq(calls, { taps = 2, dispel = 2 }, "after a group change")
    Team.Place()
    eq(calls, { taps = 3, dispel = 3 }, "after a placing")
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Group(), "raid")
    eq(calls, { taps = 4, dispel = 4 })
    setRow(PE, "b25Party", false)
    eq(Team.Active(), false)
    eq(calls, { taps = 5, dispel = 5 }, "after the stop")
    -- A Sync that raises is caught and logged; the boxes go on.
    PE.TeamTaps = { Sync = function() error("no sync") end }
    setRow(PE, "b25Party", true)
    eq(Team.Active(), true)
    eq(#PE.errors, 1)
    check(tostring(PE.errors[1].msg):find("no sync", 1, true), "the error is not the hook's")
    -- Neither file there: nothing is called and nothing fails.
    PE.TeamTaps, PE.TeamDispel = nil, nil
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    eq(Team.Shown(), 2)
    eq(#PE.errors, 1)
    PE.TeamTaps, PE.TeamDispel = real.taps, real.dispel
end)

---------------------------------------------------------------------------
-- 0.33.1 (spec docs/superpowers/specs/2026-12-29-0.33.1-lighter.md, section 6): a box asks the
-- game once per event whether its teammate is connected and alive; the class colour takes those
-- answers. The class itself is asked every time, as before (a hidden answer shows green).
---------------------------------------------------------------------------

local function asksAbout(c, name, unit)
    local n = 0
    for _, call in ipairs(c:callsTo(name)) do if call.args[1] == unit then n = n + 1 end end
    return n
end

test("lighter 6: with Class colours On a teammate's health event asks connected and dead once each", function()
    -- The questions are counted from before the addon loads: SlimBars.lua keeps the game's
    -- functions it uses at its start.
    local asked = { UnitIsConnected = 0, UnitIsDeadOrGhost = 0, UnitClassBase = 0 }
    local c, PE, Slim, Team = started({ mates = { mate("Ana", { player = true, class = "MAGE" }) },
        rows = { b25Party = 1, classColour = 1 },
        setup = function(cl)
            for name in pairs(asked) do
                local fn = rawget(cl.env, name)
                check(type(fn) == "function", "nothing to count: " .. name)
                rawset(cl.env, name, function(unit, ...)
                    if unit == "party1" then asked[name] = asked[name] + 1 end
                    return fn(unit, ...)
                end)
            end
        end })
    for name in pairs(asked) do asked[name] = 0 end
    c.world.units.party1.health = 50
    c:fire("UNIT_HEALTH", "party1")
    eq(asked, { UnitIsConnected = 1, UnitIsDeadOrGhost = 1, UnitClassBase = 1 }, "questions for one health event")
    local f = boxFill(c, Team, 1)
    near(f[1], MAGE[1]); near(f[2], MAGE[2]); near(f[3], MAGE[3])
    c:assertClean()
end)

test("lighter 6: the box still goes grey at a death, back to the class colour after, and green for a hidden class", function()
    local c, PE, Slim, Team = classClient()
    local function isMage(what)
        local f = boxFill(c, Team, 1)
        check(math.abs(f[1] - MAGE[1]) < 1e-6 and math.abs(f[2] - MAGE[2]) < 1e-6 and math.abs(f[3] - MAGE[3]) < 1e-6, what .. ": not the class colour")
    end
    isMage("at the start")
    c.world.units.party1.dead, c.world.units.party1.health = true, 0
    c:fire("UNIT_HEALTH", "party1")
    eq(boxFill(c, Team, 1), GREY, "dead")
    c.world.units.party1.dead, c.world.units.party1.health = nil, 60
    c:fire("UNIT_HEALTH", "party1")
    isMage("alive again")
    c.world.units.party1.offline = true
    c:fire("UNIT_CONNECTION", "party1")
    eq(boxFill(c, Team, 1), GREY, "offline")
    c.world.units.party1.offline = nil
    c:fire("UNIT_CONNECTION", "party1")
    isMage("online again")
    -- The class hidden in the middle of a fight: green, as before 0.33.1; plain again: the colour.
    c.world.unitAnswerHidden.UnitClassBase = true
    c:fire("UNIT_HEALTH", "party1")
    eq(boxFill(c, Team, 1), GREEN, "a hidden class")
    c.world.unitAnswerHidden.UnitClassBase = nil
    c:fire("UNIT_HEALTH", "party1")
    isMage("the class plain again")
    -- A hidden connected answer: the box keeps its state and shows green, as before.
    c.world.unitAnswerHidden.UnitIsConnected = true
    c:fire("UNIT_HEALTH", "party1")
    eq(boxFill(c, Team, 1), GREEN, "a hidden connected answer")
    c.world.unitAnswerHidden.UnitIsConnected = nil
    -- Another teammate behind the unit after a change of the group.
    c.world.units.party1 = mate("Eve", { player = true, class = "WARRIOR" })
    c:fire("GROUP_ROSTER_UPDATE")
    local f = boxFill(c, Team, 1)
    check(math.abs(f[1] - MAGE[1]) > 0.01 or math.abs(f[2] - MAGE[2]) > 0.01, "the old teammate's class colour stayed")
    check(not (f[1] == GREEN[1] and f[2] == GREEN[2] and f[3] == GREEN[3]), "the new teammate has no class colour")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("lighter 6: the row changed: the boxes read everything again, as before", function()
    local c, PE, Slim, Team = classClient()
    PE.db.options.ctrlLayout.classColour = 0
    Slim.ClassColour()
    eq(boxFill(c, Team, 1), GREEN, "the row Off")
    PE.db.options.ctrlLayout.classColour = 1
    Slim.ClassColour()
    local f = boxFill(c, Team, 1)
    near(f[1], MAGE[1]); near(f[2], MAGE[2]); near(f[3], MAGE[3])
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.35.0 (spec 1.3, 1.4): a gold edge on the targeted teammate, and the log line for the flashing
---------------------------------------------------------------------------

local function edgeAlpha(c, Team, i) return c._state(Team.view.boxes[i].targetEdge).alpha end
local function targetIs(c, unit)
    c.targeted = unit
    c:fire("PLAYER_TARGET_CHANGED")
end
local function targetClient(o)
    o = o or {}
    return started({ mates = { mate("Ana"), mate("Bo"), mate("Cy"), mate("Di") }, rows = o.rows })
end

test("target 0.35: the targeted teammate's box has the gold edge, the others do not", function()
    local c, PE, Slim, Team = targetClient()
    targetIs(c, "party2")
    eq(edgeAlpha(c, Team, 2), 1)
    for _, i in ipairs({ 1, 3, 4 }) do eq(edgeAlpha(c, Team, i), 0, "box " .. i) end
    local e = Team.view.boxes[2].targetEdge
    check(c._state(e).shown ~= false, "the edge frame is shown")
    targetIs(c, nil)
    for i = 1, 4 do eq(edgeAlpha(c, Team, i), 0, "box " .. i .. " after an enemy or no target") end
    -- Gold, 2 wide, above the name and the fill.
    local gold = false
    for _, t in ipairs(c._state(e).regions or {}) do
        local col = c._state(t).color
        if col and col[1] == 1 and math.abs(col[2] - 0.82) < 1e-6 and col[3] == 0 and col[4] == 1 then gold = true end
    end
    check(gold, "the edge is gold (1, 0.82, 0)")
    check(e:GetFrameLevel() > Team.view.boxes[2].top:GetFrameLevel(), "above the name")
    eq(c._state(e).mouse == true, false, "takes no mouse input")
    c:assertClean()
end)

test("target 0.35: in a fight the answer goes to SetAlphaFromBoolean unread", function()
    local c, PE, Slim, Team = targetClient()
    c:enterCombat()
    c.world.unitSecret = true
    targetIs(c, "party3")
    local s = c._state(Team.view.boxes[3].targetEdge)
    eq(s.alphaBool.secret, true, "the hidden answer went to the game's call")
    eq(s.alphaBool.ifTrue, 1)
    eq(s.alphaBool.ifFalse, 0)
    eq(s.alpha, 1)
    eq(edgeAlpha(c, Team, 1), 0)
    c:assertClean()
end)

test("target 0.35: refused alpha call: see-through for the fight, one log line", function()
    local c, PE, Slim, Team = targetClient()
    c:enterCombat()
    c.world.unitSecret = true
    c.world.alphaBoolRefused = true
    targetIs(c, "party2")
    targetIs(c, "party3")
    for i = 1, 4 do eq(edgeAlpha(c, Team, i), 0, "box " .. i) end
    eq(noted(c, "target edge: the game refused, hidden for this fight"), 1)
    -- The next fight says it once more.
    c.world.unitSecret = false
    c:leaveCombat()
    c:enterCombat()
    c.world.unitSecret = true
    targetIs(c, "party2")
    eq(noted(c, "target edge: the game refused, hidden for this fight"), 2)
end)

test("target 0.35: PLAYER_TARGET_CHANGED is held only while boxes are On and in a party", function()
    local c, PE, Slim, Team = targetClient()
    local _, names = eventsHeld(c)
    eq(names.PLAYER_TARGET_CHANGED, true)
    c.world.group = "none"
    c:fire("GROUP_ROSTER_UPDATE")
    _, names = eventsHeld(c)
    eq(names.PLAYER_TARGET_CHANGED, nil, "solo")
    c.world.group = "party"
    c:fire("GROUP_ROSTER_UPDATE")
    _, names = eventsHeld(c)
    eq(names.PLAYER_TARGET_CHANGED, true, "in a party again")
    setRow(PE, "b25Party", false)
    _, names = eventsHeld(c)
    eq(names.PLAYER_TARGET_CHANGED, nil, "row Off")
    local c2 = started({ on = false, mates = { mate("Ana") } })
    local _, names2 = eventsHeld(c2)
    eq(names2.PLAYER_TARGET_CHANGED, nil, "row Off from the start")
    eq(#c2:callsTo("UnitIsUnit"), 0)
end)

test("target 0.35: no animation", function()
    local c, PE, Slim, Team = targetClient()
    local e = Team.view.boxes[1].targetEdge
    eq(#(c._state(e).anims or {}), 0)
    for _, unit in ipairs({ "party1", "party2", nil, "party4", "party1" }) do
        targetIs(c, unit)
        for i = 1, 4 do
            local a = edgeAlpha(c, Team, i)
            check(a == 0 or a == 1, "alpha " .. tostring(a))
        end
    end
    c:assertClean()
end)

test("flash 0.35: one log line per target change onto a teammate, at most one a second", function()
    local c, PE, Slim, Team = targetClient({ rows = { rangeFade = 1 } })
    local PREFIX = "target onto a teammate: range fade changed "
    local function count()
        local n = 0
        for _, l in ipairs(lines(c)) do if l:find(PREFIX, 1, true) == 1 then n = n + 1 end end
        return n
    end
    targetIs(c, "party2")
    c.world.inRange.party2 = false
    c:fire("UNIT_IN_RANGE_UPDATE", "party2")
    Team.DispelRedrawn(2)
    Team.DispelRedrawn(3)
    c:advance(0.6)
    eq(count(), 1)
    eq(noted(c, PREFIX .. "1, dispel sign changed 2"), 1)
    -- Two target changes inside one second: one line.
    c:advance(2)
    targetIs(c, "party3")
    c:advance(0.2)
    targetIs(c, "party1")
    c:advance(2)
    eq(count(), 2)
    -- A change away from the teammates writes nothing of its own.
    targetIs(c, nil)
    c:advance(2)
    eq(count(), 2)
    c:assertClean()
end)

test("flash 0.35: nothing is counted or timed while the boxes are Off", function()
    local c, PE, Slim, Team = started({ on = false, mates = { mate("Ana") } })
    Team.DispelRedrawn(1)
    targetIs(c, "party1")
    c:advance(1)
    eq(#c:callsTo("UnitIsUnit"), 0)
end)

---------------------------------------------------------------------------
-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 1.5): the game's small timer icons stand
-- right under the boxes. While the game's Utility viewer holds more icons than a row, the boxes
-- (and the tap buttons and the party guard over them) stand one icon row higher, out of a fight.
---------------------------------------------------------------------------
local TL = {}

-- A stand-in for the game's Utility viewer (UtilityCooldownViewer, CooldownViewer.xml) holding n
-- icons: children with a layoutIndex that count while hidden too (includeAsLayoutChildWhenHidden),
-- as the game's pool leaves them; a released one is hidden with no layoutIndex.
function TL.viewer(c, n)
    local v = c.env.CreateFrame("Frame", "UtilityCooldownViewer", c.env.UIParent)
    rawset(c.env, "UtilityCooldownViewer", v)
    v:SetSize(258, 24)
    v:SetPoint("BOTTOMLEFT", c.env.UIParent, "BOTTOMLEFT", 17, 8)
    TL.icons = {}
    TL.set(c, v, n, true)
    return v
end

function TL.set(c, v, n, quiet)
    for i = 1, math.max(n, #TL.icons) do
        local icon = TL.icons[i]
        if not icon then
            icon = c.env.CreateFrame("Frame", nil, v)
            rawset(icon, "includeAsLayoutChildWhenHidden", true)
            TL.icons[i] = icon
        end
        if i <= n then
            rawset(icon, "layoutIndex", i)
            if i % 3 == 0 then icon:Hide() else icon:Show() end -- a spell not ready still keeps its place
        else
            rawset(icon, "layoutIndex", nil)
            icon:Hide()
        end
    end
    if not quiet then c:script(v, "OnSizeChanged", 258, 24) end
end

function TL.client(n, rows, setup)
    local r = { teamTaps = 1 }
    for k, x in pairs(rows or {}) do r[k] = x end
    local v
    local c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo") }, rows = r, setup = function(c2)
        v = TL.viewer(c2, n)
        if setup then setup(c2, v) end
    end })
    return c, PE, Slim, Team, v
end

-- Each box's bottom on screen, Spot(i)'s, and its tap button's.
function TL.bottoms(c, PE, Team)
    local out = {}
    for i = 1, 2 do
        local spotB = select(2, Team.Spot(i))
        local tap = PE.TeamTaps.view.buttons[i]
        out[#out + 1] = { rectOf(c, box(Team, i).frame)[2], spotB, tap and rectOf(c, tap.frame)[2] }
    end
    return out
end

test("timers 0.35: more icons than a row lifts the boxes by one row, outside a fight", function()
    local c, PE, Slim, Team, v = TL.client(0)
    local limit = PE.LayoutPlan.UtilityLimit()
    eq(limit, 10)
    eq(TL.bottoms(c, PE, Team), { { 37, 37, 37 }, { 37, 37, 37 } }, "no icons")
    TL.set(c, v, limit + 1)
    local lift = PE.LayoutPlan.TeamLift()
    eq(lift, 26, "one row of 24 and its gap")
    eq(TL.bottoms(c, PE, Team), { { 37 + lift, 37 + lift, 37 + lift }, { 37 + lift, 37 + lift, 37 + lift } }, "lifted")
    sameGuard(c, Slim, Team, "lifted")
    eq(noted(c, "boxes one row higher: 11 small timer icons, 10 in a row"), 1)
    -- Back to a full row: the boxes are back at 37.
    TL.set(c, v, limit)
    eq(TL.bottoms(c, PE, Team), { { 37, 37, 37 }, { 37, 37, 37 } }, "back")
    sameGuard(c, Slim, Team, "back")
    eq(noted(c, "boxes back at their spot: 10 small timer icons, 10 in a row"), 1)
    -- The same count again moves nothing and says nothing.
    local before = #lines(c)
    TL.set(c, v, limit)
    eq(#lines(c), before)
    eq(#c.blocked, 0)
    c:assertClean()
end)

test("timers 0.35: the viewer's own row length counts, and a viewer already full at the start lifts at once", function()
    local c, PE, Slim, Team = TL.client(8, nil, function(_, v2) rawset(v2, "iconLimit", 7) end)
    eq(TL.bottoms(c, PE, Team), { { 63, 63, 63 }, { 63, 63, 63 } }, "8 icons, 7 in a row")
    c:assertClean()
end)

test("timers 0.35: in a fight nothing moves, one log line, the lift comes at the fight's end", function()
    local c, PE, Slim, Team, v = TL.client(10)
    eq(TL.bottoms(c, PE, Team), { { 37, 37, 37 }, { 37, 37, 37 } })
    c:enterCombat()
    TL.set(c, v, 11)
    TL.set(c, v, 12)
    eq(TL.bottoms(c, PE, Team), { { 37, 37, 37 }, { 37, 37, 37 } }, "moved in a fight")
    eq(noted(c, "a second row of timer icons came in a fight: the boxes move when it ends"), 1)
    eq(#c.blocked, 0)
    c:leaveCombat()
    c:advance(0.1)
    eq(TL.bottoms(c, PE, Team), { { 63, 63, 63 }, { 63, 63, 63 } }, "not lifted when the fight ended")
    sameGuard(c, Slim, Team, "after the fight")
    -- The row goes in the next fight: the boxes drop when it ends.
    c:enterCombat()
    TL.set(c, v, 4)
    eq(TL.bottoms(c, PE, Team), { { 63, 63, 63 }, { 63, 63, 63 } }, "dropped in a fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(TL.bottoms(c, PE, Team), { { 37, 37, 37 }, { 37, 37, 37 } }, "not dropped when the fight ended")
    eq(noted(c, "a second row of timer icons came in a fight: the boxes move when it ends"), 1)
    eq(noted(c, "the second row of timer icons went in a fight: the boxes move when it ends"), 1)
    eq(#c.blocked, 0)
    c:assertClean()
end)

test("timers 0.35: a viewer that cannot be read, or is not there, gives no lift and one log line", function()
    local c, PE, Slim, Team, v = TL.client(12, nil, function(_, v2)
        rawset(v2, "GetChildren", function() error("not now") end)
    end)
    eq(PE.LayoutPlan.TeamLift(), 0)
    eq(TL.bottoms(c, PE, Team), { { 37, 37, 37 }, { 37, 37, 37 } })
    c:script(v, "OnSizeChanged", 258, 48)
    Team.Place()
    local n = 0
    for _, l in ipairs(lines(c)) do if l:find("^the small timer icons could not be counted") then n = n + 1 end end
    eq(n, 1, "said once")
    c:assertClean()
    local d, PEd, _, Teamd = started({ mates = { mate("Ana") } })
    eq(PEd.LayoutPlan.TeamLift(), 0)
    eq(rectOf(d, box(Teamd, 1).frame)[2], 37)
    eq(noted(d, "the small timer icons could not be counted (the game's viewer is not there): the boxes stay at their spot"), 1)
    d:assertClean()
end)

-- 0.35.0 (review): lifted, boxes 3 and 4 would reach the ammo and shard count under the player bar's
-- left end (and a druid's mana strip): they keep their bottom and end a gap under it, as the plan
-- has it (Plan.Rects, Plan.TeamTop); the tap buttons and the guard take the same height.
test("timers 0.35: lifted with the count On, no box lies on the count or the mana strip; buttons and guard follow", function()
    local c, PE, Slim, Team, v
    c, PE, Slim, Team = started({ mates = { mate("Ana"), mate("Bo"), mate("Cy"), mate("Di") },
        rows = { teamTaps = 1, ammoCount = 1 }, setup = function(c2) v = TL.viewer(c2, 0) end })
    local Plan, T = PE.LayoutPlan, PE.LayoutPlan.B25.team
    TL.set(c, v, Plan.UtilityLimit() + 1)
    local lift = Plan.TeamLift()
    eq(lift, 26)
    local W = Plan.SCREEN.w
    local slim = Plan.Rects({ slim = 1, ammoCount = 1 })
    local under = math.min(slim.count[2], slim["druid mana"][2])
    for i = 1, 4 do
        local rect = rectOf(c, box(Team, i).frame)
        local _, sb, _, sh = Team.Spot(i)
        local tap = rectOf(c, PE.TeamTaps.view.buttons[i].frame)
        eq(rect[2], 37 + lift, "box " .. i .. " bottom")
        eq({ sb, sh }, { rect[2], rect[4] }, "box " .. i .. " spot")
        eq(tap, rect, "box " .. i .. " tap button")
        for _, name in ipairs({ "count", "druid mana", "player bar" }) do
            local q = slim[name]
            local across = math.min(rect[1] + rect[3], q[3] + W / 2) - math.max(rect[1], q[1] + W / 2)
            local high = math.min(rect[2] + rect[4], q[4]) - math.max(rect[2], q[2])
            check(not (across > 1e-9 and high > 1e-9), "box " .. i .. " lies on the " .. name)
        end
    end
    eq(rectOf(c, box(Team, 1).frame)[4], T.h, "box 1 full height")
    eq(rectOf(c, box(Team, 4).frame)[4], under - T.gap - 37 - lift, "box 4 ends a gap under the count")
    sameGuard(c, Slim, Team, "lifted, shorter boxes")
    eq(Team.Crowded(), {})
    -- Back to one row: every box full height again.
    TL.set(c, v, Plan.UtilityLimit())
    for i = 1, 4 do eq(rectOf(c, box(Team, i).frame)[4], T.h, "box " .. i .. " height back") end
    eq(#c.blocked, 0)
    c:assertClean()
end)

test("timers 0.35: with the boxes off the viewer is not read", function()
    local c, PE, Slim, Team, v = TL.client(12)
    setRow(PE, "b25Party", false)
    local asked = 0
    rawset(v, "GetChildren", function() asked = asked + 1 end)
    c:script(v, "OnSizeChanged", 258, 48)
    eq(asked, 0, "read while Off")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
