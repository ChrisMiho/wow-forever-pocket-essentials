-- Rules for "Menu background" (MenuBackground.lua).
-- Sources: docs/superpowers/specs/2026-11-17-0.4.0-handheld-batch.md, section
-- "2. Menu background" (rules 1-10 and the debug-log lines); MenuBackground.lua's
-- header. Each test names its source in a comment. Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local FILE = "MenuBackground.lua"
local FILL = { 0.05, 0.05, 0.05, 0.95 }
local EDGE = { 0.52, 0.52, 0.57, 1 }

-- A client with the debug log on before the feature is switched on, so the
-- switch-on lines are kept. opts.off leaves the feature off.
local function start(opts)
    opts = opts or {}
    local c, PE = T.new({ setup = opts.setup })
    PE:SetDebug(true)
    if not opts.off then PE:SetModuleEnabled("menuBg", true) end
    c:advance(0.1)
    return c, PE
end

-- The stored debug lines for this feature that contain `text` (plain match).
local function debugLines(c, text)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find(" menuBg: ", 1, true) and line:find(text, 1, true) then out[#out + 1] = line end
    end
    return out
end

local function sameColour(a, b)
    if type(a) ~= "table" then return false end
    for i = 1, 4 do
        if math.abs((a[i] or -1) - b[i]) > 1e-9 then return false end
    end
    return true
end

local function textureWith(c, rec, colour)
    for _, r in ipairs(rec.regions) do
        local st = c._state(r)
        if st.type == "Texture" and sameColour(st.color, colour) then return st end
    end
    return nil
end

-- Every frame the feature's file ever made.
local function made(c)
    local out = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == FILE then out[#out + 1] = rec end
    end
    return out
end

-- The feature's frames that are on screen and carry the dark fill.
local function panels(c)
    local out = {}
    for _, rec in ipairs(made(c)) do
        if rec.frame:IsVisible() and textureWith(c, rec, FILL) then out[#out + 1] = rec end
    end
    return out
end

-- The panel pinned to `menu`, or nil.
local function panelOn(c, menu)
    for _, rec in ipairs(panels(c)) do
        if select(2, rec.frame:GetPoint(1)) == menu then return rec end
    end
    return nil
end

local function errorsOf(PE, key)
    local out = {}
    for _, e in ipairs(PE.errors) do
        if e.module == key then out[#out + 1] = e end
    end
    return out
end

-- Calls the addon made on the game's menu frame (the stand-in logs every
-- Set*, Clear*, Hook*, Show and Hide on it under "Menu:").
local function menuWrites(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if call.name:sub(1, 5) == "Menu:" then out[#out + 1] = call.name end
    end
    return out
end

---------------------------------------------------------------------------
-- Off
---------------------------------------------------------------------------

-- Spec "With the switch off: nothing is added and nothing runs"; CLAUDE.md "Features default off".
test("menu background: off by default, a menu gets no panel and nothing is registered", function()
    local c, PE = start({ off = true })
    check(PE:GetModule("menuBg") ~= nil, "the feature did not register")
    check(not PE:IsModuleEnabled("menuBg"), "the feature is on at first install")
    local menu = c:openMenu()
    c:advance(1)
    eq(#c:callsTo("EventRegistry.RegisterCallback"), 0)
    eq(#panels(c), 0)
    eq(#made(c), 0, "a frame was made with the feature off")
    c:closeMenu(menu)
    c:openQuestMenu()
    c:advance(1)
    eq(#panels(c), 0)
    eq(#debugLines(c, ""), 0)
    c:assertClean()
end)

-- Spec "What the player sees": name and text under it (the shorter line from spec 2026-11-20-0.9.0-ui-redesign).
test("menu background: the switch has the spec's name and text", function()
    local _, PE = start({ off = true })
    local mod = PE:GetModule("menuBg")
    eq(mod.label, "Menu background")
    eq(mod.desc, "A dark panel behind pop-up menus, so they are easy to read.")
end)

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------

-- Spec rules 1, 2 and 4.
test("menu background: an opened menu gets one dark panel pinned to it", function()
    local c = start()
    eq(#c:callsTo("EventRegistry.RegisterCallback"), 3)
    local menu = c:openMenu({ w = 200, h = 120, x = 300, y = -200 })
    local list = panels(c)
    eq(#list, 1)
    local p = list[1]
    eq(p.frame:GetLeft(), menu:GetLeft() - 6)
    eq(p.frame:GetRight(), menu:GetRight() + 6)
    eq(p.frame:GetTop(), menu:GetTop() + 3)
    eq(p.frame:GetBottom(), menu:GetBottom() - 3)
    check(textureWith(c, p, FILL), "no fill texture of 0.05, 0.05, 0.05, 0.95")
    check(textureWith(c, p, EDGE), "no edge texture of 0.52, 0.52, 0.57")
    eq(p.mouse, false, "the panel takes taps")
    eq(p.parent, nil, "the panel has a parent")
    eq(p.name, nil, "the panel has a global name")
    eq(#debugLines(c, "panel shown (announcement), menu 200 x 120, layer FULLSCREEN_DIALOG level 503, panels in use 1"), 1)
    c:assertClean()
end)

-- Spec rule 3.
test("menu background: the panel sits one level under the menu in the menu's layer", function()
    local c = start()
    local menu = c:openMenu({ strata = "FULLSCREEN_DIALOG", level = 503 })
    local p = panelOn(c, menu)
    check(p, "no panel on the menu")
    eq(p.strata, "FULLSCREEN_DIALOG")
    eq(p.level, 502)
    c:closeMenu(menu)

    local low = c:openMenu({ strata = "TOOLTIP", level = 0 })
    local p2 = panelOn(c, low)
    check(p2, "no panel on the second menu")
    eq(p2.strata, "TOOLTIP")
    eq(p2.level, 0)
    c:assertClean()
end)

-- Spec rule 2: "always the menu's size even if the menu changes size while open".
test("menu background: the panel follows the menu when it changes size", function()
    local c = start()
    local menu = c:openMenu({ w = 200, h = 120 })
    local p = panelOn(c, menu)
    eq(p.frame:GetWidth(), 212)
    eq(p.frame:GetHeight(), 126)
    menu:SetSize(300, 200)
    eq(p.frame:GetWidth(), 312)
    eq(p.frame:GetHeight(), 206)
    c:assertClean()
end)

-- Spec "When the menu closes, the panel goes away with it"; debug lines (hidden) / (closed).
test("menu background: closing the menu hides the panel", function()
    local c = start()
    local menu = c:openMenu()
    eq(#panels(c), 1)
    c:closeMenu(menu)
    eq(#panels(c), 0)
    eq(#debugLines(c, "panel hidden (closed)"), 1)

    local m2 = c:openMenu()
    eq(#panels(c), 1)
    c:closeMenu(m2, { noClose = true })       -- only the hide announcement
    eq(#panels(c), 0)
    eq(#debugLines(c, "panel hidden (hidden)"), 1)

    local m3 = c:openMenu()
    eq(#panels(c), 1)
    c:closeMenu(m3, { noHide = true })        -- only the close announcement
    eq(#panels(c), 0)
    eq(#debugLines(c, "panel hidden (closed)"), 2)
    c:assertClean()
end)

-- Spec "A side menu that opens from a menu entry gets its own panel".
test("menu background: a side menu gets its own panel, and closing it leaves the first", function()
    local c = start()
    local root = c:openMenu({ x = 100, y = -100 })
    local side = c:openMenu({ x = 320, y = -120, level = 504, root = false })
    eq(#panels(c), 2)
    check(panelOn(c, root), "no panel on the first menu")
    check(panelOn(c, side), "no panel on the side menu")
    eq(panelOn(c, side).level, 503)
    c:closeMenu(side)
    eq(#panels(c), 1)
    check(panelOn(c, root), "the first menu lost its panel")
    c:assertClean()
end)

-- Spec rule 10.
test("menu background: panels are reused, never more than six", function()
    local c = start()
    for _ = 1, 10 do
        local menu = c:openMenu()
        eq(#panels(c), 1)
        c:closeMenu(menu)
        eq(#panels(c), 0)
    end
    eq(#made(c), 1, "a closed menu's panel was not reused")

    for i = 1, 7 do c:openMenu({ x = 20 * i, y = -20 * i, root = (i == 1) }) end
    eq(#panels(c), 6)
    eq(#made(c), 6)
    eq(#debugLines(c, "no room (6 panels in use)"), 1)
    c:assertClean()
end)

-- Plan 3.3 item 7 (Sweep); spec debug line "(menu gone)".
test("menu background: a menu that closed without telling is tidied at the next menu", function()
    local c = start()
    local m1 = c:openMenu({ x = 100, y = -100 })
    c:closeMenu(m1, { noClose = true, noHide = true })
    eq(#panels(c), 1, "nothing told the addon, so the panel is still there")
    local m2 = c:openMenu({ x = 400, y = -100 })
    eq(#panels(c), 1)
    check(panelOn(c, m2), "the panel is not on the new menu")
    eq(#debugLines(c, "panel hidden (menu gone)"), 1)
    c:assertClean()
end)

-- The menu frames are pooled: the same frame comes back at another level.
test("menu background: a menu frame shown again while it has a panel keeps one panel at the new level", function()
    local c = start()
    local menu = c:openMenu({ level = 503 })
    c._state(menu).level = 510
    c:triggerRegistry("MenuProxy.OnShow", menu)
    eq(#panels(c), 1)
    eq(panelOn(c, menu).level, 509)
    eq(#debugLines(c, "panel shown"), 1)
    c:assertClean()
end)

-- Spec rule 9.
test("menu background: switching off hides every panel and stops listening", function()
    local c, PE = start()
    c:openMenu({ x = 100, y = -100 })
    c:openMenu({ x = 320, y = -100, root = false })
    eq(#panels(c), 2)
    PE:SetModuleEnabled("menuBg", false)
    eq(#panels(c), 0)
    eq(#c:callsTo("EventRegistry.UnregisterCallback"), 3)
    eq(c:registryCount("MenuProxy.OnShow"), 0)
    eq(c:registryCount("MenuProxy.OnHide"), 0)
    eq(c:registryCount("MenuProxy.OnClose"), 0)
    eq(#debugLines(c, "panel hidden (switched off)"), 2)
    c:openMenu({ x = 500, y = -100 })
    c:openQuestMenu()
    c:advance(1)
    eq(#panels(c), 0)

    PE:SetModuleEnabled("menuBg", true)
    eq(c:registryCount("MenuProxy.OnShow"), 1)
    eq(c:registryCount("MenuProxy.OnHide"), 1)
    eq(c:registryCount("MenuProxy.OnClose"), 1)
    local menu = c:openMenu({ x = 100, y = -300 })
    eq(#panels(c), 1)
    check(panelOn(c, menu), "no panel after switching on again")
    c:assertClean()
end)

-- Spec rule 5 and "Things that must be avoided".
test("menu background: nothing is written to or hooked on the game's menu frame", function()
    local c = start()
    local menu = c:openMenu()
    local side = c:openMenu({ x = 400, y = -100, root = false })
    c:closeMenu(side)
    c:closeMenu(menu)
    c:openQuestMenu()
    c:advance(1)
    eq(menuWrites(c), {})
    for _, m in ipairs({ menu, side }) do
        local st = c._state(m)
        eq(st.parent, nil)
        eq(#st.children, 0)
        eq(#st.regions, 0)
        eq(next(st.scripts), nil)
        eq(next(st.hooks), nil)
        for k in pairs(m) do error("the addon wrote the field " .. tostring(k) .. " on the menu frame") end
    end
    c:assertClean()
end)

---------------------------------------------------------------------------
-- The fallback (the quest menu)
---------------------------------------------------------------------------

-- Spec debug line "panel shown (quest hook)"; plan 3.3 items 9 and 10.
test("menu background: without the game's announcement the quest menu still gets a panel", function()
    local c = start({ setup = function(c) c.world.questMenu = { silent = true } end })
    local menu = c:openQuestMenu()
    eq(#panels(c), 1)
    check(panelOn(c, menu), "the panel is not on the quest menu")
    eq(#debugLines(c, "panel shown (quest hook)"), 1)
    eq(#debugLines(c, "panel shown (announcement)"), 0)

    c:closeMenu(menu, { noClose = true, noHide = true })
    c:advance(1)
    eq(#panels(c), 0)
    eq(#debugLines(c, "panel hidden (menu gone)"), 1)
    local before = c.stats.addonTimers
    c:advance(5)
    eq(c.stats.addonTimers, before, "a timer of ours still runs with no panel on screen")
    c:assertClean()
end)

-- "Nothing ticks while its feature is off": the watch stops with the switch.
test("menu background: the fallback's watch stops when the feature is switched off", function()
    local c, PE = start({ setup = function(c) c.world.questMenu = { silent = true } end })
    c:openQuestMenu()
    c:advance(1)
    eq(#panels(c), 1)
    PE:SetModuleEnabled("menuBg", false)
    eq(#panels(c), 0)
    c:advance(1)                       -- the one timer already queued is let go
    local before = c.stats.addonTimers
    c:advance(5)
    eq(c.stats.addonTimers, before)
    c:openQuestMenu()
    c:advance(1)
    eq(#panels(c), 0, "the hook did something with the feature off")
    eq(#debugLines(c, "(quest hook)"), 1)
    c:assertClean()
end)

-- Spec debug line "quest menu opened, panel already there": first time only per switch-on.
test("menu background: with both ways working the quest menu gets exactly one panel", function()
    local c = start()
    for _ = 1, 3 do
        local menu = c:openQuestMenu()
        eq(#panels(c), 1)
        check(panelOn(c, menu), "the panel is not on the quest menu")
        c:closeMenu(menu)
        eq(#panels(c), 0)
    end
    eq(#debugLines(c, "panel shown (announcement)"), 3)
    eq(#debugLines(c, "panel shown (quest hook)"), 0)
    eq(#debugLines(c, "quest menu opened, panel already there"), 1)
    c:advance(0.1) -- the one look on the next frame, once per show
    local before = c.stats.addonTimers
    c:advance(5)
    eq(c.stats.addonTimers, before, "the main path started a repeating timer")
    c:assertClean()
end)

-- Spec debug line "quest hook ran but no open menu was found".
test("menu background: the quest hook says so when it finds no open menu", function()
    local c = start({ setup = function(c) c.world.questMenu = { silent = true, root = false } end })
    c:openQuestMenu()
    eq(#panels(c), 0)
    eq(#debugLines(c, "quest hook ran but no open menu was found"), 1)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- Missing pieces
---------------------------------------------------------------------------

-- Spec debug line "listening: ...".
test("menu background: the log lists which pieces the client has", function()
    local c = start()
    eq(#debugLines(c, "listening: shown yes, hidden yes, closed yes, quest hook yes, manager yes"), 1)
    eq(#debugLines(c, "cannot listen"), 0)

    local c2 = start({ setup = function(c) rawset(c.env, "EventRegistry", nil) end })
    eq(#debugLines(c2, "listening: shown no, hidden no, closed no, quest hook yes, manager yes"), 1)
    eq(#debugLines(c2, "cannot listen"), 0)
    local menu = c2:openQuestMenu()
    check(panelOn(c2, menu), "the quest menu got no panel through the hook")
    c2:assertClean()
end)

-- Spec rule 7.
test("menu background: a client without the menu announcements does nothing and says so once", function()
    local c, PE = start({ setup = function(c)
        rawset(c.env, "EventRegistry", nil)
        rawset(c.env, "QuestMapLogTitleButton_CreateContextMenu", nil)
    end })
    check(PE:IsModuleEnabled("menuBg"), "the feature did not switch on")
    eq(PE:GetModuleState("menuBg"), "on")
    eq(#PE.errors, 0)
    eq(#debugLines(c, "cannot listen for menus on this client; doing nothing"), 1)
    c:openMenu()
    c:advance(1)
    eq(#panels(c), 0)
    PE:SetModuleEnabled("menuBg", false)
    eq(#c:callsTo("EventRegistry.UnregisterCallback"), 0)
    c:assertClean()
end)

-- Spec debug line 'game background art "common-dropdown-bg": ...'.
test("menu background: the log says whether the game's own background art exists", function()
    local c = start()
    eq(#debugLines(c, 'game background art "common-dropdown-bg": missing'), 1)

    local c2 = start({ setup = function(c) c.world.menuArt = true end })
    eq(#debugLines(c2, 'game background art "common-dropdown-bg": present'), 1)

    local c3 = start({ setup = function(c) rawset(c.env, "C_Texture", nil) end })
    eq(#debugLines(c3, 'game background art "common-dropdown-bg": cannot tell'), 1)
    check(panelOn(c3, c3:openMenu()), "no panel without C_Texture")
    c3:assertClean()
end)

-- Spec debug line "menu skipped: forbidden".
test("menu background: a forbidden menu frame is left alone", function()
    local c = start()
    c:openMenu({ forbidden = true })
    eq(#panels(c), 0)
    eq(#made(c), 0)
    eq(#debugLines(c, "menu skipped: forbidden"), 1)
    eq(menuWrites(c), {})
    c:assertClean()
end)

-- Something that is not a frame at all (a later patch could change what the announcement carries).
test("menu background: an announcement that carries no frame is ignored", function()
    local c = start()
    c:triggerRegistry("MenuProxy.OnShow", nil)
    c:triggerRegistry("MenuProxy.OnShow", "text")
    c:triggerRegistry("MenuProxy.OnShow", {})
    c:triggerRegistry("MenuProxy.OnHide", nil)
    c:triggerRegistry("MenuProxy.OnClose", {}, 1)
    eq(#panels(c), 0)
    c:assertClean()
end)

-- CLAUDE.md "Event handlers and callbacks go through PE:Safe or PE:Wrap".
test("menu background: an error in our code never reaches the game", function()
    local c, PE = start()
    local bad = c:openMenu({ breakStrata = true })
    eq(#panels(c), 0)
    eq(#errorsOf(PE, "menuBg"), 1)
    eq(#c.errors, 0, "the error reached the game")
    c:closeMenu(bad)
    local menu = c:openMenu({ x = 400, y = -100 })
    eq(#panels(c), 1)
    check(panelOn(c, menu), "the next menu got no panel")
    eq(#errorsOf(PE, "menuBg"), 1)
    eq(#c.errors, 0)
end)

-- Spec rule 8.
test("menu background: works the same during a fight", function()
    local c, PE = start()
    c:enterCombat()
    local menu = c:openMenu()
    eq(#panels(c), 1)
    check(panelOn(c, menu), "no panel in a fight")
    eq(#c.blocked, 0)
    c:closeMenu(menu)
    eq(#panels(c), 0)
    local quest = c:openQuestMenu()
    check(panelOn(c, quest), "no panel on the quest menu in a fight")
    c:leaveCombat()
    c:advance(1)
    eq(#panels(c), 1, "something waited for the end of the fight")
    eq(#c.blocked, 0)
    c:assertClean()
end)

-- Spec "To keep the log short": 20 lines, then a count at switch-off.
test("menu background: after twenty panel lines only a count is kept", function()
    local c, PE = start()
    for _ = 1, 25 do c:closeMenu(c:openMenu()) end
    eq(#debugLines(c, "panel shown"), 20)
    PE:SetModuleEnabled("menuBg", false)
    eq(#debugLines(c, "25 menus got a panel since switch-on"), 1)

    PE:SetModuleEnabled("menuBg", true)
    c:closeMenu(c:openMenu())
    eq(#debugLines(c, "panel shown"), 21)
    PE:SetModuleEnabled("menuBg", false)
    eq(#debugLines(c, "menus got a panel since switch-on"), 1)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.28.0 (spec 2026-12-15-0.28.0-qol section 9): the panel follows the items
---------------------------------------------------------------------------

-- A menu whose three item buttons are drawn outside its own corners (the Gamepad UI's quest
-- menu: 132 x 123 frame, items lower and to the left). Announced after the items exist.
local function itemsOutside(c)
    local menu = c:openMenu({ w = 132, h = 123, x = 500, y = -400, silent = true })
    c:menuItem(menu, { x = 430, y = 300, w = 170, h = 20 })
    c:menuItem(menu, { x = 430, y = 320, w = 150, h = 20 })
    c:menuItem(menu, { x = 440, y = 340, w = 160, h = 20 })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    return menu
end

local function screenRect(p)
    return p.frame:GetLeft(), p.frame:GetBottom(), p.frame:GetRight(), p.frame:GetTop()
end

test("menu background: panel covers items outside the menu's corners", function()
    local c = start()
    local menu = itemsOutside(c)
    local p = panelOn(c, menu)
    check(p, "no panel on the menu")
    local l, b, r, t = screenRect(p)
    eq(l, 430 - 8)
    eq(b, 300 - 15)
    eq(r, 600 + 8)
    eq(t, 360 + 8)
    eq(#menuWrites(c), 0)
    c:assertClean()
end)

test("menu background: items inside a scroll target are read, the footer is left out", function()
    local c = start()
    local menu = c:openMenu({ w = 132, h = 123, x = 500, y = -400, silent = true })
    local box = c:menuItem(menu, { x = 0, y = 0, w = 10, h = 10 })
    local target = c:menuItem(box, { x = 0, y = 0, w = 10, h = 10 })
    rawset(box, "GetScrollTarget", function() return target end)
    c:menuItem(target, { x = 430, y = 300, w = 170, h = 60 })
    local footer = c:menuItem(menu, { x = 100, y = 900, w = 200, h = 30 })
    rawset(menu, "footer", { inputLegend = footer })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local l, b, r, t = screenRect(panelOn(c, menu))
    eq(l, 422)
    eq(b, 285)
    eq(r, 608)
    eq(t, 368)
    c:assertClean()
end)

test("menu background: a scaled menu gets a panel of the same scale that still covers the items", function()
    local c = start()
    local menu = c:openMenu({ w = 132, h = 123, x = 500, y = -400, silent = true })
    menu:SetScale(0.75)
    c:menuItem(menu, { x = 430, y = 300, w = 170, h = 60 })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local p = panelOn(c, menu)
    check(p, "no panel on the menu")
    eq(p.frame:GetEffectiveScale(), menu:GetEffectiveScale())
    local l, b, r, t = screenRect(p)
    local il, ib, iw, ih = c:menuItem(menu, { x = 430, y = 300, w = 170, h = 60 }):GetRect()
    check(math.abs(l - (il - 8)) < 1e-6 and math.abs(b - (ib - 15)) < 1e-6, "panel does not start at the items' corner")
    check(math.abs(r - (il + iw + 8)) < 1e-6 and math.abs(t - (ib + ih + 8)) < 1e-6, "panel does not reach the items' far corner")
    eq(#debugLines(c, "scale 0.75"), 1)
    c:assertClean()
end)

test("menu background: no readable children keeps the corners", function()
    local c = start()
    local menu = c:openMenu({ w = 132, h = 123, x = 500, y = -400, silent = true })
    c:menuItem(menu, { x = 430, y = 300, badRect = true })
    c:menuItem(menu, { x = 430, y = 300, noRect = true })
    c:menuItem(menu, { x = 430, y = 300, shown = false })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local p = panelOn(c, menu)
    check(p, "no panel on the menu")
    eq(p.frame:GetLeft(), menu:GetLeft() - 6)
    eq(p.frame:GetRight(), menu:GetRight() + 6)
    eq(p.frame:GetTop(), menu:GetTop() + 3)
    eq(p.frame:GetBottom(), menu:GetBottom() - 3)
    c:assertClean()
end)

test("menu background: the panel is measured again on the next frame, and nothing ticks after", function()
    local c = start()
    local menu = c:openMenu({ w = 132, h = 123, x = 500, y = -400, silent = true })
    local item = c:menuItem(menu, { x = 430, y = 300, w = 170, h = 60 })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local p = panelOn(c, menu)
    eq(p.frame:GetLeft(), 422)
    -- the game moves the items after the show
    item:SetPoint("BOTTOMLEFT", c.UIParent, "BOTTOMLEFT", 200, 250)
    eq(p.frame:GetLeft(), 422, "still the first measure")
    c:advance(0.05)
    eq(p.frame:GetLeft(), 192)
    eq(p.frame:GetBottom(), 235)
    eq(#c._timers, 0, "something is still waiting")
    c:assertClean()
end)

test("menu background: the log has the rects and the Gamepad UI state", function()
    local c = start()
    itemsOutside(c)
    eq(#debugLines(c, "panel at 422,285 186 x 83"), 1)
    eq(#debugLines(c, "items at 430,300 170 x 60 (3)"), 1)
    eq(#debugLines(c, "menu at 500,"), 1)
    eq(#debugLines(c, "gamepad UI no"), 1)
    c:assertClean()
end)

test("menu background: the same rule works with the Gamepad UI on", function()
    local c, PE = T.new({ gamepadUI = true })
    PE:SetDebug(true)
    PE:SetModuleEnabled("menuBg", true)
    c:advance(0.1)
    local menu = itemsOutside(c)
    local l, b, r, t = screenRect(panelOn(c, menu))
    eq(l, 422)
    eq(r, 608)
    eq(#debugLines(c, "gamepad UI yes"), 1)
    c:assertClean()
end)

---------------------------------------------------------------------------
-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42 section 2): measured from the items
---------------------------------------------------------------------------

-- Six items in a 139 x 163 menu, plus the focus glow the game hangs on the menu (a shown child
-- 18 wider on the left, 17 on the right, 13 over the top and 7 under the bottom).
local function glowMenu(c, o)
    o = o or {}
    local menu = c:openMenu({ w = o.w or 139, h = 163, x = 300, y = -200, silent = true })
    local ml, mb, mw, mh = menu:GetRect()
    local glow = c:menuItem(menu, { x = ml - 18, y = mb - 7, w = 139 + 35, h = 163 + 20 })
    rawset(menu, "FrameGlow", glow)
    for i = 1, 6 do c:menuItem(menu, { x = ml + 4, y = mb + 10 + (i - 1) * 22, w = 132, h = 20 }) end
    return menu, ml, mb
end

test("menu background: the focus glow and jump hints are ignored, the panel is items plus inset", function()
    local c = start()
    local menu, ml, mb = glowMenu(c)
    for _, name in ipairs({ "LeftJumpHint", "RightJumpHint", "FocusJumpHint", "ScrollBar" }) do
        rawset(menu, name, c:menuItem(menu, { x = ml - 40, y = mb - 30, w = 300, h = 300 }))
    end
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local l, b, r, t = screenRect(panelOn(c, menu))
    eq(l, ml + 4 - 8)
    eq(r, ml + 4 + 132 + 8)
    eq(b, mb + 10 - 15)
    eq(t, mb + 10 + 5 * 22 + 20 + 8)
    c:assertClean()
end)

test("menu background: a collapsed menu (width 0) gets items plus inset", function()
    local c = start()
    local menu, ml, mb = glowMenu(c, { w = 0 })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local p = panelOn(c, menu)
    check(p, "no panel on the menu")
    local l, b, r, t = screenRect(p)
    eq(l, ml + 4 - 8)
    eq(r, ml + 4 + 132 + 8)
    eq(b, mb + 10 - 15)
    eq(t, mb + 10 + 5 * 22 + 20 + 8)
    c:advance(0.05)
    eq(#debugLines(c, "collapsed 0 x 163"), 1)
    c:assertClean()
end)

test("menu background: a healthy menu gets items plus inset and says healthy", function()
    local c = start()
    local menu, ml, mb = glowMenu(c)
    c:triggerRegistry("MenuProxy.OnShow", menu)
    local l, b, r, t = screenRect(panelOn(c, menu))
    eq(l, ml - 4)
    eq(r, ml + 144)
    eq(b, mb - 5)
    eq(t, mb + 10 + 5 * 22 + 28)
    c:advance(0.05)
    eq(#debugLines(c, "healthy"), 1)
    eq(#debugLines(c, "collapsed"), 0)
    c:assertClean()
end)

test("menu background: the anchor and own-background lines are logged, a failing read is survived", function()
    local c = start()
    local menu = glowMenu(c)
    local shown = { IsShown = function() return true end }
    rawset(menu, "attachments", { shown })
    rawset(c.UIParent, "GetName", function() return "UIParent" end)
    c:triggerRegistry("MenuProxy.OnShow", menu)
    c:advance(0.05)
    eq(#debugLines(c, "anchors 1: TOPLEFT of UIParent 300,-200"), 1)
    eq(#debugLines(c, "first attachment yes, shown yes"), 1)
    c:assertClean()

    local c2 = start()
    local m2 = glowMenu(c2)
    rawset(m2, "GetPoint", function() error("GetPoint: broken for this test", 2) end)
    c2:triggerRegistry("MenuProxy.OnShow", m2)
    c2:advance(0.05)
    check(panelOn(c2, m2), "no panel when GetPoint raises")
    eq(#debugLines(c2, "first attachment unknown"), 1)
    eq(#debugLines(c2, "anchors 1: unread"), 1)
    c2:assertClean()
end)

test("menu background: items wider than the menu log collapsed, not healthy", function()
    local c = start()
    local menu = glowMenu(c, { w = 100 })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    c:advance(0.05)
    eq(#debugLines(c, "collapsed 100 x 163"), 1)
    eq(#debugLines(c, "healthy"), 0)
    c:assertClean()
end)

test("menu background: an unreadable menu size is logged", function()
    local c = start()
    local menu = glowMenu(c)
    rawset(menu, "GetRect", function() return nil end)
    c:triggerRegistry("MenuProxy.OnShow", menu)
    c:advance(0.05)
    eq(#debugLines(c, "menu size unread"), 1)
    c:assertClean()
end)

test("menu background: an anchor to a frame without a readable name leaves the name out", function()
    local c = start()
    local menu = glowMenu(c)
    local anon = c:menuItem(menu, { x = 0, y = 0 })
    rawset(anon, "GetName", function() return 5 end)
    rawset(menu, "GetPoint", function() return "TOPLEFT", anon, "TOPLEFT", 3, -4 end)
    c:triggerRegistry("MenuProxy.OnShow", menu)
    c:advance(0.05)
    eq(#debugLines(c, "anchors 1: TOPLEFT 3,-4"), 1)
    c:assertClean()
end)

test("menu background: no or zero sizes raise nothing", function()
    local c = start()
    local menu = c:openMenu({ w = 0, h = 0, silent = true })
    c:menuItem(menu, { x = 10, y = 10, w = 0, h = 0 })
    c:menuItem(menu, { x = 10, y = 10, noRect = true })
    c:triggerRegistry("MenuProxy.OnShow", menu)
    c:advance(0.05)
    check(panelOn(c, menu), "no panel on the menu")
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
