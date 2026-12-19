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
-- "Auto accept quests" (module questAccept, section 2): every quest the NPC offers is taken, one
-- per list showing (the game shows the list again after each). Nothing is filtered. A quest's page
-- is left open for the player, and auto accept ends for the visit, only where pressing Accept would
-- act on a quest the game has handled already, answer the game's question for the player (a PvP
-- quest), or cannot work: the quest log is full, a value is unreadable (QA.AcceptReason). Full
-- bags never stop it (the game does not say which quests hand over an item); an accept the game
-- turns down is caught by the one-second check. Such a quest is skipped at that NPC for the session; the others are still taken.
--   list      the same handler: after the turn-ins, the first offered quest not left open before.
--   detail    QUEST_DETAIL: the accept call when every rule passes, read again right before it.
-- The game's confirm popups (an escort quest started by a group member) are never answered.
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

local ACCEPT = "questAccept"
local KEY_OFFER, KEY_ACCEPT = "questAccept:select", "questAccept:accept"
local LEFT_THE_REST = "\226\128\166and left the rest." -- starts with the one-character ellipsis
local NO_NPC = "none" -- the visit and tried key when the page has no NPC (a quest from an item)

QA.tried = {}   -- [npcGUID .. ":" .. questID] = true: tried or stopped at this NPC, for the session;
                -- [npcGUID .. ":" .. questID .. ":offer"]: an offered quest left open there (auto accept)
QA.visit = nil  -- { npc, actions, quests = { [questID] = true }, done = { [questID .. ":" .. step] = true },
                --   stopped, closed, closedAt, and for auto accept: acceptEnded, offered (the quest ID
                --   last opened from the list) }

local token = 0          -- goes up at every list or page event: a pending step acts only while it is the latest
local listPicked = false -- a pick was made in this window opening (reset when the window closes)
local pending = nil      -- the hand-in waiting for its confirmation
local late = {}          -- [questID] = tried key: hand-ins not confirmed within a second, still waited for
local acceptPending = nil -- the accept waiting for its confirmation
local lateAccept = {}     -- [questID] = tried key: accepts not confirmed within a second, still waited for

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

local function AcceptRefused()
    return Auto.Refused(KEY_OFFER) or Auto.Refused(KEY_ACCEPT)
end

local function AcceptRefusedText()
    return Auto.RefusedText(KEY_OFFER) or Auto.RefusedText(KEY_ACCEPT)
end

-- Auto accept's session memory of a quest left open at this NPC. Kept apart from the turn-in's key
-- (npc .. ":" .. questID), so a quest taken by hand can still be handed in here later.
local function OfferKey(npc, questID)
    return npc .. ":" .. questID .. ":offer"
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

-- One of the game's two questions on the detail page, read as its own Accept button reads it
-- (QuestFrame.lua:570, :640: true is yes, nil and false are no). Answers the value (true or
-- false) and whether it could be read: a missing or raising function, a secret, or anything but
-- nil or a boolean cannot.
local function Question(fn)
    if type(fn) ~= "function" then return nil, false end
    local ok, v = pcall(fn)
    if not ok or IsSecret(v) or (v ~= nil and type(v) ~= "boolean") then return nil, false end
    return v == true, true
end

