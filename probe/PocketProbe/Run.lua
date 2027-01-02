local ADDON_NAME, P = ...

-- Running the trials: noticing when the game blocks one, passes, the clean
-- series (one trial per reload), guided trials, and the small Probe button.
--
-- A pass starts from the panel (Run, Run all safe, Fight tests, Check everything),
-- the clean series from Clean run, and the automatic passes of 0.2.0 only
-- with the Auto switch on. One pass starts with no tap (0.11.1): the fight check,
-- in the first fight after Check everything's first half is done. While a
-- performance recording runs (Perf.lua) Run all safe, the fight tests, Check
-- everything and the fight check pause it for their pass; a single trial, a
-- guided trial and the clean series are refused until Stop. Nothing here runs
-- every frame. A pass is a chain of short timers (C_Timer.After), one trial
-- about every 0.3 seconds.
--
-- 0.11.1: the game refuses a reload that no tap asked for (on the device a reload from a
-- timer gave "blocked from an action only available to the Blizzard UI"). Reload() below is
-- only ever called from a button's own click or from the slash command, never from a timer
-- or an event.

local type, ipairs, pcall, xpcall = type, ipairs, pcall, xpcall
local tconcat = table.concat
local Find, IsSecret, Str, Log, Guard = P.Find, P.IsSecret, P.Str, P.Log, P.Guard

local STEP = 0.3            -- seconds between trials
local LOGIN_DELAY = 3       -- after login or a loading screen
local FIGHT_DELAY = 1       -- after a fight starts or ends (lockdown begins after the event)
local VENDOR_DELAY = 0.3    -- after a vendor window opens
local SHOT_GAP = 0.5        -- between the timed steps of a guided trial with screenshots
local LIST_LOG = 4000       -- the longest log line: every trial of the fight tests and its result

local db                    -- the saved table, once loaded

local function After(seconds, fn)
    local after = Find("C_Timer.After")
    if type(after) ~= "function" then return false end
    after(seconds, Guard(fn))
    return true
end

local FlushQuiet             -- below: writes the count of repeats not yet logged
local current               -- the trial being run: { signals, undoSignals, phase, undo }

-- Puts back what a trial still waiting for its check has changed (a reload
-- or a logout in that second would otherwise keep, say, scriptErrors at 0).
local function UndoCurrent(why)
    local cur = current
    if not cur or not cur.undo or cur.undone then return end
    cur.undone = true
    local ok, err = pcall(cur.undo)
    Log(tostring(cur.id) .. ": put back before " .. why .. (ok and "" or (" (failed: " .. P.Plain(err) .. ")")))
end
P.UndoCurrent = UndoCurrent

-- Only from a tap (see the top of this file).
local function Reload()
    UndoCurrent("the reload")
    FlushQuiet()
    Log("reloading")
    local reload = Find("C_UI.Reload")
    if type(reload) == "function" then
        reload()
    elseif type(ReloadUI) == "function" then
        ReloadUI()
    end
end

---------------------------------------------------------------------------
-- Noticing a block
--
-- Three signs, all arriving inside the call that caused them:
--   * ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN, naming this addon and
--     the game function;
--   * the game's own "Interface action failed because of an AddOn" line,
--     which Blizzard's code also prints by itself with no event;
--   * a Lua error from the call.
-- Each is pinned on the trial running at that moment.
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Afterwards: signs that arrive when no trial is running. On the device the
-- game went on refusing its own controller actions (interact, cancel) in
-- this addon's name after some trials, until a reload. Each such refusal is
-- counted under a made-up trial id, "after.<function>" or "after.message",
-- and the first of a session is pinned on the trial that had just finished.
---------------------------------------------------------------------------

local AFTER_AREA = "Afterwards (the game's own actions refused in the probe's name)"
local QUIET_GAP = 10        -- seconds between log lines about repeats
local WARNING = "controls may misbehave until a reload — tap Save"

local lastTrial, lastTrigger    -- the trial that finished most recently this session
local refusals = 0              -- signs outside a trial, this session
local afterSeen = {}            -- [situation key | id] = { count, first, detail }
local quietCount, quietSince, quietAt = 0, nil, nil
local keyCache, keyTrigger, keyAt
local ShowWarning               -- below, with the buttons

local function Clock()
    if type(GetTime) ~= "function" then return nil end
    local ok, now = pcall(GetTime)
    return ok and P.Num(now) or nil
end

FlushQuiet = function()
    if quietCount > 0 then
        Log(quietCount .. " more refusal" .. (quietCount == 1 and "" or "s") .. " since " .. tostring(quietSince))
        quietCount = 0
    end
end

-- The situation a refusal belongs to: the present one, with the trigger of
-- the trial that came before it. Worked out at most once a second.
local function AfterKey()
    local trigger = lastTrigger or "auto"
    local now = Clock()
    if keyCache and keyTrigger == trigger and now and keyAt and now - keyAt < 1 then return keyCache end
    local key, facts = P.Situation(trigger)
    P.EnsureSituation(key, facts)
    keyCache, keyTrigger, keyAt = key, trigger, now
    return key
end

local function SeenText(seen)
    return "seen " .. seen.count .. (seen.count == 1 and " time" or " times") .. " this session; first seen after: " .. seen.first
end

-- kind: "forbidden" | "blocked" (an event naming a function) | "message".
local function Aftermath(kind, func, rawStack)
    if not P.db then return end
    refusals = refusals + 1
    local id, label = "after.message", "The game's 'interface action failed' line afterwards"
    if kind ~= "message" then
        local name = (func or ""):gsub("%(%)$", "")
        name = name:gsub("[^%w_%.:]", "_")
        if name == "" then name = "unnamed" end
        id, label = "after." .. name, name .. " refused afterwards"
    end
    local key = AfterKey()
    local prior = lastTrial or "no trial yet"
    if refusals == 1 then
        P.db.spoiled[key] = P.Merge(P.db.spoiled[key], prior)
        ShowWarning()
    end
    local now = Clock()
    local slot = key .. "|" .. id
    local seen = afterSeen[slot]
    if seen then
        seen.count = seen.count + 1
        if seen.detail then seen.detail.message = SeenText(seen) end
        if quietCount == 0 then quietSince = P.Stamp("%H:%M:%S") end
        quietCount = quietCount + 1
        if not now or not quietAt or now - quietAt >= QUIET_GAP then
            FlushQuiet()
            quietAt = now
        end
        return
    end
    seen = { count = 1, first = prior }
    afterSeen[slot] = seen
    P.AddTrial(id, AFTER_AREA, label)
    if rawStack == nil then rawStack = P.RawStack() end
    seen.detail = P.Record(id, key, (kind == "forbidden") and "forbidden" or "blocked", {
        func = (kind ~= "message") and func or nil, stack = P.TrimStack(rawStack), message = SeenText(seen),
    })
    quietAt = now
end

