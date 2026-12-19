-- Rules for the five social switches (Social.lua): Decline duels, Accept invites from friends and
-- guild, Accept summons, Accept resurrections, Decline invites from strangers.
-- Source: docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md, "Automation rules"
-- 1-9 and section 3; the plan's Task 5 and its rulings (no pause or skip; the 3-second wait and
-- the re-check; "lists loaded"; the exact lines; the keys). The game is the stand-in's
-- (tests/lib/fakeclient.lua, world.social). Each test names the rule it checks.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local KEYS = { "duelDecline", "inviteAccept", "summonAccept", "resAccept", "inviteDecline" }
-- Every call that acts on another player's request.
local ACTS = { AcceptGroup = true, DeclineGroup = true, CancelDuel = true, AcceptResurrect = true,
    ["C_SummonInfo.ConfirmSummon"] = true }

-- The people (names as the game may give them: a first and a last name; a realm after the last "-").
local FRIEND, FRIEND_GUID = "Toasty Nightfire", "Player-1-0000F001"
local GUILDIE, GUILD_GUID = "Mia Stormwind-Camelot", "Player-1-0000G001"
local BNET, BN_GUID = "Bram Oakheart", "Player-1-0000B001"
local STRANGER, STRANGER_GUID = "Grim Blackhand", "Player-1-0000S001"
local MATE, MATE_GUID = "Lena Brightwood", "Player-1-0000P001" -- in the group, and a friend
local NAMES = { "Toasty", "Nightfire", "Mia", "Stormwind", "Bram", "Oakheart", "Grim", "Blackhand", "Lena", "Brightwood" }

local LINE_JOIN = "Joining the group in 3 s."
local LINE_RES = "Accepting the resurrection in 3 s."
local LINE_DUEL = "Declined a duel from a stranger."
local LINE_DECLINE = "Declined a group invite from a stranger."

-- A world with a friend, a guildmate, a Battle.net friend and (opts.group) a group mate.
-- opts.on: the switches; opts.setup(c) runs before the addon loads; opts.debug: the log on.
local function world(opts)
    opts = opts or {}
    local c, PE = T.new({ on = opts.on or {}, setup = function(c)
        local s = c.world.social
        s.friends = { { name = FRIEND, guid = FRIEND_GUID }, { name = MATE, guid = MATE_GUID } }
        c.world.guild = "Pocket Pals"
        s.guild = { { name = GUILDIE, guid = GUILD_GUID } }
        s.bnet = { { guid = BN_GUID, accounts = { { characterName = BNET, realmName = "Camelot" } } } }
        if opts.group then
            c.world.group = "party"
            c.world.units.party1 = { name = "Lena", surname = "Brightwood", guid = MATE_GUID, level = 10, health = 100,
                healthMax = 100 }
        end
        if opts.setup then opts.setup(c) end
    end })
    if opts.debug then PE:SetDebug(true) end
    c:advance(0.5) -- the friends list and the guild roster answer
    return c, PE
end

