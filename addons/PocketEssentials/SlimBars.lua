local ADDON_NAME, PE = ...

-- Slim bars: our own plain bars for the player, the pet, the target, the target's target
-- and the target's cast (Controller layout 0.17.0, spec 2026-11-24-0.17.0-slim-bars.md; the
-- Blizzard facts are cited line by line below).
--
-- The game's four unit frames stay whole and alive; they are made invisible by setting
-- their see-through to 0, out of a fight, and this file draws one flat bar per frame where
-- the layout wants it (ControllerLayout.lua, Plan.SlimRects). The buff and debuff boxes
-- are not built yet; the plan keeps their room.
--
--   PE.SlimBars:Start()   out of a fight; builds once, shows the bars, then makes the
--                         game's frames invisible. Returns true, or false and a plain
--                         reason. Called again while running it only checks that the
--                         game's frames are still invisible and places the tap guards.
--   PE.SlimBars:Stop()    the game's frames get their see-through back, the bars hide,
--                         every event is dropped. In a fight it waits for the fight to end
--                         (nothing of the game's is changed in a fight) and the bars stay
--                         until then.
--   PE.SlimBars:Status()  nil while fine or stopped; else why the bars are off.
--   PE.SlimBars:SetNames(mode)  0.20.0: whole names (anything but 0) or first names (0) on
--                         every bar that shows, at once.
--   PE.SlimBars.Running() 0.24.0: whether the bars show now.
--   PE.SlimBars.Redraw(key)  0.24.0: a shown bar reads its colour and health again.
--   PE.SlimBars.Rest()    0.24.0: the zzz reads its state again (the in-combat swords came or went).
--   PE.SlimBars.RectOf(frame)  0.24.0: a frame's rectangle in UIParent's units, or nil.
--   PE.SlimBars.POWER     0.24.0: the power colours by the game's token (read only).
--   PE.SlimBars.HealthOf(unit)  0.25.0: a unit's most and present health as the game gave them
--                         (either may be hidden), or nil.
--   PE.SlimBars.PowerColour(unit)  0.25.0: the colour of a unit's power (read only), mana's
--                         when the game does not tell.
--   PE.SlimBars.PartyFrames()  0.25.0 (row b25Party): the game's party frames follow the row,
--                         out of a fight: invisible and guarded while it is On, back while Off.
--
-- 0.25.0 (row b25Party): the teammate boxes (TeamBoxes.lua) start at the end of a Start and stop
-- with the bars, as the marks do; while the row is On the game's party frames are a fifth frame
-- made invisible, with their own tap guard. With the row Off they are never read or touched and
-- no guard is made for them.
--
-- 0.24.0: the marks (SlimMarks.lua) start at the end of a Start and stop with the bars; the
-- health number and the health colour ask them first (Marks.Word, Marks.Colour).
--
-- It is part of Controller layout (error key "ctrlLayout") behind that feature's row
-- "Slim bars", Off by default; ControllerLayout.lua calls this file only in a session
-- that began with the row On (Snap.SlimCall). Nothing is made, registered or called until
-- the first Start; there is no hook at all. While stopped no event is registered and
-- nothing ticks. While started everything is driven by the game's events; the one
-- OnUpdate is on the cast bar's own frame and is set only while a cast shows.
--
-- Display only: plain frames on UIParent, no secure templates, no click handler; the bars
-- do not take the mouse. Over each of the game's invisible frames sits one plain frame of
-- ours that takes the mouse and does nothing, so a tap on what looks like empty ground
-- cannot target or open a menu (the frames take taps at see-through 0: each is a
-- SecureUnitButtonTemplate, left click targets and right click opens the menu,
-- Blizzard_FrameXML/SecureTemplates.lua:828-839). Nothing is ever written into Blizzard's
-- tables or frames except the four frames' see-through.
--
-- Values the game hides in a fight ("secret" values) are handed straight to the widget
-- calls that take them from an addon, and never compared, added, joined or tested here:
-- see Widget below.
--
-- Where the facts come from (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; U/ = Blizzard_UnitFrame/, E/ = Blizzard_EditMode/Shared/,
-- DOC/ = Blizzard_APIDocumentationGenerated/):
--   * 0.25.0: PartyFrame (U/Shared/PartyFrame.xml:3, LOW, an Edit Mode system like the others,
--     EditModeUnitFrameSystemTemplate). The game's party member frames are its children
--     (PartyFrame.lua:21), and so are the raid-style ones it uses under the Gamepad UI, which
--     always uses those (Blizzard_EditMode/Shared/EditModeManager.lua:468-471;
--     U/Shared/CompactPartyFrame.lua:5): its see-through hides both. It grows with its members
--     (VerticalLayoutFrame) upward into the chat, so its guard covers only our teammate boxes
--     (their union), and a tap on the rest of it may target a teammate, which is harmless.
--   * The four frames: PlayerFrame (U/Mainline/PlayerFrame.xml:14), PetFrame
--     (U/Mainline/PetFrame.xml:11), TargetFrame (U/Mainline/TargetFrame.xml:549) and its
--     totFrame (U/Mainline/TargetFrame.lua:732-737, the target frame's child, as is the
--     game's target cast bar, :705-715). The pet frame is made as the player frame's child
--     but Edit Mode moves it to UIParent once it has a spot of its own
--     (E/EditModeSystemTemplates.lua:335-343, 350-365), so each frame gets its own call.
--   * SetAlpha and GetAlpha on them are the engine's own: the unit frames are Edit Mode
--     systems, and Edit Mode replaces only SetScale, SetPoint, ClearAllPoints, SetShown and
--     Hide with Lua (E/EditModeSystemTemplates.lua:11-18, 33-36); none of those five is
--     called here. The engine's SetAlpha is not a protected call in the documentation
--     (DOC/SimpleFrameAPIDocumentation.lua:1134).
--   * The game does not set these frames' see-through itself: Edit Mode's Opacity setting
--     (E/EditModeSystemTemplates.lua:1586-1591) is applied only where a layout has it
--     (:1654, :1691-1692), and only the party, raid and arena frames have it
--     (Blizzard_EditMode/Mainline/EditModePresetLayouts.lua:303, 328, 365). No part of the
--     frames ignores its parent's see-through.
--   * What may come back hidden: UnitHealth (DOC/UnitDocumentation.lua:1526), UnitHealthMax
--     (:1472), UnitPower (:2732), UnitPowerMax (:2801), UnitName (:2489), and from
--     UnitCastingInfo and UnitChannelInfo everything but isTradeskill, the bar id and the
--     delay (:828-852, :870-894). Not marked as hidden, so used to decide: UnitExists
--     (:1192), UnitLevel (:2474), UnitCanAttack (:763), UnitIsTapDenied (:2365),
--     UnitPowerType (:2859).
--   * The widget calls that take a hidden value from an addon (SecretArguments
--     "AllowedWhenTainted"): StatusBar:SetMinMaxValues and SetValue
--     (DOC/SimpleStatusBarAPIDocumentation.lua:229, 355), FontString:SetText
--     (DOC/SimpleFontStringAPIDocumentation.lua:664).
--   * The cast bar: the game's own (Blizzard_UIPanels_Game/Shared/CastingBarFrame.lua)
--     listens to the events below for its unit (:238-250), reads UnitCastingInfo or
--     UnitChannelInfo at a start (:360-369), and works out "now minus start" itself
--     (:396-401). Ours gives the bar the two times as its ends and GetTime() * 1000, our
--     own clock, as its value, so the widget does the sum. StatusBar:SetTimerDuration is
--     not used: it takes hidden values from the game's own code only
--     (DOC/SimpleStatusBarAPIDocumentation.lua:334-336).
--   * The target of target: the game sends no health event for it and reads it every frame
--     (U/Mainline/TargetFrame.lua:887-890, 907). Here it is read again when the target or
--     its target changes and whenever a health event comes for the player, the pet or the
--     target.
--   * Events (DOC/UnitDocumentation.lua): PLAYER_LEVEL_UP 3832, PLAYER_TARGET_CHANGED 3976,
--     UNIT_DISPLAYPOWER 4237, UNIT_FACTION 4259, UNIT_HEALTH 4320, UNIT_LEVEL 4353,
--     UNIT_MAXHEALTH 4398, UNIT_MAXPOWER 4409, UNIT_NAME_UPDATE 4431, UNIT_PET 4451,
--     UNIT_POWER_UPDATE 4554, UNIT_SPELLCAST_CHANNEL_START 4615, _CHANNEL_STOP 4629,
--     _CHANNEL_UPDATE 4644, _DELAYED 4658, _FAILED 4716, _INTERRUPTED 4744, _START 4819,
--     _STOP 4833, UNIT_TARGET 4871; PLAYER_ENTERING_WORLD (DOC/SystemDocumentation.lua:136).
--     Unit events are registered with RegisterUnitEvent (DOC/SimpleFrameAPIDocumentation.lua:1064),
--     as the game's own frames do (U/Mainline/UnitFrame.lua:90-125, 856).
--   * The bar texture, Interface\TargetingFrame\UI-StatusBar, is the one the game's own
--     mana bar uses (U/Mainline/UnitFrame.lua:425); the power colours are the game's
--     (U/Mainline/PowerBarColorUtil.lua:18-21), mana lightened to read on a dark ground.
--   * Names (0.20.0, spec 2026-11-25-0.20.0-after-first-sitting.md, 1). UnitName gives two
--     answers (DOC/UnitDocumentation.lua:2489-2503, the second documented as "unitServer"). On
--     this client the second is the character's surname: the client's own name helper joins
--     whatever second answer there is with the surname separator
--     (Blizzard_FrameXMLUtil/Camelot/NameUtil.lua:4-12, the file this client loads:
--     Blizzard_FrameXMLUtil.toc:58-59), and the unit frames show that
--     (U/Mainline/UnitFrame.lua:145-163, 1094-1096). Where the code shared with the other
--     clients must tell a surname from a realm's name it asks RegionalUniqueNamesEnabled()
--     (DOC/UnitDocumentation.lua:536, the engine's, never hidden): true, a surname, joined
--     with Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR; else a
--     realm's name (Blizzard_UnitPopup/Mainline/UnitPopupUtils.lua:126-131;
--     Blizzard_ChatFrameBase/Shared/SlashCommands.lua:1163-1165, which also says the
--     separator is a space). There is no call that returns a surname by itself. So here, as
--     this client's own unit frames do (GetUnitName, U/Mainline/UnitFrame.lua:1094-1096, is
--     that helper and nothing else; the device showed "Forgot Shards" on the game's player
--     frame on 2026-11-24): a second answer that is there is joined, whatever
--     RegionalUniqueNamesEnabled() says, which is not asked. None of the game's Lua helpers
--     (GetUnitName, NameUtil) is called. The game's own player frame also asks C_PlayerInfo.ShouldDisplaySurname
--     (U/Mainline/UnitFrame.lua:155); ours has its own row instead, "Names on the bars".
--   * Layers: the game's unit frames are LOW (PlayerFrame.xml:14, TargetFrame.xml:52,
--     PetFrame.xml:11); the bars and the tap guards are MEDIUM, as the spell pictures are:
--     above the invisible frames, under an open spell wheel (DIALOG).

