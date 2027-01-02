-- Pocket Essentials: self-checks (0.26.0, spec 2026-12-14-0.26.0-cleanup.md, C2).
--
-- For a long play session that ends in one saved file: while the Debug log is on, the addon
-- looks at itself now and then and writes what is wrong to the log, so the file says it without
-- a checklist. For something the player can see, one chat line asks for a screenshot.
--
-- When it runs (PE.Checks.Run): once a few seconds after the login check of the Controller
-- layout has settled, after a fight ends (at most once a minute; Core.lua calls FightOver from
-- the fight-end event it listens to anyway), and at every flag (PE:Flag). Nothing here listens
-- to an event and nothing ticks: the login run is a one-shot timer asked for only while the log
-- is on, asked again at most LOGIN_TRIES times while the layout's check still waits. With the
-- log off nothing in this file runs.
--
-- A check is a small function, added with PE.Checks.Add(id, fn). fn(ctx) returns nil (nothing
-- found, or it could not read) or a list of findings { text =, visible =, key =, chat = }:
--   text     what was found, for the log
--   visible  true: the player can see it, so one chat line (chat) asks for a screenshot
--   key      what makes this finding the same one again (default: text)
--   id       another id than the check's own (optional)
-- ctx is one table for a whole run ({ reason = "login" | "fight" | "flag" | ... }) in which the
-- checks share what they read (the layout's state, the pieces).
--
-- Debug lines, read by scripts/read-log.lua --report (keep the two in step):
--   check: FOUND <id> | <text>     once per id and key in a session
--   check: ok, N checks            after the login run, when nothing was found
-- Chat, for a visible finding: once per id in a session, held until a fight is over.
--
-- It only reads. A value the game hides counts as not readable, and a check that cannot read
-- says nothing. A check that raises goes to the Errors page (PE:Safe) and the others still run.
local _, PE = ...

local type, tostring, ipairs = type, tostring, ipairs
local floor, format = math.floor, string.format

local Checks = {}
PE.Checks = Checks

local KEY = "core"        -- the label a failing check gets on the Errors page
local LOGIN_WAIT = 5      -- seconds after login, and between two tries
local LOGIN_TRIES = 6     -- the login run is put off this often at most (the layout's check waits, or a fight)
local FIGHT_GAP = 60      -- seconds between two runs after a fight
local EDGE = 2            -- UI units a piece may lie over the screen's edge
local TEXT_SHOT = " A screenshot now would help."

local order, fns = {}, {}   -- the checks, in the order added
local logged = {}           -- [id .. "|" .. key] = true: in the log this session
local said = {}             -- [id] = true: its chat line was said (or waits for the fight's end)
local lastFightRun          -- GetTime() of the last run after a fight
local loginTries = 0
local firstPairs            -- [a .. " + " .. b] = true: the pairs overlapping at the first run that read them
local expectedSaid          -- the layout-not-active check wrote why another layout is expected (once a session)
local lastBlocked = PE.blockedSerial or 0
local lastErrors = PE.errorSerial or 0

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- For the tests: what this session has logged and said.
Checks.view = { logged = logged, said = said }

function Checks.Add(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    if not fns[id] then order[#order + 1] = id end
    fns[id] = fn
    return true
end

local function Report(id, f)
    if type(f) ~= "table" or type(f.text) ~= "string" then return false end
    if type(f.id) == "string" and f.id ~= "" then id = f.id end
    local key = id .. "|" .. tostring(f.key or f.text)
    if not logged[key] then
        logged[key] = true
        PE:Debug("check", "FOUND " .. id .. " | " .. f.text)
    end
    if f.visible == true and not said[id] then
        said[id] = true
        local line = (type(f.chat) == "string" and f.chat or f.text)
        -- Never in a fight: held until it is over.
        PE:RunOutOfCombat("checks:" .. id, function() PE:Print(line) end)
    end
    return true
end

-- Runs every check. Returns how many findings there were, or nil while the Debug log is off.
function Checks.Run(reason)
    if not PE.debugOn then return nil end
    local ctx = { reason = type(reason) == "string" and reason or "asked" }
    local found, n = 0, 0
    for _, id in ipairs(order) do
        n = n + 1
        local ok, list = PE:Safe(KEY, fns[id], ctx)
        if ok and type(list) == "table" then
            for _, f in ipairs(list) do
                if Report(id, f) then found = found + 1 end
            end
        end
    end
    if ctx.reason == "login" and found == 0 then PE:Debug("check", "ok, " .. n .. " checks") end
    return found
end

-- Runs one check only (0.28.0, for the Chat stuck check, which is gone since 0.31.0; kept for a check that asks alone).
-- Returns how many findings there were, or nil while the Debug log is off or the id is unknown.
function Checks.RunOne(id, reason)
    if not PE.debugOn or type(id) ~= "string" or not fns[id] then return nil end
    local ctx = { reason = type(reason) == "string" and reason or "asked" }
    local found = 0
    local ok, list = PE:Safe(KEY, fns[id], ctx)
    if ok and type(list) == "table" then
        for _, f in ipairs(list) do
            if Report(id, f) then found = found + 1 end
        end
    end
    return found
end

-- Called by Core.lua when a fight ends, while the Debug log is on.
function Checks.FightOver()
    if not PE.debugOn then return end
    local now = GetTime and GetTime()
    if type(now) ~= "number" then return end
    if lastFightRun and now - lastFightRun < FIGHT_GAP then return end
    lastFightRun = now
    Checks.Run("fight")
end

---------------------------------------------------------------------------
-- What the checks read (once a run, kept in ctx)
---------------------------------------------------------------------------

-- The Controller layout's state (ControllerLayout.lua, mod:CheckState), or nil.
local function LayoutState(ctx)
    if ctx.layout == nil then
        ctx.layout = false
        local layout = PE.ControllerLayout
        if type(layout) == "table" and type(layout.CheckState) == "function" then
            local ok, state = pcall(layout.CheckState, layout)
            if ok and type(state) == "table" then ctx.layout = state end
        end
    end
    return ctx.layout or nil
end

-- True while our layout is on, settled, the active one and placed: the pieces are ours to judge.
local function LayoutPlaced(ctx)
    local s = LayoutState(ctx)
    return s ~= nil and s.on == true and not s.waiting and s.oursActive == true and s.placed == true
end

-- True while the PE button sits on the open world map's book icon (Hub.lua): it is then the map's
-- to place, so the off-screen and overlap checks leave it out.
local function HubOnMap()
    local hub = PE.Hub
    if type(hub) ~= "table" or type(hub.OnMap) ~= "function" then return false end
    local ok, on = pcall(hub.OnMap, hub)
    return ok and on == true
end
local HUB_PIECE = "PE button" -- its name among the snapshot's pieces (ControllerLayout.lua)

-- A piece's name for chat: the Arrange window's name when the piece is one of its parts
-- (Plan.ARRANGE), "PE button" as it is, else nil (the log line keeps the piece's own name).
local function PlainName(name)
    if name == HUB_PIECE then return name end
    local plan = PE.LayoutPlan
    local list = type(plan) == "table" and plan.ARRANGE
    if type(list) ~= "table" then return nil end
    for _, part in ipairs(list) do
        if type(part) == "table" and type(part.label) == "string" then
            if part.key == name then return part.label end
            for _, r in ipairs(type(part.rects) == "table" and part.rects or {}) do
                if r == name then return part.label end
            end
        end
    end
    return nil
end

-- The snapshot's pieces (mod:SnapshotPieces), or nil.
local function Pieces(ctx)
    if ctx.pieces == nil then
        ctx.pieces = false
        local layout = PE.ControllerLayout
        if LayoutPlaced(ctx) and type(layout.SnapshotPieces) == "function" then
            local ok, got = pcall(layout.SnapshotPieces, layout)
            if ok and type(got) == "table" and type(got.pieces) == "table" then ctx.pieces = got end
        end
    end
    return ctx.pieces or nil
end

---------------------------------------------------------------------------
-- The checks of 0.26.0
---------------------------------------------------------------------------

Checks.Add("layout-not-active", function(ctx)
    local s = LayoutState(ctx)
    if not s or not s.on or s.waiting or s.oursActive ~= false then return nil end
    -- Expected for now: a switch to ours may read as active only after the reload that waits.
    if #PE.reloadReasons > 0 then return nil end
    -- Another layout on purpose (mod:CheckState's expected): no finding, one plain log line a session.
    if type(s.expected) == "string" then
        if not expectedSaid then
            expectedSaid = true
            PE:Debug("check", "layout another, expected: " .. s.expected)
        end
        return nil
    end
    return { {
        text = "the layout is on and \"" .. tostring(s.layoutName or "?") .. "\" is the active Edit Mode layout, not ours",
        key = "not active",
        visible = true,
        chat = "The Pocket Essentials layout is not the active one." .. TEXT_SHOT .. " Screen layout has a Use the Pocket layout button.",
    } }
end)

Checks.Add("layout-not-placed", function(ctx)
    local s = LayoutState(ctx)
    if not s or not s.on or s.waiting or s.oursActive ~= true or s.placed then return nil end
    -- Expected for now: a fight holds the placing back, and a reload that waits comes first.
    if PE:InCombat() or #PE.reloadReasons > 0 then return nil end
    return { {
        text = "ours is the active layout and its pieces were not placed",
        visible = true,
        chat = "Your screen layout is the active one, but its pieces were not placed." .. TEXT_SHOT,
    } }
end)

Checks.Add("off-screen", function(ctx)
    local got = Pieces(ctx)
    if not got or type(got.w) ~= "number" or type(got.h) ~= "number" then return nil end
    local out = {}
    local onMap = HubOnMap()
    for _, p in ipairs(got.pieces) do
        local r = p.rect
        if type(r) == "table" and not (onMap and p.name == HUB_PIECE) then
            local sides, most = {}, 0
            local function Side(name, over)
                if over > EDGE then
                    sides[#sides + 1] = name
                    if over > most then most = over end
                end
            end
            Side("left", -r[1])
            Side("bottom", -r[2])
            Side("right", r[3] - got.w)
            Side("top", r[4] - got.h)
            if #sides > 0 then
                local where = table.concat(sides, " and ")
                out[#out + 1] = {
                    text = format("%s is off the %s of the screen by up to %d units (l=%.1f b=%.1f r=%.1f t=%.1f, screen %dx%d)",
                        p.name, where, floor(most + 0.5), r[1], r[2], r[3], r[4], floor(got.w + 0.5), floor(got.h + 0.5)),
                    key = p.name .. " " .. where,
                    visible = true,
                    chat = "Part of your screen layout lies off the edge of the screen"
                        .. (PlainName(p.name) and (" (" .. PlainName(p.name) .. ")") or "") .. "." .. TEXT_SHOT,
                }
            end
        end
    end
    return out
end)

Checks.Add("overlap", function(ctx)
    local got = Pieces(ctx)
    local layout = PE.ControllerLayout
    if not got or type(layout.SnapshotOverlaps) ~= "function" then return nil end
    local ok, list = pcall(layout.SnapshotOverlaps, layout, got.pieces)
    if not ok or type(list) ~= "table" then return nil end
    -- The first run that reads the pieces says what overlaps to begin with; only new pairs count.
    if not firstPairs then
        firstPairs = {}
        for _, o in ipairs(list) do firstPairs[o.a .. " + " .. o.b] = true end
        return nil
    end
    local out = {}
    local onMap = HubOnMap()
    for _, o in ipairs(list) do
        local pair = o.a .. " + " .. o.b
        if not firstPairs[pair] and not (onMap and (o.a == HUB_PIECE or o.b == HUB_PIECE)) then
            out[#out + 1] = { text = format("%s | %.1f x %.1f units, not at the session's first check", pair, o.w, o.h), key = pair }
        end
    end
    return out
end)

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, §1): the screen is smaller than the one the layout
-- was built for (a UI scale over 100%), and pieces of the plan overlap or reach past an edge
-- because of it (mod:ScreenFit, Plan.FitAdded). One finding for each pair or piece (the log
-- cuts a line at 200 characters), logged once a session each. Not visible: it only reports,
-- nothing is moved or made smaller.
Checks.Add("layout-screen-small", function(ctx)
    local layout = PE.ControllerLayout
    if not LayoutPlaced(ctx) or type(layout.ScreenFit) ~= "function" then return nil end
    local ok, got = pcall(layout.ScreenFit, layout)
    if not ok or type(got) ~= "table" or type(got.list) ~= "table" then return nil end
    if type(got.w) ~= "number" or type(got.h) ~= "number" then return nil end
    local out = {}
    for _, line in ipairs(got.list) do
        out[#out + 1] = {
            text = format("%s | the screen is %d by %d, the layout was built for %d by %d", tostring(line), floor(got.w + 0.5),
                floor(got.h + 0.5), floor((got.builtW or 0) + 0.5), floor((got.builtH or 0) + 0.5)),
            key = tostring(line),
        }
    end
    return out
end)

Checks.Add("bar-missing", function()
    local slim = PE.SlimBars
    if type(slim) ~= "table" or type(slim.CheckState) ~= "function" then return nil end
    local ok, running, frame = pcall(slim.CheckState)
    if not ok or running ~= true or type(frame) ~= "table" then return nil end
    -- With the whole interface hidden (a cinematic, the player's own key for it) nothing shows.
    local okUI, ui = pcall(UIParent.IsVisible, UIParent)
    if not okUI or IsSecret(ui) or ui ~= true then return nil end
    local okBar, shown = pcall(frame.IsVisible, frame)
    if not okBar or IsSecret(shown) or shown ~= false then return nil end
    return { {
        text = "the slim bars are on and the player bar is not shown",
        visible = true,
        chat = "The slim bars are on, but your own bar is not showing." .. TEXT_SHOT,
    } }
end)

Checks.Add("refused", function()
    local now = PE.blockedSerial
    if type(now) ~= "number" then return nil end
    local new = now - lastBlocked
    lastBlocked = now
    if new <= 0 then return nil end
    return { { text = new .. (new == 1 and " action" or " actions") .. " refused by the game since the last check (" .. now .. " this session)" } }
end)

Checks.Add("error", function()
    local now = PE.errorSerial
    if type(now) ~= "number" then return nil end
    local new = now - lastErrors
    lastErrors = now
    if new <= 0 then return nil end
    return { { text = new .. (new == 1 and " new error" or " new errors") .. " on the Help tab since the last check (" .. now .. " this session)" } }
end)

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): the game's chat windows, read by Chat.lua
-- (PE.Chat.TypingState; read only). Not visible here: Chat.lua says its own note at a pick.
--   chat-window-loose  a built-in chat window after the first is out of the chat's tab row (not
--                      docked, not temporary) and shown or minimized
--   chat-box-astray    the typing line the game would use belongs to a window that is not the
--                      one the tab row shows, or the visible typing line's top is more than 4
--                      units from the main chat's bottom
-- At a flag the first of them also asks Chat.lua for its typing line lines.
local function ChatState(ctx)
    if ctx.chat == nil then
        ctx.chat = false
        local chat = PE.Chat
        if type(chat) == "table" and type(chat.TypingState) == "function" then
            local ok, state = pcall(chat.TypingState)
            if ok and type(state) == "table" then ctx.chat = state end
            if ctx.reason == "flag" and type(chat.TypingLine) == "function" then pcall(chat.TypingLine, "flag") end
        end
    end
    return ctx.chat or nil
end

Checks.Add("chat-window-loose", function(ctx)
    local s = ChatState(ctx)
    if not s or type(s.loose) ~= "table" then return nil end
    local out = {}
    for _, w in ipairs(s.loose) do
        out[#out + 1] = {
            text = format("%s \"%s\" is out of the chat's tab row (minimized %s, shown %s), %s", tostring(w.name),
                tostring(w.title), w.minimized and "yes" or "no", w.shown and "yes" or "no", tostring(w.rect)),
            key = tostring(w.name),
        }
    end
    return out
end)

Checks.Add("chat-box-astray", function(ctx)
    local s = ChatState(ctx)
    if not s then return nil end
    local far = type(s.over) == "number" and math.abs(s.over) > (tonumber(s.near) or 4)
    if s.offRow ~= true and not far then return nil end
    local top = "not visible now"
    if type(s.over) == "number" then
        top = format("top %d %s the main chat's bottom", floor(math.abs(s.over) + 0.5), s.over >= 0 and "over" or "under")
    end
    return { {
        text = format("typing line belongs to %s (docked %s), %s; main chat %s", tostring(s.owner),
            s.docked and "yes" or "no", top, tostring(s.main)),
        key = tostring(s.owner) .. (s.offRow == true and " off the row" or " far"),
    } }
end)

-- 0.32.0 (spec 2026-12-28-0.32.0-healer-taps-and-dispel.md, §2 and §3): the two files that sit on
-- the teammate boxes, each asked for its own state (read only; neither is visible, so no chat line).
--   taps-not-made    "Tap a teammate to target" is On, the teammate boxes run, we are out of a
--                    fight, and the buttons are not made (in a fight they wait for its end)
--   dispel-refused   "Show what you can dispel" is On and the game refused its aura box, so the
--                    sign is drawn by us and is missing in fights
local CHECK_WHY = 50 -- letters of a reason kept, so the log's line is not cut

local function Why(text)
    if type(text) ~= "string" or text == "" then return nil end
    if #text > CHECK_WHY then text = text:sub(1, CHECK_WHY) .. "..." end
    return text
end

Checks.Add("taps-not-made", function()
    local taps = PE.TeamTaps
    local fn = type(taps) == "table" and taps["Status"] or nil
    if type(fn) ~= "function" or PE:InCombat() then return nil end
    local ok, want, made, why = pcall(fn)
    if not ok or want ~= true or made == true then return nil end
    why = Why(why)
    return { {
        text = "Tap a teammate to target is On and the teammate boxes run, but no button is made" .. (why and (": " .. why) or ""),
        key = "not made",
    } }
end)

Checks.Add("dispel-refused", function()
    local dispel = PE.TeamDispel
    local fn = type(dispel) == "table" and dispel["Status"] or nil
    if type(fn) ~= "function" then return nil end
    local ok, want, mode, why = pcall(fn)
    if not ok or want ~= true or mode ~= "ours" then return nil end
    return { {
        text = "the game refused its aura box for the dispel sign (" .. (Why(why) or "no reason given") .. "): drawn by us, so it is missing in fights",
        key = "refused",
    } }
end)

-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 1.5): the game's small timer icons lie on
-- the teammate boxes out of a fight, though the boxes stand one row higher over a second row
-- (TeamBoxes.lua). Read only; nothing in a fight (the boxes move only out of one). Visible, so the
-- chat asks for a screenshot. (Review:) also a lifted box that still lies on one of our own pieces
-- at its least height (TeamBoxes.Crowded), one finding per pair, in the log only.
Checks.Add("timer-icons-on-team", function()
    local team = PE.TeamBoxes
    if type(team) ~= "table" or PE:InCombat() then return nil end
    local out = {}
    local fn = team["TimerIconsOnBoxes"]
    if type(fn) == "function" then
        local ok, w, h = pcall(fn)
        if ok and type(w) == "number" and type(h) == "number" then
            out[#out + 1] = {
                text = format("timer icons + teammate boxes | %.1f x %.1f units", w, h),
                key = "timer icons + teammate boxes",
                visible = true,
                chat = "The game's small timer icons lie on the teammate boxes." .. TEXT_SHOT,
            }
        end
    end
    local crowdedFn = team["Crowded"]
    if type(crowdedFn) == "function" then
        local ok, list = pcall(crowdedFn)
        if ok and type(list) == "table" then
            for _, pair in ipairs(list) do
                if type(pair) == "string" then
                    out[#out + 1] = { text = pair .. " | lifted over the timer icons, no free room", key = pair }
                end
            end
        end
    end
    return out
end)

---------------------------------------------------------------------------
-- The run after login
---------------------------------------------------------------------------

local LoginRun
local function LoginLater()
    if C_Timer and C_Timer.After then C_Timer.After(LOGIN_WAIT, PE:Wrap(KEY, LoginRun)) end
end

LoginRun = function()
    if not PE.debugOn then return end -- switched off meanwhile: nothing more is asked for
    loginTries = loginTries + 1
    if loginTries < LOGIN_TRIES then
        local layout = PE.ControllerLayout
        local state
        if type(layout) == "table" and type(layout.CheckState) == "function" then
            local ok, got = pcall(layout.CheckState, layout)
            if ok and type(got) == "table" then state = got end
        end
        -- The layout's login check has not settled, or a fight is on: once more, a little later.
        if (state and state.on and state.waiting) or PE:InCombat() then
            LoginLater()
            return
        end
    end
    Checks.Run("login")
end

PE:OnLogin(function()
    if PE.debugOn then LoginLater() end
end)