-- Detail page (section 2): nil when Accept may be pressed for the player, else a reason and the
-- details for the log. The two questions come from the game's own Accept button
-- (QuestFrame.lua:570, :639-647); the full log is the game's own test (EventImplementation.lua:331-336).
function QA.AcceptReason()
    local d = {}
    local auto, readable = Question(QuestGetAutoAccept)
    d[#d + 1] = "autoAccept=" .. Plain(auto)
    if not readable then return "unreadable: auto-accepted", tconcat(d, " ") end
    if auto then return "accepted by the game already", tconcat(d, " ") end
    local pvp
    pvp, readable = Question(QuestFlagsPVP)
    d[#d + 1] = "pvp=" .. Plain(pvp)
    if not readable then return "unreadable: PvP flag", tconcat(d, " ") end
    if pvp then return "PvP: the game asks the player", tconcat(d, " ") end
    local _, quests = Read(C_QuestLog and C_QuestLog.GetNumQuestLogEntries)
    quests = Num(quests)
    local consts = Constants and Constants.QuestLogConsts
    local max = Num(type(consts) == "table" and consts.MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT or nil)
    d[#d + 1] = "questLog=" .. Plain(quests) .. "/" .. Plain(max)
    if not quests or not max or quests < 0 or max <= 0 then return "unreadable: quest log count", tconcat(d, " ") end
    if quests >= max then return "quest log full", tconcat(d, " ") end
    return nil, tconcat(d, " ")
end

-- The one place the accept is called. The game's two questions are read again here, inside the
-- same protected call and right before it: a quest the game accepted already, or one it would ask
-- the player to confirm, is left to the player.
local function AcceptWithNothingToAsk()
    if type(QuestGetAutoAccept) ~= "function" or type(QuestFlagsPVP) ~= "function"
            or type(AcceptQuest) ~= "function" then
        return false
    end
    -- nil or false is "no" (as the game's button reads them); anything else leaves the page.
    local auto = QuestGetAutoAccept()
    if IsSecret(auto) or (auto ~= nil and auto ~= false) then return false end
    local pvp = QuestFlagsPVP()
    if IsSecret(pvp) or (pvp ~= nil and pvp ~= false) then return false end
    AcceptQuest()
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
-- Auto accept: the detail page
---------------------------------------------------------------------------

-- The page stays open for the player. Auto accept ends for this visit, and the quest is skipped at
-- this NPC for the session (the next talk takes the others). questID may be nil (unreadable).
local function LeaveOpen(mod, v, questID, reason, details)
    if questID then QA.tried[OfferKey(v.npc, questID)] = true end
    v.acceptEnded = true
    v.offered = nil
    Why(mod, "left open " .. Plain(questID) .. " " .. tostring(details or "") .. " reason=" .. reason .. " (accept)")
end

-- Five quests this visit: one line, then nothing more until the next visit (acceptEnded keeps
-- both steps from coming here again).
local function LeftTheRest(mod, v)
    v.acceptEnded = true
    Why(mod, "skipped the offers: " .. MAX_ACTIONS .. " quests this visit, the rest are left to you")
    Auto.Say(mod, LEFT_THE_REST)
end

-- Who gives the quest on the page: the NPC, NO_NPC when there is none (a quest from an item,
-- opened from the quest tracker), or nil when it cannot be read (secret).
local function PageGiver()
    local ok = true
    for _, unit in ipairs({ "npc", "questnpc" }) do
        local guid = Read(UnitGUID, unit)
        if IsSecret(guid) then
            ok = false
        elseif Str(guid) then
            return guid
        end
    end
    if ok then return NO_NPC end
    return nil
end

local function CheckAccept(mod, p)
    if acceptPending ~= p then return end -- confirmed already
    acceptPending = nil
    local inLog = Read(C_QuestLog and C_QuestLog.IsOnQuest, p.id)
    if not IsSecret(inLog) and inLog == true then
        Why(mod, "accept of " .. p.id .. " not confirmed after 1 s, but it is in the quest log; nothing said")
        return
    end
    -- A confirmation that still comes later clears the mark (OnAccepted).
    QA.tried[p.key] = true
    lateAccept[p.id] = p.key
    p.visit.acceptEnded = true
    Why(mod, "accept of " .. p.id .. " not confirmed after 1 s (in the log: " .. Plain(inLog)
        .. "); auto accept ended for this visit")
end

local function AcceptStep(mod, v, questID)
    local reason, details = QA.AcceptReason()
    if reason then
        LeaveOpen(mod, v, questID, reason, details)
        return
    end
    local title = Str(Read(GetTitleText))
    v.done[questID .. ":accept"] = true
    v.offered = nil
    CountAction(v, questID)
    -- Not in the tried list: an accepted quest must still be handed in here later.
    local p = { id = questID, title = title, key = OfferKey(v.npc, questID), visit = v }
    acceptPending = p
    local went, accepted = Auto.Call(mod, KEY_ACCEPT, AcceptWithNothingToAsk)
    if not went or accepted ~= true then
        acceptPending = nil
        if went then
            LeaveOpen(mod, v, questID, "changed at the last read, or a function is missing")
        else
            AfterFailedCall(mod, KEY_ACCEPT, questID)
            if not Auto.Refused(KEY_ACCEPT) then LeaveOpen(mod, v, questID, "the call failed") end
        end
        return
    end
    Why(mod, "accept asked for " .. questID .. " " .. tostring(details))
    mod:After(CHECK_DELAY, function() CheckAccept(mod, p) end)
end

-- One frame after QUEST_DETAIL. Everything is read again here.
local function DetailStep(mod, t, questID)
    if t ~= token then
        Why(mod, "skipped detail page: another window event came first")
        return
    end
    if not PE:IsModuleEnabled(ACCEPT) or AcceptRefused() then return end
    if not Auto.CanAct() then
        Why(mod, "not acting: in a fight")
        return
    end
    if not Shown(QuestFrame) then
        Why(mod, "skipped detail page: the quest window is gone")
        return
    end
    local npc = PageGiver()
    if not npc then
        Why(mod, "skipped detail page: who gives it cannot be read")
        return
    end
    local v = Visit(npc)
    -- v.stopped: a hand-in not confirmed in time ends accepts for this visit too (on purpose).
    if v.stopped or v.acceptEnded then
        Why(mod, "skipped detail page: auto accept ended for this visit")
        return
    end
    local now = QuestID()
    if not now and not questID then
        LeaveOpen(mod, v, v.offered, "unreadable: quest ID")
        return
    end
    if now ~= questID then
        Why(mod, "skipped detail page: quest " .. Plain(questID) .. " at the event, " .. Plain(now) .. " now")
        return
    end
    if QA.tried[OfferKey(npc, now)] then
        Why(mod, "skipped " .. now .. ": left open at this NPC before")
        return
    end
    if v.done[now .. ":accept"] then return end -- the same page again: once
    if not HasRoom(v, now) then
        LeftTheRest(mod, v)
        return
    end
    AcceptStep(mod, v, now)
end

local function OnDetail(mod, _, startItem)
    token = token + 1
    local t = token
    if startItem ~= nil and (IsSecret(startItem) or startItem ~= 0) then
        -- A quest started from an item: the game hands it to the quest tracker's offer and shuts
        -- its window itself (QuestFrame.lua:47-52). Opened from there, it comes again without one.
        Why(mod, "detail page from an item: left to the game's tracker offer")
        return
    end
    local questID = QuestID()
    mod:After(0, function() DetailStep(mod, t, questID) end)
end

local function OnAccepted(mod, _, questID)
    if questID == nil or IsSecret(questID) then return end
    local lateKey = lateAccept[questID]
    if lateKey then
        -- Confirmed after the one-second check: no line (the moment has passed), only the mark goes.
        lateAccept[questID] = nil
        QA.tried[lateKey] = nil
        Why(mod, "accepted " .. questID .. " (confirmed late)")
        return
    end
    local p = acceptPending
    if not p or questID ~= p.id then return end
    acceptPending = nil
    Why(mod, "accepted " .. p.id)
    Auto.Say(mod, p.title and ("Accepted: " .. p.title) or "Accepted a quest.")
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

-- An offered quest auto accept may still open: not left open at this NPC, not opened this visit.
local function Untaken(v, id)
    return not QA.tried[OfferKey(v.npc, id)] and not v.done[id .. ":offer"] and not v.done[id .. ":accept"]
end

-- The first such quest of the gossip list: its quest ID (the argument C_GossipInfo.SelectAvailableQuest
-- takes, GossipFrameShared.lua:45-52). A third answer true: there is one, but the visit has no room.
local function GossipOffer(v)
    local list = Read(C_GossipInfo and C_GossipInfo.GetAvailableQuests)
    if IsSecret(list) or type(list) ~= "table" then return nil end
    for i = 1, MAX_LIST do
        local q = list[i]
        if q == nil then break end
        if type(q) == "table" and not IsSecret(q) then
            local id = Num(q.questID)
            if id and id > 0 and Untaken(v, id) then
                if not HasRoom(v, id) then return nil, nil, true end
                return id, id
            end
        end
    end
    return nil
end

-- The same for the greeting list (QuestFrame.lua:337, :393): its quest ID and its place in the list.
local function GreetingOffer(v)
    local n = Num(Read(GetNumAvailableQuests))
    if not n or n < 0 or n > MAX_LIST then return nil end
    for i = 1, n do
        local id = Num(select(5, Read(GetAvailableQuestInfo, i)))
        if id and id > 0 and Untaken(v, id) then
            if not HasRoom(v, id) then return nil, nil, true end
            return id, i
        end
    end
    return nil
end

-- Auto accept's pick, after the turn-ins found nothing to open.
local function OfferStep(gossip, v)
    local acceptMod = PE:GetModule(ACCEPT)
    local id, arg, full
    if gossip then id, arg, full = GossipOffer(v) else id, arg, full = GreetingOffer(v) end
    if full then
        LeftTheRest(acceptMod, v)
        return
    end
    if not id then return end
    local fn
    if gossip then
        fn = C_GossipInfo and C_GossipInfo.SelectAvailableQuest
    else
        fn = SelectAvailableQuest
    end
    if type(fn) ~= "function" then
        Why(acceptMod, "stop " .. id .. " reason=the game has no function to open it from this list")
        return
    end
    listPicked = true
    v.done[id .. ":offer"] = true
    v.offered = id
    CountAction(v, id)
    if Auto.Call(acceptMod, KEY_OFFER, fn, arg) then
        Why(acceptMod, "opened offer " .. id .. " from the list")
    else
        AfterFailedCall(acceptMod, KEY_OFFER, id)
    end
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
    -- A hand-in not confirmed in time ends this visit for both automations (on purpose).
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
    -- Then auto accept.
    if PE:IsModuleEnabled(ACCEPT) and not AcceptRefused() and not v.acceptEnded then
        OfferStep(gossip, v)
    end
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
    desc = "Hands in finished quests at the quest giver. A quest with a reward choice, or that takes gold or items, is left to you.",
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

PE:RegisterModule({
    key = ACCEPT,
    label = "Auto accept quests",
    desc = "Takes every quest an NPC offers, timed and escort quests included, without waiting for you to read it.",
    order = 101,
    tweak = true,
    experimental = true,

    -- Shown on the row once the game has refused one of its calls (until the next addon version).
    status = function() return AcceptRefusedText() end,

    OnEnable = function(mod)
        -- Switched on with a quest window open: nothing until the next one.
        token = token + 1
        listPicked, acceptPending = false, nil
        QA.RegisterList(mod)
        mod:RegisterEvent("QUEST_DETAIL", OnDetail)
        mod:RegisterEvent("QUEST_ACCEPTED", OnAccepted)
    end,

    OnDisable = function()
        token = token + 1
        listPicked, acceptPending = false, nil
    end,
})
