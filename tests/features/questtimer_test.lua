-- Rules for the quest list switch and our quest timer of 0.25.0 (QuestTimer.lua, row b25Quests).
-- Source: docs/superpowers/specs/2026-12-03-0.25.0-layout.md, item 5, and the plan's Task 7.
-- Fresh client and addon per test; PE.QuestTimer is started directly, as the Controller layout
-- starts it once its pieces are placed (ControllerLayout.lua, PlaceScreen). These prove the logic
-- against the stand-in client; whether the game keeps its quest list hidden only the device shows.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local function near(a, b, msg)
    check(type(a) == "number" and math.abs(a - b) < 1e-6, (msg or "number") .. ": expected " .. tostring(b) .. ", got " .. tostring(a))
end

local function saved(rows)
    local ctrl = {}
    for k, v in pairs(rows or {}) do ctrl[k] = v end
    return { options = { ctrlLayout = ctrl } }
end

local function setRow(PE, key, on)
    PE.db.options.ctrlLayout[key] = on and 1 or 0
    PE.Batch.Changed(key)
end

-- 0.30.8 (spec docs/superpowers/specs/2026-12-26-0.30.8-holiday-feedback.md, section 1): the
-- list as the game's Edit Mode makes it (EditModeSystemTemplates.lua:10-14): SetScaleBase and
-- SetPointBase are the frame's own SetScale and SetPoint, and SetScale and SetPoint are the game's
-- wrappers (SetScaleOverride, :117-145; SetPointOverride, :147-151, which calls into the Edit Mode
-- manager), which must never be ours: a call to either is counted and raises. Every call of the
-- list's SetAlpha, GetAlpha, GetScale, SetScaleBase, SetScale, IsInDefaultPosition, GetNumPoints,
-- GetPoint, SetPointBase and SetPoint is counted in c.listCalls.
-- The list stands where the game's layout puts it: c.savedAnchors are the layout's anchors (at
-- scale 1, as the game keeps them), set at offset / scale, as ApplySystemAnchor does (:373-379).
-- o.noScaleBase / o.noPointBase: a client without SetScaleBase / SetPointBase. o.scale: the list's
-- scale before the start. o.secretPoint: GetPoint answers hidden offsets.
local SAVED_ANCHORS = {
    { "TOPRIGHT", "TOPRIGHT", -40, -120 },
    { "BOTTOMRIGHT", "BOTTOMRIGHT", -40, 200 },
}

local function dress(c, o)
    local list = rawget(c.env, "ObjectiveTrackerFrame")
    local plainScale, plainPoint, plainClear, plainGetPoint = list.SetScale, list.SetPoint, list.ClearAllPoints, list.GetPoint
    local n = { SetAlpha = 0, GetAlpha = 0, GetScale = 0, SetScaleBase = 0, SetScale = 0, IsInDefaultPosition = 0,
        GetNumPoints = 0, GetPoint = 0, SetPointBase = 0, SetPoint = 0 }
    c.listCalls = n
    c.savedAnchors = SAVED_ANCHORS
    c._plainPoint, c._plainClear = plainPoint, plainClear
    if o.scale then plainScale(list, o.scale) end
    local scale = list:GetScale()
    plainClear(list)
    for _, a in ipairs(SAVED_ANCHORS) do
        plainPoint(list, a[1], rawget(c.env, "UIParent"), a[2], a[3] / scale, a[4] / scale)
    end
    for _, name in ipairs({ "SetAlpha", "GetAlpha", "GetScale", "IsInDefaultPosition", "GetNumPoints" }) do
        local fn = list[name]
        rawset(list, name, function(...) n[name] = n[name] + 1 return fn(...) end)
    end
    rawset(list, "GetPoint", function(self, i)
        n.GetPoint = n.GetPoint + 1
        local point, rel, relPoint, x, y = plainGetPoint(self, i)
        if o.secretPoint and x ~= nil then return point, rel, relPoint, c:secret(x), c:secret(y) end
        return point, rel, relPoint, x, y
    end)
    if o.noScaleBase then
        rawset(list, "SetScaleBase", nil)
    else
        rawset(list, "SetScaleBase", function(...) n.SetScaleBase = n.SetScaleBase + 1 return plainScale(...) end)
    end
    if o.noPointBase then
        rawset(list, "SetPointBase", nil)
    else
        rawset(list, "SetPointBase", function(...) n.SetPointBase = n.SetPointBase + 1 return plainPoint(...) end)
    end
    rawset(list, "SetScale", function()
        n.SetScale = n.SetScale + 1
        error("the list's SetScale is the game's Edit Mode wrapper: the addon must not call it", 2)
    end)
    rawset(list, "SetPoint", function()
        n.SetPoint = n.SetPoint + 1
        error("the list's SetPoint is the game's Edit Mode wrapper: the addon must not call it", 2)
    end)
