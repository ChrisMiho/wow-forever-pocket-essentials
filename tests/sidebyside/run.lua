-- The side-by-side check: two copies of the addon, the same scenarios, the same stand-in client,
-- and what each did, compared. Used for "with every row Off, 0.24.0 is 0.23.0"
-- (docs/superpowers/specs/2026-11-30-0.24.0-batch.md, "How it is built and tested", 2).
--
--   luajit tests/sidebyside/run.lua <repo root> --old=<addon dir> --new=<addon dir> [QuestieDB dir]
--
-- scripts/rows-off-diff.sh unpacks the old copy from git and runs this. Each scenario starts a
-- fresh stand-in client (tests/lib/fakeclient.lua of <repo root>) with the same saved file: every
-- 0.22.0, 0.23.0 and 0.24.0 row Off, the Debug log on. For each copy it records:
--   calls    c.calls, in order, with their arguments (frames by name, or by kind and file)
--   frames   how many frames each addon file made, by type
--   events   the events the addon's own frames hold at the end, with their units
--   chat     the chat lines
--   debug    the debug lines without their time stamps
--   rects    Plan.Rects at Spell panel sizes 80 to 120, both map looks, both timer sides
-- The two must match, apart from the debug lines that are allowed to differ (ALLOWED below) and
-- the addon version in the session header.
--
-- Prints "Rows Off: same as <label> in N scenarios" and exits 0, or the first differences of
-- each scenario and exits 1. Exits 2 when a scenario did not set up what it says.

local root, oldDir, newDir, qdbDir, label, verbose
for i = 1, #arg do
    local a = arg[i]
    if a == "--verbose" then verbose = true end
    local old = a:match("^%-%-old=(.+)$")
    local new = a:match("^%-%-new=(.+)$")
    local lab = a:match("^%-%-label=(.+)$")
    if old then oldDir = old
    elseif new then newDir = new
    elseif lab then label = lab
    elseif a == "--verbose" then -- read above
    elseif not root then root = a
    elseif not qdbDir then qdbDir = a end
end
if not (root and oldDir and newDir) then
    io.stderr:write("usage: luajit tests/sidebyside/run.lua <repo root> --old=<addon dir> --new=<addon dir> [--label=<name>] [QuestieDB dir]\n")
    os.exit(2)
end
label = label or oldDir

local Client = dofile(root .. "/tests/lib/fakeclient.lua")

-- Debug lines that may differ (after the time stamp): the 0.24.0 rows' own login line, and the two
-- lines of item 15, which only read (spec item 15).
local ALLOWED = {
    "^core: batch: 0%.24%.0 rows:",
    "^chat: picked ",
    "^ctrlLayout: layout off: remembered",
}

---------------------------------------------------------------------------
-- The saved file: every batch row Off, the Debug log on
---------------------------------------------------------------------------

-- The rows' keys, read from the new copy's Batch.lua (it lists every row of every batch).
local ROW_KEYS = {}
do
    local c = Client.new({ root = root, addonDir = newDir, saved = { setup = "skipped" } })
    local PE = c:loadAddon()
    for _, list in ipairs({ "ROWS", "ROWS23", "ROWS24" }) do
        for _, r in ipairs(type(PE.Batch) == "table" and PE.Batch[list] or {}) do ROW_KEYS[#ROW_KEYS + 1] = r.key end
    end
    c:destroy()
    if #ROW_KEYS == 0 then
        io.stderr:write("error: the new copy lists no batch rows\n")
        os.exit(2)
    end
end

local function savedFile(extra)
    local ctrl = {}
    for _, key in ipairs(ROW_KEYS) do ctrl[key] = 0 end
    for k, v in pairs(extra and extra.ctrl or {}) do ctrl[k] = v end
    local file = { setup = "skipped", debug = { on = true, lines = {}, next = 1 }, options = { ctrlLayout = ctrl } }
    if extra and extra.enabled then file.enabled = extra.enabled end
    return file
end

---------------------------------------------------------------------------
-- Helpers for the scenarios
---------------------------------------------------------------------------

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

local function buttonLabelled(c, top, text)
    local found
    walk(c, top, function(w)
        if not found and c._state(w).type == "Button" and w:IsVisible() and w.GetLabel and w:GetLabel() == text then found = w end
    end)
    return found
end

local function kobold(extra)
    local u = { name = "Kobold", level = 7, health = 80, healthMax = 120, power = 30, powerMax = 60, powerToken = "MANA", attackable = true }
    for k, v in pairs(extra or {}) do u[k] = v end
    return u
end

local function layoutWorld(c)
    c:addUnitFrames()
    c.world.layouts = { layouts = {}, activeLayout = 3 }
end

-- The game's Gamepad UI switched off and on again, as its settings box does (the setting
-- InputDeviceInterfaceStyle, Blizzard_SettingsDefinitions_Shared/Gamepad.lua:276-286).
local function styleChanged(c)
    c.world.gamepadUI = false
    c:fire("CVAR_UPDATE", "InputDeviceInterfaceStyle", "0")
    c:advance(0.5)
    c.world.gamepadUI = true
    c:fire("CVAR_UPDATE", "InputDeviceInterfaceStyle", "1")
    c:advance(0.5)
