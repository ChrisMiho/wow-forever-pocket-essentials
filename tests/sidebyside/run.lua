-- The side-by-side check: two copies of the addon, the same scenarios, the same stand-in client,
-- and what each did, compared. Used for "with every row Off, 0.24.0 is 0.23.0"
-- (docs/superpowers/specs/2026-11-30-0.24.0-batch.md, "How it is built and tested", 2).
--
--   luajit tests/sidebyside/run.lua <repo root> --old=<addon dir> --new=<addon dir>
--       [--label=<name>] [--only=<text in a scenario's name>] [--verbose] [--dump] [QuestieDB dir]
--
-- scripts/rows-off-diff.sh unpacks the old copy from git and runs this, once without QuestieDB
-- and once with it. Each scenario (the first five below, the rest in extra.lua) is played in four
-- setups: the Debug log on and off, a touch player and a controller player ("I play with",
-- ui.touch). Each play starts a fresh stand-in client (tests/lib/fakeclient.lua of <repo root>)
-- with the same saved file: every 0.22.0, 0.23.0 and 0.24.0 row Off unless the scenario says.
-- For each copy it records:
--   calls    c.calls, in order, with their arguments (frames by name, or by kind and file)
--   reads    every game function and C_ function the addon called, in order, with its arguments
--   frames   how many frames each addon file made, by type
--   events   the events the addon's own frames hold at the end, with their units
--   chat     the chat lines
--   debug    the debug lines without their time stamps
--   rects    Plan.Rects at Spell panel sizes 80 to 120, both map looks, both timer sides
--   screen   every frame and region the addon made: its state, place and whether it shows
--   saved    both saved files, field by field (not the debug lines, not the version)
-- The two must match, apart from:
--   - the debug lines of ALLOWED below (the 0.24.0 and 0.25.0 rows' own login lines, and the two
--     lines of item 15, which only read), each matched by its whole text;
--   - the addon version in a session header line (addon=...);
--   - a 0.24.0 or 0.25.0 row saved Off (0, the default) counts as not saved: an older saved file
--     gets the new rows written as Off;
--   - a scenario's `differs` sections (the Controller tab, which draws the 0.24.0 rows' switches).
--
-- Prints "Rows Off: same as <label> in N scenarios (M plays)" and exits 0, or the first
-- differences of each scenario and exits 1. Exits 2 when a scenario did not set up what it says.

local root, oldDir, newDir, qdbDir, label, verbose, dump, only
for i = 1, #arg do
    local a = arg[i]
    local old = a:match("^%-%-old=(.+)$")
    local new = a:match("^%-%-new=(.+)$")
    local lab = a:match("^%-%-label=(.+)$")
    local one = a:match("^%-%-only=(.+)$")
    if old then oldDir = old
    elseif new then newDir = new
    elseif lab then label = lab
    elseif one then only = one
    elseif a == "--verbose" then verbose = true
    elseif a == "--dump" then dump = true
    elseif not root then root = a
    elseif not qdbDir then qdbDir = a end
end
if not (root and oldDir and newDir) then
    io.stderr:write("usage: luajit tests/sidebyside/run.lua <repo root> --old=<addon dir> --new=<addon dir> [--label=<name>] [--only=<text>] [--verbose] [--dump] [QuestieDB dir]\n")
    os.exit(2)
end
label = label or oldDir

local Client = dofile(root .. "/tests/lib/fakeclient.lua")

-- The four setups each scenario is played in.
local SETUPS = {
    { name = "Debug on, touch", debug = true, touch = true },
    { name = "Debug on, controller", debug = true, touch = false },
    { name = "Debug off, touch", debug = false, touch = true },
    { name = "Debug off, controller", debug = false, touch = false },
}

