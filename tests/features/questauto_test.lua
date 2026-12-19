-- Rules for "Auto turn-in" (QuestAuto.lua, module questTurnIn).
-- Source: docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md, "Automation rules"
-- 1-9 and section 1 (the stop table); the plan's Task 3. The quest giver is the stand-in's
-- (tests/lib/fakeclient.lua, c:questGiver). Each test names the rule it checks.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local QUEST_ITEM, TRADE_GOODS = 12, 7 -- Enum.ItemClass (ItemConstantsDocumentation.lua:283, :288)
local KEYS = { "questTurnIn:select", "questTurnIn:complete", "questTurnIn:reward" }
local EVENTS = { "GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_GREETING", "QUEST_PROGRESS", "QUEST_COMPLETE",
    "QUEST_FINISHED", "QUEST_TURNED_IN" }
-- Every call that acts on the quest giver's window.
local ACTS = { GetQuestReward = true, CompleteQuest = true, SelectActiveQuest = true,
    ["C_GossipInfo.SelectActiveQuest"] = true }

local function quest(id, page, extra)
    local q = { id = id, title = "Quest " .. id, complete = true, page = page or {} }
    for k, v in pairs(extra or {}) do q[k] = v end
    return q
end

-- opts.giver: the c:questGiver table; opts.on: the switches (default Auto turn-in); opts.setup(c).
local function giver(opts)
    opts = opts or {}
    local c, PE = T.new({ on = opts.on or { "questTurnIn" }, setup = function(c)
        local def = opts.giver or {}
        if def.freeSlots == nil then def.freeSlots = 10 end
        c:questGiver(def)
        if opts.setup then opts.setup(c) end
    end })
    return c, PE, c.world.questGiver
end

