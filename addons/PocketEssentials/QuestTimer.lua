local ADDON_NAME, PE = ...

-- The quest list switch and our quest timer (0.25.0, row b25Quests; spec
-- docs/superpowers/specs/2026-12-03-0.25.0-layout.md, item 5): while the row is On, the game's
-- quest list (ObjectiveTrackerFrame) is out of sight, which frees its top right corner for another
-- guide. The game hangs its quest timer inside that list, so while the list is hidden a small box
-- of ours, "Quest timer 12:34", stands at the list's old top right, only while a timed quest runs.
--
-- 0.30.8 (spec docs/superpowers/specs/2026-12-26-0.30.8-holiday-feedback.md, section 1): one rule,
-- in a fight or out of it. While the row is On and our layout is placed, the list is "veiled":
-- see-through (alpha 0) and shrunk to almost nothing (scale SHRUNK, its anchors moved to match),
-- so it shows nothing and has no room to take a tap. The veil is set at the start and again at
-- each Show of the game's, at once, in a fight too (see "The veil" below). Out of a fight the list
-- is also hidden, as before; in a fight that Hide waits for the fight's end. Edit Mode open: the list is solid in its own size, and
-- veiled again once Edit Mode closes. Row Off, layout put back or addon paused: solid in its own
-- size at once, and shown again out of a fight.
--
--   PE.QuestTimer.Start()  called by ControllerLayout.lua once its pieces are placed (PlaceScreen):
--                          with the row On the list is veiled and hidden, and the timer follows the game.
--   PE.QuestTimer.Stop()   called by ControllerLayout.lua when its pieces go back (RestoreScreen):
--                          every event dropped, our timer hidden, the list solid and shown again.
--   PE.QuestTimer.view.veiled  read only: true while the list is veiled by us.
--
-- It is part of Controller layout (error key "ctrlLayout"; debug lines under "quests"). Nothing is
-- made, hooked, held, heard or called while the row is Off; the row counts at once both ways
-- (Batch.Listen below). Our timer is a plain frame of ours on UIParent that takes no taps; it ticks
-- once a second only while it shows.
--
-- What the game's source says (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; DOC/ = Blizzard_APIDocumentationGenerated/):
--   * Who shows the list again: ObjectiveTrackerContainerMixin:Update calls self:Show() whenever a
--     part of the list has something in it, or while Edit Mode is open, and self:Hide() when it is
--     empty (Blizzard_ObjectiveTracker/Blizzard_ObjectiveTrackerContainer.lua:117-127). That is the
--     list's dirty method (:22), run after every quest event its parts hold
--     (Blizzard_QuestObjectiveTracker.lua:3 and the like). Nothing else in the source shows it.
--     hooksecurefunc on the frame's own Show puts the hook on the frame, so each self:Show() of
--     that Update reaches it; the hook hides the list again, out of a fight.
--   * No protected part: the list (Blizzard_ObjectiveTracker.xml:3) has no protected flag and no
--     secure template, nor has anything in it. The quest item button
--     (Blizzard_ObjectiveTrackerShared.xml:4) is a plain Button whose own OnClick calls
--     UseQuestLogSpecialItem (Blizzard_ObjectiveTrackerShared.lua:93-103). So Hide is not refused;
--     it is still done only out of a fight (PE:RunOutOfCombat), for the scripts below.
--   * What a Hide or Show of ours runs, in our name: the list's OnHide is
--     ManagedFrameMixin:OnHide (Blizzard_ManagedFrameSystem/Shared/ManagedFrameSystem.lua:21-23),
--     and its OnShow ends in ManagedFrameMixin:OnShow (ObjectiveTrackerContainer.lua:34-37). They
--     take the list out of the game's managed column on the right and put it back
--     (ManagedFrameSystem.lua:57-77, 93-115), laying the column out again; the boss frames stand in
--     that column (BossTargetFrameContainer, Blizzard_UnitFrame/Mainline/TargetFrame.xml:607, whose
--     frames are secure unit buttons, :52, :623). Both return at once for a list that is not in the
--     column (:62-64, :94-96), and it is in it only in its default spot. So the list is hidden and
--     shown only while it is out of its default spot (EditModeSystemMixin:IsInDefaultPosition,
--     Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:882-884, reads only), which our layout
--     makes so (Plan.Pieces marks it moved; Plan.Apply, ControllerLayout.lua). In its default spot
--     it is left to the game, which shows it on its next update. The other scripts a Hide runs:
--     each part's OnHide ends a slide, nothing unless one runs (Blizzard_ObjectiveTrackerModule.lua:59-61);
--     each item button lets go of three events (Blizzard_ObjectiveTrackerShared.lua:82-86); the
--     game's quest timer box, a child of the list on this client
--     (Blizzard_QuestTimer/Mainline/Blizzard_QuestTimer.xml:3), lets go of its rows
--     (Blizzard_QuestTimer.lua:21-23). None of them touches a protected frame.
--   * The game's quest timer: it listens to QUEST_LOG_UPDATE and PLAYER_ENTERING_WORLD
--     (Blizzard_QuestTimer.lua:16-17) and reads C_QuestLog.GetQuestTimers() (:42), a list of
--     QuestTimerInfo { questID, questTimer } (DOC/QuestLogDocumentation.lua:540-547, 1620-1627),
--     the seconds left as questTimeInfo.questTimer (:75), read again every frame while one runs
--     (:117-121). We read it again once a second: C_Timer.NewTicker (DOC/UITimerDocumentation.lua:22-37),
--     stopped with the ticker's Cancel (as Blizzard_Menu/Compositor.lua:350). The documentation
--     marks no answer as hidden; a hidden one is treated as no timer anyway.
--   * The veil (0.30.8, source check of 2026-12-26): SetAlpha and the scale are plain settings of
--     a frame that is not protected and run none of the game's scripts, so they are done at once,
--     in a fight too. The list's SetScale is the game's own wrapper
--     (EditModeSystemMixin:SetScaleOverride, Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:
--     10-11, 117-145): it moves the list's anchors and with them calls into the Edit Mode manager
--     (SetPointOverride, :13-14, 147-151), in our name. So neither wrapper is ever called; the
--     frame's own SetScale and SetPoint, which the game keeps as SetScaleBase (:10) and SetPointBase
--     (:13), are. Without SetScaleBase the list is see-through only, said once.
--   * The anchors move with the scale (0.30.8 final review). Each time the game lays its layout out
--     again (EditModeManagerFrameMixin:UpdateSystems on EDIT_MODE_LAYOUTS_UPDATED,
--     EditModeManager.lua:193-197, 1483-1488: after any layout write of ours, an Arrange move of
--     the list, a specialization change), ApplySystemAnchor sets the list's offsets as saved offset
--     / GetScale() (EditModeSystemTemplates.lua:367, 373-379). Laid out while shrunk, the offsets
--     are 1000 times the solid ones, and a list made solid again would stand against the far edge
--     of the screen. So, as the game's wrapper does (:122-136), on the change from solid to shrunk
--     each anchor's offsets are multiplied by ownScale / SHRUNK, and on the change back by SHRUNK /
--     ownScale, through SetPointBase. A layout of the game's at either scale then writes the same
--     numbers we would, so the list is in its own spot in every order. A missing SetPointBase,
--     GetNumPoints or GetPoint, or an anchor that is hidden or not a number: the anchors are left
--     as they are (the scale still changes), said once; a list that could not be shrunk keeps its
--     anchors. Nothing of the game's sets the list's scale, and its Edit Mode opacity goes
--     on its background only (SetBackgroundAlpha, Blizzard_ObjectiveTrackerContainer.lua:187-189);
--     no part of the list ignores its parent's see-through setting or scale. Edit Mode: the game
--     tells through the EventRegistry, "EditMode.Enter" and "EditMode.Exit"
--     (Blizzard_EditMode/Shared/EditModeManager.lua:105, 124), each after editModeActive is set
--     (:99, :116), read with IsEditModeActive (:149-151). Our two callbacks are on it only while
--     active. Why the list is still hidden out of a fight: the controller treats a shown list as a
--     place it can jump to (d-pad up on the shortcuts bar,
--     Blizzard_GamepadActionBars/TargetActionBars/ShortcutsActionBar.lua:66-69; the first stop of
--     HUD mode, Blizzard_Gamepad/UI/HUDMode/GamepadHudMode.lua:62), and it must not land on a list
--     nobody can see.

