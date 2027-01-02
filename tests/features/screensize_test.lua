-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, §1): the layout reads the real screen size.
-- The plan was built for UIParent at UI scale 100% on a 16:9 screen, 1365.33 by 768 units. At
-- UI scale 110% UIParent is 1241.21 by 698.18, at 120% 1137.78 by 640. The pieces counted from
-- an edge keep their distance from the real edge, the ones counted from the middle keep their
-- place, and Plan.Fit says what no longer fits.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

-- The helpers hang on one table.
local S = {
    BUILT = { 1365.33, 768 },
    -- UIParent at UI scale 100%, 110% and 120% on a 16:9 screen.
    SIZES = { { 1365.33, 768 }, { 1241.21, 698.18 }, { 1137.78, 640 } },
    BARS = "buff timer bars + pet bar; buff timer bars + pet buffs; buff timer bars + player bar",
    FOCUS = "focus frame + quest tracker",
    BIG = "LB targeting picture + inner left diamond; RB targeting picture + inner right diamond",
}

function S.near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

function S.plan()
    local c, PE = T.new({})
    return PE.LayoutPlan, c, PE
end

-- Options as the plan takes them: Slim bars On, nothing moved in Arrange, and `more`.
function S.opts(more)
    local o = { slim = 1, arrange = 0 }
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end

function S.fit(Plan, more) return table.concat(Plan.Fit(S.opts(more)), "; ") end

function S.join(...) return table.concat({ ... }, "; ") end

---------------------------------------------------------------------------
-- The plan: Plan.SetScreen and Plan.Fit
---------------------------------------------------------------------------

test("screen: Plan.SetScreen takes a size, changes Plan.SCREEN in place, and junk puts the built size back", function()
    local Plan = S.plan()
    local screen = Plan.SCREEN
    eq({ screen.w, screen.h }, S.BUILT, "the size before any call")
    eq({ Plan.SCREEN_BUILT.w, Plan.SCREEN_BUILT.h }, S.BUILT)
    eq({ Plan.SetScreen(1241.21, 698.18) }, { 1241.21, 698.18 })
    check(Plan.SCREEN == screen, "Plan.SCREEN is another table now")
    eq({ screen.w, screen.h }, { 1241.21, 698.18 })
    -- Junk never reaches the plan: nil, no number, a value under 100, not a number at all.
    for _, junk in ipairs({ { nil, nil }, { "1241", 698 }, { 1241, "698" }, { 99, 698 }, { 1241, 99.9 }, { 0, 0 }, { -1241, -698 },
        { 0 / 0, 698 }, { 1241, 0 / 0 }, { math.huge, 698 }, { {}, 698 }, { 1241, nil }, { true, true } }) do
        Plan.SetScreen(1241.21, 698.18)
        eq({ Plan.SetScreen(junk[1], junk[2]) }, S.BUILT, "junk " .. T.show(junk))
        eq({ screen.w, screen.h }, S.BUILT, "junk " .. T.show(junk))
    end
    -- Exactly 100 is a size.
    eq({ Plan.SetScreen(100, 100) }, { 100, 100 })
    Plan.SetScreen()
    eq({ screen.w, screen.h }, S.BUILT)
end)

test("screen: Plan.SetScreen moves the plan's edges, not its middle", function()
    local Plan = S.plan()
    local o = S.opts({ group = "party", hints = 1 })
    local was = Plan.Rects(o)
    Plan.SetScreen(1241.21, 698.18)
    local now = Plan.Rects(o)
    local dx, dy = (1365.33 - 1241.21) / 2, 768 - 698.18
    -- From the left edge: 62.06 further right.
    for _, name in ipairs({ "chat", "teammate 1", "small timer icons", "buff timer bars", "round button" }) do
        S.near(now[name][1], was[name][1] + dx, name .. " left")
    end
    -- 0.32.0 (§1): the boxes are 51 wide on this screen (66 at the built size), so the fourth
    -- starts 45 nearer to the first.
    S.near(now["teammate 4"][1], was["teammate 4"][1] + dx - 3 * (66 - 51), "teammate 4 left")
    S.near(now["teammate 4"][3] - now["teammate 4"][1], 51, "teammate 4 width")
    -- From the right edge: 62.06 further left.
    for _, name in ipairs({ "tooltip", "quest tracker", "buffs and debuffs" }) do
        S.near(now[name][3], was[name][3] - dx, name .. " right")
    end
    -- From the top edge: 69.82 lower.
    for _, name in ipairs({ "XP bars", "hint box", "quest tracker", "buffs and debuffs" }) do
        S.near(now[name][4], was[name][4] - dy, name .. " top")
    end
    -- From the middle and the bottom: where they were.
    for _, name in ipairs({ "player bar", "pet bar", "target bar", "target of target bar", "cast bar", "map", "inner left diamond",
        "outer right diamond", "target debuffs", "tracked buff icons", "pet buffs", "your cast bar", "focus frame" }) do
        eq(now[name], was[name], name)
    end
    Plan.SetScreen()
    eq(Plan.Rects(o), was, "the built size put back")
end)

test("screen: Plan.Fit is empty at the built size, but for the two pairs of the two largest Spell panel sizes", function()
    local Plan = S.plan()
    for _, more in ipairs({ {}, { group = "party" }, { group = "raid" }, { group = "raid", raidHints = 1 }, { hints = 1 },
        { mapLook = 1 }, { slim = 0 }, { slim = 0, hints = 1 }, { buffSize = 2 }, { panelSize = 80 }, { panelSize = 90 } }) do
        eq(Plan.Fit(S.opts(more)), {}, T.show(more))
    end
    -- Known since 0.20.0: the built-in arrangement does not fit the two largest sizes.
    eq(S.fit(Plan, { panelSize = 110 }), S.BIG)
    eq(S.fit(Plan, { panelSize = 120 }), S.BIG)
    eq(Plan.Fit(), {}, "no options: the defaults")
    eq(Plan.Fit(100), {}, "a Spell panel size")
end)

