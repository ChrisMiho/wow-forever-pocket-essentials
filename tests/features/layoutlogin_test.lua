-- Rules for the layout at login and the removal of layouts, 0.26.0
-- (docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, Part B): the character's mark and the
-- switch back to ours after the game changed the layout (B1), the "Use the Pocket layout" row and Start
-- over (B2), "Remove the old shared layout" (B4) and the layout half of "Start as a new player"
-- (B5, PE.ControllerLayout:ForgetLayouts). This file runs with today's rules (it is not in
-- OLD_ROWS_FILES, run.lua): every character has its own layout, "<name> -PE".
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local OWN = "Forgot Growl -PE"
local SHARED = "Pocket Essentials"
local RELOAD = "Reload to finish the layout change."
local SWITCHED_ON = "This character now uses the Screen layout. Open the settings and tap Reload now to finish."
local ANOTHER = "Another Edit Mode layout is active. Tap Use the Pocket layout to go back to \"" .. OWN .. "\"."
local EDIT_MODE = "Close Edit Mode first."
local WAIT_FIGHT = "Updating the layout after this fight."
local OLD_ASK = "Tap again to delete the old shared layout \"Pocket Essentials\". No other layout is touched."
local BACK_LINE = "ours was active when last seen, \"%s\" is active now: switching back"

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

-- A saved layout as the game stores it (stand-in: Account 1, Character 2, Gamepad style 1).
local function saved(name, layoutType, style)
    return { layoutName = name, layoutType = layoutType or 1, interfaceStyle = style or 1, systems = {
        { system = 2, isInDefaultPosition = true, settings = {},
          anchorInfo = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 1, offsetY = 2 } },
    } }
end

-- The character "Forgot Growl" logs in with the Gamepad UI on, the layout feature saved on and
-- the Debug log on. o.list / o.active: the saved Edit Mode layouts and the active index (counting
-- the three presets; 3 is the Gamepad preset). o.saved / o.char: the two saved files.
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
        if o.setup then o.setup(c2) end
    end })
    return c, PE, PE:GetModule("ctrlLayout")
end

local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

-- The next login of the same character: the saved files and the layouts the last client left.
-- o.active: the layout the game comes up with (nil: as it was left).
local function relogin(c, o)
    o = o or {}
    local layouts = deepCopy(c.world.layouts)
    if o.active then layouts.activeLayout = o.active end
    return client({ saved = rawget(c.env, "PocketEssentialsDB"), char = charDB(c), layouts = layouts, setup = o.setup })
end

local function indexOf(c, name, layoutType)
    for i, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == name and (layoutType == nil or l.layoutType == layoutType) then return 3 + i, l end
    end
    return nil
end

local function names(c)
    local out = {}
    for i, l in ipairs(c.world.layouts.layouts) do out[i] = l.layoutName end
    return out
end

local function lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: layout: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function logged(c, text)
    local n = 0
    for _, l in ipairs(lines(c)) do if l == text then n = n + 1 end end
    return n
end

