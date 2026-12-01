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
--                          off()        hides it and gives back what it changed on our bars
--                          events     { event, ... } and unitEvents { [unit] = { event, ... } }:
--                                     held only while the part is on
--                          onEvent(event, ...)
--                        view is PE.SlimBars.view. Each part has its own listening frame.
--   Marks.Start()        called by SlimBars.lua at the end of a start: every part whose row is
--                        On and whose class fits is built (once) and switched on.
--   Marks.Stop()         called by SlimBars.lua when the bars stop: every part's events are
--                        dropped and off() runs.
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

local function StopPart(part)
    if not part.active then return end
    part.active = false
    Drop(part)
    part.off()
end

-- StartPart or StopPart through PE:Safe: an error in our own bookkeeping (making the frame,
-- registering) goes to the error log and counts as one of the part's errors; the other parts go on.
local function RunPart(fn, part)
    if PE:Safe(KEY, fn, part) ~= true then Failed(part) end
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

Marks["Stop"] = function()
    started = false
    for _, part in ipairs(parts) do RunPart(StopPart, part) end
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
