-- Rules for the quest list switch and our quest timer of 0.25.0 (QuestTimer.lua, row b25Quests).
-- Source: docs/superpowers/specs/2026-12-03-0.25.0-layout.md, item 5, and the plan's Task 7.
-- Fresh client and addon per test; PE.QuestTimer is started directly, as the Controller layout
-- starts it once its pieces are placed (ControllerLayout.lua, PlaceScreen). These prove the logic
-- against the stand-in client; whether the game keeps its quest list hidden only the device shows.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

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

-- A client with the row as `on` says (default On), the Debug log on, o.timers as the game's
-- running quest timers (seconds left). Returns c, PE, QT, the game's quest list.
local function new(o)
    o = o or {}
    local rows = { b25Quests = o.on == false and 0 or 1 }
    local c, PE = T.new({ saved = saved(rows), setup = function(c)
        c.world.questTimers = o.timers or {}
        if o.setup then o.setup(c) end
    end })
    PE:SetDebug(true)
    check(type(PE.QuestTimer) == "table", "PE.QuestTimer is missing")
    return c, PE, PE.QuestTimer, rawget(c.env, "ObjectiveTrackerFrame")
end

local function started(o)
    local c, PE, QT, list = new(o)
    QT.Start()
    return c, PE, QT, list
end

local function st(c, region) return c._state(region) end

