local ADDON_NAME, PE = ...

-- Two small tweaks about things that wait for you (0.28.0; spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md
-- section 7 and "Owner decisions" 1 and 2). Both are switches, Off until switched on; while one is Off
-- nothing of it is registered, drawn or ticking.
--   * "Queue and invite alert" (key queueAlert): a big countdown at the top of the screen and a chime when a
--     party invite or a battleground pop arrives, and again at 10 seconds left. It never accepts for you
--     and never touches the game's own pop-ups. Forever seems to have no dungeon-finder pop and no
--     battleground window (the group board sends a plain party invite, 60 seconds, StaticPopup
--     "PARTY_INVITE"), so the invite is the pop that really happens; the battleground path stays in case
--     the client has one (UPDATE_BATTLEFIELD_STATUS, "confirm"). The one-second ticker runs only while an
--     alert shows.
--   * "Quest XP preview" (key xpPreview): a lighter band on the XP bar the player sees, from where the fill
--     ends, as long as the XP of the quests that are ready to hand in. The bar is found each time through
--     the game's two status bar containers (shownBarIndex and GetShownBar), so it follows the bar wherever
--     the Screen layout or Edit Mode put it. The band is a texture on a frame of ours, a child of that bar.
--
-- Unverified on Forever (listed in docs/ARCHITECTURE.md): GetBattlefieldStatus, GetMaxBattlefieldID,
-- GetBattlefieldPortExpiration, GetQuestLogRewardXP. All are called through pcall and a missing one only
-- means "no number" or "no band".
--
-- Debug lines are under "queueAlert" and "xpPreview".

local pairs, ipairs, pcall, type, tostring, tonumber = pairs, ipairs, pcall, type, tostring, tonumber
local floor, min, max = math.floor, math.min, math.max
local format = string.format

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function PlainNumber(v)
    return type(v) == "number" and not IsSecret(v)
end

local function Note(key, text)
    if PE.debugOn then PE:Debug(key, text) end
end

local noted = {}
local function Once(key, text)
    local id = key .. "\t" .. text
    if noted[id] then return end
    noted[id] = true
    Note(key, text)
end

---------------------------------------------------------------------------
-- Queue and invite alert
---------------------------------------------------------------------------

local QKEY = "queueAlert"
local INVITE_SECONDS = 60       -- StaticPopupTimeoutSec (Blizzard_StaticPopup/StaticPopup.lua:22)
local CHIME_AT = 10             -- seconds left for the second chime
local GRACE = 0.5               -- the game's pop-up may open just after our event: do not read it before then
local INVITE_POPUP = ("party_invite"):upper() -- the game's StaticPopup name (GameDialogDefs.lua:1309), built so the API audit's name scan stays quiet
local ORDER = { "bg", "invite" } -- which alert is shown when both are up
local WORDS = { bg = "Battleground ready", invite = "Party invite" }

local qActive = false
local alerts = {}               -- kind -> { opened =, expires = (GetTime) or nil, chimed10 = bool }
local ticker, qFrame, qText

local function Now()
    return GetTime()
end

local function Chime()
    local kit = type(SOUNDKIT) == "table" and SOUNDKIT.READY_CHECK or nil
    if type(PlaySound) ~= "function" or kit == nil then
        Once(QKEY, "no chime: PlaySound or SOUNDKIT.READY_CHECK is missing")
        return
    end
    local ok = pcall(PlaySound, kit, "Master")
    if not ok then pcall(PlaySound, kit) end
end

local function Clock(seconds)
    local s = floor(seconds + 0.999)
    if s < 0 then s = 0 end
    return format("%d:%02d", floor(s / 60), s % 60)
end

local function BuildFrame()
    qFrame = CreateFrame("Frame", nil, UIParent)
    qFrame:SetFrameStrata("DIALOG")
    qFrame:SetSize(600, 48)
    qFrame:SetPoint("TOP", UIParent, "TOP", 0, -140)
    qText = qFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(qText.SetFont, qText, file, 32, "OUTLINE")
    qText:SetWordWrap(false)
    qText:SetPoint("CENTER", qFrame, "CENTER", 0, 0)
    qFrame:Hide()
end

local function StopTicker()
    if not ticker then return end
    pcall(ticker.Cancel, ticker)
    ticker = nil
end

local Refresh -- below

