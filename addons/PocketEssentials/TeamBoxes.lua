local ADDON_NAME, PE = ...

-- Your four teammates (0.25.0, row b25Party; spec docs/superpowers/specs/2026-12-03-0.25.0-layout.md,
-- item 1): in a party, not a raid, four plain boxes in the lower left corner, one per teammate
-- (party1 to party4, never you), each with the name, the health as a fill with its percent, and
-- a thin strip in the power's colour; grey with "Dead" or "Offline" when that is so.
--
--   PE.TeamBoxes.Start()   called by SlimBars.lua at the end of its start: with the row On the
--                          boxes are made (once), placed, and follow the game's events.
--   PE.TeamBoxes.Stop()    called by SlimBars.lua when the bars stop: every event dropped, the
--                          boxes hidden.
--   PE.TeamBoxes.Shown()   how many boxes show now.
--   PE.TeamBoxes.Place()   each box to its spot again (an Arrange step, Arrange.lua).
--   PE.TeamBoxes.Broken()  true once the boxes turned themselves off after errors, or could not be
--                          made, until a reload: SlimBars.lua then gives the game's party frames back.
--   PE.TeamBoxes.Rect()    the union of the boxes that show, in UIParent's units from the screen's
--                          bottom left (left, bottom, width, height), or nil when none shows: where
--                          SlimBars.lua lays the game's party frames' tap guard.
--   PE.TeamBoxes.Active()  (0.32.0) whether the boxes run; Group(): "party", "raid" or nil then.
--   PE.TeamBoxes.Spot(i)   (0.32.0) box i's spot from the plan: left, bottom, width, height, level.
--   PE.TeamBoxes.Frame(i)  (0.32.0) box i's own frame, while the boxes run.
--   PE.TeamBoxes.DispelRedrawn(i)  (0.35.0) TeamDispel.lua says box i's sign changed (counted for the
--                          target log line only, and only while that line is being traced).
--   PE.TeamBoxes.TimerIconsOnBoxes()  (0.35.0) how far the game's small timer icons lie over the
--                          boxes out of a fight (width, height), or nil (the self-check asks).
--   PE.TeamBoxes.Crowded()  (0.35.0) the pieces of ours a lifted box still lies on (the self-check asks).
--
-- It is part of Controller layout (error key "ctrlLayout"; debug lines under "party") and runs
-- only while Slim bars run: SlimBars.lua starts and stops it, and the game's own party frames are
-- made invisible and guarded there (its GAME list) while the row is On. Nothing is made, held or
-- called while the row is Off; the row counts at once both ways (Batch.Listen below).
--
-- Display only: plain frames of ours on UIParent, never a secure template, no click handler. Over
-- each box lies one plain frame of ours that takes the mouse and does nothing with it (its tap
-- guard, as the slim bars' guards), so a tap on a box itself never targets anyone. 0.32.0: with
-- the option "Tap a teammate to target" On, TeamTaps.lua lays the game's own unit buttons over
-- the boxes, on UIParent; no box carries one or is anchored to one, so the boxes stay plain.
--
-- Each box's spot is Plan.B25.team (ControllerLayout.lua) plus its own Arrange offset
-- ("teammate 1" to "teammate 4", live pieces saved per character), read through Plan.Moved, the
-- way Plan.Rects lists them; every size is a field of Plan.B25.
--
-- Values the game hides in a fight go straight into the widget calls that take them (SetValue,
-- SetMinMaxValues, SetText, SetFormattedText) and are never compared, added or joined here. A
-- hidden dead or offline answer changes nothing: the box keeps its last plain state.
--
-- Where the facts come from (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; DOC/ = Blizzard_APIDocumentationGenerated/):
--   * UnitExists, UnitHealth, UnitHealthMax, UnitPower, UnitPowerMax, UnitPowerType, UnitName:
--     as SlimBars.lua reads them (its header gives the lines). The health and the power's colour
--     come from SlimBars.lua (Slim.HealthOf, Slim.PowerColour).
--   * UnitIsDeadOrGhost (DOC/UnitDocumentation.lua:1931) and UnitIsConnected (:1855): plain
--     answers by the documentation; checked anyway.
--   * UnitHealthPercent (DOC/UnitDocumentation.lua:1506-1522): the percent of health left, worked
--     out by the game, hidden when the health is; with the curve CurveConstants.ScaleTo100
--     (Blizzard_SharedXMLBase/CurveConstants.lua:9-12) from 0 to 100. Used only while the
--     health is hidden; a plain health is worked out here as the game's own frames do
--     (math.ceil of 100 times health over its most, U/Shared/CompactUnitFrame.lua:1111-1113).
--   * FontString:SetFormattedText takes a hidden value from an addon
--     (DOC/SimpleFontStringAPIDocumentation.lua:539-548, "AllowedWhenTainted").
--   * IsInGroup and IsInRaid: the game's own test for its party frames is "in a group and not in
--     a raid" (Blizzard_UnitFrame/Shared/GroupFrameVisibility.lua:5-7).
--   * Events: GROUP_ROSTER_UPDATE (DOC/PartyInfoDocumentation.lua:680), UNIT_CONNECTION
--     (DOC/UnitDocumentation.lua:4185), and UNIT_HEALTH, UNIT_MAXHEALTH, UNIT_POWER_UPDATE,
--     UNIT_MAXPOWER, UNIT_DISPLAYPOWER, UNIT_NAME_UPDATE as SlimBars.lua lists them. The unit
--     events are held for party1 to party4 only: RegisterUnitEvent takes any number of units
--     (DOC/SimpleFrameAPIDocumentation.lua:1064-1078).

local type, ipairs, pcall, tostring, unpack = type, ipairs, pcall, tostring, unpack
local ceil = math.ceil

local Team = {}
PE.TeamBoxes = Team

local KEY = "ctrlLayout" -- the error key: the boxes are part of Controller layout
local LOG = "party"      -- the debug lines' key
local ROW = "b25Party"
local ERROR_LIMIT = 3     -- errors in a session before the boxes turn themselves off
local GROUND_ALPHA = 0.6  -- the dark see-through ground of a box, as the slim bars'
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

local UNITS = { "party1", "party2", "party3", "party4" }
local INDEX = { party1 = 1, party2 = 2, party3 = 3, party4 = 4 }
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_CONNECTION", "UNIT_NAME_UPDATE" }
local GREEN = { 0.10, 0.65, 0.20 } -- the slim bars' friend colour
local GREY = { 0.50, 0.50, 0.50 }  -- dead or offline
local GOLD = { 1.0, 0.82, 0.0 }    -- 0.35.0: the outline of the teammate you target
local EDGE_W = 2
local TARGET_EVENT = "PLAYER_TARGET_CHANGED"
local TRACE_WAIT = 0.5   -- how long the changes are counted after a target change
local TRACE_GAP = 1      -- at most one such log line in this many seconds
local WORD = { dead = "Dead", offline = "Offline" }

local started = false -- between Start and Stop: the slim bars run
local active = false  -- started with the row On: the boxes follow the game
local built = false
local broken = false  -- turned off after errors, or could not be made, until a reload
local errors = 0
local said            -- the last group line said (so each is said once per change)
local logged = {}     -- [text] = true: that line is in the debug log this session
local holder, listener
local lastGroup       -- 0.32.0: the last group read while the boxes run: "party", "raid" or nil (Team.Group)
local placedW         -- 0.32.0 (§1): the width the boxes were last placed at (said when it changes)
local targetHeld = false  -- 0.35.0: PLAYER_TARGET_CHANGED is registered (boxes On, in a party)
local edgeSaid = false    -- 0.35.0: the refused target edge was said in this fight
local trace               -- 0.35.0: the log line being traced after a target change onto a teammate
local lastLine            -- 0.35.0: when that line was last written (at most one a second)
local boxes = {}      -- [i] = { unit, frame, guard, health, power, name, value, shown, state, colour, powerColour }
local lift = 0        -- 0.35.0 (1.5): how much higher the boxes stand now (Plan.TeamLift as last applied, out of a fight)

-- Read only, for the offline tests and for looking around in /dump.
Team.view = { boxes = boxes }

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function PlainNumber(v)
    return not IsSecret(v) and type(v) == "number"
end

-- True for a plain nil (a hidden value is never compared, not even with nil).
local function Nothing(v)
    return not IsSecret(v) and v == nil
end

local function Note(text)
    if PE.debugOn then PE:Debug(LOG, text) end
end

-- key: what makes the line the same one again (default: the text), so a line that carries a
-- reason is said once per kind, not once per reason.
local function Once(text, key)
    key = key or text
    if logged[key] then return end
    logged[key] = true
    Note(text)
end

local function RowOn()
    local batch = PE.Batch
    return type(batch) == "table" and type(batch.On) == "function" and batch.On(ROW) == true
end

-- 0.35.0: one change of a box's range fade, counted for the target log line while it is traced.
local function CountRange()
    if trace then trace.range = trace.range + 1 end
end

local function Plan() return PE.LayoutPlan end
local function Slim() return PE.SlimBars end

local function Answer(what, ok, ...)
    if ok then return true, ... end
    Once(what .. " failed: " .. tostring((...)))
    return false
end

-- One of the game's functions: true and its answers, or false (said once: missing, or what it raised).
local function Call(what, fn, ...)
    if type(fn) ~= "function" then
        Once(what .. " is missing on this client")
        return false
    end
    return Answer(what, pcall(fn, ...))
end

-- One widget call on a region of ours; its arguments may be hidden values, passed on as they came.
local function Widget(what, region, method, ...)
    local fn = region[method]
    if type(fn) ~= "function" then
        Once(what .. " is missing on this client")
        return false
    end
    local ok, err = pcall(fn, region, ...)
    if not ok then Once(what .. " failed: " .. tostring(err)) end
    return ok
end

---------------------------------------------------------------------------
-- Errors: every handler runs through PE:Wrap; the third error turns the boxes off
---------------------------------------------------------------------------

local StopNow -- below

-- 0.32.0 (§2, §3): the two files that sit on the boxes (TeamTaps.lua: tap a teammate to target;
-- TeamDispel.lua: the dispel sign) follow them. Each one's Sync is looked up when called (both
-- load after this file) and run through PE:Safe, at the end of a start, a stop, a placing and a
-- group change. A file that is not there, or whose switch is Off, does nothing.
-- 0.32.1: `why` is "group" at a group change (another teammate may stand behind the same unit
-- now, which the dispel sign has to hear), nothing otherwise.
local function SyncOthers(why)
    for _, name in ipairs({ "TeamTaps", "TeamDispel" }) do
        local other = PE[name]
        local fn = type(other) == "table" and other["Sync"] or nil
        if type(fn) == "function" then PE:Safe(KEY, fn, why) end
    end
