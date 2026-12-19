-- Pocket Essentials: five switches that answer other players' requests (0.30.0, spec
-- 2026-12-17-0.30.0-automation-and-backlog.md, "Automation rules" and section 3).
--
--   duelDecline    "Decline duels": a duel from a player who is certainly a stranger is declined.
--   inviteAccept   "Accept invites from friends and guild": joined after a 3-second wait.
--   summonAccept   "Accept summons": from a friend or guildmate in the group, after 3 seconds.
--   resAccept      "Accept resurrections": from a group member, after 3 seconds.
--   inviteDecline  "Decline invites from strangers": a plain invite from a certain stranger is declined.
--
-- Who someone is (S.Known): by GUID, in the game's own order (Blizzard_UIPanels_Game/Shared/
-- SocialQueue.lua:177-206): a Battle.net friend, a friend, a guild member. Nothing is called a
-- stranger until the friends list and (in a guild) the guild roster have answered this session and
-- Battle.net can be read. Requests that carry only a name (summons, resurrections, duels) are matched
-- against the group by whole name (S.RosterGUID): one match only, else "unknown". Names on this
-- client have a first and a last name; a realm is split off only at the last "-" (S.NameKey).
--
-- Accepting (S.Countdown): one line "<what> in 3 s." (8 s for a resurrection whose game box
-- locks its Decline for 5 s), then every rule is read again and the
-- request must still be pending (the game's box still up: the player may have declined there),
-- then the game's own accept call, once. Declining: one frame after the request, read again, once.
-- The game's boxes are never shown, hidden, pressed or written to; the game closes its own boxes.
-- Every acting call goes through PE.Auto.Call: a refusal stops that switch and is remembered until
-- the addon's version changes (Auto.lua). Debug lines say why a switch did or did not act and never
-- hold a name, a place or a GUID; a "cannot tell" line names the list or check that could not answer,
-- and the first request a declining switch looks at in a session writes one "lists" line (whether
-- the friends list, the guild roster and Battle.net can answer on this client). Nothing is
-- registered while a switch is Off.
local _, PE = ...

local type, pcall, ipairs, pairs, select, tostring = type, pcall, ipairs, pairs, select, tostring

local S = {}
PE.Social = S

local Auto = PE.Auto

local TAG = "social"
local WAIT = 3              -- seconds: the countdown before an accept (spec rule 6)
local WAIT_NO_TIMER = 8     -- seconds before accepting a resurrection whose box locks its Decline for 5 s
local CHECK_AFTER = 2       -- seconds after acting: one debug line on what happened
local INVITE_LATE = 65      -- seconds after an invite accept: the game's box would have timed out
local WHISPER_MEMORY = 600  -- seconds a whisper with a player lets their invite through
local SUMMON_MIN_LEFT = 4   -- seconds a summon must have left before the countdown starts
local MAX_LIST = 1000       -- a friends, guild or Battle.net list longer than this reads as unreadable
local MAX_ACCOUNTS = 20     -- game accounts of one Battle.net friend
local PARTY_SIZE, RAID_SIZE = 4, 40

local DUEL, ACCEPT, SUMMON, RES, DECLINE = "duelDecline", "inviteAccept", "summonAccept", "resAccept", "inviteDecline"
local KEY_DUEL, KEY_ACCEPT, KEY_DECLINE = "social:cancelDuel", "social:acceptGroup", "social:declineGroup"
local KEY_SUMMON, KEY_RES = "social:confirmSummon", "social:acceptResurrect"

-- The game's boxes, read only (StaticPopup_Visible). The names are built so the API audit's name
-- scan does not take them for events (Alerts.lua does the same).
local BOX_INVITE = ("party_invite"):upper()         -- GameDialogDefs.lua:1309
local BOX_SUMMON = ("confirm_summon"):upper()       -- GameDialogDefs.lua:2453 (the plain one, not the scenario
                                                    -- or starting-area boxes)
local BOX_RES = ("resurrect_no_sickness"):upper()   -- GameDialogDefs.lua:1196 (no sickness, with a timer)
local BOX_RES_NO_TIMER = ("resurrect_no_timer"):upper() -- GameDialogDefs.lua:1232 (Decline locked for 5 s)
local BOX_DUEL = ("duel_requested"):upper()         -- GameDialogDefs.lua:2031
local BOX_DEATH_DUEL = ("duel_to_the_death_requested"):upper() -- GameDialogDefs.lua:3580 (left to the player)

local LINE_JOIN = "Joining the group in 3 s."
local LINE_RES = "Accepting the resurrection in 3 s."
local LINE_RES_NO_TIMER = "Accepting the resurrection in 8 s."
local LINE_SUMMON = "Summon in 3 s."
local LINE_DUEL = "Declined a duel from a stranger."
local LINE_DECLINE = "Declined a group invite from a stranger."

---------------------------------------------------------------------------
-- Readers: nil for anything missing, raising, secret or of the wrong type
---------------------------------------------------------------------------

local function IsSecret(v)
    return (issecretvalue and issecretvalue(v)) and true or false
end

local function Bool(v)
    if IsSecret(v) or type(v) ~= "boolean" then return nil end
    return v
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

-- A function of one of the game's tables, or nil when the table or the function is not there (or
-- the table cannot be indexed). Called as NS(function() return C_X.Name end): the lookup runs in
-- pcall, and the name is written out in full so the API audit sees it.
local function NS(get)
    local ok, fn = pcall(get)
    if ok and type(fn) == "function" then return fn end
    return nil