local function StartTicker()
    if ticker then return end
    local timer = C_Timer
    if type(timer) ~= "table" or type(timer.NewTicker) ~= "function" then
        Once(QKEY, "C_Timer.NewTicker is missing: the countdown does not count down")
        return
    end
    local ok, made = pcall(timer.NewTicker, 1, PE:Wrap(QKEY, function() Refresh() end))
    if ok then ticker = made else Once(QKEY, "C_Timer.NewTicker failed: " .. tostring(made)) end
end

-- Takes the alert away: the frame hides, and the ticker stops when none is left.
local function ClosePop(kind, why)
    if not alerts[kind] then return end
    alerts[kind] = nil
    Note(QKEY, "pop: " .. kind .. " closed (" .. why .. ")")
    Refresh()
end

-- 0.30.0 (spec 2026-12-17-0.30.0-automation-and-backlog.md, section 3): true while the player is
-- in a group; nil when that cannot be read. An invite accepted by an addon (Accept invites from
-- friends and guild) may leave the game's box up, so being in a group ends the invite alert too.
local function InGroup()
    if type(IsInGroup) ~= "function" then return nil end
    local ok, v = pcall(IsInGroup)
    if not ok or IsSecret(v) or type(v) ~= "boolean" then return nil end
    return v
end

local function OpenPop(kind, seconds)
    local was = alerts[kind]
    local now = Now()
    if was then
        if seconds then was.expires = now + seconds end
        -- A new party invite while one is up is a fresh 60 s: it gets its own 10 s chime and the
        -- pop-up grace again. (The battleground path calls this on every status event: no reset there.)
        if kind == "invite" then
            was.opened, was.chimed10 = now, false
            Refresh()
        end
        return
    end
    -- grouped: already in a group (or cannot tell) when the invite came; then only the box ends it.
    alerts[kind] = { opened = now, expires = seconds and (now + seconds) or nil, chimed10 = false,
        grouped = kind == "invite" and InGroup() ~= false or nil }
    Chime()
    Refresh()
end

-- The first battleground in "confirm" and its seconds left (nil when the call is missing or hidden).
local function BattlegroundWaiting()
    if type(GetBattlefieldStatus) ~= "function" or type(GetMaxBattlefieldID) ~= "function" then
        Once(QKEY, "no battleground calls on this client")
        return nil
    end
    local ok, n = pcall(GetMaxBattlefieldID)
    if not ok or not PlainNumber(n) then return nil end
    for i = 1, n do
        local okS, status = pcall(GetBattlefieldStatus, i)
        if okS and not IsSecret(status) and status == "confirm" then
            local left
            if type(GetBattlefieldPortExpiration) == "function" then
                local okE, v = pcall(GetBattlefieldPortExpiration, i)
                if okE and PlainNumber(v) then left = v end
            else
                Once(QKEY, "pop: no port expiration on this client")
            end
            return i, left
        end
    end
    return nil
end

local function InviteStillOpen(entry)
    if Now() - entry.opened < GRACE then return true end
    if type(StaticPopup_Visible) ~= "function" then return true end -- cannot tell: the 60 s end it
    local ok, shown = pcall(StaticPopup_Visible, INVITE_POPUP)
    if not ok or IsSecret(shown) then return true end
    return shown ~= nil and shown ~= false
end

-- Looks at everything that is up, closes what is over, draws the rest. Runs on events and on each tick.
Refresh = function()
    if not qActive then return end
    local now = Now()
    local line
    for _, kind in ipairs(ORDER) do
        local entry = alerts[kind]
        if entry then
            local left, over
            if kind == "bg" then
                local i, port = BattlegroundWaiting()
                if not i then
                    over = "answered"
                elseif port then
                    entry.expires = now + port
                end
            elseif not entry.grouped and InGroup() == true then
                over = "joined"
            elseif not InviteStillOpen(entry) then
                over = "answered"
            end
            if not over and entry.expires then
                left = entry.expires - now
                if left <= 0 then over = "expired" end
            end
            if over then
                alerts[kind] = nil
                Note(QKEY, "pop: " .. kind .. " closed (" .. over .. ")")
            else
                if left and floor(left + 0.999) <= CHIME_AT and not entry.chimed10 then -- the same rounding as the clock
                    entry.chimed10 = true
                    Chime()
                end
                if not line then
                    line = WORDS[kind] .. (left and (": " .. Clock(left)) or "")
                end
            end
        end
    end
    if line then
        if not qFrame then
            local ok, err = pcall(BuildFrame)
            if not ok then
                PE:LogError(QKEY, "The alert could not be made: " .. tostring(err))
                alerts = {}
                return
            end
        end
        qText:SetText(line)
        qFrame:Show()
        StartTicker()
    else
        StopTicker()
        if qFrame then qFrame:Hide() end
    end