-- Debug lines that may differ (after the time stamp), each matched by its whole text.
local function yesNo(s) return s == "yes" or s == "no" end
local ALLOWED = {
    -- 0.25.0: the fourth login line (Batch.Line25), the 0.25.0 rows', each "=on" or "=off".
    function(text)
        local rows = text:match("^core: batch: 0%.25%.0 rows: (.+)$")
        if not rows then return false end
        for part in (rows .. " "):gmatch("(%S*) ") do
            if not part:match("^b25%w+=on$") and not part:match("^b25%w+=off$") then return false end
        end
        return true
    end,
    -- The 0.24.0 rows' login line (Batch.Line24): every row "=on" or "=off".
    function(text)
        local rows = text:match("^core: batch: 0%.24%.0 rows: (.+)$")
        if not rows then return false end
        for part in (rows .. " "):gmatch("(%S*) ") do
            if not part:match("^b24%w+=on$") and not part:match("^b24%w+=off$") then return false end
        end
        return true
    end,
    -- Item 15: a chip picked in the chat window (Chat.lua), the label only.
    function(text)
        local label, open, lent = text:match("^chat: picked (.+), box already open (%a+), A lent (%a+)$")
        return label ~= nil and yesNo(open) and yesNo(lent)
    end,
    -- Item 15: what Controller layout's switch-off remembered and set (ControllerLayout.lua).
    function(text)
        local ending = text:match("^ctrlLayout: layout off: remembered \".*\" %(type %S+, preset %S+%), (.+)$")
        if not ending then return false end
        return ending == "ours was not active, nothing set" or ending == "none found, Gamepad preset"
            or ending == "none found, no Gamepad preset, nothing set" or ending:match("^set \".*\"$") ~= nil
    end,
}

-- A session header (Core.lua DebugHeader, at login or when the Debug log is switched on): the
-- addon's version is masked there only.
local function header(text)
    return text:find("^core: %-%-%-%- session %-%-%-%- ") or text:find("^core: %-%-%-%- debug log switched on %-%-%-%- ")
end

---------------------------------------------------------------------------
-- The saved file: every batch row Off
---------------------------------------------------------------------------