end

-- A target, a pet, a target's cast, a fight, a world load, the style setting.
local function playAround(c)
    c.world.units.target = kobold()
    c:fire("PLAYER_TARGET_CHANGED")
    c:advance(0.2)
    c.world.units.pet = { name = "Wolf", level = 6, health = 40, healthMax = 50, power = 20, powerMax = 100, powerToken = "FOCUS" }
    c:fire("UNIT_PET", "player")
    c:advance(0.2)
    c.world.units.target.cast = { text = "Fireball", startMs = 1000, endMs = 4000 }
    c:fire("UNIT_SPELLCAST_START", "target")
    c:advance(1)
    c.world.units.target.cast = nil
    c:fire("UNIT_SPELLCAST_STOP", "target")
    c:advance(0.2)
    c:enterCombat()
    c.world.units.target.health = 40
    c:fire("UNIT_HEALTH", "target")
    c:advance(1)
    c:leaveCombat()
    c:advance(1)
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(1)
    styleChanged(c)
end

-- Each scenario: opts for Client.new (gamepadUI, setup) and the saved file's extra parts, then
-- run(c, PE), which returns nil or the reason the scenario did not set up what it says.
local SCENARIOS = {
    {
        name = "a fresh login, Controller layout Off",
        run = function(c, PE)
            c:advance(2)
            if PE:GetModuleState("ctrlLayout") == "on" then return "the layout is on" end
        end,
    },
    {
        name = "Controller layout On, Slim bars On",
        gamepadUI = true,
        setup = layoutWorld,
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 } },
        run = function(c, PE)
            c:advance(1)
            local bars = PE.SlimBars and PE.SlimBars.view and PE.SlimBars.view.bars
            if not (bars and bars.player and bars.player.shown) then return "the slim bars did not start" end
            playAround(c)
        end,
    },
    {
        name = "Controller layout On, Slim bars Off",
        gamepadUI = true,
        setup = layoutWorld,
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 0 } },
        run = function(c, PE)
            c:advance(1)
            if PE:GetModuleState("ctrlLayout") ~= "on" then return "the layout did not start" end
            playAround(c)
        end,
    },
    {
        name = "our pictures off, the game's bars at full size",
        gamepadUI = true,
        setup = function(c)
            layoutWorld(c)
            c.world.noCooldownFrames = true -- FaceBars.lua cannot make the pictures
        end,
        saved = { enabled = { ctrlLayout = true } },
        run = function(c, PE)
            c:advance(1)
            if PE:GetModuleState("ctrlLayout") ~= "on" then return "the layout did not start" end
            if not (PE.FaceBars and PE.FaceBars:Status() ~= nil) then return "the pictures were made" end
            playAround(c)
        end,
    },
    {
        name = "a chat channel picked from the chat window",
        gamepadUI = true,
        saved = { enabled = { chat = true } },
        run = function(c, PE)
            c:advance(1)
            c:click(PE.Hub.button)
            c:advance(0.2)
            local panel = rawget(c.env, "PocketEssentialsChatPanel")
            if not (panel and panel:IsShown()) then return "the chat window did not open" end
            local say = buttonLabelled(c, panel, "Say")
            if not say then return "no Say button" end
            c:click(say)
            c:advance(1)
            c:advance(13)
        end,
    },
}

---------------------------------------------------------------------------
-- What a run did
---------------------------------------------------------------------------

