-- Rules for the 0.26.0 hardening round: a login on a character whose own layout ("<name> -PE")
-- is saved and active. The layout's name comes from the character's record from the start of
-- the login (ControllerLayout.lua Snap.OwnStart), so the first look at the active layout, before
-- the login check (Settle), already finds ours: nothing is put back and placed again, nothing is
-- written to Edit Mode, nothing is switched back and the character's mark (ctrlSeenOurs) stays.
-- Before this fix ours read as not active at that first look, so every login put the screen back
-- (the hint box setting written back, then written 0 again) and placed it again.
-- This file runs with today's rules (it is not in OLD_ROWS_FILES, run.lua).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local OWN = "Forgot Growl -PE"
local HINTS = "GamepadShowPersistentInputLegend"

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepCopy(x) end
    return out
end

-- A saved layout as the game stores it (stand-in: Account 1, Character 2, Gamepad style 1).
local function saved(name, layoutType)
    return { layoutName = name, layoutType = layoutType or 1, interfaceStyle = 1, systems = {
        { system = 2, isInDefaultPosition = true, settings = {},
          anchorInfo = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 1, offsetY = 2 } },
    } }
end

-- "Forgot Growl" logs in with the Gamepad UI on, the layout feature on, the Debug log on and the
-- game's hint box setting at 1 (as the player had it). o.saved / o.char: the two saved files;
-- o.layouts: the game's layouts; o.setup: more for the stand-in before the addon loads.
local function client(o)
    o = o or {}
    local file = o.saved or {}
    file.debug = file.debug or {}
    file.debug.on = true
    file.enabled = file.enabled or {}
    file.enabled.ctrlLayout = true
    local c, PE = T.new({ gamepadUI = true, saved = file, savedChar = o.char, setup = function(c2)
        c2.world.layouts = o.layouts or { layouts = { saved("Mine", 2) }, activeLayout = 4 }
        c2.world.playerName, c2.world.playerSurname = "Forgot", "Growl"
        if c2.world.cvars[HINTS] == nil then c2.world.cvars[HINTS] = "1" end
        if o.setup then o.setup(c2) end
    end })
    return c, PE
end

local function charDB(c) return rawget(c.env, "PocketEssentialsCharDB") end

-- The next login of the same character, with the saved files and layouts the last client left
-- (the hint box setting as the last session left it).
local function relogin(c, setup)
    local hints = c.world.cvars[HINTS]
    return client({ saved = rawget(c.env, "PocketEssentialsDB"), char = charDB(c), layouts = deepCopy(c.world.layouts),
        setup = function(c2)
            c2.world.cvars[HINTS] = hints
            if setup then setup(c2) end
        end })
end

local function lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ ctrlLayout: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function logged(c, pattern)
    local n = 0
    for _, l in ipairs(lines(c)) do if l:find(pattern) then n = n + 1 end end
    return n
end

local function calls(c, name) return #c:callsTo(name) end

-- A first login switches on from "Mine" (layout 4) and makes "Forgot Growl -PE" (layout 5); the
-- second login finds ours active and sets the mark. Returns that second client.
local function onTwice()
    local a = client()
    eq(a.world.layouts.layouts[2].layoutName, OWN)
    eq(a.world.layouts.activeLayout, 5)
    local b = relogin(a)
    eq(b.world.layouts.activeLayout, 5)
    eq(charDB(b).ctrlSeenOurs, true)
    eq(charDB(b).ctrlOwn.name, OWN)
    eq(b.world.cvars[HINTS], "0")
    return b
end

