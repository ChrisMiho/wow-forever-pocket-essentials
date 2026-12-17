local ADDON_NAME, P = ...

-- The "Game calls" area (probe 0.9.0): can an addon call these functions?
--
-- Pocket Essentials' new automations call functions that Blizzard's own Lua
-- uses but that the generated API documents do not list, so nobody knows
-- whether the game lets an addon call them. When it refuses, it shows its own
-- "blocked action" box. These trials find out first, once, by hand.
--
-- Nine "may an addon call this?" trials, one button each, never in a pass:
-- each first checks that the player is out of a fight (a press in a fight could
-- read "blocked" for a reason that has nothing to do with the call; in a fight,
-- or when InCombatLockdown cannot be read, it says "not run: in a fight"), then
-- that there is NOTHING for the function to act on (no invite box, no quest
-- window, and so on) and says "not run: <reason>" when there is, or when what
-- it checks cannot be read. Otherwise it calls the
-- function once. The answer is "allowed", or "blocked" / "forbidden" (the game
-- refused: Run.lua notices it the way it does for every trial and adds
-- "refused by the game"), or "error: <message>", or "missing" (the function is
-- not on this client).
--
-- Three read-only trials: whether ChatFrame1 has BackFillMessage (looked for,
-- never called), what QuestGetAutoAccept and QuestFlagsPVP answer with no quest
-- window open, and the shapes of names (never a name), with whether the friends
-- and guild functions are there and what BNConnected answers.
--
-- Proof in Blizzard's source (forever branch, paths under Interface/AddOns):
--   AcceptGroup, DeclineGroup   Blizzard_StaticPopup_Game/GameDialogDefs.lua:1309 (PARTY_INVITE)
--   CancelDuel                  same file:2031 (DUEL_REQUESTED)
--   AcceptResurrect             Doc/PlayerScriptDocumentation.lua; same file:1159, :1196, :1232
--   C_SummonInfo.ConfirmSummon, GetSummonConfirmTimeLeft   Doc/SummonInfoDocumentation.lua; same file:2453
--   StaticPopup_Visible(which)  Blizzard_StaticPopup/StaticPopup.lua:179
--   BackFillMessage             Blizzard_SharedXML/ScrollingMessageFrame.lua:20
--   UnitIsDeadOrGhost           Doc/UnitDocumentation.lua
--   C_FriendList.GetFriendInfoByIndex, GetNumFriends   Doc/FriendListDocumentation.lua:108, :141
-- Not in the generated docs (Blizzard's Lua calls them): AcceptGroup,
-- DeclineGroup, CancelDuel, CompleteQuest, GetQuestReward, AcceptQuest,
-- QuestGetAutoAccept, QuestFlagsPVP, RepairAllItems, CanMerchantRepair, GetGuildRosterInfo.
-- The game's other callers of AcceptGroup and DeclineGroup (QuestSession.lua,
-- LFGInvitePopup.lua) are Mainline-only paths, not this client's.
--
-- What each guard proves: a game box is shown (StaticPopup_Visible), a window
-- is shown, or a plain read says so. A box can be hidden while its request is
-- still waiting, so three kinds of request also have a passive record (below):
-- listeners that only note "an invite / a duel / a summon is pending" and
-- never call or make anything. The guards here never use GetDuelerInfo: the
-- function is in the game's Lua (Blizzard_StaticPopup_Game/GameDialogDefs.lua:3603,
-- the death duel's box) but not in the generated docs, and what it answers for
-- an ordinary duel is not verified.

local type, tostring, pcall, ipairs = type, tostring, pcall, ipairs
local tconcat = table.concat
local Find, IsSecret, Str, Add = P.Find, P.IsSecret, P.Str, P.Add

local CALLS = "Game calls"

---------------------------------------------------------------------------
-- Passive record of requests that may be waiting with no box on screen. The
-- listeners only set or clear a mark: no game call, no frame, and secret or
-- missing arguments change nothing. Made once, at load.
---------------------------------------------------------------------------