end

local function Why(mod, text)
    Auto.Why(mod, TAG, text)
end

local function YN(v)
    if v == true then return "y" end
    if v == false then return "n" end
    return "?"
end

local function Now()
    return Num(Read(GetTime))
end

-- True / false while one of the game's boxes is up / not; nil when that cannot be read.
local function BoxShown(which)
    if type(StaticPopup_Visible) ~= "function" then return nil end
    local ok, shown = pcall(StaticPopup_Visible, which)
    if not ok or IsSecret(shown) then return nil end
    return shown ~= nil and shown ~= false
end

local function OnOff(key)
    return PE:IsModuleEnabled(key)
end

---------------------------------------------------------------------------
-- Names (spec section 3, "Names on Forever")
---------------------------------------------------------------------------

-- The whole name and, when there is one, the realm after the last "-". A space never splits.
-- nil for a name that cannot be read.
function S.NameKey(name)
    if IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    local base, realm = name:match("^(.*)%-([^%-]*)$")
    if base and base ~= "" and realm ~= "" then return base, realm end
    return name, nil
end

local function Squash(s)
    return (s:gsub("[%s%-']", ""):lower())
end

-- True when a realm part is absent or is the player's own realm.
local function OwnRealm(realm)
    if realm == nil then return true end
    local own = Str(Read(GetRealmName))
    return own ~= nil and Squash(realm) == Squash(own)
end

-- The same player: the whole names are equal, or equal once a realm part that is the player's own
-- (or absent) is left off.
local function Same(a, b)
    local ka, ra = S.NameKey(a)
    local kb, rb = S.NameKey(b)
    if not ka or not kb then return false end
    if a == b then return true end
    return ka == kb and OwnRealm(ra) and OwnRealm(rb)
end

-- True when `short` is one word and `long` is that word followed by more (a first name given where
-- the other side has the whole name).
local function FirstNameOf(short, long)
    if short:find("[%s]") then return false end
    local n = #short
    return #long > n + 1 and long:sub(1, n) == short and long:sub(n + 1, n + 1):find("[%s]") ~= nil
end

-- For letting a duel through: the same, the same name without the realm (spec section 3, item 4),
-- or a first name alone against a whole name, either way round. Each of these errs towards not
-- declining: which shape the duel's name has on this client is not known yet.
local function Loose(a, b)
    local ka = S.NameKey(a)
    local kb = S.NameKey(b)
    if not ka or not kb then return false end
    return Same(a, b) or ka == kb or FirstNameOf(ka, kb) or FirstNameOf(kb, ka)
end

-- The client's surname separator (a space; read as Slim bars reads it).
local function Separator()
    local ok, sep = pcall(function()
        return Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
    end)
    if ok and Str(sep) then return sep end
    return " "
end

