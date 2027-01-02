-- Pocket Essentials: core.
-- Namespace, saved variables, module registry, error log, event dispatch,
-- combat queue and the /pe command. Everything a module does goes through an
-- xpcall here, so one broken feature can never stop another or the panel.
local ADDON_NAME, PE = ...

_G.PocketEssentials = PE -- for debugging only; modules use the local

PE.name = ADDON_NAME
PE.modules = {}      -- [key] = module table
PE.moduleList = {}   -- array, sorted by `order`
PE.loggedIn = false
PE.hasQuestieDB = false
PE.questieDBReason = nil
PE.oldQuestDotsLoaded = false
PE.errorSerial = 0   -- goes up by one for every caught error
PE.reloadReasons = {} -- array of { label =, reason = }

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, C1): true for a test build, false for a release.
-- A release sets it false, by hand, before scripts/build.sh (which says which kind it built).
-- A test build switches the Debug log on by itself, once for each addon version, says
-- "build=test" at the top of each session and has the Help tab's "Start as a new player" row.
PE.TEST_BUILD = true

local CHAT_TAG = "|cffffd100Pocket Essentials|r: "
local CORE_LABEL = "Pocket Essentials"
local ERROR_CAP = 30
local OTHER_ERROR_CAP = 50 -- Catch all errors: other addons' and the game's errors
PE.OTHER_ERROR_CAP = OTHER_ERROR_CAP
local SIZES = { small = true, medium = true, large = true }

local type, tostring, tonumber, pairs, ipairs, select = type, tostring, tonumber, pairs, ipairs, select
local pcall, xpcall = pcall, xpcall
local tinsert, tremove, tsort = table.insert, table.remove, table.sort

---------------------------------------------------------------------------
-- Chat output
---------------------------------------------------------------------------

function PE:Print(text)
    local msg = CHAT_TAG .. tostring(text)
    local chat = DEFAULT_CHAT_FRAME
    if chat and chat.AddMessage and pcall(chat.AddMessage, chat, msg) then return end
    pcall(print, msg)
end

---------------------------------------------------------------------------
-- Debug log: an opt-in record of what the addon did and decided, kept in the
-- saved settings (PocketEssentialsDB.debug) so the game writes it to disk at
-- logout and at a reload, and the file can be sent. Off by default.
--
-- Callers check the flag before building the text, so it costs one test
-- while off:   if PE.debugOn then PE:Debug("sellJunk", "vendor opened") end
--
-- Never a player's name or chat text; a value from the game goes through
-- PE.Plain, which writes a hidden one as "<secret>".
--
-- Storage is a ring of DEBUG_CAP lines (0.30.8, spec 2026-12-26-0.30.8-holiday-feedback.md, 4):
-- each line goes in slot `next`, then `next` moves on by one and goes back to 1 past the cap.
-- Until the list is full, `next` is one past its end; once it is full, each new line takes the
-- place of the oldest one, and the oldest line kept is at `next` (where scripts/read-log.lua
-- starts reading). A write is that and nothing more: the device folds no repeats and drops no
-- lines, the reader does the tidying. 120,000 lines are about 10 MB saved.
-- Until 0.30.7 the list held 6,000 lines and a full one lost its middle, leaving "N lines
-- dropped here" notes; a log saved then loads as it is and its notes stay as plain lines.
--
-- How full the log is goes to chat once per step: 50%, 75% and 90% (DEBUG_STEPS) and full
-- (the write that brings `next` back to 1), so the player knows to save a copy and empty it.
-- `told` in the saved table is the steps said since the log was last emptied (0 to 4, 4 is
-- full). Each write compares its slot with the next step only; before the ring comes round
-- the slot is the number of lines held. At login a log 75% full or more says so once more.
---------------------------------------------------------------------------

local DEBUG_CAP = 120000
local DEBUG_STEPS = { 60000, 90000, 108000 } -- 50%, 75% and 90% of DEBUG_CAP
local DEBUG_FULL = 4                          -- `told` once the full line is said
local DEBUG_LINE_MAX = 200
PE.DEBUG_CAP = DEBUG_CAP
PE.debugOn = false
local debugStore -- PocketEssentialsDB.debug once the saved settings are loaded
local debugNextStep = DEBUG_STEPS[1] -- a write to this slot or later says the next step

-- Text for a value from the game, safe to join into a line.
function PE.Plain(v)
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return "<secret>" end
    end
    return tostring(v)
end

-- Where a session starts in the log (DebugSessionStart and SetDebug write these).
local SESSION_MARK = "---- session ---- "
local SWITCHED_ON_MARK = "---- debug log switched on ---- "

local TEXT_LOG_FULL = "The debug log is full: the oldest lines are now being replaced. "
    .. "Save a copy of it, then clear it on the Help tab."

local function DebugPercentText(percent)
    return "The debug log is " .. percent .. "% full. Save a copy of it, then clear it on the Help tab."
end

-- The steps a log holding `held` lines has passed (0 to DEBUG_FULL).
local function DebugToldFor(held)
    if held >= DEBUG_CAP then return DEBUG_FULL end
    local told = 0
    for i = 1, #DEBUG_STEPS do
        if held >= DEBUG_STEPS[i] then told = i end
    end
    return told
end

-- The slot whose write says the step after `told`; none after full.
local function DebugStepAfter(told)
    if told >= DEBUG_FULL then return math.huge end
    return DEBUG_STEPS[told + 1] or DEBUG_CAP
end

-- One chat line about how full the log is. In a fight it waits for the end; a newer one
-- waiting takes the place of an older one (one key).
local function DebugSayFull(text)
    PE:RunOutOfCombat("core:logfull", function() PE:Print(text) end)
end

-- The write to `slot` reached the next step. `told` and the next step are set before the
-- chat line, so the debug line the combat queue writes cannot reach this again.
local function DebugStepReached(store, slot)
    local told = DebugToldFor(slot)
    store.told = told
    debugNextStep = DebugStepAfter(told)
    if told >= DEBUG_FULL then
        DebugSayFull(TEXT_LOG_FULL)
    elseif told > 0 then
        DebugSayFull(DebugPercentText(math.floor(DEBUG_STEPS[told] * 100 / DEBUG_CAP)))
    end
end

local function DebugWrite(text)
    local store = debugStore
    if not store then return end
    local i = store.next
    store.lines[i] = text
    if i >= DEBUG_CAP then store.next = 1 else store.next = i + 1 end
    if i >= debugNextStep then DebugStepReached(store, i) end
end

-- One clock for a whole session: the wall clock (time()) is read once and paired
-- with the game timer (GetTime()); every stamp is that pair's start plus the
-- timer's progress, so seconds and milliseconds agree and never run backwards.
local stampWall, stampTimer, stampLast
-- 0.33.1: the clock text of the last line and the whole second it belongs to. A line in the
-- same second takes the text from here: the clock is not asked again.
local stampWhole, stampClock
local legendWritten = false -- the fight legend goes out once per session

local stampBroken = false -- time() or date(fmt, ts) misbehaved: use the plain form this session

-- 0.31.0 (§6): a lighter log. A line that repeats without news is not written again:
--   * PE:DebugNews(key, value): true when the value differs from the last one given for the key
--     this session (the caller then builds and writes its line). The value is whatever varies in
--     the line (a word, a number, true or false; never nil, never a hidden value), so a line
--     that would be dropped is not built.
--   * PE:DebugFirst(text): true the first time this session for that text.
--   * PE:DebugTally(name): one more for the count on the "fight ended" line (TALLIES).
-- Both memories are emptied at a session's start and when the log is switched on. Keys and
-- texts come from fixed sets in the code (never a unit's name or GUID); the texts are capped
-- all the same, and past the cap a text is written as before. With the Debug log off all three
-- do nothing, and every caller asks PE.debugOn first.
-- PE.debugRound: a number that goes up each time the memories are emptied, for a file that keeps
-- a memory of its own for a hot line (FaceBars.lua) and empties it when the number has changed.
PE.debugRound = 0
local newsLast, firstSeen, firstCount = {}, {}, 0
local FIRST_CAP = 300
local TALLIES = { { "aggro", "aggro changes" }, { "target", "target changes" } }
local tally = {}

local function ResetTally()
    for i = 1, #TALLIES do tally[TALLIES[i][1]] = 0 end
end
ResetTally()

local function ResetDebugSession()
    stampWall, stampTimer, stampLast = nil, nil, nil
    stampWhole, stampClock = nil, nil
    legendWritten = false
    stampBroken = false
    newsLast, firstSeen, firstCount = {}, {}, 0
    PE.debugRound = PE.debugRound + 1
    ResetTally()
end

-- The paired stamp; nil when time() or date() give anything unexpected.
local function PairedStamp(timer)
    if not stampWall then
        local wall = time()
        if type(wall) ~= "number" then return nil end
        stampWall, stampTimer = wall, timer
    end
    local stamp = stampWall + (timer - stampTimer)
    if stampLast and stamp < stampLast then stamp = stampLast end
    local whole = math.floor(stamp)
    local clock = date("%H:%M:%S", whole)
    if type(clock) ~= "string" then return nil end
    stampLast = stamp
    stampWhole, stampClock = whole, clock
    return clock .. string.format(".%03d", math.floor((stamp - whole) * 1000))
end

-- 0.33.1: the same stamp for a line in the second the last line was in, from the kept text; nil
-- for a new second (or before the first line), which goes through PairedStamp. Plain sums only:
-- nothing here asks the clock, so it needs no pcall.
local function SameSecondStamp(timer)
    if not (stampWall and stampWhole) then return nil end
    local stamp = stampWall + (timer - stampTimer)
    if stampLast and stamp < stampLast then stamp = stampLast end
    local whole = math.floor(stamp)
    if whole ~= stampWhole then return nil end
    stampLast = stamp
    return stampClock .. string.format(".%03d", math.floor((stamp - whole) * 1000))
end

-- Never raises: on any trouble it falls back to the clock plus the timer's
-- milliseconds, and keeps to that for the rest of the session.
local function DebugStamp()
    local timer = GetTime and GetTime()
    if type(timer) ~= "number" then timer = nil end
    if timer and not stampBroken then
        local same = SameSecondStamp(timer)
        if same then return same end
        local ok, stamp = pcall(PairedStamp, timer)
        if ok and stamp then return stamp end
        stampBroken = true
    end
    local ok, clock = pcall(date, "%H:%M:%S")
    if not ok or type(clock) ~= "string" then clock = "00:00:00" end
    return clock .. string.format(".%03d", timer and math.floor((timer % 1) * 1000) or 0)
end

function PE:Debug(key, text)
    if not PE.debugOn or not debugStore then return end
    if issecretvalue and issecretvalue(text) then text = "<secret>" end
    local line = DebugStamp() .. " " .. tostring(key) .. ": " .. tostring(text)
    if #line > DEBUG_LINE_MAX then line = line:sub(1, DEBUG_LINE_MAX) end
    DebugWrite(line)
end

function PE:DebugNews(key, value)
    if not PE.debugOn or newsLast[key] == value then return false end
    newsLast[key] = value
    return true
end

function PE:DebugFirst(text)
    if not PE.debugOn or firstSeen[text] then return false end
    if firstCount < FIRST_CAP then
        firstSeen[text] = true
        firstCount = firstCount + 1
    end
    return true
end

function PE:DebugTally(name)
    local n = tally[name]
    if n and PE.debugOn then tally[name] = n + 1 end
end

-- "fight ended", with the counts since the fight started that are not 0:
-- "fight ended: aggro changes 4, target changes 2".
local function FightEndedLine()
    local text, sep = "fight ended", ": "
    for i = 1, #TALLIES do
        local name = TALLIES[i][1]
        local n = tally[name]
        if n > 0 then
            text = text .. sep .. TALLIES[i][2] .. " " .. n
            sep = ", "
            tally[name] = 0
        end
    end
    return text
end

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, A4): the settings of the Screen layout tab in one
-- line, at every session start and when the log is switched on. It stands where the four
-- "batch:" lines stood. The words are worked out by ControllerLayout.lua (Plan.SettingsLine).
local function DebugLayoutLine()
    if not PE.debugOn or not debugStore then return end
    local plan = PE.LayoutPlan
    if type(plan) ~= "table" or type(plan.SettingsLine) ~= "function" then return end
    local ok, text = pcall(plan.SettingsLine)
    if ok and type(text) == "string" then PE:Debug("core", text) end
