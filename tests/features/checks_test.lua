-- Rules for the self-checks, 0.26.0 (docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, C2;
-- addons/PocketEssentials/Checks.lua): when they run, what each one finds, what goes to the
-- debug log and what to chat. This file runs with today's rules (it is not in OLD_ROWS_FILES,
-- run.lua): every character has its own layout, "<name> -PE", and Slim bars are On.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local OWN = "Forgot Growl -PE"
local SHOT = " A screenshot now would help."
local CHAT = {
    notActive = "The Pocket Essentials layout is not the active one." .. SHOT .. " Screen layout has a Use the Pocket layout button.",
    notPlaced = "Your screen layout is the active one, but its pieces were not placed." .. SHOT,
    barMissing = "The slim bars are on, but your own bar is not showing." .. SHOT,
}

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

-- "Forgot Growl" logs in with the Gamepad UI on and the layout feature saved on. o.debug = false:
-- the Debug log off (default on).
local function client(o)
    o = o or {}
    local file = o.saved or {}
    file.debug = file.debug or {}
    if file.debug.on == nil then file.debug.on = o.debug ~= false end
    file.enabled = file.enabled or {}
    if file.enabled.ctrlLayout == nil then file.enabled.ctrlLayout = o.layout ~= false end
    local c, PE = T.new({ gamepadUI = true, saved = file, savedChar = o.char, setup = function(c2)
        c2.world.layouts = o.layouts or { layouts = {}, activeLayout = 3 }
        c2.world.playerName, c2.world.playerSurname = "Forgot", "Growl"
        if o.setup then o.setup(c2) end
    end })
    return c, PE
end

local function relogin(c, o)
    o = o or {}
    return client({ saved = rawget(c.env, "PocketEssentialsDB"), char = rawget(c.env, "PocketEssentialsCharDB"),
        layouts = deepCopy(c.world.layouts), setup = o.setup })
end

-- A character whose layout is made, active and placed (a second login, as after the reload the
-- first switch-on asks for), the login run of the checks done.
local function placed(o)
    local a = client()
    local c, PE = relogin(a, o)
    c:advance(6)
    return c, PE
end

-- The texts of the "check:" lines of the debug log.
local function checkLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ check: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