local INVITE_SECONDS = 70          -- the game's invite box times out at 60 s
local pending = { invite = nil, duel = false, summon = false }   -- invite: the time of the request, or nil

local function Now()
    local fn = Find("GetTime")
    if type(fn) ~= "function" then return nil end
    local ok, t = pcall(fn)
    return ok and P.Num(t) or nil
end

local function PlayerGrouped()
    local fn = Find("IsInGroup")
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn)
    return ok and not IsSecret(v) and v == true
end

local recorders = {
    PARTY_INVITE_REQUEST = function() pending.invite = Now() or 0 end,
    PARTY_INVITE_CANCEL = function() pending.invite = nil end,
    GROUP_ROSTER_UPDATE = function() if pending.invite and PlayerGrouped() then pending.invite = nil end end,
    DUEL_REQUESTED = function() pending.duel = true end,
    DUEL_FINISHED = function() pending.duel = false end,
    CONFIRM_SUMMON = function() pending.summon = true end,
    CANCEL_SUMMON = function() pending.summon = false end,
}

local recorder = CreateFrame("Frame", nil, UIParent)
for event in pairs(recorders) do
    -- A client without the event raises an error on registering it.
    pcall(recorder.RegisterEvent, recorder, event)
end
recorder:SetScript("OnEvent", function(_, event)
    local fn = recorders[event]
    if fn then pcall(fn) end
end)

-- True while an invite request is waiting: not cancelled, not answered by
-- joining, and not older than the box's timeout (when the clock cannot be
-- read, it stays waiting).
local function InvitePending()
    local at = pending.invite
    if not at then return false end
    local now = Now()
    if now and at ~= 0 and now - at > INVITE_SECONDS then
        pending.invite = nil
        return false
    end
    return true
end

---------------------------------------------------------------------------
-- What there is to act on. Each guard returns nil when there is nothing, or
-- the reason not to run (also when it cannot be read).
---------------------------------------------------------------------------

local function Plain(v)
    if v == nil or IsSecret(v) then return nil end
    return v
end

-- A game box (StaticPopup): "shown", "hidden" or nil (cannot be read).
local function Box(which)
    local fn = Find("StaticPopup_Visible")
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, which)
    if not ok or IsSecret(v) then return nil end
    return (v ~= nil and v ~= false) and "shown" or "hidden"
end

-- A frame by its global name: "shown", "hidden" or nil (not there, or unreadable).
local function Window(name)
    local frame = Find(name)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return nil end
    local ok, v = pcall(frame.IsShown, frame)
    if not ok or IsSecret(v) then return nil end
    return v and "shown" or "hidden"
end

local function NoBox(which, shownReason, unreadReason)
    local state = Box(which)
    if state == nil then return unreadReason end
    if state == "shown" then return shownReason end
    return nil
end

local function NoWindow(name, shownReason)
    local state = Window(name)
    if state == nil then return name .. " cannot be read" end
    if state == "shown" then return shownReason end
    return nil
end

local function NoInvite()
    local reason = NoBox("PARTY_INVITE", "a group invite box is shown", "the invite box cannot be read")
    if reason then return reason end
    if InvitePending() then return "a group invite arrived and may still be waiting" end
    return nil
end

local function NotInGroup()
    local fn = Find("IsInGroup")
    if type(fn) ~= "function" then return "the group cannot be read" end
    local ok, v = pcall(fn)
    if not ok or Plain(v) == nil then return "the group cannot be read" end
    if v then return "already in a group" end
    return nil
end

local function NoQuestWindow()
    return NoWindow("QuestFrame", "a quest window is open") or NoWindow("GossipFrame", "a quest window is open")
end

local DUEL_BOXES = { "DUEL_REQUESTED", "DUEL_TO_THE_DEATH_REQUESTED", "DUEL_TO_THE_DEATH_REQUESTED_CONFIRM",
    "DUEL_TO_THE_DEATH_CHALLENGE_CONFIRM" }