local type, pcall, tostring, floor, format = type, pcall, tostring, math.floor, string.format

local QT = {}
PE.QuestTimer = QT

local KEY = "ctrlLayout" -- the error key: the switch is part of Controller layout
local LOG = "quests"     -- the debug lines' key
local ROW = "b25Quests"
local GROUND_ALPHA = 0.6 -- the dark see-through ground, as the teammate boxes'
local SHRUNK = 0.001     -- the list's scale while veiled: almost nothing (spec 0.30.8, section 1)

local started = false -- between Start and Stop: our layout's pieces are placed
local active = false  -- started with the row On
local built = false
local hooked = false  -- the hook on the list's Show is made (once; it cannot be taken off)
local hidden = false  -- we hid the list (and keep it hidden)
local gameShows = false -- the list showed when we hid it, or the game showed it since
local running = 0     -- the timers that run (plain answers)
local ticker
local said            -- the last state line said (so each is said once per change)
local logged = {}     -- [text] = true: that line is in the debug log this session
local frame, text, listener
local veiled = false  -- 0.30.8: we made the list see-through (and shrunk, if shrunk is set)
local shrunk = false  -- we set the list's scale to SHRUNK
local moved = false   -- with it, we moved the list's anchors by ownScale / SHRUNK (put back on unveil)
local ownScale        -- the list's own scale, read while it is solid before each veil (1 when it could not be read)
local editHeard = false -- our two Edit Mode callbacks are on the EventRegistry
local editOpened, editClosed