local type, pairs, ipairs, pcall, tostring = type, pairs, ipairs, pcall, tostring
local format = string.format

local Slim = {}
PE.SlimBars = Slim

local KEY = "ctrlLayout"
local ERROR_LIMIT = 3      -- errors in a session before the bars turn themselves off
local CHECK_EVERY = 0.5    -- while a cast shows: how often the game is asked whether it still goes
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local GROUND_ALPHA = 0.6   -- the dark see-through ground under a bar

local COLOUR = {
    friend = { 0.10, 0.65, 0.20 },
    enemy = { 0.80, 0.15, 0.15 },
    tapped = { 0.50, 0.50, 0.50 },
    stopped = { 0.35, 0.35, 0.35 }, -- a fill whose widget refused the game's value (see Mark)
    cast = { 0.90, 0.70, 0.10 },
}
local POWER = {
    MANA = { 0.20, 0.40, 1.00 },
    RAGE = { 1.00, 0.00, 0.00 },
    FOCUS = { 1.00, 0.50, 0.25 },
    ENERGY = { 1.00, 1.00, 0.00 },
}

-- 0.20.0: what the game joins a first name and a surname with, when its own constant
-- cannot be read: a space (Blizzard_ChatFrameBase/Shared/SlashCommands.lua:1163).
local NAME_SEPARATOR = " "
local ELLIPSIS = "..."

local TEXT_NO_PLAN = "the layout's numbers for them are missing"
local TEXT_BUILD = "they could not be made"
local TEXT_ERROR = "they hit an error"
local TEXT_FIGHT = "waiting for the fight to end"
local CHAT_ERROR = "Slim bars turned off after an error; the game's own frames are back. Reload to try again."
local CHAT_ERROR_FIGHT = "Slim bars turned off after an error; the game's own frames come back when this fight ends. Reload to try again."

-- The four bars that stand for a unit. key: the name in `bars`; unit: the game's unit;
-- rect: the name in Plan.SlimRects; main: health, power, level and the health number
-- (else health and name only); hostile: the health colour follows whether it can be attacked.
local BARS = {
    { key = "player", unit = "player", rect = "player bar", label = "player bar", main = true },
    { key = "pet", unit = "pet", rect = "pet bar", label = "pet bar" },
    { key = "target", unit = "target", rect = "target bar", label = "target bar", main = true, hostile = true },
    { key = "tot", unit = "targettarget", rect = "target of target bar", label = "target of target bar", hostile = true },
}
-- The game's four frames, in the order they are made invisible; key: the bar that stands
-- for it (its tap guard shows while that bar does).
local GAME = {
    { key = "player", label = "the game's player frame", get = function() return PlayerFrame end },
    { key = "pet", label = "the game's pet frame", get = function() return PetFrame end },
    { key = "target", label = "the game's target frame", get = function() return TargetFrame end },
    { key = "tot", label = "the game's target of target frame",
      get = function() local t = TargetFrame return type(t) == "table" and t.totFrame or nil end },
    -- 0.25.0: only while its row is On (`row`). Its guard lies over the teammate boxes that show
    -- (`boxes`: TeamBoxes.lua's Rect), never over the game frame's own rectangle: under the Gamepad UI
    -- its raid-style members stand in a tall column that would reach the chat.
    { key = "party", label = "the game's party frames", row = "b25Party", boxes = true, get = function() return PartyFrame end },
}

local PARTY_KEY = "party" -- 0.25.0: the GAME entry whose guard follows the teammate boxes

-- The unit events, and which of our two listening frames gets them.
local OWN_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_PET" }                       -- for "player" and "pet"
local TARGET_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_FACTION", "UNIT_TARGET",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE",
    "UNIT_SPELLCAST_CHANNEL_STOP" }                                      -- for "target"
local PLAIN_EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_LEVEL_UP" }
-- Why the cast bar hides when one of these arrives and the game says no cast is going.
local CAST_ENDS = {
    UNIT_SPELLCAST_STOP = "the cast ended",
    UNIT_SPELLCAST_CHANNEL_STOP = "the channel ended",
    UNIT_SPELLCAST_FAILED = "the cast failed",
    UNIT_SPELLCAST_INTERRUPTED = "interrupted",
    UNIT_SPELLCAST_START = "the cast ended",
    UNIT_SPELLCAST_DELAYED = "the cast ended",
    UNIT_SPELLCAST_CHANNEL_START = "the channel ended",
    UNIT_SPELLCAST_CHANNEL_UPDATE = "the channel ended",
}

local running = false     -- started: the bars show and follow the game's events
local stopping = false    -- Stop was asked in a fight and waits for its end
local broken = false      -- turned off after errors, until a reload
local built = false
local status              -- why the bars are off, or nil
local buildFailed         -- the reason the bars could not be made (kept: not tried again)
local errorCount = 0
local logged = {}         -- [text] = true: each of these goes to the debug log once
local refused = {}        -- [what] = true: that widget call's refusal is in the debug log

local wholeNames = true   -- 0.20.0: "Names on the bars" (true Whole name, false First name)
local separator           -- the game's surname separator, read once

local api = {}            -- the game's functions by name, read at the first Start
local holder              -- the bars' and the tap guards' parent
local plainFrame, ownFrame, targetFrame -- the three frames that listen
local bars = {}           -- [key] = { def, frame, health, power, name, level, value, shown, colour, powerToken }
local cast                -- { frame, bar, text, shown, since, onUpdate }
local restMark            -- 0.23.0: the "zzz" beside the player bar (a font string of ours)
local restAt = {}         -- 0.30.8: the zzz's letter size and rise now (size, rise: RestSpot)
local restShown = false    -- whether the mark shows now
-- The mark's state as its debug line says it (0.24.0: the swords may hide it in a fight).
local REST_SHOWN, REST_NO, REST_FIGHT = "shown (resting yes)", "hidden (resting no)", "hidden (in a fight)"
local restSaid = REST_NO
local guards = {}         -- [key] = the plain frame of ours over that game frame
local guardPlaced = {}    -- [key] = true once that guard has a place (its game frame's place could be read)
local gameAlpha = {}      -- [game frame] = its see-through as read before the first change
local gameOrder = {}      -- the frames in gameAlpha, in order

-- Read only, for the offline tests and for looking around in /dump. Never written from outside,
-- except view.marks: SlimMarks.lua's own table, where each mark's frames go when they are built.
Slim.view = { bars = bars, guards = guards, marks = {} }

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, C2), for the self-checks (Checks.lua). It only
-- reads: whether the bars are started, and the player bar's frame (nil before it is made).
Slim.CheckState = function()
    return running == true and not stopping, bars.player and bars.player.frame or nil
end

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function Note(text)
    if PE.debugOn then PE:Debug(KEY, "slim bars: " .. text) end
end

-- The same line once a session. key (optional): one line per key instead, whatever its text.
local function Once(text, key)
    key = key or text
    if logged[key] then return end
    logged[key] = true
    Note(text)
end

local function RefreshPanel()
    if PE.RefreshSettings then pcall(PE.RefreshSettings, PE) end
end

-- 0.25.0: whether a game frame of GAME is wanted now (one with a `row` only while it is On). The
-- party frames also not while the teammate boxes are broken (TeamBoxes.lua's Broken: after errors,
-- or they could not be made): the game's own frames then come back.
local function GameOn(g)
    if g.row == nil then return true end
    local batch = PE.Batch
    if not (type(batch) == "table" and type(batch.On) == "function" and batch.On(g.row) == true) then return false end
    if g.boxes then
        local team = PE.TeamBoxes
        local broken = type(team) == "table" and team["Broken"] or nil
        if type(broken) == "function" then
            local ok, yes = PE:Safe(KEY, broken)
            if ok and yes == true then return false end
        end
    end
    return true
end

-- 0.25.0: the teammate boxes' functions (TeamBoxes.lua, which loads after this file), looked up at
-- call time and run through PE:Safe; false when the file is not there.
local function TeamCall(name, ...)
    local team = PE.TeamBoxes
    local fn = type(team) == "table" and team[name] or nil
    if type(fn) ~= "function" then return false end
    return PE:Safe(KEY, fn, ...)
end

---------------------------------------------------------------------------
-- The game's functions and the widget calls, each guarded and named in the log
---------------------------------------------------------------------------

local function ReadApi()
    api.UnitExists, api.UnitHealth, api.UnitHealthMax = UnitExists, UnitHealth, UnitHealthMax
    api.UnitPower, api.UnitPowerMax, api.UnitPowerType = UnitPower, UnitPowerMax, UnitPowerType
    api.UnitName, api.UnitLevel = UnitName, UnitLevel
    api.UnitHealthPercent = UnitHealthPercent -- 0.28.0 (row lowTint); nil on a client without it
    api.UnitCanAttack, api.UnitIsTapDenied = UnitCanAttack, UnitIsTapDenied
    -- 0.30.0 (row classColour):
    api.UnitIsPlayer, api.UnitClassBase = UnitIsPlayer, UnitClassBase
    api.UnitIsDeadOrGhost, api.UnitIsConnected = UnitIsDeadOrGhost, UnitIsConnected
    api.UnitCastingInfo, api.UnitChannelInfo = UnitCastingInfo, UnitChannelInfo
    api.GetTime = GetTime
    api.IsResting = IsResting
