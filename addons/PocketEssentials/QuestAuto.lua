-- Pocket Essentials: quest automations at the quest giver (0.30.0, spec
-- 2026-12-17-0.30.0-automation-and-backlog.md, "Automation rules" and section 1).
--
-- "Auto turn-in" (module questTurnIn): talk to a quest giver with a finished quest and it is handed
-- in, unless the hand-in asks the player to choose or to give something up. Then it stops and the
-- screen is the player's. It never picks a reward: the reward call is made only when the quest
-- offers no choice at all (the count is read as 0 right before the call), and always with 0.
--
-- The game's window (Blizzard_UIPanels_Game/Mainline/QuestFrame.lua, one window for mouse and
-- controller; the gossip list, Shared/GossipFrameShared.lua):
--   list      GOSSIP_SHOW or QUEST_GREETING: pick the first active quest that reads complete and is
--             not ignored, once per window opening.
--   progress  QUEST_PROGRESS: CompleteQuest() when every progress rule passes (QA.TurnInReason).
--   reward    QUEST_COMPLETE: the hand-in when every reward rule passes (QA.RewardReason).
-- Each step runs one frame after its event, only if no other quest window event came meanwhile,
-- the game's window is still shown, and the quest and NPC read the same as at the event. Every
-- value is read through the small readers below: secret, nil or the wrong type is a stop.
--
-- Stops leave the page open; this file never closes, hides or presses anything of the game's.
-- A stop is remembered for the session per NPC and quest (QA.tried), so talking again does not
-- open that page again. One visit (QA.visit) handles at most five quests. Every game call that
-- acts goes through PE.Auto.Call: a refusal of any of them switches the whole feature off and is
-- remembered until the addon's version changes (Auto.lua).
--
-- Shared with auto accept: QA.OnList is the one handler for the list events, so the two can never
-- both pick in the same frame; turn-ins go first.
local _, PE = ...

local type, pcall, select, tostring = type, pcall, select, tostring
local tconcat = table.concat

local QA = {}
PE.QuestAuto = QA

local Auto = PE.Auto

local TURN_IN = "questTurnIn"
local KEY_SELECT, KEY_COMPLETE, KEY_REWARD = "questTurnIn:select", "questTurnIn:complete", "questTurnIn:reward"
local MAX_ACTIONS = 5  -- quests handled in one visit
local VISIT_GAP = 5    -- seconds: the same NPC talked to again within this after a close is the same visit
local CHECK_DELAY = 1  -- seconds after the hand-in, before checking it went through
local MAX_LIST = 50    -- a longer list (or item count) than this reads as unreadable
local TAG = "questAuto"
local BAGS_FULL = "Bags full: hand this one in yourself."
local BAGS_UNREAD = "Could not check your bags: hand this one in yourself."

QA.tried = {}   -- [npcGUID .. ":" .. questID] = true: tried or stopped at this NPC, for the session
QA.visit = nil  -- { npc, actions, quests = { [questID] = true }, done = { [questID .. ":" .. step] = true },
                --   stopped, closed, closedAt }

local token = 0          -- goes up at every list or page event: a pending step acts only while it is the latest
local listPicked = false -- a pick was made in this window opening (reset when the window closes)
local pending = nil      -- the hand-in waiting for its confirmation
local late = {}          -- [questID] = tried key: hand-ins not confirmed within a second, still waited for

---------------------------------------------------------------------------
-- Readers: nil for anything missing, raising, secret or of the wrong type
---------------------------------------------------------------------------

local function IsSecret(v)
    return (issecretvalue and issecretvalue(v)) and true or false
end

local function Num(v)
    if IsSecret(v) or type(v) ~= "number" or v ~= v then return nil end
    return v
end

local function Str(v)
    if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

local function Results(ok, ...)
    if ok then return ... end
    return nil
end

-- Calls a game function that only reads, in pcall: its answers, or nil when it is missing or raised.
local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Results(pcall(fn, ...))
end

local function Plain(v)
    if v == nil then return "?" end
    return PE.Plain(v)
end

local function Why(mod, text)
    Auto.Why(mod, TAG, text)
end

local function Now()
    return Num(Read(GetTime))
end

-- True when the game's window exists and reads as shown.
local function Shown(frame)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and not IsSecret(shown) and shown == true
end

