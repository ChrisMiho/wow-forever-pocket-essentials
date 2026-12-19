local ADDON_NAME, PE = ...

-- Graphics steps: simple steps for graphics settings, a "Lighter on the handheld" preset and a way
-- back to what the game had.
--
-- What the game does (World of Warcraft: Forever interface source):
--   * Each graphics setting has a name and a raid twin with "raid" in front, used while
--     RAIDsettingsEnabled is on (Blizzard_SettingsDefinitions_Shared/Graphics.lua:1207,
--     Blizzard_Settings_Shared/Mainline/GraphicsOverrides.lua:6-30). The panel's ranges are in
--     Graphics.lua (:179-198, :441-491, frame caps :1465-1520).
--   * The game's own quality slider rewrites many settings when the player moves it
--     (Graphics.lua:1219-1230). That later change is the player's and is never undone here.
--   * C_CVar.GetCVarInfo gives the value, the default and whether a setting is locked, secure or
--     read-only; C_CVar.SetCVar on a missing, secure or read-only setting does nothing and raises
--     nothing (CVarDocumentation.lua). Every change is announced with CVAR_UPDATE (name first,
--     ConsoleDocumentation.lua:174-183), inside the write.
--
-- What this feature does:
--   * Nothing is read or registered until the switch is On.
--   * Each row checks at run time that its setting exists and may be changed; a row that fails the
--     check is left out and counted in the card's status line.
--   * The value before our first write is kept in the options (gfxWas, by the name written), with
--     the last value we wrote (gfxWrote). A write happens only when the value differs and is read
--     back; if the game did not take it, the row says so and nothing is retried. A setting that
--     already holds the value is not written and not recorded: nothing of ours to put back.
--   * A change by the game or the player (CVAR_UPDATE for one of our names, a different value)
--     makes us forget what we wrote there (gfxWrote). Nothing is ever applied again by itself. The
--     kept value stays only so that Back can count that setting as left; a later write of ours
--     keeps the value the game had then instead.
--   * "Back" writes the kept value only where the setting still holds what we wrote. Its line and
--     the preset's count rows (the frame cap is one row of two settings).
--   * Writes wait for the end of a fight (PE:RunOutOfCombat), in pcall. Nothing of ours ticks.

local type, pcall, tostring, tonumber, ipairs, pairs = type, pcall, tostring, tonumber, ipairs, pairs

local KEY = "graphics"
local RAID_SWITCH = "RAIDsettingsEnabled"
local GAME = "game" -- the choice that means "we do not manage this one"
local ALL_KEY = "graphics:all"

local G = {}
PE.Graphics = G

local TEXT_FAILED = "The game did not take this."

-- key, label, cvar, raid twin, steps, the preset's value, and a second setting written with it.
G.ROWS = {
    { key = "clutter", label = "Ground clutter", cvar = "graphicsGroundClutter", raid = "raidGraphicsGroundClutter",
      steps = { { "None", 0 }, { "Little", 3 }, { "Some", 6 }, { "Lots", 9 } }, lighter = 3 },
    { key = "view", label = "View distance", cvar = "graphicsViewDistance", raid = "raidGraphicsViewDistance",
      steps = { { "Lowest", 0 }, { "Low", 2 }, { "Medium", 4 }, { "High", 6 }, { "Highest", 9 } }, lighter = 4 },
    { key = "shadows", label = "Shadows", cvar = "graphicsShadowQuality", raid = "raidGraphicsShadowQuality",
      steps = { { "Off", 0 }, { "Low", 1 }, { "Medium", 2 }, { "High", 3 } }, lighter = 1 },
    { key = "particles", label = "Particles", cvar = "graphicsParticleDensity", raid = "raidGraphicsParticleDensity",
      steps = { { "Low", 1 }, { "Medium", 2 }, { "High", 3 }, { "Highest", 4 } }, lighter = 2 },
    { key = "spells", label = "Spell effects", cvar = "graphicsSpellDensity", raid = "raidGraphicsSpellDensity",
      steps = { { "Fewest", 0 }, { "Fewer", 1 }, { "All", 2 } }, lighter = 1 },
    { key = "ssao", label = "Ambient shading", cvar = "graphicsSSAO", raid = "raidGraphicsSSAO",
      steps = { { "Off", 0 }, { "Medium", 2 }, { "High", 4 } }, lighter = 0 },
    { key = "water", label = "Water", cvar = "graphicsLiquidDetail", raid = "raidGraphicsLiquidDetail",
      steps = { { "Low", 0 }, { "Medium", 1 }, { "High", 3 } } },
    { key = "fps", label = "Frame rate limit", cvar = "maxFPS", extra = { cvar = "useMaxFPS", value = 1 },
      steps = { { "30", 30 }, { "40", 40 }, { "60", 60 } }, lighter = 40 },
}
for _, row in ipairs(G.ROWS) do
    for i, s in ipairs(row.steps) do row.steps[i] = { label = s[1], value = s[2] } end