end

-- The game lays its layout out again (EditModeManager UpdateSystems, after any layout write, an
-- Arrange move of the list or a specialization change): EditModeSystemMixin:ApplySystemAnchor
-- clears the list's anchors and sets each at its saved offset / GetScale()
-- (EditModeSystemTemplates.lua:367, 373-379), through the game's SetPoint, which ends in SetPointBase.
local function gameApply(c)
    local list = rawget(c.env, "ObjectiveTrackerFrame")
    local scale = c._state(list).scale
    c._plainClear(list)
    for _, a in ipairs(c.savedAnchors) do
        c._plainPoint(list, a[1], rawget(c.env, "UIParent"), a[2], a[3] / scale, a[4] / scale)
    end
end

-- A client with the row as `on` says (default On), the Debug log on, o.timers as the game's
-- running quest timers (seconds left). Returns c, PE, QT, the game's quest list.
local function new(o)
    o = o or {}
    local rows = { b25Quests = o.on == false and 0 or 1 }
    local c, PE = T.new({ saved = saved(rows), setup = function(c)
        c.world.questTimers = o.timers or {}
        dress(c, o)
        if o.setup then o.setup(c) end
    end })
    PE:SetDebug(true)
    check(type(PE.QuestTimer) == "table", "PE.QuestTimer is missing")
    return c, PE, PE.QuestTimer, rawget(c.env, "ObjectiveTrackerFrame")
end

local function started(o)
    local c, PE, QT, list = new(o)
    QT.Start()
    return c, PE, QT, list
end

local function st(c, region) return c._state(region) end

