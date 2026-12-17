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
        eq(PE:GetModule("questTurnIn"):status(), "The game does not allow this here.")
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
    eq({ mod.label, mod.desc }, { "Auto turn-in", "Hands in finished quests when you talk to the quest giver. "
        .. "Stops when a quest asks you to choose a reward, or takes gold or items." })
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

return { known = KNOWN_FAILURES }