end

-- Broken: the guard over the boxes goes at once (our own frame), and the game's party frames get
-- their see-through back (SlimBars.lua, out of a fight; in a fight when it ends).
local function GiveBack()
    local slim = PE.SlimBars
    if type(slim) ~= "table" then return end
    if type(slim["PartyGuard"]) == "function" then PE:Safe(KEY, slim["PartyGuard"]) end
    if type(slim["PartyFrames"]) == "function" then PE:Safe(KEY, slim["PartyFrames"]) end
end

local function Failed()
    errors = errors + 1
    if errors < ERROR_LIMIT or broken then return end
    broken = true
    Note("turned off after " .. errors .. " errors; the game's party frames come back")
    pcall(StopNow, "an error")
    GiveBack()
end

local function Guard(fn)
    local inner = PE:Wrap(KEY, function(...)
        fn(...)
        return true
    end)
    return function(...)
        if inner(...) ~= true then Failed() end
    end
end

---------------------------------------------------------------------------
-- Building (once)
---------------------------------------------------------------------------

local EDGE_ABOVE = 6 -- frame levels of the target edge above its box: over TeamDispel.lua's (5)

local function Text(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(fs.SetFont, fs, file, size, "OUTLINE")
    fs:SetWordWrap(false)
    return fs
end

-- 0.35.0 (row teamHealth "Teammate health"): 0 (the default, also when nothing is saved) stands the
-- health fill upright, so lost health empties from the top; 1 (Sideways) is the 0.34.0 fill that
-- empties toward the left, under the name row.
local function Upright()
    local db = PE.db
    local o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    return not (type(o) == "table" and o.teamHealth == 1)
end

-- The health fill's height: the box inside its two borders and above the power strip (plus its
-- 1 gap); Sideways also leaves the name row above it.
local function HealthHeight(T, upright, boxH)
    local h = (boxH or T.h) - 2 - T.power - 1
    if not upright then h = h - T.name end
    return h
end

local function Fill(parent, w, up, h, colour)
    local sb = CreateFrame("StatusBar", nil, parent)
    sb:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 1, up)
    sb:SetSize(w - 2, h)
    sb:SetStatusBarTexture(BAR_TEXTURE)
    sb:SetStatusBarColor(colour[1], colour[2], colour[3])
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    return sb
end