end

local function Answer(name, ok, ...)
    if ok then return true, ... end
    Once(name .. " failed: " .. tostring((...)))
    return false
end

-- One of the game's functions by name: true and its answers, or false (said once in the
-- debug log: missing, or what it raised). The answers may be hidden values.
local function Game(name, ...)
    local fn = api[name]
    if type(fn) ~= "function" then
        Once(name .. " is missing on this client")
        return false
    end
    return Answer(name, pcall(fn, ...))
end

-- One widget call on a region of ours. Its arguments may be hidden values: they are passed
-- on as they came and nothing here looks at them. True if the widget took them; a refusal
-- is said once in the debug log under `what`.
local function Widget(what, region, method, ...)
    local fn = region[method]
    if type(fn) ~= "function" then
        Once(what .. " is missing on this client")
        return false
    end
    local ok, err = pcall(fn, region, ...)
    -- Said once; a call that keeps failing (every health event of a fight) builds no text.
    if not ok and not refused[what] then
        refused[what] = true
        Note(what .. " failed: " .. tostring(err))
    end
    return ok
end

local function PlainNumber(v)
    return not IsSecret(v) and type(v) == "number"
end

-- 0.33.0: one of the ammo and shard count's functions (SlimCount.lua, which loads after this
-- file), looked up at call time and run through PE:Safe; nothing when the file is not there.
function Slim.CountCall(name)
    local count = PE.SlimCount
    local fn = type(count) == "table" and count[name] or nil
    if type(fn) == "function" then PE:Safe(KEY, fn) end
end

-- 0.24.0: one of the marks' functions (SlimMarks.lua, which loads after this file), looked up at
-- call time: true and its answers, or false when it is not there or raised. It runs through
-- PE:Safe, so an error goes to the error log (the Errors page) under Controller layout, never
-- silently.
local function MarksCall(name, ...)
    local marks = PE.SlimMarks
    local fn = type(marks) == "table" and marks[name] or nil
    if type(fn) ~= "function" then return false end
    return PE:Safe(KEY, fn, ...)
end

-- True for a plain nil (a hidden value is never compared, not even with nil).
local function Nothing(v)
    return not IsSecret(v) and v == nil
end

---------------------------------------------------------------------------
-- Errors: every handler runs through PE:Wrap; a run that ends in an error is counted, and
-- the third turns the bars off for the session.
---------------------------------------------------------------------------

local StopNow, ShowGame -- below

local function Failed()
    errorCount = errorCount + 1
    if errorCount < ERROR_LIMIT or broken then return end
    broken = true
    status = TEXT_ERROR
    Note("turned off after " .. errorCount .. " errors")
    local inFight = PE:InCombat()
    -- Our bars hide at once (no stale numbers); the game's frames come back out of a fight.
    -- Until then they are still invisible and still take a tap, so the tap guards stay
    -- over them, and go only after the game's frames are back.
    pcall(StopNow, "an error", inFight)
    if inFight then
        PE:RunOutOfCombat("ctrlLayout:slimBack", function() StopNow("an error") end)
    end
    PE:Print(inFight and CHAT_ERROR_FIGHT or CHAT_ERROR)
    RefreshPanel()
end

local function Guard(fn)
    local inner = PE:Wrap(KEY, function(...)
        fn(...)
        return true
    end)
    return function(...)
        if inner(...) ~= true then Failed() end
    end
end

---------------------------------------------------------------------------
-- What a bar shows
---------------------------------------------------------------------------

-- A bar whose widget refused the game's value would stand still and look healthy. So a
-- health or power fill that could not be fed goes grey and the health number reads "?"
-- (a plain text of ours), until a later feed works or the bars start again.
-- part: "health" or "power"; ok: whether every widget call of this feed was taken.
local function Mark(bar, part, ok)
    local fill = bar[part]
    if ok then
        if bar.stopped[part] then
            bar.stopped[part] = nil
            local c = (part == "health") and bar.colour or bar.powerColour
            fill:SetStatusBarColor(c[1], c[2], c[3])
        end
        return
    end
    if not bar.stopped[part] then
        bar.stopped[part] = true
        local c = COLOUR.stopped
        fill:SetStatusBarColor(c[1], c[2], c[3])
    end
    if part == "health" and bar.value then bar.value:SetText("?") end
end