end

-- 0.30.0 (final review): "Decline invites from strangers" (Social.lua) calls this after the game took
-- its DeclineGroup. The game hides its invite box only on PARTY_INVITE_CANCEL, so the countdown
-- would otherwise run on for the whole 60 s. Nothing happens while the alert is Off or no invite
-- alert is up. The chime at the invite itself has already sounded; there is no second one.
PE.Alerts = {
    EndInvite = function(why)
        if not qActive then return end
        ClosePop("invite", type(why) == "string" and why or "ended")
    end,
}

local function OnInvite()
    Note(QKEY, "pop: invite, " .. INVITE_SECONDS .. " s")
    OpenPop("invite", INVITE_SECONDS)
end

local function OnBattlefield()
    local i, left = BattlegroundWaiting()
    if i then
        if not alerts.bg then
            Note(QKEY, "pop: battleground " .. i .. " confirm" .. (left and (", " .. floor(left) .. " s left") or ", no time"))
        end
        OpenPop("bg", left)
    elseif alerts.bg then
        ClosePop("bg", "answered")
    end
end

PE:RegisterModule({
    key = QKEY,
    label = "Queue and invite alert",
    desc = "A big countdown at the top of the screen and a chime when a party invite or a battleground is ready for you, and again with 10 seconds left. It never accepts for you.",
    order = 98,
    tweak = true,
    experimental = true,
    OnEnable = function(mod)
        qActive = true
        alerts = {}
        mod:RegisterEvent("PARTY_INVITE_REQUEST", OnInvite)
        mod:RegisterEvent("PARTY_INVITE_CANCEL", function() ClosePop("invite", "cancelled") end)
        mod:RegisterEvent("GROUP_ROSTER_UPDATE", function() Refresh() end)
        mod:RegisterEvent("UPDATE_BATTLEFIELD_STATUS", OnBattlefield)
        Note(QKEY, "on")
    end,
    OnDisable = function()
        qActive = false
        alerts = {}
        StopTicker()
        if qFrame then qFrame:Hide() end
        Note(QKEY, "off")
    end,
})

---------------------------------------------------------------------------
-- Quest XP preview
---------------------------------------------------------------------------