end

-- Every name we may write, in lower case, to its real spelling; and each name to its row's key.
local WATCH, ROW_OF = {}, {}
for _, row in ipairs(G.ROWS) do
    WATCH[row.cvar:lower()] = row.cvar
    ROW_OF[row.cvar] = row.key
    if row.raid then WATCH[row.raid:lower()] = row.raid ROW_OF[row.raid] = row.key end
    if row.extra then WATCH[row.extra.cvar:lower()] = row.extra.cvar ROW_OF[row.extra.cvar] = row.key end
end

local mod
local on = false          -- between OnEnable and OnDisable
local writing = false     -- inside one of our own writes (its CVAR_UPDATE is not a change by the game)
local failed = {}         -- [row key] = true: the game did not take the last write (this session only)

local function Say(text)
    if PE.debugOn then PE:Debug(KEY, text) end
end

local function Hidden(v)
    return issecretvalue ~= nil and issecretvalue(v) and true or false
end

local function Saved()
    local opts = mod and mod.opts
    if type(opts) ~= "table" then return nil, nil end
    if type(opts.gfxWas) ~= "table" then opts.gfxWas = {} end
    if type(opts.gfxWrote) ~= "table" then opts.gfxWrote = {} end
    return opts.gfxWas, opts.gfxWrote
end

-- What the game says about one setting: { raw = its text, num = its number, locked, secure,
-- readOnly }, or nil when it does not exist, is hidden or is not a number.
local function Info(name)
    if not (C_CVar and C_CVar.GetCVarInfo) then return nil end
    local ok, value, _, _, _, locked, secure, readOnly = pcall(C_CVar.GetCVarInfo, name)
    if not ok or value == nil or Hidden(value) or Hidden(locked) or Hidden(secure) or Hidden(readOnly) then return nil end
    local num = tonumber(value)
    if num == nil then return nil end
    return { raw = tostring(value), num = num, locked = locked == true, secure = secure == true, readOnly = readOnly == true }
end

local function Usable(info)
    return info ~= nil and not info.locked and not info.secure and not info.readOnly
end

local function ReadNum(name)
    if not (C_CVar and C_CVar.GetCVar) then return nil end
    local ok, value = pcall(C_CVar.GetCVar, name)
    if not ok or value == nil or Hidden(value) then return nil end
    return tonumber(value)
end

-- The name to write for a row: the raid twin while the game's raid settings read as on.
local function CvarFor(row)
    if row.raid and ReadNum(RAID_SWITCH) == 1 then return row.raid end
    return row.cvar
end

function G.Offered(row)
    if type(row) ~= "table" then return false end
    if not Usable(Info(CvarFor(row))) then return false end
    if row.extra and not Usable(Info(row.extra.cvar)) then return false end
    return true
end

