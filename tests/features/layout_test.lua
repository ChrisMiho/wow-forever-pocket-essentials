-- Rules for "Controller layout" (ControllerLayout.lua), the pure half.
-- Source: docs/superpowers/specs/2026-11-21-controller-layout.md ("The template",
-- "Frames", "Swing timers", "Bars") and 2026-11-22-controller-layout-measured-sizes.md
-- (the map's size). Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local function near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-9, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

local HINTS_CVAR_162 = "GamepadShowPersistentInputLegend"

local function plan()
    local c, PE = T.new({})
    local Plan = PE.LayoutPlan
    check(Plan ~= nil, "PE.LayoutPlan is missing")
    return Plan, c, PE
end

local function with(o)
    local out = {}
    for k, v in pairs(o or {}) do out[k] = v end
    return out
end

-- The piece of the list for a system (and index name).
local function piece(list, system, index)
    for _, p in ipairs(list) do
        if p.system == system and p.index == index then return p end
    end
    return nil
end

-- A small stand-in for the enums the shell reads from the game.
local function fakeEnums()
    local e = { system = {}, setting = {}, index = {}, layoutType = { Account = 1, Character = 2 }, style = { Gamepad = 7 } }
    local n = 100
    local function num() n = n + 1 return n end
    for _, s in ipairs({ "Minimap", "ChatFrame", "AuraFrame", "ObjectiveTracker", "StatusTrackingBar", "GamepadMainActionBar",
        "UnitFrame", "SwingTimer" }) do
        e.system[s] = num()
        e.setting[s] = {}
        e.index[s] = {}
    end
    e.setting.Minimap.Size = num()
    for _, k in ipairs({ "WidthHundreds", "WidthTensAndOnes", "HeightHundreds", "HeightTensAndOnes" }) do e.setting.ChatFrame[k] = num() end
    e.setting.ObjectiveTracker.Height = num()
    e.setting.StatusTrackingBar.Size = num()
    for _, k in ipairs({ "Compact", "ShowEmptyBars", "ShouldExpand" }) do e.setting.GamepadMainActionBar[k] = num() end
    for _, k in ipairs({ "Scale", "Width", "Height", "Visibility" }) do e.setting.SwingTimer[k] = num() end
    e.index.AuraFrame.BuffFrame, e.index.AuraFrame.DebuffFrame = 1, 2
    e.index.UnitFrame.Player, e.index.UnitFrame.Target, e.index.UnitFrame.Pet = 1, 2, 8
    e.index.SwingTimer.MainHand, e.index.SwingTimer.OffHand, e.index.SwingTimer.Ranged = 1, 2, 3
    e.index.StatusTrackingBar.StatusTrackingBar1, e.index.StatusTrackingBar.StatusTrackingBar2 = 1, 2
    e.setting.Minimap.HeaderUnderneath = num()
    -- 0.22.0: the game's timers (left out by a test that strips them).
    e.system.CooldownViewer = num()
    e.setting.CooldownViewer = {}
    for _, k in ipairs({ "Orientation", "IconLimit", "IconDirection", "IconSize", "IconPadding", "BarWidthScale" }) do
        e.setting.CooldownViewer[k] = num()
    end
    e.index.CooldownViewer = { Essential = 1, Utility = 2, BuffIcon = 3, BuffBar = 4 }
    -- 0.22.0 (row b22More): the cast bar and the focus frame.
    e.system.CastBar = num()
    e.index.UnitFrame.Focus = 3
    return e
end

local function settingValue(entry, settingNumber)
    for _, s in ipairs(entry.settings) do
        if s.setting == settingNumber then return s.value end
    end
    return nil
end

local function overlapArea(a, b)
    local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
    local h = math.min(a[4], b[4]) - math.max(a[2], b[2])
    return w > 1e-9 and h > 1e-9, w, h
end

-- Blizzard draws each sub-menu button with its "LB + LT" / "RB + RT" prompt under it, the
-- prompt 1 unit into the button (MainActionBarFrame.xml:94-135: the button 38 across at 188
-- up, ActionBarStyles.lua:20; the prompt 72 by 24 at 158 up). The two are one piece of the
-- game's, so that one pair is not checked against each other.
local ONE_PIECE = { ["LB+LT button|LB+LT prompt"] = true, ["RB+RT button|RB+RT prompt"] = true }

-- 0.20.0: the built-in arrangement (Plan.BASE_2) is the one made on the device at 100%. It
-- fits at 80%, 90% and 100%. At 110% and 120% the larger spell panels, 16 lower than until
-- 0.19.0, reach under the screen's bottom edge (3.9 and 8.8) and up into the targeting
-- pictures (17 by 4.9 and 17 by 9.8; with the square map 36 wide). The spec's "As built" names
-- it and the Controller card says how many pairs overlap. The exceptions for a size: nil up
-- to 100%, else { pairs = { ["a|b"] = true }, low = { [name] = true } }.
local function bigSize(size)
    if size <= 100 then return nil end
    return {
        pairs = { ["LB targeting picture|inner left diamond"] = true, ["RB targeting picture|inner right diamond"] = true },
        low = { ["inner left diamond"] = true, ["inner right diamond"] = true, ["outer left diamond"] = true,
            ["outer right diamond"] = true },
    }
end

-- Every rectangle of r is on screen and no two overlap. except: as bigSize gives it; each
-- exception named must then be there (a pair that overlaps, a piece under the bottom edge).
local function checkClear(r, what, except)
    local W, H = 1365.33, 768
    local names = {}
    for name in pairs(r) do names[#names + 1] = name end
    table.sort(names)
    local seen = {}
    for i = 1, #names do
        local a = r[names[i]]
        local low = except and except.low[names[i]]
        check(a[1] >= -W / 2 and a[3] <= W / 2 and (a[2] >= 0 or low) and a[4] <= H, what .. ": " .. names[i] .. " is off screen")
        if low then check(a[2] < 0 and a[2] > -9, what .. ": " .. names[i] .. " is not a little under the bottom edge: " .. a[2]) end
        for j = i + 1, #names do
            if not ONE_PIECE[names[i] .. "|" .. names[j]] then
                local hit, w, h = overlapArea(a, r[names[j]])
                local key = names[i] .. "|" .. names[j]
                if except and except.pairs[key] then
                    check(hit, what .. ": " .. key .. " no longer overlap: remove the exception")
                    seen[key] = true
                else
                    check(not hit, what .. ": " .. names[i] .. " overlaps " .. names[j] .. " (" .. tostring(w) .. " by " .. tostring(h) .. ")")
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Sizes
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------

test("layout: Pieces for the defaults carry the template's anchors and settings", function()
    local Plan = plan()
    local list = Plan.Pieces(with(Plan.DEFAULTS))
    local map = piece(list, "Minimap")
    check(map, "no Minimap piece")
    eq(map.anchor, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", x = -6, y = 0 })
    eq(map.settings, { Size = 2, HeaderUnderneath = 1 })
    eq(map.moved, true)
    local chat = piece(list, "ChatFrame")
    eq(chat.anchor, { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOMLEFT", x = 17, y = 245 })
    eq(chat.settings, { WidthHundreds = 4, WidthTensAndOnes = 50, HeightHundreds = 1, HeightTensAndOnes = 70 })
    -- (0.20.0: 4 higher than until 0.19.0, where they were 40 and 78 down.)
    eq(piece(list, "AuraFrame", "BuffFrame").anchor.y, -36)
    eq(piece(list, "AuraFrame", "DebuffFrame").anchor.y, -74)
    local quest = piece(list, "ObjectiveTracker")
    eq(quest.anchor, { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", x = -5, y = -5 })
    eq(quest.settings, { Height = 0 })
    local tip = piece(list, "HudTooltip")
    eq(tip.anchor, { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", x = -10, y = 236 })
    eq(tip.settings, nil)
    eq(tip.moved, true)
    for _, name in ipairs({ "MainHand", "OffHand", "Ranged" }) do
        local t = piece(list, "SwingTimer", name)
        eq({ t.settings.Scale, t.settings.Width, t.settings.Height }, { 3, 0, 0 }, name)
    end
    eq(piece(list, "SwingTimer", "Ranged").settings.Visibility, 1)
    eq(piece(list, "SwingTimer", "MainHand").settings.Visibility, 1)
    eq(piece(list, "SwingTimer", "OffHand").settings.Visibility, 2)
    for _, name in ipairs({ "StatusTrackingBar1", "StatusTrackingBar2" }) do
        local p = piece(list, "StatusTrackingBar", name)
        check(p, "no " .. name)
        eq(p.settings, { Size = 10 })
        eq(p.moved, true)
    end
    local bar = piece(list, "GamepadMainActionBar")
    eq(bar.settings, { Compact = 0, ShowEmptyBars = 0, ShouldExpand = 0 })
    eq(bar.anchor, nil)
    eq(bar.moved, nil)
end)

test("plan: map bottom middle at 70% with its title under it", function()
    local Plan = plan()
    local map = piece(Plan.Pieces(), "Minimap")
    eq(map.anchor, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", x = -6, y = 0 })
    eq(map.settings, { Size = 2, HeaderUnderneath = 1 })
    -- The round map: 30 up and 10 right of the map's bottom, its 253 frame at 70%. 0.16.0: 4 right
    -- of the centre, so the magnifier left of the strip stays clear of the inner left diamond.
    local r = Plan.Rects()
    near((r.map[1] + r.map[3]) / 2, 4, "round map 4 right of the centre")
    near((r.map[2] + r.map[4]) / 2, 0 + 30 + 253 * 0.7 / 2, "round map centre up")
    near(r.map[3] - r.map[1], 198 * 0.7, "round map width")
    -- The title strip right under it, where the swing timers were.
    eq(r["title strip"], { -6 - 1 - 76, 8, -6 - 1 + 76, 31 })
    check(r["title strip"][4] < r.map[2], "the strip reaches the round map")
end)

test("plan: swing timers stacked above the round map, Main Hand lowest", function()
    local Plan = plan()
    local list = Plan.Pieces()
    -- The round map's top is 187.85 up: Main Hand 6 over it (rounded up), 2 between the timers.
    eq(piece(list, "SwingTimer", "MainHand").anchor, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", x = 4, y = 194 })
    eq(piece(list, "SwingTimer", "OffHand").anchor.y, 208)
    eq(piece(list, "SwingTimer", "Ranged").anchor.y, 222)
    local r = Plan.Rects()
    near(r["MainHand timer"][3] - r["MainHand timer"][1], 170.4, "timer width")
    near(r["MainHand timer"][4] - r["MainHand timer"][2], 12, "timer height")
    near((r["MainHand timer"][1] + r["MainHand timer"][3]) / 2, (r.map[1] + r.map[3]) / 2, "centred on the round map")
    near(r["MainHand timer"][2] - r.map[4], 194 - 187.85, "6 over the round map")
    near(r["OffHand timer"][2] - r["MainHand timer"][4], 2, "2 between")
    near(r["Ranged timer"][2] - r["OffHand timer"][4], 2, "2 between")
    -- Order from the bottom: Main Hand, Off Hand, Ranged, whatever is shown.
    for _, o in ipairs({ { offHand = 0 }, { ranged = 2, mainHand = 2 } }) do
        local l = Plan.Pieces(o)
        eq({ piece(l, "SwingTimer", "MainHand").anchor.y, piece(l, "SwingTimer", "OffHand").anchor.y, piece(l, "SwingTimer", "Ranged").anchor.y }, { 194, 208, 222 })
    end
end)

test("plan: player, pet and target frames", function()
    local Plan = plan()
    local list = Plan.Pieces()
    eq(piece(list, "UnitFrame", "Player").anchor, { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOM", x = -395, y = 56 })
    eq(piece(list, "UnitFrame", "Pet").anchor, { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOM", x = -395, y = 181 })
    eq(piece(list, "UnitFrame", "Target").anchor, { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOM", x = 395, y = 56 })
    for _, i in ipairs({ "Player", "Pet", "Target" }) do eq(piece(list, "UnitFrame", i).moved, true, i) end
    -- The target of target, placed by the module: above the two aura rows, left edges lined up.
    eq(Plan.TOT_SPOT, { point = "BOTTOMLEFT", relativePoint = "TOPLEFT", x = 0, y = 25 })
    eq(Plan.SHOULDERS, { left = { "BOTTOMRIGHT", -178, 155 }, right = { "BOTTOMLEFT", 178, 155 } })
end)

test("plan: the target gets its auras on top", function()
    local Plan = plan()
    eq(piece(Plan.Pieces(), "UnitFrame", "Target").settings, { BuffsOnTop = 1 })
    eq(piece(Plan.Pieces(), "UnitFrame", "Player").settings, nil)
    local e = fakeEnums()
    e.setting.UnitFrame.BuffsOnTop = 501
    local layout = { systems = { { system = e.system.UnitFrame, systemIndex = e.index.UnitFrame.Target, settings = {}, isInDefaultPosition = true,
        anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 } } } }
    Plan.Apply(layout, Plan.Pieces(), e)
    eq(settingValue(layout.systems[1], 501), 1)
    -- A game without the setting: the spot is written, the setting left out.
    e.setting.UnitFrame.BuffsOnTop = nil
    local layout2 = { systems = { { system = e.system.UnitFrame, systemIndex = e.index.UnitFrame.Target, settings = {}, isInDefaultPosition = true,
        anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 } } } }
    Plan.Apply(layout2, Plan.Pieces(), e)
    eq(#layout2.systems[1].settings, 0)
    eq(layout2.systems[1].anchorInfo.offsetY, 56)
end)

test("plan: the target's cast bar lands on screen in the free corner, the aura rows under the target of target", function()
    local Plan = plan()
    local r = Plan.Rects()
    -- Cast bar with the target of target shown (Gamepad UI): 123 right, 46 under the frame's bottom left.
    eq(r["target cast bar"], { 395 + 123, 56 - 46 - 10, 395 + 123 + 150, 56 - 46 })
    local cast = r["target cast bar"]
    check(cast[1] >= -682.6 and cast[3] <= 682.6 and cast[2] >= 0 and cast[4] <= 768, "the cast bar is off screen")
    for _, spot in ipairs({ "inner right diamond", "outer right diamond" }) do
        check(cast[1] > r[spot][3], "the cast bar reaches the " .. spot)
    end
    -- Two rows of 21 with 3 between, up from 6 inside the frame picture's top (192 by 67, centred).
    local pictureTop = 56 + 50 + 33.5
    eq(r["target auras"], { 395 + 20 + 5, 156, 395 + 20 + 5 + 122, pictureTop - 6 + 45 })
    check(r["target auras"][4] < r["target of target"][2], "the aura rows reach the target of target")
    check(r["target auras"][3] <= 682.6, "the aura rows are off screen")
    check(r["target auras"][1] > r["outer right diamond"][3], "the aura rows reach the outer diamond")
end)

test("plan: the face, four diamond spots beside the map, picture 42", function()
    local Plan = plan()
    eq(Plan.FACE, { button = 42, dx = 46, dy = 28 })
    local s = Plan.FaceSpots()
    -- (0.20.0: 50 up, 16 lower than until 0.19.0.)
    eq(s, {
        inner = { left = { x = -170, y = 50 }, right = { x = 170, y = 50 } },
        outer = { left = { x = -316, y = 50 }, right = { x = 316, y = 50 } },
    })
    -- A fresh copy each time.
    s.inner.left.x = 0
    eq(Plan.FaceSpots().inner.left.x, -170)
    -- A diamond is 134 by 98; the inner ones span 103 to 237 from the centre, the outer 249 to 383, 1 to 99 up
    -- (0.20.0; until 0.19.0 17 to 115).
    local r = Plan.Rects()
    for _, name in ipairs({ "inner left diamond", "outer left diamond", "inner right diamond", "outer right diamond" }) do
        check(r[name], "no rectangle for " .. name)
        near(r[name][3] - r[name][1], 134, name .. " width")
        near(r[name][4] - r[name][2], 98, name .. " height")
    end
    eq(r["inner left diamond"], { -237, 1, -103, 99 })
    eq(r["inner right diamond"], { 103, 1, 237, 99 })
    eq(r["outer left diamond"], { -383, 1, -249, 99 })
    eq(r["outer right diamond"], { 249, 1, 383, 99 })
    -- Only the four spots are listed, once each (no per-bar halves).
    for name in pairs(r) do
        check(not name:find(" dpad$") and not name:find(" face$"), "a bar half is listed: " .. name)
    end
end)

test("plan: the states, one panel a side, the triggers swap it", function()
    local Plan = plan()
    local st = Plan.FaceStates()
    eq(st, {
        rest = {
            { group = "main", half = "dpad", spot = "innerLeft" },
            { group = "main", half = "face", spot = "innerRight" },
        },
        lt = {
            { group = "lt", half = "dpad", spot = "outerLeft" },
            { group = "lt", half = "face", spot = "innerLeft" },
            { group = "main", half = "face", spot = "innerRight", quiet = true },
        },
        rt = {
            { group = "main", half = "dpad", spot = "innerLeft", quiet = true },
            { group = "rt", half = "dpad", spot = "innerRight" },
            { group = "rt", half = "face", spot = "outerRight" },
        },
        both = {
            { group = "both", half = "dpad", spot = "innerLeft" },
            { group = "both", half = "face", spot = "innerRight" },
        },
    })
    -- A fresh copy each time.
    st.rest[1].spot = "outerLeft"
    eq(Plan.FaceStates().rest[1].spot, "innerLeft")
    -- In every state: each spot used at most once, each half at most once, and a bar's d-pad left of its own face.
    local spots = Plan.FaceSpots()
    local function x(spot) local ring, side = spot:match("^(%l+)(%u%l+)$") return spots[ring][side:lower()].x end
    for key, list in pairs(Plan.FaceStates()) do
        local usedSpot, usedHalf, at = {}, {}, {}
        for _, e in ipairs(list) do
            check(not usedSpot[e.spot], key .. ": " .. e.spot .. " used twice")
            check(not usedHalf[e.group .. e.half], key .. ": " .. e.group .. " " .. e.half .. " drawn twice")
            usedSpot[e.spot], usedHalf[e.group .. e.half] = true, true
            at[e.group] = at[e.group] or {}
            at[e.group][e.half] = x(e.spot)
        end
        for group, halves in pairs(at) do
            if halves.dpad and halves.face then check(halves.dpad < halves.face, key .. ": " .. group .. " d-pad not left of its face") end
        end
    end
end)

test("plan: the rectangles follow the frames' spots", function()
    local Plan = plan()
    local r = Plan.Rects()
    local list = Plan.Pieces()
    local p = piece(list, "UnitFrame", "Player").anchor
    eq(r.player, { p.x - 232, p.y, p.x, p.y + 100 })
    local pet = piece(list, "UnitFrame", "Pet").anchor
    eq(r.pet, { pet.x - 120, pet.y, pet.x, pet.y + 49 })
    local t = piece(list, "UnitFrame", "Target").anchor
    eq(r.target, { t.x, t.y, t.x + 232, t.y + 100 })
    eq(r["target of target"], { t.x + Plan.TOT_SPOT.x, t.y + 100 + Plan.TOT_SPOT.y, t.x + Plan.TOT_SPOT.x + 120, t.y + 100 + Plan.TOT_SPOT.y + 49 })
    -- The pet and the target of target mirror each other.
    eq({ -r.pet[3], r.pet[2], -r.pet[1], r.pet[4] }, r["target of target"])
end)

test("plan: the four real bars at 60%, two under each inner diamond", function()
    local Plan = plan()
    local s = Plan.BarSpots()
    -- (0.20.0: with their panels, 16 lower than until 0.19.0: 71 and 29 up, were 87 and 45.)
    eq(s.top, { x = -170, y = 71, s = 0.6 })
    eq(s.left, { x = -170, y = 29, s = 0.6 })
    eq(s.right, { x = 170, y = 71, s = 0.6 })
    eq(s.both, { x = 170, y = 29, s = 0.6 })
    -- Old saved values change nothing.
    eq(Plan.BarSpots({ size = 70, fineBoth = 0.85, main = "under", map = 60 }), s)
    -- 124.8 by 40.8 each.
    local real = Plan.RealBarRects()
    for _, bar in ipairs({ "main", "lt", "rt", "both" }) do
        near(real[bar][3] - real[bar][1], 124.8, bar .. " width")
        near(real[bar][4] - real[bar][2], 40.8, bar .. " height")
    end
end)

test("plan: each real bar lies under its own side's inner diamond, clear of everything else", function()
    local Plan = plan()
    local r, real = Plan.Rects(), Plan.RealBarRects()
    local side = { main = "inner left diamond", lt = "inner left diamond", rt = "inner right diamond", both = "inner right diamond" }
    for bar, b in pairs(real) do
        local d = r[side[bar]]
        check(b[1] >= d[1] and b[3] <= d[3] and b[2] >= d[2] and b[4] <= d[4], bar .. " real bar is not under its diamond")
        near((b[1] + b[3]) / 2, (d[1] + d[3]) / 2, bar .. " real bar centred on its diamond")
    end
    -- The two a side do not overlap each other.
    for _, pair in ipairs({ { "main", "lt" }, { "rt", "both" } }) do
        local a, b = real[pair[1]], real[pair[2]]
        check(math.min(a[4], b[4]) - math.max(a[2], b[2]) <= 0, pair[1] .. " and " .. pair[2] .. " real bars overlap")
    end
    -- Clear of the frames, the map, the targeting pictures and every other piece but the inner diamonds.
    for bar, b in pairs(real) do
        for name, a in pairs(r) do
            if name ~= "inner left diamond" and name ~= "inner right diamond" then
                local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
                local h = math.min(a[4], b[4]) - math.max(a[2], b[2])
                check(not (w > 0 and h > 0), bar .. " real bar overlaps " .. name)
            end
        end
    end
end)

test("plan: sub-menu buttons 138 either side at 188 up", function()
    local Plan = plan()
    eq(Plan.BarSpots().bottom, { x = 0, y = 238, s = 1 })
    local w = Plan.Wheels()
    eq({ w[1].x, w[1].y, w[2].x, w[2].y }, { -138, 188, 138, 188 })
end)

test("plan: no piece overlaps another", function()
    local Plan = plan()
    local r = Plan.Rects()
    -- Every piece the spec names is in the check.
    for _, name in ipairs({ "inner left diamond", "outer left diamond", "inner right diamond", "outer right diamond",
        "player", "pet", "target", "target of target", "target auras", "target cast bar", "map", "title strip",
        "MainHand timer", "OffHand timer", "Ranged timer", "LB+LT button", "RB+RT button", "LB targeting picture",
        "RB targeting picture", "quest tracker", "chat", "buffs and debuffs", "XP bars", "round button",
        "LB+LT prompt", "RB+RT prompt", "tooltip" }) do
        check(r[name], "no rectangle for " .. name)
    end
    check(r["hint box"] == nil, "the hint box is listed while it is off")
    checkClear(r, "defaults")
end)

test("plan: the quest tracker top right, the round button bottom left at every size, the tracker clear of the quest arrow", function()
    local Plan = plan()
    local r = Plan.Rects()
    local t = r["quest tracker"]
    local W, H = 1365.33, 768
    eq({ t[1], t[2], t[3], t[4] }, { W / 2 - 5 - 260, H - 5 - 400, W / 2 - 5, H - 5 })
    -- The round button (Hub.lua) at the layout's spot, 10 in, 6 over the player frame's top, at its
    -- three sizes (56 / 60 / 72 px, UI.lua; 768 / 720 units a pixel): clear of the frames and the chat.
    local px = 768 / 720
    for _, size in ipairs(Plan.PANEL_SIZES) do
        local rs = Plan.Rects(size)
        local point, x, y = Plan.HubSpot({ panelSize = size })
        eq({ point, x, y }, { "BOTTOMLEFT", 10, rs.player[4] + 6 }, size .. "%: the round button's spot")
        for _, hub in ipairs({ 56, 60, 72 }) do
            local s = hub * px
            local b = { -W / 2 + x, y, -W / 2 + x + s, y + s }
            for _, name in ipairs({ "player", "pet", "chat", "quest tracker", "LB targeting picture" }) do
                check(not overlapArea(b, rs[name]), size .. "%: the " .. hub .. " px round button overlaps the " .. name)
            end
        end
    end
    -- The quest arrow at its "top" spot: TOP 0, -40 px, 400 px wide (QuestArrow.lua:103, 110), up to 150%.
    local arrowHalf = 400 * px * 1.5 / 2
    check(t[1] > arrowHalf, "the tracker reaches the quest arrow")
end)

test("plan: the frames clear the two wheel circles; the wheels may cover the face", function()
    local Plan = plan()
    local r = Plan.Rects()
    for _, wheel in ipairs(Plan.Wheels()) do
        for _, name in ipairs({ "player", "pet", "target", "target of target", "target auras" }) do
            local b = r[name]
            local nx = math.max(b[1], math.min(wheel.x, b[3]))
            local ny = math.max(b[2], math.min(wheel.y, b[4]))
            local d = math.sqrt((nx - wheel.x) ^ 2 + (ny - wheel.y) ^ 2)
            check(d > wheel.r, name .. " reaches the wheel at " .. wheel.x .. " (" .. d .. ")")
        end
    end
end)

test("plan: old saved option values do not change the plan", function()
    local Plan = plan()
    local old = { main = "under", map = 60, frames = "flat", size = 70, fineMain = 1.15, fineSide = 0.85, fineBoth = 0.85, timers = "bars" }
    eq(Plan.Pieces(old), Plan.Pieces())
    -- Only the three timer visibilities count; a value that is not 0, 1 or 2 is its default.
    eq(piece(Plan.Pieces({ ranged = 0, offHand = 1 }), "SwingTimer", "Ranged").settings.Visibility, 0)
    eq(piece(Plan.Pieces({ ranged = "x", offHand = 7 }), "SwingTimer", "OffHand").settings.Visibility, 2)
end)

---------------------------------------------------------------------------
-- Build and Apply
---------------------------------------------------------------------------

local function baseLayout(e)
    return {
        layoutName = "Gamepad",
        layoutType = 0,
        interfaceStyle = 7,
        systems = {
            { system = e.system.Minimap, anchorInfo = { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", offsetX = -5, offsetY = -5 },
              settings = { { setting = e.setting.Minimap.Size, value = 5 } }, isInDefaultPosition = true },
            { system = e.system.ChatFrame, anchorInfo = { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOMLEFT", offsetX = 1, offsetY = 2 },
              settings = {}, isInDefaultPosition = true },
            { system = 999, settings = { { setting = 1, value = 2 } }, anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 },
              isInDefaultPosition = true },
        },
    }
end

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

test("layout: Build changes the template's pieces, leaves the rest and the base alone", function()
    local Plan = plan()
    local e = fakeEnums()
    local base = baseLayout(e)
    local before = deepCopy(base)
    local layout = Plan.Build(base, with(Plan.DEFAULTS), e)
    eq(base, before, "the base table changed")
    check(layout ~= base, "the base itself was returned")
    eq(layout.layoutName, "Pocket Essentials")
    eq(layout.layoutName, Plan.NAME)
    eq(layout.layoutType, e.layoutType.Account)
    eq(layout.interfaceStyle, e.style.Gamepad)
    eq(layout.systems[3], base.systems[3], "an unrelated system changed")
    local map = layout.systems[1]
    eq(map.isInDefaultPosition, false)
    eq(map.anchorInfo, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = -6, offsetY = 0 })
    eq(settingValue(map, e.setting.Minimap.Size), 2)
    -- A setting missing from the entry is appended.
    local chat = layout.systems[2]
    eq(settingValue(chat, e.setting.ChatFrame.WidthHundreds), 4)
    eq(settingValue(chat, e.setting.ChatFrame.HeightTensAndOnes), 70)
    eq(#chat.settings, 4)
    -- A piece whose system is absent adds nothing.
    eq(#layout.systems, 3)
end)

test("layout: Apply changes only the pieces given and reports how many it changed", function()
    local Plan = plan()
    local e = fakeEnums()
    local layout = baseLayout(e)
    local list = Plan.Pieces(with(Plan.DEFAULTS))
    local only = { piece(list, "Minimap"), piece(list, "UnitFrame", "Pet") }
    eq(Plan.Apply(layout, only, e), 1, "only the Minimap is in this layout")
    eq(layout.systems[1].anchorInfo.offsetY, 0)
    eq(layout.systems[2].isInDefaultPosition, true)
    eq(Plan.Apply(layout, {}, e), 0)
end)

test("layout: a piece with an index only changes the entry with that index", function()
    local Plan = plan()
    local e = fakeEnums()
    local layout = { systems = {
        { system = e.system.UnitFrame, systemIndex = 1, settings = {}, isInDefaultPosition = true,
          anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 } },
        { system = e.system.UnitFrame, systemIndex = 8, settings = {}, isInDefaultPosition = true,
          anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 } },
    } }
    eq(Plan.Apply(layout, Plan.Pieces(with(Plan.DEFAULTS)), e), 2)
    eq(layout.systems[1].anchorInfo.offsetY, 56)
    eq(layout.systems[2].anchorInfo.offsetY, 181)
    eq(layout.systems[2].isInDefaultPosition, false)
end)

test("layout: Apply drops a second anchor when it sets an anchor, and keeps it for settings only", function()
    local Plan = plan()
    local e = fakeEnums()
    local layout = baseLayout(e)
    local second = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 1, offsetY = 1 }
    layout.systems[1].anchorInfo2 = deepCopy(second)
    layout.systems[2].anchorInfo2 = deepCopy(second)
    local list = Plan.Pieces(with({}))
    Plan.Apply(layout, { piece(list, "Minimap") }, e)
    eq(layout.systems[1].anchorInfo2, nil)
    eq(layout.systems[2].anchorInfo2, second, "an untouched entry lost its second anchor")
    local settingsOnly = { system = "ChatFrame", settings = { WidthHundreds = 4 } }
    Plan.Apply(layout, { settingsOnly }, e)
    eq(layout.systems[2].anchorInfo2, second, "a settings-only piece dropped the second anchor")
end)

---------------------------------------------------------------------------
-- 0.11.1 template changes (spec 2026-11-23-controller-layout-0.11.1.md, 1, 3 and 4)
---------------------------------------------------------------------------

test("plan: XP bars top middle at 100%", function()
    local Plan = plan()
    for _, o in ipairs({ with(Plan.DEFAULTS), with({ offHand = 0 }) }) do
        local list = Plan.Pieces(o)
        local one = piece(list, "StatusTrackingBar", "StatusTrackingBar1")
        eq(one.anchor, { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", x = 0, y = -2 })
        eq(one.settings, { Size = 10 })
        eq(one.moved, true)
        -- The second bar right under the first: a bar is 17 high (STATUS_BAR_CONTAINER_HEIGHT,
        -- Blizzard_StatusTrackingBar/Camelot/StatusTrackingBarConstants.lua:2).
        local two = piece(list, "StatusTrackingBar", "StatusTrackingBar2")
        eq(two.anchor, { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", x = 0, y = -19 })
        eq(two.settings, { Size = 10 })
        eq(two.moved, true)
    end
    -- Written into a layout: both entries get the spot, the size, and leave their default position.
    local e = fakeEnums()
    local base = { systems = {
        { system = e.system.StatusTrackingBar, systemIndex = 1, isInDefaultPosition = true,
          settings = { { setting = e.setting.StatusTrackingBar.Size, value = 16 } },
          anchorInfo = { point = "BOTTOM", relativeTo = "StatusTrackingBarManager", relativePoint = "BOTTOM", offsetX = 0, offsetY = 0 } },
        { system = e.system.StatusTrackingBar, systemIndex = 2, isInDefaultPosition = true,
          settings = { { setting = e.setting.StatusTrackingBar.Size, value = 16 } },
          anchorInfo = { point = "BOTTOM", relativeTo = "StatusTrackingBarManager", relativePoint = "BOTTOM", offsetX = 0, offsetY = 17 } },
    } }
    local layout = Plan.Build(base, with(Plan.DEFAULTS), e)
    eq(layout.systems[1].anchorInfo, { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 0, offsetY = -2 })
    eq(layout.systems[2].anchorInfo, { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 0, offsetY = -19 })
    for i = 1, 2 do
        eq(settingValue(layout.systems[i], e.setting.StatusTrackingBar.Size), 10, "bar " .. i .. " size")
        eq(layout.systems[i].isInDefaultPosition, false, "bar " .. i .. " moved")
    end
end)

test("plan: minimap header underneath", function()
    local Plan = plan()
    local e = fakeEnums()
    eq(piece(Plan.Pieces(), "Minimap").settings.HeaderUnderneath, 1)
    local layout = Plan.Build(baseLayout(e), with(Plan.DEFAULTS), e)
    eq(settingValue(layout.systems[1], e.setting.Minimap.HeaderUnderneath), 1)
    eq(settingValue(layout.systems[1], e.setting.Minimap.Size), 2)
    eq(#layout.systems[1].settings, 2, "Size and HeaderUnderneath")
end)

test("plan: no HeaderUnderneath enum leaves it out", function()
    local Plan = plan()
    local e = fakeEnums()
    e.setting.Minimap.HeaderUnderneath = nil
    local layout = Plan.Build(baseLayout(e), with(Plan.DEFAULTS), e)
    local map = layout.systems[1]
    eq(#map.settings, 1, "only Size")
    eq(settingValue(map, e.setting.Minimap.Size), 2)
    eq(map.anchorInfo.offsetY, 0)
end)

test("plan: buffs, debuffs, tracker spots", function()
    local Plan = plan()
    local list = Plan.Pieces(with(Plan.DEFAULTS))
    -- 0.16.0: the buffs 10 left of the tracker, the debuff row 38 under them. 0.20.0: their top
    -- at the XP bars' bottom (36 down; until 0.19.0 4 under it).
    eq(piece(list, "AuraFrame", "BuffFrame").anchor,
        { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", x = -275, y = -36 })
    eq(piece(list, "AuraFrame", "DebuffFrame").anchor,
        { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", x = -275, y = -74 })
    local quest = piece(list, "ObjectiveTracker")
    eq(quest.anchor, { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", x = -5, y = -5 })
    eq(quest.settings, { Height = 0 })
    local r = Plan.Rects()
    near(r["buffs and debuffs"][3], r["quest tracker"][1] - 10, "10 left of the tracker")
    near(r["XP bars"][2] - r["buffs and debuffs"][4], 0, "at the XP bars' bottom edge (0.20.0; until 0.19.0 4 under it)")
    -- The chat bottom left, 450 by 170, 6 over the round button (higher than the pet frame).
    local chat = piece(list, "ChatFrame")
    eq(chat.anchor, { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOMLEFT", x = 17, y = 245 })
    eq(chat.settings, { WidthHundreds = 4, WidthTensAndOnes = 50, HeightHundreds = 1, HeightTensAndOnes = 70 })
end)

---------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------

test("layout: registered, off, with its defaults, a Controller tab and no work while off", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("ctrlLayout")
    check(mod ~= nil, "the feature did not register")
    eq(mod.label, "Controller layout")
    eq(mod.desc, "Map bottom middle, a spell panel each side (hold LT or RT to swap), chat on the left above the PE button.")
    eq(mod.order, 60)
    eq(mod.experimental, true)
    eq(mod.statusWhenOff, true)
    check(not PE:IsModuleEnabled("ctrlLayout"), "the feature is on at first install")
    for k, v in pairs(PE.LayoutPlan.DEFAULTS) do eq(mod.defaults[k], v, "default " .. k) end
    eq(mod.defaults.prev, false)
    eq(mod.defaults.prevs, nil, "0.11.1's entries by name are only read")
    eq(mod:status(), "Needs a reload to switch on or off. Off brings back your own layout.")
    eq(PE.SETTINGS_TABS[6].id, "controller")
    eq(PE.SETTINGS_TABS[6].label, "Controller")
    eq(PE.SETTINGS_TABS[6].features, { "ctrlLayout" })
    eq(PE.SETTINGS_TABS[7].id, "gameFixes")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Switching on and off (spec "Switching on", "Switching off")
---------------------------------------------------------------------------

local NAME = "Pocket Essentials"
local RELOAD = "Reload to finish the layout change."
local USING = "Using the Pocket Essentials layout. Move the map, chat or frames in Edit Mode if you like."
local ANOTHER = "Another Edit Mode layout is active. Pick Pocket Essentials in Edit Mode, or switch this off and on."
local OFF_TEXT = "Needs a reload to switch on or off. Off brings back your own layout."

-- Saved layouts as the game stores them (fake client: Account 1, Character 2, Gamepad style 1).
local function saved(name, layoutType, style)
    return { layoutName = name, layoutType = layoutType or 1, interfaceStyle = style or 1, systems = {
        { system = 2, isInDefaultPosition = true, settings = {},
          anchorInfo = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 1, offsetY = 2 } },
    } }
end

-- A client with the Gamepad UI on and this list of saved layouts, `active` counting the three presets.
local function layoutClient(list, active, extra)
    extra = extra or {}
    return T.new({ gamepadUI = extra.gamepadUI ~= false, saved = extra.saved, setup = function(c)
        c.world.layouts = { layouts = list or {}, activeLayout = active or 3 }
        if extra.setup then extra.setup(c) end
    end })
end

local function switchOn(c, PE)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(0.1)
end

local function switchOff(c, PE)
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
end

local function statusText(PE)
    local s = PE:GetModule("ctrlLayout"):status()
    if type(s) == "table" then return table.concat(s, "\n") end
    return s
end

local function reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

local function layoutCalls(c)
    return #c:callsTo("C_EditMode.SaveLayouts") + #c:callsTo("C_EditMode.SetActiveLayout") + #c:callsTo("C_EditMode.OnLayoutAdded")
end

local function opts(PE) return PE:GetModule("ctrlLayout").opts end

-- The stand-in's character name and realm (UnitName("player"), GetRealmName()): 0.11.1's key.
local KEY = "Tester-Camelot"

-- This character's own saved table (PocketEssentialsCharDB) in a client.
local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

-- This character's remembered layout (PE.charDB.ctrlLayoutPrev), or nil.
local function prev(PE)
    local t = PE.charDB
    local entry = type(t) == "table" and t.ctrlLayoutPrev or nil
    return type(entry) == "table" and entry or nil
end

-- Every SaveLayouts call sent the whole list the way Blizzard does: the three presets first
-- (Modern, Classic, Gamepad), then the saved layouts. Returns how many calls there were.
local function checkSaves(c)
    local saves = c:callsTo("C_EditMode.SaveLayouts")
    for n, call in ipairs(saves) do
        local list = call.args[1] and call.args[1].layouts
        check(type(list) == "table", "SaveLayouts call " .. n .. " has no list")
        for i = 1, 3 do
            local l = list[i]
            check(type(l) == "table" and l.layoutType == 0 and l.layoutIndex == i - 1,
                "SaveLayouts call " .. n .. ": entry " .. i .. " is not preset " .. (i - 1))
        end
        for i = 4, #list do
            check(list[i].layoutType ~= 0, "SaveLayouts call " .. n .. ": a preset after the presets at " .. i)
        end
    end
    return #saves
end

test("layout: on from the Gamepad preset saves a new account-wide Gamepad layout after the presets and makes it active", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature did not stay on")
    local saves = c:callsTo("C_EditMode.SaveLayouts")
    eq(#saves, 1, "SaveLayouts calls")
    local list = saves[1].args[1].layouts
    eq(#list, 4, "presets plus the new layout")
    for i = 1, 3 do eq(list[i].layoutType, 0, "preset " .. i .. " first") end
    local ours = list[4]
    eq(ours.layoutName, NAME)
    eq(ours.layoutType, 1, "Account")
    eq(ours.interfaceStyle, 1, "Gamepad")
    eq(ours.layoutIndex, nil, "the preset-only field was kept")
    -- Built from the Gamepad preset: its map moved, its action bar entry untouched.
    eq(ours.systems[1].anchorInfo, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = -6, offsetY = 0 })
    eq(ours.systems[1].isInDefaultPosition, false)
    eq(ours.systems[2].isInDefaultPosition, true)
    local added = c:callsTo("C_EditMode.OnLayoutAdded")
    eq(#added, 1, "OnLayoutAdded calls")
    eq({ added[1].args[1], added[1].args[2], added[1].args[3] }, { 4, true, false })
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 0)
    eq(c.world.layouts.activeLayout, 4)
    eq(c.world.layouts.layouts[1].layoutName, NAME)
    eq(type(prev(PE)), "table")
    eq(prev(PE).preset, 2, "the Gamepad preset's id")
    eq(reloadReason(PE), RELOAD)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("layout: on with two account and one character layout inserts the new one after the account ones", function()
    local c, PE = layoutClient({ saved("A1"), saved("A2"), saved("C1", 2) }, 1)
    switchOn(c, PE)
    local saves = c:callsTo("C_EditMode.SaveLayouts")
    eq(#saves, 1)
    local list = saves[1].args[1].layouts
    eq(#list, 7)
    eq(list[6].layoutName, NAME)
    eq(list[7].layoutName, "C1")
    local added = c:callsTo("C_EditMode.OnLayoutAdded")
    eq(added[1].args[1], 6)
    eq(c.world.layouts.layouts[3].layoutName, NAME)
    eq(c.world.layouts.activeLayout, 6)
    -- Modern was active: remembered by its preset id.
    eq(prev(PE).preset, 0)
    eq(prev(PE).name, "Modern")
    c:assertClean()
end)

test("layout: the template starts from the active layout when that one is a Gamepad layout", function()
    local mine = saved("Mine")
    local c, PE = layoutClient({ mine }, 4)
    switchOn(c, PE)
    local list = c:callsTo("C_EditMode.SaveLayouts")[1].args[1].layouts
    local ours = list[5]
    eq(ours.layoutName, NAME)
    eq(#ours.systems, 1, "not built from the Gamepad preset")
    eq(ours.systems[1].anchorInfo.offsetY, 0)
    eq(list[4].layoutName, "Mine")
    eq(list[4].systems[1].anchorInfo.offsetY, 2, "the player's own layout changed")
    eq(prev(PE), { name = "Mine", layoutType = 1 })
    c:assertClean()
end)

test("layout: on writes the map's title under the map; a game without that setting leaves it out", function()
    -- The stand-in's Gamepad preset has the map as system 2 with Size (setting 2) = 5;
    -- HeaderUnderneath is setting 0 (EditModeManagerConstantsDocumentation.lua:580).
    local function mapEntry(c)
        for _, l in ipairs(c.world.layouts.layouts) do
            if l.layoutName == NAME then
                for _, entry in ipairs(l.systems) do if entry.system == 2 then return entry end end
            end
        end
    end
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    local map = mapEntry(c)
    check(map, "no map entry in our layout")
    local values = {}
    for _, st in ipairs(map.settings) do values[st.setting] = st.value end
    eq(values, { [0] = 1, [2] = 2 })
    c:assertClean()
    local c2, PE2 = layoutClient({}, 3, { setup = function(c2) rawset(c2.env.Enum.EditModeMinimapSetting, "HeaderUnderneath", nil) end })
    switchOn(c2, PE2)
    check(PE2:IsModuleEnabled("ctrlLayout"), "the feature did not stay on")
    local map2 = mapEntry(c2)
    eq(#map2.settings, 1, "only Size")
    eq(map2.settings[1].value, 2)
end)

test("layout: on with five account layouts refuses, says why, and switches back off", function()
    local c, PE = layoutClient({ saved("A1"), saved("A2"), saved("A3"), saved("A4"), saved("A5") }, 3)
    switchOn(c, PE)
    eq(layoutCalls(c), 0, "a layout call was made")
    check(not PE:IsModuleEnabled("ctrlLayout"), "the feature stayed on")
    eq(PE:IsModuleSavedOn("ctrlLayout"), false)
    local text = statusText(PE)
    check(text:find("You already have 5 account-wide layouts. Delete one in Edit Mode, then switch this on again.", 1, true),
        "status: " .. tostring(text))
    eq(prev(PE), nil)
    eq(reloadReason(PE), nil)
    c:assertClean()
    -- The refusal goes away when the player tries again.
    c.world.layouts.layouts[5] = nil
    switchOn(c, PE)
    eq(statusText(PE), USING)
end)

test("layout: on when Pocket Essentials already exists activates it and leaves it as it is", function()
    local ours = saved(NAME)
    ours.systems[1].anchorInfo.offsetX = 123 -- the player's own change
    local c, PE = layoutClient({ saved("A1"), ours }, 4)
    opts(PE).template = PE.LayoutPlan.TEMPLATE -- built from this template (an older one is rebuilt first)
    -- ... by 0.20.0, with the built-in arrangement 2 (one written by 0.19.0 gets it once: arrange_test.lua).
    opts(PE).offsetsWritten = { ["buffs and debuffs"] = { x = 0, y = 4 } }
    switchOn(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 0)
    eq(#c:callsTo("C_EditMode.OnLayoutAdded"), 0)
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(#set, 1)
    eq(set[1].args[1], 5)
    eq(c.world.layouts.activeLayout, 5)
    eq(c.world.layouts.layouts[2].systems[1].anchorInfo.offsetX, 123)
    eq(prev(PE), { name = "A1", layoutType = 1 })
    eq(reloadReason(PE), RELOAD)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("layout: on when Pocket Essentials is already the active layout changes nothing", function()
    local c, PE = layoutClient({ saved(NAME) }, 4)
    switchOn(c, PE)
    eq(layoutCalls(c), 0)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature did not stay on")
    eq(type(prev(PE)), "table")
    eq(reloadReason(PE), nil)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("layout: on while Edit Mode is open refuses and switches back off", function()
    local c, PE = layoutClient({}, 3, { setup = function(c) c.world.editMode = true end })
    switchOn(c, PE)
    eq(layoutCalls(c), 0)
    check(not PE:IsModuleEnabled("ctrlLayout"), "the feature stayed on")
    check(statusText(PE):find("Close Edit Mode first.", 1, true), "status: " .. tostring(statusText(PE)))
    check(statusText(PE):find(OFF_TEXT, 1, true), "the reload note went away")
    c:assertClean()
end)

test("layout: on when the game refuses the name refuses and switches back off", function()
    local c, PE = layoutClient({}, 3, { setup = function(c) c.world.layoutNameRefused = true end })
    switchOn(c, PE)
    eq(layoutCalls(c), 0)
    check(not PE:IsModuleEnabled("ctrlLayout"), "the feature stayed on")
    check(statusText(PE):find("The game refused the layout name.", 1, true), "status: " .. tostring(statusText(PE)))
    c:assertClean()
end)

test("layout: on in combat waits for the fight to end", function()
    local c, PE = layoutClient({}, 3)
    c:enterCombat()
    switchOn(c, PE)
    eq(layoutCalls(c), 0, "a layout call in combat")
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(c.world.layouts.activeLayout, 4)
    c:assertClean()
end)

test("layout: on and off again in one fight changes nothing", function()
    local c, PE = layoutClient({}, 3)
    c:enterCombat()
    switchOn(c, PE)
    switchOff(c, PE)
    c:leaveCombat()
    c:advance(0.1)
    eq(layoutCalls(c), 0)
    eq(reloadReason(PE), nil)
    c:assertClean()
end)

test("layout: blocked without the game's Gamepad UI", function()
    local c, PE = layoutClient({}, 3, { gamepadUI = false })
    local state, detail = PE:GetModuleState("ctrlLayout")
    eq(state, "blocked")
    eq(detail, "Needs the game's Gamepad UI (Options, Controller, Enable Gamepad UI).")
    switchOn(c, PE)
    check(not PE:IsModuleEnabled("ctrlLayout"), "switched on while blocked")
    eq(layoutCalls(c), 0)
    c:assertClean()
end)

test("layout: not blocked with the Gamepad UI on", function()
    local _, PE = layoutClient({}, 3)
    eq(PE:GetModuleState("ctrlLayout"), "off")
end)

test("layout: a layout list that raises or is empty logs an error and switches back off", function()
    for _, how in ipairs({ "raises", "empty" }) do
        local c, PE = layoutClient({}, 3, { setup = function(c)
            if how == "raises" then c.world.layoutsBroken = true else c.world.layouts = {} end
        end })
        switchOn(c, PE)
        check(#PE.errors >= 1, how .. ": no error logged")
        check(not PE:IsModuleEnabled("ctrlLayout"), how .. ": the feature stayed on")
        eq(#c:callsTo("C_EditMode.SaveLayouts"), 0, how)
        eq(prev(PE), nil, how)
    end
end)

test("layout: off brings back the remembered preset, keeps our layout saved, and asks for a reload", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    PE.reloadReasons[1] = nil
    switchOff(c, PE)
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(#set, 1)
    eq(set[1].args[1], 3)
    eq(c.world.layouts.activeLayout, 3)
    eq(prev(PE), nil)
    eq(reloadReason(PE), RELOAD)
    eq(c.world.layouts.layouts[1].layoutName, NAME, "our layout was deleted")
    eq(statusText(PE), OFF_TEXT)
    c:assertClean()
end)

test("layout: off brings back a remembered saved layout by name and type", function()
    local c, PE = layoutClient({ saved("Mine", 2), saved(NAME) }, 4)
    switchOn(c, PE)
    eq(c.world.layouts.activeLayout, 5)
    -- The player renames nothing, but the list order changes: found by name, not index.
    local list = c.world.layouts.layouts
    list[1], list[2] = list[2], list[1]
    c.world.layouts.activeLayout = 4
    switchOff(c, PE)
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(set[#set].args[1], 5)
    eq(c.world.layouts.activeLayout, 5)
    eq(c.world.layouts.layouts[2].layoutName, "Mine")
    c:assertClean()
end)

test("layout: off with the remembered layout deleted falls back to the Gamepad preset", function()
    local c, PE = layoutClient({ saved("Mine") }, 4)
    switchOn(c, PE)
    eq(c.world.layouts.activeLayout, 5)
    -- The player deletes "Mine" in Edit Mode.
    c.world.layouts = { layouts = { c.world.layouts.layouts[2] }, activeLayout = 4 }
    eq(c.world.layouts.layouts[1].layoutName, NAME)
    switchOff(c, PE)
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(set[#set].args[1], 3)
    eq(c.world.layouts.activeLayout, 3)
    c:assertClean()
end)

test("layout: off when another layout is active leaves the layouts alone", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    c.world.layouts.activeLayout = 1 -- the player picked Modern in Edit Mode
    eq(statusText(PE), ANOTHER)
    switchOff(c, PE)
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 0)
    eq(c.world.layouts.activeLayout, 1)
    eq(prev(PE), nil)
    c:assertClean()
end)

test("layout: a later login with the feature on changes no layout", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    local db = rawget(c.env, "PocketEssentialsDB")
    local c2, PE2 = T.new({ gamepadUI = true, saved = db, savedChar = charDB(c), setup = function(c2) c2.world.layouts = c.world.layouts end })
    check(PE2:IsModuleEnabled("ctrlLayout"), "not on after the login")
    eq(layoutCalls(c2), 0, "a layout call at login")
    eq(reloadReason(PE2), nil)
    eq(statusText(PE2), USING)
    c2:assertClean()
    -- Another layout picked meanwhile: still nothing changed, and the status says so.
    local c3, PE3 = T.new({ gamepadUI = true, saved = db, savedChar = charDB(c), setup = function(c3)
        c3.world.layouts = { layouts = c.world.layouts.layouts, activeLayout = 2 }
    end })
    eq(layoutCalls(c3), 0)
    eq(statusText(PE3), ANOTHER)
    c3:assertClean()
end)

---------------------------------------------------------------------------
-- Switching on: game calls that fail or answer late (review of task 2)
---------------------------------------------------------------------------

test("layout: every SaveLayouts call starts with the three presets", function()
    local c, PE = layoutClient({ saved("A1"), saved("C1", 2) }, 1)
    switchOn(c, PE)
    eq(checkSaves(c), 1)
    c:assertClean()
end)

test("layout: the stand-in records a SaveLayouts call whose list does not start with the presets", function()
    local c = layoutClient({}, 3)
    local ok = pcall(c.env.C_EditMode.SaveLayouts, { layouts = { saved("A1") }, activeLayout = 3 })
    eq(ok, false)
    eq(#c.errors, 1)
    eq(#c.world.layouts.layouts, 0, "the list was saved anyway")
end)

test("layout: on when the re-read does not show ours active yet stays on and asks for the reload", function()
    local c, PE = layoutClient({}, 3, { setup = function(c) c.world.layoutsLag = true end })
    switchOn(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature switched itself off")
    eq(PE:IsModuleSavedOn("ctrlLayout"), true)
    eq(type(prev(PE)), "table")
    eq(reloadReason(PE), RELOAD)
    eq(statusText(PE), ANOTHER)
    c:assertClean()
end)

test("layout: on when SaveLayouts raises logs it, switches back off and remembers nothing", function()
    local c, PE = layoutClient({}, 3, { setup = function(c) c.world.layoutCallFails.SaveLayouts = true end })
    switchOn(c, PE)
    check(#PE.errors >= 1, "no error logged")
    check(not PE:IsModuleEnabled("ctrlLayout"), "the feature stayed on")
    eq(prev(PE), nil)
    eq(#c:callsTo("C_EditMode.OnLayoutAdded"), 0)
    eq(reloadReason(PE), nil)
end)

test("layout: on when OnLayoutAdded raises logs it and switches back off; our saved layout stays", function()
    local c, PE = layoutClient({}, 3, { setup = function(c) c.world.layoutCallFails.OnLayoutAdded = true end })
    switchOn(c, PE)
    check(#PE.errors >= 1, "no error logged")
    check(not PE:IsModuleEnabled("ctrlLayout"), "the feature stayed on")
    eq(c.world.layouts.layouts[1].layoutName, NAME)
    eq(c.world.layouts.activeLayout, 3, "the previous layout is still the active one")
    eq(prev(PE), nil, "the switch-off ran and found nothing to undo")
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 0)
end)

test("layout: on with a character layout first and an account layout after inserts after the account one", function()
    local c, PE = layoutClient({ saved("C1", 2), saved("A1") }, 3)
    switchOn(c, PE)
    eq(c:callsTo("C_EditMode.OnLayoutAdded")[1].args[1], 6)
    local list = c.world.layouts.layouts
    eq({ list[1].layoutName, list[2].layoutName, list[3].layoutName }, { "C1", "A1", NAME })
    eq(checkSaves(c), 1)
    c:assertClean()
end)

test("layout: off brings back a remembered character layout by name and type", function()
    local c, PE = layoutClient({ saved("Mine", 2) }, 4)
    switchOn(c, PE)
    eq(prev(PE), { name = "Mine", layoutType = 2 })
    eq(c.world.layouts.activeLayout, 4, "ours goes before the character layout")
    switchOff(c, PE)
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(set[#set].args[1], 5, "Mine moved to index 5")
    eq(c.world.layouts.layouts[2].layoutName, "Mine")
    c:assertClean()
end)

test("layout: off when SetActiveLayout raises keeps the remembered layout for the next try", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    c.world.layoutCallFails.SetActiveLayout = true
    switchOff(c, PE)
    check(#PE.errors >= 1, "no error logged")
    eq(type(prev(PE)), "table", "the remembered layout was forgotten")
    -- On and off again once the game takes the call: back to the Gamepad preset.
    PE:ClearErrors()
    c.world.layoutCallFails.SetActiveLayout = nil
    switchOn(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "on again wrote another layout")
    switchOff(c, PE)
    eq(c.world.layouts.activeLayout, 3)
    eq(prev(PE), nil)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Bars (spec "Bars (placed by the addon)", "While on", "Switching off" step 1)
---------------------------------------------------------------------------

-- The five frames the addon moves, from the stand-in's GamepadMainActionBarFrame.
local function barFrames(c)
    local pu = c.env.GamepadMainActionBarFrame.PageUnit
    return {
        top = pu.TopCenteredAnchor, left = pu.LeftCenteredAnchor, right = pu.RightCenteredAnchor,
        bottom = pu.BottomCenteredAnchor, both = pu.BottomCenteredAnchor.Bar,
    }, pu
end

-- Points and scale of a frame, read from the stand-in's own record (no method call).
local function frameState(c, f)
    local st = c._state(f)
    local points = {}
    for i, p in ipairs(st.points) do points[i] = { p.point, p.rel, p.relPoint, p.x, p.y } end
    return { points = points, scale = st.scale }
end

local function allStates(c)
    local out = {}
    for k, f in pairs((barFrames(c))) do out[k] = frameState(c, f) end
    return out
end

-- Calls the addon (or anyone) made on the bar frames, from c.calls.
local function barCalls(c, method)
    local n = 0
    for _, call in ipairs(c.calls) do
        if call.name:match("^GamepadBar%.") and (method == nil or call.name:match(":" .. method .. "$")) then n = n + 1 end
    end
    return n
end

-- The frame sits where Plan.BarSpots puts that group: CENTER on UIParent's BOTTOM at (x / s, y / s), scale s.
local function placedAt(c, f, spot, what)
    local st = frameState(c, f)
    eq(#st.points, 1, what .. ": number of points")
    local p = st.points[1]
    eq({ p[1], p[2], p[3] }, { "CENTER", c.env.UIParent, "BOTTOM" }, what .. ": anchor")
    near(p[4], spot.x / spot.s, what .. ": x")
    near(p[5], spot.y / spot.s, what .. ": y")
    near(st.scale, spot.s, what .. ": scale")
end

test("layout: on with ours active places the bar anchors and the both-triggers bar", function()
    local c, PE = layoutClient({}, 3)
    local spots = PE.LayoutPlan.BarSpots(PE.LayoutPlan.DEFAULTS)
    switchOn(c, PE)
    local f = barFrames(c)
    placedAt(c, f.left, spots.left, "left")
    near(frameState(c, f.left).scale, 0.6, "left scale")
    placedAt(c, f.right, spots.right, "right")
    placedAt(c, f.top, spots.top, "top")
    placedAt(c, f.bottom, spots.bottom, "bottom")
    eq(frameState(c, f.bottom).scale, 1)
    placedAt(c, f.both, spots.both, "both-triggers bar")
    near(frameState(c, f.both).scale, 0.6, "both-triggers scale")
    c:assertClean()
end)

test("layout: the bars are never touched in combat, and placed once the fight ends", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    c:enterCombat()
    switchOn(c, PE)
    eq(barCalls(c, "SetPoint") + barCalls(c, "SetScale") + barCalls(c, "ClearAllPoints"), 0)
    eq(allStates(c), before)
    c:leaveCombat()
    c:advance(0.1)
    check(barCalls(c, "SetPoint") >= 5, "the bars were not placed after the fight")
    -- An Edit Mode change during a fight waits too.
    local calls = barCalls(c)
    c:enterCombat()
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    local _, pu = barFrames(c)
    pu:RefreshCompactLayout()
    eq(barCalls(c) - calls, 0, "a bar frame was touched in combat")
    c:leaveCombat()
    c:advance(0.1)
    placedAt(c, barFrames(c).left, PE.LayoutPlan.BarSpots(PE.LayoutPlan.DEFAULTS).left, "left after the fight")
    c:assertClean()
end)

test("layout: the PE button takes the layout's spot when the bars are placed and leaves it when they are put back", function()
    local c, PE = layoutClient({}, 3)
    local button = PE.Hub.button
    local before = { button:GetPoint(1) }
    switchOn(c, PE)
    local _, x, y = PE.LayoutPlan.HubSpot(PE.LayoutPlan.PanelSize(PE.LayoutPlan.DEFAULTS))
    local p, _, _, px, py = button:GetPoint(1)
    eq({ p, px, py }, { "BOTTOMLEFT", x, y }, "the button is not at the layout's spot")
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    local q, _, _, qx, qy = button:GetPoint(1)
    eq({ q, qx, qy }, { before[1], before[4], before[5] }, "the button did not go back")
    c:assertClean("hub spot")
end)

test("layout: another layout picked puts the bars back as the game had them", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    switchOn(c, PE)
    c.world.layouts.activeLayout = 1
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(allStates(c), before)
    check(statusText(PE):find("Another Edit Mode layout is active", 1, true), "status: " .. tostring(statusText(PE)))
    -- Picked again: placed again.
    c.world.layouts.activeLayout = 4
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    placedAt(c, barFrames(c).left, PE.LayoutPlan.BarSpots().left, "placed again")
    c:assertClean()
end)

test("layout: our layout deleted puts the bars back, with no error", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    switchOn(c, PE)
    c.world.layouts = { layouts = {}, activeLayout = 3 }
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(allStates(c), before)
    check(statusText(PE):find("Another Edit Mode layout is active", 1, true), "status: " .. tostring(statusText(PE)))
    c:assertClean()
end)

test("layout: the game's RefreshCompactLayout re-anchors the bars; while on they are placed again, while off left alone", function()
    local c, PE = layoutClient({}, 3)
    local spots = PE.LayoutPlan.BarSpots(PE.LayoutPlan.DEFAULTS)
    switchOn(c, PE)
    local f, pu = barFrames(c)
    pu:RefreshCompactLayout()
    placedAt(c, f.left, spots.left, "left")
    placedAt(c, f.top, spots.top, "top")
    switchOff(c, PE)
    local calls = barCalls(c)
    pu:RefreshCompactLayout()
    c:advance(0.1)
    eq(barCalls(c) - calls, 0, "a bar frame was touched while off")
    c:assertClean()
end)

test("layout: off puts every bar frame back exactly as it was, and is clean", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    switchOn(c, PE)
    check(barCalls(c, "SetPoint") >= 5, "the bars were not placed")
    switchOff(c, PE)
    eq(allStates(c), before)
    c:assertClean()
end)

test("layout: off restores the bars even when no layout was changed (ours was already active)", function()
    local c, PE = layoutClient({ saved(NAME) }, 4)
    local before = allStates(c)
    switchOn(c, PE)
    placedAt(c, barFrames(c).left, PE.LayoutPlan.BarSpots().left, "placed")
    switchOff(c, PE)
    eq(allStates(c), before)
    c:assertClean()
end)

test("layout: a later login with the feature on places the bars", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    local db = rawget(c.env, "PocketEssentialsDB")
    local c2, PE2 = T.new({ gamepadUI = true, saved = db, savedChar = charDB(c), setup = function(c2) c2.world.layouts = c.world.layouts end })
    placedAt(c2, barFrames(c2).left, PE2.LayoutPlan.BarSpots(PE2.LayoutPlan.DEFAULTS).left, "left at login")
    c2:assertClean()
end)

test("layout: without the bar anchors nothing is placed and nothing fails", function()
    local c, PE = layoutClient({}, 3, { setup = function(c)
        c.barParts[c.env.GamepadMainActionBarFrame].PageUnit = nil
    end })
    switchOn(c, PE)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature switched off")
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    switchOff(c, PE)
    c:assertClean()
end)

test("layout: the stand-in's bar frames refuse a field written on them", function()
    local c = layoutClient({}, 3)
    local ok = pcall(function() barFrames(c).left.peSaved = 1 end)
    eq(ok, false)
    eq(#c.errors, 1)
end)

test("layout: the stand-in's bar frames refuse moves in combat", function()
    local c = layoutClient({}, 3)
    c:enterCombat()
    local ok = pcall(function() barFrames(c).left:SetScale(1) end)
    eq(ok, false)
    c:leaveCombat()
end)

---------------------------------------------------------------------------
-- Option rows (spec "Options on the card")
---------------------------------------------------------------------------

local START_OVER_ASK = "Tap Start over again to put every piece back. Changes you made in Edit Mode are lost."

local function optRow(PE, keyOrLabel)
    for _, o in ipairs(PE:GetModule("ctrlLayout").options or {}) do
        if o.key == keyOrLabel or o.label == keyOrLabel then return o end
    end
    return nil
end

-- A tap on a choice or number row, the way the settings window does it (Settings.lua ChooseHandler).
local function choose(c, PE, key, value)
    local m = PE:GetModule("ctrlLayout")
    local o = optRow(PE, key)
    check(o ~= nil, "no option row " .. key)
    m.opts[key] = value
    if o.OnChange then PE:Safe("ctrlLayout", o.OnChange, m, value) end
    c:advance(0.1)
end

local function tapStartOver(c, PE)
    local o = optRow(PE, "Rebuild the layout")
    check(o ~= nil and type(o.action) == "function", "no Start over row")
    PE:Safe("ctrlLayout", o.action, PE:GetModule("ctrlLayout"))
    c:advance(0.1)
end

-- An entry of a saved layout by system number and index (stand-in Enum values).
local function entryOf(layout, system, index)
    for _, e in ipairs(layout.systems) do
        if e.system == system and (index == nil or e.systemIndex == index) then return e end
    end
    return nil
end

local SYS = { Minimap = 2, UnitFrame = 3, ChatFrame = 8, HudTooltip = 11, SwingTimer = 29 }
local SWING = { MainHand = 1, OffHand = 2, Ranged = 3 }
local VISIBILITY = 2 -- Enum.EditModeSwingTimerSetting.Visibility in the stand-in

-- Switched on from the Gamepad preset (ours built and active), the reload request cleared.
local function onClient(extra)
    local c, PE = layoutClient({}, 3, extra)
    switchOn(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE
end

local function ours(c)
    for _, l in ipairs(c.world.layouts.layouts) do if l.layoutName == NAME then return l end end
    return nil
end

test("rows: Spell panel size, the three timer rows and Start over", function()
    local _, PE = layoutClient({}, 3)
    local list = PE:GetModule("ctrlLayout").options
    local labels = {}
    for i, o in ipairs(list) do labels[i] = o.label or ("heading " .. tostring(o.heading)) end
    eq(labels, { "Spell panel size", "Ranged timer", "Main hand timer", "Off hand timer", "Controls reminder", "Map buttons",
        "Rebuild the layout",
        -- (0.20.0: the seven "Part: ..." rows of 0.16.2 and 0.16.4 are gone)
        -- 0.17.0: the slim bars, Off until tried on the device
        "Slim bars",
        -- 0.20.0: whole names or first names on the slim bars
        "Names on the bars",
        -- 0.19.0: the map's look, Round until the square map is tried on the device
        "Map look",
        -- 0.18.0: arrange it yourself, Off until tried on the device, and the way in (0.20.0:
        -- the row "Arrange: spell wheels" is gone)
        "Arrange it yourself", "Arrange the screen",
        -- 0.16.4: for the device test
        -- 0.22.0 (Batch.lua): the batch rows under their heading, all Off
        "heading 0.22.0", "Everything in 0.22.0",
        "Empty slots, clean", "Menu arrows, always", "D-pad moves by direction", "Map name strip, tidy", "Round and square pictures",
        "Target menu above the tooltip (reload)", "Arrange: cast bar and focus frame (reload)", "Place the game's timers (reload)",
        "A layout for each character (reload)", "Large spell panels, whole (reload)", "Mount square, live", "Buff timer bars",
        -- 0.23.0 (Batch.lua): the next heading and its rows, all Off
        "heading 0.23.0", "Everything in 0.23.0", "Entry in the game's options (reload)",
        "Spell wheels inside the screen (reload)", "Resting zzz",
        -- 0.24.0 (Batch.lua): the next heading and its fourteen rows, all Off
        "heading 0.24.0", "Everything in 0.24.0", "QuestieDB warning", "Combo points", "Pet happiness", "Aggro edge",
        "Elite, rare and level colour", "PvP flag", "Raid marker, quest boss, Dead", "Cast bar icon and shield",
        "Pet power and attacking", "Totems", "In combat and other states", "Your debuffs on the target",
        "The game's bars above the map (reload)", "Step aside without the Gamepad UI",
        -- 0.25.0 (Batch.lua): the next heading and its nine rows, all Off
        "heading 0.25.0", "Everything in 0.25.0", "Teammate boxes", "Raid frames in the top corner", "Controls reminder in a raid", "Timers by side",
        "Your debuffs: bigger, with numbers", "Your debuffs: Auto, On or Off", "Quest list off, quest timer", "Map size", "Map size, in percent", "Text at 16 (reload)",
        "Marks at 16 (reload)", "Chat in a fight",
        "Mark a test section", "Save a snapshot" })
    eq(list[1].key, "panelSize")
    local n = list[1].number
    eq({ n.min, n.max, n.step, n.default, n.suffix }, { 80, 120, 10, 100, "%" })
    eq(PE:GetModule("ctrlLayout").opts.panelSize, 100, "the default")
    for i, key in ipairs({ "ranged", "mainHand", "offHand" }) do
        eq(list[i + 1].key, key)
        local out = {}
        for j, ch in ipairs(list[i + 1].choices) do out[j] = { ch.value, ch.label } end
        eq(out, { { 0, "Always" }, { 1, "In combat" }, { 2, "Hidden" } })
    end
    eq(list[7].button, "Start over")
    eq(type(list[7].action), "function")
end)

test("rows: old saved values for the removed rows change nothing", function()
    local file = { enabled = { ctrlLayout = false }, options = { ctrlLayout = {
        main = "under", map = 60, frames = "flat", size = 70, fineMain = 1.15, fineSide = 0.85, fineBoth = 0.85, timers = "bars" } } }
    local c, PE = T.new({ gamepadUI = true, saved = file, setup = function(c) c.world.layouts = { layouts = {}, activeLayout = 3 } end })
    switchOn(c, PE)
    local spots = PE.LayoutPlan.BarSpots()
    local f = barFrames(c)
    placedAt(c, f.left, spots.left, "left")
    placedAt(c, f.both, spots.both, "both")
    local map = entryOf(ours(c), SYS.Minimap)
    eq(map.anchorInfo.offsetY, 0)
    eq(opts(PE).map, 60, "the old value no longer stays in the file")
    c:assertClean()
end)

test("layout: Ranged timer changes only that timer's Visibility", function()
    local c, PE = onClient()
    local expected = deepCopy(ours(c))
    for _, s in ipairs(entryOf(expected, SYS.SwingTimer, SWING.Ranged).settings) do
        if s.setting == VISIBILITY then s.value = 2 end
    end
    choose(c, PE, "ranged", 2)
    eq(checkSaves(c), 2)
    eq(ours(c), expected)
    c:assertClean()
end)

test("layout: Off Hand timer changes only that timer's Visibility", function()
    local c, PE = onClient()
    local expected = deepCopy(ours(c))
    for _, s in ipairs(entryOf(expected, SYS.SwingTimer, SWING.OffHand).settings) do
        if s.setting == VISIBILITY then s.value = 0 end
    end
    choose(c, PE, "offHand", 0)
    eq(checkSaves(c), 2)
    eq(ours(c), expected)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("layout: an option that changes the layout is refused while Edit Mode is open and put back", function()
    local c, PE = onClient()
    c.world.editMode = true
    choose(c, PE, "ranged", 2)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(statusText(PE), "Close Edit Mode first.")
    eq(opts(PE).ranged, 1)
    -- Edit Mode closed: the next change goes through and the refusal goes away.
    c.world.editMode = false
    choose(c, PE, "ranged", 2)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 2)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("layout: option changes in a fight are written together once it ends", function()
    local c, PE = onClient()
    c:enterCombat()
    choose(c, PE, "ranged", 2)
    choose(c, PE, "offHand", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "a save in combat")
    c:leaveCombat()
    c:advance(0.1)
    eq(checkSaves(c), 2, "one save for both changes")
    local function vis(index)
        for _, s in ipairs(entryOf(ours(c), SYS.SwingTimer, index).settings) do
            if s.setting == VISIBILITY then return s.value end
        end
    end
    eq(vis(SWING.Ranged), 2)
    eq(vis(SWING.OffHand), 0)
    c:assertClean()
end)

test("layout: an option change with our layout deleted writes nothing and keeps the choice", function()
    local c, PE = onClient()
    c.world.layouts = { layouts = {}, activeLayout = 3 }
    choose(c, PE, "ranged", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(opts(PE).ranged, 0)
    eq(statusText(PE), ANOTHER)
    c:assertClean()
end)

test("layout: Start over asks for a second tap within 20 seconds, then rebuilds our layout from the template", function()
    local c, PE = onClient()
    -- The player's own changes in Edit Mode.
    local mine = ours(c)
    entryOf(mine, SYS.Minimap).anchorInfo.offsetX = 123
    mine.systems[#mine.systems + 1] = { system = 99, settings = {}, isInDefaultPosition = false,
        anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = 0 } }
    tapStartOver(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "the first tap wrote")
    eq(statusText(PE), START_OVER_ASK)
    eq(reloadReason(PE), nil)
    c:advance(5)
    tapStartOver(c, PE)
    eq(checkSaves(c), 2)
    local after = ours(c)
    eq(after.layoutName, NAME)
    eq(after.layoutType, 1)
    eq(after.interfaceStyle, 1)
    eq(after.layoutIndex, nil)
    eq(entryOf(after, SYS.Minimap).anchorInfo.offsetX, -6)
    eq(entryOf(after, 99), nil, "a system not in the template stayed")
    eq(#after.systems, #c.env.EditModePresetLayoutManager:GetCopyOfPresetLayouts()[3].systems)
    eq(c.world.layouts.activeLayout, 4, "ours is still the active one")
    eq(reloadReason(PE), RELOAD)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("layout: a Start over tap after 20 seconds counts as a first tap", function()
    local c, PE = onClient()
    tapStartOver(c, PE)
    c:advance(21)
    tapStartOver(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(statusText(PE), START_OVER_ASK)
    c:advance(3)
    tapStartOver(c, PE)
    eq(checkSaves(c), 2)
    c:assertClean()
end)

test("layout: Start over is refused while Edit Mode is open", function()
    local c, PE = onClient()
    tapStartOver(c, PE)
    c.world.editMode = true
    tapStartOver(c, PE)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(statusText(PE), "Close Edit Mode first.")
    c:assertClean()
end)

test("layout: the settings window's Controller tab draws the rows while on, and a tap there rewrites the layout", function()
    local c, PE = onClient()
    PE:OpenSettings("controller")
    c:advance(0.2)
    local panel = rawget(c.env, "PocketEssentialsSettingsPanel")
    local function walk(w, fn, seen)
        seen = seen or {}
        if seen[w] then return end
        seen[w] = true
        fn(w)
        local st = c._state(w)
        for _, ch in ipairs(st.children) do walk(ch, fn, seen) end
        if st.scrollChild then walk(st.scrollChild, fn, seen) end
    end
    local texts, buttons = {}, {}
    walk(panel, function(w)
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = buttons[T.labelOf(w)] or w end
        for _, r in ipairs(st.regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and rs.text and r:IsVisible() then texts[rs.text] = true end
        end
    end)
    for _, label in ipairs({ "Spell panel size", "Ranged timer", "Main hand timer", "Off hand timer", "Rebuild the layout" }) do
        check(texts[label], "no row " .. label)
    end
    for _, gone in ipairs({ "Main bar", "Player and target frames", "Spell button size", "Swing timers" }) do
        check(not texts[gone], "a removed row is drawn: " .. gone)
    end
    -- 0.25.0: "Map size" is a batch row's name again (b25Map, On or Off); the old row of 60, 70 or
    -- 80% is still gone.
    for _, o in ipairs(PE:GetModule("ctrlLayout").options) do
        if o.label == "Map size" then eq(o.key, "b25Map", "a removed row is drawn: Map size") end
    end
    check(buttons["Start over"], "no Start over button")
    check(buttons["Always"], "no Always button")
    c:click(buttons["Always"])
    c:advance(0.2)
    eq(checkSaves(c), 2)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Bars put back after the game's Compact setting changed (review of tasks 3 and 4, I1)
---------------------------------------------------------------------------

local function setCompact(c, on) c.barParts[c.env.GamepadMainActionBarFrame].useCompactLayout = on end

test("layout: a Compact layout picked while on gets the bars stacked on the bottom anchor, as the game has them", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    switchOn(c, PE)
    -- The player picks a layout with Compact on: the game stacks the three anchors, then the event.
    c.world.layouts.activeLayout = 1
    setCompact(c, true)
    local f, pu = barFrames(c)
    pu:RefreshCompactLayout()
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    for _, key in ipairs({ "top", "left", "right" }) do
        local st = frameState(c, f[key])
        eq(st.points, {
            { "TOPLEFT", f.bottom, "TOPLEFT", 0, 0 },
            { "BOTTOMRIGHT", f.bottom, "BOTTOMRIGHT", 0, 0 },
        }, key .. " points")
        eq(st.scale, 1, key .. " scale")
    end
    eq(frameState(c, f.bottom), before.bottom)
    eq(frameState(c, f.both), before.both)
    c:assertClean()
end)

test("layout: with Compact off the bars go back to the game's own points even if they were stacked when first read", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    local f, pu = barFrames(c)
    -- The session starts on a Compact layout: the anchors are stacked when the addon first reads them.
    setCompact(c, true)
    pu:RefreshCompactLayout()
    switchOn(c, PE)
    check(barCalls(c, "SetPoint") >= 5, "the bars were not placed")
    -- Later the Gamepad preset (Compact off) is picked.
    setCompact(c, false)
    c.world.layouts.activeLayout = 3
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(allStates(c), before)
    c:assertClean()
end)

test("layout: without the game's points for an anchor its first-read points are put back", function()
    local c, PE = layoutClient({}, 3)
    local before = allStates(c)
    local f, pu = barFrames(c)
    c.barParts[pu].anchorPoints[f.left] = {}
    c.barParts[pu].anchorPoints[f.top] = nil
    switchOn(c, PE)
    switchOff(c, PE)
    eq(allStates(c), before)
    -- And with the whole table missing.
    c.barParts[pu].anchorPoints = nil
    switchOn(c, PE)
    switchOff(c, PE)
    eq(allStates(c), before)
    c:assertClean()
end)

test("layout: an option changed in a fight and then switched off is written at the next switch-on", function()
    local c, PE = onClient()
    local function vis()
        for _, s in ipairs(entryOf(ours(c), SYS.SwingTimer, SWING.Ranged).settings) do
            if s.setting == VISIBILITY then return s.value end
        end
    end
    c:enterCombat()
    choose(c, PE, "ranged", 0)
    switchOff(c, PE)
    c:leaveCombat()
    c:advance(0.1)
    eq(vis(), 1, "written while off")
    switchOn(c, PE)
    eq(vis(), 0)
    checkSaves(c)
    c:assertClean()
end)

test("layout: when the rewrite cannot be saved the option goes back", function()
    local c, PE = onClient()
    c.world.layoutCallFails.SaveLayouts = true
    choose(c, PE, "ranged", 2)
    check(#PE.errors >= 1, "no error logged")
    eq(opts(PE).ranged, 1)
    placedAt(c, barFrames(c).left, PE.LayoutPlan.BarSpots().left, "left")
    eq(reloadReason(PE), nil)
end)

test("layout: an option refused in Edit Mode says so in the status line only, and not once switched off", function()
    local c, PE = onClient()
    local lines = #c.chat
    c.world.editMode = true
    choose(c, PE, "ranged", 2)
    eq(statusText(PE), "Close Edit Mode first.")
    eq(#c.chat, lines, "a chat line for a refused tap")
    c.world.editMode = false
    switchOff(c, PE)
    eq(statusText(PE), OFF_TEXT)
    c:assertClean()
end)

test("layout: switched on, then a login where the Gamepad UI reads off: still on, and off brings back the remembered layout", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    local db = rawget(c.env, "PocketEssentialsDB")
    local db3, layouts3, char3 = deepCopy(db), deepCopy(c.world.layouts), deepCopy(charDB(c)) -- the third login starts from the same state
    local c2, PE2 = T.new({ gamepadUI = false, saved = db, savedChar = charDB(c), setup = function(c2) c2.world.layouts = c.world.layouts end })
    eq(PE2:GetModuleState("ctrlLayout"), "on")
    check(PE2:IsModuleEnabled("ctrlLayout"), "not running after the login")
    eq(layoutCalls(c2), 0)
    switchOff(c2, PE2)
    eq(c2.world.layouts.activeLayout, 3)
    eq(prev(PE2), nil)
    c2:assertClean()
    -- The same login without the gamepad bar's anchors: nothing placed, nothing fails.
    local c3, PE3 = T.new({ gamepadUI = false, saved = db3, savedChar = char3, setup = function(c3)
        c3.world.layouts = layouts3
        c3.barParts[c3.env.GamepadMainActionBarFrame].PageUnit = nil
    end })
    eq(PE3:GetModuleState("ctrlLayout"), "on")
    switchOff(c3, PE3)
    eq(c3.world.layouts.activeLayout, 3)
    c3:assertClean()
end)

test("layout: Gamepad UI off and no switch-on done yet: blocked with the spec's reason", function()
    local c, PE = layoutClient({}, 3, { gamepadUI = false })
    eq(prev(PE), nil)
    local state, detail = PE:GetModuleState("ctrlLayout")
    eq(state, "blocked")
    eq(detail, "Needs the game's Gamepad UI (Options, Controller, Enable Gamepad UI).")
    c:assertClean()
end)


---------------------------------------------------------------------------
-- Each character's own layout to go back to (spec 2026-11-23-controller-layout-0.11.1.md, 2;
-- 0.11.2: kept in the game's per-character saved file, PocketEssentialsCharDB.ctrlLayoutPrev)
---------------------------------------------------------------------------

-- A login of one character: the saved file `file` (shared by every character of the
-- account), the account's saved layouts `list` and this character's active layout.
-- extra.char: this character's own saved table (nil: its first login); extra.name: the
-- name UnitName("player") gives (false: nil); extra.setup as T.new.
local function login(file, list, active, extra)
    extra = extra or {}
    return T.new({ gamepadUI = extra.gamepadUI ~= false, saved = file, savedChar = extra.char, setup = function(c)
        if extra.name == false then c.world.playerName = nil elseif extra.name then c.world.playerName = extra.name end
        c.world.layouts = { layouts = deepCopy(list), activeLayout = active }
        if extra.setup then extra.setup(c) end
    end })
end

local function db(c) return rawget(c.env, "PocketEssentialsDB") end

-- A client's character entry, read from that character's own saved table.
local function entryOf(c)
    local t = charDB(c)
    return type(t) == "table" and t.ctrlLayoutPrev or nil
end

-- The index of a saved layout by name in a client's list, counting the three presets.
local function indexOf(c, name)
    for i, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == name then return 3 + i end
    end
    return nil
end

-- The events the addon's frames listen to, as a set.
local function addonEvents(c)
    local set = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then for e in pairs(rec.events) do set[e] = true end end
    end
    return set
end

local GAMEPAD_ENTRY = { name = "Gamepad", preset = 2 }
local MINE = { name = "Mine", layoutType = 2 }

-- Character "Tester" switched on from the Gamepad preset: our layout saved at index 4.
local function testerOn()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    eq(prev(PE), GAMEPAD_ENTRY)
    return c, PE
end

-- Tester switched on, then "Bee" logs in for the first time on its own character layout
-- "Mine" (index 5) and is switched over to ours by the login check.
local function testerAndBee()
    local a, PEa = testerOn()
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    local b, PEb = login(db(a), list, 5, { name = "Bee" })
    eq(b.world.layouts.activeLayout, 4)
    eq(prev(PEb), MINE)
    return a, PEa, b, PEb
end

test("switch: On, no entry, own layout active: remembers it, makes ours active, asks reload", function()
    local a = testerOn()
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    local c, PE = login(db(a), list, 5, { name = "Bee" })
    check(PE:IsModuleEnabled("ctrlLayout"), "not on after the login")
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 0, "our layout exists: nothing saved")
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(#set, 1)
    eq(set[1].args[1], 4)
    eq(c.world.layouts.activeLayout, 4)
    eq(prev(PE), MINE)
    eq(entryOf(a), GAMEPAD_ENTRY, "Tester's own entry changed")
    eq(rawget(c.env, "PocketEssentialsCharDB").ctrlLayoutPrev, MINE, "not in the per-character saved table")
    eq(reloadReason(PE), RELOAD)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("switch: On, no entry, no layout of ours yet: saves it and makes it active", function()
    local file = { enabled = { ctrlLayout = true } }
    local c, PE = login(file, { saved("Mine", 2) }, 4, { char = {} })
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(indexOf(c, NAME), 4)
    eq(c.world.layouts.activeLayout, 4)
    eq(prev(PE), MINE)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("switch: On, ours active: nothing changes", function()
    local a = testerOn()
    local c, PE = login(db(a), a.world.layouts.layouts, 4, { name = "Bee" })
    eq(layoutCalls(c), 0, "a layout call at login")
    eq(reloadReason(PE), nil)
    eq(statusText(PE), USING)
    placedAt(c, barFrames(c).left, PE.LayoutPlan.BarSpots(PE.LayoutPlan.DEFAULTS).left, "left at login")
    -- Off on Bee goes back to the Gamepad preset (nothing else was known for Bee).
    switchOff(c, PE)
    eq(c.world.layouts.activeLayout, 3)
    eq(prev(PE), nil)
    eq(entryOf(a), GAMEPAD_ENTRY, "Tester's own entry changed")
    c:assertClean()
end)

test("switch: On, entry present, another layout active: left alone, status says another", function()
    local a = testerOn()
    local c, PE = login(db(a), a.world.layouts.layouts, 1, { char = charDB(a) })
    eq(layoutCalls(c), 0)
    eq(reloadReason(PE), nil)
    eq(statusText(PE), ANOTHER)
    eq(prev(PE), GAMEPAD_ENTRY)
    c:assertClean()
end)

test("switch: Off puts back this character's own and removes its entry", function()
    local a, _, b = testerAndBee()
    local c, PE = login(db(b), b.world.layouts.layouts, 4, { char = charDB(b) })
    eq(layoutCalls(c), 0, "a layout call at login")
    switchOff(c, PE)
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(#set, 1)
    eq(set[1].args[1], 5)
    eq(prev(PE), nil)
    eq(entryOf(a), GAMEPAD_ENTRY, "Tester's entry changed")
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("switch: off on A, B puts back once", function()
    local a, PEa, b = testerAndBee()
    switchOff(a, PEa)
    eq(a.world.layouts.activeLayout, 3)
    eq(prev(PEa), nil)
    -- Bee logs in with the switch off and ours still active on Bee: Bee's own comes back.
    local c, PE = login(db(a), b.world.layouts.layouts, 4, { char = charDB(b) })
    check(not PE:IsModuleEnabled("ctrlLayout"), "on after the login")
    local set = c:callsTo("C_EditMode.SetActiveLayout")
    eq(#set, 1)
    eq(set[1].args[1], 5)
    eq(c.world.layouts.activeLayout, 5)
    eq(prev(PE), nil)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
    -- The next login on Bee: nothing more.
    local c2, PE2 = login(db(c), c.world.layouts.layouts, 5, { char = charDB(c) })
    eq(layoutCalls(c2), 0)
    eq(reloadReason(PE2), nil)
    c2:assertClean()
end)

test("switch: login off with an entry but another layout active only forgets the entry", function()
    local a, PEa, b = testerAndBee()
    switchOff(a, PEa)
    -- Bee picked its own layout in Edit Mode meanwhile.
    local c, PE = login(db(a), b.world.layouts.layouts, 5, { char = charDB(b) })
    eq(layoutCalls(c), 0)
    eq(prev(PE), nil)
    eq(reloadReason(PE), nil)
    c:assertClean()
end)

test("switch: missing saved layout falls back to Gamepad", function()
    -- Bee deletes "Mine" in Edit Mode, then switches off.
    local _, _, b = testerAndBee()
    local c, PE = login(db(b), { b.world.layouts.layouts[1] }, 4, { char = charDB(b) })
    eq(indexOf(c, NAME), 4)
    switchOff(c, PE)
    eq(c.world.layouts.activeLayout, 3)
    eq(prev(PE), nil)
    c:assertClean()
    -- The same with the switch turned off on Tester: Bee's login puts back the Gamepad preset.
    local a2, PEa2, b2 = testerAndBee()
    switchOff(a2, PEa2)
    local c2, PE2 = login(db(a2), { b2.world.layouts.layouts[1] }, 4, { char = charDB(b2) })
    eq(c2.world.layouts.activeLayout, 3)
    eq(prev(PE2), nil)
    c2:assertClean()
end)

test("switch: works when the character's name cannot be read, and the debug log says why", function()
    local cases = {
        { why = "name secret", setup = function(c) c.world.playerName = "Bee"; c.world.secrets.Bee = true end },
        { why = "name empty", setup = function(c) c.world.playerName = nil end },
        { why = "unknown name", setup = function(c) c.world.playerName = "Unknown" end },
        { why = "realm empty", setup = function(c) c.world.realm = "" end },
    }
    for _, case in ipairs(cases) do
        local a = testerOn()
        local list = a.world.layouts.layouts
        list[#list + 1] = saved("Mine", 2)
        local file = db(a)
        file.debug = { on = true }
        local c, PE = login(file, list, 5, { setup = case.setup })
        eq(c.world.layouts.activeLayout, 4, case.why .. ": not switched")
        eq(prev(PE), MINE, case.why)
        local found = 0
        for _, line in ipairs(db(c).debug.lines) do
            if tostring(line):find("the character's name does not read: " .. case.why, 1, true) then found = found + 1 end
        end
        eq(found, 1, case.why .. ": debug lines")
        -- Switched off on this character later, still without the name: its own comes back.
        local c2, PE2 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(c), setup = case.setup })
        switchOff(c2, PE2)
        eq(c2.world.layouts.activeLayout, 5, case.why .. ": not put back")
        eq(prev(PE2), nil)
        eq(reloadReason(PE2), RELOAD)
        c2:assertClean()
    end
end)

test("switch: waits until the game has given Edit Mode its layouts", function()
    local a = testerOn()
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    local c, PE = login(db(a), list, 5, { setup = function(c) c.world.editModeReady = false end })
    eq(layoutCalls(c), 0, "a layout call before Edit Mode had its layouts")
    c.world.editModeReady = true
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(c.world.layouts.activeLayout, 4)
    eq(prev(PE), MINE)
    c:assertClean()
end)

test("switch: login in a fight waits", function()
    local a = testerOn()
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    local c, PE = login(db(a), list, 5, { setup = function(c) c.world.inCombat = true end })
    eq(layoutCalls(c), 0, "a layout call in a fight")
    c:fire("PLAYER_ENTERING_WORLD", false, false)
    eq(layoutCalls(c), 0, "a layout call in a fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 4)
    eq(prev(PE), MINE)
    c:assertClean()
    -- Off in a fight the same way.
    local file = db(c)
    file.enabled.ctrlLayout = false
    local c2, PE2 = login(file, c.world.layouts.layouts, 4, { char = charDB(c), setup = function(c2) c2.world.inCombat = true end })
    eq(layoutCalls(c2), 0, "a layout call in a fight")
    c2:leaveCombat()
    eq(c2.world.layouts.activeLayout, 5)
    eq(prev(PE2), nil)
    c2:assertClean()
end)

test("migrate: old prev moved or dropped once", function()
    -- A 0.11.0 saved file: one layout to go back to for the whole account.
    local function oldFile(on)
        -- (template 4: only the migration is tested here; the rebuild of an older layout has its own tests)
        return { enabled = { ctrlLayout = on }, options = { ctrlLayout = { template = 5, prev = { name = "Mine", layoutType = 2 },
            offsetsWritten = { ["buffs and debuffs"] = { x = 0, y = 4 } } } } } -- (a layout that has the built-in arrangement 2)
    end
    local ours = saved(NAME)
    -- Ours active on the character logging in: it becomes this character's entry.
    local c, PE = login(oldFile(true), { ours, saved("Mine", 2) }, 4)
    eq(layoutCalls(c), 0)
    eq(prev(PE), MINE)
    eq(opts(PE).prev, false)
    c:assertClean()
    -- Read once: a second character with ours not active gets its own layout remembered, not the old one.
    local c2, PE2 = login(db(c), { ours, saved("Mine", 2), saved("Bees", 2) }, 6)
    eq(c2.world.layouts.activeLayout, 4)
    eq(prev(PE2), { name = "Bees", layoutType = 2 })
    eq(entryOf(c), MINE)
    c2:assertClean()
    -- Ours not active: dropped; this character then switches as one with nothing remembered.
    local c3, PE3 = login(oldFile(true), { ours, saved("Mine", 2) }, 1)
    eq(opts(PE3).prev, false)
    eq(c3.world.layouts.activeLayout, 4)
    eq(prev(PE3), { name = "Modern", preset = 0 })
    c3:assertClean()
    -- Off (a switch-off that had not finished): moved over, then put back.
    local c4, PE4 = login(oldFile(false), { ours, saved("Mine", 2) }, 4)
    eq(opts(PE4).prev, false)
    eq(c4.world.layouts.activeLayout, 5)
    eq(prev(PE4), nil)
    eq(reloadReason(PE4), RELOAD)
    c4:assertClean()
end)

test("migrate: a 0.11.1 entry by name moves into this character's own file once", function()
    local function namedFile(on)
        return { enabled = { ctrlLayout = on }, options = { ctrlLayout = { template = 5, prevs = {
            [KEY] = { name = "Mine", layoutType = 2 }, ["Bee-Camelot"] = { preset = 0 } },
            offsetsWritten = { ["buffs and debuffs"] = { x = 0, y = 4 } } } } } -- (a layout that has the built-in arrangement 2)
    end
    local ours = saved(NAME)
    -- On, ours active: moved over, nothing changes in the game.
    local c, PE = login(namedFile(true), { ours, saved("Mine", 2) }, 4)
    eq(layoutCalls(c), 0)
    eq(prev(PE), MINE)
    eq(opts(PE).prevs[KEY], nil, "left in the account-wide file")
    eq(opts(PE).prevs["Bee-Camelot"], { preset = 0 }, "another character's entry changed")
    eq(statusText(PE), USING)
    c:assertClean()
    -- Off, ours active: moved over and put back.
    local c2, PE2 = login(namedFile(false), { ours, saved("Mine", 2) }, 4)
    eq(c2.world.layouts.activeLayout, 5)
    eq(prev(PE2), nil)
    eq(opts(PE2).prevs[KEY], nil)
    c2:assertClean()
    -- The name unreadable: not found, and the switch-on works without it.
    local c3, PE3 = login(namedFile(true), { ours, saved("Mine", 2) }, 5, { name = false })
    eq(c3.world.layouts.activeLayout, 4)
    eq(prev(PE3), MINE)
    eq(opts(PE3).prevs[KEY], MINE, "read without the name")
    c3:assertClean()
end)

test("switch: off state registers no events after the login check", function()
    local base = addonEvents((layoutClient({}, 3)))
    check(not base.PLAYER_ENTERING_WORLD and not base.EDIT_MODE_LAYOUTS_UPDATED, "a fresh install listens for layout events")
    -- Nothing remembered for this character: nothing to check at all.
    local c0 = login({ enabled = { ctrlLayout = false } }, {}, 3)
    eq(addonEvents(c0), base)
    -- An entry for this character, checked at login, then nothing more.
    local a, PEa, b = testerAndBee()
    switchOff(a, PEa)
    local c = login(db(a), b.world.layouts.layouts, 4, { char = charDB(b) })
    eq(c.world.layouts.activeLayout, 5, "the login check did not run")
    eq(addonEvents(c), base)
    c:assertClean()
    -- Waiting for Edit Mode's layouts: listening until they come, then not.
    local a2, PEa2, b2 = testerAndBee()
    switchOff(a2, PEa2)
    local c2 = login(db(a2), b2.world.layouts.layouts, 4, { char = charDB(b2), setup = function(c2) c2.world.editModeReady = false end })
    check(addonEvents(c2).EDIT_MODE_LAYOUTS_UPDATED, "not waiting for Edit Mode's layouts")
    c2.world.editModeReady = true
    c2:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(c2.world.layouts.activeLayout, 5)
    eq(addonEvents(c2), base)
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- Review of 0.11.1: automatic switch-on failures, a Gamepad UI reported late
---------------------------------------------------------------------------

test("switch: failed automatic switch-on keeps the switch on and other characters untouched", function()
    local a = testerOn()
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    -- Bee's login: the game refuses to activate our layout.
    local c, PE = login(db(a), list, 5, { setup = function(c) c.world.layoutCallFails.SetActiveLayout = true end })
    c:advance(0.1)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature switched itself off")
    eq(PE:IsModuleSavedOn("ctrlLayout"), true)
    eq(prev(PE), nil, "an entry was written for a switch that did not happen")
    eq(entryOf(a), GAMEPAD_ENTRY, "Tester's entry changed")
    check(#PE.errors >= 1, "no error logged")
    check(statusText(PE):find("It tries again at the next login.", 1, true), "status: " .. tostring(statusText(PE)))
    eq(reloadReason(PE), nil)
    PE:ClearErrors() -- the saved error log would follow into the next logins
    -- Tester's next login: still on, ours still active there, nothing put back.
    local c2, PE2 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(a) })
    check(PE2:IsModuleEnabled("ctrlLayout"), "off on Tester")
    eq(layoutCalls(c2), 0)
    eq(c2.world.layouts.activeLayout, 4)
    c2:assertClean()
    -- Bee's next login, with the game taking the call: switched.
    local c3, PE3 = login(db(c), c.world.layouts.layouts, 5, { char = charDB(c) })
    eq(c3.world.layouts.activeLayout, 4)
    eq(prev(PE3), MINE)
    c3:assertClean()
    -- A refusal (five account-wide layouts, ours not saved yet) keeps the switch on too.
    local file = { enabled = { ctrlLayout = true } }
    local c4, PE4 = login(file, { saved("A1"), saved("A2"), saved("A3"), saved("A4"), saved("A5"), saved("Mine", 2) }, 9)
    c4:advance(0.1)
    check(PE4:IsModuleEnabled("ctrlLayout"), "the feature switched itself off after the refusal")
    eq(layoutCalls(c4), 0)
    eq(prev(PE4), nil)
    check(statusText(PE4):find("You already have 5 account-wide layouts.", 1, true), "status: " .. tostring(statusText(PE4)))
    c4:assertClean()
    -- A tap that fails still switches back off, as before.
    local c5, PE5 = layoutClient({}, 3, { setup = function(c5) c5.world.layoutCallFails.SaveLayouts = true end })
    switchOn(c5, PE5)
    check(not PE5:IsModuleEnabled("ctrlLayout"), "a failed tap stayed on")
end)

test("switch: Gamepad UI reported late at login still switches on", function()
    local a = testerOn()
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    local file = deepCopy(db(a))
    local c, PE = login(db(a), list, 5, { gamepadUI = false, setup = function(c)
        -- The game reports its Gamepad UI once the character enters the world: just before the
        -- addon hears that PLAYER_ENTERING_WORLD (this frame registered for it first).
        local f = c.env.CreateFrame("Frame")
        f:RegisterEvent("PLAYER_ENTERING_WORLD")
        f:SetScript("OnEvent", function() c.world.gamepadUI = true end)
    end })
    check(PE:IsModuleEnabled("ctrlLayout"), "not started once the Gamepad UI read on")
    eq(c.world.layouts.activeLayout, 4)
    eq(prev(PE), MINE)
    eq(reloadReason(PE), RELOAD)
    eq(addonEvents(c).EDIT_MODE_LAYOUTS_UPDATED, true, "the feature's own events")
    c:assertClean()
    -- Still off at that PLAYER_ENTERING_WORLD: not started, and only that one look.
    local c2, PE2 = login(file, list, 5, { gamepadUI = false })
    check(not PE2:IsModuleEnabled("ctrlLayout"), "started without the Gamepad UI")
    eq(layoutCalls(c2), 0)
    check(not addonEvents(c2).PLAYER_ENTERING_WORLD, "still listening after the one look")
    c2.world.gamepadUI = true
    c2:fire("PLAYER_ENTERING_WORLD", false, false)
    check(not PE2:IsModuleEnabled("ctrlLayout"), "a second look")
    c2:assertClean()
end)

test("switch: a tap off always asks for the reload, a login off only when it changed the layout", function()
    -- Another layout active: nothing to put back, but a tap still asks.
    local c, PE = testerOn()
    c.world.layouts.activeLayout = 1
    PE:GetModule("ctrlLayout"):CancelReload()
    switchOff(c, PE)
    eq(prev(PE), nil)
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 0)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("switch: a login that changes the layout says so in chat, a tap does not", function()
    local function said(c, text)
        for _, line in ipairs(c.chat) do if line:find(text, 1, true) then return true end end
        return false
    end
    local a = testerOn()
    check(not said(a, "now uses the controller layout"), "a tap said it in chat")
    local list = a.world.layouts.layouts
    list[#list + 1] = saved("Mine", 2)
    local c = login(db(a), list, 5)
    check(said(c, "now uses the controller layout"), "no chat line after the login switch-on")
    local a2, PEa2, b2 = testerAndBee()
    switchOff(a2, PEa2)
    local c2 = login(db(a2), b2.world.layouts.layouts, 4, { char = charDB(b2) })
    check(said(c2, "own screen layout is back"), "no chat line after the login switch-off")
    local c3 = login(db(c2), c2.world.layouts.layouts, 5, { char = charDB(c2) })
    check(not said(c3, "Reload now"), "a login that changed nothing said it")
end)


---------------------------------------------------------------------------
-- Pieces placed with the bars (0.12.0): the LB / RB targeting pictures and the target of target
---------------------------------------------------------------------------

-- The two pictures (PageUnit.LeftShoulderBackground / RightShoulderBackground) and the target of
-- target (TargetFrame.totFrame) in the stand-in.
local function extras(c)
    local pu = c.barParts[c.env.GamepadMainActionBarFrame].PageUnit
    local parts = c.barParts[pu]
    local target = rawget(c.env, "TargetFrame")
    return parts.LeftShoulderBackground, parts.RightShoulderBackground, target and rawget(target, "totFrame")
end

local function pointsOf(c, region)
    local out = {}
    for i, p in ipairs(c._state(region).points) do out[i] = { p.point, p.rel, p.relPoint, p.x, p.y } end
    return out
end

local function extraStates(c)
    local l, r, t = extras(c)
    return { pointsOf(c, l), pointsOf(c, r), pointsOf(c, t) }
end

local function totCalls(c)
    local n = 0
    for _, call in ipairs(c.calls) do if call.name:match("^TargetFrame%.totFrame:") then n = n + 1 end end
    return n
end

-- (0.20.0: in beside the map, under the prompts: 94 in and 56 down from 0.16.0's -178, 155.)
test("bars: the targeting pictures go beside the map, under the LB + LT / RB + RT prompts", function()
    local c = onClient()
    local l, r = extras(c)
    eq(pointsOf(c, l), { { "BOTTOMRIGHT", c.env.UIParent, "BOTTOM", -84, 99 } })
    eq(pointsOf(c, r), { { "BOTTOMLEFT", c.env.UIParent, "BOTTOM", 84, 99 } })
    c:assertClean()
end)

test("bars: the target of target sits above the target frame", function()
    local c = onClient()
    local _, _, tot = extras(c)
    eq(pointsOf(c, tot), { { "BOTTOMLEFT", c.env.TargetFrame, "TOPLEFT", 0, 25 } })
    c:assertClean()
end)

test("bars: off puts the targeting pictures and the target of target back", function()
    local c, PE = layoutClient({}, 3)
    local before = extraStates(c)
    switchOn(c, PE)
    switchOff(c, PE)
    eq(extraStates(c), before)
    -- Another layout picked while on: put back the same way.
    local c2, PE2 = layoutClient({}, 3)
    local before2 = extraStates(c2)
    switchOn(c2, PE2)
    c2.world.layouts.activeLayout = 1
    c2:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(extraStates(c2), before2)
    c:assertClean()
    c2:assertClean()
end)

test("bars: a missing, nil or failing targeting picture or target of target places the rest", function()
    local cases = {
        { what = "no LB picture", setup = function(c)
            c.barParts[c.barParts[c.env.GamepadMainActionBarFrame].PageUnit].LeftShoulderBackground = nil end,
          placed = { false, true, true } },
        { what = "an LB picture that is not a frame", setup = function(c)
            c.barParts[c.barParts[c.env.GamepadMainActionBarFrame].PageUnit].LeftShoulderBackground = 7 end,
          placed = { false, true, true } },
        { what = "no target of target", setup = function(c) rawset(c.env.TargetFrame, "totFrame", nil) end,
          placed = { true, true, false } },
        { what = "no target frame", setup = function(c) rawset(c.env, "TargetFrame", nil) end,
          placed = { true, true, false } },
        { what = "an RB picture whose SetPoint raises", setup = function(c)
            local _, r = extras(c)
            rawset(r, "SetPoint", function() error("refused") end) end,
          placed = { true, false, true }, logged = true },
        { what = "a target of target whose points cannot be read", setup = function(c)
            local _, _, t = extras(c)
            rawset(t, "GetNumPoints", function() error("refused") end) end,
          placed = { true, true, false } },
    }
    for _, case in ipairs(cases) do
        local c, PE = layoutClient({}, 3, { setup = case.setup })
        local l, r, t = extras(c)
        local want = {
            { "BOTTOMRIGHT", c.env.UIParent, "BOTTOM", -84, 99 },
            { "BOTTOMLEFT", c.env.UIParent, "BOTTOM", 84, 99 },
            { "BOTTOMLEFT", rawget(c.env, "TargetFrame"), "TOPLEFT", 0, 25 },
        }
        switchOn(c, PE)
        check(PE:IsModuleEnabled("ctrlLayout"), case.what .. ": switched off")
        placedAt(c, barFrames(c).left, PE.LayoutPlan.BarSpots().left, case.what .. ": left bar")
        for i, region in ipairs({ l, r, t }) do
            if case.placed[i] then
                eq(pointsOf(c, region), { want[i] }, case.what .. ": piece " .. i)
            end
        end
        if case.logged then
            check(#PE.errors == 1, case.what .. ": " .. #PE.errors .. " errors logged")
        else
            eq(#PE.errors, 0, case.what .. ": errors logged")
            eq(#c.errors, 0, case.what .. ": Lua errors")
        end
        switchOff(c, PE)
    end
end)

test("bars: the targeting pictures and the target of target are never moved in a fight", function()
    local c, PE = layoutClient({}, 3)
    local before = extraStates(c)
    c:enterCombat()
    switchOn(c, PE)
    eq(extraStates(c), before)
    eq(totCalls(c), 0, "the target of target touched in a fight")
    c:leaveCombat()
    c:advance(0.1)
    local _, _, tot = extras(c)
    eq(pointsOf(c, tot), { { "BOTTOMLEFT", c.env.TargetFrame, "TOPLEFT", 0, 25 } })
    -- The game re-anchors the bars in a fight: nothing moves until it ends.
    local calls = totCalls(c)
    c:enterCombat()
    local _, pu = barFrames(c)
    pu:RefreshCompactLayout()
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(totCalls(c) - calls, 0, "the target of target touched in a fight")
    c:leaveCombat()
    c:assertClean()
end)


---------------------------------------------------------------------------
-- Getting the new arrangement without taps (0.12.0 spec): the template version
---------------------------------------------------------------------------

-- An entry of a saved layout by system number and index (the per-character block above
-- names another helper entryOf).
local function systemEntry(layout, system, index)
    for _, e in ipairs(layout.systems) do
        if e.system == system and (index == nil or e.systemIndex == index) then return e end
    end
    return nil
end

local UPDATED = "The controller layout was updated to the new arrangement (changes you made to it in Edit Mode are replaced). Open the settings and tap Reload now to finish."

local function saidIn(c, text)
    local n = 0
    for _, line in ipairs(c.chat) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end

-- Tester on our layout as 0.11.x left it: no template number saved, our layout's map where
-- 0.11.x put it, the player's own character layout "Mine" saved beside it.
local function oldTester()
    local a = testerOn()
    local file = db(a)
    file.options.ctrlLayout.template = nil
    local list = deepCopy(a.world.layouts.layouts)
    systemEntry(list[1], SYS.Minimap).anchorInfo.offsetY = 44
    list[#list + 1] = saved("Mine", 2)
    return file, list, charDB(a)
end

test("template: an older layout is rebuilt once at login, asks the reload and says so", function()
    local file, list, char = oldTester()
    local mine = deepCopy(list[2])
    local c, PE = login(file, list, 4, { char = char })
    eq(checkSaves(c), 1)
    eq(c.world.layouts.activeLayout, 4, "ours is not the active one any more")
    local map = systemEntry(ours(c), SYS.Minimap)
    eq(map.anchorInfo.offsetY, 0, "not rebuilt from the template")
    eq(c.world.layouts.layouts[2], mine, "the player's own layout changed")
    eq(opts(PE).template, PE.LayoutPlan.TEMPLATE)
    eq(reloadReason(PE), RELOAD)
    eq(saidIn(c, UPDATED), 1)
    c:assertClean()
end)

test("template: the next login does nothing", function()
    local file, list, char = oldTester()
    local c = login(file, list, 4, { char = char })
    local c2, PE2 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(c) })
    eq(layoutCalls(c2), 0)
    eq(reloadReason(PE2), nil)
    eq(saidIn(c2, UPDATED), 0)
    eq(statusText(PE2), USING)
    c2:assertClean()
end)

test("template: in a fight it waits and the status line says so", function()
    local file, list, char = oldTester()
    local c, PE = login(file, list, 4, { char = char, setup = function(c) c.world.inCombat = true end })
    eq(layoutCalls(c), 0, "a layout call in a fight")
    eq(statusText(PE), "Updating the layout after this fight.")
    c:leaveCombat()
    c:advance(0.1)
    eq(checkSaves(c), 1)
    eq(systemEntry(ours(c), SYS.Minimap).anchorInfo.offsetY, 0)
    eq(saidIn(c, UPDATED), 1)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("template: waiting for the game's layouts says so", function()
    local file, list, char = oldTester()
    local c, PE = login(file, list, 4, { char = char, setup = function(c) c.world.editModeReady = false end })
    eq(layoutCalls(c), 0)
    eq(statusText(PE), "Waiting for the game's layouts.")
    c.world.editModeReady = true
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(checkSaves(c), 1)
    eq(statusText(PE), USING)
    c:assertClean()
    -- With the switch off the wait shows too, under the usual line.
    local a, PEa, b = testerAndBee()
    switchOff(a, PEa)
    local c2, PE2 = login(db(a), b.world.layouts.layouts, 4, { char = charDB(b), setup = function(c2) c2.world.editModeReady = false end })
    eq(PE2:GetModule("ctrlLayout"):status(), { "Waiting for the game's layouts.", OFF_TEXT })
    c2:assertClean()
end)

test("template: a layout of the player's own is never touched", function()
    -- Another layout picked in Edit Mode: our older layout waits, nothing is saved.
    local file, list, char = oldTester()
    local c, PE = login(file, list, 5, { char = char })
    eq(layoutCalls(c), 0)
    eq(opts(PE).template, nil)
    eq(saidIn(c, UPDATED), 0)
    eq(statusText(PE), ANOTHER)
    c:assertClean()
    -- A tap that finds our older layout active already keeps it as it is (the next login
    -- brings the new one).
    local c2, PE2 = layoutClient({ saved(NAME) }, 4)
    switchOn(c2, PE2)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 0)
    eq(saidIn(c2, UPDATED), 0)
    c2:assertClean()
end)

test("template: a tap that makes an older layout of ours active rebuilds it first; one reload is enough", function()
    -- Switched on and off again on 0.11.x: our layout is saved, with no version, and the
    -- player is back on the Modern preset.
    local file, list, char = oldTester()
    char.ctrlLayoutPrev = nil
    file.enabled.ctrlLayout = false
    local c, PE = login(file, list, 1, { char = char })
    eq(layoutCalls(c), 0, "a layout call while off")
    switchOn(c, PE)
    eq(checkSaves(c), 1, "rebuilt before it was made active")
    eq(#c:callsTo("C_EditMode.SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 4)
    eq(systemEntry(ours(c), SYS.Minimap).anchorInfo.offsetY, 0, "not rebuilt from the template")
    eq(opts(PE).template, PE.LayoutPlan.TEMPLATE)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
    -- The reload: nothing more to do, no second reload asked for.
    local c2, PE2 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(c) })
    eq(layoutCalls(c2), 0)
    eq(reloadReason(PE2), nil)
    eq(saidIn(c2, UPDATED), 0)
    eq(statusText(PE2), USING)
    c2:assertClean()
end)

test("template: a new layout saves the version", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    eq(opts(PE).template, PE.LayoutPlan.TEMPLATE)
    eq(PE.LayoutPlan.TEMPLATE, 5)
    -- Start over saves it too.
    opts(PE).template = nil
    PE:GetModule("ctrlLayout"):CancelReload()
    tapStartOver(c, PE)
    c:advance(1)
    tapStartOver(c, PE)
    eq(opts(PE).template, 5)
    c:assertClean()
end)

test("template: the rebuild failing logs it and tries again next login", function()
    local file, list, char = oldTester()
    local c, PE = login(file, list, 4, { char = char, setup = function(c) c.world.layoutCallFails.SaveLayouts = true end })
    check(#PE.errors >= 1, "no error logged")
    eq(opts(PE).template, nil)
    eq(reloadReason(PE), nil)
    eq(saidIn(c, UPDATED), 0)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature switched itself off")
    PE:ClearErrors()
    -- The Gamepad preset missing (a difficult game): logged, nothing saved.
    local file2, list2, char2 = oldTester()
    local c2, PE2 = login(file2, list2, 4, { char = char2, setup = function(c2)
        rawset(c2.env, "EditModePresetLayoutManager", { GetCopyOfPresetLayouts = function() error("no presets") end })
    end })
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 0)
    eq(opts(PE2).template, nil)
    PE2:ClearErrors()
    -- The next login, the game taking it: rebuilt.
    local c3, PE3 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(c) })
    eq(checkSaves(c3), 1)
    eq(opts(PE3).template, 5)
    eq(saidIn(c3, UPDATED), 1)
    c3:assertClean()
end)


test("layout: on writes the target's auras on top; a game without that setting still switches on", function()
    -- The stand-in's Gamepad preset has the target as system 3, index 2; BuffsOnTop is setting 2
    -- (EditModeManagerConstantsDocumentation.lua:792).
    local function targetEntry(c)
        for _, l in ipairs(c.world.layouts.layouts) do
            if l.layoutName == NAME then
                for _, entry in ipairs(l.systems) do
                    if entry.system == 3 and entry.systemIndex == 2 then return entry end
                end
            end
        end
    end
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    local entry = targetEntry(c)
    eq(entry.settings, { { setting = 2, value = 1 } })
    eq(entry.anchorInfo.offsetY, 56)
    c:assertClean()
    local cases = {
        { what = "no BuffsOnTop", setup = function(c2) rawset(c2.env.Enum.EditModeUnitFrameSetting, "BuffsOnTop", nil) end },
        { what = "no setting group", setup = function(c2) rawset(c2.env.Enum, "EditModeUnitFrameSetting", nil) end },
        { what = "a group that raises", setup = function(c2)
            rawset(c2.env.Enum, "EditModeUnitFrameSetting", setmetatable({}, { __index = function() error("no such value") end })) end },
    }
    for _, case in ipairs(cases) do
        local c2, PE2 = layoutClient({}, 3, { setup = case.setup })
        switchOn(c2, PE2)
        check(PE2:IsModuleEnabled("ctrlLayout"), case.what .. ": not on")
        local e2 = targetEntry(c2)
        eq(#e2.settings, 0, case.what .. ": a setting was written")
        eq(e2.anchorInfo.offsetY, 56, case.what)
        eq(#PE2.errors, 0, case.what .. ": errors logged")
    end
end)

---------------------------------------------------------------------------
-- 0.13.0: the game's controller hint box (spec "Where everything goes", "Game's hint box")
---------------------------------------------------------------------------

local HINTS = "GamepadShowPersistentInputLegend"

-- A layout client whose game has the hint box setting at `value` ("1" unless given).
local function hintsClient(value, list, active, setup)
    return layoutClient(list or {}, active or 3, { setup = function(c)
        c.world.cvars[HINTS] = value or "1"
        if setup then setup(c) end
    end })
end

local function hintWrites(c) return #c:callsTo("C_CVar.SetCVar") end

test("hints: on hides the game's hint box and keeps the player's value; off puts it back", function()
    local c, PE = hintsClient("1")
    switchOn(c, PE)
    eq(c.world.cvars[HINTS], "0")
    eq(opts(PE).hintsWas, "1")
    switchOff(c, PE)
    eq(c.world.cvars[HINTS], "1")
    eq(opts(PE).hintsWas, nil)
    c:assertClean()
    -- A player who had it off gets it off again.
    local c2, PE2 = hintsClient("0")
    switchOn(c2, PE2)
    eq(opts(PE2).hintsWas, "0")
    switchOff(c2, PE2)
    eq(c2.world.cvars[HINTS], "0")
    c2:assertClean()
end)

test("hints: turned back on by the player while on, it is left alone, also at the next login", function()
    local c, PE = hintsClient("1")
    switchOn(c, PE)
    c.world.cvars[HINTS] = "1" -- the player ticks the game's own option again
    local writes = hintWrites(c)
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:fire("PLAYER_ENTERING_WORLD")
    eq(c.world.cvars[HINTS], "1")
    eq(hintWrites(c), writes)
    local c2, PE2 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(c), setup = function(c2) c2.world.cvars[HINTS] = "1" end })
    eq(c2.world.cvars[HINTS], "1")
    eq(hintWrites(c2), 0)
    eq(opts(PE2).hintsWas, "1")
    -- Off puts back the value from before the layout.
    switchOff(c2, PE2)
    eq(c2.world.cvars[HINTS], "1")
    eq(opts(PE2).hintsWas, nil)
    c2:assertClean()
end)

test("hints: another layout picked brings the box back; ours picked again hides it", function()
    local c, PE = hintsClient("1")
    switchOn(c, PE)
    c.world.layouts.activeLayout = 1
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(c.world.cvars[HINTS], "1")
    eq(opts(PE).hintsWas, nil)
    c.world.layouts.activeLayout = 4
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(c.world.cvars[HINTS], "0")
    c:assertClean()
end)

test("hints: nothing is written in a fight; it waits for the fight to end", function()
    local c, PE = hintsClient("1")
    c:enterCombat()
    switchOn(c, PE)
    eq(hintWrites(c), 0)
    c:leaveCombat()
    c:advance(0.1)
    eq(c.world.cvars[HINTS], "0")
    c:enterCombat()
    switchOff(c, PE)
    eq(c.world.cvars[HINTS], "0", "written in a fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(c.world.cvars[HINTS], "1")
    c:assertClean()
end)

test("hints: a game whose setting is missing, cannot be read or refuses the change: nothing changes, nothing fails", function()
    -- Missing: no write at all.
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    eq(hintWrites(c), 0)
    eq(opts(PE).hintsWas, nil)
    switchOff(c, PE)
    eq(hintWrites(c), 0)
    c:assertClean()
    local cases = {
        { what = "reading raises", api = { GetCVar = function() error("no") end, SetCVar = function() return true end } },
        { what = "writing raises", api = { GetCVar = function() return "1" end, SetCVar = function() error("no") end } },
        { what = "writing refused", api = { GetCVar = function() return "1" end, SetCVar = function() return false end } },
        { what = "no functions", api = {} },
    }
    for _, case in ipairs(cases) do
        local c2, PE2 = layoutClient({}, 3, { setup = function(c2) rawset(c2.env, "C_CVar", case.api) end })
        switchOn(c2, PE2)
        check(PE2:IsModuleEnabled("ctrlLayout"), case.what .. ": not on")
        eq(opts(PE2).hintsWas, nil, case.what)
        switchOff(c2, PE2)
        eq(#PE2.errors, 0, case.what .. ": errors logged")
        eq(#c2.errors, 0, case.what .. ": Lua errors")
    end
    -- A value saved that cannot be written back is kept for the next try.
    local c3, PE3 = hintsClient("1")
    switchOn(c3, PE3)
    rawset(c3.env, "C_CVar", { GetCVar = function() return "0" end, SetCVar = function() return false end })
    switchOff(c3, PE3)
    eq(opts(PE3).hintsWas, "1")
    c3:assertClean()
end)

---------------------------------------------------------------------------
-- 0.13.0: our spell pictures (PE.FaceBars, FaceBars.lua) started and stopped here
-- (plan "The contract between the two halves"). A stand-in records each call and
-- whether the real bars were placed at that moment.
---------------------------------------------------------------------------

local USING_LINE = "Using the Pocket Essentials layout. Move the map, chat or frames in Edit Mode if you like."

local function faceStub(c, PE)
    local s = { calls = {}, reason = nil }
    local function placedNow() return frameState(c, barFrames(c).left).scale == 0.6 end
    function s:Start()
        s.calls[#s.calls + 1] = { "Start", placed = placedNow(), combat = c.world.inCombat }
        if s.startFails then error("face start failed") end
        if s.refuse then return false, s.refuse end
        return true
    end
    function s:Stop()
        s.calls[#s.calls + 1] = { "Stop", placed = placedNow(), combat = c.world.inCombat }
        if s.stopFails then error("face stop failed") end
    end
    function s:Status()
        if s.statusFails then error("face status failed") end
        return s.reason
    end
    PE.FaceBars = s
    return s
end

local function count(stub, name)
    local n = 0
    for _, call in ipairs(stub.calls) do if call[1] == name then n = n + 1 end end
    return n
end

test("face: started after the bars are placed, out of a fight only", function()
    local c, PE = layoutClient({}, 3)
    local face = faceStub(c, PE)
    switchOn(c, PE)
    check(count(face, "Start") >= 1, "not started")
    for _, call in ipairs(face.calls) do
        if call[1] == "Start" then
            check(call.placed, "started before the bars were placed")
            check(not call.combat, "started in a fight")
        end
    end
    eq(face.calls[#face.calls][1], "Start")
    c:assertClean()
    -- Switched on in a fight: nothing until it ends.
    local c2, PE2 = layoutClient({}, 3)
    local face2 = faceStub(c2, PE2)
    c2:enterCombat()
    switchOn(c2, PE2)
    eq(count(face2, "Start"), 0)
    c2:leaveCombat()
    c2:advance(0.1)
    check(count(face2, "Start") >= 1, "not started after the fight")
    check(face2.calls[#face2.calls].placed, "started before the bars were placed")
    c2:assertClean()
end)

test("face: stopped at once when switched off, also in a fight, and before the bars go back", function()
    local c, PE = layoutClient({}, 3)
    local face = faceStub(c, PE)
    switchOn(c, PE)
    face.calls = {}
    switchOff(c, PE)
    check(count(face, "Stop") >= 1, "not stopped")
    eq(face.calls[1][1], "Stop")
    check(face.calls[1].placed, "stopped only after the bars went back")
    eq(count(face, "Start"), 0)
    eq(frameState(c, barFrames(c).left).scale, 1, "bars not put back")
    c:assertClean()
    -- In a fight: stopped at once; the bars go back once it ends.
    local c2, PE2 = layoutClient({}, 3)
    local face2 = faceStub(c2, PE2)
    switchOn(c2, PE2)
    face2.calls = {}
    c2:enterCombat()
    PE2:SetModuleEnabled("ctrlLayout", false)
    eq(count(face2, "Stop"), 1)
    check(face2.calls[1].combat and face2.calls[1].placed, "not stopped in the fight")
    c2:leaveCombat()
    c2:advance(0.1)
    eq(frameState(c2, barFrames(c2).left).scale, 1, "bars not put back after the fight")
    c2:assertClean()
end)

test("face: another layout picked stops it before the bars go back; ours again starts it", function()
    local c, PE = layoutClient({}, 3)
    local face = faceStub(c, PE)
    switchOn(c, PE)
    face.calls = {}
    c.world.layouts.activeLayout = 1
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(face.calls[1][1], "Stop")
    check(face.calls[1].placed, "stopped after the bars went back")
    eq(count(face, "Start"), 0)
    face.calls = {}
    c.world.layouts.activeLayout = 4
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    eq(count(face, "Start"), 1)
    check(face.calls[#face.calls].placed, "started before the bars were placed")
    c:assertClean()
end)

test("face: not started when the bars cannot be placed", function()
    local c, PE = layoutClient({}, 3, { setup = function(c)
        c.barParts[c.env.GamepadMainActionBarFrame].PageUnit = nil
    end })
    local face = faceStub(c, PE)
    switchOn(c, PE)
    eq(count(face, "Start"), 0)
    c:assertClean()
end)

test("face: the status line says when and why the game's own spell bars are showing", function()
    local c, PE = layoutClient({}, 3)
    local face = faceStub(c, PE)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    eq(statusText(PE), USING_LINE)
    face.reason = "the game's bars were not found"
    eq(PE:GetModule("ctrlLayout"):status(), { USING_LINE, "Pocket Essentials' spell pictures are off: the game's bars were not found." })
    face.reason = "they hit an error"
    eq(PE:GetModule("ctrlLayout"):status(), { USING_LINE, "Pocket Essentials' spell pictures are off: they hit an error." })
    -- A status that raises or is not text: the usual line only.
    face.statusFails = true
    eq(statusText(PE), USING_LINE)
    face.statusFails, face.reason = false, 7
    eq(statusText(PE), USING_LINE)
    -- Another layout active: only that line.
    face.reason = "the game's bars were not found"
    c.world.layouts.activeLayout = 1
    eq(statusText(PE), ANOTHER)
    c:assertClean()
end)

test("face: a start or stop that fails or refuses is logged, and the layout carries on", function()
    local c, PE = layoutClient({}, 3)
    local face = faceStub(c, PE)
    face.refuse = "the game's bars were not found"
    switchOn(c, PE)
    check(count(face, "Start") >= 1, "not started")
    eq(frameState(c, barFrames(c).left).scale, 0.6, "bars not placed")
    c:assertClean()
    local c2, PE2 = layoutClient({}, 3)
    local face2 = faceStub(c2, PE2)
    face2.startFails, face2.stopFails = true, true
    switchOn(c2, PE2)
    check(#PE2.errors >= 1, "the failed start was not logged")
    check(PE2:IsModuleEnabled("ctrlLayout"), "the feature switched off")
    eq(frameState(c2, barFrames(c2).left).scale, 0.6, "bars not placed")
    switchOff(c2, PE2)
    eq(frameState(c2, barFrames(c2).left).scale, 1, "bars not put back after a failed stop")
    eq(#c2.errors, 0)
    -- A FaceBars without the functions (an older one): nothing happens, nothing fails.
    local c3, PE3 = layoutClient({}, 3)
    PE3.FaceBars = { Start = true, Stop = "no", Status = 1 }
    switchOn(c3, PE3)
    eq(statusText(PE3), USING_LINE)
    switchOff(c3, PE3)
    c3:assertClean()
end)

-- 0.15.0 (polish spec E4): with our pictures off, the game's four bars show at full size.
local function checkFull(c, PE, what)
    local full, f = PE.LayoutPlan.FullBarSpots(), barFrames(c)
    for _, spot in ipairs({ "top", "left", "right", "both", "bottom" }) do
        placedAt(c, f[spot], full[spot], what .. ": " .. spot)
        eq(frameState(c, f[spot]).scale, 1, what .. ": " .. spot .. " scale")
    end
end

test("face: the real bars at full size, two a side, clear of everything but the hidden diamonds", function()
    local Plan = plan()
    local full = Plan.FullBarSpots()
    eq(full.top, { x = -220, y = 121, s = 1 })
    eq(full.left, { x = -220, y = 45, s = 1 })
    eq(full.right, { x = 220, y = 121, s = 1 })
    eq(full.both, { x = 220, y = 45, s = 1 })
    eq(full.bottom, Plan.BarSpots().bottom)
    local rects = Plan.Rects()
    for spot, b in pairs(full) do
        if spot ~= "bottom" then
            local r = { b.x - 104, b.y - 34, b.x + 104, b.y + 34 }
            check(r[2] >= 0, spot .. " below the screen")
            for name, o in pairs(rects) do
                -- The game's own LB + LT / RB + RT prompts (158 up, 24 high) reach 9 into the top
                -- full bars (87 to 155): where the game puts them, as in 0.15.0, and only while our
                -- pictures are off.
                -- 0.20.0: the targeting pictures, moved in beside the map (84 to 120 either side, 99
                -- to 131 up), reach 4 into the upper full bar of their side (116 to 324, 87 to 155):
                -- only while our pictures are off (the spec's "As built" names it).
                if name:find("targeting picture") then
                    local upper = (spot == "top" and name:find("^LB")) or (spot == "right" and name:find("^RB"))
                    local hit, w, h = overlapArea(r, o)
                    if upper then
                        check(hit and math.abs(w - 4) < 1e-6 and math.abs(h - 32) < 1e-6, spot .. " bar and " .. name .. ": expected 4 by 32")
                    else
                        check(not hit, spot .. " bar overlaps " .. name)
                    end
                elseif not name:find("diamond") and not name:find(" prompt$") then
                    check(r[3] <= o[1] or o[3] <= r[1] or r[4] <= o[2] or o[4] <= r[2], spot .. " bar overlaps " .. name)
                end
            end
            for other, o in pairs(full) do
                if other ~= spot and other ~= "bottom" then
                    check(math.abs(o.x - b.x) >= 208 or math.abs(o.y - b.y) >= 68, spot .. " overlaps " .. other)
                end
            end
        end
    end
end)

test("face: pictures that cannot be made leave the game's bars at full size", function()
    local c, PE = layoutClient({}, 3, { setup = function(c) c.world.noCooldownFrames = true end })
    switchOn(c, PE)
    check(PE.FaceBars:Status() ~= nil, "the pictures were made")
    checkFull(c, PE, "not made")
    c:assertClean()
end)

test("face: the safety net turning the pictures off in a fight puts the bars at full size once it ends", function()
    local c, PE = layoutClient({}, 3)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    near(frameState(c, barFrames(c).left).scale, 0.6, "placed under the pictures")
    c:enterCombat()
    rawset(PE.FaceBars.view[1].pics[1].icon, "SetVertexColor", function() error("broken picture") end)
    local real = c.barButtons.TopCenteredAnchor[1]
    for _ = 1, 3 do
        real.icon:SetVertexColor(0.5, 0.5, 0.5)
        c:advance(0.1)
    end
    eq(PE.FaceBars:Status(), "they hit an error")
    near(frameState(c, barFrames(c).left).scale, 0.6, "a bar moved in the fight")
    c:leaveCombat()
    c:advance(0.1)
    checkFull(c, PE, "after the fight")
    -- Later syncs keep them at full size; off puts them back as the game had them.
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    checkFull(c, PE, "after a sync")
    PE:ClearErrors()
    switchOff(c, PE)
    eq(frameState(c, barFrames(c).left).scale, 1)
    eq(#c.errors, 0)
end)

---------------------------------------------------------------------------
-- 0.15.0: Spell panel size (spec 2026-11-24-controller-layout-0.15.0-panel-size.md, with
-- the corrections in 2026-11-24-0.15.0-polish.md E6)
---------------------------------------------------------------------------

local SIZES = { 80, 90, 100, 110, 120 }
-- size: inner centre, outer centre, outer edge, frames' bottom
local SIZE_NUMBERS = {
    [80] = { 156.6, 275.8, 329.4, 56 },
    [90] = { 163.3, 295.9, 356.2, 56 },
    [100] = { 170, 316, 383, 56 },
    [110] = { 176.7, 336.1, 409.8, 128 },
    [120] = { 183.4, 356.2, 436.6, 133 },
}

test("size: the plan's numbers at every Spell panel size", function()
    local Plan = plan()
    for _, size in ipairs(SIZES) do
        local s, n, what = size / 100, SIZE_NUMBERS[size], size .. "%"
        local face = Plan.Face(size)
        near(face.button, 42 * s, what .. " picture")
        near(face.dx, 46 * s, what .. " dx")
        near(face.dy, 28 * s, what .. " dy")
        local spots = Plan.FaceSpots(size)
        for _, side in ipairs({ { "left", -1 }, { "right", 1 } }) do
            near(spots.inner[side[1]].x, side[2] * n[1], what .. " inner " .. side[1])
            near(spots.outer[side[1]].x, side[2] * n[2], what .. " outer " .. side[1])
            eq(spots.inner[side[1]].y, 50) -- (0.20.0: 16 lower than 0.19.0's 66, at every size)
            eq(spots.outer[side[1]].y, 50)
        end
        local r = Plan.Rects(size)
        near(r["outer right diamond"][3], n[3], what .. " outer edge")
        near(r["outer left diamond"][1], -n[3], what .. " outer edge, left")
        near(r["inner right diamond"][1], 103, what .. " inner edge")
        near(r["inner right diamond"][4] - r["inner right diamond"][2], 98 * s, what .. " diamond height")
        local bars = Plan.BarSpots(size)
        for _, b in ipairs({ { "top", -1, 1 }, { "left", -1, -1 }, { "right", 1, 1 }, { "both", 1, -1 } }) do
            near(bars[b[1]].x, b[2] * n[1], what .. " " .. b[1] .. " x")
            near(bars[b[1]].y, 50 + b[3] * 21 * s, what .. " " .. b[1] .. " y")
            near(bars[b[1]].s, 0.6 * s, what .. " " .. b[1] .. " scale")
        end
        eq(bars.bottom, { x = 0, y = 238, s = 1 }, what .. " sub-menu buttons")
        local list = Plan.Pieces({ panelSize = size })
        local p, pet, t = piece(list, "UnitFrame", "Player").anchor, piece(list, "UnitFrame", "Pet").anchor, piece(list, "UnitFrame", "Target").anchor
        eq({ p.point, p.x, p.y }, { "BOTTOMRIGHT", -395, n[4] }, what .. " player")
        eq({ t.point, t.x, t.y }, { "BOTTOMLEFT", 395, n[4] }, what .. " target")
        eq({ pet.x, pet.y }, { -395, n[4] + 125 }, what .. " pet")
        eq(Plan.TOT_SPOT, { point = "BOTTOMLEFT", relativePoint = "TOPLEFT", x = 0, y = 25 })
        -- The rest of the template does not depend on the size (0.16.0: the chat and the
        -- tooltip rise with the frames).
        local other, base = Plan.Pieces({ panelSize = size }), Plan.Pieces()
        local follows = { UnitFrame = true, ChatFrame = true, HudTooltip = true }
        for i, x in ipairs(other) do
            if not follows[x.system] then eq(x, base[i], what .. " " .. x.system) end
        end
    end
    -- 100% is the default; a number is still taken as the size.
    eq(Plan.Pieces({ panelSize = 100 }), Plan.Pieces())
    eq(Plan.Rects(100), Plan.Rects())
    eq(Plan.Rects(120), Plan.Rects({ panelSize = 120 }))
    eq(Plan.TEMPLATE, 5)
end)

test("size: no piece overlaps another up to 100%, and all stay on screen; at 110% and 120% only the named pieces do not", function()
    local Plan = plan()
    for _, size in ipairs(SIZES) do checkClear(Plan.Rects(size), size .. "%", bigSize(size)) end
    -- At 100% the spell panels end where the targeting pictures begin (99 up) and 1 over the
    -- screen's bottom edge.
    local r = Plan.Rects(100)
    eq({ r["inner left diamond"][2], r["inner left diamond"][4] }, { 1, 99 })
    eq(r["LB targeting picture"][2], 99)
    -- The tightest spots: at 120% the inner diamonds reach 108.8 and -8.8 (0.20.0: 16 lower), the
    -- LB / RB pictures start at 99; the magnifier left of the place name ends at the inner left
    -- diamond's edge (103).
    r = Plan.Rects({ panelSize = 120, mapButtons = 1 })
    near(r["inner left diamond"][4], 108.8, "inner diamond top at 120%")
    near(r["inner left diamond"][2], -8.8, "inner diamond bottom at 120%")
    eq(r["LB targeting picture"][2], 99)
    local hit, w, h = overlapArea(r["inner right diamond"], r["RB targeting picture"])
    check(hit and math.abs(w - 17) < 1e-6 and math.abs(h - 9.8) < 1e-6, "the inner diamond and the RB picture at 120%: 17 by 9.8")
    near(r["title strip"][1], -103, "the strip's left edge with the map buttons")
    -- And the frames clear the wheels at every size.
    for _, size in ipairs(SIZES) do
        local rs = Plan.Rects(size)
        for _, wheel in ipairs(Plan.Wheels()) do
            for _, name in ipairs({ "player", "pet", "target", "target of target", "target auras" }) do
                local b = rs[name]
                local nx = math.max(b[1], math.min(wheel.x, b[3]))
                local ny = math.max(b[2], math.min(wheel.y, b[4]))
                check(math.sqrt((nx - wheel.x) ^ 2 + (ny - wheel.y) ^ 2) > wheel.r, size .. "%: " .. name .. " reaches a wheel")
            end
        end
    end
end)

test("size: the real bars stay under the inner diamonds at every Spell panel size", function()
    local Plan = plan()
    local side = { main = "inner left diamond", lt = "inner left diamond", rt = "inner right diamond", both = "inner right diamond" }
    for _, size in ipairs(SIZES) do
        local r, real = Plan.Rects(size), Plan.RealBarRects(size)
        for bar, b in pairs(real) do
            local d = r[side[bar]]
            check(b[1] >= d[1] and b[3] <= d[3] and b[2] >= d[2] and b[4] <= d[4], size .. "%: " .. bar .. " real bar is not under its diamond")
            near(b[3] - b[1], 124.8 * size / 100, size .. "%: " .. bar .. " width")
            near(b[4] - b[2], 40.8 * size / 100, size .. "%: " .. bar .. " height")
            for name, a in pairs(r) do
                -- (0.20.0: at 110% and 120% the panels reach the targeting pictures, see bigSize, and
                -- the invisible bars under them with them.)
                local picture = size > 100 and name:find("targeting picture")
                if name ~= "inner left diamond" and name ~= "inner right diamond" and not picture then
                    check(not overlapArea(a, b), size .. "%: " .. bar .. " real bar overlaps " .. name)
                end
            end
        end
        for _, pair in ipairs({ { "main", "lt" }, { "rt", "both" } }) do
            check(not overlapArea(real[pair[1]], real[pair[2]]), size .. "%: " .. pair[1] .. " and " .. pair[2] .. " overlap")
        end
    end
end)

test("size: a saved size that is not one of the five reads as 100%; an old saved size is ignored", function()
    local Plan = plan()
    for _, v in ipairs({ 85, 130, 70, 0, "120", true }) do eq(Plan.PanelSize(v), 100, tostring(v)) end
    eq(Plan.PanelSize(nil), 100)
    eq(Plan.PanelSize({}), 100)
    eq(Plan.PanelSize({ panelSize = 110 }), 110)
    eq(Plan.PanelSize({ size = 80 }), 100, "0.11.x's size counts")
    eq(Plan.BarSpots({ size = 80 }), Plan.BarSpots())
    eq(Plan.Pieces({ panelSize = 85 }), Plan.Pieces())
    -- In the saved file: an unknown value becomes 100 at login, the old `size` stays unused.
    local file = { enabled = { ctrlLayout = false }, options = { ctrlLayout = { panelSize = 85, size = 70 } } }
    local c, PE = T.new({ gamepadUI = true, saved = file, setup = function(c) c.world.layouts = { layouts = {}, activeLayout = 3 } end })
    eq(opts(PE).panelSize, 100)
    eq(opts(PE).size, 70, "the old value was changed")
    switchOn(c, PE)
    placedAt(c, barFrames(c).left, Plan.BarSpots(100).left, "left")
    c:assertClean()
end)

test("size: a change rewrites the frames and asks for a reload; after it the bars and the pictures are at the new size", function()
    local c, PE = onClient()
    local f = barFrames(c)
    choose(c, PE, "panelSize", 120)
    eq(checkSaves(c), 2, "the layout was not rewritten")
    eq(systemEntry(ours(c), SYS.UnitFrame, 1).anchorInfo.offsetY, 133, "the player frame did not rise")
    eq(systemEntry(ours(c), SYS.UnitFrame, 2).anchorInfo.offsetY, 133, "the target frame did not rise")
    eq(systemEntry(ours(c), SYS.UnitFrame, 8).anchorInfo.offsetY, 258, "the pet did not rise")
    eq(systemEntry(ours(c), SYS.SwingTimer, SWING.Ranged).anchorInfo.offsetY, 222, "a timer moved")
    eq(reloadReason(PE), RELOAD)
    -- Until the reload the bars stay with the pictures, at the size they were built at.
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    placedAt(c, f.left, PE.LayoutPlan.BarSpots(100).left, "before the reload")
    c:assertClean()
    -- The reload: bars, pictures and the frames under them at 120%.
    local c2, PE2 = login(db(c), c.world.layouts.layouts, 4, { char = charDB(c) })
    eq(layoutCalls(c2), 0)
    eq(reloadReason(PE2), nil)
    local spots = PE2.LayoutPlan.BarSpots(120)
    local f2 = barFrames(c2)
    for _, spot in ipairs({ "top", "left", "right", "both", "bottom" }) do placedAt(c2, f2[spot], spots[spot], "after the reload: " .. spot) end
    local Face = PE2.FaceBars
    eq(Face:Status(), nil)
    local h = Face.view[1].halves[1]
    near(h:GetScale(), 1.2, "the pictures' scale")
    local _, _, _, x, y = h:GetPoint(1)
    near(x * 1.2, -183.4, "inner left diamond x")
    near(y * 1.2, 50, "inner left diamond y")
    near(Face.view[1].pics[1].frame:GetWidth() * h:GetScale(), 50.4, "a picture on screen")
    -- (0.20.0: at 120% the built-in arrangement's targeting pictures meet the larger inner panels; the card says so.)
    eq(statusText(PE2), USING .. "\n2 pairs of pieces overlap. Arrange the screen shows which, and moves them.")
    c2:assertClean()
end)

-- 0.15.0 review: a size that leaves the frames at the same height (80% to 100%) must not throw away
-- where the player put them in Edit Mode; only 110% and 120% move them.
test("size: a change that leaves the frames' height alone keeps the frames where the player put them", function()
    local c, PE = onClient()
    systemEntry(ours(c), SYS.UnitFrame, 2).anchorInfo.offsetX = 222   -- moved in Edit Mode
    choose(c, PE, "panelSize", 90)
    eq(systemEntry(ours(c), SYS.UnitFrame, 2).anchorInfo.offsetX, 222, "the target frame was put back")
    eq(systemEntry(ours(c), SYS.UnitFrame, 1).anchorInfo.offsetY, 56, "the player frame moved")
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("size: a change in a fight waits for it to end, and the card says so", function()
    local c, PE = onClient()
    c:enterCombat()
    choose(c, PE, "panelSize", 80)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "a save in combat")
    eq(statusText(PE), "Updating the layout after this fight.")
    c:leaveCombat()
    c:advance(0.1)
    eq(checkSaves(c), 2)
    eq(reloadReason(PE), RELOAD)
    eq(statusText(PE), USING)
    c:assertClean()
end)

test("size: refused while Edit Mode is open, and put back", function()
    local c, PE = onClient()
    c.world.editMode = true
    choose(c, PE, "panelSize", 110)
    eq(opts(PE).panelSize, 100)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    c.world.editMode = false
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.16.0: the playing screen (spec 2026-11-24-playing-screen-layout-design.md, "0.16.0: the
-- arrangement" and "Known pinches")
---------------------------------------------------------------------------

test("0.16.0: the template is 5 and the two new options default to 0", function()
    local Plan = plan()
    eq(Plan.TEMPLATE, 5)
    eq(Plan.DEFAULTS.hints, 0)
    eq(Plan.DEFAULTS.mapButtons, 0)
end)

-- 0.20.0 (spec 2026-11-25-0.20.0-after-first-sitting.md, 3): the seven "Part: ..." rows are
-- gone (0.16.2's testing rows for the refused controller actions, and 0.16.4's untried hook
-- on the triggers). Every part is always placed; values an older version saved are ignored
-- and cleared at load.
local PART_KEYS = { "tHints", "tChat", "tMap", "tBars", "tExtras", "tFace", "tHook" }

test("0.20.0 parts: no option row is a Part row, and the plan has no part switches", function()
    local Plan = plan()
    local c, PE = layoutClient({}, 3)
    for _, o in ipairs(PE:GetModule("ctrlLayout").options) do
        check(not tostring(o.label):find("^Part:"), "a Part row is still there: " .. tostring(o.label))
    end
    eq(Plan.TEST_PARTS, nil)
    for _, key in ipairs(PART_KEYS) do
        eq(Plan.DEFAULTS[key], nil, key .. " default")
        eq(optRow(PE, key), nil, key .. " row")
        eq(opts(PE)[key], nil, key .. " at first install")
    end
    -- A value passed to the plan changes nothing.
    eq(Plan.Pieces({ tHook = 1, tBars = 0, tFace = 0 }), Plan.Pieces({}))
end)

-- A login with a file 0.16.2 to 0.19.0 saved: every part Off and the hook On.
local function partsOffClient(more)
    local registered = { n = 0 }
    local file = { options = { ctrlLayout = { tHints = 0, tChat = 0, tMap = 0, tBars = 0, tExtras = 0, tFace = 0, tHook = 1 } } }
    for k, v in pairs(more or {}) do file.options.ctrlLayout[k] = v end
    local c, PE = layoutClient({}, 3, { saved = file, setup = function(cl)
        cl.world.cvars[HINTS_CVAR_162] = "1"
        local pageUnit = cl.env.GamepadMainActionBarFrame.PageUnit
        local real = rawget(pageUnit, "RegisterActiveActionBarUpdatedCallback")
        rawset(pageUnit, "RegisterActiveActionBarUpdatedCallback", function(...)
            registered.n = registered.n + 1
            return real(...)
        end)
    end })
    return c, PE, registered
end

test("0.20.0 parts: saved Off values and a saved hook are cleared at load, also while the layout is off", function()
    local c, PE = partsOffClient()
    for _, key in ipairs(PART_KEYS) do eq(opts(PE)[key], nil, key) end
    eq(PE:IsModuleSavedOn("ctrlLayout"), false)
    c:assertClean()
end)

test("0.20.0 parts: with saved Off values every part is placed, and the triggers are followed with the game's callback, never the hook", function()
    local c, PE, registered = partsOffClient()
    PE:SetDebug(true)
    switchOn(c, PE)
    -- The chat's box, the map's ring, the hint box, the bars, the targeting pictures, the spell pictures.
    eq(c.env.ChatFrame1Background:IsShown(), false, "the chat's box was not hidden")
    eq(c.env.MinimapCompassTexture:IsShown(), false, "the map's ring was not hidden")
    local hintWritten = false
    for _, call in ipairs(c:callsTo("C_CVar.SetCVar")) do
        if call.args[1] == HINTS_CVAR_162 then hintWritten = true end
    end
    check(hintWritten, "the hint box setting was not written")
    check(barCalls(c, "SetScale") > 0, "the bars were not placed")
    local f = barFrames(c)
    eq(c._state(f.top).scale, 0.6, "the bars are not under the spell panels")
    local left = c.env.GamepadMainActionBarFrame.PageUnit.LeftShoulderBackground
    eq({ select(4, left:GetPoint(1)) }, { -84, 99 }, "the LB targeting picture was not placed")
    eq(PE.FaceBars:Status(), nil)
    check(type(PE.FaceBars.view) == "table" and PE.FaceBars.view[1] ~= nil, "the spell pictures were not made")
    -- The triggers: the device-proven callback, once; no hook on SetActiveActionBar.
    eq(registered.n, 1)
    for _, call in ipairs(c:callsTo("hooksecurefunc")) do
        check(not (call.args[1] == c.env.GamepadMainActionBarFrame.PageUnit and call.args[2] == "SetActiveActionBar"),
            "SetActiveActionBar was hooked")
    end
    local lines = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        lines[#lines + 1] = line:match("^%S+ ctrlLayout: (.*)$")
    end
    local placedLines = 0
    for _, l in ipairs(lines) do
        if l:find("^bars placed") then
            placedLines = placedLines + 1
            eq(l, "bars placed")
        end
        check(not l:find("parts left out", 1, true), "a part is logged as left out: " .. l)
    end
    check(placedLines > 0, "no 'bars placed' line")
    check(table.concat(lines, "\n"):find("spell pictures: on (triggers followed with the game's callback)", 1, true),
        "the start line does not name the callback")
    for _, key in ipairs(PART_KEYS) do eq(opts(PE)[key], nil, key) end
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("0.16.0: the chat is bottom left, the tracker top right, the tooltip is a piece", function()
    local Plan = plan()
    local list = Plan.Pieces({})
    eq(piece(list, "ChatFrame").anchor.point, "BOTTOMLEFT")
    eq(piece(list, "ObjectiveTracker").anchor.point, "TOPRIGHT")
    local tip = piece(list, "HudTooltip")
    check(tip, "no HudTooltip piece")
    eq(tip.anchor.point, "BOTTOMRIGHT")
    -- At every size: the chat's bottom 6 over the higher of the pet frame and the round button
    -- (rounded up); the tooltip's bottom 6 over the target of target, 10 in from the right edge
    -- while the tracker is not in the way (up to 100%), else lined up with the buffs' right edge.
    for _, size in ipairs(Plan.PANEL_SIZES) do
        local o = { panelSize = size }
        local l, r = Plan.Pieces(o), Plan.Rects(o)
        local chat, t = piece(l, "ChatFrame").anchor, piece(l, "HudTooltip").anchor
        eq({ chat.x, chat.y }, { 17, math.ceil(math.max(r.pet[4], r["round button"][4]) + 6) }, size .. "%: chat")
        eq(t.y, r["target of target"][4] + 6, size .. "%: tooltip up")
        eq(t.x, size <= 100 and -10 or -275, size .. "%: tooltip across")
        eq(r.chat[2], chat.y, size .. "%: the chat's rectangle")
        eq(r.tooltip[2], t.y, size .. "%: the tooltip's rectangle")
    end
    -- Nothing else in the list depends on the two new options.
    eq(Plan.Pieces({ hints = 1, mapButtons = 1 }), Plan.Pieces({}))
end)

test("0.16.0: the timers are above the round map", function()
    local Plan = plan()
    local r = Plan.Rects({})
    for _, name in ipairs({ "MainHand", "OffHand", "Ranged" }) do
        check(r[name .. " timer"][2] >= r.map[4], name .. " timer is not above the round map")
    end
end)

test("0.16.0: no piece overlaps another in any state", function()
    local Plan = plan()
    local W, H = 1365.33, 768
    local px = 768 / 720
    for _, size in ipairs(Plan.PANEL_SIZES) do
        for _, hints in ipairs({ 0, 1 }) do
            for _, mapButtons in ipairs({ 0, 1 }) do
                local o = { panelSize = size, hints = hints, mapButtons = mapButtons }
                local what = size .. "%, hints " .. hints .. ", map buttons " .. mapButtons
                local r = Plan.Rects(o)
                for _, name in ipairs({ "LB+LT prompt", "RB+RT prompt", "tooltip", "round button", "chat", "title strip" }) do
                    check(r[name], what .. ": no rectangle for " .. name)
                end
                -- The prompts: 72 by 24, 138 either side, 158 up (MainActionBarFrame.xml:119-135).
                eq(r["LB+LT prompt"], { -174, 146, -102, 170 }, what .. ": LB+LT prompt")
                eq(r["RB+RT prompt"], { 102, 146, 174, 170 }, what .. ": RB+RT prompt")
                -- The targeting pictures: 0.20.0 has them in beside the map, under the prompts (until
                -- 0.19.0 on the prompts' outer sides).
                check(r["LB targeting picture"][4] < r["LB+LT prompt"][2], what .. ": the LB picture is not under its prompt")
                check(r["RB targeting picture"][4] < r["RB+RT prompt"][2], what .. ": the RB picture is not under its prompt")
                eq(r["LB targeting picture"], { -120, 99, -84, 131 }, what .. ": LB targeting picture")
                eq(r["RB targeting picture"], { 84, 99, 120, 131 }, what .. ": RB targeting picture")
                -- The tooltip taken 200 by 100.
                near(r.tooltip[3] - r.tooltip[1], 200, what .. ": tooltip width")
                near(r.tooltip[4] - r.tooltip[2], 100, what .. ": tooltip height")
                -- The round button at the layout's spot, at its largest size (72 px).
                local point, x, y = Plan.HubSpot(o)
                eq(point, "BOTTOMLEFT")
                local s = 72 * px
                for i, want in ipairs({ -W / 2 + x, y, -W / 2 + x + s, y + s }) do near(r["round button"][i], want, what .. ": round button " .. i) end
                -- The hint box only while it is on: TOPLEFT 5, -5, 200 by 100.
                if hints == 1 then
                    eq(r["hint box"], { -W / 2 + 5, H - 5 - 100, -W / 2 + 5 + 200, H - 5 }, what .. ": hint box")
                else
                    eq(r["hint box"], nil, what .. ": hint box while off")
                end
                checkClear(r, what, bigSize(size))
            end
        end
    end
end)

test("0.16.0: the strip is wider with the map buttons shown", function()
    local Plan = plan()
    eq(Plan.STRIP_W[0], 152)
    eq(Plan.STRIP_W[1], 191)
    for _, mapButtons in ipairs({ 0, 1 }) do
        local strip = Plan.Rects({ mapButtons = mapButtons })["title strip"]
        near(strip[3] - strip[1], Plan.STRIP_W[mapButtons], "map buttons " .. mapButtons)
        eq({ strip[2], strip[4] }, { 8, 31 })
    end
    -- An unknown value reads as hidden.
    eq(Plan.Rects({ mapButtons = "yes" })["title strip"], Plan.Rects({ mapButtons = 0 })["title strip"])
end)

test("0.16.0: a size change that raises the frames rewrites the chat and the tooltip", function()
    -- Every entry of ours moved by hand in Edit Mode (offsetX 222); a rewritten one loses that.
    local function moveAll(c)
        for _, e in ipairs(ours(c).systems) do if e.anchorInfo then e.anchorInfo.offsetX = 222 end end
    end
    local function rewritten(c)
        local out = {}
        for _, e in ipairs(ours(c).systems) do
            if e.anchorInfo and e.anchorInfo.offsetX ~= 222 then out[e.system] = true end
        end
        return out
    end
    local c, PE = onClient()
    check(systemEntry(ours(c), SYS.HudTooltip), "our layout has no tooltip entry")
    eq(systemEntry(ours(c), SYS.HudTooltip).anchorInfo,
        { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", offsetX = -10, offsetY = 236 })
    moveAll(c)
    choose(c, PE, "panelSize", 110)
    eq(rewritten(c), { [SYS.UnitFrame] = true, [SYS.ChatFrame] = true, [SYS.HudTooltip] = true })
    eq(systemEntry(ours(c), SYS.ChatFrame).anchorInfo.offsetY, 317)
    eq(systemEntry(ours(c), SYS.HudTooltip).anchorInfo.offsetY, 308)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
    -- 80% to 100%: the frames stay at the same height, so nothing is rewritten.
    local c2, PE2 = onClient()
    choose(c2, PE2, "panelSize", 80)
    moveAll(c2)
    choose(c2, PE2, "panelSize", 100)
    eq(rewritten(c2), {})
    c2:assertClean()
end)

test("0.16.0: a layout without the tooltip system is still built", function()
    local Plan = plan()
    local e = fakeEnums()
    check(e.system.HudTooltip == nil, "the stand-in enums have the tooltip")
    local base = baseLayout(e)
    base.systems[#base.systems + 1] = { system = 11, settings = {}, isInDefaultPosition = true,
        anchorInfo = { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", offsetX = -9, offsetY = 85 } }
    local ok, layout = pcall(Plan.Build, base, {}, e)
    check(ok, "Build raised: " .. tostring(layout))
    check(type(layout) == "table", "no layout")
    eq(layout.systems[1].anchorInfo.offsetY, 0, "the map was not placed")
    eq(layout.systems[4].anchorInfo.offsetY, 85, "an entry of an unknown system was changed")
end)

---------------------------------------------------------------------------
-- 0.16.0: the pieces Edit Mode does not own (spec "0.16.0: the arrangement", the two rows,
-- "Left to the builder"): the hint box row, the chat without its dark box, the map's black
-- border, the two map buttons.
---------------------------------------------------------------------------

local function choicesOf(row)
    local out = {}
    for i, ch in ipairs(row.choices or {}) do out[i] = { ch.value, ch.label } end
    return out
end

-- Our black disc behind the round map: a frame of ControllerLayout.lua's with the circle picture.
local function mapDisc(c)
    for _, f in ipairs(c._allFrames()) do
        local st = c._state(f)
        if st.addonFile == "ControllerLayout.lua" then
            for _, r in ipairs(st.regions) do
                local tex = c._state(r).texture
                if type(tex) == "string" and tex:find("Icons\\circle", 1, true) then return f, r end
            end
        end
    end
    return nil
end

local function mapButtons(c)
    return { c.env.MinimapCluster.Tracking, c.env.GameTimeFrame, c.env.AddonCompartmentFrame }
end

local function allShown(list, want, what)
    for i, f in ipairs(list) do eq(f:IsShown(), want, what .. ": button " .. i) end
end

test("0.16.0: the two rows exist, Off and Hidden by default", function()
    local _, PE = layoutClient({}, 3)
    local h, m = optRow(PE, "hints"), optRow(PE, "mapButtons")
    check(h ~= nil and m ~= nil, "a row is missing")
    eq(h.label, "Controls reminder")
    eq(choicesOf(h), { { 0, "Off" }, { 1, "On" } })
    eq(m.label, "Map buttons")
    eq(choicesOf(m), { { 0, "Hidden" }, { 1, "Shown" } })
    eq(opts(PE).hints, 0)
    eq(opts(PE).mapButtons, 0)
end)

test("0.16.0: Controls reminder On writes the game setting once and Off hides it", function()
    -- On from the start: the player's "0" is kept, the box is shown, once.
    local c, PE = hintsClient("0")
    opts(PE).hints = 1
    switchOn(c, PE)
    eq(c.world.cvars[HINTS], "1")
    eq(opts(PE).hintsWas, "0")
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:fire("PLAYER_ENTERING_WORLD")
    eq(hintWrites(c), 1, "written more than once")
    switchOff(c, PE)
    eq(c.world.cvars[HINTS], "0")
    eq(opts(PE).hintsWas, nil)
    c:assertClean()
    -- Off (the default): hidden, the player's "1" kept; the row turns it on and off while placed.
    local c2, PE2 = hintsClient("1")
    switchOn(c2, PE2)
    eq(c2.world.cvars[HINTS], "0")
    eq(opts(PE2).hintsWas, "1")
    PE2:GetModule("ctrlLayout"):CancelReload() -- the switch-on's own reload
    choose(c2, PE2, "hints", 1)
    eq(c2.world.cvars[HINTS], "1")
    eq(opts(PE2).hintsWas, "1", "the value from before the layout")
    choose(c2, PE2, "hints", 0)
    eq(c2.world.cvars[HINTS], "0")
    eq(reloadReason(PE2), nil, "a reload was asked for")
    switchOff(c2, PE2)
    eq(c2.world.cvars[HINTS], "1")
    c2:assertClean()
end)

-- 0.16.3: the chat's box is hidden by hiding its textures, and nothing else. Until 0.16.2 the
-- addon called FCF_SetWindowAlpha, which writes frame.oldAlpha on the chat window
-- (FloatingChatFrame.lua:1062); with that call the game refused its own controller actions in
-- the addon's name from login on (device, 2026-11-24, the testing rows of 0.16.2).
test("0.16.3: the chat's box is hidden without FCF_SetWindowAlpha and no field is written on a chat window", function()
    local c, PE = layoutClient({}, 3, { setup = function(c0)
        c0.env.FCF_SetWindowAlpha(c0.chatWindows[2], 0.6, true) -- the player's own see-through on window 2
        c0.chatAlphas[2] = 0.6                                    -- as the game saved it
    end })
    local w1, w2 = c.chatWindows[1], c.chatWindows[2]
    local bg1, bg2 = c.env.ChatFrame1Background, c.env.ChatFrame2Background
    local before1, before2 = rawget(w1, "oldAlpha"), rawget(w2, "oldAlpha")
    local callsBefore = #c:callsTo("FCF_SetWindowAlpha")
    switchOn(c, PE)
    eq(bg1:IsShown(), false, "window 1's box shows")
    eq(bg2:IsShown(), false, "window 2's box shows")
    eq(c.env.ChatFrame1TopLeftTexture:IsShown(), false, "the border shows")
    -- Opening or pointing at the chat fades the box in (FloatingChatFrame.lua:1237-1246): a hidden texture is skipped.
    c.env.FCF_FadeInChatFrame(w1)
    eq(bg1:IsShown(), false, "the box shows when the chat fades in")
    eq(rawget(w1, "oldAlpha"), before1, "a field was written on window 1")
    eq(rawget(w2, "oldAlpha"), before2, "a field was written on window 2")
    switchOff(c, PE)
    eq(bg1:IsShown(), true)
    eq(bg2:IsShown(), true)
    eq(bg2:GetAlpha(), 0.6, "the player's see-through on window 2 was changed")
    eq(rawget(w1, "oldAlpha"), before1)
    eq(rawget(w2, "oldAlpha"), before2)
    eq(#c:callsTo("FCF_SetWindowAlpha"), callsBefore, "FCF_SetWindowAlpha was called by the addon")
    eq(#c:callsTo("SetChatWindowAlpha"), 0, "the player's saved value was changed")
    c:assertClean()
end)

test("0.16.3: a box texture the game had hidden stays hidden at put-back; on and off twice ends as found", function()
    local c, PE = layoutClient({}, 3)
    local bg, top = c.env.ChatFrame1Background, c.env.ChatFrame1TopLeftTexture
    top:Hide() -- hidden by the game beforehand
    local alpha = bg:GetAlpha()
    switchOn(c, PE)
    switchOff(c, PE)
    switchOn(c, PE)
    eq(bg:IsShown(), false)
    switchOff(c, PE)
    eq(bg:IsShown(), true)
    eq(bg:GetAlpha(), alpha)
    eq(top:IsShown(), false, "a texture the game had hidden was shown")
    eq(#c:callsTo("FCF_SetWindowAlpha"), 0)
    c:assertClean()
end)

test("0.16.3: a client without the chat's texture list changes nothing and raises nothing", function()
    local c, PE = layoutClient({}, 3, { setup = function(c0) rawset(c0.env, "CHAT_FRAME_TEXTURES", nil) end })
    switchOn(c, PE)
    eq(c.env.ChatFrame1Background:IsShown(), true)
    switchOff(c, PE)
    c:assertClean()
end)

test("0.16.0: the map's ring is hidden, the black border shown, and both survive the game redrawing the ring", function()
    local c, PE = layoutClient({}, 3)
    local ring = c.env.MinimapCompassTexture
    switchOn(c, PE)
    eq(ring:IsShown(), false)
    eq(c.env.MinimapCompassTextureUnderlay:IsShown(), false)
    local disc, tex = mapDisc(c)
    check(disc ~= nil, "no black disc")
    eq(disc:IsShown(), true)
    eq({ tex:GetVertexColor() }, { 0, 0, 0, 1 })
    eq(disc:GetFrameLevel(), c.minimap:GetFrameLevel() - 1)
    near(disc:GetWidth(), c.minimap:GetWidth() + 4, "disc width")
    near(disc:GetHeight(), c.minimap:GetHeight() + 4, "disc height")
    c.env.MinimapCluster:UpdateMinimapConfig()
    eq(ring:IsShown(), false, "the ring came back after the game redrew it")
    eq(disc:IsShown(), true)
    -- The map turned to rotating: the game shows its underlay; hidden too, and it comes back at the end.
    c.world.rotateMinimap = true
    c.env.MinimapCluster:UpdateMinimapConfig()
    eq(c.env.MinimapCompassTextureUnderlay:IsShown(), false)
    switchOff(c, PE)
    eq(ring:IsShown(), true)
    eq(c.env.MinimapCompassTextureUnderlay:IsShown(), true)
    eq(disc:IsShown(), false)
    -- While off the hook does nothing.
    c.world.rotateMinimap = false
    c.env.MinimapCluster:UpdateMinimapConfig()
    eq(ring:IsShown(), true)
    eq(disc:IsShown(), false)
    c:assertClean()
end)

test("0.16.0: Map buttons Hidden hides both buttons, Shown leaves them, off puts them back", function()
    local c, PE = layoutClient({}, 3)
    local list = mapButtons(c)
    switchOn(c, PE)
    allShown(list, false, "Hidden")
    PE:GetModule("ctrlLayout"):CancelReload() -- the switch-on's own reload
    -- The game shows one again (an addon registers, the tracking list changes): hidden once more.
    c.env.GameTimeFrame:Show()
    eq(c.env.GameTimeFrame:IsShown(), false, "the calendar button stayed after the game showed it")
    choose(c, PE, "mapButtons", 1)
    allShown(list, true, "Shown")
    eq(reloadReason(PE), nil, "a reload was asked for")
    choose(c, PE, "mapButtons", 0)
    allShown(list, false, "Hidden again")
    switchOff(c, PE)
    allShown(list, true, "off")
    c:assertClean()
    -- Shown from the start: none of the three is touched.
    local c2, PE2 = layoutClient({}, 3)
    opts(PE2).mapButtons = 1
    switchOn(c2, PE2)
    allShown(mapButtons(c2), true, "Shown from the start")
    for _, name in ipairs({ "MinimapCluster.Tracking:Hide", "GameTimeFrame:Hide", "AddonCompartmentFrame:Hide" }) do
        eq(#c2:callsTo(name), 0, name)
    end
    -- A button the game itself had hidden stays hidden at the end.
    local c3, PE3 = layoutClient({}, 3, { setup = function(c0) c0.env.AddonCompartmentFrame:Hide() end })
    switchOn(c3, PE3)
    switchOff(c3, PE3)
    eq(c3.env.AddonCompartmentFrame:IsShown(), false)
    eq(c3.env.GameTimeFrame:IsShown(), true)
    c3:assertClean()
end)

test("0.16.0: a client without the calendar button or the ring still places the rest", function()
    local c, PE = hintsClient("1", nil, nil, function(c0)
        rawset(c0.env, "GameTimeFrame", nil)
        rawset(c0.env, "MinimapCompassTexture", nil)
    end)
    switchOn(c, PE)
    eq(c.world.cvars[HINTS], "0", "the hint step did not run")
    eq(c.env.ChatFrame1Background:IsShown(), false, "the chat step did not run")
    eq(c.env.MinimapCluster.Tracking:IsShown(), false, "the tracking button step did not run")
    switchOff(c, PE)
    eq(c.env.ChatFrame1Background:IsShown(), true)
    eq(c.env.MinimapCluster.Tracking:IsShown(), true)
    c:assertClean()
end)

test("0.16.0: none of it runs in a fight", function()
    local c, PE = hintsClient("1")
    switchOn(c, PE)
    c:enterCombat()
    local n = #c.calls
    choose(c, PE, "hints", 1)
    choose(c, PE, "mapButtons", 1)
    local game = { ["FCF_SetWindowAlpha"] = true, ["C_CVar.SetCVar"] = true, ["MinimapCluster.Tracking:Show"] = true,
        ["GameTimeFrame:Show"] = true, ["AddonCompartmentFrame:Show"] = true, ["MinimapCompassTexture:Hide"] = true,
        ["MinimapCompassTexture:Show"] = true }
    for i = n + 1, #c.calls do check(not game[c.calls[i].name], "called in a fight: " .. c.calls[i].name) end
    eq(c.world.cvars[HINTS], "0")
    eq(c.env.GameTimeFrame:IsShown(), false)
    c:leaveCombat()
    c:advance(0.1)
    eq(c.world.cvars[HINTS], "1")
    allShown(mapButtons(c), true, "after the fight")
    -- Switched off in a fight: the box, the ring and the buttons wait for its end too.
    c:enterCombat()
    n = #c.calls
    switchOff(c, PE)
    for i = n + 1, #c.calls do check(not game[c.calls[i].name], "called in a fight: " .. c.calls[i].name) end
    eq(c.env.ChatFrame1Background:IsShown(), false, "the chat's box came back in the fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(c.env.ChatFrame1Background:IsShown(), true)
    eq(c.env.MinimapCompassTexture:IsShown(), true)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.16.4 (spec 2026-11-24-0.16.4-cleanup.md, 6 and 7): the section mark and the snapshot
---------------------------------------------------------------------------

local function logOf(c) return rawget(c.env, "PocketEssentialsDB").debug end

-- The text of every debug line of `key` (after "HH:MM:SS.mmm key: "), in order.
local function logTexts(c, key)
    local out = {}
    for _, line in ipairs(logOf(c).lines) do
        local text = line:match("^%S+ " .. key .. ": (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function lastChat(c)
    local lines = T.chatLines(c)
    return lines[#lines]
end

-- The snapshot's line for a piece, or nil.
local function pieceLine(lines, name)
    for _, l in ipairs(lines) do
        if l:sub(1, #name + 9) == "piece: " .. name .. " |" then return l end
    end
    return nil
end

-- A number read back from a snapshot line, which carries one decimal.
local function about(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) <= 0.051, (msg or "number") .. ": expected about " .. tostring(b) .. ", got " .. tostring(a))
end

-- left, bottom, width, height, scale from a piece line.
local function numbers(line)
    local l, b, w, h, sc = line:match("l=(%-?[%d%.]+) b=(%-?[%d%.]+) w=([%d%.]+) h=([%d%.]+) s=([%d%.]+)")
    return tonumber(l), tonumber(b), tonumber(w), tonumber(h), tonumber(sc)
end

test("0.16.4 mark: with the Debug log off nothing is counted and chat says to switch it on", function()
    local c, PE = T.new({})
    eq(PE:MarkSection(), nil)
    eq(lastChat(c), "Switch the Debug log on first (Settings, Debug log).")
    eq(#logOf(c).lines, 0)
    PE:SetDebug(true)
    eq(PE:MarkSection(), 1, "the tap with the log off was counted")
end)

test("0.16.4 mark: writes ==== section N ==== and says Section N marked, N counting up", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    eq(PE:MarkSection(), 1)
    eq(lastChat(c), "Section 1 marked")
    eq(PE:MarkSection(), 2)
    eq(lastChat(c), "Section 2 marked")
    eq(logTexts(c, "mark"), { "==== section 1 ====", "==== section 2 ====" })
    -- The count goes on after a reload (one sitting has many), and starts again with an empty log.
    local db = rawget(c.env, "PocketEssentialsDB")
    local c2, PE2 = T.new({ saved = db })
    eq(PE2:MarkSection(), 3, "the count did not go on after a reload")
    PE2:ClearDebug()
    eq(PE2:MarkSection(), 1, "an emptied log did not start the count again")
end)

test("0.16.4 rows: Mark and Snapshot are on the Controller tab, also while the layout is off, and on the Debug log tab", function()
    local c, PE = layoutClient({}, 3)
    for _, label in ipairs({ "Mark a test section", "Save a snapshot" }) do
        local row = optRow(PE, label)
        check(row, "no row " .. label)
        eq(row.always, true, label .. " shows only while the layout is on")
        eq(type(row.action), "function")
    end
    eq(optRow(PE, "Mark a test section").button, "Mark")
    eq(optRow(PE, "Save a snapshot").button, "Snapshot")
    PE:SetDebug(true)
    optRow(PE, "Mark a test section").action()
    eq(lastChat(c), "Section 1 marked")
    optRow(PE, "Save a snapshot").action()
    eq(lastChat(c), "Snapshot 1 saved to the debug log.")
    -- The Debug log tab's two buttons do the same.
    PE:OpenSettings("debug")
    c:advance(0.1)
    local buttons = {}
    local function walk(w)
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = w end
        for _, child in ipairs(st.children) do walk(child) end
        if st.scrollChild then walk(st.scrollChild) end
    end
    walk(rawget(c.env, "PocketEssentialsSettingsPanel"))
    check(buttons["Mark"], "no Mark button on the Debug log tab")
    check(buttons["Snapshot"], "no Snapshot button on the Debug log tab")
    c:click(buttons["Mark"])
    eq(lastChat(c), "Section 2 marked")
    c:click(buttons["Snapshot"])
    eq(lastChat(c), "Snapshot 2 saved to the debug log.")
    c:assertClean()
end)

test("0.16.4 snapshot: with the Debug log off nothing is written and chat says to switch it on", function()
    local c, PE = onClient()
    eq(PE.ControllerLayout:Snapshot(), false)
    eq(lastChat(c), "Switch the Debug log on first (Settings, Debug log).")
    eq(#logOf(c).lines, 0)
end)

test("0.16.4 snapshot: one block with the screen, the layout, every switch and every piece", function()
    local c, PE = onClient()
    PE:SetDebug(true)
    PE:MarkSection()
    eq(PE.ControllerLayout:Snapshot(), true)
    local lines = logTexts(c, "snapshot")
    eq(lines[1], "==== snapshot 1 ==== section 1")
    check(lines[#lines]:find("^==== snapshot 1 end ==== %d+ pieces, %d+ not found, %d+ overlaps?$"), "the end line: " .. lines[#lines])
    local W, H = c.UIParent:GetWidth(), c.UIParent:GetHeight()
    eq(lines[2], string.format("screen %dx%d, UI scale %.2f", math.floor(W + 0.5), math.floor(H + 0.5), c.UIParent:GetEffectiveScale()))
    eq(lines[3], 'Edit Mode layout "Pocket Essentials" (ours: yes)')
    local all = table.concat(lines, "\n")
    check(all:find("\nfeatures: [^\n]*ctrlLayout=on"), "the features line does not give the layout's switch")
    check(all:find("sellJunk=off", 1, true), "a feature that is off is not listed")
    for _, want in ipairs({ "panelSize=100", "ranged=1", "mainHand=1", "offHand=2", "hints=0", "mapButtons=0", "slim=0", "arrange=0" }) do
        check(all:find("\noptions: [^\n]*" .. want) or all:find("\noptions %(more%): [^\n]*" .. want), "no option " .. want)
    end
    -- Every line fits the log's 200 characters with its stamp and key.
    for _, l in ipairs(lines) do check(#l <= 170, "a snapshot line is too long: " .. l) end
    -- Our own panels: the main bar's two halves show at the inner spots, 134 by 98; the others are hidden.
    local dpad = pieceLine(lines, "main d-pad panel")
    check(dpad and dpad:find("| shown |", 1, true), "main d-pad panel: " .. tostring(dpad))
    local l, b, w, h, sc = numbers(dpad)
    about(l, W / 2 - 170 - 67, "main d-pad panel left")
    about(b, 50 - 49, "main d-pad panel bottom")
    eq({ w, h, sc }, { 134, 98, 1 })
    check(pieceLine(lines, "main face panel"):find("| shown |", 1, true), "main face panel is not shown")
    check(pieceLine(lines, "lt face panel"):find("| hidden |", 1, true), "lt face panel is not hidden")
    -- The game's frames: the map, the chat, a bar made see-through, a targeting picture, the PE button.
    for _, name in ipairs({ "map", "round map", "chat", "buffs", "debuffs", "quest tracker", "target", "target of target",
        "game bar main", "game bar LT", "game bar RT", "game bar LT+RT", "bar anchor bottom", "LB targeting picture",
        "RB targeting picture", "LB+LT button", "tap guard left", "tap guard right", "map's black disc", "PE button" }) do
        check(pieceLine(lines, name), "no line for " .. name)
    end
    check(pieceLine(lines, "game bar main"):find(" a=0.00", 1, true), "the faded bar's see-through is not given: " .. pieceLine(lines, "game bar main"))
    local lb = pieceLine(lines, "LB targeting picture")
    local ll, lbot = numbers(lb)
    about(ll, W / 2 - 84 - 60, "LB targeting picture left") -- the stand-in's picture is 60 wide, BOTTOMRIGHT at -84, 99
    about(lbot, 99, "LB targeting picture bottom")
    -- A frame this client does not have is said, not skipped.
    eq(pieceLine(lines, "hint box"), "piece: hint box | not found")
    -- A second one counts up.
    PE.ControllerLayout:Snapshot()
    check(logTexts(c, "snapshot")[#lines + 1] == "==== snapshot 2 ==== section 1", "the second snapshot's first line")
    c:assertClean()
end)

test("0.16.4 snapshot: overlapping visible pieces are named with the overlap in units and pixels; hidden and by-design ones are not", function()
    local c, PE = onClient()
    PE:SetDebug(true)
    -- The game's buffs put onto the chat: 100 by 40 units of the buffs' box inside the chat's.
    local chat, buffs = c.env.ChatFrame1, c.env.BuffFrame
    chat:ClearAllPoints()
    chat:SetSize(450, 170)
    chat:SetPoint("BOTTOMLEFT", c.UIParent, "BOTTOMLEFT", 17, 400)
    buffs:ClearAllPoints()
    buffs:SetSize(260, 80)
    buffs:SetPoint("BOTTOMLEFT", c.UIParent, "BOTTOMLEFT", 17 + 450 - 100, 400 + 170 - 40)
    -- The debuffs on the chat too, but hidden: listed, not an overlap.
    local debuffs = c.env.DebuffFrame
    debuffs:ClearAllPoints()
    debuffs:SetPoint("BOTTOMLEFT", c.UIParent, "BOTTOMLEFT", 20, 410)
    debuffs:Hide()
    PE.ControllerLayout:Snapshot()
    local lines = logTexts(c, "snapshot")
    local px = c.UIParent:GetEffectiveScale()
    local want = string.format("overlap: buffs + chat | 100.0 x 40.0 units (%d x %d px)", math.floor(100 * px + 0.5), math.floor(40 * px + 0.5))
    local found = false
    for _, l in ipairs(lines) do
        if l == want then found = true end
        if l:sub(1, 9) == "overlap: " then
            check(not l:find("debuffs", 1, true), "a hidden piece is in an overlap: " .. l)
            check(not l:find("tap guard", 1, true), "a tap guard is in an overlap: " .. l)
            check(not l:find("bar anchor", 1, true), "a bar anchor is in an overlap: " .. l)
            check(not l:find("game bar", 1, true), "a see-through bar is in an overlap: " .. l)
            check(not (l:find("round map", 1, true) and l:find("map's black disc", 1, true)), "the map and its own disc: " .. l)
        end
    end
    check(found, "no line " .. want .. " in:\n" .. table.concat(lines, "\n"))
    check(pieceLine(lines, "debuffs"):find("| hidden |", 1, true), "the hidden piece is not listed as hidden")
end)

test("0.16.4 snapshot: in a fight it waits for the end, and says so", function()
    local c, PE = onClient()
    PE:SetDebug(true)
    c:enterCombat()
    eq(PE.ControllerLayout:Snapshot(), false)
    eq(lastChat(c), "In a fight: the snapshot is saved when the fight is over.")
    eq(#logTexts(c, "snapshot"), 0)
    PE.ControllerLayout:Snapshot() -- a second tap in the same fight still makes one
    c:leaveCombat()
    c:advance(0.1)
    local lines = logTexts(c, "snapshot")
    eq(lines[1], "==== snapshot 1 ==== section 0")
    local starts = 0
    for _, l in ipairs(lines) do if l:find("^==== snapshot %d+ ==== section") then starts = starts + 1 end end
    eq(starts, 1)
    eq(lastChat(c), "Snapshot 1 saved to the debug log.")
    c:assertClean()
end)

test("0.16.4 snapshot: another part adds its pieces; a value the game hides is written <secret> and left out of the overlaps", function()
    local c, PE = onClient()
    PE:SetDebug(true)
    local hidden = 4321.5
    c.world.secrets[hidden] = true
    local function region(left)
        return { IsShown = function() return true end, IsVisible = function() return true end,
            GetLeft = function() return left end, GetBottom = function() return 10 end,
            GetWidth = function() return 2000 end, GetHeight = function() return 2000 end,
            GetEffectiveScale = function() return c.UIParent:GetEffectiveScale() end, GetAlpha = function() return 1 end }
    end
    PE.ControllerLayout:AddSnapshotSource(function(add)
        add("trial secret", region(hidden))
        add("trial big", region(0))
        add("trial missing", nil)
    end)
    -- A source that raises does not stop the snapshot.
    PE.ControllerLayout:AddSnapshotSource(function() error("a broken source") end)
    PE.ControllerLayout:Snapshot()
    local lines = logTexts(c, "snapshot")
    local secret = pieceLine(lines, "trial secret")
    check(secret and secret:find("l=<secret>", 1, true), "the hidden value is not written <secret>: " .. tostring(secret))
    eq(pieceLine(lines, "trial missing"), "piece: trial missing | not found")
    local big = 0
    for _, l in ipairs(lines) do
        if l:sub(1, 9) == "overlap: " then
            check(not l:find("trial secret", 1, true), "a piece with a hidden value is in an overlap: " .. l)
            if l:find("trial big", 1, true) then big = big + 1 end
        end
    end
    check(big > 0, "the added piece is not checked against the others")
    check(lines[#lines]:find("^==== snapshot 1 end ===="), "the snapshot did not finish: " .. lines[#lines])
end)

test("0.16.4 snapshot: with the layout off it still lists every piece, and makes no frame and no hook", function()
    local c, PE = layoutClient({}, 3)
    PE:SetDebug(true)
    local frames, hooks = #c:frames(), #c:callsTo("hooksecurefunc")
    eq(PE.ControllerLayout:Snapshot(), true)
    local lines = logTexts(c, "snapshot")
    eq(lines[3], 'Edit Mode layout "Gamepad" (ours: no)')
    check(pieceLine(lines, "chat"), "no line for the chat")
    eq(pieceLine(lines, "main d-pad panel"), "piece: main d-pad panel | not found")
    eq(#c:frames(), frames, "a frame was made")
    eq(#c:callsTo("hooksecurefunc"), hooks, "a hook was made")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.17.0: the slim bars' place in the plan, their switch, and how the layout starts and
-- stops them (spec 2026-11-24-0.17.0-slim-bars.md; the bars themselves: slimbars_test.lua)
---------------------------------------------------------------------------

-- 0.17.0's rectangles (arrangement 1, up to 0.19.0), kept as they were captured ...
local SLIM_RECTS_0_17 = {
    ["player bar"] = { -498, 141, -218, 169 },
    ["target bar"] = { 218, 141, 498, 169 },
    ["cast bar"] = { 218, 127, 498, 139 },
    ["pet bar"] = { -498, 172, -362, 189 },
    ["target of target bar"] = { 362, 172, 498, 189 },
    ["pet boxes room"] = { -498, 192, -218, 213 },
    ["target boxes room"] = { 218, 172, 358, 193 },
}
-- ... and 0.20.0's: each side 18 further out and 16 lower (Plan.BASE_2: the player bar -18, -16,
-- the target bar 18, -16; every rectangle of a side moves with its bar).
local SLIM_RECTS = {}
for name, r in pairs(SLIM_RECTS_0_17) do
    local dx = (name == "player bar" or name:find("^pet")) and -18 or 18
    SLIM_RECTS[name] = { r[1] + dx, r[2] - 16, r[3] + dx, r[4] - 16 }
end
-- The game's own pieces that are invisible while the slim bars show.
local GAME_FRAME_RECTS = { "player", "pet", "target", "target of target", "target auras", "target cast bar" }

test("0.17.0 plan: the seven slim rectangles, the same at every size, the two sides mirrored", function()
    local Plan = plan()
    eq(Plan.SlimRects(), SLIM_RECTS)
    local r = Plan.SlimRects()
    for _, pair in ipairs({ { "player bar", "target bar" }, { "pet bar", "target of target bar" } }) do
        local a, b = r[pair[1]], r[pair[2]]
        eq({ a[1], a[2], a[3], a[4] }, { -b[3], b[2], -b[1], b[4] }, pair[1] .. " mirrors " .. pair[2])
    end
    -- A fresh table each time.
    r["player bar"][1] = 0
    eq(Plan.SlimRects(), SLIM_RECTS)
    -- The design's sizes, in units: 264 by 26 px and 128 by 16 px on a 720 px screen.
    local px = 768 / 720
    check(math.abs(280 - 264 * px) < 2 and math.abs(28 - 26 * px) < 1, "the main bar is not the design's size")
    check(math.abs(136 - 128 * px) < 1 and math.abs(17 - 16 * px) < 1, "the small bar is not the design's size")
end)

test("0.17.0 plan: Slim bars is Off by default, and Off leaves the plan exactly as it was", function()
    local Plan = plan()
    eq(Plan.DEFAULTS.slim, 0)
    for _, size in ipairs(Plan.PANEL_SIZES) do
        local base = Plan.Rects({ panelSize = size })
        eq(Plan.Rects({ panelSize = size, slim = 0 }), base, size .. "%")
        eq(Plan.Rects({ panelSize = size, slim = 2 }), base, size .. "%: a value that is not 0 or 1")
        eq(Plan.Rects({ panelSize = size, slim = "yes" }), base, size .. "%: a value that is not a number")
        for name in pairs(SLIM_RECTS) do eq(base[name], nil, size .. "%: " .. name .. " while off") end
        for _, name in ipairs(GAME_FRAME_RECTS) do check(base[name], size .. "%: no " .. name .. " while off") end
        eq(Plan.Pieces({ panelSize = size, slim = 0 }), Plan.Pieces({ panelSize = size }), size .. "% pieces")
    end
    eq(Plan.TEMPLATE, 5, "the template number must not change: nobody's layout is rebuilt for this")
end)

test("0.17.0 plan: with Slim bars on no piece overlaps another, at every size and in every state", function()
    local Plan = plan()
    local W = 1365.33
    local SPOT_RECT = { innerLeft = "inner left diamond", outerLeft = "outer left diamond",
        innerRight = "inner right diamond", outerRight = "outer right diamond" }
    for _, size in ipairs(Plan.PANEL_SIZES) do
        for _, hints in ipairs({ 0, 1 }) do
            for _, mapButtons in ipairs({ 0, 1 }) do
                local what = "slim, " .. size .. "%, hints " .. hints .. ", map buttons " .. mapButtons
                local r = Plan.Rects({ panelSize = size, hints = hints, mapButtons = mapButtons, slim = 1 })
                for name, want in pairs(SLIM_RECTS) do eq(r[name], want, what .. ": " .. name) end
                -- The game's frames are invisible then: not pieces of the screen.
                for _, name in ipairs(GAME_FRAME_RECTS) do eq(r[name], nil, what .. ": " .. name) end
                -- The tooltip in the bottom right corner, taken 200 by 100.
                for i, want in ipairs({ W / 2 - 10 - 200, 10, W / 2 - 10, 110 }) do near(r.tooltip[i], want, what .. ": tooltip " .. i) end
                checkClear(r, what, bigSize(size))
                -- Each trigger state by name: what is drawn then is clear of every slim piece.
                for state, halves in pairs(Plan.FaceStates()) do
                    for _, h in ipairs(halves) do
                        local diamond = r[SPOT_RECT[h.spot]]
                        check(diamond, what .. ": no rectangle for " .. h.spot)
                        for name in pairs(SLIM_RECTS) do
                            check(not overlapArea(diamond, r[name]), what .. ", " .. state .. ": " .. h.spot .. " overlaps the " .. name)
                        end
                    end
                end
            end
        end
    end
    -- The tightest spots (0.20.0): the largest diamonds end 2.2 under the cast bar (both 16
    -- lower than until 0.19.0), the bars 116 out past the LB / RB pictures, the cast bar 1 over
    -- the tooltip's corner box, the room for the pet's boxes under the chat.
    local r = Plan.Rects({ panelSize = 120, slim = 1 })
    near(r["cast bar"][2] - r["outer right diamond"][4], 2.2, "cast bar over the diamonds at 120%")
    eq(r["target bar"][1] - r["RB targeting picture"][3], 116)
    eq(r["LB targeting picture"][1] - r["player bar"][3], 116)
    eq(r["cast bar"][2] - r.tooltip[4], 1)
    check(Plan.Rects({ slim = 1 })["pet boxes room"][4] < Plan.Rects({ slim = 1 }).chat[2], "the pet's boxes would reach the chat")
end)

test("0.17.0 plan: the tooltip's piece is in the corner with Slim bars on; no other piece changes", function()
    local Plan = plan()
    for _, size in ipairs(Plan.PANEL_SIZES) do
        local on, off = Plan.Pieces({ panelSize = size, slim = 1 }), Plan.Pieces({ panelSize = size })
        eq(#on, #off)
        for i, p in ipairs(on) do
            if p.system == "HudTooltip" then
                eq(p.anchor, { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", x = -10, y = 10 }, size .. "%")
            else
                eq(p, off[i], size .. "% " .. p.system)
            end
        end
    end
end)

test("0.17.0 switch: the row is Off by default; a change rewrites only the tooltip, asks for the reload and says once that it counts from then", function()
    local c, PE = onClient()
    local row = optRow(PE, "slim")
    check(row ~= nil, "no Slim bars row")
    eq(row.label, "Slim bars")
    eq(choicesOf(row), { { 0, "Off" }, { 1, "On" } })
    eq(opts(PE).slim, 0)
    for _, e in ipairs(ours(c).systems) do if e.anchorInfo then e.anchorInfo.offsetX = 222 end end
    choose(c, PE, "slim", 1)
    local rewritten = {}
    for _, e in ipairs(ours(c).systems) do
        if e.anchorInfo and e.anchorInfo.offsetX ~= 222 then rewritten[e.system] = true end
    end
    eq(rewritten, { [SYS.HudTooltip] = true })
    eq(systemEntry(ours(c), SYS.HudTooltip).anchorInfo,
        { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", offsetX = -10, offsetY = 10 })
    eq(reloadReason(PE), RELOAD)
    -- Off again: the tooltip goes back over the target of target.
    choose(c, PE, "slim", 0)
    eq(systemEntry(ours(c), SYS.HudTooltip).anchorInfo.offsetY, 236)
    local said = 0
    for _, line in ipairs(T.chatLines(c)) do
        if line == "Slim bars count from the next reload." then said = said + 1 end
    end
    eq(said, 1)
    c:assertClean()
end)

test("0.17.0 switch: a change in a fight waits for the fight to end", function()
    local c, PE = onClient()
    c:enterCombat()
    choose(c, PE, "slim", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "the layout was written in a fight")
    eq(systemEntry(ours(c), SYS.HudTooltip).anchorInfo.offsetY, 236)
    eq(statusText(PE), "Updating the layout after this fight.")
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 2)
    eq(systemEntry(ours(c), SYS.HudTooltip).anchorInfo.offsetY, 10)
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("0.17.0 switch: refused while Edit Mode is open, and put back", function()
    local c, PE = onClient()
    c.world.editMode = true
    choose(c, PE, "slim", 1)
    eq(opts(PE).slim, 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(reloadReason(PE), nil)
    c:assertClean()
end)

-- A stand-in for PE.SlimBars that records each call (as faceStub does for the spell pictures).
local function slimStub(c, PE)
    local s = { calls = {}, reason = nil }
    function s:Start()
        s.calls[#s.calls + 1] = { "Start", combat = c.world.inCombat }
        if s.startFails then error("slim start failed") end
        if s.refuse then return false, s.refuse end
        return true
    end
    function s:Stop()
        s.calls[#s.calls + 1] = { "Stop", combat = c.world.inCombat }
        if s.stopFails then error("slim stop failed") end
    end
    function s:Status() return s.reason end
    PE.SlimBars = s
    return s
end

test("0.17.0 layout: with the switch Off the slim bars' file is never called", function()
    local c, PE = layoutClient({}, 3)
    local slim = slimStub(c, PE)
    switchOn(c, PE)
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(0.1)
    switchOff(c, PE)
    eq(#slim.calls, 0)
    -- Switching the row On counts from the next reload: still nothing this session.
    local c2, PE2 = layoutClient({}, 3)
    local slim2 = slimStub(c2, PE2)
    switchOn(c2, PE2)
    choose(c2, PE2, "slim", 1)
    c2:fire("PLAYER_ENTERING_WORLD")
    c2:advance(0.1)
    eq(#slim2.calls, 0, "started without a reload")
end)

test("0.17.0 layout: with the switch On the bars start when the layout is placed, out of a fight, and stop when it goes", function()
    local c, PE = layoutClient({}, 3)
    local slim = slimStub(c, PE)
    opts(PE).slim = 1
    switchOn(c, PE)
    check(count(slim, "Start") >= 1, "not started")
    eq(count(slim, "Stop"), 0)
    for _, call in ipairs(slim.calls) do check(not call.combat, "called in a fight") end
    -- Switching the row Off counts from the next reload: the bars stay this session.
    choose(c, PE, "slim", 0)
    eq(count(slim, "Stop"), 0, "stopped without a reload")
    opts(PE).slim = 1
    -- Another layout picked: stopped. Ours again: started.
    local starts = count(slim, "Start")
    c.world.layouts.activeLayout = 3
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(slim.calls[#slim.calls][1], "Stop")
    c.world.layouts.activeLayout = 4
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(slim.calls[#slim.calls][1], "Start")
    check(count(slim, "Start") > starts, "not started again")
    -- The layout switched off: stopped.
    switchOff(c, PE)
    eq(slim.calls[#slim.calls][1], "Stop")
    c:assertClean()
end)

test("0.17.0 layout: the layout going off in a fight stops the slim bars only when the fight is over", function()
    local c, PE = layoutClient({}, 3)
    local slim = slimStub(c, PE)
    opts(PE).slim = 1
    switchOn(c, PE)
    c:enterCombat()
    switchOff(c, PE)
    eq(count(slim, "Stop"), 0, "stopped in a fight")
    c:leaveCombat()
    c:advance(0.1)
    check(count(slim, "Stop") >= 1, "not stopped after the fight")
    for _, call in ipairs(slim.calls) do check(not call.combat, "called in a fight") end
    -- Switched on in a fight: nothing until it ends.
    local c2, PE2 = layoutClient({}, 3)
    local slim2 = slimStub(c2, PE2)
    opts(PE2).slim = 1
    c2:enterCombat()
    switchOn(c2, PE2)
    eq(#slim2.calls, 0)
    c2:leaveCombat()
    c2:advance(0.1)
    check(count(slim2, "Start") >= 1, "not started after the fight")
end)

test("0.17.0 layout: a start that refuses or fails is logged and the layout carries on; the card says why the bars are off", function()
    local c, PE = layoutClient({}, 3)
    PE:SetDebug(true)
    local slim = slimStub(c, PE)
    slim.refuse = "the game's player frame was not found"
    opts(PE).slim = 1
    switchOn(c, PE)
    local found = false
    for _, l in ipairs(logTexts(c, "ctrlLayout")) do
        if l == "slim bars not shown: the game's player frame was not found" then found = true end
    end
    check(found, "the refusal is not in the debug log")
    check(barCalls(c, "SetScale") > 0, "the bars were not placed")
    slim.reason = "they hit an error"
    check(statusText(PE):find("Pocket Essentials' slim bars are off: they hit an error.", 1, true), "the card: " .. tostring(statusText(PE)))
    slim.reason = nil
    eq(statusText(PE), USING)
    -- A start that raises: one error for the feature, the layout still placed.
    local c2, PE2 = layoutClient({}, 3)
    local slim2 = slimStub(c2, PE2)
    slim2.startFails = true
    opts(PE2).slim = 1
    switchOn(c2, PE2)
    check(barCalls(c2, "SetScale") > 0, "the bars were not placed")
    check(#PE2.errors >= 1, "the failure was not logged")
end)

test("0.17.0 layout: a missing slim bars file changes nothing", function()
    local c, PE = layoutClient({}, 3)
    PE.SlimBars = nil
    opts(PE).slim = 1
    switchOn(c, PE)
    switchOff(c, PE)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.19.0: the square map (spec 2026-11-25-0.19.0-square-map.md, "The switch", "Size and
-- spot", "Tests"): the plan's numbers and the "Map look" row. What is drawn on the map is in
-- maplook_test.lua.
---------------------------------------------------------------------------

-- Plan.Rects() as 0.18.0 gives it (printed from that code with %.17g), for the rule that
-- Round changes nothing.
local RECTS_0_18 = {
    ["LB targeting picture"] = { -214, 155, -178, 187 },
    ["LB+LT button"] = { -157, 169, -119, 207 },
    ["LB+LT prompt"] = { -174, 146, -102, 170 },
    ["MainHand timer"] = { -81.200000000000003, 194, 89.200000000000003, 206 },
    ["OffHand timer"] = { -81.200000000000003, 208, 89.200000000000003, 220 },
    ["RB targeting picture"] = { 178, 155, 214, 187 },
    ["RB+RT button"] = { 119, 169, 157, 207 },
    ["RB+RT prompt"] = { 102, 146, 174, 170 },
    ["Ranged timer"] = { -81.200000000000003, 222, 89.200000000000003, 234 },
    ["XP bars"] = { -298, 732, 298, 766 },
    ["buffs and debuffs"] = { -47.335000000000036, 640, 407.66499999999996, 728 },
    ["chat"] = { -665.66499999999996, 245, -215.66499999999996, 415 },
    ["inner left diamond"] = { -237, 17, -103, 115 },
    ["inner right diamond"] = { 103, 17, 237, 115 },
    ["map"] = { -65.299999999999997, 49.25, 73.299999999999997, 187.84999999999999 },
    ["outer left diamond"] = { -383, 17, -249, 115 },
    ["outer right diamond"] = { 249, 17, 383, 115 },
    ["pet"] = { -515, 181, -395, 230 },
    ["player"] = { -627, 56, -395, 156 },
    ["quest tracker"] = { 417.66499999999996, 363, 677.66499999999996, 763 },
    ["round button"] = { -672.66499999999996, 162, -595.86500000000001, 238.80000000000001 },
    ["target"] = { 395, 56, 627, 156 },
    ["target auras"] = { 420, 156, 542, 178.5 },
    ["target cast bar"] = { 518, 0, 668, 10 },
    ["target of target"] = { 395, 181, 515, 230 },
    ["title strip"] = { -83, 8, 69, 31 },
    ["tooltip"] = { 472.66499999999996, 236, 672.66499999999996, 336 },
}

-- The offsets saved on the device on 2026-11-25 (its debug log's "arrange: offset:" lines), as
-- 0.18.0 and 0.19.0 saved them: counted from arrangement 1.
local function arranged_0_19()
    return {
        offsets = { map = { x = 0, y = -2 }, ["buffs and debuffs"] = { x = 0, y = 4 } },
        charOffsets = {
            ["inner left diamond"] = { x = 0, y = -16 }, ["inner right diamond"] = { x = 0, y = -16 },
            ["outer left diamond"] = { x = 0, y = -16 }, ["outer right diamond"] = { x = 0, y = -16 },
            ["LB targeting picture"] = { x = 94, y = -56 }, ["RB targeting picture"] = { x = -94, y = -56 },
            ["player bar"] = { x = -18, y = -16 }, ["target bar"] = { x = 18, y = -16 },
        } }
end

-- That arrangement as the plan takes a session's offsets in 0.20.0, where all of it but the
-- map's 2 down is the built-in arrangement (Plan.BASE_2): the offsets carried over.
local function arranged(extra)
    local v = { arrange = 1, offsets = { map = { x = 0, y = -2 } }, charOffsets = {} }
    for k, x in pairs(extra or {}) do v[k] = x end
    return v
end

-- The overlapping pairs of a plan, as "a|b" strings in order.
local function pairsOf(Plan, v)
    local out = {}
    for _, o in ipairs(Plan.Overlaps(Plan.Rects(v))) do out[#out + 1] = o.a .. "|" .. o.b end
    return out
end

test("0.19.0: the option is Round by default and reads only 0 and 1", function()
    local Plan = plan()
    eq(Plan.DEFAULTS.mapLook, 0)
    eq(Plan.MapLook(nil), 0)
    eq(Plan.MapLook({}), 0)
    eq(Plan.MapLook({ mapLook = 0 }), 0)
    eq(Plan.MapLook({ mapLook = 1 }), 1)
    for _, bad in ipairs({ 2, -1, "1", true, 0.5 }) do eq(Plan.MapLook({ mapLook = bad }), 0, "mapLook " .. tostring(bad)) end
    eq(Plan.MapLook(100), 0, "a Spell panel size")
    -- A saved 2 is not kept as a third look.
    eq(Plan.Pieces({ mapLook = 2 }), Plan.Pieces({}))
    eq(Plan.MAP_SQUARE.size, 100)
    eq(Plan.MAP_SQUARE.edge, 1)
    eq(Plan.MAP_SQUARE.bottom, 4)
end)

-- 0.20.0: each rectangle 0.18.0 and 0.19.0 gave (RECTS_0_18, captured from 0.18.0), moved by
-- the built-in amount of the piece it belongs to; a rectangle of no such piece is unchanged.
local function rects_0_20(Plan)
    local out = {}
    for name, r in pairs(RECTS_0_18) do out[name] = { r[1], r[2], r[3], r[4] } end
    for _, def in ipairs(Plan.ARRANGE) do
        local b = Plan.BASE_2[def.key]
        if b then
            for _, name in ipairs(def.rects) do
                local q = out[name]
                if q then q[1], q[2], q[3], q[4] = q[1] + b[1], q[2] + b[2], q[3] + b[1], q[4] + b[2] end
            end
        end
    end
    return out
end

test("0.19.0: Round gives 0.18.0's rectangles, each moved by its piece's built-in amount (0.20.0), with the key 0 or absent", function()
    local Plan = plan()
    local WANT = rects_0_20(Plan)
    -- Seven of the 27 moved: the four panels, the two targeting pictures, the buffs and debuffs.
    local movedNames = {}
    for name, r in pairs(RECTS_0_18) do
        if r[1] ~= WANT[name][1] or r[2] ~= WANT[name][2] then movedNames[#movedNames + 1] = name end
    end
    table.sort(movedNames)
    eq(movedNames, { "LB targeting picture", "RB targeting picture", "buffs and debuffs", "inner left diamond", "inner right diamond",
        "outer left diamond", "outer right diamond" })
    for what, r in pairs({ ["no options"] = Plan.Rects(), ["mapLook 0"] = Plan.Rects({ mapLook = 0 }), ["a size"] = Plan.Rects(100) }) do
        local n = 0
        for name, want in pairs(WANT) do
            n = n + 1
            check(r[name], what .. ": no rectangle " .. name)
            for i = 1, 4 do near(r[name][i], want[i], what .. ": " .. name .. " " .. i) end
        end
        for name in pairs(r) do check(RECTS_0_18[name], what .. ": a rectangle 0.18.0 did not have: " .. name) end
        eq(n, 27)
    end
    eq(Plan.Rects({ mapLook = 0 }), Plan.Rects())
    eq(Plan.Rects({ mapLook = 0, slim = 1, panelSize = 120, hints = 1, mapButtons = 1 }),
        Plan.Rects({ slim = 1, panelSize = 120, hints = 1, mapButtons = 1 }))
    eq(Plan.Pieces({ mapLook = 0 }), Plan.Pieces({}))
    eq(Plan.Shoulders({ mapLook = 0 }), { left = { "BOTTOMRIGHT", -84, 99 }, right = { "BOTTOMLEFT", 84, 99 } })
    eq(Plan.MapBox({ mapLook = 0 }), Plan.Rects().map)
    eq(Plan.MapBox(), Plan.Rects().map)
end)

test("0.19.0: Square gives the edge box -100..100 by 4..204 and no title strip", function()
    local Plan = plan()
    local r = Plan.Rects({ mapLook = 1 })
    for i, want in ipairs({ -100, 4, 100, 204 }) do
        check(math.abs(r.map[i] - want) < 0.01, "map " .. i .. ": expected " .. want .. ", got " .. tostring(r.map[i]))
        check(math.abs(Plan.MapBox({ mapLook = 1 })[i] - want) < 0.01, "MapBox " .. i)
    end
    eq(r["title strip"], nil)
    eq(Plan.Rects({ mapLook = 1, mapButtons = 1 })["title strip"], nil, "with the map buttons asked for")
    -- The Arrange piece "map" is then the map alone.
    local listed = {}
    for _, name in ipairs(Plan.ARRANGE_BY.map.rects) do if r[name] then listed[#listed + 1] = name end end
    eq(listed, { "map" })
    -- A saved offset moves the edge box like any Edit Mode piece.
    local moved = Plan.Rects({ mapLook = 1, arrange = 1, offsets = { map = { x = 6, y = 10 } } }).map
    for i, want in ipairs({ -94, 14, 106, 214 }) do check(math.abs(moved[i] - want) < 0.01, "moved map " .. i) end
end)

test("0.19.0: Square lifts the timers 14 and moves the targeting pictures 20 out; nothing else moves", function()
    local Plan = plan()
    for _, base in ipairs({ {}, { slim = 1 }, { panelSize = 120, hints = 1 }, arranged({ slim = 1 }) }) do
        local round = Plan.Rects(with(base))
        local sq = with(base)
        sq.mapLook = 1
        local square = Plan.Rects(sq)
        local MOVED = { map = true, ["title strip"] = true }
        for _, name in ipairs({ "MainHand timer", "OffHand timer", "Ranged timer" }) do
            MOVED[name] = true
            eq(square[name], { round[name][1], round[name][2] + 14, round[name][3], round[name][4] + 14 }, name)
        end
        local l, r = "LB targeting picture", "RB targeting picture"
        MOVED[l], MOVED[r] = true, true
        eq(square[l], { round[l][1] - 20, round[l][2], round[l][3] - 20, round[l][4] }, l)
        eq(square[r], { round[r][1] + 20, round[r][2], round[r][3] + 20, round[r][4] }, r)
        for name, q in pairs(round) do
            if not MOVED[name] then eq(square[name], q, name .. " moved with the square map") end
        end
        for name in pairs(square) do check(round[name], "a new rectangle with the square map: " .. name) end
    end
    -- The lowest timer sits 4 over the edge box.
    local r = Plan.Rects({ mapLook = 1 })
    eq(r["MainHand timer"][2] - r.map[4], 4)
    -- (0.20.0: from the built-in -84 / 84, 99: 4 short of the square's edge box at 100.)
    eq(Plan.Shoulders({ mapLook = 1 }), { left = { "BOTTOMRIGHT", -104, 99 }, right = { "BOTTOMLEFT", 104, 99 } })
end)

-- 0.20.0: the built-in arrangement fits up to 100%; at 110% and 120% the targeting pictures meet
-- the larger inner panels, with the round map as with the square one (see bigSize).
local BIG_PAIRS = { "LB targeting picture|inner left diamond", "RB targeting picture|inner right diamond" }

test("0.19.0: Square has no overlap with nothing moved, up to 100%; no size brings a panel to the map", function()
    local Plan = plan()
    eq(Plan.SQUARE_TIGHT_SIZES, {}, "no size brings a spell panel to the square map")
    for _, size in ipairs(Plan.PANEL_SIZES) do
        for _, hints in ipairs({ 0, 1 }) do
            local o = { mapLook = 1, panelSize = size, hints = hints }
            eq(pairsOf(Plan, o), size <= 100 and {} or BIG_PAIRS, size .. "%, hints " .. hints)
            -- The inner panels stay 3 clear of the edge box.
            local r = Plan.Rects(o)
            near(r.map[1] - r["inner left diamond"][3], 3, size .. "%: left panel to the map")
            near(r["inner right diamond"][1] - r.map[3], 3, size .. "%: right panel to the map")
        end
    end
end)

-- 0.19.0 had a named exception here: Square with Slim bars On and nothing moved overlapped at
-- the targeting pictures (three pairs), because their 20 outwards was made for pictures moved
-- in beside the map. 0.20.0 builds that move in, so the exception is gone.
test("0.20.0: Square and Round with Slim bars and nothing moved have no overlap at 80%, 90% and 100%", function()
    local Plan = plan()
    for _, size in ipairs(Plan.PANEL_SIZES) do
        for look = 0, 1 do
            for slim = 0, 1 do
                eq(pairsOf(Plan, { mapLook = look, slim = slim, panelSize = size }), size <= 100 and {} or BIG_PAIRS,
                    size .. "% look " .. look .. " slim " .. slim)
            end
        end
    end
    -- The nearest points at 100% with the square map and the slim bars.
    local r = Plan.Rects({ mapLook = 1, slim = 1 })
    for i, want in ipairs({ -100, 4, 100, 204 }) do check(math.abs(r.map[i] - want) < 0.01, "map " .. i) end
    near(r.map[1] - r["LB targeting picture"][3], 4, "LB picture to the map")
    near(r["RB targeting picture"][1] - r.map[3], 4, "RB picture to the map")
    near(r["RB+RT prompt"][1] - r.map[3], 2, "prompt to the map")
    near(r["inner right diamond"][1] - r.map[3], 3, "inner panel to the map")
    near(r["LB targeting picture"][1] - r["player bar"][3], 96, "player bar to the LB picture")
    -- How much at the two largest sizes: 36 wide with the square map (the picture is 20 further
    -- out, wholly over the panel), 17 with the round one; 4.9 and 9.8 high.
    for _, case in ipairs({ { 1, 110, 36, 4.9 }, { 1, 120, 36, 9.8 }, { 0, 110, 17, 4.9 }, { 0, 120, 17, 9.8 } }) do
        local hit = Plan.Overlaps(Plan.Rects({ mapLook = case[1], slim = 1, panelSize = case[2] }))[1]
        near(hit.w, case[3], "look " .. case[1] .. " " .. case[2] .. "% width")
        near(hit.h, case[4], "look " .. case[1] .. " " .. case[2] .. "% height")
    end
end)

test("0.19.0: Square has no overlap with the arrangement of 2026-11-25, as 0.20.0 carries it over", function()
    local Plan = plan()
    for _, size in ipairs({ 80, 90, 100 }) do
        eq(pairsOf(Plan, arranged({ mapLook = 1, slim = 1, panelSize = size })), {}, size .. "%")
    end
    -- The nearest points at 100%, as the spec lists them.
    local r = Plan.Rects(arranged({ mapLook = 1, slim = 1 }))
    for i, want in ipairs({ -100, 2, 100, 202 }) do check(math.abs(r.map[i] - want) < 0.01, "map " .. i) end
    near(r.map[1] - r["LB targeting picture"][3], 4, "LB picture to the map")
    near(r["RB targeting picture"][1] - r.map[3], 4, "RB picture to the map")
    near(r["RB+RT prompt"][1] - r.map[3], 2, "prompt to the map")
    near(r["inner right diamond"][1] - r.map[3], 3, "inner panel to the map")
    -- That arrangement was made at 100%. At 110% and 120% its targeting pictures meet the
    -- larger inner panels, with the round map as with the square one: not the square's doing.
    for _, size in ipairs({ 110, 120 }) do
        eq(pairsOf(Plan, arranged({ mapLook = 1, slim = 1, panelSize = size })), BIG_PAIRS, size .. "% square")
        eq(pairsOf(Plan, arranged({ mapLook = 0, slim = 1, panelSize = size })), BIG_PAIRS, size .. "% round")
    end
end)

test("0.19.0: the layout written for Square holds Size 5; for Round or no key, Size 2", function()
    local Plan = plan()
    local e = fakeEnums()
    local function mapOf(o)
        local layout = Plan.Build(baseLayout(e), o, e)
        local entry = systemEntry(layout, e.system.Minimap)
        return entry, settingValue(entry, e.setting.Minimap.Size), settingValue(entry, e.setting.Minimap.HeaderUnderneath)
    end
    local entry, size, under = mapOf({ mapLook = 1 })
    eq({ size, under }, { 5, 1 })
    eq(entry.anchorInfo, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = -10, offsetY = 0 })
    for what, o in pairs({ round = { mapLook = 0 }, ["no key"] = {}, ["a bad value"] = { mapLook = "square" } }) do
        local entry2, size2, under2 = mapOf(o)
        eq({ size2, under2 }, { 2, 1 }, what)
        eq(entry2.anchorInfo, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = -6, offsetY = 0 }, what)
    end
    -- The pieces: the map at -10, 0 (the edge box's middle on the screen's) and the timers 14 up.
    local list = Plan.Pieces({ mapLook = 1 })
    eq(piece(list, "Minimap").settings, { Size = 5, HeaderUnderneath = 1 })
    eq({ piece(list, "SwingTimer", "MainHand").anchor.y, piece(list, "SwingTimer", "OffHand").anchor.y,
        piece(list, "SwingTimer", "Ranged").anchor.y }, { 208, 222, 236 })
    eq(piece(list, "SwingTimer", "MainHand").anchor.x, piece(Plan.Pieces({}), "SwingTimer", "MainHand").anchor.x)
    -- Every other piece is the round plan's.
    local round = Plan.Pieces({})
    for i, p in ipairs(list) do
        if p.system ~= "Minimap" and p.system ~= "SwingTimer" then eq(p, round[i], "piece " .. i .. " (" .. p.system .. ")") end
    end
end)

test("0.19.0: the Map look row, Round and Square, bigger", function()
    local _, PE = layoutClient({}, 3)
    local row = optRow(PE, "mapLook")
    check(row ~= nil, "no Map look row")
    eq(row.label, "Map look")
    eq(choicesOf(row), { { 0, "Round" }, { 1, "Square, bigger" } })
    eq(opts(PE).mapLook, 0)
end)

test("0.19.0: Square rewrites the map and the timers and asks for the reload; Round puts them back", function()
    local c, PE = onClient()
    local function mapEntry() return systemEntry(ours(c), SYS.Minimap) end
    local function timerY(index) return systemEntry(ours(c), SYS.SwingTimer, SWING[index]).anchorInfo.offsetY end
    local SIZE = c.env.Enum.EditModeMinimapSetting.Size
    eq(settingValue(mapEntry(), SIZE), 2)
    -- Every entry moved by hand in Edit Mode; only the map and the timers lose that.
    for _, e in ipairs(ours(c).systems) do if e.anchorInfo then e.anchorInfo.offsetX = 222 end end
    choose(c, PE, "mapLook", 1)
    local rewritten = {}
    for _, e in ipairs(ours(c).systems) do
        if e.anchorInfo and e.anchorInfo.offsetX ~= 222 then rewritten[e.system] = true end
    end
    eq(rewritten, { [SYS.Minimap] = true, [SYS.SwingTimer] = true })
    eq(settingValue(mapEntry(), SIZE), 5)
    eq({ mapEntry().anchorInfo.offsetX, mapEntry().anchorInfo.offsetY }, { -10, 0 })
    eq({ timerY("MainHand"), timerY("OffHand"), timerY("Ranged") }, { 208, 222, 236 })
    eq(reloadReason(PE), RELOAD)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 2)
    PE:GetModule("ctrlLayout"):CancelReload()
    choose(c, PE, "mapLook", 0)
    eq(settingValue(mapEntry(), SIZE), 2)
    eq({ mapEntry().anchorInfo.offsetX, mapEntry().anchorInfo.offsetY }, { -6, 0 })
    eq({ timerY("MainHand"), timerY("OffHand"), timerY("Ranged") }, { 194, 208, 222 })
    eq(reloadReason(PE), RELOAD)
    c:assertClean()
end)

test("0.19.0: a Map look change in a fight is written when the fight ends; with Edit Mode open it is refused", function()
    local c, PE = onClient()
    c:enterCombat()
    choose(c, PE, "mapLook", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "written in a fight")
    eq(reloadReason(PE), nil)
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 2)
    eq(settingValue(systemEntry(ours(c), SYS.Minimap), c.env.Enum.EditModeMinimapSetting.Size), 5)
    eq(reloadReason(PE), RELOAD)
    -- Edit Mode open: the row goes back and nothing is written.
    local c2, PE2 = onClient()
    c2.world.editMode = true
    choose(c2, PE2, "mapLook", 1)
    eq(opts(PE2).mapLook, 0)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(statusText(PE2), "Close Edit Mode first.")
end)

-- Review focus: a saved file from 0.18.0 has no mapLook key.
test("0.19.0: a saved layout from 0.18.0 without the key is Round: nothing rewritten, no reload asked for", function()
    local c, PE = onClient()
    local file = deepCopy(db(c))
    local char = deepCopy(charDB(c))
    local list, active = deepCopy(c.world.layouts.layouts), c.world.layouts.activeLayout
    file.options.ctrlLayout.mapLook = nil -- as 0.18.0 saved it
    local c2, PE2 = T.new({ gamepadUI = true, saved = file, savedChar = char, setup = function(c)
        c.world.layouts = { layouts = list, activeLayout = active }
    end })
    local Plan = PE2.LayoutPlan
    eq(Plan.MapLook(opts(PE2)), 0)
    eq(layoutCalls(c2), 0, "the layout was written at login")
    eq(reloadReason(PE2), nil)
    eq(statusText(PE2), USING)
    eq(settingValue(systemEntry(ours(c2), SYS.Minimap), c2.env.Enum.EditModeMinimapSetting.Size), 2)
    eq(Plan.Rects(PE2:GetModule("ctrlLayout"):View()).map, Plan.Rects().map)
    c2:assertClean()
end)

test("0.19.0: with Square the Map buttons row reads Round map only and the buttons stay hidden", function()
    local c, PE = onClient()
    local row = optRow(PE, "mapButtons")
    local m = PE:GetModule("ctrlLayout")
    eq(row.value(m), nil, "the note with the round map")
    choose(c, PE, "mapLook", 1)
    eq(row.value(m), "Round map only")
    allShown(mapButtons(c), false, "Square")
    choose(c, PE, "mapButtons", 1)
    allShown(mapButtons(c), false, "Square, Map buttons tapped to Shown")
    -- Back to Round: the remembered choice counts again.
    choose(c, PE, "mapLook", 0)
    eq(row.value(m), nil)
    allShown(mapButtons(c), true, "Round again, Shown")
    c:assertClean()
end)

test("0.19.0: the targeting pictures follow the Map look at once, and the session's view carries it", function()
    local c, PE = onClient()
    local Plan = PE.LayoutPlan
    local m = PE:GetModule("ctrlLayout")
    local function leftX() return (select(4, (extras(c)):GetPoint(1))) end
    -- (0.20.0: from the built-in -84, in beside the map; until 0.19.0 from -178.)
    eq(leftX(), -84)
    eq(m:View().mapLook, 0)
    choose(c, PE, "mapLook", 1)
    eq(m:View().mapLook, 1)
    eq(leftX(), -104)
    eq(Plan.Shoulders().left[2], -104, "the session's look for a caller with no options")
    choose(c, PE, "mapLook", 0)
    eq(leftX(), -84)
    eq(Plan.Shoulders().left[2], -84)
end)

-- 0.19.0 said "With the square map 3 pairs of pieces overlap" for Square with Slim bars On and
-- nothing moved. 0.20.0's built-in arrangement has no overlap there, so the line is gone; it
-- is only shown when the check really finds a pair (the two largest Spell panel sizes).
test("0.20.0: the status line names overlapping pieces only when the check finds a pair", function()
    local LINE_SQUARE = "With the square map 2 pairs of pieces overlap. Arrange the screen shows which, and moves them."
    local LINE_ROUND = "2 pairs of pieces overlap. Arrange the screen shows which, and moves them."
    local c, PE = onClient()
    eq(statusText(PE), USING)
    choose(c, PE, "mapLook", 1)
    PE:GetModule("ctrlLayout"):CancelReload()
    eq(statusText(PE), USING, "Square with the game's frames: nothing overlaps")
    -- A login with these saved files changed: slim, the Spell panel size, the look.
    local function again(change)
        local file, char = deepCopy(db(c)), deepCopy(charDB(c))
        local list, active = deepCopy(c.world.layouts.layouts), c.world.layouts.activeLayout
        for k, v in pairs(change) do file.options.ctrlLayout[k] = v end
        local c2, PE2 = T.new({ gamepadUI = true, saved = file, savedChar = char, setup = function(c)
            c:addUnitFrames()
            c.world.layouts = { layouts = list, activeLayout = active }
        end })
        return statusText(PE2)
    end
    -- Square with the slim bars on and nothing moved: 0.19.0's three pairs are gone.
    eq(again({ slim = 1 }), USING)
    eq(again({ slim = 1, mapLook = 0 }), USING)
    for _, size in ipairs({ 80, 90, 100 }) do
        eq(again({ slim = 1, panelSize = size }), USING, size .. "% square")
        eq(again({ slim = 1, panelSize = size, mapLook = 0 }), USING, size .. "% round")
    end
    -- The two largest sizes: said, with either map.
    for _, size in ipairs({ 110, 120 }) do
        check(again({ slim = 1, panelSize = size }):find(LINE_SQUARE, 1, true), size .. "% square: " .. again({ slim = 1, panelSize = size }))
        local round = again({ panelSize = size, mapLook = 0 })
        check(round:find(LINE_ROUND, 1, true) and not round:find("With the square map", 1, true), size .. "% round: " .. round)
    end
end)

---------------------------------------------------------------------------
-- 0.20.0: the arrangement of the first device sitting is the built-in one (spec
-- 2026-11-25-0.20.0-after-first-sitting.md, 2). The plan's half; what is carried over from a
-- saved file is in arrange_test.lua.
---------------------------------------------------------------------------

test("0.20.0 arrangement: the table of amounts is the spec's, the map is not in it, and every key is a piece", function()
    local Plan = plan()
    eq(Plan.BASE_2, {
        ["inner left diamond"] = { 0, -16 }, ["inner right diamond"] = { 0, -16 },
        ["outer left diamond"] = { 0, -16 }, ["outer right diamond"] = { 0, -16 },
        ["LB targeting picture"] = { 94, -56 }, ["RB targeting picture"] = { -94, -56 },
        ["player bar"] = { -18, -16 }, ["target bar"] = { 18, -16 },
        ["buffs and debuffs"] = { 0, 4 },
    })
    eq(Plan.ARRANGEMENT, 2)
    eq(Plan.BASE_2.map, nil, "the map's 0, -2 is under the screen's edge: not built in")
    for key, b in pairs(Plan.BASE_2) do
        check(Plan.ARRANGE_BY[key], key .. " is no piece")
        eq({ Plan.Base(key) }, b, key)
    end
    for _, def in ipairs(Plan.ARRANGE) do
        if not Plan.BASE_2[def.key] then eq({ Plan.Base(def.key) }, { 0, 0 }, def.key) end
    end
    eq({ Plan.Base("no such piece") }, { 0, 0 })
    eq({ Plan.Base(nil) }, { 0, 0 })
    -- Moved is the amount plus the saved offset; Offset the saved offset alone.
    local v = { arrange = 1, offsets = { ["buffs and debuffs"] = { x = 3, y = 1 } }, charOffsets = { ["player bar"] = { x = -10, y = 0 } } }
    eq({ Plan.Offset(v, "player bar") }, { -10, 0 })
    eq({ Plan.Moved(v, "player bar") }, { -28, -16 })
    eq({ Plan.Offset(v, "buffs and debuffs") }, { 3, 1 })
    eq({ Plan.Moved(v, "buffs and debuffs") }, { 3, 5 })
    eq({ Plan.Moved(v, "target bar") }, { 18, -16 })
    eq({ Plan.Moved(nil, "target bar") }, { 18, -16 }, "no session: the built-in amount alone")
    eq({ Plan.Moved(100, "LB targeting picture") }, { 94, -56 })
    eq({ Plan.Moved({ arrange = 0, charOffsets = { ["target bar"] = { x = 5, y = 5 } } }, "target bar") }, { 18, -16 })
    eq(Plan.TEMPLATE, 5, "the template number must not change: nobody's layout is rebuilt for this")
end)

test("0.20.0 arrangement: with no offsets every rectangle is 0.19.0's with that piece's saved offset, at 100%", function()
    local Plan = plan()
    -- The game's frames: 0.18.0's captured rectangles (0.19.0 Round is the same) plus the amounts.
    local want = rects_0_20(Plan)
    local r = Plan.Rects({})
    for name, q in pairs(want) do for i = 1, 4 do near(r[name][i], q[i], name .. " " .. i) end end
    -- The slim bars: 0.17.0's captured rectangles plus the amounts; each side moves whole.
    local slim = Plan.Rects({ slim = 1 })
    for name, q in pairs(SLIM_RECTS_0_17) do
        local owner
        for _, def in ipairs(Plan.ARRANGE) do
            for _, n in ipairs(def.rects) do if n == name then owner = def.key end end
        end
        check(owner == "player bar" or owner == "target bar", name .. " belongs to " .. tostring(owner))
        local b = Plan.BASE_2[owner]
        eq(slim[name], { q[1] + b[1], q[2] + b[2], q[3] + b[1], q[4] + b[2] }, name)
        eq(Plan.SlimRects()[name], slim[name], name .. " from SlimRects")
    end
    -- The same said the other way round, at every size, look and slim: the offsets 0.19.0 had
    -- saved for this arrangement, taken off again, give back arrangement 1's rectangles.
    for _, size in ipairs(SIZES) do
        for look = 0, 1 do
            for slimOn = 0, 1 do
                local o = { panelSize = size, mapLook = look, slim = slimOn }
                local back = { panelSize = size, mapLook = look, slim = slimOn, arrange = 1, offsets = {}, charOffsets = {} }
                for key, b in pairs(Plan.BASE_2) do
                    local store = Plan.ARRANGE_BY[key].kind == "live" and back.charOffsets or back.offsets
                    store[key] = { x = -b[1], y = -b[2] }
                end
                local now, old = Plan.Rects(o), Plan.Rects(back)
                local what = size .. "% look " .. look .. " slim " .. slimOn .. ": "
                for name, q in pairs(now) do
                    local dx, dy = 0, 0
                    for _, def in ipairs(Plan.ARRANGE) do
                        for _, n in ipairs(def.rects) do if n == name then dx, dy = Plan.Base(def.key) end end
                    end
                    for i = 1, 4 do near(q[i], old[name][i] + (i % 2 == 1 and dx or dy), what .. name .. " " .. i) end
                end
                -- The invisible real bars go with their inner panel; the wheels and the bottom anchor stay.
                local bars, barsOld = Plan.BarSpots(o), Plan.BarSpots(back)
                for _, spot in ipairs({ "top", "left", "right", "both" }) do
                    near(bars[spot].y, barsOld[spot].y - 16, what .. spot .. " bar y")
                    near(bars[spot].x, barsOld[spot].x, what .. spot .. " bar x")
                end
                eq(bars.bottom, { x = 0, y = 238, s = 1 }, what .. "the bottom anchor")
                eq(Plan.Wheels(o), { { x = -138, y = 188, r = 87.5 }, { x = 138, y = 188, r = 87.5 } }, what .. "the wheels")
            end
        end
    end
end)

test("0.20.0 arrangement: the twins are exact mirrors with nothing moved, at every size, look and slim", function()
    local Plan = plan()
    for _, size in ipairs(SIZES) do
        for look = 0, 1 do
            for slim = 0, 1 do
                local r = Plan.Rects({ panelSize = size, mapLook = look, slim = slim })
                local pairsSeen = 0
                for _, def in ipairs(Plan.ARRANGE) do
                    if def.twin then
                        local twin = Plan.ARRANGE_BY[def.twin]
                        local ax, ay = Plan.Base(def.key)
                        local bx, by = Plan.Base(def.twin)
                        eq({ ax, ay }, { -bx, by }, def.key .. ": the amounts are not mirrors")
                        for i, name in ipairs(def.rects) do
                            local a, b = r[name], r[twin.rects[i]]
                            if a and b and def.key ~= "player" and def.key ~= "target" and def.key ~= "player bar" and def.key ~= "target bar" then
                                eq({ a[1], a[2], a[3], a[4] }, { -b[3], b[2], -b[1], b[4] }, size .. "%: " .. name)
                                pairsSeen = pairsSeen + 1
                            end
                        end
                    end
                end
                check(pairsSeen >= 6, "too few pairs checked")
                if slim == 1 then
                    for _, pair in ipairs({ { "player bar", "target bar" }, { "pet bar", "target of target bar" } }) do
                        local a, b = r[pair[1]], r[pair[2]]
                        eq({ a[1], a[2], a[3], a[4] }, { -b[3], b[2], -b[1], b[4] }, size .. "%: " .. pair[1])
                    end
                end
            end
        end
    end
end)

test("0.20.0 arrangement: MigrateBase takes each piece's amount off its saved offset, once", function()
    local Plan = plan()
    -- The saved offsets of 2026-11-25: all zeros afterwards (the entries are removed); the map's stays.
    local saved = arranged_0_19()
    local changed = Plan.MigrateBase(saved.charOffsets, nil, "live", true)
    eq(saved.charOffsets, {})
    eq(#changed, 8)
    eq(changed[1], { key = "inner left diamond", fromX = 0, fromY = -16, x = 0, y = 0 })
    eq(changed[7], { key = "player bar", fromX = -18, fromY = -16, x = 0, y = 0 })
    changed = Plan.MigrateBase(saved.offsets, nil, "apply", true)
    eq(saved.offsets, { map = { x = 0, y = -2 } })
    eq(changed, { { key = "buffs and debuffs", fromX = 0, fromY = 4, x = 0, y = 0 } })
    -- Other offsets: offset minus amount. With every piece: one with nothing saved stood at the
    -- old built-in spot and gets minus its amount.
    local store = { ["player bar"] = { x = -10, y = 0 } }
    Plan.MigrateBase(store, 1, "live", false)
    eq(store, { ["player bar"] = { x = 8, y = 16 } })
    store = { ["player bar"] = { x = -10, y = 0 }, ["spell wheels"] = { x = 0, y = 30 }, ["a later piece"] = { x = 1, y = 1 } }
    Plan.MigrateBase(store, nil, "live", true)
    eq(store, {
        ["player bar"] = { x = 8, y = 16 }, ["target bar"] = { x = -18, y = 16 },
        ["inner left diamond"] = { x = 0, y = 16 }, ["inner right diamond"] = { x = 0, y = 16 },
        ["outer left diamond"] = { x = 0, y = 16 }, ["outer right diamond"] = { x = 0, y = 16 },
        ["LB targeting picture"] = { x = -94, y = 56 }, ["RB targeting picture"] = { x = 94, y = 56 },
        ["spell wheels"] = { x = 0, y = 30 }, ["a later piece"] = { x = 1, y = 1 },
    })
    -- Only the kind asked for: a live piece's key in the Edit Mode store is not that piece's place.
    store = { ["player bar"] = { x = 1, y = 1 }, ["buffs and debuffs"] = { x = 0, y = 10 } }
    Plan.MigrateBase(store, nil, "apply", true)
    eq(store, { ["player bar"] = { x = 1, y = 1 }, ["buffs and debuffs"] = { x = 0, y = 6 } })
    -- Once: at mark 2 (or later) nothing changes; neither for a store that is no table.
    local before = { ["player bar"] = { x = 8, y = 16 } }
    eq(Plan.MigrateBase(before, 2, "live", true), {})
    eq(Plan.MigrateBase(before, 3, nil, true), {})
    eq(before, { ["player bar"] = { x = 8, y = 16 } })
    eq(Plan.MigrateBase(nil, nil, "live", true), {})
    eq(Plan.MigrateBase("offsets", 1, "live", true), {})
    -- A mark that is no number counts as 1.
    store = { ["target bar"] = { x = 18, y = -16 } }
    Plan.MigrateBase(store, "two", "live", false)
    eq(store, {})
    -- A saved value that never counted (not two numbers, too far) counted as none: with every
    -- piece it becomes minus the amount, else it is left as it is.
    store = { ["player bar"] = "left", ["target bar"] = { x = 5000, y = 0 } }
    Plan.MigrateBase(store, nil, "live", false)
    eq(store, { ["player bar"] = "left", ["target bar"] = { x = 5000, y = 0 } })
    Plan.MigrateBase(store, nil, "live", true)
    eq(store["player bar"], { x = 18, y = 16 })
    eq(store["target bar"], { x = -18, y = 16 })
    -- Every rectangle is where it was, for any offsets: the plan before (arrangement 1 is
    -- arrangement 2 with minus the amounts) against the plan after.
    local old = { ["player bar"] = { x = -10, y = 0 }, ["LB targeting picture"] = { x = 7, y = 3 }, ["outer right diamond"] = { x = 2, y = 2 } }
    local function asOne(t)
        local out = {}
        for key, b in pairs(Plan.BASE_2) do if Plan.ARRANGE_BY[key].kind == "live" then out[key] = { x = -b[1], y = -b[2] } end end
        for key, e in pairs(t) do out[key] = { x = e.x - Plan.BASE_2[key][1], y = e.y - Plan.BASE_2[key][2] } end
        return out
    end
    local was = Plan.Rects({ slim = 1, arrange = 1, offsets = {}, charOffsets = asOne(old) })
    -- (by hand, from the captured numbers: the player bar 10 left of 0.19.0's -498.)
    eq(was["player bar"], { -508, 141, -228, 169 })
    eq(was["LB targeting picture"], { -207, 158, -171, 190 })
    local carried = {}
    for k, e in pairs(old) do carried[k] = { x = e.x, y = e.y } end
    Plan.MigrateBase(carried, nil, "live", true)
    eq(Plan.Rects({ slim = 1, arrange = 1, offsets = {}, charOffsets = carried }), was)
end)

-- 0.22.0 (spec item 10, row b22Panels): the diamonds' bottoms at every Spell panel size.
-- Found: a diamond's centre is 66 up with the built-in -16 added in every state (Plan.Base
-- does not look at Arrange), so 50 up; its bottom is 50 minus half its height: 1 at 100%,
-- about -3.9 at 110% and -8.8 at 120%. Arrange Off and Arrange On with nothing moved give the
-- same numbers.
test("0.22.0 panels: row Off, 110% and 120% still reach under the screen's bottom; row On, every diamond is whole", function()
    local DIAMONDS = { "inner left diamond", "inner right diamond", "outer left diamond", "outer right diamond" }
    local function states(size)
        return { with({ panelSize = size }), with({ panelSize = size, arrange = 1, offsets = {}, charOffsets = {} }) }
    end
    local was = {}
    for _, size in ipairs(plan().PANEL_SIZES) do
        for i, v in ipairs(states(size)) do
            local Plan = plan()
            local r = Plan.Rects(v)
            was[size .. ":" .. i] = r
            for _, k in ipairs(DIAMONDS) do
                if size >= 110 then check(r[k][2] < 0, k .. " at " .. size .. "% reaches under 0 with the row Off") end
            end
        end
    end
    for _, size in ipairs(plan().PANEL_SIZES) do
        for i, v in ipairs(states(size)) do
            local Plan, _, PE = plan()
            PE.db.options.ctrlLayout.b22Panels = 1
            local r, spots = Plan.Rects(v), Plan.FaceSpots(v)
            for _, k in ipairs(DIAMONDS) do
                check(r[k][2] >= 1 - 1e-9, k .. " at " .. size .. "% (state " .. i .. ") bottom " .. r[k][2])
                if size <= 100 then eq(r[k], was[size .. ":" .. i][k]) end
            end
            near(r["inner left diamond"][2], r["inner right diamond"][2], "twins alike")
            near(r["outer left diamond"][2], r["inner left diamond"][2], "rings alike")
            near(spots.inner.left.y, spots.inner.right.y, "spots alike")
            if size >= 110 then near(r["inner left diamond"][2], 1, "raised by exactly the shortfall") end
        end
    end
    -- A saved offset is added after the lift.
    local Plan, _, PE = plan()
    PE.db.options.ctrlLayout.b22Panels = 1
    local v = { panelSize = 120, arrange = 1, offsets = {}, charOffsets = { ["inner left diamond"] = { x = 0, y = 5 } } }
    near(Plan.Rects(v)["inner left diamond"][2], 6, "saved offset on top of the lift")
end)

-- 0.22.0 fix round 1: what the lifted panels run into, with the owner's switches.
test("0.22.0 panels: lifted, the diamonds clear the cast bar; the pictures and slim bars rise by one amount each; row Off is 0.21.0's", function()
    local OWNER = { slim = 1, mapLook = 1, mapButtons = 1, hints = 1, arrange = 1 }
    local function opts(size)
        local o = with(OWNER)
        o.panelSize, o.offsets, o.charOffsets = size, {}, {}
        return o
    end
    local DIAMONDS = { "inner left diamond", "inner right diamond", "outer left diamond", "outer right diamond" }
    local function isDiamond(n) return n:find(" diamond$") ~= nil end
    local off, offOverlaps = {}, {}
    for _, size in ipairs(plan().PANEL_SIZES) do
        local Plan = plan()
        off[size] = Plan.Rects(opts(size))
        offOverlaps[size] = Plan.Overlaps(off[size])
    end
    -- row Off: nothing touches the cast bar, whatever the size (0.21.0's numbers).
    for _, size in ipairs(plan().PANEL_SIZES) do
        for _, o in ipairs(offOverlaps[size]) do
            check(not ((o.a == "cast bar" or o.b == "cast bar") and (isDiamond(o.a) or isDiamond(o.b))), "cast bar overlap with the row Off")
        end
    end
    for _, size in ipairs(plan().PANEL_SIZES) do
        local Plan, _, PE = plan()
        PE.db.options.ctrlLayout.b22Panels = 1
        local r = Plan.Rects(opts(size))
        for _, k in ipairs(DIAMONDS) do
            check(r["cast bar"][2] >= r[k][4] + 2 - 1e-9, "cast bar bottom " .. r["cast bar"][2] .. " under " .. k .. " top " .. r[k][4] .. " at " .. size)
        end
        -- Overlaps with a diamond: only the two picture pairs, no larger than with the row Off.
        local was = {}
        for _, o in ipairs(offOverlaps[size]) do if isDiamond(o.a) or isDiamond(o.b) then was[o.a .. "|" .. o.b] = o end end
        for _, o in ipairs(Plan.Overlaps(r)) do
            if isDiamond(o.a) or isDiamond(o.b) then
                local w = was[o.a .. "|" .. o.b]
                check(w ~= nil and (o.a:find("targeting picture") or o.b:find("targeting picture")), "new diamond overlap " .. o.a .. " / " .. o.b .. " at " .. size)
                check(o.w <= w.w + 1e-9 and o.h <= w.h + 1e-9, "larger overlap " .. o.a .. " / " .. o.b .. " at " .. size)
            end
        end
        -- The slim group moved by one amount: every rectangle by the same dy, x unchanged.
        local lift
        for _, name in ipairs({ "player bar", "pet bar", "target bar", "target of target bar", "cast bar", "pet boxes room", "target boxes room" }) do
            local d = r[name][2] - off[size][name][2]
            lift = lift or d
            near(d, lift, name .. " lifted alike")
            near(r[name][4] - off[size][name][4], lift, name .. " top lifted alike")
            near(r[name][1], off[size][name][1], name .. " x")
        end
        if size <= 100 then near(lift, 0, "slim group at " .. size) end
        if size == 120 then near(lift, 9.6, "slim group at 120%") end
        -- The pictures rise by the diamonds' lift.
        local dl = r["inner left diamond"][2] - off[size]["inner left diamond"][2]
        for _, name in ipairs({ "LB targeting picture", "RB targeting picture" }) do
            near(r[name][2] - off[size][name][2], dl, name .. " lift")
        end
    end
    -- Row Off: every rectangle equals the plan without any row (checked against a fresh plan).
    for _, size in ipairs(plan().PANEL_SIZES) do
        local Plan, _, PE = plan()
        PE.db.options.ctrlLayout.b22Panels = 0
        eq(Plan.Rects(opts(size)), off[size])
    end
    -- The saved offsets are added after the lifts.
    local Plan, _, PE = plan()
    PE.db.options.ctrlLayout.b22Panels = 1
    local o = opts(120)
    o.offsets = { ["LB targeting picture"] = { x = 0, y = 3 } }
    o.charOffsets = { ["LB targeting picture"] = { x = 0, y = 3 }, ["target bar"] = { x = 0, y = 4 } }
    local r = Plan.Rects(o)
    near(r["LB targeting picture"][2] - off[120]["LB targeting picture"][2], 9.8 + 3, "picture: lift then offset")
    near(r["cast bar"][2] - off[120]["cast bar"][2], 9.6 + 4, "slim: lift then offset")
end)

---------------------------------------------------------------------------
-- 0.22.0 (spec item 8, rows b22Timers and b22BarsSide): the game's timers (the Cooldown
-- Manager) placed through our layout. Units as Plan.Rects has them; the spots written into the
-- layout count from the screen's left edge (BOTTOMLEFT), 682.665 left of Plan.Rects' x.
---------------------------------------------------------------------------
-- The helpers hang on one table: a test file has Lua's limit of 200 locals too.
local TM = { HALF = 1365.33 / 2,
    RECTS = { "large timer icons", "large timer icons room", "small timer icons", "tracked buff icons", "buff timer bars" },
    NAME = {} }
for _, n in ipairs(TM.RECTS) do TM.NAME[n] = true end
-- An entry of a layout by system number and index (entryOf is taken by a later helper here).
function TM.entry(layout, system, index)
    for _, e in ipairs(layout.systems) do
        if e.system == system and (index == nil or e.systemIndex == index) then return e end
    end
    return nil
end

-- The plan with the batch rows given (PE.db.options.ctrlLayout), as Batch.On reads them.
function TM.plan(rows)
    local Plan, c, PE = plan()
    for k, v in pairs(rows or {}) do PE.db.options.ctrlLayout[k] = v end
    return Plan, c, PE
end

-- The owner's switches with Arrange On and nothing moved, at Spell panel size `size`.
function TM.opts(size, side, more)
    local o = { slim = 1, mapLook = 1, mapButtons = 1, hints = 1, arrange = 1, offsets = {}, charOffsets = {} }
    o.panelSize, o.b22BarsSide = size or 100, side
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end

function TM.cdm(list)
    local out = {}
    for _, p in ipairs(list) do if p.system == "CooldownViewer" then out[#out + 1] = p end end
    return out
end

test("0.22.0 timers: row Off, or On without Slim bars, places nothing; the plan is 0.21.0's", function()
    local cases = {}
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        for _, slim in ipairs({ 0, 1 }) do
            for _, side in ipairs({ 0, 1 }) do
                cases[#cases + 1] = TM.opts(size, side, { slim = slim })
            end
        end
    end
    for _, o in ipairs(cases) do
        local Plan = TM.plan({ b22Timers = 0 })
        local what = o.panelSize .. "% slim " .. o.slim .. " side " .. o.b22BarsSide
        eq(#TM.cdm(Plan.Pieces(o)), 0, what .. ": a timer piece with the row Off")
        local r = Plan.Rects(o)
        for _, n in ipairs(TM.RECTS) do eq(r[n], nil, what .. ": " .. n .. " with the row Off") end
        -- On without Slim bars: exactly as Off.
        if o.slim == 0 then
            local On = TM.plan({ b22Timers = 1 })
            eq(On.Pieces(o), Plan.Pieces(o), what .. ": pieces")
            eq(On.Rects(o), r, what .. ": rectangles")
            eq({ On.HubSpot(o) }, { Plan.HubSpot(o) }, what .. ": PE button")
            eq(On.Pending(o), Plan.Pending(o), what .. ": pending")
            eq(On.TimerSpots(o), nil)
        end
    end
    -- 0.21.0's numbers at 100%: the chat 245 up, the PE button 10 in and 162 up.
    local Plan = TM.plan({ b22Timers = 0 })
    local o = TM.opts(100, 0)
    eq(piece(Plan.Pieces(o), "ChatFrame").anchor.y, 245)
    eq(Plan.Rects(o).chat[2], 245)
    eq({ Plan.HubSpot(o) }, { "BOTTOMLEFT", 10, 162 })
    -- A number or nil (the callers that pass a Spell panel size) never places them.
    local On = TM.plan({ b22Timers = 1 })
    eq(On.TimerSpots(100), nil)
    eq({ On.HubSpot(100) }, { "BOTTOMLEFT", 10, 162 })
    eq(#TM.cdm(On.Pieces(nil)), 0)
end)

test("0.22.0 timers: row On, the four pieces' spots and settings, bars on the left and on the right", function()
    local Plan = TM.plan({ b22Timers = 1 })
    local ICONS = { IconSize = 3, IconPadding = 2, Orientation = 0, IconDirection = 1 }
    for _, side in ipairs({ 0, 1 }) do
        local list = Plan.Pieces(TM.opts(100, side))
        eq(#TM.cdm(list), 4, "side " .. side)
        local ess, uti = piece(list, "CooldownViewer", "Essential"), piece(list, "CooldownViewer", "Utility")
        local bic, bar = piece(list, "CooldownViewer", "BuffIcon"), piece(list, "CooldownViewer", "BuffBar")
        local function spot(p) return { p.anchor.point, p.anchor.relativeTo, p.anchor.relativePoint } end
        eq(spot(ess), { "BOTTOMRIGHT", "UIParent", "BOTTOMLEFT" })
        eq({ ess.anchor.x, ess.anchor.y }, { 291, 35 })
        local s = with(ICONS); s.IconLimit = 6
        eq(ess.settings, s)
        eq(spot(uti), { "BOTTOMRIGHT", "UIParent", "BOTTOMLEFT" })
        eq({ uti.anchor.x, uti.anchor.y }, { 291, 8 })
        s = with(ICONS); s.IconLimit = 7
        eq(uti.settings, s)
        eq(spot(bic), { "BOTTOMLEFT", "UIParent", "BOTTOMLEFT" })
        eq(bic.settings, { IconSize = 3, IconPadding = 5, Orientation = 0, IconDirection = 1 })
        eq(spot(bar), { "BOTTOMLEFT", "UIParent", "BOTTOMLEFT" })
        -- Bar Width 100% is stored as 50 (50 to 200 in steps of 1, saved as steps from 50).
        -- 0.23.0 (spec item 4): on the left, at the wall, 85%, stored as 35.
        eq(bar.settings, { IconSize = 3, BarWidthScale = side == 0 and 35 or 50, IconPadding = 5 })
        for _, p in ipairs(TM.cdm(list)) do eq(p.moved, true, p.index) end
        eq({ ess.arrange, uti.arrange, bic.arrange, bar.arrange }, { "timer icons", "timer icons", "tracked buff icons", "buff timer bars" })
        local chat = piece(list, "ChatFrame")
        -- 0.23.0 (spec item 4): the bars on the left at the wall, level with the player bar; the
        -- tracked buff icons from the player bar's left end on both sides; the chat not raised.
        near(bic.anchor.x, 166.665, "tracked buff icons x"); eq(bic.anchor.y, 201)
        eq(chat.anchor.y, 245, "the chat as before")
        if side == 0 then
            eq({ bar.anchor.x, bar.anchor.y }, { 9, 125 }, "bars, left")
        else
            near(bar.anchor.x, 918.665, "bars x, right"); eq(bar.anchor.y, 181)
        end
    end
    -- A side that is not 1 is the left.
    eq(Plan.Pieces(TM.opts(100, nil)), Plan.Pieces(TM.opts(100, 0)))
    eq(Plan.Pieces(TM.opts(100, "x")), Plan.Pieces(TM.opts(100, 0)))
end)

test("0.22.0 timers: the rectangles at 100%, and the bars follow the slim bars when they rise", function()
    local Plan = TM.plan({ b22Timers = 1 })
    local function same(got, want, what) for i = 1, 4 do near(got[i], want[i], what .. " " .. i) end end
    local r = Plan.Rects(TM.opts(100, 0))
    same(r["large timer icons"], { 41 - TM.HALF, 35, 291 - TM.HALF, 75 }, "large")
    same(r["large timer icons room"], { 41 - TM.HALF, 75, 291 - TM.HALF, 115 }, "room")
    same(r["small timer icons"], { 111 - TM.HALF, 8, 291 - TM.HALF, 32 }, "small")
    -- 0.23.0 (spec item 4): the bars on the left at the wall, 9 in, level with the player bar and
    -- 149.6 wide; the tracked buff icons 4 over the pet boxes room from the player bar's left end,
    -- 180 wide, on both sides; the chat at its normal spot.
    same(r["buff timer bars"], { 9 - TM.HALF, 125, 9 - TM.HALF + 149.6, 207 }, "bars left")
    same(r["tracked buff icons"], { -516, 201, -336, 233 }, "tracked left")
    eq(r.chat[2], 245)
    near(r["buff timer bars"][2], r["player bar"][2], "level with the player bar")
    near(r["tracked buff icons"][2], r["pet boxes room"][4] + 4, "4 over the room")
    near(r["tracked buff icons"][1], r["player bar"][1], "lined up")
    r = Plan.Rects(TM.opts(100, 1))
    same(r["buff timer bars"], { 236, 181, 412, 263 }, "bars right")
    same(r["tracked buff icons"], { -516, 201, -336, 233 }, "tracked right")
    near(r["buff timer bars"][2], r["target boxes room"][4] + 4, "4 over the target's room")
    eq(r.chat[2], 245)
    -- 110% and 120%: the icon rows end 8 short of the outer left spell panel (rounded down to a
    -- whole unit), and at 120% the large row holds five.
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        local o = TM.opts(size, 0)
        local rr, list = Plan.Rects(o), Plan.Pieces(o)
        local ess = piece(list, "CooldownViewer", "Essential")
        local panel = TM.HALF + rr["outer left diamond"][1]
        check(ess.anchor.x <= panel - 8 + 1e-9, size .. "%: the large icons reach the spell panel")
        eq(ess.anchor.x, ({ [80] = 291, [90] = 291, [100] = 291, [110] = 264, [120] = 238 })[size], size .. "% right edge")
        eq(ess.settings.IconLimit, size == 120 and 5 or 6, size .. "% icons in the large row")
        eq(piece(list, "CooldownViewer", "Utility").settings.IconLimit, 7)
        near(rr["large timer icons"][3], ess.anchor.x - TM.HALF, "rectangle and spot agree")
    end
    -- With b22Panels On the slim group rises at 120% (Plan.SlimLift, 9.6): the bars and the tracked
    -- buff icons rise with it (0.23.0: the PE button stays under the hints box; the chat is not
    -- raised, spec item 4).
    local Lift = TM.plan({ b22Timers = 1, b22Panels = 1 })
    for _, side in ipairs({ 0, 1 }) do
        local was, now = Plan.Rects(TM.opts(120, side)), Lift.Rects(TM.opts(120, side))
        local lift = now["pet bar"][2] - was["pet bar"][2]
        near(lift, 9.6, "the slim group's lift")
        for _, n in ipairs({ "buff timer bars", "tracked buff icons" }) do
            near(now[n][2] - was[n][2], lift, n .. " rises with the slim bars, side " .. side)
        end
        near(now["buff timer bars"][2], (side == 0 and 125 or 181) + 9.6, "side " .. side)
        local bars = piece(Lift.Pieces(TM.opts(120, side)), "CooldownViewer", "BuffBar")
        near(bars.anchor.y, (side == 0 and 125 or 181) + 9.6, "written spot follows")
        eq(now.chat, was.chat, "the chat moved with the slim bars")
        eq({ Lift.HubSpot(TM.opts(120, side), 64) }, { Plan.HubSpot(TM.opts(120, side), 64) }, "PE button moved")
    end
    -- At 100% the lift is 0: 125, 181 and 245 with b22Panels On too.
    eq(Lift.Rects(TM.opts(100, 0))["buff timer bars"][2], 125)
    eq(Lift.Rects(TM.opts(100, 1))["buff timer bars"][2], 181)
    eq(Lift.Rects(TM.opts(100, 0)).chat[2], 245)
    -- The chat's bottom with the bars on the left, at every size: over the third bar.
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        local rr = Lift.Rects(TM.opts(size, 0))
        check(rr.chat[2] >= rr["buff timer bars"][4] + 5 - 1e-9, size .. "%: chat over the bars")
    end
end)

test("0.22.0 timers: no timer rectangle overlaps another piece or leaves the screen, owner's switches, 80% to 120%, both sides", function()
    for _, panels in ipairs({ 0, 1 }) do
        local Plan = TM.plan({ b22Timers = 1, b22Panels = panels })
        for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
            for _, side in ipairs({ 0, 1 }) do
                local what = size .. "% side " .. side .. " panels " .. panels
                local r = Plan.Rects(TM.opts(size, side))
                for _, n in ipairs(TM.RECTS) do
                    local q = r[n]
                    check(q ~= nil, what .. ": no " .. n)
                    check(q[1] >= -TM.HALF - 1e-9 and q[3] <= TM.HALF + 1e-9 and q[2] >= 0 and q[4] <= 768, what .. ": " .. n .. " off screen")
                end
                for _, o in ipairs(Plan.Overlaps(r)) do
                    check(not TM.NAME[o.a] and not TM.NAME[o.b], what .. ": " .. o.a .. " overlaps " .. o.b
                        .. " (" .. o.w .. " by " .. o.h .. ")")
                end
            end
        end
    end
end)

test("0.22.0 timers: the PE button, with the timers placed, 17 in and its top 201 down (0.23.0)", function()
    -- 0.23.0 (spec item 4): no longer 61 in beside the slim bars, but under the game's input hints
    -- box at its tallest, with either side of the bars (the timers 0.23 tests check the box).
    local Plan = TM.plan({ b22Timers = 1 })
    for _, side in ipairs({ 0, 1 }) do
        local o = TM.opts(100, side)
        -- The three button sizes of UI.lua:22-24 (56, 60 and 72 px on a 720 px screen).
        eq({ Plan.HubSpot(o, 56 * 768 / 720) }, { "BOTTOMLEFT", 17, 768 - 201 - 56 * 768 / 720 })
        eq({ Plan.HubSpot(o, 64) }, { "BOTTOMLEFT", 17, 503 })
        eq({ Plan.HubSpot(o) }, { "BOTTOMLEFT", 17, 768 - 201 - 72 * 768 / 720 })
        eq({ Plan.HubSpot(o, 72 * 768 / 720) }, { Plan.HubSpot(o) })
        for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
            local r = Plan.Rects(TM.opts(size, side))
            local hub = r["round button"]
            near(hub[1], -TM.HALF + 17, "17 in")
            for _, n in ipairs({ "chat", "buff timer bars", "large timer icons room", "pet bar", "player bar" }) do
                check(not overlapArea(hub, r[n]), size .. "%: the PE button over the " .. n)
            end
        end
    end
end)

test("0.22.0 timers: without the game's timers in the enums the pieces are skipped and nothing raises", function()
    local Plan = TM.plan({ b22Timers = 1 })
    local function layoutWithTimers(e, sys)
        local l = baseLayout(e)
        for i = 1, 4 do
            l.systems[#l.systems + 1] = { system = sys, systemIndex = i, isInDefaultPosition = true,
                settings = { { setting = 3, value = 5 } },
                anchorInfo = { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 0, offsetY = 300 + i } }
        end
        return l
    end
    local pieces = Plan.Pieces(TM.opts(100, 0))
    -- With them: every piece written.
    local full = fakeEnums()
    local l = layoutWithTimers(full, full.system.CooldownViewer)
    Plan.Apply(l, pieces, full)
    local ess = TM.entry(l, full.system.CooldownViewer, 1)
    eq({ ess.anchorInfo.point, ess.anchorInfo.offsetX, ess.anchorInfo.offsetY }, { "BOTTOMRIGHT", 291, 35 })
    eq(ess.isInDefaultPosition, false)
    eq(settingValue(ess, full.setting.CooldownViewer.IconLimit), 6)
    -- 0.23.0 (spec item 4): the bars on the left at Bar Width 85%, stored as 35.
    eq(settingValue(TM.entry(l, full.system.CooldownViewer, 4), full.setting.CooldownViewer.BarWidthScale), 35)
    -- The system, the indices or the settings stripped: the system number of the full set is
    -- kept on the layout's entries, which must come out as they went in.
    for _, strip in ipairs({ "system", "index", "setting" }) do
        local e = fakeEnums()
        local sys = e.system.CooldownViewer
        e[strip].CooldownViewer = nil
        local lay = layoutWithTimers(e, sys)
        local before = deepCopy(lay)
        local ok, err = pcall(Plan.Apply, lay, pieces, e)
        check(ok, strip .. " stripped: " .. tostring(err))
        local other = fakeEnums()
        other[strip].CooldownViewer = nil
        local plain = baseLayout(other)
        local n = Plan.Apply(plain, Plan.Pieces(TM.opts(100, 0, { slim = 1 })), other)
        check(type(n) == "number", strip)
        for i = 1, 4 do
            if strip == "setting" then
                -- Spots still written, the settings left as they were.
                eq(TM.entry(lay, sys, i).settings, before.systems[#before.systems - 4 + i].settings, strip .. " " .. i)
                check(TM.entry(lay, sys, i).anchorInfo.offsetY ~= 300 + i, "spot written without settings")
            else
                eq(TM.entry(lay, sys, i), before.systems[#before.systems - 4 + i], strip .. " stripped: entry " .. i .. " changed")
            end
        end
    end
end)

test("0.22.0 timers: three Arrange pieces, listed only while placed, move their rectangles and spots by a saved offset", function()
    local Plan = TM.plan({ b22Timers = 1 })
    for _, key in ipairs({ "timer icons", "tracked buff icons", "buff timer bars" }) do
        local def = Plan.ARRANGE_BY[key]
        check(def ~= nil, "no Arrange piece " .. key)
        eq(def.kind, "apply"); eq(def.when, "timers")
    end
    eq(Plan.ARRANGE_BY["timer icons"].rects, { "large timer icons", "large timer icons room", "small timer icons" })
    local o = TM.opts(100, 0)
    local base = Plan.Rects(o)
    o.offsets = { ["timer icons"] = { x = 5, y = 3 }, ["buff timer bars"] = { x = -2, y = 4 }, ["tracked buff icons"] = { x = 7, y = -1 } }
    local r = Plan.Rects(o)
    local function moved(n, dx, dy) for i = 1, 4 do near(r[n][i], base[n][i] + ((i % 2 == 1) and dx or dy), n .. " " .. i) end end
    moved("large timer icons", 5, 3); moved("large timer icons room", 5, 3); moved("small timer icons", 5, 3)
    moved("buff timer bars", -2, 4); moved("tracked buff icons", 7, -1)
    eq(r["round button"], base["round button"], "the PE button keeps its built-in spot")
    local list = Plan.Pieces(o)
    local ess = piece(list, "CooldownViewer", "Essential")
    eq({ ess.anchor.x, ess.anchor.y, ess.dx, ess.dy }, { 296, 38, 5, 3 })
    local bar = piece(list, "CooldownViewer", "BuffBar")
    -- 0.23.0 (spec item 4): from the bars' spot at the wall, 9 and 125.
    eq({ bar.anchor.x, bar.anchor.y }, { 7, 129 }, "bars moved")
    -- What waits for a write: the three, while placed; none of them with the row Off or Slim bars Off.
    local pend = {}
    for _, k in ipairs(Plan.Pending(o)) do pend[k] = true end
    check(pend["timer icons"] and pend["buff timer bars"] and pend["tracked buff icons"], "not pending while placed")
    local Off = TM.plan({ b22Timers = 0 })
    for _, k in ipairs(Off.Pending(o)) do check(Plan.ARRANGE_BY[k].when ~= "timers", k .. " pending with the row Off") end
    o.slim = 0
    for _, k in ipairs(Plan.Pending(o)) do check(Plan.ARRANGE_BY[k].when ~= "timers", k .. " pending without Slim bars") end
end)

-- On the stand-in client: the layout is on and ours is active, Slim bars On (or as given), the
-- Debug log on. Returns c, PE, the module.
function TM.client(o)
    o = o or {}
    local saved = { options = { ctrlLayout = { slim = o.slim == nil and 1 or o.slim } }, debug = { on = true } }
    if o.ui then saved.ui = o.ui end
    local c, PE = layoutClient({}, 3, { saved = saved, setup = function(c2)
        if o.cvar then c2.world.cvars.cooldownViewerEnabled = o.cvar end
    end })
    PE:SetDebug(true)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE, PE:GetModule("ctrlLayout")
end

function TM.timer(c, index) return TM.entry(ours(c), 20, index) end

function TM.lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: timers: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

function TM.logged(c, text)
    for _, l in ipairs(TM.lines(c)) do if l == text then return true end end
    return false
end

test("0.22.0 timers: On writes the four pieces and the chat and asks for the reload; the side row moves the bars; Off puts back what was there", function()
    local c, PE, m = TM.client()
    local before = {}
    for i = 1, 4 do before[i] = deepCopy(TM.timer(c, i)) end
    eq(before[1].anchorInfo.offsetY, 310, "the preset's spot before")
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "b22Timers", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1, "one write")
    eq(reloadReason(PE), RELOAD)
    local ess = TM.timer(c, 1)
    eq({ ess.anchorInfo.point, ess.anchorInfo.relativePoint, ess.anchorInfo.offsetX, ess.anchorInfo.offsetY }, { "BOTTOMRIGHT", "BOTTOMLEFT", 291, 35 })
    eq(settingValue(ess, 1), 6, "six large icons a row")
    eq(settingValue(ess, 3), 3, "80%")
    -- 0.23.0 (spec item 4): the bars at the wall, level with the player bar, Bar Width 85%; the
    -- chat at its normal spot.
    eq({ TM.timer(c, 4).anchorInfo.offsetX, TM.timer(c, 4).anchorInfo.offsetY }, { 9, 125 })
    eq(settingValue(TM.timer(c, 4), 11), 35, "Bar Width 85%")
    eq(TM.entry(ours(c), SYS.ChatFrame).anchorInfo.offsetY, 245)
    check(type(m.opts.b22TimersBefore) == "table", "what was there is kept")
    -- The side row: the bars move right (0.23.0: the tracked buff icons stay above the player bar).
    m:CancelReload()
    choose(c, PE, "b22BarsSide", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 2)
    eq(reloadReason(PE), RELOAD)
    near(TM.timer(c, 4).anchorInfo.offsetX, 918.665, "bars on the right")
    eq(settingValue(TM.timer(c, 4), 11), 50, "Bar Width 100% on the right")
    near(TM.timer(c, 3).anchorInfo.offsetX, 166.665, "tracked buff icons")
    eq(TM.entry(ours(c), SYS.ChatFrame).anchorInfo.offsetY, 245)
    -- Off: the four entries as they were, the chat at 0.21.0's spot.
    m:CancelReload()
    choose(c, PE, "b22Timers", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 3)
    eq(reloadReason(PE), RELOAD)
    for i = 1, 4 do eq(TM.timer(c, i), before[i], "entry " .. i .. " put back") end
    eq(TM.entry(ours(c), SYS.ChatFrame).anchorInfo.offsetY, 245)
    eq(m.opts.b22TimersBefore, nil)
    check(TM.logged(c, "the four pieces put back in the layout as they were before"), "put back not logged")
    -- Off again, or the side row while Off: nothing written.
    m:CancelReload()
    choose(c, PE, "b22BarsSide", 0)
    choose(c, PE, "b22Timers", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 3)
    eq(reloadReason(PE), nil)
    c:assertClean()
end)

test("0.22.0 timers: the log says where each piece went, the side, the chat, the PE button and the game's switch", function()
    local c, PE = TM.client({ cvar = "1" })
    choose(c, PE, "b22Timers", 1)
    -- 0.23.0 (spec item 4): the new numbers.
    for _, line in ipairs({
        "large timer icons written at 291, 35, size 80%, 6 per row",
        "small timer icons written at 291, 8, size 80%, 7 per row",
        "tracked buff icons written at 166.7, 201, size 80%, all in one row",
        "buff timer bars written at 9, 125, size 80%, width 85%",
        "bars on the left",
        "chat ends at 245, its normal spot",
        "the game's timers are switched on",
    }) do check(TM.logged(c, line), "not logged: " .. line .. "\n" .. table.concat(TM.lines(c), "\n")) end
    local hub
    for _, l in ipairs(TM.lines(c)) do if l:find("^PE button at ") then hub = l end end
    check(hub and hub:find("^PE button at 17, [%d.]+ %(was 10, 162%)$"), "PE button line: " .. tostring(hub))
    for _, l in ipairs(TM.lines(c)) do check(#l <= 190, "a line too long: " .. l) end
    local c2, PE2 = TM.client({ cvar = "0" })
    choose(c2, PE2, "b22Timers", 1)
    check(TM.logged(c2, "the game's timers are switched off"), "off not logged")
    eq(c2.world.cvars.cooldownViewerEnabled, "0", "the game's switch was changed")
    eq(#c2:callsTo("C_CVar.SetCVar"), 0, "a game setting was written")
    local c3, PE3 = TM.client()
    choose(c3, PE3, "b22Timers", 1)
    check(TM.logged(c3, "the game's timers are switched not readable"), "not readable not logged")
end)

test("0.22.0 timers: without Slim bars the row writes nothing, asks for no reload, and its name says why", function()
    local c, PE, m = TM.client({ slim = 0 })
    local row = optRow(PE, "b22Timers")
    eq(row.label, "Place the game's timers (reload)")
    eq(row.value(m), "needs Slim bars")
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "b22Timers", 1)
    choose(c, PE, "b22BarsSide", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves, "written without Slim bars")
    eq(reloadReason(PE), nil)
    eq(m.opts.b22TimersBefore, nil)
    eq(m.opts.b22HubCleared, nil)
    check(TM.logged(c, "nothing placed: needs Slim bars (Slim bars are Off)"), "not said in the log")
    for i = 1, 4 do eq(TM.timer(c, i).anchorInfo.offsetY, ({ 310, 240, 370, 430 })[i]) end
    -- With Slim bars On the name has no note.
    local _, _, m2 = TM.client()
    eq(row.value(m2), nil)
    c:assertClean()
end)

test("0.22.0 timers: turned On in a fight, the layout is written when the fight ends; with Edit Mode open the row is put back", function()
    local c, PE = TM.client()
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    c:enterCombat()
    choose(c, PE, "b22Timers", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves, "written in a fight")
    eq(TM.timer(c, 1).anchorInfo.offsetY, 310)
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(TM.timer(c, 1).anchorInfo.offsetY, 35)
    local c2, PE2, m2 = TM.client()
    c2.world.editMode = true
    local saves2 = #c2:callsTo("C_EditMode.SaveLayouts")
    choose(c2, PE2, "b22Timers", 1)
    eq(m2.opts.b22Timers, 0, "the row is put back")
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), saves2)
end)

test("0.22.0 timers: the PE button's own move is cleared once, when the timers are first placed", function()
    local ui = { size = "medium", hubPos = "LEFT", moved = { hub = { x = 30, y = -20 } } }
    -- Without Slim bars nothing is placed, so nothing is cleared.
    local c0, PE0, m0 = TM.client({ slim = 0, ui = ui })
    choose(c0, PE0, "b22Timers", 1)
    eq(PE0.db.ui.moved.hub, { x = 30, y = -20 })
    eq(m0.opts.b22HubCleared, nil)
    -- Slim bars On: the first On clears it.
    local c, PE, m = TM.client({ ui = { size = "medium", hubPos = "LEFT", moved = { hub = { x = 30, y = -20 } } } })
    choose(c, PE, "b22Timers", 1)
    eq(PE.db.ui.moved.hub, nil, "the move was not cleared")
    eq(m.opts.b22HubCleared, 1)
    check(TM.logged(c, "the PE button's own move was cleared, once: it goes to its new spot"), "not logged")
    -- Moved again, Off and On again: kept.
    PE.db.ui.moved.hub = { x = 12, y = 4 }
    choose(c, PE, "b22Timers", 0)
    choose(c, PE, "b22Timers", 1)
    eq(PE.db.ui.moved.hub, { x = 12, y = 4 }, "cleared a second time")
    -- Slim bars turned On while the row is On: the first placement then clears it.
    local c2, PE2, m2 = TM.client({ slim = 0, ui = { size = "medium", hubPos = "LEFT", moved = { hub = { x = 30, y = -20 } } } })
    choose(c2, PE2, "b22Timers", 1)
    choose(c2, PE2, "slim", 1)
    eq(PE2.db.ui.moved.hub, nil)
    eq(m2.opts.b22HubCleared, 1)
    eq(TM.timer(c2, 1).anchorInfo.offsetY, 35, "Slim bars On wrote the timers")
end)

test("0.22.0 timers: while placed the PE button takes its new spot at once, centred for its own size", function()
    local c, PE, m = TM.client()
    local function spot() local p, _, _, x, y = PE.Hub.button:GetPoint(1) return p, x, y end
    eq({ spot() }, { "BOTTOMLEFT", 10, 162 })
    choose(c, PE, "b22Timers", 1)
    local size = PE.UI:Metrics().hub
    local p, x, y = spot()
    -- 0.23.0 (spec item 4): under the hints box, its top 201 down.
    eq({ p, x }, { "BOTTOMLEFT", 17 })
    near(y, 768 - 201 - size, "its top 201 down")
    choose(c, PE, "b22Timers", 0)
    eq({ spot() }, { "BOTTOMLEFT", 10, 162 })
end)

---------------------------------------------------------------------------
-- 0.22.0 (spec item 7, row b22More): the game's own cast bar and focus frame join our layout at
-- the spots the Gamepad preset gives them, so the Arrange window can list and move them.
-- Mainline/EditModePresetLayouts.lua:1289-1298 (CastBar: BOTTOM on GamepadMainActionBarFrame's
-- TOP, 0, 20) and 1326-1335 (Focus: BOTTOMLEFT on UIParent's BOTTOM, 386, 316).
---------------------------------------------------------------------------
local MC = { CAST = "your cast bar", FOCUS = "focus frame", SYS_CAST = 1, FOCUS_INDEX = 3 }

function MC.opts(more)
    local o = { arrange = 1, offsets = {}, charOffsets = {} }
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end

function MC.list(list)
    local out = {}
    for _, p in ipairs(list) do
        if p.system == "CastBar" or (p.system == "UnitFrame" and p.index == "Focus") then out[#out + 1] = p end
    end
    return out
end

-- The stand-in client with ours built and active; the row's value and options as given.
function MC.client(o)
    o = o or {}
    local ctrl = { arrange = 1, arrangeBase = 2, offsets = o.offsets }
    for k, v in pairs(o.rows or {}) do ctrl[k] = v end
    local c, PE = layoutClient({}, 3, { saved = { options = { ctrlLayout = ctrl }, debug = { on = true } } })
    PE:SetDebug(true)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE, PE:GetModule("ctrlLayout")
end

function MC.cast(c) return TM.entry(ours(c), MC.SYS_CAST) end
function MC.focus(c) return TM.entry(ours(c), SYS.UnitFrame, MC.FOCUS_INDEX) end

function MC.lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (arrange: .*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

function MC.logged(c, text)
    for _, l in ipairs(MC.lines(c)) do if l == text then return true end end
    return false
end

function MC.spot(e)
    local a = e.anchorInfo
    return { a.point, a.relativeTo, a.relativePoint, a.offsetX, a.offsetY }
end

test("0.22.0 more: row Off places nothing and lists nothing; the plan is 0.21.0's", function()
    local Plan = TM.plan({ b22More = 0 })
    local o = MC.opts()
    eq(#MC.list(Plan.Pieces(o)), 0, "a piece with the row Off")
    local r = Plan.Rects(o)
    eq(r[MC.CAST], nil)
    eq(r[MC.FOCUS], nil)
    for _, k in ipairs(Plan.Pending(MC.opts({ offsets = { [MC.CAST] = { x = 5, y = 5 } } }))) do
        check(Plan.ARRANGE_BY[k].when ~= "more", k .. " pending with the row Off")
    end
    -- The same with the row On and everything else as it is: only these two are new.
    local On = TM.plan({ b22More = 1 })
    local off, on = Plan.Pieces(o), On.Pieces(o)
    eq(#on, #off + 2)
    for i = 1, #off do eq(on[i], off[i], "piece " .. i .. " changed") end
    -- A number or nil (callers that pass a Spell panel size) never places them.
    eq(#MC.list(On.Pieces(nil)), 0)
    eq(#MC.list(On.Pieces(100)), 0)
end)

test("0.22.0 more: row On, both pieces at the preset's spots, their rectangles, and a saved offset moves them", function()
    local Plan = TM.plan({ b22More = 1 })
    local list = Plan.Pieces(MC.opts())
    local cast, focus = piece(list, "CastBar"), piece(list, "UnitFrame", "Focus")
    check(cast and focus, "a piece is missing")
    eq(cast.anchor, { point = "BOTTOM", relativeTo = "GamepadMainActionBarFrame", relativePoint = "TOP", x = 0, y = 20 })
    eq(focus.anchor, { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOM", x = 386, y = 316 })
    eq({ cast.moved, focus.moved, cast.settings, focus.settings }, { true, true, nil, nil })
    eq({ cast.arrange, cast.dx, cast.dy }, { MC.CAST, 0, 0 })
    eq({ focus.arrange, focus.dx, focus.dy }, { MC.FOCUS, 0, 0 })
    -- Rectangles from the screen's bottom centre: the bar 208 by 11 over the bar frame's top
    -- (110 + 202) + 20; the small focus frame 232 * 0.75 by 100 * 0.75 at its corner.
    local r = Plan.Rects(MC.opts())
    eq(r[MC.CAST], { -104, 332, 104, 343 })
    eq(r[MC.FOCUS], { 386, 316, 560, 391 })
    -- A saved offset (kind "apply": the Edit Mode pieces' store) moves the spot and the rectangle.
    local o = MC.opts({ offsets = { [MC.CAST] = { x = 7, y = -3 }, [MC.FOCUS] = { x = -20, y = 11 } } })
    local moved = Plan.Pieces(o)
    eq({ piece(moved, "CastBar").anchor.x, piece(moved, "CastBar").anchor.y }, { 7, 17 })
    eq({ piece(moved, "UnitFrame", "Focus").anchor.x, piece(moved, "UnitFrame", "Focus").anchor.y }, { 366, 327 })
    eq({ piece(moved, "UnitFrame", "Focus").dx, piece(moved, "UnitFrame", "Focus").dy }, { -20, 11 })
    local rm = Plan.Rects(o)
    eq(rm[MC.CAST], { -97, 329, 111, 340 })
    eq(rm[MC.FOCUS], { 366, 327, 540, 402 })
    -- The pieces are pending once an offset is saved and not yet written.
    local pend = {}
    for _, k in ipairs(Plan.Pending(o)) do pend[k] = true end
    check(pend[MC.CAST] and pend[MC.FOCUS], "not pending")
    -- Each piece alone is Arrange's: listed, kind apply, one rectangle, not twinned.
    for _, k in ipairs({ MC.CAST, MC.FOCUS }) do
        local def = Plan.ARRANGE_BY[k]
        eq({ def.kind, def.when, def.twin, def.rects }, { "apply", "more", nil, { k } })
    end
    eq(Plan.ARRANGE_BY[MC.CAST].label, "Your cast bar")
    eq(Plan.ARRANGE_BY[MC.FOCUS].label, "Focus frame")
    -- A piece the player had moved in Edit Mode is left alone: not written, no rectangle, not pending.
    local alone = MC.opts({ b22MoreAlone = { [MC.FOCUS] = true }, offsets = { [MC.FOCUS] = { x = 4, y = 4 } } })
    eq(piece(Plan.Pieces(alone), "UnitFrame", "Focus"), nil)
    check(piece(Plan.Pieces(alone), "CastBar") ~= nil, "the other piece went too")
    eq(Plan.Rects(alone)[MC.FOCUS], nil)
    for _, k in ipairs(Plan.Pending(alone)) do check(k ~= MC.FOCUS, "pending though left alone") end
end)

test("0.22.0 more: Plan.Apply writes the two entries, and leaves them out on a game without them", function()
    local Plan = TM.plan({ b22More = 1 })
    local e = fakeEnums()
    local function layout()
        return { systems = {
            { system = e.system.CastBar, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOM", relativeTo = "GamepadMainActionBarFrame", relativePoint = "TOP", offsetX = 0, offsetY = 20 } },
            { system = e.system.UnitFrame, systemIndex = 3, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 386, offsetY = 316 } },
        } }
    end
    local l = layout()
    eq(Plan.Apply(l, MC.list(Plan.Pieces(MC.opts({ offsets = { [MC.FOCUS] = { x = 10, y = 0 } } }))), e), 2)
    eq(MC.spot(l.systems[1]), { "BOTTOM", "GamepadMainActionBarFrame", "TOP", 0, 20 })
    eq(MC.spot(l.systems[2]), { "BOTTOMLEFT", "UIParent", "BOTTOM", 396, 316 })
    eq({ l.systems[1].isInDefaultPosition, l.systems[2].isInDefaultPosition }, { false, false })
    local e2 = fakeEnums()
    e2.system.CastBar, e2.index.UnitFrame.Focus = nil, nil
    local l2 = layout()
    eq(Plan.Apply(l2, MC.list(Plan.Pieces(MC.opts())), e2), 0)
    eq(l2, layout())
end)

test("0.22.0 more: On writes both at the preset's spots and asks for the reload; Off puts back what was there", function()
    local c, PE, m = MC.client()
    local castBefore, focusBefore = deepCopy(MC.cast(c)), deepCopy(MC.focus(c))
    eq(MC.spot(castBefore), { "BOTTOM", "GamepadMainActionBarFrame", "TOP", 0, 20 }, "the preset's spot before")
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "b22More", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1, "one write")
    eq(reloadReason(PE), RELOAD)
    -- Nothing moves: the same spot, now held as the layout's own.
    eq(MC.spot(MC.cast(c)), MC.spot(castBefore))
    eq(MC.spot(MC.focus(c)), MC.spot(focusBefore))
    eq({ MC.cast(c).isInDefaultPosition, MC.focus(c).isInDefaultPosition }, { false, false })
    check(type(m.opts.b22MoreBefore) == "table" and #m.opts.b22MoreBefore == 2, "what was there is kept")
    eq(m.opts.b22MoreAlone, nil)
    for _, line in ipairs({ "arrange: " .. MC.CAST .. " joined the layout at 0, 20", "arrange: " .. MC.FOCUS .. " joined the layout at 386, 316" }) do
        check(MC.logged(c, line), "not logged: " .. line .. "\n" .. table.concat(MC.lines(c), "\n"))
    end
    -- Off: the two entries exactly as they were, and nothing else touched.
    m:CancelReload()
    choose(c, PE, "b22More", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 2)
    eq(reloadReason(PE), RELOAD)
    eq(MC.cast(c), castBefore, "the cast bar put back")
    eq(MC.focus(c), focusBefore, "the focus frame put back")
    eq(m.opts.b22MoreBefore, nil)
    -- Off again: nothing written.
    m:CancelReload()
    choose(c, PE, "b22More", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 2)
    eq(reloadReason(PE), nil)
    c:assertClean()
end)

test("0.22.0 more: a saved offset is written and a move in Arrange follows; the row Off at the start writes nothing", function()
    local c, PE, m = MC.client({ offsets = { [MC.FOCUS] = { x = 10, y = -6 } } })
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    -- Off with offsets saved: nothing of the two is written (the Arrange rows are not listed).
    eq(MC.spot(MC.focus(c)), { "BOTTOMLEFT", "UIParent", "BOTTOM", 386, 316 })
    choose(c, PE, "b22More", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(MC.spot(MC.focus(c)), { "BOTTOMLEFT", "UIParent", "BOTTOM", 396, 310 }, "the saved offset counts")
    eq(MC.spot(MC.cast(c)), { "BOTTOM", "GamepadMainActionBarFrame", "TOP", 0, 20 })
    -- The write is noted, so the offset is not pending any more.
    local Plan = PE.LayoutPlan
    for _, k in ipairs(Plan.Pending(m.opts)) do check(k ~= MC.FOCUS, "still pending") end
    c:assertClean()
end)

test("0.22.0 more: a piece the player moved in Edit Mode is left alone, written for the other, logged, and not put back by Off", function()
    local c, PE, m = MC.client()
    -- The player moved the focus frame in Edit Mode: 12 right, 8 up.
    local entry = MC.focus(c)
    entry.anchorInfo.offsetX, entry.anchorInfo.offsetY = 398, 324
    entry.isInDefaultPosition = false
    local moved = deepCopy(entry)
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "b22More", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(MC.focus(c), moved, "the player's own move was written over")
    eq({ MC.cast(c).isInDefaultPosition, MC.spot(MC.cast(c)) }, { false, { "BOTTOM", "GamepadMainActionBarFrame", "TOP", 0, 20 } })
    eq(m.opts.b22MoreAlone, { [MC.FOCUS] = true })
    check(#m.opts.b22MoreBefore == 1, "only the cast bar was kept")
    check(MC.logged(c, "arrange: " .. MC.FOCUS .. " left alone: the player moved it in Edit Mode"), "not logged\n" .. table.concat(MC.lines(c), "\n"))
    check(not MC.logged(c, "arrange: " .. MC.FOCUS .. " joined the layout at 386, 316"), "logged as joined")
    check(MC.logged(c, "arrange: " .. MC.CAST .. " joined the layout at 0, 20"), "the other not logged as joined")
    -- It is not in the plan, the rectangles or Arrange's pending list while it is left alone.
    local view = PE.LayoutPlan
    eq(piece(view.Pieces(m.opts), "UnitFrame", "Focus"), nil)
    eq(view.Rects(m.opts)[MC.FOCUS], nil)
    -- Off: the cast bar back as it was, the focus frame still the player's.
    local castPreset = { "BOTTOM", "GamepadMainActionBarFrame", "TOP", 0, 20 }
    m:CancelReload()
    choose(c, PE, "b22More", 0)
    eq(MC.spot(MC.cast(c)), castPreset)
    eq(MC.cast(c).isInDefaultPosition, true, "the cast bar is the preset's again")
    eq(MC.focus(c), moved, "the player's move was lost")
    eq(m.opts.b22MoreAlone, nil)
    eq(m.opts.b22MoreBefore, nil)
    c:assertClean()
end)

test("0.22.0 more: turned On in a fight, written when the fight ends; with Edit Mode open the row is put back", function()
    local c, PE = MC.client()
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    c:enterCombat()
    choose(c, PE, "b22More", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves, "written in a fight")
    eq(MC.cast(c).isInDefaultPosition, true)
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(MC.cast(c).isInDefaultPosition, false)
    local c2, PE2, m2 = MC.client()
    c2.world.editMode = true
    local saves2 = #c2:callsTo("C_EditMode.SaveLayouts")
    choose(c2, PE2, "b22More", 1)
    eq(m2.opts.b22More, 0, "the row is put back")
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), saves2)
end)

test("0.22.0 more: a layout built or started over with the row On holds both pieces, and forgets what was left alone", function()
    local c, PE, m = MC.client({ rows = { b22More = 1 } })
    eq(MC.spot(MC.cast(c)), { "BOTTOM", "GamepadMainActionBarFrame", "TOP", 0, 20 })
    eq(MC.cast(c).isInDefaultPosition, false, "written when built")
    eq(MC.focus(c).isInDefaultPosition, false)
    check(type(m.opts.b22MoreBefore) == "table" and #m.opts.b22MoreBefore == 2, "the preset's entries are kept")
    m.opts.b22MoreAlone = { [MC.FOCUS] = true }
    tapStartOver(c, PE) -- the first tap asks, the second one does it
    tapStartOver(c, PE)
    eq(m.opts.b22MoreAlone, nil, "start over forgets it")
    eq(MC.focus(c).isInDefaultPosition, false)
end)

test("0.22.0 more: the row is a batch row that asks for a reload", function()
    local _, PE = MC.client()
    eq(optRow(PE, "b22More").label, "Arrange: cast bar and focus frame (reload)")
end)

---------------------------------------------------------------------------
-- 0.22.0 (spec item 6, row b22Menu): the game's invisible target frame is written 174 higher while
-- Slim bars are On, so the target's menu (pinned to its right edge, TargetFrame.lua:674-676)
-- opens above the tooltip corner.
---------------------------------------------------------------------------
local MN = { PLAYER = 1, TARGET = 2, PET = 8 }

function MN.opts(size, more)
    local o = { slim = 1, arrange = 1, offsets = {}, charOffsets = {}, panelSize = size or 100 }
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end

function MN.spot(e)
    local a = e.anchorInfo
    return { a.point, a.relativeTo, a.relativePoint, a.offsetX, a.offsetY }
end

function MN.target(c) return TM.entry(ours(c), SYS.UnitFrame, MN.TARGET) end

function MN.client(rows)
    local ctrl = { arrange = 1, arrangeBase = 2, slim = 1 }
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    local c, PE = layoutClient({}, 3, { saved = { options = { ctrlLayout = ctrl }, debug = { on = true } } })
    PE:SetDebug(true)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE, PE:GetModule("ctrlLayout")
end

function MN.logs(c, pattern)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (target menu: .*)$")
        if text and text:find(pattern) then out[#out + 1] = text end
    end
    return out
end

test("0.22.0 menu: with Slim bars Off the row changes nothing, nor any rectangle, at every Spell panel size, b22Panels Off and On", function()
    for _, panels in ipairs({ 0, 1 }) do
        for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
            for _, slim in ipairs({ 0, 1 }) do
                local o = MN.opts(size, { slim = slim })
                local Off = TM.plan({ b22Menu = 0, b22Panels = panels })
                local On = TM.plan({ b22Menu = 1, b22Panels = panels })
                -- Plan.Rects does not hold the unit frames while Slim bars are On; the row changes no rectangle.
                eq(On.Rects(o), Off.Rects(o), "rectangles, slim " .. slim .. " size " .. size)
                if slim == 0 then eq(On.Pieces(o), Off.Pieces(o), "pieces, size " .. size .. " panels " .. panels) end
            end
        end
    end
end)

test("0.22.0 menu: row On with Slim bars On lifts only the target frame, by 174, at every size and with b22Panels Off and On", function()
    for _, panels in ipairs({ 0, 1 }) do
        for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
            local Off = TM.plan({ b22Menu = 0, b22Panels = panels })
            local o = MN.opts(size)
            local off = Off.Pieces(o)
            local On = TM.plan({ b22Menu = 1, b22Panels = panels })
            local on = On.Pieces(o)
            eq(#on, #off)
            for i = 1, #off do
                local a, b = off[i], on[i]
                if a.system == "UnitFrame" and a.index == "Target" then
                    eq(b.anchor.x, a.anchor.x, "x of the target frame, size " .. size)
                    eq(b.anchor.y, a.anchor.y + 174, "y of the target frame, size " .. size)
                    eq({ b.anchor.point, b.anchor.relativeTo, b.anchor.relativePoint }, { a.anchor.point, a.anchor.relativeTo, a.anchor.relativePoint })
                    eq(b.settings, a.settings)
                else
                    eq(b, a, "piece " .. i .. " changed at size " .. size)
                end
            end
        end
    end
    local Plan = TM.plan({ b22Menu = 1 })
    eq(Plan.MENU_LIFT, 174)
    -- 56 becomes 230 at 100%.
    eq(piece(Plan.Pieces(MN.opts(100)), "UnitFrame", "Target").anchor.y, 230)
    eq(piece(TM.plan({ b22Menu = 0 }).Pieces(MN.opts(100)), "UnitFrame", "Target").anchor.y, 56)
    -- A saved Arrange offset of the target frame is not part of the lift (it is not listed with Slim bars On).
    eq(piece(Plan.Pieces(MN.opts(nil)), "UnitFrame", "Player").anchor.y, 56)
end)

test("0.22.0 menu: a Spell panel size number or nil never lifts the frame", function()
    local Plan = TM.plan({ b22Menu = 1 })
    eq(piece(Plan.Pieces(nil), "UnitFrame", "Target").anchor.y, 56)
end)

test("0.22.0 menu: On writes the target frame higher and asks for the reload; Off puts it back; the log says both", function()
    local c, PE, m = MN.client()
    local before = deepCopy(MN.target(c))
    local player, pet = deepCopy(TM.entry(ours(c), SYS.UnitFrame, MN.PLAYER)), deepCopy(TM.entry(ours(c), SYS.UnitFrame, MN.PET))
    local x, y = before.anchorInfo.offsetX, before.anchorInfo.offsetY
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "b22Menu", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1, "one write")
    eq(reloadReason(PE), RELOAD)
    eq(MN.target(c).anchorInfo.offsetX, x)
    eq(MN.target(c).anchorInfo.offsetY, y + 174)
    eq(TM.entry(ours(c), SYS.UnitFrame, MN.PLAYER), player, "the player frame moved")
    eq(TM.entry(ours(c), SYS.UnitFrame, MN.PET), pet, "the pet frame moved")
    eq(#MN.logs(c, "^target menu: the game's target frame written at " .. x .. ", " .. (y + 174) .. " %(was " .. x .. ", " .. y .. "%)$"), 1,
        table.concat(MN.logs(c, ""), "\n"))
    m:CancelReload()
    choose(c, PE, "b22Menu", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 2)
    eq(reloadReason(PE), RELOAD)
    eq(MN.target(c), before, "put back exactly")
    c:assertClean()
end)

test("0.22.0 menu: with Slim bars Off the row leaves the target frame where it was", function()
    local c, PE, m = MN.client({ slim = 0 })
    local before = deepCopy(MN.target(c))
    choose(c, PE, "b22Menu", 1)
    eq(MN.target(c), before, "lifted with Slim bars Off")
    m:CancelReload()
    choose(c, PE, "b22Menu", 0)
    eq(MN.target(c), before)
end)

test("0.22.0 menu: turned On in a fight, written when the fight ends; with Edit Mode open the row is put back", function()
    local c, PE = MN.client()
    local y = MN.target(c).anchorInfo.offsetY
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    c:enterCombat()
    choose(c, PE, "b22Menu", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves, "written in a fight")
    eq(MN.target(c).anchorInfo.offsetY, y)
    c:leaveCombat()
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(MN.target(c).anchorInfo.offsetY, y + 174)
    local c2, PE2, m2 = MN.client()
    c2.world.editMode = true
    local saves2 = #c2:callsTo("C_EditMode.SaveLayouts")
    choose(c2, PE2, "b22Menu", 1)
    eq(m2.opts.b22Menu, 0, "the row is put back")
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), saves2)
end)

test("0.22.0 menu: a layout built with the row On holds the lifted spot, and turning Slim bars off or on follows", function()
    local c, PE, m = MN.client({ b22Menu = 1 })
    local y = MN.target(c).anchorInfo.offsetY
    local c0, PE0 = MN.client()
    eq(y, MN.target(c0).anchorInfo.offsetY + 174, "built lifted")
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "slim", 0)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(MN.target(c).anchorInfo.offsetY, y - 174, "Slim bars Off: the game's frame is where it was")
    eq(reloadReason(PE), RELOAD)
    m:CancelReload()
    choose(c, PE, "slim", 1)
    eq(reloadReason(PE), RELOAD)
    eq(MN.target(c).anchorInfo.offsetY, y, "Slim bars On: lifted again")
end)

test("0.22.0 menu: row and Slim bars both turned Off in a fight, in either order, leave the frame unlifted and ask for the reload", function()
    for _, order in ipairs({ { "slim", "row" }, { "row", "slim" } }) do
        local c, PE, m = MN.client({ b22Menu = 1, slim = 1 })
        local lifted = MN.target(c).anchorInfo.offsetY
        local c0 = MN.client()
        local y0 = MN.target(c0).anchorInfo.offsetY
        eq(lifted, y0 + 174, "built lifted")
        m:CancelReload()
        c:enterCombat()
        for _, what in ipairs(order) do
            if what == "slim" then choose(c, PE, "slim", 0) else choose(c, PE, "b22Menu", 0) end
        end
        eq(MN.target(c).anchorInfo.offsetY, lifted, "written in a fight")
        c:leaveCombat()
        c:advance(0.1)
        eq(MN.target(c).anchorInfo.offsetY, y0, order[1] .. " then " .. order[2])
        eq(reloadReason(PE), RELOAD, order[1] .. " then " .. order[2])
        c:assertClean()
    end
end)

test("0.22.0 menu: row and Slim bars both turned On in a fight, in either order, lift the frame once the fight ends", function()
    for _, order in ipairs({ { "slim", "row" }, { "row", "slim" } }) do
        local c, PE, m = MN.client({ b22Menu = 0, slim = 0 })
        local y0 = MN.target(c).anchorInfo.offsetY
        c:enterCombat()
        for _, what in ipairs(order) do
            if what == "slim" then choose(c, PE, "slim", 1) else choose(c, PE, "b22Menu", 1) end
        end
        eq(MN.target(c).anchorInfo.offsetY, y0, "written in a fight")
        c:leaveCombat()
        c:advance(0.1)
        eq(MN.target(c).anchorInfo.offsetY, y0 + 174, order[1] .. " then " .. order[2])
        eq(reloadReason(PE), RELOAD)
        c:assertClean()
    end
end)

test("0.22.0 menu: Slim bars Off, then the row Off, in a fight, after both were On (the reviewer's order, one more time with a later On)", function()
    local c, PE, m = MN.client({ b22Menu = 1, slim = 1 })
    local c0 = MN.client()
    local y0 = MN.target(c0).anchorInfo.offsetY
    c:enterCombat()
    choose(c, PE, "slim", 0)
    choose(c, PE, "b22Menu", 0)
    choose(c, PE, "slim", 1) -- Slim bars back On with the row Off: still not lifted
    c:leaveCombat()
    c:advance(0.1)
    eq(MN.target(c).anchorInfo.offsetY, y0)
end)

test("0.22.0 menu: the row is a batch row that asks for a reload", function()
    local _, PE = MN.client()
    check(optRow(PE, "b22Menu") ~= nil, "no row")
    eq(optRow(PE, "b22Menu").label:sub(-9), " (reload)")
end)

---------------------------------------------------------------------------
-- 0.22.0 (spec item 9, row b22OwnLayout): a layout for each character, named after it
---------------------------------------------------------------------------

local OL = {
    NOTE = "Pocket Essentials uses its own screen layout for this character. Your own layouts are not changed. "
        .. "Turning Controller layout off puts back the one you had.",
    OLD = "The older shared layout \"Pocket Essentials\" is no longer used and can be deleted in Edit Mode.",
    FIVE = "This character already has five layouts of its own, so the shared layout \"Pocket Essentials\" stays in use.",
    NOT_KEPT = "The game did not keep this character's own layout, so the shared layout \"Pocket Essentials\" stays in use. "
        .. "Turn the row off and on again to try once more.",
    NO_NAME = "This character's name could not be read, so the shared layout \"Pocket Essentials\" stays in use.",
    OWN = "Forgot Shards -PE",
}

-- A client logged in with the row as given (o.row, default On), the feature saved as o.on, the
-- character "Forgot Shards" (o.first / o.last; false: none), the Debug log on.
function OL.client(o)
    o = o or {}
    local saved = o.saved or { options = { ctrlLayout = { b22OwnLayout = o.row == nil and 1 or o.row, slim = o.slim } } }
    saved.debug = saved.debug or { on = true }
    saved.debug.on = true
    if o.on ~= nil then
        saved.enabled = saved.enabled or {}
        saved.enabled.ctrlLayout = o.on
    end
    local c, PE = T.new({ gamepadUI = true, saved = saved, savedChar = o.char, setup = function(c2)
        c2.world.layouts = o.layouts or { layouts = o.list or {}, activeLayout = o.active or 3 }
        if o.first == false then c2.world.playerName = nil else c2.world.playerName = o.first or "Forgot" end
        if o.last == false then c2.world.playerSurname = nil else c2.world.playerSurname = o.last or "Shards" end
        if o.setup then o.setup(c2) end
    end })
    return c, PE, PE:GetModule("ctrlLayout")
end

-- The next login of the same character and account, with the layouts the last client left.
function OL.relogin(c, o)
    o = o or {}
    local db = rawget(c.env, "PocketEssentialsDB")
    if o.row ~= nil then db.options.ctrlLayout.b22OwnLayout = o.row end
    if o.on ~= nil then db.enabled.ctrlLayout = o.on end
    return OL.client({ saved = db, char = charDB(c), layouts = c.world.layouts, first = o.first, last = o.last, setup = o.setup })
end

function OL.lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: layout: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

function OL.logged(c, text)
    for _, l in ipairs(OL.lines(c)) do if l == text then return true end end
    return false
end

function OL.find(c, name, layoutType)
    for i, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == name and (layoutType == nil or l.layoutType == layoutType) then return l, i + 3 end
    end
    return nil
end

function OL.chatCount(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line == text then n = n + 1 end end
    return n
end

function OL.status(PE)
    local s = PE:GetModule("ctrlLayout"):status()
    return type(s) == "table" and s or { s }
end

function OL.has(list, text)
    for _, l in ipairs(list) do if l == text then return true end end
    return false
end

test("0.22.0 own layout: the name is the first name, the surname and \" -PE\", 30 at most, the first name cut first", function()
    local Plan = plan()
    eq(Plan.LayoutName("Forgot", "Shards"), "Forgot Shards -PE")
    eq(Plan.LayoutName("Rogmar", nil), "Rogmar -PE")
    eq(Plan.LayoutName("Rogmar", ""), "Rogmar -PE")
    local twelve = Plan.LayoutName("Abcdefghijkl", "Mnopqrstuvwx")
    eq(twelve, "Abcdefghijkl Mnopqrstuvwx -PE")
    eq(#twelve, 29, "two names of 12 letters")
    -- 16 and 6 letters make 27 with the tag: whole.
    eq(Plan.LayoutName("Abcdefghijklmnop", "Shards"), "Abcdefghijklmnop Shards -PE")
    -- 20 and 6 make 31: the first name loses one letter, the surname and the tag stay.
    local cut = Plan.LayoutName("Abcdefghijklmnopqrst", "Shards")
    eq(cut, "Abcdefghijklmnopqrs Shards -PE")
    eq(#cut, 30)
    eq(Plan.LayoutName("Forgot", string.rep("s", 24)), "F " .. string.rep("s", 24) .. " -PE", "one letter of the first name fits")
    eq(Plan.LayoutName("Forgot", string.rep("s", 25)), string.rep("s", 25) .. " -PE", "no room left for the first name")
    eq(Plan.LayoutName("Forgot", string.rep("s", 26)), string.rep("s", 26) .. " -PE", "the surname alone just fits")
    local long = Plan.LayoutName("Forgot", string.rep("s", 40))
    eq(long, string.rep("s", 26) .. " -PE", "only a surname too long by itself is cut")
    eq(#long, 30)
    eq(Plan.LayoutName(string.rep("f", 40), nil), string.rep("f", 26) .. " -PE")
    eq(Plan.LayoutName(nil, "Shards"), "Shards -PE")
    eq(Plan.LayoutName("", "Shards"), "Shards -PE")
    eq(Plan.LayoutName(nil, nil), nil, "no name at all: nothing")
    eq(Plan.LayoutName("", ""), nil)
    eq(Plan.LayoutName(7, {}), nil, "not names")
    -- Letters of two bytes: cut at whole letters, the whole never over 30 bytes.
    local u = Plan.LayoutName(string.rep("\195\169", 14), "Shards")
    check(#u <= 30, "over 30: " .. #u)
    eq(u:sub(-11), " Shards -PE")
    eq(u:sub(1, #u - 11), string.rep("\195\169", 9), "whole letters kept")
end)

test("0.22.0 own layout: with the row Off nothing is per character: the shared account layout, the account's offsets", function()
    local c, PE, m = OL.client({ row = 0 })
    check(rawequal(m.opts, PE.db.options.ctrlLayout), "the options table is not the saved one")
    switchOn(c, PE)
    local shared = OL.find(c, NAME, 1)
    check(shared ~= nil, "the shared layout was not made")
    eq(#c.world.layouts.layouts, 1)
    eq(OL.find(c, OL.OWN), nil)
    eq(charDB(c).ctrlOwn, nil, "a per-character record")
    eq(PE.db.options.ctrlLayout.template, 5, "the template is not the account's")
    for _, l in ipairs(OL.lines(c)) do check(l:find("^active at login ") ~= nil, "a layout line with the row Off: " .. l) end
    check(not OL.has(OL.status(PE), OL.NOTE), "the note with the row Off")
    eq(OL.chatCount(c, OL.NOTE), 0)
    c:assertClean()
end)

test("0.22.0 own layout: switched on, a Character layout named after the character, built fresh from the preset, made active", function()
    -- A Gamepad account layout of the player's own is active: it is not the base, the preset is.
    local mine = saved("Mine", 1, 1)
    local c, PE, m = OL.client({ list = { saved("A1"), mine, saved("C1", 2) }, active = 5 })
    switchOn(c, PE)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature did not stay on")
    local saves = c:callsTo("C_EditMode.SaveLayouts")
    eq(#saves, 1, "SaveLayouts calls")
    local list = saves[1].args[1].layouts
    eq(#list, 7, "presets, the three saved, ours")
    eq(list[6].layoutName, "C1")
    local own = list[7]
    eq(own.layoutName, OL.OWN)
    eq(own.layoutType, 2, "Character")
    eq(own.interfaceStyle, 1, "Gamepad")
    eq(#own.systems, #list[3].systems, "built from the Gamepad preset")
    eq(own.systems[1].anchorInfo, { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = -6, offsetY = 0 })
    local added = c:callsTo("C_EditMode.OnLayoutAdded")
    eq({ added[1].args[1], added[1].args[2], added[1].args[3] }, { 7, true, false }, "after the last character layout")
    eq(c.world.layouts.activeLayout, 7)
    eq(OL.find(c, NAME), nil, "the shared layout was made")
    eq(c.world.layouts.layouts[2], mine, "the player's own layout changed")
    eq(prev(PE).name, "Mine")
    eq(prev(PE).layoutType, 1)
    eq(reloadReason(PE), RELOAD)
    check(OL.logged(c, 'made "Forgot Shards -PE" for this character from the default setup'), table.concat(OL.lines(c), "\n"))
    eq(OL.chatCount(c, OL.NOTE), 1, "the note in chat")
    local st = OL.status(PE)
    eq(st[1], USING)
    check(OL.has(st, OL.NOTE), "no note on the tab")
    check(not OL.has(st, OL.OLD), "the old shared layout named while there is none")
    -- What our layout was built with is this character's, not the account's.
    eq(charDB(c).ctrlOwn.name, OL.OWN)
    eq(charDB(c).ctrlOwn.template, 5)
    eq(m.opts.template, 5)
    eq(PE.db.options.ctrlLayout.template, nil, "written into the account's options")
    -- With no layout of the player's own before it, the first one is right after the account ones.
    local c2, PE2 = OL.client({ list = { saved("A1") }, active = 3 })
    switchOn(c2, PE2)
    eq(c2:callsTo("C_EditMode.OnLayoutAdded")[1].args[1], 5)
    local c3, PE3 = OL.client({ list = {}, active = 3, last = false, first = "Rogmar" })
    switchOn(c3, PE3)
    eq(c3:callsTo("C_EditMode.OnLayoutAdded")[1].args[1], 4)
    eq(c3.world.layouts.layouts[1].layoutName, "Rogmar -PE")
    c:assertClean()
end)

test("0.22.0 own layout: a character on the shared layout gets its own at the next login; the shared one is kept, the layout to go back to too", function()
    local c, PE = OL.client({ row = 0 })
    switchOn(c, PE)
    local shared = deepCopy(OL.find(c, NAME, 1))
    eq(prev(PE).preset, 2)
    local c2, PE2 = OL.relogin(c, { row = 1 })
    check(PE2:IsModuleEnabled("ctrlLayout"), "not on")
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1)
    local own, index = OL.find(c2, OL.OWN, 2)
    check(own ~= nil, "no own layout")
    eq(index, 5, "after the shared one")
    eq(c2.world.layouts.activeLayout, 5)
    eq(OL.find(c2, NAME, 1), shared, "the shared layout was written")
    eq(prev(PE2).preset, 2, "the layout to go back to changed")
    eq(prev(PE2).name, "Gamepad")
    eq(reloadReason(PE2), RELOAD)
    eq(OL.chatCount(c2, OL.NOTE), 1)
    check(OL.has(OL.status(PE2), OL.OLD), "the old shared layout is not named")
    check(OL.logged(c2, 'active at login "Pocket Essentials" (account)'), table.concat(OL.lines(c2), "\n"))
    -- The login after: nothing changes, the note again on the tab but not in chat.
    local c3, PE3 = OL.relogin(c2)
    eq(layoutCalls(c3), 0, "a layout call")
    eq(OL.status(PE3)[1], USING)
    check(OL.has(OL.status(PE3), OL.NOTE) and OL.has(OL.status(PE3), OL.OLD), "the notes")
    eq(OL.chatCount(c3, OL.NOTE), 0, "the chat note twice")
    check(OL.logged(c3, 'active at login "Forgot Shards -PE" (character)'), table.concat(OL.lines(c3), "\n"))
    -- Switched off: the remembered preset back; both of ours stay saved and unchanged.
    switchOff(c3, PE3)
    eq(c3.world.layouts.activeLayout, 3)
    eq(OL.find(c3, NAME, 1), shared)
    check(OL.find(c3, OL.OWN, 2) ~= nil, "the own layout was deleted")
    eq(prev(PE3), nil)
    c3:assertClean()
end)

test("0.22.0 own layout: the row turned Off brings back the shared layout; switched off then, the player's own comes back", function()
    local c, PE = OL.client({ row = 0 })
    switchOn(c, PE)
    local c2 = OL.relogin(c, { row = 1 })
    eq(c2.world.layouts.activeLayout, 5)
    local c3, PE3 = OL.relogin(c2, { row = 0 })
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 0)
    eq(c3:callsTo("C_EditMode.SetActiveLayout")[1].args[1], 4, "the shared layout made active")
    eq(prev(PE3).preset, 2, "the layout to go back to changed")
    eq(reloadReason(PE3), RELOAD)
    eq(OL.status(PE3)[1], USING)
    -- Row Off, feature off, the own layout active: the player's preset comes back.
    local c4 = OL.relogin(c2, { row = 0, on = false })
    eq(c4.world.layouts.activeLayout, 3)
    eq(charDB(c4).ctrlLayoutPrev, nil)
end)

test("0.22.0 own layout: Edit Mode pieces' offsets are this character's, starting empty; the account's stay as they were", function()
    local acct = { map = { x = 0, y = 30 } }
    local saved = { options = { ctrlLayout = { b22OwnLayout = 1, arrange = 1, offsets = acct, arrangeBase = 2 } } }
    local c, PE, m = OL.client({ saved = saved })
    switchOn(c, PE)
    local own = OL.find(c, OL.OWN, 2)
    eq(own.systems[1].anchorInfo.offsetY, 0, "the account's offset was used")
    -- Moved in the Arrange window and applied: written into our layout and saved per character.
    local view = m:View()
    view.offsets.map = { x = 0, y = 12 }
    m:CancelReload()
    local ok = m:ArrangeApply()
    check(ok, "Apply refused")
    eq(OL.find(c, OL.OWN, 2).systems[1].anchorInfo.offsetY, 12)
    eq(charDB(c).ctrlOwn.offsets.map, { x = 0, y = 12 })
    eq(charDB(c).ctrlOwn.offsetsWritten.map, { x = 0, y = 12 })
    eq(PE.db.options.ctrlLayout.offsets, { map = { x = 0, y = 30 } }, "the account's offsets changed")
    eq(PE.db.options.ctrlLayout.offsetsWritten, nil)
    -- The row Off again: the shared layout is built with the account's offsets.
    local c2 = OL.relogin(c, { row = 0 })
    eq(OL.find(c2, NAME, 1).systems[1].anchorInfo.offsetY, 30)
end)

test("0.22.0 own layout: with five character layouts nothing is made, the shared layout is used and the tab says so", function()
    local list = {}
    for i = 1, 5 do list[i] = saved("C" .. i, 2) end
    local c, PE, m = OL.client({ list = list })
    switchOn(c, PE)
    check(PE:IsModuleEnabled("ctrlLayout"), "not on")
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    local shared, index = OL.find(c, NAME, 1)
    check(shared ~= nil, "the shared layout was not made")
    eq(index, 4, "before the character layouts")
    eq(c.world.layouts.activeLayout, 4)
    eq(OL.find(c, OL.OWN), nil)
    check(OL.logged(c, "five layouts already, nothing made"), table.concat(OL.lines(c), "\n"))
    check(OL.has(OL.status(PE), OL.FIVE), "the tab does not say so")
    check(not OL.has(OL.status(PE), OL.NOTE), "the note while the shared layout is used")
    check(rawequal(m.opts, PE.db.options.ctrlLayout), "still on the character's record")
    eq(PE.db.options.ctrlLayout.template, 5)
    eq(charDB(c).ctrlOwn.name, nil)
end)

test("0.22.0 own layout: a layout the game does not keep, or a save that raises, falls back to the shared one once", function()
    for _, how in ipairs({ "drop", "raise" }) do
        local c, PE, m = OL.client({ setup = function(c2) c2.world.characterLayouts = how end })
        switchOn(c, PE)
        check(PE:IsModuleEnabled("ctrlLayout"), how .. ": not on")
        eq(#c:callsTo("C_EditMode.SaveLayouts"), 2, how .. ": the own one, then the shared one")
        local _, index = OL.find(c, NAME, 1)
        eq(c.world.layouts.activeLayout, index, how)
        eq(OL.find(c, OL.OWN), nil, how)
        check(OL.logged(c, '"Forgot Shards -PE" was not kept by the game, the shared layout stays'), how .. "\n" .. table.concat(OL.lines(c), "\n"))
        check(OL.has(OL.status(PE), OL.NOT_KEPT), how .. ": the tab does not say so")
        check(rawequal(m.opts, PE.db.options.ctrlLayout), how)
        eq(charDB(c).ctrlOwn.notKept, OL.OWN, how)
        eq(prev(PE).preset, 2, how)
        -- The next login does not try again.
        local c2, PE2 = OL.relogin(c)
        eq(layoutCalls(c2), 0, how .. ": tried again")
        check(OL.has(OL.status(PE2), OL.NOT_KEPT), how .. ": the tab at the next login")
        -- Turning the row off and on again lets the next login try once more.
        choose(c2, PE2, "b22OwnLayout", 0)
        choose(c2, PE2, "b22OwnLayout", 1)
        eq(charDB(c2).ctrlOwn.notKept, nil, how)
        local c3 = OL.relogin(c2, { setup = function(c4) c4.world.characterLayouts = nil end })
        check(OL.find(c3, OL.OWN, 2) ~= nil, how .. ": not tried once more")
        eq(c3.world.layouts.activeLayout, select(2, OL.find(c3, OL.OWN, 2)), how)
    end
end)

test("0.22.0 own layout: a dropped layout is never activated; OnLayoutAdded raising for it falls back to the shared layout too", function()
    -- Dropped: OnLayoutAdded is never called on the index that holds nothing.
    local c, PE = OL.client({ setup = function(c2) c2.world.characterLayouts = "drop" end })
    switchOn(c, PE)
    local added = c:callsTo("C_EditMode.OnLayoutAdded")
    eq(#added, 1, "only the shared layout is added")
    eq(added[1].args[1], 4)
    check(PE:IsModuleEnabled("ctrlLayout"), "the feature went off")
    -- OnLayoutAdded raising in a session with the character's own layout: the same fallback, once.
    -- The shared layout exists already (a character that used it), so going back to it needs
    -- only SetActiveLayout; the shared layout is saved but not active (another one was picked).
    local c0, PE0 = OL.client({ row = 0 })
    switchOn(c0, PE0)
    c0.world.layouts.activeLayout = 3
    local db0 = rawget(c0.env, "PocketEssentialsDB")
    db0.options.ctrlLayout.b22OwnLayout = 1
    local c2, PE2, m2 = OL.client({ saved = db0, layouts = c0.world.layouts, setup = function(c3)
        c3.world.layoutCallFails.OnLayoutAdded = true
    end })
    switchOn(c2, PE2)
    check(PE2:IsModuleEnabled("ctrlLayout"), "the feature was switched off")
    local shared, index = OL.find(c2, NAME, 1)
    check(shared ~= nil, "the shared layout is gone")
    eq(c2.world.layouts.activeLayout, index, "the shared layout is not active")
    eq(c2:callsTo("C_EditMode.SetActiveLayout")[1].args[1], index)
    check(OL.logged(c2, '"Forgot Shards -PE" was not kept by the game, the shared layout stays'), table.concat(OL.lines(c2), "\n"))
    check(OL.has(OL.status(PE2), OL.NOT_KEPT), "the tab does not say so")
    eq(charDB(c2).ctrlOwn.notKept, OL.OWN)
    check(rawequal(m2.opts, PE2.db.options.ctrlLayout), "still on the character's record")
    eq(prev(PE2).preset, 2)
    local c4 = OL.relogin(c2)
    eq(layoutCalls(c4), 0, "tried again")
    -- Row Off: an OnLayoutAdded that raises is what it was (the error, the feature off).
    local c5, PE5 = OL.client({ row = 0, setup = function(c6) c6.world.layoutCallFails.OnLayoutAdded = true end })
    switchOn(c5, PE5)
    check(not PE5:IsModuleEnabled("ctrlLayout"), "the feature stayed on with the row Off")
    eq(c5.world.layouts.layouts[1].layoutName, NAME)
    eq(c5.world.layouts.activeLayout, 3)
    eq(prev(PE5), nil)
    eq(charDB(c5).ctrlOwn, nil)
end)

test("0.22.0 own layout: a name that does not read keeps the shared layout and says so", function()
    for _, first in ipairs({ false, "Unknown" }) do
        local c, PE, m = OL.client({ first = first, last = false })
        switchOn(c, PE)
        check(OL.find(c, NAME, 1) ~= nil, tostring(first) .. ": the shared layout was not made")
        eq(#c.world.layouts.layouts, 1)
        check(OL.logged(c, "the character's name does not read, the shared layout stays"), table.concat(OL.lines(c), "\n"))
        check(OL.has(OL.status(PE), OL.NO_NAME), "the tab")
        check(rawequal(m.opts, PE.db.options.ctrlLayout))
    end
    -- Read once and saved: a later login whose name does not read finds the same layout.
    local c, PE = OL.client({})
    switchOn(c, PE)
    local c2, PE2 = OL.relogin(c, { first = false, last = false })
    eq(layoutCalls(c2), 0)
    eq(OL.status(PE2)[1], USING)
end)

test("0.22.0 own layout: the timers row writes into this character's layout and keeps its copies with it", function()
    local c, PE, m = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    local shared = deepCopy(OL.find(c, NAME, 1))
    local c2, PE2, m2 = OL.relogin(c, { row = 1 })
    m2:CancelReload()
    local own = OL.find(c2, OL.OWN, 2)
    local before = {}
    for i = 1, 4 do before[i] = deepCopy(TM.entry(own, 20, i)) end
    local saves = #c2:callsTo("C_EditMode.SaveLayouts")
    choose(c2, PE2, "b22Timers", 1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    eq(TM.entry(OL.find(c2, OL.OWN, 2), 20, 1).anchorInfo.offsetY, 35, "not written into the own layout")
    eq(OL.find(c2, NAME, 1), shared, "the shared layout was written")
    check(type(charDB(c2).ctrlOwn.b22TimersBefore) == "table", "the copies are not this character's")
    eq(PE2.db.options.ctrlLayout.b22TimersBefore, nil, "the copies went to the account's options")
    choose(c2, PE2, "b22Timers", 0)
    for i = 1, 4 do eq(TM.entry(OL.find(c2, OL.OWN, 2), 20, i), before[i], "entry " .. i .. " put back") end
    eq(charDB(c2).ctrlOwn.b22TimersBefore, nil)
    eq(OL.find(c2, NAME, 1), shared)
end)

test("0.22.0 own layout: the row changed, and a login, in a fight wait for its end", function()
    local c, PE = OL.client({ row = 0 })
    switchOn(c, PE)
    local m = PE:GetModule("ctrlLayout")
    m:CancelReload()
    local calls = layoutCalls(c)
    c:enterCombat()
    choose(c, PE, "b22OwnLayout", 1)
    eq(reloadReason(PE), nil, "asked in the fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(reloadReason(PE), RELOAD, "the reload not asked for after the fight")
    eq(layoutCalls(c), calls, "a layout call before the reload")
    check(OL.logged(c, "a layout for each character is now on; it counts from the next reload"), table.concat(OL.lines(c), "\n"))
    -- The next login in a fight: nothing until it ends.
    local c2 = OL.relogin(c, { setup = function(c3) c3.world.inCombat = true end })
    eq(layoutCalls(c2), 0, "a layout call in the fight")
    c2:leaveCombat()
    c2:advance(0.1)
    check(OL.find(c2, OL.OWN, 2) ~= nil, "not made after the fight")
end)

---------------------------------------------------------------------------
-- 0.22.0 final fixes: each of our layouts keeps a record of what the 0.22.0 rows last wrote into
-- it (opts.b22Wrote, with the layout: Snap.OWN_KEYS), and once a login it is brought in step
-- with the rows (Snap.InStep). A layout with no record holds none of it, as 0.21.0 made it.
---------------------------------------------------------------------------
local IS = {}

function IS.target(l) return TM.entry(l, SYS.UnitFrame, 2).anchorInfo.offsetY end
function IS.chat(l) return TM.entry(l, SYS.ChatFrame).anchorInfo.offsetY end
function IS.icons(l) return TM.entry(l, 20, 1).anchorInfo.offsetX end

-- The rows that write into the layout, Off one by one (the own-layout row left as it is).
function IS.layoutRowsOff(c, PE)
    for _, key in ipairs({ "b22Menu", "b22More", "b22Timers", "b22Panels" }) do choose(c, PE, key, 0) end
end

-- The debug lines of this client's own session (the saved log holds the earlier logins too).
function IS.lines(c, pat)
    local all, from = rawget(c.env, "PocketEssentialsDB").debug.lines, 1
    for i, line in ipairs(all) do if line:find("---- session ---- ", 1, true) then from = i end end
    local out = {}
    for i = from, #all do
        if all[i]:find(pat, 1, true) then out[#out + 1] = all[i] end
    end
    return out
end

test("0.22.0 in step: Turn all on, a layout of its own, Turn all off: the shared layout is as it was and nothing stays kept", function()
    local c, PE = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    local before = deepCopy(OL.find(c, NAME, 1))
    local c2, PE2 = OL.relogin(c)
    eq(layoutCalls(c2), 0, "a plain login wrote")
    PE2.Batch.SetAll(true)
    c2:advance(0.1)
    eq(IS.target(OL.find(c2, NAME, 1)), 230, "Turn all on did not lift the target frame")
    local c3 = OL.relogin(c2) -- the character's own layout is made
    check(OL.find(c3, OL.OWN, 2) ~= nil, "no own layout")
    local c4, PE4 = OL.relogin(c3)
    eq(layoutCalls(c4), 0, "the own layout's login wrote")
    PE4.Batch.SetAll(false)
    c4:advance(0.1)
    -- The login after: the shared layout is made active again and brought in step, one write.
    local c5, PE5 = OL.relogin(c4)
    eq(c5.world.layouts.activeLayout, 4, "the shared layout is not active")
    eq(#c5:callsTo("C_EditMode.SaveLayouts"), 1, "one write")
    eq(OL.find(c5, NAME, 1), before, "the shared layout differs from before the rows were On")
    eq(reloadReason(PE5), RELOAD)
    -- 0.23.0 final review: the chat line names no version (0.23.0's rows rewrite too).
    local said = 0
    for _, line in ipairs(c5.chat) do
        if line:find("The controller layout was brought in line with the rows. Open the settings and tap Reload now to finish.", 1, true) then said = said + 1 end
    end
    eq(said, 1, "the chat line once")
    local o = PE5.db.options.ctrlLayout
    eq(o.b22TimersBefore, nil, "timer copies kept")
    eq(o.b22MoreBefore, nil, "cast bar copies kept")
    eq(o.b22Wrote, nil, "a record left")
    -- In step: the next login writes nothing.
    local c6, PE6 = OL.relogin(c5)
    eq(layoutCalls(c6), 0, "a layout call once in step")
    eq(reloadReason(PE6), nil)
    -- Slim bars Off and a reload: the game's frames where 0.21.0 has them.
    PE6:GetModule("ctrlLayout"):CancelReload()
    choose(c6, PE6, "slim", 0)
    local c7 = OL.relogin(c6)
    eq(IS.target(OL.find(c7, NAME, 1)), 56)
    eq(IS.chat(OL.find(c7, NAME, 1)), 245)
    c7:assertClean()
end)

test("0.22.0 in step: rows turned On while Controller layout is Off are written once it is On again, and the log says planned until then", function()
    local c, PE = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    local c2, PE2 = OL.relogin(c)
    switchOff(c2, PE2)
    local c3, PE3 = OL.relogin(c2)
    PE3.Batch.SetAll(true)
    c3:advance(0.1)
    PE3.db.options.ctrlLayout.b22OwnLayout = 0 -- the shared layout in this case
    eq(layoutCalls(c3), 0, "a layout call while Controller layout is off")
    local c4, PE4 = OL.relogin(c3)
    switchOn(c4, PE4)
    local c5, PE5 = OL.relogin(c4)
    c5:advance(1)
    local l = OL.find(c5, NAME, 1)
    -- 0.23.0 (spec item 4): the chat at its normal spot with the timers placed.
    eq({ IS.target(l), IS.chat(l), IS.icons(l) }, { 230, 245, 291 }, "the rows are On, the layout holds none of it")
    eq(layoutCalls(c5), 0, "written again at the login after")
    -- A login line worked out from the plan does not say "written".
    for _, line in ipairs(IS.lines(c5, "ctrlLayout: timers: ")) do
        check(not line:find(" written at "), "a login line claims a write: " .. line)
    end
    check(#IS.lines(c5, "timers: large timer icons planned at 291, 35") == 1, "no planned line")
end)

test("0.22.0 in step: a row tapped in a fight and a reload before its end is written at the next login, after a fight there too", function()
    local c, PE = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    local c2, PE2 = OL.relogin(c)
    c2:enterCombat()
    choose(c2, PE2, "b22Menu", 1)
    eq(layoutCalls(c2), 0, "written in the fight")
    local c3, PE3 = OL.relogin(c2) -- reloaded before the fight ended
    eq(IS.target(OL.find(c3, NAME, 1)), 230, "the row's spot not written at the next login")
    eq(reloadReason(PE3), RELOAD)
    local c4, PE4 = OL.relogin(c3)
    eq(layoutCalls(c4), 0)
    c4:enterCombat()
    choose(c4, PE4, "b22Menu", 0)
    local c5 = OL.relogin(c4, { setup = function(c6) c6.world.inCombat = true end })
    eq(layoutCalls(c5), 0, "written in a fight at login")
    c5:leaveCombat()
    c5:advance(0.1)
    eq(IS.target(OL.find(c5, NAME, 1)), 56, "not written once the fight ended")
    eq(#c5:callsTo("C_EditMode.SaveLayouts"), 1)
end)

test("0.22.0 in step: with Edit Mode open at login nothing is written until a later look finds it closed", function()
    local c, PE = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    local c2, PE2 = OL.relogin(c)
    c2:enterCombat()
    choose(c2, PE2, "b22Menu", 1)
    local c3 = OL.relogin(c2, { setup = function(c4) c4.world.editMode = true end })
    eq(layoutCalls(c3), 0, "written with Edit Mode open")
    c3.world.editMode = false
    c3:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c3:advance(0.1)
    eq(IS.target(OL.find(c3, NAME, 1)), 230)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 1)
    c3:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c3:advance(0.1)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 1, "written twice in one login")
end)

test("0.22.0 in step: with a layout for each character, rows changed on one character reach the other's layout at its login", function()
    local cA, PEA = OL.client({ slim = 1 })
    switchOn(cA, PEA)
    local a0 = deepCopy(OL.find(cA, OL.OWN, 2))
    PEA.Batch.SetAll(true)
    cA:advance(0.1)
    eq(IS.target(OL.find(cA, OL.OWN, 2)), 230)
    -- Another character of the account: its own layout, built with the rows On; then the rows Off.
    local cB, PEB = OL.client({ saved = rawget(cA.env, "PocketEssentialsDB"), layouts = cA.world.layouts, first = "Bee", last = "Keeper" })
    local bOwn = OL.find(cB, "Bee Keeper -PE", 2)
    check(bOwn ~= nil, "no layout for the second character")
    eq(IS.target(bOwn), 230)
    IS.layoutRowsOff(cB, PEB)
    eq(IS.target(OL.find(cB, "Bee Keeper -PE", 2)), 56)
    -- The first character logs in again (the game keeps its own active layout).
    local _, aIndex = OL.find(cB, OL.OWN, 2)
    cB.world.layouts.activeLayout = aIndex
    local cA2, PEA2 = OL.client({ saved = rawget(cB.env, "PocketEssentialsDB"), char = charDB(cA), layouts = cB.world.layouts })
    eq(OL.find(cA2, OL.OWN, 2), a0, "the first character's layout still holds the rows")
    eq(reloadReason(PEA2), RELOAD)
    eq(charDB(cA2).ctrlOwn.b22Wrote, nil)
    local cA3 = OL.relogin(cA2)
    eq(layoutCalls(cA3), 0)
end)

test("0.22.0 in step: a layout with no record and every row Off is left alone; a record that matches writes nothing", function()
    -- As 0.21.0 made it: no record.
    local c, PE = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    eq(PE.db.options.ctrlLayout.b22Wrote, nil, "a record with every row Off")
    local c2, PE2 = OL.relogin(c)
    eq(layoutCalls(c2), 0, "a layout call for a layout of 0.21.0 with the rows Off")
    eq(reloadReason(PE2), nil)
    eq(#IS.lines(c2, "in step:"), 0, "a line for nothing done")
    -- A row On, written: the record says so, and the next login writes nothing.
    choose(c2, PE2, "b22Menu", 1)
    eq(PE2.db.options.ctrlLayout.b22Wrote, { menuLift = 1 })
    local c3, PE3 = OL.relogin(c2)
    eq(layoutCalls(c3), 0)
    eq(reloadReason(PE3), nil)
    -- The record is the layout's: with Slim bars Off the target frame is not lifted, so Off is all.
    choose(c3, PE3, "slim", 0)
    eq(PE3.db.options.ctrlLayout.b22Wrote, nil)
    c3:assertClean()
end)

-- Counts the reads of EditModeManagerFrame's IsShown and IsEditModeActive in a login (wrapped
-- before the addon loads, as the re-review measured them).
function IS.editModeReads(c)
    local o = { n = 0 }
    local m = rawget(c.env, "EditModeManagerFrame")
    for _, name in ipairs({ "IsShown", "IsEditModeActive" }) do
        local f = m[name]
        rawset(m, name, function(...) o.n = o.n + 1 return f(...) end)
    end
    return o
end

test("0.22.0 in step: a login with nothing out of step reads nothing of Edit Mode's window (as 0.21.0)", function()
    local c, PE = OL.client({ row = 0, slim = 1 })
    switchOn(c, PE)
    -- No record, every row Off.
    local reads
    local c2, PE2 = OL.relogin(c, { setup = function(c3) reads = IS.editModeReads(c3) end })
    c2:advance(2)
    eq(reads.n, 0, "Edit Mode read at a rows-Off login")
    -- A record that matches the rows.
    choose(c2, PE2, "b22Menu", 1)
    eq(PE2.db.options.ctrlLayout.b22Wrote, { menuLift = 1 })
    local c4 = OL.relogin(c2, { setup = function(c3) reads = IS.editModeReads(c3) end })
    c4:advance(2)
    eq(reads.n, 0, "Edit Mode read at a login whose record matches")
    eq(layoutCalls(c4), 0)
end)

test("0.22.0 in step: the record leaves out what does not change the layout (the timers at 80%, 90% and 100%, b22Panels below 120%)", function()
    local Plan, _, PE = TM.plan({ b22Timers = 1, b22Panels = 1 })
    local function pick(size)
        local out = {}
        for _, p in ipairs(Plan.Pieces({ slim = 1, panelSize = size })) do
            if p.system == "CooldownViewer" or p.system == "ChatFrame" then out[#out + 1] = p end
        end
        return out
    end
    eq(pick(80), pick(100))
    eq(pick(90), pick(100))
    check(T.show(pick(110)) ~= T.show(pick(100)) or T.show(pick(120)) ~= T.show(pick(100)), "the larger sizes change nothing")
    -- The row b22Panels moves the timers only where it lifts the slim bars.
    local with = { [100] = pick(100), [110] = pick(110), [120] = pick(120) }
    eq(Plan.SlimLift({ panelSize = 110 }), 0, "a lift at 110%")
    check(Plan.SlimLift({ panelSize = 120 }) > 0, "no lift at 120%")
    PE.db.options.ctrlLayout.b22Panels = 0
    eq(pick(100), with[100])
    eq(pick(110), with[110])
    check(T.show(pick(120)) ~= T.show(with[120]), "the row moves nothing at 120%")
end)

test("0.22.0 in step: Turn all on, then Turn all off with no reload, leaves the layout as it was, and the log is true", function()
    local c, PE, m = TM.client()
    local before = deepCopy(ours(c))
    local n = #rawget(c.env, "PocketEssentialsDB").debug.lines
    PE.Batch.SetAll(true)
    c:advance(0.1)
    eq(TM.timer(c, 4).anchorInfo.offsetY, 125) -- 0.23.0 (spec item 4): the chat is no longer raised
    eq(IS.chat(ours(c)), 245)
    PE.Batch.SetAll(false)
    c:advance(0.1)
    eq(ours(c), before, "the layout after Turn all on and Turn all off")
    eq(m.opts.b22TimersBefore, nil)
    eq(m.opts.b22MoreBefore, nil)
    eq(m.opts.b22Wrote, nil)
    local lines = rawget(c.env, "PocketEssentialsDB").debug.lines
    for i = n + 1, #lines do
        check(not lines[i]:find("nothing was placed", 1, true), "untrue: " .. lines[i])
        check(not lines[i]:find("nothing was written", 1, true), "untrue: " .. lines[i])
    end
end)

test("0.22.0 PE button: with Controller layout Off its own move is left as it is", function()
    local ui = { size = "medium", hubPos = "LEFT", moved = { hub = { x = 168, y = -520 } } }
    local c, PE = T.new({ gamepadUI = true, saved = { options = { ctrlLayout = { slim = 1 } }, ui = ui, debug = { on = true } } })
    PE:SetDebug(true)
    check(not PE:IsModuleEnabled("ctrlLayout"), "the layout is on")
    PE.Batch.SetAll(true)
    c:advance(0.2)
    eq(PE.db.ui.moved.hub, { x = 168, y = -520 }, "cleared while the layout is off")
    eq(PE.db.options.ctrlLayout.b22HubCleared, nil)
    PE.Batch.SetAll(false)
    c:advance(0.2)
    eq(PE.db.ui.moved.hub, { x = 168, y = -520 })
    for _, line in ipairs(TM.lines(c)) do
        check(not line:find("follow the next reload", 1, true), "a write promised while the layout is off: " .. line)
    end
    eq(c:callsTo("C_EditMode.SaveLayouts"), {})
end)

test("0.22.0 PE button: the move cleared for the timers comes back when they are no longer placed", function()
    local c, PE, m = TM.client({ ui = { size = "medium", hubPos = "LEFT", moved = { hub = { x = 30, y = -20 } } } })
    choose(c, PE, "b22Timers", 1)
    eq(PE.db.ui.moved.hub, nil)
    eq(m.opts.b22HubWas, { x = 30, y = -20 })
    choose(c, PE, "b22Timers", 0)
    eq(PE.db.ui.moved.hub, { x = 30, y = -20 }, "the player's move did not come back")
    eq(m.opts.b22HubWas, nil)
    eq(m.opts.b22HubCleared, nil)
    -- On again: cleared again, and Slim bars Off (the timers no longer placed) brings it back too.
    choose(c, PE, "b22Timers", 1)
    eq(PE.db.ui.moved.hub, nil)
    choose(c, PE, "slim", 0)
    eq(PE.db.ui.moved.hub, { x = 30, y = -20 })
end)

test("0.22.0 panels: at 110% and 120% the slim bars, the pictures and the timers rise with the diamonds as the real placers ask", function()
    for _, size in ipairs({ 110, 120 }) do
        local saved = { options = { ctrlLayout = { slim = 1, panelSize = size, b22Panels = 1 } }, debug = { on = true } }
        local c, PE = layoutClient({}, 3, { saved = saved })
        switchOn(c, PE)
        local c2, PE2 = OL.client({ saved = rawget(c.env, "PocketEssentialsDB"), layouts = c.world.layouts, char = charDB(c) })
        c2:advance(1)
        local P, m = PE2.LayoutPlan, PE2:GetModule("ctrlLayout")
        eq(P.SlimRects(), P.SlimRects(m.opts), size .. ": what SlimBars.lua and Arrange.lua ask")
        eq(P.Shoulders(), P.Shoulders(m.opts), size .. ": the targeting pictures")
        local cast = P.SlimRects()["cast bar"]
        local diamond = P.Rects(m.opts)["inner right diamond"]
        check(cast[2] >= diamond[4] + 2 - 1e-6, size .. ": the cast bar is not clear of the diamonds")
        local placed = IS.lines(c2, "slim bars: placed the cast bar: ")
        check(#placed > 0 and placed[#placed]:find(string.format("y %.1f", cast[2]), 1, true) ~= nil,
            size .. ": the real cast bar: " .. tostring(placed[#placed]))
    end
    -- The row asks for a reload.
    local _, PE = layoutClient({}, 3)
    eq(optRow(PE, "b22Panels").label, "Large spell panels, whole (reload)")
end)

test("0.22.0 panels: the row turned while the timers are placed writes them again and asks for the reload", function()
    local c, PE, m = TM.client()
    m.opts.panelSize = 120
    choose(c, PE, "b22Timers", 1)
    local y0 = TM.timer(c, 4).anchorInfo.offsetY
    m:CancelReload()
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(c, PE, "b22Panels", 1)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), saves + 1)
    check(TM.timer(c, 4).anchorInfo.offsetY > y0, "the bars did not rise")
    eq(reloadReason(PE), RELOAD)
    eq(m.opts.b22Wrote.panels, 1)
    -- With the timers not placed the row writes nothing.
    local c2, PE2 = TM.client()
    local saves2 = #c2:callsTo("C_EditMode.SaveLayouts")
    choose(c2, PE2, "b22Panels", 1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), saves2)
end)

test("0.22.0 own layout: one found already saved under the character's name is recorded when made active", function()
    local c, PE = OL.client({ slim = 1 })
    switchOn(c, PE)
    -- The character's saved data lost: the layout is found by its name and made active.
    c.world.layouts.activeLayout = 3
    local c2, PE2 = OL.client({ saved = rawget(c.env, "PocketEssentialsDB"), layouts = c.world.layouts })
    eq(c2.world.layouts.activeLayout, 4)
    eq(charDB(c2).ctrlOwn.name, OL.OWN, "the name is not recorded")
    -- So a login with the row Off finds it ours and goes back to the shared layout.
    local c3 = OL.relogin(c2, { row = 0 })
    local _, shared = OL.find(c3, NAME, 1)
    eq(c3.world.layouts.activeLayout, shared)
end)

---------------------------------------------------------------------------
-- 0.23.0 (spec 2026-11-30-0.23.0-batch.md, item 2; row b23Wheels, Off by default, counts from
-- the next reload): the four real bars at a spot of their own, 100 up, so a spell's own wheel
-- (FlyoutRadial.lua:200-224, centred on the button; its choices 60 out with 36 icons, :25, 28,
-- so about 78 clear all round) opens inside the screen.
---------------------------------------------------------------------------
local WH = {}
-- The plan of a fresh load with the row saved On (1) or Off (0): the row counts from the login.
function WH.plan(on)
    local c, PE = T.new({ saved = { options = { ctrlLayout = { b23Wheels = on and 1 or 0 } } } })
    return PE.LayoutPlan, c, PE
end
-- Arrange On, both inner panels moved by (30, 40), at Spell panel size `size`.
function WH.moved(size)
    local o = { arrange = 1, panelSize = size, offsets = {}, charOffsets = {
        ["inner left diamond"] = { x = 30, y = 40 }, ["inner right diamond"] = { x = 30, y = 40 } } }
    return o
end
function WH.inside(r, what)
    local half = 1365.33 / 2
    check(r[1] >= -half - 1e-6 and r[3] <= half + 1e-6 and r[2] >= -1e-6 and r[4] <= 768 + 1e-6,
        what .. ": a wheel's choices off the screen: " .. table.concat(r, ", "))
end

test("wheels: row Off, the real bars at 71 and 29 as in 0.22.0", function()
    local Plan = WH.plan(false)
    eq(Plan.WheelsOn(), false)
    local s = Plan.BarSpots()
    eq(s.top, { x = -170, y = 71, s = 0.6 })
    eq(s.left, { x = -170, y = 29, s = 0.6 })
    eq(s.right, { x = 170, y = 71, s = 0.6 })
    eq(s.both, { x = 170, y = 29, s = 0.6 })
    eq(s.bottom, { x = 0, y = 238, s = 1 })
    -- An Arrange move of the inner panels still takes the bars with it.
    local m = Plan.BarSpots(WH.moved(100))
    eq(m.top, { x = -140, y = 111, s = 0.6 })
    eq(m.both, { x = 200, y = 69, s = 0.6 })
    -- Saved On after the login: nothing changes until the next reload.
    local Plan2, _, PE2 = WH.plan(false)
    PE2.db.options.ctrlLayout.b23Wheels = 1
    eq(Plan2.WheelsOn(), false)
    eq(Plan2.BarSpots(), s)
end)

test("wheels: row On, all four bars at 100, x -170 and 170, at every panel size and after an Arrange move of the inner diamonds", function()
    local Plan = WH.plan(true)
    eq(Plan.WheelsOn(), true)
    eq(Plan.WHEELS, { x = 170, y = 100 })
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        for _, v in ipairs({ size, { panelSize = size }, WH.moved(size) }) do
            local what = size .. "%" .. (type(v) == "table" and v.arrange and ", moved" or "")
            local s = Plan.BarSpots(v)
            local k = 0.6 * size / 100
            for _, b in ipairs({ { "top", -170 }, { "left", -170 }, { "right", 170 }, { "both", 170 } }) do
                near(s[b[1]].x, b[2], what .. " " .. b[1] .. " x")
                near(s[b[1]].y, 100, what .. " " .. b[1] .. " y")
                near(s[b[1]].s, k, what .. " " .. b[1] .. " scale")
            end
            eq(s.bottom, { x = 0, y = 238, s = 1 }, what .. ": the spell wheel buttons")
        end
    end
    -- The spell wheel buttons still follow their own Arrange move.
    local w = { arrange = 1, offsets = {}, charOffsets = { ["spell wheels"] = { x = 0, y = 30 } } }
    eq(Plan.BarSpots(w).bottom, { x = 0, y = 268, s = 1 })
end)

test("wheels: row On, every wheel's choices inside the screen", function()
    local Plan = WH.plan(true)
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        for _, v in ipairs({ size, WH.moved(size) }) do
            for _, os in ipairs({ 0.6 * size / 100, 1 }) do
                local list = Plan.WheelChoices(v, os)
                eq(#list, 32, size .. "%: eight buttons on each of four bars")
                for _, r in ipairs(list) do WH.inside(r, size .. "% at offset scale " .. os .. ", " .. tostring(r.name)) end
            end
        end
    end
    -- The lowest choice: the bar at 100, the lowest button 18 under it and 2 more pressed, at full
    -- scale and 120%: 2 above the screen's bottom.
    local low = math.huge
    for _, r in ipairs(Plan.WheelChoices(120, 1)) do low = math.min(low, r[2]) end
    near(low, 2, "the lowest choice")
end)

test("wheels: row Off, the lowest wheel is cut (documents 0.22.0)", function()
    local Plan = WH.plan(false)
    for _, os in ipairs({ 0.6, 1 }) do
        local cut = false
        for _, r in ipairs(Plan.WheelChoices(100, os)) do if r[2] < 0 then cut = true end end
        check(cut, "offset scale " .. os .. ": no wheel cut by the screen's bottom")
    end
    -- The LT bar's lowest button (29 up, 18 under it, 2 more pressed), at full scale: 69 under the edge.
    local low = math.huge
    for _, r in ipairs(Plan.WheelChoices(100, 1)) do low = math.min(low, r[2]) end
    near(low, 29 - 18 - 2 - 78, "the lowest choice")
end)

test("wheels: row On, twin of the four real bars at 60%: at 100 up, the two a side on one spot", function()
    local Plan = WH.plan(true)
    local s = Plan.BarSpots()
    eq(s.top, { x = -170, y = 100, s = 0.6 })
    eq(s.left, { x = -170, y = 100, s = 0.6 })
    eq(s.right, { x = 170, y = 100, s = 0.6 })
    eq(s.both, { x = 170, y = 100, s = 0.6 })
    eq(Plan.BarSpots({ size = 70, fineBoth = 0.85, main = "under", map = 60 }), s)
    local real = Plan.RealBarRects()
    for _, bar in ipairs({ "main", "lt", "rt", "both" }) do
        near(real[bar][3] - real[bar][1], 124.8, bar .. " width")
        near(real[bar][4] - real[bar][2], 40.8, bar .. " height")
        near((real[bar][2] + real[bar][4]) / 2, 100, bar .. " centre")
    end
    eq(real.main, real.lt)
    eq(real.rt, real.both)
end)

test("wheels: row On, twin of each real bar under its own diamond: they reach over the diamond's top, under nothing else but the targeting picture", function()
    local Plan = WH.plan(true)
    local r, real = Plan.Rects(), Plan.RealBarRects()
    local side = { main = "inner left diamond", lt = "inner left diamond", rt = "inner right diamond", both = "inner right diamond" }
    local shoulder = { main = "LB targeting picture", lt = "LB targeting picture", rt = "RB targeting picture", both = "RB targeting picture" }
    for bar, b in pairs(real) do
        local d = r[side[bar]]
        near((b[1] + b[3]) / 2, (d[1] + d[3]) / 2, bar .. " real bar centred across on its diamond")
        check(b[4] > d[4], bar .. " real bar does not reach over its diamond")
        check(b[2] < d[4], bar .. " real bar does not start on its diamond")
        for name, a in pairs(r) do
            if name ~= side[bar] and name ~= shoulder[bar] then
                local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
                local h = math.min(a[4], b[4]) - math.max(a[2], b[2])
                check(not (w > 0 and h > 0), bar .. " real bar overlaps " .. name)
            end
        end
    end
end)

test("wheels: row On, twin of the size numbers: the real bars at 100 and 170 either side at every size", function()
    local Plan = WH.plan(true)
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        local bars, what = Plan.BarSpots(size), size .. "%"
        for _, b in ipairs({ { "top", -1 }, { "left", -1 }, { "right", 1 }, { "both", 1 } }) do
            near(bars[b[1]].x, b[2] * 170, what .. " " .. b[1] .. " x")
            near(bars[b[1]].y, 100, what .. " " .. b[1] .. " y")
            near(bars[b[1]].s, 0.6 * size / 100, what .. " " .. b[1] .. " scale")
        end
        eq(bars.bottom, { x = 0, y = 238, s = 1 }, what .. " sub-menu buttons")
    end
end)

---------------------------------------------------------------------------
-- 0.23.0 (spec 2026-11-30-0.23.0-batch.md, item 4; rows b22Timers and b22BarsSide, 0.22.0's):
-- the timers' layout, redone. The tracked buff icons in a row right above the player's slim
-- bars, from the player bar's left end; the buff timer bars at the left wall (Left) or above the
-- target bar (Right); the chat at its normal spot; the PE button under the hints box at its
-- tallest. A 0.22.0 record (no spots) is brought to the new spots once, at a login, out of a fight.
---------------------------------------------------------------------------
local T23 = { SIZES = { 80, 90, 100, 110, 120 } }

-- The plan of a fresh load with these rows saved (the rows that count from a reload, such as
-- b23Wheels, are read at the load).
function T23.plan(rows)
    local c, PE = T.new({ saved = { options = { ctrlLayout = with(rows) } } })
    return PE.LayoutPlan, c, PE
end

-- Every 0.22.0 and 0.23.0 row On, with the timers row as given (1 or 0).
function T23.allRows(timers, extra)
    local rows = {}
    for _, list in ipairs({ "ROWS", "ROWS23" }) do
        local _, _, PE0 = T23.plan({})
        for _, r in ipairs(PE0.Batch[list]) do rows[r.key] = 1 end
    end
    rows.b22Timers = timers
    for k, v in pairs(extra or {}) do rows[k] = v end
    return T23.plan(rows)
end

test("timers 0.23: tracked buff icons start at the player bar's left end, above the pet boxes room, on both sides", function()
    eq(TM.plan().CDM.buffIconsW, 180, "five places: 5 x 32 + 4 x 5")
    for _, panels in ipairs({ 0, 1 }) do
        local Plan = TM.plan({ b22Timers = 1, b22Panels = panels })
        for _, size in ipairs(T23.SIZES) do
            for _, side in ipairs({ 0, 1 }) do
                local what = size .. "% side " .. side .. " panels " .. panels
                local o = TM.opts(size, side)
                local slim = Plan.SlimRects(o)
                local bic = piece(Plan.Pieces(o), "CooldownViewer", "BuffIcon")
                -- A left point, so the row starts at the bar's left end whatever the number of
                -- tracked buffs (the game keeps a hidden place for each one).
                eq({ bic.anchor.point, bic.anchor.relativeTo, bic.anchor.relativePoint }, { "BOTTOMLEFT", "UIParent", "BOTTOMLEFT" }, what)
                near(bic.anchor.x, TM.HALF + slim["player bar"][1], what .. ": at the player bar's left end")
                near(bic.anchor.y, slim["pet boxes room"][4] + 4, what .. ": 4 over the pet boxes room")
                eq(bic.settings, { IconSize = 3, IconPadding = 5, Orientation = 0, IconDirection = 1 }, what)
                eq(bic.moved, true, what .. ": in default position, the game would place it")
                local r = Plan.Rects(o)["tracked buff icons"]
                for i, v in ipairs({ slim["player bar"][1], bic.anchor.y, slim["player bar"][1] + 180, bic.anchor.y + 32 }) do
                    near(r[i], v, what .. ": rectangle " .. i)
                end
            end
        end
    end
    -- At 100%: 166.7 from the left, 201 up.
    local p = piece(TM.plan({ b22Timers = 1 }).Pieces(TM.opts(100, 1)), "CooldownViewer", "BuffIcon")
    near(p.anchor.x, 166.665, "x"); eq(p.anchor.y, 201)
end)

test("timers 0.23: Left bars at the wall, 9 in, lowest bar level with the player bar, 149.6 wide, clear of the pet and player bars", function()
    local C = TM.plan().CDM
    eq({ C.version, C.wallX, C.wallWidth }, { 23, 9, 35 })
    for _, panels in ipairs({ 0, 1 }) do
        local Plan = TM.plan({ b22Timers = 1, b22Panels = panels })
        for _, size in ipairs(T23.SIZES) do
            local what = size .. "% panels " .. panels
            local o = TM.opts(size, 0)
            local r = Plan.Rects(o)
            local bar = piece(Plan.Pieces(o), "CooldownViewer", "BuffBar")
            eq({ bar.anchor.point, bar.anchor.x }, { "BOTTOMLEFT", 9 }, what)
            near(bar.anchor.y, r["player bar"][2], what .. ": level with the player bar")
            -- Bar Width 85%, stored as 35: 220 x 0.8 x 85 / 100 = 149.6 wide with its icon.
            eq(bar.settings, { IconSize = 3, BarWidthScale = 35, IconPadding = 5 }, what)
            local b = r["buff timer bars"]
            for i, v in ipairs({ 9 - TM.HALF, bar.anchor.y, 9 - TM.HALF + 149.6, bar.anchor.y + 82 }) do
                near(b[i], v, what .. ": rectangle " .. i)
            end
            for _, n in ipairs({ "pet bar", "player bar", "pet boxes room", "round button", "chat", "large timer icons room" }) do
                check(not overlapArea(b, r[n]), what .. ": the bars overlap the " .. n)
            end
            check(b[3] < r["pet bar"][1] and b[3] < r["player bar"][1], what .. ": the bars reach the slim bars")
        end
    end
    near(TM.plan({ b22Timers = 1 }).Rects(TM.opts(100, 0))["buff timer bars"][2], 125, "at 100%")
end)

test("timers 0.23: Right bars as 0.22.0 side 1", function()
    local Plan = TM.plan({ b22Timers = 1 })
    local o = TM.opts(100, 1)
    local bar = piece(Plan.Pieces(o), "CooldownViewer", "BuffBar")
    eq(bar.anchor.point, "BOTTOMLEFT")
    near(bar.anchor.x, 918.665, "x"); eq(bar.anchor.y, 181)
    eq(bar.settings, { IconSize = 3, BarWidthScale = 50, IconPadding = 5 })
    local r = Plan.Rects(o)
    for i, v in ipairs({ 236, 181, 412, 263 }) do near(r["buff timer bars"][i], v, "rectangle " .. i) end
    near(r["buff timer bars"][2], r["target boxes room"][4] + 4, "4 over the target's room")
end)

test("timers 0.23: the chat keeps its normal spot on both sides", function()
    for _, panels in ipairs({ 0, 1 }) do
        local On, Off = TM.plan({ b22Timers = 1, b22Panels = panels }), TM.plan({ b22Timers = 0, b22Panels = panels })
        for _, size in ipairs(T23.SIZES) do
            for _, side in ipairs({ 0, 1 }) do
                local what = size .. "% side " .. side .. " panels " .. panels
                local o = TM.opts(size, side)
                eq(piece(On.Pieces(o), "ChatFrame"), piece(Off.Pieces(o), "ChatFrame"), what .. ": the chat's piece")
                eq(On.Rects(o).chat, Off.Rects(o).chat, what .. ": the chat's rectangle")
                eq(On.TimerSpots(o).chatY, nil, what)
            end
        end
    end
    eq(piece(TM.plan({ b22Timers = 1 }).Pieces(TM.opts(100, 0)), "ChatFrame").anchor.y, 245)
end)

test("timers 0.23: the PE button's top is 201 down, 17 in, clear of a 520 by 188 hints box at 5, 5", function()
    local Plan = TM.plan({ b22Timers = 1 })
    eq(Plan.CDM.hub, { x = 17, top = 201 })
    eq(Plan.HINTS_TALLEST, { w = 520, h = 188 })
    -- The hints box at its tallest, while LB or RB is held, from the screen's top left, 5 in.
    local box = { 5, 768 - 5 - 188, 5 + 520, 768 - 5 }
    -- The three button sizes of UI.lua:22-24 (56, 60 and 72 px on a 720 px screen); nil is the largest.
    for _, side in ipairs({ 0, 1 }) do
        for _, size in ipairs(T23.SIZES) do
            local o = TM.opts(size, side)
            for _, s in ipairs({ 56 * 768 / 720, 64, 72 * 768 / 720, false }) do
                local what = size .. "% side " .. side .. " button " .. tostring(s)
                local point, x, y = Plan.HubSpot(o, s or nil)
                local h = s or 72 * 768 / 720
                eq({ point, x }, { "BOTTOMLEFT", 17 }, what)
                local chatTop = Plan.Rects(o).chat[4]
                if 768 - 201 - h >= chatTop then
                    near(768 - (y + h), 201, what .. ": 201 down")
                else
                    -- At 120% the largest button would reach 1.8 into the chat: it stands on it.
                    near(y, chatTop, what .. ": on the chat's top")
                    eq(size, 120, what .. ": moved off 201 down")
                    near(h, 72 * 768 / 720, what .. ": only the largest button is moved")
                    near(768 - (y + h), 199.2, what)
                end
                local hub = { x, y, x + h, y + h }
                check(not overlapArea(hub, box), what .. ": under the hints box")
                check(box[2] - hub[4] >= 6.2 - 1e-9, what .. ": 6.2 under the box")
                check(not overlapArea(hub, Plan.Rects(o).chat), what .. ": the PE button over the chat")
            end
        end
    end
end)

test("timers 0.23: every 0.22 and 0.23 row on, nothing overlaps", function()
    local On = T23.allRows(1)
    local Off = T23.allRows(0, { b23Rest = 0 }) -- the zzz Off too, so an overlap it makes fails below
    eq(On.WheelsOn(), true, "the wheels row is not On")
    local W = TM.HALF
    for _, size in ipairs({ 100, 120 }) do
        for _, side in ipairs({ 0, 1 }) do
            local what = size .. "% side " .. side
            local o = TM.opts(size, side)
            local r = On.Rects(o)
            local was = {}
            for _, x in ipairs(Off.Overlaps(Off.Rects(o))) do was[x.a .. "|" .. x.b] = true; was[x.b .. "|" .. x.a] = true end
            for _, x in ipairs(On.Overlaps(r)) do
                check(was[x.a .. "|" .. x.b], what .. ": " .. x.a .. " overlaps " .. x.b .. " (" .. x.w .. " by " .. x.h .. ")")
            end
            for name, q in pairs(r) do
                check(q[1] >= -W - 1e-9 and q[3] <= W + 1e-9 and q[2] >= -1e-9 and q[4] <= 768 + 1e-9, what .. ": " .. name .. " off the screen")
            end
            for _, n in ipairs(TM.RECTS) do check(r[n] ~= nil, what .. ": no " .. n) end
            -- The PE button under the hints box at its tallest.
            local box = { -W + 5, 768 - 5 - 188, -W + 525, 768 - 5 }
            check(not overlapArea(r["round button"], box), what .. ": the PE button under the hints box")
        end
    end
end)

test("timers 0.23: a 0.22.0 record (no spots) is rewritten once at login, out of a fight, and logged", function()
    local c, PE, m = TM.client()
    local before = {}
    for i = 1, 4 do before[i] = deepCopy(TM.timer(c, i)) end
    local chatBefore = deepCopy(TM.entry(ours(c), SYS.ChatFrame))
    choose(c, PE, "b22Timers", 1)
    eq(m.opts.b22Wrote, { timers = 1, size = 100, spots = 23 }, "the record says which version wrote it")
    -- As 0.22.0 left it: its record (no spots) and its spots for the bars and the chat.
    m.opts.b22Wrote.spots = nil
    local bars = TM.timer(c, 4)
    bars.anchorInfo.offsetX, bars.anchorInfo.offsetY = 166.665, 201
    for _, s in ipairs(bars.settings) do if s.setting == 11 then s.value = 50 end end
    TM.entry(ours(c), SYS.ChatFrame).anchorInfo.offsetY = 288
    local c2, PE2 = OL.relogin(c)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write")
    eq(reloadReason(PE2), RELOAD)
    local l = ours(c2)
    local b = TM.entry(l, 20, 4)
    eq({ b.anchorInfo.offsetX, b.anchorInfo.offsetY, settingValue(b, 11) }, { 9, 125, 35 }, "the bars at the wall")
    near(TM.entry(l, 20, 3).anchorInfo.offsetX, 166.665, "the tracked buff icons")
    eq(TM.entry(l, SYS.ChatFrame).anchorInfo.offsetY, 245, "the chat at its normal spot")
    eq(PE2.db.options.ctrlLayout.b22Wrote.spots, 23)
    eq(#IS.lines(c2, "timers: brought to the 0.23.0 spots at login (large timer icons, small timer icons, "
        .. "tracked buff icons, buff timer bars, chat)"), 1, "not logged")
    -- A second login does nothing.
    local c3, PE3 = OL.relogin(c2)
    c3:advance(1)
    eq(layoutCalls(c3), 0, "written again")
    eq(reloadReason(PE3), nil)
    eq(#IS.lines(c3, "brought to the 0.23.0 spots"), 0)
    -- The row Off still puts back what was there before the row (kept by 0.22.0).
    choose(c3, PE3, "b22Timers", 0)
    for i = 1, 4 do eq(TM.entry(ours(c3), 20, i), before[i], "entry " .. i .. " put back") end
    eq(TM.entry(ours(c3), SYS.ChatFrame), chatBefore)
end)

test("timers 0.23: the same login in a fight writes nothing until the fight ends", function()
    local c, PE, m = TM.client()
    choose(c, PE, "b22Timers", 1)
    m.opts.b22Wrote.spots = nil
    local c2 = OL.relogin(c, { setup = function(c3) c3.world.inCombat = true end })
    c2:advance(1)
    eq(layoutCalls(c2), 0, "written in a fight")
    eq(#IS.lines(c2, "brought to the 0.23.0 spots"), 0, "logged before the write")
    c2:leaveCombat()
    c2:advance(0.1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "not written once the fight ended")
    eq(TM.entry(ours(c2), 20, 4).anchorInfo.offsetX, 9)
    eq(#IS.lines(c2, "brought to the 0.23.0 spots"), 1)
    c2:enterCombat()
    c2:leaveCombat()
    c2:advance(0.1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "written twice")
end)

test("timers 0.23: the row Off still puts everything back", function()
    local c, PE, m = TM.client()
    local before = deepCopy(ours(c))
    local Never = TM.plan({ b22Timers = 0 })
    local o = TM.opts(100, 0)
    choose(c, PE, "b22Timers", 1)
    choose(c, PE, "b22BarsSide", 1)
    choose(c, PE, "b22BarsSide", 0)
    choose(c, PE, "b22Timers", 0)
    eq(ours(c), before, "the layout with the row Off")
    eq(m.opts.b22TimersBefore, nil)
    eq(m.opts.b22Wrote, nil)
    local Plan = PE.LayoutPlan
    eq(Plan.Rects(o), Never.Rects(o))
    eq(Plan.Pieces(o), Never.Pieces(o))
    eq({ Plan.HubSpot(o) }, { Never.HubSpot(o) })
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.24.0 (spec 2026-11-30-0.24.0-batch.md, plan Task 0): the marks' spots. Every mark that is not
-- drawn inside a bar has a rectangle in Plan.SlimRects while its row is On, and none while it is
-- Off; the overlap check covers them all at once (the plan's Review Focus 1).
---------------------------------------------------------------------------
local M24 = {}

-- At 100% with the built-in arrangement (slimbars_test.lua's RECTS), every 0.24.0 row On.
M24.SPOTS = {
    ["resting mark"] = { -232, 125, -206, 153 },
    ["pvp mark"] = { -202, 131.5, -187, 146.5 },
    ["pet happiness"] = { -376, 156, -359, 173 },
    ["druid mana"] = { -516, 119, -236, 123 },
    ["combo points"] = { 183, 135, 231, 143 },
    ["quest boss mark"] = { 521, 130.5, 538, 147.5 },
    ["raid marker"] = { 521, 156, 538, 173 },
    ["target pvp mark"] = { 521, 111, 533, 123 },
    ["target debuffs"] = { 236, 156, 372, 200 },
}
M24.LEFT = { "pvp mark", "pet happiness", "druid mana", "resting mark" }
M24.RIGHT = { "combo points", "quest boss mark", "raid marker", "target pvp mark", "target debuffs" }
M24.SLIM_23 = { "cast bar", "pet bar", "pet boxes room", "player bar", "target bar", "target boxes room", "target of target bar" }

-- Every row of a list (ROWS, ROWS23, ROWS24) set to `value` in the saved options, as Batch.On reads them.
function M24.set(PE, list, value)
    for _, r in ipairs(PE.Batch[list]) do PE.db.options.ctrlLayout[r.key] = value end
    M24.sync(PE)
end

-- Text at 16 and Marks at 16 are reload rows (read once at the login). A test that flips them in
-- the saved options stands in for the next login: the plan's two latches follow the saved rows.
function M24.sync(PE)
    local Plan = PE.LayoutPlan
    Plan.textAtLogin = PE.Batch.On("b25Text") == true
    Plan.marksAtLogin = PE.Batch.On("b25Marks") == true
end

-- One key per overlapping pair: the two names joined with " + ".
function M24.pairs(rects, Plan)
    local out = {}
    for _, o in ipairs(Plan.Overlaps(rects)) do out[o.a .. " + " .. o.b] = true end
    return out
end

-- The pairs of `on` that are not in `off`, as a sorted list.
function M24.newPairs(on, off)
    local out = {}
    for k in pairs(on) do if not off[k] then out[#out + 1] = k end end
    table.sort(out)
    return out
end

function M24.inside(Plan, q)
    local W, H = Plan.SCREEN.w, Plan.SCREEN.h
    return q[1] >= -W / 2 - 1e-9 and q[3] <= W / 2 + 1e-9 and q[2] >= -1e-9 and q[4] <= H + 1e-9
end

function M24.names(r)
    local out = {}
    for name in pairs(r) do out[#out + 1] = name end
    table.sort(out)
    return out
end

-- A client with every 0.22.0 and 0.23.0 row On (Slim bars On in the options handed to the plan)
-- and every 0.24.0 row set to `rows24`.
function M24.client(rows24)
    local rows = {}
    local _, _, PE0 = T23.plan({})
    for _, list in ipairs({ "ROWS", "ROWS23" }) do
        for _, r in ipairs(PE0.Batch[list]) do rows[r.key] = 1 end
    end
    for _, r in ipairs(PE0.Batch.ROWS24) do rows[r.key] = rows24 end
    return T23.plan(rows)
end

test("marks 0.24: rows Off, Plan.SlimRects and Plan.Rects are 0.23.0's", function()
    local Plan, c, PE = T23.plan({})
    local function each(fn)
        for _, size in ipairs(T23.SIZES) do
            for _, side in ipairs({ 0, 1 }) do
                for _, look in ipairs({ 0, 1 }) do
                    for _, moved in ipairs({ false, true }) do
                        local o = TM.opts(size, side, { mapLook = look })
                        if moved then o.charOffsets = { ["player bar"] = { x = 40, y = 30 }, ["target bar"] = { x = -20, y = 10 } } end
                        fn(o, size .. "% side " .. side .. " look " .. look .. (moved and " moved" or ""))
                    end
                end
            end
        end
    end
    for _, rows in ipairs({ { b23Rest = 0, b22Timers = 0, b22Panels = 0 }, { b23Rest = 1, b22Timers = 1, b22Panels = 1 } }) do
        for k, v in pairs(rows) do PE.db.options.ctrlLayout[k] = v end
        local absent = {}
        for _, r in ipairs(PE.Batch.ROWS24) do PE.db.options.ctrlLayout[r.key] = nil end
        each(function(o, what) absent[what] = { Plan.SlimRects(o), Plan.Rects(o) } end)
        M24.set(PE, "ROWS24", 0)
        each(function(o, what)
            eq(Plan.SlimRects(o), absent[what][1], what .. ": SlimRects")
            eq(Plan.Rects(o), absent[what][2], what .. ": Rects")
        end)
        local want = {}
        for i, n in ipairs(M24.SLIM_23) do want[i] = n end
        if rows.b23Rest == 1 then table.insert(want, 5, "resting mark") end
        eq(M24.names(Plan.SlimRects()), want, "the names with the 0.24.0 rows Off")
    end
    eq(Plan.SlimRects()["player bar"], { -516, 125, -236, 153 })
    c:assertClean()
end)

test("marks 0.24: each mark's rectangle at its spot", function()
    local Plan, c, PE = T23.plan({})
    M24.set(PE, "ROWS24", 1)
    local r = Plan.SlimRects()
    for name, want in pairs(M24.SPOTS) do eq(r[name], want, name) end
    -- The bars themselves are where they were.
    eq(r["player bar"], { -516, 125, -236, 153 })
    eq(r["target bar"], { 236, 125, 516, 153 })
    eq(r["target boxes room"], { 236, 156, 376, 177 }, "the room is kept: the timers read it")
    -- One row of debuffs while the game's timers are placed on the Right.
    PE.db.options.ctrlLayout.b22Timers = 1
    eq(Plan.SlimRects({ slim = 1, b22BarsSide = 1 })["target debuffs"], { 236, 156, 372, 177 })
    eq(Plan.SlimRects({ slim = 1, b22BarsSide = 0 })["target debuffs"], { 236, 156, 372, 200 })
    PE.db.options.ctrlLayout.b22Timers = 0
    -- Plan.Rects lists the debuffs in place of the target boxes room.
    local all = Plan.Rects({ slim = 1 })
    eq(all["target boxes room"], nil, "the room is listed under the debuffs")
    for name, want in pairs(M24.SPOTS) do eq(all[name], want, "Rects: " .. name) end
    PE.db.options.ctrlLayout.b24Debuffs = 0
    eq(Plan.Rects({ slim = 1 })["target boxes room"], { 236, 156, 376, 177 })
    eq(Plan.Rects({ slim = 1 })["target debuffs"], nil)
    PE.db.options.ctrlLayout.b24Debuffs = 1
    -- Without Slim bars there is no mark at all.
    for name in pairs(M24.SPOTS) do eq(Plan.Rects({ slim = 0 })[name], nil, "slim Off: " .. name) end
    -- The numbers on Plan.MARKS, as the plan gives them.
    local M = Plan.MARKS
    eq({ M.gap, M.pvp, M.targetPvp, M.happy, M.combo, M.marker, M.mana, M.debuffs, M.totems, M.petPower, M.edge, M.totemGuard },
        { 4, { w = 15, h = 15 }, { w = 12, h = 12, gap = 5 }, { w = 17, h = 17 }, { n = 5, size = 8, step = 10, gap = 5 },
          { size = 17, gap = 5 }, { h = 4, gap = 2 }, { size = 21, gap = 2, perRow = 6, rows = 2 }, { n = 4, size = 17, gap = 2 },
          { h = 3 }, { thin = 2, thick = 3 }, { w = 160, h = 45 } })
    eq(M24.names(Plan.OPTIONAL_SLIM), { "combo gems", "combo points", "druid mana", "kind mark", "pet happiness", "pvp mark",
        "quest boss mark", "raid marker", "resting mark", "target debuffs", "target pvp mark" }) -- 0.25.0: the gems and the dragon
    eq(Plan.MarkOn("b24Combo"), true)
    PE.db.options.ctrlLayout.b24Combo = 0
    eq(Plan.MarkOn("b24Combo"), false)
    -- Each side's marks move with its bar.
    local left, right = {}, {}
    for _, n in ipairs(Plan.ARRANGE_BY["player bar"].rects) do left[n] = true end
    for _, n in ipairs(Plan.ARRANGE_BY["target bar"].rects) do right[n] = true end
    for _, n in ipairs(M24.LEFT) do check(left[n], n .. " does not move with the player bar") end
    for _, n in ipairs(M24.RIGHT) do check(right[n], n .. " does not move with the target bar") end
    c:assertClean()
end)

test("marks 0.24: every row on, nothing new overlaps", function()
    local Plan, c, PE = M24.client(1)
    local checked = 0
    for _, size in ipairs(T23.SIZES) do
        for _, side in ipairs({ 0, 1 }) do
            for _, look in ipairs({ 0, 1 }) do
                local what = size .. "% side " .. side .. " look " .. look
                local o = TM.opts(size, side, { mapLook = look })
                M24.set(PE, "ROWS24", 1)
                local on = Plan.Rects(o)
                M24.set(PE, "ROWS24", 0)
                local off = Plan.Rects(o)
                eq(M24.newPairs(M24.pairs(on, Plan), M24.pairs(off, Plan)), {}, what .. ": new overlaps")
                for name, q in pairs(on) do
                    if not off[name] then
                        check(M24.inside(Plan, q), what .. ": " .. name .. " is off the screen")
                        checked = checked + 1
                    end
                end
                for name in pairs(M24.SPOTS) do check(on[name] ~= nil, what .. ": no " .. name) end
            end
        end
    end
    check(checked >= 20 * 8, "too few new rectangles checked: " .. checked)
    c:assertClean()
end)

-- The Arrange moves: each bar alone ("Twins: free") and both as twins ("Twins: mirrored", the
-- default: Arrange.lua:28, 396-401, 487), out, in (toward the middle) and up.
M24.MOVES = {
    { name = "player bar out", player = { -20, 0 } },
    { name = "player bar in", player = { 20, 0 } },
    { name = "player bar up", player = { 0, 10 } },
    { name = "target bar out", target = { 20, 0 } },
    { name = "target bar in", target = { -20, 0 } },
    { name = "target bar up", target = { 0, 10 } },
    { name = "twins out", player = { -20, 0 }, target = { 20, 0 } },
    { name = "twins in", player = { 20, 0 }, target = { -20, 0 } },
    { name = "twins up", player = { 0, 10 }, target = { 0, 10 } },
}
-- Every overlap a mark may make after such a move, and when; any other is a failure. was: the
-- pair under its 0.23.0 name, there with the rows Off (the debuffs fill the target boxes room).
M24.KNOWN = {
    { pair = "LB+LT prompt + pvp mark", -- more than 13 in: the mark's right end passes the prompt's
      when = function(m) return m.player ~= nil and m.player[1] > 0 end },
    { pair = "RB+RT prompt + combo points", -- more than 9 in, only where the bars are lifted 9.6
      when = function(m, size, panels) return m.target ~= nil and m.target[1] < 0 and size == 120 and panels == 1 end },
    { pair = "buff timer bars + target debuffs", was = "buff timer bars + target boxes room",
      when = function(m, size, panels, side) return m.target ~= nil and m.target[2] > 0 and side == 1 end },
}

function M24.charOffsets(m)
    local out = {}
    if m.player then out["player bar"] = { x = m.player[1], y = m.player[2] } end
    if m.target then out["target bar"] = { x = m.target[1], y = m.target[2] } end
    return out
end

-- What Arrange leaves out of its warning (Arrange.lua IsRoom: the rooms kept for boxes).
function M24.warned(pair)
    for name in pair:gmatch("[^+]+") do
        if name:gsub("^%s+", ""):gsub("%s+$", ""):sub(-5) == " room" then return false end
    end
    return true
end

test("marks 0.24: the marks move with their bar in Arrange", function()
    local Plan, c, PE = M24.client(1)
    local function offsets(r, names, bar)
        local out = {}
        for _, n in ipairs(names) do
            local q, b = r[n], r[bar]
            out[n] = { q[1] - b[1], q[2] - b[2], q[3] - b[1], q[4] - b[2] }
        end
        return out
    end
    local seen = {}
    for _, panels in ipairs({ 0, 1 }) do
        PE.db.options.ctrlLayout.b22Panels = panels
        for _, size in ipairs(T23.SIZES) do
            for _, look in ipairs({ 0, 1 }) do
                for _, side in ipairs({ 0, 1 }) do
                    M24.set(PE, "ROWS24", 1)
                    local base = Plan.Rects(TM.opts(size, side, { mapLook = look }))
                    for _, m in ipairs(M24.MOVES) do
                        local what = m.name .. " at " .. size .. "% look " .. look .. " side " .. side .. " panels " .. panels
                        local o = TM.opts(size, side, { mapLook = look })
                        o.charOffsets = M24.charOffsets(m)
                        M24.set(PE, "ROWS24", 1)
                        local on = Plan.Rects(o)
                        for _, sideBar in ipairs({ { "player bar", M24.LEFT, m.player }, { "target bar", M24.RIGHT, m.target } }) do
                            local bar, names, move = sideBar[1], sideBar[2], sideBar[3] or { 0, 0 }
                            eq({ on[bar][1] - base[bar][1], on[bar][2] - base[bar][2] }, move, what .. ": the " .. bar)
                            eq(offsets(on, names, bar), offsets(base, names, bar), what .. ": a mark left the " .. bar)
                        end
                        M24.set(PE, "ROWS24", 0)
                        local off = Plan.Rects(o)
                        local offPairs = M24.pairs(off, Plan)
                        local want = {}
                        for _, k in ipairs(M24.KNOWN) do
                            if k.when(m, size, panels, side) then
                                want[#want + 1] = k.pair
                                seen[k.pair] = true
                                if k.was then check(offPairs[k.was], what .. ": no " .. k.was .. " with the rows Off") end
                                check(M24.warned(k.pair), k.pair .. ": Arrange would not warn")
                            end
                        end
                        table.sort(want)
                        eq(M24.newPairs(M24.pairs(on, Plan), offPairs), want, what .. ": the new overlaps")
                    end
                end
            end
        end
    end
    for _, k in ipairs(M24.KNOWN) do check(seen[k.pair], k.pair .. " never came") end
    -- How far in is enough: the PvP mark at more than 13 (at every size), the combo points at more
    -- than 9 (at 120% with "Large spell panels, whole" On, where the bars are lifted).
    local function newWith(size, panels, offsetsBy, side)
        PE.db.options.ctrlLayout.b22Panels = panels
        local o = TM.opts(size, side or 0)
        o.charOffsets = offsetsBy
        M24.set(PE, "ROWS24", 1)
        local on = M24.pairs(Plan.Rects(o), Plan)
        M24.set(PE, "ROWS24", 0)
        return M24.newPairs(on, M24.pairs(Plan.Rects(o), Plan))
    end
    for _, size in ipairs(T23.SIZES) do
        eq(newWith(size, 0, { ["player bar"] = { x = 13, y = 0 } }), {}, size .. "%: 13 in")
        eq(newWith(size, 0, { ["player bar"] = { x = 14, y = 0 } }), { "LB+LT prompt + pvp mark" }, size .. "%: 14 in")
    end
    eq(newWith(120, 1, { ["target bar"] = { x = -9, y = 0 } }), {}, "120% lifted: 9 in")
    eq(newWith(120, 1, { ["target bar"] = { x = -10, y = 0 } }), { "RB+RT prompt + combo points" }, "120% lifted: 10 in")
    eq(newWith(110, 1, { ["target bar"] = { x = -20, y = 0 } }), {}, "110% lifted: 20 in")
    -- And the debuffs under the buff timer bars on the Right at more than 4 up.
    eq(newWith(100, 0, { ["target bar"] = { x = 0, y = 4 } }, 1), {}, "4 up")
    eq(newWith(100, 0, { ["target bar"] = { x = 0, y = 5 } }, 1), { "buff timer bars + target debuffs" }, "5 up")
    c:assertClean()
end)

test("marks 0.24: with the timers on the right, the debuffs keep one row", function()
    local Plan, c, PE = M24.client(1)
    for _, size in ipairs(T23.SIZES) do
        for _, side in ipairs({ 0, 1 }) do
            local o = TM.opts(size, side)
            local r = Plan.Rects(o)
            local d = r["target debuffs"]
            eq(d[4] - d[2], side == 1 and 21 or 44, size .. "% side " .. side .. ": rows")
            if side == 1 then
                check(r["buff timer bars"][2] >= d[4], size .. "%: the buff timer bars are not over the debuffs")
            end
        end
    end
    -- The timers not placed (row Off): two rows on either side.
    PE.db.options.ctrlLayout.b22Timers = 0
    local d = Plan.Rects(TM.opts(100, 1))["target debuffs"]
    eq(d[4] - d[2], 44)
    c:assertClean()
end)

test("marks 0.24: the zzz's room is there with either b23Rest or b24States On", function()
    local Plan, c, PE = T23.plan({})
    for _, case in ipairs({ { 0, 0, false }, { 1, 0, true }, { 0, 1, true }, { 1, 1, true } }) do
        PE.db.options.ctrlLayout.b23Rest, PE.db.options.ctrlLayout.b24States = case[1], case[2]
        local q = Plan.SlimRects()["resting mark"]
        local what = "b23Rest " .. case[1] .. " b24States " .. case[2]
        if case[3] then eq(q, M24.SPOTS["resting mark"], what) else eq(q, nil, what) end
        -- The zzz itself still follows b23Rest alone.
        eq(Plan.RestOn(), case[1] == 1, what .. ": RestOn")
    end
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.24.0 (spec 2026-11-30-0.24.0-batch.md, item 13; row b24BarsHigh, "A1"): with our spell
-- pictures off, the game's four full-size bars go in a 2 by 2 block just above the map.
---------------------------------------------------------------------------
local BH = {}
function BH.saved(on) return { options = { ctrlLayout = { b24BarsHigh = on and 1 or 0 } } } end
function BH.plan(on)
    local c, PE = T.new({ saved = BH.saved(on) })
    return PE.LayoutPlan, c, PE
end
BH.A1 = { top = { x = -110, y = 385, s = 1 }, left = { x = -110, y = 290, s = 1 },
    right = { x = 102, y = 385, s = 1 }, both = { x = 102, y = 290, s = 1 } }
BH.off = function(c) c.world.noCooldownFrames = true end

test("bars high: row Off, the full-size spots are 0.23.0's", function()
    local Plan = BH.plan(false)
    eq(Plan.BarsHighOn(), false)
    local full = Plan.FullBarSpots()
    eq(full.top, { x = -220, y = 121, s = 1 })
    eq(full.left, { x = -220, y = 45, s = 1 })
    eq(full.right, { x = 220, y = 121, s = 1 })
    eq(full.both, { x = 220, y = 45, s = 1 })
    eq(full.bottom, Plan.BarSpots().bottom)
end)

test("bars high: row On, the four bars at A1, scale 1, the bottom anchor unchanged, placed through Put", function()
    local c, PE = layoutClient({}, 3, { saved = BH.saved(true), setup = BH.off })
    local Plan = PE.LayoutPlan
    eq(Plan.BarsHighOn(), true)
    local full = Plan.FullBarSpots()
    for k, want in pairs(BH.A1) do eq(full[k], want, k) end
    eq(full.bottom, Plan.BarSpots().bottom, "the bottom anchor")
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    check(PE.FaceBars:Status() ~= nil, "our pictures should be off")
    checkFull(c, PE, "bars high")
    local f = barFrames(c)
    for k, want in pairs(BH.A1) do placedAt(c, f[k], want, "A1 " .. k) end
end)

test("bars high: row On, A1 is clear of every piece with Slim bars On and Off, at every panel size, both map looks, timers on either side", function()
    local Plan, _, PE = BH.plan(true)
    for _, timers in ipairs({ 0, 1 }) do
        PE.db.options.ctrlLayout.b22Timers = timers
        for _, side in ipairs({ 0, 1 }) do
            for _, size in ipairs(Plan.PANEL_SIZES) do
                for _, look in ipairs({ 0, 1 }) do
                    for _, slim in ipairs({ 0, 1 }) do
                        local what = "A1, timers " .. timers .. " side " .. side .. ", " .. size .. "%, look " .. look .. ", slim " .. slim
                        local r = Plan.Rects({ panelSize = size, mapLook = look, slim = slim, b22BarsSide = side })
                        local full = Plan.FullBarSpots()
                        for _, spot in ipairs({ "top", "left", "right", "both" }) do
                            local b = full[spot]
                            local box = { b.x - 104, b.y - 34, b.x + 104, b.y + 34 }
                            for name, o in pairs(r) do
                                if not name:find("diamond") then
                                    check(not overlapArea(box, o), what .. ": the " .. spot .. " bar overlaps " .. name)
                                end
                            end
                            for other, o in pairs(full) do
                                if other ~= spot and other ~= "bottom" then
                                    check(math.abs(o.x - b.x) >= 208 or math.abs(o.y - b.y) >= 68, what .. ": " .. spot .. " overlaps " .. other)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end)

test("bars high: row On, every wheel's choices inside the screen", function()
    local Plan = BH.plan(true)
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        local list = Plan.WheelChoices(size, 1, Plan.FullBarSpots())
        eq(#list, 32)
        for _, r in ipairs(list) do WH.inside(r, size .. "%, " .. tostring(r.name)) end
    end
    for _, spot in ipairs({ "top", "left", "right", "both" }) do
        check(Plan.FullBarSpots()[spot].y >= 98, spot .. " needs a centre 98 up")
    end
    -- No third argument: BarSpots, as before.
    eq(Plan.WheelChoices(100, 1), Plan.WheelChoices(100, 1, Plan.BarSpots(100)))
end)

test("bars high: row On with our pictures showing, BarSpots unchanged and the log says not placed", function()
    local c, PE = layoutClient({}, 3, { saved = BH.saved(true) })
    PE:SetDebug(true)
    local Plan = PE.LayoutPlan
    local off = BH.plan(false)
    eq(Plan.BarSpots(), off.BarSpots())
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    eq(PE.FaceBars:Status(), nil)
    near(frameState(c, barFrames(c).left).scale, 0.6, "under the pictures")
    local n = 0
    for _, l in ipairs(logTexts(c, "ctrlLayout")) do
        if l == "bars high: not placed (the spell pictures are on)" then n = n + 1 end
        check(l ~= "bars high: placed at A1", "placed at A1 with our pictures showing")
    end
    eq(n, 1, "the line once a session")
end)

test("bars high: the log says placed at A1, and nothing while the row is Off", function()
    local c, PE = layoutClient({}, 3, { saved = BH.saved(true), setup = BH.off })
    PE:SetDebug(true)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    local seen = false
    for _, l in ipairs(logTexts(c, "ctrlLayout")) do if l == "bars high: placed at A1" then seen = true end end
    check(seen, "no 'bars high: placed at A1' line")
    local c2, PE2 = layoutClient({}, 3, { saved = BH.saved(false), setup = BH.off })
    PE2:SetDebug(true)
    switchOn(c2, PE2)
    PE2:GetModule("ctrlLayout"):CancelReload()
    for _, l in ipairs(logTexts(c2, "ctrlLayout")) do check(not l:find("bars high", 1, true), "a bars high line with the row Off: " .. l) end
end)

test("bars high: the row counts from the reload", function()
    local Plan, _, PE = BH.plan(false)
    PE.db.options.ctrlLayout.b24BarsHigh = 1
    PE.Batch.Changed("b24BarsHigh")
    eq(Plan.BarsHighOn(), false)
    eq(Plan.FullBarSpots().top, { x = -220, y = 121, s = 1 })
    local Plan2, _, PE2 = BH.plan(true)
    PE2.db.options.ctrlLayout.b24BarsHigh = 0
    PE2.Batch.Changed("b24BarsHigh")
    eq(Plan2.BarsHighOn(), true)
    eq(Plan2.FullBarSpots().top, BH.A1.top)
end)

-- 0.24.0 (item 15): the Debug log's line at a switch-off with a remembered layout.
test("layout 0.24: switch-off names the remembered layout and the one set; the Gamepad fallback; ours not active", function()
    local function offLines(setupAfterOn, withDebug)
        local c, PE = layoutClient({ saved("Mine", 2) }, 4)
        if withDebug ~= false then PE:SetDebug(true) end
        switchOn(c, PE)
        if setupAfterOn then setupAfterOn(c) end
        switchOff(c, PE)
        local out = {}
        for _, text in ipairs(logTexts(c, "ctrlLayout")) do
            if text:find("layout off:", 1, true) then out[#out + 1] = text end
        end
        return out
    end
    eq(offLines(), { 'layout off: remembered "Mine" (type 2, preset none), set "Mine"' })
    -- The remembered layout was deleted meanwhile: the Gamepad preset is used.
    local gone = offLines(function(c)
        local list = c.world.layouts.layouts
        for i = #list, 1, -1 do if list[i].layoutName == "Mine" then table.remove(list, i) end end
        for i, l in ipairs(c.world.layouts.layouts) do
            if l.layoutName == NAME then c.world.layouts.activeLayout = 3 + i end
        end
    end)
    eq(#gone, 1, table.concat(gone, " / "))
    check(gone[1]:find('remembered "Mine" (type 2, preset none), none found, Gamepad preset', 1, true), gone[1])
    -- Ours was not active (another layout picked in Edit Mode): nothing set.
    local idle = offLines(function(c) c.world.layouts.activeLayout = 3 end)
    eq(#idle, 1, table.concat(idle, " / "))
    check(idle[1]:find('(type 2, preset none), ours was not active, nothing set', 1, true), idle[1])
    -- The Debug log off: no line.
    eq(offLines(nil, false), {})
end)

-- Final review (C3): ours active, the remembered layout gone and no Gamepad preset to fall back
-- on (the game's preset number points past its presets): nothing set, and the line says so, not
-- "ours was not active". The switch-off of a login with the feature saved Off.
test("layout 0.24: switch-off with ours active, nothing remembered found and no Gamepad preset says none found", function()
    local c, PE = layoutClient({ saved("Mine", 2) }, 4)
    PE:SetDebug(true)
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    local db = rawget(c.env, "PocketEssentialsDB")
    db.enabled.ctrlLayout = false
    local list = c.world.layouts.layouts
    for i = #list, 1, -1 do if list[i].layoutName == "Mine" then table.remove(list, i) end end
    local active
    for i, l in ipairs(list) do if l.layoutName == NAME then active = 3 + i end end
    check(active ~= nil, "ours is not in the list")
    local c2 = T.new({ gamepadUI = true, saved = db, savedChar = charDB(c), setup = function(x)
        x.world.layouts = { layouts = list, activeLayout = active }
        rawset(x.env.Enum.EditModePresetLayouts, "Gamepad", 99)
    end })
    c2:advance(1)
    local out = {}
    for _, text in ipairs(logTexts(c2, "ctrlLayout")) do
        if text:find("layout off:", 1, true) then out[#out + 1] = text end
    end
    eq(out, { 'layout off: remembered "Mine" (type 2, preset none), none found, no Gamepad preset, nothing set' })
    eq(#c2:callsTo("C_EditMode.SetActiveLayout"), 0, "a layout was set")
end)

---------------------------------------------------------------------------
-- 0.25.0 (spec 2026-12-03-0.25.0-layout.md, plan Task 0): every new spot. Each new rectangle is in
-- Plan.SlimRects or Plan.Rects only while its row is On; the overlap check covers them all at
-- once (the plan's Review Focus 1). Numbers at 100% with the built-in arrangement (the target
-- bar 236 to 516 across, its bottom 125 up; the screen 1365.33 by 768).
---------------------------------------------------------------------------
local B25 = { LEFT = -1365.33 / 2, TOP = 768 }

-- A client with every 0.22.0, 0.23.0 and 0.24.0 row On and every 0.25.0 row set to `rows25`.
function B25.client(rows25)
    local rows = {}
    local _, _, PE0 = T23.plan({})
    for _, list in ipairs({ "ROWS", "ROWS23", "ROWS24" }) do
        for _, r in ipairs(PE0.Batch[list]) do rows[r.key] = 1 end
    end
    for _, r in ipairs(PE0.Batch.ROWS25) do rows[r.key] = rows25 end
    return T23.plan(rows)
end

function B25.nearRect(got, want, what)
    check(type(got) == "table", what .. ": no rectangle")
    for i = 1, 4 do near(got[i], want[i], what .. " " .. i) end
end

-- The overlapping pairs Arrange warns about (the rooms left out, Arrange.lua IsRoom).
function B25.warnedPairs(rects, Plan)
    local out = {}
    for k in pairs(M24.pairs(rects, Plan)) do if M24.warned(k) then out[k] = true end end
    return out
end

test("0.25 spots: rows Off, Plan.SlimRects and Plan.Rects are 0.24.0's", function()
    local Plan, c, PE = M24.client(1)
    eq(Plan.B25On("b25Party"), false)
    for _, rows24 in ipairs({ 0, 1 }) do
        M24.set(PE, "ROWS24", rows24)
        for _, size in ipairs(T23.SIZES) do
            for _, side in ipairs({ 0, 1 }) do
                for _, look in ipairs({ 0, 1 }) do
                    for _, group in ipairs({ "none", "party", "raid" }) do
                        local what = "0.24.0 rows " .. rows24 .. ", " .. size .. "% side " .. side .. " look " .. look .. " " .. group
                        local o = TM.opts(size, side, { mapLook = look, group = group ~= "none" and group or nil })
                        o.charOffsets = { ["player bar"] = { x = 6, y = 4 }, ["target bar"] = { x = -6, y = 4 } }
                        for _, r in ipairs(PE.Batch.ROWS25) do PE.db.options.ctrlLayout[r.key] = nil end
                        M24.sync(PE)
                        local slim, all = Plan.SlimRects(o), Plan.Rects(o)
                        M24.set(PE, "ROWS25", 0)
                        eq(Plan.SlimRects(o), slim, what .. ": SlimRects")
                        eq(Plan.Rects(o), all, what .. ": Rects")
                        for _, name in ipairs({ "combo gems", "kind mark", "teammate 1", "teammate 4", "raid corner", "quest timer" }) do
                            eq(all[name], nil, what .. ": " .. name)
                        end
                        check(all["quest tracker"] ~= nil, what .. ": no quest tracker")
                    end
                end
            end
        end
    end
    eq(Plan.SlimSize(), Plan.SLIM, "the slim bars' sizes with Text at 16 Off")
    c:assertClean()
end)

test("0.25 spots: each new rectangle at its spot", function()
    local Plan, c, PE = T23.plan({ b24PvP = 1, b24Marks = 1, b24Combo = 1 })
    local B = Plan.B25
    eq(B.bars, { w = 280, h = 34, health = 25, power = 7, cast = { h = 18, gap = 2 }, small = { w = 136, h = 22, gap = 3 } })
    eq(B.text, { bar = 16, small = 16, cast = 16, rest = 16, count = 16 })
    eq(B.combo, { n = 5, size = 16, step = 18, gap = 3, glow = 22 })
    eq(B.kind, { w = 20, h = 16, gap = 3 })
    eq({ B.pvp, B.targetPvp, B.castIcon, B.edge }, { { w = 16, h = 16 }, { w = 16, h = 16, gap = 3 }, 18, { big = 3, small = 2 } })
    eq(B.debuffs, { size = 40, gap = 2, perRow = 6, up = 4, numbers = 16 })
    eq(B.team, { w = 66, h = 62, gap = 4, left = 17, bottom = 37, power = 4, name = 20, pad = 4 }) -- the inside: Task 5
    eq(B.raid, { left = 7, top = 7, w = 376, h = 188, frameW = 72, frameH = 36, minW = 72, minH = 36, gap = 4 }) -- the slider minimums and the hint box's gap: Task 6
    eq(B.timers, { utilityLeft = 17, utilityBottom = 8, essentialUp = 4 })
    eq(B.map, { min = 50, max = 200, step = 10, squareOver = 4 })
    eq(B.questTimer, { w = 150, h = 24 })
    eq(B.tooltipDown, 6)
    M24.set(PE, "ROWS25", 1)
    PE.db.options.ctrlLayout.b25Text = 0
    M24.sync(PE)
    eq(Plan.B25On("b25Party"), true)
    eq(Plan.B25On("b25Text"), false)
    local party = Plan.Rects({ slim = 1, hints = 1, group = "party" })
    -- Combo gems: 4 x 18 + 16 = 88 wide, 3 over the target bar's top (153), from its left end.
    eq(party["combo gems"], { 236, 156, 324, 172 })
    eq(party["combo points"], nil, "the gems take the combo points' place")
    -- The dragon: its right edge 3 left of the target bar, centred on the bar (139).
    eq(party["kind mark"], { 213, 131, 233, 147 })
    -- Your debuffs: 6 x 40 + 5 x 2 = 250 by 40, 4 over the combo strip's top (172).
    eq(party["target debuffs"], { 236, 176, 486, 216 })
    -- The target's PvP mark: 3 right of the quest boss mark (521 to 538), centred on the bar.
    eq(party["quest boss mark"], { 521, 130.5, 538, 147.5 })
    eq(party["target pvp mark"], { 541, 131, 557, 147 })
    -- Yours: 16 now, where the 15 was.
    eq(party["pvp mark"], { -202, 131, -186, 147 })
    -- The four teammate boxes: 17 from the left edge, 70 apart, 37 up, 66 by 62.
    for i = 1, 4 do
        local l = B25.LEFT + 17 + (i - 1) * 70
        B25.nearRect(party["teammate " .. i], { l, 37, l + 66, 99 }, "teammate " .. i)
    end
    eq(party["raid corner"], nil, "no raid corner in a party")
    -- The quest timer at the quest list's old top right, and the list gone.
    B25.nearRect(party["quest timer"], { 682.665 - 5 - 150, 739, 682.665 - 5, 763 }, "quest timer")
    eq(party["quest tracker"], nil, "the quest list is off")
    check(party["hint box"] ~= nil, "the hint box is there out of a raid")
    -- In a raid: the corner, 7 from the top left, 376 by 188, and no teammate box; the controls
    -- reminder hides there (spec item 2).
    local raid = Plan.Rects({ slim = 1, hints = 1, group = "raid" })
    B25.nearRect(raid["raid corner"], { B25.LEFT + 7, 573, B25.LEFT + 383, 761 }, "raid corner")
    for i = 1, 4 do eq(raid["teammate " .. i], nil, "a teammate box in a raid") end
    eq(raid["hint box"], nil, "the hint box in a raid")
    -- Alone: neither.
    local alone = Plan.Rects({ slim = 1, hints = 1 })
    eq({ alone["teammate 1"], alone["raid corner"] }, {}, "alone")
    -- Each row alone brings its own.
    for row, names in pairs({ b25Party = { "teammate 1" }, b25Raid = { "raid corner" }, b25Quests = { "quest timer" },
        b25Debuffs = { "target debuffs" }, b25Marks = { "combo gems", "kind mark" } }) do
        M24.set(PE, "ROWS25", 0)
        local before = { party = Plan.Rects({ slim = 1, group = "party" }), raid = Plan.Rects({ slim = 1, group = "raid" }) }
        PE.db.options.ctrlLayout[row] = 1
        M24.sync(PE)
        for _, name in ipairs(names) do
            local where = name == "raid corner" and "raid" or "party"
            local got = Plan.Rects({ slim = 1, group = where })[name]
            check(got ~= nil, row .. ": no " .. name)
            check(name == "target debuffs" or before[where][name] == nil, row .. ": " .. name .. " with the row Off")
        end
    end
    -- Your debuffs keep the combo strip's numbers with Marks at 16 Off, and stand there without
    -- the 0.24.0 row.
    M24.set(PE, "ROWS25", 0)
    PE.db.options.ctrlLayout.b25Debuffs = 1
    eq(Plan.SlimRects()["target debuffs"], { 236, 176, 486, 216 })
    eq(Plan.SlimRects()["combo points"], { 183, 135, 231, 143 }, "the 0.24.0 combo points with Marks at 16 Off")
    -- Without Slim bars there is no slim mark at all; the corner pieces stay.
    M24.set(PE, "ROWS25", 1)
    local noSlim = Plan.Rects({ slim = 0, group = "party" })
    eq({ noSlim["combo gems"], noSlim["kind mark"], noSlim["target debuffs"] }, {})
    -- Final review Minor 6: the teammate boxes run on the slim bars, so they are gone too.
    eq(noSlim["teammate 1"], nil, "a teammate box without Slim bars")
    check(noSlim["quest timer"] ~= nil, "the quest timer")
    c:assertClean()
end)

test("0.25 spots: with Text at 16, the bars are 34, 22 and 18 high and the marks above rise with them", function()
    local Plan, c, PE = T23.plan({ b24PvP = 1, b24Marks = 1, b24Happy = 1, b24Debuffs = 1, b24States = 1, b25Text = 1 })
    eq(Plan.B25On("b25Text"), true)
    local S = Plan.SlimSize()
    eq({ S.x, S.y, S.w, S.h, S.health, S.power }, { 218, 141, 280, 34, 25, 7 })
    eq({ S.cast, S.small, S.boxes, S.tooltip }, { { h = 18, gap = 2 }, { w = 136, h = 22, gap = 3 }, Plan.SLIM.boxes, Plan.SLIM.tooltip })
    eq(Plan.SLIM.h, 28, "Plan.SLIM itself is unchanged")
    local r = Plan.SlimRects()
    eq(r["player bar"], { -516, 125, -236, 159 })
    eq(r["target bar"], { 236, 125, 516, 159 })
    eq(r["cast bar"], { 236, 105, 516, 123 })
    eq(r["pet bar"], { -516, 162, -380, 184 })
    eq(r["target of target bar"], { 380, 162, 516, 184 })
    eq(r["pet boxes room"], { -516, 187, -236, 208 })
    eq(r["target boxes room"], { 236, 162, 376, 183 })
    -- The marks above the bars rise with them; those level with a bar stay centred on it.
    eq(r["raid marker"], { 521, 164.5, 538, 181.5 })
    eq(r["pet happiness"], { -376, 164.5, -359, 181.5 })
    eq(r["quest boss mark"], { 521, 133.5, 538, 150.5 })
    eq(r["target debuffs"], { 236, 162, 372, 206 }, "the 0.24.0 debuffs in the room")
    -- Nothing else changes: the zzz's room and the druid's mana.
    eq(r["resting mark"], { -232, 125, -206, 153 })
    eq(r["druid mana"], { -516, 119, -236, 123 })
    -- With the marks and the debuffs of 0.25.0 too.
    PE.db.options.ctrlLayout.b25Marks, PE.db.options.ctrlLayout.b25Debuffs = 1, 1
    M24.sync(PE)
    r = Plan.SlimRects()
    eq(r["combo gems"], { 236, 162, 324, 178 })
    eq(r["kind mark"], { 213, 134, 233, 150 })
    eq(r["target pvp mark"], { 541, 134, 557, 150 })
    -- Your debuffs 3 over the target of target bar's top (184), as wide as six icons reach.
    eq(r["target debuffs"], { 236, 187, 486, 227 })
    -- Plan.Rects lists the same.
    local all = Plan.Rects({ slim = 1 })
    for _, name in ipairs({ "player bar", "cast bar", "pet bar", "combo gems", "target debuffs" }) do eq(all[name], r[name], name) end
    -- The tooltip's corner 6 lower, so the taller cast bar (bottom 105) stays clear of its top.
    eq({ Plan.TooltipSpot() }, { -10, 4 })
    eq(all.tooltip[2], 4)
    eq(all.tooltip[4], 104)
    check(all.tooltip[4] < all["cast bar"][2], "the tooltip reaches the cast bar")
    local tip = piece(Plan.Pieces({ slim = 1 }), "HudTooltip", nil)
    eq({ tip.anchor.point, tip.anchor.x, tip.anchor.y }, { "BOTTOMRIGHT", -10, 4 })
    -- Off again: 0.24.0's bars and tooltip.
    PE.db.options.ctrlLayout.b25Text = 0
    M24.sync(PE)
    eq(Plan.SlimRects()["player bar"], { -516, 125, -236, 153 })
    eq(Plan.SlimSize(), Plan.SLIM)
    eq({ Plan.TooltipSpot() }, { -10, 10 })
    eq(piece(Plan.Pieces({ slim = 1 }), "HudTooltip", nil).anchor.y, 10)
    c:assertClean()
end)

test("0.25 spots: every row on, nothing new overlaps at 100%, and every overlap at 110% or 120% is one Arrange reports", function()
    local Plan, c, PE = B25.client(1)
    local checked, bad = 0, {}
    for _, size in ipairs(T23.SIZES) do
        for _, side in ipairs({ 0, 1 }) do
            for _, look in ipairs({ 0, 1 }) do
                for _, group in ipairs({ "party", "raid", "raid, the hint box under the raid frames" }) do
                    local what = size .. "% side " .. side .. " look " .. look .. " " .. group
                    -- Task 6: the hint box's setting Under (raidHints 1) moves it and the PE button.
                    local o = TM.opts(size, side, { mapLook = look, group = group == "party" and "party" or "raid",
                        raidHints = group == "raid" and 0 or 1 })
                    M24.set(PE, "ROWS25", 1)
                    local on = Plan.Rects(o)
                    M24.set(PE, "ROWS25", 0)
                    local off = Plan.Rects(o)
                    -- At 100% and under nothing new may overlap (the rooms too); at 110% and 120% an
                    -- overlap is allowed only where Arrange's warning names it (not a room).
                    for _, pair in ipairs(M24.newPairs(M24.pairs(on, Plan), M24.pairs(off, Plan))) do
                        if size <= 100 then
                            bad[#bad + 1] = what .. ": new overlap " .. pair
                        elseif not M24.warned(pair) then
                            bad[#bad + 1] = what .. ": " .. pair .. ", which Arrange does not warn about"
                        end
                    end
                    for name, q in pairs(on) do
                        if not off[name] then
                            check(M24.inside(Plan, q), what .. ": " .. name .. " is off the screen")
                            checked = checked + 1
                        end
                    end
                    for _, name in ipairs({ "combo gems", "kind mark", "quest timer", group == "party" and "teammate 1" or "raid corner" }) do
                        check(on[name] ~= nil, what .. ": no " .. name)
                    end
                end
            end
        end
    end
    local lifted = {}
    -- Final review Important 1: every row On but b25Debuffs, with the 0.24.0 debuffs On: those never
    -- step aside, so the large icons stand a row higher; nothing may overlap unwarned (the merge of
    -- the shared room must not hide a real overlap).
    for _, size in ipairs(T23.SIZES) do
        for _, side in ipairs({ 0, 1 }) do
            for _, look in ipairs({ 0, 1 }) do
                for _, group in ipairs({ "party", "raid" }) do
                    local what = "0.24.0 debuffs, " .. size .. "% side " .. side .. " look " .. look .. " " .. group
                    local o = TM.opts(size, side, { mapLook = look, group = group })
                    M24.set(PE, "ROWS25", 1)
                    PE.db.options.ctrlLayout.b25Debuffs = 0
                    check(PE.Batch.On("b24Debuffs"), what .. ": the 0.24.0 row is Off")
                    local on = Plan.Rects(o)
                    check(on["large timer icons"] ~= nil, what .. ": the large icons are not listed apart")
                    M24.set(PE, "ROWS25", 0)
                    local off = Plan.Rects(o)
                    for _, pair in ipairs(M24.newPairs(M24.pairs(on, Plan), M24.pairs(off, Plan))) do
                        if size <= 100 then
                            bad[#bad + 1] = what .. ": new overlap " .. pair
                        elseif pair == "focus frame + large timer icons room" then
                            -- The lifted room's second row reaches the focus frame at 110% and 120%:
                            -- the parked risk of the mode On (spec "As built", item 3; TESTING 40).
                            lifted[size] = true
                        elseif not M24.warned(pair) then
                            bad[#bad + 1] = what .. ": " .. pair .. ", which Arrange does not warn about"
                        end
                    end
                end
            end
        end
    end
    -- Task 8: the map's size row at 50% and 200%, both looks. Against the same screen with the row Off
    -- (the 0.24.0 map): at 50% nothing new overlaps at 100% and under; at 200% the map grows into its
    -- neighbours, and every new overlap must be one Arrange reports.
    for _, mapSize in ipairs({ 50, 200 }) do
        for _, size in ipairs(T23.SIZES) do
            for _, side in ipairs({ 0, 1 }) do
                for _, look in ipairs({ 0, 1 }) do
                    for _, group in ipairs({ "party", "raid" }) do
                        local what = "map " .. mapSize .. "% " .. size .. "% side " .. side .. " look " .. look .. " " .. group
                        local o = TM.opts(size, side, { mapLook = look, group = group, mapSize = mapSize })
                        M24.set(PE, "ROWS25", 1)
                        local on = Plan.Rects(o)
                        PE.db.options.ctrlLayout.b25Map = 0
                        local off = Plan.Rects(o)
                        PE.db.options.ctrlLayout.b25Map = 1
                        for _, pair in ipairs(M24.newPairs(M24.pairs(on, Plan), M24.pairs(off, Plan))) do
                            if mapSize == 50 and size <= 100 then
                                bad[#bad + 1] = what .. ": new overlap " .. pair
                            elseif not M24.warned(pair) then
                                bad[#bad + 1] = what .. ": " .. pair .. ", which Arrange does not warn about"
                            end
                        end
                        check(on.map ~= nil and M24.inside(Plan, on.map), what .. ": the map is off the screen")
                    end
                end
            end
        end
    end
    -- Review fix 2: the 0.24.0 debuffs with each by-side row alone (b25Debuffs Off).
    for _, row in ipairs({ "b25Timers", "b25Party" }) do
        for _, size in ipairs(T23.SIZES) do
            for _, side in ipairs({ 0, 1 }) do
                for _, look in ipairs({ 0, 1 }) do
                    local what = row .. " alone with the 0.24.0 debuffs, " .. size .. "% side " .. side .. " look " .. look
                    local o = TM.opts(size, side, { mapLook = look, group = "party" })
                    M24.set(PE, "ROWS25", 0)
                    PE.db.options.ctrlLayout.b24Debuffs = 1
                    local off = Plan.Rects(o)
                    PE.db.options.ctrlLayout[row] = 1
                    local on = Plan.Rects(o)
                    for _, pair in ipairs(M24.newPairs(M24.pairs(on, Plan), M24.pairs(off, Plan))) do
                        if size <= 100 then
                            bad[#bad + 1] = what .. ": new overlap " .. pair
                        elseif not M24.warned(pair) then
                            bad[#bad + 1] = what .. ": " .. pair .. ", which Arrange does not warn about"
                        end
                    end
                end
            end
        end
    end
    check(#bad == 0, table.concat(bad, "\n"))
    check(checked >= 40 * 5, "too few new rectangles checked: " .. checked)
    c:assertClean()
end)

test("0.25 spots: each teammate box moves on its own in Arrange", function()
    local Plan, c, PE = T23.plan({ b25Party = 1 })
    for i = 1, 4 do
        local def = Plan.ARRANGE_BY["teammate " .. i]
        check(def ~= nil, "no piece teammate " .. i)
        eq({ def.kind, def.when, def.rects, def.twin }, { "live", "party", { "teammate " .. i } }, "teammate " .. i)
        eq({ Plan.Base(def.key) }, { 0, 0 }, "no built-in amount")
    end
    -- Listed in Arrange only in a party with the row On.
    eq(Plan.TeamShown({ group = "party", slim = 1 }), true)
    eq(Plan.TeamShown({ group = "raid", slim = 1 }), false)
    eq(Plan.TeamShown({ slim = 1 }), false)
    eq(Plan.TeamShown(nil), false)
    -- Final review Minor 6: the boxes run only with Slim bars, so the pieces follow them.
    eq(Plan.TeamShown({ group = "party", slim = 0 }), false, "Slim bars Off")
    eq(Plan.TeamShown({ group = "party" }), false, "Slim bars not saved (Off)")
    PE.db.options.ctrlLayout.b25Party = 0
    eq(Plan.TeamShown({ group = "party", slim = 1 }), false)
    PE.db.options.ctrlLayout.b25Party = 1
    local base = Plan.Rects(TM.opts(100, 0, { group = "party" }))
    for i = 1, 4 do
        local o = TM.opts(100, 0, { group = "party" })
        o.charOffsets = { ["teammate " .. i] = { x = 10, y = -6 } }
        local got = Plan.Rects(o)
        for name, q in pairs(base) do
            if name == "teammate " .. i then
                B25.nearRect(got[name], { q[1] + 10, q[2] - 6, q[3] + 10, q[4] - 6 }, "teammate " .. i .. " moved")
            else
                eq(got[name], q, "teammate " .. i .. " moved " .. name)
            end
        end
    end
    -- Arrange Off: the saved offset counts for nothing.
    local o = TM.opts(100, 0, { group = "party", arrange = 0 })
    o.charOffsets = { ["teammate 1"] = { x = 10, y = -6 } }
    eq(Plan.Rects(o)["teammate 1"], base["teammate 1"])
    -- A live piece: never waiting for Apply.
    eq(Plan.Pending({ arrange = 1, offsets = {}, charOffsets = { ["teammate 1"] = { x = 10, y = 0 } }, group = "party" }),
        Plan.Pending({ arrange = 1, offsets = {}, charOffsets = {}, group = "party" }))
    c:assertClean()
end)

test("0.25 timers: by side with Timers by side, Teammate boxes or Your debuffs bigger alone", function()
    local Plan, c, PE = T23.plan({ b22Timers = 1 })
    -- None of the three On: the 0.23.0 spots.
    local before = { [0] = Plan.TimerSpots(TM.opts(100, 0)), [1] = Plan.TimerSpots(TM.opts(100, 1)) }
    eq(before[1].Essential.point, "BOTTOMRIGHT")
    eq(Plan.TimersBySide(), false)
    for _, row in ipairs({ "b25Timers", "b25Party", "b25Debuffs" }) do
        M24.set(PE, "ROWS25", 0)
        PE.db.options.ctrlLayout[row] = 1
        eq(Plan.TimersBySide(), true, row)
        for _, side in ipairs({ 0, 1 }) do
            local what = row .. " side " .. side
            local o = TM.opts(100, side)
            local cdm = Plan.TimerSpots(o)
            -- The large icons at your debuffs' spot: from the target bar's left, 176 up.
            local e = cdm.Essential
            eq({ e.point, e.y, e.limit, e.settings.IconLimit }, { "BOTTOMLEFT", 176, 6, 6 }, what .. ": large icons")
            near(e.x, TM.HALF + 236, what .. ": large icons x")
            B25.nearRect(e.rect, { 236, 176, 486, 216 }, what .. ": large icons rectangle")
            -- The small icons under the teammate boxes, 17 in and 8 up, no longer than the four boxes.
            local u = cdm.Utility
            eq({ u.point, u.x, u.y, u.limit, u.settings.IconLimit }, { "BOTTOMLEFT", 17, 8, 7, 7 }, what .. ": small icons")
            B25.nearRect(u.rect, { 17 - TM.HALF, 8, 17 - TM.HALF + 180, 32 }, what .. ": small icons rectangle")
            check(u.rect[3] <= 17 - TM.HALF + 4 * 66 + 3 * 4 + 1e-9, what .. ": the small icons run past the boxes")
            check(u.rect[4] <= Plan.B25.team.bottom, what .. ": the small icons reach the boxes")
            -- The tracked buff icons as before; the bars at the left wall whatever the side.
            eq(cdm.BuffIcon, before[side].BuffIcon, what .. ": tracked buff icons")
            eq(cdm.BuffBar, before[0].BuffBar, what .. ": the bars at the wall")
            eq(Plan.TimersSide(o), 0, what)
            -- What the layout is written with.
            local p = piece(Plan.Pieces(o), "CooldownViewer", "Essential")
            eq(p.anchor.point, "BOTTOMLEFT", what)
            near(p.anchor.x, TM.HALF + 236, what .. ": written x")
            eq(p.anchor.y, 176, what .. ": written y")
        end
    end
    -- Back Off: the 0.23.0 spots again.
    M24.set(PE, "ROWS25", 0)
    eq(Plan.TimerSpots(TM.opts(100, 1)), before[1])
    c:assertClean()
end)

test("0.25 timers: the large icons and your debuffs share one room in Auto and Off; with On the icons stand a row higher", function()
    local Plan, c, PE = B25.client(1)
    eq(Plan.DebuffMode({}), 0, "the default")
    eq(Plan.DebuffMode({ debuffMode = 5 }), 0)
    PE.db.options.ctrlLayout.debuffMode = 1
    eq(Plan.DebuffMode({}), 1, "the saved option")
    eq(Plan.DebuffMode(nil), 1)
    eq(Plan.DebuffMode({ debuffMode = 2 }), 2, "the options handed over")
    PE.db.options.ctrlLayout.debuffMode = nil
    for _, size in ipairs(T23.SIZES) do
        for _, side in ipairs({ 0, 1 }) do
            for _, look in ipairs({ 0, 1 }) do
                for _, mode in ipairs({ 0, 1, 2 }) do
                    local what = size .. "% side " .. side .. " look " .. look .. " mode " .. mode
                    local o = TM.opts(size, side, { mapLook = look, group = "party", debuffMode = mode })
                    local r = Plan.Rects(o)
                    local e, d = Plan.TimerSpots(o).Essential.rect, r["target debuffs"]
                    if mode == 1 then
                        local D = Plan.B25.debuffs
                        B25.nearRect(e, { d[1], d[2] + D.size + D.up, d[3], d[4] + D.size + D.up }, what .. ": one row higher")
                        B25.nearRect(r["large timer icons"], e, what .. ": listed")
                        if size == 100 then
                            for _, ov in ipairs(Plan.Overlaps(r)) do
                                for _, n in ipairs({ ov.a, ov.b }) do
                                    check(n ~= "large timer icons" and n ~= "large timer icons room", what .. ": " .. ov.a .. " + " .. ov.b)
                                end
                            end
                        end
                    else
                        B25.nearRect(e, d, what .. ": one room")
                        eq(r["large timer icons"], nil, what .. ": listed twice")
                        check(r["large timer icons room"] ~= nil, what .. ": no room above")
                    end
                end
            end
        end
    end
    -- At 100% with Text at 16: your debuffs 187 up, the large icons 231 with On.
    local on = Plan.Rects(TM.opts(100, 0, { debuffMode = 1 }))
    eq(on["large timer icons"], { 236, 231, 486, 271 })
    -- Moved apart in Arrange: both listed.
    local o = TM.opts(100, 0)
    o.offsets = { ["timer icons"] = { x = 0, y = 60 } }
    local apart = Plan.Rects(o)
    check(apart["large timer icons"] ~= nil and apart["target debuffs"] ~= nil, "moved apart, one is not listed")
    c:assertClean()
end)

-- Review fix 1: the timers by side are written by "Turn all on" and "Turn all off" (which save
-- every row before telling any), and a login brings a layout written before a by-side change in step
-- (opts.b22Wrote.bySide).
function B25.timersClient(extra)
    local ctrl = { b22OwnLayout = 0, slim = 1, b22Timers = 1 }
    for k, v in pairs(extra or {}) do ctrl[k] = v end
    local c, PE = OL.client({ saved = { options = { ctrlLayout = ctrl } } })
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE
end

function B25.essential(c)
    local a = TM.entry(OL.find(c, NAME, 1), 20, 1).anchorInfo
    return a.point, a.offsetX, a.offsetY
end

test("0.25 timers: Turn all on writes the timers by side once, and Turn all off puts them back once", function()
    -- The three by-side rows at once, Text at 16 Off: the large icons 176 up.
    local c, PE = B25.timersClient()
    eq({ B25.essential(c) }, { "BOTTOMRIGHT", 291, 35 }, "before")
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    local three = {}
    for _, r in ipairs(PE.Batch.ROWS25) do
        if r.key == "b25Timers" or r.key == "b25Party" or r.key == "b25Debuffs" then three[#three + 1] = r end
    end
    PE.Batch.SetAll(true, three)
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "Turn all on: one write")
    local point, x, y = B25.essential(c)
    eq({ point, y }, { "BOTTOMLEFT", 176 })
    near(x, TM.HALF + 236, "the large icons at the target bar's left")
    eq(PE.db.options.ctrlLayout.b22Wrote.bySide, 1, "the record")
    saves = #c:callsTo("C_EditMode.SaveLayouts")
    PE.Batch.SetAll(false, PE.Batch.ROWS25)
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "Turn all off: one write")
    eq({ B25.essential(c) }, { "BOTTOMRIGHT", 291, 35 }, "put back")
    eq(PE.db.options.ctrlLayout.b22Wrote.bySide, nil, "the record")
    -- The 0.25.0 Turn all on row with Text at 16 already On: 187 up.
    local c2, PE2 = B25.timersClient({ b25Text = 1 })
    local mod = PE2:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.label == "Everything in 0.25.0" then row = o end end
    saves = #c2:callsTo("C_EditMode.SaveLayouts")
    PE2:Safe("ctrlLayout", row.buttons[1].action, mod)
    c2:advance(0.1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts") - saves, 1, "Turn all on with Text at 16 On: one write")
    point, x, y = B25.essential(c2)
    eq({ point, y }, { "BOTTOMLEFT", 187 })
    near(x, TM.HALF + 236)
    eq(#PE2.errors, 0)
end)

-- Carried review (a) to (c): the debuff mode row rewrites the large icons through the same record.
test("0.25 debuffs: the mode row writes the large icons one row up for On and back for Auto, once each", function()
    local c, PE = B25.timersClient({ b25Debuffs = 1 })
    local mod = PE:GetModule("ctrlLayout")
    eq(mod.opts.debuffMode, 0, "the default is Auto")
    eq(PE.LayoutPlan.DEFAULTS.debuffMode, 0, "Plan.DEFAULTS carries it")
    local row
    for _, o in ipairs(mod.options) do if o.key == "debuffMode" then row = o end end
    check(row ~= nil, "no row debuffMode")
    check(type(row.shown) == "function" and row.shown(mod) == true, "the row is shown while Your debuffs is On")
    local function choose(v)
        mod.opts.debuffMode = v
        PE:Safe("ctrlLayout", row.OnChange, mod, v)
        c:advance(0.1)
    end
    local point, _, y = B25.essential(c)
    eq({ point, y }, { "BOTTOMLEFT", 176 }, "Auto: in the debuffs' room")
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "On: one write")
    eq(select(3, B25.essential(c)), 220, "On: one row higher")
    eq(PE.db.options.ctrlLayout.b22Wrote.debuffUp, 1, "the record")
    saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 0, "On again: nothing")
    choose(2)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "Off: one write")
    eq(select(3, B25.essential(c)), 176, "Off: back in the room")
    eq(PE.db.options.ctrlLayout.b22Wrote.debuffUp, nil, "the record")
    saves = #c:callsTo("C_EditMode.SaveLayouts")
    choose(1)
    choose(0)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 2, "On then Auto: one write each")
    eq(select(3, B25.essential(c)), 176)
    -- Hidden with Your debuffs Off; and a saved On with the row Off raises nothing.
    PE.db.options.ctrlLayout.b25Debuffs = 0
    check(row.shown(mod) == false, "the row is hidden while Your debuffs is Off")
    eq(PE.LayoutPlan.DebuffMode({ debuffMode = 1 }), 0, "Your debuffs Off: Auto")
    eq(#PE.errors, 0)
end)

-- Final review Important 1: the 0.24.0 debuffs by side lift the large icons a row, as the mode On;
-- the row b24Debuffs writes when that changes, once, and the record keeps it (debuffUp).
test("0.25 timers: by side, the 0.24.0 debuffs row writes the large icons one row up and back, once each", function()
    local c, PE = B25.timersClient({ b24Debuffs = 1 })
    local o = PE.db.options.ctrlLayout
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    o.b25Party = 1
    PE.Batch.Changed("b25Party")
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "b25Party On: one write")
    local point, _, y = B25.essential(c)
    eq({ point, y }, { "BOTTOMLEFT", 220 }, "over the 0.24.0 debuffs")
    eq(o.b22Wrote.debuffUp, 1, "the record")
    saves = #c:callsTo("C_EditMode.SaveLayouts")
    o.b24Debuffs = 0
    PE.Batch.Changed("b24Debuffs")
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "b24Debuffs Off: one write")
    eq(select(3, B25.essential(c)), 176, "back in the room")
    eq(o.b22Wrote.debuffUp, nil, "the record")
    saves = #c:callsTo("C_EditMode.SaveLayouts")
    o.b24Debuffs = 1
    PE.Batch.Changed("b24Debuffs")
    c:advance(0.1)
    eq(select(3, B25.essential(c)), 220, "up again")
    -- The 0.25.0 debuffs On (Auto) share the room: down again, one write.
    o.b25Debuffs = 1
    PE.Batch.Changed("b25Debuffs")
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 2, "b24Debuffs On, then b25Debuffs On: one write each")
    eq(select(3, B25.essential(c)), 176, "b25Debuffs Auto: in the room")
    -- Not by side: the 0.24.0 row writes nothing.
    o.b25Debuffs, o.b25Party = 0, 0
    PE.Batch.Changed("b25Party")
    c:advance(0.1)
    saves = #c:callsTo("C_EditMode.SaveLayouts")
    o.b24Debuffs = 0
    PE.Batch.Changed("b24Debuffs")
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 0, "not by side: nothing")
    eq(#PE.errors, 0)
end)

-- Final review Minor 5: the debuff mode changed while Edit Mode is open is put back, and the row
-- b25Debuffs stays On (a put-back of a row RememberApplied did not know set it to nil).
test("0.25 debuffs: a mode change refused in Edit Mode puts the mode back and keeps the row On", function()
    local c, PE = B25.timersClient({ b25Debuffs = 1 })
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, x in ipairs(mod.options) do if x.key == "debuffMode" then row = x end end
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    c.world.editMode = true
    mod.opts.debuffMode = 1
    PE:Safe("ctrlLayout", row.OnChange, mod, 1)
    c:advance(0.1)
    eq(mod.opts.b25Debuffs, 1, "the row stays On")
    eq(mod.opts.debuffMode, 0, "the mode is put back")
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 0, "nothing written")
    c.world.editMode = false
    -- Auto to Off writes nothing, and Off is then the value a refused On goes back to.
    mod.opts.debuffMode = 2
    PE:Safe("ctrlLayout", row.OnChange, mod, 2)
    c:advance(0.1)
    c.world.editMode = true
    mod.opts.debuffMode = 1
    PE:Safe("ctrlLayout", row.OnChange, mod, 1)
    c:advance(0.1)
    eq(mod.opts.debuffMode, 2, "put back to Off, the last value")
    c.world.editMode = false
    -- A row put back in Edit Mode keeps its own last value too: b25Party turned On with Edit Mode open.
    c.world.editMode = true
    mod.opts.b25Party = 1
    PE.Batch.Changed("b25Party")
    c:advance(0.1)
    eq(mod.opts.b25Party, 0, "put back to its own value (never nil)")
    eq(mod.opts.b25Debuffs, 1, "b25Debuffs touched")
    c.world.editMode = false
    eq(#PE.errors, 0)
end)

test("0.25 timers: a login after a by-side change not yet written brings the layout in step, once", function()
    local c, PE = B25.timersClient()
    -- Saved On without its change being heard (a reload cut it short).
    PE.db.options.ctrlLayout.b25Party = 1
    local c2, PE2 = OL.relogin(c)
    c2:advance(1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write at the login")
    local point, _, y = B25.essential(c2)
    eq({ point, y }, { "BOTTOMLEFT", 176 })
    eq(PE2.db.options.ctrlLayout.b22Wrote.bySide, 1)
    PE2:GetModule("ctrlLayout"):CancelReload()
    local c3 = OL.relogin(c2)
    c3:advance(1)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 0, "in step: nothing more")
end)

-- Review fix 2: the 0.24.0 debuffs by side, one row at your debuffs' spot.
-- Final review Important 1: they never step aside, so the large icons stand one row higher, as
-- with the mode On, and both are listed (Arrange checks them as two pieces).
test("0.25 timers: by side, the 0.24.0 debuffs stand in one row at the spot and the large icons one row higher", function()
    local Plan, c, PE = T23.plan({ b22Timers = 1, b24Debuffs = 1 })
    for _, row in ipairs({ "b25Timers", "b25Party" }) do
        M24.set(PE, "ROWS25", 0)
        PE.db.options.ctrlLayout[row] = 1
        local o = TM.opts(100, 1)
        eq(Plan.DebuffRows(o), 1, row)
        eq(Plan.DebuffLift(o), true, row .. ": lifted")
        eq(Plan.SlimRects(o)["target debuffs"], { 236, 176, 372, 197 }, row .. ": one row of 21 at the spot")
        local r = Plan.Rects(o)
        eq(r["target debuffs"], { 236, 176, 372, 197 }, row .. ": listed as themselves")
        eq(r["large timer icons"], { 236, 220, 486, 260 }, row .. ": one row higher, as the mode On")
        for _, ov in ipairs(Plan.Overlaps(r)) do
            local pair = ov.a .. " + " .. ov.b
            check(not (pair:find("target debuffs", 1, true) and pair:find("large timer icons", 1, true)), row .. ": " .. pair)
        end
    end
    -- With the 0.25.0 debuffs On (Auto) the room is shared again; without the 0.24.0 row nothing lifts.
    PE.db.options.ctrlLayout.b25Debuffs = 1
    eq(Plan.DebuffLift(TM.opts(100, 1)), false, "b25Debuffs On, Auto")
    PE.db.options.ctrlLayout.debuffMode = 1
    eq(Plan.DebuffLift(TM.opts(100, 1)), true, "b25Debuffs On, mode On")
    PE.db.options.ctrlLayout.debuffMode, PE.db.options.ctrlLayout.b25Debuffs = nil, 0
    PE.db.options.ctrlLayout.b24Debuffs = 0
    eq(Plan.DebuffLift(TM.opts(100, 1)), false, "no debuffs row")
    PE.db.options.ctrlLayout.b24Debuffs = 1
    M24.set(PE, "ROWS25", 0)
    eq(Plan.DebuffLift(TM.opts(100, 1)), false, "rows Off: 0.24.0")
    M24.set(PE, "ROWS25", 0)
    eq(Plan.DebuffRows(TM.opts(100, 0)), 2, "not by side: two rows")
    eq(Plan.SlimRects(TM.opts(100, 0))["target debuffs"], { 236, 156, 372, 200 })
    c:assertClean()
end)

-- Task 4 (brief names): the four pieces at their sides, at 100% and 120%.
test("timers 0.25: each of the four at its side, at 100% and 120%", function()
    local Plan, c, PE = T23.plan({ b22Timers = 1 })
    for _, size in ipairs({ 100, 120 }) do
        for _, side in ipairs({ 0, 1 }) do
            local what = size .. "% side " .. side
            M24.set(PE, "ROWS25", 0)
            local o = TM.opts(size, side)
            local plain = Plan.TimerSpots(o)
            PE.db.options.ctrlLayout.b25Timers = 1
            local cdm = Plan.TimerSpots(o)
            local e, u = cdm.Essential, cdm.Utility
            eq(e.point, "BOTTOMLEFT", what)
            near(e.rect[1], Plan.SlimRects(o)["target bar"][1], what .. ": large icons at the target bar's left")
            eq(u.point, "BOTTOMLEFT", what)
            near(u.x, Plan.B25.timers.utilityLeft, what .. ": small icons x")
            eq(u.y, Plan.B25.timers.utilityBottom, what .. ": small icons y")
            eq(cdm.BuffBar.point, "BOTTOMLEFT", what)
            eq(cdm.BuffBar, Plan.TimerSpots(TM.opts(size, 0)).BuffBar, what .. ": the bars at the wall, whatever the side")
            eq(cdm.BuffIcon, plain.BuffIcon, what .. ": tracked buff icons as today")
        end
    end
    c:assertClean()
end)

test("timers 0.25: with mode On and ours shown, the large row sits one row higher", function()
    local Plan, c = T23.plan({ b22Timers = 1, b25Timers = 1, b25Debuffs = 1 })
    local D = Plan.B25.debuffs
    local auto = Plan.TimerSpots(TM.opts(100, 0, { debuffMode = 0 })).Essential
    local on = Plan.TimerSpots(TM.opts(100, 0, { debuffMode = 1 })).Essential
    eq(on.y, auto.y + D.size + D.up, "one row higher")
    eq(on.x, auto.x)
    c:assertClean()
end)

test("timers 0.25: rows Off, the spots are 0.24.0's", function()
    local Plan, c, PE = T23.plan({ b22Timers = 1 })
    for _, side in ipairs({ 0, 1 }) do
        local o = TM.opts(100, side)
        local off = Plan.TimerSpots(o)
        eq(Plan.TimersBySide(), false)
        eq({ off.Essential.point, off.Essential.x, off.Essential.y, off.Utility.x, off.Utility.y },
            { "BOTTOMRIGHT", 291 - 0, 35, 291, 8 }, "side " .. side)
        PE.db.options.ctrlLayout.b25Timers = 1
        eq(Plan.TimerSpots(o).Essential.point, "BOTTOMLEFT", "On: by side")
        PE.db.options.ctrlLayout.b25Timers = 0
        eq(Plan.TimerSpots(o), off, "side " .. side .. ": back to the same")
    end
    c:assertClean()
end)

test("timers 0.25: the small row never runs past the teammate boxes", function()
    local Plan, c = T23.plan({ b22Timers = 1, b25Timers = 1 })
    local B = Plan.B25
    local width = 4 * B.team.w + 3 * B.team.gap
    for _, size in ipairs(T23.SIZES) do
        for _, side in ipairs({ 0, 1 }) do
            local u = Plan.TimerSpots(TM.opts(size, side)).Utility
            check(u.rect[3] - u.rect[1] <= width + 1e-9, size .. "% side " .. side .. ": wider than the boxes")
            eq(u.settings.IconLimit, u.limit, size .. "%: the setting follows the cap")
        end
    end
    c:assertClean()
end)

-- Task 4: the debug line when the spots are written by side and when they go back.
test("timers 0.25: the log names the by-side spots when written, and the 0.23.0 spots when they go back", function()
    local c, PE = B25.timersClient()
    PE.debugOn = true
    local function count(text)
        local n = 0
        for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines or {}) do
            if tostring(line):find(text, 1, true) then n = n + 1 end
        end
        return n
    end
    local BY = "timers: by side (large by the target, small under the team)"
    PE.db.options.ctrlLayout.b25Timers = 1
    PE.Batch.Changed("b25Timers")
    c:advance(0.1)
    eq(count(BY), 1, "written once")
    local back = count("timers: not by side: the 0.23.0 spots")
    PE.db.options.ctrlLayout.b25Timers = 0
    PE.Batch.Changed("b25Timers")
    c:advance(0.1)
    eq(count(BY), 1, "not again when put back")
    eq(count("timers: not by side: the 0.23.0 spots") - back, 1, "put back, once")
    PE:GetModule("ctrlLayout"):CancelReload()
end)

test("text at 16 and marks at 16 count from the reload: turning a row On leaves the bars at 28, 17 and 12", function()
    local Plan, _, PE = BH.plan(false)
    PE.db.options.ctrlLayout.b25Text, PE.db.options.ctrlLayout.b25Marks = 1, 1
    PE.Batch.Changed("b25Text")
    PE.Batch.Changed("b25Marks")
    eq({ Plan.Text16On(), Plan.Marks16On() }, { false, false })
    local S = Plan.SlimSize()
    eq({ S.h, S.small.h, S.cast.h }, { 28, 17, 12 })
    eq(Plan.SlimText(), { bar = 12, small = 11, cast = 10, rest = 14, count = 10 })
    eq(Plan.SlimRects()["player bar"], { -516, 125, -236, 153 })
    eq({ Plan.TooltipSpot() }, { -10, 10 })
    eq(Plan.TotemSpec().size, 17)
    check(Plan.SlimRects()["combo gems"] == nil, "the gems before the reload")
    -- On at the login, then Off: still 34 until the reload.
    local Plan2, _, PE2 = T23.plan({ b25Text = 1, b25Marks = 1 })
    PE2.db.options.ctrlLayout.b25Text, PE2.db.options.ctrlLayout.b25Marks = 0, 0
    PE2.Batch.Changed("b25Text")
    eq({ Plan2.Text16On(), Plan2.Marks16On() }, { true, true })
    eq(Plan2.SlimSize().h, 34)
    eq(Plan2.SlimText().bar, 16)
    eq(Plan2.TotemSpec().size, 24)
end)

-- Review fix 1 (Task 1): the tooltip's corner and the large icons are written into the layout at
-- the login after Text at 16 changes (the written record's text16), once, and put back the same way.
test("0.25 text: Text at 16 On then a reload writes the tooltip 6 lower and the large icons up once; Off then a reload puts them back", function()
    local c, PE = B25.timersClient({ b25Timers = 1 })
    local function tip(cl) return TM.entry(OL.find(cl, NAME, 1), SYS.HudTooltip).anchorInfo.offsetY end
    local before = tip(c)
    eq(select(3, B25.essential(c)), 176)
    -- Saved On without a reload: nothing is written by the tap itself.
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    PE.db.options.ctrlLayout.b25Text = 1
    PE.Batch.Changed("b25Text")
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 0, "no write before the reload")
    eq(tip(c), before)
    local c2, PE2 = OL.relogin(c)
    c2:advance(1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write at the login")
    eq(tip(c2), before - 6, "the tooltip 6 lower")
    eq(select(3, B25.essential(c2)), 187, "the large icons at their Text at 16 spot")
    eq(PE2.db.options.ctrlLayout.b22Wrote.text16, 1, "the record")
    PE2:GetModule("ctrlLayout"):CancelReload()
    local c3, PE3 = OL.relogin(c2)
    c3:advance(1)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 0, "a second login writes nothing")
    PE3.db.options.ctrlLayout.b25Text = 0
    local c4, PE4 = OL.relogin(c3)
    c4:advance(1)
    eq(#c4:callsTo("C_EditMode.SaveLayouts"), 1, "Off: one write at the login")
    eq(tip(c4), before, "the tooltip back")
    eq(select(3, B25.essential(c4)), 176, "the large icons back")
    eq(PE4.db.options.ctrlLayout.b22Wrote.text16, nil, "the record")
    PE4:GetModule("ctrlLayout"):CancelReload()
    local c5 = OL.relogin(c4)
    c5:advance(1)
    eq(#c5:callsTo("C_EditMode.SaveLayouts"), 0, "in step again")
end)

-- Task 5 (row b25Party): the game's party frames are written at the first teammate box, out of the
-- top lines of the chat, and put back exactly as they were when the row goes Off; one write either
-- way, with the game's timers placed (their by-side write takes the party frames too) or not.
function B25.party(c)
    local layout = OL.find(c, NAME, 1)
    return layout and TM.entry(layout, 3, 4)
end

test("0.25 party: the row writes the game's party frames at the first box, not raid style, once; Off puts them back", function()
    for _, timers in ipairs({ 1, 0 }) do
        local what = timers == 1 and "with the timers placed: " or "without the timers: "
        local c, PE = B25.timersClient({ b22Timers = timers })
        local mod = PE:GetModule("ctrlLayout")
        local before = deepCopy(B25.party(c))
        check(type(before) == "table", what .. "the preset holds no party frames")
        eq(before.anchorInfo.relativeTo, "CompactRaidFrameManager", what .. "the preset's spot")
        local saves = #c:callsTo("C_EditMode.SaveLayouts")
        PE.db.options.ctrlLayout.b25Party = 1
        PE.Batch.Changed("b25Party")
        c:advance(0.1)
        eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, what .. "one write")
        eq(reloadReason(PE), RELOAD, what .. "the reload")
        local a = B25.party(c).anchorInfo
        eq({ a.point, a.relativeTo, a.relativePoint, a.offsetX, a.offsetY }, { "BOTTOMLEFT", "UIParent", "BOTTOMLEFT", 17, 37 }, what)
        eq(B25.party(c).isInDefaultPosition, false, what)
        eq(settingValue(B25.party(c), 4), 0, what .. "not raid style")
        eq(mod.opts.b22Wrote.party, 1, what .. "the record")
        check(type(mod.opts.b25PartyBefore) == "table", what .. "what was there is kept")
        -- Off: exactly as it was, in one write.
        mod:CancelReload()
        saves = #c:callsTo("C_EditMode.SaveLayouts")
        PE.db.options.ctrlLayout.b25Party = 0
        PE.Batch.Changed("b25Party")
        c:advance(0.1)
        eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, what .. "one write to put back")
        eq(B25.party(c), before, what .. "put back")
        eq(mod.opts.b25PartyBefore, nil, what)
        eq(type(mod.opts.b22Wrote) == "table" and mod.opts.b22Wrote.party or nil, nil, what .. "the record")
        eq(#PE.errors, 0, what)
        c:assertClean()
    end
    -- Without Slim bars the row writes nothing: the game's party frames stay where the game has them.
    local c, PE = B25.timersClient({ slim = 0, b22Timers = 0 })
    local saves = #c:callsTo("C_EditMode.SaveLayouts")
    PE.db.options.ctrlLayout.b25Party = 1
    PE.Batch.Changed("b25Party")
    c:advance(0.1)
    eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 0, "without Slim bars")
    eq(B25.party(c).anchorInfo.relativeTo, "CompactRaidFrameManager")
end)

test("0.25 party: a layout built with the row On holds the party frames there, and a login after a change brings it in step", function()
    local c, PE = B25.timersClient({ b25Party = 1, b22Timers = 0 })
    local a = B25.party(c).anchorInfo
    eq({ a.point, a.offsetX, a.offsetY }, { "BOTTOMLEFT", 17, 37 }, "built there")
    local mod = PE:GetModule("ctrlLayout")
    eq(mod.opts.b22Wrote.party, 1, "the record")
    check(type(mod.opts.b25PartyBefore) == "table", "the preset's entry is kept")
    -- The row saved Off without its change being heard (as after a reload): the next login puts them back.
    PE.db.options.ctrlLayout.b25Party = 0
    local c2, PE2 = OL.relogin(c)
    c2:advance(1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write at the login")
    eq(B25.party(c2).anchorInfo.relativeTo, "CompactRaidFrameManager", "put back at the login")
    eq(PE2.db.options.ctrlLayout.b25PartyBefore, nil)
    eq(type(PE2.db.options.ctrlLayout.b22Wrote) == "table" and PE2.db.options.ctrlLayout.b22Wrote.party or nil, nil)
    PE2:GetModule("ctrlLayout"):CancelReload()
    local c3 = OL.relogin(c2)
    c3:advance(1)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 0, "in step: nothing more")
    eq(#PE2.errors, 0)
end)

-- Task 6 (row b25Raid, spec item 2): the game's raid frames in the top left corner, at the
-- smallest frame size, one column per group; the controls reminder hides in a raid unless its
-- setting puts it under the raid frames, and the PE button stays under both.
function B25.raid(c)
    local layout = OL.find(c, NAME, 1)
    return layout and TM.entry(layout, 3, 5)
end

-- A layout client with the game's hint box (shown, "1"), the Controls reminder row On, the rows
-- given, switched on.
function B25.raidClient(extra, setup)
    local ctrl = { b22OwnLayout = 0, slim = 1, b22Timers = 0, hints = 1 }
    for k, v in pairs(extra or {}) do ctrl[k] = v end
    local c, PE = OL.client({ saved = { options = { ctrlLayout = ctrl } }, setup = function(c2)
        c2.world.cvars[HINTS] = "1"
        c2:addHintBox()
        if setup then setup(c2) end
    end })
    switchOn(c, PE)
    PE:GetModule("ctrlLayout"):CancelReload()
    return c, PE, PE:GetModule("ctrlLayout")
end

function B25.raidLines(c)
    local out = {}
    for _, t in ipairs(logTexts(c, "ctrlLayout")) do if t:match("^raid: ") then out[#out + 1] = t end end
    return out
end

-- The frames ControllerLayout.lua made that hold an event.
function B25.layoutHolds(c, event)
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile and tostring(rec.addonFile):find("ControllerLayout") and rec.events[event] then return true end
    end
    return false
end

test("raid: the Raid piece is written at the top left, smallest frames, groups in columns", function()
    -- The plan: whatever the group and the Slim bars, while the row is On.
    local Plan, c0, PE0 = T23.plan({ b25Raid = 1 })
    eq(Plan.B25.raid, { left = 7, top = 7, w = 376, h = 188, frameW = 72, frameH = 36, minW = 72, minH = 36, gap = 4 })
    for _, o in ipairs({ { slim = 0 }, { slim = 1 }, { slim = 1, group = "raid" }, { slim = 0, group = "party" } }) do
        local p = piece(Plan.Pieces(o), "UnitFrame", "Raid")
        check(p ~= nil, "no Raid piece")
        eq({ p.anchor.point, p.anchor.relativeTo, p.anchor.relativePoint, p.anchor.x, p.anchor.y },
            { "TOPLEFT", "UIParent", "TOPLEFT", 7, -7 })
        -- Stored as steps from the slider's least (EditModeSettingDisplayInfo.lua:16-22, 277-298):
        -- 72 wide and 36 high are 0 and 0.
        eq(p.settings, { FrameWidth = 0, FrameHeight = 0, RaidGroupDisplayType = "SeparateGroupsVertical" })
        eq(p.moved, true)
    end
    -- Apply turns the group columns into the game's number (Enum.RaidGroupDisplayType).
    local e = fakeEnums()
    e.index.UnitFrame.Raid = 5
    e.setting.UnitFrame.FrameWidth, e.setting.UnitFrame.FrameHeight, e.setting.UnitFrame.RaidGroupDisplayType = 10, 11, 13
    e.value = { RaidGroupDisplayType = { SeparateGroupsVertical = 0 } }
    local layout = { systems = { { system = e.system.UnitFrame, systemIndex = 5, settings = { { setting = 13, value = 2 } } } } }
    eq(Plan.Apply(layout, { piece(Plan.Pieces({}), "UnitFrame", "Raid") }, e), 1)
    eq({ settingValue(layout.systems[1], 10), settingValue(layout.systems[1], 11), settingValue(layout.systems[1], 13) }, { 0, 0, 0 })
    -- The layout: one write each way, the player's own sizes put back exactly.
    for _, timers in ipairs({ 1, 0 }) do
        local what = timers == 1 and "with the timers placed: " or "without the timers: "
        local c, PE, mod = B25.raidClient({ b22Timers = timers })
        local entry = B25.raid(c)
        check(type(entry) == "table", what .. "the preset holds no raid frames")
        eq(entry.anchorInfo.relativeTo, "CompactRaidFrameManager", what .. "the preset's spot")
        entry.settings = { { setting = 10, value = 26 }, { setting = 11, value = 8 }, { setting = 13, value = 2 } } -- made larger in Edit Mode
        local before = deepCopy(entry)
        local saves = #c:callsTo("C_EditMode.SaveLayouts")
        PE.db.options.ctrlLayout.b25Raid = 1
        PE.Batch.Changed("b25Raid")
        c:advance(0.1)
        eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, what .. "one write")
        eq(reloadReason(PE), RELOAD, what .. "the reload")
        local a = B25.raid(c).anchorInfo
        eq({ a.point, a.relativeTo, a.relativePoint, a.offsetX, a.offsetY }, { "TOPLEFT", "UIParent", "TOPLEFT", 7, -7 }, what)
        eq(B25.raid(c).isInDefaultPosition, false, what)
        eq({ settingValue(B25.raid(c), 10), settingValue(B25.raid(c), 11), settingValue(B25.raid(c), 13) }, { 0, 0, 0 },
            what .. "72 by 36, separate groups in columns")
        eq(mod.opts.b22Wrote.raid, 1, what .. "the record")
        check(type(mod.opts.b25RaidBefore) == "table", what .. "what was there is kept")
        mod:CancelReload()
        saves = #c:callsTo("C_EditMode.SaveLayouts")
        PE.db.options.ctrlLayout.b25Raid = 0
        PE.Batch.Changed("b25Raid")
        c:advance(0.1)
        eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, what .. "one write to put back")
        eq(B25.raid(c), before, what .. "put back")
        eq(mod.opts.b25RaidBefore, nil, what)
        eq(type(mod.opts.b22Wrote) == "table" and mod.opts.b22Wrote.raid or nil, nil, what .. "the record")
        eq(#PE.errors, 0, what)
        c:assertClean()
    end
    -- Turn all on and off: one write each, Slim bars On or Off.
    for _, slim in ipairs({ 1, 0 }) do
        local c, PE = B25.raidClient({ slim = slim, b22Timers = slim })
        local saves = #c:callsTo("C_EditMode.SaveLayouts")
        PE.Batch.SetAll(true, PE.Batch.ROWS25)
        c:advance(0.1)
        eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "Turn all on, Slim bars " .. slim .. ": one write")
        eq(B25.raid(c).anchorInfo.relativeTo, "UIParent", "Turn all on, Slim bars " .. slim)
        saves = #c:callsTo("C_EditMode.SaveLayouts")
        PE.Batch.SetAll(false, PE.Batch.ROWS25)
        c:advance(0.1)
        eq(#c:callsTo("C_EditMode.SaveLayouts") - saves, 1, "Turn all off, Slim bars " .. slim .. ": one write")
        eq(B25.raid(c).anchorInfo.relativeTo, "CompactRaidFrameManager", "Turn all off, Slim bars " .. slim)
        eq(#PE.errors, 0)
    end
    -- Built with the row On, then saved Off unheard: the next login puts them back, once.
    local c, PE = B25.raidClient({ b25Raid = 1 })
    eq(B25.raid(c).anchorInfo.relativeTo, "UIParent", "built there")
    eq(PE.db.options.ctrlLayout.b22Wrote.raid, 1, "the record")
    PE.db.options.ctrlLayout.b25Raid = 0
    local c2, PE2 = OL.relogin(c)
    c2:advance(1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write at the login")
    eq(B25.raid(c2).anchorInfo.relativeTo, "CompactRaidFrameManager", "put back at the login")
    PE2:GetModule("ctrlLayout"):CancelReload()
    local c3 = OL.relogin(c2)
    c3:advance(1)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 0, "in step: nothing more")
    eq(#PE2.errors, 0)
    c0:assertClean()
end)

test("raid: in a raid the reminder hides; with the row's setting Under, it sits under the raid frames and the PE button below it", function()
    for _, timers in ipairs({ 0, 1 }) do
        local what = timers == 1 and "with the timers placed: " or "without the timers: "
        local c, PE, mod = B25.raidClient({ b25Raid = 1, b22Timers = timers }, function(c2) c2.world.group = "raid" end)
        local Plan = PE.LayoutPlan
        local legend = c.env.GamepadPersistentInputLegend
        local UI = c.env.UIParent
        eq(c.world.cvars[HINTS], "0", what .. "hidden in a raid, with the Controls reminder row On")
        eq(pointsOf(c, legend), { { "TOPLEFT", UI, "TOPLEFT", 5, -5 } }, what .. "not moved")
        eq(B25.raidLines(c), { "raid: frames in the top left corner, reminder hidden (setting Off)" }, what)
        local r = Plan.Rects(mod:View())
        B25.nearRect(r["raid corner"], { B25.LEFT + 7, 573, B25.LEFT + 383, 761 }, what .. "raid corner")
        eq(r["hint box"], nil, what .. "no hint box")
        check(r["round button"][4] <= 573 + 1e-9, what .. "the PE button reaches into the raid frames")
        -- The setting row, shown only with the row On.
        local row = optRow(PE, "raidHints")
        check(row ~= nil, "no row raidHints")
        eq(row.label, "Controls reminder in a raid")
        eq(row.choices, { { value = 0, label = "Off" }, { value = 1, label = "Under the raid frames" } })
        eq(row.shown(mod), true)
        eq(mod.opts.raidHints, 0, "the default is Off")
        eq(Plan.DEFAULTS.raidHints, 0)
        -- Under the raid frames: shown, 192 lower (the corner's 188 and 4), and the PE button under it.
        choose(c, PE, "raidHints", 1)
        eq(c.world.cvars[HINTS], "1", what .. "shown")
        eq(pointsOf(c, legend), { { "TOPLEFT", UI, "TOPLEFT", 5, -197 } }, what .. "under the raid frames")
        r = Plan.Rects(mod:View())
        B25.nearRect(r["hint box"], { B25.LEFT + 5, 471, B25.LEFT + 205, 571 }, what .. "hint box")
        if timers == 0 then
            check(r["round button"][4] <= 471 + 1e-9, what .. "the PE button reaches into the reminder: " .. r["round button"][4])
        else
            -- No room between the hint box and the chat: beside the hint box, under the raid frames.
            near(r["round button"][1], B25.LEFT + 209, what .. "the PE button beside the hint box")
            check(r["round button"][4] <= 573 + 1e-9, what .. "the PE button reaches into the raid frames")
        end
        for _, size in ipairs({ 100, 110, 120 }) do
            local o = TM.opts(size, 0, { group = "raid", raidHints = 1 })
            local q = Plan.Rects(o)
            for _, name in ipairs({ "hint box", "raid corner", "chat" }) do
                check(not overlapArea(q["round button"], q[name]), what .. size .. "%: the PE button overlaps the " .. name)
            end
        end
        local _, hx, hy = mod:HubSpot()
        local hub = { B25.LEFT + hx, hy, B25.LEFT + hx + 72 * 768 / 720, hy + 72 * 768 / 720 }
        eq(overlapArea(hub, r["hint box"]), false, what .. "the PE button's spot and the hint box")
        eq(B25.raidLines(c)[2], "raid: frames in the top left corner, reminder under them (setting Under the raid frames)", what)
        -- Shown in a raid even with the Controls reminder row Off; outside a raid the row counts.
        choose(c, PE, "hints", 0)
        eq(c.world.cvars[HINTS], "1", what .. "the raid setting counts in a raid")
        c.world.group = "party"
        c:fire("GROUP_ROSTER_UPDATE")
        c:advance(0.1)
        eq(c.world.cvars[HINTS], "0", what .. "out of the raid: the Controls reminder row (Off)")
        eq(pointsOf(c, legend), { { "TOPLEFT", UI, "TOPLEFT", 5, -5 } }, what .. "back at its own spot")
        r = Plan.Rects(mod:View())
        eq(r["raid corner"], nil, what)
        eq(B25.raidLines(c)[3], "raid: out of the raid, the reminder as the Controls reminder row has it", what)
        -- Back in, then the row Off: everything as 0.24.0.
        c.world.group = "raid"
        c:fire("GROUP_ROSTER_UPDATE")
        c:advance(0.1)
        eq(pointsOf(c, legend), { { "TOPLEFT", UI, "TOPLEFT", 5, -197 } }, what .. "under again")
        PE.db.options.ctrlLayout.b25Raid = 0
        PE.Batch.Changed("b25Raid")
        c:advance(0.1)
        eq(c.world.cvars[HINTS], "0", what .. "row Off: the Controls reminder row")
        eq(pointsOf(c, legend), { { "TOPLEFT", UI, "TOPLEFT", 5, -5 } }, what .. "row Off: its own spot")
        eq(row.shown(mod), false, "the setting row hides with the row Off")
        eq(B25.layoutHolds(c, "GROUP_ROSTER_UPDATE"), false, what .. "row Off: no group event held")
        -- Switched off: the player's own value and spot.
        PE.db.options.ctrlLayout.b25Raid = 1
        PE.Batch.Changed("b25Raid")
        c:advance(0.1)
        switchOff(c, PE)
        eq(c.world.cvars[HINTS], "1", what .. "switched off: the player's value")
        eq(pointsOf(c, legend), { { "TOPLEFT", UI, "TOPLEFT", 5, -5 } }, what .. "switched off: its own spot")
        eq(#PE.errors, 0, what)
        c:assertClean()
    end
end)

test("raid: row Off, the Raid piece and the reminder are 0.24.0's", function()
    local asked = 0
    local c, PE, mod = B25.raidClient({ raidHints = 1 }, function(c2)
        c2.world.group = "raid"
        for _, name in ipairs({ "IsInRaid" }) do
            local real = rawget(c2.env, name)
            rawset(c2.env, name, function(...) asked = asked + 1 return real(...) end)
        end
    end)
    local Plan = PE.LayoutPlan
    eq(piece(Plan.Pieces({ slim = 1 }), "UnitFrame", "Raid"), nil, "no Raid piece")
    eq(B25.raid(c).anchorInfo.relativeTo, "CompactRaidFrameManager", "the preset's spot")
    eq(c.world.cvars[HINTS], "1", "the Controls reminder row, in a raid too")
    eq(pointsOf(c, c.env.GamepadPersistentInputLegend), { { "TOPLEFT", c.env.UIParent, "TOPLEFT", 5, -5 } })
    eq(#c:callsTo("GamepadPersistentInputLegend:SetPoint") + #c:callsTo("GamepadPersistentInputLegend:ClearAllPoints"), 0, "never moved")
    eq(B25.raidLines(c), {})
    eq(asked, 0, "the group asked with the row Off")
    eq(B25.layoutHolds(c, "GROUP_ROSTER_UPDATE"), false, "no group event held")
    eq(Plan.RaidHints({ raidHints = 1, group = "raid" }), 0, "the setting counts only with the row On")
    for _, group in ipairs({ "raid", "party" }) do
        for _, timers in ipairs({ 0, 1 }) do
            local o = TM.opts(100, 0, { group = group, b22Timers = timers, raidHints = 1 })
            local r = Plan.Rects(o)
            local plain = Plan.Rects(TM.opts(100, 0, { b22Timers = timers }))
            eq(r["hint box"], plain["hint box"], group .. ": the hint box")
            eq(r["round button"], plain["round button"], group .. ": the PE button")
            eq(r["raid corner"], nil)
            eq({ Plan.HubSpot(o) }, { Plan.HubSpot(TM.opts(100, 0, { b22Timers = timers })) }, group .. ": HubSpot")
        end
    end
    eq(optRow(PE, "raidHints").shown(mod), false, "the setting row hidden")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("raid: joining in a fight changes nothing until the fight ends, then once", function()
    local c, PE, mod = B25.raidClient({ b25Raid = 1, raidHints = 1, hints = 0 })
    local legend = c.env.GamepadPersistentInputLegend
    eq(c.world.cvars[HINTS], "0", "in a party: the Controls reminder row (Off)")
    local writes, moves = hintWrites(c), #c:callsTo("GamepadPersistentInputLegend:SetPoint")
    c:enterCombat()
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq(hintWrites(c), writes, "a write in the fight")
    eq(#c:callsTo("GamepadPersistentInputLegend:SetPoint"), moves, "a move in the fight")
    eq(c.world.cvars[HINTS], "0")
    eq(#c.blocked, 0)
    c:leaveCombat()
    c:advance(0.1)
    eq(hintWrites(c) - writes, 1, "one write when the fight ends")
    eq(#c:callsTo("GamepadPersistentInputLegend:SetPoint") - moves, 1, "one move when the fight ends")
    eq(c.world.cvars[HINTS], "1")
    eq(pointsOf(c, legend), { { "TOPLEFT", c.env.UIParent, "TOPLEFT", 5, -197 } })
    eq(B25.raidLines(c), { "raid: frames in the top left corner, reminder under them (setting Under the raid frames)" })
    -- A roster change inside the raid changes nothing.
    writes = hintWrites(c)
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(0.1)
    eq(hintWrites(c), writes, "a roster change in the raid")
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- Task 6 review fix 1: the game keeps the hint box setting between sessions, so the raid state it was
-- written for is saved with it (opts.hintsRaid): a login with another raid state, or with the row now
-- Off, writes the right value once; the next login writes nothing.
test("raid: a login out of the raid, or with the row Off, after a raid write writes the reminder's value once", function()
    local function relogin(c, group, value)
        return OL.relogin(c, { setup = function(c2)
            c2.world.cvars[HINTS] = value -- the setting as the game kept it (relogin does not carry it)
            c2.world.group = group
            c2:addHintBox()
        end })
    end
    for _, case in ipairs({
        { what = "out of the raid: ", row = 1, raidHints = 0, want = "1" },
        { what = "Under, the Controls reminder Off, out of the raid: ", row = 1, raidHints = 1, hints = 0, want = "0" },
        { what = "the row now Off: ", row = 0, raidHints = 0, want = "1" },
    }) do
        local c, PE = B25.raidClient({ b25Raid = 1, raidHints = case.raidHints, hints = case.hints or 1 },
            function(c2) c2.world.group = "raid" end)
        local raidValue = case.raidHints == 1 and "1" or "0"
        eq(c.world.cvars[HINTS], raidValue, case.what .. "the raid's value")
        eq(PE.db.options.ctrlLayout.hintsRaid, 1, case.what .. "saved for a raid")
        PE.db.options.ctrlLayout.b25Raid = case.row
        local group = case.row == 0 and "raid" or "none" -- the row Off: still in the raid
        local c2, PE2 = relogin(c, group, raidValue)
        c2:advance(1)
        eq(hintWrites(c2), 1, case.what .. "one write at the login")
        eq(c2.world.cvars[HINTS], case.want, case.what .. "the Controls reminder row's value")
        eq(PE2.db.options.ctrlLayout.hintsRaid, nil, case.what .. "saved for no raid")
        eq(pointsOf(c2, c2.env.GamepadPersistentInputLegend), { { "TOPLEFT", c2.env.UIParent, "TOPLEFT", 5, -5 } }, case.what)
        PE2:GetModule("ctrlLayout"):CancelReload()
        local c3 = relogin(c2, group, case.want)
        c3:advance(1)
        eq(hintWrites(c3), 0, case.what .. "a second login writes nothing")
        eq(#PE2.errors, 0, case.what)
    end
    -- Switched off: the player's value back, and nothing saved for a raid.
    local c, PE = B25.raidClient({ b25Raid = 1 }, function(c2) c2.world.group = "raid" end)
    switchOff(c, PE)
    eq(c.world.cvars[HINTS], "1")
    eq(PE.db.options.ctrlLayout.hintsRaid, nil)
end)

-- Task 8 (row b25Map, spec item 6): the map's size, 50% to 200%.
function B25.mapClient(extra)
    local c, PE, mod = B25.raidClient(extra)
    return c, PE, mod, PE.LayoutPlan
end

function B25.mapEntry(c, system, index)
    return TM.entry(OL.find(c, NAME, 1), system, index)
end

function B25.mapSizeWritten(c)
    return settingValue(B25.mapEntry(c, SYS.Minimap), c.env.Enum.EditModeMinimapSetting.Size)
end

test("map size: the row steps 50 to 200 by 10 and starts at the look's size", function()
    local c, PE, mod, Plan = B25.mapClient({ b25Map = 1 })
    local row = optRow(PE, "mapSize")
    check(row ~= nil, "no row mapSize")
    eq(row.label, "Map size, in percent") -- the batch row is "Map size": a second row of that name would read as a duplicate
    eq({ row.number.min, row.number.max, row.number.step, row.number.suffix }, { 50, 200, 10, "%" })
    eq(row.number.min, Plan.B25.map.min)
    eq(row.number.max, Plan.B25.map.max)
    eq(row.number.step, Plan.B25.map.step)
    eq(Plan.DEFAULTS.mapSize, nil, "values above 2 stay out of Plan.DEFAULTS")
    eq(row.shown(mod), true, "shown while Map size is On")
    -- Starts at the look's own size: round 70, square 100.
    eq(row.number.default(mod), 70, "round")
    eq(Plan.MapSize(mod.opts), 70)
    mod.opts.mapLook = 1
    eq(row.number.default(mod), 100, "square")
    eq(Plan.MapSize(mod.opts), 100)
    -- Every step of the range, and nothing else.
    for v = 50, 200, 10 do eq(Plan.MapSize({ mapSize = v }), v, "step " .. v) end
    for _, bad in ipairs({ 40, 45, 55, 75, 210, 250, 0, -50, 100.5, "150", true }) do
        eq(Plan.MapSize({ mapSize = bad, mapLook = 1 }), 100, "unusable " .. tostring(bad))
        eq(Plan.MapSize({ mapSize = bad, mapLook = 0 }), 70, "unusable " .. tostring(bad))
    end
    -- Off: the row is hidden and the size is the look's own, as 0.24.0.
    PE.db.options.ctrlLayout.b25Map = 0
    eq(row.shown(mod), false, "hidden while Map size is Off")
    eq(Plan.MapSize({ mapSize = 150 }), nil, "no size while the row is Off")
    c:assertClean()
end)

test("map size: the written Edit Mode Size follows the row, once per change, with a record", function()
    local c, PE, mod, Plan = B25.mapClient({ b25Map = 1 })
    eq(B25.mapSizeWritten(c), 2, "round 70%: (70 - 50) / 10")
    local function saves() return #c:callsTo("C_EditMode.SaveLayouts") end
    for _, size in ipairs({ 150, 50, 200, 100 }) do
        local before = saves()
        choose(c, PE, "mapSize", size)
        eq(B25.mapSizeWritten(c), (size - 50) / 10, "Size for " .. size)
        eq(saves() - before, 1, "one write for " .. size)
        eq(PE.db.options.ctrlLayout.b22Wrote and PE.db.options.ctrlLayout.b22Wrote.mapSize, size ~= 70 and size or nil, "the record for " .. size)
    end
    -- The swing timers follow the map (Ranged is the highest).
    choose(c, PE, "mapSize", 150)
    local o = mod:View()
    eq(B25.mapEntry(c, SYS.SwingTimer, SWING.Ranged).anchorInfo.offsetY, Plan.Rects(o)["Ranged timer"][2], "the timer at the plan's spot")
    -- Same value again: nothing is written.
    local before = saves()
    choose(c, PE, "mapSize", 150)
    eq(saves() - before, 0, "the same size again writes nothing")
    -- The row Off puts the look's own size back, once.
    before = saves()
    PE.db.options.ctrlLayout.b25Map = 0
    PE.Batch.Changed("b25Map")
    c:advance(0.1)
    eq(saves() - before, 1, "Off: one write")
    eq(B25.mapSizeWritten(c), 2, "Off: the round map's 70%")
    eq(PE.db.options.ctrlLayout.b22Wrote, nil, "the record is gone")
    -- On again with the saved 150: written once.
    before = saves()
    PE.db.options.ctrlLayout.b25Map = 1
    PE.Batch.Changed("b25Map")
    c:advance(0.1)
    eq(saves() - before, 1, "On: one write")
    eq(B25.mapSizeWritten(c), 10)
    -- A login finds the layout in step: nothing written; with the row changed while the layout was
    -- not looking (no listener), the login writes it once.
    local c2, PE2 = OL.relogin(c)
    eq(layoutCalls(c2), 0, "in step: nothing written at the login")
    PE2.db.options.ctrlLayout.mapSize = 80
    local c3 = OL.relogin(c2)
    c3:advance(2)
    eq(B25.mapSizeWritten(c3), 3, "the login brought the layout to 80%")
    c:assertClean()
end)

test("map size: 200% square, every reader of the map follows", function()
    local c, PE, mod, Plan = B25.mapClient({ b25Map = 1, mapLook = 1, mapSize = 200 })
    local o = { mapLook = 1, mapSize = 200 }
    local box = Plan.MapBox(o)
    B25.nearRect(box, { -199, 4, 199, 402 }, "MapBox")
    local r = Plan.Rects(o)
    B25.nearRect(r.map, box, "Rects map")
    eq(r["title strip"], nil, "the square has no strip")
    -- The swing timers stand 4 over the edge box (404): 406, 420, 434.
    eq({ r["MainHand timer"][2], r["OffHand timer"][2], r["Ranged timer"][2] }, { 406, 420, 434 })
    -- Pieces: Size 15 at the same spot as 100%.
    local map = piece(Plan.Pieces(o), "Minimap")
    eq(map.settings.Size, 15)
    eq({ map.anchor.x, map.anchor.y }, { -10, 0 })
    -- The round look at 200%: 396 across, centred at x 4, its frame 30 up.
    local round = Plan.Rects({ mapLook = 0, mapSize = 200 })
    B25.nearRect(round.map, { 4 - 198, 85, 4 + 198, 481 }, "round map")
    eq(round["MainHand timer"][2], 487, "6 over the round map's top (481)")
    eq(piece(Plan.Pieces({ mapLook = 0, mapSize = 200 }), "Minimap").settings.Size, 15)
    -- 50%: smaller, and the timers come down with it.
    B25.nearRect(Plan.MapBox({ mapLook = 1, mapSize = 50 }), { -50.5, 4, 50.5, 105 }, "50% square")
    eq(Plan.Rects({ mapLook = 1, mapSize = 50 })["MainHand timer"][2], 109, "50% square: the edge box's top 105 and 4")
    c:assertClean()
end)

test("map size: above 100% Arrange reports what the map touches", function()
    local c, PE, mod, Plan = B25.mapClient({ b25Map = 1 })
    for _, look in ipairs({ 0, 1 }) do
        local at100 = Plan.Rects({ mapLook = look, mapSize = 100 })
        local at200 = Plan.Rects({ mapLook = look, mapSize = 200 })
        local was, now = {}, {}
        for _, p in ipairs(Plan.Overlaps(at100)) do was[p.a .. " + " .. p.b] = true end
        for _, p in ipairs(Plan.Overlaps(at200)) do now[p.a .. " + " .. p.b] = p end
        local touched = {}
        for k, p in pairs(now) do
            if not was[k] and (p.a == "map" or p.b == "map") then touched[#touched + 1] = k end
        end
        check(#touched > 0, "look " .. look .. ": 200% touches nothing, but the map is 396 wide")
    end
    c:assertClean()
end)

test("map size: row Off, the map is 0.24.0's", function()
    local c, PE, mod, Plan = B25.mapClient({ b25Map = 0, mapSize = 150 })
    for _, look in ipairs({ 0, 1 }) do
        local o = { mapLook = look, mapSize = 150 }
        local bare = { mapLook = look }
        eq(Plan.MapOf(o).size, look == 1 and 100 or 70, "look " .. look)
        eq(Plan.MapOf(o), Plan.MapOf(bare))
        eq(Plan.Rects(o), Plan.Rects(bare), "Rects, look " .. look)
        eq(Plan.MapBox(o), Plan.MapBox(bare), "MapBox, look " .. look)
        eq(Plan.Pieces(o), Plan.Pieces(bare), "Pieces, look " .. look)
    end
    eq(B25.mapSizeWritten(c), 2)
    eq(PE.db.options.ctrlLayout.b22Wrote and PE.db.options.ctrlLayout.b22Wrote.mapSize, nil)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
