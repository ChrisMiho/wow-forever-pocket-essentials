local ADDON_NAME, PE = ...

-- The slim bars' marks (0.24.0, spec docs/superpowers/specs/2026-11-30-0.24.0-batch.md, items 2
-- to 12): what the game's own unit frames showed and our slim bars (SlimBars.lua) lost, drawn on
-- our own bars. Each mark is a part with its own name and its spot on
-- the plan (ControllerLayout.lua, Plan.MARKS and Plan.SlimRects).
--
-- This file is the frame the parts hang on:
--   Marks.Part(def)      registers one part (at load). def:
--                          name       its name, for the log ("combo")
--                          classes    nil (every class) or { ROGUE = true, ... }: the classes
--                                     that can use it; for any other class nothing is made
--                          build(view)  makes its frames, once, the first time it starts
--                          on(view)     shows it and reads the game's state
--                          off(keepGuards)  hides it and gives back what it changed on our bars
--                                     (keepGuards: leave its tap guard up, see Marks.Stop)
--                          events     { event, ... } and unitEvents { [unit] = { event, ... } }:
--                                     held only while the part is on (0.25.0 / 0.28.0: either may
--                                     be a function that answers the list at each start)
--                          prepare(view)  optional (0.28.0): runs at each start before the
--                                     events are held, so they can follow what it decided
--                          onEvent(event, ...)
--                          skip(event, ...)  optional (0.35.0): true for an event it has no use
--                                     for; answered before the error catcher, so it must not raise
--                          placed()     optional: place its tap guard again (Marks.Placed)
--                          guardsDown() optional: take its tap guard down (Marks.GuardsDown)
--                        view is PE.SlimBars.view. Each part has its own listening frame.
--   Marks.Start()        called by SlimBars.lua at the end of a start: every part whose class
--                        fits is built (once) and switched on. (0.29.0: no mark has a switch.)
--   Marks.Stop(keepGuards)  called by SlimBars.lua when the bars stop: every part's events are
--                        dropped and off() runs; keepGuards while the game's frames stay invisible.
--   Marks.Placed()       called by SlimBars.lua each time it placed its tap guards.
--   Marks.GuardsDown()   called by SlimBars.lua when it takes its tap guards down.
--   Marks.Word(unit)     a word for the health number ("Dead", "Ghost", "Unconscious") or nil.
--   Marks.Colour(unit, c)  the colour for the health fill, or c as it came.
--   Marks.SwordsShown()  whether the in-combat swords show now (SlimBars.lua hides the zzz then).
--
-- The rules (spec, "How it is built and tested", 4 to 6):
--   * Only while Slim bars run. With Slim bars off the game's own frames show all of this.
--   * Nothing is made while Slim bars are off: no frame, no event, no game call. A part's frames are
--     built the first time Slim bars run, and its events are registered only while it is on. The class is read only when a part for some classes is to start.
--   * Every handler runs through PE:Wrap, and our own start and stop of a part through PE:Safe;
--     the third error in one part stops that part for the session (the other parts go on).
--     SlimBars.lua calls Start, Stop, Word and Colour through PE:Safe too, so every error lands
--     in the error log.
--   * In a session where Slim bars does not start, each mark says so once at login.
--
-- Debug lines go under "ctrlLayout" (the marks are part of Controller layout), only while the
-- Debug log is on.
--
-- Where the facts come from (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; DOC/ = Blizzard_APIDocumentationGenerated/):
--   * UnitClassBase (DOC/UnitDocumentation.lua:930-946): the class's file name ("ROGUE") and its
--     number; may return nothing, and is hidden while the unit's identity is restricted.
--   * Frame:RegisterEvent, Frame:RegisterUnitEvent (DOC/SimpleFrameAPIDocumentation.lua:1064,
--     any number of units) and Frame:UnregisterAllEvents, on our own frames only.

local type, pairs, ipairs, pcall, tostring, unpack = type, pairs, ipairs, pcall, tostring, unpack
local sort = table.sort

local Marks = {}
PE.SlimMarks = Marks

local KEY = "ctrlLayout"
local ERROR_LIMIT = 3 -- errors in one part before it stops for the session

local parts = {}      -- in the order registered
local said = {}       -- [text] = true: that line is in the debug log this session
local started = false -- between Marks.Start and Marks.Stop: the slim bars run
local SlimOffSaid      -- (below the mark rows) the "Slim bars is off" lines are said
local classRead = false
local class           -- the player's class file name, or false when the game does not tell

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function Note(text)
    if PE.debugOn then PE:Debug(KEY, text) end
end

local function Once(text)
    if said[text] then return end
    said[text] = true
    Note(text)
end

local function View()
    local slim = PE.SlimBars
    return type(slim) == "table" and slim.view or nil
end

-- The player's class, read once a session and only when a part for some classes is to start.
local function Class()
    if classRead then return class end
    classRead = true
    local fn = UnitClassBase
    local ok, file = false, nil
    if type(fn) == "function" then ok, file = pcall(fn, "player") end
    if ok and not IsSecret(file) and type(file) == "string" and file ~= "" then
        class = file
    else
        class = false
        Note("marks: class unknown, no class marks")
    end
    return class
end

-- Whether the part is for this player's class (said once when it is not).
local function Fits(part)
    local classes = part.def.classes
    if type(classes) ~= "table" then return true end
    local cls = Class()
    if not cls then return false end
    if classes[cls] then return true end
    Once(part.def.name .. ": not for a " .. cls .. ", nothing made")
    return false
end

---------------------------------------------------------------------------
-- Errors: the third in one part stops it for the session
---------------------------------------------------------------------------

local function Drop(part)
    local f = part.frame
    if f then pcall(f.UnregisterAllEvents, f) end
end

local function Failed(part)
    part.errors = part.errors + 1
    if part.errors < ERROR_LIMIT or part.dead then return end
    part.dead = true
    part.active = false
    Drop(part)
    if part.built and type(part.def.off) == "function" then PE:Safe(KEY, part.def.off) end
    Note(part.def.name .. ": turned off after " .. part.errors .. " errors")
end

-- fn through PE:Wrap; returns a function that answers true when fn ran to its end.
local function Guarded(part, fn)
    local inner = PE:Wrap(KEY, function(...)
        if type(fn) == "function" then fn(...) end
        return true
    end)
    return function(...)
        if part.dead then return false end
        if inner(...) == true then return true end
        Failed(part)
        return false
    end
end

---------------------------------------------------------------------------
-- A part on and off
---------------------------------------------------------------------------