-- Read only, for the offline tests and for looking around in /dump.
QT.view = { veiled = false }

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function PlainNumber(v)
    return not IsSecret(v) and type(v) == "number"
end

local function Note(line)
    if PE.debugOn then PE:Debug(LOG, line) end
end

local function Once(line)
    if logged[line] then return end
    logged[line] = true
    Note(line)
end

local function Say(line)
    if said == line then return end
    said = line
    Note(line)
end

local function RowOn()
    local batch = PE.Batch
    return type(batch) == "table" and type(batch.On) == "function" and batch.On(ROW) == true
end

local function List()
    local list = ObjectiveTrackerFrame
    return type(list) == "table" and list or nil
end

-- One of the list's own methods, with the arguments given: true and its first answer, or false
-- (said once).
local function ListCall(list, method, ...)
    local fn = list[method]
    if type(fn) ~= "function" then
        Once("ObjectiveTrackerFrame:" .. method .. " is missing on this client")
        return false
    end
    local ok, answer = pcall(fn, list, ...)
    if not ok then
        Once("ObjectiveTrackerFrame:" .. method .. " failed: " .. tostring(answer))
        return false
    end
    return true, answer
end

-- True while the list stands in its default spot, in the game's managed column (see the header);
-- nil when the game does not tell (then it is left alone too).
local function InColumn(list)
    local ok, default = ListCall(list, "IsInDefaultPosition")
    if not ok or IsSecret(default) then return nil end
    return default == true
end

---------------------------------------------------------------------------
-- Our timer
---------------------------------------------------------------------------

local function Build()
    local plan = PE.LayoutPlan
    local Q, size = plan.B25.questTimer, plan.B25.text.bar
    local point, x, y = plan.QuestTimerSpot()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(Q.w, Q.h)
    frame:SetPoint(point, UIParent, point, x, y)
    local ground = frame:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(frame)
    ground:SetColorTexture(0, 0, 0, GROUND_ALPHA)
    text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(text.SetFont, text, file, size, "OUTLINE")
    text:SetWordWrap(false)
    text:SetPoint("CENTER", frame, "CENTER", 0, 0)
    frame:Hide()
    QT.view.frame, QT.view.text = frame, text
    -- "Save a snapshot" (ControllerLayout.lua) lists our timer with the other pieces.
    local layout = PE.ControllerLayout
    if type(layout) == "table" and type(layout.AddSnapshotSource) == "function" then
        pcall(layout.AddSnapshotSource, layout, function(add) add("quest timer", frame) end)
    end
end

