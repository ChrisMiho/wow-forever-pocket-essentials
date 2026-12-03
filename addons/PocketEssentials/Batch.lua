local ADDON_NAME, PE = ...

-- Pocket Essentials: the 0.22.0 batch rows (PE.Batch).
-- Spec: docs/superpowers/specs/2026-11-27-0.22.0-parked-batch.md, "How the batch is made safe
-- to test".
--
-- Every new part of the batch has one switch, Off until it is turned on. The switches are
-- saved in the Controller layout's own options (PE.db.options.ctrlLayout), so no new saved
-- table is made. This file only keeps the list of switches, reads them, tells the parts when
-- one changes, and writes the one line at login that says which are On. It draws nothing,
-- listens for no game event and makes no game call.

local Batch = {}
PE.Batch = Batch

Batch.VERSION = "0.22.0"

-- In the order of the spec. reload: the part counts from the next reload.
Batch.ROWS = {
    { key = "b22Empty", label = "Empty slots, clean", reload = false },
    { key = "b22Arrows", label = "Menu arrows, always", reload = false },
    { key = "b22Dpad", label = "D-pad moves by direction", reload = false },
    { key = "b22Strip", label = "Map name strip, tidy", reload = false },
    { key = "b22Marks", label = "Round and square pictures", reload = false },
    { key = "b22Menu", label = "Target menu above the tooltip", reload = true },
    { key = "b22More", label = "Arrange: cast bar and focus frame", reload = true },
    { key = "b22Timers", label = "Place the game's timers", reload = true },
    { key = "b22OwnLayout", label = "A layout for each character", reload = true },
    { key = "b22Panels", label = "Large spell panels, whole", reload = true },
    { key = "b22Mount", label = "Mount square, live", reload = false },
}

-- 0.23.0: three more rows, under their own heading, Off until tried on the device.
Batch.VERSION23 = "0.23.0"
Batch.ROWS23 = {
    { key = "b23Options", label = "Entry in the game's options", reload = true },
    { key = "b23Wheels", label = "Spell wheels inside the screen", reload = true },
    { key = "b23Rest", label = "Resting zzz", reload = false },
}

-- 0.24.0 (spec 2026-11-30-0.24.0-batch.md): fourteen more rows, under their own heading, Off until
-- tried on the device. The marks' rows (b24Combo to b24Debuffs) only draw on the slim bars
-- (SlimMarks.lua).
Batch.VERSION24 = "0.24.0"
Batch.ROWS24 = {
    { key = "b24Questie", label = "QuestieDB warning", reload = false },
    { key = "b24Combo", label = "Combo points", reload = false },
    { key = "b24Happy", label = "Pet happiness", reload = false },
    { key = "b24Aggro", label = "Aggro edge", reload = false },
    { key = "b24Elite", label = "Elite, rare and level colour", reload = false },
    { key = "b24PvP", label = "PvP flag", reload = false },
    { key = "b24Marks", label = "Raid marker, quest boss, Dead", reload = false },
    { key = "b24Cast", label = "Cast bar icon and shield", reload = false },
    { key = "b24PetPower", label = "Pet power and attacking", reload = false },
    { key = "b24Totems", label = "Totems", reload = false },
    { key = "b24States", label = "In combat and other states", reload = false },
    { key = "b24Debuffs", label = "Your debuffs on the target", reload = false },
    { key = "b24BarsHigh", label = "The game's bars above the map", reload = true },
    { key = "b24StepAside", label = "Step aside without the Gamepad UI", reload = false },
}

-- 0.25.0 (spec 2026-12-03-0.25.0-layout.md): nine more rows, under their own heading, Off until
-- tried on the device. Text at 16 and Marks at 16 rebuild frames already made, so they count from
-- the next reload.
Batch.VERSION25 = "0.25.0"
Batch.ROWS25 = {
    { key = "b25Party", label = "Teammate boxes", reload = false },
    { key = "b25Raid", label = "Raid frames in the top corner", reload = false },
    { key = "b25Timers", label = "Timers by side", reload = false },
    { key = "b25Debuffs", label = "Your debuffs: bigger, with numbers", reload = false },
    { key = "b25Quests", label = "Quest list off, quest timer", reload = false },
    { key = "b25Map", label = "Map size", reload = false },
    { key = "b25Text", label = "Text at 16", reload = true },
    { key = "b25Marks", label = "Marks at 16", reload = true },
    { key = "b25ChatFight", label = "Chat in a fight", reload = false },
}

local listeners = {} -- [key] = { fn, ... }

local function Saved()
    local db = PE.db
    local options = type(db) == "table" and db.options
    local saved = type(options) == "table" and options.ctrlLayout
    return type(saved) == "table" and saved or nil
end

-- True only when that row is saved On (1). False before the saved table exists.
function Batch.On(key)
    local saved = Saved()
    return saved ~= nil and saved[key] == 1
end

-- fn(on) is called when the row changes. Several may listen to one row.
function Batch.Listen(key, fn)
    if type(key) ~= "string" or type(fn) ~= "function" then return end
    local list = listeners[key]
    if not list then
        list = {}
        listeners[key] = list
    end
    list[#list + 1] = fn
end

-- Tells the listeners of one row its value now.
function Batch.Changed(key)
    local list = listeners[key]
    if not list then return end
    local on = Batch.On(key)
    for _, fn in ipairs(list) do PE:Safe("batch", fn, on) end
end

-- "Turn all on" and "Turn all off": sets every row of the list (Batch.ROWS when rows is nil),
-- then tells the rows that changed.
function Batch.SetAll(on, rows)
    local saved = Saved()
    if not saved then return end
    local value = on and 1 or 0
    local changed = {}
    for _, row in ipairs(rows or Batch.ROWS) do
        if saved[row.key] ~= value then changed[#changed + 1] = row.key end
        saved[row.key] = value
    end
    for _, key in ipairs(changed) do Batch.Changed(key) end
end

-- The login line: every row of a list and whether it is On, in table order.
local function LineOf(version, rows)
    local parts = {}
    for _, row in ipairs(rows) do
        parts[#parts + 1] = row.key .. "=" .. (Batch.On(row.key) and "on" or "off")
    end
    return "batch: " .. version .. " rows: " .. table.concat(parts, " ")
end

function Batch.Line() return LineOf(Batch.VERSION, Batch.ROWS) end

function Batch.Line23() return LineOf(Batch.VERSION23, Batch.ROWS23) end

-- 214 characters with the fourteen rows, longer than a debug line: Core.lua writes it with a
-- limit of its own (DebugBatchLine).
function Batch.Line24() return LineOf(Batch.VERSION24, Batch.ROWS24) end

-- 0.25.0: the fourth line, written with the same limit (DebugBatchLine).
function Batch.Line25() return LineOf(Batch.VERSION25, Batch.ROWS25) end
