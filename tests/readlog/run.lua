-- Tests for the debug log reader (scripts/read-log.lua).
--
--   luajit tests/readlog/run.lua <repo root>
--
-- Sources: docs/superpowers/specs/2026-11-17-debug-log.md ("scripts/read-log.sh <file> prints
-- the log and the saved errors as plain text, one block per play session"; "the saved file is
-- loaded with no access to files or the system") and Core.lua "Debug log" (the ring: once
-- full, the oldest line is at `next`).
-- The report: docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, C6 ("--report").
-- Saved files for the loader are written under the system temp folder and removed.
--
-- Prints "Read-log: N checks" on pass; exit 1 and FAIL: lines otherwise.
local root = arg[1]
if not root then
    io.stderr:write("usage: luajit tests/readlog/run.lua <repo root>\n")
    os.exit(2)
end

local R = dofile(root .. "/scripts/read-log.lua")
local failures, checks = {}, 0

local function show(v)
    if type(v) ~= "table" then return type(v) == "string" and string.format("%q", v) or tostring(v) end
    local out = {}
    for i, item in ipairs(v) do out[i] = show(item) end
    return "{" .. table.concat(out, ", ") .. "}"
end

local function eq(actual, expected, what)
    checks = checks + 1
    if show(actual) ~= show(expected) then
        failures[#failures + 1] = what .. ": expected " .. show(expected) .. ", got " .. show(actual)
    end
end

local function check(cond, what)
    checks = checks + 1
    if not cond then failures[#failures + 1] = what end
end

local temps = {}
local function tempFile(text)
    -- $TMPDIR first: os.tmpname() always uses /tmp, which the command sandbox blocks.
    local dir = os.getenv("TMPDIR")
    local path = dir and string.format("%s/pe-test-%d-%d", (dir:gsub("/$", "")), os.time(), #temps + 1)
        or os.tmpname()
    temps[#temps + 1] = path
    local f = assert(io.open(path, "wb"))
    f:write(text)
    f:close()
    return path
end

---------------------------------------------------------------------------
-- Order: the ring is unwrapped from `next`
---------------------------------------------------------------------------

eq(R.ordered({ lines = { "a", "b", "c" }, next = 4 }), { "a", "b", "c" }, "a log that has not wrapped reads from slot 1")
eq(R.ordered({ lines = { "d", "e", "b", "c" }, next = 3 }), { "b", "c", "d", "e" }, "a wrapped log reads from next")
eq(R.ordered({ lines = { "e", "b", "c", "d" }, next = 2 }), { "b", "c", "d", "e" }, "wrapped, next at slot 2")
eq(R.ordered({ lines = { "a", "b", "c" }, next = 1 }), { "a", "b", "c" }, "full with next back at slot 1")
eq(R.ordered({ lines = {}, next = 1 }), {}, "an empty log")
eq(R.ordered(nil), {}, "no debug table")
eq(R.ordered({ on = true }), {}, "a debug table with no lines")
eq(R.ordered({ lines = { "a", "b" } }), { "a", "b" }, "no next")
eq(R.ordered({ lines = { "a", "b" }, next = "2" }), { "a", "b" }, "next is not a number")
eq(R.ordered({ lines = { "a", "b" }, next = 1.5 }), { "a", "b" }, "next is not a whole number")
eq(R.ordered({ lines = { "a", 7, "b" }, next = 4 }), { "a", "b" }, "an entry that is not text is left out")

-- The size the addon uses: 10,000 lines, wrapped part-way.
do
    local lines = {}
    for i = 1, 10000 do lines[i] = "line " .. (i <= 250 and 10000 + i or i) end   -- slots 1..250 were written again
    local got = R.ordered({ lines = lines, next = 251 })
    eq(#got, 10000, "a full log keeps every line")
    eq(got[1], "line 251", "the oldest line of a full log")
    eq(got[10000], "line 10250", "the newest line of a full log")
end

---------------------------------------------------------------------------
-- Output: one block per session, --grep, the saved errors
---------------------------------------------------------------------------

local db = {
    debug = {
        on = true, next = 3,
        lines = {
            "10:00:07.000 sellJunk: sold 2",                                  -- slots 1 and 2 are the newest
            "10:00:08.000 core: fight started",
            "09:00:01.000 sellJunk: vendor opened",                           -- the oldest: its session header was replaced
            "09:30:00.000 core: ---- session ---- 2026-11-17 addon=0.0.7",
            "09:30:05.000 bags: combined",
            "10:00:00.000 core: ---- debug log switched on ---- 2026-11-17 addon=0.0.7",
            "10:00:06.000 sellJunk: vendor opened",
        },
    },
    errors = {
        { module = "bags", msg = "attempt to index a nil value", count = 3, last = 0, stack = "Bags.lua:10: in function 'x'\nCore.lua:5: in function 'y'\n" },
        "junk",
        { module = "blocked", msg = "The game blocked UseContainerItem", count = 1 },
    },
}

eq(R.format(db), {
    "Debug log: 7 lines, switch on",
    "",
    "== Earlier lines (the start of this session is no longer in the log) ==",
    "09:00:01.000 sellJunk: vendor opened",
    "",
    "== Session 1 ==",
    "09:30:00.000 core: ---- session ---- 2026-11-17 addon=0.0.7",
    "09:30:05.000 bags: combined",
    "",
    "== Session 2 ==",
    "10:00:00.000 core: ---- debug log switched on ---- 2026-11-17 addon=0.0.7",
    "10:00:06.000 sellJunk: vendor opened",
    "10:00:07.000 sellJunk: sold 2",
    "10:00:08.000 core: fight started",
    "",
    "== Saved errors (Help tab): 2 entries ==",
    "",
    "bags   x3",
    "  attempt to index a nil value",
    "    Bags.lua:10: in function 'x'",
    "    Core.lua:5: in function 'y'",
    "",
    "blocked   x1",
    "  The game blocked UseContainerItem",
}, "the whole output")

eq(R.format(db, { grep = "sellJunk: vendor" }), {
    "Debug log: 7 lines, switch on",
    "",
    "== Earlier lines (the start of this session is no longer in the log) ==",
    "09:00:01.000 sellJunk: vendor opened",
    "",
    "== Session 2 ==",
    "10:00:06.000 sellJunk: vendor opened",
}, "--grep prints only matching lines, under their session")

eq(R.format(db, { grep = "^10:00:0[78]" }), {
    "Debug log: 7 lines, switch on",
    "",
    "== Session 2 ==",
    "10:00:07.000 sellJunk: sold 2",
    "10:00:08.000 core: fight started",
}, "--grep takes a Lua pattern")

do
    local out, err = R.format(db, { grep = "[" })
    check(out == nil and type(err) == "string" and err:find("bad pattern", 1, true), "a bad pattern is reported, not raised")
end

eq(R.format(db, { errorsOnly = true })[1], "== Saved errors (Help tab): 2 entries ==", "--errors prints the saved errors only")
eq(#R.format(db, { errorsOnly = true }), 9, "--errors line count")
eq(R.format({}), { "Debug log: 0 lines, switch off", "", "== Saved errors (Help tab): 0 entries ==" }, "saved settings with no debug table and no errors")
eq(R.format({ debug = "junk", errors = "junk" }), { "Debug log: 0 lines, switch off", "", "== Saved errors (Help tab): 0 entries ==" }, "damaged tables")

---------------------------------------------------------------------------
-- Catch all errors: the others' list grouped by source (spec 2026-11-20-
-- error-catcher-and-probe-panel, "Reading")
---------------------------------------------------------------------------

do
    local others = {
        errors = {},
        luaWarnings = 2,
        otherErrors = {
            { source = "Blizzard", msg = "Blizzard_WorldMap/Map.lua:9: oops", stack = "Map.lua:9: in function 'A'\nMap.lua:3: in function 'B'", count = 1, last = 0 },
            { source = "ExampleAddon", msg = "ExampleAddon/Main.lua:40: boom", stack = "", count = 3, last = 0 },
            "junk",
            { source = "Blizzard", msg = "Blizzard_Other/X.lua:1: again", count = 4, last = 0 },
        },
    }
    eq(R.formatOthers(others), {
        "== Other errors (Catch all errors): 3 entries, 2 Lua warnings ==",
        "",
        "Blizzard   5 times",
        "  x1",
        "    Blizzard_WorldMap/Map.lua:9: oops",
        "      Map.lua:9: in function 'A'",
        "      Map.lua:3: in function 'B'",
        "  x4",
        "    Blizzard_Other/X.lua:1: again",
        "",
        "ExampleAddon   3 times",
        "  x3",
        "    ExampleAddon/Main.lua:40: boom",
    }, "the others' list grouped by source, the busiest first")
    local all = R.format(others, { errorsOnly = true })
    eq(all[3], "== Other errors (Catch all errors): 3 entries, 2 Lua warnings ==", "--errors prints the others' list after the saved errors")
    eq(R.formatOthers({ otherErrors = "junk" }), { "== Other errors (Catch all errors): 0 entries, 0 Lua warnings ==" }, "a damaged others' list")
end

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, section 3): another addon's refused
-- actions are listed by addon after the Lua errors, with their count and last time.
do
    local last1, last2 = os.time({ year = 2026, month = 12, day = 26, hour = 10, min = 5 }), os.time({ year = 2026, month = 12, day = 26, hour = 9, min = 0 })
    local db = {
        otherErrors = {
            { source = "OtherAddon", msg = "The game forbade UseAction() for this addon (in a fight)", stack = "", count = 1, last = last1, refusal = true },
            { source = "ExampleAddon", msg = "ExampleAddon/Main.lua:40: boom", stack = "", count = 1, last = 0 },
            { source = "OtherAddon", msg = "The game forbade UseAction() for this addon (out of a fight)", stack = "", count = 1, last = last2, refusal = true },
        },
    }
    local expected = {
        "== Other errors (Catch all errors): 3 entries, 0 Lua warnings ==",
        "",
        "ExampleAddon   1 time",
        "  x1",
        "    ExampleAddon/Main.lua:40: boom",
        "",
        "Refused actions of other addons: 2",
        "OtherAddon   2 times   last: 2026-12-26 10:05",
        "  x1   last: 2026-12-26 10:05",
        "    The game forbade UseAction() for this addon (in a fight)",
        "  x1   last: 2026-12-26 09:00",
        "    The game forbade UseAction() for this addon (out of a fight)",
    }
    eq(R.formatOthers(db), expected, "refusals listed by addon after the Lua errors")
    local report = R.formatReport(db)
    local text = table.concat(report, "\n")
    check(text:find("\nRefused actions of other addons: 2\nOtherAddon   2 times   last: 2026-12-26 10:05\n", 1, true) ~= nil,
        "the report does not list the refusals: " .. text)
    local errorsOnly = R.format(db, { errorsOnly = true })
    check(table.concat(errorsOnly, "\n"):find("Refused actions of other addons: 2", 1, true) ~= nil, "--errors does not list the refusals")
end

---------------------------------------------------------------------------
-- The report (--report): spec 2026-12-14-0.26.0-cleanup.md, C6
---------------------------------------------------------------------------

do
    local H = " game=1.60.1 (71346) gamepadUI=on screen=1365x768 scale 1.00 features=bags,ctrlLayout"
    local report = {
        luaWarnings = 0,
        errors = { { module = "bags", msg = "attempt to index a nil value", count = 1, last = 0 } },
        debug = {
            on = true, next = 34,
            lines = {
                -- A session as 0.25.0 wrote it: batch lines and a mark.
                "09:00:00.000 core: ---- session ---- 2026-12-13 addon=0.25.0" .. H,
                "09:00:00.000 core: batch: 0.24.0 rows: b24Combo=on b24Totems=off b24Happy=on",
                "09:00:00.000 core: batch: 0.25.0 rows: b25Party=off b25Raid=on",
                "09:00:01.000 ctrlLayout: b24Combo: not for a HUNTER, nothing made",
                "09:00:02.000 ctrlLayout: happiness: none",
                "09:00:03.000 party: hidden, not in a group",
                "09:00:04.000 bags: junk coins: 0 shown",
                "09:01:00.250 mark: ==== section 4 ====",
                "09:02:00.000 core: fight started",
                "09:02:30.000 core: fight ended",
                "09:03:00.000 bags: sorting",
                -- A session as 0.26.0 writes it.
                "10:00:00.000 core: ---- session ---- 2026-12-14 addon=0.26.0" .. H .. " build=test",
                "10:00:00.000 core: layout settings: slim=1 map=square size=100 panels=100 team=on quests=off debuffs=auto timers=on aside=off",
                "10:00:03.000 core: ---- 12 lines dropped here: the log was full ----",
                "10:00:05.000 check: FOUND layout-not-placed | the pieces were not placed",
                "10:01:00.000 flag: ==== flag 1 ====",
                "10:01:00.000 core: fight started",
                "10:01:10.000 flag: ==== flag 2 ====",
                "10:01:20.000 check: FOUND off-screen | the map lies partly off the screen",
                "10:01:30.000 check: FOUND layout-not-placed | the pieces were not placed",
                "10:01:40.000 snapshot: ==== snapshot 7 ==== section 4",
                "10:01:40.000 snapshot: piece: map | l=10 b=10 w=100 h=100",
                "10:01:40.000 snapshot: overlap: map + quest timer | 4.0 x 2.5 units (6 x 4 px)",
                "10:01:40.000 snapshot: ==== snapshot 7 end ==== 31 pieces, 0 not found, 1 overlaps",
                "10:02:00.000 party: 2 teammates shown",
                "10:02:01.000 party: 1 teammate shown",
                "10:02:02.000 ctrlLayout: combo: shown for rogue",
                "10:02:03.000 bags: ERROR attempt to index a nil value",
                "10:02:04.000 blocked: ERROR The game blocked UseContainerItem",
                "10:02:04.000 blocked:   at Bags.lua:10",
                "10:02:05.000 bags: junk coins: 3 shown",
                "10:02:06.000 chat: quick slots: mount tapped: summon 12",
                "10:02:07.500 chat: quick slots: mount choice: 12",
            },
        },
    }
    eq(R.formatReport(report), {
        "Debug log: 33 lines, switch on, 2 sessions, log 0% full",
        "",
        "== Sessions, newest first ==",
        "2026-12-14  10:00:00 to 10:02:07  addon 0.26.0  build test  game 1.60.1 (71346)  slim=1 map=square size=100 panels=100 team=on quests=off debuffs=auto timers=on aside=off",
        "    flag 1 at 10:01:00: snapshot 7, 31 pieces, 0 not found, 1 overlaps",
        "        overlap: map + quest timer | 4.0 x 2.5 units (6 x 4 px)",
        "    flag 2 at 10:01:10: no snapshot after it",
        "    found layout-not-placed | the pieces were not placed (first at 10:00:05, 2 times)",
        "    found off-screen | the map lies partly off the screen (first at 10:01:20, 1 time)",
        "    error lines: 1, refused actions: 1",
        "    12 lines dropped at 10:00:03: the log was full",
        "2026-12-13  09:00:00 to 09:03:00  addon 0.25.0  build unknown  game 1.60.1 (71346)  rows on: 3 of 5",
        "    mark 4 at 09:01:00",
        "    error lines: 0, refused actions: 0",
        "",
        "== What came up ==",
        "fights: 2 lines",
        "combo points: 1 line",
        "teammate boxes: 2 lines",
        "junk coins: 1 line",
        "bag sort: 1 line",
        "mount square: 1 line",
        "never came up: pet happiness, totems, raid frames, your debuffs, quest timer, spell wheels, resting zzz, sell junk, repair, chat picker, arrange, quest icons, quest arrow",
        "",
        "== Saved errors (Help tab): 1 entry ==",
        "",
        "bags   x1",
        "  attempt to index a nil value",
    }, "the whole report")

    -- A snapshot nobody flagged, one whose end is missing, a clean self-check, the others' list.
    eq(R.formatReport({
        otherErrors = { { source = "Blizzard", msg = "oops", count = 1, last = 0 } },
        debug = { lines = {
            "08:59:59.000 bags: sorting",
            "09:00:00.000 core: ---- debug log switched on ---- 2026-12-14 addon=0.26.0 game=1.60.1 (71346) build=release",
            "09:00:05.000 check: ok, 7 checks",
            "09:00:06.000 snapshot: ==== snapshot 1 ==== section 0",
            "09:00:06.000 snapshot: ==== snapshot 1 end ==== 30 pieces, 1 not found, 0 overlaps",
            "09:00:07.000 flag: ==== flag 3 ====",
            "09:00:08.000 snapshot: ==== snapshot 2 ==== section 0",
        } },
    }), {
        "Debug log: 7 lines, switch off, 2 sessions, log 0% full",
        "",
        "== Sessions, newest first ==",
        "2026-12-14  09:00:00 to 09:00:08  addon 0.26.0  build release  game 1.60.1 (71346)  layout settings ?",
        "    snapshot 1 at 09:00:06 (no flag): 30 pieces, 1 not found, 0 overlaps",
        "    flag 3 at 09:00:07: snapshot 2, its end is not in the log",
        "    self-checks: ok, 7 checks",
        "    error lines: 0, refused actions: 0",
        "(start no longer in the log)  08:59:59 to 08:59:59  addon ?  build unknown  game ?  layout settings ?",
        "    error lines: 0, refused actions: 0",
        "",
        "== What came up ==",
        "bag sort: 1 line",
        "never came up: fights, combo points, pet happiness, totems, teammate boxes, raid frames, your debuffs, quest timer, spell wheels, resting zzz, junk coins, sell junk, repair, chat picker, mount square, arrange, quest icons, quest arrow",
        "",
        "== Saved errors (Help tab): 0 entries ==",
        "",
        "== Other errors (Catch all errors): 1 entry, 0 Lua warnings ==",
        "",
        "Blizzard   1 time",
        "  x1",
        "    oops",
    }, "a report with an unflagged snapshot, an unfinished one, a clean self-check and the others' list")

    eq(R.formatReport({}), {
        "Debug log: 0 lines, switch off, 0 sessions, log 0% full",
        "No debug lines: nothing to report from the log.",
        "",
        "== Saved errors (Help tab): 0 entries ==",
    }, "a report from a file with an empty log")
    eq(R.formatReport({ debug = "junk", errors = "junk" })[2], "No debug lines: nothing to report from the log.", "a report from damaged tables")

    -- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): the chat typing line of the report, from the
    -- lines the Chat trace row writes.
    do
        local S = "08:00:00.000 core: ---- session ---- 2026-12-29 addon=0.31.0 game=1.60.1 (71619) build=test"
        local function chatLine(lines)
            for _, line in ipairs(R.formatReport({ debug = { lines = lines } })) do
                if line:find("^chat typing: ") then return line end
            end
            return nil
        end
        eq(chatLine({ S, "08:00:01.000 chat: picker opened: 5 targets, 2 whisper entries, 0 marked, quick messages to SAY",
            "08:00:02.000 chat: typing line: box=ChatFrame1 \"General\" docked=y minimized=n bar=n why=pick" }), nil,
            "no chat typing line without a trace line")
        local lines = {
            S,
            "08:00:01.000 chat: picker opened: 5 targets, 2 whisper entries, 0 marked, quick messages to SAY",
            "08:00:02.000 chat: picked Guild, box already open no, A lent yes, box=ChatFrame1 dock=ChatFrame1",
            -- An open with one Send.
            "08:00:03.000 chat: opened: t=GUILD/GUILD f=y sh=y act=y last=y held=y cf=chat ui=y foot=y txt=0 box=ChatFrame1 dock=ChatFrame1",
            "08:00:07.000 chat: sent (type GUILD, 14 letters)",
            "08:00:09.000 chat: closed: open 4.9 s, 1 Send, held=n foot=n",
            -- An open with two Sends, the second with nothing in the box.
            "08:01:00.000 chat: opened: t=SAY/SAY f=y sh=y act=y last=y held=y cf=chat ui=y foot=y txt=0 box=ChatFrame1 dock=ChatFrame1",
            "08:01:05.000 chat: sent (type SAY, 5 letters)",
            "08:01:06.000 chat: text arrived after Send: 1 letters",
            "08:01:09.000 chat: sent (type SAY, 0 letters)",
            "08:01:11.000 chat: closed: open 10.4 s, 2 Sends, held=n foot=n",
            -- Opened and left with nothing sent: a long one and a short one.
            "08:02:00.000 chat: opened: t=SAY/SAY f=y sh=y act=y last=y held=y cf=chat ui=y foot=y txt=0 box=ChatFrame1 dock=ChatFrame1",
            "08:02:13.000 chat: closed: open 12.3 s, 0 Sends, held=n foot=n",
            "08:03:00.000 chat: opened: t=SAY/SAY f=y sh=y act=y last=y held=y cf=chat ui=y foot=y txt=0 box=ChatFrame1 dock=ChatFrame1",
            "08:03:03.000 chat: closed: open 2.0 s, 0 Sends, held=y foot=y",
            -- A Send whose count could not be read, and an open the session ended on.
            "08:04:00.000 chat: opened: t=SAY/SAY f=y sh=y act=y last=y held=y cf=chat ui=y foot=y txt=0 box=ChatFrame1 dock=ChatFrame1",
            "08:04:02.000 chat: sent (type SAY, ? letters)",
        }
        eq(chatLine(lines), "chat typing: 5 opens, 3 with a Send; 4 Sends, 1 with 0 letters (1 with no count); "
            .. "1 empty close over 10 seconds", "the chat typing line")
        local report = R.formatReport({ debug = { lines = lines } })
        local at
        for i, line in ipairs(report) do
            if line:find("^never came up: ") then at = i end
        end
        check(at and report[at + 1] and report[at + 1]:find("^chat typing: "), "the chat typing line is not under What came up")
        -- A file from 0.30.8: its shapes are read without failing, the opens and closes by their times.
        eq(chatLine({
            "08:42:40.000 core: ---- session ---- 2026-12-28 addon=0.30.8 game=1.60.1 (71619) build=test",
            "08:42:41.000 chat: focus flapped 10 times at login",
            "08:42:48.230 chat: picker opened",
            "08:42:48.230 chat: picker drawn: 5 targets, 2 whisper entries, 0 marked, quick messages to SAY",
            "08:42:49.405 chat: tapped: GUILD",
            "08:42:49.405 chat: picked Guild, box already open no, A lent yes",
            "08:42:51.489 chat: focus gained: held no, A=OPENCHAT",
            "08:42:51.489 chat: after A opened chat (+1 more): t=GUILD/GUILD f=y sh=y act=y last=y held=y cf=chat ui=y foot=y A=CLICK IFB_PAD1 X=CLICK IFB_PAD3 m=n ch=n txt=0",
            "08:42:55.447 chat: sent (type GUILD)",
            "08:42:56.298 chat: focus lost: box shown yes, held no",
            "08:43:00.000 chat: focus gained: held no, A=OPENCHAT",
            "08:43:15.000 chat: focus lost: box shown yes, held no",
            "08:43:16.000 chat: now: t=SAY/SAY f=n sh=y act=n last=y held=n cf=none ui=n foot=n A=none X=none m=n ch=n txt=0",
            "08:43:17.000 chat: STUCK SIGN: focus came back while the controller still held the chat window",
        }), "chat typing: 2 opens, 1 with a Send; 1 Send, 0 with 0 letters (1 with no count); 1 empty close over 10 seconds",
            "the chat typing line from a 0.30.8 file")
        -- The picker's new line still counts as the chat picker coming up.
        local text = table.concat(report, "\n")
        check(text:find("\nchat picker: 1 line\n", 1, true), "picker opened with its counts is not counted: " .. text)
    end

    -- More than 10 sessions: the newest 10, and what came up only from those.
    do
        local lines = {}
        for i = 1, 12 do
            lines[#lines + 1] = string.format("%02d:00:00.000 core: ---- session ---- 2026-12-%02d addon=0.26.0 build=test", i, i)
            lines[#lines + 1] = string.format("%02d:00:01.000 %s", i, i <= 2 and "bags: sorting" or "core: fight started")
        end
        local out = R.formatReport({ debug = { lines = lines } })
        eq(out[1], "Debug log: 24 lines, switch off, 12 sessions (the newest 10 below, 2 older left out), log 0% full", "more than 10 sessions: the count line")
        eq(out[4], "2026-12-12  12:00:00 to 12:00:01  addon 0.26.0  build test  game ?  layout settings ?", "more than 10 sessions: the newest first")
        eq(out[22], "2026-12-03  03:00:00 to 03:00:01  addon 0.26.0  build test  game ?  layout settings ?", "more than 10 sessions: the tenth is the last")
        eq(out[24], "", "more than 10 sessions: nothing after the tenth")
        eq(out[26], "fights: 10 lines", "what came up counts the sessions shown")
        check(out[27]:find("^never came up: ") and out[27]:find("bag sort", 1, true), "a part seen only in a session left out counts as never came up")
    end

    -- Every part of the table has a name, patterns that are valid, and a feature word.
    for i, part in ipairs(R.CAME_UP) do
        local patterns = type(part[2]) == "table" and part[2] or { part[2] }
        local ok = type(part[1]) == "string" and type(part[3]) == "string" and #patterns > 0
        for _, pattern in ipairs(patterns) do ok = ok and type(pattern) == "string" and pcall(string.find, "", pattern) end
        check(ok, "What came up entry " .. i .. " is not { name, pattern(s), key }")
    end

    -- The command: a file, a folder (its newest .lua), and the usage errors.
    local function saved(line)
        return 'PocketEssentialsDB = { debug = { lines = { "10:00:00.000 core: ---- session ---- 2026-12-14 addon=' .. line .. '" } } }'
    end
    local file = tempFile(saved("0.26.0"))
    local status, out = R.main({ "--report", file })
    eq(status, 0, "--report: exit status for a file")
    eq(out and out[1], "Report from " .. file, "--report names the file first")
    eq(out and out[2], "Debug log: 1 line, switch off, 1 session, log 0% full", "--report: the count line")
    eq((R.main({ file, "--report" })), 0, "--report after the file")
    eq((R.main({ "--report", file, "--grep", "x" })), 2, "--report with --grep is a usage error")
    eq((R.main({ "--grep", "x", file, "--report" })), 2, "--grep with --report is a usage error")
    eq((R.main({ "--report", file, "--errors" })), 2, "--report with --errors is a usage error")
    eq((R.main({ "--report" })), 2, "--report with no file is a usage error")
    eq((R.main({ "--report", file .. ".missing" })), 1, "--report: exit status for a missing file")

    -- A folder whose name and files have spaces, brackets and a quote.
    local folder = tempFile("") .. " dir (1) it's"
    os.remove(temps[#temps])
    local function sh(path) return "'" .. path:gsub("'", "'\\''") .. "'" end
    local function put(name, text, stamp)
        local path = folder .. "/" .. name
        local f = assert(io.open(path, "wb"))
        f:write(text)
        f:close()
        os.execute("touch -t " .. stamp .. " " .. sh(path))
        return path
    end
    -- os.execute answers 0 under plain LuaJIT and true where it is built with 5.2 behaviour (CI's apt LuaJIT).
    local made = os.execute("mkdir -p " .. sh(folder))
    if made == 0 or made == true then
        eq((R.main({ "--report", folder })), 1, "--report: exit status for a folder with no .lua file")
        local older = put("PocketEssentials.lua", saved("0.25.0"), "202612130900")
        local newest = put("PocketEssentials (1).lua", saved("0.26.0"), "202612140900")
        local notLua = put("newest.txt", "not a saved file", "202612141200")
        for _, given in ipairs({ folder, folder .. "/" }) do
            local folderStatus, folderOut = R.main({ "--report", given })
            eq(folderStatus, 0, "--report: exit status for a folder")
            eq(folderOut and folderOut[1], "Report from the newest file in the folder: " .. newest, "--report on a folder names the newest .lua first")
            check(folderOut and folderOut[5] and folderOut[5]:find("addon 0.26.0", 1, true), "--report on a folder read the newest .lua")
        end
        eq(select(2, R.resolve(newest)), false, "a file is not taken for a folder")
        os.remove(older)
        os.remove(newest)
        os.remove(notLua)
        os.execute("rmdir " .. sh(folder))
    else
        check(false, "the test folder could not be made")
    end
end

---------------------------------------------------------------------------
-- Loading the file: text only, nothing reachable from inside it
---------------------------------------------------------------------------

do
    local good = tempFile('\nPocketEssentialsDB = {\n["debug"] = {\n["on"] = true,\n["next"] = 3,\n["lines"] = {\n"a", -- [1]\n"b", -- [2]\n},\n},\n["errors"] = {\n},\n}\n')
    local loaded, err = R.load(good)
    check(type(loaded) == "table", "a saved file as the game writes it did not load: " .. tostring(err))
    eq(loaded and R.ordered(loaded.debug), { "a", "b" }, "lines from a loaded file")

    local status, out = R.main({ good })
    eq(status, 0, "exit status for a good file")
    eq(out and out[1], "Debug log: 2 lines, switch on", "first line printed for a good file")
    eq((R.main({ good, "--grep" })), 2, "--grep with no pattern is a usage error")
    eq((R.main({})), 2, "no file is a usage error")
    eq((R.main({ good, "--bogus" })), 2, "an unknown option is a usage error")

    for name, body in pairs({
        os = "PocketEssentialsDB = { debug = { lines = { os.date() } } }",
        io = "local f = io.open('/etc/hosts') PocketEssentialsDB = {}",
        require = "require('os') PocketEssentialsDB = {}",
        loadstring = "loadstring('return 1')() PocketEssentialsDB = {}",
        getfenv = "getfenv(0).os.exit(0) PocketEssentialsDB = {}",
        dofile = "dofile('/etc/hosts') PocketEssentialsDB = {}",
    }) do
        local got, reason = R.load(tempFile(body))
        check(got == nil and type(reason) == "string", "a file that uses " .. name .. " was loaded")
    end

    local empty = R.load(tempFile("PocketEssentialsDB = { seen = _G, count = (function() local n = 0 return n end)() }"))
    check(type(empty) == "table" and empty.seen == nil, "the file can see the real globals")

    local compiled = tempFile(string.dump(function() PocketEssentialsDB = {} end))
    local got, reason = R.load(compiled)
    check(got == nil and tostring(reason):find("compiled", 1, true), "compiled code was loaded")

    check(R.load(tempFile("this is not lua")) == nil, "a file that is not Lua was loaded")
    check(R.load(tempFile("SomethingElse = {}")) == nil, "a file without PocketEssentialsDB was loaded")
    check(R.load(tempFile("")) == nil, "an empty file was loaded")
    local missing = good .. ".missing"
    check(R.load(missing) == nil, "a missing file was loaded")
    eq((R.main({ missing })), 1, "exit status for a missing file")

    -- A file that never finishes is stopped.
    local stuck, why = R.load(tempFile("while true do end"))
    check(stuck == nil and tostring(why):find("too long", 1, true), "a file that never finishes was not stopped: " .. tostring(why))
end

-- 0.30.0 (spec §6): "Keep chat over a reload" saves chat lines in PocketEssentialsCharDB.chatKeep.
-- No reader output may ever carry them: not the plain print, not --errors, not --report, whether
-- the lines sit in the character's table (another file) or, by a mistake, in the account's.
do
    local LINE = "PRIVATE-WHISPER-TEXT-4417"
    local keep = 'chatKeep = { [1] = { tab = "General", lines = { { "' .. LINE .. '", 1, 1, 1 } } } }'
    local both = 'PocketEssentialsDB = { ' .. keep .. ', debug = { lines = { "10:00:00.000 core: ---- session ---- 2026-12-17 addon=0.30.0", "10:00:01.000 chat: chatKeep: restored 3 lines in 1 windows, skipped 0" } } }\n'
        .. 'PocketEssentialsCharDB = { ' .. keep .. ' }'
    local only = 'PocketEssentialsCharDB = { ' .. keep .. ' }'
    local function printed(args)
        local status, out = R.main(args)
        local parts = {}
        for _, l in ipairs(type(out) == "table" and out or {}) do parts[#parts + 1] = tostring(l) end
        return status, table.concat(parts, "\n")
    end
    local file, charFile = tempFile(both), tempFile(only)
    for _, args in ipairs({ { file }, { file, "--errors" }, { "--report", file }, { file, "--grep", "chatKeep" },
        { charFile }, { "--report", charFile } }) do
        local _, text = printed(args)
        check(not text:find(LINE, 1, true), "test_report_never_prints_chatKeep: the saved line was printed by " .. table.concat(args, " "))
    end
    -- The debug line about the restore (counts only) does read normally.
    local _, text = printed({ file, "--grep", "chatKeep" })
    check(text:find("restored 3 lines in 1 windows", 1, true) ~= nil, "the counts line was not readable")
end

---------------------------------------------------------------------------
-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, 4): the addon keeps 120,000 lines in a
-- ring and does no tidying; the reader puts them in time order, folds runs of the same line
-- and says in --report how full the log is.
---------------------------------------------------------------------------

do
    local CAP = 120000 -- Core.lua DEBUG_CAP: the real size of a full saved log
    eq(R.CAP, CAP, "the reader's size of a full log")

    -- A full log that wrapped: slots 1..500 were written again.
    local lines = {}
    for i = 1, CAP do lines[i] = "p" .. i end
    for i = 1, 500 do lines[i] = "p" .. (CAP + i) end
    local got = R.ordered({ lines = lines, next = 501 })
    eq(#got, CAP, "a full wrapped log keeps every line")
    eq(got[1], "p501", "a full wrapped log reads from its oldest line")
    eq(got[CAP - 500], "p120000", "a full wrapped log: the line before the wrap")
    eq(got[CAP], "p120500", "a full wrapped log: the newest line last")
end

do
    local SESSION = "09:59:59.000 core: ---- session ---- 2026-12-26 addon=0.30.8"
    local lines = { SESSION }
    for i = 0, 9 do lines[#lines + 1] = string.format("10:00:%02d.500 ctrlLayout: slim bars: target bar hidden", i) end
    lines[#lines + 1] = "10:00:10.000 ctrlLayout: slim bars: target bar shown"
    lines[#lines + 1] = "10:00:11.000 ctrlLayout: slim bars: target bar hidden"
    lines[#lines + 1] = "10:00:12.000 ctrlLayout: slim bars: target bar hidden"
    local db = { debug = { lines = lines } }
    eq(R.formatLog(db), {
        "Debug log: 14 lines, switch off",
        "",
        "== Session 1 ==",
        SESSION,
        "10:00:00.500 ctrlLayout: slim bars: target bar hidden  (x 10 the same, until 10:00:09)",
        "10:00:10.000 ctrlLayout: slim bars: target bar shown",
        "10:00:11.000 ctrlLayout: slim bars: target bar hidden  (x 2 the same, until 10:00:12)",
    }, "a run of the same line prints once with a count")
    eq(R.formatLog(db, "hidden"), {
        "Debug log: 14 lines, switch off",
        "",
        "== Session 1 ==",
        "10:00:00.500 ctrlLayout: slim bars: target bar hidden  (x 10 the same, until 10:00:09)",
        "10:00:11.000 ctrlLayout: slim bars: target bar hidden  (x 2 the same, until 10:00:12)",
    }, "--grep folds a run of the same line too")

    -- Never folded: errors, refused actions, flags, self-checks, marks, snapshots, resets,
    -- any line about a refusal, and session starts.
    for _, text in ipairs({
        "errors: Bags.lua:10: attempt to index a nil value",
        "bags: ERROR attempt to index a nil value",
        "blocked: ERROR The game blocked UseContainerItem",
        "flag: ==== flag 1 ====",
        "check: FOUND off-screen | the map lies partly off the screen",
        "mark: ==== section 1 ====",
        "snapshot: piece: map | l=10 b=10 w=100 h=100",
        "reset: started as a new player",
        "core: a refusal of another addon's action",
    }) do
        local list = {}
        for i = 0, 9 do list[#list + 1] = string.format("10:00:%02d.000 %s", i, text) end
        local out = R.formatLog({ debug = { lines = list } })
        eq(#out, 13, text .. ": the ten lines were not printed ten times")
        eq(out[13], "10:00:09.000 " .. text, text .. ": the last line")
    end
    local twice = { "10:00:00.000 core: ---- session ---- 2026-12-26", "10:00:05.000 core: ---- session ---- 2026-12-26" }
    eq(R.formatLog({ debug = { lines = twice } }), {
        "Debug log: 2 lines, switch off",
        "",
        "== Session 1 ==",
        twice[1],
        "",
        "== Session 2 ==",
        twice[2],
    }, "two session starts with the same text are two sessions")
end

do
    local CAP = 120000
    local function hasWrapped(out)
        for _, line in ipairs(out) do if line:find("wrapped", 1, true) then return true end end
        return false
    end
    -- Half full, not wrapped.
    local half = { "09:00:00.000 core: ---- session ---- 2026-12-26 addon=0.30.8 build=test" }
    for i = 2, CAP / 2 do half[i] = "09:00:01.000 p: x" end
    local out = R.formatReport({ debug = { lines = half, next = CAP / 2 + 1 } })
    eq(out[1], "Debug log: 60000 lines, switch off, 1 session, log 50% full", "the report says how full the log is")
    check(not hasWrapped(out), "a log that has not wrapped is reported as wrapped")
    -- Full and wrapped: the oldest line kept is at next.
    local full = {}
    for i = 1, CAP do full[i] = "11:00:00.000 p: x" end
    full[699] = "12:00:00.000 p: the newest"
    full[700] = "08:15:30.250 p: the oldest kept"
    out = R.formatReport({ debug = { lines = full, next = 700 } })
    eq(out[1], "Debug log: 120000 lines, switch off, 1 session, log 100% full", "a full log")
    eq(out[2], "the log has wrapped: the oldest line kept is from 08:15:30", "the wrapped line")
    eq(out[5], "(start no longer in the log)  08:15:30 to 12:00:00  addon ?  build unknown  game ?  layout settings ?", "a wrapped log is read in time order")
end

-- A file saved by 0.30.7 (6,000 lines, its full log made smaller on the device) still reports
-- its "lines dropped" notes; written as the game writes a saved file.
do
    local parts = { 'PocketEssentialsDB = {\n["debug"] = {\n["lines"] = {\n' }
    local function add(line) parts[#parts + 1] = string.format("%q, -- [%d]\n", line, #parts) end
    add("18:00:00.000 core: ---- session ---- 2026-12-24 addon=0.30.7 build=test game=1.60.1 (71346)")
    add("18:03:36.000 core: ---- 7990 lines dropped here: the log was full ----")
    for i = 1, 2997 do add("18:04:00.000 ctrlLayout: spell pictures: drawn") end
    add("22:46:34.332 core: ---- 83 lines dropped here: the log was full ----")
    for i = 1, 3000 do add("22:47:00.000 ctrlLayout: marks: elite") end
    parts[#parts + 1] = '},\n["next"] = 6001,\n["on"] = true,\n},\n}\n'
    local db, err = R.load(tempFile(table.concat(parts)))
    check(type(db) == "table", "the 0.30.7 file did not load: " .. tostring(err))
    local out = db and R.formatReport(db) or {}
    eq(out[1], "Debug log: 6000 lines, switch on, 1 session, log 5% full", "a 0.30.7 file: the count line")
    local notes = {}
    for _, line in ipairs(out) do if line:find("dropped", 1, true) then notes[#notes + 1] = line end end
    eq(notes, {
        "    7990 lines dropped at 18:03:36: the log was full",
        "    83 lines dropped at 22:46:34: the log was full",
    }, "a 0.30.7 file: its dropped lines notes")
    -- The plain print folds its repeats.
    local log = db and R.formatLog(db) or {}
    eq(#log, 8, "a 0.30.7 file: the plain print folds its repeats")
    eq(log[6], "18:04:00.000 ctrlLayout: spell pictures: drawn  (x 2997 the same, until 18:04:00)", "a 0.30.7 file: a folded run")
end

for _, path in ipairs(temps) do os.remove(path) end

if #failures > 0 then
    for _, f in ipairs(failures) do print("FAIL: " .. f) end
    os.exit(1)
end
print(string.format("Read-log: %d checks", checks))
