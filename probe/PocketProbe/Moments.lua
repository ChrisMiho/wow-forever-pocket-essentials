local ADDON_NAME, P = ...

-- Probe 0.11.0 (spec docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md, section 9): the
-- trials that wait for their moment. A vendor, a quest window, a group invite, a summon, a
-- duel request and a resurrection offer cannot be made by the probe, so Check everything arms
-- these six: each listens for its event and, the first time it arrives, looks once at what
-- can be read at that moment and which of the game's calls are there. Then it stops listening.
--
-- They only read. Nothing here accepts, declines, buys, sells, repairs, picks a quest or
-- answers a box: the functions that would are only looked for ("AcceptGroup there"), never
-- called. What is saved: classes ("readable", "secret", "nil"), yes or no for a plain
-- true / false, "shown" or "hidden" for a window or one of the game's boxes, and our own words.
-- Never a name, a text or a number from the game.
--
-- Armed is PocketProbeDB.check.armed (set by the Check everything tap, cleared by Start over);
-- a moment counts as met once its trial has a saved result. Nothing is registered while not
-- armed or once all six are met, and nothing here ticks: one short timer per event, so the
-- game's window or box is up when it is looked at.
-- 0.31.0 (review): the quest window's look is made only when a quest window is up or the talk
-- window has quests (QuestMoment); a talk with no quests, or a window already closed, is passed over.
--
-- Proof in Blizzard's source (forever branch, build 71091; paths under Interface/AddOns,
-- "Doc/" is Blizzard_APIDocumentationGenerated/):
--   MERCHANT_SHOW                               Doc/MerchantFrameDocumentation.lua:112
--   QUEST_DETAIL, QUEST_COMPLETE                Doc/QuestLogDocumentation.lua:1349, :1332
--   QUEST_PROGRESS, QUEST_GREETING              Doc/QuestOfferDocumentation.lua:97, :85
--   GOSSIP_SHOW                                 Doc/GossipInfoDocumentation.lua:277
--   PARTY_INVITE_REQUEST                        Doc/PartyInfoDocumentation.lua:767
--   CONFIRM_SUMMON                              Doc/UnitDocumentation.lua:3587
--   DUEL_REQUESTED                              Doc/DuelInfoDocumentation.lua:35
--   RESURRECT_REQUEST                           Doc/DeathInfoDocumentation.lua:163
--   CanMerchantRepair, GetRepairAllCost         Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua:988, MerchantFrame.xml:255
--   GetMerchantNumItems, BuyMerchantItem        Blizzard_UIPanels_Game/Vanilla/MerchantFrame.lua:163, :515
--                                               (another flavour's file: looked up first, asked through pcall)
--   C_MerchantFrame.GetNumJunkItems, IsSellAllJunkEnabled, SellAllJunkItems
--                                               Doc/MerchantFrameDocumentation.lua:53, :77, :86
--   GetMoney                                    Doc/PlayerScriptDocumentation.lua:642
--   GetQuestID                                  Blizzard_NewPlayerExperience/Blizzard_TutorialWatchers.lua:431
--   GetTitleText, GetNumQuestRewards            Blizzard_UIPanels_Game/Mainline/QuestInfo.lua:143, :646
--   GetNumQuestChoices                          Blizzard_NewPlayerExperience/Blizzard_TutorialWatchers.lua:450
--   IsQuestCompletable, QuestGetAutoAccept, GetQuestMoneyToGet
--                                               Blizzard_UIPanels_Game/Mainline/QuestFrame.lua:218, :55, :161
--   GetNumActiveQuests, GetNumAvailableQuests   Blizzard_UIPanels_Game/Mainline/QuestFrame.lua:336, :337
--   C_GossipInfo.GetNumAvailableQuests, GetNumActiveQuests, GetAvailableQuests, GetActiveQuests,
--   SelectAvailableQuest                        Doc/GossipInfoDocumentation.lua:100, :91, :33, :24, :187
--   AcceptQuest, CompleteQuest, GetQuestReward  Blizzard's own quest window calls them (Calls.lua lists the proof)
--   StaticPopup_Visible(which)                  Blizzard_StaticPopup/StaticPopup.lua:179
--   the boxes PARTY_INVITE, DUEL_REQUESTED, CONFIRM_SUMMON, RESURRECT, RESURRECT_NO_SICKNESS,
--   RESURRECT_NO_TIMER                          Blizzard_StaticPopup_Game/GameDialogDefs.lua:1309, :2031, :2453, :1159, :1196, :1232
--   IsInGroup, GetNumGroupMembers               Blizzard_DamageMeter/DamageMeter.lua:163, Blizzard_PVPUI/Mainline/Blizzard_PVPUI.lua:740
--   AcceptGroup, DeclineGroup, CancelDuel       Blizzard_StaticPopup_Game/GameDialogDefs.lua:1309, :2031
--   AcceptDuel                                  Blizzard_StaticPopup_Game/GameDialogDefs.lua:2037
--   C_SummonInfo.GetSummonConfirmTimeLeft, GetSummonConfirmSummoner, GetSummonConfirmAreaName,
--   GetSummonReason, ConfirmSummon, CancelSummon   Doc/SummonInfoDocumentation.lua:37, :28, :19, :46, :11
--   ResurrectGetOfferer, ResurrectHasSickness, ResurrectHasTimer, GetCorpseRecoveryDelay, AcceptResurrect
--                                               Doc/PlayerScriptDocumentation.lua:1628, :1637, :1646, :351, :18
--   DeclineResurrect                            Blizzard_StaticPopup_Game/GameDialogDefs.lua:1182
--   UnitIsDeadOrGhost                           Doc/UnitDocumentation.lua:1931
--   frame :RegisterEvent, :UnregisterEvent      Doc/SimpleFrameAPIDocumentation.lua (as Run.lua and Watch.lua use them)

local type, ipairs, pairs, pcall, select, next = type, ipairs, pairs, pcall, select, next
local tconcat = table.concat
local Find, IsSecret, Log, Guard, Add = P.Find, P.IsSecret, P.Log, P.Guard, P.Add

local AREA = "Situations"
local DELAY = 0.5           -- seconds after the event, so the game's window or box is up

---------------------------------------------------------------------------
-- What a moment writes down
---------------------------------------------------------------------------

local function Sheet()
    return { parts = {}, secret = false, readable = false }
end

local function Say(s, text)
    s.parts[#s.parts + 1] = text
end

-- One value by its class; a plain true / false also by "yes" / "no".
local function Put(s, word, v)
    local class = P.Class(v)
    if class == "secret" then s.secret = true elseif class == "readable" then s.readable = true end
    local text = word .. " " .. class
    if class == "readable" and type(v) == "boolean" then text = word .. " " .. (v and "yes" or "no") end
    Say(s, text)
end

-- One game call inside pcall: its answer (the one at `pick`, the first unless given) is written down.
local function Ask(s, word, name, pick, ...)
    local fn = Find(name)
    if type(fn) ~= "function" then return Say(s, word .. ": " .. name .. " missing") end
    local res = { pcall(fn, ...) }
    if not res[1] then return Say(s, word .. " raised") end
    Put(s, word, res[(pick or 1) + 1])
end

-- Which of the calls that would act are on this client. Looked for, never called.
local function There(s, names)
    local found, lacking = {}, {}
    for _, name in ipairs(names) do
        if type(Find(name)) == "function" then found[#found + 1] = name else lacking[#lacking + 1] = name end
    end
    if #found > 0 then Say(s, "there, not called: " .. tconcat(found, ", ")) end
    if #lacking > 0 then Say(s, "not on this client: " .. tconcat(lacking, ", ")) end
end

-- One of the game's boxes: shown or hidden.
local function Box(s, which)
    local fn = Find("StaticPopup_Visible")
    if type(fn) ~= "function" then return Say(s, "the box " .. which .. " cannot be asked about") end
    local ok, v = pcall(fn, which)
    if not ok or IsSecret(v) then return Say(s, "the box " .. which .. " unreadable") end
    s.readable = true           -- whether the box is up could be read
    Say(s, "the box " .. which .. " " .. ((v ~= nil and v ~= false) and "shown" or "hidden"))
end

-- A window of the game's by its global name: shown or hidden.
local function Window(s, name)
    local frame = Find(name)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return Say(s, name .. " not there") end
    local ok, v = pcall(frame.IsShown, frame)
    if not ok or IsSecret(v) then return Say(s, name .. " unreadable") end
    s.readable = true
    Say(s, name .. " " .. (v and "shown" or "hidden"))
end

-- 0.31.0 (review): is this the quest window's moment? GOSSIP_SHOW also comes at every innkeeper and
-- flight master, and a window can close within the short wait, so the look is made only when
-- the quest window is plainly shown or the talk window offers or takes quests (the same reads the
-- look itself makes, each in pcall; proof in the list at the top of this file). A hidden answer
-- counts as yes: that it cannot be read is what the look is there to write down. Anything else:
-- not now, and the moment keeps waiting.
local function QuestMoment()
    local window = Find("QuestFrame")
    if type(window) == "table" and type(window.IsShown) == "function" then
        local ok, v = pcall(window.IsShown, window)
        if ok and (IsSecret(v) or v == true) then return true end
    end
    for _, name in ipairs({ "C_GossipInfo.GetNumAvailableQuests", "C_GossipInfo.GetNumActiveQuests",
        "C_GossipInfo.GetAvailableQuests", "C_GossipInfo.GetActiveQuests" }) do
        local fn = Find(name)
        if type(fn) == "function" then
            local ok, v = pcall(fn)
            if ok then
                if IsSecret(v) then return true end
                if type(v) == "number" and v > 0 then return true end
                if type(v) == "table" and next(v) ~= nil then return true end
            end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- The six moments
---------------------------------------------------------------------------

local MOMENTS = {
    {
        id = "sit.vendor", word = "vendor", label = "At a vendor: what can be read and which calls are there (buys, sells and repairs nothing)",
        events = { "MERCHANT_SHOW" },
        read = function(s)
            Window(s, "MerchantFrame")
            Ask(s, "can repair", "CanMerchantRepair")
            Ask(s, "repair cost", "GetRepairAllCost")
            Ask(s, "repair possible", "GetRepairAllCost", 2)
            Ask(s, "items for sale", "GetMerchantNumItems")
            Ask(s, "junk to sell", "C_MerchantFrame.GetNumJunkItems")
            Ask(s, "sell all junk offered", "C_MerchantFrame.IsSellAllJunkEnabled")
            Ask(s, "money", "GetMoney")
            There(s, { "RepairAllItems", "C_MerchantFrame.SellAllJunkItems", "C_Container.UseContainerItem", "BuyMerchantItem" })
        end,
    },
    {
        id = "sit.quest", word = "quest window", label = "At a quest window: what can be read and which calls are there (accepts and hands in nothing)",
        events = { "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING", "GOSSIP_SHOW" },
        ready = QuestMoment,
        read = function(s)
            Window(s, "QuestFrame")
            Window(s, "GossipFrame")
            Ask(s, "quest number", "GetQuestID")
            Ask(s, "title", "GetTitleText")
            Ask(s, "rewards to pick from", "GetNumQuestChoices")
            Ask(s, "rewards", "GetNumQuestRewards")
            Ask(s, "can be handed in", "IsQuestCompletable")
            Ask(s, "accepts by itself", "QuestGetAutoAccept")
            Ask(s, "money asked", "GetQuestMoneyToGet")
            Ask(s, "quests offered here", "GetNumAvailableQuests")
            Ask(s, "quests to hand in here", "GetNumActiveQuests")
            Ask(s, "talk: quests offered", "C_GossipInfo.GetNumAvailableQuests")
            Ask(s, "talk: quests to hand in", "C_GossipInfo.GetNumActiveQuests")
            Ask(s, "talk: the offered list", "C_GossipInfo.GetAvailableQuests")
            Ask(s, "talk: the hand-in list", "C_GossipInfo.GetActiveQuests")
            There(s, { "AcceptQuest", "CompleteQuest", "GetQuestReward", "C_GossipInfo.SelectAvailableQuest",
                "C_GossipInfo.SelectActiveQuest" })
        end,
    },
    {
        id = "sit.invite", word = "invite", label = "At a group invite: what can be read and which calls are there (answers nothing)",
        events = { "PARTY_INVITE_REQUEST" },
        read = function(s)
            Box(s, "PARTY_INVITE")
            Ask(s, "in a group", "IsInGroup")
            Ask(s, "group size", "GetNumGroupMembers")
            There(s, { "AcceptGroup", "DeclineGroup" })
        end,
    },
    {
        id = "sit.summon", word = "summon", label = "At a summon: what can be read and which calls are there (answers nothing)",
        events = { "CONFIRM_SUMMON" },
        read = function(s)
            Box(s, "CONFIRM_SUMMON")
            Ask(s, "time left", "C_SummonInfo.GetSummonConfirmTimeLeft")
            Ask(s, "who summons", "C_SummonInfo.GetSummonConfirmSummoner")
            Ask(s, "where to", "C_SummonInfo.GetSummonConfirmAreaName")
            Ask(s, "why", "C_SummonInfo.GetSummonReason")
            There(s, { "C_SummonInfo.ConfirmSummon", "C_SummonInfo.CancelSummon" })
        end,
    },
    {
        id = "sit.duel", word = "duel", label = "At a duel request: what can be read and which calls are there (answers nothing)",
        events = { "DUEL_REQUESTED" },
        read = function(s)
            Box(s, "DUEL_REQUESTED")
            There(s, { "AcceptDuel", "CancelDuel" })
        end,
    },
    {
        id = "sit.res", word = "resurrection", label = "At a resurrection offer: what can be read and which calls are there (answers nothing)",
        events = { "RESURRECT_REQUEST" },
        read = function(s)
            for _, which in ipairs({ "RESURRECT", "RESURRECT_NO_SICKNESS", "RESURRECT_NO_TIMER" }) do Box(s, which) end
            Ask(s, "who offers", "ResurrectGetOfferer")
            Ask(s, "with sickness", "ResurrectHasSickness")
            Ask(s, "with a wait", "ResurrectHasTimer")
            Ask(s, "wait before the body", "GetCorpseRecoveryDelay")
            Ask(s, "dead or ghost", "UnitIsDeadOrGhost", 1, "player")
            There(s, { "AcceptResurrect", "DeclineResurrect" })
        end,
    },
}
P.moments = MOMENTS

for _, m in ipairs(MOMENTS) do
    m.on = {}
    for _, event in ipairs(m.events) do m.on[event] = true end
    -- event = true: never in a pass, never from a Run button (Run.lua); no row on the panel.
    Add({ id = m.id, area = AREA, label = m.label, kind = "info", event = true, noRow = true })
end

---------------------------------------------------------------------------
-- Listening
---------------------------------------------------------------------------

local frame = CreateFrame("Frame", nil, UIParent)
local registered = {}       -- [event] = true while the frame listens for it
local pending = {}          -- [moment id] = true while its look is on its short timer
local waitedLogged = {}     -- [moment id] = true once "still waiting" was logged this session

local function Armed()
    local db = P.db
    return db ~= nil and type(db.check) == "table" and db.check.armed == true
end

local function Met(m)
    local db = P.db
    local row = db and db.results[m.id]
    return type(row) == "table" and next(row) ~= nil
end

-- Listens for what is still waited for and for nothing else.
local function Listen()
    local want = {}
    if Armed() then
        for _, m in ipairs(MOMENTS) do
            if not Met(m) then
                for _, event in ipairs(m.events) do want[event] = true end
            end
        end
    end
    for event in pairs(registered) do
        if not want[event] then
            pcall(frame.UnregisterEvent, frame, event)
            registered[event] = nil
        end
    end
    for event in pairs(want) do
        if not registered[event] then
            -- A client without the event raises an error on registering it.
            if pcall(frame.RegisterEvent, frame, event) then
                registered[event] = true
            else
                Log("event not on this client: " .. event)
            end
        end
    end
end

-- The classes of an event's values, by position ("1 readable, 2 secret"): never the values.
local function PayloadClasses(...)
    local n = select("#", ...)
    if n == 0 then return "none" end
    local parts = {}
    for i = 1, n do parts[i] = i .. " " .. P.Class((select(i, ...))) end
    return tconcat(parts, ", ")
end

local function Look(m, event, payload)
    pending[m.id] = nil
    if not Armed() or Met(m) then return Listen() end
    -- 0.31.0 (review): not this moment after all (m.ready): nothing is written down, and it
    -- keeps listening for the next event. One log line a session says so.
    if m.ready then
        local ok, yes = pcall(m.ready)
        if ok and not yes then
            if not waitedLogged[m.id] then
                waitedLogged[m.id] = true
                Log(m.word .. ": not there at " .. event .. ", still waiting")
            end
            return
        end
    end
    local s = Sheet()
    Say(s, "came with " .. event)
    Say(s, "the event's values: " .. payload)
    -- Watched like a trial (Run.lua): a refusal by the game is pinned on this trial.
    local _, _, sig = P.Watched(m.id, function() m.read(s) end)
    local key, facts = P.Situation("auto")
    P.EnsureSituation(key, facts)
    local result = s.secret and "secret" or (s.readable and "readable" or "nil")
    if sig then
        result = (sig.kind == "error") and "error" or sig.kind
        Say(s, "stopped by: " .. P.Plain(sig.message or sig.func or sig.kind, 120))
    end
    P.Record(m.id, key, result, { message = tconcat(s.parts, "; "), func = sig and sig.func, stack = sig and sig.stack, keep = true })
    Listen()
    if P.CheckStatusNow then P.CheckStatusNow() end
end

frame:SetScript("OnEvent", Guard(function(_, event, ...)
    if not Armed() then return Listen() end
    local payload = PayloadClasses(...)
    for _, m in ipairs(MOMENTS) do
        if m.on[event] and not pending[m.id] and not Met(m) then
            pending[m.id] = true
            local after = Find("C_Timer.After")
            if type(after) == "function" then
                after(DELAY, Guard(function() Look(m, event, payload) end))
            else
                Look(m, event, payload)
            end
        end
    end
end))

---------------------------------------------------------------------------
-- For Run.lua and the panel
---------------------------------------------------------------------------

-- Check everything was tapped: the six wait from now on (also over reloads).
function P.MomentsArm()
    if not P.db then return end
    if type(P.db.check) ~= "table" then P.db.check = {} end
    if P.db.check.armed ~= true then Log("situations armed") end
    P.db.check.armed = true
    Listen()
end

-- Start over: nothing waits any more (what was saved is kept).
function P.MomentsDisarm()
    if not P.db or type(P.db.check) ~= "table" then return end
    if P.db.check.armed then Log("situations no longer waited for") end
    P.db.check.armed = false
    Listen()
end

-- At load, and after the saved results were cleared.
function P.MomentsLoad()
    if P.db then Listen() end
end

-- "vendor, quest window": what is still waited for, or nil (not armed, or all met).
function P.MomentsWaiting()
    if not Armed() then return nil end
    local words = {}
    for _, m in ipairs(MOMENTS) do
        if not Met(m) then words[#words + 1] = m.word end
    end
    if #words == 0 then return nil end
    return tconcat(words, ", ")
end

-- The events listened for right now, sorted (for the offline tests).
function P.MomentsListening()
    local out = {}
    for event in pairs(registered) do out[#out + 1] = event end
    table.sort(out)
    return out
end

-- The "May an addon call ...?" trials (Calls.lua) that have no answer yet, by the name of
-- their function. They really act, so each stays behind its own button on the Game calls tab.
function P.CallsLeft()
    local db, names = P.db, {}
    if not db then return names end
    for _, t in ipairs(P.trials) do
        if t.callTest then
            local row = db.results[t.id]
            if not (type(row) == "table" and next(row) ~= nil) then
                names[#names + 1] = (type(t.label) == "string" and t.label:match("call ([%w_]+)%?")) or t.id
            end
        end
    end
    return names
end

-- One sentence for the panel's status line: "Own buttons, Game calls tab: A, B and 3 more."
-- or nil when all nine are answered. `room` is how many letters it may take.
function P.CallsLeftText(room)
    local names = P.CallsLeft()
    if #names == 0 then return nil end
    local head, shown = "Own buttons, Game calls tab: ", {}
    room = (room or 160) - #head
    for i, name in ipairs(names) do
        local rest = #names - i
        local tail = rest > 0 and (" and " .. rest .. " more") or ""
        local text = tconcat(shown, ", ") .. (#shown > 0 and ", " or "") .. name
        if #text + #tail > room and #shown > 0 then break end
        shown[#shown + 1] = name
    end
    local rest = #names - #shown
    return head .. tconcat(shown, ", ") .. (rest > 0 and (" and " .. rest .. " more") or "") .. "."
end