local function Register(part)
    local f, def = part.frame, part.def
    -- events: a list, or (0.25.0) a function that answers the list for the rows as they are now.
    local events = def.events
    if type(events) == "function" then events = events() end
    for _, event in ipairs(type(events) == "table" and events or {}) do
        local ok, err = pcall(f.RegisterEvent, f, event)
        if not ok then Once(def.name .. ": the event " .. tostring(event) .. " could not be registered: " .. tostring(err)) end
    end
    -- One call per event with all of its units, in a fixed order.
    local unitEvents = def.unitEvents
    if type(unitEvents) == "function" then unitEvents = unitEvents() end
    if type(unitEvents) ~= "table" then unitEvents = {} end
    local units, byEvent, order = {}, {}, {}
    for unit in pairs(unitEvents) do units[#units + 1] = unit end
    sort(units)
    for _, unit in ipairs(units) do
        for _, event in ipairs(unitEvents[unit]) do
            if not byEvent[event] then
                byEvent[event] = {}
                order[#order + 1] = event
            end
            local list = byEvent[event]
            list[#list + 1] = unit
        end
    end
    for _, event in ipairs(order) do
        local ok, err = pcall(f.RegisterUnitEvent, f, event, unpack(byEvent[event]))
        if not ok then Once(def.name .. ": the event " .. tostring(event) .. " could not be registered: " .. tostring(err)) end
    end
end

local function StartPart(part)
    if part.dead or part.active or not started or not Fits(part) then return end
    local view = View()
    if not part.frame then
        part.frame = CreateFrame("Frame")
        part.frame:SetScript("OnEvent", part.onEvent)
    end
    if not part.built then
        if not part.build(view) then return end
        part.built = true
    end
    part.active = true
    if type(part.def.prepare) == "function" then part.prepare(view) end
    Register(part)
    part.on(view)
end

-- keepGuards: the game's frames stay invisible for now (see Marks.Stop).
local function StopPart(part, keepGuards)
    if not part.active then return end
    part.active = false
    Drop(part)
    part.off(keepGuards)
end

-- StartPart or StopPart through PE:Safe: an error in our own bookkeeping (making the frame,
-- registering) goes to the error log and counts as one of the part's errors; the other parts go on.
local function RunPart(fn, part, ...)
    if PE:Safe(KEY, fn, part, ...) ~= true then Failed(part) end
end

---------------------------------------------------------------------------
-- The public functions, set by string key (as in SlimBars.lua: "Start" and "Stop" are also
-- names of the game's own)
---------------------------------------------------------------------------

Marks["Part"] = function(def)
    if type(def) ~= "table" or type(def.name) ~= "string" then return false end
    local part = { def = def, errors = 0 }
    part.build = Guarded(part, def.build)
    part.on = Guarded(part, def.on)
    part.off = Guarded(part, def.off)
    part.placed = Guarded(part, def.placed)
    part.guardsDown = Guarded(part, def.guardsDown)
    part.prepare = Guarded(part, def.prepare)
    local onEvent = def.onEvent
    local guarded = Guarded(part, function(_, event, ...)
        if part.active and type(onEvent) == "function" then onEvent(event, ...) end
    end)
    -- 0.35.0: a part may name events it has no use for (def.skip, a plain check that cannot
    -- raise); those never enter the error catcher.
    local skip = def.skip
    part.onEvent = function(frame, event, ...)
        if type(skip) == "function" and part.active and skip(event, ...) then return end
        return guarded(frame, event, ...)
    end
    parts[#parts + 1] = part
    if started then RunPart(StartPart, part) end
    return true
end

-- 0.28.0: the part of that name stopped and started again (its events follow its state anew), while
-- the bars run. Out of a fight only: the callers hold it until the fight ends.
local function RestartPart(name)
    if not started then return end
    for _, part in ipairs(parts) do
        if part.def.name == name and not part.dead then
            if part.active then RunPart(StopPart, part) end
            RunPart(StartPart, part)
        end
    end
end

Marks["Start"] = function()
    started = true
    for _, part in ipairs(parts) do RunPart(StartPart, part) end
end

-- keepGuards: Slim bars stopped after an error in a fight and the game's frames stay invisible
-- until it ends (SlimBars.lua, StopNow with keepGame); a part's tap guard then stays up, and goes
-- with Marks.GuardsDown.
Marks["Stop"] = function(keepGuards)
    started = false
    for _, part in ipairs(parts) do RunPart(StopPart, part, keepGuards == true) end
end

-- SlimBars.lua placed its tap guards again (out of a fight: a start, a new placement by the layout,
-- the world loaded again): each part that is on and has a guard places its own again.
Marks["Placed"] = function()
    for _, part in ipairs(parts) do
        if part.active and type(part.def.placed) == "function" then part.placed() end
    end
end

-- SlimBars.lua took its tap guards down (the game's frames have their see-through back): each
-- part built with a guard takes its own down, whether it is on or not.
Marks["GuardsDown"] = function()
    for _, part in ipairs(parts) do
        if part.built and type(part.def.guardsDown) == "function" then part.guardsDown() end
    end
end

-- The parts' names (spec items 2 to 12), for the login lines below.
local MARK_NAMES = { "combo", "happy", "aggro", "elite", "pvp", "marks", "cast", "petPower", "totems", "states", "debuffs" }

local SlimComing
-- The "Slim bars is off" lines: only with the layout on and Slim bars not coming (second review of
-- 0.26.0). With the layout off or blocked the marks say nothing.
SlimOffSaid = function()
    return PE:GetModuleState("ctrlLayout") == "on" and not SlimComing()
end

SlimComing = function()
    local slim = PE.SlimBars
    local running = type(slim) == "table" and type(slim["Running"]) == "function" and slim["Running"]() == true
    if running then return true end
    local layout = PE.ControllerLayout
    local opts = type(layout) == "table" and layout.opts or nil
    return type(opts) == "table" and opts.slim == 1 and PE:GetModuleState("ctrlLayout") == "on"
end

if type(PE.OnLogin) == "function" then
    PE:OnLogin(function()
        if not PE.debugOn or started then return end
        if not SlimOffSaid() then return end
        for _, name in ipairs(MARK_NAMES) do
            Once(name .. ": Slim bars is off, the game's own frame shows it")
        end
    end)
end

-- The marks that use them fill them in (marks and states for the word, elite and states for the
-- colour).
local TargetWord, TargetColour -- the target bar's marks, at the end of this file

-- 0.33.1: fromHealth: SlimBars.lua asks for a health event of the target (see marks.Now).
Marks["Word"] = function(unit, fromHealth)
    return TargetWord(unit, fromHealth)
end

Marks["Colour"] = function(unit, c)
    return TargetColour(unit, c)
end

---------------------------------------------------------------------------
-- The pet row (spec items 3, 9 and 10; rule 5): one row above the player bar holds the pet bar
-- (hunters, warlocks), with the happiness face past its inner end for a hunter's pet, and its
-- power strip and attack pulse inside it; or, for a shaman, who has no pet, the four totems.
--
-- Where the facts come from (FX/ = Blizzard_FrameXML/, U/ = Blizzard_UnitFrame/, as above):
--   * Happiness: C_PetInfo.GetPetHappiness (DOC/PetInfoDocumentation.lua:35-45: happiness,
--     damagePercentage, loyaltyRate; may return nothing) and C_PetInfo.GetPetFoodTypes (:26-32, a
--     table of strings), on UNIT_HAPPINESS (DOC/UnitDocumentation.lua:4290) and UNIT_PET (:4451).
--     The faces for 1, 2, 3 and the tooltip's lines are the game's (FX/PetHappiness.lua:1-24,
--     92-122): PET_HAPPINESS1 to 3, PET_DAMAGE_PERCENTAGE, LOSING_LOYALTY or GAINING_LOYALTY,
--     PET_DIET_TEMPLATE with PET_FOOD_DELIMIT, NONE. The game's template
--     (FX/PetHappiness.xml:3-9) is not used: its OnEnter writes GameTooltip through Blizzard's Lua
--     (GameTooltip_SetTitle, GameTooltip_AddNormalLine) from our frame. Ours calls the tooltip's
--     own methods only: SetOwner, SetText, AddLine, Show, Hide.
--   * A hunter's pet is told by the player's class: HasPetUI, which the game's face asks
--     (FX/PetHappiness.lua:58), is not in the generated documentation.
--   * Pet power: UnitPower, UnitPowerMax (DOC/UnitDocumentation.lua:2732, 2801; may be hidden, so
--     they go straight into the widget) and UnitPowerType (:2859), on UNIT_POWER_UPDATE (:4554),
--     UNIT_MAXPOWER (:4409), UNIT_DISPLAYPOWER (:4237). The colours are SlimBars.lua's.
--   * Pet attacking: PET_ATTACK_START and PET_ATTACK_STOP (DOC/PetInfoDocumentation.lua:172,
--     178); the game's pet frame pulses a red texture between them (U/Mainline/PetFrame.lua:120-124,
--     140-159). Ours is an AnimationGroup with one Alpha animation that loops back and forth
--     (DOC/SimpleAnimGroupAPIDocumentation.lua:276 Play, :316 SetLooping, :359 Stop), so no
--     OnUpdate of ours runs.
--   * Totems: GetTotemInfo(slot) (DOC/TotemDocumentation.lua:59-80: haveTotem, name, startTime,
--     duration, icon; hidden while the slot is) on PLAYER_TOTEM_UPDATE
--     (DOC/SpellBookDocumentation.lua:873) and PLAYER_ENTERING_WORLD (DOC/SystemDocumentation.lua:136).
--     The time left: a Cooldown of ours from CooldownFrameTemplate
--     (Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3) given the slot's duration object,
--     GetTotemDuration(slot) (DOC/TotemDocumentation.lua:44-57, a LuaDurationObject), with
--     SetCooldownFromDurationObject (DOC/FrameAPICooldownDocumentation.lua:308), the call the
--     face pictures use and the device allowed in a fight on our frame (FaceBars.lua). The game's
--     own totem button uses SetCooldown with the numbers (U/Mainline/TotemFrame.lua:82-93); that
--     one is documented as protected (:281) and the restriction probe saw it raise in a fight.
--     0.31.0 (§6): it is the second way, out of a fight only and with plain numbers only, when
--     the duration object cannot be used (totems.Time). The game counts the time.
--     Its numbers on: SetHideCountdownNumbers (:461). No totem: Clear (:10).
--   * The tap guard: the game's totem buttons (U/Mainline/TotemFrame.xml:3-55, 37 by 37; a right
--     tap destroys a totem, TotemFrame.lua:61-68) sit in TotemFrame (:56-71), laid out in
--     PlayerBottomManagedFrameContainer (U/Mainline/PlayerFrame.xml:477-483, fixedWidth 160,
--     under the player frame; U/Shared/PlayerFrameTemplates.xml:4-31;
--     Blizzard_ManagedFrameSystem/Shared/ManagedFrameSystem.lua:46-50). With Slim bars they are
--     invisible (the player frame's see-through is 0) but still take a tap. Our guard is a plain
--     frame like the four frames' guards (SlimBars.lua, Build): it takes the tap and does nothing.
---------------------------------------------------------------------------

local format, concat = string.format, table.concat

local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar" -- as SlimBars.lua's bars
local GLOW = { 1, 0.16, 0.16 }       -- the attack pulse's red
local PULSE = { to = 0.75, time = 0.5, edge = 2 }
local FAINT = 0.25                   -- a totem slot with no totem
local NORMAL = { 1, 0.82, 0 }        -- the tooltip's line colour (NORMAL_FONT_COLOR)
local HAPPY = {
    [1] = { atlas = "UI-PetMad", word = "mad" },
    [2] = { atlas = "UI-PetNeutral", word = "neutral" },
    [3] = { atlas = "UI-PetHappiness", word = "happy" },
}

local function PlainNumber(v)
    return not IsSecret(v) and type(v) == "number"
end

-- True for a plain nil (a hidden value is never compared, not even with nil).
local function Nothing(v)
    return not IsSecret(v) and v == nil
end

local function MarksPlan()
    local plan = PE.LayoutPlan
    return type(plan) == "table" and plan.MARKS or nil
end

local function Bars()
    return PE.SlimBars
end

-- The 0.25.0 numbers (Plan.B25), or nil before the plan is there.
local function B25()
    local plan = PE.LayoutPlan
    return type(plan) == "table" and plan.B25 or nil
end

-- The slim bars' sizes and text sizes now (Plan.SlimSize, Plan.SlimText: 0.24.0's, or the 0.25.0
-- ones while Text at 16 is On as at the login); the plain Plan.SLIM before they exist.
local function SlimSize()
    local plan = PE.LayoutPlan
    if type(plan) ~= "table" then return nil end
    return type(plan.SlimSize) == "function" and plan.SlimSize() or plan.SLIM
end
local function SlimText()
    local plan = PE.LayoutPlan
    return type(plan) == "table" and type(plan.SlimText) == "function" and plan.SlimText()
        or { bar = 12, small = 11, cast = 10, rest = 14, count = 10 }
end

-- One of the game's functions: true and its answers, or false (missing, or it raised).
local function Game(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

---------------------------------------------------------------------------
-- Pet happiness (pet happiness): a hunter's pet
---------------------------------------------------------------------------

local happy = { face = nil, tex = nil, level = nil, damage = nil, rate = nil, word = nil, tip = false }

-- The text for a level, read only when the tooltip is asked for.
local function HappyTitle(level)
    local text
    if level == 1 then text = PET_HAPPINESS1 elseif level == 2 then text = PET_HAPPINESS2 else text = PET_HAPPINESS3 end
    if type(text) ~= "string" then text = NONE end
    return type(text) == "string" and text or ""
end

local function HideHappyTip()
    if not happy.tip then return end
    happy.tip = false
    local tip = GameTooltip
    if type(tip) == "table" and type(tip.Hide) == "function" then tip:Hide() end
end

local function ShowHappyTip(face)
    local tip = GameTooltip
    if not happy.level or type(tip) ~= "table" or type(tip.SetOwner) ~= "function" then return end
    tip:SetOwner(face, "ANCHOR_RIGHT")
    tip:SetText(HappyTitle(happy.level), 1, 1, 1)
    local function line(text)
        if type(text) == "string" then tip:AddLine(text, NORMAL[1], NORMAL[2], NORMAL[3], true) end
    end
    if happy.damage and type(PET_DAMAGE_PERCENTAGE) == "string" then
        local ok, text = pcall(format, PET_DAMAGE_PERCENTAGE, happy.damage)
        if ok then line(text) end
    end
    if happy.rate and happy.rate < 0 then line(LOSING_LOYALTY) elseif happy.rate and happy.rate > 0 then line(GAINING_LOYALTY) end
    local foods = {}
    if type(C_PetInfo) == "table" then
        local ok, list = Game(C_PetInfo.GetPetFoodTypes)
        if ok and not IsSecret(list) and type(list) == "table" then
            for _, food in ipairs(list) do
                if not IsSecret(food) and type(food) == "string" then foods[#foods + 1] = food end
            end
        end
    end
    local diet = (#foods > 0) and concat(foods, type(PET_FOOD_DELIMIT) == "string" and PET_FOOD_DELIMIT or ", ")
        or (type(NONE) == "string" and NONE or "")
    if type(PET_DIET_TEMPLATE) == "string" then
        local ok, text = pcall(format, PET_DIET_TEMPLATE, diet)
        if ok then line(text) end
    end
    tip:Show()
    happy.tip = true
end

-- The face follows the game's answer: shown for a plain 1, 2 or 3, hidden otherwise. It is a child
-- of the pet bar, so it shows only while the pet bar does.
local function ReadHappiness()
    local level, damage, rate
    if type(C_PetInfo) == "table" then
        local ok, a, b, c = Game(C_PetInfo.GetPetHappiness)
        if ok then level, damage, rate = a, b, c end
    end
    local data = PlainNumber(level) and HAPPY[level] or nil
    happy.level = data and level or nil
    happy.damage = PlainNumber(damage) and damage or nil
    happy.rate = PlainNumber(rate) and rate or nil
    if data then
        happy.tex:SetAtlas(data.atlas)
        happy.face:Show()
    else
        HideHappyTip()
        happy.face:Hide()
    end
    local word = data and data.word or "none"
    if happy.word ~= word then
        happy.word = word
        Note("happiness: " .. word)
    end
end

Marks["Part"]({
    name = "happy",
    classes = { HUNTER = true },
    build = function(view)
        local M, pet = MarksPlan(), view.bars.pet
        local face = CreateFrame("Frame", nil, pet.frame)
        face:SetSize(M.happy.w, M.happy.h)
        face:SetPoint("LEFT", pet.frame, "RIGHT", M.gap, 0)
        face:EnableMouse(true) -- for its tooltip
        local tex = face:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints(face)
        face:SetScript("OnEnter", PE:Wrap(KEY, ShowHappyTip))
        face:SetScript("OnLeave", PE:Wrap(KEY, HideHappyTip))
        face:Hide()
        happy.face, happy.tex = face, tex
        view.marks.happy = face
    end,
    on = function()
        happy.word = nil
        ReadHappiness()
    end,
    off = function()
        HideHappyTip()
        happy.face:Hide()
    end,
    unitEvents = { pet = { "UNIT_HAPPINESS" }, player = { "UNIT_PET" } },
    onEvent = function()
        ReadHappiness()
    end,
})

---------------------------------------------------------------------------
-- Pet power and the attack pulse (pet power): a hunter's or a warlock's pet
---------------------------------------------------------------------------

local power = { strip = nil, glowFrame = nil, glow = nil, pulse = nil, colour = nil, token = nil, attacking = false }

-- colour: read the power's kind too (at the start, a new pet, a new kind).
local function ReadPetPower(colour)
    local strip = power.strip
    if colour then
        local ok, _, token = Game(UnitPowerType, "pet")
        local POWER = Bars()["POWER"]
        local plainToken = ok and not IsSecret(token) and type(token) == "string"
        local c = (plainToken and POWER[token]) or POWER.MANA
        if power.colour ~= c then
            power.colour = c
            strip:SetStatusBarColor(c[1], c[2], c[3])
        end
        if plainToken and power.token ~= token then
            power.token = token
            Note("pet power: " .. token)
        end
    end
    local okMax, most = Game(UnitPowerMax, "pet")
    local okNow, now = Game(UnitPower, "pet")
    if not (okMax and okNow) or Nothing(most) or Nothing(now) then return end
    -- Straight into the widget, as the game gave them (they may be hidden values).
    local okRange = pcall(strip.SetMinMaxValues, strip, 0, most)
    local okValue = pcall(strip.SetValue, strip, now)
    if not (okRange and okValue) then Once("pet power: the strip could not be shown") end
end

local function BeginPulse()
    if power.attacking then return end
    power.attacking = true
    power.pulse:Play()
    Note("pet attack: start")
end

local function EndPulse()
    power.pulse:Stop()
    power.glow:SetAlpha(0)
    if not power.attacking then return end
    power.attacking = false
    Note("pet attack: stop")
end

Marks["Part"]({
    name = "petPower",
    classes = { HUNTER = true, WARLOCK = true },
    build = function(view)
        local M, pet = MarksPlan(), view.bars.pet
        local frame = pet.frame
        local level = pet.health:GetFrameLevel()
        -- The levels over the health fill: the aggro edge (the aggro edge) at + 1, this pulse at + 2
        -- (it bounces in alpha, so the threat colour shows through in its low phase), the strip at
        -- + 3, over both.
        -- The strip: inside the pet bar's bottom, above its 1-unit line.
        local strip = CreateFrame("StatusBar", nil, frame)
        strip:SetFrameLevel(level + 3)
        strip:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
        strip:SetSize(frame:GetWidth() - 2, M.petPower.h)
        strip:SetStatusBarTexture(BAR_TEXTURE)
        local c = Bars()["POWER"].MANA
        strip:SetStatusBarColor(c[1], c[2], c[3])
        strip:SetMinMaxValues(0, 1)
        strip:SetValue(0)
        strip:Hide()
        -- The pulse: a red edge 2 units wide just inside the bar's 1-unit line (four textures,
        -- nothing over the inside of the bar, where the name and the health are); its frame is
        -- see-through 0 unless the animation plays.
        local glowFrame = CreateFrame("Frame", nil, frame)
        glowFrame:SetFrameLevel(level + 2)
        glowFrame:SetAllPoints(frame)
        local E, inset = PULSE.edge, 1
        for _, side in ipairs({
            { "TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, nil, E },
            { "BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, nil, E },
            { "TOPLEFT", inset, -inset - E, "BOTTOMLEFT", inset, inset + E, E, nil },
            { "TOPRIGHT", -inset, -inset - E, "BOTTOMRIGHT", -inset, inset + E, E, nil },
        }) do
            local t = glowFrame:CreateTexture(nil, "OVERLAY")
            t:SetPoint(side[1], frame, side[1], side[2], side[3])
            t:SetPoint(side[4], frame, side[4], side[5], side[6])
            if side[7] then t:SetWidth(side[7]) else t:SetHeight(side[8]) end
            t:SetColorTexture(GLOW[1], GLOW[2], GLOW[3], 1)
        end
        local glow = glowFrame
        glow:SetAlpha(0)
        local pulse = glow:CreateAnimationGroup()
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(0)
        fade:SetToAlpha(PULSE.to)
        fade:SetDuration(PULSE.time)
        pulse:SetLooping("BOUNCE")
        glowFrame:Hide()
        power.strip, power.glowFrame, power.glow, power.pulse, power.colour = strip, glowFrame, glow, pulse, c
        view.marks.petPower, view.marks.pulse = strip, pulse
    end,
    on = function()
        power.token = nil
        power.strip:Show()
        power.glowFrame:Show()
        EndPulse()
        ReadPetPower(true)
    end,
    off = function()
        EndPulse()
        power.strip:Hide()
        power.glowFrame:Hide()
    end,
    events = { "PET_ATTACK_START", "PET_ATTACK_STOP" },
    unitEvents = { pet = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }, player = { "UNIT_PET" } },
    onEvent = function(event)
        if event == "PET_ATTACK_START" then
            BeginPulse()
        elseif event == "PET_ATTACK_STOP" then
            EndPulse()
        elseif event == "UNIT_PET" then
            EndPulse()
            ReadPetPower(true)
        else
            ReadPetPower(event == "UNIT_DISPLAYPOWER")
        end
    end,
})

---------------------------------------------------------------------------
-- Totems and the tap guard over the game's totem buttons (totems): a shaman
---------------------------------------------------------------------------

local totems = { row = nil, slots = {}, guard = nil, on = false, up = nil, placed = false, guardSaid = false, petBar = nil }

-- The four slots show while the pet bar is hidden (a shown pet bar wins the row).
local function TotemRowShown()
    if not totems.on then return end
    local pet = totems.petBar
    if pet and pet.shown == true then totems.row:Hide() else totems.row:Show() end
end

local function EmptySlot(slot)
    slot.frame:SetAlpha(FAINT)
    slot.icon:SetTexture(nil)
    if slot.cd then pcall(slot.cd.Clear, slot.cd) end
end

-- A failed or missing GetTotemInfo, told apart from a hidden answer: its error once a session,
-- cut (marked only once it is written).
local TOTEM_ERROR_LEN = 120
local totemFailSaid = false
local function TotemsFailed(err)
    if totemFailSaid or not PE.debugOn then return end
    totemFailSaid = true
    local text = err == nil and "the call is missing" or tostring(err)
    if #text > TOTEM_ERROR_LEN then text = text:sub(1, TOTEM_ERROR_LEN) .. "..." end
    Note("totems: the totems could not be read: " .. text)
end

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, 6): a totem's time on its Cooldown. First the
-- game's duration object (it may be a hidden value; only a plain nil is not passed), as
-- FaceBars.lua does. When that cannot be used, the start time and length GetTotemInfo gave, as
-- the game's own totem button does (U/Mainline/TotemFrame.lua:82-93), only when both are plain
-- numbers and out of a fight (in a fight that call raises); in a fight the time stays unset and
-- the slots are read again once the fight is over. Every call in pcall. The note says which step
-- failed, what was done, and the error's text; once a session per kind (totems.timeSaid).
-- (Hung on the totems table: this file has no room for another local at the top.)
totems.timeSaid = {}
function totems.Time(cd, i, start, length)
    local step, err
    local okDur, object = Game(GetTotemDuration, i)
    if not okDur then
        if type(GetTotemDuration) == "function" then
            step, err = "the duration call raised", object
        else
            step = "the duration call is missing"
        end
    elseif Nothing(object) then
        step = "the duration call returned nothing"
    else
        local okSet, why = pcall(cd.SetCooldownFromDurationObject, cd, object)
        if okSet then return end
        step, err = "the cooldown call raised", why
    end
    local set, did, err2 = false, nil, nil
    if not (PlainNumber(start) and PlainNumber(length)) then
        did = "left unset, the start time and length are hidden"
    elseif length <= 0 then
        did = "left unset, the totem has no length"
    elseif PE:InCombat() then
        did = "left unset in a fight"
        PE:RunOutOfCombat("ctrlLayout:totemTime", totems.Again)
    else
        set, err2 = pcall(cd.SetCooldown, cd, start, length)
        did = set and "set from the start time and length" or "the start time and length were refused too"
    end
    if not set then pcall(cd.Clear, cd) end
    local kind = step .. "; " .. did
    if totems.timeSaid[kind] or not PE.debugOn then return end
    totems.timeSaid[kind] = true
    -- What was done comes first: the log cuts a long line, and an error's text can be long.
    local text = "totems: a totem's time: " .. step .. "; " .. did
    if err ~= nil then
        err = tostring(err)
        if #err > TOTEM_ERROR_LEN then err = err:sub(1, TOTEM_ERROR_LEN) .. "..." end
        text = text .. "; the error: " .. err
    end
    Note(text)
    -- The second way's own error on a line of its own (one line would be cut before it).
    if not set and err2 ~= nil then
        err2 = tostring(err2)
        if #err2 > TOTEM_ERROR_LEN then err2 = err2:sub(1, TOTEM_ERROR_LEN) .. "..." end
        Note("totems: a totem's time: the start time and length were refused: " .. err2)
    end
end

local function ReadTotems()
    local up, hidden, failed, err = 0, false, false, nil
    for i, slot in ipairs(totems.slots) do
        local ok, have, _, start, length, icon = Game(GetTotemInfo, i)
        if not ok then
            -- Game answers a plain false for a missing call, and pcall's false and the error for
            -- a raise. The slot is left as it was.
            failed = true
            if err == nil and type(GetTotemInfo) == "function" then err = have end
        elseif IsSecret(have) then
            hidden = true -- the slot is left as it was
        elseif have == true then
            up = up + 1
            slot.frame:SetAlpha(1)
            pcall(slot.icon.SetTexture, slot.icon, icon)
            if slot.cd then totems.Time(slot.cd, i, start, length) end
        else
            EmptySlot(slot)
        end
    end
    if failed then TotemsFailed(err) end
    if hidden then
        Once("totems: hidden by the game")
    elseif failed then
        return -- the count is not known
    elseif totems.up ~= up then
        totems.up = up
        Note("totems: " .. up .. " up")
    end
end

-- The read after a fight that left a totem's time unset (totems.Time).
function totems.Again()
    if totems.on then ReadTotems() end
end

-- Out of a fight only (the game may hide a frame's place in a fight; in a fight the guard keeps
-- its place). The rectangle: from the container's top left, MARKS.totemGuard (its fixed width and
-- room for four buttons and their time line below them), joined with TotemFrame's own rectangle
-- when that can be read.
local function PlaceTotemGuard()
    if PE:InCombat() then
        -- Never placed yet (the row turned On in a fight): placed when the fight ends.
        if not totems.placed then
            PE:RunOutOfCombat("ctrlLayout:totemGuard", function()
                if totems.on then PlaceTotemGuard() end
            end)
        end
        return
    end
    local rectOf = Bars()["RectOf"]
    local G = MarksPlan().totemGuard
    local L, B, R, T
    local function add(l, b, r, t)
        if not L then
            L, B, R, T = l, b, r, t
            return
        end
        if l < L then L = l end
        if b < B then B = b end
        if r > R then R = r end
        if t > T then T = t end
    end
    local l, b, w, h = rectOf(PlayerBottomManagedFrameContainer)
    if l then
        local k = w / G.w -- the container's own units to UIParent's
        add(l, b + h - G.h * k, l + G.w * k, b + h)
    end
    l, b, w, h = rectOf(TotemFrame)
    if l then add(l, b, l + w, b + h) end
    local guard = totems.guard
    if not L then
        totems.placed = false
        guard:Hide()
        Once("totems: no tap guard: the place of the game's totem buttons cannot be read")
        return
    end
    guard:ClearAllPoints()
    guard:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", L, B)
    guard:SetSize(R - L, T - B)
    totems.placed = true
    if totems.on then guard:Show() end
    if not totems.guardSaid then
        totems.guardSaid = true
        Note(format("totems: guard placed: BOTTOMLEFT x %.1f y %.1f, %.1f by %.1f", L, B, R - L, T - B))
    end
end

Marks["Part"]({
    name = "totems",
    classes = { SHAMAN = true },
    build = function(view)
        local M, pet = MarksPlan(), view.bars.pet
        local T = PE.LayoutPlan.TotemSpec()
        local holder = pet.frame:GetParent()
        local row = CreateFrame("Frame", nil, holder)
        row:SetFrameLevel(holder:GetFrameLevel() + 2) -- with the bars, above the tap guards
        row:SetPoint("BOTTOMLEFT", pet.frame, "BOTTOMLEFT", 0, 0)
        row:SetSize(T.n * T.size + (T.n - 1) * T.gap, T.size)
        row:Hide()
        local slots = {}
        for i = 1, T.n do
            local f = CreateFrame("Frame", nil, row)
            f:SetSize(T.size, T.size)
            f:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", (i - 1) * (T.size + T.gap), 0)
            local ground = f:CreateTexture(nil, "BACKGROUND")
            ground:SetAllPoints(f)
            ground:SetColorTexture(0, 0, 0, 0.6)
            local icon = f:CreateTexture(nil, "ARTWORK")
            icon:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
            icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
            local ok, cd = pcall(CreateFrame, "Cooldown", nil, f, "CooldownFrameTemplate")
            if not ok or type(cd) ~= "table" then ok, cd = pcall(CreateFrame, "Cooldown", nil, f) end
            if not ok or type(cd) ~= "table" or type(cd.SetCooldownFromDurationObject) ~= "function" then
                cd = nil
                Once("totems: no Cooldown frame on this client, the time left is not shown")
            else
                pcall(cd.SetHideCountdownNumbers, cd, false)
            end
            local slot = { frame = f, icon = icon, cd = cd }
            EmptySlot(slot)
            slots[i] = slot
        end
        local guard = CreateFrame("Frame", nil, holder)
        guard:SetFrameStrata("MEDIUM")
        guard:SetFrameLevel(holder:GetFrameLevel() + 1)
        guard:EnableMouse(true) -- takes a tap and does nothing with it
        guard:Hide()
        -- The pet bar is ours: the row follows it at once when it shows or hides.
        pet.frame:HookScript("OnShow", PE:Wrap(KEY, TotemRowShown))
        pet.frame:HookScript("OnHide", PE:Wrap(KEY, TotemRowShown))
        totems.row, totems.slots, totems.guard, totems.petBar = row, slots, guard, pet
        local list = {}
        for i, slot in ipairs(slots) do list[i] = slot.frame end
        view.marks.totems, view.marks.totemGuard = list, guard
    end,
    on = function()
        totems.on, totems.up = true, nil
        ReadTotems()
        PlaceTotemGuard()
        if totems.placed then totems.guard:Show() end
        TotemRowShown()
    end,
    off = function(keepGuards)
        totems.on = false
        totems.row:Hide()
        -- After an error in a fight the game's frames stay invisible until it ends, and so do its
        -- totem buttons: the guard stays up with the four frames' guards (Marks.GuardsDown).
        if not (keepGuards and totems.placed) then totems.guard:Hide() end
    end,
    placed = function()
        PlaceTotemGuard()
    end,
    guardsDown = function()
        if not totems.on then totems.guard:Hide() end
    end,
    events = { "PLAYER_TOTEM_UPDATE", "PLAYER_ENTERING_WORLD" },
    onEvent = function()
        ReadTotems()
        PlaceTotemGuard()
        TotemRowShown()
    end,
})

---------------------------------------------------------------------------
-- The target bar's marks (spec items 2, 5 and 7): the combo points past its inner end, the edge
-- for the target's kind inside it, its level's colour, a neutral monster's yellow, and past its
-- outer end the raid marker and the quest-boss mark; "Dead" in place of its health number.
--
-- Where the facts come from (U/ = Blizzard_UnitFrame/, as above; camelot loads the Mainline files
-- of U/, Blizzard_UnitFrame.toc:52, 63-64, 140-141):
--   * Combo points: GetComboPoints("player", "target") (DOC/UnitDocumentation.lua:91-106, hidden
--     while power is restricted; the points are kept on the target), straight into our StatusBar,
--     as the game's camelot combo frames read them (U/Camelot/ComboFrame.lua:101,
--     U/Camelot/TargetBoundComboPointBar.lua:22-24). The events are theirs: PLAYER_TARGET_CHANGED
--     (:3976), PLAYER_ENTERING_WORLD (DOC/SystemDocumentation.lua:136), and for "player"
--     UNIT_POWER_FREQUENT (:4532), UNIT_POWER_UPDATE (:4554), UNIT_POWER_POINT_CHARGE (:4543) and
--     UNIT_MAXPOWER (:4409) (ComboFrame.lua:26-31); COMBO_TARGET_CHANGED (:3571), sent when the
--     points move to a new target with the same count (TargetBoundComboPointBar.lua:6-8). Both
--     power events carry the power's name second (powerType, :4537 and :4559; "COMBO_POINTS" as
--     U/Camelot/DruidComboPointBar.xml:6): 0.26.0 reads only on that one. FREQUENT stays: it
--     comes with every change, UPDATE is the slower one, and the game's frame holds both. The red
--     is the game's points' (uf-roguecp-icon-red, U/Mainline/RogueComboPoint.xml:29).
--   * Cat form is told by the power's kind: a druid whose UnitPowerType("player") (:2859) is
--     ENERGY, read again on UNIT_DISPLAYPOWER (:4237). GetShapeshiftFormID is not in the generated
--     documentation.
--   * The kind: UnitClassification (:966, "elite", "rare", "rareelite", "worldboss", ...) and
--     UnitIsBossMob (:1824), on UNIT_CLASSIFICATION_CHANGED (:4161). The game picks gold for an
--     elite, silver for a rare or rare elite, gold with wings for a boss
--     (U/Camelot/TargetFrameUtils.lua:1-19). The wings need room outside the bar that the plan does
--     not have: a thicker edge stands for them (Plan.MARKS.edge).
--   * The level's colour: for a target the player can attack (UnitCanAttack, as SlimBars.lua),
--     C_PlayerInfo.GetContentDifficultyCreatureForPlayer (DOC/PlayerInfoDocumentation.lua:64-77,
--     Enum.RelativeContentDifficulty, DOC/QuestConstantsDocumentation.lua:130-142) mapped to a name
--     as Blizzard_FrameXMLUtil/Mainline/DifficultyUtil.lua:1-15 does, and that name read from the
--     game's table QuestDifficultyColors (Blizzard_FrameXMLBase/Constants.lua:195-203). Otherwise
--     gold, (1, 0.82, 0) (U/Mainline/TargetFrame.lua:297-307). Also on UNIT_LEVEL (:4353) and
--     UNIT_FACTION (:4259), as the game's frame (TargetFrame.lua:100-106), and on PLAYER_LEVEL_UP
--     (:3832): the difficulty is the target's level against the player's.
--   * Neutral: UnitReaction("target", "player") (:2983) 4 is neutral; the game colours the
--     target's name panel with UnitSelectionColor (:3034), grey when tapped (TargetFrame.lua:328-339).
--   * The raid marker: GetRaidTargetIndex (DOC/RaidMarkersDocumentation.lua:55-68, always a hidden
--     value; nothing when the target has none) straight into SetSpriteSheetCell(index, 4, 4)
--     (DOC/SimpleTextureBaseAPIDocumentation.lua:565-578, takes a hidden cell) on the game's
--     UI-RaidTargetingIcons, as U/Mainline/TargetFrame.lua:681-695 and TargetFrame.xml:282;
--     on RAID_TARGET_UPDATE (DOC/EncounterInfoDocumentation.lua:84-86).
--   * The quest boss: UnitIsQuestBoss (:2319) and the game's art (TargetFrame.xml:293,
--     TargetFrame.lua:430-434).
--   * "Dead": UnitIsDeadOrGhost (:1931). SlimBars.lua asks Marks.Word at each health update; the
--     part hears UNIT_HEALTH (:4320) for "target" too, only to write its line when "dead" changes.
---------------------------------------------------------------------------

local COMBO_RED = { 0.93, 0.16, 0.12 }
local KIND = { gold = { 0.89, 0.73, 0.23 }, silver = { 0.79, 0.80, 0.82 } }
local LEVEL_GOLD = { 1, 0.82, 0 }          -- a target the player cannot attack
local LEVEL_FONT = { 1, 1, 1 }             -- the level's own colour (GameFontHighlight)
-- DifficultyUtil.lua:1-15: Enum.RelativeContentDifficulty to the name in QuestDifficultyColors;
-- any other answer is "difficult".
local DIFFICULTY = { [0] = "trivial", [1] = "standard", [2] = "difficult", [3] = "verydifficult", [4] = "impossible" }
local DIFFICULTY_ELSE = "difficult"
-- Constants.lua:196-200, for when the game's table cannot be read.
local DIFFICULTY_RGB = {
    impossible = { 1.00, 0.10, 0.10 }, verydifficult = { 1.00, 0.50, 0.25 }, difficult = { 1.00, 0.82, 0.00 },
    standard = { 0.25, 0.75, 0.25 }, trivial = { 0.50, 0.50, 0.50 },
}
local NEUTRAL = 4                          -- UnitReaction's answer for a neutral unit
local RAID_ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local RAID_GRID = 4                        -- the sheet's rows and columns (TargetFrame.lua:690-691)
local QUEST_BOSS_ATLAS = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Quest"
local DEAD_WORD = "Dead"

local function TargetBar()
    local view = View()
    return view and view.bars and view.bars.target or nil
end

-- A plain true from one of the game's unit questions (a hidden answer counts as no).
local function PlainTrue(fn, ...)
    local ok, answer = Game(fn, ...)
    return ok and not IsSecret(answer) and answer == true
end

local function TargetThere()
    return PlainTrue(UnitExists, "target")
end

local function Redraw()
    local slim = Bars()
    if type(slim) == "table" and type(slim["Redraw"]) == "function" then slim["Redraw"]("target") end
end

-- The four sides of an edge E units wide just inside a bar's 1-unit line.
local function PlaceEdge(sides, frame, E)
    local inset = 1
    for i, s in ipairs({
        { "TOPLEFT", inset, -inset, "TOPRIGHT", -inset, -inset, nil, E },
        { "BOTTOMLEFT", inset, inset, "BOTTOMRIGHT", -inset, inset, nil, E },
        { "TOPLEFT", inset, -inset - E, "BOTTOMLEFT", inset, inset + E, E, nil },
        { "TOPRIGHT", -inset, -inset - E, "BOTTOMRIGHT", -inset, inset + E, E, nil },
    }) do
        local t = sides[i]
        t:ClearAllPoints()
        t:SetPoint(s[1], frame, s[1], s[2], s[3])
        t:SetPoint(s[4], frame, s[4], s[5], s[6])
        if s[7] then t:SetWidth(s[7]) else t:SetHeight(s[8]) end
    end
end

---------------------------------------------------------------------------
-- Combo points (combo points): a rogue, or a druid in cat form
---------------------------------------------------------------------------

-- 0.33.0 (spec 2026-12-29-0.33.0-count-and-combo-max.md, §2): at five points the gems turn gold.
-- `gold` is that colour; `golds` each gem's second fill, on top of the red one.
local combo = { frame = nil, bar = nil, on = false, form = nil, said = nil, gems = nil, glows = nil, zero = false,
    golds = nil, gold = { 1.00, 0.82, 0.20 } }
-- Marks at 16: a gem not lit (the dark socket), the circle picture all the gems are drawn from.
local COMBO_SOCKET = { 0.11, 0.06, 0.05 }
local COMBO_GLOW_ALPHA = 0.5
local CIRCLE_TEXTURE = "Interface\\AddOns\\PocketEssentials\\Icons\\circle"
-- Marks at 16 hides the gems at a plain 0 points; the 0.24.0 bar shows always while the form fits.
local function ComboShown()
    if not combo.form then return false end
    if combo.gems then return not combo.zero end
    return true
end

-- "rogue", "cat form" or nil (a druid in another form).
local function ReadForm()
    if Class() == "ROGUE" then
        combo.form = "rogue"
        return
    end
    local ok, _, token = Game(UnitPowerType, "player")
    combo.form = (ok and not IsSecret(token) and token == "ENERGY") and "cat form" or nil
end

-- The points show while the target bar does (they are its child) and the form fits.
local function ComboState()
    if not combo.on then return end
    if ComboShown() then combo.frame:Show() else combo.frame:Hide() end
    local target = TargetBar()
    local state
    if not (target and target.shown == true) then
        state = "hidden (no target)"
    elseif not combo.form then
        state = "hidden (not in cat form)"
    else
        state = "shown for " .. combo.form
    end
    if combo.said ~= state then
        combo.said = state
        Note("combo: " .. state)
    end
end

-- Marks at 16: the count as the game gave it (it may be hidden) straight into each gem's own
-- StatusBar (gem i runs from i - 1 to i, the glow from 4 to 5), so nothing compares it. Only a
-- plain 0 hides the row; a hidden count leaves it shown. 0.33.0: each gem's gold fill (from 4 to
-- 5, as the glow) gets the same count, so at five the game draws every gem gold.
local function ReadGems()
    local ok, n = Game(GetComboPoints, "player", "target")
    if not ok or Nothing(n) then return end
    local all = true
    for _, bar in ipairs(combo.gems) do
        if not pcall(bar.SetValue, bar, n) then all = false end
    end
    for _, bar in ipairs(combo.glows) do
        if not pcall(bar.SetValue, bar, n) then all = false end
    end
    for _, bar in ipairs(combo.golds) do
        if not pcall(bar.SetValue, bar, n) then all = false end
    end
    if not all then Once("combo: the points could not be shown") end
    combo.zero = (not IsSecret(n)) and type(n) == "number" and n <= 0
    if combo.on and combo.form then
        if ComboShown() then combo.frame:Show() else combo.frame:Hide() end
    end
end

local function ReadCombo()
    if combo.gems then return ReadGems() end
    local ok, n = Game(GetComboPoints, "player", "target")
    if not ok or Nothing(n) then return end
    if not pcall(combo.bar.SetValue, combo.bar, n) then Once("combo: the points could not be shown") end
end

-- The power's name the game gives with a change of the combo points (listed as not an
-- event in tests/api/extract.lua).
local COMBO_POWER = "COMBO_POINTS"