-- Every frame QuestTimer.lua made.
local function ourFrames(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "QuestTimer.lua" then out[#out + 1] = rec end
    end
    return out
end

local function eventsHeld(c)
    local n, names = 0, {}
    for _, rec in ipairs(ourFrames(c)) do
        for event in pairs(rec.events) do
            n = n + 1
            names[event] = true
        end
    end
    return n, names
end

-- The quest lines of the Debug log (after "quests: "), in order.
local function lines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match("^%S+ quests: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function noted(c, text)
    local n = 0
    for _, l in ipairs(lines(c)) do if l == text then n = n + 1 end end
    return n
end

-- How many lines of the Debug log, under any key, are exactly "<key>: <text>".
local function logged(c, key, text)
    local n = 0
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:match("^%S+ (.*)$") == key .. ": " .. text then n = n + 1 end
    end
    return n
end

local function hooksOnList(c, list)
    local n = 0
    for _, call in ipairs(c:callsTo("hooksecurefunc")) do
        local a = call.args or {}
        if a[1] == list and a[2] == "Show" then n = n + 1 end
    end
    return n
end

-- The tickers QuestTimer.lua holds that still run.
local function tickers(c)
    local n = 0
    for _, t in ipairs(c._tickers) do
        if t.addonFile == "QuestTimer.lua" and not t.cancelled then n = n + 1 end
    end
    return n
end

-- A region's rectangle from the screen's bottom left: { left, bottom, width, height }.
local function rectOf(c, region)
    local l, r, t, b = c._rect(region)
    return { l, b, r - l, t - b }
end

---------------------------------------------------------------------------
-- Off does nothing
---------------------------------------------------------------------------

test("quests: row Off, the list is untouched and nothing is made", function()
    local c, PE, QT, list = new({ on = false, timers = { 600 } })
    QT.Start()
    c:fire("QUEST_LOG_UPDATE")
    c:fire("PLAYER_ENTERING_WORLD")
    c:advance(3)
    eq(list:IsShown(), true, "the list shows")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide")
    eq(#c:callsTo("ObjectiveTrackerFrame:Show"), 0, "Show")
    eq(hooksOnList(c, list), 0, "a hook on the list")
    eq(#ourFrames(c), 0, "frames made")
    eq(eventsHeld(c), 0, "events held")
    eq(tickers(c), 0, "tickers")
    eq(#c:callsTo("C_QuestLog.GetQuestTimers"), 0, "the timers were asked")
    eq(#lines(c), 0, "a quests line")
    QT.Stop()
    eq(#c:callsTo("ObjectiveTrackerFrame:Show"), 0, "Show after the stop")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

test("quests: row On, the list hides out of a fight; a Show from the game hides it again", function()
    local c, PE, QT, list = started()
    eq(list:IsShown(), false, "the list after the start")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 1, "Hide calls")
    eq(hooksOnList(c, list), 1, "hooks on the list's Show")
    eq(noted(c, "list hidden"), 1, "the hide line")
    -- The game shows its list again (its Update, Blizzard_ObjectiveTrackerContainer.lua:117-127).
    c:trackerShow()
    eq(list:IsShown(), false, "the list after the game's Show")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 2, "Hide calls after the game's Show")
    -- Stopped and started again: the hook is made once.
    QT.Stop()
    QT.Start()
    eq(hooksOnList(c, list), 1, "hooks after a second start")
    eq(list:IsShown(), false)
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests: in a fight the hide waits for the fight's end", function()
    local c, PE, QT, list = new()
    c:enterCombat()
    QT.Start()
    eq(list:IsShown(), true, "the list in the fight")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide in the fight")
    c:leaveCombat()
    eq(list:IsShown(), false, "the list after the fight")
    -- A Show from the game in a fight: the list shows until the fight is over.
    c:enterCombat()
    c:trackerShow()
    eq(list:IsShown(), true, "the list after the game's Show in a fight")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 1, "Hide calls in the second fight")
    c:leaveCombat()
    eq(list:IsShown(), false, "the list after the second fight")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests: the list in the game's own spot is left alone", function()
    local c, PE, QT, list = started({ setup = function(c) c.world.trackerDefault = true end })
    eq(list:IsShown(), true, "the list")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide")
    eq(noted(c, "list not hidden: it is in the game's own spot (our layout is not placed)"), 1)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.30.8: the list see-through and shrunk (spec 2026-12-26-0.30.8-holiday-feedback.md, section 1)
---------------------------------------------------------------------------

local VEILED, UNVEILED = "list veiled (see-through, shrunk)", "list unveiled"

local function looks(c, list, alpha, scale, msg)
    near(st(c, list).alpha, alpha, (msg or "") .. " alpha")
    near(st(c, list).scale, scale, (msg or "") .. " scale")
end

test("quests veil: at the start, out of a fight, the list is see-through, shrunk and hidden", function()
    local c, PE, QT, list = started({ scale = 0.8 })
    looks(c, list, 0, 0.001, "after the start")
    eq(list:IsShown(), false, "the list")
    eq(QT.view.veiled, true, "view.veiled")
    eq(noted(c, VEILED), 1, "the veil line")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests veil: in a fight each Show from the game finds the list see-through and shrunk; hidden after the fight", function()
    local c, PE, QT, list = new()
    c:enterCombat()
    QT.Start()
    looks(c, list, 0, 0.001, "at the start in the fight")
    for i = 1, 5 do
        c:trackerShow()
        looks(c, list, 0, 0.001, "after Show " .. i)
        eq(list:IsShown(), true, "the list after Show " .. i .. " (hidden only after the fight)")
    end
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 0, "Hide in the fight")
    eq(noted(c, VEILED), 1, "the veil line (once per change)")
    c:leaveCombat()
    eq(logged(c, "core", "fight over, running: quests:hide"), 1, "the held hide runs once")
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), 1, "Hide after the fight")
    eq(list:IsShown(), false, "the list after the fight")
    looks(c, list, 0, 0.001, "after the fight")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests veil: row Off in a fight gives the list its own size and makes it solid at once", function()
    local c, PE, QT, list = started({ scale = 0.8 })
    looks(c, list, 0, 0.001, "after the start")
    c:enterCombat()
    setRow(PE, "b25Quests", false)
    looks(c, list, 1, 0.8, "in the fight, row Off")
    eq(QT.view.veiled, false, "view.veiled")
    eq(noted(c, UNVEILED), 1, "the unveil line")
    eq(list:IsShown(), false, "the list stays hidden until the fight is over")
    c:leaveCombat()
    eq(list:IsShown(), true, "the list after the fight")
    looks(c, list, 1, 0.8, "after the fight")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

test("quests veil: Stop gives the list its own size and makes it solid", function()
    local c, PE, QT, list = started({ scale = 0.8 })
    eq(QT.view.veiled, true, "view.veiled after the start")
    QT.Stop()
    looks(c, list, 1, 0.8, "after the stop")
    eq(QT.view.veiled, false, "view.veiled after the stop")
    eq(list:IsShown(), true, "the list after the stop")
    -- Started again: veiled again, and the list's own scale is put back again.
    QT.Start()
    looks(c, list, 0, 0.001, "after a second start")
    QT.Stop()
    looks(c, list, 1, 0.8, "after a second stop")
    eq(noted(c, VEILED), 2, "veil lines")
    eq(noted(c, UNVEILED), 2, "unveil lines")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    c:assertClean()
end)

test("quests veil: the list in the game's own spot is never made see-through or shrunk", function()
    local c, PE, QT, list = started({ setup = function(c) c.world.trackerDefault = true end })
    c:trackerShow()
    c:enterCombat()
    c:trackerShow()
    c:leaveCombat()
    eq(c.listCalls.SetAlpha, 0, "SetAlpha")
    eq(c.listCalls.SetScaleBase, 0, "SetScaleBase")
    eq(c.listCalls.SetScale, 0, "SetScale")
    looks(c, list, 1, 1, "the list")
    eq(QT.view.veiled, false, "view.veiled")
    c:assertClean()
end)

test("quests veil: the list picked in Edit Mode is left solid", function()
    local c, PE, QT, list = started({ setup = function(c)
        rawset(rawget(c.env, "ObjectiveTrackerFrame"), "isSelected", true)
    end })
    c:trackerShow()
    eq(c.listCalls.SetAlpha, 0, "SetAlpha")
    eq(c.listCalls.SetScaleBase, 0, "SetScaleBase")
    looks(c, list, 1, 1, "the list")
    eq(QT.view.veiled, false, "view.veiled")
    c:assertClean()
end)

test("quests veil: Edit Mode open, the list is solid in its own size; veiled again once it closes", function()
    local c, PE, QT, list = started({ scale = 0.8 })
    eq(c:registryCount("EditMode.Enter"), 1, "listening for Edit Mode to open")
    eq(c:registryCount("EditMode.Exit"), 1, "listening for Edit Mode to close")
    looks(c, list, 0, 0.001, "before Edit Mode")
    -- EditModeManagerFrameMixin:EnterEditMode sets editModeActive, then tells (EditModeManager.lua:99-106).
    c.world.editMode = true
    c:triggerRegistry("EditMode.Enter")
    looks(c, list, 1, 0.8, "Edit Mode open")
    eq(QT.view.veiled, false, "view.veiled with Edit Mode open")
    -- The game shows its list while Edit Mode is open (ObjectiveTrackerContainer.lua:117-127): still solid.
    c:trackerShow()
    looks(c, list, 1, 0.8, "a Show with Edit Mode open")
    -- ExitEditMode clears editModeActive, then tells (EditModeManager.lua:115-126).
    c.world.editMode = false
    c:triggerRegistry("EditMode.Exit")
    looks(c, list, 0, 0.001, "Edit Mode closed")
    eq(QT.view.veiled, true, "view.veiled after Edit Mode")
    -- Edit Mode open with no word from the game: the game's next Show finds it open, and the list
    -- is made solid then.
    c.world.editMode = true
    c:trackerShow()
    looks(c, list, 1, 0.8, "a Show with Edit Mode open, unheard")
    eq(QT.view.veiled, false, "view.veiled with Edit Mode open, unheard")
    c.world.editMode = false
    c:triggerRegistry("EditMode.Exit")
    looks(c, list, 0, 0.001, "Edit Mode closed again")
    QT.Stop()
    eq(c:registryCount("EditMode.Enter"), 0, "listening for Edit Mode after the stop")
    eq(c:registryCount("EditMode.Exit"), 0, "listening for Edit Mode after the stop")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    c:assertClean()
end)

test("quests veil: a size changed in Edit Mode is the one given back", function()
    local c, PE, QT, list = started({ scale = 0.8 })
    looks(c, list, 0, 0.001, "before Edit Mode")
    c.world.editMode = true
    c:triggerRegistry("EditMode.Enter")
    looks(c, list, 1, 0.8, "Edit Mode open")
    -- The player resizes the list; the game's wrapper ends in SetScaleBase (EditModeSystemTemplates.lua:117-120).
    list:SetScaleBase(1.2)
    c.world.editMode = false
    c:triggerRegistry("EditMode.Exit")
    looks(c, list, 0, 0.001, "Edit Mode closed")
    QT.Stop()
    looks(c, list, 1, 1.2, "after the stop")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    c:assertClean()
end)

test("quests veil: a client without SetScaleBase gets a see-through list, its scale untouched", function()
    local c, PE, QT, list = started({ noScaleBase = true, scale = 0.8 })
    looks(c, list, 0, 0.8, "after the start")
    eq(QT.view.veiled, true, "view.veiled")
    eq(noted(c, "the list could not be shrunk on this client: see-through only"), 1, "the once line")
    c:trackerShow()
    eq(noted(c, "the list could not be shrunk on this client: see-through only"), 1, "the once line after a Show")
    QT.Stop()
    looks(c, list, 1, 0.8, "after the stop")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    eq(#PE.errors, 0, "errors")
    c:assertClean()
end)

test("quests veil: row Off from the start, nothing is hooked or called on the list", function()
    local c, PE, QT, list = new({ on = false })
    QT.Start()
    c:trackerShow()
    c:enterCombat()
    c:trackerShow()
    c:leaveCombat()
    QT.Stop()
    eq(hooksOnList(c, list), 0, "a hook on the list")
    for name, n in pairs(c.listCalls) do eq(n, 0, "calls of the list's " .. name) end
    eq(c:registryCount("EditMode.Enter"), 0, "listening for Edit Mode to open")
    eq(c:registryCount("EditMode.Exit"), 0, "listening for Edit Mode to close")
    eq(QT.view.veiled, false, "view.veiled")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.30.8 final review: the list's anchors move with its scale, so a layout the game lays out
-- again while the list is shrunk (offset / GetScale(), EditModeSystemTemplates.lua:373-379) puts
-- it back in its own spot once it is solid again, in every order
---------------------------------------------------------------------------

-- Each of the list's anchors stands at its saved offset / scale (the scale the game would lay it
-- out at): 0.001 while veiled, the list's own scale while solid.
local function anchoredAt(c, list, scale, msg)
    local points = st(c, list).points
    eq(#points, #c.savedAnchors, (msg or "") .. " anchors")
    for i, a in ipairs(c.savedAnchors) do
        local p = points[i] or {}
        eq(p.point, a[1], (msg or "") .. " anchor " .. i)
        eq(p.relPoint, a[2], (msg or "") .. " anchor " .. i .. " relative point")
        near(p.x, a[3] / scale, (msg or "") .. " anchor " .. i .. " x")
        near(p.y, a[4] / scale, (msg or "") .. " anchor " .. i .. " y")
    end
end

local function neverTheWrappers(c)
    eq(c.listCalls.SetPoint, 0, "the game's SetPoint called")
    eq(c.listCalls.SetScale, 0, "the game's SetScale called")
    eq(#c.blocked, 0, "blocked calls")
    eq(#c.PE.errors, 0, "errors")
end

for _, own in ipairs({ 1, 0.8 }) do
    local label = " (own scale " .. own .. ")"

    test("quests anchors: veiled, the offsets move with the scale; unveiled, they are the list's own again" .. label, function()
        local c, PE, QT, list = new({ scale = own })
        c.PE = PE
        anchoredAt(c, list, own, "before the start")
        QT.Start()
        looks(c, list, 0, 0.001, "veiled")
        anchoredAt(c, list, 0.001, "veiled")
        -- Shows of the game's while veiled change nothing more.
        c:trackerShow()
        anchoredAt(c, list, 0.001, "veiled, after a Show")
        QT.Stop()
        looks(c, list, 1, own, "after the stop")
        anchoredAt(c, list, own, "after the stop")
        neverTheWrappers(c)
        c:assertClean()
    end)

    test("quests anchors: the game lays the layout out while the list is veiled; unveiled, it is in its own spot" .. label, function()
        local c, PE, QT, list = started({ scale = own })
        c.PE = PE
        gameApply(c)
        anchoredAt(c, list, 0.001, "veiled, after the game's layout")
        -- Row Off (no layout of the game's follows): solid in its own spot.
        setRow(PE, "b25Quests", false)
        looks(c, list, 1, own, "row Off")
        anchoredAt(c, list, own, "row Off")
        gameApply(c)
        anchoredAt(c, list, own, "row Off, after the game's layout")
        neverTheWrappers(c)
        c:assertClean()
    end)

    test("quests anchors: the game lays the layout out while the list is solid, then veil and unveil" .. label, function()
        local c, PE, QT, list = new({ scale = own })
        c.PE = PE
        gameApply(c)
        anchoredAt(c, list, own, "solid, after the game's layout")
        QT.Start()
        anchoredAt(c, list, 0.001, "veiled")
        -- Edit Mode opens: solid; the game lays out again; Edit Mode closes: veiled again.
        c.world.editMode = true
        c:triggerRegistry("EditMode.Enter")
        anchoredAt(c, list, own, "Edit Mode open")
        gameApply(c)
        anchoredAt(c, list, own, "Edit Mode open, after the game's layout")
        c.world.editMode = false
        c:triggerRegistry("EditMode.Exit")
        anchoredAt(c, list, 0.001, "Edit Mode closed")
        gameApply(c)
        QT.Stop()
        anchoredAt(c, list, own, "after the stop")
        neverTheWrappers(c)
        c:assertClean()
    end)
end

local ANCHORS_MISSING = "the list's anchors cannot be moved with its size on this client: left as they are"
local ANCHORS_HIDDEN = "an anchor of the list could not be read: the anchors are left as they are"

test("quests anchors: a client without SetPointBase still shrinks the list, its anchors untouched", function()
    local c, PE, QT, list = new({ noPointBase = true, scale = 0.8 })
    c.PE = PE
    QT.Start()
    looks(c, list, 0, 0.001, "veiled")
    anchoredAt(c, list, 0.8, "veiled")
    QT.Stop()
    looks(c, list, 1, 0.8, "after the stop")
    anchoredAt(c, list, 0.8, "after the stop")
    QT.Start()
    QT.Stop()
    eq(noted(c, ANCHORS_MISSING), 1, "the once line")
    neverTheWrappers(c)
    c:assertClean()
end)

test("quests anchors: hidden offsets from GetPoint leave the anchors as they are", function()
    local c, PE, QT, list = new({ secretPoint = true })
    c.PE = PE
    QT.Start()
    looks(c, list, 0, 0.001, "veiled")
    anchoredAt(c, list, 1, "veiled")
    eq(c.listCalls.SetPointBase, 0, "SetPointBase")
    QT.Stop()
    looks(c, list, 1, 1, "after the stop")
    anchoredAt(c, list, 1, "after the stop")
    eq(noted(c, ANCHORS_HIDDEN), 1, "the once line")
    neverTheWrappers(c)
    c:assertClean()
end)

test("quests anchors: a list that could not be shrunk keeps its anchors", function()
    local c, PE, QT, list = new({ noScaleBase = true })
    c.PE = PE
    QT.Start()
    looks(c, list, 0, 1, "see-through only")
    QT.Stop()
    anchoredAt(c, list, 1, "after the stop")
    eq(c.listCalls.SetPointBase, 0, "SetPointBase")
    eq(c.listCalls.GetPoint, 0, "GetPoint")
    neverTheWrappers(c)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The timer
---------------------------------------------------------------------------

test("quests: a timed quest shows the timer at the list's old top, counting down, and it goes when the quest does", function()
    local c, PE, QT, list = started()
    local B = PE.LayoutPlan.B25
    eq(QT.view.frame ~= nil and st(c, QT.view.frame).shown, false, "no timer before a timed quest")
    c.world.questTimers = { 754 }
    c:fire("QUEST_LOG_UPDATE")
    local f, text = QT.view.frame, QT.view.text
    check(f ~= nil, "the timer was not made")
    eq(f:IsShown(), true, "the timer")
    eq(text:GetText(), "Quest timer 12:34")
    eq(st(c, text).font[2], B.text.bar, "text size")
    eq(B.text.bar, 16)
    eq(noted(c, "list hidden, quest timer shown (1 running)"), 1, "the timer line")
    -- At the quest list's old top right: TOPRIGHT -5, -5 (ControllerLayout.lua, TRACKER).
    local r = rectOf(c, f)
    local uiW = select(2, c._rect(rawget(c.env, "UIParent"))) -- UIParent's right edge
    near(r[1] + r[3], uiW - 5, "right edge")
    near(r[2] + r[4], 768 - 5, "top edge")
    near(r[3], B.questTimer.w, "width")
    near(r[4], B.questTimer.h, "height")
    -- Once a second, read again.
    c.world.questTimers = { 753 }
    c:advance(1)
    eq(text:GetText(), "Quest timer 12:33")
    c.world.questTimers = { 3725, 100 }
    c:advance(1)
    eq(text:GetText(), "Quest timer 1:02:05", "the first timer, from an hour h:mm:ss")
    eq(noted(c, "list hidden, quest timer shown (2 running)"), 1, "the line for two")
    c.world.questTimers = { 65 }
    c:advance(1)
    eq(text:GetText(), "Quest timer 01:05")
    -- The quest is done: the timer goes, and so does its ticker.
    c.world.questTimers = {}
    c:advance(1)
    eq(f:IsShown(), false, "the timer after the quest")
    eq(tickers(c), 0, "tickers after the quest")
    c:assertClean()
end)

test("quests: a hidden timer value shows no timer", function()
    local c, PE, QT, list = started({ setup = function(c) c.world.questTimersSecret = true end })
    c.world.questTimers = { 754 }
    c:fire("QUEST_LOG_UPDATE")
    eq(QT.view.frame ~= nil and QT.view.frame:IsShown(), false, "the timer")
    eq(tickers(c), 0, "tickers")
    eq(noted(c, "a quest timer's time is hidden: it is not shown"), 1, "the hidden line")
    c:assertClean()
end)

-- Review fix 1: the stand-in's hidden value is a table, which allows a comparison with nil that
-- the game refuses; so the file itself is read. A value from GetQuestTimers (the list, an entry,
-- its seconds) or the list's IsInDefaultPosition answer is compared, added or joined only after a
-- test that rules a hidden one out: on the same line before the operator ("PlainNumber(v) and
-- v > 0"), or on an earlier line of the same function that returns ("if IsSecret(v) then return").
-- An earlier "if PlainNumber(v) then" does not count: its elseif and else branches get the hidden one.
test("quests: QuestTimer.lua never compares or adds a value the game may hide", function()
    local f = assert(io.open(T.addonDir .. "/QuestTimer.lua", "rb"))
    local lines = {}
    for line in f:lines() do lines[#lines + 1] = " " .. (line:gsub("%-%-.*$", "")) .. " " end
    f:close()
    local WATCHED = { "seconds", "info", "list", "default" }
    local OPS = { "==", "~=", "<=", ">=", "<", ">", "%+", "%-", "%*", "/", "%.%." }
    local bad = {}
    for i, line in ipairs(lines) do
        for _, v in ipairs(WATCHED) do
            local hit = false
            for _, op in ipairs(OPS) do
                if line:find("[^%.%w_]" .. v .. "%s*" .. op) or line:find(op .. "%s*" .. v .. "[^%w_]") then hit = true end
            end
            if hit then
                local guard = "PlainNumber%(" .. v .. "%)"
                local secret = "IsSecret%(" .. v .. "%)"
                local tested = false
                for k = i, 1, -1 do
                    -- A test on the line itself counts only before the operator (as "PlainNumber(v) and v > 0").
                    local l = lines[k]
                    if k == i then
                        local at = l:find("[^%.%w_]" .. v .. "%s*[=~<>%+%-%*/%.]") or l:find("[=~<>%+%-%*/%.]%s*" .. v .. "[^%w_]")
                        l = l:sub(1, (at or #l + 1) - 1)
                    end
                    local test = l:find(guard) or l:find(secret)
                    if test and (k == i or l:find("[^%w_]return[^%w_]")) then tested = true break end
                    if k < i and lines[k]:find("[^%w_]function[^%w_]") then break end
                end
                if not tested then bad[#bad + 1] = "QuestTimer.lua:" .. i .. ": " .. v .. " in" .. line end
            end
        end
    end
    eq(bad, {}, "a value the game may hide is compared or used in a sum")
end)

test("quests: no ticker runs while no timed quest runs", function()
    local c, PE, QT, list = started()
    eq(tickers(c), 0, "tickers without a timed quest")
    local asked = #c:callsTo("C_QuestLog.GetQuestTimers")
    c:advance(5)
    eq(#c:callsTo("C_QuestLog.GetQuestTimers"), asked, "asked while nothing runs")
    c.world.questTimers = { 30 }
    c:fire("PLAYER_ENTERING_WORLD")
    eq(tickers(c), 1, "one ticker with a timed quest")
    c:fire("QUEST_LOG_UPDATE")
    eq(tickers(c), 1, "still one ticker")
    c.world.questTimers = {}
    c:advance(1)
    eq(tickers(c), 0, "tickers after the quest")
    asked = #c:callsTo("C_QuestLog.GetQuestTimers")
    c:advance(5)
    eq(#c:callsTo("C_QuestLog.GetQuestTimers"), asked, "asked after the quest")
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Off again
---------------------------------------------------------------------------

test("quests: row Off again shows the list", function()
    local c, PE, QT, list = started({ timers = { 300 } })
    eq(list:IsShown(), false)
    eq(QT.view.frame:IsShown(), true, "the timer")
    setRow(PE, "b25Quests", false)
    eq(list:IsShown(), true, "the list after the row went Off")
    eq(QT.view.frame:IsShown(), false, "the timer after the row went Off")
    eq(tickers(c), 0, "tickers")
    eq(eventsHeld(c), 0, "events held")
    eq(noted(c, "list shown again"), 1, "the show line")
    -- The game's Show now changes nothing of ours.
    local hides = #c:callsTo("ObjectiveTrackerFrame:Hide")
    c:trackerShow()
    eq(#c:callsTo("ObjectiveTrackerFrame:Hide"), hides, "Hide after the row went Off")
    -- On again: hidden again; the layout put back (Stop): shown again.
    setRow(PE, "b25Quests", true)
    eq(list:IsShown(), false, "the list with the row On again")
    QT.Stop()
    eq(list:IsShown(), true, "the list after the stop")
    -- Off in a fight: shown once the fight is over.
    QT.Start()
    eq(list:IsShown(), false)
    c:enterCombat()
    setRow(PE, "b25Quests", false)
    eq(list:IsShown(), false, "the list in the fight")
    c:leaveCombat()
    eq(list:IsShown(), true, "the list after the fight")
    eq(#c.blocked, 0, "blocked calls")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