local function QuestID()
    local id = Num(Read(GetQuestID))
    if id and id > 0 then return id end
    return nil
end

-- The NPC being talked to. nil when there is none (the tracker's completion popup, a quest
-- started from an item) or it cannot be read: then nothing is done.
local function NpcGUID()
    return Str(Read(UnitGUID, "npc")) or Str(Read(UnitGUID, "questnpc"))
end

local function Refused()
    return Auto.Refused(KEY_SELECT) or Auto.Refused(KEY_COMPLETE) or Auto.Refused(KEY_REWARD)
end

local function RefusedText()
    return Auto.RefusedText(KEY_SELECT) or Auto.RefusedText(KEY_COMPLETE) or Auto.RefusedText(KEY_REWARD)
end

---------------------------------------------------------------------------
-- Visits
---------------------------------------------------------------------------

-- This visit to the NPC: the same one while the player keeps talking to them (a close followed by
-- a new window within VISIT_GAP seconds, as between a hand-in and the list showing again).
local function Visit(npc)
    local v, now = QA.visit, Now()
    if v and v.npc == npc then
        if not v.closed then return v end
        if now and v.closedAt and now - v.closedAt <= VISIT_GAP then
            v.closed, v.closedAt = false, nil
            return v
        end
    end
    v = { npc = npc, actions = 0, quests = {}, done = {}, stopped = false, closed = false }
    QA.visit = v
    return v
end

-- False when this quest would be one more than the visit may handle.
local function HasRoom(v, questID)
    return v.quests[questID] == true or v.actions < MAX_ACTIONS
end

local function CountAction(v, questID)
    if not v.quests[questID] then
        v.quests[questID] = true
        v.actions = v.actions + 1
    end
end

---------------------------------------------------------------------------
-- The rules (spec section 1, the stop table)
---------------------------------------------------------------------------

