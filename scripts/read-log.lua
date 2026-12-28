-- Reader for the debug log (scripts/read-log.sh runs this).
--
--   luajit scripts/read-log.lua <saved PocketEssentials.lua> [--grep <lua pattern>] [--errors]
--   luajit scripts/read-log.lua --report <saved PocketEssentials.lua, or a folder>
--
-- The saved file is Lua that sets PocketEssentialsDB. It is run in an empty
-- environment (no os, io, require or any other global), text only (compiled
-- code is refused), with a limit on how long it may run.
--
-- The log is a ring (Core.lua "Debug log"): `next` is the slot written next,
-- so once the list has wrapped the oldest line is at `next`.
-- 0.30.8: the addon keeps 120,000 lines and does no tidying of its own; this
-- reader does it: a run of the same line prints once with a count, and
-- --report says how full the log is and, once it has wrapped, from when its
-- oldest line is.
--
-- Loaded with dofile from a test, this returns its functions and prints nothing.

local M = {}

local SESSION_MARKS = { "---- session ----", "---- debug log switched on ----" }
local STEP_LIMIT = 1e7   -- far more than the largest real file needs
M.CAP = 120000           -- the lines a full log holds (Core.lua DEBUG_CAP)

-- The saved table from the file at `path`, or nil and a reason.
function M.load(path)
    local f, err = io.open(path, "rb")
    if not f then return nil, "cannot open " .. tostring(path) .. ": " .. tostring(err) end
    local text = f:read("*a")
    f:close()
    if not text then return nil, "cannot read " .. tostring(path) end
    if text:sub(1, 1) == "\27" then return nil, "this is compiled code, not a saved-settings file; not loading it" end
    local chunk, syntaxErr = loadstring(text, "=saved file")
    if not chunk then return nil, "not a saved-settings file: " .. tostring(syntaxErr) end
    local env = {}
    setfenv(chunk, env)
    -- The step limit needs the interpreter: compiled loops do not count steps.
    if jit then jit.off(chunk, true) end
    debug.sethook(function() error("the file ran for too long; stopped", 0) end, "", STEP_LIMIT)
    local ok, runErr = pcall(chunk)
    debug.sethook()
    if not ok then return nil, "the file could not be read as saved settings: " .. tostring(runErr) end
    local db = rawget(env, "PocketEssentialsDB")
    if type(db) ~= "table" then return nil, "no PocketEssentialsDB in this file" end
    return db
end