-- The rows' keys, read from the new copy's Batch.lua (it lists every row of every batch).
local ROW_KEYS, ROW_LIST = {}, {}
do
    local c = Client.new({ root = root, addonDir = newDir, saved = { setup = "skipped" } })
    local PE = c:loadAddon()
    for _, list in ipairs({ "ROWS", "ROWS23", "ROWS24", "ROWS25" }) do
        for _, r in ipairs(type(PE.Batch) == "table" and PE.Batch[list] or {}) do
            ROW_KEYS[#ROW_KEYS + 1] = r.key
            ROW_LIST[r.key] = list
        end
    end
    c:destroy()
    if #ROW_KEYS == 0 then
        io.stderr:write("error: the new copy lists no batch rows\n")
        os.exit(2)
    end
end

-- extra.ctrl: the Controller layout options to save (over every row Off), or "ALL_OLD_ON" for
-- every 0.22.0 and 0.23.0 row On (b22BarsSide is a side, kept at 0) with Slim bars.
-- extra.noB24: no 0.24.0 or 0.25.0 key at all, as a 0.23.0 saved file. extra.controller: a controller
-- player in every setup. extra.setupState, extra.enabled, extra.options: as saved.
local function savedFile(extra, setup)
    extra = extra or {}
    local ctrl = {}
    for _, key in ipairs(ROW_KEYS) do ctrl[key] = 0 end
    if extra.ctrl == "ALL_OLD_ON" then
        for _, key in ipairs(ROW_KEYS) do
            if ROW_LIST[key] ~= "ROWS24" and ROW_LIST[key] ~= "ROWS25" and key ~= "b22BarsSide" then ctrl[key] = 1 end
        end
        ctrl.slim = 1
    else
        for k, v in pairs(extra.ctrl or {}) do ctrl[k] = v end
    end
    if extra.noB24 then
        for k in pairs(ctrl) do if k:match("^b24") or k:match("^b25") then ctrl[k] = nil end end
    end
    local file = { setup = extra.setupState or "skipped", debug = { on = setup.debug, lines = {}, next = 1 },
        options = { ctrlLayout = ctrl } }
    if extra.enabled then file.enabled = extra.enabled end
    if not setup.touch or extra.controller then file.ui = { touch = false } end
    for k, v in pairs(extra.options or {}) do file.options[k] = v end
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

-- Each scenario: opts for Client.new (gamepadUI, setup), the saved file's extra parts (savedFile),
-- then run(c, PE), which returns nil or the reason the scenario did not set up what it says.
-- differs = { section = true, ... }: sections not compared, with why (the rest still are).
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

do
    local more = dofile(root .. "/tests/sidebyside/extra.lua")
    for _, s in ipairs(more({ kobold = kobold, layoutWorld = layoutWorld, playAround = playAround,
        buttonLabelled = buttonLabelled, walk = walk, styleChanged = styleChanged })) do
        SCENARIOS[#SCENARIOS + 1] = s
    end
    if only then
        local keep = {}
        for _, s in ipairs(SCENARIOS) do if s.name:find(only, 1, true) then keep[#keep + 1] = s end end
        SCENARIOS = keep
    end
end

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
    for _, fn in ipairs(ALLOWED) do if fn(text) then return true end end
    return false
end

-- A 0.24.0 or 0.25.0 row saved Off: the same as no such field (the new copy writes the new rows' defaults).
local NEW_ROW_OFF = {}
for _, key in ipairs(ROW_KEYS) do
    if ROW_LIST[key] == "ROWS24" or ROW_LIST[key] == "ROWS25" then NEW_ROW_OFF["PocketEssentialsDB.options.ctrlLayout." .. key .. "=0.0000"] = true end
end

-- 0.25.0: the mode of your debuffs, saved at its default (Plan.DEFAULTS) whatever the rows are.
NEW_ROW_OFF["PocketEssentialsDB.options.ctrlLayout.debuffMode=0.0000"] = true
-- 0.25.0: the hint box in a raid (row b25Raid's setting), saved at its default the same way.
NEW_ROW_OFF["PocketEssentialsDB.options.ctrlLayout.raidHints=0.0000"] = true

local SKIP_STATE = { frame = true, children = true, regions = true, anims = true, hooks = true }

local function record(c, PE)
    local out = { calls = {}, reads = {}, frames = {}, events = {}, chat = {}, debug = {}, rects = {}, screen = {}, saved = {} }
    for _, r in ipairs(c.reads) do out.reads[#out.reads + 1] = r end
    local function dumpWidget(w)
        local st = c._state(w)
        local parts = {}
        for _, k in ipairs(sortedKeys(st)) do
            if not SKIP_STATE[k] then
                local v = st[k]
                if k == "scripts" or k == "events" then v = sortedKeys(v) end
                parts[#parts + 1] = tostring(k) .. "=" .. describe(c, v, 1)
            end
        end
        local ok, l, b, r, t = pcall(c._rect, w)
        local shows, vis = pcall(function() return w:IsVisible() end)
        parts[#parts + 1] = "rect=" .. (ok and describe(c, { l, b, r, t }) or "?") .. " visible=" .. tostring(shows and vis)
        return table.concat(parts, " ")
    end
    for _, w in ipairs(c._allFrames()) do
        local st = c._state(w)
        if st.addonFile then
            out.screen[#out.screen + 1] = st.addonFile .. " " .. dumpWidget(w)
            for _, r in ipairs(st.regions) do out.screen[#out.screen + 1] = "  region " .. dumpWidget(r) end
        end
    end
    local function dumpSaved(name)
        local t = rawget(c.env, name)
        if type(t) ~= "table" then return end
        local function rec(prefix, v, depth)
            if type(v) ~= "table" or depth > 6 then
                local line = prefix .. "=" .. describe(c, v)
                if not NEW_ROW_OFF[line] then out.saved[#out.saved + 1] = line end
                return
            end
            for _, k in ipairs(sortedKeys(v)) do
                if not (prefix == name .. ".debug" and (k == "lines" or k == "next")) and not (prefix == name and k == "version") then
                    rec(prefix .. "." .. tostring(k), v[k], depth + 1)
                end
            end
        end
        rec(name, t, 0)
    end
    dumpSaved("PocketEssentialsDB")
    dumpSaved("PocketEssentialsCharDB")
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
        if header(text) then text = text:gsub("addon=%S+", "addon=?") end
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

-- Every game function (a global the stand-in client gives that plain Lua does not have) and
-- every C_ function, logged with its arguments as the addon calls it. Clocks are left out.
local NOISE = { GetTime = true, date = true, time = true, issecretvalue = true, debugprofilestop = true, GetTimePreciseSec = true }

local function logReads(c)
    c.reads = {}
    local env = c.env
    local function logged(name, fn)
        return function(...)
            local n = select("#", ...)
            local args = { ... }
            local s = {}
            for i = 1, n do s[#s + 1] = describe(c, args[i]) end
            c.reads[#c.reads + 1] = name .. "(" .. table.concat(s, ", ") .. ")"
            return fn(...)
        end
    end
    for k, v in pairs(env) do
        if type(k) == "string" and type(v) == "function" and _G[k] == nil and not NOISE[k] then
            rawset(env, k, logged(k, v))
        elseif type(k) == "string" and type(v) == "table" and k:match("^C_") and not c._isWidget(v) then
            for fk, fv in pairs(v) do
                if type(fv) == "function" then rawset(v, fk, logged(k .. "." .. fk, fv)) end
            end
        end
    end
end

local SECTIONS = { "calls", "reads", "frames", "events", "chat", "debug", "rects", "screen", "saved", "problems" }

local function play(dir, scenario, setup)
    local c = Client.new({ root = root, addonDir = dir, saved = savedFile(scenario.saved, setup), gamepadUI = scenario.gamepadUI,
        questieDB = qdbDir, shareQuestieDB = true })
    if scenario.setup then scenario.setup(c) end
    logReads(c)
    local PE = c:loadAddon()
    c:advance(0.1)
    local bad = scenario.run(c, PE)
    local out = record(c, PE)
    out.problems = c:problems()
    if dump and dir == newDir then
        local db = rawget(c.env, "PocketEssentialsDB")
        for _, l in ipairs(db.debug.lines) do print("DEBUG " .. l) end
        for _, l in ipairs(c.chat) do print("CHAT " .. tostring(l)) end
    end
    c:destroy()
    if verbose then
        local sizes = {}
        for _, section in ipairs(SECTIONS) do sizes[#sizes + 1] = section .. " " .. #out[section] end
        print("  " .. dir .. ": " .. table.concat(sizes, ", "))
    end
    return out, bad
end

---------------------------------------------------------------------------
-- Compare
---------------------------------------------------------------------------

local SHOW = 3 -- differences shown per section

-- LuaJIT may hash the same string two ways (by what its string table held when the string was
-- made), so a pairs() loop over a table of names can visit them in another order in each copy
-- (UI.lua's fonts are made that way). Calls to one function in a row are compared sorted; what
-- was called, how often and next to what still has to match.
local ORDER_FREE = { calls = true, reads = true }

local function steady(list)
    local out, i = {}, 1
    while i <= #list do
        local name = list[i]:match("^([^(]*)%(") or list[i]
        local j = i
        while j < #list and (list[j + 1]:match("^([^(]*)%(") or list[j + 1]) == name do j = j + 1 end
        local run = {}
        for k = i, j do run[#run + 1] = list[k] end
        table.sort(run)
        for _, v in ipairs(run) do out[#out + 1] = v end
        i = j + 1
    end
    return out
end

local function compare(a, b, skip)
    local out = {}
    for _, section in ipairs(SECTIONS) do
        if not (skip and skip[section]) then
            local x, y = a[section], b[section]
            if ORDER_FREE[section] then x, y = steady(x), steady(y) end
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
    end
    return out
end

local failed, setupFailed, plays = 0, false, 0
for i, scenario in ipairs(SCENARIOS) do
    local differs = false
    for _, setup in ipairs(SETUPS) do
        local old, badOld = play(oldDir, scenario, setup)
        local new, badNew = play(newDir, scenario, setup)
        plays = plays + 1
        if badOld or badNew then
            print(string.format("scenario %d (%s; %s) did not set up: %s", i, scenario.name, setup.name, tostring(badOld or badNew)))
            setupFailed = true
        end
        local diff = compare(old, new, scenario.differs)
        if #diff > 0 then
            differs = true
            print(string.format("scenario %d (%s; %s) differs:", i, scenario.name, setup.name))
            for _, line in ipairs(diff) do print(line) end
        end
    end
    if differs then failed = failed + 1 end
end

if setupFailed then os.exit(2) end
if failed > 0 then
    print(string.format("Rows Off: %d of %d scenarios differ from %s", failed, #SCENARIOS, label))
    os.exit(1)
end
print(string.format("Rows Off: same as %s in %d scenarios (%d plays)", label, #SCENARIOS, plays))