---------------------------------------------------------------------------
-- 0.28.0 (spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md section 5, row lowTint "Low-health
-- colour"): under LOW_AT of the health the target bar's fill turns violet. The game works the
-- percent out through a curve (1 up to LOW_AT, 0 above) and gives it to SetAlpha as it came, so it
-- works the same when the health is hidden in a fight; nothing here compares a health. Off: no
-- curve, no texture, no event of its own (UpdateHealth already runs on the health events).
---------------------------------------------------------------------------

local LOW_AT = 0.20
local LOW_COLOUR = { 0.65, 0.30, 0.95 }
local tint = { curve = nil, tex = nil, fallback = nil, lifted = false, failed = false, shownOn = false }
Slim.view.tint = tint

-- The saved row (layout options; 1 is On), read where it is saved.
local function LowRowOn()
    local db = PE.db
    local o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    return type(o) == "table" and o.lowTint == 1
end

local function TintCurve()
    if tint.curve then return tint.curve end
    local make = type(C_CurveUtil) == "table" and C_CurveUtil.CreateCurve or nil
    if type(make) ~= "function" then
        tint.failed = true
        Once("low-health tint: C_CurveUtil.CreateCurve is missing on this client")
        return nil
    end
    local ok, curve = pcall(make)
    if not ok or type(curve) ~= "table" then
        tint.failed = true
        Once("low-health tint: the game refused (" .. tostring(curve) .. ")")
        return nil
    end
    local okKind, linear = pcall(function() return Enum.LuaCurveType.Linear end)
    if okKind and linear ~= nil then pcall(curve.SetType, curve, linear) end
    -- 1 up to LOW_AT, 0 just above it (the game's curve answers from 0 to 1).
    local good = pcall(curve.AddPoint, curve, 0, 1)
        and pcall(curve.AddPoint, curve, LOW_AT, 1)
        and pcall(curve.AddPoint, curve, LOW_AT + 0.001, 0)
        and pcall(curve.AddPoint, curve, 1, 0)
    if not good then
        tint.failed = true
        Once("low-health tint: the game refused (the curve's points)")
        return nil
    end
    tint.curve = curve
    return curve
end

-- The second way, when the game takes no anchor to the fill: a status bar of ours given the same
-- values as the health, over it, with the texts lifted above it (said once).
local function MakeFallback(bar)
    local f = CreateFrame("StatusBar", nil, bar.health)
    f:SetAllPoints(bar.health)
    f:SetFrameLevel(bar.health:GetFrameLevel() + 1)
    f:SetStatusBarTexture(BAR_TEXTURE)
    f:SetStatusBarColor(LOW_COLOUR[1], LOW_COLOUR[2], LOW_COLOUR[3])
    f:SetMinMaxValues(0, 1)
    f:SetValue(0)
    f:SetAlpha(0)
    local lift = CreateFrame("Frame", nil, bar.health)
    lift:SetAllPoints(bar.health)
    lift:SetFrameLevel(bar.health:GetFrameLevel() + 2)
    for _, name in ipairs({ "level", "value", "name" }) do
        local fs = bar[name]
        if fs then pcall(fs.SetParent, fs, lift) end
    end
    tint.fallback, tint.lifted = f, true
    return f
end

-- The texture (or the fallback bar) whose alpha follows the curve; nil if none could be made.
local function TintRegion(bar)
    if tint.fallback then return tint.fallback end
    if tint.tex then return tint.tex end
    local ok, tex = pcall(function()
        local t = bar.health:CreateTexture(nil, "ARTWORK", nil, 7)
        t:SetColorTexture(LOW_COLOUR[1], LOW_COLOUR[2], LOW_COLOUR[3], 1)
        t:SetAlpha(0)
        t:SetAllPoints(bar.health:GetStatusBarTexture())
        return t
    end)
    if ok then
        tint.tex = tex
        return tex
    end
    Once("low-health tint: the game took no anchor to the bar's fill (" .. tostring(tex) .. "): a second status bar instead")
    local made, f = pcall(MakeFallback, bar)
    if made then return f end
    tint.failed = true
    Once("low-health tint: the game refused (" .. tostring(f) .. ")")
    return nil
end

-- The target bar's tint after its health was set (and when the row turns On or Off).
local function UpdateTint(bar)
    if bar.def.unit ~= "target" then return end
    if not LowRowOn() or tint.failed then
        local region = tint.fallback or tint.tex
        if region and tint.shownOn then
            tint.shownOn = false
            Widget("Texture:SetAlpha (low-health tint off)", region, "SetAlpha", 0)
        end
        return
    end
    local curve = TintCurve()
    local region = curve and TintRegion(bar) or nil
    if not region then return end
    local okPct, percent = Game("UnitHealthPercent", bar.def.unit, true, curve)
    if not okPct or Nothing(percent) then
        -- The game refused (PvP restricted, say): no tint, said once by Game.
        if tint.shownOn then
            tint.shownOn = false
            Widget("Texture:SetAlpha (low-health tint off)", region, "SetAlpha", 0)
        end
        return
    end
    if IsSecret(percent) then Once("target bar tint: hidden health, curve path") end
    tint.shownOn = true
    if tint.fallback then
        local okMax, most = Game("UnitHealthMax", bar.def.unit)
        local okNow, now = Game("UnitHealth", bar.def.unit)
        if okMax and okNow and not Nothing(most) and not Nothing(now) then
            Widget("StatusBar:SetMinMaxValues (low-health tint)", region, "SetMinMaxValues", 0, most)
            Widget("StatusBar:SetValue (low-health tint)", region, "SetValue", now)
        end
    end
    Widget("Texture:SetAlpha (low-health tint)", region, "SetAlpha", percent)
end

-- 0.31.0 (§2): the name's room on a big bar follows the texts beside it (NameValue, below the
-- name's own functions).
local NameValue

-- 0.33.1: the health events of the target heard so far and the game's clock at the last one
-- (OnUnitEvent counts; SlimMarks.lua reads).
Slim["targetHealth"] = { n = 0, at = nil }

-- 0.33.1: fromHealth: called for a health event of the target itself; SlimMarks.lua then keeps
-- what its word read for its own parts' read of the same event.
local function UpdateHealth(bar, fromHealth)
    local unit = bar.def.unit
    local okMax, most = Game("UnitHealthMax", unit)
    local okNow, now = Game("UnitHealth", unit)
    if not (okMax and okNow) or Nothing(most) or Nothing(now) then
        -- No health to show: the tint is still read again (it goes to 0 when the game gives no
        -- percent either), so a violet from the last target never stays behind.
        UpdateTint(bar)
        return
    end
    local ok = Widget("StatusBar:SetMinMaxValues (health)", bar.health, "SetMinMaxValues", 0, most)
    ok = Widget("StatusBar:SetValue (health)", bar.health, "SetValue", now) and ok
    if bar.value then
        ok = Widget("FontString:SetText (the health number)", bar.value, "SetText", now) and ok
        -- 0.24.0 (raid marker and quest boss and combat states): "Dead", "Ghost" or "Unconscious" in place of the number.
        local okWord, word = MarksCall("Word", unit, fromHealth == true)
        if okWord and not IsSecret(word) and type(word) == "string" then
            Widget("FontString:SetText (a word for the health number)", bar.value, "SetText", word)
            NameValue(bar, nil, word)
        else
            NameValue(bar, now, nil)
        end
    end
    Mark(bar, "health", ok)
    UpdateTint(bar)
end

-- colour: also read the power's kind and colour the bar (at a start, and when the kind changes).
local function UpdatePower(bar, colour)
    if not bar.power then return end
    local unit = bar.def.unit
    if colour then
        local c = Slim["PowerColour"](unit)
        if bar.powerColour ~= c then
            bar.powerColour = c
            if not bar.stopped.power then bar.power:SetStatusBarColor(c[1], c[2], c[3]) end
        end
    end
    local okMax, most = Game("UnitPowerMax", unit)
    local okNow, now = Game("UnitPower", unit)
    if not (okMax and okNow) or Nothing(most) or Nothing(now) then return end
    local ok = Widget("StatusBar:SetMinMaxValues (power)", bar.power, "SetMinMaxValues", 0, most)
    ok = Widget("StatusBar:SetValue (power)", bar.power, "SetValue", now) and ok
    Mark(bar, "power", ok)
end

-- 0.25.0: the colour of a unit's power by the game's token (UnitPowerType's second answer), mana's
-- when the game does not tell or the token is hidden. Shared with the teammate boxes; read only.
Slim["PowerColour"] = function(unit)
    local ok, _, token = Game("UnitPowerType", unit)
    if ok and not IsSecret(token) and type(token) == "string" and POWER[token] then return POWER[token] end
    return POWER.MANA
end

-- 0.25.0: a unit's most and present health as the game gave them (either may be hidden: they go
-- into widgets only), or nil when a call failed or gave nothing. For the teammate boxes.
Slim["HealthOf"] = function(unit)
    local okMax, most = Game("UnitHealthMax", unit)
    local okNow, now = Game("UnitHealth", unit)
    if not (okMax and okNow) or Nothing(most) or Nothing(now) then return nil end
    return most, now
end

-- 0.20.0: the game's surname separator, read once (a constant of the engine's; the tables
-- may be missing on another client, hence the pcall).
local function SurnameJoin()
    if separator == nil then
        local ok, v = pcall(function() return Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR end)
        separator = (ok and not IsSecret(v) and type(v) == "string" and v ~= "") and v or NAME_SEPARATOR
    end
    return separator
end

-- 0.20.0, shared since 0.22.0 (ControllerLayout.lua names a character's own layout with it, row
-- a layout for each character): UnitName's two answers read the way the bars read them (see "Names" above). The
-- first answer and, when a second one is there (a string that is not empty), the surname; nil
-- for the surname when there is none. Nothing at all when either answer is hidden or the first
-- is not a string. Joins nothing and makes no game call.
function Slim.NameParts(name, second)
    if IsSecret(name) or IsSecret(second) or type(name) ~= "string" then return nil end
    if type(second) == "string" and second ~= "" then return name, second end
    return name, nil
end

-- A plain text into a name's font string, cut with "..." so that it is at most `room` wide.
-- Whole characters only (a UTF-8 character's later bytes are 128 to 191). The width is the
-- font string's own (GetUnboundedStringWidth, DOC/SimpleFontStringAPIDocumentation.lua); if
-- it cannot be read the text goes in whole and the font string, which does not wrap, cuts it.
local function FitName(fs, text, room)
    if not Widget("FontString:SetText (a name)", fs, "SetText", text) then return end
    local measure = fs.GetUnboundedStringWidth
    if type(measure) ~= "function" then return end
    local ok, width = pcall(measure, fs)
    if not ok or not PlainNumber(width) or width <= room then return end
    local n = #text
    while n > 0 do
        n = n - 1
        while n > 0 do
            local b = text:byte(n + 1)
            if b and b >= 128 and b <= 191 then n = n - 1 else break end
        end
        fs:SetText((text:sub(1, n):gsub("%s+$", "")) .. ELLIPSIS)
        ok, width = pcall(measure, fs)
        if not ok or not PlainNumber(width) or width <= room then return end
    end
end

---------------------------------------------------------------------------
-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, §2): the name's room on a big bar. Until now it
-- was the bar's width less a fixed 147 (bar.nameRoom, Build), which leaves room for a level of
-- two digits and a health number of six. Now the room is what the level and the health number
-- really leave: the fill's width (w - 2), 4 before the level, the level, 4, the name, 6, the
-- health number, 4. Never less than bar.nameRoom, and bar.nameRoom itself when the health number
-- is hidden or a width cannot be read as a plain number.
--   bar.valueWide   the widest health text measured for the unit behind the bar
--   bar.valueNext   the smallest health number with more digits than any seen for that unit
--   bar.valueWord   the word last shown in place of the number
--   bar.valueHidden true while the health number is a hidden value
--   bar.room        the room the name was last fitted to; bar.fitText the plain whole name in it
-- The health number changes on every health event, so that path only compares two numbers; the
-- text is measured, and the name fitted again, only when the number has more digits than any
-- before, a new word shows, or the number turns hidden or plain.
---------------------------------------------------------------------------

-- A font string's text width as a plain number, or nil.
local function TextWide(fs)
    local measure = fs.GetUnboundedStringWidth
    if type(measure) ~= "function" then return nil end
    local ok, width = pcall(measure, fs)
    if ok and PlainNumber(width) and width == width and width >= 0 then return width end
    return nil
end

local function NameRoom(bar)
    local base = bar.nameRoom
    if not (bar.level and bar.wide) or bar.valueHidden or not bar.valueWide then return base end
    local level = TextWide(bar.level)
    if not level then return base end
    local room = math.floor((bar.wide - 2) - 4 - level - 4 - 6 - bar.valueWide - 4)
    if room > base then return room end
    return base
end

-- The name takes the room of now: its width, and a plain whole name is cut for it again.
-- Nothing when the room is the one it already has, unless `always`.
local function RoomName(bar, always)
    local room = NameRoom(bar)
    if room == bar.room and not always then return end
    if room ~= bar.room then
        bar.room = room
        bar.name:SetWidth(room)
    end
    if bar.fitText then FitName(bar.name, bar.fitText, room) end
end

-- The health text of the bar's unit, measured from the start (a new unit, a new target).
local function NameValueReset(bar)
    bar.valueWide, bar.valueNext, bar.valueWord = nil, 0, nil
    if bar.valueHidden or not bar.value then return end
    bar.valueWide = TextWide(bar.value)
end

-- The health number or the word that was just put into bar.value. One of the two is nil; the
-- number may be hidden.
NameValue = function(bar, now, word)
    if not bar.level then return end
    local hidden = word == nil and not PlainNumber(now)
    local grown = false
    if hidden ~= (bar.valueHidden == true) then
        bar.valueHidden = hidden or nil
        grown = true
    end
    if not hidden then
        if word ~= nil then
            if word ~= bar.valueWord then bar.valueWord, grown = word, true end
        elseif now >= (bar.valueNext or 0) then
            local digits, n = 1, now
            while n >= 10 and digits < 16 do n, digits = n / 10, digits + 1 end
            bar.valueNext, bar.valueWord, grown = 10 ^ digits, nil, true
        elseif bar.valueWord ~= nil then
            bar.valueWord = nil -- the number is back in place of a word: no wider than one seen
        end
        if grown then
            local wide = TextWide(bar.value)
            if wide and (not bar.valueWide or wide > bar.valueWide) then bar.valueWide = wide end
        end
    end
    if grown then RoomName(bar) end
end

-- changed: the unit behind the bar may be another one than at the last call (a new target,
-- a new pet), so a text kept from before would be the wrong unit's.
--
-- First name: the first answer goes into the widget as it came (0.17.0). Whole name: the
-- surname is joined when there is one, as the game's own frames do. A hidden
-- answer is never joined, compared or measured: the bar then keeps a whole name it already
-- shows for the same unit, and else shows the first name as it came.
local function UpdateName(bar, changed)
    local ok, name, second = Game("UnitName", bar.def.unit)
    if not ok or Nothing(name) then return end
    -- 0.31.0 (§2): another unit: its health text is measured from the start.
    if changed and bar.level then NameValueReset(bar) end
    if not wholeNames then
        bar.joined, bar.fitText = nil, nil
        Widget("FontString:SetText (a name)", bar.name, "SetText", name)
        if bar.level then RoomName(bar) end
        return
    end
    if IsSecret(name) or IsSecret(second) then
        Once("a second name is hidden: nothing is joined to it")
        if bar.joined and not changed then return end
        bar.joined, bar.fitText = nil, nil
        Widget("FontString:SetText (a name)", bar.name, "SetText", name)
        if bar.level then RoomName(bar) end
        return
    end
    local text = name
    local first, surname = Slim.NameParts(name, second)
    if surname then
        text = first .. SurnameJoin() .. surname
        Once("a surname was joined for the " .. bar.def.label, "surname")
    end
    bar.joined = (text ~= name) or nil
    if type(text) == "string" then
        if bar.level then
            -- 0.31.0 (§2): the room the level and the health number leave now (NameRoom).
            bar.fitText = text
            RoomName(bar, true)
        else
            FitName(bar.name, text, bar.nameRoom)
        end
    else
        bar.fitText = nil
        Widget("FontString:SetText (a name)", bar.name, "SetText", text)
    end
end

-- level: the new level when the game just said it (PLAYER_LEVEL_UP), else read.
local function UpdateLevel(bar, level)
    if not bar.level then return end
    if level == nil then
        local ok, read = Game("UnitLevel", bar.def.unit)
        if not ok or Nothing(read) then return end
        level = read
    end
    if not IsSecret(level) then
        -- A level the game does not tell (a skull) reads as -1.
        level = (type(level) == "number" and level > 0) and tostring(level) or "??"
    end
    Widget("FontString:SetText (a level)", bar.level, "SetText", level)
    RoomName(bar) -- 0.31.0 (§2): the level's width is part of the name's room
end

---------------------------------------------------------------------------
-- 0.30.0 (spec docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md section 8, row
-- classColour "Class colours"): the health fill of a friendly player is drawn in the class colour of
-- RAID_CLASS_COLORS (ClassColors.lua) on our own bars and the teammate boxes (TeamBoxes.lua asks
-- Slim.ClassColourOf). Only a plain true for UnitIsPlayer, a plain connected and living unit and a
-- plain class file name that is a key of the game's table count; any hidden or unknown answer keeps
-- today's colour, and a hidden value is never used as a table key. Off: no game call at all.
---------------------------------------------------------------------------

local classFill = {} -- class file name -> { r, g, b }: one table each, so a bar's colour check by identity holds

local function ClassRowOn()
    local db = PE.db
    local o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    return type(o) == "table" and o.classColour == 1
end

local function PlainColourPart(v)
    return not IsSecret(v) and type(v) == "number" and v == v and v >= 0 and v <= 1
end

-- The class colour of a friendly player, as { r, g, b }, or nil (the caller keeps today's colour).
-- 0.33.1: the fill for a class file name from the game's table, read each time (it is a table
-- read, no call into the game), or nil.
local ClassFill

Slim["ClassColourOf"] = function(unit)
    if not ClassRowOn() then return nil end
    local ok, isPlayer = Game("UnitIsPlayer", unit)
    if not ok or IsSecret(isPlayer) or isPlayer ~= true then return nil end
    local okC, connected = Game("UnitIsConnected", unit)
    if not okC or IsSecret(connected) or connected ~= true then return nil end
    local okD, dead = Game("UnitIsDeadOrGhost", unit)
    if not okD or IsSecret(dead) or dead ~= false then return nil end
    local okK, token = Game("UnitClassBase", unit)
    if not okK or IsSecret(token) or type(token) ~= "string" then return nil end
    return ClassFill(token)
end

-- 0.33.1 (TeamBoxes.lua): the same answer for a teammate's box, which has just asked the game
-- whether the teammate is connected and alive (`live`: both answers plain, connected and not
-- dead), so those two questions are not asked a second time for the same event. Whether it is
-- a player and its class are asked every time, as before: either answer can be hidden in a
-- fight, and a class kept from before would then show where green shows today.
Slim["ClassColourLive"] = function(unit, live)
    if not ClassRowOn() then return nil end
    if live ~= true then return nil end
    local ok, isPlayer = Game("UnitIsPlayer", unit)
    if not ok or IsSecret(isPlayer) or isPlayer ~= true then return nil end
    local okK, token = Game("UnitClassBase", unit)
    if not okK or IsSecret(token) or type(token) ~= "string" then return nil end
    return ClassFill(token)
end

ClassFill = function(token)
    local colours = RAID_CLASS_COLORS
    if type(colours) ~= "table" or IsSecret(colours) then return nil end
    local entry = colours[token]
    if type(entry) ~= "table" or IsSecret(entry) then return nil end
    local r, g, b = entry.r, entry.g, entry.b
    if not (PlainColourPart(r) and PlainColourPart(g) and PlainColourPart(b)) then return nil end
    local fill = classFill[token]
    if not fill or fill[1] ~= r or fill[2] ~= g or fill[3] ~= b then
        fill = { r, g, b }
        classFill[token] = fill
    end
    return fill
end

local function UpdateColour(bar)
    local c = COLOUR.friend
    local friendly = true
    if bar.def.hostile then
        local ok, attack = Game("UnitCanAttack", "player", bar.def.unit)
        if not ok then return end
        if IsSecret(attack) then
            Once("UnitCanAttack's answer is hidden: the " .. bar.def.label .. " keeps its colour")
            return
        end
        if attack == true then
            c = COLOUR.enemy
            friendly = false
            local okTap, tapped = Game("UnitIsTapDenied", bar.def.unit)
            if okTap and not IsSecret(tapped) and tapped == true then c = COLOUR.tapped end
        end
    end
    -- 0.24.0 (elite colours and combat states): a neutral monster's yellow, an offline player's grey.
    local base = c
    local okColour, picked = MarksCall("Colour", bar.def.unit, c)
    if okColour and not IsSecret(picked) and type(picked) == "table" then c = picked end
    -- 0.30.0 (row classColour): only the plain friendly colour is replaced; dead, offline and the
    -- other states above, and the enemy and tapped colours, win.
    if friendly and c == base then
        local class = Slim["ClassColourOf"](bar.def.unit)
        if class then c = class end
    end
    if bar.colour ~= c then
        bar.colour = c
        if not bar.stopped.health then bar.health:SetStatusBarColor(c[1], c[2], c[3]) end
    end
end

-- true or false; nil when the game's answer cannot be used (the bar then stays as it is).
local function Exists(unit)
    local ok, there = Game("UnitExists", unit)
    if not ok then return nil end
    if IsSecret(there) then
        Once("UnitExists's answer is hidden: a bar keeps its state")
        return nil
    end
    return there == true
end

-- Shows or hides one bar and its tap guard; one line in the debug log per change.
local function ShowBar(key, show, why)
    local bar = bars[key]
    if show == nil or bar.shown == show then return end
    bar.shown = show
    local guard = guardPlaced[key] and guards[key] or nil
    if show then
        bar.frame:Show()
        if guard then guard:Show() end
    else
        bar.frame:Hide()
        if guards[key] then guards[key]:Hide() end
    end
    -- 0.31.0 (§6): each different line once a session; the target's changes are counted on the
    -- "fight ended" line (OnPlainEvent).
    if PE.debugOn then
        local line = bar.def.label .. (show and " shown" or " hidden") .. (why and (": " .. why) or "")
        if PE:DebugFirst("slim bars: " .. line) then Note(line) end
    end
end

---------------------------------------------------------------------------
-- The cast bar
---------------------------------------------------------------------------

-- What the target casts now: "cast" or "channel", the name to show and the two times as
-- the game gave them (any of the three may be hidden); nil when it casts nothing. Decided
-- by the sixth answer, isTradeskill, which the game never hides and which is there exactly
-- while a cast is (DOC/UnitDocumentation.lua:845, 887).
local function CastInfo()
    local ok, _, text, _, from, to, trade = Game("UnitCastingInfo", "target")
    if ok and (IsSecret(trade) or trade ~= nil) then return "cast", text, from, to end
    ok, _, text, _, from, to, trade = Game("UnitChannelInfo", "target")
    if ok and (IsSecret(trade) or trade ~= nil) then return "channel", text, from, to end
    return nil
end

local function CastTick()
    local ok, now = Game("GetTime")
    if ok and type(now) == "number" then Widget("StatusBar:SetValue (the time)", cast.bar, "SetValue", now * 1000) end
end

local function HideCast(why)
    if not cast.shown then return end
    cast.shown = false
    cast.bar:SetScript("OnUpdate", nil)
    cast.frame:Hide()
    MarksCall("Cast", nil) -- 0.24.0: the icon, the shield and the grey go (SlimMarks.lua)
    Note("cast bar hidden: " .. tostring(why))
end

-- Reads the target's cast again and shows, refills or hides the bar. why: the reason to
-- give if nothing is being cast.
local function RefreshCast(why)
    if not bars.target.shown then return HideCast("no target") end
    local kind, text, from, to = CastInfo()
    if not kind then return HideCast(why) end
    -- The two times as the bar's ends, straight from the game; our own clock as its value.
    if Nothing(from) or Nothing(to)
        or not Widget("StatusBar:SetMinMaxValues (a cast's times)", cast.bar, "SetMinMaxValues", from, to) then
        return HideCast("the bar could not take the cast's times")
    end
    CastTick()
    Widget("FontString:SetText (a spell's name)", cast.text, "SetText", text)
    MarksCall("Cast", kind) -- 0.24.0: the icon, the shield and the grey (SlimMarks.lua)
    if not cast.shown then
        cast.shown = true
        cast.since = 0
        cast.frame:Show()
        cast.bar:SetScript("OnUpdate", cast.onUpdate)
        Note("cast bar shown: the target is " .. (kind == "channel" and "channelling" or "casting"))
    end
end

---------------------------------------------------------------------------
-- Reading everything again
---------------------------------------------------------------------------

local function RefreshPlayer()
    local bar = bars.player
    ShowBar("player", true)
    -- 0.30.0 (row classColour): your own bar is a friendly player. Row Off: its colour is never touched.
    if ClassRowOn() then UpdateColour(bar) end
    UpdateHealth(bar)
    UpdatePower(bar, true)
    UpdateName(bar)
    UpdateLevel(bar)
end

local function RefreshPet()
    local there = Exists("pet")
    ShowBar("pet", there, there and "a pet is out" or "no pet")
    local bar = bars.pet
    if bar.shown then
        UpdateColour(bar)
        UpdateHealth(bar)
        UpdateName(bar, true)
    end
end

local function RefreshTot()
    local bar = bars.tot
    if not bars.target.shown then
        ShowBar("tot", false, "no target")
        return
    end
    local there = Exists("targettarget")
    ShowBar("tot", there, there and "the target has a target" or "the target has no target")
    if bar.shown then
        UpdateColour(bar)
        UpdateHealth(bar)
        UpdateName(bar, true)
    end
end

local function RefreshTarget()
    local there = Exists("target")
    ShowBar("target", there, there and "a target" or "no target")
    local bar = bars.target
    if bar.shown then
        UpdateColour(bar)
        UpdateHealth(bar)
        UpdatePower(bar, true)
        UpdateName(bar, true)
        UpdateLevel(bar)
    end
    RefreshTot()
    RefreshCast("the target changed")
end

local function RefreshAll()
    RefreshPlayer()
    RefreshPet()
    RefreshTarget()
end

---------------------------------------------------------------------------
-- The game's four frames: invisible, and back
---------------------------------------------------------------------------

-- Out of a fight only. again: a later check (the debug log then says "again" for a frame made
-- invisible before). 0.25.0: a frame whose row is Off is passed over (never read).
local function HideOne(g, again)
    local ok, f = pcall(g.get)
    if not ok or type(f) ~= "table" or type(f.SetAlpha) ~= "function" or type(f.GetAlpha) ~= "function" then
        Once(g.label .. " was not found: it stays as it is")
        return
    end
    local okRead, alpha = pcall(f.GetAlpha, f)
    local known = okRead and PlainNumber(alpha)
    local seen = gameAlpha[f] ~= nil
    if not seen then
        gameAlpha[f] = known and alpha or 1
        gameOrder[#gameOrder + 1] = f
    end
    if not (known and alpha == 0) then
        local okSet, err = pcall(f.SetAlpha, f, 0)
        if okSet then
            Note(g.label .. " made invisible" .. ((again and seen) and " again" or "")
                .. " (its see-through was " .. (known and format("%.2f", alpha) or "not readable") .. ")")
        else
            PE:LogError(KEY, "SetAlpha on " .. g.label .. " failed: " .. tostring(err))
            Once("SetAlpha on " .. g.label .. " failed: it stays visible")
        end
    end
end

local function HideGame(again)
    for _, g in ipairs(GAME) do
        if GameOn(g) then HideOne(g, again) end
    end
end

-- Out of a fight only: each frame's see-through as it was read.
ShowGame = function()
    for _, f in ipairs(gameOrder) do
        local alpha = gameAlpha[f]
        local ok, err = pcall(f.SetAlpha, f, alpha)
        if not ok then PE:LogError(KEY, "A unit frame of the game's could not be shown again: " .. tostring(err)) end
    end
    if #gameOrder > 0 then Note("the game's " .. #gameOrder .. " unit frames have their see-through back") end
    gameAlpha, gameOrder = {}, {}
end

-- 0.25.0: out of a fight only: one frame's see-through as it was read, and it is no longer
-- counted as made invisible. label: for the debug log.
local function ShowOne(f, label)
    if gameAlpha[f] == nil then return end
    local ok, err = pcall(f.SetAlpha, f, gameAlpha[f])
    if not ok then PE:LogError(KEY, "A unit frame of the game's could not be shown again: " .. tostring(err)) end
    gameAlpha[f] = nil
    for i = #gameOrder, 1, -1 do
        if gameOrder[i] == f then table.remove(gameOrder, i) end
    end
    Note(label .. " has its see-through back")
end

-- 0.24.0: a frame's rectangle in UIParent's units: left, bottom, width and height, or nil when it
-- cannot be read (not a frame, no place, a hidden value, no size). Read only, and out of a fight
-- only (the game may hide a frame's place in a fight). The tap guards below use it, and so does
-- the totems' guard (SlimMarks.lua).
Slim["RectOf"] = function(f)
    local ui = UIParent:GetEffectiveScale()
    local l, b, w, h, scale
    local ok
    if type(f) == "table" and type(f.GetLeft) == "function" and type(f.GetBottom) == "function"
        and type(f.GetWidth) == "function" and type(f.GetHeight) == "function"
        and type(f.GetEffectiveScale) == "function" then
        local o1, o2, o3, o4, o5
        o1, l = pcall(f.GetLeft, f)
        o2, b = pcall(f.GetBottom, f)
        o3, w = pcall(f.GetWidth, f)
        o4, h = pcall(f.GetHeight, f)
        o5, scale = pcall(f.GetEffectiveScale, f)
        ok = o1 and o2 and o3 and o4 and o5
    else
        ok = false
    end
    if ok and PlainNumber(l) and PlainNumber(b) and PlainNumber(w) and PlainNumber(h) and PlainNumber(scale)
        and PlainNumber(ui) and ui > 0 and w > 0 and h > 0 then
        local k = scale / ui
        return l * k, b * k, w * k, h * k
    end
    return nil
end

-- 0.24.0: the power colours, read by SlimMarks.lua for the pet's power strip. Read only.
Slim["POWER"] = POWER
-- 0.24.0: the health colours, read by SlimMarks.lua (a neutral monster's yellow takes the place of
-- COLOUR.enemy, Marks.Colour). Read only.
Slim["COLOUR"] = COLOUR

-- A tap guard: a plain frame of ours that takes the mouse and does nothing with it. Made in Build
-- for the four frames, and (0.25.0) the first time the party frames' row is On.
local function MakeGuard(key)
    local guard = CreateFrame("Frame", nil, holder)
    guard:SetFrameStrata("MEDIUM")
    guard:SetFrameLevel(holder:GetFrameLevel() + 1)
    guard:EnableMouse(true) -- takes a tap and does nothing with it
    guard:Hide()
    guards[key] = guard
    return guard
end

-- The tap guards: each on the rectangle read from its game frame, in UIParent's units.
-- Out of a fight only (the game may hide a frame's place in a fight). 0.25.0: a frame whose row
-- is Off has no guard up (and none is made for it); one with no bar (the party frames) shows its
-- guard whenever it is placed: the frame is invisible all that time.
local partySaid -- 0.25.0: the party guard's last debug line (it is said again only when it changes)

-- 0.25.0: the party frames' guard over the teammate boxes that show (their union, from our own
-- frames, so this also runs in a fight), or hidden while none shows. Its debug line gives the
-- game frame's own rectangle too, read out of a fight only.
local function PlacePartyGuard(g, guard)
    local okRect, l, b, w, h = TeamCall("Rect")
    local text
    if okRect and l then
        guard:ClearAllPoints()
        guard:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
        guard:SetSize(w, h)
        guardPlaced[g.key] = true
        guard:Show()
        local game = "not read in a fight"
        if not PE:InCombat() then
            local ok, f = pcall(g.get)
            local gl, gb, gw, gh
            if ok then gl, gb, gw, gh = Slim["RectOf"](f) end
            game = gl and format("BOTTOMLEFT x %.1f y %.1f, %.1f by %.1f", gl, gb, gw, gh) or "its place cannot be read"
        end
        text = format("tap guard over %s: over the teammate boxes, BOTTOMLEFT x %.1f y %.1f, %.1f by %.1f (the game's party frames: %s)",
            g.label, l, b, w, h, game)
    else
        guardPlaced[g.key] = false
        guard:Hide()
        text = "no tap guard over " .. g.label .. ": no teammate box shows"
    end
    if text ~= partySaid then
        partySaid = text
        Note(text)
    end
end

local function PlaceGuard(g)
    local guard = guards[g.key] or MakeGuard(g.key)
    if g.boxes then return PlacePartyGuard(g, guard) end
    local ok, f = pcall(g.get)
    local l, b, w, h
    if ok then l, b, w, h = Slim["RectOf"](f) end
    if l then
        guard:ClearAllPoints()
        guard:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
        guard:SetSize(w, h)
        if not guardPlaced[g.key] then
            Note(format("tap guard over %s: BOTTOMLEFT x %.1f y %.1f, %.1f by %.1f", g.label, l, b, w, h))
        end
        guardPlaced[g.key] = true
        if bars[g.key].shown then guard:Show() else guard:Hide() end
    else
        guardPlaced[g.key] = false
        guard:Hide()
        Once("no tap guard over " .. g.label .. ": its place cannot be read")
    end
end

local function PlaceGuards()
    for _, g in ipairs(GAME) do
        if GameOn(g) then
            PlaceGuard(g)
        elseif guards[g.key] then
            guardPlaced[g.key] = nil
            guards[g.key]:Hide()
            if g.boxes then partySaid = nil end
        end
    end
    -- 0.24.0: a mark's own guard (the totems', over the game's totem buttons under the player
    -- frame, which moves with it) is placed again with these.
    MarksCall("Placed")
end

---------------------------------------------------------------------------
-- Building (once)
---------------------------------------------------------------------------

local function Text(parent, size)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(fs.SetFont, fs, file, size, "OUTLINE")
    fs:SetWordWrap(false)
    return fs
end

-- A flat panel: a dark see-through ground and a black line 1 unit wide around it.
local function Panel(w, h)
    local f = CreateFrame("Frame", nil, holder)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(holder:GetFrameLevel() + 2) -- above the tap guards
    f:SetSize(w, h)
    local ground = f:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(f)
    ground:SetColorTexture(0, 0, 0, GROUND_ALPHA)
    for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT", w, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", w, 1 },
        { "TOPLEFT", "BOTTOMLEFT", 1, h }, { "TOPRIGHT", "BOTTOMRIGHT", 1, h } }) do
        local line = f:CreateTexture(nil, "BORDER")
        line:SetColorTexture(0, 0, 0, 1)
        line:SetPoint(edge[1], f, edge[1], 0, 0)
        line:SetPoint(edge[2], f, edge[2], 0, 0)
        if edge[3] == 1 then line:SetWidth(1) else line:SetHeight(1) end
    end
    f:Hide()
    return f