-- The debug lines oldest first. `debugTable` is PocketEssentialsDB.debug (anything else gives {}).
function M.ordered(debugTable)
    local out = {}
    if type(debugTable) ~= "table" or type(debugTable.lines) ~= "table" then return out end
    local lines = debugTable.lines
    local n = #lines
    local first = debugTable.next
    -- Not yet wrapped: next is one past the end, and the list starts at 1.
    if type(first) ~= "number" or first % 1 ~= 0 or first < 1 or first > n then first = 1 end
    for i = 0, n - 1 do
        local line = lines[(first - 1 + i) % n + 1]
        if type(line) == "string" then out[#out + 1] = line end
    end
    return out
end

local function isSessionStart(line)
    for _, mark in ipairs(SESSION_MARKS) do
        if line:find(mark, 1, true) then return true end
    end
    return false
end

-- 0.30.8: the feature words whose lines are never folded into a count: an
-- error, a refused action, a flag, a self-check, a mark, a snapshot, a reset.
M.NEVER_FOLDED = { errors = true, blocked = true, flag = true, check = true, mark = true, snapshot = true, reset = true }

-- What a line is compared by when folding (its text after the time stamp) and
-- its "HH:MM:SS"; nil for a line that is never folded: one of the words above,
-- an "ERROR " line, any line about a refusal, a session start, or a line of
-- another shape.
local function foldKey(line)
    local stamp, body = line:match("^(%d%d:%d%d:%d%d)%.?%d* (.*)$")
    if not stamp then return nil end
    local key, text = body:match("^(.-): (.*)$")
    if not key or M.NEVER_FOLDED[key] or text:find("^ERROR ") or line:find("refusal", 1, true)
        or isSessionStart(line) then
        return nil
    end
    return body, stamp
end

-- The debug log as output lines: a blank line and a heading before each
-- session. With `pattern`, only matching lines (and the headings of sessions
-- that have one). Returns nil and a reason for a bad pattern.
-- 0.30.8: a run of lines in a row whose text after the time stamp is the same
-- prints once, with "  (x N the same, until HH:MM:SS)" after it. Only lines
-- next to each other in the log are folded (a line --grep leaves out ends a
-- run), not the same line coming back later; that is enough for the layout
-- lines that repeat on each target change. A heading ends a run.
function M.formatLog(db, pattern)
    local lines = M.ordered(type(db) == "table" and db.debug or nil)
    local out = {}
    if pattern then
        local ok, err = pcall(string.find, "", pattern)
        if not ok then return nil, "bad pattern for --grep: " .. tostring(err) end
    end
    local state = type(db) == "table" and type(db.debug) == "table" and db.debug.on == true and "on" or "off"
    out[#out + 1] = "Debug log: " .. #lines .. " line" .. (#lines == 1 and "" or "s") .. ", switch " .. state
    local session, heading = 0, nil
    if #lines > 0 and not isSessionStart(lines[1]) then
        heading = "== Earlier lines (the start of this session is no longer in the log) =="
    end
    local run -- the line being repeated, not printed yet: { line =, key =, count =, last = }
    local function endRun()
        if not run then return end
        out[#out + 1] = run.count > 1 and (run.line .. "  (x " .. run.count .. " the same, until " .. run.last .. ")") or run.line
        run = nil
    end
    for _, line in ipairs(lines) do
        if isSessionStart(line) then
            session = session + 1
            heading = "== Session " .. session .. " =="
        end
        if not pattern or line:find(pattern) then
            if heading then
                endRun()
                out[#out + 1] = ""
                out[#out + 1] = heading
                heading = nil
            end
            local key, stamp = foldKey(line)
            if run and key == run.key then
                run.count = run.count + 1
                run.last = stamp
            else
                endRun()
                if key then
                    run = { line = line, key = key, count = 1, last = stamp }
                else
                    out[#out + 1] = line
                end
            end
        else
            endRun() -- a line left out by --grep ends a run too
        end
    end
    endRun()
    return out
end

-- The saved errors (the list on the Help tab) as output lines.
function M.formatErrors(db)
    local list = type(db) == "table" and db.errors
    local out, shown = {}, 0
    if type(list) == "table" then
        for _, e in ipairs(list) do
            if type(e) == "table" then
                shown = shown + 1
                local head = tostring(e.module) .. "   x" .. tostring(tonumber(e.count) or 1)
                if type(e.last) == "number" and e.last > 0 then head = head .. "   last: " .. os.date("%Y-%m-%d %H:%M", e.last) end
                out[#out + 1] = ""
                out[#out + 1] = head
                out[#out + 1] = "  " .. tostring(e.msg)
                if type(e.stack) == "string" and e.stack ~= "" then
                    for stackLine in (e.stack .. "\n"):gmatch("(.-)\r?\n") do
                        if stackLine ~= "" then out[#out + 1] = "    " .. stackLine end
                    end
                end
            end
        end
    end
    table.insert(out, 1, "== Saved errors (Help tab): " .. shown .. " entr" .. (shown == 1 and "y" or "ies") .. " ==")
    return out
end

-- Catch all errors: the other addons' and the game's errors
-- (PocketEssentialsDB.otherErrors, newest first), grouped by source. The
-- source with the most errors comes first; within a source, newest first.
-- 0.30.8: the game's refusals of other addons' actions (refusal = true) come
-- after the Lua errors, grouped by addon the same way, with the last time.
function M.formatOthers(db)
    local list = type(db) == "table" and db.otherErrors
    local groups, order, shown = {}, {}, 0
    local refusalGroups, refusalOrder, refusals = {}, {}, 0
    if type(list) == "table" then
        for _, e in ipairs(list) do
            if type(e) == "table" then
                shown = shown + 1
                local source = tostring(e.source or "Unknown")
                local into, intoOrder = groups, order
                if e.refusal == true then
                    into, intoOrder = refusalGroups, refusalOrder
                    refusals = refusals + (tonumber(e.count) or 1)
                end
                local g = into[source]
                if not g then
                    g = { name = source, total = 0, entries = {}, last = 0 }
                    into[source] = g
                    intoOrder[#intoOrder + 1] = g
                end
                g.total = g.total + (tonumber(e.count) or 1)
                if type(e.last) == "number" and e.last > g.last then g.last = e.last end
                g.entries[#g.entries + 1] = e
            end
        end
    end
    local function busiestFirst(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.name < b.name
    end
    table.sort(order, busiestFirst)
    table.sort(refusalOrder, busiestFirst)
    local warnings = type(db) == "table" and tonumber(db.luaWarnings) or 0
    local out = { "== Other errors (Catch all errors): " .. shown .. " entr" .. (shown == 1 and "y" or "ies")
        .. ", " .. warnings .. " Lua warning" .. (warnings == 1 and "" or "s") .. " ==" }
    for _, g in ipairs(order) do
        out[#out + 1] = ""
        out[#out + 1] = g.name .. "   " .. g.total .. " time" .. (g.total == 1 and "" or "s")
        for _, e in ipairs(g.entries) do
            local head = "  x" .. tostring(tonumber(e.count) or 1)
            if type(e.last) == "number" and e.last > 0 then head = head .. "   last: " .. os.date("%Y-%m-%d %H:%M", e.last) end
            out[#out + 1] = head
            out[#out + 1] = "    " .. tostring(e.msg)
            if type(e.stack) == "string" and e.stack ~= "" then
                for stackLine in (e.stack .. "\n"):gmatch("(.-)\r?\n") do
                    if stackLine ~= "" then out[#out + 1] = "      " .. stackLine end
                end
            end
        end
    end
    if #refusalOrder > 0 then
        out[#out + 1] = ""
        out[#out + 1] = "Refused actions of other addons: " .. refusals
        for _, g in ipairs(refusalOrder) do
            local head = g.name .. "   " .. g.total .. " time" .. (g.total == 1 and "" or "s")
            if g.last > 0 then head = head .. "   last: " .. os.date("%Y-%m-%d %H:%M", g.last) end
            out[#out + 1] = head
            for _, e in ipairs(g.entries) do
                local line = "  x" .. tostring(tonumber(e.count) or 1)
                if type(e.last) == "number" and e.last > 0 then line = line .. "   last: " .. os.date("%Y-%m-%d %H:%M", e.last) end
                out[#out + 1] = line
                out[#out + 1] = "    " .. tostring(e.msg)
            end
        end
    end
    return out
end

-- Everything the command prints. opts: { grep = pattern or nil, errorsOnly = bool }.
function M.format(db, opts)
    opts = opts or {}
    local out = {}
    if not opts.errorsOnly then
        local log, err = M.formatLog(db, opts.grep)
        if not log then return nil, err end
        for _, line in ipairs(log) do out[#out + 1] = line end
    end
    -- A search is for log lines: the saved errors are left out unless asked for.
    if opts.errorsOnly or not opts.grep then
        if #out > 0 then out[#out + 1] = "" end
        for _, line in ipairs(M.formatErrors(db)) do out[#out + 1] = line end
        -- Only when Catch all errors has written something.
        local others = type(db) == "table" and db.otherErrors
        if (type(others) == "table" and #others > 0) or (type(db) == "table" and (tonumber(db.luaWarnings) or 0) > 0) then
            out[#out + 1] = ""
            for _, line in ipairs(M.formatOthers(db)) do out[#out + 1] = line end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The report (--report): spec 2026-12-14-0.26.0-cleanup.md, C6. A short
-- reading of the newest sessions for someone who is not a developer.
---------------------------------------------------------------------------

M.REPORT_SESSIONS = 10   -- the newest sessions the report covers

-- "What came up": the parts of the addon a play session can show at work.
-- One entry: { name, pattern or a list of patterns, key }. `key` is the debug
-- line's feature word (the text before the first ": "); the patterns are Lua
-- patterns tried on the text after it. A line counts once.
-- A pattern stands for the part really showing or being used, not for its
-- switch or its start-up line: "ctrlLayout: b24Combo: not for a HUNTER,
-- nothing made", "party: hidden, not in a group" and "junk coins: 0 shown"
-- must not count. To add a part, add a line here with where its text is written.
M.CAME_UP = {
    { "fights",         "^fight started",                    "core" },        -- Core.lua, DebugWatchFights
    { "combo points",   "^combo: shown",                     "ctrlLayout" },  -- SlimMarks.lua "combo: " .. state
    { "pet happiness",  { "^happiness: happy", "^happiness: neutral", "^happiness: mad" }, "ctrlLayout" }, -- SlimMarks.lua "happiness: " .. word ("none": no pet face)
    { "totems",         "^totems: %d+ up",                   "ctrlLayout" },  -- SlimMarks.lua "totems: " .. up .. " up"
    { "teammate boxes", "^%d+ teammates? shown",             "party" },       -- TeamBoxes.lua Say(...)
    { "raid frames",    "^raid: frames in the top left",     "ctrlLayout" },  -- ControllerLayout.lua, in a raid
    { "your debuffs",   "^debuffs: [1-9]%d* shown",          "ctrlLayout" },  -- SlimMarks.lua "debuffs: " .. n .. " shown"
    { "quest timer",    "quest timer shown",                 "quests" },      -- QuestTimer.lua "list hidden, quest timer shown (N running)"
    { "spell wheels",   "^wheels: real bars at",             "ctrlLayout" },  -- ControllerLayout.lua, row b23Wheels
    { "resting zzz",    "^slim bars: rest: zzz shown",       "ctrlLayout" },  -- SlimBars.lua "rest: zzz " .. said
    { "junk coins",     "^junk coins: [1-9]%d* shown",       "bags" },        -- Bags.lua "junk coins: " .. count .. " shown"
    { "sell junk",      "^selling bag ",                     "sellJunk" },    -- Vendor.lua, one line per item sold
    { "repair",         "^repaired for ",                    "repair" },      -- Vendor.lua "repaired for N copper"
    { "bag sort",       "^sorting",                          "bags" },        -- Bags.lua DoSort
    { "chat picker",    "^picker opened",                    "chat" },        -- Chat.lua ("picker opened: N targets, ..." since 0.31.0)
    { "mount square",   { "^quick slots: mount tapped", "^quick slots: mount square redrawn" }, "chat" }, -- QuickSlots.lua, Chat.lua
    { "arrange",        { "^arrange: step: ", "^arrange: offset: ", "^arrange: apply: ", "^arrange: reset all: " }, "ctrlLayout" }, -- Arrange.lua: a piece moved, or saved moves
    { "quest icons",    { "^minimap icons started", "^world map shows map %d+: [1-9]%d* icons" }, "questIcons" }, -- QuestIcons.lua
    { "quest arrow",    "^pointing at quest ",               "questArrow" },  -- QuestArrow.lua PointingText
}

-- "HH:MM:SS", the feature word and the text of a debug line; nil for a line of another shape.
local function splitLine(line)
    local stamp, rest = line:match("^(%d%d:%d%d:%d%d)%.?%d* (.*)$")
    if not stamp then return nil end
    local key, text = rest:match("^(.-): (.*)$")
    if not key then return nil end
    return stamp, key, text
end

local function plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

-- The lines cut into sessions, oldest first. Lines before the first session
-- start make a session with `headless = true`.
function M.sessions(lines)
    local list, cur = {}, nil
    for _, line in ipairs(lines) do
        local start = isSessionStart(line)
        if start or not cur then
            cur = { lines = {}, headless = not start }
            list[#list + 1] = cur
        end
        cur.lines[#cur.lines + 1] = line
    end
    return list
end

-- What the report says about one session: a table of plain values.
local function readSession(session)
    local s = {
        headless = session.headless, events = {}, findings = {}, findingOrder = {},
        errors = 0, refused = 0, drops = {}, rowsOn = 0, rowsAll = 0,
    }
    local open = {}        -- [snapshot number] = its event, until its end line
    local waiting = {}     -- flags with no snapshot yet, oldest first
    for i, line in ipairs(session.lines) do
        local stamp, key, text = splitLine(line)
        if stamp then
            s.first = s.first or stamp
            s.last = stamp
            if i == 1 and not session.headless then
                s.date = text:match("(%d%d%d%d%-%d%d%-%d%d)")
                s.addon = text:match(" addon=(%S+)")
                s.game = text:match(" game=(%S+ %b())") or text:match(" game=(%S+)")
                s.build = text:match(" build=(%S+)")
            elseif key == "core" and text:find("^layout settings: ") then
                s.layout = text:match("^layout settings: (.*)$")
            elseif key == "core" and text:find("^batch: %S+ rows: ") then
                for word in text:match("rows: (.*)$"):gmatch("=(%a+)") do
                    s.rowsAll = s.rowsAll + 1
                    if word == "on" then s.rowsOn = s.rowsOn + 1 end
                end
            elseif key == "flag" and text:find("^==== flag %d+ ====") then
                local e = { kind = "flag", n = text:match("flag (%d+)"), at = stamp }
                s.events[#s.events + 1] = e
                waiting[#waiting + 1] = e
            elseif key == "mark" and text:find("^==== section %d+ ====") then
                s.events[#s.events + 1] = { kind = "mark", n = text:match("section (%d+)"), at = stamp }
            elseif key == "snapshot" then
                local endN, summary = text:match("^==== snapshot (%d+) end ==== (.*)$")
                local startN = not endN and text:match("^==== snapshot (%d+) ====")
                if startN then
                    local snap = { n = startN, at = stamp, overlaps = {} }
                    open[startN] = snap
                    s.lastSnap = snap
                    -- The oldest flag still waiting takes it: a fight can hold a snapshot back.
                    local flag = table.remove(waiting, 1)
                    if flag then
                        flag.snap = snap
                    else
                        s.events[#s.events + 1] = { kind = "snapshot", n = startN, at = stamp, snap = snap }
                    end
                elseif endN then
                    local snap = open[endN]
                    if snap then snap.summary = summary end
                    open[endN] = nil
                elseif text:find("^overlap: ") and s.lastSnap and not s.lastSnap.summary then
                    s.lastSnap.overlaps[#s.lastSnap.overlaps + 1] = text
                end
            elseif key == "check" and text:find("^FOUND ") then
                local what = text:match("^FOUND (.*)$")
                local f = s.findings[what]
                if not f then
                    f = { what = what, at = stamp, count = 0 }
                    s.findings[what] = f
                    s.findingOrder[#s.findingOrder + 1] = f
                end
                f.count = f.count + 1
            elseif key == "check" and text:find("^ok, ") then
                s.checksOk = text
            end
            if key == "blocked" then
                -- The lines under a refusal ("  at ...") are its call stack, not more refusals.
                if not text:find("^%s") then s.refused = s.refused + 1 end
            elseif text:find("^ERROR ") then
                s.errors = s.errors + 1
            end
            local dropped = key == "core" and text:match("^%-%-%-%- (%d+) lines dropped here: the log was full")
            if dropped then s.drops[#s.drops + 1] = { n = tonumber(dropped), at = stamp } end
        end
    end
    return s
end

local function snapText(snap)
    if not snap then return "no snapshot after it" end
    return "snapshot " .. snap.n .. ", " .. (snap.summary or "its end is not in the log")
end

-- One session as report lines.
local function sessionLines(session)
    local s = readSession(session)
    local settings
    if s.layout then
        settings = s.layout
    elseif s.rowsAll > 0 then
        settings = "rows on: " .. s.rowsOn .. " of " .. s.rowsAll
    else
        settings = "layout settings ?"
    end
    local out = { table.concat({
        s.headless and "(start no longer in the log)" or (s.date or "date ?"),
        (s.first or "?") .. " to " .. (s.last or "?"),
        "addon " .. (s.addon or "?"),
        "build " .. (s.build or "unknown"),
        "game " .. (s.game or "?"),
        settings,
    }, "  ") }
    for _, e in ipairs(s.events) do
        if e.kind == "mark" then
            out[#out + 1] = "    mark " .. e.n .. " at " .. e.at
        elseif e.kind == "flag" then
            out[#out + 1] = "    flag " .. e.n .. " at " .. e.at .. ": " .. snapText(e.snap)
        else
            out[#out + 1] = "    snapshot " .. e.n .. " at " .. e.at .. " (no flag): " .. (e.snap.summary or "its end is not in the log")
        end
        if e.snap then
            for _, o in ipairs(e.snap.overlaps) do out[#out + 1] = "        " .. o end
        end
    end
    for _, f in ipairs(s.findingOrder) do
        out[#out + 1] = "    found " .. f.what .. " (first at " .. f.at .. ", " .. plural(f.count, "time", "times") .. ")"
    end
    if #s.findingOrder == 0 and s.checksOk then out[#out + 1] = "    self-checks: " .. s.checksOk end
    out[#out + 1] = "    error lines: " .. s.errors .. ", refused actions: " .. s.refused
    for _, d in ipairs(s.drops) do
        out[#out + 1] = "    " .. plural(d.n, "line", "lines") .. " dropped at " .. d.at .. ": the log was full"
    end
    return out
end

-- The "What came up" block for these sessions.
local function cameUpLines(sessions)
    local counts = {}
    for i = 1, #M.CAME_UP do counts[i] = 0 end
    for _, session in ipairs(sessions) do
        for _, line in ipairs(session.lines) do
            local stamp, key, text = splitLine(line)
            if stamp then
                for i, part in ipairs(M.CAME_UP) do
                    if not part[3] or part[3] == key then
                        local subject = part[3] and text or (key .. ": " .. text)
                        local patterns = type(part[2]) == "table" and part[2] or { part[2] }
                        for _, pattern in ipairs(patterns) do
                            if subject:find(pattern) then
                                counts[i] = counts[i] + 1
                                break
                            end
                        end
                    end
                end
            end
        end
    end
    local out, never = { "== What came up ==" }, {}
    for i, part in ipairs(M.CAME_UP) do
        if counts[i] > 0 then
            out[#out + 1] = part[1] .. ": " .. plural(counts[i], "line", "lines")
        else
            never[#never + 1] = part[1]
        end
    end
    out[#out + 1] = "never came up: " .. (#never > 0 and table.concat(never, ", ") or "nothing, every part came up")
    return out
end

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): one line on typing in chat, from the lines the
-- Chat trace row writes (Chat.lua), so the handheld keyboard's fix can be counted:
--   opens                      "opened: ..."
--   opens with a Send          an open with at least one "sent (type X, N letters)" before it closed
--   Sends with 0 letters       the keyboard handed nothing over
--   empty closes over 10 s     "closed: open N s, 0 Sends, ..." with N over 10
-- A file from before 0.31.0 has other shapes for the same events ("focus gained: ...",
-- "focus lost: ...", "sent (type X)" with no count); they are counted by their times, and a Send
-- with no count is said apart. nil when the sessions hold none of these lines (Chat trace Off).
M.CHAT_EMPTY_SECONDS = 10

local function stampSeconds(stamp)
    local h, m, sec = stamp:match("^(%d%d):(%d%d):(%d%d)")
    if not h then return nil end
    return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)
end

function M.chatLine(sessions)
    local opens, withSend, sends, zero, counted, empty = 0, 0, 0, 0, 0, 0
    for _, session in ipairs(sessions) do
        local cur -- the open not yet closed: { at = seconds, sent = false }
        for _, line in ipairs(session.lines) do
            local stamp, key, text = splitLine(line)
            if stamp and key == "chat" then
                if text:find("^opened: ") or text:find("^focus gained: ") then
                    opens = opens + 1
                    cur = { at = stampSeconds(stamp), sent = false }
                elseif text:find("^sent %(type ") then
                    sends = sends + 1
                    local n = tonumber(text:match(", (%d+) letters%)"))
                    if n then
                        counted = counted + 1
                        if n == 0 then zero = zero + 1 end
                    end
                    if cur and not cur.sent then
                        cur.sent = true
                        withSend = withSend + 1
                    end
                elseif text:find("^closed: ") then
                    local seconds, n = text:match("^closed: open ([%d%.]+) s, (%d+) Sends?")
                    if tonumber(seconds) and tonumber(seconds) > M.CHAT_EMPTY_SECONDS and tonumber(n) == 0 then empty = empty + 1 end
                    cur = nil
                elseif text:find("^focus lost: ") then
                    local now = stampSeconds(stamp)
                    if cur and not cur.sent and cur.at and now and now - cur.at > M.CHAT_EMPTY_SECONDS then empty = empty + 1 end
                    cur = nil
                end
            end
        end
    end
    if opens == 0 and sends == 0 then return nil end
    local zeroText = zero .. " with 0 letters"
    if counted < sends then zeroText = zeroText .. " (" .. (sends - counted) .. " with no count)" end
    return "chat typing: " .. plural(opens, "open", "opens") .. ", " .. withSend .. " with a Send; "
        .. plural(sends, "Send", "Sends") .. ", " .. zeroText .. "; "
        .. plural(empty, "empty close", "empty closes") .. " over " .. M.CHAT_EMPTY_SECONDS .. " seconds"
end

-- The whole report as output lines (without the line naming the file).
function M.formatReport(db)
    local lines = M.ordered(type(db) == "table" and db.debug or nil)
    local all = M.sessions(lines)
    local state = type(db) == "table" and type(db.debug) == "table" and db.debug.on == true and "on" or "off"
    local head = "Debug log: " .. plural(#lines, "line", "lines") .. ", switch " .. state .. ", " .. plural(#all, "session", "sessions")
    local shown = {}
    for i = #all, math.max(1, #all - M.REPORT_SESSIONS + 1), -1 do shown[#shown + 1] = all[i] end
    if #all > #shown then
        head = head .. " (the newest " .. #shown .. " below, " .. (#all - #shown) .. " older left out)"
    end
    -- 0.30.8: how full the log is, and once it has wrapped (`next` inside the list), from
    -- when the oldest line kept is: the time of the first line in time order.
    head = head .. ", log " .. math.floor(math.min(#lines, M.CAP) * 100 / M.CAP) .. "% full"
    local out = { head }
    local debugTable = type(db) == "table" and type(db.debug) == "table" and db.debug or nil
    local nextSlot = debugTable and debugTable.next
    if #lines > 0 and type(nextSlot) == "number" and nextSlot % 1 == 0 and nextSlot >= 1
        and type(debugTable.lines) == "table" and nextSlot <= #debugTable.lines then
        out[#out + 1] = "the log has wrapped: the oldest line kept is from " .. (lines[1]:match("^(%d%d:%d%d:%d%d)") or "?")
    end
    if #all == 0 then
        out[#out + 1] = "No debug lines: nothing to report from the log."
    else
        out[#out + 1] = ""
        out[#out + 1] = "== Sessions, newest first =="
        for _, session in ipairs(shown) do
            for _, line in ipairs(sessionLines(session)) do out[#out + 1] = line end
        end
        out[#out + 1] = ""
        for _, line in ipairs(cameUpLines(shown)) do out[#out + 1] = line end
        local chat = M.chatLine(shown)
        if chat then out[#out + 1] = chat end
    end
    out[#out + 1] = ""
    for _, line in ipairs(M.formatErrors(db)) do out[#out + 1] = line end
    local others = type(db) == "table" and db.otherErrors
    if (type(others) == "table" and #others > 0) or (type(db) == "table" and (tonumber(db.luaWarnings) or 0) > 0) then
        out[#out + 1] = ""
        for _, line in ipairs(M.formatOthers(db)) do out[#out + 1] = line end
    end
    return out
end

-- A path as one word for the shell.
local function shellQuote(path)
    return "'" .. path:gsub("'", "'\\''") .. "'"
end

-- For --report: `path` itself when it is a file; for a folder, its newest
-- *.lua by the time it was last written. Returns the file and whether a folder
-- was given, or nil and a reason. This runs outside the saved file's empty
-- environment (M.load).
function M.resolve(path)
    local probe = io.popen("[ -d " .. shellQuote(path) .. " ] && echo folder", "r")
    local answer = probe and probe:read("*l")
    if probe then probe:close() end
    if answer ~= "folder" then return path, false end
    local folder = path:gsub("/+$", "")
    if folder == "" then folder = "/" end
    local list = io.popen("ls -t -- " .. shellQuote(folder) .. "/*.lua 2>/dev/null", "r")
    local newest = list and list:read("*l")
    if list then list:close() end
    if not newest or newest == "" then return nil, "no .lua file in the folder " .. path end
    return newest, true
end

local USAGE = "usage: scripts/read-log.sh <saved PocketEssentials.lua> [--grep <lua pattern>] [--errors]"
    .. "\n       scripts/read-log.sh --report <saved PocketEssentials.lua, or a folder: its newest .lua>"

function M.main(args)
    local path, opts = nil, {}
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--errors" then
            opts.errorsOnly = true
        elseif a == "--report" then
            opts.report = true
        elseif a == "--grep" then
            i = i + 1
            opts.grep = args[i]
            if not opts.grep then return 2, { USAGE } end
        elseif a:sub(1, 2) == "--" or path then
            return 2, { USAGE }
        else
            path = a
        end
        i = i + 1
    end
    if not path then return 2, { USAGE } end
    if opts.report then
        -- The report is one fixed reading: a search or the saved errors alone are other commands.
        if opts.grep or opts.errorsOnly then return 2, { USAGE } end
        local file, fromFolder = M.resolve(path)
        if not file then return 1, { "error: " .. fromFolder } end
        local db, err = M.load(file)
        if not db then return 1, { "error: " .. err } end
        local out = M.formatReport(db)
        table.insert(out, 1, (fromFolder and "Report from the newest file in the folder: " or "Report from ") .. file)
        return 0, out
    end
    local db, err = M.load(path)
    if not db then return 1, { "error: " .. err } end
    local out, formatErr = M.format(db, opts)
    if not out then return 2, { "error: " .. formatErr } end
    return 0, out
end

-- Run as a command only when this file is the script luajit was given.
if type(arg) == "table" and type(arg[0]) == "string" and arg[0]:match("read%-log%.lua$") then
    local status, out = M.main(arg)
    local stream = status == 0 and io.stdout or io.stderr
    for _, line in ipairs(out) do stream:write(line, "\n") end
    os.exit(status)
end

return M