-- One setting to a number. Returns "changed", "same", "failed" or "no" (not allowed or not there).
local function Put(name, value)
    local was, wrote = Saved()
    if not was then return "no" end
    local info = Info(name)
    if not Usable(info) then return "no" end
    -- Already that value: nothing is written, so nothing is recorded as ours.
    if info.num == value then return "same" end
    -- Not ours right now (never written, or the game changed it since): keep the value it has now.
    local prior = was[name]
    local first = wrote[name] == nil
    if first then was[name] = info.raw end
    writing = true
    local ok = pcall(C_CVar.SetCVar, name, tostring(value))
    writing = false
    if not ok or ReadNum(name) ~= value then
        if first then was[name] = prior end
        Say(name .. ": the game did not take " .. tostring(value))
        return "failed"
    end
    wrote[name] = value
    Say(name .. " -> " .. tostring(value))
    return "changed"
end

-- Puts one setting back if it still holds what we wrote. Returns "restored" or "left". An entry is
-- forgotten either way, except when the setting cannot be read or changed right now.
local function Restore(name)
    local was, wrote = Saved()
    if not was then return "left" end
    local before, mine = was[name], wrote[name]
    local info = Info(name)
    if not Usable(info) then return "left" end
    was[name], wrote[name] = nil, nil
    if mine == nil or info.num ~= mine then return "left" end
    local target = tonumber(before)
    if target == nil then return "left" end
    if info.num == target then return "restored" end
    writing = true
    local ok = pcall(C_CVar.SetCVar, name, tostring(before))
    writing = false
    if ok and ReadNum(name) == target then
        Say(name .. " put back to " .. tostring(before))
        return "restored"
    end
    return "left"
end

local function DoSet(row, value)
    if not on then return false end
    failed[row.key] = nil
    if value == nil then
        -- The row's own "Game's setting": only the twin in use now (CvarFor). After the game's raid
        -- settings flip, a value we wrote to the other twin stays until Back, which restores both.
        local name = CvarFor(row)
        Restore(name)
        if row.extra then Restore(row.extra.cvar) end
        return true
    end
    if not G.Offered(row) then return false end
    local result = Put(CvarFor(row), value)
    local changed = result == "changed"
    if result == "failed" then
        failed[row.key] = true
        return false
    end
    if result ~= "no" and row.extra then
        local second = Put(row.extra.cvar, row.extra.value)
        if second == "failed" then
            failed[row.key] = true
            return changed
        end
        changed = changed or second == "changed"
    end
    return changed
end

-- Sets one row to a value, or (value nil) back to the game's setting. In a fight it waits.
function G.Set(row, value)
    if type(row) ~= "table" then return end
    if PE:InCombat() then
        PE:RunOutOfCombat("graphics:" .. tostring(row.key), function() DoSet(row, value) end)
        return
    end
    DoSet(row, value)
end

local function DoLighter()
    if not on then return end
    local n = 0
    for _, row in ipairs(G.ROWS) do
        if row.lighter ~= nil and G.Offered(row) and DoSet(row, row.lighter) then n = n + 1 end
    end
    PE:Print("Lighter settings applied (" .. n .. ").")
end

function G.Lighter()
    if PE:InCombat() then
        PE:RunOutOfCombat(ALL_KEY, DoLighter)
        return
    end
    DoLighter()
end

-- "1 setting", "2 settings".
local function CountText(n)
    return n .. (n == 1 and " setting" or " settings")
end