local function chatCount(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line == text then n = n + 1 end end
    return n
end

local function reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

local function status(mod)
    local s = mod:status()
    return type(s) == "table" and s or { s }
end

local function has(list, text)
    for _, l in ipairs(list) do if l == text then return true end end
    return false
end

local function row(mod, label)
    for _, o in ipairs(mod.options) do if o.label == label then return o end end
    return nil
end

local function shown(mod, label)
    local o = row(mod, label)
    check(o ~= nil, "no row " .. label)
    return type(o.shown) ~= "function" or o.shown(mod) == true
end

local function tap(c, PE, mod, label)
    local o = row(mod, label)
    check(o ~= nil and type(o.action) == "function", "no action row " .. label)
    PE:Safe("ctrlLayout", o.action, mod)
    c:advance(0.1)
end

local function calls(c, name) return #c:callsTo("C_EditMode." .. name) end

-- The player picks a layout in Edit Mode while the addon is running: Edit Mode is open when the
-- game says so, and closed afterwards.
local function pick(c, index)
    c.world.editMode = true
    c.world.layouts.activeLayout = index
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    c.world.editMode = false
end

-- The game itself changes the layout during the session: Edit Mode was never open.
local function gameChanges(c, index)
    c.world.layouts.activeLayout = index
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
end

-- The character switched on from its own layout "Mine" (so that one is remembered), then logged
-- in once more with ours active: the mark is set. Layouts: Acct (4), Mine (5), ours (6).
local MINE = { name = "Mine", layoutType = 2 }
local function settled()
    local a = client({ list = { saved("Acct", 1), saved("Mine", 2) }, active = 5 })
    eq(names(a), { "Acct", "Mine", OWN })
    eq(a.world.layouts.activeLayout, 6)
    eq(charDB(a).ctrlLayoutPrev, MINE)
    local c, PE, mod = relogin(a)
    eq(c.world.layouts.activeLayout, 6)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(reloadReason(PE), nil)
    return c, PE, mod
end

---------------------------------------------------------------------------
-- B1: the mark, and the switch back at login
---------------------------------------------------------------------------

test("mark: a first switch-on sets it, and a login with ours active keeps it", function()
    local a, PEa = client({ list = { saved("Mine", 2) }, active = 4 })
    eq(charDB(a).ctrlSeenOurs, true)
    eq(reloadReason(PEa), RELOAD)
    local c, PE = relogin(a)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(calls(c, "SetActiveLayout"), 0)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: ours was active last session and the game comes up on its Gamepad preset: ours is made active again", function()
    local b = settled()
    local c, PE, mod = relogin(b, { active = 3 })
    eq(c.world.layouts.activeLayout, 6, "ours is not the active layout")
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c:callsTo("C_EditMode.SetActiveLayout")[1].args[1], 6)
    eq(calls(c, "OnLayoutAdded"), 0, "a layout was added")
    eq(names(c), { "Acct", "Mine", OWN })
    eq(reloadReason(PE), RELOAD)
    eq(#PE.reloadReasons, 1, "more than one reload asked for")
    eq(chatCount(c, SWITCHED_ON), 1)
    eq(logged(c, BACK_LINE:format("Gamepad")), 1)
    eq(charDB(c).ctrlLayoutPrev, MINE, "the layout to go back to was overwritten")
    eq(charDB(c).ctrlSeenOurs, true)
    eq(#PE.errors, 0)
    c:assertClean()
    -- The next login (the reload): the pieces are placed, nothing more is switched or asked.
    local d, PEd = relogin(c)
    check(PEd.ControllerLayout:HubSpot() ~= nil, "the pieces were not placed at the next login")
    eq(calls(d, "SetActiveLayout"), 0)
    eq(reloadReason(PEd), nil)
    eq(logged(d, BACK_LINE:format("Gamepad")), 1, "the switch back was logged again")
    eq(charDB(d).ctrlLayoutPrev, MINE)
    eq(#PEd.errors, 0)
    d:assertClean()
end)

test("login: the same with another saved layout active", function()
    local b = settled()
    local c, PE = relogin(b, { active = 4 })
    eq(c.world.layouts.activeLayout, 6)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(calls(c, "SaveLayouts"), 0, "a layout was written")
    eq(reloadReason(PE), RELOAD)
    eq(chatCount(c, SWITCHED_ON), 1)
    eq(logged(c, BACK_LINE:format("Acct")), 1)
    eq(charDB(c).ctrlLayoutPrev, MINE, "the layout to go back to was overwritten")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: the pieces are not placed in the session that switches back until ours reads as active", function()
    local b = settled()
    local c, PE = relogin(b, { active = 3, setup = function(c2) c2.world.layoutsLag = true end })
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 3, "the stand-in reports the change only after a reload")
    eq(PE.ControllerLayout:HubSpot(), nil)
    eq(charDB(c).ctrlSeenOurs, true, "the mark was turned off by a game that reports the change late")
    -- Review of 0.26.0, finding 4: the row does not offer what was just done and waits for its reload.
    eq(shown(PE:GetModule("ctrlLayout"), "Use the Pocket layout"), false, "Use the Pocket layout is drawn while the switch waits for its reload")
    -- A later look in the same session does not turn it off either.
    c:fire("PLAYER_ENTERING_WORLD", false, false)
    c:advance(0.1)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(calls(c, "SetActiveLayout"), 1, "switched a second time")
end)

test("a layout picked during the session turns the mark off, and the next login leaves that layout alone", function()
    local b, PEb, modB = settled()
    eq(shown(modB, "Use the Pocket layout"), false, "the row is drawn while ours is active")
    pick(b, 4)
    eq(charDB(b).ctrlSeenOurs, false)
    eq(calls(b, "SetActiveLayout"), 0, "the pick was undone")
    eq(PEb.ControllerLayout:HubSpot(), nil, "the pieces stay placed on another layout")
    check(has(status(modB), ANOTHER), "the status does not name the character's layout: " .. T.show(status(modB)))
    eq(shown(modB, "Use the Pocket layout"), true)

    local c, PE, mod = relogin(b)
    eq(c.world.layouts.activeLayout, 4, "the picked layout was changed at login")
    eq(calls(c, "SetActiveLayout") + calls(c, "SaveLayouts") + calls(c, "OnLayoutAdded"), 0)
    eq(reloadReason(PE), nil)
    eq(chatCount(c, SWITCHED_ON), 0)
    eq(logged(c, BACK_LINE:format("Acct")), 0)
    eq(charDB(c).ctrlSeenOurs, false)
    check(has(status(mod), ANOTHER), "the status does not name the character's layout: " .. T.show(status(mod)))
    eq(shown(mod, "Use the Pocket layout"), true)
    eq(#PE.errors, 0)
    c:assertClean()

    -- A tap on the row is the player's consent: ours again, the remembered layout kept.
    tap(c, PE, mod, "Use the Pocket layout")
    eq(c.world.layouts.activeLayout, 6)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(reloadReason(PE), RELOAD)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(shown(mod, "Use the Pocket layout"), false)
    eq(logged(c, "the player asked for ours, \"Acct\" is active now: switching back"), 1)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("a layout the game makes active during the session, Edit Mode closed, keeps the mark: the next login switches back", function()
    local b, PEb, modB = settled()
    gameChanges(b, 4)
    eq(charDB(b).ctrlSeenOurs, true, "the mark was turned off by a change the player did not make")
    eq(calls(b, "SetActiveLayout"), 0, "switched during the session")
    eq(PEb.ControllerLayout:HubSpot(), nil, "the pieces stay placed on another layout")
    check(has(status(modB), ANOTHER), T.show(status(modB)))
    eq(shown(modB, "Use the Pocket layout"), true)
    local said = "another layout is active now and Edit Mode was not open: the next login switches back, or tap Use the Pocket layout"
    eq(logged(b, said), 1)
    -- Another look in the same session says it once only.
    b:fire("PLAYER_ENTERING_WORLD", false, false)
    b:advance(0.1)
    eq(logged(b, said), 1)
    eq(charDB(b).ctrlSeenOurs, true)

    local c, PE = relogin(b)
    eq(c.world.layouts.activeLayout, 6, "ours was not made active again at the next login")
    eq(calls(c, "SetActiveLayout"), 1)
    eq(reloadReason(PE), RELOAD)
    eq(logged(c, BACK_LINE:format("Acct")), 1)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- Counts the reads of EditModeManagerFrame's IsShown and IsEditModeActive (wrapped before the
-- addon loads).
local function editModeReads(c)
    local o = { n = 0 }
    local m = rawget(c.env, "EditModeManagerFrame")
    for _, name in ipairs({ "IsShown", "IsEditModeActive" }) do
        local f = m[name]
        rawset(m, name, function(...) o.n = o.n + 1 return f(...) end)
    end
    return o
end

test("the mark reads Edit Mode's window only at a look that finds another layout active", function()
    local b = settled()
    local reads
    local c, PE = relogin(b, { setup = function(c2) reads = editModeReads(c2) end })
    c:advance(2)
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(reads.n, 0, "Edit Mode read at a login on ours")
    eq(charDB(c).ctrlSeenOurs, true)
    pick(c, 4)
    check(reads.n > 0, "the pick was judged without a look at Edit Mode")
    eq(charDB(c).ctrlSeenOurs, false)
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- Review of 0.26.0, finding 2: the limits of the switch back at login
---------------------------------------------------------------------------

local LEFT_LIMIT = "switched back at the last two logins and \"Gamepad\" is active again: left alone, Use the Pocket layout puts ours back"

test("login with the Gamepad UI off: nothing is switched back, the mark stays, and a login with it on recovers", function()
    local b = settled()
    local c, PE, mod = relogin(b, { active = 3, setup = function(c2) c2.world.gamepadUI = false end })
    eq(calls(c, "SetActiveLayout") + calls(c, "SaveLayouts") + calls(c, "OnLayoutAdded"), 0, "switched with the Gamepad UI off")
    eq(c.world.layouts.activeLayout, 3)
    eq(reloadReason(PE), nil)
    eq(chatCount(c, SWITCHED_ON), 0)
    eq(logged(c, BACK_LINE:format("Gamepad")), 0)
    eq(logged(c, "ours was active when last seen, \"Gamepad\" is active now, and the Gamepad UI is off: left alone"), 1)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(charDB(c).ctrlBackRuns, nil)
    eq(PE:IsModuleEnabled("ctrlLayout"), true)
    eq(mod ~= nil, true)
    eq(#PE.errors, 0)
    c:assertClean()
    local d, PEd = relogin(c, { active = 3 })
    eq(d.world.layouts.activeLayout, 6)
    eq(reloadReason(PEd), RELOAD)
    eq(charDB(d).ctrlBackRuns, 1)
end)

test("login: the switch back runs at two logins in a row; the third leaves the game's layout and says so", function()
    local b = settled()
    local c1 = relogin(b, { active = 3 })
    eq(c1.world.layouts.activeLayout, 6)
    eq(charDB(c1).ctrlBackRuns, 1)
    local c2, PE2 = relogin(c1, { active = 3 })
    eq(c2.world.layouts.activeLayout, 6)
    eq(charDB(c2).ctrlBackRuns, 2)
    eq(reloadReason(PE2), RELOAD)
    local c3, PE3, mod3 = relogin(c2, { active = 3 })
    eq(calls(c3, "SetActiveLayout") + calls(c3, "SaveLayouts") + calls(c3, "OnLayoutAdded"), 0, "a third switch back")
    eq(c3.world.layouts.activeLayout, 3)
    eq(reloadReason(PE3), nil)
    eq(chatCount(c3, SWITCHED_ON), 0)
    eq(logged(c3, LEFT_LIMIT), 1)
    eq(charDB(c3).ctrlBackRuns, 2)
    eq(shown(mod3, "Use the Pocket layout"), true)
    eq(#PE3.errors, 0)
    c3:assertClean()
    -- The fourth login is left alone too.
    local c4, PE4, mod4 = relogin(c3)
    eq(calls(c4, "SetActiveLayout"), 0)
    eq(logged(c4, LEFT_LIMIT), 2)
    -- A tap on Use the Pocket layout is the player's: ours again, and the count starts again.
    tap(c4, PE4, mod4, "Use the Pocket layout")
    eq(c4.world.layouts.activeLayout, 6)
    eq(charDB(c4).ctrlBackRuns, nil)
    eq(reloadReason(PE4), RELOAD)
    local c5 = relogin(c4, { active = 3 })
    eq(c5.world.layouts.activeLayout, 6, "the switch back does not run again after the player's tap")
    eq(charDB(c5).ctrlBackRuns, 1)
end)

test("login: a login that finds ours active forgets the earlier switch backs", function()
    local b = settled()
    local c1 = relogin(b, { active = 3 })
    local c2 = relogin(c1, { active = 3 })
    eq(charDB(c2).ctrlBackRuns, 2)
    local c3 = relogin(c2) -- the reload: ours is active
    eq(calls(c3, "SetActiveLayout"), 0)
    eq(charDB(c3).ctrlBackRuns, nil)
    local c4 = relogin(c3, { active = 3 })
    eq(c4.world.layouts.activeLayout, 6)
    eq(charDB(c4).ctrlBackRuns, 1)
end)

test("Start over at the switch back's limit makes ours active and forgets the count", function()
    local b = settled()
    local c2 = relogin(relogin(b, { active = 3 }), { active = 3 })
    local c, PE, mod = relogin(c2, { active = 3 })
    eq(c.world.layouts.activeLayout, 3)
    tap(c, PE, mod, "Rebuild the layout")
    eq(charDB(c).ctrlBackRuns, 2, "one tap changed something")
    tap(c, PE, mod, "Rebuild the layout")
    eq(c.world.layouts.activeLayout, 6)
    eq(charDB(c).ctrlBackRuns, nil)
    eq(reloadReason(PE), RELOAD)
end)

test("a pick of ours during the session sets the mark again", function()
    local b = settled()
    pick(b, 3)
    eq(charDB(b).ctrlSeenOurs, false)
    pick(b, 6)
    eq(charDB(b).ctrlSeenOurs, true)
    eq(calls(b, "SetActiveLayout"), 0)
end)

test("Use the Pocket layout: with Edit Mode open it says so and changes nothing; in a fight it waits for the end", function()
    local b = settled()
    pick(b, 3)
    local c, PE, mod = relogin(b)
    c.world.editMode = true
    tap(c, PE, mod, "Use the Pocket layout")
    eq(calls(c, "SetActiveLayout"), 0)
    check(has(status(mod), EDIT_MODE), T.show(status(mod)))
    c.world.editMode = false
    c:enterCombat()
    tap(c, PE, mod, "Use the Pocket layout")
    eq(calls(c, "SetActiveLayout"), 0, "switched in a fight")
    check(has(status(mod), WAIT_FIGHT), T.show(status(mod)))
    c:leaveCombat()
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(PE:IsModuleEnabled("ctrlLayout"), true)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: a save from before 0.26.0 has no mark; with a layout record the character recovers at its first login", function()
    local b = settled()
    charDB(b).ctrlSeenOurs = nil
    local c, PE = relogin(b, { active = 3 })
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(logged(c, BACK_LINE:format("Gamepad")), 1)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: a 0.25.0 character on the shared layout, come up on the Gamepad preset, gets its own layout made and active", function()
    -- As 0.25.0 left it with the row Off: a layout to go back to, no record of its own, no mark.
    local c, PE = client({ list = { saved(SHARED, 1), saved("Mine", 2) }, active = 3, char = { ctrlLayoutPrev = { name = "Mine", layoutType = 2 } } })
    eq(names(c), { SHARED, "Mine", OWN })
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(logged(c, BACK_LINE:format("Gamepad")), 1)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(charDB(c).ctrlOwn.name, OWN)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: a character with no record at all is switched on as before, and what was active is remembered", function()
    local c, PE = client({ list = { saved("Acct", 1) }, active = 4 })
    eq(names(c), { "Acct", OWN })
    eq(c.world.layouts.activeLayout, 5)
    eq(charDB(c).ctrlLayoutPrev, { name = "Acct", layoutType = 1 })
    eq(reloadReason(PE), RELOAD)
    eq(chatCount(c, SWITCHED_ON), 1)
    eq(logged(c, BACK_LINE:format("Acct")), 0, "a first switch-on is not a switch back")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: a record but no layout of ours saved any more: nothing is switched, the row offers it", function()
    local b = settled()
    local layouts = { layouts = { saved("Acct", 1), saved("Mine", 2) }, activeLayout = 3 }
    local c, PE, mod = client({ saved = rawget(b.env, "PocketEssentialsDB"), char = charDB(b), layouts = layouts })
    eq(calls(c, "SetActiveLayout") + calls(c, "SaveLayouts") + calls(c, "OnLayoutAdded"), 0)
    eq(reloadReason(PE), nil)
    eq(shown(mod, "Use the Pocket layout"), true)
    tap(c, PE, mod, "Use the Pocket layout")
    eq(names(c), { "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 6)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login in a fight: nothing is switched until the fight is over", function()
    local b = settled()
    local c, PE = relogin(b, { active = 3, setup = function(c2) c2.world.inCombat = true end })
    eq(calls(c, "SetActiveLayout"), 0, "switched in a fight")
    eq(c.world.layouts.activeLayout, 3)
    eq(charDB(c).ctrlSeenOurs, true, "the mark was turned off while the check waits")
    c:leaveCombat()
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login with Edit Mode open: nothing is switched until it is closed", function()
    local b = settled()
    local c, PE = relogin(b, { active = 3, setup = function(c2) c2.world.editMode = true end })
    eq(calls(c, "SetActiveLayout"), 0, "switched with Edit Mode open")
    eq(charDB(c).ctrlSeenOurs, true, "the mark was turned off while the check waits")
    eq(logged(c, "ours was active when last seen, \"Gamepad\" is active now: waiting for Edit Mode to close"), 1)
    eq(PE:IsModuleEnabled("ctrlLayout"), true)
    -- Still open at the next event: still nothing, and the line is not repeated.
    c:fire("PLAYER_ENTERING_WORLD", false, false)
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 0)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(logged(c, "ours was active when last seen, \"Gamepad\" is active now: waiting for Edit Mode to close"), 1)
    c.world.editMode = false
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(logged(c, BACK_LINE:format("Gamepad")), 1)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login with Edit Mode open: a layout picked there before it closes is the player's and is left alone", function()
    local b = settled()
    local c, PE = relogin(b, { active = 3, setup = function(c2) c2.world.editMode = true end })
    c.world.layouts.activeLayout = 4
    c.world.editMode = false
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(calls(c, "SetActiveLayout"), 0)
    eq(c.world.layouts.activeLayout, 4)
    eq(charDB(c).ctrlSeenOurs, false)
    eq(reloadReason(PE), nil)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login: a switch back the game refuses keeps the remembered layout and the mark, and the next login tries again", function()
    local b = settled()
    local c, PE = relogin(b, { active = 3, setup = function(c2) c2.world.layoutCallFails.SetActiveLayout = true end })
    eq(c.world.layouts.activeLayout, 3)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(PE:IsModuleEnabled("ctrlLayout"), true, "a login's refusal switched the feature off")
    c:fire("PLAYER_ENTERING_WORLD", false, false)
    c:advance(0.1)
    eq(charDB(c).ctrlSeenOurs, true)
    local d, PEd = relogin(c)
    eq(d.world.layouts.activeLayout, 6)
    eq(reloadReason(PEd), RELOAD)
    eq(charDB(d).ctrlLayoutPrev, MINE)
end)

test("the feature switched off forgets the mark with the remembered layout", function()
    local b, PEb = settled()
    PEb:SetModuleEnabled("ctrlLayout", false)
    b:advance(0.1)
    eq(b.world.layouts.activeLayout, 5, "the remembered layout was not put back")
    eq(charDB(b).ctrlLayoutPrev, nil)
    eq(charDB(b).ctrlSeenOurs, nil)
    eq(charDB(b).ctrlBackRuns, nil)
end)

---------------------------------------------------------------------------
-- B2: Start over
---------------------------------------------------------------------------

test("Start over with another layout active rebuilds ours and makes it active", function()
    local b = settled()
    pick(b, 3)
    local c, PE, mod = relogin(b)
    eq(c.world.layouts.activeLayout, 3)
    tap(c, PE, mod, "Rebuild the layout")
    eq(calls(c, "SaveLayouts") + calls(c, "SetActiveLayout"), 0, "one tap changed something")
    tap(c, PE, mod, "Rebuild the layout")
    eq(calls(c, "SaveLayouts"), 1, "ours was not rebuilt")
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 6)
    eq(names(c), { "Acct", "Mine", OWN })
    eq(reloadReason(PE), RELOAD)
    eq(charDB(c).ctrlLayoutPrev, MINE)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("Start over with ours active is as before: rebuilt in place, nothing switched", function()
    local c, PE, mod = settled()
    tap(c, PE, mod, "Rebuild the layout")
    tap(c, PE, mod, "Rebuild the layout")
    eq(calls(c, "SaveLayouts"), 1)
    eq(calls(c, "SetActiveLayout"), 0)
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
end)

-- 0.26.0: the row that let a layout the game did not keep be tried again is built in; Start over
-- does it now, and the tab says so.
test("Start over lets a layout the game did not keep be tried again at the next reload", function()
    local NOT_KEPT = "The game did not keep this character's own layout, so the shared layout \"Pocket Essentials\" stays in use. "
        .. "Rebuild the layout (Start over) tries again."
    local a = client({ setup = function(c2) c2.world.characterLayouts = "drop" end })
    eq(charDB(a).ctrlOwn.notKept, OWN)
    eq(names(a), { SHARED })
    -- The next login does not try by itself, and the tab says what does.
    local c, PE, mod = relogin(a)
    eq(calls(c, "SaveLayouts"), 0, "tried again by itself")
    eq(charDB(c).ctrlOwn.notKept, OWN)
    check(has(status(mod), NOT_KEPT), T.show(status(mod)))
    eq(reloadReason(PE), nil)
    tap(c, PE, mod, "Rebuild the layout")
    eq(charDB(c).ctrlOwn.notKept, OWN, "one tap changed something")
    tap(c, PE, mod, "Rebuild the layout")
    eq(charDB(c).ctrlOwn.notKept, nil)
    eq(reloadReason(PE), RELOAD)
    eq(logged(c, "start over: the character's own layout is tried again at the next reload"), 1)
    eq(#PE.errors, 0)
    -- After the reload the character's own layout is made and active.
    local c2, PE2 = relogin(c)
    check(indexOf(c2, OWN, 2) ~= nil, "not tried once more: " .. T.show(names(c2)))
    eq(c2.world.layouts.activeLayout, indexOf(c2, OWN, 2))
    eq(charDB(c2).ctrlOwn.notKept, nil)
    eq(#PE2.errors, 0)
    c2:assertClean()
end)

---------------------------------------------------------------------------
-- B4: Remove the old shared layout
---------------------------------------------------------------------------

-- The character with its own layout active and the shared one still saved:
-- Pocket Essentials (4, Account), Acct (5, Account), Mine (6), ours (7). More settings is open.
local function withShared(setup)
    local a = client({ list = { saved(SHARED, 1), saved("Acct", 1), saved("Mine", 2) }, active = 6 })
    eq(names(a), { SHARED, "Acct", "Mine", OWN })
    eq(a.world.layouts.activeLayout, 7)
    local c, PE, mod = relogin(a, { setup = setup })
    PE.LayoutPlan.moreOpen = true
    return c, PE, mod
end

local REMOVE = "Remove the old shared layout"

test("remove the old shared layout: the row is drawn only under More, with the own layout active and the shared one saved", function()
    local c, PE, mod = withShared()
    eq(shown(mod, REMOVE), true)
    eq(row(mod, REMOVE).button(mod), "Remove")
    PE.LayoutPlan.moreOpen = false
    eq(shown(mod, REMOVE), false, "drawn with More settings closed")
    PE.LayoutPlan.moreOpen = true
    pick(c, 6)
    eq(shown(mod, REMOVE), false, "drawn while another layout is active")
    pick(c, 4)
    eq(shown(mod, REMOVE), false, "drawn while the shared layout itself is active")
    pick(c, 7)
    eq(shown(mod, REMOVE), true)
    PE:SetModuleEnabled("ctrlLayout", false)
    c:advance(0.1)
    eq(shown(mod, REMOVE), false, "drawn with the layout off")
end)

test("remove the old shared layout: the settings window draws the row and its button under More settings", function()
    local c, PE = withShared()
    PE:OpenSettings("controller")
    c:advance(0.2)
    local function drawn()
        local texts, buttons, seen = {}, {}, {}
        local function walk(w)
            if seen[w] then return end
            seen[w] = true
            local st = c._state(w)
            if st.type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = buttons[T.labelOf(w)] or w end
            for _, r in ipairs(st.regions) do
                local rs = c._state(r)
                if rs.type == "FontString" and rs.text and rs.text ~= "" and r:IsVisible() then texts[rs.text] = true end
            end
            for _, ch in ipairs(st.children) do walk(ch) end
            if st.scrollChild then walk(st.scrollChild) end
        end
        walk(rawget(c.env, "PocketEssentialsSettingsPanel"))
        return texts, buttons
    end
    local texts, buttons = drawn()
    check(not texts[REMOVE], "drawn while More settings is closed")
    c:click(buttons["Show"])
    c:advance(0.2)
    texts, buttons = drawn()
    check(texts[REMOVE], "the row is not drawn under More settings")
    check(buttons["Remove"], "no Remove button")
    c:click(buttons["Remove"])
    c:advance(0.2)
    texts, buttons = drawn()
    check(buttons["Tap again"], "the button does not read Tap again after one tap")
    eq(calls(c, "OnLayoutDeleted"), 0)
    c:click(buttons["Tap again"])
    c:advance(0.2)
    eq(names(c), { "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 6)
    texts = drawn()
    check(not texts[REMOVE], "the row is still drawn after the removal")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("remove the old shared layout: no row without a shared layout, or with one of that name that is a character's", function()
    local a = client({ list = { saved("Acct", 1), saved(SHARED, 2) }, active = 3 })
    local c, PE, mod = relogin(a)
    PE.LayoutPlan.moreOpen = true
    eq(names(c), { "Acct", SHARED, OWN })
    eq(c.world.layouts.activeLayout, 6)
    eq(shown(mod, REMOVE), false)
end)

test("remove the old shared layout: no row on a game without C_EditMode.OnLayoutDeleted", function()
    local c, _, mod = withShared(function(c2) rawset(c2.env.C_EditMode, "OnLayoutDeleted", nil) end)
    eq(c.world.layouts.activeLayout, 7)
    eq(shown(mod, REMOVE), false)
end)

test("remove the old shared layout: one tap asks and changes nothing; a second tap after 20 seconds asks again", function()
    local c, PE, mod = withShared()
    tap(c, PE, mod, REMOVE)
    eq(calls(c, "SaveLayouts") + calls(c, "OnLayoutDeleted") + calls(c, "SetActiveLayout"), 0)
    eq(names(c), { SHARED, "Acct", "Mine", OWN })
    check(has(status(mod), OLD_ASK), T.show(status(mod)))
    eq(row(mod, REMOVE).button(mod), "Tap again")
    c:advance(21)
    eq(row(mod, REMOVE).button(mod), "Remove")
    check(not has(status(mod), OLD_ASK), "still asking after 20 seconds")
    tap(c, PE, mod, REMOVE)
    eq(calls(c, "SaveLayouts") + calls(c, "OnLayoutDeleted"), 0, "a tap after 20 seconds removed the layout")
    eq(reloadReason(PE), nil)
    eq(#PE.errors, 0)
    c:assertClean()
end)

-- Two taps: only the shared layout goes, ours is still the active one at its new index.
local function removeChecks(c, PE, mod)
    local before = deepCopy(c.world.layouts.layouts)
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    eq(names(c), { "Acct", "Mine", OWN })
    eq(c.world.layouts.layouts, { before[2], before[3], before[4] }, "another layout was changed")
    eq(calls(c, "SaveLayouts"), 1)
    local sent = c:callsTo("C_EditMode.SaveLayouts")[1].args[1].layouts
    eq(#sent, 6)
    for i = 1, 3 do eq({ sent[i].layoutType, sent[i].layoutIndex }, { 0, i - 1 }, "the list does not start with the presets") end
    eq({ sent[4].layoutName, sent[5].layoutName, sent[6].layoutName }, { "Acct", "Mine", OWN })
    eq(calls(c, "OnLayoutDeleted"), 1)
    eq(c:callsTo("C_EditMode.OnLayoutDeleted")[1].args[1], 4, "the index of the layout as it was before the removal")
    eq(c.world.layouts.activeLayout, 6, "ours is not the active layout after the removal")
    eq(indexOf(c, OWN, 2), 6)
    eq(reloadReason(PE), RELOAD)
    eq(shown(mod, REMOVE), false, "the row stays after the removal")
    eq(charDB(c).ctrlSeenOurs, true)
    eq(logged(c, "remove: \"Pocket Essentials\" removed, the game told (index 4)"), 1)
    eq(#PE.errors, 0)
    c:assertClean()
end

test("remove the old shared layout: two taps remove exactly that layout; the game moves the active index down", function()
    local c, PE, mod = withShared()
    removeChecks(c, PE, mod)
    eq(calls(c, "SetActiveLayout"), 0, "the game had ours active already")
    eq(logged(c, "remove: \"" .. OWN .. "\" is still the active layout, at index 6"), 1)
end)

test("remove the old shared layout: a game that leaves the active index as it was gets ours made active again", function()
    local c, PE, mod = withShared(function(c2) c2.world.layoutDeleteStale = true end)
    removeChecks(c, PE, mod)
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c:callsTo("C_EditMode.SetActiveLayout")[1].args[1], 6)
end)

test("remove the old shared layout: the next login finds ours active and places the pieces", function()
    local c, PE, mod = withShared()
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    local d, PEd = relogin(c)
    eq(d.world.layouts.activeLayout, 6)
    check(PEd.ControllerLayout:HubSpot() ~= nil, "the pieces were not placed")
    eq(calls(d, "SetActiveLayout"), 0)
    eq(#PEd.errors, 0)
    d:assertClean()
end)

test("remove the old shared layout: in a fight it waits; with Edit Mode open it says so", function()
    local c, PE, mod = withShared()
    c.world.editMode = true
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    eq(calls(c, "SaveLayouts") + calls(c, "OnLayoutDeleted"), 0, "removed with Edit Mode open")
    check(has(status(mod), EDIT_MODE), T.show(status(mod)))
    c.world.editMode = false
    c:enterCombat()
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    eq(calls(c, "SaveLayouts") + calls(c, "OnLayoutDeleted"), 0, "removed in a fight")
    c:leaveCombat()
    c:advance(0.1)
    eq(names(c), { "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 6)
end)

test("remove the old shared layout: a save the game refuses removes nothing and says so", function()
    local c, PE, mod = withShared(function(c2) c2.world.layoutCallFails.SaveLayouts = true end)
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    eq(names(c), { SHARED, "Acct", "Mine", OWN })
    eq(calls(c, "OnLayoutDeleted"), 0, "the game was told of a removal that was not saved")
    eq(c.world.layouts.activeLayout, 7)
    eq(reloadReason(PE), nil)
    check(has(status(mod), "The old shared layout could not be removed. The debug log says why."), T.show(status(mod)))
    eq(#PE.errors, 1)
end)

-- Review of 0.26.0, finding 7: the list was saved without the layout and the game then refused
-- to be told: the layout is gone all the same, so it is a change and the reload is asked for.
test("remove the old shared layout: a removal the game only half takes is said as it is, and the reload is asked for", function()
    local HALF = "The old shared layout was removed from the saved list; reload to finish."
    local c, PE, mod = withShared(function(c2) c2.world.layoutCallFails.OnLayoutDeleted = true end)
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    eq(names(c), { "Acct", "Mine", OWN })
    eq(calls(c, "SaveLayouts"), 1)
    eq(calls(c, "OnLayoutDeleted"), 1)
    eq(reloadReason(PE), RELOAD, "no reload asked for though the layout is gone")
    check(has(status(mod), HALF), T.show(status(mod)))
    check(not has(status(mod), "The old shared layout could not be removed. The debug log says why."), T.show(status(mod)))
    eq(c.world.layouts.activeLayout, 6, "ours is not the active layout after the removal")
    eq(charDB(c).ctrlSeenOurs, true)
    local said = 0
    for _, l in ipairs(lines(c)) do
        if l:find("^remove: \"Pocket Essentials\" is gone from the saved list, but the game was not told: C_EditMode%.OnLayoutDeleted failed") then
            said = said + 1
        end
        check(not l:find("not removed", 1, true), "the log says not removed: " .. l)
    end
    eq(said, 1, table.concat(lines(c), "\n"))
    eq(#PE.errors, 1)
    -- The reload finishes it: ours active and placed, the row gone.
    local d, PEd, modD = relogin(c)
    PEd.LayoutPlan.moreOpen = true
    eq(d.world.layouts.activeLayout, 6)
    check(PEd.ControllerLayout:HubSpot() ~= nil, "the pieces were not placed")
    eq(shown(modD, REMOVE), false)
end)

-- Review of 0.26.0, finding 9: the game may report the layouts while the removal is under way,
-- with an active index that names nothing; the mark must not be turned off by that look.
test("remove the old shared layout: a look at the layouts in the middle of the removal keeps the mark and the pieces", function()
    local c, PE, mod = withShared(function(c2) c2.world.layoutDeleteStale = true end)
    -- Edit Mode was open at an earlier look, and no look came since it closed.
    c.world.editMode = true
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    c.world.editMode = false
    local real = c.env.C_EditMode.OnLayoutDeleted
    rawset(c.env.C_EditMode, "OnLayoutDeleted", function(...)
        real(...)
        c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    end)
    tap(c, PE, mod, REMOVE)
    tap(c, PE, mod, REMOVE)
    eq(names(c), { "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 6)
    eq(charDB(c).ctrlSeenOurs, true, "the mark was turned off in the middle of the removal")
    check(PE.ControllerLayout:HubSpot() ~= nil, "the pieces were put back and not placed again")
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- B5, the layout half: PE.ControllerLayout:ForgetLayouts(done)
---------------------------------------------------------------------------

local function forget(c, PE)
    local got = {}
    PE.ControllerLayout:ForgetLayouts(function(ok, text) got[#got + 1] = { ok, text } end)
    c:advance(0.1)
    return got
end

test("forget layouts: both of ours removed, the Gamepad preset active, done called once, nothing saved or reloaded", function()
    local c, PE = withShared()
    local before = deepCopy(c.world.layouts.layouts)
    local char, account = deepCopy(charDB(c)), deepCopy(rawget(c.env, "PocketEssentialsDB").options)
    local got = forget(c, PE)
    eq(got, { { true, "the Gamepad preset made active, 2 layouts removed" } })
    eq(c.world.layouts.layouts, { before[2], before[3] }, "another layout was changed")
    eq(c.world.layouts.activeLayout, 3)
    eq(calls(c, "OnLayoutDeleted"), 2)
    eq({ c:callsTo("C_EditMode.OnLayoutDeleted")[1].args[1], c:callsTo("C_EditMode.OnLayoutDeleted")[2].args[1] }, { 7, 4 },
        "the highest index first")
    eq(#c:callsTo("C_UI.Reload"), 0)
    eq(reloadReason(PE), nil)
    eq(charDB(c), char, "the character's saved table was written")
    eq(rawget(c.env, "PocketEssentialsDB").options, account, "the account's options were written")
    eq(PE.ControllerLayout:HubSpot(), nil, "the pieces stay placed")
    eq(logged(c, "forget: done: the Gamepad preset made active, 2 layouts removed"), 1)
    -- A layout change the game reports afterwards writes nothing saved either.
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    eq(charDB(c), char)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("forget layouts: a game that leaves the active index as it was still ends on the Gamepad preset", function()
    local c, PE = withShared(function(c2) c2.world.layoutDeleteStale = true end)
    local got = forget(c, PE)
    eq(got[1][1], true)
    eq(names(c), { "Acct", "Mine" })
    eq(c.world.layouts.activeLayout, 3)
end)

test("forget layouts: with another layout active nothing is made active, and ours are removed all the same", function()
    local c, PE = withShared()
    pick(c, 5)
    local got = forget(c, PE)
    eq(got, { { true, "ours was not the active layout, 2 layouts removed" } })
    eq(names(c), { "Acct", "Mine" })
    eq(c.world.layouts.activeLayout, 4, "Acct is not the active layout any more")
    eq(calls(c, "SetActiveLayout"), 0)
end)

-- Review of 0.26.0, finding 8: a layout of the player's made after ours and active: it stays
-- the active one whatever the game does with the active index at a removal.
-- Pocket Essentials (4), Mine (5), ours (6), Later (7, active).
local function laterActive(stale)
    local a = client({ list = { saved(SHARED, 1), saved("Mine", 2) }, active = 5 })
    eq(names(a), { SHARED, "Mine", OWN })
    charDB(a).ctrlSeenOurs = false -- "Later" was picked in Edit Mode
    local layouts = deepCopy(a.world.layouts)
    layouts.layouts[4] = saved("Later", 2)
    layouts.activeLayout = 7
    local c, PE = client({ saved = rawget(a.env, "PocketEssentialsDB"), char = charDB(a), layouts = layouts,
        setup = function(c2) c2.world.layoutDeleteStale = stale end })
    eq(names(c), { SHARED, "Mine", OWN, "Later" })
    eq(c.world.layouts.activeLayout, 7)
    eq(calls(c, "SetActiveLayout"), 0)
    return c, PE
end

for _, stale in ipairs({ false, true }) do
    test("forget layouts: the player's own layout made after ours stays the active one"
        .. (stale and " (a game that leaves the active index as it was)" or " (a game that moves the active index)"), function()
        local c, PE = laterActive(stale)
        local got = forget(c, PE)
        eq(got, { { true, "ours was not the active layout, 2 layouts removed" } })
        eq(names(c), { "Mine", "Later" })
        eq(c.world.layouts.activeLayout, 5, "\"Later\" is not the active layout any more")
        eq(#PE.errors, 0)
        c:assertClean()
    end)
end

test("forget layouts: with a game preset active that preset stays active", function()
    local c, PE = withShared()
    pick(c, 1)
    local got = forget(c, PE)
    eq(got, { { true, "ours was not the active layout, 2 layouts removed" } })
    eq(names(c), { "Acct", "Mine" })
    eq(c.world.layouts.activeLayout, 1)
end)

test("forget layouts: a removal the game only half takes counts as removed, and the text says so", function()
    local c, PE = withShared(function(c2) c2.world.layoutCallFails.OnLayoutDeleted = true end)
    local got = forget(c, PE)
    eq(got, { { true, "the Gamepad preset made active, 2 layouts removed, the game was not told of 2" } })
    eq(names(c), { "Acct", "Mine" })
    eq(c.world.layouts.activeLayout, 3)
end)

test("forget layouts: with the shared layout active, and no layout of the character's own", function()
    local c, PE = client({ list = { saved(SHARED, 1), saved("Mine", 2) }, active = 4,
        saved = { enabled = { ctrlLayout = false } }, char = {} })
    local got = forget(c, PE)
    eq(got, { { true, "the Gamepad preset made active, 1 layout removed" } })
    eq(names(c), { "Mine" })
    eq(c.world.layouts.activeLayout, 3)
end)

test("forget layouts: nothing of ours saved: done is still called", function()
    local c, PE = client({ list = { saved("Mine", 2) }, active = 4, saved = { enabled = { ctrlLayout = false } } })
    local got = forget(c, PE)
    eq(got, { { true, "ours was not the active layout, 0 layouts removed" } })
    eq(names(c), { "Mine" })
    eq(c.world.layouts.activeLayout, 4)
    eq(calls(c, "SaveLayouts") + calls(c, "OnLayoutDeleted") + calls(c, "SetActiveLayout"), 0)
end)

test("forget layouts: in a fight or with Edit Mode open it refuses and changes nothing", function()
    local c, PE = withShared()
    c:enterCombat()
    eq(forget(c, PE), { { false, "Not in a fight." } })
    c:leaveCombat()
    c:advance(0.1)
    c.world.editMode = true
    eq(forget(c, PE), { { false, EDIT_MODE } })
    eq(names(c), { SHARED, "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 7)
    eq(calls(c, "SaveLayouts") + calls(c, "OnLayoutDeleted") + calls(c, "SetActiveLayout"), 0)
    eq(#PE.errors, 0)
end)

test("forget layouts: a layout that cannot be removed is logged and counted, and done is still called", function()
    local c, PE = withShared(function(c2) c2.world.layoutCallFails.SaveLayouts = true end)
    local got = forget(c, PE)
    eq(got, { { true, "the Gamepad preset made active, 0 layouts removed, 2 could not be removed" } })
    eq(names(c), { SHARED, "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 3)
    check(#PE.errors >= 1, "the failure is not on the Errors page")
    local notRemoved = 0
    for _, l in ipairs(lines(c)) do
        if l:find("^remove: \"[^\"]+\" not removed: C_EditMode%.SaveLayouts failed") then notRemoved = notRemoved + 1 end
    end
    eq(notRemoved, 2, table.concat(lines(c), "\n"))
end)

test("forget layouts: on a game without OnLayoutDeleted nothing is removed, and done is still called", function()
    local c, PE = withShared(function(c2) rawset(c2.env.C_EditMode, "OnLayoutDeleted", nil) end)
    local got = forget(c, PE)
    eq(got, { { true, "the Gamepad preset made active, 0 layouts removed, 2 could not be removed" } })
    eq(names(c), { SHARED, "Acct", "Mine", OWN })
    eq(c.world.layouts.activeLayout, 3)
    eq(calls(c, "SaveLayouts"), 0)
end)

test("forget layouts: an error in done does not stop anything", function()
    local c, PE = withShared()
    PE.ControllerLayout:ForgetLayouts(function() error("the caller's own fault") end)
    c:advance(0.1)
    eq(names(c), { "Acct", "Mine" })
    eq(#PE.errors, 1)
end)

---------------------------------------------------------------------------
-- Review of 0.26.0, finding 1: a fresh layout is in step with the settings
---------------------------------------------------------------------------

local function inStepLines(c)
    local n = 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find("ctrlLayout: in step:", 1, true) then n = n + 1 end
    end
    return n
end

-- A first switch-on, then the reload it asks for: the layout is saved once, nothing is written
-- again, and no second reload is asked for.
local function freshChecks(a, PEa, lag)
    eq(calls(a, "SaveLayouts"), 1, "the first switch-on saved the layout more than once")
    eq(inStepLines(a), 0, "a fresh layout was written again")
    eq(#PEa.reloadReasons, 1, "not exactly one reload asked for")
    eq(reloadReason(PEa), RELOAD)
    eq(chatCount(a, SWITCHED_ON), 1)
    eq(#PEa.errors, 0)
    if lag then
        -- The game took the switch and reports it from the reload on.
        a.world.layouts.activeLayout = indexOf(a, OWN, 2)
    end
    local c, PE = relogin(a)
    eq(c.world.layouts.activeLayout, indexOf(c, OWN, 2))
    check(PE.ControllerLayout:HubSpot() ~= nil, "the pieces were not placed after the reload")
    eq(calls(c, "SaveLayouts"), 0, "the layout was written again after the reload")
    eq(inStepLines(c), 0, "a fresh layout was written again after the reload")
    eq(#PE.reloadReasons, 0, "a second reload was asked for")
    for _, line in ipairs(T.chatLines(c)) do
        check(not line:find("Screen layout was", 1, true), "a chat line about the layout after the reload: " .. line)
    end
    eq(#PE.errors, 0)
    c:assertClean()
end

test("fresh install: the first switch-on saves the layout once, and the reload finds it in step", function()
    local a, PEa = client({})
    eq(names(a), { OWN })
    freshChecks(a, PEa)
end)

test("fresh install on a game that reports the switch late: one save, one reload", function()
    local a, PEa = client({ setup = function(c2) c2.world.layoutsLag = true end })
    eq(names(a), { OWN })
    eq(shown(PEa:GetModule("ctrlLayout"), "Use the Pocket layout"), false, "Use the Pocket layout is drawn while the switch waits for its reload")
    freshChecks(a, PEa, true)
end)

test("a second character's first login: its layout is saved once and is in step", function()
    local first = client({})
    local a, PEa = client({ saved = rawget(first.env, "PocketEssentialsDB"), layouts = deepCopy(first.world.layouts),
        setup = function(c2) c2.world.playerName, c2.world.playerSurname = "Other", "Hero" end })
    eq(#a.world.layouts.layouts, 2, T.show(names(a)))
    eq(calls(a, "SaveLayouts"), 1)
    eq(inStepLines(a), 0)
    eq(#PEa.reloadReasons, 1)
    local layouts = deepCopy(a.world.layouts)
    local c, PE = client({ saved = rawget(a.env, "PocketEssentialsDB"), char = charDB(a), layouts = layouts,
        setup = function(c2) c2.world.playerName, c2.world.playerSurname = "Other", "Hero" end })
    check(PE.ControllerLayout:HubSpot() ~= nil, "the pieces were not placed after the reload")
    eq(calls(c, "SaveLayouts"), 0, "the layout was written again after the reload")
    eq(inStepLines(c), 0)
    eq(#PE.reloadReasons, 0)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("in step: a layout written with other settings is written again, and the lines do not speak of rows", function()
    local a = client({})
    local c0, PE0 = relogin(a)
    PE0:GetModule("ctrlLayout").opts.b22Wrote.text16 = nil
    local c, PE = relogin(c0)
    eq(calls(c, "SaveLayouts"), 1)
    eq(inStepLines(c), 1)
    eq(chatCount(c, "The Screen layout was updated. Open the settings and tap Reload now to finish."), 1)
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not (line:find("in step:", 1, true) and line:find("rows", 1, true)), line)
    end
    eq(reloadReason(PE), RELOAD)
end)

---------------------------------------------------------------------------
-- Second review of 0.26.0 (minor findings)
---------------------------------------------------------------------------

local LAG = function(c2) c2.world.layoutsLag = true end
local WAITS_RELOAD = "The Pocket layout is switched on. " .. RELOAD
local PICKED = "another layout was picked in Edit Mode; it is left alone at the next login"

test("a layout picked in Edit Mode while the switch back waits for its reload is the player's: the mark goes off and Use the Pocket layout shows", function()
    local b = settled()
    local c, PE, mod = relogin(b, { active = 3, setup = LAG })
    eq(calls(c, "SetActiveLayout"), 1)
    eq(c.world.layouts.activeLayout, 3, "the stand-in reports the change only after a reload")
    eq(shown(mod, "Use the Pocket layout"), false)
    pick(c, 4)
    eq(charDB(c).ctrlSeenOurs, false, "a pick in Edit Mode was taken for the game's late report")
    eq(logged(c, PICKED), 1)
    eq(shown(mod, "Use the Pocket layout"), true, "Use the Pocket layout stays hidden after the player's pick")
    check(has(status(mod), ANOTHER), T.show(status(mod)))
    eq(calls(c, "SetActiveLayout"), 1, "the pick was undone")
    eq(#PE.errors, 0)
    -- The next login leaves the picked layout alone.
    local d, PEd = relogin(c)
    eq(d.world.layouts.activeLayout, 4)
    eq(calls(d, "SetActiveLayout") + calls(d, "SaveLayouts") + calls(d, "OnLayoutAdded"), 0)
    eq(reloadReason(PEd), nil)
    eq(#PEd.errors, 0)
end)

test("while a switch to ours waits for its reload the status says so, not Tap Use the Pocket layout", function()
    local b = settled()
    local c, PE, mod = relogin(b, { active = 3, setup = LAG })
    eq(shown(mod, "Use the Pocket layout"), false)
    check(has(status(mod), WAITS_RELOAD), T.show(status(mod)))
    check(not has(status(mod), ANOTHER), T.show(status(mod)))
    -- A first switch-on on such a game too.
    local a, PEa = client({ list = { saved("Mine", 2) }, active = 4, setup = LAG })
    local modA = PEa:GetModule("ctrlLayout")
    eq(reloadReason(PEa), RELOAD)
    check(has(status(modA), WAITS_RELOAD), T.show(status(modA)))
    eq(#PE.errors + #PEa.errors, 0)
end)

test("the debug line for a layout the game made active says what the next login will do", function()
    local base = "another layout is active now and Edit Mode was not open: "
    -- At the switch back's limit.
    local b = settled()
    charDB(b).ctrlBackRuns = 2
    gameChanges(b, 4)
    eq(logged(b, base .. "the next login leaves it (switched back at the last two logins); tap Use the Pocket layout"), 1, T.show(lines(b)))
    eq(logged(b, base .. "the next login switches back, or tap Use the Pocket layout"), 0)
    -- With the Gamepad UI off.
    local c = settled()
    c.world.gamepadUI = false
    gameChanges(c, 4)
    eq(logged(c, base .. "the next login leaves it while the Gamepad UI is off; tap Use the Pocket layout"), 1, T.show(lines(c)))
    eq(logged(c, base .. "the next login switches back, or tap Use the Pocket layout"), 0)
end)

test("a tap on Use the Pocket layout or Start over says nothing in chat; the login switch back still does", function()
    local b = settled()
    pick(b, 4)
    local c, PE, mod = relogin(b)
    tap(c, PE, mod, "Use the Pocket layout")
    eq(c.world.layouts.activeLayout, 6)
    eq(reloadReason(PE), RELOAD)
    eq(chatCount(c, SWITCHED_ON), 0, "the login's chat line after a tap")
    -- Start over with another layout active.
    pick(c, 4)
    local d, PEd, modD = relogin(c)
    tap(d, PEd, modD, "Rebuild the layout")
    tap(d, PEd, modD, "Rebuild the layout")
    eq(d.world.layouts.activeLayout, 6)
    eq(reloadReason(PEd), RELOAD)
    eq(chatCount(d, SWITCHED_ON), 0, "the login's chat line after Start over")
    -- The login switch back keeps its line.
    local e, PEe = relogin(settled(), { active = 3 })
    eq(chatCount(e, SWITCHED_ON), 1)
    eq(#PE.errors + #PEd.errors + #PEe.errors, 0)
end)

test("forget layouts: a character stepped aside ends on the Gamepad preset too", function()
    local c, PE = withShared()
    pick(c, 5)
    charDB(c).ctrlAside = true
    local got = forget(c, PE)
    eq(got, { { true, "the Gamepad preset made active, 2 layouts removed" } })
    eq(names(c), { "Acct", "Mine" })
    eq(c.world.layouts.activeLayout, 3)
    eq(#PE.errors, 0)
end)

return { known = KNOWN_FAILURES }