local function sortedKeys(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

local function describe(c, v, depth)
    depth = depth or 0
    local kind = type(v)
    if kind == "string" then return string.format("%q", v) end
    if kind == "number" then return string.format("%.4f", v) end
    if kind ~= "table" then return kind == "function" and "<function>" or tostring(v) end
    local ok, st = pcall(c._state, v)
    if ok and type(st) == "table" and st.type then
        return "<" .. st.type .. " " .. (st.name or ("of " .. tostring(st.addonFile or "the game"))) .. ">"
    end
    if depth > 3 then return "{...}" end
    local parts = {}
    for _, k in ipairs(sortedKeys(v)) do parts[#parts + 1] = tostring(k) .. "=" .. describe(c, v[k], depth + 1) end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function allowed(text)
    for _, p in ipairs(ALLOWED) do if text:find(p) then return true end end
    return false
end

local function record(c, PE)
    local out = { calls = {}, frames = {}, events = {}, chat = {}, debug = {}, rects = {} }
    for _, call in ipairs(c.calls) do
        local args = {}
        for i = 1, (call.args and call.args.n) or #(call.args or {}) do args[#args + 1] = describe(c, call.args[i]) end
        out.calls[#out.calls + 1] = call.name .. "(" .. table.concat(args, ", ") .. ")"
    end
    local made, held = {}, {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then
            local key = rec.addonFile .. " " .. tostring(rec.type)
            made[key] = (made[key] or 0) + 1
            for event in pairs(rec.events) do
                local units = rec.unitFilter and rec.unitFilter[event]
                local k = rec.addonFile .. " " .. event .. (units and (" " .. table.concat(sortedKeys(units), ",")) or "")
                held[k] = (held[k] or 0) + 1
            end
        end
    end
    for _, k in ipairs(sortedKeys(made)) do out.frames[#out.frames + 1] = k .. " x" .. made[k] end
    for _, k in ipairs(sortedKeys(held)) do out.events[#out.events + 1] = k .. " x" .. held[k] end
    for _, line in ipairs(c.chat) do out.chat[#out.chat + 1] = line end
    local db = rawget(c.env, "PocketEssentialsDB")
    for _, line in ipairs(type(db) == "table" and type(db.debug) == "table" and db.debug.lines or {}) do
        local text = line:gsub("^%d%d:%d%d:%d%d%.%d%d%d ", "")
        text = text:gsub("addon=%S+", "addon=?")
        if not allowed(text) then out.debug[#out.debug + 1] = text end
    end
    local Plan = PE.LayoutPlan
    local mod = PE:GetModule("ctrlLayout")
    local opts = type(mod) == "table" and type(mod.opts) == "table" and mod.opts or {}
    for _, size in ipairs({ 80, 90, 100, 110, 120 }) do
        for _, look in ipairs({ 0, 1 }) do
            for _, side in ipairs({ 0, 1 }) do
                local v = {}
                for k, x in pairs(opts) do v[k] = x end
                v.panelSize, v.mapLook, v.b22BarsSide = size, look, side
                local ok, rects = pcall(Plan.Rects, v)
                local head = size .. "% look " .. look .. " side " .. side .. ": "
                if not ok then
                    out.rects[#out.rects + 1] = head .. "raised " .. tostring(rects)
                else
                    for _, name in ipairs(sortedKeys(rects)) do
                        out.rects[#out.rects + 1] = head .. name .. " " .. describe(c, rects[name])
                    end
                end
            end
        end
    end
    return out
end

local function play(dir, scenario)
    local c = Client.new({ root = root, addonDir = dir, saved = savedFile(scenario.saved), gamepadUI = scenario.gamepadUI,
        questieDB = qdbDir, shareQuestieDB = true })
    if scenario.setup then scenario.setup(c) end
    local PE = c:loadAddon()
    c:advance(0.1)
    local bad = scenario.run(c, PE)
    local out = record(c, PE)
    out.problems = c:problems()
    c:destroy()
    if verbose then
        local sizes = {}
        for _, section in ipairs({ "calls", "frames", "events", "chat", "debug", "rects", "problems" }) do
            sizes[#sizes + 1] = section .. " " .. #out[section]
        end
        print("  " .. dir .. ": " .. table.concat(sizes, ", "))
    end
    return out, bad
end

---------------------------------------------------------------------------
-- Compare
---------------------------------------------------------------------------

local SECTIONS = { "calls", "frames", "events", "chat", "debug", "rects", "problems" }
local SHOW = 3 -- differences shown per section

local function compare(a, b)
    local out = {}
    for _, section in ipairs(SECTIONS) do
        local x, y = a[section], b[section]
        local shown = 0
        for i = 1, math.max(#x, #y) do
            if x[i] ~= y[i] then
                if shown == 0 then
                    out[#out + 1] = string.format("  %s: %d in %s, %d in this copy; first at %d:", section, #x, label, #y, i)
                end
                if shown < SHOW then
                    out[#out + 1] = "    " .. label .. ": " .. tostring(x[i])
                    out[#out + 1] = "    this copy: " .. tostring(y[i])
                end
                shown = shown + 1
            end
        end
    end
    return out
end

local failed, setupFailed = 0, false
for i, scenario in ipairs(SCENARIOS) do
    local old, badOld = play(oldDir, scenario)
    local new, badNew = play(newDir, scenario)
    if badOld or badNew then
        print(string.format("scenario %d (%s) did not set up: %s", i, scenario.name, tostring(badOld or badNew)))
        setupFailed = true
    end
    local diff = compare(old, new)
    if #diff > 0 then
        failed = failed + 1
        print(string.format("scenario %d (%s) differs:", i, scenario.name))
        for _, line in ipairs(diff) do print(line) end
    end
end

if setupFailed then os.exit(2) end
if failed > 0 then
    print(string.format("Rows Off: %d of %d scenarios differ from %s", failed, #SCENARIOS, label))
    os.exit(1)
end
print(string.format("Rows Off: same as %s in %d scenarios", label, #SCENARIOS))
