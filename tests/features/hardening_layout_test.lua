-- Rules for the 0.26.0 hardening round (docs/superpowers/specs/2026-12-15-0.26.0-hardening.md),
-- H1 and H2: a release switches off the Debug log a test build left on, once; and the Screen
-- layout's jobs that change the active Edit Mode layout or save the layout list wait while Edit
-- Mode is open when they come to run, and run once it is closed. This file runs with today's
-- rules (it is not in OLD_ROWS_FILES, run.lua): every character has its own layout, "<name> -PE".
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local VERSION = "0.0.0-test" -- the stand-in's answer for the addon's version
local OWN = "Forgot Growl -PE"
local RELOAD = "Reload to finish the layout change."

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

local function db(c) return rawget(c.env, "PocketEssentialsDB") end
local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

---------------------------------------------------------------------------
-- H1: the Debug log off for upgraders to a release
---------------------------------------------------------------------------

test("release after a test build: the log starts off once, its lines stay, and testOn is gone", function()
    local a, PEa = T.new({ testBuild = true, saved = {} })
    eq(PEa.debugOn, true)
    eq(db(a).debug.testOn, VERSION)
    local first = db(a).debug.lines[1]
    check(first ~= nil, "the test build wrote no line")
    local count = #db(a).debug.lines
    local c, PE = T.new({ saved = db(a) })
    eq(PE.TEST_BUILD, false)
    eq(PE.debugOn, false)
    eq(db(c).debug.on, false)
    eq(db(c).debug.testOn, nil)
    eq(db(c).debug.lines[1], first, "the lines were not kept")
    check(#db(c).debug.lines >= count, "lines were lost")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("release: a player who switches the log on after that keeps it on at the next login", function()
    local a = T.new({ testBuild = true, saved = {} })
    local b, PEb = T.new({ saved = db(a) })
    eq(PEb.debugOn, false)
    PEb:SetDebug(true)
    local c, PE = T.new({ saved = db(b) })
    eq(PE.debugOn, true)
    eq(db(c).debug.on, true)
    eq(db(c).debug.testOn, nil)
end)

test("release: a log the player switched on, with no test build before, stays on", function()
    local c, PE = T.new({ saved = { debug = { on = true } } })
    eq(PE.debugOn, true)
    eq(db(c).debug.on, true)
    eq(db(c).debug.testOn, nil)
end)

---------------------------------------------------------------------------
-- H2: Edit Mode closed at run time
---------------------------------------------------------------------------

-- A saved layout as the game stores it (stand-in: Account 1, Character 2, Gamepad style 1).
local function saved(name, layoutType, style)
    return { layoutName = name, layoutType = layoutType or 1, interfaceStyle = style or 1, systems = {
        { system = 2, isInDefaultPosition = true, settings = {},
          anchorInfo = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 1, offsetY = 2 } },
    } }
end

-- "Forgot Growl" logs in with the Gamepad UI on, the layout feature saved on and the Debug log on.
local function client(o)
    o = o or {}
    local file = o.saved or {}
    file.debug = file.debug or {}
    file.debug.on = true
    file.enabled = file.enabled or {}
    if file.enabled.ctrlLayout == nil then file.enabled.ctrlLayout = true end
    local c, PE = T.new({ gamepadUI = true, saved = file, savedChar = o.char, setup = function(c2)
        c2.world.layouts = o.layouts or { layouts = o.list or {}, activeLayout = o.active or 3 }
        c2.world.playerName, c2.world.playerSurname = "Forgot", "Growl"
    end })
    return c, PE, PE:GetModule("ctrlLayout")
end

-- Switched on from the player's own layout "Mine" (5), then logged in once more with ours (6)
-- active: everything settled, nothing waiting.
local function settled()
    local a = client({ list = { saved("Acct", 1), saved("Mine", 2) }, active = 5 })
    eq(a.world.layouts.activeLayout, 6)
    local layouts = deepCopy(a.world.layouts)
    local c, PE, mod = client({ saved = db(a), char = charDB(a), layouts = layouts })
    eq(c.world.layouts.activeLayout, 6)
    eq(#PE.reloadReasons, 0)
    return c, PE, mod
end

local function calls(c, name) return #c:callsTo("C_EditMode." .. name) end

local function logged(c, text)
    local n = 0
    for _, line in ipairs(db(c).debug.lines) do
        if line:match("^%S+ ctrlLayout: (.*)$") == text then n = n + 1 end
    end
    return n
end

local function reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

local function tap(c, PE, mod, label)
    for _, o in ipairs(mod.options) do
        if o.label == label then
            check(type(o.action) == "function", "no action row " .. label)
            PE:Safe("ctrlLayout", o.action, mod)
            c:advance(0.1)
            return
        end
    end
    error("no row " .. label)
end

local function choose(c, PE, mod, key, value)
    for _, o in ipairs(mod.options) do
        if o.key == key then
            mod.opts[key] = value
            if o.OnChange then PE:Safe("ctrlLayout", o.OnChange, mod, value) end
        end
    end
    c:advance(0.1)
end

-- Edit Mode closes: the stand-in says so and the game reports its layouts.
local function closeEditMode(c)
    c.world.editMode = false
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
end

test("switch off with Edit Mode open: no layout is set until Edit Mode closes, then exactly once", function()
    local c, PE = settled()
    local chat = #T.chatLines(c)
    c.world.editMode = true
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 0, "set with Edit Mode open")
    eq(c.world.layouts.activeLayout, 6)
    eq(charDB(c).ctrlLayoutPrev ~= nil, true, "the remembered layout was forgotten while it waits")
    eq(logged(c, "layout: ctrlLayout:off waits for Edit Mode to close"), 1)
    -- Still open at the next events: still nothing, and the line is not repeated.
    c:fire("PLAYER_ENTERING_WORLD", false, false)
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 0)
    eq(logged(c, "layout: ctrlLayout:off waits for Edit Mode to close"), 1)
    closeEditMode(c)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 5, "the remembered layout was not put back")
    eq(charDB(c).ctrlLayoutPrev, nil)
    eq(reloadReason(PE), RELOAD)
    -- A later close runs nothing again.
    c.world.editMode = true
    closeEditMode(c)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(#T.chatLines(c), chat, "a chat line was said")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("switch off with Edit Mode closed is as before: set at once, nothing waits", function()
    local c, PE = settled()
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 5)
    eq(logged(c, "layout: ctrlLayout:off waits for Edit Mode to close"), 0)
    eq(#PE.errors, 0)
end)