-- The acting calls, in order.
local function acts(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if ACTS[call.name] then out[#out + 1] = call.name end
    end
    return out
end

local function debugLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do out[#out + 1] = line end
    return out
end

local function hasLine(c, part)
    for _, line in ipairs(debugLines(c)) do if line:find(part, 1, true) then return true end end
    return false
end

local function held(c, event)
    for _, f in ipairs(c:_eventOrder(event)) do
        if c._state(f).events[event] then return true end
    end
    return false
end

local function source()
    local f = assert(io.open(T.addonDir .. "/Social.lua", "rb"))
    local src = f:read("*a")
    f:close()
    return src
end

---------------------------------------------------------------------------
-- Names (spec 3, "Names on Forever")
---------------------------------------------------------------------------

test("test_namekey_keeps_two_word_names", function()
    local c, PE = world()
    local S = PE.Social
    eq({ S.NameKey("Toasty Nightfire") }, { "Toasty Nightfire" })
    eq({ S.NameKey("Toasty Nightfire-Some Realm") }, { "Toasty Nightfire", "Some Realm" })
    eq({ S.NameKey("Mia") }, { "Mia" })
    eq({ S.NameKey("Mia-Camelot") }, { "Mia", "Camelot" })
    eq(S.NameKey(c:secret("Toasty Nightfire")), nil)
    eq(S.NameKey(""), nil)
    eq(S.NameKey(nil), nil)
    eq(S.NameKey(12), nil)
    c:assertClean()
end)

test("test_roster_match_zero_or_two_is_unknown", function()
    local c, PE = world({ group = true })
    local S = PE.Social
    eq(S.RosterGUID(MATE), MATE_GUID, "one match")
    eq(S.RosterGUID(MATE .. "-Camelot"), MATE_GUID, "the player's own realm")
    eq(S.RosterGUID(MATE .. "-Otherland"), nil, "another realm is someone else")
    eq(S.RosterGUID("Lena"), nil, "a first name alone is not the whole name")
    eq(S.RosterGUID(STRANGER), nil, "zero matches")
    c.world.units.party2 = { name = "Lena", surname = "Brightwood", guid = "Player-1-0000P002" }
    eq(S.RosterGUID(MATE), nil, "two matches")
    c.world.units.party2 = { name = "Ari", surname = "Vale", guid = c:secret("Player-1-0000P003") }
    eq(S.RosterGUID(MATE), nil, "a member's GUID unreadable")
    c.world.units.party2 = nil
    c.world.unitCallFails.UnitExists = true
    eq(S.RosterGUID(MATE), nil, "UnitExists raises: cannot tell")
    c.world.unitCallFails.UnitExists = nil
    local realExists = c.env.UnitExists
    rawset(c.env, "UnitExists", function(unit) if unit == "party3" then return 1 end return realExists(unit) end)
    eq(S.RosterGUID(MATE), nil, "UnitExists answers a non-boolean: cannot tell")
    rawset(c.env, "UnitExists", realExists)
    eq(S.RosterGUID(MATE), MATE_GUID, "back to normal")
    c.world.unitSecret = true
    eq(S.RosterGUID(MATE), nil, "names unreadable")
    c.world.unitSecret = false
    eq(S.RosterGUID(c:secret(MATE)), nil, "a secret name")
    c.world.group = "none"
    eq(S.RosterGUID(MATE), nil, "not in a group")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Who someone is (spec 3, "Who someone is"; SocialQueue.lua:177 order)
---------------------------------------------------------------------------

test("known: friend, Battle.net friend and guild member by GUID; a stranger is false", function()
    local c, PE = world({ on = { "duelDecline" } })
    local S = PE.Social
    eq(S.Known(FRIEND_GUID), true, "friend")
    eq(S.Known(BN_GUID), true, "Battle.net friend")
    eq(S.Known(GUILD_GUID), true, "guild member")
    eq(S.Known(STRANGER_GUID), false, "stranger")
    c:assertClean()
end)

test("known: a secret or missing GUID, or a check function missing, is nil", function()
    local on = { "duelDecline" }
    local c, PE = world({ on = on })
    local S = PE.Social
    eq(S.Known(c:secret(FRIEND_GUID)), nil, "secret GUID")
    eq(S.Known(nil), nil)
    eq(S.Known(""), nil)
    rawset(c.env, "IsGuildMember", nil)
    eq(S.Known(STRANGER_GUID), nil, "IsGuildMember missing")
    eq(S.Known(FRIEND_GUID), true, "a friend is still a friend")
    local c2, PE2 = world({ on = on })
    c2.env.C_BattleNet = {}
    eq(PE2.Social.Known(STRANGER_GUID), nil, "the Battle.net check missing")
    local c3, PE3 = world({ on = on })
    c3.env.C_FriendList = { ShowFriends = function() end }
    eq(PE3.Social.Known(STRANGER_GUID), nil, "the friends check missing")
    local c4, PE4 = world({ on = on })
    c4.env.C_FriendList = { IsFriend = function() error("boom") end }
    eq(PE4.Social.Known(STRANGER_GUID), nil, "the friends check raises")
    eq(#PE4.errors, 0)
    c4:assertClean()
end)

test("known: nil until the friends list and the guild roster have answered; nil while Battle.net is off", function()
    local c, PE = world({ on = { "duelDecline" }, setup = function(c) c.world.social.answer = false end })
    eq(PE.Social.Known(STRANGER_GUID), nil, "lists not loaded")
    c:fire("FRIENDLIST_UPDATE")
    eq(PE.Social.Known(STRANGER_GUID), nil, "guild roster not loaded")
    c:fire("GUILD_ROSTER_UPDATE", false)
    eq(PE.Social.Known(STRANGER_GUID), false, "both loaded")
    c.world.social.bnConnected = false
    eq(PE.Social.Known(STRANGER_GUID), nil, "Battle.net off: a Battle.net friend cannot be told")
    -- Not in a guild: the roster is not needed.
    local c2, PE2 = world({ on = { "duelDecline" }, setup = function(c) c.world.social.answer = false c.world.guild = nil end })
    c2:fire("FRIENDLIST_UPDATE")
    eq(PE2.Social.Known(STRANGER_GUID), false)
    c2:assertClean()
end)

test("known by name: whole names and the bare name; any list not readable is nil", function()
    local c, PE = world({ on = { "duelDecline" }, group = true })
    local S = PE.Social
    eq(S.KnownByName(FRIEND), true)
    eq(S.KnownByName("Mia Stormwind"), true, "the guildmate's bare name")
    eq(S.KnownByName("Mia Stormwind-Otherland"), true, "a bare-name match lets it through")
    eq(S.KnownByName(BNET), true, "a Battle.net friend's character")
    eq(S.KnownByName(MATE), true, "in the group")
    c.world.social.friends = { { name = FRIEND, guid = FRIEND_GUID } }
    eq(S.KnownByName(MATE), true, "in the group, and not a friend: the group match alone")
    eq(S.KnownByName(STRANGER), false)
    eq(S.KnownByName("Toasty"), true, "a first name alone matching a known whole name lets it through")
    eq(S.KnownByName("Toast"), false, "part of a first name is someone else")
    eq(S.KnownByName("Toasty Nightfall"), false, "another surname is someone else")
    eq(S.KnownByName(c:secret(STRANGER)), nil)
    c.world.social.friends[1] = { name = c:secret(FRIEND), guid = FRIEND_GUID }
    eq(S.KnownByName(STRANGER), nil, "a friend's name unreadable")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 4. Decline duels
---------------------------------------------------------------------------

test("duel: a certain stranger with every list loaded is declined once, with one line", function()
    local c = world({ on = { "duelDecline" } })
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(acts(c), { "CancelDuel" })
    eq(T.chatLines(c), { LINE_DUEL })
    c:advance(3)
    eq(acts(c), { "CancelDuel" }, "tried more than once")
    c:assertClean()
end)

local DUEL_LETS_THROUGH = {
    { "a friend by name", function(c) c:duelFrom(FRIEND) end },
    { "a friend's first name alone (the shape of the duel's name is not known yet)", function(c) c:duelFrom("Toasty") end },
    { "a guildmate's bare name from another realm", function(c) c:duelFrom("Mia Stormwind-Otherland") end },
    { "a Battle.net friend's character", function(c) c:duelFrom(BNET) end },
    { "a secret name", function(c) c:duelFrom(c:secret(STRANGER)) end },
    { "in a fight", function(c) c:enterCombat() c:duelFrom(STRANGER) end },
    { "the combat restriction", function(c) c.world.combatRestricted = true c:duelFrom(STRANGER) end },
    { "Battle.net off", function(c) c.world.social.bnConnected = false c:duelFrom(STRANGER) end },
    { "the duel ended before the next frame", function(c) c:duelFrom(STRANGER) c:fire("DUEL_FINISHED") end },
    { "the dueler's GUID is a friend's", function(c) c.world.social.dueler = FRIEND_GUID c:duelFrom(STRANGER) end },
    { "the dueler's GUID is unreadable", function(c) c.world.social.dueler = c:secret(STRANGER_GUID) c:duelFrom(STRANGER) end },
    { "the game's duel box is not up", function(c) c:duelFrom(STRANGER) c.world.popups.DUEL_REQUESTED = nil end },
    { "the boxes cannot be read", function(c) rawset(c.env, "StaticPopup_Visible", nil) c:duelFrom(STRANGER) end },
    { "UnitExists raises (the group cannot be read)", function(c) c.world.unitCallFails.UnitExists = true
        c:duelFrom(STRANGER) end },
    { "the death-duel box is up", function(c) c.world.popups[("duel_to_the_death_requested"):upper()] = true
        c:duelFrom(STRANGER) end },
}

test("duel: known, unreadable or in a fight: let through", function()
    for _, case in ipairs(DUEL_LETS_THROUGH) do
        local c, PE = world({ on = { "duelDecline" }, group = true })
        case[2](c)
        c:advance(0.5)
        if c.world.inCombat then c:leaveCombat() c:advance(1) end
        eq(acts(c), {}, case[1])
        eq(T.chatLines(c), {}, case[1] .. ": chat")
        check(#PE.errors == 0, case[1] .. ": an error was logged")
        c:assertClean(case[1])
    end
end)

test("duel: the friends list not loaded lets it through", function()
    local c = world({ on = { "duelDecline" }, setup = function(c) c.world.social.answer = false end })
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(acts(c), {})
    c:fire("FRIENDLIST_UPDATE")
    c:fire("GUILD_ROSTER_UPDATE", false)
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(acts(c), { "CancelDuel" }, "loaded now")
    c:assertClean()
end)

test("duel: a stranger's GUID from the dueler check agrees: declined", function()
    local c = world({ on = { "duelDecline" } })
    c.world.social.dueler = STRANGER_GUID
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(acts(c), { "CancelDuel" })
    c:assertClean()
end)

test("duel: a duel to the death is never listened to", function()
    local c = world({ on = { "duelDecline" } })
    check(not held(c, "DUEL_TO_THE_DEATH_REQUESTED"), "DUEL_TO_THE_DEATH_REQUESTED held")
    check(not source():find("DUEL_TO_THE_DEATH", 1, true), "Social.lua names the duel to the death")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 5. Accept invites from friends and guild
---------------------------------------------------------------------------

test("invite: a known inviter, the box up, alone, no role, no queue: the line, then AcceptGroup once after 3 s", function()
    for _, who in ipairs({ { FRIEND, FRIEND_GUID }, { GUILDIE, GUILD_GUID }, { BNET, BN_GUID } }) do
        local c, PE = world({ on = { "inviteAccept" } })
        c:inviteFrom(who[1], who[2])
        c:advance(0.5)
        eq(T.chatLines(c), { LINE_JOIN }, who[1])
        eq(acts(c), {}, who[1] .. ": before the 3 s")
        c:advance(2)
        eq(acts(c), {}, who[1] .. ": still before the 3 s")
        c:advance(1)
        eq(acts(c), { "AcceptGroup" }, who[1])
        eq(c:callsTo("AcceptGroup")[1].args.n, 0, "AcceptGroup takes nothing")
        c:advance(70)
        eq(acts(c), { "AcceptGroup" }, who[1] .. ": tried once")
        eq(T.chatLines(c), { LINE_JOIN }, who[1] .. ": one line")
        check(#PE.errors == 0, who[1])
        c:assertClean(who[1])
    end
end)

local INVITE_ACCEPT_STOPS = {
    { "a stranger", function(c) c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "a secret GUID", function(c) c:inviteFrom(FRIEND, c:secret(FRIEND_GUID)) end },
    { "no GUID", function(c) c:inviteFrom(FRIEND, nil) end },
    { "the game's box not shown", function(c) c:inviteFrom(FRIEND, FRIEND_GUID, { noBox = true }) end },
    { "the box cannot be read", function(c) rawset(c.env, "StaticPopup_Visible", nil) c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "already in a group", function(c) c.world.group = "party" c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "a role invite (tank)", function(c) c:inviteFrom(FRIEND, FRIEND_GUID, { tank = true }) end },
    { "a role invite (damage)", function(c) c:inviteFrom(FRIEND, FRIEND_GUID, { damage = true }) end },
    { "a role invite (healer)", function(c) c:inviteFrom(FRIEND, FRIEND_GUID, { healer = true }) end },
    { "a quest session", function(c) c:inviteFrom(FRIEND, FRIEND_GUID, { quest = true }) end },
    { "accepting would drop a queue", function(c) c.world.social.queues = true c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "the queue check unreadable", function(c) c.world.social.queues = c:secret(false) c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "the queue check missing", function(c) rawset(c.env, "WillAcceptInviteRemoveQueues", nil) c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "in a fight", function(c) c:enterCombat() c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "the combat restriction", function(c) c.world.combatRestricted = true c:inviteFrom(FRIEND, FRIEND_GUID) end },
}

test("invite: each rule failing in turn: nothing", function()
    for _, case in ipairs(INVITE_ACCEPT_STOPS) do
        local c, PE = world({ on = { "inviteAccept" } })
        case[2](c)
        c:advance(5)
        if c.world.inCombat then c:leaveCombat() c:advance(5) end
        eq(acts(c), {}, case[1])
        eq(T.chatLines(c), {}, case[1] .. ": chat")
        check(#PE.errors == 0, case[1] .. ": an error was logged")
        c:assertClean(case[1])
    end
end)

local INVITE_GONE = {
    { "the inviter took it back", function(c) c:cancelInvite() end },
    { "the player declined on the game's box", function(c) c.world.popups.PARTY_INVITE = nil end },
    { "already grouped", function(c) c.world.group = "party" end },
    { "a fight started", function(c) c:enterCombat() end },
    { "a queue was joined", function(c) c.world.social.queues = true end },
}

test("invite: the request gone or a rule broken during the 3 s: nothing", function()
    for _, case in ipairs(INVITE_GONE) do
        local c, PE = world({ on = { "inviteAccept" } })
        c:inviteFrom(FRIEND, FRIEND_GUID)
        c:advance(1)
        eq(T.chatLines(c), { LINE_JOIN }, case[1])
        case[2](c)
        c:advance(5)
        if c.world.inCombat then c:leaveCombat() c:advance(3) end
        eq(acts(c), {}, case[1])
        eq(T.chatLines(c), { LINE_JOIN }, case[1] .. ": another line")
        check(#PE.errors == 0, case[1])
        c:assertClean(case[1])
    end
end)

test("invite: the guild roster not loaded: a guildmate is not accepted", function()
    local c = world({ on = { "inviteAccept" }, setup = function(c) c.world.social.guildReady = false
        c.world.social.answer = false end })
    c:fire("FRIENDLIST_UPDATE")
    c:inviteFrom(GUILDIE, GUILD_GUID)
    c:advance(5)
    eq(acts(c), {})
    eq(T.chatLines(c), {})
    c:assertClean()
end)

test("invite: a second invite during the wait starts again; only the last is accepted, once", function()
    local c = world({ on = { "inviteAccept" } })
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(2)
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(5)
    eq(acts(c), {}, "the stranger's invite replaced the friend's")
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(1)
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(5)
    eq(acts(c), { "AcceptGroup" })
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 6. Accept summons
---------------------------------------------------------------------------

test("summon: every rule holds: the line with the place, then ConfirmSummon once after 3 s", function()
    local c, PE = world({ on = { "summonAccept" }, group = true })
    c:summonFrom(MATE, { area = "Goldshire" })
    c:advance(0.5)
    eq(T.chatLines(c), { "Summon to Goldshire in 3 s." })
    eq(acts(c), {})
    c:advance(3)
    eq(acts(c), { "C_SummonInfo.ConfirmSummon" })
    c:advance(5)
    eq(acts(c), { "C_SummonInfo.ConfirmSummon" }, "tried once")
    check(#PE.errors == 0)
    -- The place cannot be read: the line without it.
    local c2 = world({ on = { "summonAccept" }, group = true })
    c2:summonFrom(MATE, { area = c2:secret("Goldshire") })
    c2:advance(4)
    eq(T.chatLines(c2), { "Summon in 3 s." })
    eq(acts(c2), { "C_SummonInfo.ConfirmSummon" })
    c2:assertClean()
end)

local SUMMON_STOPS = {
    { "a friend who is not in the group", function(c) c:summonFrom(FRIEND) end },
    { "a stranger in the group", function(c) c.world.units.party1.guid = STRANGER_GUID c:summonFrom(MATE) end },
    { "in an instance", function(c) c.world.instance = true c:summonFrom(MATE) end },
    { "on a flight", function(c) c.world.social.onTaxi = true c:summonFrom(MATE) end },
    { "in a fight", function(c) c:enterCombat() c:summonFrom(MATE) end },
    { "a group member in a fight", function(c) c.world.units.party1.combat = true c:summonFrom(MATE) end },
    { "the game says no teleport", function(c) c.world.social.canTeleport = false c:summonFrom(MATE) end },
    { "under 4 s left", function(c) c:summonFrom(MATE, { timeLeft = 3.5 }) end },
    { "the time left unreadable", function(c) c:summonFrom(MATE, { timeLeft = c:secret(90) }) end },
    { "a starting-area summon", function(c) c:summonFrom(MATE, { skipStart = true }) end },
    { "a scenario summon", function(c) c:summonFrom(MATE, { reason = 1 }) end },
    { "the summoner unreadable", function(c) c:summonFrom(c:secret(MATE)) end },
    { "the box not shown", function(c) c:summonFrom(MATE) c.world.popups.CONFIRM_SUMMON = nil end },
}

test("summon: each rule failing in turn: nothing", function()
    for _, case in ipairs(SUMMON_STOPS) do
        local c, PE = world({ on = { "summonAccept" }, group = true })
        case[2](c)
        c:advance(5)
        if c.world.inCombat then c:leaveCombat() c:advance(5) end
        eq(acts(c), {}, case[1])
        eq(T.chatLines(c), {}, case[1] .. ": chat")
        check(#PE.errors == 0, case[1] .. ": an error was logged")
        c:assertClean(case[1])
    end
end)

test("summon: cancelled or declined during the 3 s: nothing", function()
    for _, gone in ipairs({ "cancel", "box", "time", "summoner" }) do
        local c = world({ on = { "summonAccept" }, group = true })
        c:summonFrom(MATE)
        c:advance(1)
        if gone == "cancel" then c:cancelSummon()
        elseif gone == "box" then c.world.popups.CONFIRM_SUMMON = nil
        elseif gone == "time" then c.world.social.summon.timeLeft = 0
        else
            -- Another group member (also a friend) is now the summoner, with no new event.
            c.world.units.party2 = { name = "Toasty", surname = "Nightfire", guid = FRIEND_GUID }
            c.world.social.summon.summoner = FRIEND
        end
        c:advance(5)
        eq(acts(c), {}, gone)
        c:assertClean(gone)
    end
end)

---------------------------------------------------------------------------
-- 7. Accept resurrections
---------------------------------------------------------------------------

test("resurrection: every rule holds: the line, then AcceptResurrect once after 3 s", function()
    local c, PE = world({ on = { "resAccept" }, group = true })
    c:resurrectFrom(MATE)
    c:advance(0.5)
    eq(T.chatLines(c), { LINE_RES })
    eq(acts(c), {})
    c:advance(3)
    eq(acts(c), { "AcceptResurrect" })
    c:advance(5)
    eq(acts(c), { "AcceptResurrect" }, "tried once")
    check(#PE.errors == 0)
    c:assertClean()
end)

local RES_STOPS = {
    { "resurrection sickness", function(c) c.world.social.res.sickness = true end },
    { "sickness unreadable", function(c) c.world.social.res.sickness = c:secret(false) end },
    { "a corpse recovery delay", function(c) c.world.social.res.delay = 5 end },
    { "a self-resurrect option (a soulstone)", function(c) c.world.social.res.options = { { name = "Soulstone" } } end },
    { "the self-resurrect check missing", function(c) c.env.C_DeathInfo = {} end },
    { "an encounter in progress", function(c) c.world.social.encounter = true end },
    { "a group member in a fight", function(c) c.world.units.party1.combat = true end },
    { "the caster is not in the group", "Grim Blackhand" },
    { "Hardcore", function(c) c.world.social.hardcore = true end },
    { "Hardcore cannot be read", function(c) c.env.C_GameRules = {} end },
    { "the timer unreadable", function(c) c.world.social.res.timer = c:secret(true) end },
}

test("resurrection: each rule failing in turn: nothing", function()
    for _, case in ipairs(RES_STOPS) do
        local c, PE = world({ on = { "resAccept" }, group = true })
        local from = MATE
        if type(case[2]) == "function" then case[2](c) else from = case[2] end
        c:resurrectFrom(from)
        c:advance(5)
        eq(acts(c), {}, case[1])
        eq(T.chatLines(c), {}, case[1] .. ": chat")
        check(#PE.errors == 0, case[1] .. ": an error was logged")
        c:assertClean(case[1])
    end
end)

-- Ruling (Task 5 review): without a timer the game's box (RESURRECT_NO_TIMER) locks its Decline
-- for 5 s, so the wait is 8 s: the player has 3 s after the button unlocks.
test("resurrection: without a timer the wait is 8 s, with its own line", function()
    local c, PE = world({ on = { "resAccept" }, group = true, setup = function(c) c.world.social.res.timer = false end })
    c:resurrectFrom(MATE)
    check(c.world.popups.RESURRECT_NO_TIMER, "the stand-in did not show the no-timer box")
    c:advance(0.5)
    eq(T.chatLines(c), { "Accepting the resurrection in 8 s." })
    c:advance(7.4) -- 7.9 s after the request
    eq(acts(c), {}, "accepted before 8 s")
    c:advance(0.5)
    eq(acts(c), { "AcceptResurrect" })
    c:advance(10)
    eq(acts(c), { "AcceptResurrect" }, "tried once")
    check(#PE.errors == 0)
    -- The player declines on the box after it unlocks (it goes): nothing.
    local c2 = world({ on = { "resAccept" }, group = true, setup = function(c) c.world.social.res.timer = false end })
    c2:resurrectFrom(MATE)
    c2:advance(6)
    c2.world.popups.RESURRECT_NO_TIMER = nil
    c2:advance(5)
    eq(acts(c2), {})
    -- The timer answer changes between the request and the wait's end: nothing.
    local c3 = world({ on = { "resAccept" }, group = true })
    c3:resurrectFrom(MATE)
    c3:advance(1)
    c3.world.social.res.timer = false
    c3:advance(10)
    eq(acts(c3), {})
    -- With a timer, only the box with a timer counts.
    local c4 = world({ on = { "resAccept" }, group = true })
    c4:resurrectFrom(MATE)
    c4.world.popups.RESURRECT_NO_SICKNESS = nil
    c4.world.popups.RESURRECT_NO_TIMER = true
    c4:advance(10)
    eq(acts(c4), {})
    c4:assertClean()
end)

test("resurrection: up again, or the box gone, during the 3 s: nothing", function()
    for _, gone in ipairs({ "alive", "unghost", "box" }) do
        local c = world({ on = { "resAccept" }, group = true })
        c:resurrectFrom(MATE)
        c:advance(1)
        if gone == "alive" then c:standUp()
        elseif gone == "unghost" then c:fire("PLAYER_UNGHOST")
        else c.world.popups.RESURRECT_NO_SICKNESS = nil end
        c:advance(5)
        eq(acts(c), {}, gone)
        c:assertClean(gone)
    end
end)

test("resurrection: the self-resurrect option is never used", function()
    check(not source():find("UseSelfResurrectOption", 1, true), "Social.lua names UseSelfResurrectOption")
end)

---------------------------------------------------------------------------
-- 8. Decline invites from strangers
---------------------------------------------------------------------------

test("stranger invite: a certain stranger is declined once, with one line", function()
    local c, PE = world({ on = { "inviteDecline" } })
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(0.5)
    eq(acts(c), { "DeclineGroup" })
    eq(T.chatLines(c), { LINE_DECLINE })
    c:advance(5)
    eq(acts(c), { "DeclineGroup" }, "tried once")
    check(#PE.errors == 0)
    c:assertClean()
end)

local DECLINE_LETS_THROUGH = {
    { "a friend", function(c) c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "listed on the group board", function(c) c.world.social.lfgListed = true c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the group board unreadable", function(c) c.world.social.lfgListed = c:secret(false) c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "whispered by them", function(c) c:whisperIn(STRANGER) c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "whispered to them", function(c) c:whisperOut(STRANGER) c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "whispered to them with the realm", function(c) c:whisperOut(STRANGER .. "-Camelot") c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "whispered with another realm spelt another way", function(c) c:whisperIn(STRANGER .. "-OtherRealm")
        c:inviteFrom(STRANGER .. "-Other Realm", STRANGER_GUID) end },
    { "whispered from another name shape, the same GUID", function(c) c:whisperIn("Grim", nil, STRANGER_GUID)
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "an application out in the group finder", function(c) c.world.social.applications = { { id = 7, status = "applied" } }
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "an invitation pending in the group finder", function(c) c.world.social.applications = { { id = 8, status = "invited" } }
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the finder's applications unreadable", function(c) c.world.social.applications = { { id = 9, status = c:secret("none") } }
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the finder's application info raises", function(c) c.world.social.applications = { { id = 10, status = "none" } }
        local real = c.env.C_LFGList
        c.env.C_LFGList = { HasActiveEntryInfo = real.HasActiveEntryInfo, GetApplications = real.GetApplications,
            GetApplicationInfo = function() error("boom") end }
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the finder's application info gives nothing", function(c) c.world.social.applications = { { id = 11, status = "none" } }
        local real = c.env.C_LFGList
        c.env.C_LFGList = { HasActiveEntryInfo = real.HasActiveEntryInfo, GetApplications = real.GetApplications,
            GetApplicationInfo = function() end }
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the finder's application status is not a text", function(c) c.world.social.applications = { { id = 12, status = 3 } }
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the finder's table is not a table", function(c) c.env.C_LFGList = 5 c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the finder's applications missing", function(c) local real = c.env.C_LFGList
        c.env.C_LFGList = { HasActiveEntryInfo = real.HasActiveEntryInfo } c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "in a finder queue", function(c) c.world.social.queues = true c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the queue check unreadable", function(c) c.world.social.queues = c:secret(false) c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the queue check missing", function(c) rawset(c.env, "WillAcceptInviteRemoveQueues", nil)
        c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "already in a group", function(c) c.world.group = "party" c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "the game's box not up", function(c) c:inviteFrom(STRANGER, STRANGER_GUID) c.world.popups.PARTY_INVITE = nil end },
    { "a role invite", function(c) c:inviteFrom(STRANGER, STRANGER_GUID, { healer = true }) end },
    { "a quest session", function(c) c:inviteFrom(STRANGER, STRANGER_GUID, { quest = true }) end },
    { "an unreadable GUID", function(c) c:inviteFrom(STRANGER, c:secret(STRANGER_GUID)) end },
    { "an unreadable name", function(c) c:inviteFrom(c:secret(STRANGER), STRANGER_GUID) end },
    { "Battle.net off", function(c) c.world.social.bnConnected = false c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "in a fight", function(c) c:enterCombat() c:inviteFrom(STRANGER, STRANGER_GUID) end },
    { "taken back before the next frame", function(c) c:inviteFrom(STRANGER, STRANGER_GUID) c:cancelInvite() end },
}

test("stranger invite: let-through cases: nothing", function()
    for _, case in ipairs(DECLINE_LETS_THROUGH) do
        local c, PE = world({ on = { "inviteDecline" } })
        case[2](c)
        c:advance(0.5)
        if c.world.inCombat then c:leaveCombat() c:advance(1) end
        eq(acts(c), {}, case[1])
        eq(T.chatLines(c), {}, case[1] .. ": chat")
        check(#PE.errors == 0, case[1] .. ": an error was logged")
        c:assertClean(case[1])
    end
end)

test("stranger invite: finished applications in the group finder do not let it through", function()
    local c = world({ on = { "inviteDecline" } })
    c.world.social.applications = { { id = 3, status = "declined" }, { id = 4, status = "cancelled" } }
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(0.5)
    eq(acts(c), { "DeclineGroup" })
    c:assertClean()
end)

test("stranger invite: lists not loaded lets it through", function()
    local c = world({ on = { "inviteDecline" }, setup = function(c) c.world.social.answer = false end })
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(0.5)
    eq(acts(c), {})
    c:assertClean()
end)

test("stranger invite: a whisper more than 10 minutes ago no longer lets it through", function()
    local c = world({ on = { "inviteDecline" } })
    c:whisperIn(STRANGER)
    c:advance(601)
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(0.5)
    eq(acts(c), { "DeclineGroup" })
    c:assertClean()
end)

test("stranger invite: the whisper memory is never in the saved settings", function()
    local c, PE = world({ on = { "inviteDecline" } })
    c:whisperIn(STRANGER)
    c:whisperOut(STRANGER)
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(1)
    local seen = {}
    local function scan(v, path)
        if type(v) == "string" then
            check(not v:find("Grim", 1, true), "a name is saved at " .. path)
        elseif type(v) == "table" and not seen[v] then
            seen[v] = true
            for k, x in pairs(v) do
                if type(k) == "string" then check(not k:find("Grim", 1, true), "a name is a saved key at " .. path) end
                scan(x, path .. "." .. tostring(k))
            end
        end
    end
    scan(rawget(c.env, "PocketEssentialsDB"), "PocketEssentialsDB")
    scan(rawget(c.env, "PocketEssentialsCharDB"), "PocketEssentialsCharDB")
    -- The whisper events are held only while the switch is on (nothing else holds them here).
    check(held(c, "CHAT_MSG_WHISPER") and held(c, "CHAT_MSG_WHISPER_INFORM"), "the whispers are not listened to")
    PE:SetModuleEnabled("inviteDecline", false)
    check(not held(c, "CHAT_MSG_WHISPER") and not held(c, "CHAT_MSG_WHISPER_INFORM"), "a whisper event held after Off")
    c:assertClean()
end)

test("both invite switches On: a known inviter is accepted, a stranger declined, an unknown one left alone", function()
    local on = { "inviteAccept", "inviteDecline" }
    local c = world({ on = on })
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(4)
    eq(acts(c), { "AcceptGroup" })
    eq(T.chatLines(c), { LINE_JOIN })
    local c2 = world({ on = on })
    c2:inviteFrom(STRANGER, STRANGER_GUID)
    c2:advance(4)
    eq(acts(c2), { "DeclineGroup" })
    eq(T.chatLines(c2), { LINE_DECLINE })
    local c3 = world({ on = on })
    c3:inviteFrom(STRANGER, c3:secret(STRANGER_GUID))
    c3:advance(4)
    eq(acts(c3), {})
    eq(T.chatLines(c3), {})
    c3:assertClean()
end)

---------------------------------------------------------------------------
-- Shared rules
---------------------------------------------------------------------------

test("test_no_popup_function_is_ever_called", function()
    local src = source()
    for _, word in ipairs({ "StaticPopup_Hide", "StaticPopup_Show", "StaticPopupSpecial", ":Click(", ":Hide(", ":Show(",
            ":Disable(", ":Enable(", "AcceptDuel", "DeclineResurrect", "CancelSummon", "UseSelfResurrectOption",
            "CreateFrame", "hooksecurefunc", "LFGInvitePopup" }) do
        check(not src:find(word, 1, true), "Social.lua contains " .. word)
    end
end)

test("test_two_second_and_65_second_lines", function()
    local c = world({ on = { "inviteAccept" }, debug = true, setup = function(c) c.world.social.react = true end })
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(3.5)
    eq(acts(c), { "AcceptGroup" })
    c:advance(2.5)
    check(hasLine(c, "invite: 2s: in group y, popup up y"), "no 2 s line")
    c.world.popups.PARTY_INVITE = nil
    c:advance(65)
    check(hasLine(c, "invite: 65s: in group y"), "no 65 s line")
    -- Off before the 65 s: no line.
    local c2, PE2 = world({ on = { "inviteAccept" }, debug = true })
    c2:inviteFrom(FRIEND, FRIEND_GUID)
    c2:advance(4)
    PE2:SetModuleEnabled("inviteAccept", false)
    c2:advance(70)
    check(not hasLine(c2, "invite: 65s"), "a 65 s line after Off")
    -- The other switches' 2 s lines.
    local c3 = world({ on = { "summonAccept", "resAccept", "duelDecline", "inviteDecline" }, group = true, debug = true })
    c3:summonFrom(MATE)
    c3:advance(6)
    check(hasLine(c3, "summon: 2s:"), "no summon 2 s line")
    c3:resurrectFrom(MATE)
    c3:advance(6)
    check(hasLine(c3, "resurrect: 2s:"), "no resurrection 2 s line")
    c3:duelFrom(STRANGER)
    c3:advance(3)
    check(hasLine(c3, "duel: 2s:"), "no duel 2 s line")
    c3.world.group = "none"
    c3:inviteFrom(STRANGER, STRANGER_GUID)
    c3:advance(3)
    check(hasLine(c3, "decline: 2s:"), "no decline 2 s line")
    c3:assertClean()
end)

test("test_no_names_in_debug_lines", function()
    local c = world({ on = KEYS, group = true, debug = true, setup = function(c) c.world.social.react = true end })
    c:whisperIn(STRANGER)
    c:duelFrom(STRANGER)
    c:duelFrom(FRIEND)
    c:advance(3)
    c:summonFrom(MATE, { area = "Goldshire" })
    c:advance(6)
    c:resurrectFrom(MATE)
    c:advance(6)
    c:resurrectFrom(STRANGER)
    c:advance(6)
    c.world.group = "none"
    c.world.units.party1 = nil
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(3)
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(70)
    local lines = debugLines(c)
    check(#lines > 0, "no debug lines")
    local social = 0
    for _, line in ipairs(lines) do
        if line:find(" social: ", 1, true) then social = social + 1 end
        for _, n in ipairs(NAMES) do check(not line:find(n, 1, true), "a debug line names a player: " .. line) end
        check(not line:find("Goldshire", 1, true), "a debug line names the place: " .. line)
        check(not line:find("Player-1-", 1, true), "a debug line holds a GUID: " .. line)
    end
    check(social >= 8, "too few social lines: " .. social)
    c:assertClean()
end)

local EVENTS = {
    duelDecline = { "DUEL_REQUESTED", "DUEL_FINISHED", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE" },
    inviteAccept = { "PARTY_INVITE_REQUEST", "PARTY_INVITE_CANCEL", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE" },
    summonAccept = { "CONFIRM_SUMMON", "CANCEL_SUMMON", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE" },
    resAccept = { "RESURRECT_REQUEST", "PLAYER_ALIVE", "PLAYER_UNGHOST" },
    inviteDecline = { "PARTY_INVITE_REQUEST", "PARTY_INVITE_CANCEL", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
        "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE" },
}

-- With every other feature Off (the default), nothing holds these events but the social switches.
test("test_off_registers_nothing", function()
    local all = {}
    for _, list in pairs(EVENTS) do for _, e in ipairs(list) do all[e] = true end end
    local c, PE = world({ group = true })
    for e in pairs(all) do check(not held(c, e), e .. " held while every social switch is Off") end
    -- Nothing at all happens with every switch Off.
    c:duelFrom(STRANGER)
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:summonFrom(MATE)
    c:resurrectFrom(MATE)
    c:advance(5)
    eq(acts(c), {})
    eq(T.chatLines(c), {})
    eq(#c:callsTo("C_FriendList.ShowFriends"), 0, "the friends list was asked for while Off")
    for _, key in ipairs(KEYS) do
        local mod = PE:GetModule(key)
        check(mod, "no module " .. key)
        PE:SetModuleEnabled(key, true)
        for _, e in ipairs(EVENTS[key]) do
            local n = 0
            for _, f in ipairs(c:_eventOrder(e)) do if c._state(f).events[e] then n = n + 1 end end
            check(n > 0, key .. ": " .. e .. " not held while On")
        end
        PE:SetModuleEnabled(key, false)
    end
    for e in pairs(all) do check(not held(c, e), e .. " still held after every social switch went Off") end
    c:assertClean()
end)

test("test_switch_off_during_countdown_cancels", function()
    local flows = {
        { "inviteAccept", function(c) c:inviteFrom(FRIEND, FRIEND_GUID) end },
        { "summonAccept", function(c) c:summonFrom(MATE) end },
        { "resAccept", function(c) c:resurrectFrom(MATE) end },
    }
    for _, flow in ipairs(flows) do
        local grouped = flow[1] ~= "inviteAccept"
        local c, PE = world({ on = { flow[1] }, group = grouped })
        flow[2](c)
        c:advance(1)
        eq(#T.chatLines(c), 1, flow[1] .. ": no countdown line")
        PE:SetModuleEnabled(flow[1], false)
        c:advance(5)
        eq(acts(c), {}, flow[1] .. ": acted after Off")
        -- Off and On again within the wait: still nothing (the old countdown is gone).
        local c2, PE2 = world({ on = { flow[1] }, group = grouped })
        flow[2](c2)
        c2:advance(1)
        PE2:SetModuleEnabled(flow[1], false)
        PE2:SetModuleEnabled(flow[1], true)
        c2:advance(5)
        eq(acts(c2), {}, flow[1] .. ": acted after Off and On")
        c2:assertClean(flow[1])
    end
end)

local REFUSALS = {
    { "duelDecline", "social:cancelDuel", "CancelDuel", "Decline duels", function(c) c:duelFrom(STRANGER) end },
    { "inviteAccept", "social:acceptGroup", "AcceptGroup", "Accept invites from friends and guild",
        function(c) c:inviteFrom(FRIEND, FRIEND_GUID) end },
    { "summonAccept", "social:confirmSummon", "C_SummonInfo.ConfirmSummon", "Accept summons", function(c) c:summonFrom(MATE) end },
    { "resAccept", "social:acceptResurrect", "AcceptResurrect", "Accept resurrections", function(c) c:resurrectFrom(MATE) end },
    { "inviteDecline", "social:declineGroup", "DeclineGroup", "Decline invites from strangers",
        function(c) c:inviteFrom(STRANGER, STRANGER_GUID) end },
}

test("test_refused_call_is_remembered", function()
    for _, case in ipairs(REFUSALS) do
        local key, refKey, fn, label, ask = case[1], case[2], case[3], case[4], case[5]
        local grouped = key ~= "inviteAccept" and key ~= "inviteDecline"
        local c, PE = world({ on = { key }, group = grouped, setup = function(c) c.world.social.refuse[fn] = true end })
        ask(c)
        c:advance(5)
        eq(#c:callsTo(fn), 1, key .. ": the call")
        check(PE.Auto.Refused(refKey), key .. ": not remembered")
        local lines = T.chatLines(c)
        eq(lines[#lines], label .. ": the game does not allow this here.", key .. ": the refusal line")
        eq(PE:GetModule(key):status(), "Stopped: the game refused it. It tries again after the next Pocket Essentials update.", key .. ": the row")
        eq(PE.db.autoRefused[refKey], PE.AddonVersion(), key .. ": not saved")
        local n = #lines
        if key == "resAccept" then c:standUp() c:advance(1) end
        if key == "summonAccept" then c:cancelSummon() c:advance(1) end
        if key == "inviteAccept" or key == "inviteDecline" then c:cancelInvite() c:advance(1) end
        ask(c)
        c:advance(5)
        eq(#c:callsTo(fn), 1, key .. ": called again after a refusal")
        eq(#T.chatLines(c), n, key .. ": another line after a refusal (no countdown either)")
        -- The block itself is kept for the Help tab (Core.lua); nothing else went wrong.
        for _, e in ipairs(PE.errors) do eq(e.module, "blocked", key .. ": an error that is not the block") end
        eq(#c.errors, 0, key .. ": a Lua error")
    end
end)

test("rows: the Social tab holds the five switches, Off by default, experimental, with the plain help", function()
    local c, PE = T.new({})
    local want = {
        duelDecline = { "Decline duels", "Declines duel requests from players who are not in your group, friends or guild." },
        inviteAccept = { "Accept invites from friends and guild",
            "Joins after 3 seconds; decline on the game's box to stop it. Not in a fight, nor if it would drop you from a queue." },
        summonAccept = { "Accept summons",
            "Accepts after 3 seconds, only from a friend or guildmate in your group. Not in a fight, on a flight or in a dungeon." },
        resAccept = { "Accept resurrections", "Accepts from your group after a short wait; decline on the game's box to stop it. "
            .. "It cannot check for enemies where you get up." },
        inviteDecline = { "Decline invites from strangers",
            "Declines invites from anyone not a friend or guildmate; they see it. A whisper with them in the last 10 minutes lets it through." },
    }
    local tab
    for _, t in ipairs(PE.SETTINGS_TABS) do if t.id == "social" then tab = t end end
    check(tab, "no Social tab")
    eq(tab.label, "Social")
    eq(tab.tweaks, { "duelDecline", "inviteAccept", "summonAccept", "resAccept", "inviteDecline" })
    for key, w in pairs(want) do
        local mod = PE:GetModule(key)
        check(mod, "no module " .. key)
        eq({ mod.label, mod.desc }, w, key)
        eq(mod.tweak, true, key)
        eq(mod.experimental, true, key)
        check(not PE:IsModuleEnabled(key), key .. " on by default")
        eq(mod:status(), nil, key)
    end
    PE:OpenSettings("social")
    c:advance(0.2)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.30.0 final review: "cannot tell" says why (no behaviour change: nil still means cannot tell)
---------------------------------------------------------------------------

test("test_known_says_why_it_cannot_tell", function()
    local on = { "duelDecline" }
    local c, PE = world({ on = on, setup = function(c) c.world.social.answer = false end })
    local S = PE.Social
    eq({ S.Known(STRANGER_GUID) }, { nil, "friends list not loaded" })
    c:fire("FRIENDLIST_UPDATE")
    eq({ S.Known(STRANGER_GUID) }, { nil, "guild roster not loaded" })
    c:fire("GUILD_ROSTER_UPDATE", false)
    eq({ S.Known(STRANGER_GUID) }, { false })
    eq({ S.Known(FRIEND_GUID) }, { true })
    eq({ S.Known(c:secret(STRANGER_GUID)) }, { nil, "GUID unreadable" })
    c.world.social.bnConnected = false
    eq({ S.Known(STRANGER_GUID) }, { nil, "Battle.net not connected" })
    c.world.social.bnConnected = c:secret(true)
    eq({ S.Known(STRANGER_GUID) }, { nil, "Battle.net unreadable" })
    c.world.social.bnConnected = true
    rawset(c.env, "IsGuildMember", nil)
    eq({ S.Known(STRANGER_GUID) }, { nil, "guild check missing" })
    local c2, PE2 = world({ on = on })
    c2.env.C_FriendList = { ShowFriends = function() end }
    eq({ PE2.Social.Known(STRANGER_GUID) }, { nil, "friends check missing" })
    local c3, PE3 = world({ on = on })
    c3.env.C_BattleNet = {}
    eq({ PE3.Social.Known(STRANGER_GUID) }, { nil, "Battle.net friend check missing" })
    c3:assertClean()
end)

test("test_known_by_name_says_why_it_cannot_tell", function()
    local on = { "duelDecline" }
    local c, PE = world({ on = on, group = true })
    local S = PE.Social
    eq({ S.KnownByName(STRANGER) }, { false })
    eq({ S.KnownByName(c:secret(STRANGER)) }, { nil, "name unreadable" })
    c.world.social.bnConnected = false
    eq({ S.KnownByName(STRANGER) }, { nil, "Battle.net not connected" })
    c.world.social.bnConnected = c:secret(true)
    eq({ S.KnownByName(STRANGER) }, { nil, "Battle.net unreadable" })
    c.world.social.bnConnected = true
    c.world.unitCallFails.UnitExists = true
    eq({ S.KnownByName(STRANGER) }, { nil, "group unreadable" })
    c.world.unitCallFails.UnitExists = nil
    rawset(c.env, "GetGuildRosterInfo", nil)
    eq({ S.KnownByName(STRANGER) }, { nil, "guild roster function missing" })
    local c2, PE2 = world({ on = on, setup = function(c) c.world.social.answer = false end })
    eq({ PE2.Social.KnownByName(STRANGER) }, { nil, "friends list not loaded" })
    c2:fire("FRIENDLIST_UPDATE")
    eq({ PE2.Social.KnownByName(STRANGER) }, { nil, "guild roster not loaded" })
    local c3, PE3 = world({ on = on })
    rawset(c3.env, "BNConnected", nil)
    eq({ PE3.Social.KnownByName(STRANGER) }, { nil, "Battle.net check missing" })
    local c4, PE4 = world({ on = on })
    c4.world.social.friends[1] = { name = c4:secret(FRIEND), guid = FRIEND_GUID }
    eq({ PE4.Social.KnownByName(STRANGER) }, { nil, "friends list unreadable" })
    c4:assertClean()
end)

test("test_cannot_tell_lines_carry_the_reason", function()
    -- The duel: Battle.net not connected.
    local c = world({ on = { "duelDecline" }, debug = true })
    c.world.social.bnConnected = false
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(acts(c), {})
    check(hasLine(c, "duel: let through: cannot tell by name: Battle.net not connected"), "no duel reason line")
    -- The duel: the guild roster function missing.
    local c2 = world({ on = { "duelDecline" }, debug = true })
    rawset(c2.env, "GetGuildRosterInfo", nil)
    c2:duelFrom(STRANGER)
    c2:advance(0.5)
    eq(acts(c2), {})
    check(hasLine(c2, "duel: let through: cannot tell by name: guild roster function missing"), "no roster line")
    -- The stranger's invite: Battle.net not connected.
    local c3 = world({ on = { "inviteDecline" }, debug = true })
    c3.world.social.bnConnected = false
    c3:inviteFrom(STRANGER, STRANGER_GUID)
    c3:advance(0.5)
    eq(acts(c3), {})
    check(hasLine(c3, "decline: let through: cannot tell who invites: Battle.net not connected"), "no invite reason line")
    -- The friend's invite before the friends list came.
    local c4 = world({ on = { "inviteAccept" }, debug = true, setup = function(c) c.world.social.answer = false end })
    c4:inviteFrom(FRIEND, FRIEND_GUID)
    c4:advance(0.5)
    check(hasLine(c4, "invite: not joining: cannot tell who invites: friends list not loaded"), "no accept reason line")
    for _, cl in ipairs({ c, c2, c3, c4 }) do
        for _, line in ipairs(debugLines(cl)) do
            check(not line:find("(a list not loaded, or unreadable)", 1, true), "the old catch-all reason: " .. line)
            for _, n in ipairs(NAMES) do check(not line:find(n, 1, true), "a debug line names a player: " .. line) end
        end
    end
    c4:assertClean()
end)

test("test_lists_line_once_at_first_decline_use", function()
    local LINE = "social: lists friends=loaded guild=loaded bnet=connected"
    local function count(c, part)
        local n = 0
        for _, line in ipairs(debugLines(c)) do if line:find(part, 1, true) then n = n + 1 end end
        return n
    end
    local c = world({ on = { "duelDecline", "inviteDecline" }, debug = true })
    eq(count(c, "social: lists "), 0, "a lists line before any request")
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(count(c, LINE), 1)
    c:fire("DUEL_FINISHED")
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(0.5)
    c:duelFrom(STRANGER)
    c:advance(0.5)
    eq(count(c, "social: lists "), 1, "more than one lists line in a session")
    -- The other answers.
    local c2 = world({ on = { "inviteDecline" }, debug = true, setup = function(c) c.world.social.answer = false end })
    c2.world.social.bnConnected = false
    c2:inviteFrom(STRANGER, STRANGER_GUID)
    c2:advance(0.5)
    eq(count(c2, "social: lists friends=not yet guild=not yet bnet=not connected"), 1)
    local c3 = world({ on = { "duelDecline" }, debug = true, setup = function(c) c.world.guild = nil end })
    c3.world.social.bnConnected = c3:secret(true)
    c3:duelFrom(STRANGER)
    c3:advance(0.5)
    eq(count(c3, "social: lists friends=loaded guild=not in a guild bnet=unreadable"), 1)
    local c4 = world({ on = { "duelDecline" }, debug = true })
    rawset(c4.env, "GetGuildRosterInfo", nil)
    c4:duelFrom(STRANGER)
    c4:advance(0.5)
    eq(count(c4, "social: lists friends=loaded guild=function missing bnet=connected"), 1)
    -- The accepting switches alone never write it.
    local c5 = world({ on = { "inviteAccept" }, debug = true })
    c5:inviteFrom(FRIEND, FRIEND_GUID)
    c5:advance(4)
    eq(count(c5, "social: lists "), 0, "a lists line from an accepting switch")
    c5:assertClean()
end)

return { known = KNOWN_FAILURES }
