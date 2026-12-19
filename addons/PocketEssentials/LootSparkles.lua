local ADDON_NAME, PE = ...

-- Loot sparkles: keeps the game's sparkle on things you can loot or use, even
-- on the lowest graphics.
--
-- What the game does (World of Warcraft: Forever interface source):
--   * The graphics menu has an outline setting, graphicsOutlineMode and
--     raidGraphicsOutlineMode (Blizzard_Settings_Shared/Mainline/
--     GraphicsOverrides.lua:16-18, :46-48), whose lowest choice is "Disabled"
--     (Blizzard_SettingsDefinitions_Shared/Graphics.lua:236-243).
--   * Picking a graphics preset (graphicsQuality, raidGraphicsQuality,
--     GraphicsOverrides.lua:6, :36) writes every child setting of that preset
--     in turn (Graphics.lua:1218-1227), so one preset change rewrites many
--     settings.
--   * Every setting the game changes is announced with CVAR_UPDATE (name,
--     value), at once, inside the write (ConsoleDocumentation.lua:174-183,
--     SynchronousEvent).
--   * The engine has one more setting that is not in the interface source:
--     outlineModeShowLootEffectWhenDisabled. At 1, things you can interact
--     with sparkle when the outline is off; low presets leave it at 0.
--
-- What this feature does:
--   * On: the setting's own value is kept once in the feature's options
--     ("previous"), then the setting is made 1. It is checked again whenever
--     CVAR_UPDATE names a graphics preset, an outline setting or this setting
--     itself (compared in lower case; a hidden name is not compared, it just
--     means "check"), and at login while saved on. Only a value other than 1
--     is written.
--   * Off: "previous" (or 0) goes back, then "previous" is cleared. The game
--     only drops the sparkle at a full restart (a reload is not enough), so
--     the card says so and no reload is asked for.
--   * Saved off with "previous" still kept (switched off in a fight, then a
--     reload before it ended): the value goes back at the next login.
--   * No write in a fight (InCombatLockdown, RestrictedActionsDocumentation
--     .lua:45): PE:RunOutOfCombat holds it until the fight ends. One key, so
--     the last wish (on or off) is the one that runs.
--   * Reads and writes go through C_CVar.GetCVar / C_CVar.SetCVar in pcall
--     (CVarDocumentation.lua:20-33, :131-148). On a client without the
--     setting the read gives nothing and the write does nothing.
--   * Nothing of ours ticks: no frame, no timer, no per-frame script. Its one
--     event exists only while the feature is on.

local type, pcall, tostring = type, pcall, tostring

local KEY = "sparkles"
local CVAR = "outlineModeShowLootEffectWhenDisabled"
local WANT = "1"
local OFF_VALUE = "0"
local WRITE_KEY = "sparkles:setting" -- one queue slot for the held write, on or off

local TEXT_ON = "Things you can loot or use sparkle instead of showing an outline."
local TEXT_RESTART = "Fully restart the game to remove the sparkles."

-- The names that may have changed the setting, in lower case.
local WATCH = {
    [CVAR:lower()] = true,
    graphicsquality = true,
    raidgraphicsquality = true,
    graphicsoutlinemode = true,
    raidgraphicsoutlinemode = true,
}

local mod
local on = false            -- between OnEnable and OnDisable (mod:IsEnabled is false inside OnEnable)
local touched = false       -- this session it was on, or a kept value was put back
local putBackWaiting = nil  -- the value an Off still has to write after a fight

local function Say(text)
    if PE.debugOn then PE:Debug(KEY, text) end
end

local function Hidden(v)
    return issecretvalue ~= nil and issecretvalue(v) and true or false
end

-- The setting's value as a plain string, or nil (no such setting, an error,
-- or a hidden answer).
local function Read()
    if not (C_CVar and C_CVar.GetCVar) then return nil end
    local ok, value = pcall(C_CVar.GetCVar, CVAR)
    if not ok or Hidden(value) or value == nil then return nil end
    return tostring(value)
end

local function Write(value)
    if not (C_CVar and C_CVar.SetCVar) then return false end
    local ok, done = pcall(C_CVar.SetCVar, CVAR, value)
    if not ok then
        Say("the game refused the write: " .. tostring(done))
        return false
    end
    return done and true or false
end

local function Options()
    return mod and mod.opts
end

-- Out of a fight: makes the setting 1 if it is not, while the feature is on.
local function Apply()
    if not on then return end
    local now = Read()
    if now == nil or now == WANT then return end
    if Write(WANT) then Say("setting " .. now .. " -> 1") end
end

-- Out of a fight: writes back the kept value, then forgets it.
local function PutBack()
    local value = putBackWaiting
    putBackWaiting = nil
    if value == nil then return end
    local now = Read()
    if now ~= nil and now ~= value then
        if Write(value) then Say("setting put back to " .. value) end
    end
    local opts = Options()
    if opts then opts.previous = nil end
end

local function WantOn()
    PE:RunOutOfCombat(WRITE_KEY, Apply)
end

local function WantOff(value)
    putBackWaiting = value
    PE:RunOutOfCombat(WRITE_KEY, PutBack)
end

local function OnSettingChanged(_, _, name)
    -- A hidden name is never compared (not even with nil); checking the
    -- setting is cheap, so a hidden or missing name just means "check".
    if not Hidden(name) then
        if type(name) == "string" then
            if not WATCH[name:lower()] then return end
        elseif name ~= nil then
            return
        end
    end
    WantOn()
end

local function OnLoad()
    -- Saved off, but a value is still kept: an Off whose write was lost.
    if PE:IsModuleSavedOn(KEY) then return end
    local opts = Options()
    if not (opts and opts.previous ~= nil) then return end
    touched = true
    Say("putting back a value kept from last session")
    WantOff(tostring(opts.previous))
end

local function OnEnable(m)
    local opts = Options()
    if opts and opts.previous == nil then opts.previous = Read() end
    on = true
    touched = true
    -- A held put-back from a moment ago is dropped: the setting stays on.
    putBackWaiting = nil
    m:RegisterEvent("CVAR_UPDATE", OnSettingChanged)
    WantOn()
end

local function OnDisable()
    on = false
    local opts = Options()
    local value = opts and opts.previous
    if value == nil then value = OFF_VALUE end
    WantOff(tostring(value))
end

-- What a restart would leave, or nil when that cannot be known.
local function AfterRestart()
    if putBackWaiting ~= nil then return putBackWaiting end
    return Read()
end

mod = PE:RegisterModule({
    key = KEY,
    label = "Loot sparkles",
    desc = "Things you can loot or use sparkle, even on the lowest graphics. After switching it off, the sparkle stays until you restart the game.",
    order = 80,
    -- The restart line stays on the card while the feature is off.
    statusWhenOff = true,

    status = function(m)
        if m:IsEnabled() then return TEXT_ON end
        if not touched then return nil end
        local after = AfterRestart()
        if after == nil or after == WANT then return nil end
        return TEXT_RESTART
    end,

    OnLoad = OnLoad,
    OnEnable = OnEnable,
    OnDisable = OnDisable,
})