-- mm:ss, and h:mm:ss from an hour.
local function Clock(seconds)
    local s = floor(seconds)
    if s < 0 then s = 0 end
    local h, m = floor(s / 3600), floor(s % 3600 / 60)
    if h > 0 then return format("%d:%02d:%02d", h, m, s % 60) end
    return format("%02d:%02d", m, s % 60)
end

-- The first running timer's seconds left and how many run; nil and 0 when none can be read.
local function ReadTimers()
    local log = C_QuestLog
    local fn = type(log) == "table" and log.GetQuestTimers or nil
    if type(fn) ~= "function" then
        Once("C_QuestLog.GetQuestTimers is missing on this client: no quest timer")
        return nil, 0
    end
    local ok, list = pcall(fn)
    if not ok then
        Once("C_QuestLog.GetQuestTimers failed: " .. tostring(list))
        return nil, 0
    end
    if IsSecret(list) or type(list) ~= "table" then return nil, 0 end
    local first, n = nil, 0
    for i = 1, #list do
        local info = list[i]
        local seconds
        if not IsSecret(info) and type(info) == "table" then seconds = info.questTimer end
        if PlainNumber(seconds) then
            n = n + 1
            if not first then first = seconds end
        elseif IsSecret(seconds) then -- never compared, not even with nil
            Once("a quest timer's time is hidden: it is not shown")
        end
    end
    return first, n
end

local function StopTicker()
    if not ticker then return end
    pcall(ticker.Cancel, ticker)
    ticker = nil
end

local Check -- below

local function StartTicker()
    if ticker then return end
    local timer = C_Timer
    local fn = type(timer) == "table" and timer.NewTicker or nil
    if type(fn) ~= "function" then
        Once("C_Timer.NewTicker is missing on this client: the quest timer does not count down")
        return
    end
    local ok, made = pcall(fn, 1, PE:Wrap(KEY, function() Check() end))
    if ok then ticker = made else Once("C_Timer.NewTicker failed: " .. tostring(made)) end
end

-- What the list and our timer say now, once per change.
local function SayState()
    if not hidden then return end
    if running > 0 then
        Say("list hidden, quest timer shown (" .. running .. " running)")
    else
        Say("list hidden")
    end
end

-- Our timer again: shown while the list is hidden and a timed quest runs; the ticker only then.
Check = function()
    if not (active and hidden) then
        running = 0
        StopTicker()
        if frame then frame:Hide() end
        return
    end
    local seconds, n = ReadTimers()
    running = n
    if seconds then
        if not built then
            local ok, err = pcall(Build)
            if not ok then
                PE:LogError(KEY, "The quest timer could not be made: " .. tostring(err))
                running = 0
                return
            end
            built = true
        end
        text:SetText("Quest timer " .. Clock(seconds))
        frame:Show()
        StartTicker()
    else
        StopTicker()
        if frame then frame:Hide() end
    end
    SayState()
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

-- True while the game says Edit Mode is open (EditModeManagerFrameMixin:IsEditModeActive,
-- Blizzard_EditMode/Shared/EditModeManager.lua:149-151, reads only).
local function EditModeOpen()
    local manager = EditModeManagerFrame
    if type(manager) ~= "table" or type(manager.IsEditModeActive) ~= "function" then return false end
    local ok, open = pcall(manager.IsEditModeActive, manager)
    return ok and not IsSecret(open) and open == true
end

local Unveil -- below