-- What a quiet login with ours active must show: nothing put back, nothing written, no switch.
local function quiet(c, PE, what)
    eq(c.world.layouts.activeLayout, 5, what .. ": ours is not the active layout")
    eq(c.world.cvars[HINTS], "0", what .. ": the hint box")
    eq(calls(c, "C_CVar.SetCVar"), 0, what .. ": a game setting was written (the screen was put back and placed again)")
    eq(logged(c, "^the game's hint box setting put back"), 0, what .. ": the screen was put back")
    eq(calls(c, "C_EditMode.SaveLayouts"), 0, what .. ": the layout list was saved")
    eq(calls(c, "C_EditMode.SetActiveLayout"), 0, what .. ": the active layout was set")
    eq(calls(c, "C_EditMode.OnLayoutAdded"), 0, what .. ": a layout was added")
    eq(logged(c, "switching back"), 0, what .. ": switched back")
    eq(charDB(c).ctrlSeenOurs, true, what .. ": the mark")
    eq(charDB(c).ctrlBackRuns, nil, what .. ": the switch-back count")
    eq(#PE.reloadReasons, 0, what .. ": a reload was asked for")
    eq(#PE.errors, 0, what .. ": errors logged")
    check(logged(c, "^bars placed") >= 1, what .. ": the bars were not placed")
    c:assertClean()
end

test("login: ours active at a normal second login, nothing is put back, written or switched", function()
    local b = onTwice()
    local c, PE = relogin(b)
    quiet(c, PE, "third login")
    c:advance(5) -- the self-checks and any late event
    eq(calls(c, "C_CVar.SetCVar"), 0, "a game setting was written later")
    eq(calls(c, "C_EditMode.SetActiveLayout"), 0, "the active layout was set later")
    eq(charDB(c).ctrlSeenOurs, true)
end)

test("login: the first login after the switch-on finds ours by its recorded name at once", function()
    local a = client()
    eq(charDB(a).ctrlOwn.name, OWN)
    local c, PE = relogin(a)
    quiet(c, PE, "second login")
end)

test("login: Edit Mode's layouts known late, ours active: nothing put back meanwhile or after", function()
    local b = onTwice()
    local c, PE = relogin(b, function(c2) c2.world.editModeReady = false end)
    eq(charDB(c).ctrlSeenOurs, true, "the mark changed while the login check waited")
    eq(logged(c, "switching back"), 0)
    c.world.editModeReady = true
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.1)
    quiet(c, PE, "after Edit Mode's layouts")
end)

test("login: the game came up on its Gamepad preset, ours is switched back once (the early read changes nothing)", function()
    local b = onTwice()
    local c, PE = relogin(b, function(c2) c2.world.layouts.activeLayout = 3 end)
    eq(c.world.layouts.activeLayout, 5)
    eq(calls(c, "C_EditMode.SetActiveLayout"), 1)
    eq(logged(c, "switching back"), 1)
    eq(charDB(c).ctrlSeenOurs, true)
    eq(#PE.reloadReasons, 1)
    eq(#PE.errors, 0)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The focus frame's spot (ControllerLayout.lua Plan.MORE): at the preset's 386, 316 it stood over
-- the game's quest list; since the 0.26.0 hardening it is written at 240, 416. A layout written
-- with the old spot (its record says more = 1) gets the frame written once more at the next login:
-- out of a fight, with Edit Mode closed, one reload asked for. A move saved in Arrange keeps the
-- frame where the player put it.
---------------------------------------------------------------------------

local UNIT_FRAME, FOCUS = 3, 3 -- the stand-in's UnitFrame system and the focus frame's index
local RELOAD = "Reload to finish the layout change."
local UPDATED = "The Screen layout was updated. Open the settings and tap Reload now to finish."

local function focusEntry(c)
    for _, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == OWN then
            for _, e in ipairs(l.systems) do
                if e.system == UNIT_FRAME and e.systemIndex == FOCUS then return e end
            end
        end
    end
    return nil
end

local function spot(c)
    local e = focusEntry(c)
    check(e ~= nil, "no focus frame in our layout")
    return { e.anchorInfo.offsetX, e.anchorInfo.offsetY }
end

local function reloadReason(PE)
    for _, r in ipairs(PE.reloadReasons) do
        if r.key == "ctrlLayout" then return r.reason end
    end
    return nil
end

local function chatCount(c, text)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do if line == text then n = n + 1 end end
    return n
end

-- A character whose layout was written by 0.25.0: the focus frame at the preset's spot and the
-- record's more = 1. offset: an Arrange move saved for the frame (Arrange it yourself On).
local function oldSpot(offset)
    local b = onTwice()
    eq(spot(b), { 240, 416 }, "a new layout has the new spot")
    local e = focusEntry(b)
    e.anchorInfo.offsetX, e.anchorInfo.offsetY = 386 + (offset and offset.x or 0), 316 + (offset and offset.y or 0)
    local rec = charDB(b).ctrlOwn
    eq(rec.b22Wrote.more, 2)
    rec.b22Wrote.more = 1
    if offset then
        -- As 0.25.0 left it: the move saved and written into the layout (opts.offsetsWritten).
        rec.offsets = { ["focus frame"] = { x = offset.x, y = offset.y } }
        rec.offsetsWritten = rec.offsetsWritten or {}
        rec.offsetsWritten["focus frame"] = { x = offset.x, y = offset.y }
        rawget(b.env, "PocketEssentialsDB").options.ctrlLayout.arrange = 1
        -- 0.30.6: before it `arrange` was the account's only; this character takes it at the next login.
        rawget(b.env, "PocketEssentialsDB").options.ctrlLayout.arrangeWas = nil
        charDB(b).ctrlArrangeOn = nil
    end
    return b
end

test("focus spot: a layout written with the old spot gets the new one once, with one reload", function()
    local b = oldSpot()
    local c, PE = relogin(b)
    eq(spot(c), { 240, 416 })
    eq(charDB(c).ctrlOwn.b22Wrote.more, 2)
    eq(reloadReason(PE), RELOAD)
    eq(#PE.reloadReasons, 1, "more than one reload asked for")
    eq(chatCount(c, UPDATED), 1)
    eq(calls(c, "C_EditMode.SetActiveLayout"), 0, "the active layout was set")
    eq(calls(c, "C_EditMode.SaveLayouts"), 1)
    eq(#PE.errors, 0)
    c:assertClean()
    -- The next login: in step, nothing written.
    local c2, PE2 = relogin(c)
    eq(spot(c2), { 240, 416 })
    eq(calls(c2, "C_EditMode.SaveLayouts"), 0)
    eq(#PE2.reloadReasons, 0)
    c2:assertClean()
end)

test("focus spot: a frame moved in Arrange stays where the player put it", function()
    local b = oldSpot({ x = 10, y = -6 })
    local c, PE = relogin(b)
    eq(spot(c), { 396, 310 }, "the frame moved on screen")
    eq(charDB(c).ctrlOwn.offsets["focus frame"], { x = 156, y = -106 })
    eq(charDB(c).ctrlOwn.b22Wrote.more, 2)
    eq(#PE.reloadReasons, 1)
    c:assertClean()
    -- Counted once: the next login leaves the move as it is.
    local c2 = relogin(c)
    eq(spot(c2), { 396, 310 })
    eq(charDB(c2).ctrlOwn.offsets["focus frame"], { x = 156, y = -106 })
    eq(calls(c2, "C_EditMode.SaveLayouts"), 0)
    c2:assertClean()
end)

test("focus spot: in a fight or with Edit Mode open the write waits, then runs once", function()
    local b = oldSpot()
    local c, PE = relogin(b, function(c2) c2.world.inCombat = true end)
    eq(spot(c), { 386, 316 }, "written in a fight")
    eq(calls(c, "C_EditMode.SaveLayouts"), 0)
    c:leaveCombat()
    c:advance(0.1)
    eq(spot(c), { 240, 416 })
    eq(#PE.reloadReasons, 1)
    c:assertClean()
    local b2 = oldSpot()
    local c2, PE2 = relogin(b2, function(c3) c3.world.editMode = true end)
    eq(spot(c2), { 386, 316 }, "written with Edit Mode open")
    eq(calls(c2, "C_EditMode.SaveLayouts"), 0)
    c2.world.editMode = false
    c2:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c2:advance(0.1)
    eq(spot(c2), { 240, 416 })
    eq(calls(c2, "C_EditMode.SaveLayouts"), 1)
    eq(#PE2.reloadReasons, 1)
    c2:assertClean()
end)

test("focus spot: the new spot, the preset's kept for judging a move made in Edit Mode, and the version", function()
    local c, PE = client()
    local Plan = PE.LayoutPlan
    local m = Plan.MORE["focus frame"]
    eq({ m.x, m.y, m.preset.x, m.preset.y, Plan.MORE.version }, { 240, 416, 386, 316, 2 })
    eq(m.rect, { 240, 416, 414, 491 })
end)

-- Our layout's entry of the stand-in's system `system` (and index), or nil.
local function entryOf(c, system, index)
    for _, l in ipairs(c.world.layouts.layouts) do
        if l.layoutName == OWN then
            for _, e in ipairs(l.systems) do
                if e.system == system and (index == nil or e.systemIndex == index) then return e end
            end
        end
    end
    return nil
end
local CAST_BAR = 1 -- the stand-in's CastBar system

test("focus spot: the new spot leaves a cast bar moved in Edit Mode where the player put it", function()
    local b = oldSpot()
    entryOf(b, CAST_BAR).anchorInfo.offsetY = 77 -- moved in Edit Mode
    local c, PE = relogin(b)
    eq(entryOf(c, CAST_BAR).anchorInfo.offsetY, 77, "the cast bar was written over")
    eq(spot(c), { 240, 416 })
    eq(#PE.reloadReasons, 1)
    c:assertClean()
end)

test("focus spot: a focus frame moved in Edit Mode is left alone, with no write and no reload", function()
    local b = oldSpot()
    local e = focusEntry(b)
    e.anchorInfo.offsetX, e.anchorInfo.offsetY = 500, 200
    local c, PE = relogin(b)
    eq(spot(c), { 500, 200 }, "the player's move was written over")
    eq(charDB(c).ctrlOwn.b22MoreAlone, { ["focus frame"] = true })
    eq(charDB(c).ctrlOwn.b22Wrote.more, 2)
    eq(calls(c, "C_EditMode.SaveLayouts"), 0)
    eq(#PE.reloadReasons, 0)
    eq(logged(c, "^arrange: focus frame left alone: the player moved it in Edit Mode"), 1)
    c:assertClean()
    local c2 = relogin(c)
    eq(spot(c2), { 500, 200 })
    eq(calls(c2, "C_EditMode.SaveLayouts"), 0)
    c2:assertClean()
end)

test("focus spot: a layout rebuilt from an older template keeps an Arrange move of the frame in place", function()
    local b = oldSpot({ x = 10, y = -6 })
    charDB(b).ctrlOwn.template = 4
    local c, PE = relogin(b)
    eq(charDB(c).ctrlOwn.template, PE.LayoutPlan.TEMPLATE, "not rebuilt")
    eq(spot(c), { 396, 310 }, "the frame moved on screen")
    eq(charDB(c).ctrlOwn.offsets["focus frame"], { x = 156, y = -106 })
    eq(charDB(c).ctrlOwn.focusCarried, 2)
    eq(charDB(c).ctrlOwn.b22Wrote.more, 2)
    c:assertClean()
end)

test("focus spot: an Arrange move made after the carry is never counted twice", function()
    local b = oldSpot({ x = 10, y = -6 })
    local c = relogin(b)
    eq(charDB(c).ctrlOwn.focusCarried, 2)
    -- As if the write was lost to a reload: the record still says 1, and the player has moved the
    -- frame in Arrange since, counted from the new spot.
    local rec = charDB(c).ctrlOwn
    rec.b22Wrote.more = 1
    rec.offsets["focus frame"] = { x = 20, y = -100 }
    local c2, PE2 = relogin(c)
    eq(charDB(c2).ctrlOwn.offsets["focus frame"], { x = 20, y = -100 }, "counted twice")
    eq(spot(c2), { 260, 316 })
    eq(charDB(c2).ctrlOwn.b22Wrote.more, 2)
    eq(#PE2.reloadReasons, 1)
    c2:assertClean()
end)

test("start over: the button reads Start over again once the 20 seconds are up, without another tap", function()
    local c, PE = client()
    local mod = PE:GetModule("ctrlLayout")
    local row
    for _, o in ipairs(mod.options) do if o.label == "Rebuild the layout" then row = o end end
    check(row ~= nil and type(row.button) == "function", "no Start over row")
    local draws = 0
    local refresh = PE.RefreshSettings
    PE.RefreshSettings = function(...) draws = draws + 1 return refresh(...) end
    PE:Safe("ctrlLayout", row.action, mod)
    eq(row.button(mod), "Tap again")
    local before = draws
    c:advance(21)
    eq(row.button(mod), "Start over")
    check(draws > before, "the settings were not drawn again when the time ran out")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
