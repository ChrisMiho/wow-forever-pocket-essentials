local ADDON_NAME, PE = ...

-- The quest list switch and our quest timer (0.25.0, row b25Quests; spec
-- docs/superpowers/specs/2026-12-03-0.25.0-layout.md, item 5): while the row is On, the game's
-- quest list (ObjectiveTrackerFrame) is hidden, out of a fight, which frees its top right corner
-- for another guide. The game hangs its quest timer inside that list, so while the list is hidden
-- a small box of ours, "Quest timer 12:34", stands at the list's old top right, only while a timed
-- quest runs.
--
--   PE.QuestTimer.Start()  called by ControllerLayout.lua once its pieces are placed (PlaceScreen):
--                          with the row On the list is hidden and the timer follows the game.
--   PE.QuestTimer.Stop()   called by ControllerLayout.lua when its pieces go back (RestoreScreen):
--                          every event dropped, our timer hidden, the list shown again.
--
-- It is part of Controller layout (error key "ctrlLayout"; debug lines under "quests"). Nothing is
-- made, hooked, held or called while the row is Off; the row counts at once both ways (Batch.Listen
-- below). Our timer is a plain frame of ours on UIParent that takes no taps; it ticks once a second
-- only while it shows.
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

local type, pcall, tostring, floor, format = type, pcall, tostring, math.floor, string.format

local QT = {}
PE.QuestTimer = QT

local KEY = "ctrlLayout" -- the error key: the switch is part of Controller layout
local LOG = "quests"     -- the debug lines' key
local ROW = "b25Quests"
local GROUND_ALPHA = 0.6 -- the dark see-through ground, as the teammate boxes'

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

-- Read only, for the offline tests and for looking around in /dump.
QT.view = {}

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

-- One of the list's own methods: true and its first answer, or false (said once).
local function ListCall(list, method)
    local fn = list[method]
    if type(fn) ~= "function" then
        Once("ObjectiveTrackerFrame:" .. method .. " is missing on this client")
        return false
    end
    local ok, answer = pcall(fn, list)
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
-- the game shows it on its next update (see the header).
local function ShowList()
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
    Note("on")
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