-- The list's anchors moved by `factor`, as the game's own scale wrapper moves them when it changes
-- the scale (SetScaleOverride, EditModeSystemTemplates.lua:117-136), but with the frame's own
-- SetPoint, kept by the game as SetPointBase (:13), so nothing reaches the Edit Mode manager (the
-- list's SetPoint is the game's SetPointOverride, :14, 147-151). Every anchor is read before any is
-- set; a missing method or an answer that is hidden or not a number leaves them all as they are
-- (said once). True when the anchors were set.
local function MoveAnchors(list, factor)
    if type(list.SetPointBase) ~= "function" or type(list.GetNumPoints) ~= "function"
        or type(list.GetPoint) ~= "function" then
        Once("the list's anchors cannot be moved with its size on this client: left as they are")
        return false
    end
    local ok, count = pcall(list.GetNumPoints, list)
    if not (ok and PlainNumber(count)) then
        Once("an anchor of the list could not be read: the anchors are left as they are")
        return false
    end
    local anchors = {}
    for i = 1, count do
        local read, point, relativeTo, relativePoint, x, y = pcall(list.GetPoint, list, i)
        if not (read and PlainNumber(x) and PlainNumber(y)) or IsSecret(point) or IsSecret(relativeTo)
            or IsSecret(relativePoint) then
            Once("an anchor of the list could not be read: the anchors are left as they are")
            return false
        end
        anchors[i] = { point, relativeTo, relativePoint, x * factor, y * factor }
    end
    for i = 1, #anchors do
        local a = anchors[i]
        local set, err = pcall(list.SetPointBase, list, a[1], a[2], a[3], a[4], a[5])
        if not set then Once("ObjectiveTrackerFrame:SetPointBase failed: " .. tostring(err)) end
    end
    return true
end

-- 0.30.8: the list see-through and shrunk, at once, in a fight too (see the header). Again at each
-- Show of the game's; the line is said once per change. The gates are HideList's, and Edit Mode
-- open; a list that is veiled when a gate says no is made solid again.
local function Veil()
    if not active then return end
    local list = List()
    if not list then return end
    if InColumn(list) ~= false or rawget(list, "isSelected") == true or EditModeOpen() then
        Unveil()
        return
    end
    ListCall(list, "SetAlpha", 0)
    -- The frame's own SetScale, kept by the game as SetScaleBase (EditModeSystemTemplates.lua:10).
    if type(list.SetScaleBase) == "function" then
        if ownScale == nil then
            local ok, scale = ListCall(list, "GetScale")
            ownScale = (ok and PlainNumber(scale) and scale > 0) and scale or 1
        end
        local ok, err = pcall(list.SetScaleBase, list, SHRUNK)
        if ok then
            -- Solid to shrunk only: the anchors follow the scale (see the header).
            if not shrunk then moved = MoveAnchors(list, ownScale / SHRUNK) end
            shrunk = true
        else
            Once("ObjectiveTrackerFrame:SetScaleBase failed: " .. tostring(err))
        end
    else
        Once("the list could not be shrunk on this client: see-through only")
    end
    if veiled then return end
    veiled = true
    QT.view.veiled = true
    Note(shrunk and "list veiled (see-through, shrunk)" or "list veiled (see-through only)")
end

-- The list solid again in its own size, at once, in a fight too; its anchors back with its scale.
Unveil = function()
    if not veiled then return end
    veiled = false
    QT.view.veiled = false
    local list = List()
    if list then
        ListCall(list, "SetAlpha", 1)
        if shrunk and type(list.SetScaleBase) == "function" then
            local ok, err = pcall(list.SetScaleBase, list, ownScale or 1)
            if not ok then Once("ObjectiveTrackerFrame:SetScaleBase failed: " .. tostring(err)) end
            if ok and moved then MoveAnchors(list, SHRUNK / (ownScale or 1)) end
        end
    end
    shrunk = false
    moved = false
    ownScale = nil -- read again before the next veil: the list may be resized while solid (Edit Mode)
    Note("list unveiled")
end

-- Edit Mode opened (EventRegistry "EditMode.Enter", EditModeManager.lua:105) or closed
-- ("EditMode.Exit", :124); each is sent after editModeActive is set (:99, :116). Heard only
-- while active.
local function ListenEditMode(on)
    local reg = EventRegistry
    if type(reg) ~= "table" then return end
    if on then
        if editHeard or type(reg.RegisterCallback) ~= "function" then return end
        editOpened = editOpened or PE:Wrap(KEY, function() Unveil() end)
        editClosed = editClosed or PE:Wrap(KEY, function() Veil() end)
        local ok1 = pcall(reg.RegisterCallback, reg, "EditMode.Enter", editOpened, QT)
        local ok2 = pcall(reg.RegisterCallback, reg, "EditMode.Exit", editClosed, QT)
        editHeard = ok1 or ok2
        if not (ok1 and ok2) then Once("Edit Mode could not be heard: the list may stay see-through in it") end
    elseif editHeard then
        editHeard = false
        if type(reg.UnregisterCallback) == "function" then
            pcall(reg.UnregisterCallback, reg, "EditMode.Enter", QT)
            pcall(reg.UnregisterCallback, reg, "EditMode.Exit", QT)
        end
    end