end

-- A status bar inside a panel, `up` over its bottom line, `h` tall, 1 in from each side.
local function Fill(panel, w, up, h, colour)
    local sb = CreateFrame("StatusBar", nil, panel)
    sb:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 1, up)
    sb:SetSize(w - 2, h)
    sb:SetStatusBarTexture(BAR_TEXTURE)
    sb:SetStatusBarColor(colour[1], colour[2], colour[3])
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    return sb
end

local function Build(S, T)
    holder = CreateFrame("Frame", nil, UIParent)
    holder:SetAllPoints(UIParent)
    holder:SetFrameStrata("MEDIUM")
    holder:Hide()
    for _, def in ipairs(BARS) do
        local w, h = def.main and S.w or S.small.w, def.main and S.h or S.small.h
        local bar = { def = def, frame = Panel(w, h), stopped = {} }
        if def.main then
            bar.power = Fill(bar.frame, w, 1, S.power, POWER.MANA)
            bar.powerColour = POWER.MANA
            bar.health = Fill(bar.frame, w, 1 + S.power + 1, S.health, COLOUR.friend)
            bar.level = Text(bar.health, T.bar)
            bar.level:SetPoint("LEFT", bar.health, "LEFT", 4, 0)
            bar.value = Text(bar.health, T.bar)
            bar.value:SetPoint("RIGHT", bar.health, "RIGHT", -4, 0)
            bar.value:SetJustifyH("RIGHT")
            bar.name = Text(bar.health, T.bar)
            bar.name:SetPoint("LEFT", bar.level, "RIGHT", 4, 0)
            -- room for the level before it and the number after: 110 at 12, in step with the text size
            -- 0.31.0 (§2): the least room; the name gets what the two texts really leave (NameRoom).
            bar.nameRoom = w - math.floor(110 * T.bar / 12 + 0.5)
            bar.wide = w
            bar.name:SetWidth(bar.nameRoom)
        else
            bar.health = Fill(bar.frame, w, 1, h - 2, COLOUR.friend)
            bar.name = Text(bar.health, T.small)
            -- 0.35.0 (spec 2.1): the pet's power strip (3 tall, over the bar's bottom) covered the
            -- feet of letters like y and g at Text 16. The pet bar's name stands 2 higher, so the
            -- tails end above the strip and the top of the box ends at the fill's top.
            local lift = def.key == "pet" and 2 or 0
            bar.name:SetPoint("LEFT", bar.health, "LEFT", 4, lift)
            bar.nameRoom = w - 10
            bar.name:SetWidth(bar.nameRoom)
        end
        bar.name:SetJustifyH("LEFT")
        bar.colour = COLOUR.friend
        bars[def.key] = bar
    end
    local frame = Panel(S.w, S.cast.h)
    cast = { frame = frame, shown = false, since = 0 }
    cast.bar = Fill(frame, S.w, 1, S.cast.h - 2, COLOUR.cast)
    cast.text = Text(cast.bar, T.cast)
    cast.text:SetPoint("LEFT", cast.bar, "LEFT", 4, 0)
    cast.text:SetWidth(S.w - 10)
    cast.text:SetJustifyH("LEFT")
    Slim.view.cast = cast
    for _, g in ipairs(GAME) do
        if g.row == nil then MakeGuard(g.key) end
    end
    plainFrame, ownFrame, targetFrame = CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame")
