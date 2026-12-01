local ADDON_NAME, PE = ...

-- The slim bars' marks (0.24.0, spec docs/superpowers/specs/2026-11-30-0.24.0-batch.md, items 2
-- to 12): what the game's own unit frames showed and our slim bars (SlimBars.lua) lost, drawn on
-- our own bars. Each mark is a part with its own row (Batch.lua, Off by default) and its spot on
-- the plan (ControllerLayout.lua, Plan.MARKS and Plan.SlimRects).
--
-- This file is the frame the parts hang on:
--   Marks.Part(def)      registers one part (at load). def:
--                          row        its row in Batch.lua ("b24Combo")
--                          classes    nil (every class) or { ROGUE = true, ... }: the classes
--                                     that can use it; for any other class nothing is made
--                          build(view)  makes its frames, once, the first time it starts
--                          on(view)     shows it and reads the game's state
--                          off(keepGuards)  hides it and gives back what it changed on our bars
--                                     (keepGuards: leave its tap guard up, see Marks.Stop)
--                          events     { event, ... } and unitEvents { [unit] = { event, ... } }:
--                                     held only while the part is on
--                          onEvent(event, ...)
--                          placed()     optional: place its tap guard again (Marks.Placed)
--                          guardsDown() optional: take its tap guard down (Marks.GuardsDown)
--                        view is PE.SlimBars.view. Each part has its own listening frame.
--   Marks.Start()        called by SlimBars.lua at the end of a start: every part whose row is
--                        On and whose class fits is built (once) and switched on.
--   Marks.Stop(keepGuards)  called by SlimBars.lua when the bars stop: every part's events are
--                        dropped and off() runs; keepGuards while the game's frames stay invisible.
--   Marks.Placed()       called by SlimBars.lua each time it placed its tap guards.
--   Marks.GuardsDown()   called by SlimBars.lua when it takes its tap guards down.
--   Marks.Word(unit)     a word for the health number ("Dead", "Ghost", "Unconscious") or nil.
--   Marks.Colour(unit, c)  the colour for the health fill, or c as it came.
--
-- The rules (spec, "How it is built and tested", 4 to 6):
--   * Only while Slim bars run. With Slim bars off the game's own frames show all of this; a row
--     turned On then does nothing and says so once.
--   * Nothing is made while a row is Off: no frame, no event, no game call. A part's frames are
--     built the first time its row is On with Slim bars running, and its events are registered
--     only while it is on. The class is read only when a part for some classes is to start.
--   * Every handler runs through PE:Wrap, and our own start and stop of a part through PE:Safe;
--     the third error in one part stops that part for the session (the other parts go on).
--     SlimBars.lua calls Start, Stop, Word and Colour through PE:Safe too, so every error lands
--     in the error log.
--   * A mark row saved On in a session where Slim bars does not start says so once at login.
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

local function RowOn(row)
    local batch = PE.Batch
    return type(batch) == "table" and type(batch.On) == "function" and batch.On(row) == true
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
    Once(part.def.row .. ": not for a " .. cls .. ", nothing made")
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
    Note(part.def.row .. ": turned off after " .. part.errors .. " errors")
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
    for _, event in ipairs(type(def.events) == "table" and def.events or {}) do
        local ok, err = pcall(f.RegisterEvent, f, event)
        if not ok then Once(def.row .. ": the event " .. tostring(event) .. " could not be registered: " .. tostring(err)) end
    end
    -- One call per event with all of its units, in a fixed order.
    local unitEvents = type(def.unitEvents) == "table" and def.unitEvents or {}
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
        if not ok then Once(def.row .. ": the event " .. tostring(event) .. " could not be registered: " .. tostring(err)) end
    end
end