Marks["Part"]({
    name = "combo",
    classes = { ROGUE = true, DRUID = true },
    build = function(view)
        local target = view.bars.target
        -- Plan.SlimRects, "combo gems": five circles in the strip above the target bar, from
        -- its inner end; a glow circle behind each, full at 5 points. One StatusBar per circle, not the one wide bar.
        -- 0.33.0: and a gold fill on each gem, full at 5 points.
        local G = B25().combo
        local gw = (G.n - 1) * G.step + G.size
        local frame = CreateFrame("Frame", nil, target.frame)
        frame:SetSize(gw, G.size)
        frame:SetPoint("BOTTOMLEFT", target.frame, "TOPLEFT", 0, G.gap)
        frame:Hide()
        -- Three layers: the glow bars, over them each gem's socket (a dark circle) with its fill
        -- bar on top. Each bar takes the count as it came (a hidden one too).
        local function circleBar(parent, size, from, to, colour, alpha)
            local bar = CreateFrame("StatusBar", nil, parent)
            bar:SetSize(size, size)
            bar:SetStatusBarTexture(CIRCLE_TEXTURE)
            bar:SetStatusBarColor(colour[1], colour[2], colour[3], alpha)
            bar:SetMinMaxValues(from, to)
            bar:SetValue(0)
            return bar
        end
        local glows, gems, golds = {}, {}, {}
        for i = 1, G.n do
            local x = (i - 1) * G.step + G.size / 2
            -- 0.33.0: the glow is gold, as the gems are at five.
            local glow = circleBar(frame, G.glow, G.n - 1, G.n, combo.gold, COMBO_GLOW_ALPHA)
            glow:SetPoint("CENTER", frame, "BOTTOMLEFT", x, G.size / 2)
            glows[i] = glow
        end
        for i = 1, G.n do
            local socket = CreateFrame("Frame", nil, frame)
            socket:SetSize(G.size, G.size)
            socket:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", (i - 1) * G.step, 0)
            socket:SetFrameLevel(frame:GetFrameLevel() + 2)
            local ground = socket:CreateTexture(nil, "BACKGROUND")
            ground:SetAllPoints(socket)
            ground:SetTexture(CIRCLE_TEXTURE)
            ground:SetVertexColor(COMBO_SOCKET[1], COMBO_SOCKET[2], COMBO_SOCKET[3], 1)
            local gem = circleBar(socket, G.size, i - 1, i, COMBO_RED, 1)
            gem:SetPoint("CENTER", socket, "CENTER", 0, 0)
            gems[i] = gem
            -- 0.33.0: a second fill of gold over the red one, empty under five points and full
            -- at five (the range 4 to 5, like the glow's).
            local gold = circleBar(socket, G.size, G.n - 1, G.n, combo.gold, 1)
            gold:SetPoint("CENTER", socket, "CENTER", 0, 0)
            gold:SetFrameLevel(gem:GetFrameLevel() + 1)
            golds[i] = gold
        end
        target.frame:HookScript("OnShow", PE:Wrap(KEY, ComboState))
        target.frame:HookScript("OnHide", PE:Wrap(KEY, ComboState))
        combo.frame, combo.gems, combo.glows, combo.golds = frame, gems, glows, golds
        view.marks.combo = frame
    end,
    on = function()
        combo.on, combo.said = true, nil
        ReadForm()
        ReadCombo()
        ComboState()
    end,
    off = function()
        combo.on = false
        combo.frame:Hide()
    end,
    events = { "PLAYER_TARGET_CHANGED", "COMBO_TARGET_CHANGED", "PLAYER_ENTERING_WORLD" },
    unitEvents = { player = { "UNIT_POWER_FREQUENT", "UNIT_POWER_UPDATE", "UNIT_POWER_POINT_CHARGE", "UNIT_MAXPOWER",
        "UNIT_DISPLAYPOWER" } },
    -- 0.26.0: a power event names the power that changed; energy, rage or mana changes are
    -- skipped. One with no readable name (missing or hidden) reads the points to be safe.
    -- 0.35.0: the skip is answered before the error catcher.
    skip = function(event, _, powerType)
        return (event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT") and type(powerType) == "string"
            and not IsSecret(powerType) and powerType ~= COMBO_POWER
    end,
    onEvent = function(event, _, powerType)
        if event == "UNIT_DISPLAYPOWER" or event == "PLAYER_ENTERING_WORLD" then ReadForm() end
        ReadCombo()
        if event == "UNIT_DISPLAYPOWER" or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_TARGET_CHANGED" then
            ComboState()
        end
    end,
})

---------------------------------------------------------------------------
-- The target's kind and level (elite colours): the edge, the level's colour, neutral yellow
---------------------------------------------------------------------------

local elite = { edge = nil, sides = {}, level = nil, bar = nil, on = false, look = nil, said = nil, colours = {},
    dragon = nil, dragonTex = nil, dragonLook = nil }

-- Marks at 16: the dragon's two picture files (made by scripts/make_art.py --dragon): each 128 by 64
-- with the 80 by 64 drawing at the left, so the game shows the left 80/128 of it.
local DRAGON_TEXTURE = "Interface\\AddOns\\PocketEssentials\\Icons\\elite_dragon_"
local DRAGON_SHARE = 80 / 128

-- The dragon's colour for a kind, "gold" or "silver", or nil for no dragon. kind: the target's
-- classification, or "boss" for a boss mob.
local DRAGON_KIND = { elite = "gold", worldboss = "gold", boss = "gold", rareelite = "silver" }
Marks["KindMark"] = function(kind)
    if type(kind) ~= "string" then return nil end
    return DRAGON_KIND[kind]
end

-- UnitReaction: the number when plain, and its word.
local function Reaction()
    local ok, r = Game(UnitReaction, "target", "player")
    if not ok or not PlainNumber(r) then return nil, "unknown" end
    if r < NEUTRAL then return r, "hostile" elseif r == NEUTRAL then return r, "neutral" end
    return r, "friendly"
end

-- The edge for the target's kind; gives the word for the log.
local function ReadKind()
    local ok, cls = Game(UnitClassification, "target")
    local kind = (ok and not IsSecret(cls) and type(cls) == "string") and cls or nil
    local boss = PlainTrue(UnitIsBossMob, "target")
    local colour, width
    -- 0.25.0: one edge width (Plan.B25.edge.big) for every kind; the dragon is gold or silver as
    -- the edge is, and a plain rare has the silver edge only.
    local mark = Marks["KindMark"](boss and "boss" or kind)
    if mark == "gold" then
        colour = KIND.gold
    elseif mark == "silver" or kind == "rare" then
        colour = KIND.silver
    end
    width = B25().edge.big
    if colour then
        local look = width .. (colour == KIND.gold and " gold" or " silver")
        if elite.look ~= look then
            elite.look = look
            PlaceEdge(elite.sides, elite.edge:GetParent(), width)
            for _, t in ipairs(elite.sides) do t:SetColorTexture(colour[1], colour[2], colour[3], 1) end
        end
        elite.edge:Show()
    else
        elite.edge:Hide()
    end
    if mark then
        if elite.dragonLook ~= mark then
            elite.dragonLook = mark
            elite.dragonTex:SetTexture(DRAGON_TEXTURE .. mark)
        end
        elite.dragon:Show()
    else
        elite.dragon:Hide()
    end
    local word = kind or "unknown"
    if boss and kind ~= "worldboss" then word = word .. " (boss)" end
    return word, mark
end

-- The level's colour; gives its name for the log.
local function ReadLevelColour()
    local name, c
    local ok, attack = Game(UnitCanAttack, "player", "target")
    if ok and IsSecret(attack) then
        name, c = "hidden", LEVEL_FONT
    elseif ok and attack == true then
        local okD, d
        if type(C_PlayerInfo) == "table" then okD, d = Game(C_PlayerInfo.GetContentDifficultyCreatureForPlayer, "target") end
        name = (okD and PlainNumber(d) and DIFFICULTY[d]) or DIFFICULTY_ELSE
        local t = type(QuestDifficultyColors) == "table" and QuestDifficultyColors[name] or nil
        if type(t) == "table" and PlainNumber(t.r) and PlainNumber(t.g) and PlainNumber(t.b) then
            c = { t.r, t.g, t.b }
        else
            c = DIFFICULTY_RGB[name]
        end
    else
        name, c = "gold", LEVEL_GOLD
    end
    elite.level:SetTextColor(c[1], c[2], c[3])
    return name
end

-- always: write the line even when it is the same (a new target).
local function ReadElite(always)
    if not TargetThere() then
        elite.edge:Hide()
        if elite.dragon then elite.dragon:Hide() end
        elite.said = nil
        return
    end
    local kind, mark = ReadKind()
    local level = ReadLevelColour()
    local _, reaction = Reaction()
    local line = "elite: " .. kind .. ", level colour " .. level .. ", " .. reaction
    if always or elite.said ~= line then
        elite.said = line
        -- 0.31.0 (§6): a new target that reads as the last one written does not write the lines
        -- again (PE:DebugNews, Core.lua); the first target of a session always does.
        if PE.debugOn then
            if PE:DebugNews("elite", line) then Note(line) end
            local kindLine = "marks: 16 or more; kind mark " .. (mark and (mark .. " dragon") or "none") .. " (" .. kind .. ")"
            if PE:DebugNews("elite.kind", kindLine) then Note(kindLine) end
        end
    end
end

-- A neutral monster's bar: the game's selection colour in place of our enemy red (a tapped grey
-- stays grey: SlimBars.lua gives it before this is asked). The same table for the same colour.
local function NeutralColour(unit, c)
    if unit ~= "target" or not elite.on then return c end
    local slim = Bars()
    local enemy = type(slim) == "table" and type(slim["COLOUR"]) == "table" and slim["COLOUR"].enemy or nil
    if enemy == nil or c ~= enemy then return c end
    local r = Reaction()
    if r ~= NEUTRAL then return c end
    local ok, red, green, blue = Game(UnitSelectionColor, "target")
    if not (ok and PlainNumber(red) and PlainNumber(green) and PlainNumber(blue)) then return c end
    local key = format("%.3f %.3f %.3f", red, green, blue)
    local picked = elite.colours[key]
    if not picked then
        picked = { red, green, blue }
        elite.colours[key] = picked
    end
    return picked
end

-- On every slim bar the power strip draws above any edge drawn inside the bar (as the pet's power
-- strip draws above the attack pulse): while an edge part is on, the bar's power fill (SlimBars.lua,
-- our own StatusBar) is lifted one level over that edge's frame, and it gets its own level back
-- when the last edge part on that bar goes off. key: the part ("elite"). Nothing changes while
-- every edge row is Off.
local lifted = {} -- [bar] = { level = the strip's own level, by = { [key] = true } }

local function LiftStrip(bar, key, edge)
    local strip = bar and bar.power
    if not strip then return end
    local lift = lifted[bar]
    if not lift then
        lift = { level = strip:GetFrameLevel(), by = {} }
        lifted[bar] = lift
    end
    lift.by[key] = true
    local want = edge:GetFrameLevel() + 1
    if strip:GetFrameLevel() < want then strip:SetFrameLevel(want) end
end

local function DropStrip(bar, key)
    local lift = bar and lifted[bar]
    if not lift then return end
    lift.by[key] = nil
    if next(lift.by) ~= nil then return end
    lifted[bar] = nil
    bar.power:SetFrameLevel(lift.level)
end

Marks["Part"]({
    name = "elite",
    build = function(view)
        local target = view.bars.target
        -- Inside the target bar, one level over its health fill (the level and the name sit 4 or
        -- more in from its ends, past the thickest edge); the power strip is lifted over it.
        local edge = CreateFrame("Frame", nil, target.frame)
        edge:SetAllPoints(target.frame)
        edge:SetFrameLevel(target.health:GetFrameLevel() + 1)
        local sides = {}
        for i = 1, 4 do sides[i] = edge:CreateTexture(nil, "OVERLAY") end
        edge:Hide()
        elite.edge, elite.sides, elite.level, elite.bar = edge, sides, target.level, target
        view.marks.kind = edge
        -- Plan.SlimRects, "kind mark": the dragon past the bar's inner end, centred on it.
        local K = B25().kind
        local dragon = CreateFrame("Frame", nil, target.frame)
        dragon:SetSize(K.w, K.h)
        dragon:SetPoint("RIGHT", target.frame, "LEFT", -K.gap, 0)
        local tex = dragon:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints(dragon)
        tex:SetTexCoord(0, DRAGON_SHARE, 0, 1)
        dragon:Hide()
        elite.dragon, elite.dragonTex = dragon, tex
        view.marks.kindMark = dragon
    end,
    on = function()
        elite.on, elite.said = true, nil
        LiftStrip(elite.bar, "elite", elite.edge)
        ReadElite(true)
        Redraw()
    end,
    off = function()
        elite.on = false
        DropStrip(elite.bar, "elite")
        elite.edge:Hide()
        if elite.dragon then elite.dragon:Hide() end
        elite.level:SetTextColor(LEVEL_FONT[1], LEVEL_FONT[2], LEVEL_FONT[3])
        Redraw()
    end,
    events = { "PLAYER_TARGET_CHANGED", "PLAYER_LEVEL_UP" },
    unitEvents = { target = { "UNIT_CLASSIFICATION_CHANGED", "UNIT_LEVEL", "UNIT_FACTION" } },
    onEvent = function(event)
        ReadElite(event == "PLAYER_TARGET_CHANGED")
    end,
})

---------------------------------------------------------------------------
-- The raid marker, the quest boss and "Dead" (raid marker and quest boss)
---------------------------------------------------------------------------

local marks = { raid = nil, raidTex = nil, quest = nil, on = false, said = nil, boss = false, dead = false, marker = "none" }

-- 0.33.1: a health event of the target reaches the target bar (SlimBars.lua, which asks
-- Marks.Word) and the parts here, each on its own frame. What the bar's question read is kept
-- for a part's read of the same event, and only of the same event:
--   * SlimBars.lua counts every health event of the target it hears (Slim.targetHealth: .n the
--     count, .at the game's clock then; the clock stands still within a frame), and what is kept
--     carries that count and clock;
--   * a part uses it only when the count is still the bar's newest and the clock is now's, and
--     only in a frame in which the bar heard a health event before the part's first one (so the
--     bar is the one that hears each event first; with the other order nothing is used);
--   * every read of a part drops what was kept, a part that starts uses nothing in that frame,
--     and an answer the game hid is never kept: the part then asks for itself, as before.
-- (Fields of `marks` and `states`: this file has no top-level local to spare.)
-- The game's clock as a plain number, or nil.
function marks.Now()
    local ok, now = Game(GetTime)
    if ok and not IsSecret(now) and type(now) == "number" then return now end
    return nil
end

-- The bar's count of the target's health events, or nil.
function marks.Heard()
    local slim = Bars()
    local th = type(slim) == "table" and slim["targetHealth"] or nil
    return type(th) == "table" and th or nil
end

-- A part (`part`: marks or states) hears a health event of the target now: true when what was
-- kept with the clock `at` and the count `n` is of this same event.
function marks.Kept(part, at, n)
    local now, th = marks.Now(), marks.Heard()
    if now == nil or th == nil then
        part.frameAt, part.barFirst = nil, false
        return false
    end
    if part.frameAt ~= now then
        part.frameAt = now
        part.barFirst = th.at == now
    end
    return part.barFirst == true and at ~= nil and at == now and n == th.n
end

-- A part starts: nothing kept is used in this frame.
function marks.Fresh(part)
    part.frameAt, part.barFirst = marks.Now(), false
end

-- "set" or "none". The index is hidden: only a plain nil is told apart; anything else goes to the
-- texture as it came.
local function ReadMarker()
    local ok, index = Game(GetRaidTargetIndex, "target")
    if not ok or Nothing(index) then
        marks.raid:Hide()
        return "none"
    end
    local drawn, err = pcall(marks.raidTex.SetSpriteSheetCell, marks.raidTex, index, RAID_GRID, RAID_GRID)
    if drawn then
        marks.raid:Show()
        return "set"
    end
    marks.raid:Hide()
    Once("marks: the raid marker could not be drawn: " .. tostring(err))
    return "none"
end

-- The line from what was read last; always: write it even when it is the same (a new target).
local function SayMarks(always)
    local line = "marks: quest boss " .. (marks.boss and "yes" or "no") .. ", dead " .. (marks.dead and "yes" or "no")
        .. ", marker " .. marks.marker
    if always or marks.said ~= line then
        marks.said = line
        -- 0.31.0 (§6): each different line once a session ("dead no" and "dead yes" take turns
        -- with every kill, so the last line alone would not thin them).
        if PE.debugOn and PE:DebugFirst(line) then Note(line) end
    end
end

local function ReadMarks(always)
    if not TargetThere() then
        marks.raid:Hide()
        marks.quest:Hide()
        marks.said = nil
        return
    end
    marks.marker = ReadMarker()
    marks.boss = PlainTrue(UnitIsQuestBoss, "target")
    if marks.boss then marks.quest:Show() else marks.quest:Hide() end
    marks.dead = PlainTrue(UnitIsDeadOrGhost, "target")
    SayMarks(always)
end

-- The target's health changed (it may have died, or come back): one line when "dead" changes.
-- SlimBars.lua brings the word itself (Marks.Word at its own health update).
local function ReadDead()
    -- 0.33.1: the answer the target bar's word read for this same health event, if it did.
    local kept = marks.Kept(marks, marks.deadAt, marks.deadN)
    marks.deadAt = nil
    if marks.said == nil then return end -- no target read yet
    local dead
    if kept then
        dead = marks.deadWas
    else
        dead = PlainTrue(UnitIsDeadOrGhost, "target")
    end
    if dead == marks.dead then return end
    marks.dead = dead
    SayMarks(false)
end

-- A 17 by 17 frame past the target bar's outer end, with one texture.
local function MarkFrame(target, point, y)
    local K = MarksPlan().marker
    local f = CreateFrame("Frame", nil, target.frame)
    f:SetSize(K.size, K.size)
    f:SetPoint("LEFT", target.frame, point, K.gap, y)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(f)
    f:Hide()
    return f, tex
end

Marks["Part"]({
    name = "marks",
    build = function(view)
        local target = view.bars.target
        local S = SlimSize()
        -- Plan.SlimRects: the raid marker level with the target of target bar, the quest-boss mark
        -- centred on the target bar.
        local raid, raidTex = MarkFrame(target, "TOPRIGHT", S.small.gap + S.small.h / 2)
        raidTex:SetTexture(RAID_ICONS)
        local quest, questTex = MarkFrame(target, "RIGHT", 0)
        questTex:SetAtlas(QUEST_BOSS_ATLAS)
        marks.raid, marks.raidTex, marks.quest = raid, raidTex, quest
        view.marks.raid, view.marks.questBoss = raid, quest
    end,
    on = function()
        marks.on, marks.said = true, nil
        marks.deadAt = nil
        marks.Fresh(marks)
        ReadMarks(true)
        Redraw()
    end,
    off = function()
        marks.on = false
        marks.deadAt = nil
        marks.raid:Hide()
        marks.quest:Hide()
        Redraw()
    end,
    events = { "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE" },
    unitEvents = { target = { "UNIT_HEALTH" } },
    onEvent = function(event)
        if event == "UNIT_HEALTH" then return ReadDead() end
        marks.deadAt = nil
        ReadMarks(event == "PLAYER_TARGET_CHANGED")
    end,
})


---------------------------------------------------------------------------
-- Aggro, PvP and the small combat states (spec items 4, 6 and 11): the aggro edge inside your bar
-- and your pet's, your PvP mark past your bar's inner end and the target's past the target bar's
-- outer end, the in-combat swords on the zzz's spot, "Unconscious", "Ghost" and "Dead" for the
-- target with the game's tints and an offline friend's grey, and a druid's mana under your bar in
-- cat or bear form.
--
-- Where the facts come from (U/ = Blizzard_UnitFrame/, as above):
--   * Aggro: UnitThreatSituation(unit) (DOC/UnitDocumentation.lua:3279-3293: 0 to 3 or nothing;
--     hidden while threat is restricted) on UNIT_THREAT_SITUATION_UPDATE (:4902), as the game's
--     threat indicator reads it (U/Mainline/UnitFrame.lua:982-1009: shown for a status over 0, in
--     GetThreatStatusColor(status)). GetThreatStatusColor (DOC/ThreatDocumentation.lua:10-25) does
--     not take a hidden value from an addon (SecretArguments "AllowedWhenUntainted"): a hidden
--     status gets no edge and no colour call. UNIT_PET (:4451): a new pet is read again. The edge
--     is drawn inside the bar (Plan.MARKS.edge), and the bar's power strip is lifted over it
--     (LiftStrip). The game also hides its indicator when IsThreatWarningEnabled() is false and
--     for a dead unit (UnitFrame.lua:1003); the spec does not ask for either here.
--   * PvP: as the game's camelot frames decide it (U/Shared/UnitFrameUtil.lua:56-110):
--     UnitIsPVPFreeForAll (DOC/UnitDocumentation.lua:2241) gives the free-for-all art; else a
--     faction of "Alliance" or "Horde" from UnitFactionGroup (:1207) and UnitIsPVP (:2225, hidden
--     while the unit's identity is restricted) give the faction's small circle. The art is camelot's
--     (U/Camelot/UnitFramePvPIndicatorStyle.lua:4-8). UnitIsPVP's answer goes straight into
--     SetAlphaFromBoolean (DOC/SimpleRegionAPIDocumentation.lua:134-145, takes a hidden value from
--     an addon), never into SetShown (which does not) or a test: the mark's frame stays shown while
--     the row is on and its alpha follows the flag. The target's only while UnitIsPlayer (:2271) is
--     a plain true. Events: PLAYER_PVP_FLAG_CHANGED (DOC/PvpInfoDocumentation.lua:1386, held by the
--     game's player frame, U/Mainline/PlayerFrame.lua:73, 201-207), UNIT_FACTION (:4259) for the
--     player and the target (PlayerFrame.lua:54, 125-128; U/Mainline/TargetFrame.lua:104) and
--     PLAYER_TARGET_CHANGED (:3976).
--   * In combat: PLAYER_REGEN_DISABLED and _ENABLED (:3887, :3893), as the game's player frame
--     (PlayerFrame.lua:58-59), with its art UI-HUD-UnitFrame-Player-CombatIcon
--     (U/Mainline/PlayerFrame.xml:360). It takes the zzz's spot (Plan.REST): the game shows one or
--     the other, the fight first (PlayerFrame.lua:487-519); SlimBars.lua asks Marks.SwordsShown.
--   * The target's states: UnitIsUnconscious (:2395), UnitIsGhost (:2008), UnitIsDead (:1916),
--     UnitIsConnected (:1855), UnitIsPlayer (:2271), on UNIT_CONNECTION (:4185), UNIT_HEALTH
--     (:4320) and PLAYER_TARGET_CHANGED. What the game's target frame does, copied here:
--     "Unconscious" in place of "Dead" when UnitIsUnconscious, both only while connected
--     (TargetFrame.lua:472-486); a player target's portrait tinted (0.35, 0.35, 0.35) when
--     UnitIsDead, else (0.2, 0.2, 0.75) when UnitIsGhost (TargetFrame.lua:750-767, the same for
--     the target's target :944-959); an offline unit's health bar grey (0.5, 0.5, 0.5)
--     (U/Mainline/UnitFrame.lua:825-828). Our bar has no portrait: the tint goes on its health
--     fill. The game's low-health red on the portrait (TargetFrame.lua:598-622, 758-759) needs
--     the health's share, which may be hidden, and is not done.
--   * Druid mana: a druid whose UnitPowerType("player") (:2859) is a plain token other than MANA
--     is in cat or bear form (GetShapeshiftFormID is not in the generated documentation);
--     UnitPower and UnitPowerMax with Enum.PowerType.Mana (:2732-2747, 2801;
--     DOC/PowerTypeConstantsDocumentation.lua:18-25), straight into our StatusBar (they may be
--     hidden), on UNIT_POWER_UPDATE (:4554), UNIT_MAXPOWER (:4409) and UNIT_DISPLAYPOWER (:4237).
---------------------------------------------------------------------------

local AGGRO_UNITS = { "player", "pet" }
local PVP_ATLAS = { Alliance = "UI-HUD-UnitFrame-SmallCircle-Alliance", Horde = "UI-HUD-UnitFrame-SmallCircle-Horde" }
local PVP_FFA = "UI-HUD-UnitFrame-Player-PVP-FFAIcon"
local SWORDS = { atlas = "UI-HUD-UnitFrame-Player-CombatIcon", size = 20 } -- drawn square in the zzz's room

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, §2): the Status icon size as a factor
-- (Plan.StatusScale, the saved option), 1 before the plan is there, and where the zzz's room and
-- both PvP marks stand at it (Plan.StatusSpots: the numbers of Plan.SlimRects' "resting mark",
-- "pvp mark" and "target pvp mark"), nil before the plan is there.
local function StatusScale()
    local plan = PE.LayoutPlan
    return (type(plan) == "table" and type(plan.StatusScale) == "function") and plan.StatusScale() or 1
end
local function StatusSpots()
    local plan = PE.LayoutPlan
    return (type(plan) == "table" and type(plan.StatusSpots) == "function") and plan.StatusSpots() or nil
end
local OFFLINE_GREY = { 0.5, 0.5, 0.5 }    -- UnitFrame.lua:827
local DEAD_TINT = { 0.35, 0.35, 0.35 }    -- TargetFrame.lua:755
local GHOST_TINT = { 0.2, 0.2, 0.75 }     -- TargetFrame.lua:757
local STATE_WORD = { unconscious = "Unconscious", ghost = "Ghost", dead = DEAD_WORD }
local MANA_GROUND = { 0, 0, 0, 0.6 }       -- as the bars' ground (SlimBars.lua)

---------------------------------------------------------------------------
-- The aggro edge (the aggro edge): your bar and your pet's
---------------------------------------------------------------------------

local aggro = { edges = {}, sides = {}, bars = {}, said = {} }

-- The edge follows a plain 1, 2 or 3; a plain 0 or nothing hides it; a hidden one hides it too and
-- is said once a session. One line per change of the plain number (nothing reads as 0).
local function ReadAggro(unit)
    local edge = aggro.edges[unit]
    local ok, status = Game(UnitThreatSituation, unit)
    if ok and IsSecret(status) then
        edge:Hide()
        aggro.said[unit] = nil
        Once("aggro: hidden by the game")
        return
    end
    local level = (ok and PlainNumber(status) and (status == 1 or status == 2 or status == 3)) and status or 0
    local shown = false
    if level > 0 then
        local okC, r, g, b = Game(GetThreatStatusColor, level)
        if okC and PlainNumber(r) and PlainNumber(g) and PlainNumber(b) then
            for _, t in ipairs(aggro.sides[unit]) do t:SetColorTexture(r, g, b, 1) end
            shown = true
        end
    end
    if shown then edge:Show() else edge:Hide() end
    if aggro.said[unit] ~= level then
        aggro.said[unit] = level
        -- 0.31.0 (§6): the changes are counted on the "fight ended" line; each different line
        -- (a unit and a number) is written once a session.
        if PE.debugOn then
            PE:DebugTally("aggro")
            local line = "aggro: " .. unit .. " " .. level
            if PE:DebugFirst(line) then Note(line) end
        end
    end
end

Marks["Part"]({
    name = "aggro",
    build = function(view)
        local list = {}
        for _, unit in ipairs(AGGRO_UNITS) do
            local bar = view.bars[unit]
            -- Inside the bar, one level over its health fill (as the target's kind edge).
            local edge = CreateFrame("Frame", nil, bar.frame)
            edge:SetAllPoints(bar.frame)
            edge:SetFrameLevel(bar.health:GetFrameLevel() + 1)
            local sides = {}
            for i = 1, 4 do sides[i] = edge:CreateTexture(nil, "OVERLAY") end
            -- 0.25.0 (Marks at 16): 3 on the big bar, 2 on the small one (Plan.B25.edge).
            local width = (unit == "player") and B25().edge.big or B25().edge.small
            PlaceEdge(sides, bar.frame, width)
            edge:Hide()
            aggro.edges[unit], aggro.sides[unit], aggro.bars[unit] = edge, sides, bar
            list[unit] = edge
        end
        view.marks.aggro = list
    end,
    on = function()
        -- The power strip over the player's edge (on the pet bar, pet power's pulse and strip
        -- are built at + 2 and + 3, over this edge at + 1).
        LiftStrip(aggro.bars.player, "aggro", aggro.edges.player)
        for _, unit in ipairs(AGGRO_UNITS) do
            aggro.said[unit] = 0 -- no line for "0" at the start
            ReadAggro(unit)
        end
    end,
    off = function()
        DropStrip(aggro.bars.player, "aggro")
        for _, unit in ipairs(AGGRO_UNITS) do aggro.edges[unit]:Hide() end
    end,
    unitEvents = { player = { "UNIT_THREAT_SITUATION_UPDATE", "UNIT_PET" }, pet = { "UNIT_THREAT_SITUATION_UPDATE" } },
    onEvent = function(event, unit)
        if IsSecret(unit) then return end
        if event == "UNIT_PET" then
            ReadAggro("pet")
        elseif unit == "player" or unit == "pet" then
            ReadAggro(unit)
        end
    end,
})

---------------------------------------------------------------------------
-- The PvP mark (the PvP flag): yours, and a player target's
---------------------------------------------------------------------------

local pvp = { marks = {}, said = {} }

local function SayPvp(unit, word)
    if pvp.said[unit] == word then return end
    pvp.said[unit] = word
    -- 0.31.0 (§6): not when it is the last answer written for this unit this session (target
    -- after target that is "not").
    if PE.debugOn and PE:DebugNews(unit == "target" and "pvp.target" or "pvp.player", word) then
        Note("pvp: " .. unit .. " " .. word)
    end
end

local function ReadPvp(unit)
    local m = pvp.marks[unit]
    if unit == "target" then
        if not TargetThere() then
            m.frame:Hide()
            pvp.said.target = nil
            return
        end
        if not PlainTrue(UnitIsPlayer, "target") then
            m.frame:Hide()
            return SayPvp(unit, "not")
        end
        m.frame:Show()
    end
    local tex = m.tex
    if PlainTrue(UnitIsPVPFreeForAll, unit) then
        tex:SetAtlas(PVP_FFA)
        tex:SetAlpha(1)
        return SayPvp(unit, "flagged")
    end
    local okF, faction = Game(UnitFactionGroup, unit)
    local atlas = (okF and not IsSecret(faction) and type(faction) == "string") and PVP_ATLAS[faction] or nil
    if not atlas then
        tex:SetAlpha(0)
        return SayPvp(unit, "not")
    end
    tex:SetAtlas(atlas)
    local ok, flagged = Game(UnitIsPVP, unit)
    if not ok or Nothing(flagged) then
        tex:SetAlpha(0)
        return SayPvp(unit, "not")
    end
    -- The flag as the game gave it (it may be hidden) straight into the alpha; nothing here tests
    -- it. A refusal leaves the mark as it was.
    local hidden = IsSecret(flagged)
    local set, err = pcall(tex.SetAlphaFromBoolean, tex, flagged, 1, 0)
    if not set then Once("pvp: the mark could not take the flag (it stays as it was): " .. tostring(err)) end
    if hidden then return SayPvp(unit, "hidden by the game") end
    SayPvp(unit, flagged == true and "flagged" or "not")
end

-- A frame of w by h with one texture on it, its left side `x` past `bar`'s right end, `y` above
-- its middle.
local function PvpMark(bar, w, h, x, y)
    local f = CreateFrame("Frame", nil, bar.frame)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(f)
    f:Hide()
    local m = { frame = f, tex = tex, bar = bar }
    pvp.SizeMark(m, w, h, x, y)
    return m
end

-- 0.30.8 (§2): a mark to w by h, its left side `x` past its bar's right end (so it grows away from
-- the bar), `y` above its middle.
pvp.SizeMark = function(m, w, h, x, y)
    local f = m.frame
    f:SetSize(w, h)
    f:ClearAllPoints()
    f:SetPoint("LEFT", m.bar.frame, "RIGHT", x, y)
end

-- 0.30.8 (§2): both marks at the Status icon size of now, where Plan.StatusSpots puts them (yours
-- over the zzz's room above 100%; each smaller only where its full size does not fit).
pvp.Place = function()
    local spots, S = StatusSpots(), SlimSize()
    if not spots or type(S) ~= "table" then return end
    local l, r, mid = S.x, S.x + S.w, S.y + S.h / 2
    local mine, theirs = pvp.marks.player, pvp.marks.target
    if mine then
        local q = spots.mine
        pvp.SizeMark(mine, q[3] - q[1], q[4] - q[2], q[1] + l, (q[2] + q[4]) / 2 - mid)
    end
    if theirs then
        local q = spots.theirs
        pvp.SizeMark(theirs, q[3] - q[1], q[4] - q[2], q[1] - r, (q[2] + q[4]) / 2 - mid)
    end
end

Marks["Part"]({
    name = "pvp",
    build = function(view)
        -- Plan.SlimRects: yours past the zzz's room, centred on your bar; the target's past the
        -- target bar's outer end, level with the cast bar (the cast bar's middle is this far under
        -- the target bar's).
        local mine, theirs
        -- 0.25.0: both 16; the target's beside the quest-boss mark, on its outer side, centred
        -- on the bar (Plan.SlimRects, "pvp mark" and "target pvp mark"). 0.30.8 (§2): times the
        -- Status icon size (pvp.Place).
        mine = PvpMark(view.bars.player, 1, 1, 0, 0)
        theirs = PvpMark(view.bars.target, 1, 1, 0, 0)
        pvp.marks.player, pvp.marks.target = mine, theirs
        pvp.Place()
        view.marks.pvp, view.marks.targetPvp = mine.frame, theirs.frame
    end,
    on = function()
        pvp.said = {}
        pvp.marks.player.frame:Show()
        ReadPvp("player")
        ReadPvp("target")
    end,
    off = function()
        pvp.marks.player.frame:Hide()
        pvp.marks.target.frame:Hide()
    end,
    events = { "PLAYER_PVP_FLAG_CHANGED", "PLAYER_TARGET_CHANGED" },
    unitEvents = { player = { "UNIT_FACTION" }, target = { "UNIT_FACTION" } },
    onEvent = function(event, unit)
        if event == "PLAYER_PVP_FLAG_CHANGED" then
            ReadPvp("player")
        elseif event == "PLAYER_TARGET_CHANGED" then
            ReadPvp("target")
        elseif not IsSecret(unit) and (unit == "player" or unit == "target") then
            ReadPvp(unit)
        end
    end,
})

---------------------------------------------------------------------------
-- The small combat states (combat states): the swords, the target's states, a druid's mana
---------------------------------------------------------------------------

local states = { on = false, swords = nil, swordsShown = false, target = nil, mana = nil, manaShown = false }

local function RestAgain()
    local slim = Bars()
    if type(slim) == "table" and type(slim["Rest"]) == "function" then slim["Rest"]() end
end

-- The swords show in a fight; the zzz on the same spot reads its state again.
local function SetCombat(fight)
    if states.swordsShown == fight then return end
    states.swordsShown = fight
    if fight then states.swords:Show() else states.swords:Hide() end
    Note("states: combat " .. (fight and "on" or "off"))
    RestAgain()
end

-- A player target that is offline (a plain false from UnitIsConnected; a hidden answer counts as
-- connected). The game shows no word for it (TargetFrame.lua:472-486).
-- 0.33.1: as PlainTrue, and a hidden answer is noted (states.hidden), so a state read from one
-- is not kept for the part's read (StatesWord).
function states.PlainTrue(fn, ...)
    local ok, answer = Game(fn, ...)
    if ok and IsSecret(answer) then
        states.hidden = true
        return false
    end
    return ok and answer == true
end

local function OfflinePlayer()
    if not states.PlainTrue(UnitIsPlayer, "target") then return false end
    local ok, connected = Game(UnitIsConnected, "target")
    if ok and IsSecret(connected) then states.hidden = true end
    return ok and not IsSecret(connected) and connected == false
end

-- "offline" (a player), "unconscious", "ghost" or "dead" (a player), or nil. A hidden answer
-- counts as no.
local function TargetState()
    if not states.PlainTrue(UnitExists, "target") then return nil end
    if OfflinePlayer() then return "offline" end
    local player = states.PlainTrue(UnitIsPlayer, "target")
    if states.PlainTrue(UnitIsUnconscious, "target") then return "unconscious" end
    if not player then return nil end
    if states.PlainTrue(UnitIsGhost, "target") then return "ghost" end
    if states.PlainTrue(UnitIsDead, "target") then return "dead" end
    return nil
end

-- The word for the target's health number, read now; nil while the row is off.
-- 0.33.1: fromHealth: asked by the target bar for a health event of the target. The state read
-- here is then kept for ReadTargetState's read of the same event (see marks.Now), unless one of
-- the game's answers was hidden.
local function StatesWord(fromHealth)
    if not states.on then return nil end
    if not fromHealth then return STATE_WORD[TargetState()] end
    states.hidden = false
    local state = TargetState()
    states.keptAt = nil
    local th = marks.Heard()
    if th and not states.hidden then
        states.keptAt, states.keptN, states.kept = th.at, th.n, state
    end
    return STATE_WORD[state]
end

-- The tint for the target's health fill, read now, or nil: an offline friend's grey (a target the
-- player can attack keeps its red), a dead or ghost player's tint.
local function StatesColour(c)
    if not states.on then return nil end
    local state = TargetState()
    if state == "offline" then
        local slim = Bars()
        local friend = type(slim) == "table" and type(slim["COLOUR"]) == "table" and slim["COLOUR"].friend or nil
        return (friend ~= nil and c == friend) and OFFLINE_GREY or nil
    end
    if state == "dead" then return DEAD_TINT end
    if state == "ghost" then return GHOST_TINT end
    return nil
end

-- One line when the target's state changes; the bar reads its colour and number again then
-- (always: a new target, a new connection).
local function ReadTargetState(always)
    -- 0.33.1: a health event (not `always`): the state the target bar's word read for this same
    -- event, if it did. Whatever was kept is dropped here.
    local kept = not always and marks.Kept(states, states.keptAt, states.keptN)
    states.keptAt = nil
    local state
    if kept then
        state = states.kept
    else
        state = TargetState()
    end
    local changed = state ~= states.target
    if changed then
        states.target = state
        if state then Note("states: target " .. state) end
    end
    if changed or always then Redraw() end
end

local function ManaKind()
    local ok, kind = pcall(function() return Enum.PowerType.Mana end)
    return (ok and PlainNumber(kind)) and kind or 0 -- PowerTypeConstantsDocumentation.lua:25
end

-- form: read the form too (at the start, a new kind of power).
local function ReadDruidMana(form)
    local strip = states.mana
    if not strip then return end
    if form then
        local ok, _, token = Game(UnitPowerType, "player")
        local inForm = ok and not IsSecret(token) and type(token) == "string" and token ~= "MANA"
        if inForm ~= states.manaShown then
            states.manaShown = inForm
            if inForm then strip:Show() else strip:Hide() end
            Note("states: druid mana " .. (inForm and "shown" or "hidden"))
        end
    end
    if not states.manaShown then return end
    local kind = ManaKind()
    local okMax, most = Game(UnitPowerMax, "player", kind)
    local okNow, now = Game(UnitPower, "player", kind)
    if not (okMax and okNow) or Nothing(most) or Nothing(now) then return end
    -- Straight into the widget, as the game gave them (they may be hidden values).
    local okRange = pcall(strip.SetMinMaxValues, strip, 0, most)
    local okValue = pcall(strip.SetValue, strip, now)
    if not (okRange and okValue) then Once("states: the druid mana could not be shown") end
end

local statesPart = {
    name = "states",
    build = function(view)
        local player = view.bars.player
        local M = MarksPlan()
        -- The swords on the zzz's room (Plan.SlimRects, "resting mark"). 0.30.8 (§2): both times
        -- the Status icon size (states.SizeSwords).
        local swords = CreateFrame("Frame", nil, player.frame)
        local tex = swords:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("CENTER", swords, "CENTER", 0, 0)
        tex:SetAtlas(SWORDS.atlas)
        swords:Hide()
        states.swords, states.swordsTex, states.swordsBar = swords, tex, player.frame
        states.SizeSwords()
        view.marks.swords = swords
        -- A druid's mana strip under your bar ("druid mana"), and its events; nothing for the
        -- other classes.
        if Class() == "DRUID" then
            local strip = CreateFrame("StatusBar", nil, player.frame)
            strip:SetPoint("TOPLEFT", player.frame, "BOTTOMLEFT", 0, -M.mana.gap)
            strip:SetSize(player.frame:GetWidth(), M.mana.h)
            strip:SetStatusBarTexture(BAR_TEXTURE)
            local c = Bars()["POWER"].MANA
            strip:SetStatusBarColor(c[1], c[2], c[3])
            strip:SetMinMaxValues(0, 1)
            strip:SetValue(0)
            local ground = strip:CreateTexture(nil, "BACKGROUND")
            ground:SetAllPoints(strip)
            ground:SetColorTexture(MANA_GROUND[1], MANA_GROUND[2], MANA_GROUND[3], MANA_GROUND[4])
            strip:Hide()
            states.mana = strip
            view.marks.druidMana = strip
            states.unitEventsFor.player = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER" }
        end
    end,
    on = function()
        states.on, states.target = true, nil
        states.keptAt = nil
        marks.Fresh(states)
        SetCombat(PE:InCombat())
        states.manaShown = false
        if states.mana then states.mana:Hide() end
        ReadDruidMana(true)
        ReadTargetState(true)
    end,
    off = function()
        states.on = false
        states.target = nil
        states.keptAt = nil
        states.swords:Hide()
        local hadSwords = states.swordsShown
        states.swordsShown = false
        if hadSwords then RestAgain() end
        states.manaShown = false
        if states.mana then states.mana:Hide() end
        Redraw()
    end,
    events = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED" },
    onEvent = function(event, unit, token)
        if event == "PLAYER_REGEN_DISABLED" then
            SetCombat(true)
        elseif event == "PLAYER_REGEN_ENABLED" then
            SetCombat(false)
        elseif event == "PLAYER_TARGET_CHANGED" or event == "UNIT_CONNECTION" then
            ReadTargetState(true)
        elseif event == "UNIT_HEALTH" then
            ReadTargetState(false)
        elseif event == "UNIT_DISPLAYPOWER" then
            ReadDruidMana(true)
        elseif IsSecret(token) or token == nil or token == "MANA" then
            ReadDruidMana(false) -- UNIT_POWER_UPDATE, UNIT_MAXPOWER of the mana (not the energy's ticks)
        end
    end,
}
-- The target's events for every class; the player's power events are added by build for a druid
-- (the part registers its unit events after build).
states.unitEventsFor = { target = { "UNIT_CONNECTION", "UNIT_HEALTH" } }

-- 0.30.8 (§2): the swords' room and the swords at the Status icon size of now (Plan.StatusSpots): the
-- room `gap` past the bar, so it grows away from it; the swords square, 20 times the step, drawn
-- `rise` above the bar's middle.
-- 0.31.0 (§2): the frame stands on the room's own middle (as pvp.SizeMark places a mark), so it
-- is the rectangle the plan names; the swords inside it are lifted by the rest of `rise`, so they
-- are drawn where they were.
states.SizeSwords = function()
    local spots, S = StatusSpots(), SlimSize()
    if not states.swords or not spots then return end
    local q, k, swords = spots.room, StatusScale(), states.swords
    local y = spots.rise
    if type(S) == "table" then y = (q[2] + q[4]) / 2 - (S.y + S.h / 2) end
    swords:SetSize(q[3] - q[1], q[4] - q[2])
    swords:ClearAllPoints()
    swords:SetPoint("LEFT", states.swordsBar, "RIGHT", PE.LayoutPlan.REST.gap, y)
    states.swordsTex:ClearAllPoints()
    states.swordsTex:SetPoint("CENTER", swords, "CENTER", 0, spots.rise - y)
    states.swordsTex:SetSize(SWORDS.size * k, SWORDS.size * k)
end

-- 0.30.8 (§2): the row "Status icon size" changed (ControllerLayout.lua): the swords and both PvP
-- marks take the size, out of a fight (asked in one, once it ends). Our own frames only; a mark
-- not built yet takes the size when it is built.
local STATUS_KEY = KEY .. ":statusSize"
Marks["StatusSize"] = function()
    if PE:InCombat() then
        Note("status size: wait for the fight to end")
        return PE:RunOutOfCombat(STATUS_KEY, Marks["StatusSize"])
    end
    states.SizeSwords()
    pvp.Place()
    Note("status size: " .. tostring(PE.LayoutPlan.StatusSize()) .. "%")
end
statesPart.unitEvents = states.unitEventsFor
Marks["Part"](statesPart)

-- 0.24.0 (combat states): whether the swords show now (SlimBars.lua hides the zzz then).
Marks["SwordsShown"] = function()
    return states.swordsShown == true
end

---------------------------------------------------------------------------
-- The word and the colour for a bar (SlimBars.lua asks; Marks.Word and Marks.Colour above check
-- the rows first). One word per bar: the states' (combat states) before "Dead" (raid marker and quest boss), so
-- a player ghost reads "Ghost" with both rows on; an offline player has no word from either row.
-- One colour: the states' tint or grey before a neutral monster's yellow (elite colours).
---------------------------------------------------------------------------

TargetWord = function(unit, fromHealth)
    if unit ~= "target" then return nil end
    marks.deadAt = nil -- 0.33.1: nothing kept from an earlier question (see marks.Now)
    local word = StatesWord(fromHealth == true)
    if word then return word end
    -- "Dead" for a dead target while the raid marker and quest boss are on (a hidden answer counts as alive); none for an
    -- offline player, as the game (the states give none for it either).
    if marks.on then
        local ok, answer = Game(UnitIsDeadOrGhost, "target")
        local hidden = ok and IsSecret(answer)
        local dead = ok and not hidden and answer == true
        -- 0.33.1: kept for ReadDead's read of the same health event (see marks.Now); a hidden or
        -- failed answer is not.
        local th = fromHealth == true and ok and not hidden and marks.Heard() or nil
        if th then
            marks.deadAt, marks.deadN, marks.deadWas = th.at, th.n, dead
        end
        if dead and not OfflinePlayer() then return DEAD_WORD end
    end
    return nil
end

TargetColour = function(unit, c)
    if unit ~= "target" then return c end
    return StatesColour(c) or NeutralColour(unit, c)
end

---------------------------------------------------------------------------
-- The target cast bar's icon and the "cannot be interrupted" look (the cast bar icon)
--
-- Where the facts come from (DOC/ = Blizzard_APIDocumentationGenerated/, G/ = Blizzard_UIPanels_Game/):
--   * UnitCastingInfo (DOC/UnitDocumentation.lua:828-852): the third answer is the spell's picture
--     and the eighth notInterruptible; UnitChannelInfo (:870-894): the third answer and the seventh.
--     Either may be hidden in a fight (SecretWhenUnitSpellCastRestricted) and notInterruptible may
--     be nothing. They go straight into the widgets: SetTexture takes a hidden value
--     (DOC/SimpleTextureBaseAPIDocumentation.lua:604-606), SetAlphaFromBoolean
--     (DOC/SimpleRegionAPIDocumentation.lua:134-145) and SetVertexColorFromBoolean (:205-216, both
--     AllowedWhenTainted) take a hidden boolean. They are never compared or tested.
--   * The shield: the atlas ui-castingbar-shield (G/Mainline/CastingBarFrame.xml:241, 415), shown by
--     the game's own bar only for a cast that cannot be interrupted.
--   * UNIT_SPELLCAST_INTERRUPTIBLE and _NOT_INTERRUPTIBLE (DOC/UnitDocumentation.lua:4759, 4769):
--     the cast is read again.
-- Both marks are drawn inside the cast bar's own rectangle (Plan.MARKS: no rectangle of their own):
-- the icon at its left end, 12 by 12, and the shield at its right end. SlimBars.lua calls
-- Marks.Cast(kind) each time it reads the target's cast and Marks.Cast(nil) when the bar hides.
---------------------------------------------------------------------------

-- The cast bar's height (Plan.SlimSize().cast.h: 12, or 18 with Text at 16) and the cast text's
-- left offset.
local function CastSize() return SlimSize().cast.h end
-- The icon's side: the cast bar's height, Plan.B25.castIcon at most, square.
local function CastIconSize() return math.min(B25().castIcon, CastSize()) end
local function CastTextX(on) return on and 4 + CastIconSize() or 4 end
local SHIELD_ATLAS = "ui-castingbar-shield"
local CAST_GREY = { r = 0.55, g = 0.55, b = 0.55, a = 1 } -- a cast that cannot be interrupted
-- The cast text's width: SlimBars.lua's S.w - 10; with the icon on, one icon width less, so the
-- text ends before the shield.
local function CastTextWidth(on)
    local w = SlimSize().w - 10
    if on then
        w = w - CastIconSize() -- the shield sits on the icon: only the icon's width is taken
    end
    return w
end
local cast = { icon = nil, shield = nil, bar = nil, text = nil, tex = nil, on = false, said = nil, gold = nil }

-- The picture and notInterruptible of what the target casts now. kind: "cast", "channel" or nil
-- (find out: the sixth answer, isTradeskill, is never hidden and is there exactly while a cast is,
-- as SlimBars.lua decides it). Returns kind, picture, notInterruptible (nothing: no cast).
local function ReadCastLook(kind)
    if kind == nil or kind == "cast" then
        local ok, _, _, picture, _, _, trade, _, notInterruptible = Game(UnitCastingInfo, "target")
        if ok and (IsSecret(trade) or trade ~= nil) then return "cast", picture, notInterruptible end
    end
    if kind == nil or kind == "channel" then
        local ok, _, _, picture, _, _, trade, notInterruptible = Game(UnitChannelInfo, "target")
        if ok and (IsSecret(trade) or trade ~= nil) then return "channel", picture, notInterruptible end
    end
    return nil
end

-- A widget call that may be refused: said once, never swallowed.
local function CastSaid(what, ok, err)
    if not ok then Once("cast: " .. what .. " was refused: " .. tostring(err)) end
    return ok
end

-- Nothing of ours on the bar: no icon, no shield, the bar's own gold.
local function ClearCastLook()
    cast.icon:Hide()
    cast.shield:Hide()
    local c = cast.gold
    local bar = cast.bar
    CastSaid("the bar's colour", pcall(bar.SetStatusBarColor, bar, c[1], c[2], c[3]))
    cast.said = nil
end

local function ShowCastLook(kind)
    local found, picture, notInterruptible = ReadCastLook(kind)
    if not found then return ClearCastLook() end
    local icon, shield = cast.icon, cast.shield
    -- The picture goes in as it came; nothing at all hides the icon.
    if Nothing(picture) then
        cast.icon:Hide()
    elseif CastSaid("the icon", pcall(icon.SetTexture, icon, picture)) then
        cast.icon:Show()
    else
        cast.icon:Hide()
    end
    -- A cast that says nothing is one that can be interrupted.
    local flag = notInterruptible
    if Nothing(flag) then flag = false end
    local hidden = IsSecret(flag)
    if not hidden and type(flag) ~= "boolean" then flag = false end
    if CastSaid("the shield's alpha", pcall(shield.SetAlphaFromBoolean, shield, flag, 1, 0)) then
        cast.shield:Show()
    else
        cast.shield:Hide()
    end
    local gold = cast.gold
    local fill = cast.tex
    if not CastSaid("the bar's grey", pcall(fill.SetVertexColorFromBoolean, fill, flag,
        CAST_GREY, { r = gold[1], g = gold[2], b = gold[3], a = 1 })) then
        local bar = cast.bar
        CastSaid("the bar's colour", pcall(bar.SetStatusBarColor, bar, gold[1], gold[2], gold[3]))
    end
    local word = hidden and "hidden" or (flag == true and "no" or "yes")
    local line = "cast: icon set, interruptible " .. word
    if cast.said ~= line then
        cast.said = line
        Note(line)
    end
end

Marks["Part"]({
    name = "cast",
    build = function(view)
        local bar = view.cast and view.cast.bar
        if not bar then return false end
        -- Both on the bar (above its fill) and anchored to the cast bar's rectangle, its own height.
        local frame = view.cast.frame
        local icon = bar:CreateTexture(nil, "OVERLAY")
        icon:SetSize(CastIconSize(), CastIconSize())
        icon:SetPoint("LEFT", frame, "LEFT", 0, 0)
        icon:Hide()
        local shield = bar:CreateTexture(nil, "OVERLAY", nil, 1)
        -- 0.25.0: on the icon's bottom right, half its size.
        shield:SetSize(CastIconSize() / 2, CastIconSize() / 2)
        shield:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 0, 0)
        shield:SetAtlas(SHIELD_ATLAS)
        shield:Hide()
        cast.icon, cast.shield, cast.bar, cast.text = icon, shield, bar, view.cast.text
        cast.tex = bar:GetStatusBarTexture() -- DOC/SimpleStatusBarAPIDocumentation.lua:136-147
        cast.gold = Bars()["COLOUR"].cast
        view.marks.castIcon, view.marks.castShield = icon, shield
    end,
    on = function(view)
        cast.on, cast.said = true, nil
        cast.text:SetPoint("LEFT", cast.bar, "LEFT", CastTextX(true), 0)
        cast.text:SetWidth(CastTextWidth(true)) -- room for the icon and the shield
        if view.cast.shown then ShowCastLook(nil) end
    end,
    off = function()
        cast.on = false
        cast.text:SetPoint("LEFT", cast.bar, "LEFT", CastTextX(false), 0)
        cast.text:SetWidth(CastTextWidth(false))
        ClearCastLook()
    end,
    unitEvents = { target = { "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" } },
    onEvent = function()
        local view = View()
        if view and view.cast and view.cast.shown then ShowCastLook(nil) end
    end,
})

-- 0.24.0 (the cast bar icon): SlimBars.lua read the target's cast again: kind "cast" or "channel", or nil
-- when the bar hides. With the row Off this answers at once and calls nothing of the game's.
Marks["Cast"] = function(kind)
    if not cast.on then return end
    if kind == nil then return ClearCastLook() end
    ShowCastLook(kind)
end

---------------------------------------------------------------------------
-- Your debuffs on the target (your debuffs, spec item 12)
--
-- Where the facts come from (DOC/ and U/ as above):
--   * The game's own aura buttons are forbidden under its restricted aura API
--     (U/Shared/TargetFrameAuraShared.lua:31-45, ForbiddenTargetFrameDebuffButtonTemplate): ours
--     are plain frames, each with a picture, a Cooldown and a count, and none takes a tap.
--   * C_UnitAuras.GetAuraDataByIndex(unit, index, filter) (DOC/UnitAuraDocumentation.lua:208-224,
--     an AuraData table or nothing; hidden while auras are restricted), with the game's filter for
--     your own debuffs "HARMFUL|PLAYER" (Blizzard_FrameXMLUtil/AuraUtil.lua:269-274). The fields used
--     are the game's own button's: icon (U/Shared/TargetFrameAuraButton.lua:80) and
--     auraInstanceID.
--   * C_UnitAuras.GetAuraDuration(unit, auraInstanceID) (:286-300, a LuaDurationObject) into a
--     Cooldown of ours from CooldownFrameTemplate (Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3,
--     its dark sweep) with SetCooldownFromDurationObject
--     (DOC/FrameAPICooldownDocumentation.lua:308), as the totems and FaceBars.lua do; never
--     SetCooldown (:281). Its countdown numbers off: SetHideCountdownNumbers (:461).
--   * C_UnitAuras.GetAuraApplicationDisplayCount(unit, auraInstanceID) (:128-145, the count as
--     text, "" under 2) into SetText (DOC/SimpleFontStringAPIDocumentation.lua:664).
--   * Both take the aura's instance ID only when it is plain (SecretArguments
--     "AllowedWhenUntainted"): with a hidden one the game refuses them, and the button shows its
--     picture with no sweep and no count.
--   * UNIT_AURA (:647, held for "target" only, so its unit is never read) and
--     PLAYER_TARGET_CHANGED (DOC/UnitDocumentation.lua:3976); PLAYER_REGEN_DISABLED (:3887)
--     starts a fight, for the line said once a fight.
-- Each field goes into its widget as it came (a hidden value too): SetTexture
-- (DOC/SimpleTextureBaseAPIDocumentation.lua:604-606), the Cooldown and SetText take hidden
-- values. Nothing tests, compares or adds one. The buttons sit on the plan's "target debuffs"
-- (Plan.SlimRects): six to a row from its bottom left, a second row above, one row while the
-- game's buff timer bars stand beside the target's bar (Plan.TimersBySide).
--
-- 0.25.0 (spec item 3): the same part.
-- With bigger debuffs On the icons are Plan.B25.debuffs.size, one row of perRow, and show the game's
-- own countdown numbers. New game calls and where they are documented (DOC/ as above):
--   * Cooldown:SetCountdownFont(fontName) (DOC/FrameAPICooldownDocumentation.lua:359, a font's
--     name): a CreateFont object of ours, at Plan.B25.debuffs.numbers (16, with Text at 16 Off too).
--   * C_CooldownViewer.IsCooldownViewerAvailable() (DOC/CooldownViewerDocumentation.lua:76) and
--     C_CooldownViewer.GetCooldownViewerCategorySet(category) (:11, a list of cooldown IDs), with
--     Enum.CooldownViewerCategory.Essential: the game's large timer row. C_CVar.GetCVar
--     ("cooldownViewerEnabled") is the game's switch for its timers
--     (Blizzard_CooldownViewer/CooldownViewer.lua:1628).
--   * COOLDOWN_VIEWER_DATA_LOADED (DOC/CooldownViewerDocumentation.lua:102) and CVAR_UPDATE
--     (DOC/ConsoleDocumentation.lua:174-183, the name compared in lower case as LootSparkles.lua).
-- The mode (Plan.DebuffMode): Off hides ours and On shows them. Auto hides ours only while the
-- game's large icons stand above the target (Plan.LargeAboveTarget: the timers by side, not moved
-- apart in Arrange) and the switch is "1", the manager is available and its large row holds a
-- spell; a hidden or failed answer counts as not in use. Auto is worked out out of a fight only: a
-- change in a fight is held until PLAYER_REGEN_ENABLED.
---------------------------------------------------------------------------

local DEBUFF_FILTER = "HARMFUL|PLAYER"
local DEBUFF_GROUND = { 0, 0, 0, 0.6 } -- as a totem slot
local debuffs = { room = nil, bar = nil, buttons = {}, list = {}, limit = 0, shown = nil, hiddenSaid = false,
    on = false, hidden = false, pending = false, decision = nil, reason = "", fontName = nil }
local DEBUFF_FONT = "PocketEssentialsDebuffNumbers"

-- The icon size, the gap, the icons to a row, the rows, and whether these are the 0.25.0 icons
-- (they always are): Plan.B25.debuffs and one row.
local function DebuffSpec()
    local B = B25().debuffs
    return B.size, B.gap, B.perRow, 1, true
end

local ArrangeDebuff -- defined with the buttons, below
local DebuffSaid -- defined below

-- The room's place on the target bar and the number of rows, from the plan (the timers' side may
-- have changed since the last time).
local function PlaceDebuffs()
    local plan = PE.LayoutPlan
    local layout = PE.ControllerLayout
    local opts = type(layout) == "table" and layout.opts or nil
    local size, gap, perRow, rows, big = DebuffSpec()
    local rects = plan.SlimRects(opts)
    local room, bar = rects["target debuffs"] or rects["target boxes room"], rects["target bar"]
    -- 0.25.0: one row, with the bigger icons.
    local f = debuffs.room
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", debuffs.bar, "BOTTOMLEFT", room[1] - bar[1], room[2] - bar[2])
    f:SetSize(perRow * size + (perRow - 1) * gap, rows * size + (rows - 1) * gap)
    debuffs.limit = rows * perRow
    -- The buttons made already take the icon size and the numbers of the rows as they are now.
    for i, b in ipairs(debuffs.buttons) do ArrangeDebuff(b, i, big) end
end

-- A widget call that may be refused: said once, never swallowed.
DebuffSaid = function(what, ok, err)
    if not ok then Once("debuffs: " .. what .. " was refused: " .. tostring(err)) end
    return ok
end

-- Once a fight (and once out of one until the next starts).
local function DebuffsHidden()
    if debuffs.hiddenSaid then return end
    debuffs.hiddenSaid = true
    Note("debuffs: hidden by the game")
end

-- The font object for the game's countdown numbers (0.25.0), made once at Plan.B25.debuffs.numbers
-- (spec item 4: 16 whatever Text at 16 says); nil when the game would not make one.
local function DebuffFont()
    if debuffs.fontName then return debuffs.fontName end
    local ok, font = pcall(CreateFont, DEBUFF_FONT)
    if not ok or type(font) ~= "table" or type(font.SetFont) ~= "function" then return nil end
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    local B = B25()
    local size = B and B.debuffs.numbers or SlimText().count
    if not DebuffSaid("making the number font", pcall(font.SetFont, font, file, size, "OUTLINE")) then return nil end
    debuffs.fontName = DEBUFF_FONT
    return DEBUFF_FONT
end

-- The countdown numbers of one icon: hidden as 0.24.0 has them, or (bigger debuffs) the game's own, in
-- our font where the game takes one. Only when the setting changed for that icon.
local function DebuffNumbers(b, big)
    if not b.cd or b.numbers == big then return end
    b.numbers = big
    DebuffSaid("the countdown numbers", pcall(b.cd.SetHideCountdownNumbers, b.cd, not big))
    if not big then return end
    local font = DebuffFont()
    if type(b.cd.SetCountdownFont) ~= "function" or not font then
        Once("debuffs: the game sets the number size")
    else
        DebuffSaid("the number font", pcall(b.cd.SetCountdownFont, b.cd, font))
    end
end

-- Button i's size, place and numbers for the rows as they are now (big: the 0.25.0 icons).
ArrangeDebuff = function(b, i, big)
    local size, gap, perRow = DebuffSpec()
    local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
    b.frame:SetSize(size, size)
    b.frame:ClearAllPoints()
    b.frame:SetPoint("BOTTOMLEFT", debuffs.room, "BOTTOMLEFT", col * (size + gap), row * (size + gap))
    DebuffNumbers(b, big)
end

-- Button i, made the first time it is needed.
local function DebuffButton(i)
    local b = debuffs.buttons[i]
    if b then return b end
    local f = CreateFrame("Frame", nil, debuffs.room)
    f:EnableMouse(false)
    local ground = f:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(f)
    ground:SetColorTexture(DEBUFF_GROUND[1], DEBUFF_GROUND[2], DEBUFF_GROUND[3], DEBUFF_GROUND[4])
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, f, "CooldownFrameTemplate")
    if not ok or type(cd) ~= "table" then ok, cd = pcall(CreateFrame, "Cooldown", nil, f) end
    if not ok or type(cd) ~= "table" or type(cd.SetCooldownFromDurationObject) ~= "function" then
        cd = nil
        Once("debuffs: no Cooldown frame on this client, the time left is not shown")
    else
        cd:EnableMouse(false)
    end
    -- The count over the sweep, at the bottom right.
    local top = CreateFrame("Frame", nil, f)
    top:SetAllPoints(f)
    top:SetFrameLevel(f:GetFrameLevel() + 2)
    top:EnableMouse(false)
    local count = top:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(count.SetFont, count, file, SlimText().count, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 1)
    count:SetJustifyH("RIGHT")
    count:SetText("")
    f:Hide()
    b = { frame = f, icon = icon, cd = cd, count = count }
    local _, _, _, _, big = DebuffSpec()
    ArrangeDebuff(b, i, big)
    debuffs.buttons[i] = b
    debuffs.list[i] = f
    return b