end

-- Hides the list, out of a fight; in a fight once it is over.
local function HideList()
    PE:RunOutOfCombat("quests:hide", function()
        if not active then return end
        local list = List()
        if not list then
            Once("ObjectiveTrackerFrame is missing on this client: nothing to hide")
            return
        end
        if InColumn(list) ~= false then
            Once("list not hidden: it is in the game's own spot (our layout is not placed)")
            return
        end
        -- Picked in Edit Mode, its OnHide would let go of the pick in our name
        -- (EditModeSystemMixin:OnSystemHide, EditModeSystemTemplates.lua:39-42): left for the next Show.
        if rawget(list, "isSelected") == true then
            Once("list not hidden while Edit Mode has it picked")
            return
        end
        local ok, shown = ListCall(list, "IsShown")
        if ok and shown == true then
            gameShows = true
            if not ListCall(list, "Hide") then return end
        end
        hidden = true
        Check()
        SayState()
    end)
end

-- The hook on the list's Show, made once; nothing while the row is Off.
local function OnShown()
    if not active then return end
    gameShows = true
    Veil()
    HideList()
end

local function Hook(list)
    if hooked then return end
    if type(hooksecurefunc) ~= "function" then
        Once("hooksecurefunc is missing on this client: the game may show the list again")
        return
    end
    local ok, err = pcall(hooksecurefunc, list, "Show", PE:Wrap(KEY, OnShown))
    if ok then hooked = true else Once("the hook on ObjectiveTrackerFrame:Show failed: " .. tostring(err)) end
end

-- Shows the list again, out of a fight, unless the row is On again by then; in its default spot
-- the game shows it on its next update (see the header). Solid in its own size at once.
local function ShowList()
    Unveil()
    PE:RunOutOfCombat("quests:show", function()
        if active or not hidden then return end
        hidden = false
        said = nil
        local list = List()
        if not list then return end
        if InColumn(list) ~= false then
            Note("list left for the game to show: it is in the game's own spot")
            return
        end
        if gameShows then ListCall(list, "Show") end
        gameShows = false
        Note("list shown again")
    end)
end

---------------------------------------------------------------------------
-- Start, Stop
---------------------------------------------------------------------------

local function StopNow(why)
    if not active then return end
    active = false
    if listener then listener:UnregisterAllEvents() end
    ListenEditMode(false)
    Check() -- our timer hidden, its ticker stopped
    Note("off: " .. tostring(why))
    ShowList()
end

local function StartNow()
    if active or not started or not RowOn() then return end
    local list = List()
    if not list then
        Once("ObjectiveTrackerFrame is missing on this client: the quest list stays as it is")
        return
    end
    -- The game's two timer events, on one plain frame of ours made the first time the row is On.
    if not listener then
        listener = CreateFrame("Frame")
        listener:SetScript("OnEvent", PE:Wrap(KEY, function() Check() end))
    end
    active = true
    Hook(list)
    listener:RegisterEvent("QUEST_LOG_UPDATE")
    listener:RegisterEvent("PLAYER_ENTERING_WORLD")
    ListenEditMode(true)
    Note("on")
    Veil()
    HideList()
end

-- The public functions are set by string key, as in SlimBars.lua ("Start" and "Stop" are also
-- names of the game's own).
QT["Start"] = function()
    started = true
    PE:Safe(KEY, StartNow)
end

QT["Stop"] = function()
    started = false
    PE:Safe(KEY, StopNow, "stopped")
end

-- The row counts at once, both ways, while our layout's pieces are placed; otherwise the next
-- start reads it.
if PE.Batch and PE.Batch.Listen then
    PE.Batch.Listen(ROW, function(on)
        if not started then
            if on then Once("Controller layout is not placed: the quest list stays as it is") end
            return
        end
        if on then PE:Safe(KEY, StartNow) else PE:Safe(KEY, StopNow, "the row is Off") end
    end)
end