local function Signal(kind, func, message, rawStack)
    local cur = current
    if not cur then
        if kind ~= "error" then Aftermath(kind, func, rawStack) end
        return
    end
    if rawStack == nil then rawStack = P.RawStack() end
    local list = (cur.phase == "undo") and cur.undoSignals or cur.signals
    list[#list + 1] = { kind = kind, func = func, message = message, stack = P.TrimStack(rawStack) }
end

local function OnActionEvent(event, addon, func)
    if Str(addon) ~= P.name then
        -- Another addon's refusal: only counted (area Errors).
        if P.CountOthersBlock then P.CountOthersBlock(addon) end
        return
    end
    func = Str(func)
    if func == "" then func = nil end
    Signal(event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked", func and func:sub(1, 120), nil, nil)
end

local BLOCKED_FN = "DisplayInterfaceActionBlockedMessage"
local hookedFn              -- the global as it was right after our hook went on
local idleReads, idleReadAt = 0, nil

local function OnBlockedMessage()
    local raw
    if current then
        raw = P.RawStack()
    else
        -- Outside a trial this can repeat with every button the player
        -- presses: after the first twenty the stack is read once a second.
        local now = Clock()
        if idleReads < 20 or not now or not idleReadAt or now - idleReadAt >= 1 then
            idleReads, idleReadAt = idleReads + 1, now
            raw = P.RawStack()
        else
            raw = ""
        end
    end
    -- Blizzard's handler for the "blocked" event prints the line too; the
    -- event has already told us about that one.
    if raw:find("HandleActionBlocked", 1, true) or raw:find("HandleMacroActionBlocked", 1, true) then return end
    if current then
        Signal("blocked", nil, "the game's 'interface action failed' line, with no event", raw)
    else
        Aftermath("message", nil, raw)
    end
end

-- Puts our hook on the game's message function. One build of that function
-- swaps itself for an empty one after its first call, which would drop the
-- hook, so this is checked again before every trial.
local function EnsureHook()
    if type(hooksecurefunc) ~= "function" then return end
    local fn = _G[BLOCKED_FN]
    if type(fn) ~= "function" or fn == hookedFn then return end
    hooksecurefunc(BLOCKED_FN, function() pcall(OnBlockedMessage) end)
    hookedFn = _G[BLOCKED_FN]
end

local function OnError(err)
    Signal("error", nil, P.Plain(err), nil)
    return err
end

---------------------------------------------------------------------------
-- One trial
---------------------------------------------------------------------------

local vendorDone = {}       -- [trial id | situation key] = true: tried this session

local function MissingNeed(trial)
    for _, path in ipairs(trial.needs or {}) do
        if Find(path) == nil then return path end
    end
    return nil
end

local function GateOpen(trial)
    if trial.event then return false end
    if not trial.gate then return true end
    local ok, open = pcall(trial.gate)
    return ok and open and true or false
end

-- True if the trial could really be tried right now (used to pick the trial
-- that runs straight from a press).
local function CanRunNow(trial)
    if not GateOpen(trial) or MissingNeed(trial) then return false end
    if trial.ready then
        local ok, ready = pcall(trial.ready)
        if not ok or not ready then return false end
    end
    return true
end

local function Describe(s)
    return s.kind .. (s.func and (" " .. s.func) or "") .. ((s.kind == "error" and s.message) and (": " .. s.message) or "")
end

-- Works out the result from what was noticed and what the trial reported.
local function Conclude(trial, key, inPress, cur, expected, message)
    local forbidden, blocked, err
    for _, s in ipairs(cur.signals) do
        if s.kind == "forbidden" then
            forbidden = forbidden or s
        elseif s.kind == "blocked" then
            if not blocked or (not blocked.func and s.func) then blocked = s end
        else
            err = err or s
        end
    end
    local sig = forbidden or blocked or err
    local result
    local notes = {}
    local replace = nil
    if trial.kind == "info" then
        -- An "info" trial's answer is the short text it returned.
        replace = true
        if sig then
            result = (sig.kind == "error") and "error" or sig.kind
            notes[#notes + 1] = (sig.kind == "error") and sig.message or Describe(sig)
            -- A "may an addon call this" trial (Calls.lua): a refusal is its answer.
            if trial.callTest and sig.kind ~= "error" then notes[#notes + 1] = "refused by the game" end
        elseif expected == "missing" then
            result = "missing"
            message = (message or "a function") .. " is not on this client"
        else
            result = (type(expected) == "string" and expected ~= "") and expected or "nil"
        end
    elseif trial.kind == "value" then
        if sig then
            result = "error"
            notes[#notes + 1] = (sig.kind == "error") and sig.message or Describe(sig)
        else
            result = expected
        end
    elseif sig then
        result = sig.kind
        if sig.message then notes[#notes + 1] = sig.message end
    elseif expected == "missing" then
        result = "missing"
        message = (message or "a method") .. " is not on this client"
    elseif expected == P.CANT_TELL then
        -- Nothing refused it, but the trial could not see whether it worked.
        result = P.CANT_TELL
    elseif expected == false then
        result = "no effect"
    else
        result = "allowed"
    end
    if message then notes[#notes + 1] = message end
    if #cur.signals > 1 then
        local all = {}
        for i, s in ipairs(cur.signals) do all[i] = Describe(s) end
        notes[#notes + 1] = #cur.signals .. " signs: " .. tconcat(all, "; ")
    end
    for _, s in ipairs(cur.undoSignals) do
        local note = "while putting it back: " .. Describe(s)
        notes[#notes + 1] = note
        Log(trial.id .. " " .. note)
    end
    P.Record(trial.id, key, result, {
        func = sig and sig.func, stack = sig and sig.stack, inPress = inPress, replace = replace,
        message = (#notes > 0) and P.Plain(tconcat(notes, " | "), trial.messageMax or P.MESSAGE_MAX) or nil,
        limit = trial.messageMax,
        keep = (trial.kind == "value" and #notes > 0) or nil,   -- numbers a value trial noted get a detail entry
    })
end

-- Runs one trial and calls done() when its result is stored (at once, or
-- about a second later for the vendor trials). inPress: true when this call
-- is in the tap's own call stack, false when a press pass reached it on a
-- timer, nil in other passes.
local function RunTrial(trial, pass, inPress, done)
    local key = pass.key
    if not GateOpen(trial) then return done() end
    local missing = MissingNeed(trial)
    if missing then
        P.Record(trial.id, key, "missing", { message = missing .. " is not on this client", inPress = inPress })
        return done()
    end
    if trial.vendor and pass.trigger == "auto" and vendorDone[trial.id .. "|" .. key] then return done() end
    if trial.ready then
        local ok, ready, reason = pcall(trial.ready)
        if not ok then
            P.Record(trial.id, key, "error", { message = P.Plain(ready), inPress = inPress })
            return done()
        end
        if not ready then
            if reason then Log(trial.id .. ": not tried, " .. reason) end
            return done(reason or "nothing to try right now")
        end
    end

    EnsureHook()
    local state = {}
    local cur = { signals = {}, undoSignals = {}, phase = "run", id = trial.id }
    if trial.undo then cur.undo = function() trial.undo(state) end end
    current = cur

    local function Finish(expected, message)
        cur.phase = "undo"
        if trial.undo and not cur.undone then
            cur.undone = true
            local ok, err = pcall(trial.undo, state)
            if not ok then cur.undoSignals[#cur.undoSignals + 1] = { kind = "error", message = P.Plain(err) } end
        end
        if current == cur then current = nil end
        lastTrial, lastTrigger = trial.id, pass.trigger
        if trial.vendor then vendorDone[trial.id .. "|" .. key] = true end
        Conclude(trial, key, inPress, cur, expected, message)
        done()
    end

    if trial.kind == "value" then
        local classes = P.Classes()
        -- read(c) may return "missing", text: what it needs is not on this client.
        local okRead, why, text = xpcall(trial.read, OnError, classes)
        if okRead and why == "missing" then return Finish("missing", type(text) == "string" and text or nil) end
        return Finish(classes:result())
    end

    local ok, expected, message = xpcall(trial.run, OnError, state)
    if not ok then expected, message = nil, nil end
    if expected == "wait" then
        local started = After(trial.wait or 1, function()
            local ok2, later, laterMessage = xpcall(trial.check, OnError, state)
            if not ok2 then later, laterMessage = nil, nil end
            Finish(later, laterMessage)
        end)
        if started then return end
        expected, message = nil, "no timer on this client, so the outcome was not checked"
    end
    Finish(expected, message)
end

---------------------------------------------------------------------------
-- The small Probe button and its status line (made now, at load, so nothing
-- is created in a fight). Probe opens the panel (Panel.lua). Stop shows while
-- something runs; Next shows while the clean series waits for its reload.
---------------------------------------------------------------------------

local function MakeButton(name, text, width, height)
    local b = CreateFrame("Button", name, UIParent)
    b:SetSize(width, height)
    b:SetFrameStrata("HIGH")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetColorTexture(0, 0, 0, 0.65)
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("CENTER", b, "CENTER", 0, 0)
    label:SetText(text)
    b.label = label
    return b
end

local GAP = 6
local probeButton = MakeButton("PocketProbeButton", "Probe", 120, 48)
probeButton:SetPoint("TOP", UIParent, "TOP", 0, P.TOP_Y)   -- under the XP bar (Core.lua)

local statusFrame = CreateFrame("Frame", "PocketProbeStatus", UIParent)
statusFrame:SetSize(430, 20)
statusFrame:SetFrameStrata("HIGH")
statusFrame:SetPoint("TOP", probeButton, "BOTTOM", 0, -2)
local statusBg = statusFrame:CreateTexture(nil, "BACKGROUND")
statusBg:SetAllPoints(statusFrame)
statusBg:SetColorTexture(0, 0, 0, 0.5)
local statusText = statusFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
statusText:SetPoint("TOP", statusFrame, "TOP", 0, -3)
-- Probe 0.11.0: the line also says what is still waited for, so it may wrap once.
local STATUS_WIDTH, STATUS_LINE, STATUS_WRAP = 560, 20, 78   -- width, one line's height, letters on a line
statusText:SetWidth(STATUS_WIDTH)
pcall(function()
    statusText:SetWordWrap(true)
    statusText:SetMaxLines(2)
end)
statusText:SetText("loading")
local warningText = statusFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
warningText:SetPoint("BOTTOM", statusFrame, "BOTTOM", 0, 3)
warningText:SetText("")
warningText:Hide()

-- Shown from the first refusal outside a trial until the reload, so the
-- player knows why interact or cancel may have stopped working.
ShowWarning = function()
    if P.warning then return end
    P.warning = WARNING
    statusFrame:SetHeight(((P.status and #P.status > STATUS_WRAP) and 2 * STATUS_LINE - 4 or STATUS_LINE) + 18)
    warningText:SetText(WARNING)
    warningText:Show()
    statusFrame:Show()
    if P.OnStatus then pcall(P.OnStatus) end
end

local stopButton = MakeButton("PocketProbeStopButton", "Stop", 112, 40)
stopButton:SetPoint("TOPLEFT", statusFrame, "BOTTOMLEFT", 0, -2)
stopButton:Hide()

local nextButton = MakeButton("PocketProbeNextButton", "Next (reload)", 280, 72)
nextButton:SetPoint("TOPLEFT", stopButton, "TOPRIGHT", GAP, 0)
nextButton:Hide()

local pass                  -- the pass under way, or nil
local cleanHold = false     -- the clean series has this session: no passes

local function Busy()
    return pass ~= nil or current ~= nil or cleanHold
end
P.Busy = Busy

-- While a guided trial waits, the status line says so, whatever else it says.
local function GuidedNote()
    if not db or type(db.guided) ~= "table" then return nil end
    local ids = {}
    for id in pairs(db.guided) do ids[#ids + 1] = tostring(id) end
    if #ids == 0 then return nil end
    table.sort(ids)
    local parts = {}
    for _, id in ipairs(ids) do
        local g, t = db.guided[id], P.trialById[id]
        local name = (t and (t.short or t.label)) or id
        local stage = type(g) == "table" and g.stage or nil
        if stage == "restart" then
            parts[#parts + 1] = name .. " is waiting for a game restart, or Cancel"
        elseif stage == "putback" then
            parts[#parts + 1] = name .. " could not put back: tap Cancel to retry"
        elseif stage == "prepare" then
            parts[#parts + 1] = name .. " is starting: wait for the big message, or Cancel"
        elseif stage == "waitfight" then
            parts[#parts + 1] = name .. " is waiting for your next fight, or Cancel"
        elseif stage == "infight" then
            parts[#parts + 1] = name .. " is on in this fight: answer after it, or Cancel"
        else
            parts[#parts + 1] = name .. " is waiting: answer or Cancel"
        end
    end
    return tconcat(parts, "; ")
end

local function SetStatus(text)
    local note = GuidedNote()
    if note then text = text .. " — " .. note end
    P.status = text
    -- 0.11.1: the panel's wide line under the rows shows this text until a row or a tab is chosen.
    P.panelLeft = true
    statusText:SetText(text)
    statusFrame:SetHeight(((#text > STATUS_WRAP) and 2 * STATUS_LINE - 4 or STATUS_LINE) + (P.warning and 18 or 0))
    if Busy() then stopButton:Show() else stopButton:Hide() end
    -- Probe 0.11.3: the line under the Probe button shows only while something runs, a guided
    -- trial waits for an answer, or the warning is up. Idle, its text sat over the game's
    -- windows all session (the device, 12-30); the panel's own line still shows it.
    statusFrame:SetShown(Busy() or note ~= nil or P.warning ~= nil)
    if P.OnStatus then pcall(P.OnStatus) end
end
P.SetStatus = SetStatus

local function Covered()
    local n = P.SituationCount()
    return n .. (n == 1 and " situation covered" or " situations covered")
end

---------------------------------------------------------------------------
-- Passes
---------------------------------------------------------------------------

local completed = {}        -- [situation key] = true: a whole automatic pass ran this session
local pendingFull, pendingVendor = false, false
local watchToken = 0        -- changes when a clean trial's watch for after-effects is called off

local TryFull, TryVendor    -- below

-- A performance recording is running (Perf.lua, probe 0.6.0). Trials and a
-- recording never run together: a pass pauses the recording (0.11.1: Run all safe and
-- the panel's Fight tests too), anything else is refused while it is going.
local RECORDING = "Recording: tap Stop first."
local RECORDING_CLEAN = "Clean run: stop the recording first (tap Stop)."
local function Recording()
    return P.Recording ~= nil and P.Recording() == true
end

local function VendorOn()
    return P.vendorOpen == true and db.options.vendor == true
end

local function RiskyOn()
    return db.options.risky == true
end

local function AutoOn()
    return db.options.auto == true
end

local function VendorList(into)
    local list = into or {}
    for _, t in ipairs(P.trials) do
        if t.vendor then list[#list + 1] = t end
    end
    return list
end

-- The run order of an automatic pass (the passes of 0.2.0): the actions that
-- are not risky, then (withVendor) the vendor trials, then the values, and the
-- risky actions last so that whatever they leave behind cannot colour the
-- rest. With the "Risky" switch off they are left out altogether. Trials
-- marked manual (the Errors and Graphics areas) are never in these passes.
-- Probe 0.11.3: the chat box trials and the bag toggle are never in an automatic
-- pass. On the device, with Auto and Risky both On, every login ran them three
-- seconds in; the game then refused its own controller actions in the probe's
-- name until a reload, and the reload ran them again. They run only from a tap
-- (their rows, Check everything).
local SPOILS = { ["chat.open"] = true, ["chat.openframe"] = true, ["chat.focus"] = true, ["chat.close"] = true,
    ["bag.toggle"] = true }
local function SpoilsControls(t) return SPOILS[t.id] == true end

local function StandardList(withVendor)
    local list, risky = {}, {}
    for _, t in ipairs(P.trials) do
        if t.kind == "action" and not t.vendor and not t.manual and not SpoilsControls(t) then
            if t.risky then risky[#risky + 1] = t else list[#list + 1] = t end
        end
    end
    if withVendor then VendorList(list) end
    for _, t in ipairs(P.trials) do
        if t.kind == "value" and not t.event and not t.manual then list[#list + 1] = t end
    end
    if RiskyOn() then
        for _, t in ipairs(risky) do list[#list + 1] = t end
    end
    return list
end

-- "Run all safe": every trial that is not risky, guided or waiting for an
-- event: actions, then (withVendor) the vendor trials, then values and
-- the "info" trials, and last the trials marked last (the two that raise a
-- test error and make the game's error box pop up).
local function SafeList(withVendor)
    local list, last = {}, {}
    for _, t in ipairs(P.trials) do
        if t.kind == "action" and not t.vendor and not t.risky and not t.handheld then
            if t.last then last[#last + 1] = t else list[#list + 1] = t end
        end
    end
    if withVendor then VendorList(list) end
    for _, t in ipairs(P.trials) do
        -- A "may an addon call this" trial (Calls.lua) is never in a pass: a refusal shows the game's box.
        if (t.kind == "value" or t.kind == "info") and not t.event and not t.risky and not t.callTest and not t.handheld then list[#list + 1] = t end
    end
    for _, t in ipairs(last) do list[#list + 1] = t end
    return list
end
P.SafeList = SafeList

-- A situation counts as covered separately with and without the risky trials.
local function DoneKey(key)
    return key .. (RiskyOn() and " +risky" or "")
end

-- "Fight tests": the trials marked fight that are not risky, in file order;
-- then the rest of what Run all safe runs, without the trials marked noFight
-- (known to be refused in a fight), last (they pop the game's error box) or
-- manual, and without the vendor trials; with Risky on, the risky trials
-- marked fight come last.
-- forceRisky (probe 0.10.0, Check everything): the risky fight trials come last whatever the
-- Risky switch says.
local function FightList(forceRisky)
    local list, listed = {}, {}
    local function add(t)
        if not listed[t.id] then
            listed[t.id] = true
            list[#list + 1] = t
        end
    end
    local function passable(t) return t.kind ~= "guided" and not t.event and not t.vendor end
    for _, t in ipairs(P.trials) do
        if t.fight and not t.risky and passable(t) then add(t) end
    end
    for _, t in ipairs(SafeList(false)) do
        if not t.fight and not t.noFight and not t.last and not t.manual then add(t) end
    end
    if forceRisky == true or RiskyOn() then
        for _, t in ipairs(P.trials) do
            if t.fight and t.risky and passable(t) then add(t) end
        end
    end
    return list
end
P.FightList = FightList

-- The fight tests' last words: how many ran, were allowed, were refused.
local function FightSummary(p, words)
    return words .. ": " .. p.run .. " run, " .. p.good .. " allowed or readable, " .. p.refused .. " refused"
end

-- A pass is over, however it ended: its onDone (the floating Fight button's,
-- Perf.lua) is called once.
local function PassOver(p)
    local done = p and p.onDone
    if not done then return end
    p.onDone = nil
    local ok, err = pcall(done, p)
    if not ok then Log("error in the probe: " .. P.Plain(err)) end
end

local function FinishPass(p)
    pass = nil
    if p.full then
        completed[p.doneKey] = true
        local s = db.situations[p.key]
        if type(s) == "table" then s.passes = (type(s.passes) == "number" and s.passes or 0) + 1 end
    end
    Log("pass done: " .. p.key)
    if p.ran then
        Log("fight tests: " .. tconcat(p.ran, ", "), LIST_LOG)
        SetStatus(FightSummary(p, "Fight tests done"))
    else
        SetStatus("pass done — " .. Covered())
    end
    -- Probe 0.10.0: after the pass's own status, so an onDone's words (Check everything) stay.
    PassOver(p)
    if pendingFull then
        pendingFull = false
        TryFull()
    elseif pendingVendor then
        pendingVendor = false
        TryVendor()
    end
end

local NextStep              -- below

local REFUSED = { blocked = true, forbidden = true, error = true }

-- One trial of a pass, then the next after a short wait. A pass that keeps
-- count (the fight tests: p.ran) notes each trial's result as it is stored.
local function Step(p, trial, inPress)
    local before = db.last[trial.id]
    RunTrial(trial, p, inPress, function()
        if p.ran then
            -- A trial that stored a result has a new "last" entry; one not tried has not.
            local now = db.last[trial.id]
            local result = (now ~= before and type(now) == "table") and tostring(now.result) or nil
            p.ran[#p.ran + 1] = trial.id .. " " .. (result or "not tried")
            if result then
                p.run = p.run + 1
                if result == "allowed" or result == "readable" then p.good = p.good + 1 end
                if REFUSED[result] then p.refused = p.refused + 1 end
            end
        end
        After(STEP, function() NextStep(p) end)
    end)
end

NextStep = function(p)
    if pass ~= p then return end
    -- A fight starting or ending mid-pass: the trial just run is kept, the
    -- pass stops and (with Auto on) the new situation gets its own pass.
    -- The fight tests only stop when the fight is over: another change (the
    -- place, the input style) leaves them running, filed under their first key.
    local key, facts = P.Situation(p.trigger)
    local changed = key ~= p.key
    if p.ran then changed = not facts.lockdown end
    if changed then
        pass = nil
        Log("pass stopped: the situation changed")
        if p.ran then
            Log("fight tests stopped, the fight ended: " .. tconcat(p.ran, ", "), LIST_LOG)
            SetStatus(FightSummary(p, "Fight tests stopped, the fight ended"))
        else
            SetStatus("situation changed")
        end
        PassOver(p)
        After(FIGHT_DELAY, TryFull)
        return
    end
    p.pos = p.pos + 1
    local trial = p.list[p.pos]
    if not trial then return FinishPass(p) end
    SetStatus("pass " .. p.pos .. "/" .. #p.list .. " " .. trial.id)
    local inPress = nil
    if p.trigger == "press" then inPress = false end
    Step(p, trial, inPress)
end

-- firstInPress: list[1] runs right now, in the caller's own call stack.
-- note: what a pass that is not a whole one is ("vendor trials only").
-- count: the pass keeps each trial's result for its last line (the fight tests).
-- onDone: called once when the pass is over, however it ends.
local function StartPass(trigger, list, full, firstInPress, note, count, onDone)
    local key, facts = P.Situation(trigger)
    P.EnsureSituation(key, facts)
    local p = { trigger = trigger, key = key, list = list, pos = 0, full = full, doneKey = DoneKey(key), onDone = onDone }
    if count then p.ran, p.run, p.good, p.refused = {}, 0, 0, 0 end
    pass = p
    FlushQuiet()
    Log("pass started: " .. key .. (note and (" (" .. note .. ")") or ""))
    if full and trigger == "auto" and not RiskyOn() then Log("risky trials off") end
    if firstInPress and list[1] then
        p.pos = 1
        SetStatus("pass 1/" .. #list .. " " .. list[1].id)
        Step(p, list[1], true)
    else
        NextStep(p)
    end
end

-- An automatic pass (Auto on only), unless this situation already had one
-- this session.
TryFull = function()
    if not db or cleanHold or not AutoOn() or Recording() then return end
    if pass then
        pendingFull = true
        return
    end
    if completed[DoneKey((P.Situation("auto")))] then return end
    StartPass("auto", StandardList(false), true)
end

-- The vendor trials by themselves, when a vendor window opens (Auto on only).
TryVendor = function()
    if not db or cleanHold or not AutoOn() or Recording() then return end
    if pass then
        pendingVendor = true
        return
    end
    if not VendorOn() then return end
    StartPass("auto", VendorList(), false, false, "vendor trials only")
end

-- Says why nothing can start now, or returns nil. duringRecording: a pass
-- that pauses the recording for itself (Perf.lua).
local function Refusal(duringRecording)
    if not db then return "loading" end
    if Recording() and not duringRecording then return RECORDING end
    if cleanHold then return "the clean run is going: tap Next, or Stop" end
    if current then return "wait: " .. tostring(current.id) .. " is still running" end
    return nil
end

local function TakeOver(why)
    if not pass then return end
    Log("pass stopped: " .. why)
    if pass.full and pass.trigger == "auto" then pendingFull = true end
    local old = pass
    pass = nil
    PassOver(old)
end

-- "Run all safe": a pass straight from the tap. Its first trial runs inside
-- the tap, because whether the game treats an action as coming from a real
-- press is one of the things being measured; the rest follow on timers.
-- 0.11.1: a recording pauses for the pass and goes on after it.
local function RunAllSafe()
    local why = Refusal(true)
    if why then return SetStatus(why) end
    TakeOver("Run all safe takes over")
    local list = SafeList(VendorOn())
    local paused = P.PerfPause and P.PerfPause() or false
    StartPass("press", list, true, true, "run all safe", nil, function()
        if paused and P.PerfResume then P.PerfResume() end
    end)
end

-- "Fight tests": one tap in a fight runs what is worth running there (see
-- FightList), the first trial inside the tap as Run all safe does. Out of a
-- fight it only says so: Run all safe covers the rest.
-- opts (the floating Fight button, Perf.lua): duringRecording = true says the
-- button has paused the recording itself; onDone is called when the pass is
-- over. From the panel (0.11.1) the pause and the going on are done here.
-- Returns true when the pass started.
local function RunFightTests(opts)
    opts = type(opts) == "table" and opts or {}
    local why = Refusal(true)
    if why then
        SetStatus(why)
        return false
    end
    local _, facts = P.Situation("press")
    if not facts.lockdown then
        SetStatus("Fight tests: start a fight first, then tap this.")
        return false
    end
    TakeOver("Fight tests take over")
    local paused = opts.duringRecording ~= true and P.PerfPause and P.PerfPause() or false
    local outer = opts.onDone
    StartPass("press", FightList(), false, true, "fight tests", true, function(p)
        if paused and P.PerfResume then P.PerfResume() end
        if outer then outer(p) end
    end)
    return true
end

---------------------------------------------------------------------------
-- Probe 0.10.0 (spec 2026-12-21-probe-check-everything.md): Check everything. Step 1, out of a
-- fight: Run all safe's list, the risky trials last (whatever the Risky switch says, the chat
-- box ones at the very end) and the trials that pop the error box after them. Step 2, in a
-- fight: the fight list with the risky fight trials. db.check.stage keeps where the steps are
-- (Core.lua).
--
-- 0.11.1: the probe never reloads without a tap. After step 1 the panel's button reads Save and
-- its tap reloads; without that tap the stage is kept all the same and step 2 can run in this
-- session. Step 2 starts with no tap, a moment after the next fight starts (the round Fight
-- button still starts it too); after it the button reads Save results and its tap reloads.
---------------------------------------------------------------------------

local AUTO_FIGHT_DELAY = 1.5    -- seconds after a fight starts before the fight check starts
local unsaved = false           -- step 1 ended in this session and Save has not reloaded yet

local function InFight()
    local _, facts = P.Situation("press")
    return facts.lockdown and true or false
end

local function CheckStage()
    return db and type(db.check) == "table" and db.check.stage or nil
end
P.CheckStage = CheckStage

local function SetStage(stage)
    if not db then return end
    if type(db.check) ~= "table" then db.check = {} end
    db.check.stage = stage
    db.check[(stage or "reset") .. "At"] = (type(time) == "function" and time()) or 0
    Log("check: stage " .. tostring(stage or "reset"))
    if P.UpdateProbeButton then P.UpdateProbeButton() end
    if P.UpdateFightButton then P.UpdateFightButton() end
end

-- The round Fight button shows in a fight while step 1 is done and step 2 is not.
function P.CheckWaitingFight()
    return CheckStage() == "out"
end

-- 0.11.1: step 1 is done and its Save has not been tapped (the panel's button reads Save).
function P.CheckUnsaved()
    return unsaved and CheckStage() == "out"
end

-- One line in the chat window (0.11.1: the fight check says when it starts and ends, because
-- the panel is closed in a fight).
local function Say(text)
    local frame = Find("DEFAULT_CHAT_FRAME")
    if type(frame) ~= "table" then return end
    local ok, add = pcall(function() return frame.AddMessage end)
    if ok and type(add) == "function" then pcall(add, frame, "Pocket Probe: " .. text, 1, 0.82, 0) end
end

local function IsChatTrial(t) return type(t.id) == "string" and t.id:find("^chat%.") ~= nil end

local function CheckOutList()
    local list, last, listed = {}, {}, {}
    for _, t in ipairs(SafeList(false)) do
        listed[t.id] = true
        if t.last then last[#last + 1] = t else list[#list + 1] = t end
    end
    -- Risky trials of the Errors area (err.chain) pop the error box: with the last ones, after the chat.
    local function errorBox(t) return t.area == "Errors" end
    local function passable(t)
        return not listed[t.id] and t.risky and t.kind == "action" and not t.vendor and not t.event
            and not t.callTest and not t.handheld and t.kind ~= "guided"
    end
    for _, t in ipairs(P.trials) do
        if passable(t) and not IsChatTrial(t) and not errorBox(t) then list[#list + 1] = t; listed[t.id] = true end
    end
    for _, t in ipairs(P.trials) do
        if passable(t) and IsChatTrial(t) then list[#list + 1] = t; listed[t.id] = true end
    end
    for _, t in ipairs(P.trials) do
        if passable(t) and errorBox(t) then list[#list + 1] = t; listed[t.id] = true end
    end
    -- Probe 0.10.2: the trials marked last (they raise a test error on purpose and pop the game's
    -- error box) are left out; they still run from their own rows and from Run all safe.
    return list
end
P.CheckOutList = CheckOutList

-- Step 2's list: the fight list with its risky trials, then the chat snapshot and the chat box
-- trials (not marked fight, so the ordinary Fight tests stay as they were), the chat ones last.
local CHECK_FIGHT_EXTRA = { "snap.chat", "chat.type", "chat.open", "chat.focus", "chat.close" }
function P.CheckFightList()
    local list, listed = {}, {}
    -- The chat snapshot first, then the survey (probe 0.11.0): a short fight still gets both.
    for _, id in ipairs({ "snap.chat", "survey.read" }) do
        local first = P.trialById[id]
        if first then list[#list + 1] = first; listed[id] = true end
    end
    for _, t in ipairs(FightList(true)) do
        if not listed[t.id] then
            list[#list + 1] = t
            listed[t.id] = true
        end
    end
    for _, id in ipairs(CHECK_FIGHT_EXTRA) do
        local t = P.trialById[id]
        if t and not listed[id] then list[#list + 1] = t; listed[id] = true end
    end
    return list
end

-- Probe 0.11.0: what is left of Check everything, for the status line. The two taps first,
-- then the situations still waited for (Moments.lua). Two lines at most.
local function CheckWords()
    local stage = CheckStage()
    local waiting = P.MomentsWaiting and P.MomentsWaiting() or nil
    local tail = waiting and (" Waiting for: " .. waiting .. ".") or ""
    if stage == "out" then
        if unsaved then return "Out of a fight: done. Tap Save, then start a fight." .. tail end
        return "Out of a fight: done. Start a fight: the fight check starts by itself." .. tail
    end
    if stage == "fight" then return "Out of a fight: done. In a fight: done, tap Save results." .. tail end
    if stage == "done" then
        if not waiting then return "All done: send PocketProbe.lua." end
        return "Both checks saved: send PocketProbe.lua now, or after: " .. waiting .. "."
    end
    return "Out of a fight: tap Check everything. Then start a fight: the fight check starts by itself."
end
P.CheckWords = CheckWords

-- 0.11.1: the next thing to do, in a few words (28 letters at most, and breaking into two lines
-- of about 13): the panel shows it in the narrow place beside its Check button, and the whole
-- status on the wide line under the rows.
function P.NextAction()
    if not db then return "Loading" end
    if cleanHold then return "Clean run: see below" end
    if pass then return "Running " .. pass.pos .. " of " .. #pass.list end
    if current then return "Running: wait" end
    if next(db.guided) ~= nil then return "A trial waits: see below" end
    local stage = CheckStage()
    if stage == "out" then
        if unsaved then return InFight() and "Save after the fight" or "Tap Save" end
        return InFight() and "Fight check starts soon" or "Start a fight"
    end
    if stage == "fight" then return InFight() and "Save results after fight" or "Tap Save results" end
    if stage == "done" then
        return (P.MomentsWaiting and P.MomentsWaiting()) and "Saved: see what is left" or "All done"
    end
    return InFight() and "Check after the fight" or "Tap Check everything"
end

-- A situation was just recorded (Moments.lua): the status line says what is left now.
function P.CheckStatusNow()
    if not db or Busy() then return end
    SetStatus(CheckWords())
end

-- 0.11.1: the save, from the tap on Save or Save results only (the game refuses a reload that
-- no tap asked for). In a fight it only says to tap again afterwards: nothing waits on a timer.
local function CheckSave()
    local stage = CheckStage()
    if InFight() then
        return SetStatus("In a fight: tap " .. (stage == "fight" and "Save results" or "Save") .. " when it is over.")
    end
    if stage == "fight" then SetStage("done") end
    Log("check: saving (" .. (stage == "fight" and "save results" or "step 1") .. ")")
    Reload()
end

local function CheckEverything()
    -- A recording (Pocket Essentials loaded) pauses for the pass, as for the Fight button.
    local why = Refusal(true)
    if why then return SetStatus(why) end
    if InFight() then return SetStatus("Check everything: out of a fight first.") end
    TakeOver("Check everything takes over")
    -- Probe 0.11.0: from this tap on the situation trials wait for their moment (Moments.lua).
    if P.MomentsArm then P.MomentsArm() end
    local paused = P.PerfPause and P.PerfPause() or false
    local list = CheckOutList()
    StartPass("press", list, true, true, "check everything", nil, function(p)
        if paused and P.PerfResume then P.PerfResume() end
        if type(p) == "table" and p.pos > #p.list then
            -- 0.11.1: no reload from here (a timer): the button reads Save now, and its tap reloads.
            unsaved = true
            SetStage("out")
            SetStatus(CheckWords())
        else
            SetStatus("Step 1 was cut short (a fight started?): tap Check everything again.")
        end
    end)
end

-- Step 2. From the round Fight button (Perf.lua): opts.onDone is that button's.
-- opts.auto (0.11.1): started with no tap, a moment after the fight started. Its first trial then
-- does not count as run inside a press, and the chat window says when it starts and ends.
local function CheckFight(opts)
    opts = type(opts) == "table" and opts or {}
    local why = Refusal(true)
    if why then
        SetStatus(why)
        return false
    end
    if not InFight() then
        SetStatus("The fight check runs in a fight: start one, it starts by itself.")
        return false
    end
    TakeOver("the fight check takes over")
    local auto = opts.auto == true
    local paused = opts.duringRecording ~= true and P.PerfPause and P.PerfPause() or false
    local outer = opts.onDone
    if auto then Say("fight check running, about 20 seconds.") end
    StartPass("press", P.CheckFightList(), false, not auto,
        auto and "check everything: fight, started by itself" or "check everything: fight", true, function(p)
        local cut = type(p) == "table" and p.pos <= #p.list
        local run = type(p) == "table" and p.run or 0
        if paused and P.PerfResume then P.PerfResume() end
        if cut then
            -- The fight ended first: step 2 stays open and starts again in the next fight.
            Log("check: the fight check was cut short after " .. run .. " trials")
            SetStatus("The fight ended before the fight check finished (" .. run .. " run): it runs again in your next fight.")
            if auto then Say("fight check cut short after " .. run .. ": it runs again in your next fight.") end
            if P.UpdateFightButton then P.UpdateFightButton() end
        else
            SetStage("fight")
            SetStatus("Fight check done: " .. run .. " run. Tap Save results after the fight.")
            if auto then Say("fight check done. Tap Save results when the fight is over.") end
        end
        if outer then pcall(outer) end
    end)
    return true
end
P.CheckFight = CheckFight

-- 0.11.1: the fight check starts with no tap. A moment after a fight starts (serial: which
-- fight), when step 1 is done, the fight is still on and nothing else of the probe runs or waits
-- for an answer. Once per fight at most; cut short, it starts again in the next fight.
local fightSerial, autoFight = 0, nil
local function AutoFightCheck(serial)
    if not db or serial ~= fightSerial or autoFight == serial then return end
    if CheckStage() ~= "out" or not InFight() then return end
    local why = (Busy() and "something else is running") or (next(db.guided) ~= nil and "a guided trial waits") or nil
    if why then
        Log("check: the fight check did not start by itself: " .. why)
        return
    end
    autoFight = serial
    Log("check: the fight check starts by itself")
    -- Through the round Fight button's own path (Perf.lua), so the recording pauses for the pass
    -- and the button shows that the pass runs, exactly as after a tap on it.
    if P.FightButtonRun then P.FightButtonRun() else CheckFight({ auto = true }) end
end

-- The card's button (Panel.lua): what it does follows the stage.
local function CheckButton()
    local stage = CheckStage()
    if stage == "fight" or P.CheckUnsaved() then return CheckSave() end
    if stage == "done" then
        SetStage(nil)
        if P.MomentsDisarm then P.MomentsDisarm() end
        return SetStatus("Started over: tap Check everything.")
    end
    CheckEverything()
end
P.CheckEverything, P.CheckSave, P.CheckButton = CheckEverything, CheckSave, CheckButton

-- One trial, straight from its Run button.
local function RunOne(trial)
    if type(trial) ~= "table" then return end
    local why = Refusal()
    if why then return SetStatus(why) end
    if trial.kind == "guided" then return SetStatus("a guided trial: use Start, then its two answers") end
    if trial.event then return SetStatus(trial.id .. " is recorded when its event arrives") end
    if trial.risky and not RiskyOn() then return SetStatus("risky trials are off: switch Risky on first") end
    if trial.vendor then
        if not db.options.vendor then return SetStatus("vendor trials are off: switch Vendor on first") end
        if not P.vendorOpen then return SetStatus("open a vendor first") end
    end
    TakeOver("a single trial takes over")
    local key, facts = P.Situation("press")
    P.EnsureSituation(key, facts)
    FlushQuiet()
    SetStatus("running " .. trial.id)
    RunTrial(trial, { trigger = "press", key = key }, true, function(reason)
        if reason then
            SetStatus(trial.id .. ": not tried, " .. reason)
        else
            SetStatus(trial.id .. " done")
        end
    end)
end

-- Probe 0.12.0, the button "New in 0.12.0" (and /probe new): the handheld questions in a
-- line, one after the other, each taking its own time. Not the key (it waits for a press:
-- its own button) and not the invite (it asks a real person: its own button); the risky
-- ones only with Risky on. Nothing here is in a pass: this is the only way they run as a set.
local HANDHELD_OWN = { ["team-key-bind"] = true }
local function RunNew()
    local why = Refusal()
    if why then return SetStatus(why) end
    if InFight() then return SetStatus("New in 0.12.0: out of a fight first.") end
    TakeOver("the handheld questions take over")
    local list = {}
    for _, id in ipairs(P.handheldIds or {}) do
        local t = P.trialById[id]
        if t and not t.own and not HANDHELD_OWN[id] and (not t.risky or RiskyOn()) then list[#list + 1] = t end
    end
    local key, facts = P.Situation("press")
    P.EnsureSituation(key, facts)
    FlushQuiet()
    local i = 0
    local function Next()
        i = i + 1
        local t = list[i]
        if not t then return SetStatus("New in 0.12.0 done: " .. #list .. " asked" .. (RiskyOn() and "" or " (Risky is off: two left out)")) end
        if InFight() then
            Log("New in 0.12.0 stopped: a fight started after " .. (i - 1) .. " of " .. #list)
            return SetStatus("New in 0.12.0 stopped: a fight started after " .. (i - 1) .. " of " .. #list .. ". Run it again out of a fight.")
        end
        SetStatus("running " .. t.id .. " (" .. i .. " of " .. #list .. ")")
        RunTrial(t, { trigger = "press", key = key }, true, function() After(STEP, Next) end)
    end
    Next()
end

local CancelAllGuided       -- below, with the guided trials
local PutBack               -- below, with the guided trials

local function Stop()
    local old = pass
    pass = nil
    PassOver(old)
    pendingFull, pendingVendor = false, false
    CancelAllGuided("stopped")
    if db and db.clean.running then
        db.clean.running = false
        Log("clean trials stopped")
    end
    cleanHold = false
    watchToken = watchToken + 1
    P.cleanWaiting = nil
    nextButton:Hide()
    Log("stopped")
    SetStatus("stopped — " .. Covered())
end

---------------------------------------------------------------------------
-- Clean trials: one per reload, each the first thing the probe does
---------------------------------------------------------------------------

local cleanRan = false      -- this session's clean trial has been started
local WATCH = 8             -- seconds after a clean trial in which after-effects are watched for

local function CleanDone(i, n)
    db.clean.index = i
    P.cleanWaiting = nil
    if i >= n then
        db.clean.running = false
        cleanHold = false
        nextButton:Hide()
        Log("clean trials done")
        SetStatus("clean trials done")
    else
        SetStatus("clean trial " .. i .. " of " .. n .. ": tap Next")
        nextButton:Show()
    end
end

local function RunCleanTrial(trial, i, n)
    P.cleanWaiting = nil
    nextButton:Hide()
    local key, facts = P.Situation("clean")
    local s = P.EnsureSituation(key, facts)
    SetStatus("clean trial " .. i .. " of " .. n .. ": " .. trial.id)
    Log("clean trial " .. i .. " of " .. n .. ": " .. trial.id .. " in " .. key)
    RunTrial(trial, { trigger = "clean", key = key }, nil, function()
        s.passes = (type(s.passes) == "number" and s.passes or 0) + 1
        db.clean.index = i
        -- Nothing else runs now: a refusal in the next seconds can only come
        -- from this one trial. Next is offered when the watch is over.
        watchToken = watchToken + 1
        local token = watchToken
        local function Watch(left)
            if token ~= watchToken or not cleanHold then return end
            if left <= 0 then return CleanDone(i, n) end
            SetStatus("clean trial " .. i .. " of " .. n .. ": watching for after-effects… " .. left)
            if not After(1, function() Watch(left - 1) end) then CleanDone(i, n) end
        end
        Watch(WATCH)
    end)
end

local function StartClean()
    if cleanRan or not db or not db.clean.running then return end
    cleanRan = true
    local n = #P.cleanList
    local i = db.clean.index + 1
    local trial = P.cleanList[i]
    if not trial then return CleanDone(n, n) end
    if trial.vendor then
        if not db.options.vendor then
            Log(trial.id .. ": not tried, vendor trials are switched off")
            return CleanDone(i, n)
        end
        if not P.vendorOpen then
            P.cleanWaiting = { trial = trial, i = i, n = n }
            SetStatus("clean trial " .. i .. " of " .. n .. ": open a vendor (Next skips it)")
            nextButton:Show()
            return
        end
    end
    RunCleanTrial(trial, i, n)
end

local function BeginClean()
    if not db then return end
    if Recording() then return SetStatus(RECORDING_CLEAN) end
    local old = pass
    pass = nil
    PassOver(old)
    pendingFull, pendingVendor = false, false
    db.clean.index = 0
    db.clean.running = true
    cleanHold = true
    Log("clean trials started")
    SetStatus("clean trials: reloading")
    Reload()
end

---------------------------------------------------------------------------
-- Guided trials. Start saves the old values of the trial's settings in the
-- saved table, sets the new ones and shows the steps. The answer is stored
-- like any result, and only then are the old values put back. The saved
-- table keeps all of it, so a full restart (or a reload) loses nothing.
--
--   db.guided[id] = { stage = "prepare" | "restart" | "ask" | "putback",
--                     old = { [name] = value | false }, started = "<date time>",
--                     notes = "<what was set>" }
-- stage "prepare": a trial with screenshots is going through its timed steps
-- (below); nothing is asked yet. "restart": waiting for a full restart (PLAYER_ENTERING_WORLD with
-- isInitialLogin true); a reload is not enough. "ask": the two answer
-- buttons show. "putback": answered, but some old values could not be
-- written back; old then holds only those, and Cancel tries again.
-- old[name] = false: the setting is not on this client.
--
-- Nothing is left changed for good: Cancel, Stop and /probe stop put the old
-- values back, and so does logging out for a trial that needs no restart.
--
-- A trial with shots = true (probe 0.5.0) starts in timed steps, so the two
-- screenshots show the screen before and after its change: the panel closes;
-- half a second later screenshot 1; half a second later the change (the
-- trial's ready() is asked again first: a fight that has started since means
-- nothing is changed); half a second later screenshot 2; then the question.
-- A trial with a big text has its question shown in big letters (Panel.lua)
-- from then until it is answered or called off.
--
-- A trial with fightNext = true (probe 0.7.0) waits for the next fight:
-- Start shows its startBig message for 4 seconds and the entry waits (stage
-- "waitfight"). When a fight starts its change is made (apply; a refusal is
-- the result at once, as for any trial) and the entry is "infight"; when the
-- fight ends the trial reads what it wants (atFightEnd), the old value goes
-- back, and only then is the question asked. onFight(true / false) is told
-- when the fight it watches starts and ends. A reload calls it off.
---------------------------------------------------------------------------

local START_BIG = 4         -- seconds a fightNext trial's first message stays up

local bigFor                -- the id of the trial whose big message is showing

local function ShowBig(id, text)
    bigFor = id
    if P.ShowBig then P.ShowBig(text) end
end

local function HideBig(id)
    if bigFor ~= id then return end
    bigFor = nil
    if P.HideBig then P.HideBig() end
end

-- One screenshot, if this client has the function. Counted on the trial's entry.
local function Shot(g)
    local shot = Find("Screenshot")
    if type(shot) ~= "function" then return end
    g.shotsTried = true
    if pcall(shot) then g.shots = (g.shots or 0) + 1 end
end

local function ShotsNote(g)
    local note
    if (g.shots or 0) > 0 then
        note = "screenshots: " .. g.shots
    elseif g.shotsTried then
        note = "screenshots: none (the call failed)"
    else
        note = "screenshots: none (not on this client)"
    end
    g.shots, g.shotsTried = nil, nil
    return note
end

local function SettingNow(name)
    local get = Find("C_CVar.GetCVar")
    if type(get) ~= "function" then return nil end
    local ok, v = pcall(get, name)
    return ok and Str(v) or nil
end

local function WriteSetting(name, value)
    local set = Find("C_CVar.SetCVar")
    if type(set) ~= "function" then return false end
    local ok, done = pcall(set, name, value)
    return ok and not IsSecret(done) and done and true or false
end

-- Runs fn() (a guided trial's apply or restore) the way a trial runs, so a
-- block or an error in it is pinned on that trial and not counted as an
-- after-effect. Returns its two answers, the strongest sign seen, and all signs.
local function Watched(id, fn)
    EnsureHook()
    local cur = { signals = {}, undoSignals = {}, phase = "run", id = id }
    local before = current
    current = cur
    local ok, a, b = xpcall(fn, OnError)
    current = before
    local sig
    for _, s in ipairs(cur.signals) do
        if s.kind == "forbidden" then sig = s break end
        if s.kind == "blocked" and (not sig or sig.kind == "error") then sig = s
        elseif not sig then sig = s end
    end
    if not ok then a, b = nil, nil end
    return a, b, sig, cur.signals
end

-- A trial that changes a frame (apply / restore in Trials.lua) does it here.
-- True when it went through. Otherwise there is nothing to ask about: the
-- result is stored now, anything changed goes back, and false is returned.
local function ApplyGuided(trial, g, notes, inPress)
    if not trial.apply then return true end
    g.applied = true
    local done, note, sig, all = Watched(trial.id, trial.apply)
    if note then notes[#notes + 1] = P.Plain(note, 1000) end
    if not sig and done == true then return true end
    if trial.shots then notes[#notes + 1] = ShotsNote(g) end
    g.notes = tconcat(notes, ", ")
    local failed = PutBack(trial.id, g)
    local result = sig and ((sig.kind == "error") and "error" or sig.kind)
        or ((done == "missing") and "missing" or "no effect")
    if sig and sig.message then notes[#notes + 1] = sig.message end
    if #all > 1 then notes[#notes + 1] = #all .. " signs" end
    if #failed > 0 then notes[#notes + 1] = "could not put back " .. tconcat(failed, ", ") end
    local key, facts = P.Situation("press")
    P.EnsureSituation(key, facts)
    P.Record(trial.id, key, result, {
        func = sig and sig.func, stack = sig and sig.stack, inPress = inPress,
        message = P.Plain(tconcat(notes, "; "), P.MESSAGE_MAX),
    })
    SetStatus(trial.id .. ": " .. result .. (#failed > 0 and ("; could not put back " .. tconcat(failed, ", ")) or ""))
    return false
end

-- The question: from here the trial waits for its answer (or for a restart).
-- word: what the status line and the log say ("started" unless given).
local function AskGuided(trial, g, notes, word)
    word = word or "started"
    g.notes = tconcat(notes, ", ")
    g.stage = trial.restart and "restart" or "ask"
    Log(trial.id .. ": " .. word .. "; " .. g.notes, P.MESSAGE_MAX)
    -- The panel holds the d-pad and A while open: closed so a press reaches the game.
    if trial.closePanel and P.HidePanel then P.HidePanel() end
    if g.stage == "ask" and trial.big then
        -- The big message says what to do; the status line stays short.
        ShowBig(trial.id, trial.big)
        return SetStatus(trial.id .. ": " .. word)
    end
    SetStatus(trial.id .. ": " .. (g.stage == "restart" and (trial.steps or "restart the game") or (trial.ask or "answer")))
end

-- The timed steps of a trial with screenshots (see the top of this section).
-- Cancel, Stop or a logout in between take the entry away, and the steps stop.
local function StartInSteps(trial, g, notes)
    local id = trial.id
    local function alive() return db.guided[id] == g and g.stage == "prepare" end
    if trial.closePanel and P.HidePanel then P.HidePanel() end
    SetStatus(id .. ": starting")
    local function ask()
        if not alive() then return end
        notes[#notes + 1] = ShotsNote(g)
        AskGuided(trial, g, notes)
    end
    local function change()
        if not alive() then return end
        if trial.ready then
            local ok, ready, reason = pcall(trial.ready)
            if not ok or not ready then
                local why = tostring(ok and (reason or "not now") or P.Plain(ready))
                PutBack(id, g)
                Log(id .. ": not tried, " .. why)
                return SetStatus(id .. ": not tried, " .. why)
            end
        end
        if not ApplyGuided(trial, g, notes, false) then return end
        local function second()
            if not alive() then return end
            Shot(g)
            ask()
        end
        if not After(SHOT_GAP, second) then ask() end
    end
    local function first()
        if not alive() then return end
        Shot(g)
        if not After(SHOT_GAP, change) then change() end
    end
    if not After(SHOT_GAP, first) then change() end
end

-- The name of another guided trial that is waiting and has a big message, or
-- nil. One whose answer is in (it only has something left to put back) no
-- longer shows its message.
local function BigWaiting(exceptId)
    local names = {}
    for id, g in pairs(db.guided) do
        local t = type(id) == "string" and P.trialById[id] or nil
        if id ~= exceptId and t and t.big and type(g) == "table" and g.stage ~= "putback" then
            names[#names + 1] = t.short or t.label or id
        end
    end
    table.sort(names)
    return names[1]
end

local function StartGuided(trial)
    if type(trial) ~= "table" or trial.kind ~= "guided" then return end
    local why = Refusal()
    if why then return SetStatus(why) end
    if db.guided[trial.id] then return SetStatus(trial.id .. " is already waiting for an answer") end
    -- There is one big message: two trials cannot both show their question in it.
    if trial.big then
        local other = BigWaiting(trial.id)
        if other then return SetStatus(other .. " is waiting: answer or Cancel it first") end
    end
    if trial.risky and not RiskyOn() then return SetStatus("risky trials are off: switch Risky on first") end
    local missing = MissingNeed(trial)
    if missing then
        P.Record(trial.id, (P.Situation("press")), "missing", { message = missing .. " is not on this client" })
        return SetStatus(trial.id .. ": " .. missing .. " is not on this client")
    end
    if trial.ready then
        local ok, ready, reason = pcall(trial.ready)
        if not ok or not ready then
            return SetStatus(trial.id .. ": not started, " .. tostring(ok and (reason or "not now") or P.Plain(ready)))
        end
    end
    -- What to set: the trial's own settings, plus each "ifZero" setting that is 0 now.
    local settings = {}
    for _, pair in ipairs(trial.settings or {}) do settings[#settings + 1] = pair end
    for _, name in ipairs(trial.ifZero or {}) do
        if SettingNow(name) == "0" then settings[#settings + 1] = { name, "1" } end
    end
    local old, notes = {}, {}
    for _, pair in ipairs(settings) do
        local value = SettingNow(pair[1])
        old[pair[1]] = value == nil and false or value
    end
    -- Saved before anything is changed, so a crash still leaves the old values to put back.
    local stage = trial.restart and "restart" or "ask"
    if trial.shots then stage = "prepare" elseif trial.fightNext then stage = "waitfight" end
    local g = { stage = stage, old = old, started = P.Stamp("%Y-%m-%d %H:%M:%S") }
    db.guided[trial.id] = g
    for _, pair in ipairs(settings) do
        local name, value = pair[1], pair[2]
        if old[name] == false then
            notes[#notes + 1] = name .. " not on this client"
        else
            local written = WriteSetting(name, value)
            notes[#notes + 1] = name .. " " .. tostring(old[name]) .. " -> " .. value .. (written and "" or " (refused)")
        end
    end
    -- Settings only noted, so the answer can be read against them.
    for _, name in ipairs(trial.watch or {}) do
        if old[name] == nil then notes[#notes + 1] = name .. " " .. tostring(SettingNow(name) or "not on this client") end
    end
    if trial.shots then return StartInSteps(trial, g, notes) end
    if trial.fightNext then
        -- Nothing is changed now: the trial waits for the next fight.
        if trial.prepare then
            local ok, note = pcall(trial.prepare)
            if ok and type(note) == "string" then notes[#notes + 1] = note end
        end
        g.notes = tconcat(notes, ", ")
        if trial.closePanel and P.HidePanel then P.HidePanel() end
        local id = trial.id
        if trial.startBig then
            ShowBig(id, trial.startBig)
            After(START_BIG, function()
                if db.guided[id] == g and g.stage == "waitfight" then HideBig(id) end
            end)
        end
        Log(id .. ": started; waiting for the next fight")
        return SetStatus(id .. ": started")
    end
    if not ApplyGuided(trial, g, notes, true) then return end
    AskGuided(trial, g, notes)
end

-- Puts back what a trial's apply changed (its restore). True when nothing
-- is left to put back; otherwise g.held says what is.
local function RestoreFrame(id, g, t)
    if not (g.applied and t and t.restore) then return true end
    local done, why, sig = Watched(id, t.restore)
    if done == true and not sig then
        g.applied, g.held = nil, nil
        if why then
            g.restoreNote = P.Plain(why, 120)
            Log(tostring(id) .. ": " .. g.restoreNote)
        end
        return true
    end
    why = sig and Describe(sig) or why
    g.held = tostring(t.hold or "a frame") .. (why and (" (" .. P.Plain(why, 120) .. ")") or "")
    return false
end

-- Writes the old values back. Keeps the entry, holding only the settings that
-- failed, when any did; returns their names.
PutBack = function(id, g)
    -- The question is over, however this ends.
    HideBig(id)
    local t = P.trialById[id]
    if g.stage == "infight" and t and t.onFight then pcall(t.onFight, false) end
    local failed = P.PutBackSettings(g.old)
    local keep = {}
    for _, name in ipairs(failed) do keep[name] = g.old[name] end
    if not RestoreFrame(id, g, t) then failed[#failed + 1] = g.held end
    if #failed == 0 then
        db.guided[id] = nil
    else
        g.old, g.stage = keep, "putback"
        Log(tostring(id) .. ": could not put back " .. tconcat(failed, ", "))
    end
    return failed
end

-- After a fight: a guided trial whose frame could not go back in it tries again.
local function RetryHeld()
    if not db then return end
    local ids = {}
    for id, g in pairs(db.guided) do
        if type(g) == "table" and g.stage == "putback" and g.applied then ids[#ids + 1] = id end
    end
    for _, id in ipairs(ids) do
        local failed = PutBack(id, db.guided[id])
        if #failed == 0 then
            Log(tostring(id) .. ": put back after the fight")
            SetStatus(tostring(id) .. ": put back after the fight")
        end
    end
end

-- The ids of the guided trials at this stage, sorted (the table may change
-- while they are worked through).
local function AtStage(stage)
    local ids = {}
    if not db then return ids end
    for id, g in pairs(db.guided) do
        if type(g) == "table" and g.stage == stage then ids[#ids + 1] = id end
    end
    table.sort(ids)
    return ids
end

-- PLAYER_REGEN_DISABLED: a trial waiting for a fight makes its change now.
local function GuidedFightStart()
    for _, id in ipairs(AtStage("waitfight")) do
        local g, t = db.guided[id], P.trialById[id]
        if t and type(g) == "table" then
            HideBig(id)
            local notes = {}
            if type(g.notes) == "string" and g.notes ~= "" then notes[1] = g.notes end
            -- A refusal is stored now and anything changed goes back (ApplyGuided).
            if ApplyGuided(t, g, notes, false) then
                g.stage = "infight"
                g.notes = tconcat(notes, ", ")
                if t.onFight then pcall(t.onFight, true) end
                Log(id .. ": the fight started; " .. g.notes, P.MESSAGE_MAX)
                SetStatus(id .. ": the fight is on")
            end
        end
    end
end

-- PLAYER_REGEN_ENABLED: what the trial reads at the end, the old value back,
-- then the question.
local function GuidedFightEnd()
    for _, id in ipairs(AtStage("infight")) do
        local g, t = db.guided[id], P.trialById[id]
        if t and type(g) == "table" then
            if t.onFight then pcall(t.onFight, false) end
            local notes = {}
            if type(g.notes) == "string" and g.notes ~= "" then notes[1] = g.notes end
            if t.atFightEnd then
                local ok, note = pcall(t.atFightEnd)
                if ok and type(note) == "string" then notes[#notes + 1] = note end
            end
            if not RestoreFrame(id, g, t) then notes[#notes + 1] = "not put back at the end of the fight: " .. tostring(g.held) end
            AskGuided(t, g, notes, "the fight is over")
        end
    end
end

local function CancelGuided(trial)
    if type(trial) ~= "table" then return end
    local g = db and db.guided[trial.id]
    if type(g) ~= "table" then return end
    local failed = PutBack(trial.id, g)
    if #failed == 0 then
        Log(trial.id .. ": cancelled; old values put back")
        SetStatus(trial.id .. ": cancelled, old values put back")
    else
        SetStatus(trial.id .. ": could not put back " .. tconcat(failed, ", ") .. ": tap Cancel to retry")
    end
end

-- Stop, /probe stop: every waiting guided trial is called off.
CancelAllGuided = function(why)
    if not db then return end
    local ids = {}
    for id in pairs(db.guided) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        local g = db.guided[id]
        if type(g) == "table" then
            local failed = PutBack(id, g)
            Log(tostring(id) .. ": cancelled (" .. why .. ")" .. (#failed > 0 and "; some settings could not be put back" or ""))
        else
            db.guided[id] = nil
        end
    end
end

local function AnswerGuided(trial, index)
    if type(trial) ~= "table" or trial.kind ~= "guided" then return end
    local g = db and db.guided[trial.id]
    if type(g) ~= "table" or g.stage ~= "ask" then return end
    local answer = trial.answers and trial.answers[index]
    if type(answer) ~= "string" then return end
    local notes, started = g.notes, g.started
    -- What the trial reads at the answer, before anything is put back.
    if trial.atAnswer then
        local ok, note = pcall(trial.atAnswer)
        if ok and type(note) == "string" then notes = tostring(notes) .. ", " .. note end
    end
    local failed = PutBack(trial.id, g)
    if g.restoreNote then notes = tostring(notes) .. ", " .. g.restoreNote end
    local key, facts = P.Situation("press")
    P.EnsureSituation(key, facts)
    P.Record(trial.id, key, answer:lower(), {
        message = P.Plain("set: " .. tostring(notes) .. "; started " .. tostring(started) .. "; "
            .. (#failed > 0 and ("could not put back " .. tconcat(failed, ", ")) or "old values put back"), P.MESSAGE_MAX),
    })
    if #failed > 0 then
        SetStatus(trial.id .. ": answered; could not put back " .. tconcat(failed, ", ") .. ": tap Cancel to retry")
    else
        SetStatus(trial.id .. ": answered, old values put back")
    end
end

-- After a full restart, guided trials waiting for one ask their question.
local function GuidedAfterLogin(isInitialLogin)
    if IsSecret(isInitialLogin) or isInitialLogin ~= true then return end
    local asked = false
    for id, g in pairs(db.guided) do
        if type(g) == "table" and g.stage == "restart" then
            g.stage = "ask"
            asked = true
            Log(tostring(id) .. ": the game was restarted; waiting for the answer")
        end
    end
    if asked then SetStatus("the game was restarted: tap Probe and answer") end
end

-- Logging out (or a reload): a guided trial that needs no restart puts its
-- settings back, so none stays changed if the player never answers.
local function GuidedAtLogout()
    if not db then return end
    local ids = {}
    for id in pairs(db.guided) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        local g, t = db.guided[id], P.trialById[id]
        if type(g) == "table" and not (t and t.restart) then
            if #PutBack(id, g) == 0 then Log(tostring(id) .. ": put back at logout") end
        end
    end
end

---------------------------------------------------------------------------
-- Switches
---------------------------------------------------------------------------

local OPTION_WORDS = { risky = "risky trials", vendor = "vendor trials", auto = "automatic passes" }

local function ToggleOption(name)
    if not db or not OPTION_WORDS[name] then return end
    db.options[name] = not db.options[name]
    Log(OPTION_WORDS[name] .. " switched " .. (db.options[name] and "on" or "off"))
    if name == "auto" then
        if db.options.auto then
            After(FIGHT_DELAY, TryFull)
        else
            pendingFull, pendingVendor = false, false
            if pass and pass.trigger == "auto" then
                pass = nil
                Log("pass stopped: automatic passes switched off")
            end
        end
    end
    SetStatus("idle — " .. Covered())
end

---------------------------------------------------------------------------
-- Button scripts and the slash command
---------------------------------------------------------------------------

local function TogglePanel()
    if P.TogglePanel then P.TogglePanel() end
end

-- Probe 0.10.0: while the fight check waits to be saved, the Probe button is Save results.
function P.UpdateProbeButton()
    local saving = CheckStage() == "fight"
    probeButton.label:SetText(saving and "Save results" or "Probe")
    if saving then
        probeButton:SetSize(180, 48)
        probeButton.label:SetTextColor(1, 0.7, 0.1)
    else
        probeButton:SetSize(120, 48)
        probeButton.label:SetTextColor(1, 0.82, 0)
    end
end

probeButton:SetScript("OnClick", Guard(function()
    if CheckStage() == "fight" then return CheckSave() end
    TogglePanel()
end))
stopButton:SetScript("OnClick", Guard(Stop))
nextButton:SetScript("OnClick", Guard(function()
    -- A trial still waiting for a vendor window is skipped.
    local waiting = P.cleanWaiting
    if db and waiting then db.clean.index = waiting.i end
    Reload()
end))

SLASH_POCKETPROBE1 = "/probe"
if type(SlashCmdList) == "table" then
    SlashCmdList["POCKETPROBE"] = Guard(function(msg)
        local word = (Str(msg) or ""):lower():match("^%s*(%S*)")
        if word == "save" then
            Reload()
        elseif word == "clean" then
            BeginClean()
        elseif word == "stop" then
            Stop()
        elseif word == "run" then
            RunAllSafe()
        elseif word == "new" then
            RunNew()
        elseif word == "key" then
            -- /probe key PADLSHOULDER: the key the teammate trial binds (kept in memory only).
            local name = (Str(msg) or ""):match("^%s*%S+%s+(%S+)")
            if name then P.teamKey = name:upper() end
            SetStatus("the teammate key is " .. tostring(P.teamKey))
        elseif word == "invite" then
            -- /probe invite Name: invites that typed name in one step (nothing is remembered).
            -- Bare /probe invite: the same two steps as the Invite button.
            local name = (Str(msg) or ""):match("^%s*%S+%s+(%S+)")
            if name then
                P.inviteName, P.inviteTyped = name, true
                if P.trialById["invite-named"] then RunOne(P.trialById["invite-named"]) end
                P.inviteName, P.inviteTyped = nil, false
            else
                P.InviteTap()
            end
        else
            TogglePanel()
        end
    end)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local whisperSeen = {}      -- [situation key] = true: one whisper per situation per session

local function OnWhisper(...)
    if not db then return end
    local key, facts = P.Situation("auto")
    if whisperSeen[key] then return end
    whisperSeen[key] = true
    P.EnsureSituation(key, facts)
    local class, message = P.ClassesOf(...)
    P.Record("val.whisper", key, class, { message = message })
end

local handlers = {}

function handlers.ADDON_LOADED(name)
    if db or Str(name) ~= P.name then return end
    db = P.InitDB()
    -- Probe 0.11.0: the situations still waited for listen again after a reload (Moments.lua).
    if P.MomentsLoad then P.MomentsLoad() end
    P.UpdateProbeButton()
    cleanHold = db.clean.running
    if cleanHold then
        SetStatus("clean trials: the next one runs in a moment")
    else
        SetStatus(CheckWords())
    end
end

function handlers.PLAYER_ENTERING_WORLD(isInitialLogin)
    if not db then return end
    GuidedAfterLogin(isInitialLogin)
    if cleanHold then
        if not cleanRan then After(LOGIN_DELAY, StartClean) end
    else
        After(LOGIN_DELAY, TryFull)
        -- 0.11.1: a reload in a fight (no PLAYER_REGEN_DISABLED comes for it): the fight check
        -- starts in that fight too.
        local serial = fightSerial
        if CheckStage() == "out" then After(LOGIN_DELAY, function() AutoFightCheck(serial) end) end
    end
    if P.OnStatus then pcall(P.OnStatus) end
end

function handlers.PLAYER_REGEN_DISABLED()
    GuidedFightStart()
    -- 0.11.1: the fight check of Check everything starts with no tap.
    fightSerial = fightSerial + 1
    local serial = fightSerial
    if CheckStage() == "out" then After(AUTO_FIGHT_DELAY, function() AutoFightCheck(serial) end) end
    After(FIGHT_DELAY, TryFull)
    if P.OnCombat then P.OnCombat(true) end
    if P.FightButtonCombat then P.FightButtonCombat(true) end
end
function handlers.PLAYER_REGEN_ENABLED()
    GuidedFightEnd()
    After(FIGHT_DELAY, TryFull)
    After(FIGHT_DELAY, RetryHeld)
    if P.OnCombat then P.OnCombat(false) end
    if P.FightButtonCombat then P.FightButtonCombat(false) end
end
function handlers.ADDON_RESTRICTION_STATE_CHANGED() After(FIGHT_DELAY, TryFull) end

function handlers.MERCHANT_SHOW()
    P.vendorOpen = true
    if P.cleanWaiting then
        After(VENDOR_DELAY, function()
            local waiting = P.cleanWaiting
            if waiting and P.vendorOpen then RunCleanTrial(waiting.trial, waiting.i, waiting.n) end
        end)
    else
        After(VENDOR_DELAY, TryVendor)
    end
    if P.OnStatus then pcall(P.OnStatus) end
end

function handlers.MERCHANT_CLOSED()
    P.vendorOpen = false
    if P.OnStatus then pcall(P.OnStatus) end
end

function handlers.ADDON_ACTION_BLOCKED(addon, func) OnActionEvent("ADDON_ACTION_BLOCKED", addon, func) end
function handlers.ADDON_ACTION_FORBIDDEN(addon, func) OnActionEvent("ADDON_ACTION_FORBIDDEN", addon, func) end
function handlers.LUA_WARNING() if P.CountWarning then P.CountWarning() end end
handlers.CHAT_MSG_WHISPER = OnWhisper

-- The game writes the saved file after this: nothing may stay changed.
function handlers.PLAYER_LOGOUT()
    UndoCurrent("logging out")
    GuidedAtLogout()
end

local eventFrame = CreateFrame("Frame", nil, UIParent)
for event in pairs(handlers) do
    -- A client without the event raises an error on registering it.
    if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
        Log("event not on this client: " .. event)
    end
end
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if not handler then return end
    local ok, err = pcall(handler, ...)
    if not ok then pcall(Log, "error in the probe (" .. tostring(event) .. "): " .. P.Plain(err)) end
end)

EnsureHook()

-- For the panel and the offline tests.
P.RunAllSafe, P.RunOne, P.Stop, P.BeginClean, P.Reload = RunAllSafe, RunOne, Stop, BeginClean, Reload
P.RunNew = RunNew

-- The Invite button (probe 0.12.0): the first tap only says who would be invited; a second tap
-- within five seconds sends it. No second tap, nothing is sent. Nobody online: it says so.
local INVITE_CONFIRM = 5
local inviteAsk = nil        -- { name =, at = } after the first tap; the name is never saved
function P.InviteTap()
    local why = Refusal()
    if why then return SetStatus(why) end
    local clock = Find("GetTime")
    local now = type(clock) == "function" and P.Num(clock()) or 0
    if inviteAsk and now - inviteAsk.at <= INVITE_CONFIRM then
        -- Exactly the name that was shown; the trial checks that friend is still online.
        local shown = inviteAsk.name
        inviteAsk = nil
        P.inviteName, P.inviteTyped = shown, false
        RunOne(P.trialById["invite-named"])
        P.inviteName, P.inviteTyped = nil, false
        local last = db and db.last["invite-named"]
        if type(last) == "table" and last.result == "no effect" then
            SetStatus(shown .. " is no longer online: nobody was invited.")
        end
        return
    end
    local name = P.InviteTarget and P.InviteTarget() or nil
    if not name then
        inviteAsk = nil
        return SetStatus("No friend is online: nobody was invited.")
    end
    inviteAsk = { name = name, at = now }
    SetStatus("Invite " .. name .. "? Tap Invite again within " .. INVITE_CONFIRM .. " seconds.")
end
P.ToggleOption, P.StartGuided, P.AnswerGuided = ToggleOption, StartGuided, AnswerGuided
P.CancelGuided = CancelGuided
P.RunFightTests = RunFightTests
P.Watched = Watched          -- for the watchers (Watch.lua): a block in their call is pinned on them

-- For Clear saved results (Watch.lua): the situations counted as covered by
-- an automatic pass this session are forgotten with the results.
function P.ResetCovered()
    for key in pairs(completed) do completed[key] = nil end
end

-- For the recorder (Perf.lua): the name of a guided trial that is waiting, or nil.
function P.GuidedWaiting()
    if not db then return nil end
    local names = {}
    for id in pairs(db.guided) do
        local t = P.trialById[id]
        names[#names + 1] = tostring((t and (t.short or t.label)) or id)
    end
    table.sort(names)
    return names[1]
end
