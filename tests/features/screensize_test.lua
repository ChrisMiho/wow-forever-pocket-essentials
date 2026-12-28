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
    for _, name in ipairs({ "chat", "teammate 1", "teammate 4", "small timer icons", "buff timer bars", "round button" }) do
        S.near(now[name][1], was[name][1] + dx, name .. " left")
    end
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

return { known = KNOWN_FAILURES }