end

-- One of the game's aura calls raised (or is missing): its error once a session for each call,
-- shortened, so a call the game does not take this way is told apart from the restriction.
local DEBUFF_ERROR_LEN = 120
local readSaid = {} -- [what] = true: said this session
local function DebuffReadFailed(what, err)
    if readSaid[what] or not PE.debugOn then return end -- marked only once it is written
    readSaid[what] = true
    local text = err == nil and "the call is missing" or tostring(err)
    if #text > DEBUFF_ERROR_LEN then text = text:sub(1, DEBUFF_ERROR_LEN) .. "..." end
    Note("debuffs: " .. what .. " could not be read: " .. text)
end

---------------------------------------------------------------------------
-- 0.28.0 (spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md §2; option gameDebuffs "Debuffs
-- drawn by the game", Screen layout, More settings): the same icons drawn by the game's own aura
-- box, which keeps them in fights (our reads below go hidden then: "debuffs: hidden by the game").
-- Where the facts come from (A/ = Blizzard_AuraContainer/ of the forever branch):
--   * CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
--     (A/Blizzard_AuraContainer.xml:5, A/Blizzard_CustomAuraContainer.xml:5), then
--     SetEditModePreviewEnabled(false) (A/Blizzard_ManagedAuraContainer.lua:49; the template sets it
--     true, xml:10): Edit Mode shows no stand-in icons in our room.
--   * SetFlowLayoutAnchorPoint, SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, .Up),
--     SetFlowLayoutMaximumLineSize (A/Blizzard_AuraContainerFlowLayout.lua:19-63;
--     Blizzard_SharedXMLBase/AnchorUtil.lua:465-477).
--   * SetUnit (A/Blizzard_AuraContainer.lua:40); UpdateAllAuras (A/Blizzard_ManagedAuraContainer.lua:63:
--     one rebuild on the next frame), called at a target change as the game's TargetFrame does.
--   * AddAuraGroup(key, filter, options) (A/Blizzard_CustomAuraContainer.lua:286-328) with
--     maxFrameCount, sortMethod AuraContainerSortMethod.Default and sortDirection
--     AuraContainerSortDirection.Normal (A/Blizzard_AuraContainerShared.lua:40-57: the game's own
--     order), layout { elementSpacing, lineSpacing, elementWidth, elementHeight } (Shared.lua:155-165)
--     and initializeFrame. Added once: an addon cannot take a group away again. Later:
--     SetAuraGroupEnabled (:356), SetAuraGroupMaxFrameCount (:381), SetAuraGroupLayout (:409).
--   * The buttons come in batches of 10 (Shared.lua:105), the first made by AddAuraGroup;
--     initializeFrame runs once for each (A/Blizzard_AuraContainerFrameProviders.lua:75-80), and after
--     it the button is closed to addons while auras are secret (:82-86,
--     DenyTaintedAccessWhenAurasAreSecret). So a button's whole look is set there: SetIcon
--     (A/Blizzard_CustomAuraButton.lua:243), SetDurationCooldown (:159), SetApplicationCount (:87),
--     each given a region under the button; SetCancelAuraButtons(nil) and SetHideTooltipInCombat(true)
--     (A/Blizzard_AuraButton.lua:22, :66). EnableMouse(false) only out of a fight (not verified).
--   * After AddAuraGroup the box sizes itself with a secret size and forbids layout scripts
--     (A/Blizzard_CustomAuraContainer.lua:311-318): we never read its size and hang nothing on it.
--   * The box holds its own UNIT_AURA (A/Blizzard_AuraContainer.lua:146-159) and drops it while
--     hidden or disabled, so ours is not held while the box draws (the part's unitEvents).
-- With the option Off nothing of this is made or called. Refused (no such frame type, or an
-- error), our own icons stay, said once. We no longer know how many icons show: no "n shown" line.
---------------------------------------------------------------------------

local BOX_GROUP = "peDebuffs"
local BOX_KEY = KEY .. ":gameDebuffs" -- held for after a fight under the layout's name
local box = { frame = nil, refused = false, on = false, enabled = nil, size = nil, limit = nil, said = false }

-- The option gameDebuffs: On only when saved 1 (layout options, or the saved file before they load).
local function GameRowOn()
    local layout = PE.ControllerLayout
    local o = type(layout) == "table" and layout.opts or nil
    if type(o) ~= "table" then
        local db = PE.db
        o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    end
    return type(o) == "table" and o.gameDebuffs == 1
end

-- A button setting the game refused: the first one said, never swallowed.
local function BoxSaid(ok, err)
    if not ok and not box.said then
        box.said = true
        Note("debuffs: a button setting was refused: " .. tostring(err))
    end
    return ok
end

-- One button of the box, set up once as the game makes it: our ground, the picture, the sweep with
-- the game's numbers in our font, the count over it; no click to cancel, no tooltip in a fight, and
-- (out of a fight) no taps.
local function StyleBoxButton(b)
    local size = box.size
    BoxSaid(pcall(b.SetSize, b, size, size))
    local ground = b:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints(b)
    ground:SetColorTexture(DEBUFF_GROUND[1], DEBUFF_GROUND[2], DEBUFF_GROUND[3], DEBUFF_GROUND[4])
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    BoxSaid(pcall(b.SetIcon, b, icon))
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, b, "CooldownFrameTemplate")
    if ok and type(cd) == "table" then
        cd:EnableMouse(false)
        BoxSaid(pcall(cd.SetHideCountdownNumbers, cd, false))
        local font = DebuffFont()
        if type(cd.SetCountdownFont) == "function" and font then
            BoxSaid(pcall(cd.SetCountdownFont, cd, font))
        else
            Once("debuffs: the game sets the number size")
        end
        BoxSaid(pcall(b.SetDurationCooldown, b, cd))
    else
        BoxSaid(false, cd)
    end
    -- The count over the sweep, at the bottom right (as our own icons).
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints(b)
    top:SetFrameLevel(b:GetFrameLevel() + 2)
    top:EnableMouse(false)
    local count = top:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(count.SetFont, count, file, SlimText().count, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 1)
    count:SetJustifyH("RIGHT")
    BoxSaid(pcall(b.SetApplicationCount, b, count))
    BoxSaid(pcall(b.SetCancelAuraButtons, b, nil))
    BoxSaid(pcall(b.SetHideTooltipInCombat, b, true))
    if not PE:InCombat() then BoxSaid(pcall(b.EnableMouse, b, false)) end
