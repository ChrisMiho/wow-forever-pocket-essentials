-- Rules for "Queue and invite alert" and "Quest XP preview" (Alerts.lua).
-- Sources: docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 7 and "Owner decisions" 1 and 2
-- (party invites count; chime READY_CHECK on Master at the alert and at 10 s left; the XP band counts only
-- quests ready to hand in). Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local function near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

local function start(keys, setup)
    local c, PE = T.new({ setup = setup })
    PE:SetDebug(true)
    for _, k in ipairs(keys or {}) do PE:SetModuleEnabled(k, true) end
    c:advance(0.1)
    return c, PE
end

local function debugLines(PE, key)
    local out = {}
    for _, line in ipairs(PE.db.debug.lines) do
        local text = line:match("^%S+ " .. key .. ": (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function has(list, part)
    for _, l in ipairs(list) do if l:find(part, 1, true) then return true end end
    return false
end

local function sounds(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if call.name == "PlaySound" then out[#out + 1] = { call.args[1], call.args[2] } end
    end
    return out
end

local function ourFrames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "Alerts.lua" then out[#out + 1] = rec end
    end
    return out
end

local function liveTickers(c)
    local n = 0
    for _, t in ipairs(c._tickers) do
        if t.addonFile == "Alerts.lua" and not t.cancelled then n = n + 1 end
    end
    return n
end

-- The alert's text, or nil when it is hidden.
local function alertText(c)
    for _, rec in ipairs(ourFrames(c)) do
        if rec.type == "Frame" and rec.shown and rec.regions[1] and c._state(rec.regions[1]).type == "FontString" then
            return c._state(rec.regions[1]).text or rec.regions[1]:GetText()
        end
    end
end

---------------------------------------------------------------------------
-- Queue and invite alert
---------------------------------------------------------------------------

test("invite alert: countdown from 60, one chime, a second at 10 s left, gone when answered, no timer left", function()
    local c, PE = start({ "queueAlert" })
    c.world.popups.PARTY_INVITE = true
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    eq(alertText(c), "Party invite: 1:00")
    eq(#sounds(c), 1)
    eq(sounds(c)[1], { c.env.SOUNDKIT.READY_CHECK, "Master" })
    eq(liveTickers(c), 1)
    c:advance(20)
    eq(alertText(c), "Party invite: 0:40")
    eq(#sounds(c), 1, "no second chime yet")
    c:advance(30)
    eq(alertText(c), "Party invite: 0:10")
    eq(#sounds(c), 2, "second chime at 10 s left")
    eq(sounds(c)[2], { c.env.SOUNDKIT.READY_CHECK, "Master" })
    c:advance(5)
    eq(#sounds(c), 2, "only once")
    -- The player answers: the game's pop-up goes.
    c.world.popups.PARTY_INVITE = nil
    c:advance(1)
    eq(alertText(c), nil, "alert still up")
    eq(liveTickers(c), 0, "a timer is left")
    check(has(debugLines(PE, "queueAlert"), "pop: invite closed (answered)"), "no closing line")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("invite alert ends at 60 s while the game's pop-up stays up, and on PARTY_INVITE_CANCEL", function()
    local c, PE = start({ "queueAlert" }, function(c2) c2.world.popups.PARTY_INVITE = true end)
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c:advance(61)
    eq(alertText(c), nil)
    eq(liveTickers(c), 0)
    check(has(debugLines(PE, "queueAlert"), "pop: invite closed (expired)"), "no expiry line")
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    check(alertText(c) ~= nil)
    c:fire("PARTY_INVITE_CANCEL", "Friend")
    eq(alertText(c), nil)
    eq(liveTickers(c), 0)
    c:assertClean()
end)

test("invite alert ends at 60 s when the pop-up cannot be read (no StaticPopup_Visible)", function()
    local c, PE = start({ "queueAlert" })
    rawset(c.env, "StaticPopup_Visible", nil)
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c:advance(30)
    eq(alertText(c), "Party invite: 0:30", "cannot tell: the alert stays")
    c:advance(31)
    eq(alertText(c), nil)
    eq(liveTickers(c), 0)
    check(has(debugLines(PE, "queueAlert"), "pop: invite closed (expired)"), "no expiry line")
    c:assertClean()
end)

test("a second invite while one is up starts a fresh 60 s with a fresh 10 s chime", function()
    local c, PE = start({ "queueAlert" })
    c.world.popups.PARTY_INVITE = true
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c:advance(51)
    eq(#sounds(c), 2, "first invite: alert chime and the 10 s chime")
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    eq(alertText(c), "Party invite: 1:00", "the countdown did not start again")
    c:advance(45)
    eq(#sounds(c), 2, "no chime before 10 s left")
    c:advance(6)
    eq(#sounds(c), 3, "no 10 s chime for the second invite")
    c:assertClean()
end)

-- 0.30.0 (spec 2026-12-17-0.30.0-automation-and-backlog.md, section 3): an addon may accept the
-- invite while the game's box stays up (the box does not know); the countdown ends once the player
-- is in a group, not only when the box goes.
test("test_alerts_invite_countdown_ends_when_grouped", function()
    local c, PE = start({ "queueAlert" })
    c.world.popups.PARTY_INVITE = true
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c:advance(5)
    eq(alertText(c), "Party invite: 0:55")
    c.world.group = "party" -- joined; the game's box is still up
    c:fire("GROUP_ROSTER_UPDATE")
    eq(alertText(c), nil, "the countdown stays up in a group")
    eq(liveTickers(c), 0, "a timer is left")
    check(has(debugLines(PE, "queueAlert"), "pop: invite closed (joined)"), "no closing line")
    -- Joined with no roster event: the next tick ends it.
    local c2 = start({ "queueAlert" })
    c2.world.popups.PARTY_INVITE = true
    c2:fire("PARTY_INVITE_REQUEST", "Friend")
    c2:advance(2)
    c2.world.group = "party"
    c2:advance(1.1)
    eq(alertText(c2), nil, "the tick did not end it")
    -- Already in a group when the invite came (cannot tell): the box decides, as before.
    local c3 = start({ "queueAlert" })
    c3.world.group = "party"
    c3.world.popups.PARTY_INVITE = true
    c3:fire("PARTY_INVITE_REQUEST", "Friend")
    c3:advance(5)
    eq(alertText(c3), "Party invite: 0:55")
    c3:assertClean()
end)

test("invite debug lines never hold the inviter's name", function()
    local c, PE = start({ "queueAlert" })
    c.world.popups.PARTY_INVITE = true
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c:advance(55)
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c:fire("PARTY_INVITE_CANCEL", "Friend")
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    c.world.popups.PARTY_INVITE = nil
    c:advance(2)
    check(#debugLines(PE, "queueAlert") > 0, "no debug lines at all")
    for _, line in ipairs(PE.db.debug.lines) do
        check(not line:find("Friend", 1, true), "a debug line names the inviter: " .. line)
    end
    c:assertClean()
end)

test("battleground path: a confirm shows the time left, closes when it is answered", function()
    local c, PE = start({ "queueAlert" })
    c.world.battlefields[1] = { status = "confirm", expires = 85 }
    c:fire("UPDATE_BATTLEFIELD_STATUS")
    eq(alertText(c), "Battleground ready: 1:25")
    eq(#sounds(c), 1)
    c:advance(3)
    c.world.battlefields[1].expires = 82
    c:advance(1)
    eq(alertText(c), "Battleground ready: 1:22")
    check(has(debugLines(PE, "queueAlert"), "pop: battleground 1 confirm, 85 s left"), "no pop line")
    c.world.battlefields[1] = { status = "none" }
    c:fire("UPDATE_BATTLEFIELD_STATUS")
    eq(alertText(c), nil)
    eq(liveTickers(c), 0)
    c:assertClean()
end)

test("battleground path: a missing GetBattlefieldPortExpiration shows ready with no number", function()
    local c, PE = start({ "queueAlert" })
    rawset(c.env, "GetBattlefieldPortExpiration", nil)
    c.world.battlefields[1] = { status = "confirm", expires = 85 }
    c:fire("UPDATE_BATTLEFIELD_STATUS")
    eq(alertText(c), "Battleground ready")
    eq(#sounds(c), 1)
    c:advance(30)
    eq(alertText(c), "Battleground ready", "no number to count: it stays until answered")
    check(has(debugLines(PE, "queueAlert"), "no port expiration on this client"), "no log line")
    c.world.battlefields[1] = { status = "queued" }
    c:fire("UPDATE_BATTLEFIELD_STATUS")
    eq(alertText(c), nil)
    c:assertClean()
end)

test("queue alert Off leaves nothing: no events, no timers, no frames, and Off again clears an alert", function()
    local c, PE = start({})
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    eq(#sounds(c), 0)
    eq(#c._tickers, 0)
    eq(#ourFrames(c), 0)
    for _, rec in ipairs(c:frames()) do
        check(not rec.events.PARTY_INVITE_REQUEST and not rec.events.UPDATE_BATTLEFIELD_STATUS, "an event is held while Off")
    end
    PE:SetModuleEnabled("queueAlert", true)
    c:fire("PARTY_INVITE_REQUEST", "Friend")
    check(alertText(c) ~= nil)
    PE:SetModuleEnabled("queueAlert", false)
    eq(alertText(c), nil)
    eq(liveTickers(c), 0)
    c:advance(70)
    eq(#sounds(c), 1, "a chime came after Off")
    c:assertClean()
end)

-- 0.30.0 final review: with "Decline invites from strangers" (Social.lua) on, a declined invite ends
-- the alert at once. The game hides its invite box only on PARTY_INVITE_CANCEL, so without this the
-- countdown ran on for 60 s after the decline. One chime at the invite itself is accepted.
local STRANGER, STRANGER_GUID = "Grim Blackhand", "Player-1-0000S001"
local FRIEND, FRIEND_GUID = "Toasty Nightfire", "Player-1-0000F001"

local function acting(c, name)
    local n = 0
    for _, call in ipairs(c.calls) do if call.name == name then n = n + 1 end end
    return n
end

test("test_alerts_declined_invite_ends_the_alert", function()
    local c, PE = start({ "queueAlert", "inviteDecline" })
    c:advance(0.5) -- the friends list answers
    c:inviteFrom(STRANGER, STRANGER_GUID)
    eq(#sounds(c), 1, "the chime at the invite")
    c:advance(0.1)
    eq(acting(c, "DeclineGroup"), 1, "DeclineGroup once")
    eq(alertText(c), nil, "the countdown runs on after the decline")
    eq(liveTickers(c), 0, "a timer is left")
    check(has(debugLines(PE, "queueAlert"), "pop: invite closed (declined)"), "no closing line")
    c:advance(65)
    eq(#sounds(c), 1, "a second chime after the decline")
    eq(acting(c, "DeclineGroup"), 1, "DeclineGroup more than once")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("test_alerts_off_or_absent_a_decline_still_works", function()
    -- The alert Off: the decline runs, nothing raises.
    local c, PE = start({ "inviteDecline" })
    c:advance(0.5)
    c:inviteFrom(STRANGER, STRANGER_GUID)
    c:advance(0.5)
    eq(acting(c, "DeclineGroup"), 1)
    eq(#sounds(c), 0)
    eq(#PE.errors, 0)
    c:assertClean()
    -- The alert's export gone altogether: the same.
    local c2, PE2 = start({ "queueAlert", "inviteDecline" })
    PE2.Alerts = nil
    c2:advance(0.5)
    c2:inviteFrom(STRANGER, STRANGER_GUID)
    c2:advance(0.5)
    eq(acting(c2, "DeclineGroup"), 1)
    eq(#PE2.errors, 0)
    c2:assertClean()
end)

test("test_alerts_accepted_invite_still_ends_on_joined", function()
    local c, PE = start({ "queueAlert", "inviteAccept" }, function(cl)
        cl.world.social.friends = { { name = FRIEND, guid = FRIEND_GUID } }
        cl.world.social.react = true
    end)
    c:advance(0.5)
    c:inviteFrom(FRIEND, FRIEND_GUID)
    c:advance(2)
    check(alertText(c) ~= nil, "the alert is gone during the 3 s wait")
    c:advance(2)
    eq(acting(c, "AcceptGroup"), 1)
    eq(alertText(c), nil, "the countdown runs on after joining")
    local lines = debugLines(PE, "queueAlert")
    check(has(lines, "pop: invite closed (joined)"), "no joined line")
    check(not has(lines, "(declined)"), "an accepted invite closed as declined")
    eq(#sounds(c), 1)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Quest XP preview
---------------------------------------------------------------------------

local BAR_W = 1000

-- The game's two containers; `shows` says which one shows the XP bar (1 main, 2 secondary, nil neither).
-- The other one shows the reputation bar. Returns the XP StatusBar.
local function xpBars(c, shows)
    local E = c.env
    local main = E.MainStatusTrackingBarContainer
    local second = rawget(E, "SecondaryStatusTrackingBarContainer") or E.CreateFrame("Frame", "SecondaryStatusTrackingBarContainer", E.UIParent)
    local enum = E.StatusTrackingBarInfo.BarsEnum
    local made
    for n, box in ipairs({ main, second }) do
        local xp, rep = E.CreateFrame("Frame", nil, box), E.CreateFrame("Frame", nil, box)
        for _, bar in ipairs({ xp, rep }) do
            local sb = E.CreateFrame("StatusBar", nil, bar)
            sb:SetSize(BAR_W, 12)
            sb:SetPoint("CENTER", E.UIParent, "CENTER", 0, 0)
            rawset(bar, "StatusBar", sb)
        end
        rawset(box, "bars", { [enum.Experience] = xp, [enum.Reputation] = rep })
        rawset(box, "shownBarIndex", shows == n and enum.Experience or enum.Reputation)
        rawset(box, "GetShownBar", function(self) return self.bars[self.shownBarIndex] end)
        if shows == n then made = xp.StatusBar end
    end
    return made
end

local function quests(c, list)
    c.world.questLog.quests = {}
    for i, q in ipairs(list) do
        c.world.questLog.quests[i] = { id = q.id, title = "Quest " .. q.id, header = q.header }
        c.world.readyForTurnIn[q.id] = q.ready
        c.world.rewardXP[q.id] = q.xp
    end
end

local function bandOf(c)
    for _, rec in ipairs(ourFrames(c)) do
        local tex = rec.regions[1]
        if tex and c._state(tex).type == "Texture" then
            local st = c._state(tex)
            return { shown = rec.shown and rec.parent and c._state(rec.parent).shown, left = st.points[1] and st.points[1].x,
                width = st.width, holder = rec }
        end
    end
end

local function started(setupQuests, shows, xp)
    local c, PE = T.new({})
    PE:SetDebug(true)
    local bar = xpBars(c, shows == nil and 1 or shows)
    c.world.xp = xp or { cur = 1000, max = 5000 }
    quests(c, setupQuests)
    PE:SetModuleEnabled("xpPreview", true)
    c:advance(1)
    return c, PE, bar
end

test("xp band: two ready quests (300 + 200) at 1000/5000 draw 20% to 30% of the XP bar", function()
    local c, PE, bar = started({ { id = 11, ready = true, xp = 300 }, { id = 12, ready = true, xp = 200 },
        { id = 13, ready = false, xp = 900 }, { id = 14, header = true } })
    local band = bandOf(c)
    check(band and band.shown, "no band")
    near(band.left, BAR_W * 0.2, "left")
    near(band.width, BAR_W * 0.1, "width")
    eq(c._state(band.holder.frame).parent, bar, "the band is on the XP bar")
    check(has(debugLines(PE, "xpPreview"), "2 ready, 500 xp, bar 1 (main)"), "no draw line")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("xp band: clipped at the end of the bar", function()
    local c = started({ { id = 11, ready = true, xp = 3000 } }, 1, { cur = 4000, max = 5000 })
    local band = bandOf(c)
    near(band.left, BAR_W * 0.8)
    near(band.width, BAR_W * 0.2)
end)

test("xp band: redraws when a quest is handed in or XP changes", function()
    local c = started({ { id = 11, ready = true, xp = 300 } })
    near(bandOf(c).width, BAR_W * 0.06)
    quests(c, {})
    c:fire("QUEST_REMOVED", 11)
    c:advance(1)
    check(not bandOf(c).shown, "band stays after the hand-in")
    quests(c, { { id = 12, ready = true, xp = 500 } })
    c.world.xp = { cur = 2000, max = 5000 }
    c:fire("PLAYER_XP_UPDATE", "player")
    c:advance(1)
    near(bandOf(c).left, BAR_W * 0.4)
    near(bandOf(c).width, BAR_W * 0.1)
end)

test("xp band: no ready quests hides it", function()
    local c, PE = started({ { id = 11, ready = false, xp = 300 } })
    local band = bandOf(c)
    check(not band or not band.shown, "band shown without a ready quest")
end)

test("xp band: GetQuestLogRewardXP missing or 0 hides it with one log line", function()
    local c, PE = started({ { id = 11, ready = true, xp = 0 } })
    local band = bandOf(c)
    check(not band or not band.shown, "band shown with 0 xp")
    for _ = 1, 3 do c:fire("PLAYER_XP_UPDATE", "player") c:advance(1) end
    local n = 0
    for _, l in ipairs(debugLines(PE, "xpPreview")) do if l:find("no band", 1, true) then n = n + 1 end end
    eq(n, 1, "one log line, not one per redraw")
    local c2, PE2 = T.new({})
    PE2:SetDebug(true)
    xpBars(c2, 1)
    quests(c2, { { id = 11, ready = true, xp = 300 } })
    rawset(c2.env, "GetQuestLogRewardXP", nil)
    PE2:SetModuleEnabled("xpPreview", true)
    c2:advance(1)
    local b2 = bandOf(c2)
    check(not b2 or not b2.shown, "band shown without the call")
    check(has(debugLines(PE2, "xpPreview"), "GetQuestLogRewardXP is missing"), "no missing line")
    eq(#PE2.errors, 0)
end)

test("xp band follows the shown bar: the secondary container, or none when XP is not shown", function()
    local c, PE, bar = started({ { id = 11, ready = true, xp = 300 } }, 2)
    check(bandOf(c).shown, "no band on the secondary bar")
    eq(c._state(bandOf(c).holder.frame).parent, bar)
    check(has(debugLines(PE, "xpPreview"), "bar 2 (secondary)"), "no secondary line")
    -- The game swaps the secondary container to reputation.
    local E = c.env
    rawset(E.SecondaryStatusTrackingBarContainer, "shownBarIndex", E.StatusTrackingBarInfo.BarsEnum.Reputation)
    c:fire("PLAYER_XP_UPDATE", "player")
    c:advance(1)
    check(not bandOf(c).shown, "band stays on a bar that no longer shows XP")
    check(has(debugLines(PE, "xpPreview"), "no XP bar shown"), "no hidden line")
    local c2 = started({ { id = 11, ready = true, xp = 300 } }, 0)
    local b2 = bandOf(c2)
    check(not b2 or not b2.shown, "band shown with no XP bar")
end)

-- Task 9 ruling: the preview never borrows the quest data (that decodes all of QuestieDB just to learn
-- that the log changed); it watches the quest log events itself.
test("xp band never borrows the quest data: it watches the quest log events itself", function()
    local c, PE = T.new({})
    PE:SetDebug(true)
    local acquired = 0
    local QD = PE.QuestData
    if type(QD) == "table" then
        QD.Acquire = function() acquired = acquired + 1 return true end
    else
        PE.QuestData = { Acquire = function() acquired = acquired + 1 return true end, OnChanged = function() end, Release = function() end }
    end
    xpBars(c, 1)
    c.world.xp = { cur = 1000, max = 5000 }
    quests(c, {})
    PE:SetModuleEnabled("xpPreview", true)
    c:advance(1)
    eq(acquired, 0, "the preview asked for the quest data")
    local held = {}
    for _, rec in ipairs(c:frames()) do
        for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
            if rec.events[ev] then held[ev] = true end
        end
    end
    check(held.QUEST_LOG_UPDATE and held.QUEST_ACCEPTED and held.QUEST_REMOVED, "the quest log events are not watched")
    -- A quest becomes ready: the log event alone redraws.
    quests(c, { { id = 11, ready = true, xp = 300 } })
    c:fire("QUEST_LOG_UPDATE")
    c:advance(1)
    check(bandOf(c) and bandOf(c).shown, "no band after QUEST_LOG_UPDATE")
    near(bandOf(c).width, BAR_W * 0.06)
    PE:SetModuleEnabled("xpPreview", false)
    eq(acquired, 0)
    c:assertClean()
end)

test("xp preview Off leaves nothing: no events, no timers, no frames", function()
    local c, PE = T.new({})
    xpBars(c, 1)
    quests(c, { { id = 11, ready = true, xp = 300 } })
    c:fire("PLAYER_XP_UPDATE", "player")
    c:advance(5)
    eq(#ourFrames(c), 0)
    eq(#c._tickers, 0)
    PE:SetModuleEnabled("xpPreview", true)
    c:advance(1)
    PE:SetModuleEnabled("xpPreview", false)
    for _, rec in ipairs(c:frames()) do
        check(not rec.events.PLAYER_XP_UPDATE and not rec.events.QUEST_LOG_UPDATE, "an event is held after Off")
    end
    check(not bandOf(c).shown)
    c:assertClean()
end)

test("xpPreview 0.29.0: a full feature row, no Experimental tag", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("xpPreview")
    check(mod ~= nil, "Quest XP preview did not register")
    eq(mod.experimental, nil)
    eq(mod.tweak, true)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