end

function PE:DebugCount()
    return debugStore and #debugStore.lines or 0
end

function PE:ClearDebug()
    if not debugStore then return end
    debugStore.lines, debugStore.next = {}, 1
    debugStore.told = 0 -- 0.30.8: the chat lines about how full it is start again
    debugNextStep = DebugStepAfter(0)
    debugStore.section = nil
    debugStore.flag = nil
    self:RefreshSettings()
end

local TEXT_DEBUG_FIRST = "Switch the Debug log on first (Settings, Help tab)."
PE.TEXT_DEBUG_FIRST = TEXT_DEBUG_FIRST

-- 0.16.4 (spec 2026-11-24-0.16.4-cleanup.md, 6): a mark for the device test. Writes
-- "==== section N ====" to the debug log and says "Section N marked" in chat; returns N,
-- or nil (and says why) while the log is off. N is kept with the log, so it goes on over
-- the reloads of one sitting and starts again at 1 when the log is emptied.
function PE:MarkSection()
    if not PE.debugOn or not debugStore then
        PE:Print(TEXT_DEBUG_FIRST)
        return nil
    end
    local n = (tonumber(debugStore.section) or 0) + 1
    debugStore.section = n
    PE:Debug("mark", "==== section " .. n .. " ====")
    PE:Print("Section " .. n .. " marked")
    return n
end

-- The last section marked (0: none since the log was emptied).
function PE:Section()
    return debugStore and tonumber(debugStore.section) or 0
end

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, C3): "Flag this", for a long play session: one tap
-- when something looks wrong. Writes "==== flag N ====" to the debug log, takes a snapshot (in a
-- fight it is written when the fight is over, ControllerLayout.lua), runs the self-checks
-- (Checks.lua) and says "Flag N saved. A screenshot now would help." Returns N, or nil (and says
-- why) while the log is off. N is kept with the log as the section count is.
function PE:Flag()
    if not PE.debugOn or not debugStore then
        PE:Print(TEXT_DEBUG_FIRST)
        return nil
    end
    local n = (tonumber(debugStore.flag) or 0) + 1
    debugStore.flag = n
    PE:Debug("flag", "==== flag " .. n .. " ====")
    local layout = PE.ControllerLayout
    if type(layout) == "table" and type(layout.Snapshot) == "function" then
        PE:Safe("core", layout.Snapshot, layout, true) -- true: without its own "saved" chat line
    end
    local checks = PE.Checks
    if type(checks) == "table" and type(checks.Run) == "function" then PE:Safe("core", checks.Run, "flag") end
    PE:Print("Flag " .. n .. " saved. A screenshot now would help.")
    self:RefreshSettings()
    return n
end

-- The last flag (0: none since the log was emptied).
function PE:FlagCount()
    return debugStore and tonumber(debugStore.flag) or 0
end

-- The addon's version as its TOC says it, or nil.
local function AddonVersion()
    if not (C_AddOns and C_AddOns.GetAddOnMetadata) then return nil end
    local ok, version = pcall(C_AddOns.GetAddOnMetadata, PE.name, "Version")
    if not ok or type(version) ~= "string" or version == "" then return nil end
    if issecretvalue and issecretvalue(version) then return nil end
    return version
end
PE.AddonVersion = AddonVersion