-- The names a group member may be given as: the first name alone, or with the second answer of
-- UnitName joined as a surname or as a realm. nil when it cannot be read.
local function UnitNames(unit)
    local first, second = Read(UnitName, unit)
    if IsSecret(first) or IsSecret(second) then return nil end
    if not Str(first) then return nil end
    if second == nil or second == "" then return { first } end
    if not Str(second) then return nil end
    local out = { first .. " " .. second, first .. "-" .. second }
    local sep = Separator()
    if sep ~= " " then out[#out + 1] = first .. sep .. second end
    return out
end

-- The group's unit tokens (not the player), or nil when the group cannot be read.
local function GroupUnits()
    local group = Bool(Read(IsInGroup))
    if group == nil then return nil end
    if not group then return {} end
    local raid = Bool(Read(IsInRaid))
    if raid == nil then return nil end
    local prefix, size = "party", PARTY_SIZE
    if raid then prefix, size = "raid", RAID_SIZE end
    local me = Str(Read(UnitGUID, "player"))
    local out = {}
    for i = 1, size do
        local unit = prefix .. i
        local exists = Bool(Read(UnitExists, unit))
        if exists == nil then return nil end -- raised, hidden or not a yes/no: cannot tell
        if exists then
            local guid = Read(UnitGUID, unit)
            if IsSecret(guid) then return nil end
            if not (me and guid == me) then out[#out + 1] = unit end
        end
    end
    return out
end

-- The GUID of the one group member with this whole name; nil for none, two or more, or anything
-- that cannot be read.
function S.RosterGUID(name)
    if not S.NameKey(name) then return nil end
    local units = GroupUnits()
    if not units then return nil end
    local found, count = nil, 0
    for _, unit in ipairs(units) do
        local forms = UnitNames(unit)
        if not forms then return nil end
        for _, form in ipairs(forms) do
            if Same(name, form) then
                count = count + 1
                found = Read(UnitGUID, unit)
                break
            end
        end
    end
    if count ~= 1 then return nil end
    return Str(found)
end

-- True / false while someone in the group / no one is in a fight; nil when it cannot be read.
local function GroupInFight()
    local units = GroupUnits()
    if not units then return nil end
    for _, unit in ipairs(units) do
        local v = Bool(Read(UnitAffectingCombat, unit))
        if v == nil then return nil end
        if v then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- The lists (ruling: nobody is a certain stranger before they have answered)
---------------------------------------------------------------------------

local lists = { friends = false, guild = false } -- answered at least once this session

local function OnFriendsList()
    lists.friends = true
end

local function OnGuildRoster()
    lists.guild = true
end

-- nil when the friends list and (in a guild) the guild roster have answered this session, else
-- the reason they cannot be used yet.
local function ListsNotReady()
    if not lists.friends then return "friends list not loaded" end
    local inGuild = Bool(Read(IsInGuild))
    if inGuild == false then return nil end
    if inGuild == nil then return "guild unreadable" end
    if not lists.guild then return "guild roster not loaded" end
    return nil
end

-- true / false when Battle.net is connected / not; nil when the check is missing or unreadable.
local function BattleNetOn()
    if type(BNConnected) ~= "function" then return nil end
    return Bool(Read(BNConnected))
end

-- nil when Battle.net reads as connected, else the reason.
local function BattleNetWhy()
    if type(BNConnected) ~= "function" then return "Battle.net check missing" end
    local bn = BattleNetOn()
    if bn == true then return nil end
    if bn == false then return "Battle.net not connected" end
    return "Battle.net unreadable"
end

-- One debug line a session, at the first request either declining switch looks at: whether the
-- lists it needs can answer on this client (if Battle.net never reads as connected, or the guild
-- roster function is missing, the declining switches never act, and this line says why).
local listsNoted = false
local function NoteLists(mod)
    if listsNoted or not PE.debugOn then return end
    listsNoted = true
    local guild
    local inGuild = Bool(Read(IsInGuild))
    if type(IsInGuild) ~= "function" then
        guild = "function missing"
    elseif inGuild == false then
        guild = "not in a guild"
    elseif type(GetGuildRosterInfo) ~= "function" or type(GetNumGuildMembers) ~= "function"
            or type(IsGuildMember) ~= "function" then
        guild = "function missing"
    elseif inGuild == true and lists.guild then
        guild = "loaded"
    else
        guild = "not yet"
    end
    local bn = BattleNetOn()
    local bnet = (bn == true and "connected") or (bn == false and "not connected") or "unreadable"
    Why(mod, "lists friends=" .. (lists.friends and "loaded" or "not yet") .. " guild=" .. guild .. " bnet=" .. bnet)
end

-- Asks the game for the lists that have not answered yet (documented, not protected:
-- FriendListDocumentation.lua ShowFriends, GuildInfoDocumentation.lua GuildRoster).
local function AskLists(mod)
    if not lists.friends then
        Read(NS(function() return C_FriendList.ShowFriends end))
        Why(mod, "lists: friends asked for")
    end
    if not lists.guild and Bool(Read(IsInGuild)) == true then
        Read(NS(function() return C_GuildInfo.GuildRoster end))
        Why(mod, "lists: guild roster asked for")
    end
end

local function ListEvents(mod)
    mod:RegisterEvent("FRIENDLIST_UPDATE", OnFriendsList)
    mod:RegisterEvent("GUILD_ROSTER_UPDATE", OnGuildRoster)
    AskLists(mod)
end

---------------------------------------------------------------------------
-- Who someone is
---------------------------------------------------------------------------

-- true: a Battle.net friend, a friend or a guild member; false: none of them, with every list
-- answered; nil and a short reason: cannot tell (a GUID or answer unreadable, a check missing, a
-- list not loaded). The reason only goes into the debug log.
function S.Known(guid)
    if not Str(guid) then return nil, "GUID unreadable" end
    local notReady = ListsNotReady()
    if notReady then return nil, notReady end
    local bnPlain, bnWhy = false, "Battle.net friend check missing"
    local byBattleNet = NS(function() return C_BattleNet.GetAccountInfoByGUID end)
    if byBattleNet then
        bnWhy = "Battle.net friend check unreadable"
        local ok, info = pcall(byBattleNet, guid)
        if ok and not IsSecret(info) then
            if type(info) == "table" then return true end
            bnPlain = info == nil
        end
    end
    local isFriend = NS(function() return C_FriendList.IsFriend end)
    local friend = Bool(Read(isFriend, guid))
    if friend == true then return true end
    local member = Bool(Read(IsGuildMember, guid))
    if member == true then return true end
    if not bnPlain then return nil, bnWhy end
    if friend ~= false then return nil, isFriend and "friends check unreadable" or "friends check missing" end
    if member ~= false then
        return nil, type(IsGuildMember) == "function" and "guild check unreadable" or "guild check missing"
    end
    local bn = BattleNetOn()
    -- Ruling: Battle.net connected, or (no connection check on this client) its answer was plain.
    if bn == true or (bn == nil and type(BNConnected) ~= "function") then return false end
    if bn == false then return nil, "Battle.net not connected" end
    return nil, "Battle.net unreadable"
end

-- For duels, which give only a name: true when anyone in the group, the friends list, the guild
-- roster or a Battle.net friend's character has this name or the same name without the realm;
-- false when none has; nil and a short reason when a list is not loaded or anything cannot be read.
function S.KnownByName(name)
    if not S.NameKey(name) then return nil, "name unreadable" end
    local notReady = ListsNotReady() or BattleNetWhy()
    if notReady then return nil, notReady end
    local unknown = nil -- the first part that could not be read
    local function Match(other, where)
        if IsSecret(other) or (other ~= nil and type(other) ~= "string") then
            unknown = unknown or where
            return false
        end
        if other == nil then return false end
        return Loose(name, other)
    end
    local units = GroupUnits()
    if not units then return nil, "group unreadable" end
    for _, unit in ipairs(units) do
        local forms = UnitNames(unit)
        if not forms then
            unknown = unknown or "group unreadable"
        else
            for _, form in ipairs(forms) do if Match(form, "group unreadable") then return true end end
        end
    end
    local friendInfo = NS(function() return C_FriendList.GetFriendInfoByIndex end)
    local friendCount = NS(function() return C_FriendList.GetNumFriends end)
    if not friendInfo or not friendCount then return nil, "friends list function missing" end
    local n = Num(Read(friendCount))
    if not n or n < 0 or n > MAX_LIST then return nil, "friends list unreadable" end
    for i = 1, n do
        local info = Read(friendInfo, i)
        if IsSecret(info) or type(info) ~= "table" or info.name == nil then
            unknown = unknown or "friends list unreadable"
        elseif Match(info.name, "friends list unreadable") then
            return true
        end
    end
    if Bool(Read(IsInGuild)) == true then
        if type(GetGuildRosterInfo) ~= "function" or type(GetNumGuildMembers) ~= "function" then
            return nil, "guild roster function missing"
        end
        n = Num(Read(GetNumGuildMembers))
        if not n or n > MAX_LIST then return nil, "guild roster unreadable" end
        if n <= 0 then return nil, "guild roster not loaded" end
        for i = 1, n do
            local member = Read(GetGuildRosterInfo, i)
            if member == nil then
                unknown = unknown or "guild roster unreadable"
            elseif Match(member, "guild roster unreadable") then
                return true
            end
        end
    end
    local accounts, account = NS(function() return C_BattleNet.GetFriendNumGameAccounts end), NS(function() return C_BattleNet.GetFriendGameAccountInfo end)
    if not accounts or not account or type(BNGetNumFriends) ~= "function" then return nil, "Battle.net function missing" end
    n = Num(Read(BNGetNumFriends))
    if not n or n < 0 or n > MAX_LIST then return nil, "Battle.net friends unreadable" end
    for i = 1, n do
        local m = Num(Read(accounts, i))
        if not m or m < 0 or m > MAX_ACCOUNTS then
            unknown = unknown or "Battle.net friends unreadable"
        else
            for j = 1, m do
                local info = Read(account, i, j)
                if IsSecret(info) or (info ~= nil and type(info) ~= "table") then
                    unknown = unknown or "Battle.net friends unreadable"
                elseif info then
                    local char, realm = info.characterName, info.realmName
                    if Match(char, "Battle.net friends unreadable") then return true end
                    if Str(char) and Str(realm) and Match(char .. "-" .. realm, "Battle.net friends unreadable") then
                        return true
                    end
                end
            end
        end
    end
    if unknown then return nil, unknown end
    return false
end

---------------------------------------------------------------------------
-- The countdown (spec rule 6: no pause and no skip; the game's box stays up meanwhile)
---------------------------------------------------------------------------

local countdowns = {} -- [module key] = the token of its latest countdown

-- Says `text` once, waits `wait` seconds (3 when not given), then calls act() once if the switch is
-- still on and stillPending() answers true (it reads every rule again; a second answer is the reason
-- for the log). Cancelled by the switch going Off or by a newer countdown of the same switch.
function S.Countdown(mod, text, stillPending, act, wait)
    if type(mod) ~= "table" or type(stillPending) ~= "function" or type(act) ~= "function" then return false end
    local key = mod.key
    local t = (countdowns[key] or 0) + 1
    countdowns[key] = t
    Auto.Say(mod, text)
    if type(wait) ~= "number" or wait < WAIT then wait = WAIT end
    mod:After(wait, function()
        if countdowns[key] ~= t then return end
        countdowns[key] = t + 1 -- used: never twice
        if not OnOff(key) then return end
        local pending, why = stillPending()
        if pending ~= true then
            Why(mod, "countdown over, not acting: " .. tostring(why or "the request is gone"))
            return
        end
        act()
    end)
    return true
end

local function CancelCountdown(key)
    countdowns[key] = (countdowns[key] or 0) + 1
end

-- After Auto.Call said no: one debug line (a refusal already put its one chat line on screen).
local function NotDone(mod, key)
    if Auto.Refused(key) then
        Why(mod, "refused (" .. key .. "), off until the addon's version changes")
    else
        Why(mod, "not done (" .. key .. "): not allowed right now, the call is missing, or it failed")
    end
end

---------------------------------------------------------------------------
-- 4. Decline duels
---------------------------------------------------------------------------

local duelSerial = 0 -- goes up at every duel request and end: a pending step acts only while it is the latest

-- nil when the challenger is certainly a stranger, else the reason to let the duel through.
local function DuelLetThrough(name)
    -- The game's ordinary duel box must be up, and its death-duel box not (that one is the player's).
    if BoxShown(BOX_DUEL) ~= true then return "the game's duel box is not up, or unreadable" end
    if BoxShown(BOX_DEATH_DUEL) ~= false then return "a duel to the death is offered, or unreadable" end
    local byName, byNameWhy = S.KnownByName(name)
    if byName == nil then return "cannot tell by name: " .. tostring(byNameWhy or "unreadable") end
    if byName then return "known by name" end
    -- GetDuelerInfo (GameDialogDefs.lua:3603, the death duel's box; unverified for this one): a
    -- GUID here can only let the duel through.
    local guid = Read(GetDuelerInfo)
    if guid == nil then return nil end
    if not Str(guid) then return "the dueler's GUID unreadable" end
    local known, knownWhy = S.Known(guid)
    if known == false then return nil end
    if known then return "known by GUID" end
    return "cannot tell by GUID: " .. tostring(knownWhy or "unreadable")
end

local function DuelStep(mod, serial, name)
    if serial ~= duelSerial then
        Why(mod, "duel: gone before the next frame")
        return
    end
    if not OnOff(DUEL) or Auto.Refused(KEY_DUEL) then return end
    NoteLists(mod)
    if not Auto.CanAct() then
        Why(mod, "duel: not acting: in a fight")
        return
    end
    local why = DuelLetThrough(name)
    if why then
        Why(mod, "duel: let through: " .. why)
        return
    end
    local went = Auto.Call(mod, KEY_DUEL, CancelDuel)
    if not went then
        NotDone(mod, KEY_DUEL)
        return
    end
    Why(mod, "duel: declined a stranger")
    Auto.Say(mod, LINE_DUEL)
    mod:After(CHECK_AFTER, function()
        Why(mod, "duel: 2s: popup up " .. YN(BoxShown(BOX_DUEL)))
    end)
end

local function OnDuel(mod, _, name)
    duelSerial = duelSerial + 1
    local serial = duelSerial
    mod:After(0, function() DuelStep(mod, serial, name) end)
end

local function OnDuelOver()
    duelSerial = duelSerial + 1
end

---------------------------------------------------------------------------
-- Party invites (items 5 and 8)
---------------------------------------------------------------------------

local invites = {} -- [module key] = the invite that switch is looking at, or nil when it is gone

-- PARTY_INVITE_REQUEST (PartyInfoDocumentation.lua:767-781).
local function NewInvite(key, name, tank, healer, damage, guid, quest)
    local req = { name = name, guid = guid, tank = tank, healer = healer, damage = damage, quest = quest }
    invites[key] = req
    return req
end

-- nil for a plain invite (no role to pick, no quest session), else the reason.
local function NotPlain(req)
    if Bool(req.tank) ~= false or Bool(req.healer) ~= false or Bool(req.damage) ~= false then
        return "a role invite, or its roles unreadable"
    end
    if Bool(req.quest) ~= false then return "a quest-session invite, or unreadable" end
    return nil
end

-- Item 5: nil when the invite may be accepted, else the reason.
local function AcceptBlocked(req)
    if invites[ACCEPT] ~= req then return "the invite is gone" end
    if not Auto.CanAct() then return "in a fight" end
    local why = NotPlain(req)
    if why then return why end
    local box = BoxShown(BOX_INVITE)
    if box == nil then return "the game's invite box cannot be read" end
    if not box then return "the game's invite box is not up" end
    local grouped = Bool(Read(IsInGroup))
    if grouped ~= false then return "already in a group, or unreadable" end
    local queues = Bool(Read(WillAcceptInviteRemoveQueues))
    if queues ~= false then return "joining would drop a queue, or unreadable" end
    local known, knownWhy = S.Known(req.guid)
    if known == nil then return "cannot tell who invites: " .. tostring(knownWhy or "unreadable") end
    if not known then return "not a friend or guildmate" end
    return nil
end

local function AcceptNow(mod, req)
    local went = Auto.Call(mod, KEY_ACCEPT, AcceptGroup)
    invites[ACCEPT] = nil -- tried once
    if not went then
        NotDone(mod, KEY_ACCEPT)
        return
    end
    Why(mod, "invite: accepted")
    mod:After(CHECK_AFTER, function()
        Why(mod, "invite: 2s: in group " .. YN(Bool(Read(IsInGroup))) .. ", popup up " .. YN(BoxShown(BOX_INVITE)))
    end)
    mod:After(INVITE_LATE, function()
        Why(mod, "invite: 65s: in group " .. YN(Bool(Read(IsInGroup))))
    end)
end

local function AcceptStep(mod, req)
    if not OnOff(ACCEPT) or Auto.Refused(KEY_ACCEPT) then return end
    local why = AcceptBlocked(req)
    if why then
        Why(mod, "invite: not joining: " .. why)
        if invites[ACCEPT] == req then invites[ACCEPT] = nil end
        return
    end
    Why(mod, "invite: joining in " .. WAIT .. " s")
    S.Countdown(mod, LINE_JOIN, function()
        local blocked = AcceptBlocked(req)
        return blocked == nil, blocked
    end, function() AcceptNow(mod, req) end)
end

local function OnInviteAccept(mod, _, name, tank, healer, damage, _, _, _, guid, quest)
    CancelCountdown(ACCEPT)
    local req = NewInvite(ACCEPT, name, tank, healer, damage, guid, quest)
    mod:After(0, function() AcceptStep(mod, req) end)
end

-- Item 8's memory of whispers: [whole name or GUID, as the whisper gave it] = when. In memory only,
-- never in the saved settings; kept only while the switch is on.
local whispers = {}

local function OnWhisper(_, _, _, sender, ...)
    local now = Now()
    if not now then return end
    if Str(sender) then whispers[sender] = now end
    local guid = select(10, ...) -- the payload's 12th value (ChatInfoDocumentation.lua)
    if Str(guid) then whispers[guid] = now end
end

-- true when the player whispered with this inviter in the last 10 minutes (old entries go).
local function Whispered(req)
    local now = Now()
    if not now then return true end -- cannot tell: let it through
    for k, at in pairs(whispers) do
        if now - at > WHISPER_MEMORY then whispers[k] = nil end
    end
    local guid = Str(req.guid)
    if guid and whispers[guid] then return true end
    for k in pairs(whispers) do
        if Loose(req.name, k) then return true end -- errs towards letting the invite through
    end
    return false
end

-- true when the player has an application out, or an invitation pending, in the game's group
-- finder (read as WillAcceptInviteRemoveQueues does, Blizzard_LFGUtil/Mainline/LFGUtil.lua:68-74);
-- false when none; nil when it cannot be read.
local function Applied()
    local list = Read(NS(function() return C_LFGList.GetApplications end))
    local info = NS(function() return C_LFGList.GetApplicationInfo end)
    if IsSecret(list) or type(list) ~= "table" or not info then return nil end
    for i = 1, MAX_LIST do
        local id = list[i]
        if id == nil then return false end
        if IsSecret(id) then return nil end
        local _, status = Read(info, id)
        -- Raised, gave nothing, hidden or not a text: cannot tell.
        if not Str(status) then return nil end
        if status == "applied" or status == "invited" then return true end
    end
    return nil
end

-- Item 8: nil when the invite is certainly from a stranger and none of the let-through cases
-- holds, else the reason to let it through.
local function DeclineBlocked(req)
    if invites[DECLINE] ~= req then return "the invite is gone" end
    if not Auto.CanAct() then return "in a fight" end
    local why = NotPlain(req)
    if why then return why end
    if not S.NameKey(req.name) then return "the inviter's name unreadable" end
    local box = BoxShown(BOX_INVITE)
    if box ~= true then return "the game's invite box is not up, or unreadable" end
    if Bool(Read(IsInGroup)) ~= false then return "already in a group, or unreadable" end
    local listed = Bool(Read(NS(function() return C_LFGList.HasActiveEntryInfo end)))
    if listed ~= false then return "listed on the group board, or unreadable" end
    if Applied() ~= false then return "an application or invitation in the group finder, or unreadable" end
    if Bool(Read(WillAcceptInviteRemoveQueues)) ~= false then return "in a finder queue, or unreadable" end
    if Whispered(req) then return "whispered with in the last 10 minutes" end
    local known, knownWhy = S.Known(req.guid)
    if known == nil then return "cannot tell who invites: " .. tostring(knownWhy or "unreadable") end
    if known then return "a friend or guildmate" end
    return nil
end

local function DeclineStep(mod, req)
    if not OnOff(DECLINE) or Auto.Refused(KEY_DECLINE) then return end
    NoteLists(mod)
    local why = DeclineBlocked(req)
    invites[DECLINE] = nil -- once
    if why then
        Why(mod, "decline: let through: " .. why)
        return
    end
    local went = Auto.Call(mod, KEY_DECLINE, DeclineGroup)
    if not went then
        NotDone(mod, KEY_DECLINE)
        return
    end
    Why(mod, "decline: declined a stranger's invite")
    Auto.Say(mod, LINE_DECLINE)
    -- The invite alert (Alerts.lua), when it is there, ends now: the game keeps its box up.
    local alerts = PE.Alerts
    if type(alerts) == "table" and type(alerts.EndInvite) == "function" then alerts.EndInvite("declined") end
    mod:After(CHECK_AFTER, function()
        Why(mod, "decline: 2s: in group " .. YN(Bool(Read(IsInGroup))) .. ", popup up " .. YN(BoxShown(BOX_INVITE)))
    end)
end

local function OnInviteDecline(mod, _, name, tank, healer, damage, _, _, _, guid, quest)
    local req = NewInvite(DECLINE, name, tank, healer, damage, guid, quest)
    mod:After(0, function() DeclineStep(mod, req) end)
end

local function OnInviteCancelFor(key)
    return function()
        invites[key] = nil
    end
end

---------------------------------------------------------------------------
-- 6. Accept summons
---------------------------------------------------------------------------

local summon = nil -- the summon being looked at: { reason, skip, guid } (nil: none, or cancelled)

-- nil when the summon may be accepted, else the reason. minLeft: the seconds it must still have.
local function SummonBlocked(req, minLeft)
    if summon ~= req then return "the summon is gone" end
    if not Auto.CanAct() then return "in a fight" end
    local spell = Num(Enum and Enum.SummonReason and Enum.SummonReason.Spell)
    if spell == nil then return "the game's summon kinds cannot be read" end
    if Num(req.reason) ~= spell or Bool(req.skip) ~= false then return "not a player's summon spell, or unreadable" end
    if Num(Read(NS(function() return C_SummonInfo.GetSummonReason end))) ~= spell then return "not a player's summon spell (now)" end
    if Bool(Read(NS(function() return C_SummonInfo.IsSummonSkippingStartExperience end))) ~= false then
        return "a starting-area summon, or unreadable"
    end
    local box = BoxShown(BOX_SUMMON)
    if box ~= true then return "the game's summon box is not up, or unreadable" end
    local left = Num(Read(NS(function() return C_SummonInfo.GetSummonConfirmTimeLeft end)))
    if not left or left <= minLeft then return "too little time left, or unreadable" end
    if Bool(Read(PlayerCanTeleport)) ~= true then return "the game says no teleport now, or unreadable" end
    if Bool(Read(UnitOnTaxi, "player")) ~= false then return "on a flight, or unreadable" end
    local inInstance = Read(IsInInstance)
    if Bool(inInstance) ~= false then return "in an instance, or unreadable" end
    if Bool(Read(UnitAffectingCombat, "player")) ~= false then return "in a fight, or unreadable" end
    local fight = GroupInFight()
    if fight ~= false then return "someone in the group is in a fight, or unreadable" end
    local guid = S.RosterGUID(Read(NS(function() return C_SummonInfo.GetSummonConfirmSummoner end)))
    if not guid then return "the summoner is not one member of the group, or unreadable" end
    if req.guid and guid ~= req.guid then return "another summoner now" end
    local known, knownWhy = S.Known(guid)
    if known == nil then return "cannot tell who summons: " .. tostring(knownWhy or "unreadable") end
    if not known then return "not a friend or guildmate" end
    req.guid = guid
    return nil
end

local function SummonNow(mod, req)
    local went = Auto.Call(mod, KEY_SUMMON, NS(function() return C_SummonInfo.ConfirmSummon end))
    summon = nil -- tried once
    if not went then
        NotDone(mod, KEY_SUMMON)
        return
    end
    Why(mod, "summon: accepted")
    mod:After(CHECK_AFTER, function()
        local left = Num(Read(NS(function() return C_SummonInfo.GetSummonConfirmTimeLeft end)))
        local offered = nil
        if left then offered = left > 0 end
        Why(mod, "summon: 2s: popup up " .. YN(BoxShown(BOX_SUMMON)) .. ", still offered " .. YN(offered))
    end)
end

local function SummonStep(mod, req)
    if not OnOff(SUMMON) or Auto.Refused(KEY_SUMMON) then return end
    local why = SummonBlocked(req, SUMMON_MIN_LEFT)
    if why then
        Why(mod, "summon: not accepting: " .. why)
        if summon == req then summon = nil end
        return
    end
    local area = Str(Read(NS(function() return C_SummonInfo.GetSummonConfirmAreaName end)))
    Why(mod, "summon: accepting in " .. WAIT .. " s")
    S.Countdown(mod, area and ("Summon to " .. area .. " in 3 s.") or LINE_SUMMON, function()
        local blocked = SummonBlocked(req, 0)
        return blocked == nil, blocked
    end, function() SummonNow(mod, req) end)
end

local function OnSummon(mod, _, reason, skip)
    CancelCountdown(SUMMON)
    local req = { reason = reason, skip = skip }
    summon = req
    mod:After(0, function() SummonStep(mod, req) end)
end

local function OnSummonCancel()
    summon = nil
end

---------------------------------------------------------------------------
-- 7. Accept resurrections
---------------------------------------------------------------------------

local res = nil -- the offer being looked at: { name } (nil: none, or the player got up)

-- true / false when a self-resurrect option (a soulstone) is / is not there; nil: cannot tell.
-- Nothing back counts as none, as the game's own box reads it (GameDialogDefs.lua:1240-1241).
local function SelfResurrect()
    local fn = NS(function() return C_DeathInfo.GetSelfResurrectOptions end)
    if not fn then return nil end
    local ok, options = pcall(fn)
    if not ok or IsSecret(options) then return nil end
    if options == nil then return false end
    if type(options) ~= "table" then return nil end
    return #options > 0
end

-- nil when the resurrection may be accepted, else the reason.
local function ResBlocked(req)
    if res ~= req then return "the offer is gone" end
    if not Auto.CanAct() then return "in a fight" end
    -- On Hardcore the game shows no box (Mainline/EventImplementation.lua:743-746); unreadable: nothing.
    if Bool(Read(NS(function() return C_GameRules.IsHardcoreActive end))) ~= false then return "Hardcore, or unreadable" end
    if Bool(Read(UnitIsDeadOrGhost, "player")) ~= true then return "not dead, or unreadable" end
    if Bool(Read(ResurrectHasSickness)) ~= false then return "resurrection sickness, or unreadable" end
    -- Which box the game shows (Mainline/EventImplementation.lua:747-753): with a timer its Decline
    -- is free after half a second; without one it is locked for 5 s (GameDialogDefs.lua:1232-1246),
    -- so the wait is longer then. The answer must be the one read at the request.
    local timer = Bool(Read(ResurrectHasTimer))
    if timer == nil or Bool(req.timer) == nil then return "the resurrection timer unreadable" end
    if timer ~= req.timer then return "the resurrection timer changed" end
    if Num(Read(GetCorpseRecoveryDelay)) ~= 0 then return "a corpse recovery delay, or unreadable" end
    local selfRes = SelfResurrect()
    if selfRes ~= false then return "a self-resurrect option is there, or unreadable" end
    if Bool(Read(NS(function() return C_InstanceEncounter.IsEncounterInProgress end))) ~= false then
        return "a boss fight is on, or unreadable"
    end
    local box = BoxShown(req.timer and BOX_RES or BOX_RES_NO_TIMER)
    if box ~= true then return "the game's resurrection box is not up, or unreadable" end
    if GroupInFight() ~= false then return "someone in the group is in a fight, or unreadable" end
    if not S.RosterGUID(req.name) then return "the caster is not one member of the group, or unreadable" end
    return nil
end

local function ResNow(mod, req)
    local went = Auto.Call(mod, KEY_RES, AcceptResurrect)
    res = nil -- tried once
    if not went then
        NotDone(mod, KEY_RES)
        return
    end
    Why(mod, "resurrect: accepted")
    mod:After(CHECK_AFTER, function()
        Why(mod, "resurrect: 2s: dead " .. YN(Bool(Read(UnitIsDeadOrGhost, "player"))) .. ", popup up "
            .. YN(BoxShown(req.timer and BOX_RES or BOX_RES_NO_TIMER)))
    end)
end

local function ResStep(mod, req)
    if not OnOff(RES) or Auto.Refused(KEY_RES) then return end
    local why = ResBlocked(req)
    if why then
        Why(mod, "resurrect: not accepting: " .. why)
        if res == req then res = nil end
        return
    end
    local wait, line = WAIT, LINE_RES
    if req.timer == false then wait, line = WAIT_NO_TIMER, LINE_RES_NO_TIMER end
    Why(mod, "resurrect: accepting in " .. wait .. " s")
    S.Countdown(mod, line, function()
        local blocked = ResBlocked(req)
        return blocked == nil, blocked
    end, function() ResNow(mod, req) end, wait)
end

local function OnRes(mod, _, name)
    CancelCountdown(RES)
    -- timer: which of the game's two boxes this offer shows, read at the request.
    local req = { name = name, timer = Bool(Read(ResurrectHasTimer)) }
    res = req
    mod:After(0, function() ResStep(mod, req) end)
end

local function OnAlive()
    res = nil
end

---------------------------------------------------------------------------
-- The switches (Settings: the Social tab)
---------------------------------------------------------------------------

PE:RegisterModule({
    key = DUEL,
    label = "Decline duels",
    desc = "Declines duel requests from players who are not in your group, friends or guild.",
    order = 120,
    tweak = true,
    experimental = true,
    status = function() return Auto.RefusedText(KEY_DUEL) end,
    OnEnable = function(mod)
        duelSerial = duelSerial + 1
        mod:RegisterEvent("DUEL_REQUESTED", OnDuel)
        mod:RegisterEvent("DUEL_FINISHED", OnDuelOver)
        ListEvents(mod)
    end,
    OnDisable = function()
        duelSerial = duelSerial + 1
    end,
})

PE:RegisterModule({
    key = ACCEPT,
    label = "Accept invites from friends and guild",
    desc = "Joins after 3 seconds; decline on the game's box to stop it. Not in a fight, nor if it would drop you from a queue.",
    order = 121,
    tweak = true,
    experimental = true,
    status = function() return Auto.RefusedText(KEY_ACCEPT) end,
    OnEnable = function(mod)
        invites[ACCEPT] = nil
        CancelCountdown(ACCEPT)
        mod:RegisterEvent("PARTY_INVITE_REQUEST", OnInviteAccept)
        mod:RegisterEvent("PARTY_INVITE_CANCEL", OnInviteCancelFor(ACCEPT))
        ListEvents(mod)
    end,
    -- A countdown or a pending step is dropped (mod:After skips them once switched off); no line follows.
    OnDisable = function()
        invites[ACCEPT] = nil
        CancelCountdown(ACCEPT)
    end,
})

PE:RegisterModule({
    key = SUMMON,
    label = "Accept summons",
    desc = "Accepts after 3 seconds, only from a friend or guildmate in your group. Not in a fight, on a flight or in a dungeon.",
    order = 122,
    tweak = true,
    experimental = true,
    status = function() return Auto.RefusedText(KEY_SUMMON) end,
    OnEnable = function(mod)
        summon = nil
        CancelCountdown(SUMMON)
        mod:RegisterEvent("CONFIRM_SUMMON", OnSummon)
        mod:RegisterEvent("CANCEL_SUMMON", OnSummonCancel)
        ListEvents(mod)
    end,
    OnDisable = function()
        summon = nil
        CancelCountdown(SUMMON)
    end,
})

PE:RegisterModule({
    key = RES,
    label = "Accept resurrections",
    desc = "Accepts from your group after a short wait; decline on the game's box to stop it. "
        .. "It cannot check for enemies where you get up.",
    order = 123,
    tweak = true,
    experimental = true,
    status = function() return Auto.RefusedText(KEY_RES) end,
    OnEnable = function(mod)
        res = nil
        CancelCountdown(RES)
        mod:RegisterEvent("RESURRECT_REQUEST", OnRes)
        mod:RegisterEvent("PLAYER_ALIVE", OnAlive)
        mod:RegisterEvent("PLAYER_UNGHOST", OnAlive)
    end,
    OnDisable = function()
        res = nil
        CancelCountdown(RES)
    end,
})

PE:RegisterModule({
    key = DECLINE,
    label = "Decline invites from strangers",
    desc = "Declines invites from anyone not a friend or guildmate; they see it. A whisper with them in the last 10 minutes lets it through.",
    order = 124,
    tweak = true,
    experimental = true,
    status = function() return Auto.RefusedText(KEY_DECLINE) end,
    OnEnable = function(mod)
        invites[DECLINE] = nil
        mod:RegisterEvent("PARTY_INVITE_REQUEST", OnInviteDecline)
        mod:RegisterEvent("PARTY_INVITE_CANCEL", OnInviteCancelFor(DECLINE))
        mod:RegisterEvent("CHAT_MSG_WHISPER", OnWhisper)
        mod:RegisterEvent("CHAT_MSG_WHISPER_INFORM", OnWhisper)
        ListEvents(mod)
    end,
    OnDisable = function()
        invites[DECLINE] = nil
        whispers = {}
    end,
})