-- Counts rows, not names: a row is left when any of its settings was left (changed since, or not
-- readable now), else put back. A name of no row (an old saved one) counts as a row of its own.
local function DoBack(quiet)
    local was = Saved()
    if not was then return 0, 0 end
    local names = {}
    for name in pairs(was) do names[#names + 1] = name end
    table.sort(names)
    local rows, order = {}, {}
    for _, name in ipairs(names) do
        local rowKey = ROW_OF[name] or name
        if rows[rowKey] == nil then
            rows[rowKey] = "restored"
            order[#order + 1] = rowKey
        end
        if Restore(name) ~= "restored" then rows[rowKey] = "left" end
    end
    local restored, left = 0, 0
    for _, rowKey in ipairs(order) do
        if rows[rowKey] == "restored" then restored = restored + 1 else left = left + 1 end
    end
    for _, row in ipairs(G.ROWS) do failed[row.key] = nil end
    if restored + left == 0 or (quiet and restored == 0) then
        -- quiet (the switch going Off): a line only when something was put back.
        if not quiet then PE:Print("Nothing of ours to put back.") end
    elseif left == 0 then
        PE:Print("Put back " .. CountText(restored) .. ".")
    else
        PE:Print("Put back " .. CountText(restored) .. "; left " .. left .. " the game or you changed since.")
    end
    return restored, left
end

-- Returns how many rows were put back and how many were left (nothing when it had to wait for a fight).
function G.Back(quiet)
    if PE:InCombat() then
        PE:RunOutOfCombat(ALL_KEY, function() DoBack(quiet) end)
        return
    end
    return DoBack(quiet)
end

-- What the row shows: GAME, or the step value we wrote while the setting still holds it.
function G.Current(row)
    local _, wrote = Saved()
    if not wrote then return GAME end
    local mine = wrote[CvarFor(row)]
    if mine ~= nil and ReadNum(CvarFor(row)) == mine then
        for _, s in ipairs(row.steps) do
            if s.value == mine then return mine end
        end
    end
    return GAME
end

function G.Failed(row)
    return failed[row.key] == true
end

function G.HelpText(row)
    return failed[row.key] and TEXT_FAILED or nil
end

local function OnSettingChanged(_, _, name)
    if writing or type(name) ~= "string" or Hidden(name) then return end
    local real = WATCH[name:lower()]
    if not real then return end
    local was, wrote = Saved()
    if not was or wrote[real] == nil then return end
    if ReadNum(real) == wrote[real] then return end
    -- What we wrote is forgotten; the kept value stays only so that Back counts this one as left.
    wrote[real] = nil
    Say(real .. " changed by the game; forgotten")
end

local function Choices(row)
    local list = { { value = GAME, label = "Game's setting" } }
    for _, s in ipairs(row.steps) do list[#list + 1] = { value = s.value, label = s.label } end
    return list
end

local options = {}
for _, row in ipairs(G.ROWS) do
    options[#options + 1] = {
        label = row.label,
        choices = function() return Choices(row) end,
        get = function() return G.Current(row) end,
        set = function(_, value)
            if value == GAME then G.Set(row, nil) else G.Set(row, value) end
            return true
        end,
        help = function() return G.HelpText(row) end,
        shown = function() return G.Offered(row) end,
    }
end
options[#options + 1] = {
    label = "Lighter on the handheld", button = "Use",
    help = "Lowers clutter, view distance, shadows, particles, spell effects and ambient shading, and limits the frame rate to 40.",
    action = function() G.Lighter() end,
}
options[#options + 1] = {
    label = "Back to the game's settings", button = "Put back",
    help = "Puts back the settings this card changed, unless you or the game changed them since.",
    action = function() G.Back() end,
}

mod = PE:RegisterModule({
    key = KEY,
    label = "Graphics steps",
    desc = "Simple steps for graphics settings that sit deep in the game's menus. Switching it off puts back what it changed; do that before removing the addon.",
    order = 81,
    experimental = true,
    defaults = { gfxWas = {}, gfxWrote = {} },
    options = options,

    status = function(m)
        if not m:IsEnabled() then return nil end
        local n = 0
        for _, row in ipairs(G.ROWS) do
            if not G.Offered(row) then n = n + 1 end
        end
        if n == 0 then return nil end
        return n .. (n == 1 and " setting is" or " settings are") .. " not on this device."
    end,

    OnEnable = function(m)
        on = true
        m:RegisterEvent("CVAR_UPDATE", OnSettingChanged)
    end,

    OnDisable = function()
        -- Back first (it waits for the end of a fight), then the switch is really off.
        G.Back(true)
        on = false
    end,
})