-- The "check: FOUND <id> | ..." texts for one id.
local function found(c, id)
    local out = {}
    for _, text in ipairs(checkLines(c)) do
        local got, rest = text:match("^FOUND (%S+) | (.*)$")
        if got == id then out[#out + 1] = rest end
    end
    return out
end

local function chatCount(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line == text then n = n + 1 end end
    return n
end

local function shots(c)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line:find(SHOT, 1, true) then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------
-- When they run
---------------------------------------------------------------------------

test("checks: with the Debug log off nothing runs: not at login, not after a fight, not when asked", function()
    local a = client()
    local c, PE = relogin(a)
    PE:SetDebug(false)
    local c2, PE2 = relogin(c)
    eq(PE2.debugOn, false)
    local before = #rawget(c2.env, "PocketEssentialsDB").debug.lines
    c2:advance(12)
    c2:enterCombat()
    c2:leaveCombat()
    c2:advance(1)
    eq(PE2.Checks.Run("asked"), nil)
    eq(checkLines(c2), {}, "a check line was written")
    eq(#rawget(c2.env, "PocketEssentialsDB").debug.lines, before, "a line was written with the log off")
    eq(next(PE2.Checks.view.logged), nil)
    eq(#PE2.errors, 0)
    c2:assertClean()
end)

test("checks: one run about five seconds after login; a healthy screen gets one \"ok\" line and no chat", function()
    local a = client()
    local c, PE = relogin(a)
    c:advance(4)
    eq(checkLines(c), {}, "ran before five seconds")
    c:advance(2)
    eq(checkLines(c), { "ok, 13 checks" })
    c:advance(30)
    eq(checkLines(c), { "ok, 13 checks" }, "the login run came again")
    eq(shots(c), 0)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("checks: the login run waits while a fight is on, and gives up waiting after six tries", function()
    local a = client()
    local c = relogin(a, { setup = function(c2) c2.world.inCombat = true end })
    local before = #checkLines(c)
    c:advance(12)
    eq(#checkLines(c), before, "ran in a fight")
    c:advance(20)
    eq(#checkLines(c), before + 1, "never ran")
end)

test("checks: the log switched off before the login run: nothing runs, nothing is asked for again", function()
    local a = client()
    local c, PE = relogin(a)
    local before = #checkLines(c)
    PE:SetDebug(false)
    c:advance(30)
    PE:SetDebug(true)
    c:advance(30)
    eq(#checkLines(c), before)
end)

test("checks: after a fight, at most once a minute", function()
    local c, PE = placed()
    local runs = 0
    PE.Checks.Add("counter", function() runs = runs + 1 end)
    c:enterCombat()
    c:leaveCombat()
    eq(runs, 1)
    c:advance(10)
    c:enterCombat()
    c:leaveCombat()
    eq(runs, 1, "a second run within a minute")
    c:advance(60)
    c:enterCombat()
    c:leaveCombat()
    eq(runs, 2)
    eq(#PE.errors, 0)
end)

test("checks: Add and Run: a finding is logged once per id and text; a check that raises is on the Errors page and the others run", function()
    local c, PE = placed()
    local text = "the thing is wrong"
    eq(PE.Checks.Add("mine", function(ctx)
        check(ctx.reason == "asked" or ctx.reason == "flag", tostring(ctx.reason))
        return { { text = text } }
    end), true)
    eq(PE.Checks.Add("", function() end), false)
    eq(PE.Checks.Add("nothing"), false)
    eq(PE.Checks.Run("asked"), 1)
    eq(PE.Checks.Run("asked"), 1)
    eq(found(c, "mine"), { "the thing is wrong" })
    text = "another thing"
    PE.Checks.Run("asked")
    eq(found(c, "mine"), { "the thing is wrong", "another thing" })
    eq(shots(c), 0, "a finding that is not visible went to chat")
    eq(#PE.errors, 0)
    -- One that raises: logged as an error, and the one after it still runs.
    local after = 0
    PE.Checks.Add("broken", function() error("boom") end)
    PE.Checks.Add("after", function() after = after + 1 end)
    PE.Checks.Run("asked")
    eq(after, 1)
    eq(#PE.errors, 1)
    check(PE.errors[1].msg:find("boom", 1, true), PE.errors[1].msg)
    -- The next run says the Errors page grew.
    PE.Checks.Add("broken", function() end)
    PE.Checks.Run("asked")
    eq(#found(c, "error"), 1, T.show(checkLines(c)))
end)

test("checks: a visible finding goes to chat once per id in a session, and in a fight only when it is over", function()
    local c, PE = placed()
    local n = 0
    PE.Checks.Add("seen", function()
        n = n + 1
        return { { text = "thing " .. n, visible = true, chat = "Look at thing." .. SHOT } }
    end)
    c:enterCombat()
    PE.Checks.Run("asked")
    eq(chatCount(c, "Look at thing." .. SHOT), 0, "said in a fight")
    c:advance(70)
    c:leaveCombat()
    c:advance(0.1)
    eq(chatCount(c, "Look at thing." .. SHOT), 1)
    PE.Checks.Run("asked")
    eq(chatCount(c, "Look at thing." .. SHOT), 1, "said twice")
    check(#found(c, "seen") >= 3, "each new text is logged")
end)

---------------------------------------------------------------------------
-- The seven checks
---------------------------------------------------------------------------

test("layout-not-active: the game changes the layout: one log line, one chat line that names the button", function()
    local c, PE = placed()
    c.world.layouts.activeLayout = 3
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(PE.Checks.Run("asked"), 1, T.show(checkLines(c)))
    eq(#found(c, "layout-not-active"), 1)
    check(found(c, "layout-not-active")[1]:find("is the active Edit Mode layout, not ours", 1, true), found(c, "layout-not-active")[1])
    eq(chatCount(c, CHAT.notActive), 1)
    PE.Checks.Run("asked")
    eq(#found(c, "layout-not-active"), 1, "logged twice")
    eq(chatCount(c, CHAT.notActive), 1)
    eq(found(c, "layout-not-placed"), {}, "not placed is another finding: ours is not active")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("layout-not-active: nothing with the layout feature off, or while the layouts do not read", function()
    local c, PE = client({ layout = false })
    c:advance(6)
    eq(PE.Checks.Run("asked"), 0)
    local c2, PE2 = placed()
    PE2.ControllerLayout.CheckState = function() return { on = true, placed = false } end -- oursActive unknown
    eq(PE2.Checks.Run("asked"), 0)
    PE2.ControllerLayout.CheckState = function() error("cannot read") end
    eq(PE2.Checks.Run("asked"), 0)
    eq(#PE2.errors, 0)
end)

test("layout-not-placed: ours active and the pieces not placed; not while a reload waits or in a fight", function()
    local c, PE = placed()
    local real = PE.ControllerLayout:CheckState()
    eq({ real.on, real.waiting, real.oursActive, real.placed, real.layoutName }, { true, false, true, true, OWN })
    PE.ControllerLayout.CheckState = function() return { on = true, waiting = false, oursActive = true, placed = false, layoutName = OWN } end
    c:enterCombat()
    eq(PE.Checks.Run("asked"), 0, "found in a fight")
    c:leaveCombat()
    c:advance(61)
    PE.reloadReasons[1] = { key = "x", label = "x", reason = "x" }
    eq(PE.Checks.Run("asked"), 0, "found while a reload waits")
    PE.reloadReasons[1] = nil
    eq(PE.Checks.Run("asked"), 1)
    eq(found(c, "layout-not-placed"), { "ours is the active layout and its pieces were not placed" })
    eq(chatCount(c, CHAT.notPlaced), 1)
end)

test("layout-not-placed: the session of a first switch-on, which waits for its reload, finds nothing", function()
    local c, PE = client()
    c:advance(8)
    eq(found(c, "layout-not-placed"), {})
    eq(found(c, "layout-not-active"), {})
    eq(shots(c), 0)
end)

-- Review of 0.26.0, finding 4: a game that reports a switch only after the reload.
test("layout-not-active: nothing while a switch to ours waits for its reload, on a game that reports it late", function()
    local lag = function(c2) c2.world.layoutsLag = true end
    -- A first switch-on.
    local a, PEa = client({ setup = lag })
    a:advance(8)
    eq(#PEa.reloadReasons, 1)
    eq(PEa.Checks.Run("asked"), 0, T.show(checkLines(a)))
    eq(found(a, "layout-not-active"), {})
    eq(shots(a), 0)
    -- The switch back at a login: the game came up on its Gamepad preset.
    local b = relogin(client())
    b.world.layouts.activeLayout = 3
    local c, PE = relogin(b, { setup = lag })
    c:advance(8)
    eq(c.world.layouts.activeLayout, 3, "the stand-in reports the change only after a reload")
    eq(#PE.reloadReasons, 1)
    eq(PE.Checks.Run("asked"), 0, T.show(checkLines(c)))
    eq(found(c, "layout-not-active"), {})
    eq(chatCount(c, CHAT.notActive), 0)
    -- Once no reload waits it is a finding again.
    PE.reloadReasons[1] = nil
    eq(PE.Checks.Run("asked"), 1)
    eq(#found(c, "layout-not-active"), 1)
    eq(#PE.errors, 0)
end)

test("off-screen: a visible piece lying over the screen's edge is found, named in chat once; a hidden one is not", function()
    local c, PE = placed()
    local chat = rawget(c.env, "ChatFrame1")
    local l, b = chat:GetLeft(), chat:GetBottom()
    check(type(l) == "number" and type(b) == "number", "the stand-in's chat frame has no place")
    chat:ClearAllPoints()
    chat:SetPoint("BOTTOMLEFT", rawget(c.env, "UIParent"), "BOTTOMLEFT", -40, 20)
    eq(PE.Checks.Run("asked"), 1, T.show(checkLines(c)))
    local lines = found(c, "off-screen")
    eq(#lines, 1)
    check(lines[1]:find("^chat is off the left of the screen by up to 40 units"), lines[1])
    eq(chatCount(c, "Part of your screen layout lies off the edge of the screen (Chat)." .. SHOT), 1)
    -- The same piece again, a little further: the same finding, not a new line.
    chat:SetPoint("BOTTOMLEFT", rawget(c.env, "UIParent"), "BOTTOMLEFT", -45, 20)
    PE.Checks.Run("asked")
    eq(#found(c, "off-screen"), 1)
    -- Off another edge as well: a new line; chat stays at one for the id.
    chat:SetPoint("BOTTOMLEFT", rawget(c.env, "UIParent"), "BOTTOMLEFT", -45, -30)
    PE.Checks.Run("asked")
    eq(#found(c, "off-screen"), 2)
    check(found(c, "off-screen")[2]:find("^chat is off the left and bottom of the screen"), found(c, "off-screen")[2])
    eq(shots(c), 1)
    chat:Hide()
    local before = #checkLines(c)
    eq(PE.Checks.Run("asked"), 0, "a hidden piece was judged")
    eq(#checkLines(c), before)
    eq(#PE.errors, 0)
end)

test("off-screen: two units over the edge are let through", function()
    local c, PE = placed()
    local chat = rawget(c.env, "ChatFrame1")
    chat:ClearAllPoints()
    chat:SetPoint("BOTTOMLEFT", rawget(c.env, "UIParent"), "BOTTOMLEFT", -2, 20)
    eq(PE.Checks.Run("asked"), 0, T.show(checkLines(c)))
end)

test("overlap: only a pair that did not overlap at the session's first check; log only", function()
    local c, PE = placed()
    local pieces = PE.ControllerLayout:SnapshotPieces()
    local start = PE.ControllerLayout:SnapshotOverlaps(pieces.pieces)
    -- The chat frame put on top of the PE button.
    local chat, hub = rawget(c.env, "ChatFrame1"), PE.Hub.button
    chat:ClearAllPoints()
    chat:SetPoint("BOTTOMLEFT", hub, "BOTTOMLEFT", 0, 0)
    local now = PE.ControllerLayout:SnapshotOverlaps(PE.ControllerLayout:SnapshotPieces().pieces)
    -- The pairs that are new (the stand-in's own frames overlap here and there from the start).
    local was, new = {}, 0
    for _, o in ipairs(start) do was[o.a .. " + " .. o.b] = true end
    for _, o in ipairs(now) do if not was[o.a .. " + " .. o.b] then new = new + 1 end end
    check(#start > 0, "nothing overlaps at the start: the test no longer shows that old pairs are left out")
    check(new > 0, "the stand-in's move made no new overlap")
    local n = PE.Checks.Run("asked")
    eq(n, new, T.show(checkLines(c)))
    local lines = found(c, "overlap")
    eq(#lines, n)
    local named = false
    for _, line in ipairs(lines) do
        check(line:find("not at the session's first check", 1, true), line)
        if line:find("^PE button %+ chat | ") then named = true end
    end
    check(named, T.show(lines))
    eq(shots(c), 0, "an overlap went to chat")
    PE.Checks.Run("asked")
    eq(#found(c, "overlap"), n, "logged twice")
end)

test("bar-missing: Slim bars started and the player bar not shown", function()
    local c, PE = placed()
    local running, frame = PE.SlimBars.CheckState()
    eq(running, true, "the slim bars are not started in the stand-in")
    check(frame and frame:IsVisible(), "the player bar does not show")
    frame:Hide()
    eq(PE.Checks.Run("asked"), 1, T.show(checkLines(c)))
    eq(found(c, "bar-missing"), { "the slim bars are on and the player bar is not shown" })
    eq(chatCount(c, CHAT.barMissing), 1)
    frame:Show()
    eq(PE.Checks.Run("asked"), 0)
end)

test("bar-missing: nothing while the whole interface is hidden, or with Slim bars Off", function()
    local c, PE = placed()
    local _, frame = PE.SlimBars.CheckState()
    rawget(c.env, "UIParent"):Hide()
    eq(found(c, "bar-missing"), {})
    PE.Checks.Run("asked")
    eq(found(c, "bar-missing"), {})
    eq(chatCount(c, CHAT.barMissing), 0)
    local a = client({ saved = { options = { ctrlLayout = { slim = 0 } } } })
    local c2, PE2 = relogin(a)
    c2:advance(6)
    eq((PE2.SlimBars.CheckState()), false)
    eq(found(c2, "bar-missing"), {})
    check(frame ~= nil)
end)

test("refused and error: counted since the last run, logged, never said in chat by the checks", function()
    local c, PE = placed()
    eq(found(c, "refused"), {})
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    eq(PE.blockedSerial, 2)
    PE.Checks.Run("asked")
    eq(found(c, "refused"), { "2 actions refused by the game since the last check (2 this session)" })
    PE.Checks.Run("asked")
    eq(#found(c, "refused"), 1, "nothing new, and a line all the same")
    c:fire("ADDON_ACTION_BLOCKED", "PocketEssentials", "SetAttribute")
    PE.Checks.Run("asked")
    eq(found(c, "refused")[2], "1 action refused by the game since the last check (3 this session)")
    local serial = PE.errorSerial
    PE:Safe("core", function() error("a test error") end)
    eq(PE.errorSerial, serial + 1)
    -- (Each refusal is on the Errors page as well, so "error" was found with it above.)
    local errorsBefore = #found(c, "error")
    PE.Checks.Run("asked")
    local errs = found(c, "error")
    eq(#errs, errorsBefore + 1)
    check(errs[#errs]:find("^1 new error on the Help tab since the last check"), errs[#errs])
    eq(shots(c), 0)
end)

---------------------------------------------------------------------------
-- Second review of 0.26.0 (minor findings)
---------------------------------------------------------------------------

local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

-- Another layout made active: by the player in Edit Mode (edit), or by the game.
local function another(c, edit)
    c.world.editMode = edit == true
    c.world.layouts.activeLayout = 3
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    c.world.editMode = false
end

local function expectedLines(c)
    local out = {}
    for _, text in ipairs(checkLines(c)) do
        local why = text:match("^layout another, expected: (.*)$")
        if why then out[#out + 1] = why end
    end
    return out
end

local EXPECTED = {
    { "picked in Edit Mode", function(c) another(c, true) end },
    { "stepped aside", function(c) another(c) charDB(c).ctrlAside = true end },
    { "the Gamepad UI is off", function(c) another(c) c.world.gamepadUI = false end },
    { "switched back at the last two logins", function(c) another(c) charDB(c).ctrlBackRuns = 2 end },
}
for _, case in ipairs(EXPECTED) do
    test("layout-not-active: another layout on purpose (" .. case[1] .. ") is no finding; one log line a session says why", function()
        local c, PE = placed()
        case[2](c)
        eq(PE.ControllerLayout:CheckState().expected, case[1])
        eq(PE.Checks.Run("asked"), 0, T.show(checkLines(c)))
        eq(found(c, "layout-not-active"), {})
        eq(chatCount(c, CHAT.notActive), 0)
        eq(expectedLines(c), { case[1] })
        PE.Checks.Run("asked")
        eq(expectedLines(c), { case[1] }, "said twice in a session")
        eq(#PE.errors, 0)
    end)
end

test("layout-not-active: the game's own change is still a finding, with no expected reason", function()
    local c, PE = placed()
    another(c)
    eq(PE.ControllerLayout:CheckState().expected, nil)
    eq(PE.Checks.Run("asked"), 1, T.show(checkLines(c)))
    eq(expectedLines(c), {})
end)

-- The map's book icon put off the left edge of the screen: the PE button follows it there while
-- the map is open.
local function bookOffScreen(c)
    local portrait = c.worldMapPortrait
    portrait:ClearAllPoints()
    portrait:SetPoint("CENTER", rawget(c.env, "UIParent"), "BOTTOMLEFT", -60, 300)
end

test("off-screen and overlap: the PE button on the open map's book icon is not judged", function()
    local c, PE = placed()
    PE.Checks.Run("asked") -- the overlap check's first look
    bookOffScreen(c)
    c:openWorldMap()
    eq(PE.Hub:OnMap(), true)
    PE.Checks.Run("asked")
    for _, line in ipairs(found(c, "off-screen")) do check(not line:find("^PE button"), line) end
    for _, line in ipairs(found(c, "overlap")) do check(not line:find("PE button", 1, true), line) end
    eq(shots(c), 0)
    -- Back at its spot once the map is closed: judged again (and in its place).
    c:closeWorldMap()
    eq(PE.Hub:OnMap(), false)
    eq(PE.Checks.Run("asked"), 0, T.show(checkLines(c)))
    eq(#PE.errors, 0)
end)

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): the game's chat windows (Chat.lua reads them).
local function chatLines(c, pattern)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ chat: (.*)$")
        if text and text:find(pattern) then out[#out + 1] = text end
    end
    return out
end

test("chat-window-loose, chat-box-astray: nothing with every chat window in the tab row, box open or closed", function()
    local c, PE = placed()
    eq(PE.Checks.Run("asked"), 0, T.show(checkLines(c)))
    c.env.ChatFrameUtil.OpenChat(nil)
    eq(PE.Checks.Run("asked"), 0, T.show(checkLines(c)))
    eq(found(c, "chat-window-loose"), {})
    eq(found(c, "chat-box-astray"), {})
    eq(#PE.errors, 0)
end)

test("chat-window-loose: a minimized Combat Log out of the tab row is found once, in the log only", function()
    local c, PE = placed()
    c:looseChatWindow(2, { minimized = true })
    PE.Checks.Run("asked")
    PE.Checks.Run("asked")
    eq(found(c, "chat-window-loose"),
        { "ChatFrame2 \"Combat Log\" is out of the chat's tab row (minimized yes, shown no), 149,265 294x120" })
    eq(found(c, "chat-box-astray"), {}, "the typing line is still the main chat's")
    eq(shots(c), 0)
    -- A second one is its own finding; a window that is only shown says so.
    c:looseChatWindow(3, { title = "Loot" })
    PE.Checks.Run("asked")
    eq(found(c, "chat-window-loose")[2], "ChatFrame3 \"Loot\" is out of the chat's tab row (minimized no, shown yes), 149,265 294x120")
    eq(#PE.errors, 0)
end)

test("chat-box-astray: the typing line of a window out of the tab row is found, with how far it is from the main chat", function()
    local c, PE = placed()
    local _, _, _, mainBottom = c._rect(c.chatFrame)
    c:looseChatWindow(2, { minimized = true, typing = true })
    PE.Checks.Run("asked")
    PE.Checks.Run("asked")
    local got = found(c, "chat-box-astray")
    eq(#got, 1, T.show(checkLines(c)))
    local over = math.floor(math.abs(263 - mainBottom) + 0.5)
    check(got[1]:find("^typing line belongs to ChatFrame2 %(docked no%), top " .. over .. " %a+ the main chat's bottom; main chat %d+,%d+ %d+x%d+$"), got[1])
    eq(#found(c, "chat-window-loose"), 1)
    eq(shots(c), 0)
    eq(#PE.errors, 0)
end)

test("chat-box-astray: reads that fail or are hidden say nothing and raise nothing", function()
    local c, PE = placed()
    c:looseChatWindow(2, { typing = true })
    rawset(c.env, "FCFDock_GetSelectedWindow", function() error("no dock") end)
    c.env.ChatFrameUtil.ChooseBoxForSend = function() return c:secret({}) end
    eq(PE.Checks.Run("asked"), 1, T.show(checkLines(c)))
    eq(found(c, "chat-box-astray"), {})
    PE.Chat.TypingState = function() error("broken") end
    PE.Checks.Run("asked")
    eq(#PE.errors, 0)
end)

test("flag: the snapshot lists the typing line and the window out of the tab row; neither is judged as a piece", function()
    local c, PE = placed()
    PE.Checks.Run("asked") -- the overlap check's first look
    c:looseChatWindow(2, { minimized = true, typing = true })
    PE:Flag()
    c:advance(1)
    local pieces = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local name = line:match("^%S+ snapshot: piece: (.-) | ")
        if name and name:find("chat", 1, true) then pieces[#pieces + 1] = name end
    end
    eq(pieces, { "chat", "chat typing line", "loose chat window" })
    eq(found(c, "off-screen"), {})
    eq(found(c, "overlap"), {})
    eq(#found(c, "chat-box-astray"), 1)
    eq(#PE.errors, 0)
end)

test("flag: the typing line lines are written at a flag", function()
    local c, PE = placed()
    eq(chatLines(c, "^typing line"), {})
    PE.Checks.Run("asked")
    eq(chatLines(c, "^typing line"), {}, "written at a run that is no flag")
    PE:Flag()
    c:advance(1)
    local got = chatLines(c, "^typing line")
    eq(#got, 2, T.show(got))
    check(got[1]:find("^typing line: box=ChatFrame1 \"General\" docked=y .* why=flag$"), got[1])
    check(got[2]:find("^typing line at: box "), got[2])
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- 0.32.0 (spec 2026-12-28-0.32.0-healer-taps-and-dispel.md, §2 and §3): the two checks of the
-- files that sit on the teammate boxes
---------------------------------------------------------------------------

-- A placed character in a party of two with Teammate boxes On and `rows` saved besides.
local function party(rows, setup)
    local ctrl = { slim = 1, b25Party = 1 }
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    local function world(c2)
        c2:addUnitFrames()
        c2.world.group = "party"
        for i = 1, 2 do c2.world.units["party" .. i] = { name = "Mate" .. i, health = 50, healthMax = 100, power = 10, powerMax = 100 } end
        if setup then setup(c2) end
    end
    local a = client({ saved = { options = { ctrlLayout = ctrl } }, setup = world })
    local c, PE = relogin(a, { setup = world })
    c:advance(6)
    return c, PE
end

test("checks 0.32: taps-not-made says so when the option is On, the boxes run and no button could be made; silent otherwise", function()
    local c, PE = party({ teamTaps = 1 }, function(c2) c2.world.noSecureTemplate = true end)
    eq(PE.TeamBoxes.Active(), true, "the boxes do not run in this test")
    local got = found(c, "taps-not-made")
    eq(#got, 1)
    check(got[1]:find("^Tap a teammate to target is On and the teammate boxes run, but no button is made: CreateFrame"), got[1])
    -- Once a session, never in chat, and the line is not cut by the log.
    PE.Checks.Run("asked")
    eq(#found(c, "taps-not-made"), 1)
    eq(shots(c), 0)
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not line:find("taps%-not%-made") or #line < 200, "a cut line: " .. line)
    end
    c:assertClean()
    -- Made: nothing. Off: nothing.
    local d, PEd = party({ teamTaps = 1 })
    eq(#PEd.TeamTaps.view.buttons, 4)
    eq(found(d, "taps-not-made"), {})
    d:assertClean()
    local e = party({})
    eq(found(e, "taps-not-made"), {})
    eq(checkLines(e), { "ok, 13 checks" })
    e:assertClean()
    -- Switched On in a fight: the buttons wait, and that is no finding.
    local f, PEf = party({})
    f:enterCombat()
    PEf.db.options.ctrlLayout.teamTaps = 1
    PEf:GetModule("ctrlLayout").opts.teamTaps = 1
    PEf.TeamTaps.Sync()
    PEf.Checks.Run("asked")
    eq(found(f, "taps-not-made"), {})
    f:leaveCombat()
    f:assertClean()
end)

test("checks 0.32: dispel-refused says so when the game refused its aura box; silent when the game draws or the option is Off", function()
    local c, PE = party({ teamDispel = 1 }) -- the stand-in has no aura box unless a test asks for one
    local got = found(c, "dispel-refused")
    eq(#got, 1)
    check(got[1]:find("^the game refused its aura box for the dispel sign %(.+%): drawn by us, so it is missing in fights$"), got[1])
    PE.Checks.Run("asked")
    eq(#found(c, "dispel-refused"), 1)
    eq(shots(c), 0)
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not line:find("dispel%-refused") or #line < 200, "a cut line: " .. line)
    end
    c:assertClean()
    local d = party({ teamDispel = 1 }, function(c2) c2.world.auraContainer = true end)
    eq(found(d, "dispel-refused"), {})
    eq(checkLines(d), { "ok, 13 checks" })
    d:assertClean()
    local e = party({})
    eq(found(e, "dispel-refused"), {})
    e:assertClean()
end)

-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 1.5): the game's small timer icons on the
-- teammate boxes out of a fight. A stand-in Utility viewer with no icons (so no lift), as tall as
-- `h`: 50 reaches the boxes at 37, 24 ends at 32.
local function timerViewer(h)
    return function(c2)
        local v = c2.env.CreateFrame("Frame", "UtilityCooldownViewer", c2.env.UIParent)
        rawset(c2.env, "UtilityCooldownViewer", v)
        v:SetSize(258, h)
        v:SetPoint("BOTTOMLEFT", c2.env.UIParent, "BOTTOMLEFT", 17, 8)
    end
end

test("timers 0.35: the self-check finds icons on boxes outside a fight and stays quiet when they are clear", function()
    local c, PE = party({}, timerViewer(50))
    local got = found(c, "timer-icons-on-team")
    eq(got, { "timer icons + teammate boxes | 136.0 x 21.0 units" })
    eq(shots(c), 1, "the chat asks for a screenshot")
    PE.Checks.Run("asked")
    eq(#found(c, "timer-icons-on-team"), 1, "once a session")
    c:assertClean()
    -- In a fight: not asked.
    local f, PEf = party({}, timerViewer(50))
    f:enterCombat()
    local before = #found(f, "timer-icons-on-team")
    PEf.Checks.view.logged["timer-icons-on-team|timer icons + teammate boxes"] = nil
    PEf.Checks.Run("asked")
    eq(#found(f, "timer-icons-on-team"), before, "asked in a fight")
    f:leaveCombat()
    f:assertClean()
    -- Clear of the boxes: nothing.
    local d = party({}, timerViewer(24))
    eq(found(d, "timer-icons-on-team"), {})
    eq(checkLines(d), { "ok, 13 checks" })
    d:assertClean()
end)

-- 0.35.0 (review): a lifted box with no free room left keeps its least height; the self-check names
-- the piece it still lies on, in the log only (no chat line). Here TeamBoxes is asked for a pair.
test("timers 0.35: the self-check names a lifted box that still lies on one of our pieces", function()
    local c, PE = party({}, timerViewer(24))
    eq(PE.TeamBoxes.Crowded(), {}, "nothing lifted")
    PE.TeamBoxes["Crowded"] = function() return { "teammate 3 + count" } end
    PE.Checks.Run("asked")
    eq(found(c, "timer-icons-on-team"), { "teammate 3 + count | lifted over the timer icons, no free room" })
    eq(shots(c), 0)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