end
local StyleBoxButtonWrapped = PE:Wrap(KEY, StyleBoxButton)

-- The box's layout for the icons as they are now (DebuffSpec, debuffs.limit from PlaceDebuffs).
local function BoxLayout(size, gap)
    return { elementSpacing = gap, lineSpacing = gap, elementWidth = size, elementHeight = size }
end

-- The box, made once, out of a fight, in our room; false when the game refused it (said once).
local function MakeBox()
    if box.frame then return true end
    if box.refused then return false end
    local size, gap, perRow = DebuffSpec()
    box.size, box.limit = size, debuffs.limit
    local ok, f = pcall(CreateFrame, "AuraContainer", nil, debuffs.room, "CustomAuraContainerTemplate")
    local err = f
    if ok and type(f) == "table" then
        ok, err = pcall(function()
            f:SetEditModePreviewEnabled(false)
            f:SetPoint("BOTTOMLEFT", debuffs.room, "BOTTOMLEFT", 0, 0)
            f:SetFlowLayoutAnchorPoint("BOTTOMLEFT")
            f:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Up)
            f:SetFlowLayoutMaximumLineSize(perRow * size + (perRow - 1) * gap)
            f:SetUnit("target")
            local sort = AuraContainerSortMethod
            local direction = AuraContainerSortDirection
            f:AddAuraGroup(BOX_GROUP, DEBUFF_FILTER, {
                maxFrameCount = debuffs.limit,
                -- (the enum members by string: the API audit would read ".Default" as a method)
                sortMethod = type(sort) == "table" and sort["Default"] or nil,
                sortDirection = type(direction) == "table" and direction["Normal"] or nil,
                layout = BoxLayout(size, gap),
                initializeFrame = StyleBoxButtonWrapped,
            })
        end)
    elseif ok then
        ok, err = false, "no frame"
    end
    if not ok then
        box.refused = true
        if type(f) == "table" then pcall(f.Hide, f) end
        Note("debuffs: the game's aura box was refused")
        local text = tostring(err)
        if #text > DEBUFF_ERROR_LEN then text = text:sub(1, DEBUFF_ERROR_LEN) .. "..." end
        Note("debuffs: the box's error: " .. text)
        return false
    end
    box.frame, box.enabled = f, true
    Note("debuffs: drawn by the game (" .. tostring(debuffs.limit) .. " icons, " .. tostring(size) .. ")")
    return true