test("screen: Plan.Fit lists the overlapping pairs without the rooms, then the pieces off the screen, and changes nothing", function()
    local Plan = S.plan()
    Plan.SetScreen(1241.21, 698.18)
    local o = S.opts({ group = "party" })
    local before = Plan.Rects(o)
    local fit = Plan.Fit(o)
    eq(Plan.Rects(o), before, "the plan after the question")
    eq({ Plan.SCREEN.w, Plan.SCREEN.h }, { 1241.21, 698.18 })
    for _, line in ipairs(fit) do
        check(not line:find(" room", 1, true), "a room is listed: " .. line)
    end
    -- Every pair Plan.Overlaps finds that is no room is there, in its order.
    local want = {}
    for _, p in ipairs(Plan.Overlaps(before)) do
        if p.a:sub(-5) ~= " room" and p.b:sub(-5) ~= " room" then want[#want + 1] = p.a .. " + " .. p.b end
    end
    check(#want > 0, "nothing overlaps at 1241 wide in a party")
    eq(fit, want)
    -- With Slim bars Off the game's own frames reach past the left and right edges at 1241 wide.
    eq(S.fit(Plan, { slim = 0 }), S.join(S.FOCUS, "player off the screen", "target off the screen", "target cast bar off the screen"))
end)

---------------------------------------------------------------------------
-- The size matrix: UI scale 100%, 110% and 120% on a 16:9 screen
---------------------------------------------------------------------------

-- UIParent's size at a UI scale, as the game has it on a 16:9 screen.
function S.size(scale) return 768 * 16 / 9 / scale, 768 / scale end

-- The plan set to the size of `scale` (100%: the built size, as Snap.Screen leaves it).
function S.at(Plan, scale)
    if scale == 1 then return Plan.SetScreen() end
    return Plan.SetScreen(S.size(scale))
end

function S.piece(list, system, index)
    for _, p in ipairs(list) do
        if p.system == system and p.index == index then return p end
    end
    return nil
end

test("screen matrix: the pieces counted from an edge keep their distance from the real edge at 100%, 110% and 120%", function()
    local Plan, c, PE = S.plan()
    PE.db.options.ctrlLayout.b25Quests = 1 -- our quest timer in place of the game's quest list
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        local w, h = S.at(Plan, scale)
        local what = (scale * 100) .. "%: "
        local r = Plan.Rects(S.opts({ group = "party", hints = 1 }))
        S.near(r.chat[1] + w / 2, 17 - 5, what .. "chat (with its edit box, 5 further left) from the left edge")
        S.near(w / 2 - r.tooltip[3], 10, what .. "tooltip from the right edge")
        S.near(r.tooltip[2], 4, what .. "tooltip from the bottom edge")
        S.near(w / 2 - r["buffs and debuffs"][3], 275, what .. "buffs from the right edge")
        S.near(h - r["buffs and debuffs"][4], 36, what .. "buffs from the top edge")
        S.near(w / 2 - r["quest timer"][3], 5, what .. "quest timer from the right edge")
        S.near(h - r["quest timer"][4], 5, what .. "quest timer from the top edge")
        S.near(r["teammate 1"][1] + w / 2, 17, what .. "teammate 1 from the left edge")
        S.near(r["teammate 1"][2], 37, what .. "teammate 1 from the bottom edge")
        S.near(r["hint box"][1] + w / 2, 5, what .. "hint box from the left edge")
        S.near(h - r["hint box"][4], 5, what .. "hint box from the top edge")
        S.near(r["small timer icons"][1] + w / 2, 17, what .. "small timer icons from the left edge")
        S.near(r["buff timer bars"][1] + w / 2, 9, what .. "buff timer bars from the left edge")
        S.near(h - r["XP bars"][4], 2, what .. "XP bars from the top edge")
        local raid = Plan.Rects(S.opts({ group = "raid" }))
        S.near(raid["raid corner"][1] + w / 2, 7, what .. "raid corner from the left edge")
        S.near(h - raid["raid corner"][4], 7, what .. "raid corner from the top edge")
        -- The PE button: 17 in whatever the size (10 without the game's timers placed).
        local _, hx = Plan.HubSpot(S.opts())
        eq(hx, 17, what .. "PE button x")
        S.near(r["round button"][1] + w / 2, 17, what .. "PE button's rectangle from the left edge")
        local _, hx0, hy0 = Plan.HubSpot(S.opts({ slim = 0 }))
        eq({ hx0, hy0 }, { 10, 162 }, what .. "PE button without Slim bars")
    end
end)

test("screen matrix: the pieces counted from the middle are identical at 100%, 110% and 120%", function()
    local Plan = S.plan()
    local NAMES = { "player bar", "pet bar", "target bar", "target of target bar", "cast bar", "pet buffs", "target debuffs",
        "tracked buff icons", "map", "title strip", "inner left diamond", "inner right diamond", "outer left diamond",
        "outer right diamond", "LB targeting picture", "RB targeting picture", "your cast bar", "focus frame",
        "MainHand timer", "OffHand timer", "Ranged timer", "resting mark" }
    local first
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        S.at(Plan, scale)
        local what = (scale * 100) .. "%: "
        local o = S.opts({ group = "party" })
        local r = Plan.Rects(o)
        first = first or r
        for _, name in ipairs(NAMES) do
            if first[name] ~= nil or r[name] ~= nil then eq(r[name], first[name], what .. name) end
        end
        check(r["player bar"] and r["target bar"] and r["tracked buff icons"] and r["target debuffs"], what .. "a piece is missing")
        -- The large timer icons' left is the target bar's left; they share your debuffs' room.
        local cdm = Plan.TimerSpots(o)
        eq({ cdm.Essential.rel, cdm.Essential.x }, { "BOTTOM", r["target bar"][1] }, what .. "large timer icons' left")
        eq(cdm.Essential.rect[1], r["target bar"][1], what .. "large timer icons' rectangle")
        -- The tracked buff icons' left is the pet buffs' right plus 5.
        eq({ cdm.BuffIcon.rel, cdm.BuffIcon.x }, { "BOTTOM", r["pet buffs"][3] + 5 }, what .. "tracked buff icons' left")
        eq(r["tracked buff icons"][1], r["pet buffs"][3] + 5, what .. "tracked buff icons' rectangle")
        -- What the layout is written with: the same anchors at every size.
        local list = Plan.Pieces(o)
        local ess, bic = S.piece(list, "CooldownViewer", "Essential"), S.piece(list, "CooldownViewer", "BuffIcon")
        eq({ ess.anchor.point, ess.anchor.relativeTo, ess.anchor.relativePoint, ess.anchor.x, ess.anchor.y },
            { "BOTTOMLEFT", "UIParent", "BOTTOM", 236, 187 }, what .. "large timer icons' anchor")
        eq({ bic.anchor.point, bic.anchor.relativeTo, bic.anchor.relativePoint, bic.anchor.x, bic.anchor.y },
            { "BOTTOMLEFT", "UIParent", "BOTTOM", -418, 187 }, what .. "tracked buff icons' anchor")
        local uti, bar = S.piece(list, "CooldownViewer", "Utility"), S.piece(list, "CooldownViewer", "BuffBar")
        eq({ uti.anchor.relativePoint, uti.anchor.x, uti.anchor.y }, { "BOTTOMLEFT", 17, 8 }, what .. "small timer icons' anchor")
        eq({ bar.anchor.relativePoint, bar.anchor.x, bar.anchor.y }, { "BOTTOMLEFT", 9, 125 }, what .. "buff timer bars' anchor")
    end
end)

test("screen matrix: the anchors written for the chat, the buffs, the tooltip and the other edge pieces are identical at every size", function()
    local Plan = S.plan()
    local first
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        S.at(Plan, scale)
        local list = Plan.Pieces(S.opts({ group = "party" }))
        local got = {
            chat = S.piece(list, "ChatFrame").anchor,
            buffs = S.piece(list, "AuraFrame", "BuffFrame").anchor,
            debuffs = S.piece(list, "AuraFrame", "DebuffFrame").anchor,
            tooltip = S.piece(list, "HudTooltip").anchor,
            tracker = S.piece(list, "ObjectiveTracker").anchor,
            xp = S.piece(list, "StatusTrackingBar", "StatusTrackingBar1").anchor,
            party = S.piece(list, "UnitFrame", "Party").anchor,
            raid = S.piece(list, "UnitFrame", "Raid").anchor,
            map = S.piece(list, "Minimap").anchor,
        }
        for name, a in pairs(got) do check(type(a) == "table", name .. " has no anchor") end
        first = first or got
        eq(got, first, (scale * 100) .. "%")
    end
    eq({ first.chat.point, first.chat.relativePoint, first.chat.x, first.chat.y }, { "BOTTOMLEFT", "BOTTOMLEFT", 17, 245 })
    eq({ first.tooltip.point, first.tooltip.relativePoint, first.tooltip.x, first.tooltip.y }, { "BOTTOMRIGHT", "BOTTOMRIGHT", -10, 4 })
    eq({ first.buffs.point, first.buffs.relativePoint, first.buffs.x, first.buffs.y }, { "TOPRIGHT", "TOPRIGHT", -275, -36 })
end)

-- What Plan.Fit says at each size and state, as the code works it out (pinned on 2026-12-28).
-- At 110% (the owner's size since 12-26): the buff timer bars at the left wall reach the player
-- and pet bars, the focus frame reaches the game's quest list (while that is shown), teammate 4
-- reaches the outer left spell panel in a party, and the raid frames' corner reaches the XP bars
-- in a raid. None of it is moved: it is reported (the debug line and the self-check).
-- 0.35.0 (1.5): the small timer icons no longer reach the outer left spell panel anywhere: their
-- row is as long as the room before it (Plan.UtilityLimit).
-- 0.35.0 (3.1): the buff timer bars are as wide as the room before the player bar, 50% at the
-- least (Plan.BuffBarWidth): at 110% nothing of theirs is listed; at 120% they are 50% wide and
-- still reach the player bar, the pet bar and the pet buffs, but no longer the tracked buff icons.
S.FIT = {
    [1] = {
        solo = {}, party = {}, raid = {}, hints = {},
        panels120 = { "LB targeting picture + inner left diamond", "RB targeting picture + inner right diamond" },
    },
    [1.1] = {
        -- 0.35.0 (3.1): the buff timer bars are 53% wide here (Plan.BuffBarWidth), clear of the
        -- player bar, the pet bar and the pet buffs.
        solo = { "focus frame + quest tracker" },
        -- 0.32.0 (§1): the boxes are 51 wide here, so teammate 4 no longer reaches the spell panel.
        party = { "focus frame + quest tracker" },
        raid = { "XP bars + raid corner", "focus frame + quest tracker" },
        hints = { "focus frame + quest tracker" },
        panels120 = { "LB targeting picture + inner left diamond", "RB targeting picture + inner right diamond",
            "focus frame + quest tracker", "outer right diamond + tooltip" },
    },
    [1.2] = {
        solo = { "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar",
            "chat + your cast bar", "focus frame + quest tracker",
            "outer right diamond + tooltip" },
        party = { "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar",
            "chat + your cast bar", "focus frame + quest tracker",
            -- 0.32.0 (§1): at the least width, 43, only teammate 4 still reaches the panel.
            "outer left diamond + teammate 4",
            "outer right diamond + tooltip" },
        raid = { "XP bars + raid corner", "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar",
            "chat + round button", "chat + your cast bar", "focus frame + quest tracker",
            "outer right diamond + tooltip" },
        hints = { "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar",
            "chat + your cast bar", "focus frame + quest tracker",
            "outer right diamond + tooltip" },
        panels120 = { "LB targeting picture + inner left diamond", "RB targeting picture + inner right diamond",
            "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar",
            "chat + your cast bar", "focus frame + quest tracker",
            "outer right diamond + tooltip", "quest tracker + target debuffs" },
    },
}
S.STATES = { solo = {}, party = { group = "party" }, raid = { group = "raid" }, hints = { hints = 1 }, panels120 = { panelSize = 120 } }

test("screen matrix: Plan.Fit is the pinned list at every size and state, and empty at 100% up to Spell panels 100%", function()
    local Plan = S.plan()
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        S.at(Plan, scale)
        for state, more in pairs(S.STATES) do
            eq(Plan.Fit(S.opts(more)), S.FIT[scale][state], (scale * 100) .. "% " .. state)
        end
    end
    -- What the size adds (Plan.FitAdded): nothing at 100%; at 110% the list without the two
    -- pairs every screen has at the two largest Spell panel sizes. The plan's screen is kept.
    S.at(Plan, 1)
    for state, more in pairs(S.STATES) do eq(Plan.FitAdded(S.opts(more)), {}, "100% " .. state) end
    local w, h = S.at(Plan, 1.1)
    eq(Plan.FitAdded(S.opts({ group = "party" })), S.FIT[1.1].party)
    eq(Plan.FitAdded(S.opts({ panelSize = 120 })), { "focus frame + quest tracker", "outer right diamond + tooltip" })
    eq({ Plan.SCREEN.w, Plan.SCREEN.h }, { w, h }, "the plan's screen after Plan.FitAdded")
    -- 0.31.0 (review): a Plan.Fit that raises while the plan is at the built size: the plan's
    -- screen is the real size again, and the caller hears of it.
    local real, calls = Plan.Fit, 0
    Plan.Fit = function(v)
        calls = calls + 1
        if calls == 2 then error("no fit") end
        return real(v)
    end
    local ok, err = pcall(Plan.FitAdded, S.opts({ group = "party" }))
    Plan.Fit = real
    eq(calls, 2)
    check(not ok and tostring(err):find("no fit", 1, true), "the caller was not told: " .. tostring(err))
    eq({ Plan.SCREEN.w, Plan.SCREEN.h }, { w, h }, "the plan's screen after a Plan.Fit that raised")
    eq(Plan.FitAdded(S.opts({ group = "party" })), S.FIT[1.1].party)
end)

test("screen matrix: where the overlaps begin as the screen gets narrower (16:9)", function()
    local Plan = S.plan()
    local function first(more, line)
        for w = 1365, 1100, -1 do
            Plan.SetScreen(w, w * 9 / 16)
            for _, l in ipairs(Plan.Fit(S.opts(more))) do if l == line then return w end end
        end
        return nil
    end
    eq(first({ group = "raid" }, "XP bars + raid corner"), 1361)
    eq(first({}, "focus frame + quest tracker"), 1357)
    -- 0.32.0 (§1): the boxes get narrower with the screen, down to 43 wide (was 1351 at a fixed 66).
    eq(first({ group = "party" }, "outer left diamond + teammate 4"), 1167)
    -- 0.35.0 (3.1): the bars get narrower with the screen, down to 50% (was 1349 at a fixed 85%).
    eq(first({}, "buff timer bars + player bar"), 1225)
end)

test("screen: Plan.HubSpot at 698 high: under the hint box with the Controls reminder On, under the raid frames in a raid", function()
    local Plan = S.plan()
    local SIZE = 72 * 768 / 720
    -- At the built size (768 high), as before.
    eq({ Plan.HubSpot(S.opts()) }, { "BOTTOMLEFT", 17, 569 })
    local _, _, y = Plan.HubSpot(S.opts({ hints = 1 }))
    S.near(y, 768 - 201 - SIZE, "100% hints On")
    local w, h = S.at(Plan, 1.1)
    -- Alone, the Controls reminder Off: over the Battle.net notification, as at 100%.
    eq({ Plan.HubSpot(S.opts()) }, { "BOTTOMLEFT", 17, 569 })
    -- The Controls reminder On: its top 201 under the real top edge (70 lower than at 768 high).
    local _, x1, y1 = Plan.HubSpot(S.opts({ hints = 1 }))
    eq(x1, 17)
    S.near(y1 + SIZE, h - 201, "hints On: the button's top")
    S.near(y1, 768 - 201 - SIZE - (768 - h), "hints On: 69.8 lower than at 100%")
    -- In a raid: under the raid frames (their bottom 7 + 188 under the real top edge), at the
    -- height it has under the hint box (201 under the top edge, the lower of the two).
    local _, x2, y2 = Plan.HubSpot(S.opts({ group = "raid" }))
    eq(x2, 17)
    S.near(y2 + SIZE, h - 201, "raid: the button's top")
    check(y2 + SIZE <= h - 7 - 188 + 1e-9, "raid: the button reaches the raid frames")
    -- With the hint box under the raid frames there is no room over the chat: beside the hint box.
    local _, x3, y3 = Plan.HubSpot(S.opts({ group = "raid", raidHints = 1 }))
    eq(x3, 5 + 200 + 4)
    S.near(y3 + SIZE, h - 201, "raid, hints under: the button's top")
    check(y3 + SIZE <= h - 7 - 188 + 1e-9, "raid, hints under: the button reaches the raid frames")
    -- A smaller button stands as much higher.
    local _, _, y4 = Plan.HubSpot(S.opts({ hints = 1 }), 60)
    S.near(y4 + 60, h - 201, "hints On, a 60 button")
    -- Never past the top edge: where the spot over the notification does not fit under it
    -- (Spell panels 110% at 698 high; every size at 640 high), the button stands on the chat's top.
    for _, case in ipairs({ { 1.1, { panelSize = 110 } }, { 1.1, { panelSize = 120 } }, { 1.2, {} }, { 1.2, { panelSize = 120 } } }) do
        local _, hh = S.at(Plan, case[1])
        local o = S.opts(case[2])
        local _, _, y5 = Plan.HubSpot(o)
        check(y5 + SIZE <= hh + 1e-9, T.show(case) .. ": the button reaches past the top edge: " .. tostring(y5))
        local chat = Plan.Rects(o).chat
        eq(y5, chat[4], T.show(case) .. ": on the chat's top")
    end
    -- At the built size the spot over the notification fits at every Spell panel size, as before.
    S.at(Plan, 1)
    eq({ select(3, Plan.HubSpot(S.opts({ panelSize = 110 }))), select(3, Plan.HubSpot(S.opts({ panelSize = 120 }))) }, { 641, 646 })
end)

test("screen: the target's PvP mark is kept on the real screen, and the non-slim tooltip moves aside for the quest list at 698 high", function()
    local Plan = S.plan()
    -- The mark at the largest Status icon size: never past the right edge at any size.
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        local w = S.at(Plan, scale)
        local spots = Plan.StatusSpots(S.opts({ statusSize = 250 }))
        check(spots.theirs[3] <= w / 2 + 1e-9, (scale * 100) .. "%: the target's PvP mark reaches past the right edge")
        check(spots.theirsSize > 0, (scale * 100) .. "%: no room for the mark")
    end
    -- Slim bars Off: the tooltip over the target of target at 768 high; at 698 high it would
    -- reach the quest list (400 tall, 5 under the top), so it stands in the buffs' column.
    S.at(Plan, 1)
    local r = Plan.Rects(S.opts({ slim = 0 }))
    S.near(1365.33 / 2 - r.tooltip[3], 10, "100%: 10 from the right edge")
    local w, h = S.at(Plan, 1.1)
    r = Plan.Rects(S.opts({ slim = 0 }))
    check(r.tooltip[4] > h - 5 - 400, "the tooltip's top is under the quest list's bottom at 698 high")
    S.near(w / 2 - r.tooltip[3], 275, "110%: in the buffs' column, 275 from the right edge")
    check(r.tooltip[3] <= r["quest tracker"][1] + 1e-9, "the tooltip reaches the quest list")
end)

---------------------------------------------------------------------------
-- In the stand-in client: the module reads UIParent's size
---------------------------------------------------------------------------

function S.deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = S.deepCopy(x) end
    return out
end

-- A login with the Gamepad UI on, the Screen layout saved On, Slim bars On and the Debug log on.
-- o.scale: the UI scale (nil: 100%); o.group: "party" or "raid"; o.setup(c) before the addon loads.
function S.client(o)
    o = o or {}
    local file = o.saved or { options = { ctrlLayout = { slim = 1 } } }
    file.debug = file.debug or {}
    file.debug.on = true
    file.enabled = file.enabled or {}
    if file.enabled.ctrlLayout == nil then file.enabled.ctrlLayout = true end
    local c, PE = T.new({ gamepadUI = true, saved = file, savedChar = o.char, uiScale = o.scale, setup = function(c2)
        c2.world.layouts = o.layouts or { layouts = {}, activeLayout = 3 }
        if o.group then c2.world.group = o.group end
        if o.setup then o.setup(c2) end
    end })
    return c, PE, PE:GetModule("ctrlLayout")
end

-- The next login of the same character, with the layouts the last client left.
function S.relogin(c, o)
    o = o or {}
    return S.client({ saved = rawget(c.env, "PocketEssentialsDB"), char = rawget(c.env, "PocketEssentialsCharDB"),
        layouts = S.deepCopy(c.world.layouts), scale = o.scale, group = o.group, setup = o.setup })
end

-- A character whose layout is made, active and placed: the second login, as after the reload
-- the first switch-on asks for. o as S.client takes it, for both logins.
function S.placed(o)
    local a = S.client(o)
    local c, PE, m = S.relogin(a, o)
    c:advance(1)
    return c, PE, m
end

-- The "ctrlLayout:" debug texts of this client's own session that hold `text`.
function S.lines(c, text)
    local all, from = rawget(c.env, "PocketEssentialsDB").debug.lines, 1
    for i, line in ipairs(all) do if line:find("---- session ---- ", 1, true) then from = i end end
    local out = {}
    for i = from, #all do
        local got = all[i]:match("^%S+ ctrlLayout: (.*)$")
        if got and got:find(text, 1, true) then out[#out + 1] = got end
    end
    return out
end

function S.found(c, id)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local got, rest = line:match("^%S+ check: FOUND (%S+) | (.*)$")
        if got == id then out[#out + 1] = rest end
    end
    return out
end

function S.layoutCalls(c)
    return #c:callsTo("C_EditMode.SaveLayouts") + #c:callsTo("C_EditMode.SetActiveLayout") + #c:callsTo("C_EditMode.OnLayoutAdded")
end

function S.reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

-- This character's own layout in the saved list, and one of its entries.
function S.ours(c)
    for _, l in ipairs(c.world.layouts.layouts) do
        if type(l.layoutName) == "string" and l.layoutName:sub(-4) == " -PE" then return l end
    end
    return nil
end
function S.entry(layout, system, index)
    for _, e in ipairs(layout.systems) do
        if e.system == system and (index == nil or e.systemIndex == index) then return e end
    end
    return nil
end

-- The PE button's bottom left corner on screen, in UIParent's units.
function S.hub(c)
    local b = rawget(c.env, "PocketEssentialsHubButton")
    check(b ~= nil, "no PE button")
    return b:GetLeft(), b:GetBottom()
end

test("screen login: at 100% the plan keeps its built size, the log says so and nothing new is in the record", function()
    local c, PE, m = S.placed()
    local Plan = PE.LayoutPlan
    eq({ Plan.SCREEN.w, Plan.SCREEN.h }, S.BUILT, "UIParent is 1365.333 wide: the plan's own 1365.33")
    eq(S.lines(c, "screen: UIParent"), { "screen: UIParent 1365.3 by 768, scale 1.00; plan drawn for 1365.3 by 768 (built for 1365.3 by 768)" })
    eq(S.lines(c, "screen: every piece fits"), { "screen: every piece fits" })
    eq(S.lines(c, "not fitting"), {})
    eq(m.opts.b22Wrote.screenW, nil, "the record names a size")
    eq(m.opts.b22Wrote.screenH, nil)
    eq(S.layoutCalls(c), 0, "the second login wrote the layout")
    eq(S.reloadReason(PE), nil)
    c:assertClean()
end)

test("screen login: at 110% the plan is drawn for 1241 by 698, the log gives both sizes and what does not fit", function()
    local c, PE, m = S.placed({ scale = 1.1 })
    local Plan = PE.LayoutPlan
    local w, h = S.size(1.1)
    S.near(Plan.SCREEN.w, w, "the plan's width")
    S.near(Plan.SCREEN.h, h, "the plan's height")
    eq(S.lines(c, "screen: UIParent"), { "screen: UIParent 1241.2 by 698.2, scale 1.10; plan drawn for 1241.2 by 698.2 (built for 1365.3 by 768)" })
    eq(S.lines(c, "not fitting"), { "screen: 1 not fitting: focus frame + quest tracker" })
    -- A layout made at this size has it in its record, so the next login writes nothing.
    eq({ m.opts.b22Wrote.screenW, m.opts.b22Wrote.screenH, m.opts.b22Wrote.spots }, { 1241, 698, 31 })
    eq(S.layoutCalls(c), 0, "the second login wrote the layout")
    eq(S.reloadReason(PE), nil)
    -- What was written: the two pieces from the middle, the others from their edges.
    local l = S.ours(c)
    local ess, bic, uti = S.entry(l, 20, 1).anchorInfo, S.entry(l, 20, 3).anchorInfo, S.entry(l, 20, 2).anchorInfo
    eq({ ess.point, ess.relativePoint, ess.offsetX, ess.offsetY }, { "BOTTOMLEFT", "BOTTOM", 236, 187 })
    eq({ bic.point, bic.relativePoint, bic.offsetX, bic.offsetY }, { "BOTTOMLEFT", "BOTTOM", -418, 187 })
    eq({ uti.point, uti.relativePoint, uti.offsetX, uti.offsetY }, { "BOTTOMLEFT", "BOTTOMLEFT", 17, 8 })
    -- The PE button where the plan has it for the real screen.
    local _, px, py = m:HubSpot(PE.UI:Metrics().hub)
    local x, y = S.hub(c)
    S.near(x, px, "PE button x")
    S.near(y, py, "PE button y")
    c:assertClean()
end)

test("screen login: a size that does not read, is hidden or is junk never reaches the plan", function()
    local cases = {
        { "a hidden width", function(c) local s = c:secret(1241.2) return s, 698.2 end },
        { "a hidden height", function(c) return 1241.2, c:secret(698.2) end },
        { "no number", function() return "1241", "698" end },
        { "nothing", function() return nil, nil end },
        { "under 100", function() return 64, 36 end },
        { "a height under 100", function() return 1241.2, 0 end },
        { "raises", function() error("no size") end },
    }
    -- The screen really is 1241 by 698 here (UI scale 110%); only what UIParent answers is junk.
    for _, case in ipairs(cases) do
        local c, PE = S.client({ scale = 1.1, setup = function(c2)
            local parent = c2.env.UIParent
            local w, h
            local ok = pcall(function() w, h = case[2](c2) end)
            rawset(parent, "GetWidth", function() if not ok then error("no size") end return w end)
            rawset(parent, "GetHeight", function() if not ok then error("no size") end return h end)
        end })
        c:advance(1)
        local Plan = PE.LayoutPlan
        eq({ Plan.SCREEN.w, Plan.SCREEN.h }, S.BUILT, case[1])
        -- (Hub.lua does sums with UIParent's height, so a hidden one raises there: not this file's rule.)
        for _, e in ipairs(PE.errors) do
            check(not tostring(e.msg):find("ControllerLayout", 1, true), case[1] .. ": " .. tostring(e.msg))
        end
        eq(#S.lines(c, "plan drawn for 1365.3 by 768 (built for 1365.3 by 768)"), 1, case[1] .. ": the log line")
        eq(PE:GetModule("ctrlLayout").opts.b22Wrote.screenW, nil, case[1] .. ": the record")
    end
    -- The same login with the size reading: the plan takes it.
    local c, PE = S.client({ scale = 1.1 })
    c:advance(1)
    S.near(PE.LayoutPlan.SCREEN.w, (S.size(1.1)), "the real width")
end)

test("screen change: the feature switched off and on again at another size places for the new size", function()
    local c, PE, m = S.placed()
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    c:setUIScale(1.1)
    c:advance(1)
    PE:SetModuleEnabled("ctrlLayout", true)
    c:advance(1)
    S.near(PE.LayoutPlan.SCREEN.w, (S.size(1.1)), "the plan's width")
    eq(S.lines(c, "screen: changed"), { "screen: changed 1365.3 by 768 -> 1241.2 by 698.2 (switched on); placed again" })
end)

-- A layout as 0.30.8 left it: the record without a screen size and with the 0.30.6 spots (30),
-- the large timer icons and the tracked buff icons written from the screen's left edge.
function S.as0308(c, m)
    m.opts.b22Wrote.spots = 30
    m.opts.b22Wrote.screenW, m.opts.b22Wrote.screenH = nil, nil
    local l = S.ours(c)
    local ess, bic = S.entry(l, 20, 1).anchorInfo, S.entry(l, 20, 3).anchorInfo
    ess.relativePoint, ess.offsetX = "BOTTOMLEFT", 1365.33 / 2 + 236
    bic.relativePoint, bic.offsetX = "BOTTOMLEFT", 1365.33 / 2 - 418
end

test("screen login: at 110% a 0.30.8 layout has its timers written once from the middle, with one reload asked for, and never again", function()
    local c, PE, m = S.placed()
    S.as0308(c, m)
    local c2, PE2, m2 = S.relogin(c, { scale = 1.1 })
    c2:advance(1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write")
    eq(S.reloadReason(PE2), "Reload to finish the layout change.")
    local l = S.ours(c2)
    local ess, bic = S.entry(l, 20, 1).anchorInfo, S.entry(l, 20, 3).anchorInfo
    eq({ ess.point, ess.relativePoint, ess.offsetX, ess.offsetY }, { "BOTTOMLEFT", "BOTTOM", 236, 187 }, "large timer icons")
    eq({ bic.point, bic.relativePoint, bic.offsetX, bic.offsetY }, { "BOTTOMLEFT", "BOTTOM", -418, 187 }, "tracked buff icons")
    eq({ m2.opts.b22Wrote.spots, m2.opts.b22Wrote.screenW, m2.opts.b22Wrote.screenH }, { 31, 1241, 698 })
    eq(#S.lines(c2, "timers: brought to the 0.31.0 spots at login"), 1, "not logged")
    eq(#S.lines(c2, "in step: the layout was last written with other settings (the game's timers, the screen's size)"), 1,
        T.show(S.lines(c2, "in step")))
    eq(#S.lines(c2, "timers: large timer icons written at 236 from the middle, 187,"), 1)
    c2:assertClean()
    -- The login after the reload, and the one after that: nothing.
    local c3, PE3 = S.relogin(c2, { scale = 1.1 })
    c3:advance(1)
    eq(S.layoutCalls(c3), 0, "written again")
    eq(S.reloadReason(PE3), nil)
    local c4, PE4 = S.relogin(c3, { scale = 1.1 })
    c4:advance(1)
    eq(S.layoutCalls(c4), 0, "written again at the third login")
    eq(S.reloadReason(PE4), nil)
end)

test("screen login: at 100% a 0.30.8 layout is left as it is: no write, no reload prompt, no chat line", function()
    local c, PE, m = S.placed()
    S.as0308(c, m)
    local before = S.deepCopy(S.ours(c))
    local c2, PE2, m2 = S.relogin(c)
    c2:advance(1)
    eq(S.layoutCalls(c2), 0, "the layout was written")
    eq(S.reloadReason(PE2), nil)
    eq(#PE2.reloadReasons, 0)
    eq(T.chatLines(c2), {})
    eq(S.ours(c2), before, "the layout")
    eq(#S.lines(c2, "in step:"), 0)
    eq(#S.lines(c2, "brought to the"), 0)
    eq(m2.opts.b22Wrote.screenW, nil)
    -- An older record still is brought up: the spots of 0.23.0 (23) are other places.
    m2.opts.b22Wrote.spots = 23
    local c3, PE3 = S.relogin(c2)
    c3:advance(1)
    eq(#c3:callsTo("C_EditMode.SaveLayouts"), 1, "a 0.23.0 record")
    eq(PE3:GetModule("ctrlLayout").opts.b22Wrote.spots, 31)
    c3:assertClean()
end)

test("screen login: a layout written at 110% is written once more when the screen is back at 100%, and its record is cleared", function()
    local c = S.placed({ scale = 1.1 })
    local c2, PE2, m2 = S.relogin(c)
    c2:advance(1)
    -- 0.35.0 (3.1): the buff timer bars' width (53% there, 85% here) is in the timers' record.
    eq(#S.lines(c2, "in step: the layout was last written with other settings (the game's timers, the screen's size)"), 1,
        T.show(S.lines(c2, "in step")))
    eq({ m2.opts.b22Wrote.screenW, m2.opts.b22Wrote.screenH }, { nil, nil })
    local c3, PE3 = S.relogin(c2)
    c3:advance(1)
    eq(S.layoutCalls(c3), 0)
    eq(S.reloadReason(PE3), nil)
end)

---------------------------------------------------------------------------
-- The size changes in the session
---------------------------------------------------------------------------

test("screen change: the feature listens for the two events only while it is on", function()
    local c, PE, m = S.placed()
    local function holds(event)
        for _, rec in ipairs(c:frames()) do
            if rec.addonFile and tostring(rec.addonFile):find("Core", 1, true) and rec.events[event] then return true end
        end
        return false
    end
    check(holds("UI_SCALE_CHANGED") and holds("DISPLAY_SIZE_CHANGED"), "not registered")
    -- Off: a change of size places nothing and logs nothing.
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    local before = #rawget(c.env, "PocketEssentialsDB").debug.lines
    c:setUIScale(1.1)
    c:advance(1)
    eq(#S.lines(c, "screen: changed"), 0)
    for i = before + 1, #rawget(c.env, "PocketEssentialsDB").debug.lines do
        check(not rawget(c.env, "PocketEssentialsDB").debug.lines[i]:find("ctrlLayout: screen", 1, true), "a screen line with the feature off")
    end
    c:assertClean()
end)

test("screen change: a new UI scale after login moves the PE button once, with one line, and the layout is brought in step", function()
    local c, PE, m = S.placed()
    local Plan = PE.LayoutPlan
    -- The Controls reminder On puts the PE button under the hint box, counted from the top edge.
    m.opts.hints = 1
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(0.1)
    local x0, y0 = S.hub(c)
    c:setUIScale(1.1)
    eq(#S.lines(c, "screen: changed"), 0, "before the 0.2 s have passed")
    c:advance(0.3)
    eq(S.lines(c, "screen: changed"), { "screen: changed 1365.3 by 768 -> 1241.2 by 698.2 (UI_SCALE_CHANGED); placed again" })
    local w, h = S.size(1.1)
    S.near(Plan.SCREEN.w, w, "the plan's width")
    local x1, y1 = S.hub(c)
    local _, px, py = m:HubSpot(PE.UI:Metrics().hub)
    S.near(x1, px, "PE button x")
    S.near(y1, py, "PE button y")
    check(y1 < y0 - 50, "the PE button did not come down with the top edge: " .. tostring(y0) .. " -> " .. tostring(y1))
    eq(S.lines(c, "not fitting")[1], "screen: 1 not fitting: focus frame + quest tracker")
    -- The layout's record was for the built size: its pieces are written once, the reload asked for.
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(S.reloadReason(PE), "Reload to finish the layout change.")
    eq({ m.opts.b22Wrote.screenW, m.opts.b22Wrote.screenH }, { 1241, 698 })
    -- Nothing more: later events of the same size, and time, add no line and no write.
    c:fire("DISPLAY_SIZE_CHANGED")
    c:fire("UI_SCALE_CHANGED")
    c:advance(1)
    eq(#S.lines(c, "screen: changed"), 1, "a second line for the same size")
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    c:assertClean()
end)

test("screen change: a burst of events is one placement", function()
    local c, PE, m = S.placed()
    local function placedLines() return #S.lines(c, "bars placed") end
    local before = placedLines()
    c:setUIScale(1.05)
    c:setUIScale(1.1)
    c:fire("DISPLAY_SIZE_CHANGED")
    c:fire("DISPLAY_SIZE_CHANGED")
    c:advance(0.3)
    eq(S.lines(c, "screen: changed"), { "screen: changed 1365.3 by 768 -> 1241.2 by 698.2 (DISPLAY_SIZE_CHANGED); placed again" })
    c:advance(1)
    eq(#S.lines(c, "screen: changed"), 1)
    check(placedLines() > before, "the bars were not placed again")
    c:assertClean()
end)

test("screen change: in a fight nothing is placed or written until it ends, then once, after two events", function()
    local c, PE, m = S.placed()
    m.opts.hints = 1
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(0.1)
    local placedBefore = #S.lines(c, "bars placed")
    c:enterCombat()
    c:setUIScale(1.1)
    c:advance(0.3)
    c:fire("DISPLAY_SIZE_CHANGED")
    c:advance(0.3)
    eq(#S.lines(c, "placed again"), 0, "placed in the fight")
    eq(S.lines(c, "screen: changed"), { "screen: changed 1365.3 by 768 -> 1241.2 by 698.2 (UI_SCALE_CHANGED); held for after the fight" })
    eq({ PE.LayoutPlan.SCREEN.w, PE.LayoutPlan.SCREEN.h }, S.BUILT, "the plan changed in the fight")
    eq(#S.lines(c, "bars placed"), placedBefore, "the bars were placed in the fight")
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 0, "the layout was written in the fight")
    c:assertClean("in the fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(S.lines(c, "placed again"), { "screen: changed 1365.3 by 768 -> 1241.2 by 698.2 (DISPLAY_SIZE_CHANGED); placed again" })
    local _, px, py = m:HubSpot(PE.UI:Metrics().hub)
    local x1, y1 = S.hub(c)
    S.near(x1, px, "PE button x")
    S.near(y1, py, "PE button y")
    c:advance(2)
    eq(#S.lines(c, "placed again"), 1, "placed twice")
    eq(#S.lines(c, "screen: changed"), 2)
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1, "the layout brought in step once")
    c:assertClean()
end)

test("screen change: a size that goes back before the fight ends places nothing", function()
    local c, PE, m = S.placed()
    c:enterCombat()
    c:setUIScale(1.1)
    c:advance(0.3)
    c:setUIScale(1)
    c:advance(0.3)
    c:leaveCombat()
    c:advance(1)
    eq(#S.lines(c, "placed again"), 0)
    eq({ PE.LayoutPlan.SCREEN.w, PE.LayoutPlan.SCREEN.h }, S.BUILT)
    eq(S.layoutCalls(c), 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The self-check
---------------------------------------------------------------------------

test("screen check: layout-screen-small fires at 110% in a party with the pairs, and not at 100%", function()
    local c, PE = S.placed({ scale = 1.1, group = "party" })
    c:advance(6)
    local TAIL = " | the screen is 1241 by 698, the layout was built for 1365 by 768"
    local want = {}
    for i, line in ipairs(S.FIT[1.1].party) do want[i] = line .. TAIL end
    eq(S.found(c, "layout-screen-small"), want)
    eq(#PE.errors, 0)
    -- Not visible: no chat line, no screenshot asked for.
    eq(T.chatLines(c), {})
    -- The same pairs again are not logged again; another group adds its own pair.
    PE.Checks.Run("asked")
    eq(#S.found(c, "layout-screen-small"), #want)
    c.world.group = "raid"
    c:fire("GROUP_ROSTER_UPDATE")
    c:advance(1)
    PE.Checks.Run("asked")
    want[#want + 1] = "XP bars + raid corner" .. TAIL
    eq(S.found(c, "layout-screen-small"), want)
    -- No line is cut by the log (200 characters).
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(#line < 200, "a line of 200 characters: " .. line)
    end
    c:assertClean()

    local d, PEd = S.placed({ group = "party" })
    d:advance(6)
    eq(S.found(d, "layout-screen-small"), {})
    local ok = false
    for _, line in ipairs(rawget(d.env, "PocketEssentialsDB").debug.lines) do
        if line:find("check: ok, 13 checks", 1, true) then ok = true end
    end
    check(ok, "no ok line at 100%")
    -- At 100% with Spell panels at 120% two pairs overlap on any screen: not this check's finding.
    eq(PEd:GetModule("ctrlLayout"):ScreenFit().list, {})
    d:assertClean()
end)

test("screen check: a size change in the session is checked at once, and with the Debug log off nothing is logged", function()
    local c, PE = S.placed({ group = "party" })
    c:advance(6)
    eq(S.found(c, "layout-screen-small"), {})
    c:setUIScale(1.1)
    c:advance(0.3)
    eq(#S.found(c, "layout-screen-small"), #S.FIT[1.1].party)
    PE:SetDebug(false)
    local n = #rawget(c.env, "PocketEssentialsDB").debug.lines
    c:setUIScale(1.2)
    c:advance(0.3)
    eq(#rawget(c.env, "PocketEssentialsDB").debug.lines, n, "a line with the log off")
    S.near(PE.LayoutPlan.SCREEN.h, 640, "the plan follows all the same")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Arrange: saved offsets carry over, the outlines follow
---------------------------------------------------------------------------

test("screen arrange: saved offsets are plain distances and count the same at every size", function()
    local Plan = S.plan()
    local moved = { chat = { x = 4, y = 6 }, tooltip = { x = -8, y = 2 }, ["focus frame"] = { x = 10, y = -4 },
        ["buff timer bars"] = { x = 2, y = 4 }, ["timer icons"] = { x = 5, y = 3 } }
    local function o() return S.opts({ arrange = 1, offsets = S.deepCopy(moved), charOffsets = S.deepCopy(moved) }) end
    local first = {}
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        local w = S.at(Plan, scale)
        local what = (scale * 100) .. "%: "
        local v, plain = o(), S.opts()
        for key, d in pairs(moved) do
            eq({ Plan.Moved(v, key) }, { d.x, d.y }, what .. key)
        end
        local r, base = Plan.Rects(v), Plan.Rects(plain)
        for _, name in ipairs({ "chat", "tooltip", "focus frame", "buff timer bars", "small timer icons" }) do
            local key = name == "small timer icons" and "timer icons" or name
            local d = moved[key]
            eq({ r[name][1] - base[name][1], r[name][2] - base[name][2] }, { d.x, d.y }, what .. name .. " from its built-in spot")
        end
        -- What is written: the built-in anchor plus the offset, the same at every size.
        local got = {}
        for _, p in ipairs(Plan.Pieces(v)) do
            if p.arrange and moved[p.arrange] then got[#got + 1] = { p.system, p.index or "", p.anchor.relativePoint, p.anchor.x, p.anchor.y, p.dx, p.dy } end
        end
        check(#got >= 5, what .. "pieces missing: " .. T.show(got))
        first[1] = first[1] or got
        eq(got, first[1], what .. "the written anchors")
    end
end)

test("screen arrange: the outlines and the edge follow a size change in the session", function()
    local a = S.client()
    rawget(a.env, "PocketEssentialsCharDB").ctrlArrangeOn = 1 -- "Arrange it yourself" On for this character
    local c, PE, m = S.relogin(a)
    c:advance(1)
    local A, Plan = PE.Arrange, PE.LayoutPlan
    check(A:Open() == true, "the Arrange window did not open")
    c:advance(0.1)
    check(A:Pick("chat"), "the chat cannot be picked")
    -- The picked piece's outline, from the bottom middle of the screen, in UIParent's units.
    local function picked()
        local parent = c.env.UIParent
        local scale, half = parent:GetEffectiveScale(), parent:GetWidth() / 2
        for _, rec in ipairs(c:frames()) do
            local f = rec.frame
            if rec.addonFile == "Arrange.lua" and rawget(f, "peKind") == "picked" and c._state(f).shown then
                local l, r, t, b = c._rect(f)
                return { l / scale - half, b / scale, r / scale - half, t / scale }
            end
        end
        return nil
    end
    local function sameRect(got, want, what)
        check(type(got) == "table", what .. ": no outline")
        for i = 1, 4 do S.near(got[i], want[i], what .. " " .. i) end
    end
    sameRect(picked(), Plan.Rects(Plan.session).chat, "100%")
    local before = Plan.Rects(Plan.session).chat
    c:setUIScale(1.1)
    c:advance(0.3)
    eq(#S.lines(c, "screen: changed"), 1)
    local after = Plan.Rects(Plan.session).chat
    S.near(after[1] - before[1], (S.BUILT[1] - S.size(1.1)) / 2, "the chat's left edge came in with the screen's")
    sameRect(picked(), after, "110%")
    -- The edge is the real screen's: one step of 10 to the left, 17 in, and no more.
    eq(A:ToggleStep(), 10)
    eq(A:Step("chat", -1, 0), true)
    eq({ A:Step("chat", -1, 0) }, { false, "the edge of the screen" })
    -- A piece from the middle stops at the real right edge: the focus frame ends 414 right of
    -- the middle, the edge is 620.6, so twenty steps of 10 and no more.
    for i = 1, 20 do eq(A:Step("focus frame", 1, 0), true, "step " .. i) end
    eq({ A:Step("focus frame", 1, 0) }, { false, "the edge of the screen" })
end)

---------------------------------------------------------------------------
-- 0.32.0 (spec 2026-12-28-0.32.0-healer-taps-and-dispel.md, §1): teammate boxes as wide as the
-- real room before the outer left spell panel
---------------------------------------------------------------------------

test("team width 0.32: Plan.TeamWidth by screen width and Spell panel size, never over 66 and never under 43", function()
    local Plan = S.plan()
    local WANT = {
        [1] = { [80] = 66, [90] = 66, [100] = 66, [110] = 59, [120] = 53 },
        [1.1] = { [80] = 64, [90] = 57, [100] = 51, [110] = 44, [120] = 43 },
        [1.2] = { [80] = 51, [90] = 44, [100] = 43, [110] = 43, [120] = 43 },
    }
    for _, scale in ipairs({ 1, 1.1, 1.2 }) do
        S.at(Plan, scale)
        local got = {}
        for _, size in ipairs(Plan.PANEL_SIZES) do got[size] = Plan.TeamWidth({ panelSize = size }) end
        eq(got, WANT[scale], (scale * 100) .. "%")
        -- A size alone, and options without a size (the default, 100).
        eq(Plan.TeamWidth(110), WANT[scale][110])
        eq(Plan.TeamWidth({}), WANT[scale][100])
    end
    eq(Plan.TEAM_MIN, 43)
    -- The four boxes, their gaps and one more gap end before the panel wherever the width is over the least.
    for _, scale in ipairs({ 1, 1.1 }) do
        local w = S.at(Plan, scale)
        for _, size in ipairs({ 100, 110 }) do
            local o = S.opts({ group = "party", panelSize = size })
            local r = Plan.Rects(o)
            local tw = Plan.TeamWidth(o)
            S.near(r["teammate 1"][1] + w / 2, 17, "teammate 1 from the left edge")
            for i = 1, 4 do S.near(r["teammate " .. i][3] - r["teammate " .. i][1], tw, "teammate " .. i .. " width") end
            S.near(r["teammate 2"][1] - r["teammate 1"][3], 4, "the gap")
            check(r["teammate 4"][3] + 4 <= r["outer left diamond"][1] + 1e-6,
                (scale * 100) .. "% panels " .. size .. ": teammate 4 ends " .. r["teammate 4"][3] .. ", the panel starts " .. r["outer left diamond"][1])
        end
    end
    -- 0.35.0 (1.5): the small timer row under the boxes is as long as the room before the outer
    -- left spell panel (Plan.UtilityLimit): 10, 8 and 6 icons of 24 with gaps of 2, ending 8 or
    -- more short of the panel.
    for scale, want in pairs({ [1] = 10, [1.1] = 8, [1.2] = 6 }) do
        S.at(Plan, scale)
        local o = S.opts({ group = "party" })
        local u = Plan.TimerSpots(o).Utility
        eq(u.limit, want, (scale * 100) .. "%")
        check(u.rect[3] <= Plan.Rects(o)["outer left diamond"][1] - 8 + 1e-9, "the small icons reach the panel: " .. u.rect[3])
    end
end)

test("team width 0.32: the boxes are 51 wide at 110% and 66 at the built size, name padding 2 under 60, and a screen change refits them", function()
    local function party(scale)
        local c, PE = S.placed({ scale = scale, group = "party", saved = { options = { ctrlLayout = { slim = 1, b25Party = 1 } } },
            setup = function(cl)
                cl:addUnitFrames()
                for i = 1, 4 do cl.world.units["party" .. i] = { name = "Mate" .. i, health = 50, healthMax = 100, power = 10, powerMax = 100 } end
            end })
        return c, PE, PE.TeamBoxes
    end
    local function said(c, text)
        local n = 0
        for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
            if line:find("---- session ---- ", 1, true) then n = 0 end
            if line:match("^%S+ party: (.*)$") == text then n = n + 1 end
        end
        return n
    end
    local function widths(c, Team)
        local out = {}
        for i = 1, 4 do
            local b = Team.view.boxes[i]
            local l, r = c._rect(b.frame)
            local scale = c.uiScale
            out[i] = { math.floor(l / scale + 0.5), math.floor((r - l) / scale + 0.5), b.health:GetWidth(), b.power:GetWidth(), b.name:GetWidth(),
                (select(4, b.name:GetPoint(1))) }
        end
        return out
    end
    local c, PE, Team = party(1)
    eq(Team.Shown(), 4, "the boxes do not show: the layout is not placed in this test")
    eq(widths(c, Team), { { 17, 66, 64, 64, 58, 4 }, { 87, 66, 64, 64, 58, 4 }, { 157, 66, 64, 64, 58, 4 }, { 227, 66, 64, 64, 58, 4 } })
    -- The player sets the UI scale to 110%: the boxes follow without a reload.
    c:setUIScale(1.1)
    c:advance(0.5)
    eq(widths(c, Team), { { 17, 51, 49, 49, 47, 2 }, { 72, 51, 49, 49, 47, 2 }, { 127, 51, 49, 49, 47, 2 }, { 182, 51, 49, 49, 47, 2 } })
    eq({ said(c, "boxes 66 wide"), said(c, "boxes 51 wide") }, { 1, 1 })
    c:assertClean()
    -- A login at 110%.
    local c2, _, Team2 = party(1.1)
    eq(widths(c2, Team2)[4], { 182, 51, 49, 49, 47, 2 })
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 3.1): the buff timer bars as wide as the
-- room between the left wall and the player bar, 50% at the least, 85% at the most
---------------------------------------------------------------------------

-- The Edit Mode setting Bar Width (BarWidthScale, number 11) of the buff timer bars (system 20,
-- index 4) in this character's layout, as a percent.
function S.barWidth(c)
    local e = S.entry(S.ours(c), 20, 4)
    for _, s in ipairs(e and e.settings or {}) do
        if s.setting == 11 then return s.value + 50 end
    end
    return nil
end

function S.has(list, line)
    for _, l in ipairs(list) do if l == line then return true end end
    return false
end

test("timers 0.35: at 1365 by 768 the bars are 85% (149.6 wide), as before", function()
    local Plan = S.plan()
    eq(Plan.CDM.barsGap, 2, "the gap kept to the player bar")
    local pct, units, fits = Plan.BuffBarWidth(1365.33)
    eq({ pct, fits }, { 85, true })
    S.near(units, 149.6, "width")
    -- No size given: the plan's screen now.
    eq({ Plan.BuffBarWidth() }, { pct, units, fits })
    local o = S.opts({ group = "party" })
    local bar = Plan.TimerSpots(o).BuffBar
    eq(bar.settings, { IconSize = 3, BarWidthScale = 35, IconPadding = 5 })
    eq({ bar.point, bar.x, bar.y }, { "BOTTOMLEFT", 9, 125 })
    S.near(bar.rect[3] - bar.rect[1], 149.6, "rectangle width")
end)

test("timers 0.35: at 1241 by 698 the bars are narrowed and Plan.Fit reports nothing", function()
    local Plan = S.plan()
    local pct, units, fits = Plan.BuffBarWidth(1241.21)
    eq({ pct, fits }, { 53, true })
    S.near(units, 93.28, "width")
    Plan.SetScreen(1241.21, 698.18)
    eq({ Plan.BuffBarWidth() }, { pct, units, fits })
    for state, more in pairs(S.STATES) do
        local o = S.opts(more)
        local r = Plan.Rects(o)
        local bars, player = r["buff timer bars"], r["player bar"]
        S.near(bars[3] - bars[1], 93.28, state .. ": width")
        S.near(bars[1] + Plan.SCREEN.w / 2, 9, state .. ": at the wall")
        eq(bars[2], player[2], state .. ": level with the player bar")
        check(player[1] - bars[3] >= Plan.CDM.barsGap, state .. ": nearer than the gap to the player bar: " .. (player[1] - bars[3]))
        eq(Plan.TimerSpots(o).BuffBar.settings.BarWidthScale, 3, state .. ": stored as 53 - 50")
        local fit = Plan.Fit(o)
        for _, line in ipairs({ "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar" }) do
            check(not S.has(fit, line), state .. ": " .. line)
        end
    end
end)

test("timers 0.35: at 1137.8 by 640 (120%) the bars stay at 50% level with the player bar, the overlap is reported, no new pair", function()
    local Plan = S.plan()
    local pct, units, fits = Plan.BuffBarWidth(1137.78)
    eq({ pct, fits }, { 50, false })
    S.near(units, 88, "width")
    -- Far too narrow, or junk: still 50%, not fitting; junk is the plan's screen.
    eq({ Plan.BuffBarWidth(200) }, { 50, 88, false })
    eq({ Plan.BuffBarWidth("wide") }, { Plan.BuffBarWidth(1365.33) })
    eq({ Plan.BuffBarWidth(0 / 0) }, { Plan.BuffBarWidth(1365.33) })
    S.at(Plan, 1.2)
    local o = S.opts({ group = "party" })
    local r = Plan.Rects(o)
    S.near(r["buff timer bars"][3] - r["buff timer bars"][1], 88, "width")
    eq(r["buff timer bars"][2], r["player bar"][2], "level with the player bar")
    local fit = Plan.Fit(o)
    -- Reported, in the words of 0.34.1: the player bar, the pet bar and the pet buffs; no longer
    -- the tracked buff icons (88 wide ends left of them); never the chat.
    for _, line in ipairs({ "buff timer bars + pet bar", "buff timer bars + pet buffs", "buff timer bars + player bar" }) do
        check(S.has(fit, line), "not reported: " .. line)
    end
    check(not S.has(fit, "buff timer bars + tracked buff icons"), "the tracked buff icons")
    check(not S.has(fit, "buff timer bars + chat"), "the chat")
end)

test("timers 0.35: the Edit Mode write carries the new percent and happens outside a fight only", function()
    -- A login at 110%: the layout is written with Bar Width 53%, and the log line says so.
    local c, _, m = S.placed({ scale = 1.1 })
    eq(S.barWidth(c), 53)
    eq(m.opts.b22Wrote.barWidth, 53, "the record")
    c:assertClean()
    -- At 100% the record holds nothing new: 85% is what every layout before 0.35.0 holds.
    local d, _, md = S.placed()
    eq(S.barWidth(d), 85)
    eq(md.opts.b22Wrote.barWidth, nil)
    -- A layout of 0.34.1 at 110% (85%, no width in its record) is written once at the login.
    local old, _, mo = S.placed({ scale = 1.1 })
    local e = S.entry(S.ours(old), 20, 4)
    for _, s in ipairs(e.settings) do if s.setting == 11 then s.value = 35 end end
    mo.opts.b22Wrote.barWidth = nil
    local c2, PE2, m2 = S.relogin(old, { scale = 1.1 })
    c2:advance(1)
    eq(#c2:callsTo("C_EditMode.SaveLayouts"), 1, "one write")
    eq(S.reloadReason(PE2), "Reload to finish the layout change.")
    eq(S.barWidth(c2), 53)
    eq(m2.opts.b22Wrote.barWidth, 53)
    local c3 = S.relogin(c2, { scale = 1.1 })
    c3:advance(1)
    eq(S.layoutCalls(c3), 0, "written again")
    -- The UI scale changed in a fight: nothing written until the fight ends, then 53%.
    local f, _, mf = S.placed()
    f:enterCombat()
    f:setUIScale(1.1)
    f:advance(0.3)
    eq(#f:callsTo("C_EditMode.SaveLayouts"), 0, "written in the fight")
    eq(S.barWidth(f), 85, "in the fight")
    f:leaveCombat()
    f:advance(1)
    eq(#f:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(S.barWidth(f), 53, "after the fight")
    eq(mf.opts.b22Wrote.barWidth, 53)
    eq(#S.lines(f, "buff timer bars written at 9, 125, size 80%, width 53%"), 1, T.show(S.lines(f, "buff timer bars")))
    f:assertClean()
end)

return { known = KNOWN_FAILURES }