-- No duel box of any kind is up, and no duel was requested since the last
-- DUEL_FINISHED (the record above).
local function NoDuel()
    for _, which in ipairs(DUEL_BOXES) do
        local reason = NoBox(which, "a duel box is shown", "the duel box cannot be read")
        if reason then return reason end
    end
    if pending.duel then return "a duel was requested and not finished" end
    return nil
end

local function Alive()
    local fn = Find("UnitIsDeadOrGhost")
    if type(fn) ~= "function" then return "dead or alive cannot be read" end
    local ok, v = pcall(fn, "player")
    if not ok or Plain(v) == nil then return "dead or alive cannot be read" end
    if v then return "the player is dead" end
    return nil
end

local function NoResurrect()
    -- Nobody is offering a resurrection (the game's own check, Blizzard_Game/Camelot/EventImplementation.lua:22).
    local offerer = Find("ResurrectGetOfferer")
    if type(offerer) ~= "function" then return "the resurrect offer cannot be read" end
    local okO, who = pcall(offerer)
    if not okO or IsSecret(who) then return "the resurrect offer cannot be read" end
    if who ~= nil then return "someone is offering a resurrection" end
    for _, which in ipairs({ "RESURRECT", "RESURRECT_NO_SICKNESS", "RESURRECT_NO_TIMER" }) do
        local reason = NoBox(which, "a resurrect box is shown", "the resurrect box cannot be read")
        if reason then return reason end
    end
    return nil
end

local function NoSummon()
    local fn = Find("C_SummonInfo.GetSummonConfirmTimeLeft")
    if type(fn) ~= "function" then return "the summon cannot be read" end
    local ok, left = pcall(fn)
    left = ok and P.Num(left) or nil
    if left == nil then return "the summon cannot be read" end
    if left ~= 0 then return "a summon is waiting" end
    local reason = NoBox("CONFIRM_SUMMON", "a summon box is shown", "the summon box cannot be read")
    if reason then return reason end
    if pending.summon then return "a summon arrived and may still be waiting" end
    return nil
end

-- CanMerchantRepair() (Blizzard's Lua, MerchantFrame.lua) must read plainly false, or be absent.
local function NoVendor()
    local fn = Find("CanMerchantRepair")
    if fn == nil then return nil end
    if type(fn) ~= "function" then return "the vendor cannot be read" end
    local ok, v = pcall(fn)
    if not ok or Plain(v) == nil then return "the vendor cannot be read" end
    if v then return "a vendor can repair now" end
    return nil
end

-- In a fight, or when that cannot be read (InCombatLockdown missing, raising or hidden).
local function NoFight()
    local fn = Find("InCombatLockdown")
    if type(fn) ~= "function" then return "in a fight" end
    local ok, v = pcall(fn)
    if not ok or IsSecret(v) or v ~= false then return "in a fight" end
    return nil
end

local function First(...)
    for i = 1, select("#", ...) do
        local reason = (select(i, ...))
        if reason then return reason end
    end
    return nil
end

---------------------------------------------------------------------------
-- The nine call trials
---------------------------------------------------------------------------

-- id, label, the names it needs, guard() -> reason, call(). Each runs by hand.
local function CallTrial(spec)
    Add({
        id = spec.id, area = CALLS, label = spec.label, kind = "info", manual = true, callTest = true,
        needs = spec.needs,
        run = function()
            local reason = NoFight() or spec.guard()
            if reason then return "not run: " .. reason, "not run: " .. reason end
            local ok, err = pcall(spec.call)
            if not ok then return "error: " .. P.Plain(err, 80), P.Plain(err, 200) end
            return "allowed", "no refusal seen (a silent refusal would look the same)"
        end,
    })
end

CallTrial({
    id = "call.decline", label = "May an addon call DeclineGroup?", needs = { "DeclineGroup" },
    guard = NoInvite, call = function() Find("DeclineGroup")() end,
})
CallTrial({
    id = "call.accept", label = "May an addon call AcceptGroup?", needs = { "AcceptGroup" },
    guard = function() return First(NoInvite(), NotInGroup()) end, call = function() Find("AcceptGroup")() end,
})
CallTrial({
    id = "call.duel", label = "May an addon call CancelDuel?", needs = { "CancelDuel" },
    guard = NoDuel, call = function() Find("CancelDuel")() end,
})
CallTrial({
    id = "call.res", label = "May an addon call AcceptResurrect?", needs = { "AcceptResurrect" },
    guard = function() return First(Alive(), NoResurrect()) end, call = function() Find("AcceptResurrect")() end,
})
CallTrial({
    id = "call.summon", label = "May an addon call ConfirmSummon?",
    needs = { "C_SummonInfo.ConfirmSummon", "C_SummonInfo.GetSummonConfirmTimeLeft" },
    guard = NoSummon, call = function() Find("C_SummonInfo.ConfirmSummon")() end,
})
CallTrial({
    id = "call.complete", label = "May an addon call CompleteQuest?", needs = { "CompleteQuest" },
    guard = NoQuestWindow, call = function() Find("CompleteQuest")() end,
})
CallTrial({
    id = "call.reward", label = "May an addon call GetQuestReward?", needs = { "GetQuestReward" },
    guard = NoQuestWindow, call = function() Find("GetQuestReward")(0) end,
})
CallTrial({
    id = "call.acceptquest", label = "May an addon call AcceptQuest?", needs = { "AcceptQuest" },
    guard = NoQuestWindow, call = function() Find("AcceptQuest")() end,
})
CallTrial({
    id = "call.repair", label = "May an addon call RepairAllItems?", needs = { "RepairAllItems" },
    guard = function() return First(NoVendor(), NoWindow("MerchantFrame", "a vendor window is open")) end,
    call = function() Find("RepairAllItems")(false) end,
})

---------------------------------------------------------------------------
-- The read-only trials
---------------------------------------------------------------------------

Add({
    id = "read.backfill", area = CALLS, label = "Does ChatFrame1 have BackFillMessage?", kind = "info", manual = true,
    run = function()
        local frame = Find("ChatFrame1")
        local ok, found = pcall(function() return type(frame) == "table" and type(frame.BackFillMessage) == "function" end)
        if ok and found then return "exists", "looked for only, never called" end
        return "missing", "BackFillMessage"
    end,
})

-- "nil", "true", "false" or the type, for a plain read.
local function Word(v)
    if IsSecret(v) then return "secret" end
    if v == nil then return "nil" end
    if type(v) == "boolean" then return tostring(v) end
    return "a " .. type(v)
end

Add({
    id = "read.quest", area = CALLS, label = "Read the quest auto-accept and PvP answers", kind = "info", manual = true,
    needs = { "QuestGetAutoAccept", "QuestFlagsPVP" },
    run = function()
        local reason = NoQuestWindow()
        if reason then return "not run: " .. reason, "not run: " .. reason end
        local ok1, auto = pcall(Find("QuestGetAutoAccept"))
        local ok2, pvp = pcall(Find("QuestFlagsPVP"))
        return "auto-accept " .. (ok1 and Word(auto) or "error") .. ", PvP flag " .. (ok2 and Word(pvp) or "error")
    end,
})

---------------------------------------------------------------------------
-- Name shapes. Only the length, where the spaces and dashes are, and whether
-- a realm came back as a second answer: never the name.
---------------------------------------------------------------------------

local function Places(name, char)
    local out, from = {}, 1
    while true do
        local at = name:find(char, from, true)
        if not at then break end
        out[#out + 1] = tostring(at)
        from = at + 1
    end
    return out
end

local function Shape(name, realm, hasRealmReturn)
    if IsSecret(name) then return "unreadable" end
    if type(name) ~= "string" or name == "" then return "none" end
    local spaces, dashes = Places(name, " "), Places(name, "-")
    local text = #name .. " bytes, "
        .. (#spaces > 0 and ("space at " .. tconcat(spaces, ", ")) or "no space") .. ", "
        .. (#dashes > 0 and ("dash at " .. tconcat(dashes, ", ")) or "no dash")
    if hasRealmReturn then
        local plain = Str(realm)
        text = text .. ", " .. ((plain and plain ~= "") and "realm returned separately" or "no realm return")
    end
    return text
end

-- The first group member who is not the player: the name and realm, or nil.
local function GroupName()
    local inGroup = Find("IsInGroup")
    if type(inGroup) ~= "function" then return nil end
    local ok, grouped = pcall(inGroup)
    if not ok or IsSecret(grouped) or not grouped then return nil end
    local raid = Find("IsInRaid")
    local _, isRaid = pcall(raid or function() return false end)
    local prefix, last = (isRaid and not IsSecret(isRaid)) and "raid" or "party", (isRaid and not IsSecret(isRaid)) and 40 or 4
    local unitName, same = Find("UnitName"), Find("UnitIsUnit")
    if type(unitName) ~= "function" then return nil end
    for i = 1, last do
        local unit = prefix .. i
        local okS, mine = true, false
        if type(same) == "function" then okS, mine = pcall(same, unit, "player") end
        if okS and not IsSecret(mine) and not mine then
            local okN, name, realm = pcall(unitName, unit)
            if okN and name ~= nil then return name, realm end
        end
    end
    return nil
end

-- The first friend's name, or nil and why there is none to look at.
local function FriendName()
    local count, info = Find("C_FriendList.GetNumFriends"), Find("C_FriendList.GetFriendInfoByIndex")
    if type(count) ~= "function" or type(info) ~= "function" then return nil, "function missing" end
    local ok, n = pcall(count)
    if not ok or P.Num(n) == nil then return nil, "unreadable" end
    if n < 1 then return nil, "no friends" end
    local ok2, entry = pcall(info, 1)
    if not ok2 or IsSecret(entry) or type(entry) ~= "table" then return nil, "unreadable" end
    return entry.name
end

-- The first guild member's name, or nil and why there is none to look at.
local function GuildName()
    local inGuild, count, roster = Find("IsInGuild"), Find("GetNumGuildMembers"), Find("GetGuildRosterInfo")
    if type(inGuild) ~= "function" then return nil, "function missing" end
    local ok, guilded = pcall(inGuild)
    if not ok or IsSecret(guilded) then return nil, "unreadable" end
    if not guilded then return nil, "not in a guild" end
    if type(count) ~= "function" or type(roster) ~= "function" then return nil, "function missing" end
    local ok2, n = pcall(count)
    if not ok2 or P.Num(n) == nil then return nil, "unreadable" end
    if n < 1 then return nil, "roster not loaded" end
    local ok3, name = pcall(roster, 1)
    if not ok3 then return nil, "unreadable" end
    return name
end

-- What BNConnected() answers: "true", "false", "missing" or "unreadable".
local function BattleNet()
    local fn = Find("BNConnected")
    if type(fn) ~= "function" then return "missing" end
    local ok, v = pcall(fn)
    if not ok or IsSecret(v) or type(v) ~= "boolean" then return "unreadable" end
    return tostring(v)
end

-- The shape of a name, or why there is none.
local function ShapeOr(name, why)
    if name == nil and why then return why end
    return Shape(name)
end

Add({
    id = "read.names", area = CALLS, label = "Look at the shapes of names", kind = "info", manual = true,
    run = function()
        local unitName = Find("UnitName")
        local parts = {}
        if type(unitName) == "function" then
            local ok, name, realm = pcall(unitName, "player")
            parts[#parts + 1] = "player: " .. (ok and Shape(name, realm, true) or "unreadable")
        else
            parts[#parts + 1] = "player: unreadable"
        end
        local gName, gRealm = GroupName()
        parts[#parts + 1] = "group member: " .. Shape(gName, gRealm, true)
        parts[#parts + 1] = "friend: " .. ShapeOr(FriendName())
        parts[#parts + 1] = "guild member: " .. ShapeOr(GuildName())
        parts[#parts + 1] = "BNConnected: " .. BattleNet()
        return "shapes read", tconcat(parts, "; ")
    end,
})