-- Screen and interface facts for the top of a session, each read on its own
-- so one missing function does not lose the rest.
local function DebugHeader()
    local parts = { date("%Y-%m-%d") }
    local function add(label, fn)
        local ok, value = pcall(fn)
        if ok and value ~= nil then parts[#parts + 1] = label .. "=" .. PE.Plain(value) end
    end
    add("addon", function() return C_AddOns.GetAddOnMetadata(PE.name, "Version") end)
    parts[#parts + 1] = "build=" .. (PE.TEST_BUILD == true and "test" or "release") -- 0.26.0 (C1)
    add("game", function()
        local version, build = GetBuildInfo()
        return PE.Plain(version) .. " (" .. PE.Plain(build) .. ")"
    end)
    add("gamepadUI", function()
        local style = C_InputInterfaceStyle.GetCurrentStyle()
        if style == nil then return nil end
        return style == Enum.InputDeviceInterfaceType.Gamepad and "on" or "off"
    end)
    add("screen", function()
        return math.floor(UIParent:GetWidth() + 0.5) .. "x" .. math.floor(UIParent:GetHeight() + 0.5)
            .. " scale " .. string.format("%.2f", UIParent:GetEffectiveScale())
    end)
    -- The features running now: one saved on that stood aside or failed to start is not listed.
    local on = {}
    for _, mod in ipairs(PE.moduleList) do
        if PE:IsModuleEnabled(mod.key) then on[#on + 1] = mod.key end
    end
    parts[#parts + 1] = "features=" .. (#on > 0 and table.concat(on, ",") or "none")
    return table.concat(parts, " ")
end

local DebugWatchFights -- set below, once the event frame exists

local headerSlot, headerLine -- this session's header, until the features have started

-- Called at login, before any feature starts.
local function DebugSessionStart()
    ResetDebugSession()
    headerSlot, headerLine = nil, nil
    if not PE.debugOn or not debugStore then return end
    local slot = debugStore.next
    local toldBefore = debugStore.told
    PE:Debug("core", SESSION_MARK .. DebugHeader())
    headerSlot, headerLine = slot, debugStore.lines[slot]
    DebugLayoutLine() -- right after the header
    -- 0.30.8: a log 75% full or more says so once a session, here; `told` is left as it is.
    -- Not when these lines just reached a step, which said it already.
    local held = #debugStore.lines
    if held >= DEBUG_STEPS[2] and debugStore.told == toldBefore then
        DebugSayFull(held >= DEBUG_CAP and TEXT_LOG_FULL or DebugPercentText(math.floor(held * 100 / DEBUG_CAP)))
    end
end

-- Called at login once the features saved on have started: the header gets
-- the ones running, in its own slot, so it stays the first line of its session.
local function DebugSessionFeatures()
    local slot, line = headerSlot, headerLine
    headerSlot, headerLine = nil, nil
    if not (slot and debugStore and type(line) == "string" and debugStore.lines[slot] == line) then return end
    local stamp = line:match("^(%S+) ")
    if not stamp then return end
    local text = stamp .. " core: " .. SESSION_MARK .. DebugHeader()
    if #text > DEBUG_LINE_MAX then text = text:sub(1, DEBUG_LINE_MAX) end
    debugStore.lines[slot] = text
end

function PE:SetDebug(on)
    if not debugStore then return end
    on = on and true or false
    if on == PE.debugOn then return end
    if not on then PE:Debug("core", "debug log switched off") end
    debugStore.on = on
    PE.debugOn = on
    DebugWatchFights()
    if on then
        ResetDebugSession()
        PE:Debug("core", SWITCHED_ON_MARK .. DebugHeader())
        DebugLayoutLine() -- as at login (DebugSessionStart): the log is whole from now on
    end
    self:RefreshSettings()
end

---------------------------------------------------------------------------
-- Error log (newest first). Kept in memory until the saved variables are
-- loaded, then merged into PE.db.errors.
---------------------------------------------------------------------------

PE.errors = {}
local announced = {} -- [moduleKey] = true: one chat line per feature per session
local inLogError = false

local function ShortPath(text)
    text = text:gsub("Interface[/\\]+AddOns[/\\]+", "")
    return text
end

local function TrimStack(stack, most)
    if type(stack) ~= "string" then return "" end
    local out, n = {}, 0
    for line in stack:gmatch("[^\r\n]+") do
        line = ShortPath(line:gsub("^%s+", ""))
        if line ~= "" then
            n = n + 1
            out[n] = line:sub(1, 160)
            if n >= (most or 4) then break end
        end
    end
    return table.concat(out, "\n")
end

function PE:ModuleLabel(key)
    local mod = key and self.modules[key]
    if mod and type(mod.label) == "string" then return mod.label end
    return CORE_LABEL
end

local function LogErrorBody(moduleKey, msg, stack)
    if type(moduleKey) ~= "string" or moduleKey == "" then moduleKey = "core" end
    msg = ShortPath(tostring(msg)):sub(1, 300)
    -- A refused action keeps eight lines: the game's callers are what says
    -- where it came from (0.16.1).
    stack = TrimStack(stack, moduleKey == "blocked" and 8 or 4)
    PE.errorSerial = PE.errorSerial + 1
    if PE.debugOn then PE:Debug(moduleKey, "ERROR " .. msg) end

    local list, now, isNew, entry = PE.errors, time(), true, nil
    for i = 1, #list do
        local e = list[i]
        if type(e) == "table" and e.module == moduleKey and e.msg == msg then
            e.count = (tonumber(e.count) or 1) + 1
            e.last = now
            -- A refused action shows its newest stack: an entry saved by 0.16.0
            -- holds only the recorder's own lines.
            if moduleKey == "blocked" and stack ~= "" then e.stack = stack end
            if i > 1 then
                tremove(list, i)
                tinsert(list, 1, e)
            end
            isNew = false
            entry = e
            break
        end
    end
    if isNew then
        entry = { module = moduleKey, msg = msg, stack = stack, count = 1, last = now }
        tinsert(list, 1, entry)
        for i = #list, ERROR_CAP + 1, -1 do list[i] = nil end
    end

    if not announced[moduleKey] and moduleKey ~= "blocked" then
        announced[moduleKey] = true
        PE:Print(PE:ModuleLabel(moduleKey) .. " hit a problem. See Settings, Help tab.")
    end
    -- Only a new entry asks for a redraw (a handler failing many times a
    -- second must not), and RefreshSettings itself only marks the panel as
    -- needing one redraw on the next frame.
    if isNew and PE.RefreshSettings then PE:RefreshSettings() end
    return entry
end

-- Returns the log entry (nil if it could not be written).
function PE:LogError(moduleKey, msg, stack)
    if inLogError then return end
    inLogError = true
    local ok, entry = pcall(LogErrorBody, moduleKey, msg, stack)
    inLogError = false
    if ok then return entry end
end

function PE:ClearErrors()
    local list = self.errors
    for i = #list, 1, -1 do list[i] = nil end
    self:RefreshSettings()
end

-- Chat fallback for when the panel itself cannot open.
function PE:PrintErrors()
    local list = self.errors
    if #list == 0 then
        self:Print("No errors recorded.")
        return
    end
    for i = 1, math.min(#list, 5) do
        local e = list[i]
        if type(e) == "table" then
            self:Print(self:ModuleLabel(e.module) .. " (x" .. tostring(e.count or 1) .. "): " .. tostring(e.msg))
        end
    end
end

---------------------------------------------------------------------------
-- Protected calls
---------------------------------------------------------------------------

local errorHandlers = {}

local function ErrorHandlerFor(key)
    if type(key) ~= "string" or key == "" then key = "core" end
    local handler = errorHandlers[key]
    if not handler then
        -- A handler failing many times a second (a tick, a busy event) must
        -- stay cheap: the same error again within a second only counts up
        -- on the entry already at the top of the log, with no stack read.
        local lastErr, lastAt, lastEntry
        handler = function(err)
            if issecretvalue and issecretvalue(err) then
                err = "(an error message the game hides from addons)"
            end
            local now = GetTime and GetTime() or time()
            if lastEntry and err == lastErr and type(err) == "string"
                    and now - lastAt < 1 and PE.errors[1] == lastEntry then
                lastEntry.count = (tonumber(lastEntry.count) or 1) + 1
                lastEntry.last = time()
                PE.errorSerial = PE.errorSerial + 1
                return err
            end
            local stack
            if debugstack then
                local ok, text = pcall(debugstack, 2)
                if ok then stack = text end
            end
            lastEntry = PE:LogError(key, err, stack)
            lastErr, lastAt = err, now
            return err
        end
        errorHandlers[key] = handler
    end
    return handler
end
PE.ErrorHandlerFor = ErrorHandlerFor

local coreHandler = ErrorHandlerFor("core")

---------------------------------------------------------------------------
-- Measuring (a testing aid, asleep unless another addon starts it)
--
-- Nothing in this addon calls PE:StartMeasure, so for a player `measuring`
-- stays false and each protected run below costs one test of it. While it is
-- on, every run through PE:Safe, PE:Wrap, mod:Safe, mod:After and the event
-- dispatcher is timed with debugprofilestop and added up by feature key:
--   counters[key] = { ms =, calls =, max =, events = { [event] = { ms =, calls = } } }
--   counters["*"] = { ms =, calls =, max = }   outermost runs only
-- `events` is there only for keys the event dispatcher has timed. A run inside
-- another run is counted under both keys, and once in "*". Nothing is saved:
-- after a reload measuring is off and the counters start from zero.
---------------------------------------------------------------------------

local measuring = false
local measureClock, measureCounters, measureTotal
local measureDepth = 0

-- Ends a timed run and passes on what xpcall returned.
local function MeasureEnd(key, event, startedAt, ...)
    local ms = measureClock() - startedAt
    measureDepth = measureDepth - 1
    local entry = measureCounters[key]
    if not entry then
        entry = { ms = 0, calls = 0, max = 0 }
        measureCounters[key] = entry
    end
    entry.ms = entry.ms + ms
    entry.calls = entry.calls + 1
    if ms > entry.max then entry.max = ms end
    if event then
        local events = entry.events
        if not events then
            events = {}
            entry.events = events
        end
        local byEvent = events[event]
        if not byEvent then
            byEvent = { ms = 0, calls = 0 }
            events[event] = byEvent
        end
        byEvent.ms = byEvent.ms + ms
        byEvent.calls = byEvent.calls + 1
    end
    if measureDepth == 0 then
        measureTotal.ms = measureTotal.ms + ms
        measureTotal.calls = measureTotal.calls + 1
        if ms > measureTotal.max then measureTotal.max = ms end
    end
    return ...
end

-- xpcall(fn, handler, ...) with the run timed; only called while measuring.
-- xpcall always returns, so the depth goes back down after an error too.
local function MeasuredCall(key, event, fn, handler, ...)
    measureDepth = measureDepth + 1
    return MeasureEnd(key, event, measureClock(), xpcall(fn, handler, ...))
end

-- Returns the counters, or nil if this client has no debugprofilestop.
-- Calling it again returns the same table with its numbers kept.
function PE:StartMeasure()
    if not measuring then
        local clock = debugprofilestop
        if type(clock) ~= "function" then return nil end
        measureClock = clock
        if not measureCounters then
            measureTotal = { ms = 0, calls = 0, max = 0 }
            measureCounters = { ["*"] = measureTotal }
        end
        measuring = true
    end
    return measureCounters
end

function PE:StopMeasure()
    measuring = false
end

-- The counters, or nil if measuring was never started this session.
function PE:MeasureCounters()
    return measureCounters
end

local function MeasureKey(key)
    if type(key) ~= "string" or key == "" then return "core" end
    return key
end

-- PE:Safe(moduleKey, fn, ...) -> ok, results...
function PE:Safe(key, fn, ...)
    if type(fn) ~= "function" then return false end
    if measuring then return MeasuredCall(MeasureKey(key), nil, fn, ErrorHandlerFor(key), ...) end
    return xpcall(fn, ErrorHandlerFor(key), ...)
end

local function PassResults(ok, ...)
    if ok then return ... end
end

-- PE:Wrap(moduleKey, fn) -> function that runs fn inside xpcall
function PE:Wrap(key, fn)
    if type(fn) ~= "function" then return function() end end
    local handler = ErrorHandlerFor(key)
    key = MeasureKey(key)
    return function(...)
        if measuring then return PassResults(MeasuredCall(key, nil, fn, handler, ...)) end
        return PassResults(xpcall(fn, handler, ...))
    end
end

---------------------------------------------------------------------------
-- Combat
---------------------------------------------------------------------------

function PE:InCombat()
    return (InCombatLockdown and InCombatLockdown()) and true or false
end

-- True while the game's Gamepad UI (its controller style) is in use.
function PE:GamepadUI()
    if not (C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
            and Enum and Enum.InputDeviceInterfaceType) then
        return false
    end
    local ok, style = pcall(C_InputInterfaceStyle.GetCurrentStyle)
    -- The hidden test first: a hidden value is never compared, not even with nil.
    if not ok or (issecretvalue and issecretvalue(style)) or style == nil then return false end
    return style == Enum.InputDeviceInterfaceType.Gamepad
end

-- 0.24.0 (row b24StepAside): "on", "off", or "unknown" when the style cannot be read (the API
-- missing, an error, nothing, or a hidden value), which PE:GamepadUI() reads as off. The step
-- aside does nothing on "unknown", so a controller player's screen is not put away on a guess.
-- C_InputInterfaceStyle.GetCurrentStyle: InputInterfaceStyleDocumentation.lua:11-18.
function PE:GamepadUIState()
    if not (C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
            and Enum and Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad ~= nil) then
        return "unknown"
    end
    local ok, style = pcall(C_InputInterfaceStyle.GetCurrentStyle)
    if not ok or (issecretvalue and issecretvalue(style)) or style == nil then return "unknown" end
    return style == Enum.InputDeviceInterfaceType.Gamepad and "on" or "off"
end

-- Blizzard's controller navigation does not ask InCombatLockdown: it asks
-- whether the "Combat" addon restriction is active
-- (Blizzard_GamepadSmartNavigation/SecureHelper.lua), which can be so when
-- lockdown is not (0.0.7 on the device: a block from opening the chat box
-- with no fight going by InCombatLockdown). True if either says so.
function PE:CombatRestricted()
    if self:InCombat() then return true end
    if not (C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive
            and Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Combat ~= nil) then
        return false
    end
    local ok, active = pcall(C_RestrictedActions.IsAddOnRestrictionActive, Enum.AddOnRestrictionType.Combat)
    if not ok then return false end
    if issecretvalue and issecretvalue(active) then return true end
    return active and true or false
end

local combatOrder, combatFns = {}, {} -- pending RunOutOfCombat calls

local function KeyOwner(key)
    if type(key) ~= "string" then return "core" end
    if PE.modules[key] then return key end
    local prefix = key:match("^([%w_]+)[:%.]")
    if prefix and PE.modules[prefix] then return prefix end
    return "core"
end

function PE:RunOutOfCombat(key, fn)
    if fn == nil and type(key) == "function" then fn = key end -- PE:RunOutOfCombat(fn)
    if type(fn) ~= "function" then return end
    if key == nil then key = fn end
    if not self:InCombat() then
        combatFns[key] = nil
        xpcall(fn, ErrorHandlerFor(KeyOwner(key)))
        return
    end
    local waiting = combatFns[key] ~= nil
    if not waiting then combatOrder[#combatOrder + 1] = key end
    combatFns[key] = fn
    -- 0.31.0 (§6): one line when a key starts to wait (not for each new ask while it waits), and
    -- not when the last such line this session named the same key. "fight over, running: ..."
    -- still names every one that ran.
    if not waiting and PE.debugOn and type(key) == "string" and PE:DebugNews("held", key) then
        PE:Debug("core", "held for after the fight: " .. key)
    end
end

local function FlushCombatQueue()
    if #combatOrder == 0 then return end
    if PE:InCombat() then
        -- Should not happen at PLAYER_REGEN_ENABLED; try again shortly.
        if C_Timer and C_Timer.After then C_Timer.After(0.5, FlushCombatQueue) end
        return
    end
    local order, fns = combatOrder, combatFns
    combatOrder, combatFns = {}, {}
    for i = 1, #order do
        local key = order[i]
        -- A key can be listed twice (run at once between the lockdown ending and
        -- this event, then queued again in a new fight): it runs once.
        local fn = fns[key]
        fns[key] = nil
        if fn then
            if PE.debugOn and type(key) == "string" then PE:Debug("core", "fight over, running: " .. key) end
            xpcall(fn, ErrorHandlerFor(KeyOwner(key)))
        end
    end
end

---------------------------------------------------------------------------
-- Events: one hidden frame for everything
---------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local coreOwn = {}       -- [event] = true: core itself needs it
local coreHandlers = {}  -- [event] = { { key =, fn = }, ... } for the other core files
local eventUsers = {}    -- [event] = { [mod] = handler }
local eventOrder = {}    -- [event] = the modules holding it, in module order; made when first needed, dropped on any change
local S = {}             -- [mod] = private state
setmetatable(S, { __mode = "k" })

-- Returns true, or false plus a reason. An event name this client does not
-- know either raises or is quietly refused, depending on the client; both
-- end up here as "false".
local function FrameRegister(event)
    local ok, err = pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok then return false, err end
    if eventFrame.IsEventRegistered then
        local asked, registered = pcall(eventFrame.IsEventRegistered, eventFrame, event)
        if asked and not registered then return false, "the game did not accept it" end
    end
    return true
end

local function EventNeeded(event)
    if coreOwn[event] then return true end
    local list = coreHandlers[event]
    if list then
        for i = 1, #list do
            if list[i].fn then return true end
        end
    end
    local users = eventUsers[event]
    return users ~= nil and next(users) ~= nil
end

local function FrameUnregisterIfUnused(event)
    if not EventNeeded(event) then
        pcall(eventFrame.UnregisterEvent, eventFrame, event)
    end
end

-- The start of a fight and changes of the game's addon restrictions are only
-- listened for while the debug log is on.
DebugWatchFights = function()
    if PE.debugOn then
        coreOwn.PLAYER_REGEN_DISABLED = true
        FrameRegister("PLAYER_REGEN_DISABLED")
        coreOwn.ADDON_RESTRICTION_STATE_CHANGED = true
        FrameRegister("ADDON_RESTRICTION_STATE_CHANGED")
    else
        coreOwn.PLAYER_REGEN_DISABLED = nil
        FrameUnregisterIfUnused("PLAYER_REGEN_DISABLED")
        coreOwn.ADDON_RESTRICTION_STATE_CHANGED = nil
        FrameUnregisterIfUnused("ADDON_RESTRICTION_STATE_CHANGED")
    end
end

-- For Core/UI/Hub/Settings only (modules use mod:RegisterEvent), and for a
-- module's one check at login while it is off (Controller layout), which
-- unregisters as soon as that check has run.
-- fn(event, ...) runs inside xpcall whether or not any module is enabled.
function PE:RegisterCoreEvent(event, key, fn)
    if type(event) ~= "string" or type(fn) ~= "function" then return false end
    local list = coreHandlers[event]
    if not list then
        list = {}
        coreHandlers[event] = list
    end
    for i = 1, #list do
        if list[i].key == key then
            list[i].fn = fn
            return FrameRegister(event)
        end
    end
    list[#list + 1] = { key = key, fn = fn }
    local ok, err = FrameRegister(event)
    if not ok then self:LogError("core", "Event " .. event .. " is not available: " .. tostring(err)) end
    return ok
end

function PE:UnregisterCoreEvent(event, key)
    local list = coreHandlers[event]
    if not list then return end
    for i = 1, #list do
        if list[i].key == key then list[i].fn = nil end
    end
    FrameUnregisterIfUnused(event)
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

local function DeepCopy(value, depth)
    if type(value) ~= "table" then return value end
    depth = depth or 0
    local copy = {}
    if depth > 8 then return copy end
    for k, v in pairs(value) do copy[k] = DeepCopy(v, depth + 1) end
    return copy
end

local function AttachOptions(mod)
    local db = PE.db
    if not db then return end
    local opts = db.options[mod.key]
    if type(opts) ~= "table" then
        opts = {}
        db.options[mod.key] = opts
    end
    if type(mod.defaults) == "table" then
        for k, v in pairs(mod.defaults) do
            if opts[k] == nil then opts[k] = DeepCopy(v) end
        end
    end
    mod.opts = opts
end

-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42.md, section 7): the batch switches of 0.22.0 to 0.25.0
-- that were built in at 0.26.0 have no code behind them any more, and one more saved key has no
-- reader. Their saved values are dropped at every load (a saved table of an older version still
-- holds them), once the saved options are attached and before any feature reads them.
-- saved-key drop begins
local DROPPED_KEYS = {
    "b22Empty", "b22Arrows", "b22Dpad", "b22Strip", "b22Marks", "b22Menu", "b22More", "b22OwnLayout", "b22Panels", "b22Mount",
    "b23Options", "b23Wheels", "b23Rest",
    "b24Questie", "b24Combo", "b24Happy", "b24Aggro", "b24Elite", "b24PvP", "b24Marks", "b24Cast", "b24PetPower", "b24Totems",
    "b24States", "b24Debuffs", "b24BarsHigh",
    "b25Raid", "b25Timers", "b25Debuffs", "b25Map", "b25Text", "b25Marks", "b25ChatFight",
    "b22BarsSide",
}
-- saved-key drop ends
-- 0.31.0 (§3): switches that were removed whole. Their saved On/Off (db.enabled) and their saved
-- options (db.options) are dropped at every load. Both are account-wide; no character keeps a copy.
local DROPPED_SWITCHES = { "fadePlates" }
-- 0.31.0 (§5): three chat rows that are gone (A only, the fight notice, the stuck check). Nothing
-- reads their saved values any more, so they are dropped from the Quick Menu's saved options
-- (db.options.chat, account-wide) at every load.
local DROPPED_CHAT_KEYS = { "c28AOnly", "c28Fight", "c28Stuck" }
local function DropBatchKeys()
    local db = PE.db
    if type(db) ~= "table" then return end
    for _, key in ipairs(DROPPED_SWITCHES) do
        if type(db.enabled) == "table" then db.enabled[key] = nil end
        if type(db.options) == "table" then db.options[key] = nil end
    end
    local options = db.options
    local chat = type(options) == "table" and options.chat
    if type(chat) == "table" then
        for _, key in ipairs(DROPPED_CHAT_KEYS) do chat[key] = nil end
    end
    local saved = type(options) == "table" and options.ctrlLayout
    if type(saved) ~= "table" then return end
    for _, key in ipairs(DROPPED_KEYS) do saved[key] = nil end
end

local function MergeErrors(saved)
    -- Errors caught before the saved variables loaded are newer than the saved ones.
    local merged, index = {}, {}
    local function add(e)
        if type(e) ~= "table" or type(e.msg) ~= "string" then return end
        local moduleKey = type(e.module) == "string" and e.module or "core"
        local id = moduleKey .. "\n" .. e.msg
        local have = index[id]
        if have then
            have.count = (tonumber(have.count) or 1) + (tonumber(e.count) or 1)
        elseif #merged < ERROR_CAP then
            local entry = {
                module = moduleKey,
                msg = e.msg,
                stack = type(e.stack) == "string" and e.stack or "",
                count = tonumber(e.count) or 1,
                last = tonumber(e.last) or 0,
            }
            merged[#merged + 1] = entry
            index[id] = entry
        end
    end
    for _, e in ipairs(PE.errors) do add(e) end
    if type(saved) == "table" then
        for i = 1, #saved do add(saved[i]) end
    end
    return merged
end

-- The saved list of other errors, kept only as far as it is usable.
local function CleanOtherErrors(saved)
    local out = {}
    if type(saved) ~= "table" then return out end
    for i = 1, #saved do
        local e = saved[i]
        if type(e) == "table" and type(e.msg) == "string" and type(e.source) == "string" and #out < OTHER_ERROR_CAP then
            out[#out + 1] = {
                source = e.source,
                msg = e.msg,
                stack = type(e.stack) == "string" and e.stack or "",
                count = tonumber(e.count) or 1,
                last = tonumber(e.last) or 0,
                refusal = e.refusal == true or nil, -- 0.30.8: another addon's refused action (ErrorCatcher.lua)
            }
        end
    end
    return out
end

-- This character's own saved table (PocketEssentialsCharDB, the TOC's
-- SavedVariablesPerCharacter), as PE.charDB. Read again on every call: the
-- game sets it just before ADDON_LOADED, which calls this once more.
local function InitCharDB()
    local charDB = _G.PocketEssentialsCharDB
    if type(charDB) ~= "table" then
        charDB = {}
        _G.PocketEssentialsCharDB = charDB
    end
    PE.charDB = charDB
end

local function InitDB()
    InitCharDB()
    if PE.db then return end
    local db = _G.PocketEssentialsDB
    if type(db) ~= "table" then
        db = {}
        _G.PocketEssentialsDB = db
    end
    if type(db.version) ~= "number" then db.version = 1 end
    if type(db.enabled) ~= "table" then db.enabled = {} end
    if type(db.options) ~= "table" then db.options = {} end
    if type(db.defaultsApplied) ~= "table" then db.defaultsApplied = {} end
    if type(db.ui) ~= "table" then db.ui = {} end
    if not SIZES[db.ui.size] then db.ui.size = "medium" end
    if type(db.ui.hubPos) ~= "string" then db.ui.hubPos = "LEFT" end
    if type(db.ui.moved) ~= "table" then db.ui.moved = {} end -- "Move on screen" offsets, by piece
    -- 0.30.0 (Auto.lua): the automations the game refused, key -> the addon version that saw the
    -- refusal. An entry from another version, or one that is not a version string, is dropped.
    if type(db.autoRefused) ~= "table" then db.autoRefused = {} end
    do
        local version = AddonVersion()
        for key, seen in pairs(db.autoRefused) do
            if type(key) ~= "string" or type(seen) ~= "string" or seen ~= version then db.autoRefused[key] = nil end
        end
    end
    db.errors = MergeErrors(db.errors)
    PE.errors = db.errors
    -- Catch all errors (ErrorCatcher.lua): other addons' and the game's errors,
    -- newest first, and the count of the game's Lua warnings.
    db.otherErrors = CleanOtherErrors(db.otherErrors)
    if type(db.luaWarnings) ~= "number" or db.luaWarnings < 0 then db.luaWarnings = 0 end
    local dbg = db.debug
    if type(dbg) ~= "table" then
        dbg = {}
        db.debug = dbg
    end
    if type(dbg.lines) ~= "table" then dbg.lines = {} end
    local lines, nextSlot = dbg.lines, dbg.next
    local n = #lines
    -- 0.30.8: a saved log loads as it is (a 6,000 line one from 0.30.7 too), the ring that
    -- wrapped included. Only a `next` that is not a slot of this list is put right.
    local isSlot = type(nextSlot) == "number" and nextSlot >= 1 and nextSlot % 1 == 0 and nextSlot <= n + 1
    if isSlot and nextSlot <= n and n ~= DEBUG_CAP then
        -- A ring of another size that wrapped (3,000 lines until 0.16.3): the oldest line
        -- is at `next`. Put in order once, oldest first.
        local ordered = {}
        for age = 0, n - 1 do ordered[#ordered + 1] = lines[(nextSlot - 1 + age) % n + 1] end
        lines = ordered
        dbg.lines = lines
        nextSlot = #lines + 1
    elseif not isSlot then
        nextSlot = n + 1
    end
    if #lines > DEBUG_CAP then
        -- Longer than the cap, which this version never saves: the newest lines stay.
        local kept, from = {}, #lines - DEBUG_CAP
        for i = 1, DEBUG_CAP do kept[i] = lines[from + i] end
        lines = kept
        dbg.lines = lines
        nextSlot = 1
    end
    if nextSlot > DEBUG_CAP then nextSlot = 1 end -- full: the next line takes slot 1
    dbg.next = nextSlot
    -- The steps already said (0 to 4): anything else becomes what fits the lines held.
    local told = dbg.told
    if type(told) ~= "number" or told < 0 or told > DEBUG_FULL or told % 1 ~= 0 then
        dbg.told = DebugToldFor(#lines)
    end
    debugNextStep = DebugStepAfter(dbg.told)
    -- The last section marked (PE:MarkSection): a whole number, or nothing.
    if type(dbg.section) ~= "number" or dbg.section < 1 or dbg.section % 1 ~= 0 then dbg.section = nil end
    -- The last flag (PE:Flag), kept the same way.
    if type(dbg.flag) ~= "number" or dbg.flag < 1 or dbg.flag % 1 ~= 0 then dbg.flag = nil end
    dbg.on = dbg.on == true
    -- 0.26.0 (C1): a test build switches the log on by itself, once for each addon version
    -- (testOn remembers the version), so a player who then switches it off stays off.
    if type(dbg.testOn) ~= "string" then dbg.testOn = nil end
    if PE.TEST_BUILD == true then
        local version = AddonVersion()
        if version and dbg.testOn ~= version then
            dbg.testOn = version
            dbg.on = true
        end
    elseif dbg.testOn then
        -- 0.26.0 (H1): a release that finds the mark a test build left switches the log off
        -- once and forgets the mark. The lines stay, so the player can still save or empty
        -- them. A player who switches the log on again afterwards keeps it on.
        dbg.testOn = nil
        dbg.on = false
    end
    debugStore = dbg
    PE.debugOn = dbg.on
    PE.db = db
    for _, mod in ipairs(PE.moduleList) do AttachOptions(mod) end
    DropBatchKeys()
end

local function EnsureDB()
    if PE.db then return end
    xpcall(InitDB, coreHandler)
    if PE.db then return end
    -- Last resort: settings work for this session but will not be saved.
    if type(PE.charDB) ~= "table" then PE.charDB = {} end
    PE.db = {
        version = 1, enabled = {}, options = {},
        ui = { size = "medium", hubPos = "LEFT", moved = {} },
        errors = PE.errors, otherErrors = {}, luaWarnings = 0,
    }
    for _, mod in ipairs(PE.moduleList) do pcall(AttachOptions, mod) end
    pcall(DropBatchKeys)
end

---------------------------------------------------------------------------
-- Default On, once (0.29.0)
---------------------------------------------------------------------------

-- Switches `key` On the first time `marker` is seen, and only if the player never touched it
-- (no saved On or Off). The marker is saved at once, so a player who later switches the key Off
-- keeps it Off at every login after. `key` is a feature or tweak key in db.enabled (tweaks live
-- there too). Returns true when it switched the key On. Run at login before the features start.
function PE:DefaultOnOnce(key, marker)
    local db = self.db
    if type(db) ~= "table" or type(key) ~= "string" or type(marker) ~= "string" then return false end
    if type(db.defaultsApplied) ~= "table" then db.defaultsApplied = {} end
    if db.defaultsApplied[marker] then return false end
    db.defaultsApplied[marker] = true
    if type(db.enabled) == "table" and db.enabled[key] == nil then
        db.enabled[key] = true
        return true
    end
    return false
end

-- 0.35.0: a new default for an option, applied once. Every default is written into the saved table
-- at load, so a saved `old` cannot be told from "never chosen": the first time `marker` is seen it
-- becomes `new`; any other saved value is kept. The marker is saved at once, so a player who
-- chooses `old` afterwards keeps it. Run at login after the options are attached, before the
-- features start. Returns true when it changed the value.
function PE:DefaultValueOnce(modKey, optKey, old, new, marker)
    local db = self.db
    if type(db) ~= "table" or type(marker) ~= "string" then return false end
    if type(db.defaultsApplied) ~= "table" then db.defaultsApplied = {} end
    if db.defaultsApplied[marker] then return false end
    db.defaultsApplied[marker] = true
    local opts = type(db.options) == "table" and db.options[modKey]
    if type(opts) == "table" and opts[optKey] == old then
        opts[optKey] = new
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- Modules
---------------------------------------------------------------------------

local function UnregisterAllEvents(mod)
    local st = S[mod]
    if not st then return end
    for event in pairs(st.events) do
        st.events[event] = nil
        local users = eventUsers[event]
        if users then users[mod] = nil end
        eventOrder[event] = nil
        FrameUnregisterIfUnused(event)
    end
end

local function Deactivate(mod, callDisable)
    local st = S[mod]
    st.enabled = false
    if callDisable and type(mod.OnDisable) == "function" then
        st.busy = true
        xpcall(mod.OnDisable, st.handler, mod)
        st.busy = false
    end
    st.active = false
    st.offCount = st.offCount + 1 -- cancels this module's pending mod:After timers
    UnregisterAllEvents(mod)
end

local function EnableModule(mod)
    local st = S[mod]
    if not st or st.dead then return false end
    if st.enabled then return true end
    if st.busy then return false end
    if mod.requiresQuestieDB and not PE.hasQuestieDB then return false end
    if PE:ModuleBlockedReason(mod) then return false end
    st.failed = nil
    -- Only with a feature on can a block be ours; nothing is hooked before.
    if PE.WatchBlockedMessage then PE.WatchBlockedMessage() end
    st.active = true -- events may be registered and delivered from here on
    local ok = true
    if type(mod.OnEnable) == "function" then
        st.busy = true
        ok = xpcall(mod.OnEnable, st.handler, mod)
        st.busy = false
    end
    if ok then
        st.enabled = true
        if PE.debugOn then PE:Debug(mod.key, "feature on") end
        return true
    end
    if PE.debugOn then PE:Debug(mod.key, "feature failed to start") end
    -- OnEnable failed part-way: let the module undo what it did, drop its
    -- events, and remember the failure for the panel.
    st.failed = true
    Deactivate(mod, true)
    return false
end

local function DisableModule(mod)
    local st = S[mod]
    if not st or st.dead then return end
    if st.busy then return end
    st.failed = nil
    if st.enabled then
        Deactivate(mod, true)
        if PE.debugOn then PE:Debug(mod.key, "feature off") end
    end
end

local Methods = {}

function Methods:IsEnabled()
    local st = S[self]
    return st ~= nil and st.enabled == true
end

function Methods:RegisterEvent(event, handler)
    local st = S[self]
    if not st or st.dead or type(event) ~= "string" then return false end
    if handler == nil then handler = event end -- method named after the event
    if type(handler) ~= "function" and type(handler) ~= "string" then return false end
    local ok, err = FrameRegister(event)
    if not ok then
        PE:LogError(st.key, "Event " .. event .. " is not available on this client: " .. tostring(err))
        return false
    end
    local users = eventUsers[event]
    if not users then
        users = {}
        eventUsers[event] = users
    end
    users[self] = handler
    eventOrder[event] = nil
    st.events[event] = true
    return true
end

function Methods:UnregisterEvent(event)
    local st = S[self]
    if not st or type(event) ~= "string" then return end
    st.events[event] = nil
    local users = eventUsers[event]
    if users then users[self] = nil end
    eventOrder[event] = nil
    FrameUnregisterIfUnused(event)
end

function Methods:Wrap(fn)
    local st = S[self]
    return PE:Wrap(st and st.key or "core", fn)
end

function Methods:Safe(fn, ...)
    local st = S[self]
    if type(fn) ~= "function" then return false end
    if measuring then
        return MeasuredCall(st and st.key or "core", nil, fn, st and st.handler or coreHandler, ...)
    end
    return xpcall(fn, st and st.handler or coreHandler, ...)
end

function Methods:After(seconds, fn)
    local st = S[self]
    if type(fn) ~= "function" or not (C_Timer and C_Timer.After) then return end
    local handler = st and st.handler or coreHandler
    local offCount = st and st.offCount
    local ok, err = pcall(C_Timer.After, tonumber(seconds) or 0, function()
        -- Skipped if the module was switched off (or off and on again) meanwhile.
        if st and st.offCount ~= offCount then return end
        if measuring then
            MeasuredCall(st and st.key or "core", nil, fn, handler)
            return
        end
        xpcall(fn, handler)
    end)
    if not ok then PE:LogError(st and st.key or "core", err) end
end

function Methods:Print(text)
    PE:Print(text)
end

function Methods:RequestReload(reason)
    local st = S[self]
    local key = st and st.key or "core"
    reason = (type(reason) == "string" and reason ~= "") and reason or "A reload is needed to finish this change."
    local list = PE.reloadReasons
    local entry
    for _, r in ipairs(list) do
        if r.key == key then entry = r end
    end
    if not entry then
        entry = { key = key }
        tinsert(list, entry)
    end
    entry.label, entry.reason = PE:ModuleLabel(key), reason -- one pending reason per module
    PE:RefreshSettings()
end

-- Withdraws this module's pending reload request, if any.
function Methods:CancelReload()
    local st = S[self]
    local key = st and st.key or "core"
    local list = PE.reloadReasons
    for i = #list, 1, -1 do
        if list[i].key == key then tremove(list, i) end
    end
    PE:RefreshSettings()
end

function Methods:RefreshPanel()
    PE:RefreshSettings()
end

local function SortModules(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.key < b.key
end

local function RegisterBody(self, def)
    for name, fn in pairs(Methods) do def[name] = fn end

    local key = def.key
    local st = { events = {}, offCount = 0, enabled = false, active = false }
    S[def] = st
    if type(key) ~= "string" or key == "" then
        st.dead, st.key = true, "core"
        st.handler = coreHandler
        self:LogError("core", "A feature file registered without a key and was ignored.")
        return def
    end
    st.key = key
    st.handler = ErrorHandlerFor(key)
    if self.modules[key] then
        st.dead = true
        self:LogError("core", "Two features use the key '" .. key .. "'. The second one was ignored.")
        return def
    end

    if type(def.label) ~= "string" or def.label == "" then def.label = key end
    if type(def.desc) ~= "string" then def.desc = "" end
    if type(def.order) ~= "number" then def.order = 1000 end
    self.modules[key] = def
    tinsert(self.moduleList, def)
    tsort(self.moduleList, SortModules)
    for event in pairs(eventOrder) do eventOrder[event] = nil end

    if self.db then
        pcall(AttachOptions, def)
        pcall(DropBatchKeys)
    end
    if self.loggedIn then
        -- Registered late (not at file load): catch up.
        if type(def.OnLoad) == "function" then xpcall(def.OnLoad, st.handler, def) end
        if self.db and self.db.enabled[key] == true then EnableModule(def) end
        self:RefreshSettings()
    end
    return def
end

-- Never raises: a broken registration must not stop the rest of that file
-- from loading, so the caller always gets a table with the module methods.
function PE:RegisterModule(def)
    if type(def) ~= "table" then def = {} end
    local ok, err = pcall(RegisterBody, self, def)
    if not ok then
        self:LogError(type(def.key) == "string" and def.key or "core", err)
        for name, fn in pairs(Methods) do
            if rawget(def, name) == nil then pcall(rawset, def, name, fn) end
        end
        if not S[def] then
            S[def] = { events = {}, offCount = 0, enabled = false, active = false, dead = true, key = "core", handler = coreHandler }
        end
    end
    return def
end

function PE:GetModule(key)
    return key ~= nil and self.modules[key] or nil
end

function PE:IsModuleEnabled(key)
    local mod = key ~= nil and self.modules[key]
    local st = mod and S[mod]
    return (st and st.enabled == true) or false
end

function PE:IsModuleSavedOn(key)
    return (self.db ~= nil and self.db.enabled[key] == true) or false
end

-- Why a feature cannot be switched on right now, or nil. A module may give
-- `blocked = function(mod) -> text or nil` (Catch all errors: another error
-- addon is loaded); the text is shown under its name.
function PE:ModuleBlockedReason(mod)
    -- 0.24.0 (row b24StepAside): a screen part waits while the game's Gamepad UI is off.
    if type(mod) == "table" and self.SCREEN_PARTS[mod.key] and self:SteppedAside() then return self.TEXT_STEPPED_ASIDE end
    if type(mod) ~= "table" or type(mod.blocked) ~= "function" then return nil end
    local st = S[mod]
    local ok, reason = xpcall(mod.blocked, st and st.handler or coreHandler, mod)
    if ok and type(reason) == "string" and reason ~= "" then return reason end
    return nil
end

-- For the panel: "on", "off", "failed" (saved on, OnEnable hit an error),
-- "blocked" (needs QuestieDB, or the module's own `blocked` says why) or, 0.24.0,
-- "aside" (a screen part waiting while stepped aside: its switch still saves). Second
-- value is a plain-language detail.
function PE:GetModuleState(key)
    local mod = key ~= nil and self.modules[key]
    local st = mod and S[mod]
    if not st then return "off" end
    if mod.requiresQuestieDB and self.loggedIn and not self.hasQuestieDB then
        local reason = self.questieDBReason
        -- 0.24.0: the reason also says where to get QuestieDB.
        if type(reason) == "string" then reason = reason .. PE.QUESTIE_TEXT.where end
        return "blocked", reason
    end
    -- 0.24.0 (row b24StepAside): a screen part waiting for the Gamepad UI. Its switch can still
    -- be tapped (the saved value changes; the part starts at the step back), and shows that value.
    if not st.enabled and self.SCREEN_PARTS[key] and self:SteppedAside() then
        return "aside", self.TEXT_STEPPED_ASIDE
    end
    if not st.enabled then
        local reason = self:ModuleBlockedReason(mod)
        if reason then return "blocked", reason end
    end
    if st.enabled then return "on" end
    if st.failed and self:IsModuleSavedOn(key) then return "failed" end
    return "off"
end

-- What a feature's switch shows: label, style, state, detail. One place for
-- the settings window and the setup guide, so the two always agree.
function PE:GetModuleSwitch(key)
    local state, detail = self:GetModuleState(key)
    if state == "aside" then
        if self:IsModuleSavedOn(key) then return "ON", "on", state, detail end
        return "OFF", "off", state, detail
    end
    if state == "blocked" then return "OFF", "disabled", state, detail end
    if state == "on" then return "ON", "on", state, detail end
    if state == "failed" then return "PROBLEM", "warn", state, detail end
    return "OFF", "off", state, detail
end

function PE:SetModuleEnabled(key, on)
    local mod = key ~= nil and self.modules[key]
    if not mod then return false end
    EnsureDB()
    on = on and true or false
    self.db.enabled[key] = on
    -- 0.28.0 (spec §8, "Debug log lines"): which switch moved, before the feature's own on/off line.
    if self.debugOn then self:Debug(key, "switched " .. (on and "on" or "off") .. " in the settings") end
    if self.loggedIn then
        if on then EnableModule(mod) else DisableModule(mod) end
    end
    self:RefreshSettings()
    return self:IsModuleEnabled(key)
end

---------------------------------------------------------------------------
-- 0.24.0 (row b24StepAside, spec 2026-11-30-0.24.0-batch.md item 14): step aside when the
-- game's Gamepad UI is off. With the row On and the Gamepad UI off, every screen part stops for
-- the session through its own switch-off (DisableModule: OnDisable runs, PE.db.enabled stays as
-- saved) and waits (ModuleBlockedReason); with the Gamepad UI on again, or the row Off, the parts
-- saved On start again. Controller layout's own switch-off then keeps the layout it remembered
-- and makes the player's layout active (ControllerLayout.lua, SwitchOff); PE.charDB.ctrlAside
-- marks that across a reload, and its OnEnable brings ours back.
--
-- When it decides: at the first PLAYER_ENTERING_WORLD after login, not at PLAYER_LOGIN (the game
-- may not report its Gamepad UI yet at PLAYER_LOGIN: the reason for WatchLateGamepadUI in
-- ControllerLayout.lua, and a wrong "off" would put away a controller player's screen). Then
-- while the row is On, on CVAR_UPDATE for the setting the game's Gamepad UI box writes
-- (InputDeviceInterfaceStyle, Blizzard_SettingsDefinitions_Shared/Gamepad.lua:276-286; the game
-- has no event of its own for the change, InputInterfaceStyleDocumentation.lua). CVAR_UPDATE
-- (ConsoleDocumentation.lua:174-183) is synchronous, inside the box's own SetCVar, so the style is
-- read a frame later. The name is compared in lower case, as LootSparkles.lua does. Everything
-- runs out of a fight (PE:RunOutOfCombat: in a fight the last wish runs once when it ends).
---------------------------------------------------------------------------

-- The screen parts, by module key (one list, to trim after the device test if need be). Not
-- here: Loot sparkles (an engine setting whose Off needs a restart of the game), Auto sell junk
-- and Auto repair (vendor actions, nothing on screen) and Catch all errors (the safety net).
-- Bag sorter is here: it draws its Sort tab on the game's bag window.
PE.SCREEN_PARTS = {
    ctrlLayout = true,  -- the layout and all of its parts (slim bars, spell pictures, map look, Arrange ...)
    chat = true,        -- the chat window and the A button it lends
    menuBg = true,      -- the panel behind menus
    questIcons = true,  -- drawn on the map
    questArrow = true,  -- drawn on the screen
    bagWindow = true,   -- replaces the game's bag
    bags = true,        -- the Sort tab on the game's bag
}
PE.STEP_ASIDE_TEXT = "Pocket Essentials: the game's Gamepad UI is off, so the controller screen is put away."
    .. " Turn the Gamepad UI on to bring it back."
PE.TEXT_STEPPED_ASIDE = "Paused: the game's Gamepad UI is off (Options, Controller, Enable Gamepad UI). "
    .. "Set by \"Pause without the Gamepad UI\" (Screen layout tab, More settings)."

local STEP_ROW = "b24StepAside"
local STEP_KEY = "core:stepAside"
local STEP_CVAR = "inputdeviceinterfacestyle"
local step = {
    aside = false,    -- stepped aside now
    world = false,    -- the first PLAYER_ENTERING_WORLD after login was seen (or not needed: row Off at login)
    decided = false,  -- the first decision ran (Controller layout's way back waits for it)
    back = false,     -- the step back is starting the parts (Controller layout: as a login, not a tap)
    unknownSaid = false, -- the "cannot be read" line is in the debug log this session
}

function PE:SteppedAside()
    return step.aside
end

local function StepRowOn()
    local batch = PE.Batch
    return batch ~= nil and batch.On(STEP_ROW) == true
end

-- True while Controller layout's way back must wait for the first decision: the row is On and
-- the first PLAYER_ENTERING_WORLD's decision has not run yet.
function PE:StepAsideWaiting()
    return not step.decided and StepRowOn()
end

-- True while the step back is starting the parts again.
function PE:SteppingBack()
    return step.back
end

local function StepAside()
    if step.aside then return end
    step.aside = true
    local n = 0
    for _, mod in ipairs(PE.moduleList) do
        local st = S[mod]
        if PE.SCREEN_PARTS[mod.key] and st and st.enabled then
            DisableModule(mod)
            n = n + 1
        end
    end
    PE:Print((PE.STEP_ASIDE_TEXT:gsub("^Pocket Essentials: ", "")))
    if PE.debugOn then PE:Debug("core", "step aside: Gamepad UI off, " .. n .. " parts stopped") end
    PE:RefreshSettings()
end

local function StepBack()
    if not step.aside then return end
    step.aside = false
    local n = 0
    step.back = true
    for _, mod in ipairs(PE.moduleList) do
        local st = S[mod]
        if PE.SCREEN_PARTS[mod.key] and st and not st.enabled and PE.db and PE.db.enabled[mod.key] == true then
            if EnableModule(mod) then n = n + 1 end
        end
    end
    step.back = false
    if PE.debugOn then PE:Debug("core", "step aside: Gamepad UI on, " .. n .. " parts started") end
    PE:RefreshSettings()
end

-- Steps aside or back as the row and the Gamepad UI say now. Out of a fight only.
local function StepDecide()
    if not step.world then return end -- the first PLAYER_ENTERING_WORLD decides
    step.decided = true
    if StepRowOn() then
        local style = PE:GamepadUIState()
        if style == "unknown" then
            -- Nothing changes: stepped aside stays so, and the screen stays as it is.
            if PE.debugOn and not step.unknownSaid then
                step.unknownSaid = true
                PE:Debug("core", "step aside: the Gamepad UI cannot be read, nothing changed")
            end
            return
        end
        if style == "off" then
            StepAside()
            return
        end
    end
    StepBack()
    -- Controller layout's way back after a reload while stepped aside waited for this decision.
    local layout = PE.modules.ctrlLayout
    if layout and type(layout.AsideBack) == "function" then PE:Safe("ctrlLayout", layout.AsideBack, layout) end
end

local function StepWish()
    PE:RunOutOfCombat(STEP_KEY, StepDecide)
end

local function OnStepCVar(_, name)
    if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return end
    if name:lower() ~= STEP_CVAR then return end
    -- C_Timer.After (Blizzard_APIDocumentationGenerated/TimerDocumentation.lua): the next frame.
    if C_Timer and C_Timer.After then C_Timer.After(0, PE:Wrap("core", StepWish)) else StepWish() end
end

local function StepListen(on)
    if on then
        PE:RegisterCoreEvent("CVAR_UPDATE", STEP_KEY, OnStepCVar)
    else
        PE:UnregisterCoreEvent("CVAR_UPDATE", STEP_KEY)
    end
end

-- At login (Login, below): with the row On, listen, and decide at the first PLAYER_ENTERING_WORLD.
-- With the row Off, nothing is registered; a row turned On later decides at once.
local function StepLogin()
    local batch = PE.Batch
    if batch and batch.Listen then
        batch.Listen(STEP_ROW, function(on)
            StepListen(on)
            StepWish()
        end)
    end
    if not StepRowOn() then
        step.world, step.decided = true, true
        return
    end
    StepListen(true)
    PE:RegisterCoreEvent("PLAYER_ENTERING_WORLD", STEP_KEY, function()
        PE:UnregisterCoreEvent("PLAYER_ENTERING_WORLD", STEP_KEY)
        step.world = true
        StepWish()
    end)
end

---------------------------------------------------------------------------
-- Login
---------------------------------------------------------------------------

local coreLoginFns, loginFns = {}, {}

-- For UI/Hub/Settings: runs at PLAYER_LOGIN before any module's OnLoad.
function PE:OnCoreLogin(fn)
    if type(fn) ~= "function" then return end
    if self.loggedIn then
        xpcall(fn, coreHandler)
    else
        coreLoginFns[#coreLoginFns + 1] = fn
    end
end

-- Public: runs at PLAYER_LOGIN after modules were loaded and enabled, or now.
function PE:OnLogin(fn)
    if type(fn) ~= "function" then return end
    if self.loggedIn then
        xpcall(fn, coreHandler)
    else
        loginFns[#loginFns + 1] = fn
    end
end

local function IsAddOnLoaded(name)
    -- returns true / false, or nil when it cannot be told
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return nil end
    local ok, loadedOrLoading, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
    if not ok then return nil end
    return (loaded or loadedOrLoading) and true or false
end

local function CheckQuestieDB()
    local lib = _G.LibQuestieDB
    local libOK = type(lib) == "table" and lib.Quest ~= nil
    local loaded = IsAddOnLoaded("QuestieDB")
    if libOK and loaded ~= false then
        PE.hasQuestieDB, PE.questieDBReason = true, nil
    elseif loaded == true then
        PE.hasQuestieDB = false
        PE.questieDBReason = "The QuestieDB addon loaded, but its quest data is missing. Try installing it again."
    else
        PE.hasQuestieDB = false
        PE.questieDBReason = "Needs the QuestieDB addon, which is not installed or did not load."
    end
end

-- 0.24.0: the missing-QuestieDB warning.
-- The chat lines are the spec's (2026-11-29-questiedb-1.1.7.md part 5); Print adds the name.
PE.QUESTIE_TEXT = {
    missing = "Pocket Essentials: Quest icons and the Quest arrow need the QuestieDB addon, which is not installed or not switched on. Get QuestieDB from CurseForge or from the Questie team's GitHub.",
    unusable = "Pocket Essentials: Quest icons and the Quest arrow need a newer QuestieDB (or a newer Pocket Essentials). Update whichever is older.",
    where = " Get QuestieDB from CurseForge or from the Questie team's GitHub.",
}

-- "found", "missing" or "unusable", then QuestieDB's version (string or nil) and contract (number or nil).
-- Unusable is what QuestData.lua:182 decides: RequireContract(4) is missing or not true.
-- C_AddOns.GetAddOnMetadata is checked by scripts/audit-api.sh.
function PE:QuestieDBState()
    local version, contract
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        local ok, v = pcall(C_AddOns.GetAddOnMetadata, "QuestieDB", "Version")
        if ok and type(v) == "string" and v ~= "" then version = v end
    end
    local lib = _G.LibQuestieDB
    if not self.hasQuestieDB or type(lib) ~= "table" then return "missing", version, nil end
    if type(lib.contractVersion) == "number" then contract = lib.contractVersion end
    if type(lib.RequireContract) ~= "function" then return "unusable", version, contract end
    local ok, usable = pcall(lib.RequireContract, 4)
    if not (ok and usable == true) then return "unusable", version, contract end
    return "found", version, contract
end

local questieLogged, questieWarned = false, false

-- Once a login: log what was found; warn when Quest icons or the Quest
-- arrow is saved On and QuestieDB is missing or unusable. At most one warning a session.
local function QuestieCheck()
    local state, version, contract = PE:QuestieDBState()
    if state == "found" then
        if not questieLogged then
            questieLogged = true
            if PE.debugOn then PE:Debug("questie", "QuestieDB " .. tostring(version) .. " found, contract " .. tostring(contract)) end
        end
        return
    end
    if questieWarned or not (PE:IsModuleSavedOn("questIcons") or PE:IsModuleSavedOn("questArrow")) then return end
    questieWarned = true
    local text = state == "missing" and PE.QUESTIE_TEXT.missing or PE.QUESTIE_TEXT.unusable
    PE:Print((text:gsub("^Pocket Essentials: ", "")))
    if PE.debugOn then PE:Debug("questie", "warned (" .. (state == "missing" and "missing" or "unusable version") .. ")") end
end

local function Login()
    if PE.loggedIn then return end
    EnsureDB()
    xpcall(CheckQuestieDB, coreHandler)
    PE.oldQuestDotsLoaded = IsAddOnLoaded("QuestDots") == true
    PE.loggedIn = true
    DebugWatchFights()
    xpcall(DebugSessionStart, coreHandler)
    if PE.debugOn then
        PE:Debug("core", "QuestieDB " .. (PE.hasQuestieDB and "found" or ("not usable: " .. tostring(PE.questieDBReason))))
    end

    for i = 1, #coreLoginFns do xpcall(coreLoginFns[i], coreHandler) end
    coreLoginFns = {}
    -- 0.24.0 (row b24StepAside): before the features start, so its PLAYER_ENTERING_WORLD
    -- decision is heard first. The features start now as before; the decision comes then.
    xpcall(StepLogin, coreHandler)

    local list = {}
    for i, mod in ipairs(PE.moduleList) do list[i] = mod end
    for _, mod in ipairs(list) do
        local st = S[mod]
        if st and type(mod.OnLoad) == "function" then xpcall(mod.OnLoad, st.handler, mod) end
    end
    -- 0.29.0: Quest XP preview starts On for a player who never touched it (once; Off stays Off).
    xpcall(function() PE:DefaultOnOnce("xpPreview", "0.29.0:xpPreview") end, coreHandler)
    -- 0.35.0: the quest arrow's size starts at 90; a saved 100 was never chosen (once).
    xpcall(function() PE:DefaultValueOnce("questArrow", "scale", 100, 90, "0.35.0:arrow90") end, coreHandler)
    for _, mod in ipairs(list) do
        if PE.db.enabled[mod.key] == true then EnableModule(mod) end
    end
    xpcall(DebugSessionFeatures, coreHandler)

    xpcall(QuestieCheck, coreHandler)

    local fns = loginFns
    loginFns = {}
    for i = 1, #fns do xpcall(fns[i], coreHandler) end
end

---------------------------------------------------------------------------
-- Event dispatch
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Actions the game blocked. ADDON_ACTION_BLOCKED (chat: "Interface action
-- failed because of an AddOn") and ADDON_ACTION_FORBIDDEN (the "has been
-- blocked from an action only available to the Blizzard UI" pop-up) carry
-- the addon's name and the blocked function, but the game shows neither.
-- Both fire synchronously (RestrictedActionsDocumentation.lua), inside the
-- blocked call, so the call stack here leads back to our line that made it.
-- Each block goes on the Errors page and in the debug log; one chat line per session
-- (the line names no function, so a second one would say nothing new).
---------------------------------------------------------------------------

PE.blockedSerial = 0          -- goes up by one for every block of ours
PE.lastBlock = nil            -- the newest block: { serial, kind, func } (Auto.lua names it in its debug line)
local blockedAnnounced = false -- true once the chat line was said this session

local function IsPlainString(v)
    if type(v) ~= "string" then return false end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return false end
    end
    return true
end

-- The call stack: our own lines if there are any (at most six; the first of
-- them, "File.lua:123", is also returned), else the game's top eight.
-- Third result: whether any line of ours is on it. Fourth: the whole text.
-- Fifth: the game's top lines, at most 14, for the debug log.
-- The game writes a line as "[...File.lua]:123:" or "...File.lua:123:".
-- This file's own lines (the event handler that is recording) and the bare
-- "[C]: ?" between them are left out of the top lines: on the device
-- (0.16.0, 2026-11-24) they were four of the six lines kept, and the game's
-- callers, which say where a refusal came from, were cut off.
local BLOCK_TOP_LINES = 14   -- the game's lines kept for the debug log
local BLOCK_PAGE_LINES = 8   -- and for the Errors page
local BLOCK_STACKS = 3       -- refusals of one function whose stack goes to the debug log, per session
local blockedSeen = {}       -- [function name] = refusals this session

local function BlockStack()
    if not debugstack then return "", nil, false end
    -- Deep enough to get past the game's own event and hook layers to the
    -- line of ours that made the call (the default stops after 12 lines).
    local ok, text = pcall(debugstack, 3, 40, 0)
    if not ok or type(text) ~= "string" then return "", nil, false end
    local ours, top, first = {}, {}, nil
    for line in text:gmatch("[^\r\n]+") do
        line = ShortPath(line:gsub("^%s+", "")):sub(1, 160)
        if line ~= "" then
            local recorder = line:find(ADDON_NAME .. "/Core.lua", 1, true) or line == "[C]: ?"
            if not recorder and #top < BLOCK_TOP_LINES then top[#top + 1] = line end
            if line:find(ADDON_NAME, 1, true) and not line:find("Core.lua", 1, true) and #ours < 6 then
                ours[#ours + 1] = line
                if not first then
                    local file, num = line:match("([%w_]+%.lua)[%]\"]*:(%d+)")
                    if file then first = file .. ":" .. num end
                end
            end
        end
    end
    local page = ours
    if #ours == 0 then
        page = {}
        for i = 1, math.min(#top, BLOCK_PAGE_LINES) do page[i] = top[i] end
    end
    return table.concat(page, "\n"), first, #ours > 0, text, top
end

local function FeaturesOn()
    local names = {}
    for _, mod in ipairs(PE.moduleList) do
        local st = S[mod]
        if st and st.active then names[#names + 1] = mod.label or mod.key end
    end
    return #names > 0 and table.concat(names, ", ") or "none"
end

local function RecordBlock(kind, func)
    PE.blockedSerial = PE.blockedSerial + 1
    PE.lastBlock = { serial = PE.blockedSerial, kind = kind, func = func }
    local stack, from, _, _, top = BlockStack()
    local inCombat = PE:InCombat() and ", in combat"
        or (PE:CombatRestricted() and ", combat restriction active" or "")
    blockedSeen[func] = (blockedSeen[func] or 0) + 1
    if PE.debugOn and top and blockedSeen[func] <= BLOCK_STACKS then
        -- The game's own lines: they say which of its steps refused. Only
        -- for the first few of each function: 127 refusals in two minutes
        -- filled the log with the same stacks (0.16.0, 2026-11-24).
        for i = 1, #top do PE:Debug("blocked", "  at " .. top[i]) end
    end
    PE:LogError("blocked", "The game " .. kind .. " " .. func .. (from and (" (from " .. from .. ")") or "")
        .. inCombat .. ". Features on: " .. FeaturesOn() .. ".", stack)
    -- Auto.Call (Auto.lua) says its own one line for a block it caused, so this one is skipped.
    if not blockedAnnounced and not PE.autoCalling then
        blockedAnnounced = true
        -- In chat no function or file name: the saved error above keeps them. Once a
        -- session: every later block is still saved on the Errors page.
        PE:Print("The game blocked an action of Pocket Essentials. Details in Settings, Help tab.")
    end
end

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, section 3): a refusal that names another
-- addon (or a name the game hides) goes into Catch all errors' "Other errors", only while that
-- feature is on. One debug line; no chat line, and the game's own window is left alone.
local function RecordOtherRefusal(event, addon, func)
    local catcher = PE.ErrorCatcher
    if type(catcher) ~= "table" or type(catcher.RecordRefusal) ~= "function" or not catcher:Listing() then return end
    local kind = event == "ADDON_ACTION_FORBIDDEN" and "forbade" or "blocked"
    local name, action = catcher:RecordRefusal(addon, kind, func, PE:InCombat())
    -- 0.31.0 (§7): an addon can be refused again and again, even on every frame. The count above
    -- goes up every time; the line (and the list of features built for it) is written the first
    -- time in a session for that addon and action.
    if name and PE.debugOn and PE:DebugFirst("refusal: " .. name .. " " .. action) then
        PE:Debug("errors", "refusal: " .. name .. " " .. kind .. " " .. action .. ", features on: " .. FeaturesOn())
    end
end

local function OnActionBlocked(event, addon, func)
    if not IsPlainString(addon) or addon ~= ADDON_NAME then return RecordOtherRefusal(event, addon, func) end
    if not IsPlainString(func) or func == "" then func = "an unnamed action" end
    RecordBlock(event == "ADDON_ACTION_FORBIDDEN" and "forbade" or "blocked", func)
end

-- Blizzard's own code also prints "Interface action failed because of an
-- AddOn" by itself, with no event and no addon name, when code it expects to
-- run untouched by addons does not (the controller navigation's checks in
-- Blizzard_GamepadSmartNavigation, opening panels in combat). Only the
-- stack can say whether we are involved: recorded only when one of our
-- lines is on it. On this client the message function counts and prints
-- once, but is called every time, so the hook runs on every call. Reading
-- the stack is not free: after the first twenty of a session it is read at
-- most once a second.
-- Blizzard's ADDON_ACTION_BLOCKED handler (GameEvent.HandleActionBlocked)
-- calls it too: that block is already reported by OnActionBlocked, whichever
-- runs first, so it is skipped here.
local blockedReads, blockedReadAt = 0, 0
-- 0.28.0 (spec 2026-12-15-0.28.0-qol.md §1 a): listeners told of every call, ours or not
-- (PE:OnBlockedAction). They are called before the stack is judged, so the silent refusals of the
-- game's controller code reach them too.
local blockedListeners = {}

-- fn(stackNamesUs): called for every "Interface action failed" call while the hook is in place
-- (from the first feature switched on). stackNamesUs is true when one of our lines is on the
-- stack, false when it is not, and nil when the stack was not read (more than twenty calls
-- this session and another one less than a second ago).
function PE:OnBlockedAction(fn)
    if type(fn) ~= "function" then return false end
    blockedListeners[#blockedListeners + 1] = fn
    return true
end

local function OnBlockedMessage()
    local now = GetTime and GetTime() or time()
    local involved, text = nil, nil
    local read = not (blockedReads >= 20 and now - blockedReadAt < 1)
    if read then
        blockedReads, blockedReadAt = blockedReads + 1, now
        local _, _, ours, whole = BlockStack()
        involved, text = ours == true, whole
    end
    for i = 1, #blockedListeners do xpcall(blockedListeners[i], coreHandler, involved) end
    if involved ~= true then return end
    if text and (text:find("HandleActionBlocked", 1, true) or text:find("HandleMacroActionBlocked", 1, true)) then
        return
    end
    RecordBlock("stopped", "a protected step of Blizzard's own interface")
end

local BLOCKED_MESSAGE_FN = "DisplayInterfaceActionBlockedMessage" -- ChatFrameUtil.lua

local blockedMessageHooked = false

-- Installed once, when the first feature is switched on.
function PE.WatchBlockedMessage()
    if blockedMessageHooked then return end
    blockedMessageHooked = true
    if type(hooksecurefunc) == "function" and type(_G[BLOCKED_MESSAGE_FN]) == "function" then
        hooksecurefunc(BLOCKED_MESSAGE_FN, function() xpcall(OnBlockedMessage, coreHandler) end)
    end
end

coreOwn.ADDON_LOADED = true
coreOwn.PLAYER_LOGIN = true
coreOwn.PLAYER_REGEN_ENABLED = true
coreOwn.ADDON_ACTION_BLOCKED = true
coreOwn.ADDON_ACTION_FORBIDDEN = true

local function OnEvent(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) == ADDON_NAME then
            -- If something needed settings before the saved ones were loaded,
            -- PE.db is a stand-in: drop it and start from the real table.
            if PE.db ~= _G.PocketEssentialsDB then PE.db = nil end
            if measuring then
                MeasuredCall("core", event, InitDB, coreHandler)
            else
                xpcall(InitDB, coreHandler)
            end
            coreOwn.ADDON_LOADED = nil
            FrameUnregisterIfUnused("ADDON_LOADED")
        end
    elseif event == "PLAYER_LOGIN" then
        if measuring then
            MeasuredCall("core", event, Login, coreHandler)
        else
            xpcall(Login, coreHandler)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if PE.debugOn then PE:Debug("core", FightEndedLine()) end
        if measuring then
            MeasuredCall("core", event, FlushCombatQueue, coreHandler)
        else
            xpcall(FlushCombatQueue, coreHandler)
        end
        -- 0.26.0 (C2): the self-checks, while the Debug log is on (Checks.lua; at most once a minute).
        if PE.debugOn then
            local checks = PE.Checks
            if type(checks) == "table" and type(checks.FightOver) == "function" then xpcall(checks.FightOver, coreHandler) end
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if PE.debugOn then
            ResetTally() -- the counts on the "fight ended" line are this fight's
            PE:Debug("core", "fight started")
        end
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        if PE.debugOn then
            local kind, state = ...
            local legend = ""
            if not legendWritten then
                legendWritten = true
                legend = " (kinds: 0 combat, 1 encounter, 2 challenge, 3 PvP, 4 map, 5 chat; 0 off, 1 starting, 2 on)"
            end
            PE:Debug("core", "addon restriction " .. PE.Plain(kind) .. " is now " .. PE.Plain(state) .. legend)
        end
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if measuring then
            MeasuredCall("core", event, OnActionBlocked, coreHandler, event, ...)
        else
            xpcall(OnActionBlocked, coreHandler, event, ...)
        end
    end

    local list = coreHandlers[event]
    if list then
        for i = 1, #list do
            local entry = list[i]
            if entry and entry.fn then
                if measuring then
                    MeasuredCall("core", event, entry.fn, coreHandler, event, ...)
                else
                    xpcall(entry.fn, coreHandler, event, ...)
                end
            end
        end
    end

    local users = eventUsers[event]
    if users then
        -- 0.35.0: only the modules holding this event, in module order (the list is made again
        -- after any register or unregister, so a change made inside a handler counts from the
        -- next event; a module that let go meanwhile is skipped at once, as it always was).
        local mods = eventOrder[event]
        if not mods then
            mods = {}
            local all = PE.moduleList
            for i = 1, #all do
                if users[all[i]] then mods[#mods + 1] = all[i] end
            end
            eventOrder[event] = mods
        end
        for i = 1, #mods do
            local mod = mods[i]
            local handler = users[mod]
            if handler then
                local st = S[mod]
                if st and st.active then
                    if type(handler) == "string" then handler = mod[handler] end
                    if type(handler) == "function" then
                        if measuring then
                            MeasuredCall(st.key, event, handler, st.handler, mod, event, ...)
                        else
                            xpcall(handler, st.handler, mod, event, ...)
                        end
                    end
                end
            end
        end
    end
end

eventFrame:SetScript("OnEvent", OnEvent)
for event in pairs(coreOwn) do FrameRegister(event) end

---------------------------------------------------------------------------
-- Settings panel entry points. Settings.lua replaces these; if that file
-- failed to load, these keep the hub button and /pe from raising errors.
---------------------------------------------------------------------------

local function SettingsMissing()
    PE:Print("The settings window could not be loaded. The latest problems are listed here instead.")
    PE:PrintErrors()
end

function PE:OpenSettings() SettingsMissing() end
function PE:CloseSettings() end
function PE:ToggleSettings() SettingsMissing() end
function PE:RefreshSettings() end

-- Whether the player uses the touch screen. Not asked yet (nil) reads as yes.
-- The scroll bar's Up and Down tabs show only while this is true.
function PE:UsesTouch()
    local ui = self.db and self.db.ui
    return not (type(ui) == "table" and ui.touch == false)
end

-- Size preset and hub position, shared by the panel and /pe reset.
-- Choosing a hub position puts the round button exactly there: the offset
-- saved by "Move on screen" is cleared.
function PE:SetUISetting(key, value)
    EnsureDB()
    self.db.ui[key] = value
    local Move = self.Move
    if key == "hubPos" and Move and Move.ClearOffset then self:Safe("core", Move.ClearOffset, Move, "hub") end
    local UI, Hub = self.UI, self.Hub
    if key == "size" and UI and UI.Refresh then self:Safe("core", UI.Refresh, UI, true) end
    if Hub and Hub.Refresh then self:Safe("core", Hub.Refresh, Hub) end
    self:RefreshSettings()
end

-- Must be called straight from a button's OnClick (needs a real tap).
function PE:ReloadNow()
    if C_UI and C_UI.Reload then
        C_UI.Reload()
    elseif ReloadUI then
        ReloadUI()
    end
end

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, B5): "Start as a new player", for the maintainer's
-- fresh-install test; a test build only. Must be called straight from a button's OnClick (it
-- reloads). Out of a fight, in this order:
--   1. `reset: started as a new player` is written to the debug log;
--   2. the layouts of ours are forgotten (ControllerLayout.lua, ForgetLayouts: the Gamepad preset
--      made active, our two layouts removed). It answers at once; a refusal (Edit Mode open) is
--      said in chat and nothing else is changed;
--   3. every feature that is on is switched off the way its switch in the settings does it
--      (PE:SetModuleEnabled), so each puts back the game settings it changed while it still
--      remembers them: Loot sparkles its setting and Catch all errors the error popup at once
--      (out of a fight), the bags their setting at the reload's logout (Bags.lua, OnLogout reads
--      the options table it already holds). A feature that fails here is logged and skipped;
--   4. both saved tables are emptied except the debug log;
--   5. the interface is reloaded, and the addon comes up as on a first install.
-- Returns true when it got as far as the reload; false (and says why in chat) when nothing was
-- changed.
--
-- The saved tables are replaced by new ones, not emptied in place: everything still running
-- until the reload keeps writing to the old tables (PE.db, PE.charDB), which the game no longer
-- saves, so nothing of this session finds its way back into the file.
local DEBUG_KEPT = { "on", "lines", "next", "section", "flag", "testOn", "told" }

-- Step 3 above. Returns the keys switched off, in the order they went.
local function SwitchAllOff()
    local off = {}
    for _, mod in ipairs(PE.moduleList) do
        local key = mod.key
        if PE:IsModuleEnabled(key) then
            PE:Safe(key, PE.SetModuleEnabled, PE, key, false)
            off[#off + 1] = key
        end
    end
    return off
end

function PE:StartAsNew()
    if PE.TEST_BUILD ~= true then return false end
    if self:InCombat() then
        PE:Print("Not in a fight.")
        return false
    end
    if PE.debugOn then PE:Debug("reset", "started as a new player") end
    local go, note = true, nil
    local layout = PE.ControllerLayout
    if type(layout) == "table" and type(layout.ForgetLayouts) == "function" then
        local answered = false
        local ran, err = pcall(layout.ForgetLayouts, layout, function(ok, text)
            answered, go, note = true, ok and true or false, text
        end)
        if not ran or not answered then
            go = true
            note = "the layouts were left as they are: forgetting them failed (" .. tostring(ran and "no answer" or err) .. ")"
        end
    else
        note = "the layouts were left as they are: the Screen layout part is missing"
    end
    if not go then
        if PE.debugOn then PE:Debug("reset", "refused: " .. tostring(note)) end
        PE:Print(tostring(note or "Not now."))
        return false
    end
    if PE.debugOn then PE:Debug("reset", "layouts: " .. tostring(note)) end
    local off = SwitchAllOff()
    if PE.debugOn then
        PE:Debug("reset", "switched off: " .. (#off > 0 and table.concat(off, ", ") or "none were on"))
    end
    local kept = {}
    if debugStore then
        for _, key in ipairs(DEBUG_KEPT) do kept[key] = debugStore[key] end
        -- The same table goes on as the log, so lines written until the reload are saved too.
        for key in pairs(debugStore) do debugStore[key] = nil end
        for key, value in pairs(kept) do debugStore[key] = value end
        _G.PocketEssentialsDB = { debug = debugStore }
    else
        _G.PocketEssentialsDB = {}
    end
    _G.PocketEssentialsCharDB = {}
    self:ReloadNow()
    return true
end

---------------------------------------------------------------------------
-- /pe (last-resort backup: the handheld normally has no keyboard)
---------------------------------------------------------------------------

local function SlashCommand(msg)
    msg = type(msg) == "string" and msg:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if msg == "errors" then
        PE:OpenSettings("help")
    elseif msg == "debug on" or msg == "debug off" then
        EnsureDB()
        if not debugStore then
            PE:Print("The debug log is not available: the saved settings could not be loaded.")
            return
        end
        PE:SetDebug(msg == "debug on")
        PE:Print(PE.debugOn
            and "Debug log on. Play until the problem happens, then tap Save on Settings, Help tab (or /reload)."
            or "Debug log off. The lines so far are kept until you empty them.")
    elseif msg == "reset" then
        PE:SetUISetting("size", "medium")
        PE:SetUISetting("hubPos", "LEFT")
        PE:Print("Button size and PE button position were reset.")
    elseif msg == "setup" then
        if PE.Setup and PE.Setup.Open then PE.Setup:Open("slash") else PE:ToggleSettings() end
    else
        PE:ToggleSettings()
    end
end

if type(SlashCmdList) == "table" then
    SLASH_POCKETESSENTIALS1 = "/pe"
    SLASH_POCKETESSENTIALS2 = "/pocket"
    SlashCmdList["POCKETESSENTIALS"] = function(msg)
        xpcall(SlashCommand, coreHandler, msg)
    end
end