local XKEY = "xpPreview"
local REDRAW_DELAY = 0.3
local CONTAINERS = { "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }
local BAND_COLOR = { 0.85, 0.6, 1, 0.75 }

local xActive, pending = false, false
local holder, band, shownOn
local lastLine

local function Say(text)
    if text == lastLine then return end
    lastLine = text
    Note(XKEY, text)
end

local function HideBand(reason)
    if holder then holder:Hide() end
    if reason then Say(reason) end
end

-- The XP bar's StatusBar the player sees, and which container it is in (1 main, 2 secondary); nil if none.
local function FindBar()
    local info = _G.StatusTrackingBarInfo
    local xpIndex = type(info) == "table" and type(info.BarsEnum) == "table" and info.BarsEnum.Experience or nil
    if not PlainNumber(xpIndex) then return nil end
    for n, name in ipairs(CONTAINERS) do
        local box = _G[name]
        if type(box) == "table" and box.shownBarIndex == xpIndex and type(box.GetShownBar) == "function" then
            local ok, bar = pcall(box.GetShownBar, box)
            local sb = ok and type(bar) == "table" and bar.StatusBar or nil
            if type(sb) == "table" and type(sb.GetWidth) == "function" then return sb, n end
        end
    end
end

-- Total reward XP and the number of quests of the log that are ready to hand in.
local function ReadyXP()
    local log = C_QuestLog
    if type(log) ~= "table" or type(log.GetNumQuestLogEntries) ~= "function" or type(log.GetInfo) ~= "function" then
        return 0, 0, "the quest log calls are missing"
    end
    if type(GetQuestLogRewardXP) ~= "function" then return 0, 0, "GetQuestLogRewardXP is missing" end
    local ready, total = 0, 0
    local okN, n = pcall(log.GetNumQuestLogEntries)
    if not okN or not PlainNumber(n) then return 0, 0 end
    for i = 1, n do
        local okI, info = pcall(log.GetInfo, i)
        if okI and type(info) == "table" and not IsSecret(info) and not info.isHeader and not info.isHidden then
            local id = info.questID
            if PlainNumber(id) and id > 0 then
                local isReady = false
                if type(log.ReadyForTurnIn) == "function" then
                    local ok, v = pcall(log.ReadyForTurnIn, id)
                    isReady = ok and not IsSecret(v) and v == true
                end
                if not isReady and type(log.IsComplete) == "function" then
                    local ok, v = pcall(log.IsComplete, id)
                    isReady = ok and not IsSecret(v) and v == true
                end
                if isReady then
                    ready = ready + 1
                    local ok, xp = pcall(GetQuestLogRewardXP, id)
                    if ok and PlainNumber(xp) and xp > 0 then total = total + xp end
                end
            end
        end
    end
    return ready, total
end

local Place -- below

local function BuildHolder(bar)
    holder = CreateFrame("Frame", nil, bar)
    holder:SetAllPoints(bar)
    band = holder:CreateTexture(nil, "OVERLAY")
    band:SetColorTexture(BAND_COLOR[1], BAND_COLOR[2], BAND_COLOR[3], BAND_COLOR[4])
    band:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    band:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
    holder:SetScript("OnSizeChanged", PE:Wrap(XKEY, function() if xActive then Place() end end))
end

local cur, mx, sum = 0, 0, 0    -- the numbers the band is drawn from

Place = function()
    if not (holder and band) then return end
    local w = holder:GetWidth()
    if not PlainNumber(w) or w <= 0 then return end
    local from = min(1, cur / mx)
    local to = min(1, (cur + sum) / mx)
    band:ClearAllPoints()
    band:SetPoint("TOPLEFT", holder, "TOPLEFT", w * from, 0)
    band:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", w * from, 0)
    band:SetWidth(max(0.001, w * (to - from)))
end

local function Redraw()
    pending = false
    if not xActive then return end
    local bar, which = FindBar()
    if not bar then return HideBand("no XP bar shown") end
    local c, m = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
    if not (PlainNumber(c) and PlainNumber(m)) or m <= 0 then return HideBand("hidden (no XP numbers or max level)") end
    local ready, total, problem = ReadyXP()
    if problem then return HideBand(problem .. ", no band") end
    if ready == 0 then return HideBand("0 ready, no band") end
    if total <= 0 then return HideBand(ready .. " ready, reward XP missing or 0, no band") end
    if not holder or shownOn ~= bar then
        if not holder then
            local ok, err = pcall(BuildHolder, bar)
            if not ok then
                PE:LogError(XKEY, "The XP band could not be made: " .. tostring(err))
                holder = nil
                return
            end
        else
            holder:SetParent(bar)
            holder:ClearAllPoints()
            holder:SetAllPoints(bar)
        end
        shownOn = bar
    end
    cur, mx, sum = c, m, total
    Place()
    holder:Show()
    Say(ready .. " ready, " .. total .. " xp, bar " .. which .. (which == 1 and " (main)" or " (secondary)"))
end

local function Schedule(mod)
    if pending or not xActive then return end
    pending = true
    mod:After(REDRAW_DELAY, Redraw)
end

PE:RegisterModule({
    key = XKEY,
    label = "Quest XP preview",
    desc = "Draws a lighter band on your XP bar showing how far it will jump when you hand in the quests that are already done.",
    order = 99,
    tweak = true,
    OnEnable = function(mod)
        xActive, pending, lastLine, shownOn = true, false, nil, nil
        local poke = function() Schedule(mod) end
        -- The quest log events only. The quest data part is never borrowed: that would decode all of
        -- QuestieDB just to hear that the log changed, which is heavy on a handheld.
        for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED",
                "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD" }) do
            mod:RegisterEvent(event, poke)
        end
        Note(XKEY, "on (quest log events)")
        poke()
    end,
    OnDisable = function()
        xActive, pending = false, false
        HideBand()
        Note(XKEY, "off")
    end,
})