test("a rewrite held for after a fight that ends with Edit Mode open waits until it closes", function()
    local c, PE, mod = settled()
    local before = calls(c, "SaveLayouts")
    c:enterCombat()
    choose(c, PE, mod, "mapLook", 1)
    eq(calls(c, "SaveLayouts"), before, "written in a fight")
    c.world.editMode = true
    c:leaveCombat()
    c:advance(0.1)
    eq(calls(c, "SaveLayouts"), before, "written with Edit Mode open")
    eq(logged(c, "layout: ctrlLayout:rewrite waits for Edit Mode to close"), 1)
    closeEditMode(c)
    eq(calls(c, "SaveLayouts"), before + 1)
    eq(reloadReason(PE), RELOAD)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("a waiting rewrite that finds a fight when Edit Mode closes runs after that fight", function()
    local c, PE, mod = settled()
    local before = calls(c, "SaveLayouts")
    c:enterCombat()
    choose(c, PE, mod, "mapLook", 1)
    c.world.editMode = true
    c:leaveCombat()
    c:advance(0.1)
    c:enterCombat()
    closeEditMode(c)
    eq(calls(c, "SaveLayouts"), before, "written in a fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(calls(c, "SaveLayouts"), before + 1)
    eq(#PE.errors, 0)
end)

test("Start over held for after a fight that ends with Edit Mode open waits until it closes", function()
    local c, PE, mod = settled()
    local saves, sets = calls(c, "SaveLayouts"), calls(c, "SetActiveLayout")
    c:enterCombat()
    tap(c, PE, mod, "Rebuild the layout")
    tap(c, PE, mod, "Rebuild the layout")
    eq(calls(c, "SaveLayouts"), saves, "rebuilt in a fight")
    c.world.editMode = true
    c:leaveCombat()
    c:advance(0.1)
    eq(calls(c, "SaveLayouts"), saves, "rebuilt with Edit Mode open")
    eq(calls(c, "SetActiveLayout"), sets)
    eq(logged(c, "layout: ctrlLayout:startOver waits for Edit Mode to close"), 1)
    closeEditMode(c)
    eq(calls(c, "SaveLayouts"), saves + 1)
    eq(calls(c, "SetActiveLayout"), sets)
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("a job that waited runs when the settings window opens with Edit Mode closed", function()
    local c, PE, mod = settled()
    local before = calls(c, "SaveLayouts")
    c:enterCombat()
    choose(c, PE, mod, "mapLook", 1)
    c.world.editMode = true
    c:leaveCombat()
    c:advance(0.1)
    c.world.editMode = false -- closed, and the game reports nothing
    eq(calls(c, "SaveLayouts"), before)
    PE:Safe("ctrlLayout", mod.OnSettingsOpen, mod)
    c:advance(0.1)
    eq(calls(c, "SaveLayouts"), before + 1)
    eq(#PE.errors, 0)
end)

test("Edit Mode's own close (EditMode.Exit) runs a held job at once; nothing listens before or after", function()
    local c, PE, mod = settled()
    local before = calls(c, "SaveLayouts")
    eq(c:registryCount("EditMode.Exit"), 0, "listening with nothing held")
    c:enterCombat()
    choose(c, PE, mod, "mapLook", 1)
    c.world.editMode = true
    c:leaveCombat()
    c:advance(0.1)
    eq(c:registryCount("EditMode.Exit"), 1, "not listening while a job is held")
    c.world.editMode = false
    c:triggerRegistry("EditMode.Exit")
    c:advance(0.1)
    eq(calls(c, "SaveLayouts"), before + 1)
    eq(c:registryCount("EditMode.Exit"), 0, "still listening with nothing held")
    eq(#PE.errors, 0)
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
