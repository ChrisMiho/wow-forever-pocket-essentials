-- Rules for "Ammo and shard count" of 0.33.0 (SlimCount.lua, option ammoCount).
-- Source: docs/superpowers/specs/2026-12-29-0.33.0-count-and-combo-max.md, §1 and §3.
-- Fresh client and addon per test; PE.SlimBars is started directly, as in teamtaps_test.lua.
-- Whether the game gives the ammo and the shards on the device as its source says, and whether
-- the soul shard is still item 6265 there, only the device can show.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local SC = {
    W_UI = 768 * 1280 / 720,
    ARROW = 132382, SHARD_ICON = 134075, SHARD = 6265,
    BLACK = { 0, 0, 0, 1 }, RED = { 1, 0.25, 0.25, 1 }, WHITE = { 1, 1, 1, 1 },
    EVENTS = { "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "UNIT_INVENTORY_CHANGED" },
    -- UIParent at UI scale 100%, 110% and 120% on a 16:9 screen.
    SCREENS = { { 1365.33, 768 }, { 1241.21, 698.18 }, { 1137.78, 640 } },
}

function SC.saved(rows)
    local ctrl = {}
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    return { options = { ctrlLayout = ctrl } }
end

-- A client of class o.class (default a hunter with 1500 arrows), the option as o.on says (default
-- On), the Debug log on, Slim bars started. Returns c, PE, Count, Slim.
function SC.new(o)
    o = o or {}
    local c, PE = T.new({ saved = SC.saved({ ammoCount = o.on == false and 0 or 1 }), setup = function(c)
        c:addUnitFrames()
        c.world.class = o.class or "HUNTER"
        if (o.class or "HUNTER") == "HUNTER" then
            c.world.usesAmmo = true
            c.world.ammo = { texture = SC.ARROW, count = 1500 }
        end
        if o.setup then o.setup(c) end
    end })
    PE:SetDebug(true)
    check(type(PE.SlimCount) == "table", "PE.SlimCount is missing")
    if o.start ~= false then check(PE.SlimBars:Start() == true, "Slim bars did not start") end
    return c, PE, PE.SlimCount, PE.SlimBars
end

function SC.warlock(shards, more)
    return SC.new({ class = "WARLOCK", setup = function(c)
        if shards then c.world.items[SC.SHARD] = { count = shards, icon = SC.SHARD_ICON } end
        if more then more(c) end
    end })
end

-- The option changed, as its row does it.
function SC.set(PE, on)
    PE.db.options.ctrlLayout.ammoCount = on and 1 or 0
    local mod = PE:GetModule("ctrlLayout")
    if type(mod.opts) == "table" then mod.opts.ammoCount = on and 1 or 0 end
    PE.SlimCount.Sync()
end

function SC.frames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "SlimCount.lua" then out[#out + 1] = rec end
    end
    return out
end

-- The events SlimCount.lua's frames hold, sorted.
function SC.events(c)
    local out = {}
    for _, rec in ipairs(SC.frames(c)) do
        for event in pairs(rec.events) do out[#out + 1] = event end
    end
    table.sort(out)
    return out
end

-- The "count:" debug lines, in order.
function SC.lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: count: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

function SC.said(c, text)
    local n = 0
    for _, l in ipairs(SC.lines(c)) do if l == text then n = n + 1 end end
    return n
end

-- A region's rectangle { left, bottom, right, top } from the screen's bottom middle (as Plan.SlimRects).
function SC.place(c, w)
    local l, r, t, b = c._rect(w)
    return { l - SC.W_UI / 2, b, r - SC.W_UI / 2, t }
end

function SC.near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

-- What the box shows: text, the number's colour, the edge's and the divider's colours, the
-- picture (false when hidden) and its alpha.
function SC.look(c, Count)
    local box = Count.view.box
    local st = c._state
    local edges = {}
    for i, line in ipairs(box.edges) do edges[i] = st(line).color end
    return {
        shown = box.frame:IsShown(), text = st(box.text).text, colour = st(box.text).textColor,
        edges = edges, divider = st(box.divider).color,
        picture = box.icon:IsShown() and st(box.icon).texture or false, alpha = st(box.icon).alpha or 1,
    }
end

function SC.ammo(c, count, texture)
    c.world.ammo = count and { texture = texture or SC.ARROW, count = count } or nil
    c:fire("UNIT_INVENTORY_CHANGED", "player")
end

function SC.shards(c, count)
    c.world.items[SC.SHARD] = { count = count, icon = SC.SHARD_ICON }
    c:fire("BAG_UPDATE_DELAYED")
end

function SC.overlap(a, b)
    local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
    local h = math.min(a[4], b[4]) - math.max(a[2], b[2])
    return w > 1e-9 and h > 1e-9
end

---------------------------------------------------------------------------
-- Off, and a class with no count
---------------------------------------------------------------------------

test("count: with the row Off nothing is made, asked or listened for", function()
    local c, PE, Count = SC.new({ on = false })
    eq(#SC.frames(c), 0, "frames of SlimCount.lua")
    eq(Count.view.box, nil)
    eq(#c:callsTo("UnitUsesAmmo"), 0, "the class is not asked about ammo")
    eq(#c:callsTo("GetInventoryItemCount"), 0)
    eq(#c:callsTo("C_PaperDollInfo.GetInventorySlotInfo"), 0)
    eq(SC.lines(c), {})
    eq({ Count.Status() }, { false, nil, false })
    -- The game's events come and go: still nothing.
    c:fire("BAG_UPDATE_DELAYED")
    c:fire("UNIT_INVENTORY_CHANGED", "player")
    eq(#SC.frames(c), 0)
    eq(PE:GetModule("ctrlLayout").opts.ammoCount, 0, "Off for a new player")
    c:assertClean()
end)

test("count: a class with no count gets no frame and no events, said once", function()
    for _, class in ipairs({ "WARRIOR", "DRUID", "MAGE" }) do
        local c, PE, Count, Slim = SC.new({ class = class })
        eq(#SC.frames(c), 0, class .. ": frames")
        eq(SC.events(c), {}, class .. ": events")
        eq(SC.lines(c), { "not for this class" }, class)
        eq({ Count.Status() }, { true, nil, false }, class)
        -- Asked once a session, not at each start.
        Slim:Stop()
        check(Slim:Start() == true, "second start")
        Count.Sync()
        eq(#c:callsTo("UnitUsesAmmo"), 1, class .. ": UnitUsesAmmo asked once")
        eq(SC.said(c, "not for this class"), 1, class)
        eq(#SC.frames(c), 0, class .. ": frames after a second start")
        c:assertClean()
    end
end)

test("count: the game not saying whether the class uses ammo means no count, without an error", function()
    for _, how in ipairs({ "raises", "hidden" }) do
        local c, PE, Count = SC.new({ setup = function(c)
            if how == "raises" then c.world.unitCallFails.UnitUsesAmmo = true else c.world.unitAnswerHidden.UnitUsesAmmo = true end
        end })
        eq(#SC.frames(c), 0, how)
        eq(SC.said(c, "not for this class"), 1, how)
        c:assertClean()
    end
end)

---------------------------------------------------------------------------
-- Ammo
---------------------------------------------------------------------------

test("count: a hunter's box stands under the left end of your bar with the ammo's picture and number", function()
    local c, PE, Count, Slim = SC.new()
    local Plan = PE.LayoutPlan
    local box = Count.view.box
    check(box ~= nil, "no box")
    eq({ Count.Status() }, { true, "ammo", true })
    local look = SC.look(c, Count)
    eq(look.shown, true)
    eq(look.text, "1500")
    eq(look.colour, SC.WHITE, "the number")
    for i = 1, 4 do eq(look.edges[i], SC.BLACK, "edge " .. i) end
    eq(look.divider, SC.BLACK, "divider")
    eq(look.picture, SC.ARROW, "the picture")
    eq(look.alpha, 1)
    -- Read as the game's character window reads the slot.
    eq(c:callsTo("C_PaperDollInfo.GetInventorySlotInfo")[1].args[1], "AmmoSlot")
    eq({ c:callsTo("GetInventoryItemTexture")[1].args[1], c:callsTo("GetInventoryItemTexture")[1].args[2] }, { "player", 0 })
    eq({ c:callsTo("GetInventoryItemCount")[1].args[1], c:callsTo("GetInventoryItemCount")[1].args[2] }, { "player", 0 })
    -- Its place: the plan's rectangle, as wide as four digits take (the widest).
    local bar = SC.place(c, Slim.view.bars.player.frame)
    local r = SC.place(c, box.frame)
    local want = Plan.SlimRects()["count"]
    check(want ~= nil, "no count in Plan.SlimRects")
    SC.near(r[1], bar[1], "left = your bar's left")
    SC.near(r[4], bar[2] - 2, "top = 2 under your bar")
    SC.near(r[4] - r[2], 22, "height")
    SC.near(r[3] - r[1], 65, "width with four digits")
    for _, i in ipairs({ 1, 2, 4 }) do SC.near(r[i], want[i], "the plan's rectangle " .. i) end
    SC.near(want[3] - want[1], 74, "the plan's rectangle is the widest")
    -- A child of your bar's frame, so it moves and hides with it; plain, with no mouse and no script but the listener's.
    eq(c._state(box.frame).parent, Slim.view.bars.player.frame)
    eq({ box.frame:IsProtected() }, { false, false })
    eq(box.frame:IsMouseEnabled(), false, "takes the mouse")
    for _, rec in ipairs(SC.frames(c)) do
        for name in pairs(rec.scripts) do eq(name, "OnEvent", "a script on a frame of the count") end
    end
    eq(SC.events(c), SC.EVENTS)
    eq(SC.lines(c), { "shown for ammo" })
    -- The picture's square, the divider and the number inside the box.
    local icon, div = SC.place(c, box.icon), SC.place(c, box.divider)
    eq({ icon[3] - icon[1], icon[4] - icon[2] }, { 20, 20 }, "the picture")
    SC.near(icon[1], r[1] + 1, "the picture's left")
    SC.near(div[1], r[1] + 21, "the divider")
    SC.near(div[3] - div[1], 1, "the divider's width")
    eq(c._state(box.text).font[2], Plan.SlimText().bar, "the bars' text size")
    c:assertClean()
end)

test("count: the width follows the number, never over 74", function()
    local c, PE, Count = SC.new()
    local Plan = PE.LayoutPlan
    eq({ Plan.CountWidth(1), Plan.CountWidth(2), Plan.CountWidth(3), Plan.CountWidth(4), Plan.CountWidth(5), Plan.CountWidth(9) },
        { 38, 47, 56, 65, 74, 74 })
    eq({ Plan.CountWidth(0), Plan.CountWidth(nil), Plan.CountWidth("3") }, { 38, 38, 38 }, "junk counts as one character")
    eq(Plan.B25.count, { h = 22, gap = 2, w = 74, pad = 3, digit = 9 })
    for _, case in ipairs({ { 7, 38 }, { 42, 47 }, { 250, 56 }, { 1500, 65 }, { 12000, 74 } }) do
        SC.ammo(c, case[1])
        local r = SC.place(c, Count.view.box.frame)
        SC.near(r[3] - r[1], case[2], case[1] .. " arrows")
        eq(SC.look(c, Count).text, tostring(case[1]))
    end
    c:assertClean()
end)

-- 0.35.0 (spec 2.2): 1200 arrows fit: the number stays right of the divider at x 21.
test("count 0.35: 1200 arrows", function()
    local c, PE, Count = SC.new()
    local Plan = PE.LayoutPlan
    for _, case in ipairs({ { 1200, 65 }, { 12000, 74 }, { 5, 38 } }) do
        SC.ammo(c, case[1])
        local box = Count.view.box
        local r = SC.place(c, box.frame)
        SC.near(r[3] - r[1], case[2], case[1] .. ": box width")
        local st = c._state(box.text)
        local width = box.text:GetUnboundedStringWidth()
        local p = st.points[1]
        eq(p.point, "RIGHT")
        local left = (r[3] - r[1]) + (p.x or 0) - width
        check(left > 21, case[1] .. ": the number's left edge " .. left .. " is not right of the divider at 21")
    end
    c:assertClean()
end)

test("count: ammo under 200 turns the edge, the divider and the number red, said when it turns low", function()
    local c, PE, Count = SC.new()
    local function red(what)
        local look = SC.look(c, Count)
        eq(look.colour, SC.RED, what .. ": the number")
        for i = 1, 4 do eq(look.edges[i], SC.RED, what .. ": edge " .. i) end
        eq(look.divider, SC.RED, what .. ": divider")
        eq(look.alpha, 1, what .. ": the ammo's picture never dims")
    end
    local function plain(what)
        local look = SC.look(c, Count)
        eq(look.colour, SC.WHITE, what .. ": the number")
        for i = 1, 4 do eq(look.edges[i], SC.BLACK, what .. ": edge " .. i) end
        eq(look.divider, SC.BLACK, what .. ": divider")
    end
    SC.ammo(c, 200)
    plain("200")
    eq(SC.said(c, "low"), 0)
    SC.ammo(c, 199)
    red("199")
    eq(SC.look(c, Count).text, "199")
    eq(SC.said(c, "low"), 1)
    -- Each shot under 200: no new line.
    for n = 198, 190, -1 do SC.ammo(c, n) end
    red("190")
    eq(SC.said(c, "low"), 1, "said once while it stays low")
    SC.ammo(c, 1)
    red("1")
    -- Restocked, then low again: said again.
    c.world.ammo = { texture = SC.ARROW, count = 1000 }
    c:fire("BAG_UPDATE_DELAYED")
    plain("1000")
    eq(SC.look(c, Count).text, "1000")
    SC.ammo(c, 50)
    red("50")
    eq(SC.said(c, "low"), 2)
    eq(SC.said(c, "shown for ammo"), 1, "the state line only once")
    c:assertClean()
end)

test("count: nothing in the ammo slot shows no picture, 0, red; other ammo shows its own picture", function()
    local c, PE, Count = SC.new({ setup = function(c) c.world.ammo = nil end })
    local look = SC.look(c, Count)
    eq(look.shown, true)
    eq(look.text, "0", "the game's count of 1 for an empty slot is not shown")
    eq(look.picture, false, "a picture")
    eq(look.colour, SC.RED)
    eq(look.edges[1], SC.RED)
    eq(SC.said(c, "low"), 1)
    eq(#c:callsTo("GetInventoryItemCount"), 0, "the count is not asked for an empty slot")
    -- Bullets go in.
    SC.ammo(c, 400, 132384)
    look = SC.look(c, Count)
    eq({ look.text, look.picture, look.colour }, { "400", 132384, SC.WHITE })
    -- And out again.
    SC.ammo(c, nil)
    look = SC.look(c, Count)
    eq({ look.text, look.picture, look.colour }, { "0", false, SC.RED })
    eq(SC.said(c, "low"), 2)
    c:assertClean()
end)

test("count: a hidden number shows ? in white, is never compared, and is said once", function()
    local c, PE, Count = SC.new()
    c.world.unitAnswerHidden.GetInventoryItemCount = true
    for _, n in ipairs({ 150, 100, 3000 }) do
        SC.ammo(c, n)
        local look = SC.look(c, Count)
        eq(look.text, "?", n .. " hidden")
        eq(look.colour, SC.WHITE, n .. " hidden: the number")
        eq(look.edges[1], SC.BLACK, n .. " hidden: the edge")
        eq(look.picture, SC.ARROW)
    end
    eq(SC.said(c, "the number is hidden"), 1)
    eq(SC.said(c, "low"), 0, "a hidden number is never called low")
    local r = SC.place(c, Count.view.box.frame)
    SC.near(r[3] - r[1], 38, "the width for one character")
    -- Plain again.
    c.world.unitAnswerHidden.GetInventoryItemCount = nil
    SC.ammo(c, 150)
    eq({ SC.look(c, Count).text, SC.look(c, Count).colour }, { "150", SC.RED })
    -- A hidden picture goes to the game as it came.
    c.world.unitAnswerHidden.GetInventoryItemTexture = true
    SC.ammo(c, 500)
    local shown = c._state(Count.view.box.icon).texture
    check(c.world.secrets[shown], "the hidden picture did not go in as it came")
    eq(SC.look(c, Count).text, "500")
    c:assertClean()
end)

test("count: a call the game refuses, or an ammo slot that cannot be read, raises nothing", function()
    local c, PE, Count = SC.new({ setup = function(c) c.world.unitCallFails.GetInventoryItemCount = true end })
    eq(SC.look(c, Count).text, "?")
    eq(SC.said(c, "GetInventoryItemCount failed: GetInventoryItemCount failed"), 1)
    c:assertClean()
    for _, how in ipairs({ "nothing", "hidden", "raises" }) do
        local d, PEd, CountD = SC.new({ setup = function(c)
            if how == "nothing" then c.world.ammoSlot = nil
            elseif how == "hidden" then c.world.unitAnswerHidden.GetInventorySlotInfo = true
            else c.world.unitCallFails.GetInventorySlotInfo = true end
        end })
        eq(CountD.view.box.frame:IsShown(), false, how .. ": the box")
        eq(SC.said(d, "the ammo slot could not be read"), 1, how)
        eq(#d:callsTo("GetInventoryItemCount"), 0, how)
        d:fire("BAG_UPDATE_DELAYED")
        eq(SC.said(d, "the ammo slot could not be read"), 1, how .. ": said once")
        d:assertClean()
    end
end)

---------------------------------------------------------------------------
-- Soul shards
---------------------------------------------------------------------------

test("count: a warlock sees the soul shards; none left is red with the picture dimmed", function()
    local c, PE, Count = SC.warlock(3)
    eq({ Count.Status() }, { true, "shards", true })
    local look = SC.look(c, Count)
    eq({ look.shown, look.text, look.picture, look.alpha }, { true, "3", SC.SHARD_ICON, 1 })
    eq(look.colour, SC.WHITE)
    eq(look.edges[1], SC.BLACK)
    eq(SC.lines(c), { "shown for shards" })
    eq(SC.events(c), SC.EVENTS)
    eq(#c:callsTo("UnitUsesAmmo"), 0, "a warlock is not asked about ammo")
    -- One left is not low.
    SC.shards(c, 1)
    look = SC.look(c, Count)
    eq({ look.text, look.colour, look.alpha }, { "1", SC.WHITE, 1 })
    eq(SC.said(c, "low"), 0)
    -- None: red, the picture at 55%.
    SC.shards(c, 0)
    look = SC.look(c, Count)
    eq(look.shown, true)
    eq({ look.text, look.colour, look.divider, look.picture, look.alpha }, { "0", SC.RED, SC.RED, SC.SHARD_ICON, 0.55 })
    for i = 1, 4 do eq(look.edges[i], SC.RED, "edge " .. i) end
    eq(SC.said(c, "low"), 1)
    c:fire("BAG_UPDATE_DELAYED")
    eq(SC.said(c, "low"), 1)
    -- A new shard: plain again.
    SC.shards(c, 12)
    look = SC.look(c, Count)
    eq({ look.text, look.colour, look.edges[1], look.alpha }, { "12", SC.WHITE, SC.BLACK, 1 })
    local r = SC.place(c, Count.view.box.frame)
    SC.near(r[3] - r[1], 47, "two digits")
    c:assertClean()
end)

test("count: no soul shard item on this client hides the box and says so once", function()
    local c, PE, Count = SC.warlock(nil)
    check(Count.view.box ~= nil, "the box is made")
    eq(Count.view.box.frame:IsShown(), false)
    eq(SC.lines(c), { "no soul shard item found", "hidden" })
    c:fire("BAG_UPDATE_DELAYED")
    c:fire("PLAYER_ENTERING_WORLD")
    eq(SC.said(c, "no soul shard item found"), 1)
    eq({ Count.Status() }, { true, "shards", false })
    -- The item is there after all (its data came later): shown.
    SC.shards(c, 2)
    eq({ SC.look(c, Count).shown, SC.look(c, Count).text }, { true, "2" })
    c:assertClean()
end)

test("count: hidden or refused shard answers show ? in white and raise nothing", function()
    local c, PE, Count = SC.warlock(0, function(c) c.world.unitAnswerHidden.GetItemCount = true end)
    local look = SC.look(c, Count)
    eq({ look.shown, look.text, look.colour, look.alpha }, { true, "?", SC.WHITE, 1 })
    eq(look.edges[1], SC.BLACK)
    eq(SC.said(c, "the number is hidden"), 1)
    eq(SC.said(c, "low"), 0)
    c:assertClean()
    local d, PEd, CountD = SC.warlock(4, function(c) c.world.unitCallFails.GetItemCount = true end)
    eq({ SC.look(d, CountD).shown, SC.look(d, CountD).text }, { true, "?" })
    d:assertClean()
    -- Both refused: nothing to show.
    local e, PEe, CountE = SC.warlock(4, function(c)
        c.world.unitCallFails.GetItemCount = true
        c.world.unitCallFails.GetItemIconByID = true
    end)
    eq(CountE.view.box.frame:IsShown(), false)
    e:assertClean()
end)

---------------------------------------------------------------------------
-- The row, the bars, fights
---------------------------------------------------------------------------

test("count: the row counts at once both ways, and the events are held only while it is On", function()
    local c, PE, Count = SC.new({ on = false })
    SC.set(PE, true)
    eq(SC.look(c, Count).shown, true)
    eq(SC.events(c), SC.EVENTS)
    local made = #SC.frames(c)
    SC.set(PE, false)
    eq(Count.view.box.frame:IsShown(), false)
    eq(SC.events(c), {}, "events with the row Off")
    local asked = #c:callsTo("GetInventoryItemCount")
    SC.ammo(c, 20)
    c:fire("BAG_UPDATE_DELAYED")
    eq(#c:callsTo("GetInventoryItemCount"), asked, "read with the row Off")
    -- On again: the same frames, read afresh.
    SC.set(PE, true)
    eq(#SC.frames(c), made, "no second box")
    eq({ SC.look(c, Count).shown, SC.look(c, Count).text, SC.look(c, Count).colour }, { true, "20", SC.RED })
    eq(SC.events(c), SC.EVENTS)
    eq(SC.lines(c), { "shown for ammo", "off: switched Off", "shown for ammo", "low" })
    c:assertClean()
end)

test("count: the row's own change in the settings does the same", function()
    local c, PE, Count = SC.new({ on = false })
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.key == "ammoCount" then row = o end end
    check(row ~= nil, "no row ammoCount")
    eq(row.label, "Ammo and shard count")
    eq({ row.experimental, row.guide }, { true, false })
    check(type(row.help) == "string" and #row.help > 0, "no help text")
    mod.opts.ammoCount, PE.db.options.ctrlLayout.ammoCount = 1, 1
    row.OnChange()
    eq(SC.look(c, Count).shown, true)
    mod.opts.ammoCount, PE.db.options.ctrlLayout.ammoCount = 0, 0
    row.OnChange()
    eq(Count.view.box.frame:IsShown(), false)
    -- With Slim bars Off the row says why it does nothing.
    eq(row.value(mod), nil, "Slim bars On")
    mod.opts.slim = 0
    eq(row.value(mod), "Needs Slim bars")
    c:assertClean()
end)

test("count: it stops with the slim bars and starts with them again", function()
    local c, PE, Count, Slim = SC.new()
    Slim:Stop()
    eq(Count.view.box.frame:IsVisible(), false)
    eq(SC.events(c), {}, "events while the bars are stopped")
    eq(SC.said(c, "off: the bars stopped"), 1)
    c:fire("BAG_UPDATE_DELAYED")
    check(Slim:Start() == true, "second start")
    eq(SC.look(c, Count).shown, true)
    eq(Count.view.box.frame:IsVisible(), true)
    eq(SC.events(c), SC.EVENTS)
    -- Never started: the option On alone makes nothing.
    local d, PEd, CountD = SC.new({ start = false })
    CountD.Sync()
    eq(#SC.frames(d), 0)
    eq(#d:callsTo("UnitUsesAmmo"), 0)
    c:assertClean()
    d:assertClean()
end)

test("count: in a fight it is read, shown, hidden and switched like out of one, and nothing is refused", function()
    local c, PE, Count = SC.new()
    c:enterCombat()
    SC.ammo(c, 120)
    eq({ SC.look(c, Count).text, SC.look(c, Count).colour }, { "120", SC.RED })
    SC.set(PE, false)
    eq(Count.view.box.frame:IsShown(), false)
    SC.set(PE, true)
    eq(SC.look(c, Count).shown, true)
    eq(c.blocked, {}, "a protected call in a fight")
    c:leaveCombat()
    -- Switched On for the first time in a fight: made there too (a plain frame of ours).
    local d, PEd, CountD = SC.new({ on = false })
    d:enterCombat()
    SC.set(PEd, true)
    eq(SC.look(d, CountD).shown, true)
    eq(d.blocked, {})
    d:leaveCombat()
    c:assertClean()
    d:assertClean()
end)

test("count: no timer and no OnUpdate, whatever happens", function()
    local c, PE, Count, Slim = SC.new()
    local timers = c.stats.addonTimers
    for n = 300, 150, -10 do SC.ammo(c, n) end
    SC.set(PE, false)
    SC.set(PE, true)
    Slim:Stop()
    check(Slim:Start() == true, "second start")
    c:advance(5)
    for _, rec in ipairs(SC.frames(c)) do eq(rec.scripts.OnUpdate, nil, "an OnUpdate") end
    for _, t in ipairs(c.timers or {}) do check(t.addonFile ~= "SlimCount.lua", "a timer of SlimCount.lua") end
    eq(c.stats.addonTimers, timers, "timers made while the count worked")
    c:assertClean()
end)

test("count: only what changed is written, and an event of another unit is not heard", function()
    local c, PE, Count = SC.new()
    local asked = #c:callsTo("GetInventoryItemCount")
    c:fire("UNIT_INVENTORY_CHANGED", "target")
    c:fire("UNIT_INVENTORY_CHANGED", "party1")
    eq(#c:callsTo("GetInventoryItemCount"), asked, "read for another unit's inventory")
    c:fire("UNIT_INVENTORY_CHANGED", "player")
    eq(#c:callsTo("GetInventoryItemCount"), asked + 1)
    c:fire("PLAYER_ENTERING_WORLD")
    eq(#c:callsTo("GetInventoryItemCount"), asked + 2)
    eq(SC.look(c, Count).text, "1500")
    eq(SC.lines(c), { "shown for ammo" }, "no line without news")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------

test("count plan: the rectangle is there only with the row On, 2 under your bar's left end, 74 by 22", function()
    local c, PE = T.new({})
    local Plan = PE.LayoutPlan
    eq(Plan.DEFAULTS.ammoCount, 0)
    eq(Plan.SlimRects()["count"], nil, "row Off")
    eq(Plan.Rects({ slim = 1 })["count"], nil, "row Off, Plan.Rects")
    eq(Plan.Rects({ slim = 1, ammoCount = 0 })["count"], nil)
    eq(Plan.Rects({ slim = 0, ammoCount = 1 })["count"], nil, "Slim bars Off")
    eq(Plan.OPTIONAL_SLIM["count"], true)
    eq({ Plan.CountOn(), Plan.CountOn({ ammoCount = 1 }), Plan.CountOn({ ammoCount = 0 }), Plan.CountOn({}) }, { false, true, false, false })
    local r = Plan.Rects({ slim = 1, ammoCount = 1 })
    local bar = r["player bar"]
    eq(r["count"], { bar[1], bar[2] - 2 - 22, bar[1] + 74, bar[2] - 2 })
    eq(r["count"], { -516, 101, -442, 123 }, "at the built size")
    -- The saved option counts when no options are handed over.
    PE.db.options.ctrlLayout.ammoCount = 1
    eq(Plan.CountOn(), true)
    eq(Plan.SlimRects()["count"], { -516, 101, -442, 123 })
    eq(Plan.SlimRects({ ammoCount = 0 })["count"], nil, "the options handed over win")
    -- With the row Off every rectangle is what it was.
    local off, on = Plan.Rects({ slim = 1, ammoCount = 0 }), Plan.Rects({ slim = 1, ammoCount = 1 })
    on["count"] = nil
    eq(on, off, "the other rectangles")
    c:assertClean()
end)

test("count plan: it moves with Slim bars, you and pet in Arrange", function()
    local c, PE = T.new({})
    local Plan = PE.LayoutPlan
    local moves = false
    for _, name in ipairs(Plan.ARRANGE_BY["player bar"].rects) do if name == "count" then moves = true end end
    check(moves, "count is not listed with the player bar")
    for _, name in ipairs(Plan.ARRANGE_BY["target bar"].rects) do check(name ~= "count", "count is listed with the target bar") end
    local base = Plan.Rects({ slim = 1, ammoCount = 1, arrange = 1, offsets = {}, charOffsets = {} })
    local moved = Plan.Rects({ slim = 1, ammoCount = 1, arrange = 1, offsets = {}, charOffsets = { ["player bar"] = { x = -20, y = 10 } } })
    for i, d in ipairs({ -20, 10, -20, 10 }) do
        SC.near(moved["count"][i] - base["count"][i], d, "count " .. i)
        SC.near(moved["player bar"][i] - base["player bar"][i], d, "player bar " .. i)
    end
    -- A move of the target bar alone leaves it.
    local other = Plan.Rects({ slim = 1, ammoCount = 1, arrange = 1, offsets = {}, charOffsets = { ["target bar"] = { x = 20, y = 10 } } })
    eq(other["count"], base["count"])
    c:assertClean()
end)

-- UI scale 100%, 110% and 120% (the real screen: Plan.SetScreen), every Spell panel size, both
-- map looks, the game's timers placed or not and on either side, in a party and alone, the
-- Controls reminder shown: the count overlaps nothing and stays on the screen. By name: the
-- teammate boxes, the buff timer bars and the pet's row.
test("count plan: at 100%, 110% and 120% it is clear of every piece and on the screen", function()
    local cases = 0
    for _, timers in ipairs({ 1, 0 }) do
        local c, PE = T.new({ saved = SC.saved({ b22Timers = timers, b25Party = 1 }) })
        local Plan = PE.LayoutPlan
        for _, screen in ipairs(SC.SCREENS) do
            Plan.SetScreen(screen[1], screen[2])
            for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
                for _, look in ipairs({ 0, 1 }) do
                    for _, side in ipairs({ 0, 1 }) do
                        for _, group in ipairs({ "party", "none" }) do
                            local what = "screen " .. screen[1] .. ", timers " .. timers .. ", panels " .. size .. "%, look " .. look
                                .. ", side " .. side .. ", " .. group
                            local o = { slim = 1, arrange = 0, panelSize = size, mapLook = look, b22BarsSide = side, group = group,
                                hints = 1, ammoCount = 1, petBuffs = 1 }
                            local r = Plan.Rects(o)
                            local q = r["count"]
                            check(q ~= nil, what .. ": no count")
                            for _, ov in ipairs(Plan.Overlaps(r)) do
                                check(ov.a ~= "count" and ov.b ~= "count", what .. ": " .. ov.a .. " overlaps " .. ov.b
                                    .. " (" .. ov.w .. " by " .. ov.h .. ")")
                            end
                            for _, line in ipairs(Plan.Fit(o)) do
                                check(not line:find("count", 1, true), what .. ": " .. line)
                            end
                            check(q[1] >= -screen[1] / 2 and q[3] <= screen[1] / 2 and q[2] >= 0 and q[4] <= screen[2], what .. ": off the screen")
                            -- By name, where they are there.
                            local named = { "pet bar", "pet buffs", "player bar" }
                            if group == "party" then
                                for i = 1, 4 do named[#named + 1] = "teammate " .. i end
                            end
                            if timers == 1 then named[#named + 1] = "buff timer bars" end
                            for _, name in ipairs(named) do
                                check(r[name] ~= nil, what .. ": no " .. name)
                                check(not SC.overlap(q, r[name]), what .. ": the count overlaps " .. name)
                            end
                            cases = cases + 1
                        end
                    end
                end
            end
        end
        Plan.SetScreen()
        c:assertClean()
    end
    eq(cases, 2 * 3 * 5 * 2 * 2 * 2)
end)

test("count plan: the druid's mana strip has the same room and is no overlap; every other pair still is", function()
    local c, PE = T.new({})
    local Plan = PE.LayoutPlan
    local r = Plan.Rects({ slim = 1, ammoCount = 1 })
    check(SC.overlap(r["count"], r["druid mana"]), "the two no longer share their room: remove the exception")
    for _, ov in ipairs(Plan.Overlaps(r)) do
        check(not (ov.a == "count" or ov.b == "count"), ov.a .. " + " .. ov.b)
    end
    -- The exception is that pair only.
    local pairs2 = Plan.Overlaps({ count = { 0, 0, 10, 10 }, ["druid mana"] = { 0, 0, 10, 10 }, ["pet bar"] = { 5, 5, 20, 20 } })
    local names = {}
    for i, ov in ipairs(pairs2) do names[i] = ov.a .. " + " .. ov.b end
    eq(names, { "count + pet bar", "druid mana + pet bar" })
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