-- Every frame QuestTimer.lua made.
local function ourFrames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "QuestTimer.lua" then out[#out + 1] = rec end
    end
    return out
end

local function eventsHeld(c)
    local n, names = 0, {}
    for _, rec in ipairs(ourFrames(c)) do
        for event in pairs(rec.events) do
            n = n + 1
            names[event] = true
        end
    end
    return n, names
end

-- The quest lines of the Debug log (after "quests: "), in order.
local function lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ quests: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function noted(c, text)
    local n = 0
    for _, l in ipairs(lines(c)) do if l == text then n = n + 1 end end
    return n
end

local function hooksOnList(c, list)
    local n = 0
    for _, call in ipairs(c:callsTo("hooksecurefunc")) do
        local a = call.args or {}
        if a[1] == list and a[2] == "Show" then n = n + 1 end
    end
    return n
end

-- The tickers QuestTimer.lua holds that still run.
local function tickers(c)
    local n = 0
    for _, t in ipairs(c._tickers) do
        if t.addonFile == "QuestTimer.lua" and not t.cancelled then n = n + 1 end
    end
    return n
end

-- A region's rectangle from the screen's bottom left: { left, bottom, width, height }.
local function rectOf(c, region)
    local l, r, t, b = c._rect(region)
    return { l, b, r - l, t - b }
end

---------------------------------------------------------------------------
-- Off does nothing
---------------------------------------------------------------------------

test("quests: row Off, the list is untouched and nothing is made", function()
    local c, PE, QT, list = new({ on = false, timers = { 600 } })
    QT.Start()
    c:fire("QUEST_LOG_UPDATE")
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(3)
    eq(list:IsShown(), true, "the list shows")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide")
    eq(#c:callsTo("ObjectiveTrackerFrame:Show"), 0, "Show")
    eq(hooksOnList(c, list), 0, "a hook on the list")
    eq(#ourFrames(c), 0, "frames made")
    eq(eventsHeld(c), 0, "events held")
    eq(tickers(c), 0, "tickers")
    eq(#c:callsTo("C_QuestLog.GetQuestTimers"), 0, "the timers were asked")
    eq(#lines(c), 0, "a quests line")
    QT.Stop()
    eq(#c:callsTo("ObjectiveTrackerFrame:Show"), 0, "Show after the stop")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

test("quests: row On, the list hides out of a fight; a Show from the game hides it again", function()
    local c, PE, QT, list = started()
    eq(list:IsShown(), false, "the list after the start")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 1, "Hide calls")
    eq(hooksOnList(c, list), 1, "hooks on the list's Show")
    eq(noted(c, "list hidden"), 1, "the hide line")
    -- The game shows its list again (its Update, Blizzard_ObjectiveTrackerContainer.lua:117-127).
    c:trackerShow()
    eq(list:IsShown(), false, "the list after the game's Show")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 2, "Hide calls after the game's Show")
    -- Stopped and started again: the hook is made once.
    QT.Stop()
    QT.Start()
    eq(hooksOnList(c, list), 1, "hooks after a second start")
    eq(list:IsShown(), false)
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests: in a fight the hide waits for the fight's end", function()
    local c, PE, QT, list = new()
    c:enterCombat()
    QT.Start()
    eq(list:IsShown(), true, "the list in the fight")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide in the fight")
    c:leaveCombat()
    eq(list:IsShown(), false, "the list after the fight")
    -- A Show from the game in a fight: the list shows until the fight is over.
    c:enterCombat()
    c:trackerShow()
    eq(list:IsShown(), true, "the list after the game's Show in a fight")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 1, "Hide calls in the second fight")
    c:leaveCombat()
    eq(list:IsShown(), false, "the list after the second fight")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests: the list in the game's own spot is left alone", function()
    local c, PE, QT, list = started({ setup = function(c) c.world.trackerDefault = true end })
    eq(list:IsShown(), true, "the list")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide")
    eq(noted(c, "list not hidden: it is in the game's own spot (our layout is not placed)"), 1)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The timer
---------------------------------------------------------------------------

test("quests: a timed quest shows the timer at the list's old top, counting down, and it goes when the quest does", function()
    local c, PE, QT, list = started()
    local B = PE.LayoutPlan.B25
    eq(QT.view.frame ~= nil and st(c, QT.view.frame).shown, false, "no timer before a timed quest")
    c.world.questTimers = { 754 }
    c:fire("QUEST_LOG_UPDATE")
    local f, text = QT.view.frame, QT.view.text
    check(f ~= nil, "the timer was not made")
    eq(f:IsShown(), true, "the timer")
    eq(text:GetText(), "Quest timer 12:34")
    eq(st(c, text).font[2], B.text.bar, "text size")
    eq(B.text.bar, 16)
    eq(noted(c, "list hidden, quest timer shown (1 running)"), 1, "the timer line")
    -- At the quest list's old top right: TOPRIGHT -5, -5 (ControllerLayout.lua, TRACKER).
    local r = rectOf(c, f)
    local uiW = select(2, c._rect(rawget(c.env, "UIParent"))) -- UIParent's right edge
    near(r[1] + r[3], uiW - 5, "right edge")
    near(r[2] + r[4], 768 - 5, "top edge")
    near(r[3], B.questTimer.w, "width")
    near(r[4], B.questTimer.h, "height")
    -- Once a second, read again.
    c.world.questTimers = { 753 }
    c:advance(1)
    eq(text:GetText(), "Quest timer 12:33")
    c.world.questTimers = { 3725, 100 }
    c:advance(1)
    eq(text:GetText(), "Quest timer 1:02:05", "the first timer, from an hour h:mm:ss")
    eq(noted(c, "list hidden, quest timer shown (2 running)"), 1, "the line for two")
    c.world.questTimers = { 65 }
    c:advance(1)
    eq(text:GetText(), "Quest timer 01:05")
    -- The quest is done: the timer goes, and so does its ticker.
    c.world.questTimers = {}
    c:advance(1)
    eq(f:IsShown(), false, "the timer after the quest")
    eq(tickers(c), 0, "tickers after the quest")
    c:assertClean()
end)

test("quests: a hidden timer value shows no timer", function()
    local c, PE, QT, list = started({ setup = function(c) c.world.questTimersSecret = true end })
    c.world.questTimers = { 754 }
    c:fire("QUEST_LOG_UPDATE")
    eq(QT.view.frame ~= nil and QT.view.frame:IsShown(), false, "the timer")
    eq(tickers(c), 0, "tickers")
    eq(noted(c, "a quest timer's time is hidden: it is not shown"), 1, "the hidden line")
    c:assertClean()
end)

-- Review fix 1: the stand-in's hidden value is a table, which allows a comparison with nil that
-- the game refuses; so the file itself is read. A value from GetQuestTimers (the list, an entry,
-- its seconds) or the list's IsInDefaultPosition answer is compared, added or joined only after a
-- test that rules a hidden one out: on the same line before the operator ("PlainNumber(v) and
-- v > 0"), or on an earlier line of the same function that returns ("if IsSecret(v) then return").
-- An earlier "if PlainNumber(v) then" does not count: its elseif and else branches get the hidden one.
test("quests: QuestTimer.lua never compares or adds a value the game may hide", function()
    local f = assert(io.open(T.addonDir .. "/QuestTimer.lua", "rb"))
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = " " .. (line:gsub("%-%-.*$", "")) .. " " end
    f:close()
    local WATCHED = { "seconds", "info", "list", "default" }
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
                    -- A test on the line itself counts only before the operator (as "PlainNumber(v) and v > 0").
                    local l = lines[k]
                    if k == i then
                        local at = l:find("[^%.%w_]" .. v .. "%s*[=~<>%+%-%*/%.]") or l:find("[=~<>%+%-%*/%.]%s*" .. v .. "[^%w_]")
                        l = l:sub(1, (at or #l + 1) - 1)
                    end
                    local test = l:find(guard) or l:find(secret)
                    if test and (k == i or l:find("[^%w_]return[^%w_]")) then tested = true break end
                    if k < i and lines[k]:find("[^%w_]function[^%w_]") then break end
                end
                if not tested then bad[#bad + 1] = "QuestTimer.lua:" .. i .. ": " .. v .. " in" .. line end
            end
        end
    end
    eq(bad, {}, "a value the game may hide is compared or used in a sum")
end)

test("quests: no ticker runs while no timed quest runs", function()
    local c, PE, QT, list = started()
    eq(tickers(c), 0, "tickers without a timed quest")
    local asked = #c:callsTo("C_QuestLog.GetQuestTimers")
    c:advance(5)
    eq(#c:callsTo("C_QuestLog.GetQuestTimers"), asked, "asked while nothing runs")
    c.world.questTimers = { 30 }
    c:fire("PLAYER_ENTERING_WORLD")
    eq(tickers(c), 1, "one ticker with a timed quest")
    c:fire("QUEST_LOG_UPDATE")
    eq(tickers(c), 1, "still one ticker")
    c.world.questTimers = {}
    c:advance(1)
    eq(tickers(c), 0, "tickers after the quest")
    asked = #c:callsTo("C_QuestLog.GetQuestTimers")
    c:advance(5)
    eq(#c:callsTo("C_QuestLog.GetQuestTimers"), asked, "asked after the quest")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Off again
---------------------------------------------------------------------------

test("quests: row Off again shows the list", function()
    local c, PE, QT, list = started({ timers = { 300 } })
    eq(list:IsShown(), false)
    eq(QT.view.frame:IsShown(), true, "the timer")
    setRow(PE, "b25Quests", false)
    eq(list:IsShown(), true, "the list after the row went Off")
    eq(QT.view.frame:IsShown(), false, "the timer after the row went Off")
    eq(tickers(c), 0, "tickers")
    eq(eventsHeld(c), 0, "events held")
    eq(noted(c, "list shown again"), 1, "the show line")
    -- The game's Show now changes nothing of ours.
    local hides = #c:callsTo("ObjectiveTrackerFrame:Hide")
    c:trackerShow()
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), hides, "Hide after the row went Off")
    -- On again: hidden again; the layout put back (Stop): shown again.
    setRow(PE, "b25Quests", true)
    eq(list:IsShown(), false, "the list with the row On again")
    QT.Stop()
    eq(list:IsShown(), true, "the list after the stop")
    -- Off in a fight: shown once the fight is over.
    QT.Start()
    eq(list:IsShown(), false)
    c:enterCombat()
    setRow(PE, "b25Quests", false)
    eq(list:IsShown(), false, "the list in the fight")
    c:leaveCombat()
    eq(list:IsShown(), true, "the list after the fight")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