end

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, §2): the letters at the Status icon size (the
-- saved option), Plan.SlimText().rest times it as far as they fit the zzz's room, still `gap` past the
-- bar's end, so a bigger zzz grows away from the bar; drawn `rise` above the bar's middle, where the
-- swords are (both from Plan.StatusSpots). At 100% the size is 16 and the rise 0, as 0.30.7.
local function RestSpot()
    local plan = PE.LayoutPlan
    if type(plan.StatusSpots) ~= "function" then return plan.SlimText().rest, 0 end
    local spots = plan.StatusSpots()
    return spots.letters, spots.rise
end

-- The zzz at the size and spot of now; one debug line on a change.
local function SizeRest()
    if not restMark then return end
    local size, rise = RestSpot()
    if size == restAt.size and rise == restAt.rise then return end
    if size ~= restAt.size then
        local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
        pcall(restMark.SetFont, restMark, file, size, "OUTLINE")
    end
    restAt.size, restAt.rise = size, rise
    local frame = bars.player.frame
    restMark:ClearAllPoints()
    restMark:SetPoint("LEFT", frame, "RIGHT", PE.LayoutPlan.REST.gap, rise)
    Note(format("rest: zzz letters %s, %.1f above the bar's middle", tostring(size), rise))
end

-- 0.23.0 (built in at 0.26.0): the mark shows while the player rests. IsResting:
-- Blizzard_APIDocumentationGenerated/PlayerScriptDocumentation.lua:1471-1478, read as
-- QuestArrow.lua does (guarded, a plain true only). One debug line, on a change.
-- The mark is made the first time it must show.
local function MakeRestMark()
    local frame = bars.player.frame
    local size, rise = RestSpot()
    restMark = Text(frame, size)
    restAt.size, restAt.rise = size, rise
    restMark:SetPoint("LEFT", frame, "RIGHT", PE.LayoutPlan.REST.gap, rise)
    restMark:SetText("zzz")
    restMark:SetTextColor(1, 0.88, 0.25) -- the game's resting colour, PlayerFrame.lua:505-507
    Slim.view.rest = restMark
