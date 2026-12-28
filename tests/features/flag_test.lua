-- Rules for the test build, "Flag this", the Help tab's Testing card and "Start as a new player",
-- 0.26.0 (docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, C1, C3, C4 and B5), and that the
-- log reader's report (scripts/read-log.lua --report) reads what the addon writes. This file
-- runs with today's rules (it is not in OLD_ROWS_FILES, run.lua). A client is a release unless
-- it asks for testBuild = true (run.lua, T.new).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local VERSION = "0.0.0-test" -- the stand-in's answer for the addon's version
local DEBUG_FIRST = "Switch the Debug log on first (Settings, Help tab)."
local SHOT = " A screenshot now would help."

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

local function db(c) return rawget(c.env, "PocketEssentialsDB") end
local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

-- The texts of the debug lines of one feature word ("flag", "check", "snapshot", "reset").
local function lines(c, key)
    local out = {}
    for _, line in ipairs(db(c).debug.lines) do
        local text = line:match("^%S+ " .. key .. ": (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function lastChat(c)
    local list = T.chatLines(c)
    return list[#list]
end

local function chatCount(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line == text then n = n + 1 end end
    return n
end

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

-- What a window shows: the top of each text (by text) and its visible buttons (by label).
local function drawn(c, name)
    local tops, buttons = {}, {}
    walk(c, rawget(c.env, name), function(w)
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = buttons[T.labelOf(w)] or w end
        for _, r in ipairs(st.regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and rs.text and rs.text ~= "" and r:IsVisible() and tops[rs.text] == nil then
                tops[rs.text] = select(3, c._rect(r))
            end
        end
    end)
    return tops, buttons
end

local function help(c, PE)
    PE:OpenSettings("help")
    c:advance(0.2)
    return drawn(c, "PocketEssentialsSettingsPanel")
end

-- The button in the row of that label on the Help tab (the one nearest the row's name; a row with
-- a help line is taller than its button, so the name can stand above the button's top).
local function rowButton(c, PE, label, text)
    local tops = help(c, PE)
    check(tops[label], "no row " .. label)
    local got, gap
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        if c._state(w).type == "Button" and w:IsVisible() and T.labelOf(w) == text then
            local _, _, top, bottom = c._rect(w)
            if top and bottom then
                local d = math.abs((top + bottom) / 2 - tops[label])
                if gap == nil or d < gap then got, gap = w, d end
            end
        end
    end)
    return got
end

-- "Forgot Growl" with the Gamepad UI on and the layout feature saved on; o.testBuild, o.saved,
-- o.char, o.layouts, o.firstRun as T.new and the stand-in take them.
local function layoutClient(o)
    o = o or {}
    local file = o.saved
    if file == nil and not o.fresh then file = { enabled = { ctrlLayout = true }, debug = { on = true } } end
    local c, PE = T.new({ gamepadUI = true, saved = file, savedChar = o.char, testBuild = o.testBuild, firstRun = o.firstRun,
        setup = function(c2)
            c2.world.layouts = o.layouts or { layouts = {}, activeLayout = 3 }
            c2.world.playerName, c2.world.playerSurname = "Forgot", "Growl"
            if o.setup then o.setup(c2) end
        end })
    return c, PE
end

local function relogin(c, o)
    o = o or {}
    return layoutClient({ saved = db(c), char = charDB(c), layouts = deepCopy(c.world.layouts), testBuild = o.testBuild,
        firstRun = o.firstRun, setup = o.setup })
end

---------------------------------------------------------------------------
-- C1: the test build
---------------------------------------------------------------------------

test("test build: the addon's own file says which it is, with a real true or false", function()
    local f = assert(io.open(T.addonDir .. "/Core.lua"))
    local text = f:read("*a")
    f:close()
    local n = 0
    for value in text:gmatch("\nPE%.TEST_BUILD = (%a+)") do
        n = n + 1
        check(value == "true" or value == "false", value)
    end
    eq(n, 1, "scripts/build.sh reads exactly one line \"PE.TEST_BUILD = true\" or \"= false\"")
end)

test("test build: the Debug log switches itself on at a first login and the header says build=test", function()
    local c, PE = T.new({ testBuild = true, saved = {} })
    eq(PE.TEST_BUILD, true)
    eq(PE.debugOn, true)
    eq(db(c).debug.on, true)
    eq(db(c).debug.testOn, VERSION)
    check(db(c).debug.lines[1]:find(" core: ---- session ---- ", 1, true), db(c).debug.lines[1])
    check(db(c).debug.lines[1]:find(" addon=" .. VERSION .. " build=test game=", 1, true), db(c).debug.lines[1])
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("test build: a player who switches the log off stays off for that version; another version switches it on once more", function()
    local c, PE = T.new({ testBuild = true, saved = {} })
    PE:SetDebug(false)
    local c2, PE2 = T.new({ testBuild = true, saved = db(c) })
    eq(PE2.debugOn, false, "switched on again for the same version")
    eq(db(c2).debug.testOn, VERSION)
    db(c2).debug.testOn = "0.25.0"
    local c3, PE3 = T.new({ testBuild = true, saved = db(c2) })
    eq(PE3.debugOn, true)
    eq(db(c3).debug.testOn, VERSION)
end)

test("release: the log starts Off, a saved On stays On, and the header says build=release", function()
    local c, PE = T.new({ saved = {} })
    eq(PE.TEST_BUILD, false)
    eq(PE.debugOn, false)
    eq(db(c).debug.testOn, nil)
    eq(#db(c).debug.lines, 0)
    PE:SetDebug(true)
    check(db(c).debug.lines[1]:find(" build=release ", 1, true), db(c).debug.lines[1])
    local c2, PE2 = T.new({ saved = db(c) })
    eq(PE2.debugOn, true)
    local header
    for _, line in ipairs(db(c2).debug.lines) do if line:find("---- session ----", 1, true) then header = line end end
    check(header and header:find(" build=release ", 1, true), tostring(header))
    eq(db(c2).debug.testOn, nil)
end)

test("test build: a damaged testOn is put right, and the saved file is not needed for the first decision", function()
    local c, PE = T.new({ testBuild = true, saved = { debug = { on = false, testOn = 7 } } })
    eq(PE.debugOn, true)
    eq(db(c).debug.testOn, VERSION)
end)

---------------------------------------------------------------------------
-- C3: Flag this
---------------------------------------------------------------------------

test("flag: with the Debug log off it says to switch it on and writes nothing", function()
    local c, PE = layoutClient({ saved = { enabled = { ctrlLayout = true } } })
    eq(PE:Flag(), nil)
    eq(lastChat(c), DEBUG_FIRST)
    eq(#db(c).debug.lines, 0)
    eq(db(c).debug.flag, nil)
    eq(PE:FlagCount(), 0)
end)

test("flag: a numbered line, a snapshot, the checks, and one chat line", function()
    local a = layoutClient()
    local c, PE = relogin(a)
    c:advance(6)
    local ran = {}
    PE.Checks.Add("watch", function(ctx) ran[#ran + 1] = ctx.reason end)
    local chatBefore = #T.chatLines(c)
    eq(PE:Flag(), 1)
    eq(lines(c, "flag"), { "==== flag 1 ====" })
    eq(db(c).debug.flag, 1)
    eq(PE:FlagCount(), 1)
    eq(ran, { "flag" })
    local snap = lines(c, "snapshot")
    check(snap[1] and snap[1]:find("^==== snapshot 1 ====") and snap[#snap]:find("^==== snapshot 1 end ===="), T.show(snap))
    -- One chat line: the snapshot does not say its own.
    eq(#T.chatLines(c), chatBefore + 1, T.show(T.chatLines(c)))
    eq(lastChat(c), "Flag 1 saved." .. SHOT)
    -- The flag's line comes before its snapshot.
    local flagAt, snapAt
    for i, line in ipairs(db(c).debug.lines) do
        if line:find(" flag: ==== flag 1", 1, true) then flagAt = i end
        if line:find(" snapshot: ==== snapshot 1 ====", 1, true) then snapAt = i end
    end
    check(flagAt and snapAt and flagAt < snapAt, "the flag is not before its snapshot")
    eq(PE:Flag(), 2)
    eq(lastChat(c), "Flag 2 saved." .. SHOT)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("flag: the count goes on over a reload and starts again when the log is emptied", function()
    local c, PE = layoutClient()
    PE:Flag()
    PE:Flag()
    local c2, PE2 = relogin(c)
    eq(PE2:FlagCount(), 2)
    eq(PE2:Flag(), 3)
    PE2:ClearDebug()
    eq(db(c2).debug.flag, nil)
    eq(PE2:FlagCount(), 0)
    eq(PE2:Flag(), 1)
    db(c2).debug.flag = "junk"
    local _, PE3 = relogin(c2)
    eq(PE3:FlagCount(), 0, "a damaged count was kept")
end)

test("flag: in a fight the snapshot waits for its end; the flag is written at once", function()
    local a = layoutClient()
    local c, PE = relogin(a)
    c:advance(6)
    c:enterCombat()
    eq(PE:Flag(), 1)
    eq(lines(c, "flag"), { "==== flag 1 ====" })
    eq(#lines(c, "snapshot"), 0, "a snapshot in a fight")
    eq(chatCount(c, "In a fight: the snapshot is saved when the fight is over."), 1)
    eq(lastChat(c), "Flag 1 saved." .. SHOT)
    c:leaveCombat()
    c:advance(0.1)
    check(#lines(c, "snapshot") > 0, "no snapshot after the fight")
    eq(chatCount(c, "Snapshot 1 saved to the debug log."), 0)
    eq(#PE.errors, 0)
end)

test("flag: without the Controller layout or the checks it still writes its line", function()
    local c, PE = layoutClient()
    PE.ControllerLayout, PE.Checks = nil, nil
    eq(PE:Flag(), 1)
    eq(lines(c, "flag"), { "==== flag 1 ====" })
    eq(#PE.errors, 0)
end)

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, 4): no lines are dropped on the device any
-- more; past 6,000 lines (0.30.7's cap) the log goes on and keeps every line as written.
test("flag: a log past 6,000 lines keeps the flag, check and reset lines and everything around them", function()
    local list = { "10:00:00.000 core: ---- session ---- 2026-12-14 addon=0.26.0 build=test" }
    for i = 2, 5990 do list[i] = "10:00:01.000 core: filler " .. i end
    list[1000] = "10:00:02.000 flag: ==== flag 1 ===="
    list[1001] = "10:00:02.000 check: FOUND overlap | a + b"
    list[1002] = "10:00:02.000 reset: started as a new player"
    list[1003] = "10:00:02.000 mark: ==== section 1 ===="
    local c, PE = T.new({ saved = { debug = { on = true, lines = list, next = #list + 1 } } })
    for i = 1, 200 do PE:Debug("core", "more " .. i) end
    local kept = db(c).debug.lines
    check(#kept > 6190, "lines were dropped: " .. #kept)
    local seen = {}
    for _, line in ipairs(kept) do seen[line] = true end
    for i = 1000, 1003 do check(seen[list[i]], "dropped: " .. list[i]) end
    check(seen["10:00:01.000 core: filler 1500"], "a filler line of the middle was dropped")
end)

test("flag: the PE button's window has Flag this as its last chip only while the Debug log is on; a tap closes the window and flags", function()
    local c, PE = T.new({ on = { "chat" } })
    local function open()
        c:click(PE.Hub.button)
        c:advance(0.2)
        local panel = rawget(c.env, "PocketEssentialsChatPanel")
        check(panel and panel:IsShown(), "the PE button's window is not open")
        return panel, drawn(c, "PocketEssentialsChatPanel")
    end
    local panel, _, buttons = open()
    eq(buttons["Flag this"], nil, "drawn with the log off")
    local heightOff = panel:GetHeight()
    panel:Hide()
    PE:SetDebug(true)
    panel, _, buttons = open()
    local flag = buttons["Flag this"]
    check(flag, "no Flag this button with the log on")
    check(panel:GetHeight() > heightOff, "the window did not grow for the button")
    -- Under every chip of the window.
    local _, _, top = c._rect(flag)
    walk(c, panel, function(w)
        if c._state(w).type == "Button" and w:IsVisible() and w ~= flag and (w.peChatTarget or w.peChatEntry) then
            local _, _, _, bottom = c._rect(w)
            check(bottom >= top, "a chip is under Flag this")
        end
    end)
    -- The d-pad reaches it: it is in the window's list of stops.
    local inList = false
    for _, b in ipairs(panel.peNavGet()) do if b == flag then inList = true end end
    check(inList, "Flag this is not a d-pad stop")
    c:click(flag)
    c:advance(0.1)
    check(not panel:IsShown(), "the window stayed open")
    eq(lines(c, "flag"), { "==== flag 1 ====" })
    eq(lastChat(c), "Flag 1 saved." .. SHOT)
    PE:SetDebug(false)
    panel, _, buttons = open()
    eq(buttons["Flag this"], nil, "still drawn after the log was switched off")
    eq(#PE.errors, 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- C4: the Help tab's Testing card
---------------------------------------------------------------------------

test("help: the Testing card's rows in order; Start as a new player only in a test build", function()
    local ORDER = { "Report a problem", "Debug log", "Flag this", "Save the log (reloads)", "Empty the log" }
    for _, testBuild in ipairs({ false, true }) do
        local c, PE = T.new({ testBuild = testBuild })
        local tops, buttons = help(c, PE)
        local want = deepCopy(ORDER)
        if testBuild then want[#want + 1] = "Start as a new player" end
        for i, label in ipairs(want) do
            check(tops[label], tostring(testBuild) .. ": no " .. label)
            if i > 1 then check(tops[want[i - 1]] > tops[label], tostring(testBuild) .. ": " .. label .. " is out of order") end
        end
        check(tops["Catch all errors"] > tops["Report a problem"] and tops["Empty the log"] > tops["No errors recorded."], "the cards are out of order")
        local count
        for text in pairs(tops) do if text:find("^[%d,]+ of 120,000 lines$") then count = text end end
        check(count, "no line count")
        for _, label in ipairs({ "Flag", "Save", "Empty" }) do check(buttons[label], "no button " .. label) end
        eq(buttons["Reset"] ~= nil, testBuild, "the Reset button")
        eq(tops["Start as a new player"] ~= nil, testBuild)
        for _, gone in ipairs({ "Mark a test section", "Save a snapshot" }) do eq(tops[gone], nil, gone) end
        eq(buttons["Mark"], nil)
        eq(buttons["Snapshot"], nil)
        eq(#PE.errors, 0)
        c:assertClean()
    end
end)

test("help: the Flag button flags; with the log off it says to switch it on", function()
    local c, PE = T.new({})
    local _, buttons = help(c, PE)
    c:click(buttons["Flag"])
    eq(lastChat(c), DEBUG_FIRST)
    local panel = rawget(c.env, "PocketEssentialsSettingsPanel")
    check(panel:IsShown(), "the window closed with the log off: its switch is in it")
    PE:SetDebug(true)
    _, buttons = help(c, PE)
    c:click(buttons["Flag"])
    c:advance(0.1)
    eq(lines(c, "flag"), { "==== flag 1 ====" })
    eq(lastChat(c), "Flag 1 saved." .. SHOT)
    check(not panel:IsShown(), "the settings window stayed open: the screenshot would show it")
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- B5: Start as a new player
---------------------------------------------------------------------------

-- A character played for a while on a test build: the layout made and active, settings saved.
local function played()
    local a = layoutClient({ testBuild = true, saved = { enabled = { ctrlLayout = true, bags = true }, setup = "done",
        options = { ctrlLayout = { mapSize = 120 } }, ui = { size = "large" } } })
    local c, PE = relogin(a, { testBuild = true })
    c:advance(6)
    eq(#c.world.layouts.layouts, 1)
    eq(c.world.layouts.activeLayout, 4)
    check(charDB(c).ctrlOwn ~= nil and db(c).setup ~= nil, "the test's save is not what it should be")
    return c, PE
end

local function reset(c, PE, text) return rowButton(c, PE, "Start as a new player", text) end
local ARMED = "Tap again to forget every setting and this character's layouts, then reload."

test("new player: PE:StartAsNew does nothing in a release", function()
    local a = layoutClient()
    local c, PE = relogin(a)
    local before = deepCopy(db(c).options)
    eq(PE:StartAsNew(), false)
    eq(c.reloads, 0)
    eq(db(c).options, before)
    eq(#c.world.layouts.layouts, 1)
end)

test("new player: one tap asks for a second; a second tap after 20 seconds asks again; nothing is changed", function()
    local c, PE = played()
    local saved, char, layouts = db(c), charDB(c), deepCopy(c.world.layouts)
    check(reset(c, PE, "Reset"), "no Reset button")
    c:click(reset(c, PE, "Reset"))
    c:advance(0.1)
    check(reset(c, PE, "Tap again"), "the button does not say Tap again")
    check(help(c, PE)[ARMED], "no line says what the second tap does")
    c:advance(21)
    eq(help(c, PE)[ARMED], nil, "the line stays after 20 seconds")
    check(reset(c, PE, "Reset"), "still armed after 20 seconds")
    c:click(reset(c, PE, "Reset"))
    c:advance(0.1)
    check(reset(c, PE, "Tap again"), "the late tap was not a first tap")
    eq(c.reloads, 0)
    check(rawequal(db(c), saved) and rawequal(charDB(c), char), "a saved table was replaced")
    eq(c.world.layouts, layouts)
    eq(lines(c, "reset"), {})
end)

test("new player: in a fight, or with Edit Mode open, it says so and nothing is changed", function()
    local c, PE = played()
    local saved, char, layouts = db(c), charDB(c), deepCopy(c.world.layouts)
    for _, case in ipairs({ { "fight", "Not in a fight." }, { "edit", "Close Edit Mode first." } }) do
        if case[1] == "fight" then c:enterCombat() else c.world.editMode = true end
        c:click(reset(c, PE, "Reset"))
        c:advance(0.1)
        c:click(reset(c, PE, "Tap again"))
        c:advance(0.1)
        eq(lastChat(c), case[2], case[1])
        eq(c.reloads, 0, case[1])
        check(rawequal(db(c), saved) and rawequal(charDB(c), char), case[1] .. ": a saved table was replaced")
        eq(c.world.layouts, layouts, case[1])
        -- In a fight nothing is written; with Edit Mode open the first line is, then the refusal.
        eq(lines(c, "reset"), case[1] == "fight" and {} or { "started as a new player", "refused: Close Edit Mode first." }, case[1])
        -- Nothing was switched off.
        eq({ PE:IsModuleEnabled("ctrlLayout"), PE:IsModuleEnabled("bags") }, { true, true }, case[1])
        if case[1] == "edit" then db(c).debug.lines = {} db(c).debug.next = 1 end
        if case[1] == "fight" then
            c:leaveCombat()
            c:advance(61)
        else
            c.world.editMode = false
        end
    end
    eq(#PE.errors, 0)
end)

test("new player: two taps forget the layouts, empty both saved tables except the debug log, and reload", function()
    local c, PE = played()
    PE:Flag()
    local debugTable, lineCount = db(c).debug, #db(c).debug.lines
    debugTable.junk = "x"
    c:click(reset(c, PE, "Reset"))
    c:advance(0.1)
    c:click(reset(c, PE, "Tap again"))
    eq(c.reloads, 1)
    eq(c.world.layouts.layouts, {}, "a layout of ours is still saved")
    eq(c.world.layouts.activeLayout, 3, "the Gamepad preset is not the active layout")
    -- The account's table: the debug log and nothing else.
    local keys = {}
    for k in pairs(db(c)) do keys[#keys + 1] = k end
    eq(keys, { "debug" })
    eq(charDB(c), {})
    check(rawequal(db(c).debug, debugTable), "the log is another table: lines written until the reload would be lost")
    local d = db(c).debug
    local dkeys = {}
    for k in pairs(d) do dkeys[#dkeys + 1] = k end
    table.sort(dkeys)
    eq(dkeys, { "flag", "lines", "next", "on", "testOn", "told" })
    eq({ d.on, d.flag, d.testOn, d.next }, { true, 1, VERSION, #d.lines + 1 })
    check(#d.lines > lineCount, "the lines were not kept")
    eq(lines(c, "reset"), { "started as a new player", "layouts: the Gamepad preset made active, 1 layout removed",
        "switched off: bags, ctrlLayout" })
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("new player: the next login is a first install: the setup guide opens, nothing is on, the log goes on", function()
    local c, PE = played()
    PE:StartAsNew()
    eq(c.reloads, 1)
    local c2, PE2 = relogin(c, { testBuild = true, firstRun = true })
    eq(PE2.db.setup, nil)
    eq(PE2.db.enabled, {})
    eq(PE2.db.ui.size, "medium")
    eq(PE2:IsModuleEnabled("ctrlLayout"), false)
    eq(PE2.debugOn, true)
    eq(lines(c2, "reset")[1], "started as a new player")
    local guide = function() return rawget(c2.env, "PocketEssentialsSetupPanel") end
    check(guide() == nil, "the guide was built at load")
    c2:advance(2)
    check(guide() ~= nil and guide():IsShown(), "the setup guide did not open by itself")
    eq(charDB(c2).ctrlSeenOurs, nil)
    eq(charDB(c2).ctrlLayoutPrev, nil)
    eq(c2.world.layouts.activeLayout, 3, "a layout was switched at the first login")
    eq(#c2:callsTo("C_EditMode.SetActiveLayout") + #c2:callsTo("C_EditMode.SaveLayouts"), 0)
    eq(#PE2.errors, 0)
    c2:assertClean()
    -- It is the same as a login with no saved file at all, but for the debug log.
    local c3, PE3 = layoutClient({ fresh = true, testBuild = true, firstRun = true })
    local function plain(t)
        local out = deepCopy(t)
        out.debug = nil
        return out
    end
    eq(plain(db(c2)), plain(db(c3)))
    eq(charDB(c2), charDB(c3))
    check(PE3 ~= nil)
end)

test("new player: with the Controller layout part missing or broken it still empties and reloads, and the log says why", function()
    for _, how in ipairs({ "missing", "raises", "silent" }) do
        local c, PE = played()
        if how == "missing" then
            PE.ControllerLayout = nil
        elseif how == "raises" then
            PE.ControllerLayout.ForgetLayouts = function() error("broken") end
        else
            PE.ControllerLayout.ForgetLayouts = function() end
        end
        eq(PE:StartAsNew(), true, how)
        eq(c.reloads, 1, how)
        eq(charDB(c), {}, how)
        eq(db(c).enabled, nil, how)
        local got = lines(c, "reset")
        eq(got[1], "started as a new player", how)
        check(got[2] and got[2]:find("^layouts: the layouts were left as they are: "), how .. ": " .. tostring(got[2]))
        eq(#c.world.layouts.layouts, 1, how)
    end
end)

test("new player: with the Debug log off the tables are emptied all the same and the log stays off", function()
    local c, PE = played()
    PE:SetDebug(false)
    eq(PE:StartAsNew(), true)
    eq(db(c).debug.on, false)
    eq(lines(c, "reset"), {})
    eq(charDB(c), {})
    local _, PE2 = relogin(c, { testBuild = true, firstRun = true })
    eq(PE2.debugOn, false, "switched on again for the same version")
end)

test("new player: the first tap's line is not drawn before it", function()
    local c, PE = played()
    eq(help(c, PE)[ARMED], nil)
end)

test("new player: the log says started first, then the layouts, then the features switched off", function()
    local c, PE = played()
    eq(PE:StartAsNew(), true)
    local at = {}
    for i, line in ipairs(db(c).debug.lines) do
        local text = line:match("^%S+ (.*)$")
        for _, key in ipairs({ "reset: started as a new player", "ctrlLayout: layout: forget: done: ", "reset: layouts: ",
            "ctrlLayout: feature off", "bags: feature off", "reset: switched off: " }) do
            if at[key] == nil and text:sub(1, #key) == key then at[key] = i end
        end
    end
    local order = { "reset: started as a new player", "ctrlLayout: layout: forget: done: ", "reset: layouts: ",
        "bags: feature off", "ctrlLayout: feature off", "reset: switched off: " }
    for i, key in ipairs(order) do
        check(at[key], "no line " .. key)
        if i > 1 then check(at[order[i - 1]] < at[key], key .. " is before " .. order[i - 1]) end
    end
    eq(#PE.errors, 0)
end)

-- Loot sparkles, Catch all errors (error popup hidden) and Bag sorter on, with the game's
-- settings as those features left them: sparkles 1 (was 0), error popup 0 (was 1), one bag
-- (was two).
local function changedSettings()
    local c, PE = T.new({ testBuild = true,
        saved = { enabled = { sparkles = true, errors = true, bags = true }, debug = { on = true },
            options = { errors = { popup = "hide" }, bags = { cvarPrev = "0" } } },
        setup = function(c2) c2.world.cvars.combinedBags = "1" end })
    local cv = c.world.cvars
    eq({ cv.outlineModeShowLootEffectWhenDisabled, cv.scriptErrors, cv.combinedBags }, { "1", "0", "1" },
        "the test's game settings are not what the features leave")
    eq({ db(c).options.sparkles.previous, db(c).options.errors.oldScriptErrors }, { "0", "1" })
    return c, PE
end

test("new player: the game settings the features changed are put back before they are forgotten", function()
    local c, PE = changedSettings()
    eq(PE:StartAsNew(), true)
    eq(c.reloads, 1)
    local cv = c.world.cvars
    eq(cv.outlineModeShowLootEffectWhenDisabled, "0", "Loot sparkles' setting")
    eq(cv.scriptErrors, "1", "the error popup's setting")
    for _, key in ipairs({ "sparkles", "errors", "bags" }) do eq(PE:IsModuleEnabled(key), false, key) end
    -- The bag setting is written as the game logs out for the reload.
    c:fire("PLAYER_LOGOUT")
    eq(cv.combinedBags, "0", "the bags' setting")
    eq(charDB(c), {})
    eq(db(c).options, nil)
    eq(lines(c, "reset")[3], "switched off: bags, sparkles, errors")
    eq(#PE.errors, 0)
    -- The next login finds them as they were before the addon.
    local c2, PE2 = T.new({ testBuild = true, saved = db(c), firstRun = true,
        setup = function(c3) for k, v in pairs(cv) do c3.world.cvars[k] = v end end })
    eq({ c2.world.cvars.outlineModeShowLootEffectWhenDisabled, c2.world.cvars.scriptErrors, c2.world.cvars.combinedBags },
        { "0", "1", "0" })
    eq(#PE2.errors, 0)
end)

test("new player: a feature that fails to switch off is logged and skipped; the rest go off and it reloads", function()
    local c, PE = changedSettings()
    PE.modules.sparkles.OnDisable = function() error("broken switch-off") end
    eq(PE:StartAsNew(), true)
    eq(c.reloads, 1)
    eq(c.world.cvars.scriptErrors, "1")
    for _, key in ipairs({ "sparkles", "errors", "bags" }) do eq(PE:IsModuleEnabled(key), false, key) end
    eq(#PE.errors, 1)
    check(tostring(PE.errors[1].msg):find("broken switch-off", 1, true), tostring(PE.errors[1].msg))
    eq(charDB(c), {})
end)

test("new player: refused with Edit Mode open, the game settings and the switches stay as they are", function()
    local c, PE = changedSettings()
    c.world.editMode = true
    eq(PE:StartAsNew(), false)
    eq(c.reloads, 0)
    local cv = c.world.cvars
    eq({ cv.outlineModeShowLootEffectWhenDisabled, cv.scriptErrors, cv.combinedBags }, { "1", "0", "1" })
    for _, key in ipairs({ "sparkles", "errors", "bags" }) do eq(PE:IsModuleEnabled(key), true, key) end
    eq({ db(c).options.sparkles.previous, db(c).options.errors.oldScriptErrors }, { "0", "1" })
end)

---------------------------------------------------------------------------
-- The writer and the reader
---------------------------------------------------------------------------

test("report: scripts/read-log.lua --report picks up the build, the flag with its snapshot and a finding the addon wrote", function()
    local R = dofile(T.root .. "/scripts/read-log.lua")
    local a = layoutClient({ testBuild = true, saved = { enabled = { ctrlLayout = true } } })
    local c, PE = relogin(a, { testBuild = true })
    c:advance(6)
    -- The game changes the layout; then the player flags it.
    c.world.layouts.activeLayout = 3
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(PE:Flag(), 1)
    local out = R.formatReport(db(c))
    local text = table.concat(out, "\n")
    local function has(pattern) return text:find(pattern) ~= nil end
    check(has("\n%d%d%d%d%-%d%d%-%d%d  %S+ to %S+  addon " .. VERSION:gsub("%p", "%%%0") .. "  build test  game "), text)
    check(has("\n    flag 1 at %d%d:%d%d:%d%d: snapshot 1, %d+ pieces, %d+ not found, %d+ overlaps?\n"), text)
    check(has("\n    found layout%-not%-active | the layout is on and \"[^\"]+\" is the active Edit Mode layout, not ours %(first at %d%d:%d%d:%d%d, 1 time%)\n"), text)
    check(has("\n    error lines: 0, refused actions: 0\n"), text)
    -- A session with nothing found: the login run's "ok" line is reported.
    local b = layoutClient({ testBuild = true, saved = { enabled = { ctrlLayout = true } } })
    local c2 = relogin(b, { testBuild = true })
    c2:advance(6)
    local text2 = table.concat(R.formatReport(db(c2)), "\n")
    check(text2:find("\n    self%-checks: ok, 10 checks\n"), text2)
end)

return { known = KNOWN_FAILURES }