-- One box: a dark ground with a black line 1 wide around it; at the bottom the power strip, over
-- it the health fill with the percent, at the top the name, cut to the box. Its guard lies over it.
local function MakeBox(i, T, size)
    local f = CreateFrame("Frame", nil, holder)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(holder:GetFrameLevel() + 1)
    f:SetSize(T.w, T.h)
    local ground = f:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(f)
    ground:SetColorTexture(0, 0, 0, GROUND_ALPHA)
    for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT", T.w, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", T.w, 1 },
        { "TOPLEFT", "BOTTOMLEFT", 1, T.h }, { "TOPRIGHT", "BOTTOMRIGHT", 1, T.h } }) do
        local line = f:CreateTexture(nil, "BORDER")
        line:SetColorTexture(0, 0, 0, 1)
        line:SetPoint(edge[1], f, edge[1], 0, 0)
        line:SetPoint(edge[2], f, edge[2], 0, 0)
        if edge[3] == 1 then line:SetWidth(1) else line:SetHeight(1) end
    end
    local b = { unit = UNITS[i], frame = f, colour = GREEN, powerColour = nil, w = T.w }
    b.power = Fill(f, T.w, 1, T.power, GREEN)
    local upright = Upright()
    b.upright = upright
    b.health = Fill(f, T.w, 1 + T.power + 1, HealthHeight(T, upright), GREEN)
    Widget("StatusBar:SetOrientation (a teammate's health)", b.health, "SetOrientation", upright and "VERTICAL" or "HORIZONTAL")
    b.value = Text(b.health, size)
    b.value:SetPoint("CENTER", b.health, "CENTER", 0, 0)
    -- 0.35.0: the name lies on a frame over the health fill (and its percent), so it is drawn in
    -- front of the fill in both rows.
    b.top = CreateFrame("Frame", nil, f)
    b.top:SetAllPoints(f)
    b.top:SetFrameLevel(b.health:GetFrameLevel() + 1)
    b.name = Text(b.top, size)
    b.name:SetPoint("TOPLEFT", f, "TOPLEFT", T.pad, -(T.name - size) / 2)
    b.name:SetWidth(T.w - 2 * T.pad)
    b.nameW = T.w - 2 * T.pad
    b.name:SetJustifyH("LEFT")
    -- The tap guard: takes a tap and does nothing with it (no click handler, no template).
    local guard = CreateFrame("Frame", nil, f)
    guard:SetAllPoints(f)
    guard:EnableMouse(true)
    b.guard = guard
    -- 0.35.0: the gold outline of the teammate you target: four 2 wide edges on a frame over the
    -- fill, the name and the dispel sign (TeamDispel.lua lays its frame 5 levels up), taking no
    -- mouse input and with no animation. Made see-through; CheckTarget makes it solid.
    local edge = CreateFrame("Frame", nil, f)
    edge:SetAllPoints(f)
    edge:SetFrameLevel(f:GetFrameLevel() + EDGE_ABOVE)
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = edge:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
        t:SetPoint(e[1], edge, e[1], 0, 0)
        t:SetPoint(e[2], edge, e[2], 0, 0)
        if e[3] then t:SetHeight(EDGE_W) else t:SetWidth(EDGE_W) end
    end
    edge:SetAlpha(0)
    b.targetEdge = edge
    f:Hide()
    return b
end

local function Build()
    local plan = Plan()
    local T, size = plan.B25.team, plan.B25.text.small -- the boxes are new: 16 whatever Text at 16 says
    holder = CreateFrame("Frame", nil, UIParent)
    holder:SetAllPoints(UIParent)
    holder:SetFrameStrata("MEDIUM")
    holder:Hide()
    for i = 1, #UNITS do boxes[i] = MakeBox(i, T, size) end
    listener = CreateFrame("Frame")
end

-- 0.32.0 (§1): how wide a box is now (Plan.TeamWidth: the room before the outer left spell panel on
-- the real screen), and how far the name stands in from each side (2 under 60 wide).
local NARROW, NARROW_PAD = 60, 2
local function Width(plan, T)
    local fn = plan["TeamWidth"]
    local w = type(fn) == "function" and fn() or nil
    if type(w) ~= "number" or w ~= w or w < 1 then w = T.w end
    return w, (w < NARROW) and NARROW_PAD or T.pad
end

local UpdateName -- below