local function StartPart(part)
    if part.dead or part.active or not started or not RowOn(part.def.row) or not Fits(part) then return end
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
    if type(def) ~= "table" or type(def.row) ~= "string" then return false end
    local part = { def = def, errors = 0 }
    part.build = Guarded(part, def.build)
    part.on = Guarded(part, def.on)
    part.off = Guarded(part, def.off)
    part.placed = Guarded(part, def.placed)
    part.guardsDown = Guarded(part, def.guardsDown)
    local onEvent = def.onEvent
    part.onEvent = Guarded(part, function(_, event, ...)
        if part.active and type(onEvent) == "function" then onEvent(event, ...) end
    end)
    parts[#parts + 1] = part
    local batch = PE.Batch
    if type(batch) == "table" and type(batch.Listen) == "function" then
        batch.Listen(def.row, function(on)
            if part.dead then return end
            if not started then
                if on then Once(def.row .. ": Slim bars is off, the game's own frame shows it") end
                return
            end
            RunPart(on and StartPart or StopPart, part)
        end)
    end
    if started then RunPart(StartPart, part) end
    return true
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

-- The rows of the marks (spec items 2 to 12). Once a login, after the features have started: each
-- of them that is On while Slim bars is not running and will not start this session says so (a
-- row that does nothing says why). Reads the saved rows and the switches only; no game call. When
-- Slim bars is to start but has not yet (a fight, a placement still to come), the slim bars' own
-- lines say why, and the row's line comes with its first change.
local MARK_ROWS = { "b24Combo", "b24Happy", "b24Aggro", "b24Elite", "b24PvP", "b24Marks", "b24Cast", "b24PetPower",
    "b24Totems", "b24States", "b24Debuffs" }
Marks.ROWS = MARK_ROWS

local function SlimComing()
    local slim = PE.SlimBars
    local running = type(slim) == "table" and type(slim["Running"]) == "function" and slim["Running"]() == true
    if running then return true end
    local layout = PE.ControllerLayout
    local opts = type(layout) == "table" and layout.opts or nil
    return type(opts) == "table" and opts.slim == 1 and PE:GetModuleState("ctrlLayout") == "on"
end

if type(PE.OnLogin) == "function" then
    PE:OnLogin(function()
        if not PE.debugOn or started or SlimComing() then return end
        for _, row in ipairs(MARK_ROWS) do
            if RowOn(row) then Once(row .. ": Slim bars is off, the game's own frame shows it") end
        end
    end)
end

-- Answer at once, with no game call, while their rows are Off. The marks that use them fill
-- them in (rows b24Marks and b24States for the word, b24Elite and b24States for the colour).
Marks["Word"] = function(unit)
    if not (RowOn("b24Marks") or RowOn("b24States")) then return nil end
    return nil
end

Marks["Colour"] = function(unit, c)
    if not (RowOn("b24Elite") or RowOn("b24States")) then return c end
    return c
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
--     one is documented as protected (:281) and is never called here. The game counts the time.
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

-- One of the game's functions: true and its answers, or false (missing, or it raised).
local function Game(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

---------------------------------------------------------------------------
-- Pet happiness (row b24Happy): a hunter's pet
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
    row = "b24Happy",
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
-- Pet power and the attack pulse (row b24PetPower): a hunter's or a warlock's pet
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
    pcall(strip.SetMinMaxValues, strip, 0, most)
    pcall(strip.SetValue, strip, now)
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
    row = "b24PetPower",
    classes = { HUNTER = true, WARLOCK = true },
    build = function(view)
        local M, pet = MarksPlan(), view.bars.pet
        local frame = pet.frame
        local level = pet.health:GetFrameLevel()
        -- The strip: inside the pet bar's bottom, above its 1-unit line, over the health fill and
        -- over the pulse's edge.
        local strip = CreateFrame("StatusBar", nil, frame)
        strip:SetFrameLevel(level + 2)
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
        glowFrame:SetFrameLevel(level + 1)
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
-- Totems and the tap guard over the game's totem buttons (row b24Totems): a shaman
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

local function ReadTotems()
    local up, hidden = 0, false
    for i, slot in ipairs(totems.slots) do
        local ok, have, _, _, _, icon = Game(GetTotemInfo, i)
        if not ok or IsSecret(have) then
            hidden = true -- the slot is left as it was
        elseif have == true then
            up = up + 1
            slot.frame:SetAlpha(1)
            pcall(slot.icon.SetTexture, slot.icon, icon)
            -- The game's duration object straight into our Cooldown, as FaceBars.lua does (it may
            -- be a hidden value; only a plain nil is not passed).
            local set = false
            if slot.cd then
                local okDur, object = Game(GetTotemDuration, i)
                if okDur and (IsSecret(object) or object ~= nil) then
                    set = pcall(slot.cd.SetCooldownFromDurationObject, slot.cd, object)
                end
            end
            if not set then
                if slot.cd then pcall(slot.cd.Clear, slot.cd) end
                Once("totems: a totem's time could not be shown")
            end
        else
            EmptySlot(slot)
        end
    end
    if hidden then
        Once("totems: hidden by the game")
    elseif totems.up ~= up then
        totems.up = up
        Note("totems: " .. up .. " up")
    end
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
    row = "b24Totems",
    classes = { SHAMAN = true },
    build = function(view)
        local M, pet = MarksPlan(), view.bars.pet
        local T = M.totems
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