-- Progress page: nil when CompleteQuest may be called, else a reason and the details for the log.
function QA.TurnInReason()
    local d = {}
    local completable = Read(IsQuestCompletable)
    d[#d + 1] = "completable=" .. Plain(completable)
    if IsSecret(completable) then return "unreadable: completable", tconcat(d, " ") end
    if completable ~= true then return "not completable", tconcat(d, " ") end
    local money = Num(Read(GetQuestMoneyToGet))
    d[#d + 1] = "money=" .. Plain(money)
    if not money then return "unreadable: money", tconcat(d, " ") end
    if money ~= 0 then return "takes gold", tconcat(d, " ") end
    local currencies = Num(Read(GetNumQuestCurrencies))
    d[#d + 1] = "currencies=" .. Plain(currencies)
    if not currencies then return "unreadable: currencies", tconcat(d, " ") end
    if currencies ~= 0 then return "takes currency", tconcat(d, " ") end
    local n = Num(Read(GetNumQuestItems))
    if not n or n < 0 or n > MAX_LIST then
        d[#d + 1] = "reqItems=?"
        return "unreadable: required items", tconcat(d, " ")
    end
    local questClass = Num(Enum and Enum.ItemClass and Enum.ItemClass.Questitem)
    local classes, reason = {}, nil
    for i = 1, n do
        local link = Str(Read(GetQuestItemLink, "required", i))
        local classID = link and Num(select(6, Read(C_Item and C_Item.GetItemInfoInstant, link)))
        classes[#classes + 1] = Plain(classID)
        if not reason then
            if not classID or not questClass then
                reason = "unreadable: required item " .. i
            elseif classID ~= questClass then
                reason = "takes an item that is not a quest item"
            end
        end
    end
    d[#d + 1] = "reqItems=" .. (#classes > 0 and tconcat(classes, ",") or "none")
    return reason, tconcat(d, " ")
end

-- Reward page: nil when the quest may be handed in, else a reason and the details for the log.
-- A third answer is the line to say (the bags could not be read, or are too full).
function QA.RewardReason()
    local d = {}
    local choices = Num(Read(GetNumQuestChoices))
    d[#d + 1] = "choices=" .. Plain(choices)
    if not choices then return "unreadable: choices", tconcat(d, " ") end
    if choices ~= 0 then return "reward choice", tconcat(d, " ") end
    local money = Num(Read(GetQuestMoneyToGet))
    d[#d + 1] = "money=" .. Plain(money)
    if not money then return "unreadable: money", tconcat(d, " ") end
    if money ~= 0 then return "takes gold", tconcat(d, " ") end
    local items = Num(Read(GetNumQuestRewards))
    d[#d + 1] = "rewardItems=" .. Plain(items)
    if not items or items < 0 or items > MAX_LIST then return "unreadable: reward items", tconcat(d, " "), BAGS_UNREAD end
    if items == 0 then return nil, tconcat(d, " ") end
    local free = Num(Read(C_Container and C_Container.CalculateTotalNumberOfFreeBagSlots))
    d[#d + 1] = "freeSlots=" .. Plain(free)
    if not free then return "unreadable: free bag slots", tconcat(d, " "), BAGS_UNREAD end
    if free < items then return "bags full", tconcat(d, " "), BAGS_FULL end
    return nil, tconcat(d, " ")
end

-- The one place the hand-in is called. The choice count and the gold are read here, inside the
-- same protected call and right before it, so nothing can come between the last read and the
-- call: it happens only when the quest offers no choice (0) and takes no gold, and always with 0,
-- which picks nothing.
local function HandInWithNoChoice()
    if type(GetNumQuestChoices) ~= "function" or type(GetQuestMoneyToGet) ~= "function"
            or type(GetQuestReward) ~= "function" then
        return false
    end
    local choices = GetNumQuestChoices()
    if IsSecret(choices) or type(choices) ~= "number" or choices ~= 0 then return false end
    local money = GetQuestMoneyToGet()
    if IsSecret(money) or type(money) ~= "number" or money ~= 0 then return false end
    GetQuestReward(0)
    return true
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------

-- A stop: the page stays as it is. Remembered for the session at this NPC, except a progress page
-- the player opened on a quest that is not done yet (they may finish it and come back).
local function Stop(mod, v, questID, step, reason, details, line)
    if reason ~= "not completable" or v.done[questID .. ":select"] then
        QA.tried[v.npc .. ":" .. questID] = true
    end
    Why(mod, "stop " .. questID .. " " .. tostring(details) .. " reason=" .. reason .. " (" .. step .. ")")
    if line then Auto.Say(mod, line) end
end

-- After a refusal (Auto.Call said its one line): a debug line too.
local function AfterFailedCall(mod, key, questID)
    if Auto.Refused(key) then
        Why(mod, "refused (" .. key .. "), off until the addon's version changes")
    else
        Why(mod, "not done (" .. key .. ") for " .. tostring(questID) .. ": not allowed right now, or it failed")
    end
end

local function CheckHandIn(mod, p)
    if pending ~= p then return end -- confirmed already
    pending = nil
    local inLog = Read(C_QuestLog and C_QuestLog.IsOnQuest, p.id)
    if not IsSecret(inLog) and inLog == false then
        -- Gone from the log: handed in. Picked up again later, it is a new quest.
        QA.tried[p.key] = nil
        Why(mod, "hand-in of " .. p.id .. " not confirmed after 1 s, but it left the quest log; nothing said")
        return
    end
    -- A confirmation that still comes later clears the tried mark (OnTurnedIn).
    late[p.id] = p.key
    p.visit.stopped = true
    Why(mod, "hand-in of " .. p.id .. " not confirmed after 1 s (in the log: " .. Plain(inLog)
        .. "); stopped for this visit")
end

local function RewardStep(mod, v, questID)
    local reason, details, bags = QA.RewardReason()
    if reason then
        Stop(mod, v, questID, "reward", reason, details, bags)
        return
    end
    local title = Str(Read(GetTitleText))
    local key = v.npc .. ":" .. questID
    QA.tried[key] = true -- tried once, whatever happens next
    CountAction(v, questID)
    local p = { id = questID, title = title, key = key, visit = v }
    pending = p
    local went, handedIn = Auto.Call(mod, KEY_REWARD, HandInWithNoChoice)
    if not went or handedIn ~= true then
        pending = nil
        if went then
            Why(mod, "stop " .. questID .. " reason=changed at the last read (reward)")
        else
            AfterFailedCall(mod, KEY_REWARD, questID)
        end
        return
    end
    Why(mod, "hand-in asked for " .. questID .. " " .. tostring(details))
    mod:After(CHECK_DELAY, function() CheckHandIn(mod, p) end)
end

local function ProgressStep(mod, v, questID)
    local reason, details = QA.TurnInReason()
    if reason then
        Stop(mod, v, questID, "progress", reason, details)
        return
    end
    CountAction(v, questID)
    local went = Auto.Call(mod, KEY_COMPLETE, CompleteQuest)
    if went then
        Why(mod, "completed " .. questID .. " " .. tostring(details))
    else
        AfterFailedCall(mod, KEY_COMPLETE, questID)
    end
end

-- One frame after QUEST_PROGRESS or QUEST_COMPLETE. Everything is read again here.
local function PageStep(mod, t, page, questID)
    if t ~= token then
        Why(mod, "skipped " .. page .. " page: another window event came first")
        return
    end
    if not PE:IsModuleEnabled(TURN_IN) or Refused() then return end
    if not Auto.CanAct() then
        Why(mod, "not acting: in a fight")
        return
    end
    if not Shown(QuestFrame) then
        Why(mod, "skipped " .. page .. " page: the quest window is gone")
        return
    end
    local now = QuestID()
    if not questID or now ~= questID then
        Why(mod, "skipped " .. page .. " page: quest " .. Plain(questID) .. " at the event, " .. Plain(now) .. " now")
        return
    end
    local npc = NpcGUID()
    if not npc then
        Why(mod, "skipped " .. page .. " page of " .. questID .. ": no NPC, or not readable")
        return
    end
    local v = Visit(npc)
    local step = questID .. ":" .. page
    if v.stopped then
        Why(mod, "skipped " .. questID .. ": stopped for this visit")
        return
    end
    if QA.tried[npc .. ":" .. questID] then
        Why(mod, "skipped " .. questID .. ": tried or stopped at this NPC before")
        return
    end
    if v.done[step] then return end -- the same page again: once
    if not HasRoom(v, questID) then
        Why(mod, "skipped " .. questID .. ": " .. MAX_ACTIONS .. " quests this visit, the rest are left to you")
        return
    end
    v.done[step] = true
    if page == "progress" then ProgressStep(mod, v, questID) else RewardStep(mod, v, questID) end
end

local function OnPage(mod, event)
    token = token + 1
    local t = token
    local page = event == "QUEST_PROGRESS" and "progress" or "reward"
    local questID = QuestID()
    mod:After(0, function() PageStep(mod, t, page, questID) end)
end

---------------------------------------------------------------------------
-- The list (shared with auto accept)
---------------------------------------------------------------------------

-- The first finished, not ignored, not yet tried quest of the gossip list: its quest ID (the
-- argument C_GossipInfo.SelectActiveQuest takes, GossipFrameShared.lua:55-63).
local function GossipPick(v)
    local list = Read(C_GossipInfo and C_GossipInfo.GetActiveQuests)
    if IsSecret(list) or type(list) ~= "table" then return nil end
    for i = 1, MAX_LIST do
        local q = list[i]
        if q == nil then break end
        if type(q) == "table" and not IsSecret(q) then
            local id = Num(q.questID)
            local complete, ignored = q.isComplete, q.isIgnored
            if id and id > 0 and not IsSecret(complete) and complete == true and not IsSecret(ignored) and ignored ~= true
                    and not QA.tried[v.npc .. ":" .. id] and not v.done[id .. ":select"] and HasRoom(v, id) then
                return id, id
            end
        end
    end
    return nil
end

-- The same for the greeting list (QuestFrame.lua:333-370): its quest ID and its place in the list.
local function GreetingPick(v)
    local n = Num(Read(GetNumActiveQuests))
    if not n or n < 0 or n > MAX_LIST then return nil end
    for i = 1, n do
        local _, complete = Read(GetActiveTitle, i)
        local id = Num(Read(GetActiveQuestID, i))
        if id and id > 0 and not IsSecret(complete) and complete == true
                and not QA.tried[v.npc .. ":" .. id] and not v.done[id .. ":select"] and HasRoom(v, id) then
            return id, i
        end
    end
    return nil
end

-- One frame after the list showed: one pick for this window opening.
local function ListStep(mod, t, event)
    if t ~= token then return end
    if listPicked then
        Why(mod, "list shown again: one pick per window")
        return
    end
    if not Auto.CanAct() then
        Why(mod, "not acting: in a fight")
        return
    end
    local gossip = event == "GOSSIP_SHOW"
    local window
    if gossip then window = GossipFrame else window = QuestFrame end
    if not Shown(window) then
        Why(mod, "skipped the list: the window is gone")
        return
    end
    local npc = NpcGUID()
    if not npc then
        Why(mod, "skipped the list: no NPC, or not readable")
        return
    end
    local v = Visit(npc)
    if v.stopped then return end
    -- Turn-ins first.
    if PE:IsModuleEnabled(TURN_IN) and not Refused() then
        local id, arg
        if gossip then id, arg = GossipPick(v) else id, arg = GreetingPick(v) end
        local fn
        if gossip then
            fn = C_GossipInfo and C_GossipInfo.SelectActiveQuest
        else
            fn = SelectActiveQuest
        end
        if id and type(fn) ~= "function" then
            Why(mod, "stop " .. id .. " reason=the game has no function to open it from this list")
            return
        end
        if id then
            listPicked = true
            v.done[id .. ":select"] = true
            CountAction(v, id)
            local turnIn = PE:GetModule(TURN_IN)
            if Auto.Call(turnIn, KEY_SELECT, fn, arg) then
                Why(turnIn, "opened " .. id .. " from the list")
            else
                AfterFailedCall(turnIn, KEY_SELECT, id)
            end
            return
        end
    end
    -- Auto accept's pick of an offered quest goes here, after the turn-ins.
end

-- The one handler for GOSSIP_SHOW and QUEST_GREETING, for every quest automation that is on.
function QA.OnList(mod, event, textureKit)
    token = token + 1
    local t = token
    if event == "GOSSIP_SHOW" and textureKit ~= nil and (IsSecret(textureKit) or textureKit ~= "") then
        -- A custom gossip window (CustomGossipFrameBase.lua:46-55): left alone.
        Why(mod, "custom gossip window: left alone")
        return
    end
    mod:After(0, function() ListStep(mod, t, event) end)
end

local function OnClose()
    listPicked = false
    local v = QA.visit
    if v then v.closed, v.closedAt = true, Now() end
end

local function OnTurnedIn(mod, _, questID)
    if IsSecret(questID) then return end
    local p = pending
    local lateKey = questID ~= nil and late[questID]
    if lateKey then
        -- Confirmed after the one-second check: no line (the moment has passed), only the mark goes.
        late[questID] = nil
        QA.tried[lateKey] = nil
        Why(mod, "handed in " .. questID .. " (confirmed late)")
        return
    end
    if not p or questID ~= p.id then return end
    pending = nil
    QA.tried[p.key] = nil -- the quest is gone; picked up again later, it is a new quest
    Why(mod, "handed in " .. p.id)
    Auto.Say(mod, p.title and ("Handed in: " .. p.title) or "Handed in a quest.")
end

-- The list and close events, for every quest automation's OnEnable.
function QA.RegisterList(mod)
    mod:RegisterEvent("GOSSIP_SHOW", QA.OnList)
    mod:RegisterEvent("QUEST_GREETING", QA.OnList)
    mod:RegisterEvent("GOSSIP_CLOSED", OnClose)
    mod:RegisterEvent("QUEST_FINISHED", OnClose)
end

---------------------------------------------------------------------------
-- The switch
---------------------------------------------------------------------------

PE:RegisterModule({
    key = TURN_IN,
    label = "Auto turn-in",
    desc = "Hands in finished quests when you talk to the quest giver. Stops when a quest asks you to choose a reward, or takes gold or items.",
    order = 100,
    tweak = true,
    experimental = true,

    -- Shown on the row once the game has refused one of its calls (until the next addon version).
    status = function() return RefusedText() end,

    OnEnable = function(mod)
        -- Switched on with a quest window open: nothing until the next one.
        token = token + 1
        listPicked, pending, QA.visit = false, nil, nil
        QA.RegisterList(mod)
        mod:RegisterEvent("QUEST_PROGRESS", OnPage)
        mod:RegisterEvent("QUEST_COMPLETE", OnPage)
        mod:RegisterEvent("QUEST_TURNED_IN", OnTurnedIn)
    end,

    -- Pending steps are dropped (mod:After skips them once switched off); no line follows.
    OnDisable = function()
        token = token + 1
        listPicked, pending, QA.visit = false, nil, nil
    end,
})