-- One box at width w: the frame, the two fills and the name's room (the lines follow the frame).
-- 0.35.0: also when the row "Teammate health" changed (the fill's direction and height).
-- 0.35.0 (1.5, review): h, the box's height (T.h, or less while lifted under a piece: Heights).
local function Fit(b, T, w, pad, size, h)
    local upright = Upright()
    if b.w == w and b.upright == upright and b.h == h then return end
    local widthChanged = b.w ~= w
    b.w = w
    b.h = h
    b.upright = upright
    b.frame:SetSize(w, h)
    b.power:SetWidth(w - 2)
    b.health:SetWidth(w - 2)
    b.health:SetHeight(HealthHeight(T, upright, h))
    Widget("StatusBar:SetOrientation (a teammate's health)", b.health, "SetOrientation", upright and "VERTICAL" or "HORIZONTAL")
    b.nameW = w - 2 * pad
    -- 0.35.0: a shown name is cut again for its new room.
    if widthChanged and b.shown and UpdateName then PE:Safe(KEY, UpdateName, b) end
    b.name:ClearAllPoints()
    b.name:SetPoint("TOPLEFT", b.frame, "TOPLEFT", pad, -(T.name - size) / 2)
    b.name:SetWidth(w - 2 * pad)
end

-- 0.35.0 (1.5, review): each box's height. T.h, and while the boxes are lifted over a second row
-- of the small timer icons the height the plan gives the box there (Plan.Rects, Plan.TeamTop): a
-- box that would reach one of our own pieces under the player bar (a druid's mana strip, the ammo
-- and shard count) ends a gap under it. Asked of the plan with this session's options
-- (ControllerLayout's View), only while lifted. crowded: the pieces a box still lies on at its
-- least height ("teammate 3 + count"), for the self-check; said once each in the log.
local heights, crowded = {}, {}
local function Heights(plan, T)
    for i = 1, #UNITS do heights[i] = T.h end
    crowded = {}
    if lift <= 0 then return end
    local layout = PE.ControllerLayout
    local view = type(layout) == "table" and type(layout.View) == "function" and layout:View() or nil
    if type(view) ~= "table" or type(plan.Rects) ~= "function" then return end
    local o = {}
    for k, x in pairs(view) do o[k] = x end
    o.group = "party" -- the boxes' pieces are listed in a party (Plan.TeamShown)
    local r = plan.Rects(o)
    for i = 1, #UNITS do
        local q = r["teammate " .. i]
        if type(q) == "table" then heights[i] = q[4] - q[2] end
    end
    for _, p in ipairs(plan.Overlaps(r)) do
        local a, other = p.a, p.b
        if other:find("^teammate ") then a, other = other, a end
        if a:find("^teammate ") and not other:find("^teammate ") then
            local pair = a .. " + " .. other
            crowded[#crowded + 1] = pair
            Once("lifted over the timer icons, " .. pair .. ": no free room, the box keeps its least height")
        end
    end
end

-- Each box to its spot: from the screen's bottom left, Plan.B25.team, plus its Arrange offset.
-- 0.35.0 (1.5): and the lift over a second row of the game's small timer icons (FollowIcons).
local function Place()
    local plan = Plan()
    local T = plan.B25.team
    local w, pad = Width(plan, T)
    Heights(plan, T)
    for i, b in ipairs(boxes) do
        Fit(b, T, w, pad, plan.B25.text.small, heights[i] or T.h)
        local dx, dy = plan.Moved(nil, "teammate " .. i)
        b.frame:ClearAllPoints()
        b.frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", T.left + (i - 1) * (w + T.gap) + dx, T.bottom + dy + lift)
    end
    if placedW ~= w then
        placedW = w
        Note("boxes " .. w .. " wide")
    end
end

---------------------------------------------------------------------------
-- What a box shows
---------------------------------------------------------------------------

-- "dead", "offline" or false; the box's last state when either answer is hidden (or unreadable).
-- 0.33.1: the second answer is true when both answers were plain and say connected and alive
-- (what the class colour asks too), false otherwise.
local function ReadState(b)
    local okC, connected = Call("UnitIsConnected", UnitIsConnected, b.unit)
    local okD, dead = Call("UnitIsDeadOrGhost", UnitIsDeadOrGhost, b.unit)
    if (okC and IsSecret(connected)) or (okD and IsSecret(dead)) then
        Once("a teammate's dead or offline state is hidden: the box keeps its state")
        return b.state, false
    end
    if not (okC and okD) then return b.state, false end
    if connected == false then return "offline", false end
    if dead == true then return "dead", false end
    return false, connected == true and dead == false
end

-- 0.33.1: live (true or false): ReadState's second answer of a moment ago, so the class colour
-- does not ask the game the same two questions again (Slim.ClassColourLive). nil (the row
-- changed): everything is asked now, as before.
local function Colour(b, live)
    local c = b.state and GREY or GREEN
    -- 0.30.0 (row classColour): a friendly player's class colour, unless the box is grey (dead or
    -- offline). Slim.ClassColourOf says nothing while the row is Off.
    if not b.state then
        local slim = Slim()
        local kept = live ~= nil and type(slim) == "table" and slim["ClassColourLive"] or nil
        local fn = type(slim) == "table" and slim["ClassColourOf"] or nil
        if type(kept) == "function" then
            local ok, class = PE:Safe(KEY, kept, b.unit, live)
            if ok and type(class) == "table" then c = class end
        elseif type(fn) == "function" then
            local ok, class = PE:Safe(KEY, fn, b.unit)
            if ok and type(class) == "table" then c = class end
        end
    end
    if b.colour ~= c then
        b.colour = c
        b.health:SetStatusBarColor(c[1], c[2], c[3])
    end
end

-- The percent while the health is hidden: the game works it out (UnitHealthPercent with the curve
-- that scales it to 100) and the font string takes it as it came. When it cannot, the text is
-- cleared, so no older percent stays behind.
local function HiddenPercent(b)
    local curves = CurveConstants
    local curve = type(curves) == "table" and curves["ScaleTo100"] or nil -- a field of the game's table (CurveConstants.lua:9)
    if curve == nil then
        Once("CurveConstants.ScaleTo100 is missing on this client: no percent while the health is hidden")
        b.value:SetText("")
        return
    end
    local ok, percent = Call("UnitHealthPercent", UnitHealthPercent, b.unit, true, curve)
    if not ok or Nothing(percent) then
        b.value:SetText("")
        return
    end
    local done, err = pcall(b.value.SetFormattedText, b.value, "%.0f%%", percent)
    if not done then
        Once("FontString:SetFormattedText (a percent) failed: " .. tostring(err))
        b.value:SetText("")
    end
end

local function UpdateHealth(b)
    -- Dead or offline: the health is 0, so the bar is filled whole, in grey (Colour), with the word.
    if b.state then
        Widget("StatusBar:SetMinMaxValues (a teammate's grey bar)", b.health, "SetMinMaxValues", 0, 1)
        Widget("StatusBar:SetValue (a teammate's grey bar)", b.health, "SetValue", 1)
        b.value:SetText(WORD[b.state])
        return
    end
    local slim = Slim()
    local most, now = slim["HealthOf"](b.unit)
    if Nothing(most) then return end -- most may be a hidden value: never compared
    Widget("StatusBar:SetMinMaxValues (a teammate's health)", b.health, "SetMinMaxValues", 0, most)
    Widget("StatusBar:SetValue (a teammate's health)", b.health, "SetValue", now)
    if PlainNumber(most) and PlainNumber(now) then
        b.value:SetText((most > 0 and ceil(100 * now / most) or 0) .. "%")
    else
        HiddenPercent(b)
    end
end

-- colour: also read the power's kind (at a start, and when the kind changes).
local function UpdatePower(b, colour)
    if colour then
        local c = Slim()["PowerColour"](b.unit)
        if b.powerColour ~= c then
            b.powerColour = c
            b.power:SetStatusBarColor(c[1], c[2], c[3])
        end
    end
    local okMax, most = Call("UnitPowerMax", UnitPowerMax, b.unit)
    local okNow, now = Call("UnitPower", UnitPower, b.unit)
    if not (okMax and okNow) or Nothing(most) or Nothing(now) then return end
    Widget("StatusBar:SetMinMaxValues (a teammate's power)", b.power, "SetMinMaxValues", 0, most)
    Widget("StatusBar:SetValue (a teammate's power)", b.power, "SetValue", now)
end

-- 0.35.0: the first word of a name (up to the first space), cut to whole letters that fit `width`
-- when measured in the font string `fs`; never with dots. Needs a readable text. The font string
-- is left holding a trial text: the caller sets the result.
Team["CutName"] = function(text, width, fs)
    if type(text) ~= "string" then return text end
    local space = text:find(" ", 1, true)
    local first = space and text:sub(1, space - 1) or text
    if first == "" or type(width) ~= "number" or fs == nil then return first end
    local function fits(s)
        if not pcall(fs.SetText, fs, s) then return true end
        local ok, wide = pcall(fs.GetUnboundedStringWidth, fs)
        if not ok or not PlainNumber(wide) then return true end -- a hidden width is never compared
        return wide <= width
    end
    if fits(first) then return first end
    local ends = {} -- the last byte of each whole letter (UTF-8)
    for at, letter in first:gmatch("()([%z\1-\127\194-\244][\128-\191]*)") do ends[#ends + 1] = at + #letter - 1 end
    local lo, hi = 1, #ends -- the most letters that fit, at least one
    while lo < hi do
        local mid = ceil((lo + hi) / 2)
        if fits(first:sub(1, ends[mid])) then lo = mid else hi = mid - 1 end
    end
    local cut = first:sub(1, ends[lo] or #first)
    while #cut > 1 and cut:sub(-1) == "." do cut = cut:sub(1, -2) end
    return cut
end

-- The last readable cut of a box's name: kept with the unit's GUID while that is readable, else
-- for the unit's token. nil when there is none (or it belongs to another player).
local function KeptCut(b)
    local ok, guid = Call("UnitGUID", UnitGUID, b.unit)
    if ok and not IsSecret(guid) and type(guid) == "string" then
        if b.cutGuid == guid then return b.cutText end
        return nil
    end
    return b.cutText
end

-- The name: the first word, cut to the box. A hidden name (in a fight) cannot be cut: the box keeps
-- the last readable cut, or, with none, takes the name as it came and the font string cuts it.
UpdateName = function(b)
    local ok, name = Call("UnitName", UnitName, b.unit)
    if not ok or Nothing(name) then return end
    if IsSecret(name) then
        local kept = KeptCut(b)
        Widget("FontString:SetText (a teammate's name)", b.name, "SetText", kept or name)
        return
    end
    local cut = Team["CutName"](name, b.nameW, b.name)
    local done, guid = Call("UnitGUID", UnitGUID, b.unit)
    b.cutGuid = (done and not IsSecret(guid) and type(guid) == "string") and guid or nil
    b.cutText = type(cut) == "string" and cut or nil
    Widget("FontString:SetText (a teammate's name)", b.name, "SetText", cut)
end

-- State, colour and health together (a health or connection change may be a death or a return).
local function UpdateLife(b)
    local state, live = ReadState(b)
    b.state = state
    Colour(b, live)
    UpdateHealth(b)
end

---------------------------------------------------------------------------
-- 0.28.0 (spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 5, row rangeFade "Fade
-- teammates out of range"): a box of a teammate out of range is drawn at alpha 0.5, as the game's
-- own party frames do. UNIT_IN_RANGE_UPDATE is held only while the row is On. A hidden answer goes
-- to SetAlphaFromBoolean as it came and is never compared.
---------------------------------------------------------------------------

local FAR_ALPHA = 0.5
local RANGE_EVENT = "UNIT_IN_RANGE_UPDATE"
local rangeHeld = false -- the event is registered

local function RangeRowOn()
    local db = PE.db
    local o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    return type(o) == "table" and o.rangeFade == 1
end

-- One box's alpha from the game's answer. Plain answers: out of range (and checked) is 0.5, else 1;
-- said once per change. A hidden answer: the game picks (SetAlphaFromBoolean).
local function CheckRange(b)
    if not (active and RangeRowOn()) then return end
    local ok, inRange, checked = Call("UnitInRange", UnitInRange, b.unit)
    if not ok then
        b.far = nil
        Widget("Frame:SetAlpha (a teammate's box)", b.frame, "SetAlpha", 1)
        return
    end
    -- A hidden in-range answer with a plain "not checked" (the game cannot range-check this
    -- teammate): never faded, the same as with plain answers.
    if IsSecret(inRange) and not IsSecret(checked) and checked ~= true then
        b.far = nil
        Widget("Frame:SetAlpha (a teammate's box)", b.frame, "SetAlpha", 1)
        return
    end
    if IsSecret(inRange) or IsSecret(checked) then
        Once("range answer hidden: the game fades the box")
        b.far = nil
        CountRange() -- a hidden answer may change the fade: counted as one
        if not Widget("Frame:SetAlphaFromBoolean (a teammate's box)", b.frame, "SetAlphaFromBoolean", inRange, 1, FAR_ALPHA) then
            Widget("Frame:SetAlpha (a teammate's box)", b.frame, "SetAlpha", 1)
        end
        return
    end
    local far = checked == true and inRange == false
    if (b.far == true) ~= far then CountRange() end
    Widget("Frame:SetAlpha (a teammate's box)", b.frame, "SetAlpha", far and FAR_ALPHA or 1)
    if b.far ~= far then
        if far or b.far ~= nil then Note(b.unit .. (far and " out of range" or " back in range")) end
        b.far = far
    end
end

local function CheckAllRanges()
    for _, b in ipairs(boxes) do
        if b.shown then CheckRange(b) end
    end
end

-- The event is held while the row is On and the boxes run; every box back to 1 otherwise.
local function RangeSync()
    local want = active and RangeRowOn()
    if want and not rangeHeld then
        local ok, err = pcall(listener.RegisterUnitEvent, listener, RANGE_EVENT, unpack(UNITS))
        if not ok then
            Once("the event " .. RANGE_EVENT .. " could not be registered: " .. tostring(err))
            return
        end
        rangeHeld = true
        Note("range fade on")
        CheckAllRanges()
    elseif not want and rangeHeld then
        pcall(listener.UnregisterEvent, listener, RANGE_EVENT)
        rangeHeld = false
        Note("range fade off")
        for _, b in ipairs(boxes) do
            b.far = nil
            Widget("Frame:SetAlpha (a teammate's box)", b.frame, "SetAlpha", 1)
        end
    end
end

---------------------------------------------------------------------------
-- 0.35.0 (spec 1.3, 1.4): the gold outline on the teammate you target, and one log line that says
-- what changed right after a target change onto a teammate (the flashing Tim sees). The target
-- event is held only while the boxes are On and a party exists. The game hides the answer to "is
-- this teammate my target" in a fight: it goes to SetAlphaFromBoolean as it came, never compared.
---------------------------------------------------------------------------

-- The trace: after a target change onto a teammate, the range fade changes and the dispel sign
-- redraws are counted for TRACE_WAIT seconds, then one line says the counts. The next target change
-- writes a pending line at once. A line is dropped when another was written less than TRACE_GAP
-- seconds before. One C_Timer.After per trace, no ticker; only while the Debug log is on.
local function WriteTrace(t)
    if trace ~= t then return end
    trace = nil
    local at = GetTime()
    if lastLine ~= nil and at - lastLine < TRACE_GAP then return end
    lastLine = at
    Note("target onto a teammate: range fade changed " .. t.range .. ", dispel sign changed " .. t.dispel)
end

local function Traced(teammate)
    if trace then WriteTrace(trace) end
    if not (teammate and PE.debugOn) then return end
    local t = { range = 0, dispel = 0 }
    trace = t
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(TRACE_WAIT, function() PE:Safe(KEY, WriteTrace, t) end)
    end
end

-- One box's edge from the game's answer. True only for a plain "this is the target".
local function CheckTarget(b)
    if not targetHeld then return false end
    local edge = b.targetEdge
    local ok, is = Call("UnitIsUnit", UnitIsUnit, "target", b.unit)
    if not ok or Nothing(is) then
        edge:SetAlpha(0)
        return false
    end
    if IsSecret(is) then
        if pcall(edge.SetAlphaFromBoolean, edge, is, 1, 0) then return false end
        edge:SetAlpha(0)
        if not edgeSaid then
            edgeSaid = true
            Note("target edge: the game refused, hidden for this fight")
        end
        return false
    end
    edge:SetAlpha(is == true and 1 or 0)
    return is == true
end

local function CheckAllTargets()
    local teammate = false
    for _, b in ipairs(boxes) do
        if b.shown and CheckTarget(b) then teammate = true end
    end
    return teammate
end

-- The event is held while the boxes run and the group is a party; every edge see-through otherwise.
local function TargetSync()
    local want = active and lastGroup == "party"
    if want and not targetHeld then
        local ok, err = pcall(listener.RegisterEvent, listener, TARGET_EVENT)
        if not ok then
            Once("the event " .. TARGET_EVENT .. " could not be registered: " .. tostring(err))
            return
        end
        targetHeld = true
    elseif not want and targetHeld then
        pcall(listener.UnregisterEvent, listener, TARGET_EVENT)
        targetHeld = false
        trace = nil
        for _, b in ipairs(boxes) do b.targetEdge:SetAlpha(0) end
    end
    if targetHeld then CheckAllTargets() end
end

local function ReadBox(b)
    UpdateName(b)
    UpdateLife(b)
    UpdatePower(b, true)
    CheckRange(b)
end

-- true or false; nil when the game's answer cannot be used (the box then stays as it is).
local function Exists(unit)
    local ok, there = Call("UnitExists", UnitExists, unit)
    if not ok then return nil end
    if IsSecret(there) then
        Once("UnitExists's answer is hidden: a box keeps its state")
        return nil
    end
    return there == true
end

local function ShowBox(b, show)
    if show == nil or b.shown == show then return end
    b.shown = show
    if show then b.frame:Show() else b.frame:Hide() end
end

-- "party", "raid", or nil (alone, or the game does not tell).
local function Group()
    local okRaid, inRaid = Call("IsInRaid", IsInRaid)
    if okRaid and not IsSecret(inRaid) and inRaid == true then return "raid" end
    local okGroup, inGroup = Call("IsInGroup", IsInGroup)
    if okGroup and not IsSecret(inGroup) and inGroup == true then return "party" end
    return nil
end

local function Say(text)
    if said == text then return end
    said = text
    Note(text)
end

local function Count()
    local n = 0
    for _, b in ipairs(boxes) do if b.shown == true then n = n + 1 end end
    return n
end

-- Every box again: shown while in a party (not a raid) and its unit is there.
local function RefreshBoxes()
    local group = Group()
    lastGroup = group
    if group ~= "party" then
        for _, b in ipairs(boxes) do ShowBox(b, false) end
        Say(group == "raid" and "hidden, in a raid" or "hidden, not in a group")
        return
    end
    for _, b in ipairs(boxes) do
        ShowBox(b, Exists(b.unit))
        -- 0.35.0: a kept name cut is only trusted when the GUID tells it is the same player.
        -- Out of a fight: the kept cut goes when the GUID is another or nothing is readable. In a
        -- fight nothing can tell that a teammate changed, so the cut stays until a readable name.
        if not PE:InCombat() then
            local _, guid = Call("UnitGUID", UnitGUID, b.unit)
            if IsSecret(guid) or type(guid) ~= "string" or b.cutGuid ~= guid then b.cutGuid, b.cutText = nil, nil end
        end
        -- After a change in the group another teammate may be behind the same unit: all read again.
        if b.shown then ReadBox(b) end
    end
    local n = Count()
    Say(n == 0 and "hidden, no teammate there" or (n == 1 and "1 teammate shown" or (n .. " teammates shown")))
end

local function RefreshAll()
    RefreshBoxes()
    TargetSync() -- 0.35.0: the target event follows the group, the edges follow the boxes
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

-- The game's party frames' tap guard (SlimBars.lua) laid again over the boxes that show; our own
-- frames only, so also in a fight.
local function PartyGuard()
    local slim = Slim()
    if type(slim) == "table" and type(slim["PartyGuard"]) == "function" then slim["PartyGuard"]() end
end

---------------------------------------------------------------------------
-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 1.5): the game's small timer icons
---------------------------------------------------------------------------
-- Our layout places the game's small timer icons (the Cooldown Manager's Utility row) right under
-- the boxes (Plan.TimerSpots). A row is as long as the room allows (Plan.UtilityLimit); with more
-- tracked spells than that the game starts a second row, which grows up into the boxes. While it
-- is there the boxes stand one icon row higher (Plan.TeamLift), and with them the tap buttons
-- (TeamTaps.lua, through Spot) and the party guard (SlimBars.lua, through Rect).
--
-- How many icons the game's viewer holds is counted, never written:
--   * The frame: UtilityCooldownViewer (Blizzard_CooldownViewer/CooldownViewer.xml:309).
--   * Its icons are frames of its own pool, children of the viewer (CooldownViewerMixin:OnLoad and
--     GetItemContainerFrame, CooldownViewer.lua:1632-1648). The game lays out the children with a
--     layoutIndex that are shown or count while hidden (BaseLayoutMixin:AddLayoutChildren,
--     Blizzard_SharedXML/LayoutFrame.lua:36-46); a small icon counts while hidden
--     (includeAsLayoutChildWhenHidden, CooldownViewer.xml:89-94), and a released one loses its
--     layoutIndex (CooldownViewer.lua:1643-1647). The same test counts here.
--   * Its own row length: the field iconLimit (CooldownViewer.lua:1651, the stride at 2002-2003).
--   * A row shown in fights only (its visibleSetting 1, Enum.CooldownViewerVisibleSetting.InCombat,
--     CooldownViewer.lua:1918-1923) is hidden out of a fight and still counts then, so the boxes are
--     already up when the fight starts; one hidden for good (2) does not count.
--   * When: the viewer's own OnSizeChanged (its layout sets its size once the icons are laid,
--     LayoutFrame.lua:541-576 and 488-525; hooked once with HookScript, a plain hook, and quiet
--     while the boxes do not run), at the boxes' start, at an Arrange placing and when a fight
--     ends (PLAYER_REGEN_ENABLED). Never on a timer.
-- The boxes, the tap buttons and the guard move only out of a fight. A change in a fight is said
-- once and waits for the fight's end. A viewer that cannot be read gives no lift, said once.
local VIEWER = "UtilityCooldownViewer"
local FIGHTS_ONLY = 1   -- Enum.CooldownViewerVisibleSetting.InCombat
local viewerHooked = false
local fightSaid = false -- the wait for the fight's end was said in this fight

local function PlainBool(v)
    return not IsSecret(v) and type(v) == "boolean"
end

-- The icons among the viewer's children, counted as the game's layout counts them.
local function CountIcons(...)
    local n = 0
    for i = 1, select("#", ...) do
        local child = select(i, ...)
        if type(child) == "table" and not IsSecret(child.layoutIndex) and child.layoutIndex ~= nil then
            local keep = child.includeAsLayoutChildWhenHidden
            local up = false
            if PlainBool(keep) and keep then
                up = true
            elseif type(child.IsShown) == "function" then
                local ok, v = pcall(child.IsShown, child)
                up = ok and PlainBool(v) and v
            end
            if up then n = n + 1 end
        end
    end
    return n
end

-- The viewer's icons and its own row length (nil when not plain), or nil and why not.
local function ReadIcons()
    local v = _G[VIEWER]
    if type(v) ~= "table" then return nil, nil, "the game's viewer is not there" end
    local stride = v.iconLimit
    if not PlainNumber(stride) then stride = nil end
    local okShown, up = pcall(v.IsShown, v)
    if not okShown or not PlainBool(up) then return nil, nil, "its shown state is not readable" end
    local setting = v.visibleSetting
    if not up and not (PlainNumber(setting) and setting == FIGHTS_ONLY) then return 0, stride end
    if type(v.GetChildren) ~= "function" then return nil, nil, "it has no children to count" end
    local ok, n = pcall(function() return CountIcons(v:GetChildren()) end)
    if not ok then return nil, nil, tostring(n) end
    return n, stride
end

-- The lift the icons ask for now. Out of a fight the plan takes the count (Plan.utilityCount and
-- utilityStride, read by Plan.TeamLift and Plan.Rects); in a fight the plan keeps what the boxes
-- stand on and only the answer is worked out.
local function WantedLift()
    local plan = Plan()
    if type(plan.TeamLift) ~= "function" then return 0 end
    local n, stride
    if type(plan.TimersOn) == "function" and plan.TimersOn() then
        local why
        n, stride, why = ReadIcons()
        if why then Once("the small timer icons could not be counted (" .. why .. "): the boxes stay at their spot", "icons unread") end
    end
    if PE:InCombat() then
        local keptN, keptStride = plan.utilityCount, plan.utilityStride
        plan.utilityCount, plan.utilityStride = n, stride
        local ok, want = pcall(plan.TeamLift)
        plan.utilityCount, plan.utilityStride = keptN, keptStride
        return ok and want or lift
    end
    plan.utilityCount, plan.utilityStride = n, stride
    return plan.TeamLift(), n, stride
end

-- The viewer's OnSizeChanged hooked once, while the boxes run (a hook cannot be taken off: it
-- does nothing while the boxes do not run).
local FollowIcons -- below
local function HookViewer()
    if viewerHooked then return end
    local v = _G[VIEWER]
    if type(v) ~= "table" or type(v.HookScript) ~= "function" then return end
    local ok, err = pcall(v.HookScript, v, "OnSizeChanged", Guard(function() FollowIcons() end))
    if ok then
        viewerHooked = true
    else
        Once("the small timer icons' size change could not be followed: " .. tostring(err), "icons unhooked")
    end
end

-- The boxes follow the icons: out of a fight they move at once, with the tap buttons and the guard.
-- Returns true when it placed them.
FollowIcons = function()
    if not active then return end
    HookViewer()
    local want, n, stride = WantedLift()
    if want == lift then return end
    if PE:InCombat() then
        if not fightSaid then
            fightSaid = true
            Note(want > lift and "a second row of timer icons came in a fight: the boxes move when it ends"
                or "the second row of timer icons went in a fight: the boxes move when it ends")
        end
        return
    end
    lift = want
    Place()
    PartyGuard()
    SyncOthers()
    local row = (PlainNumber(stride) and stride) or Plan().UtilityLimit()
    Note((lift > 0 and "boxes one row higher: " or "boxes back at their spot: ") .. tostring(n or 0)
        .. " small timer icons, " .. row .. " in a row")
    return true
end

local function OnEvent(_, event, unit)
    if not active then return end
    if event == TARGET_EVENT then
        Traced(CheckAllTargets())
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        edgeSaid = false -- a refused edge is said once per fight
        RefreshAll() -- the fight is over: names are readable again and any kept cut is checked
        fightSaid = false
        FollowIcons() -- 0.35.0 (1.5): a change of the timer icons in the fight is applied now
        return
    end
    if event == "GROUP_ROSTER_UPDATE" then
        RefreshAll()
        PartyGuard() -- the party frames' guard follows the boxes that show
        SyncOthers("group")
        return
    end
    if event == RANGE_EVENT then
        -- A hidden unit: every shown box is checked again.
        local b = (not IsSecret(unit) and type(unit) == "string") and boxes[INDEX[unit] or 0] or nil
        if b then
            if b.shown then CheckRange(b) end
        else
            CheckAllRanges()
        end
        return
    end
    if IsSecret(unit) or type(unit) ~= "string" then return end
    local b = boxes[INDEX[unit] or 0]
    if not (b and b.shown) then return end
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" or event == "UNIT_CONNECTION" then
        UpdateLife(b)
    elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
        UpdatePower(b, false)
    elseif event == "UNIT_DISPLAYPOWER" then
        UpdatePower(b, true)
    elseif event == "UNIT_NAME_UPDATE" then
        UpdateName(b)
    end
end

local function Register()
    local ok, err = pcall(listener.RegisterEvent, listener, "GROUP_ROSTER_UPDATE")
    if not ok then Once("the event GROUP_ROSTER_UPDATE could not be registered: " .. tostring(err)) end
    ok, err = pcall(listener.RegisterEvent, listener, "PLAYER_REGEN_ENABLED")
    if not ok then Once("the event PLAYER_REGEN_ENABLED could not be registered: " .. tostring(err)) end
    for _, event in ipairs(UNIT_EVENTS) do
        ok, err = pcall(listener.RegisterUnitEvent, listener, event, unpack(UNITS))
        if not ok then Once("the event " .. event .. " could not be registered: " .. tostring(err)) end
    end
end

---------------------------------------------------------------------------
-- Start, Stop
---------------------------------------------------------------------------

StopNow = function(why)
    if not active then return end
    active = false
    rangeHeld = false
    targetHeld, trace = false, nil
    if listener then listener:UnregisterAllEvents() end
    -- 0.35.0 (1.5): no lift while the boxes do not run (the plan's count is let go, plain numbers only).
    lift, fightSaid = 0, false
    local plan = Plan()
    if type(plan) == "table" then plan.utilityCount, plan.utilityStride = nil, nil end
    for _, b in ipairs(boxes) do
        b.targetEdge:SetAlpha(0)
        b.shown, b.state, b.far, b.cutGuid, b.cutText = nil, nil, nil, nil, nil
        if b.frame.SetAlpha then pcall(b.frame.SetAlpha, b.frame, 1) end
        b.frame:Hide()
    end
    if holder then holder:Hide() end
    said = nil
    lastGroup = nil
    Note("off: " .. tostring(why))
    SyncOthers()
end

local function StartNow()
    if active or broken or not started or not RowOn() then return end
    if not built then
        local ok, err = pcall(Build)
        if not ok then
            broken = true
            PE:LogError(KEY, "The teammate boxes could not be made: " .. tostring(err))
            if holder then pcall(holder.Hide, holder) end
            GiveBack()
            return
        end
        built = true
        listener:SetScript("OnEvent", Guard(OnEvent))
        -- "Save a snapshot" (ControllerLayout.lua) lists the four boxes with the other pieces.
        local layout = PE.ControllerLayout
        if type(layout) == "table" and type(layout.AddSnapshotSource) == "function" then
            pcall(layout.AddSnapshotSource, layout, function(add)
                for i, b in ipairs(boxes) do add("teammate " .. i, b.frame) end
            end)
        end
    end
    -- 0.35.0 (1.5): the boxes start over a second row of the game's small timer icons when there is
    -- one (out of a fight; in a fight they start at their spot and move when it ends).
    if not PE:InCombat() then lift = WantedLift() end
    Place()
    Register()
    active = true
    HookViewer()
    holder:Show()
    Note("on")
    RefreshAll()
    RangeSync()
    SyncOthers()
end

-- The public functions are set by string key, as in SlimBars.lua ("Start" and "Stop" are also
-- names of the game's own).
Team["Start"] = function()
    started = true
    if PE:Safe(KEY, StartNow) ~= true then Failed() end
end

Team["Stop"] = function()
    started = false
    StopNow("stopped")
end

-- 0.30.0 (row classColour): the row changed. Every box reads its colour again (our own frames only).
Team["ClassColour"] = function()
    if not active then return end
    for _, b in ipairs(boxes) do
        if b.shown == true then PE:Safe(KEY, Colour, b) end
    end
end

-- 0.28.0 (row rangeFade): the row changed. Out of a fight or in one: our own frames only.
Team["RangeFade"] = function()
    PE:Safe(KEY, RangeSync)
end

-- 0.35.0 (row teamHealth): the row changed. The boxes take the other fill at once (our own frames).
Team["Health"] = function()
    if not active then return end
    PE:Safe(KEY, Place)
end

-- 0.35.0: TeamDispel.lua says box i's sign changed; counted only while a target line is traced.
Team["DispelRedrawn"] = function()
    if trace then trace.dispel = trace.dispel + 1 end
end

Team["Shown"] = function()
    return Count()
end

Team["Place"] = function()
    if not active then return end
    -- 0.35.0 (1.5): the timer icons read again; when the lift changed that already placed the boxes.
    if FollowIcons() then return end
    Place()
    PartyGuard()
    SyncOthers()
end

-- 0.32.0: whether the boxes run (started with the row On), and the last group read while they
-- do: "party", "raid" (the boxes hide) or nil (alone, or not known).
Team["Active"] = function()
    return active
end

Team["Group"] = function()
    return active and lastGroup or nil
end

-- 0.32.0: box i's own frame (a plain frame of ours), for the dispel sign that sits on it
-- (TeamDispel.lua). Nothing while the boxes do not run.
Team["Frame"] = function(i)
    local b = boxes[i]
    if not (active and b) then return nil end
    return b.frame
end

-- 0.32.0: box i's spot as the plan has it now, in UIParent's units from the screen's bottom left:
-- left, bottom, width, height, and the box's frame level. Plain numbers from the plan, never read
-- off a frame, so this also answers in a fight. Nothing while the boxes do not run.
-- 0.35.0 (1.5): the bottom takes the lift over the small timer icons (Plan.TeamLift as the boxes
-- last took it, out of a fight), so the tap buttons follow the boxes and never move in a fight.
Team["Spot"] = function(i)
    local b = boxes[i]
    if not (active and b) then return nil end
    local plan = Plan()
    local T = plan.B25.team
    local w = Width(plan, T)
    local dx, dy = plan.Moved(nil, "teammate " .. i)
    return T.left + (i - 1) * (w + T.gap) + dx, T.bottom + dy + lift, w, heights[i] or T.h, b.frame:GetFrameLevel()
end

Team["Broken"] = function()
    return broken
end

-- 0.35.0 (1.5): for the self-check "timer-icons-on-team" (Checks.lua): how far the game's small
-- timer icons lie over the boxes that show, width and height in UIParent's units, or nil when
-- they do not meet or cannot be read. Only out of a fight (the boxes move only then), only while
-- the boxes run and the viewer is shown; the viewer's rectangle is read as Rect reads the boxes.
Team["TimerIconsOnBoxes"] = function()
    if not active or PE:InCombat() then return nil end
    local v = _G[VIEWER]
    if type(v) ~= "table" or type(v.IsVisible) ~= "function" then return nil end
    local ok, up = pcall(v.IsVisible, v)
    if not ok or not PlainBool(up) or not up then return nil end
    local vl, vb, vw, vh = Slim()["RectOf"](v)
    if not (PlainNumber(vl) and PlainNumber(vb) and PlainNumber(vw) and PlainNumber(vh)) then return nil end
    local L, B, W, H = Team["Rect"]()
    if not L then return nil end
    local across = math.min(vl + vw, L + W) - math.max(vl, L)
    local high = math.min(vb + vh, B + H) - math.max(vb, B)
    if across <= 0 or high <= 0 then return nil end
    return across, high
end

-- 0.35.0 (1.5, review): for the same self-check: the pieces of ours a lifted box still lies on at
-- its least height ("teammate 3 + count"), a fresh list; empty while none (or not lifted, or off).
Team["Crowded"] = function()
    local out = {}
    if not active or lift <= 0 then return out end
    for i, pair in ipairs(crowded) do out[i] = pair end
    return out
end

Team["Rect"] = function()
    if not active then return nil end
    local rectOf = Slim()["RectOf"]
    local L, B, R, T
    for _, b in ipairs(boxes) do
        if b.shown == true then
            local l, bottom, w, h = rectOf(b.frame)
            if l then
                if not L then
                    L, B, R, T = l, bottom, l + w, bottom + h
                else
                    if l < L then L = l end
                    if bottom < B then B = bottom end
                    if l + w > R then R = l + w end
                    if bottom + h > T then T = bottom + h end
                end
            end
        end
    end
    if not L then return nil end
    return L, B, R - L, T - B
end

-- The row counts at once, both ways, while the slim bars run; otherwise the next start reads it.
if PE.Batch and PE.Batch.Listen then
    PE.Batch.Listen(ROW, function(on)
        if not started then
            if on then Once("Slim bars is off, the game's own party frames show") end
            return
        end
        if on then
            if PE:Safe(KEY, StartNow) ~= true then Failed() end
        else
            StopNow("the row is Off")
        end
        -- The guard over the boxes follows at once; the game's party frames follow the row (out of a
        -- fight, SlimBars.lua).
        PartyGuard()
        local slim = Slim()
        if type(slim) == "table" and type(slim["PartyFrames"]) == "function" then slim["PartyFrames"]() end
    end)
end