end

-- 0.24.0: the in-combat swords (SlimMarks.lua) share the zzz's spot and win in a fight: while
-- Marks.SwordsShown() is true the zzz hides, and SlimMarks.lua calls Slim.Rest when the swords
-- come or go. One line per change of resting.
local function RefreshRest()
    local resting = false
    if running then
        local ok, answer = Game("IsResting")
        resting = ok and not IsSecret(answer) and answer == true
    end
    local fight = false
    if resting then
        local ok, shown = MarksCall("SwordsShown")
        fight = ok and shown == true
    end
    local show = resting and not fight
    local said = show and REST_SHOWN or (resting and REST_FIGHT or REST_NO)
    if said == restSaid then return end
    restSaid = said
    if show ~= restShown then
        restShown = show
        if show and not restMark then MakeRestMark() end
        if show then restMark:Show() elseif restMark then restMark:Hide() end
    end
    Note("rest: zzz " .. said)
end

-- Each bar to its rectangle of the plan; one line per bar in the debug log.
local function Place(rects)
    local function put(frame, name)
        local r = rects[name]
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOM", r[1], r[2])
        Note(format("placed the %s: BOTTOMLEFT on the screen's bottom middle, x %.1f y %.1f, %.1f by %.1f, scale 1",
            name, r[1], r[2], r[3] - r[1], r[4] - r[2]))
    end
    for _, def in ipairs(BARS) do put(bars[def.key].frame, def.rect) end
    put(cast.frame, "cast bar")
end

-- The pieces for "Save a snapshot" (ControllerLayout.lua, mod:AddSnapshotSource). The tap
-- guards lie over the game's invisible frames by design and are listed, not checked.
local function SnapshotSource(add)
    for _, def in ipairs(BARS) do add(def.label, bars[def.key] and bars[def.key].frame) end
    add("cast bar", cast and cast.frame)
    for _, g in ipairs(GAME) do
        if g.row == nil or guards[g.key] then add("tap guard, " .. g.key .. " frame", guards[g.key], { skip = true }) end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function OnUnitEvent(event, unit, ...)
    if not running then return end
    if IsSecret(unit) or type(unit) ~= "string" then return end
    local ends = CAST_ENDS[event]
    if ends then
        if unit == "target" then RefreshCast(ends) end
        return
    end
    if event == "UNIT_PET" then
        if unit == "player" then RefreshPet() end
        return
    end
    if event == "UNIT_TARGET" then
        if unit == "target" then RefreshTot() end
        return
    end
    local bar = bars[unit]
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        -- 0.33.1: every health event of the target is counted here, bar shown or not, with the
        -- game's clock (SlimMarks.lua: what the bar's word reads is kept for its parts' read of
        -- the same event, and this count is how they know it is the same one).
        local own = event == "UNIT_HEALTH" and unit == "target"
        if own then
            local th = Slim["targetHealth"]
            local okNow, now = Game("GetTime")
            th.n = th.n + 1
            th.at = (okNow and not IsSecret(now) and type(now) == "number") and now or nil
        end
        if bar and bar.shown then UpdateHealth(bar, own) end
        -- The game sends no health event for the target's target: read it along.
        if bars.tot.shown then UpdateHealth(bars.tot) end
        return
    end
    if not (bar and bar.shown) then return end
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
        UpdatePower(bar, false)
    elseif event == "UNIT_DISPLAYPOWER" then
        UpdatePower(bar, true)
    elseif event == "UNIT_NAME_UPDATE" then
        UpdateName(bar)
    elseif event == "UNIT_LEVEL" then
        UpdateLevel(bar)
    elseif event == "UNIT_FACTION" then
        UpdateColour(bar)
        if bars.tot.shown then UpdateColour(bars.tot) end
    end
end

local function OnPlainEvent(event, a1)
    if not running then return end
    if event == "PLAYER_UPDATE_RESTING" then
        RefreshRest()
    elseif event == "PLAYER_TARGET_CHANGED" then
        if PE.debugOn then PE:DebugTally("target") end
        RefreshTarget()
    elseif event == "PLAYER_LEVEL_UP" then
        UpdateLevel(bars.player, a1)
    elseif event == "PLAYER_ENTERING_WORLD" then
        RefreshAll()
        -- The world loaded again: the game's frames are checked, out of a fight.
        PE:RunOutOfCombat("ctrlLayout:slimCheck", function()
            if running and not stopping then
                HideGame(true)
                PlaceGuards()
            end
        end)
    end
end

local function Register()
    local function each(frame, events, ...)
        for _, event in ipairs(events) do
            local ok, err
            if select("#", ...) > 0 and type(frame.RegisterUnitEvent) == "function" then
                ok, err = pcall(frame.RegisterUnitEvent, frame, event, ...)
            else
                ok, err = pcall(frame.RegisterEvent, frame, event)
            end
            if not ok then Once("the event " .. event .. " could not be registered: " .. tostring(err)) end
        end
    end
    each(plainFrame, PLAIN_EVENTS)
    -- 0.23.0: PLAYER_UPDATE_RESTING (UnitDocumentation.lua:3992, no payload).
    each(plainFrame, { "PLAYER_UPDATE_RESTING" })
    each(ownFrame, OWN_EVENTS, "player", "pet")
    each(targetFrame, TARGET_EVENTS, "target")
end

local function Unregister()
    for _, frame in ipairs({ plainFrame, ownFrame, targetFrame }) do
        if frame then frame:UnregisterAllEvents() end
    end
end

---------------------------------------------------------------------------
-- Start, Stop, Status
---------------------------------------------------------------------------