end

-- The box's group on or off, only when that changes.
local function BoxEnable(on)
    if not box.frame or box.enabled == on then return end
    box.enabled = on
    DebuffSaid("the game's aura box", pcall(box.frame.SetAuraGroupEnabled, box.frame, BOX_GROUP, on))
end

-- The box shows the target's debuffs, or steps aside (the mode, Auto), as decided.
local function BoxRefresh()
    BoxEnable(not debuffs.hidden)
    if not debuffs.hidden then DebuffSaid("the game's aura box", pcall(box.frame.UpdateAllAuras, box.frame)) end
end

-- The option changed in a fight, or a start in a fight found no box yet: once the fight is over.
-- The line says which way it goes: to the game's box, or back to our own icons.
local function BoxWaits()
    if GameRowOn() then
        Note("debuffs: game container waits for the fight to end")
    else
        Note("debuffs: back to our own icons after the fight")
    end
    PE:RunOutOfCombat(BOX_KEY, function() RestartPart("debuffs") end)
end

-- Placed again by the layout (out of a fight): the box takes the number of icons and the layout as
-- they are now. Its buttons keep the size they were made with until a reload.
local function BoxPlaced()
    if not box.frame or PE:InCombat() then return end
    local size, gap, perRow = DebuffSpec()
    if box.limit == debuffs.limit and box.size == size then return end
    local f = box.frame
    DebuffSaid("the game's aura box", pcall(f.SetAuraGroupMaxFrameCount, f, BOX_GROUP, debuffs.limit))
    DebuffSaid("the game's aura box", pcall(f.SetAuraGroupLayout, f, BOX_GROUP, BoxLayout(size, gap)))
    DebuffSaid("the game's aura box", pcall(f.SetFlowLayoutMaximumLineSize, f, perRow * size + (perRow - 1) * gap))
    if box.size ~= size then Once("debuffs: the box's icons take the new size at the next reload") end
    box.limit, box.size = debuffs.limit, size
