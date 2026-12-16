local ADDON_NAME, PE = ...

-- Pocket Essentials: the switches kept from the 0.22.0 batch (PE.Batch).
-- Spec: docs/superpowers/specs/2026-11-27-0.22.0-parked-batch.md, "How the batch is made safe
-- to test".
--
-- The four switches that are still settings are saved in the Controller layout's own options
-- (PE.db.options.ctrlLayout), so no new saved table is made. This file reads them and tells the
-- parts when one changes. It draws nothing, listens for no game event and makes no game call.

local Batch = {}
PE.Batch = Batch

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, Part A): the rows are folded in. Four keep a row of
-- their own on the Screen layout tab (ControllerLayout.lua): b25Party, b25Quests, b22Timers and
-- b24StepAside. 0.29.0: every other switch is gone from the code; Core.lua drops their saved
-- values at load.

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
