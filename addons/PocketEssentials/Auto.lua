-- Pocket Essentials: the shared guard for features that act without a button press (0.30.0,
-- spec 2026-12-17-0.30.0-automation-and-backlog.md, "Automation rules"; PRD.md, "Automation rules").
--
-- Every automation asks this file before it touches the game:
--   Auto.CanAct()               false in a fight or while the game's combat restriction is on.
--   Auto.Call(mod, key, fn, ...) runs one game call safely, once. It does not run it when the
--                               key was refused before, when fn is not a function or when
--                               Auto.CanAct() is false. If the game blocked or forbade an action
--                               while fn ran (PE.blockedSerial went up), the key is remembered as
--                               refused and one chat line says so.
--   Auto.Refused(key) / Auto.MarkRefused(key)
--                               the memory, in the saved settings (PE.db.autoRefused[key] = the
--                               addon's version). An entry from another version does not count; Core.lua
--                               drops those at load, so a new version tries again.
--   Auto.RefusedText(key)       the words a settings row shows for a refused key, or nil.
--   Auto.Say(mod, text)         one chat line. Auto.Why(mod, tag, text): one debug line, only
--                               while the log is on, saying why the automation did or did not act.
-- No player names go into text passed to Why or Say.
local _, PE = ...

local Auto = {}
PE.Auto = Auto

local NEUTRAL_LABEL = "Pocket Essentials"
local sessionRefused = {} -- refusals kept for this session when the addon's version cannot be read
local REFUSED_TEXT = "Stopped: the game refused it. It tries again after the next Pocket Essentials update."

function Auto.CanAct()
    return not (PE:InCombat() or PE:CombatRestricted())
end

function Auto.Refused(key)
    local db = PE.db
    if type(key) ~= "string" then return false end
    if sessionRefused[key] then return true end
    if not db or type(db.autoRefused) ~= "table" then return false end
    local seen = db.autoRefused[key]
    local version = PE.AddonVersion()
    return type(seen) == "string" and version ~= nil and seen == version
end

function Auto.MarkRefused(key)
    local db = PE.db
    local version = PE.AddonVersion()
    if type(key) ~= "string" then return end
    sessionRefused[key] = true
    if not db or not version then return end
    if type(db.autoRefused) ~= "table" then db.autoRefused = {} end
    db.autoRefused[key] = version
end

function Auto.RefusedText(key)
    if Auto.Refused(key) then return REFUSED_TEXT end
    return nil
end

function Auto.Say(mod, text)
    if mod and type(mod.Print) == "function" then mod:Print(text) else PE:Print(text) end
end

function Auto.Why(mod, tag, text)
    if not PE.debugOn then return end
    PE:Debug(mod and mod.key or "auto", tostring(tag) .. ": " .. tostring(text))
end

function Auto.Call(mod, key, fn, ...)
    if type(fn) ~= "function" or Auto.Refused(key) or not Auto.CanAct() then return false end
    local before = PE.blockedSerial
    local wasCalling = PE.autoCalling
    PE.autoCalling = true -- Core.lua leaves its own chat line out of a block we caused
    local ok, result = pcall(fn, ...)
    PE.autoCalling = wasCalling
    if PE.blockedSerial ~= before then
        Auto.MarkRefused(key)
        -- Debug line only: what the game blocked (Core.lua's block record), so a refusal caused by
        -- something else that ran inside the call can be told apart in the log.
        if PE.debugOn then
            local block = PE.lastBlock
            local what = "what the game blocked is not known"
            if type(block) == "table" and block.serial == PE.blockedSerial and type(block.func) == "string" then
                what = "the game " .. tostring(block.kind) .. " " .. block.func
            end
            Auto.Why(mod, "auto", "refused (" .. tostring(key) .. "): " .. what)
        end
        local label = mod and (mod.label or mod.key) or NEUTRAL_LABEL
        Auto.Say(mod, label .. ": the game does not allow this here.")
        return false
    end
    if not ok then
        PE:LogError(mod and mod.key or "auto", result)
        return false
    end
    return true, result
end