end

local function ClearTime(b)
    if b.cd then DebuffSaid("clearing the time", pcall(b.cd.Clear, b.cd)) end
end

-- One aura into a button; false when the game refused one of its calls.
local function FillDebuff(b, aura)
    local answered = true
    DebuffSaid("the picture", pcall(b.icon.SetTexture, b.icon, aura.icon))
    local id = aura.auraInstanceID
    local timed = false
    if b.cd and not Nothing(id) then
        local ok, object = Game(C_UnitAuras.GetAuraDuration, "target", id)
        if not ok then
            answered = false
            DebuffReadFailed("the time", object)
        elseif not Nothing(object) then
            timed = DebuffSaid("the time", pcall(b.cd.SetCooldownFromDurationObject, b.cd, object))
        end
    end
    if not timed then ClearTime(b) end
    local text = ""
    if not Nothing(id) then
        local ok, n = Game(C_UnitAuras.GetAuraApplicationDisplayCount, "target", id)
        if not ok then
            answered = false
            DebuffReadFailed("the count", n)
        elseif not Nothing(n) then
            text = n
        end
    end
    if not DebuffSaid("the count", pcall(b.count.SetText, b.count, text)) then b.count:SetText("") end
    b.frame:Show()
    return answered
end

-- Every button hidden and its sweep cleared (the part Off, or ours stepping back).
local function HideDebuffs()
    for _, b in ipairs(debuffs.buttons) do
        b.frame:Hide()
        ClearTime(b)
    end
    if box.on then BoxEnable(false) end -- 0.28.0: the game's box steps aside too
end

-- 0.26.0: a target's UNIT_AURA only marks the icons as changed; they are read once on the next
-- frame, however many came in between (several can come in one frame in a fight). The frame's
-- OnUpdate is set only while a read waits and is taken off before the read, so nothing ticks
-- otherwise. A new target or a start reads at once and drops the waiting read.
local auraLater          -- the frame for that one OnUpdate, made at the first UNIT_AURA
local auraWaiting = false

local function DropAuraRead()
    if auraWaiting and auraLater then auraLater:SetScript("OnUpdate", nil) end
    auraWaiting = false
end

local function ReadDebuffs()
    DropAuraRead()
    if box.on then return BoxRefresh() end -- 0.28.0: the game's box reads them itself
    if debuffs.hidden then -- Off, or Auto with the game's large row there: nothing is read
        HideDebuffs()
        debuffs.shown = nil
        return
    end
    local n, hidden = 0, false
    local api = C_UnitAuras
    local get = type(api) == "table" and api.GetAuraDataByIndex or nil
    if type(get) ~= "function" then
        Once("debuffs: this client has no C_UnitAuras.GetAuraDataByIndex, none shown")
    elseif TargetThere() then
        for i = 1, debuffs.limit do
            local ok, aura = pcall(get, "target", i, DEBUFF_FILTER)
            if not ok then
                hidden = true -- refused: none from here on
                DebuffReadFailed("the auras", aura)
                break
            end
            if Nothing(aura) then break end
            if IsSecret(aura) or type(aura) ~= "table" then
                hidden = true -- nothing in it can be read
                break
            end
            n = i
            if not FillDebuff(DebuffButton(i), aura) then hidden = true end
        end
    end
    for i = n + 1, #debuffs.buttons do
        local b = debuffs.buttons[i]
        b.frame:Hide()
        ClearTime(b)
    end
    if hidden then DebuffsHidden() end
    if debuffs.shown ~= n then
        debuffs.shown = n
        Note("debuffs: " .. n .. " shown")
    end