-- The acting calls, in order: { name, first argument }.
local function acts(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if ACTS[call.name] then out[#out + 1] = { call.name, call.args[1] } end
    end
    return out
end

local function count(c, name) return #c:callsTo(name) end

local function debugLines(c, key)
    local out = {}
    local prefix = " " .. key .. ": "
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local at = line:find(prefix, 1, true)
        if at and at <= 14 then out[#out + 1] = line:sub(at + #prefix) end
    end
    return out
end

-- Rule 9: nothing of the game's window is shown, hidden or set by us.
local function leftAlone(c)
    for _, call in ipairs(c.calls) do
        check(not call.name:find("^QuestFrame:") and not call.name:find("^GossipFrame:"),
            "the addon touched the game's window: " .. call.name)
    end
end

---------------------------------------------------------------------------
-- Reward page
---------------------------------------------------------------------------

-- Spec §1 stop table, reward rows. Each case: name, page (or function(c) -> page), freeSlots,
-- prep(c) after login, expected GetQuestReward calls, expected chat lines.
local BAGS = "Bags full: hand this one in yourself."
local NO_BAGS = "Could not check your bags: hand this one in yourself."
local REWARD_CASES = {
    { "one choice (the game would pick it)", { choices = 1 }, nil, nil, 0 },
    { "two choices", { choices = 2 }, nil, nil, 0 },
    { "five choices", { choices = 5 }, nil, nil, 0 },
    { "no choice, no gold, room in the bags", { choices = 0, money = 0, rewards = 1 }, 10, nil, 1 },
    { "takes gold", { money = 500 }, nil, nil, 0 },
    { "choices secret", function(c) return { choices = c:secret(0) } end, nil, nil, 0 },
    { "choices nil", {}, nil, function(c) c.env.GetNumQuestChoices = function() return nil end end, 0 },
    { "choices a string", { choices = "0" }, nil, nil, 0 },
    { "GetNumQuestChoices missing", {}, nil, function(c) c.env.GetNumQuestChoices = nil end, 0 },
    { "money secret", function(c) return { money = c:secret(0) } end, nil, nil, 0 },
    { "two reward items, one free slot", { rewards = 2 }, 1, nil, 0, { BAGS } },
    { "two reward items, two free slots", { rewards = 2 }, 2, nil, 1 },
    { "free slots unreadable", function(c) c.world.questGiver.freeSlots = c:secret(9) return { rewards = 1 } end, nil, nil, 0, { NO_BAGS } },
    { "reward item count unreadable", function(c) return { rewards = c:secret(1) } end, 10, nil, 0, { NO_BAGS } },
    { "no reward items, bags full", { rewards = 0 }, 0, nil, 1 },
}

test("test_reward_page_stop_reasons", function()
    for _, case in ipairs(REWARD_CASES) do
        local name, page, slots, prep, want, lines = case[1], case[2], case[3], case[4], case[5], case[6]
        local q = quest(101)
        local c, PE = giver({ giver = { freeSlots = slots or 10, quests = { q } } })
        if type(page) == "function" then page = page(c) end
        q.page = page
        if prep then prep(c) end
        c:openQuestPage("reward", q)
        c:advance(0.5)
        local calls = c:callsTo("GetQuestReward")
        eq(#calls, want, name .. ": GetQuestReward calls")
        for _, call in ipairs(calls) do eq(call.args[1], 0, name .. ": GetQuestReward's argument") end
        eq(count(c, "CompleteQuest") + count(c, "C_GossipInfo.SelectActiveQuest"), 0, name .. ": other calls")
        if lines then eq(T.chatLines(c), lines, name .. ": chat") end
        leftAlone(c)
        check(#PE.errors == 0, name .. ": an error was logged")
        c:assertClean(name)
    end
end)

-- Ruling: GetQuestReward only right after GetNumQuestChoices read 0 in the same callback.
test("reward: the choice count read 0 at the event and 2 when acting: no hand-in", function()
    local q = quest(102)
    local c = giver({ giver = { quests = { q } } })
    c:openQuestPage("reward", q)
    q.page.choices = 2 -- changed before the next frame
    c:advance(0.5)
    eq(count(c, "GetQuestReward"), 0)
end)

test("reward: the count is read again right before the call; a change at that last read stops it", function()
    local q = quest(103)
    local c = giver({ giver = { quests = { q } } })
    local reads = 0
    c.env.GetNumQuestChoices = function() reads = reads + 1 return reads >= 2 and 2 or 0 end
    c:openQuestPage("reward", q)
    c:advance(0.5)
    check(reads >= 2, "the choice count was read only " .. reads .. " time(s)")
    eq(count(c, "GetQuestReward"), 0)
end)

test("test_reward_page_without_progress_event", function()
    local q = quest(104)
    local c = giver({ giver = { quests = { q } } })
    c:openQuestPage("reward", q)
    c:advance(0.5)
    eq(acts(c), { { "GetQuestReward", 0 } })
end)

test("reward: no NPC (the tracker's completion popup, a quest from an item): nothing", function()
    local q = quest(105)
    local c = giver({ giver = { noGuid = true, quests = { q } } })
    c:openQuestPage("reward", q)
    c:advance(0.5)
    eq(acts(c), {})
end)

test("reward: a secret NPC id or quest id: nothing", function()
    local q = quest(106)
    local c = giver({ giver = { quests = { q } } })
    c.world.questGiver.guid = c:secret("Creature-0-1-2-3-100-0000000001")
    c:openQuestPage("reward", q)
    c:advance(0.5)
    eq(acts(c), {})
    local q2 = quest(107)
    local c2 = giver({ giver = { quests = { q2 } } })
    q2.id = c2:secret(107)
    c2:openQuestPage("reward", q2)
    c2:advance(0.5)
    eq(acts(c2), {})
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- Progress page
---------------------------------------------------------------------------

local PROGRESS_CASES = {
    { "not completable", { completable = false }, 0 },
    { "completable secret", function(c) return { completable = c:secret(true) } end, 0 },
    { "takes gold", { money = 100 }, 0 },
    { "takes currency", { currencies = 1 }, 0 },
    { "a required item that is not a quest item", { items = { { link = "|Hitem:1|h", classID = QUEST_ITEM },
        { link = "|Hitem:2|h", classID = TRADE_GOODS } } }, 0 },
    { "a required item whose link is nil", { items = { { link = nil, classID = QUEST_ITEM } } }, 0 },
    { "a required item whose class is unreadable", function(c)
        return { items = { { link = "|Hitem:3|h", classID = c:secret(QUEST_ITEM) } } } end, 0 },
    { "item count unreadable", function(c) return { numItems = c:secret(0) } end, 0 },
    { "nothing required", {}, 1 },
    { "only quest items", { items = { { link = "|Hitem:4|h", classID = QUEST_ITEM },
        { link = "|Hitem:5|h", classID = QUEST_ITEM } } }, 1 },
}

test("test_progress_page_stop_reasons", function()
    for _, case in ipairs(PROGRESS_CASES) do
        local name, page, want = case[1], case[2], case[3]
        local q = quest(201)
        local c, PE = giver({ giver = { quests = { q } } })
        if type(page) == "function" then page = page(c) end
        q.page = page
        c:openQuestPage("progress", q)
        c:advance(0.5)
        eq(count(c, "CompleteQuest"), want, name .. ": CompleteQuest calls")
        eq(count(c, "GetQuestReward"), 0, name .. ": GetQuestReward on a progress page")
        leftAlone(c)
        check(#PE.errors == 0, name .. ": an error was logged")
        c:assertClean(name)
    end
end)

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

test("test_list_picks_first_complete_once_per_opening", function()
    local c = giver({ giver = { quests = { quest(301, nil, { complete = false }), quest(302, nil, { ignored = true }),
        quest(303), quest(304) } } })
    c:talkToQuestGiver()
    c:advance(0.5)
    eq(acts(c), { { "C_GossipInfo.SelectActiveQuest", 303 } })
    c:fire("GOSSIP_SHOW", nil) -- the same window again, not closed in between
    c:advance(0.5)
    eq(acts(c), { { "C_GossipInfo.SelectActiveQuest", 303 } }, "a second pick in one opening")

    -- The greeting window (QuestFrame's list) picks by place in the list.
    local g = giver({ giver = { kind = "greeting", quests = { quest(311, nil, { complete = false }), quest(312) } } })
    g:talkToQuestGiver()
    g:advance(0.5)
    eq(acts(g), { { "SelectActiveQuest", 2 } })
    leftAlone(g)
    g:assertClean()
end)

test("list: a secret completion or quest id is not picked", function()
    local c = giver({ giver = { quests = { quest(321), quest(322) } } })
    local qg = c.world.questGiver
    qg.quests[1].complete = c:secret(true)
    c:talkToQuestGiver()
    c:advance(0.5)
    eq(acts(c), { { "C_GossipInfo.SelectActiveQuest", 322 } })
    c:assertClean()
end)

test("list: the gossip select function missing is a stop, never the greeting one", function()
    local c, PE = giver({ giver = { quests = { quest(325) } } })
    local real = c.env.C_GossipInfo
    c.env.C_GossipInfo = { GetActiveQuests = real.GetActiveQuests }
    c:talkToQuestGiver()
    c:advance(0.5)
    eq(acts(c), {}, "a select call was made")
    eq(#PE.errors, 0)
    -- And the gossip window missing reads as not shown, not as the quest window.
    local c2 = giver({ giver = { quests = { quest(326) } } })
    c2.env.QuestFrame:Show()
    c2:talkToQuestGiver()
    c2.env.GossipFrame = nil
    c2:advance(0.5)
    eq(acts(c2), {})
    c2:assertClean()
end)

test("test_custom_gossip_window_is_left_alone", function()
    local c = giver({ giver = { textureKit = "npe-guide", quests = { quest(331) } } })
    c:talkToQuestGiver()
    c:advance(0.5)
    eq(acts(c), {})
    c:assertClean()
end)

test("test_never_in_a_fight", function()
    local q = quest(341)
    local c = giver({ giver = { quests = { q } } })
    c:enterCombat()
    c:talkToQuestGiver()
    c:advance(0.5)
    c:openQuestPage("progress", q)
    c:advance(0.5)
    c:openQuestPage("reward", q)
    c:advance(0.5)
    c:leaveCombat()
    c:advance(2)
    eq(acts(c), {}, "acted in a fight, or after it without a new window")
    -- The game's combat restriction alone counts as a fight too.
    local q2 = quest(342)
    local c2 = giver({ giver = { quests = { q2 } } })
    c2.world.combatRestricted = true
    c2:openQuestPage("reward", q2)
    c2:advance(0.5)
    eq(acts(c2), {})
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- Once per NPC and quest; five per visit
---------------------------------------------------------------------------

test("test_once_per_npc_and_quest_for_the_session", function()
    local choosy, plain = quest(401, { choices = 2 }), quest(402)
    local c = giver({ giver = { react = true, quests = { choosy, plain } } })
    c:openQuestPage("reward", choosy)
    c:advance(0.5)
    eq(acts(c), {}, "stopped quest handed in")
    c:closeQuestGiver()
    c:advance(30) -- a new visit
    c:talkToQuestGiver()
    c:advance(0.5)
    eq(acts(c)[1], { "C_GossipInfo.SelectActiveQuest", 402 }, "the stopped quest was opened again")
    c:advance(3)
    eq(count(c, "C_GossipInfo.SelectActiveQuest"), 1, "the stopped quest was picked after the other")
    -- Opened by the player: still left alone, though it would now pass every rule.
    choosy.page.choices = 0
    c:openQuestPage("reward", choosy)
    c:advance(0.5)
    eq(count(c, "GetQuestReward"), 1)
    -- The same at a quest stopped for another reason that then goes away: a plain quest, stopped on
    -- full bags, opened again with room: not handed in at this NPC this session.
    local bagged = quest(403, { rewards = 2 })
    local c2 = giver({ giver = { freeSlots = 1, quests = { bagged } } })
    c2:openQuestPage("reward", bagged)
    c2:advance(0.5)
    eq(T.chatLines(c2), { BAGS })
    c2.world.questGiver.freeSlots = 10
    c2:closeQuestGiver()
    c2:advance(30)
    c2:openQuestPage("reward", bagged)
    c2:advance(0.5)
    eq(count(c2, "GetQuestReward"), 0, "a quest stopped at this NPC was handed in later the same session")
    c2:assertClean()
end)

test("test_five_actions_per_visit", function()
    local quests = {}
    for i = 1, 7 do quests[i] = quest(410 + i) end
    local c = giver({ giver = { react = true, quests = quests } })
    c:talkToQuestGiver()
    c:advance(20)
    eq(count(c, "GetQuestReward"), 5)
    eq(count(c, "C_GossipInfo.SelectActiveQuest"), 5)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Timers, events twice, the window changing
---------------------------------------------------------------------------

test("test_stale_timer_on_another_page_does_nothing", function()
    local a, b = quest(501), quest(502)
    local c = giver({ giver = { quests = { a, b } } })
    c:openQuestPage("reward", a)
    c:swapQuestOnPage(b) -- the window now shows quest B; no event
    c:advance(0.5)
    eq(acts(c), {})
    -- The window closed before the next frame: nothing either.
    local q = quest(503)
    local c2 = giver({ giver = { quests = { q } } })
    c2:openQuestPage("reward", q)
    c2:closeQuestGiver()
    c2:advance(0.5)
    eq(acts(c2), {})
    c2:assertClean()
end)

test("test_event_twice_acts_once", function()
    local q = quest(511)
    local c = giver({ giver = { quests = { q } } })
    c:openQuestPage("reward", q)
    c:fire("QUEST_COMPLETE")
    c:advance(0.5)
    c:fire("QUEST_COMPLETE")
    c:advance(0.5)
    eq(count(c, "GetQuestReward"), 1)
    local p = quest(512)
    local c2 = giver({ giver = { quests = { p } } })
    c2:openQuestPage("progress", p)
    c2:advance(0.5)
    c2:fire("QUEST_PROGRESS")
    c2:advance(0.5)
    eq(count(c2, "CompleteQuest"), 1)
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- After the call
---------------------------------------------------------------------------

test("test_hand_in_not_through_stops_for_visit", function()
    local a, b = quest(601), quest(602)
    local c, PE = giver({ giver = { quests = { a, b } } }) -- react off: the game does nothing
    PE:SetDebug(true)
    c:openQuestPage("reward", a)
    c:advance(1.5)
    eq(count(c, "GetQuestReward"), 1)
    local lines = {}
    for _, line in ipairs(debugLines(c, "questTurnIn")) do
        if line:find("not confirmed", 1, true) then lines[#lines + 1] = line end
    end
    eq(#lines, 1, "the not-through debug line")
    c:openQuestPage("reward", a)
    c:advance(1.5)
    c:openQuestPage("reward", b)
    c:advance(1.5)
    eq(count(c, "GetQuestReward"), 1, "tried again in the same visit")
    for _, key in ipairs(KEYS) do check(not PE.Auto.Refused(key), key .. " marked refused") end
    eq(T.chatLines(c), {}, "something was said")
    -- Tried once: a later visit, with the player opening the page again, does not try again.
    c:closeQuestGiver()
    c:advance(30)
    c:openQuestPage("reward", a)
    c:advance(1.5)
    eq(count(c, "GetQuestReward"), 1, "tried again at a later visit")
    c:assertClean()
end)

test("hand-in: a confirmation after the one-second check lets the quest be handed in again later", function()
    local a = quest(611)
    local c, PE = giver({ giver = { quests = { a } } })
    c:openQuestPage("reward", a)
    c:advance(1.5) -- not confirmed in time: the visit stops
    eq(count(c, "GetQuestReward"), 1)
    c:fire("QUEST_TURNED_IN", 611, 0, 0) -- the game confirms late
    eq(T.chatLines(c), {}, "a late line")
    c:closeQuestGiver()
    c:advance(30)
    c:openQuestPage("reward", a) -- picked up again, finished again
    c:advance(0.5)
    eq(count(c, "GetQuestReward"), 2, "the quest was not handed in again")
    -- Gone from the log within the second, with no event: the same.
    local b = quest(612)
    local c2 = giver({ giver = { quests = { b } } })
    c2:openQuestPage("reward", b)
    c2:advance(0.5)
    c2.world.questLog.quests = {}
    c2:advance(1)
    c2:closeQuestGiver()
    c2:advance(30)
    c2:openQuestPage("reward", b)
    c2:advance(0.5)
    eq(count(c2, "GetQuestReward"), 2)
    c2:assertClean()
end)

-- The reasons themselves (the debug log's reason=), read on an open page.
test("reasons: QA.RewardReason and QA.TurnInReason name the rule", function()
    local cases = {
        { "reward", { choices = 1 }, "reward choice" },
        { "reward", { money = 5 }, "takes gold" },
        { "reward", { rewards = 3 }, "bags full", 2 },
        { "reward", { rewards = "3" }, "unreadable: reward items" },
        { "reward", {}, nil },
        { "progress", { completable = false }, "not completable" },
        { "progress", { currencies = 2 }, "takes currency" },
        { "progress", { items = { { link = "x", classID = TRADE_GOODS } } }, "takes an item that is not a quest item" },
        { "progress", {}, nil },
    }
    for _, case in ipairs(cases) do
        local q = quest(1001, case[2])
        local c, PE = giver({ on = {}, giver = { freeSlots = case[4] or 10, quests = { q } } })
        c:openQuestPage(case[1], q)
        local QA = PE.QuestAuto
        local reason = (case[1] == "reward" and QA.RewardReason or QA.TurnInReason)()
        eq(reason, case[3], case[1] .. " " .. T.show(case[2]))
    end
end)

local REFUSALS = {
    { "questTurnIn:select", "C_GossipInfo.SelectActiveQuest", function(c) c:talkToQuestGiver() end },
    { "questTurnIn:complete", "CompleteQuest", function(c, q) c:openQuestPage("progress", q) end },
    { "questTurnIn:reward", "GetQuestReward", function(c, q) c:openQuestPage("reward", q) end },
}

test("test_refused_call_is_remembered", function()
    for _, case in ipairs(REFUSALS) do
        local key, fn, open = case[1], case[2], case[3]
        local q, other = quest(701), quest(702)
        local c, PE = giver({ giver = { refuse = { [case[2]] = true }, quests = { q, other } } })
        open(c, q)
        c:advance(0.5)
        eq(count(c, fn), 1, key .. ": the call")
        check(PE.Auto.Refused(key), key .. " not remembered")
        eq(T.chatLines(c), { "Auto turn-in: the game does not allow this here." }, key .. ": chat")
        eq(PE:GetModule("questTurnIn"):status(), "Stopped: the game refused it. It tries again after the next Pocket Essentials update.")
        local before = #acts(c)
        c:closeQuestGiver()
        c:advance(30)
        c:talkToQuestGiver()
        c:advance(0.5)
        c:openQuestPage("progress", other)
        c:advance(0.5)
        c:openQuestPage("reward", other)
        c:advance(0.5)
        eq(#acts(c), before, key .. ": acted after a refusal")
        eq(#T.chatLines(c), 1, key .. ": another line")
        eq(PE.db.autoRefused[key], PE.AddonVersion(), key .. ": not in the saved settings")
    end
end)

---------------------------------------------------------------------------
-- Switch
---------------------------------------------------------------------------

local function held(c, event)
    for _, f in ipairs(c:_eventOrder(event)) do
        if c._state(f).events[event] then return true end
    end
    return false
end

test("test_off_registers_nothing", function()
    local q = quest(801)
    local c, PE = giver({ on = {}, giver = { quests = { q } } })
    for _, e in ipairs(EVENTS) do check(not held(c, e), e .. " held while Off") end
    c:talkToQuestGiver()
    c:advance(0.5)
    c:openQuestPage("reward", q)
    c:advance(0.5)
    eq(acts(c), {})
    PE:SetModuleEnabled("questTurnIn", true)
    for _, e in ipairs(EVENTS) do check(held(c, e), e .. " not held while On") end
    PE:SetModuleEnabled("questTurnIn", false)
    for _, e in ipairs(EVENTS) do check(not held(c, e), e .. " still held after Off") end
    c:assertClean()
end)

test("test_switch_off_with_timer_pending_does_nothing", function()
    local q = quest(811)
    local c, PE = giver({ giver = { quests = { q } } })
    c:openQuestPage("reward", q)
    PE:SetModuleEnabled("questTurnIn", false)
    c:advance(0.5)
    eq(acts(c), {})
    -- Switched off while the hand-in is on its way: no line.
    local q2 = quest(812, nil, { title = "Wanted: Hogger" })
    local c2, PE2 = giver({ giver = { react = true, quests = { q2 } } })
    c2:openQuestPage("reward", q2)
    c2:advance(0.1)
    eq(count(c2, "GetQuestReward"), 1)
    PE2:SetModuleEnabled("questTurnIn", false)
    c2:advance(2)
    eq(T.chatLines(c2), {})
    c2:assertClean()
end)

test("switch: Off then On in the same frame with a step pending: nothing acts", function()
    local q = quest(821)
    local c, PE = giver({ giver = { quests = { q } } })
    c:openQuestPage("reward", q)
    PE:SetModuleEnabled("questTurnIn", false)
    PE:SetModuleEnabled("questTurnIn", true)
    c:advance(0.5)
    eq(acts(c), {})
    local g = giver({ giver = { quests = { quest(822) } } })
    local PEg = g.PE
    g:talkToQuestGiver()
    PEg:SetModuleEnabled("questTurnIn", false)
    PEg:SetModuleEnabled("questTurnIn", true)
    g:advance(0.5)
    eq(acts(g), {})
    g:assertClean()
end)

test("test_line_handed_in", function()
    local q = quest(901, nil, { title = "Wanted: Hogger" })
    local c = giver({ giver = { react = true, quests = { q } } })
    c:openQuestPage("reward", q)
    c:advance(2)
    eq(T.chatLines(c), { "Handed in: Wanted: Hogger" })
    local q2 = quest(902)
    local c2 = giver({ giver = { react = true, quests = { q2 } } })
    q2.title = c2:secret("Secret quest")
    c2:openQuestPage("reward", q2)
    c2:advance(2)
    eq(T.chatLines(c2), { "Handed in a quest." })
    c2:assertClean()
end)

test("a whole hand-in from the list: select, complete, reward, one line", function()
    local q = quest(911, { items = { { link = "|Hitem:9|h", classID = QUEST_ITEM } } }, { title = "Bring the Head" })
    local c = giver({ giver = { react = true, quests = { q } } })
    c:talkToQuestGiver()
    c:advance(3)
    eq(acts(c), { { "C_GossipInfo.SelectActiveQuest", 911 }, { "CompleteQuest" }, { "GetQuestReward", 0 } })
    eq(T.chatLines(c), { "Handed in: Bring the Head" })
    leftAlone(c)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The row, and what the file never calls
---------------------------------------------------------------------------

test("row: Auto turn-in on the Quests tab, Off by default, experimental", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("questTurnIn")
    check(mod, "no questTurnIn module")
    eq({ mod.label, mod.desc }, { "Auto turn-in", "Hands in finished quests at the quest giver. "
        .. "A quest with a reward choice, or that takes gold or items, is left to you." })
    eq(mod.tweak, true)
    eq(mod.experimental, true)
    check(not PE:IsModuleEnabled("questTurnIn"), "on by default")
    local found = false
    for _, t in ipairs(PE.SETTINGS_TABS) do
        if t.id == "quests" then for _, k in ipairs(t.tweaks or {}) do if k == "questTurnIn" then found = true end end end
    end
    check(found, "not a tweak row on the Quests tab")
    eq(mod:status(), nil)
    PE:OpenSettings("quests")
    c:advance(0.2)
    c:assertClean()
end)

test("QuestAuto.lua never clicks, hides, declines, closes or picks a reward", function()
    local f = assert(io.open(T.addonDir .. "/QuestAuto.lua", "rb"))
    local src = f:read("*a")
    f:close()
    for _, word in ipairs({ ":Click(", ":Hide(", "StaticPopup", "DeclineQuest", "CloseQuest", "CloseGossip",
            "itemChoice", "QuestInfoFrame" }) do
        check(not src:find(word, 1, true), "QuestAuto.lua contains " .. word)
    end
    -- GetQuestReward is called in one place, with 0.
    local n = 0
    for call in src:gmatch("GetQuestReward%(([^)]*)%)") do
        n = n + 1
        eq(call, "0", "GetQuestReward's argument")
    end
    eq(n, 1, "GetQuestReward calls in the file")
end)

---------------------------------------------------------------------------
-- Auto accept (spec section 2, module questAccept; the plan's Task 4)
---------------------------------------------------------------------------

local GUID = "Creature-0-1-2-3-100-0000000001" -- the stand-in quest giver's (c:questGiver)
local GOSSIP_OFFER, GREETING_OFFER = "C_GossipInfo.SelectAvailableQuest", "SelectAvailableQuest"
local OFFER_ACTS = { AcceptQuest = true, SelectAvailableQuest = true, ["C_GossipInfo.SelectAvailableQuest"] = true }
local LEFT = "\226\128\166and left the rest." -- "...and left the rest." with the one-character ellipsis
local ACCEPT_REFUSED = "Auto accept quests: the game does not allow this here."

local function offer(id, page, extra)
    local q = { id = id, title = "Offer " .. id, page = page or {} }
    for k, v in pairs(extra or {}) do q[k] = v end
    return q
end

-- giver() with Auto accept on (opts.on overrides).
local function acceptGiver(opts)
    opts = opts or {}
    opts.on = opts.on or { "questAccept" }
    return giver(opts)
end

-- The calls that act on an offered quest, in order: { name, first argument }.
local function offerActs(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if OFFER_ACTS[call.name] then out[#out + 1] = { call.name, call.args[1] } end
    end
    return out
end

-- Rule 9 and the ruling: nothing declined or closed, of any kind.
local function noCloseOrDecline(c, where)
    for _, call in ipairs(c.calls) do
        check(not call.name:find("Decline", 1, true) and not call.name:find("Close", 1, true),
            (where or "") .. ": a decline or close call: " .. call.name)
    end
end

local function inLog(c, id)
    for _, q in ipairs(c.world.questLog.quests) do if q.id == id then return true end end
    return false
end

local function holders(c, event)
    local n = 0
    for _, f in ipairs(c:_eventOrder(event)) do
        if c._state(f).events[event] then n = n + 1 end
    end
    return n
end

local function fillLog(c, n)
    local log = c.world.questLog.quests
    for i = 1, n do log[#log + 1] = { id = 9000 + i, title = "Old " .. i, complete = false, objectives = {} } end
end

test("test_accepts_every_offered_quest_in_turn", function()
    local c, PE = acceptGiver({ giver = { react = true, offers = { offer(1201, nil, { title = "Kobold Camp Cleanup" }),
        offer(1202, nil, { title = "Investigate Echo Ridge" }), offer(1203, nil, { title = "Brotherhood of Thieves" }) } } })
    c:talkToQuestGiver()
    c:advance(5)
    eq(offerActs(c), { { GOSSIP_OFFER, 1201 }, { "AcceptQuest" }, { GOSSIP_OFFER, 1202 }, { "AcceptQuest" },
        { GOSSIP_OFFER, 1203 }, { "AcceptQuest" } })
    eq(T.chatLines(c), { "Accepted: Kobold Camp Cleanup", "Accepted: Investigate Echo Ridge", "Accepted: Brotherhood of Thieves" })
    for id = 1201, 1203 do
        check(inLog(c, id), id .. " not in the quest log")
        check(not PE.QuestAuto.tried[GUID .. ":" .. id .. ":offer"] and not PE.QuestAuto.tried[GUID .. ":" .. id],
            id .. ": an accepted quest went into the tried list")
    end
    leftAlone(c)
    noCloseOrDecline(c)
    c:assertClean()
    -- The greeting window (QuestFrame's list) picks by place in the list.
    local g = acceptGiver({ giver = { kind = "greeting", react = true, offers = { offer(1211), offer(1212), offer(1213) } } })
    g:talkToQuestGiver()
    g:advance(5)
    eq(offerActs(g), { { GREETING_OFFER, 1 }, { "AcceptQuest" }, { GREETING_OFFER, 1 }, { "AcceptQuest" },
        { GREETING_OFFER, 1 }, { "AcceptQuest" } })
    eq(T.chatLines(g), { "Accepted: Offer 1211", "Accepted: Offer 1212", "Accepted: Offer 1213" })
    leftAlone(g)
    g:assertClean()
end)

-- Every flag of the game's list entries (GossipQuestUIInfo, GossipInfoDocumentation.lua:403-419;
-- the greeting list's GetAvailableQuestInfo, QuestFrame.lua:393): a filter added later on any of
-- them fails here. isIgnored exists on the gossip list only.
local OFFER_FLAGS = {
    { "isIgnored", { ignored = true }, true },
    { "isLegendary", { legendary = true } },
    { "isImportant", { important = true } },
    { "isTrivial (grey)", { trivial = true } },
    { "repeatable", { repeatable = true } },
    { "isMeta", { meta = true } },
    { "daily (frequency 1)", { frequency = 1 } },
    { "weekly (frequency 2)", { frequency = 2 } },
}

test("test_nothing_filtered", function()
    for _, kind in ipairs({ "gossip", "greeting" }) do
        for _, case in ipairs(OFFER_FLAGS) do
            local name, flags, gossipOnly = case[1], case[2], case[3]
            if kind == "gossip" or not gossipOnly then
                local c = acceptGiver({ giver = { kind = kind, react = true, offers = { offer(1221, nil, flags) } } })
                c:talkToQuestGiver()
                c:advance(3)
                local select = kind == "gossip" and { GOSSIP_OFFER, 1221 } or { GREETING_OFFER, 1 }
                eq(offerActs(c), { select, { "AcceptQuest" } }, kind .. ": " .. name)
                check(inLog(c, 1221), kind .. ": " .. name .. ": not in the quest log")
                c:assertClean(kind .. ": " .. name)
            end
        end
    end
    -- Shared by another player: the quest window names that player as the giver.
    local s = acceptGiver({ giver = { react = true, guid = "Player-1-00000002", offers = { offer(1231) } } })
    s:openQuestDetail(s.world.questGiver.offers[1])
    s:advance(1)
    eq(count(s, "AcceptQuest"), 1, "a quest shared by a player")
    eq(T.chatLines(s), { "Accepted: Offer 1231" })
    s:assertClean()
    -- Started from an item and opened from the quest tracker's offer: no NPC at all.
    local it = acceptGiver({ giver = { react = true, noGuid = true, offers = { offer(1241) } } })
    it:openQuestDetail(it.world.questGiver.offers[1])
    it:advance(1)
    eq(count(it, "AcceptQuest"), 1, "a quest from an item")
    it:assertClean()
end)

test("accept: the item-start event is left to the game's tracker offer, then taken when opened from there", function()
    local q = offer(1251, nil, { startItem = 6001 })
    local c = acceptGiver({ giver = { react = true, noGuid = true, offers = { q } } })
    c:openQuestDetail(q) -- QuestFrame.lua:47-52: the game hands it to the tracker and shuts its window
    c:advance(1)
    eq(count(c, "AcceptQuest"), 0)
    q.startItem = nil -- the player opens the tracker's offer
    c:openQuestDetail(q)
    c:advance(1)
    eq(count(c, "AcceptQuest"), 1)
    local s = offer(1252)
    local c2 = acceptGiver({ giver = { react = true, noGuid = true, offers = { s } } })
    s.startItem = c2:secret(6002)
    c2:openQuestDetail(s)
    c2:advance(1)
    eq(count(c2, "AcceptQuest"), 0, "a secret item-start value")
    c2:assertClean()
end)

-- Ruling: the only cases where a quest's page is left open. Each: name, page (or function(c) ->
-- page), prep(c) after login.
local OPEN_CASES = {
    { "the game accepted it already", { autoAccept = true } },
    { "PvP-flagged: the game would ask the player", { pvp = true } },
    { "quest log full", {}, function(c) fillLog(c, 40) end },
    { "auto-accept flag secret", function(c) return { autoAccept = c:secret(false) } end },
    { "PvP flag secret", function(c) return { pvp = c:secret(false) } end },
    { "auto-accept flag a number", { autoAccept = 0 } },
    { "auto-accept flag a string", { autoAccept = "no" } },
    { "PvP flag a number", { pvp = 0 } },
    { "PvP flag a string", { pvp = "false" } },
    { "auto-accept flag raises", {}, function(c) c.env.QuestGetAutoAccept = function() error("no", 0) end end },
    { "QuestGetAutoAccept missing", {}, function(c) c.env.QuestGetAutoAccept = nil end },
    { "QuestFlagsPVP missing", {}, function(c) c.env.QuestFlagsPVP = nil end },
    { "AcceptQuest missing", {}, function(c) c.env.AcceptQuest = nil end },
    { "quest count secret", {}, function(c)
        local real = c.env.C_QuestLog
        c.env.C_QuestLog = setmetatable({ GetNumQuestLogEntries = function() return 3, c:secret(3) end }, { __index = real })
    end },
    { "quest ID secret on the page", {}, function(c) c.env.GetQuestID = function() return c:secret(1301) end end },
}

test("test_leaves_page_open_cases", function()
    for _, case in ipairs(OPEN_CASES) do
        local name, page, prep = case[1], case[2], case[3]
        local x, y = offer(1301), offer(1302)
        local c, PE = acceptGiver({ giver = { react = true, offers = { x, y } } })
        if type(page) == "function" then page = page(c) end
        x.page = page
        if prep then prep(c) end
        c:talkToQuestGiver()
        c:advance(3)
        eq(offerActs(c), { { GOSSIP_OFFER, 1301 } }, name .. ": calls")
        eq(c.world.questGiver.window, "detail", name .. ": the page is not open")
        check(PE.QuestAuto.tried[GUID .. ":1301:offer"], name .. ": not remembered")
        check(not PE.QuestAuto.tried[GUID .. ":1301"], name .. ": remembered as a turn-in")
        eq(T.chatLines(c), {}, name .. ": chat")
        -- Auto accept has ended for this visit: talking again at once takes nothing.
        c:closeQuestGiver()
        c:advance(1)
        c:talkToQuestGiver()
        c:advance(3)
        eq(offerActs(c), { { GOSSIP_OFFER, 1301 } }, name .. ": went on in the same visit")
        noCloseOrDecline(c, name)
        leftAlone(c)
        check(#PE.errors == 0, name .. ": an error was logged")
        c:assertClean(name)
    end
end)

test("accept: 39 quests in the log (one below the game's 40) is not full", function()
    local c = acceptGiver({ giver = { react = true, offers = { offer(1305) } } })
    fillLog(c, 39)
    c:talkToQuestGiver()
    c:advance(3)
    eq(count(c, "AcceptQuest"), 1)
    c:assertClean()
end)

-- Ruling (Task 4 review): full bags never stop auto accept; an accept the game turns down for full
-- bags is the one-second check's case (not in the log: remembered, accept ends, no line of ours).
test("accept: no free bag slot: accepted all the same", function()
    local c = acceptGiver({ giver = { react = true, freeSlots = 0, offers = { offer(1306) } } })
    c:talkToQuestGiver()
    c:advance(3)
    eq(offerActs(c), { { GOSSIP_OFFER, 1306 }, { "AcceptQuest" } })
    eq(T.chatLines(c), { "Accepted: Offer 1306" })
    -- The game turns it down (react off: nothing happens): remembered after a second, no line.
    local q = offer(1307)
    local c2, PE2 = acceptGiver({ giver = { freeSlots = 0, offers = { q } } })
    c2:openQuestDetail(q)
    c2:advance(1.5)
    eq(count(c2, "AcceptQuest"), 1)
    check(PE2.QuestAuto.tried[GUID .. ":1307:offer"], "not remembered")
    eq(T.chatLines(c2), {})
    c2:assertClean()
end)

-- Ruling (Task 4 review): nil from either question is "no", as the game's own Accept button reads
-- them (QuestFrame.lua:570, :640), at the check and at the last read before the call.
test("accept: the two questions answering nil: accepted", function()
    local q = offer(1308)
    local c = acceptGiver({ giver = { react = true, offers = { q } } })
    local reads = 0
    c.env.QuestGetAutoAccept = function() reads = reads + 1 return nil end
    c.env.QuestFlagsPVP = function() reads = reads + 1 return nil end
    c:openQuestDetail(q)
    c:advance(1)
    check(reads >= 4, "each question read at the check and before the call (" .. reads .. " reads)")
    eq(count(c, "AcceptQuest"), 1)
    eq(T.chatLines(c), { "Accepted: Offer 1308" })
    c:assertClean()
end)

test("accept: the list's select function missing: no select call of any kind, a debug line", function()
    for _, case in ipairs({
        { "gossip", function(c)
            local real = c.env.C_GossipInfo
            c.env.C_GossipInfo = { GetAvailableQuests = real.GetAvailableQuests, GetActiveQuests = real.GetActiveQuests }
        end },
        { "greeting", function(c) c.env.SelectAvailableQuest = nil end },
    }) do
        local kind, prep = case[1], case[2]
        local c, PE = acceptGiver({ giver = { kind = kind, react = true, offers = { offer(1309) } } })
        PE:SetDebug(true)
        prep(c)
        c:talkToQuestGiver()
        c:advance(2)
        eq(offerActs(c), {}, kind .. ": a select call")
        eq(count(c, "C_GossipInfo.SelectActiveQuest") + count(c, "SelectActiveQuest"), 0, kind .. ": a turn-in select")
        local lines = 0
        for _, line in ipairs(debugLines(c, "questAccept")) do
            if line:find("no function to open it", 1, true) then lines = lines + 1 end
        end
        eq(lines, 1, kind .. ": the debug line")
        eq(#PE.errors, 0, kind .. ": an error")
        c:assertClean(kind)
    end
end)

test("test_next_talk_skips_the_left_quest_and_takes_the_others", function()
    local pvp = offer(1311, { pvp = true })
    local c = acceptGiver({ giver = { react = true, offers = { pvp, offer(1312), offer(1313) } } })
    c:talkToQuestGiver()
    c:advance(3)
    eq(offerActs(c), { { GOSSIP_OFFER, 1311 } })
    c:closeQuestGiver()
    c:advance(30) -- a new visit
    c:talkToQuestGiver()
    c:advance(5)
    eq(offerActs(c), { { GOSSIP_OFFER, 1311 }, { GOSSIP_OFFER, 1312 }, { "AcceptQuest" }, { GOSSIP_OFFER, 1313 },
        { "AcceptQuest" } })
    -- The player opens it themselves: still left to them.
    c:closeQuestGiver()
    c:advance(30)
    c:openQuestDetail(pvp)
    c:advance(2)
    eq(count(c, "AcceptQuest"), 2)
    noCloseOrDecline(c)
    c:assertClean()
end)

test("test_turn_ins_before_accepts_one_pick_per_showing", function()
    local c = giver({ on = { "questTurnIn", "questAccept" }, giver = { react = true,
        quests = { quest(1321, nil, { title = "Done Quest" }) }, offers = { offer(1322, nil, { title = "New Quest" }) } } })
    -- The select calls made between one list showing and the next.
    local picks, shows = {}, 0
    local fire = c.fire
    c.fire = function(self, event, ...)
        if event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then
            shows = shows + 1
            picks[shows] = 0
        end
        return fire(self, event, ...)
    end
    local function selects()
        return count(c, "C_GossipInfo.SelectActiveQuest") + count(c, GOSSIP_OFFER)
    end
    local seen = 0
    for _ = 1, 60 do
        c:advance(0.1)
        if shows == 0 then
            c:talkToQuestGiver()
        end
        local now = selects()
        if shows > 0 then picks[shows] = picks[shows] + (now - seen) end
        seen = now
    end
    for i, n in ipairs(picks) do check(n <= 1, "list showing " .. i .. ": " .. n .. " select calls") end
    eq(acts(c), { { "C_GossipInfo.SelectActiveQuest", 1321 }, { "CompleteQuest" }, { "GetQuestReward", 0 } })
    eq(offerActs(c), { { GOSSIP_OFFER, 1322 }, { "AcceptQuest" } })
    -- The turn-in came first.
    local order = {}
    for _, call in ipairs(c.calls) do
        if call.name == "C_GossipInfo.SelectActiveQuest" or call.name == GOSSIP_OFFER then order[#order + 1] = call.name end
    end
    eq(order, { "C_GossipInfo.SelectActiveQuest", GOSSIP_OFFER })
    eq(T.chatLines(c), { "Handed in: Done Quest", "Accepted: New Quest" })
    c:assertClean()
    -- The list events (the addon's one event frame): held with only Auto accept on, still held
    -- when Auto turn-in goes Off with Auto accept on, gone when both are Off.
    local a = acceptGiver({})
    eq({ holders(a, "GOSSIP_SHOW"), holders(a, "QUEST_GREETING") }, { 1, 1 }, "only Auto accept on")
    local both, PEb = giver({ on = { "questTurnIn", "questAccept" } })
    PEb:SetModuleEnabled("questTurnIn", false)
    eq({ holders(both, "GOSSIP_SHOW"), holders(both, "QUEST_GREETING") }, { 1, 1 }, "Auto turn-in Off")
    PEb:SetModuleEnabled("questAccept", false)
    eq({ holders(both, "GOSSIP_SHOW"), holders(both, "QUEST_GREETING") }, { 0, 0 }, "both Off")
    -- With only Auto accept on, a list showing reaches the shared handler once: one step, one
    -- debug line for a list the window has gone from.
    local d, PEd = acceptGiver({ giver = { offers = { offer(1323) } } })
    PEd:SetDebug(true)
    d:talkToQuestGiver()
    d:closeQuestGiver()
    d:advance(0.5)
    local gone = 0
    for _, line in ipairs(debugLines(d, "questAccept")) do
        if line:find("skipped the list", 1, true) then gone = gone + 1 end
    end
    eq(gone, 1, "list steps for one showing")
end)

test("test_five_per_visit_then_says_left_the_rest", function()
    local offers = {}
    for i = 1, 7 do offers[i] = offer(1330 + i) end
    local c = acceptGiver({ giver = { react = true, offers = offers } })
    c:talkToQuestGiver()
    c:advance(20)
    eq(count(c, "AcceptQuest"), 5)
    eq(count(c, GOSSIP_OFFER), 5)
    eq(T.chatLines(c), { "Accepted: Offer 1331", "Accepted: Offer 1332", "Accepted: Offer 1333", "Accepted: Offer 1334",
        "Accepted: Offer 1335", LEFT })
    -- Nothing more this visit, and the line once.
    c:fire("GOSSIP_SHOW", nil)
    c:advance(1)
    c:closeQuestGiver()
    c:advance(1)
    c:talkToQuestGiver()
    c:advance(3)
    eq(count(c, GOSSIP_OFFER), 5)
    eq(#T.chatLines(c), 6)
    -- Turn-ins and accepts share the five.
    local quests = {}
    for i = 1, 3 do quests[i] = quest(1340 + i) end
    local m = giver({ on = { "questTurnIn", "questAccept" }, giver = { react = true, quests = quests,
        offers = { offer(1351), offer(1352), offer(1353) } } })
    m:talkToQuestGiver()
    m:advance(20)
    eq(count(m, "GetQuestReward"), 3)
    eq(count(m, "AcceptQuest"), 2)
    eq(T.chatLines(m)[#T.chatLines(m)], LEFT)
    m:assertClean()
end)

test("test_never_answers_confirm_events", function()
    local c = giver({ on = { "questTurnIn", "questAccept" }, giver = { offers = { offer(1361) } } })
    eq(holders(c, "QUEST_ACCEPT_CONFIRM"), 0, "QUEST_ACCEPT_CONFIRM held")
    c:fire("QUEST_ACCEPT_CONFIRM", "A Party Member", "Escort Quest", 1361)
    c:advance(2)
    eq(offerActs(c), {})
    eq(T.chatLines(c), {})
    -- No file of the addon registers it (nor names it).
    local toc = assert(io.open(T.addonDir .. "/PocketEssentials.toc", "rb"))
    for line in toc:lines() do
        local file = line:match("^([%w_/]+%.lua)%s*$")
        if file then
            local f = assert(io.open(T.addonDir .. "/" .. file, "rb"))
            local src = f:read("*a")
            f:close()
            check(not src:find("QUEST_ACCEPT_CONFIRM", 1, true), file .. " names QUEST_ACCEPT_CONFIRM")
        end
    end
    toc:close()
    c:assertClean()
end)

test("accept: test_never_in_a_fight", function()
    local q = offer(1371)
    local c = acceptGiver({ giver = { react = true, offers = { q, offer(1372) } } })
    c:enterCombat()
    c:talkToQuestGiver()
    c:advance(0.5)
    c:openQuestDetail(q)
    c:advance(0.5)
    c:leaveCombat()
    c:advance(2)
    eq(offerActs(c), {}, "acted in a fight, or after it without a new window")
    local q2 = offer(1373)
    local c2 = acceptGiver({ giver = { react = true, offers = { q2 } } })
    c2.world.combatRestricted = true
    c2:openQuestDetail(q2)
    c2:advance(0.5)
    c2:talkToQuestGiver()
    c2:advance(0.5)
    eq(offerActs(c2), {})
    c2:assertClean()
end)

local ACCEPT_REFUSALS = {
    { "questAccept:select", GOSSIP_OFFER, function(c) c:talkToQuestGiver() end },
    { "questAccept:accept", "AcceptQuest", function(c, q) c:openQuestDetail(q) end },
}

test("accept: test_refused_call_is_remembered", function()
    for _, case in ipairs(ACCEPT_REFUSALS) do
        local key, fn, open = case[1], case[2], case[3]
        local q, other = offer(1381), offer(1382)
        local c, PE = acceptGiver({ giver = { refuse = { [fn] = true }, offers = { q, other } } })
        open(c, q)
        c:advance(0.5)
        eq(count(c, fn), 1, key .. ": the call")
        check(PE.Auto.Refused(key), key .. " not remembered")
        eq(T.chatLines(c), { ACCEPT_REFUSED }, key .. ": chat")
        eq(PE:GetModule("questAccept"):status(), "Stopped: the game refused it. It tries again after the next Pocket Essentials update.")
        local before = #offerActs(c)
        c:closeQuestGiver()
        c:advance(30)
        c:talkToQuestGiver()
        c:advance(0.5)
        c:openQuestDetail(other)
        c:advance(0.5)
        eq(#offerActs(c), before, key .. ": acted after a refusal")
        eq(#T.chatLines(c), 1, key .. ": another line")
        eq(PE.db.autoRefused[key], PE.AddonVersion(), key .. ": not in the saved settings")
        noCloseOrDecline(c, key)
    end
end)

test("accept: the PvP flag read false at the check and true right before the call: no accept", function()
    local q = offer(1391)
    local c, PE = acceptGiver({ giver = { offers = { q } } })
    local reads = 0
    c.env.QuestFlagsPVP = function() reads = reads + 1 return reads >= 2 end
    c:openQuestDetail(q)
    c:advance(0.5)
    check(reads >= 2, "the PvP flag was read only " .. reads .. " time(s)")
    eq(count(c, "AcceptQuest"), 0)
    check(PE.QuestAuto.tried[GUID .. ":1391:offer"], "not remembered")
    -- The same for the auto-accept flag.
    local q2 = offer(1392)
    local c2 = acceptGiver({ giver = { offers = { q2 } } })
    local reads2 = 0
    c2.env.QuestGetAutoAccept = function() reads2 = reads2 + 1 return reads2 >= 2 end
    c2:openQuestDetail(q2)
    c2:advance(0.5)
    eq(count(c2, "AcceptQuest"), 0)
    c2:assertClean()
end)

test("accept: another quest on the page or the window gone before the next frame: nothing", function()
    local a, b = offer(1401), offer(1402)
    local c = acceptGiver({ giver = { offers = { a, b } } })
    c:openQuestDetail(a)
    c:swapQuestOnPage(b)
    c:advance(0.5)
    eq(offerActs(c), {})
    local q = offer(1403)
    local c2 = acceptGiver({ giver = { offers = { q } } })
    c2:openQuestDetail(q)
    c2:closeQuestGiver()
    c2:advance(0.5)
    eq(offerActs(c2), {})
    -- The event twice: one accept.
    local q3 = offer(1404)
    local c3 = acceptGiver({ giver = { offers = { q3 } } })
    c3:openQuestDetail(q3)
    c3:fire("QUEST_DETAIL")
    c3:advance(0.5)
    c3:fire("QUEST_DETAIL")
    c3:advance(0.5)
    eq(count(c3, "AcceptQuest"), 1)
    c3:assertClean()
end)

test("accept: the quest window reads hidden one frame later: nothing", function()
    local q = offer(1405)
    local c = acceptGiver({ giver = { offers = { q } } })
    c:openQuestDetail(q)
    c._state(c.env.QuestFrame).shown = false -- the page is gone; GetQuestID still answers
    c:advance(0.5)
    eq(offerActs(c), {})
    c:assertClean()
end)

test("accept: a quest left open is not taken at this NPC later in the session, even opened by the player", function()
    local q = offer(1406)
    q.page.pvp = true
    local c, PE = acceptGiver({ giver = { offers = { q } } })
    c:openQuestDetail(q)
    c:advance(0.5)
    eq(count(c, "AcceptQuest"), 0)
    q.page.pvp = false -- the reason has gone; the memory stays
    c:closeQuestGiver()
    c:advance(30) -- a new visit
    c:openQuestDetail(q)
    c:advance(1)
    eq(count(c, "AcceptQuest"), 0, "taken at this NPC later the same session")
    check(PE.QuestAuto.tried[GUID .. ":1406:offer"], "not remembered")
    c:assertClean()
end)

test("accept: not confirmed within a second ends auto accept for the visit; a late confirmation clears it", function()
    local a, b = offer(1411), offer(1412)
    local c, PE = acceptGiver({ giver = { offers = { a, b } } }) -- react off: the game does nothing
    PE:SetDebug(true)
    c:openQuestDetail(a)
    c:advance(1.5)
    eq(count(c, "AcceptQuest"), 1)
    eq(T.chatLines(c), {})
    check(PE.QuestAuto.tried[GUID .. ":1411:offer"], "not remembered")
    local lines = 0
    for _, line in ipairs(debugLines(c, "questAccept")) do
        if line:find("not confirmed", 1, true) then lines = lines + 1 end
    end
    eq(lines, 1, "the not-confirmed debug line")
    c:openQuestDetail(b)
    c:advance(1.5)
    eq(count(c, "AcceptQuest"), 1, "went on in the same visit")
    c:fire("QUEST_ACCEPTED", 1411) -- the game confirms late
    check(not PE.QuestAuto.tried[GUID .. ":1411:offer"], "a late confirmation left the mark")
    eq(T.chatLines(c), {}, "a late line")
    -- In the quest log within the second, with no event: no line, not remembered.
    local q = offer(1413)
    local c2, PE2 = acceptGiver({ giver = { offers = { q } } })
    c2:openQuestDetail(q)
    c2:advance(0.5)
    fillLog(c2, 0)
    local log = c2.world.questLog.quests
    log[#log + 1] = { id = 1413, title = "Offer 1413", complete = false, objectives = {} }
    c2:advance(1)
    check(not PE2.QuestAuto.tried[GUID .. ":1413:offer"], "remembered though in the log")
    eq(T.chatLines(c2), {})
    c2:assertClean()
end)

test("accept: an accepted quest is handed in later at the same NPC", function()
    local q = offer(1421, nil, { title = "Fetch Water" })
    local c = giver({ on = { "questTurnIn", "questAccept" }, giver = { react = true, offers = { q } } })
    c:talkToQuestGiver()
    c:advance(3)
    eq(count(c, "AcceptQuest"), 1)
    -- Done a minute later: the same quest is now on the giver's list as finished.
    c:closeQuestGiver()
    c:advance(60)
    local qg = c.world.questGiver
    qg.quests[#qg.quests + 1] = quest(1421, nil, { title = "Fetch Water" })
    c:talkToQuestGiver()
    c:advance(3)
    eq(count(c, "GetQuestReward"), 1)
    eq(T.chatLines(c), { "Accepted: Fetch Water", "Handed in: Fetch Water" })
    c:assertClean()
end)

test("accept: a secret title says Accepted a quest.", function()
    local q = offer(1431)
    local c = acceptGiver({ giver = { react = true, offers = { q } } })
    q.title = c:secret("Secret quest")
    c:openQuestDetail(q)
    c:advance(1)
    eq(T.chatLines(c), { "Accepted a quest." })
    c:assertClean()
end)

test("accept: reasons: QA.AcceptReason names the case", function()
    local cases = {
        { {}, nil },
        { { autoAccept = true }, "accepted by the game already" },
        { { pvp = true }, "PvP: the game asks the player" },
        { {}, "quest log full", function(c) fillLog(c, 40) end },
        { {}, nil, function(c) c.world.questGiver.freeSlots = 0 end },
        { {}, nil, function(c) c.env.QuestGetAutoAccept = function() return nil end
            c.env.QuestFlagsPVP = function() return nil end end },
        { {}, "unreadable: auto-accepted", function(c) c.env.QuestGetAutoAccept = nil end },
        { { autoAccept = "no" }, "unreadable: auto-accepted" },
        { { pvp = 1 }, "unreadable: PvP flag" },
    }
    for _, case in ipairs(cases) do
        local q = offer(1441, case[1])
        local c, PE = acceptGiver({ on = {}, giver = { offers = { q } } })
        if case[3] then case[3](c) end
        c:openQuestDetail(q)
        eq(PE.QuestAuto.AcceptReason(), case[2], T.show(case[1]) .. " " .. tostring(case[2]))
    end
end)

test("accept: Off registers nothing; switched off with a step pending does nothing", function()
    local q = offer(1451)
    local c, PE = acceptGiver({ on = {}, giver = { offers = { q } } })
    for _, e in ipairs({ "QUEST_DETAIL", "GOSSIP_SHOW", "QUEST_GREETING" }) do eq(holders(c, e), 0, e .. " held while Off") end
    c:talkToQuestGiver()
    c:advance(0.5)
    c:openQuestDetail(q)
    c:advance(0.5)
    eq(offerActs(c), {})
    PE:SetModuleEnabled("questAccept", true)
    eq(holders(c, "QUEST_DETAIL"), 1)
    PE:SetModuleEnabled("questAccept", false)
    eq(holders(c, "QUEST_DETAIL"), 0)
    local q2 = offer(1452)
    local c2, PE2 = acceptGiver({ giver = { offers = { q2 } } })
    c2:openQuestDetail(q2)
    PE2:SetModuleEnabled("questAccept", false)
    c2:advance(0.5)
    eq(offerActs(c2), {})
    c2:assertClean()
end)

test("row: Auto accept quests on the Quests tab after Auto turn-in, Off by default, experimental", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("questAccept")
    check(mod, "no questAccept module")
    eq({ mod.label, mod.desc }, { "Auto accept quests", "Takes every quest an NPC offers, timed and escort quests included, without waiting for you to read it." })
    eq(mod.tweak, true)
    eq(mod.experimental, true)
    check(not PE:IsModuleEnabled("questAccept"), "on by default")
    local tweaks
    for _, t in ipairs(PE.SETTINGS_TABS) do if t.id == "quests" then tweaks = t.tweaks end end
    eq(tweaks, { "questMarks", "xpPreview", "questTurnIn", "questAccept" })
    eq(mod:status(), nil)
    PE:OpenSettings("quests")
    c:advance(0.2)
    c:assertClean()
end)

test("QuestAuto.lua calls AcceptQuest in one place, with nothing", function()
    local f = assert(io.open(T.addonDir .. "/QuestAuto.lua", "rb"))
    local src = f:read("*a")
    f:close()
    local n = 0
    for call in src:gmatch("[^%w_]AcceptQuest%(([^)]*)%)") do
        n = n + 1
        eq(call, "", "AcceptQuest's argument")
    end
    eq(n, 1, "AcceptQuest calls in the file")
    check(not src:find("AcknowledgeAutoAcceptQuest", 1, true), "QuestAuto.lua answers the game's auto-accepted page")
end)

return { known = KNOWN_FAILURES }