-- why: for the debug log. keepGame: leave the game's frames invisible for now (the safety
-- net in a fight; they are shown when the fight ends).
StopNow = function(why, keepGame)
    stopping = false
    if not keepGame then
        ShowGame() -- the game's frames back before ours go
        for _, guard in pairs(guards) do guard:Hide() end
        MarksCall("GuardsDown") -- 0.24.0: a mark's own guard too (the totems')
    end
    if running then
        running = false
        Unregister()
        -- 0.24.0: every mark's events dropped, its frames hidden; with keepGame a mark's own
        -- guard stays up with ours.
        MarksCall("Stop", keepGame == true)
        TeamCall("Stop") -- 0.25.0: the teammate boxes (our own frames) hide and drop their events
        Slim.CountCall("Stop") -- 0.33.0: the ammo and shard count hides and drops its events
        partySaid = nil
        if restMark then restMark:Hide() end
        restShown, restSaid = false, REST_NO
        if cast then
            cast.shown = false
            cast.bar:SetScript("OnUpdate", nil)
            cast.frame:Hide()
        end
        for _, bar in pairs(bars) do
            bar.shown = nil
            bar.joined = nil
            bar.frame:Hide()
            Mark(bar, "health", true)
            if bar.power then Mark(bar, "power", true) end
        end
        Note("off: " .. tostring(why))
    end
    if keepGame then
        -- The game's four frames are still invisible: every guard that has a place shows
        -- (whatever its bar did), in the holder, which stays up for them. 0.25.0: not the party
        -- frames' guard, which lies only over teammate boxes that show (none now).
        for key, guard in pairs(guards) do
            if guardPlaced[key] and key ~= PARTY_KEY then guard:Show() elseif key == PARTY_KEY then guard:Hide() end
        end
    elseif holder then
        holder:Hide()
    end
end

local function StartNow(plan)
    if not built then
        if buildFailed then return false, buildFailed end
        ReadApi()
        local ok, err = pcall(Build, plan.SlimSize(), plan.SlimText())
        if not ok then
            buildFailed = TEXT_BUILD
            PE:LogError(KEY, "The slim bars could not be made: " .. tostring(err))
            if holder then pcall(holder.Hide, holder) end
            return false, buildFailed
        end
        built = true
        local layout = PE.ControllerLayout
        if type(layout) == "table" and type(layout.AddSnapshotSource) == "function" then
            pcall(layout.AddSnapshotSource, layout, SnapshotSource)
        end
        plainFrame:SetScript("OnEvent", Guard(function(_, event, a1) OnPlainEvent(event, a1) end))
        local onUnit = Guard(function(_, event, unit, ...) OnUnitEvent(event, unit, ...) end)
        ownFrame:SetScript("OnEvent", onUnit)
        targetFrame:SetScript("OnEvent", onUnit)
        cast.onUpdate = Guard(function(_, elapsed)
            CastTick()
            cast.since = cast.since + ((type(elapsed) == "number") and elapsed or 0)
            if cast.since >= CHECK_EVERY then
                cast.since = 0
                RefreshCast("the cast ended (no stop event came)")
            end
        end)
    end
    local layout = PE.ControllerLayout
    local opts = type(layout) == "table" and layout.opts or nil
    Note("on (slim=" .. PE.Plain(type(opts) == "table" and opts.slim or nil) .. ", Spell panel size "
        .. PE.Plain(type(opts) == "table" and opts.panelSize or nil) .. "%)")
    -- 0.20.0: "Names on the bars" (opts.slimNames): 0 First name, anything else Whole name.
    wholeNames = not (type(opts) == "table" and opts.slimNames == 0)
    Note("names: " .. (wholeNames and "whole" or "first"))
    Place(plan.SlimRects())
    Register()
    running = true
    holder:Show()
    RefreshAll()
    SizeRest() -- 0.30.8: the Status icon size may have changed while the bars were stopped
    RefreshRest()
    MarksCall("Start") -- 0.24.0: the marks whose row is On (SlimMarks.lua)
    TeamCall("Start") -- 0.25.0: the teammate boxes, while their row is On (TeamBoxes.lua)
    Slim.CountCall("Start") -- 0.33.0: the ammo and shard count, while its row is On (SlimCount.lua)
    -- Only now, with our bars showing, do the game's frames go.
    HideGame(false)
    PlaceGuards()
    return true
end

-- The three public functions are set by string key (as in FaceBars.lua): the API check
-- lists widget methods by name, and "Stop" is also an animation's method the addon calls.
Slim["Start"] = function()
    if broken then return false, status end
    if PE:InCombat() then
        if not running then status = TEXT_FIGHT end
        return false, TEXT_FIGHT
    end
    stopping = false
    if running then
        -- Placed again by the layout: only the game's frames and the guards are checked.
        HideGame(true)
        PlaceGuards()
        return true
    end
    local plan = PE.LayoutPlan
    if type(plan) ~= "table" or type(plan.SLIM) ~= "table" or type(plan.SlimRects) ~= "function"
        or type(plan.SlimSize) ~= "function" or type(plan.SlimText) ~= "function" then
        status = TEXT_NO_PLAN
        return false, status
    end
    local ok, started, why = PE:Safe(KEY, StartNow, plan)
    if not ok then
        -- Raised part-way: everything of ours off again, the game's frames as they were.
        pcall(StopNow, "the start failed")
        running = false
        Unregister()
        if holder then pcall(holder.Hide, holder) end
        -- A start that raises counts like any other error: after the third it is not tried
        -- again this session (the layout asks at every placement).
        Failed()
        status = TEXT_ERROR
        return false, status
    end
    if not started then
        status = why
        return false, why
    end
    status = nil
    return true
end

Slim["Stop"] = function()
    if not running and #gameOrder == 0 then
        if status == TEXT_FIGHT then status = nil end
        return
    end
    if PE:InCombat() then
        if not stopping then
            stopping = true
            Note("asked to stop in a fight: the bars stay until it ends")
            PE:RunOutOfCombat("ctrlLayout:slimStop", function()
                if stopping then StopNow("stopped (asked in a fight)") end
            end)
        end
        return
    end
    StopNow("stopped")
    if not broken then status = nil end
end

Slim["Status"] = function()
    return status
end

-- 0.24.0: whether the bars show and follow the game's events now (SlimMarks.lua asks).
Slim["Running"] = function()
    return running
end

-- 0.24.0: a shown bar reads its colour and its health again (our own frames only), so a mark's row
-- turned Off gives the colour and the number back at once. key: a bar's key ("target", "pet",
-- "tot", "player"); also taken as Slim:Redraw(key).
Slim["Redraw"] = function(a, b)
    local key = (a == Slim) and b or a
    local bar = running and type(key) == "string" and bars[key] or nil
    if not (bar and bar.shown) then return end
    UpdateColour(bar)
    UpdateHealth(bar)
end

-- 0.28.0 (row lowTint): the row changed. The target bar reads its health again, so the tint comes or
-- goes at once (our own frames only: also in a fight). Nothing while stopped: the next start reads it.
Slim["LowTint"] = function()
    local bar = bars.target
    if LowRowOn() then Note("low-health tint on") else Note("low-health tint off") end
    if not running or not bar then return end
    if bar.shown then UpdateHealth(bar) else UpdateTint(bar) end
end

-- 0.30.0 (row classColour): the row changed. The shown bars and the teammate boxes read their colour
-- again (our own frames only: also in a fight). Nothing while stopped: the next start reads it.
Slim["ClassColour"] = function()
    if PE.debugOn then Note("class colours " .. (ClassRowOn() and "on" or "off")) end
    if not running then return end
    for _, bar in pairs(bars) do
        if bar.shown then UpdateColour(bar) end
    end
    TeamCall("ClassColour")
end

-- 0.24.0 (combat states): the in-combat swords came or went (SlimMarks.lua); the zzz reads its
-- state again (our own font string only, so this also runs in a fight). Nothing while stopped.
-- 0.30.8 (§2): and its size (the row "Status icon size" calls this once out of a fight).
Slim["Rest"] = function()
    if running then
        SizeRest()
        RefreshRest()
    end
end

-- 0.20.0: the row "Names on the bars" was tapped (mode 0 First name, else Whole name). Every
-- bar that shows reads its name again at once; no reload. Only our own font strings are
-- written, so this also runs in a fight. While stopped the value is read at the next Start.
Slim["SetNames"] = function(_, mode)
    local whole = mode ~= 0
    if whole == wholeNames and running then return end
    wholeNames = whole
    if not running then return end
    Note("names: " .. (wholeNames and "whole" or "first"))
    PE:Safe(KEY, function()
        for _, def in ipairs(BARS) do
            local bar = bars[def.key]
            if bar.shown then UpdateName(bar, true) end
        end
    end)
end

-- 0.25.0 (row b25Party): the game's party frames follow the row, and their guard their size, out of
-- a fight (in a fight it waits for the end; the guard keeps its place till then). Called by
-- TeamBoxes.lua when the row changes and when the group changes. Nothing while stopped.
local PARTY_GAME = GAME[#GAME]
local function PartyNow()
    if not running or stopping then return end
    if GameOn(PARTY_GAME) then
        HideGame(true)
        PlaceGuards()
        return
    end
    local ok, f = pcall(PARTY_GAME.get)
    if ok and type(f) == "table" then ShowOne(f, PARTY_GAME.label) end
    PlaceGuards()
end
Slim["PartyFrames"] = function()
    if not running or stopping then return end
    PE:RunOutOfCombat("ctrlLayout:slimParty", Guard(PartyNow))
end

-- 0.25.0: the party frames' guard follows the teammate boxes at once (a box came or went, or moved in
-- Arrange). Only our own frames are moved or read, so this also runs in a fight; with the row Off the
-- guard hides at once (the game frame's see-through comes back through Slim.PartyFrames).
Slim["PartyGuard"] = function()
    if not running or not built then return end
    local guard = guards[PARTY_GAME.key]
    if GameOn(PARTY_GAME) then
        PlaceGuard(PARTY_GAME)
    elseif guard then
        guardPlaced[PARTY_GAME.key] = nil
        guard:Hide()
        partySaid = nil
    end
end