end

local AuraRead = PE:Wrap(KEY, function() ReadDebuffs() end)

local function AuraChanged()
    if auraWaiting then return end
    if not auraLater then auraLater = CreateFrame("Frame") end
    auraWaiting = true
    auraLater:SetScript("OnUpdate", AuraRead)
end

-- Whether the game's large timer row is in use, and why: true or false, and the reason's text
-- (the log line's part after "Auto, "). Any hidden or failed answer counts as not in use.
-- The three reads are each guarded; the call names stand in the text for the audit.
local function ManagerInUse()
    local ok, value = pcall(function() return C_CVar.GetCVar("cooldownViewerEnabled") end)
    if not ok or IsSecret(value) or value ~= "1" then return false, "Cooldown Manager off, ours show" end
    local ok2, available = pcall(function() return C_CooldownViewer.IsCooldownViewerAvailable() end)
    if not ok2 or IsSecret(available) or available ~= true then return false, "Cooldown Manager off, ours show" end
    local ok3, set = pcall(function()
        return C_CooldownViewer.GetCooldownViewerCategorySet(Enum.CooldownViewerCategory.Essential)
    end)
    if not ok3 or IsSecret(set) or type(set) ~= "table" or #set == 0 then return false, "large row empty, ours show" end
    return true, "Cooldown Manager on and its large row has " .. #set .. " spells, ours step back"
end

-- The mode (Plan.DebuffMode) and the game's row decide whether ours are hidden; each new decision
-- is said once.
local function DecideDebuffs()
    local plan = PE.LayoutPlan
    local layout = PE.ControllerLayout
    local opts = type(layout) == "table" and layout.opts or nil
    local mode = type(plan) == "table" and type(plan.DebuffMode) == "function" and plan.DebuffMode(opts) or 0
    local line
    if mode == 1 then
        debuffs.hidden, line = false, "debuffs: On"
    elseif mode == 2 then
        debuffs.hidden, line = true, "debuffs: Off"
    else
        -- Final review Important 2: ours step aside only for the game's large icons standing above
        -- the target (by side, not moved apart); otherwise ours show, whatever the manager holds.
        local above, why = false, "not placed"
        if type(plan) == "table" and type(plan.LargeAboveTarget) == "function" then above, why = plan.LargeAboveTarget(opts) end
        local inUse, reason
        if above then
            inUse, reason = ManagerInUse()
        elseif why == "moved" then
            inUse, reason = false, "the large timer icons are moved apart in Arrange, ours show"
        else
            inUse, reason = false, "the game's timers are not placed by the target, ours show"
        end
        debuffs.hidden, debuffs.reason, line = inUse, reason, "debuffs: Auto, " .. reason
    end
    if line ~= debuffs.decision then
        debuffs.decision = line
        Note(line)
    end
end

-- The icons shown or hidden as decided, and read when they show.
local function ApplyDebuffs()
    if debuffs.hidden then
        debuffs.room:Hide()
        HideDebuffs()
        debuffs.shown = nil
    else
        debuffs.room:Show()
        debuffs.shown = nil
        ReadDebuffs()
    end
end

-- A change that may move the decision (a game event, or the mode row): out of a fight at once, in
-- one held until PLAYER_REGEN_ENABLED.
local function DebuffsMayChange()
    if not debuffs.on then return end
    if PE:InCombat() then
        debuffs.pending = true
        return
    end
    debuffs.pending = false
    local was = debuffs.hidden
    DecideDebuffs()
    if debuffs.hidden ~= was then ApplyDebuffs() end
end

-- True while your debuffs show: ours (0.24.0 or 0.25.0) are on and not stepping back.
Marks["DebuffsShown"] = function()
    return debuffs.on == true and debuffs.hidden ~= true
end

-- The reason part of the log text for Auto, as last worked out ("" before it has been).
Marks["AutoReason"] = function()
    return debuffs.reason
end

-- The mode row changed (Controller layout): worked out again, out of a fight.
Marks["DebuffMode"] = function()
    DebuffsMayChange()
end

-- 0.28.0: the option gameDebuffs changed (Controller layout). The part starts again with the box or
-- with our own icons (its aura event follows), out of a fight; in one, once it is over.
Marks["GameDebuffs"] = function()
    if not debuffs.on then return end -- not running: its next start reads the option
    if PE:InCombat() then return BoxWaits() end
    RestartPart("debuffs")
end

Marks["Part"]({
    name = "debuffs",
    build = function(view)
        local target = view.bars.target
        -- On the target bar (it moves and hides with it), one level over it.
        local room = CreateFrame("Frame", nil, target.frame)
        room:SetFrameLevel(target.frame:GetFrameLevel() + 1)
        room:EnableMouse(false)
        room:Hide()
        debuffs.room, debuffs.bar = room, target.frame
        view.marks.debuffs = debuffs.list
    end,
    -- 0.28.0: before the events are held: the game's box (option gameDebuffs) or our own icons.
    -- The box is made the first time, out of a fight; in one, the start waits for its end.
    prepare = function()
        debuffs.useBox = false
        if not GameRowOn() or box.refused then return end
        if not box.frame then
            if PE:InCombat() then return BoxWaits() end
            PlaceDebuffs() -- the room's place and the number of icons first
            if not MakeBox() then return end
        end
        debuffs.useBox = true
    end,
    on = function()
        debuffs.shown, debuffs.hiddenSaid = nil, false
        debuffs.on, debuffs.pending, debuffs.decision = true, false, nil
        DecideDebuffs() -- also in a fight: nothing was decided before this start
        PlaceDebuffs()
        if debuffs.useBox then
            HideDebuffs() -- ours, from before the switch (before box.on, so the box's group is not switched off and on)
            box.on = true
            DebuffSaid("the game's aura box", pcall(box.frame.SetUnit, box.frame, "target"))
            Note("debuffs: game container on")
        end
        if debuffs.hidden then
            debuffs.room:Hide()
            HideDebuffs()
        else
            debuffs.room:Show()
            ReadDebuffs()
        end
    end,
    off = function()
        debuffs.on, debuffs.hidden, debuffs.pending = false, false, false
        DropAuraRead()
        debuffs.room:Hide()
        HideDebuffs()
        if box.on then -- 0.28.0: the game's box gets no unit and its group goes off
            box.on = false
            BoxEnable(false)
            DebuffSaid("the game's aura box", pcall(box.frame.SetUnit, box.frame, "none"))
            Note("debuffs: game container off")
        end
    end,
    -- Placed again by the layout (out of a fight): the timers' side may have changed.
    placed = function()
        local limit = debuffs.limit
        PlaceDebuffs()
        if box.on then return BoxPlaced() end
        if debuffs.limit ~= limit and not debuffs.hidden then ReadDebuffs() end
    end,
    -- 0.25.0: and the game's timers (Auto): their data, their switch, a fight's end.
    events = function()
        return { "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "COOLDOWN_VIEWER_DATA_LOADED", "CVAR_UPDATE",
            "PLAYER_REGEN_ENABLED" }
    end,
    -- 0.28.0: not while the game's box draws them (it holds its own).
    unitEvents = function()
        if debuffs.useBox then return {} end
        return { target = { "UNIT_AURA" } }
    end,
    onEvent = function(event, name)
        if event == "PLAYER_REGEN_DISABLED" then
            debuffs.hiddenSaid = false
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            if debuffs.pending then DebuffsMayChange() end
            return
        elseif event == "COOLDOWN_VIEWER_DATA_LOADED" then
            DebuffsMayChange()
            return
        elseif event == "CVAR_UPDATE" then
            -- The game's switch for its timers; the name compared in lower case (as LootSparkles.lua).
            if type(name) == "string" and not IsSecret(name) and name:lower() == "cooldownviewerenabled" then
                DebuffsMayChange()
            end
            return
        elseif event == "UNIT_AURA" then
            AuraChanged() -- read on the next frame
            return
        end
        ReadDebuffs()
    end,
})

---------------------------------------------------------------------------
-- 0.30.6 (spec docs/superpowers/specs/2026-12-22-0.30.6-walking-npcs-and-buff-row.md §3; option
-- petBuffs "Pet buffs", Screen layout, More settings, Off): the pet's buffs and debuffs, drawn by
-- the game's own aura box in the pet's four places right above the pet bar (Plan.PET_BUFFS, the
-- rectangle "pet buffs" of Plan.SlimRects). Built the way "Debuffs drawn by the game" builds its box
-- (the facts are listed there, above the debuffs' box): CustomAuraContainerTemplate, Edit Mode
-- preview off, a flow from the bottom left growing right, SetUnit("pet"), and two aura groups made
-- once: the debuffs first ("HARMFUL", a red edge on each button), then the buffs ("HELPFUL"), two of
-- each, so never more than four. A group's layout takes groupSpacing (CustomAuraContainerGroupLayoutDefaultOptions,
-- A/Blizzard_AuraContainerShared.lua:155-165), so the buffs go on in the same line after the debuffs.
--   * Made out of a fight only: at the first start of the slim bars with the row On, or when the row
--     is turned On; in a fight that waits for its end. With the row Off nothing is made, called or
--     registered.
--   * The box hangs on a room of ours on the pet bar, which the slim bars hide while there is no pet
--     (SlimBars.lua, RefreshPet): the box goes with it, and drops its own UNIT_AURA while hidden
--     (A/Blizzard_AuraContainer.lua:146-159). It reads the auras again itself when it shows
--     (OnShow_Intrinsic, :114-117). On UNIT_PET for the player (a new pet without the bar hiding)
--     we ask it once more (UpdateAllAuras). Nothing of the pet is read by us, in a fight or out.
--   * The countdown numbers are left off (the places are 21 across); the sweep shows the time.
---------------------------------------------------------------------------

-- (A function of its own: the file's main chunk is at Lua's limit of 200 locals.)
;(function()
local PET_GROUPS = {
    { key = "pePetDebuffs", filter = "HARMFUL", ground = { 0.8, 0.1, 0.1, 1 } }, -- the red edge
    { key = "pePetBuffs", filter = "HELPFUL", ground = DEBUFF_GROUND },
}
local PET_EACH = 2 -- buttons per group: 2 debuffs and 2 buffs fill the four places at most
local PET_KEY = KEY .. ":petBuffs" -- held for after a fight
local pets = { room = nil, bar = nil, frame = nil, refused = false, on = false, useBox = false, said = false }

-- The option petBuffs: On only when saved 1 (layout options, or the saved file before they load).
local function PetRowOn()
    local layout = PE.ControllerLayout
    local o = type(layout) == "table" and layout.opts or nil
    if type(o) ~= "table" then
        local db = PE.db
        o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    end
    return type(o) == "table" and o.petBuffs == 1
end

-- A call the game refused: the first one said, never swallowed.
local function PetSaid(ok, err)
    if not ok and not pets.said then
        pets.said = true
        Note("pet buffs: a call was refused: " .. tostring(err))
    end
    return ok
end

-- The places' size and gap, and the four places' width (Plan.PET_BUFFS).
local function PetSpec()
    local plan = PE.LayoutPlan
    local P = type(plan) == "table" and plan.PET_BUFFS or { n = 4, size = 21, gap = 3 }
    return P.size, P.gap, P.n * P.size + (P.n - 1) * P.gap
end

-- One button, set up once as the game makes it (as StyleBoxButton): ground (red for a debuff), the
-- picture, the sweep without numbers, the count; no click to cancel, no tooltip in a fight, and (out
-- of a fight) no taps.
local function StylePetButton(b, ground)
    local size = PetSpec()
    PetSaid(pcall(b.SetSize, b, size, size))
    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(b)
    back:SetColorTexture(ground[1], ground[2], ground[3], ground[4])
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    PetSaid(pcall(b.SetIcon, b, icon))
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, b, "CooldownFrameTemplate")
    if ok and type(cd) == "table" then
        cd:EnableMouse(false)
        PetSaid(pcall(cd.SetHideCountdownNumbers, cd, true))
        PetSaid(pcall(b.SetDurationCooldown, b, cd))
    else
        PetSaid(false, cd)
    end
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints(b)
    top:SetFrameLevel(b:GetFrameLevel() + 2)
    top:EnableMouse(false)
    local count = top:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local file = (type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
    pcall(count.SetFont, count, file, SlimText().count, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 1)
    count:SetJustifyH("RIGHT")
    PetSaid(pcall(b.SetApplicationCount, b, count))
    PetSaid(pcall(b.SetCancelAuraButtons, b, nil))
    PetSaid(pcall(b.SetHideTooltipInCombat, b, true))
    if not PE:InCombat() then PetSaid(pcall(b.EnableMouse, b, false)) end
end
local PET_STYLES = {}
for i, g in ipairs(PET_GROUPS) do
    local ground = g.ground
    PET_STYLES[i] = PE:Wrap(KEY, function(b) StylePetButton(b, ground) end)
end

-- The room on the pet bar at the plan's spot, and "pet buffs at x, y" (x from the screen's left
-- edge, as the tracked buff icons' line) when it moved.
local function PlacePets()
    local plan = PE.LayoutPlan
    local layout = PE.ControllerLayout
    local opts = type(layout) == "table" and layout.opts or nil
    local rects = plan.SlimRects(opts)
    local q, bar = rects["pet buffs"], rects["pet bar"]
    local size, _, width = PetSpec()
    local f = pets.room
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", pets.bar, "BOTTOMLEFT", q[1] - bar[1], q[2] - bar[2])
    f:SetSize(width, size)
    local half = type(plan.SCREEN) == "table" and plan.SCREEN.w / 2 or 0
    local x = q[1] + half
    local line = "pet buffs at " .. (x == math.floor(x) and tostring(x) or string.format("%.1f", x)) .. ", "
        .. tostring(q[2]) .. " (four places of " .. tostring(size) .. ", debuffs first)"
    if line ~= pets.placedSaid then
        pets.placedSaid = line
        Note(line)
    end
end

-- The box, made once, out of a fight, in the room; false when the game refused it (said once).
local function MakePetBox()
    if pets.frame then return true end
    if pets.refused then return false end
    local size, gap, width = PetSpec()
    local ok, f = pcall(CreateFrame, "AuraContainer", nil, pets.room, "CustomAuraContainerTemplate")
    local err = f
    if ok and type(f) == "table" then
        ok, err = pcall(function()
            f:SetEditModePreviewEnabled(false)
            f:SetPoint("BOTTOMLEFT", pets.room, "BOTTOMLEFT", 0, 0)
            f:SetFlowLayoutAnchorPoint("BOTTOMLEFT")
            f:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Up)
            f:SetFlowLayoutMaximumLineSize(width)
            f:SetUnit("pet")
            local sort = AuraContainerSortMethod
            local direction = AuraContainerSortDirection
            for i, g in ipairs(PET_GROUPS) do
                f:AddAuraGroup(g.key, g.filter, {
                    maxFrameCount = PET_EACH,
                    sortMethod = type(sort) == "table" and sort["Default"] or nil,
                    sortDirection = type(direction) == "table" and direction["Normal"] or nil,
                    layout = { elementSpacing = gap, lineSpacing = gap, groupSpacing = gap, elementWidth = size,
                        elementHeight = size },
                    initializeFrame = PET_STYLES[i],
                })
            end
        end)
    elseif ok then
        ok, err = false, "no frame"
    end
    if not ok then
        pets.refused = true
        if type(f) == "table" then pcall(f.Hide, f) end
        local text = tostring(err)
        if #text > DEBUFF_ERROR_LEN then text = text:sub(1, DEBUFF_ERROR_LEN) .. "..." end
        Note("pet buffs: the game's aura box was refused: " .. text)
        return false
    end
    pets.frame = f
    Note("pet buffs: drawn by the game (" .. tostring(PET_EACH) .. " debuffs and " .. tostring(PET_EACH) .. " buffs at most)")
    return true
end

-- Both groups on or off.
local function PetGroups(on)
    for _, g in ipairs(PET_GROUPS) do
        PetSaid(pcall(pets.frame.SetAuraGroupEnabled, pets.frame, g.key, on))
    end
end

-- The row changed in a fight, or a start in a fight found no box yet: once the fight is over.
local function PetWaits()
    Note(PetRowOn() and "pet buffs: wait for the fight to end" or "pet buffs: off after the fight")
    PE:RunOutOfCombat(PET_KEY, function() RestartPart("petBuffs") end)
end

-- The row Pet buffs changed (Controller layout): the part starts again out of a fight.
Marks["PetBuffs"] = function()
    if not started then return end -- not running: its next start reads the option
    if PE:InCombat() then return PetWaits() end
    RestartPart("petBuffs")
end

Marks["Part"]({
    name = "petBuffs",
    -- Nothing is made here: with the row Off nothing of this exists (prepare makes it).
    build = function() end,
    prepare = function(view)
        pets.useBox = false
        if not PetRowOn() or pets.refused then return end
        if not pets.frame then
            if PE:InCombat() then return PetWaits() end
            if not pets.room then
                local bar = view.bars.pet
                local room = CreateFrame("Frame", nil, bar.frame)
                room:SetFrameLevel(bar.frame:GetFrameLevel() + 1)
                room:EnableMouse(false)
                room:Hide()
                pets.room, pets.bar = room, bar.frame
            end
            PlacePets()
            if not MakePetBox() then return end
        end
        pets.useBox = true
    end,
    on = function()
        if not pets.useBox then return end
        PlacePets()
        pets.on = true
        PetGroups(true)
        pets.room:Show()
        Note("pet buffs: game container on")
    end,
    off = function()
        if not pets.on then return end
        pets.on = false
        pets.room:Hide()
        PetGroups(false)
        Note("pet buffs: game container off")
    end,
    -- Placed again by the layout (out of a fight): a moved player bar, a new Spell panel size.
    placed = function()
        if pets.on then PlacePets() end
    end,
    unitEvents = function()
        if pets.useBox then return { player = { "UNIT_PET" } } end
        return {}
    end,
    onEvent = function(event)
        if event == "UNIT_PET" and pets.on then PetSaid(pcall(pets.frame.UpdateAllAuras, pets.frame)) end
    end,
})
end)()
