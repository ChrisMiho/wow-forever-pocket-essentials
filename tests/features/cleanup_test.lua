-- Rules for the 0.26.0 clean-up (docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md, Part A and
-- C5): the batch rows built in at every load, the defaults a new player gets, the Screen layout
-- tab's rows and More settings, the one "layout settings:" line of the debug log, the eight tabs
-- and the Help tab. This file runs with today's rules (it is not in OLD_ROWS_FILES, run.lua).
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local KEPT = { "b25Party", "b25Quests", "b22Timers", "b24StepAside" }
local BUILT_IN = {
    "b22Empty", "b22Arrows", "b22Dpad", "b22Strip", "b22Marks", "b22Menu", "b22More", "b22OwnLayout", "b22Panels", "b22Mount",
    "b23Options", "b23Wheels", "b23Rest",
    "b24Questie", "b24Combo", "b24Happy", "b24Aggro", "b24Elite", "b24PvP", "b24Marks", "b24Cast", "b24PetPower", "b24Totems",
    "b24States", "b24Debuffs", "b24BarsHigh",
    "b25Raid", "b25Timers", "b25Debuffs", "b25Map", "b25Text", "b25Marks", "b25ChatFight",
}

-- The rows of the Screen layout tab, in the spec's order (A3). Two of them are drawn only under
-- their own conditions (Part B, layoutlogin_test.lua): CONDITIONAL.
local MAIN = { "Slim bars", "Map look", "Map size", "Spell panel size", "Button style", "Teammate boxes", "Teammate health", "Hide the game's quest list",
    "Your debuffs", "Place the game's timers", "Arrange the screen", "Back to the built-in spots", "Use the Pocket layout", "Rebuild the layout",
    "More settings" }
local MORE = { "Debuffs drawn by the game", "Low-health colour", "Names on the bars", "Fade teammates out of range", "Tap a teammate to target", "Show what you can dispel", "Class colours", "Ammo and shard count",
    "Pet buffs", "Buff icon size", "Status icon size", "Ranged timer", "Main hand timer", "Off hand timer", "Big cooldowns", "Controls reminder",
    "Controls reminder in a raid", "Map buttons", "Pause without the Gamepad UI", "Remove the old shared layout" }
local CONDITIONAL = { ["Use the Pocket layout"] = true, ["Remove the old shared layout"] = true }

local function opts(PE) return PE.db.options.ctrlLayout end

local function row(PE, keyOrLabel)
    for _, o in ipairs(PE:GetModule("ctrlLayout").options) do
        if o.key == keyOrLabel or o.label == keyOrLabel then return o end
    end
end

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

-- Every text drawn and shown in the settings window, as a set, and its shown buttons by label.
local function drawn(c)
    local texts, buttons = {}, {}
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() then buttons[T.labelOf(w)] = buttons[T.labelOf(w)] or w end
        for _, r in ipairs(st.regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and rs.text and rs.text ~= "" and r:IsVisible() then texts[rs.text] = true end
        end
    end)
    return texts, buttons
end

-- A client with the Gamepad UI on and no saved Edit Mode layouts, the Gamepad preset active.
local function layoutClient(saved, on)
    return T.new({ gamepadUI = true, saved = saved, on = on, setup = function(c)
        c.world.layouts = { layouts = {}, activeLayout = 3 }
    end })
end

local function debugLines(c, word)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        if line:find(word, 1, true) then out[#out + 1] = line end
    end
    return out
end

---------------------------------------------------------------------------
-- A1: built in
---------------------------------------------------------------------------

-- 0.29.0 (docs/superpowers/specs/2026-12-16-0.29.0-after-test-42.md, section 7): the 33 built-in
-- switches have no code behind them. Their saved values (and the buff timer bars' side, which nothing
-- reads) are dropped at every load; the four kept settings stay as saved.

local function addonLines(name)
    local out = {}
    for line in io.lines(T.addonDir .. "/" .. name) do out[#out + 1] = line end
    return out
end

test("built in: no code of the addon names a forced-On switch outside the one-time saved-key drop", function()
    local found = {}
    local handle = assert(io.popen('ls "' .. T.addonDir .. '"/*.lua'))
    local files = {}
    for path in handle:lines() do files[#files + 1] = path:match("([^/]+)$") end
    handle:close()
    check(#files > 20, "the addon files were not listed")
    for _, name in ipairs(files) do
        local inDrop = false
        for n, line in ipairs(addonLines(name)) do
            if line:find("saved-key drop begins", 1, true) then inDrop = true end
            if not inDrop and not line:match("^%s*%-%-") then
                local code = line:gsub("%-%-.*$", "")
                for _, key in ipairs(BUILT_IN) do
                    if code:find("%f[%w_]" .. key .. "%f[^%w_]") then found[#found + 1] = name .. ":" .. n .. " " .. key end
                end
            end
            if line:find("saved-key drop ends", 1, true) then inDrop = false end
        end
    end
    eq(found, {})
end)

test("built in: a save with every batch key 0 comes up without the 33 dropped keys and the four kept ones unchanged", function()
    local saved = { options = { ctrlLayout = { slim = 0, b22BarsSide = 1 } } }
    for _, key in ipairs(BUILT_IN) do saved.options.ctrlLayout[key] = 0 end
    for _, key in ipairs(KEPT) do saved.options.ctrlLayout[key] = 0 end
    local c, PE = T.new({ saved = saved })
    for _, key in ipairs(BUILT_IN) do eq(opts(PE)[key], nil, key) end
    for _, key in ipairs(KEPT) do
        eq(opts(PE)[key], 0, key)
        eq(PE.Batch.On(key), false, key)
    end
    eq(opts(PE).slim, 0, "a saved Slim bars Off is kept")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("dead keys: the buff timer bars' side is nil after the load when it was saved", function()
    local _, PE = T.new({ saved = { options = { ctrlLayout = { b22BarsSide = 1 } } } })
    eq(opts(PE).b22BarsSide, nil)
    local _, PE2 = T.new({})
    eq(opts(PE2).b22BarsSide, nil, "a new player never gets it")
end)

test("dead keys: a key that code still reads is kept at load (the hint box's saved value, the old file's layout, the PE button's move)", function()
    local saved = { options = { ctrlLayout = { hintsWas = "1", prev = false, b22HubCleared = 1 } } }
    local _, PE = T.new({ saved = saved })
    eq(opts(PE).hintsWas, "1")
    eq(opts(PE).b22HubCleared, 1)
    eq(opts(PE).prev, false)
end)

test("built in: a kept row saved On or Off stays as saved", function()
    local _, PE = T.new({ saved = { options = { ctrlLayout = { b25Party = 0, b25Quests = 1, b22Timers = 0, b24StepAside = 0 } } } })
    eq({ opts(PE).b25Party, opts(PE).b25Quests, opts(PE).b22Timers, opts(PE).b24StepAside }, { 0, 1, 0, 0 })
end)

---------------------------------------------------------------------------
-- A2: what a new player gets
---------------------------------------------------------------------------

test("fresh install: no built-in key is saved and the kept settings start as the spec's table says", function()
    local c, PE = T.new({ firstRun = true })
    local o = opts(PE)
    for _, key in ipairs(BUILT_IN) do eq(o[key], nil, key) end
    eq({ o.b25Party, o.b25Quests, o.b22Timers, o.b24StepAside }, { 1, 0, 1, 0 })
    eq(o.debuffMode, 0, "Your debuffs: Auto")
    eq(o.raidHints, 0, "Controls reminder in a raid: Off")
    eq(o.mapSize, nil, "Map size: none saved, the look's own size")
    eq(o.slim, 1, "Slim bars On")
    eq(PE.LayoutPlan.DEFAULTS.slim, 1)
    eq(o.b22BarsSide, nil)
    -- The Map size row shows the look's own size: round 70, square 100.
    local size = row(PE, "mapSize")
    local mod = PE:GetModule("ctrlLayout")
    eq(size.number.default(mod), 70)
    o.mapLook = 1
    eq(size.number.default(mod), 100)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("fresh install: the layout switched on from the Gamepad preset comes up with the slim bars, without an error", function()
    local c, PE = layoutClient(nil, { "ctrlLayout" })
    eq(PE:GetModuleState("ctrlLayout"), "on")
    -- One write: this character's own layout ("A layout for each character" is built in), built
    -- in step with the settings, so nothing is written again.
    eq(#c:callsTo("C_EditMode.SaveLayouts"), 1)
    eq(#c.world.layouts.layouts, 1)
    eq(debugLines(c, "in step:"), {})
    check(PE.SlimBars["Running"](), "the slim bars did not start")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("fresh install: without the Gamepad UI nothing steps aside, and the setting's row is still reachable", function()
    local c, PE = T.new({ firstRun = true })
    eq(opts(PE).b24StepAside, 0)
    eq(PE:SteppedAside(), false)
    eq(PE:GetModuleState("bagWindow"), "off", "Bags is set aside for a player without the Gamepad UI")
    eq(PE:GetModuleState("ctrlLayout"), "blocked", "the layout still needs the Gamepad UI")
    eq(row(PE, "b24StepAside").always, true)
    eq(row(PE, "More settings").always, true)
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- A3: the Screen layout tab
---------------------------------------------------------------------------

test("rows: the Screen layout tab's rows in the spec's order, and nothing of the batch", function()
    local _, PE = T.new({})
    local labels = {}
    for i, o in ipairs(PE:GetModule("ctrlLayout").options) do labels[i] = o.label or ("heading " .. tostring(o.heading)) end
    local want = {}
    for _, l in ipairs(MAIN) do want[#want + 1] = l end
    for _, l in ipairs(MORE) do want[#want + 1] = l end
    eq(labels, want)
    eq({ row(PE, "Teammate boxes").key, row(PE, "Hide the game's quest list").key, row(PE, "Place the game's timers").key,
        row(PE, "Pause without the Gamepad UI").key, row(PE, "Your debuffs").key, row(PE, "Map size").key,
        row(PE, "Controls reminder in a raid").key },
        { "b25Party", "b25Quests", "b22Timers", "b24StepAside", "debuffMode", "mapSize", "raidHints" })
    for _, key in ipairs(BUILT_IN) do check(row(PE, key) == nil, "a built-in row is listed: " .. key) end
    for _, gone in ipairs({ "b22BarsSide", "Buff timer bars", "Mark a test section", "Save a snapshot",
        "Everything in 0.22.0", "Everything in 0.23.0", "Everything in 0.24.0", "Everything in 0.25.0" }) do
        check(row(PE, gone) == nil, "a removed row is listed: " .. gone)
    end
    local n = row(PE, "mapSize").number
    eq({ n.min, n.max, n.step, n.suffix }, { 50, 200, 10, "%" })
    local modes = {}
    for i, ch in ipairs(row(PE, "debuffMode").choices) do modes[i] = ch.label end
    eq(modes, { "Auto", "On", "Off" })
    local hints = {}
    for i, ch in ipairs(row(PE, "raidHints").choices) do hints[i] = ch.label end
    eq(hints, { "Off", "Under the raid frames" })
end)

test("rows: Map size, Your debuffs and Controls reminder in a raid do not hang on a batch row any more", function()
    local c, PE = layoutClient(nil, { "ctrlLayout" })
    local mod = PE:GetModule("ctrlLayout")
    opts(PE).b25Map, opts(PE).b25Debuffs, opts(PE).b25Raid = 0, 0, 0 -- as a test may set them after the load
    PE:OpenSettings("controller")
    c:advance(0.2)
    local more = row(PE, "More settings")
    PE:Safe("ctrlLayout", more.action, mod)
    PE:RefreshSettings()
    c:advance(0.2)
    local texts = drawn(c)
    for _, label in ipairs({ "Map size", "Your debuffs", "Controls reminder in a raid" }) do
        check(texts[label], "not drawn: " .. label)
    end
    eq(row(PE, "mapSize").shown, nil)
    eq(row(PE, "debuffMode").shown, nil)
end)

test("rows: Place the game's timers says it needs Slim bars while they are Off", function()
    local _, PE = T.new({})
    local mod = PE:GetModule("ctrlLayout")
    local timers = row(PE, "b22Timers")
    eq(timers.value(mod), nil)
    opts(PE).slim = 0
    eq(timers.value(mod), "Needs Slim bars")
end)

-- 0.28.0 (final review finding 3): the rows that run on the slim bars or the teammate boxes say so.
test("rows: the 0.28.0 rows of More settings say what they need, the way Place the game's timers does", function()
    local _, PE = T.new({})
    local mod = PE:GetModule("ctrlLayout")
    opts(PE).slim, opts(PE).b25Party = 1, 1
    for _, key in ipairs({ "gameDebuffs", "lowTint", "rangeFade" }) do eq(row(PE, key).value(mod), nil, key) end
    opts(PE).slim = 0
    eq(row(PE, "gameDebuffs").value(mod), "Needs Slim bars")
    eq(row(PE, "lowTint").value(mod), "Needs Slim bars")
    eq(row(PE, "rangeFade").value(mod), "Needs Slim bars")
    opts(PE).b25Party = 0
    eq(row(PE, "rangeFade").value(mod), "Needs Teammate boxes")
    opts(PE).slim = 1
    eq(row(PE, "rangeFade").value(mod), "Needs Teammate boxes")
    eq(row(PE, "lowTint").value(mod), nil)
end)

test("rows: with the layout on the tab draws the main rows; More settings opens and closes the rest", function()
    local c, PE = layoutClient(nil, { "ctrlLayout" })
    PE.db.ui.showExperimental = 1 -- 0.30.4: every row drawn, as in 0.30.3
    eq(PE:GetModuleState("ctrlLayout"), "on")
    PE:OpenSettings("controller")
    c:advance(0.2)
    local texts, buttons = drawn(c)
    -- Ours is the active layout here, so the two rows of Part B are not drawn.
    for _, label in ipairs(MAIN) do
        if CONDITIONAL[label] then check(not texts[label], "drawn while ours is active: " .. label) else check(texts[label], "not drawn: " .. label) end
    end
    for _, label in ipairs(MORE) do check(not texts[label], "drawn while More settings is closed: " .. label) end
    check(buttons["Show"], "no Show button")
    check(not buttons["Hide"], "a Hide button while closed")
    for _, gone in ipairs({ "0.22.0", "0.25.0", "Turn all on", "Buff timer bars", "Mark a test section", "Save a snapshot",
        "Empty slots, clean", "Chat in a fight" }) do
        check(not texts[gone] and not buttons[gone], "still drawn: " .. gone)
    end
    c:click(buttons["Show"])
    c:advance(0.2)
    texts, buttons = drawn(c)
    for _, label in ipairs(MAIN) do check(CONDITIONAL[label] or texts[label], "not drawn while open: " .. label) end
    for _, label in ipairs(MORE) do
        if CONDITIONAL[label] then
            check(not texts[label], "drawn without a shared layout saved: " .. label)
        else
            check(texts[label], "not drawn while More settings is open: " .. label)
        end
    end
    check(buttons["Hide"] and not buttons["Show"], "the button does not read Hide")
    c:click(buttons["Hide"])
    c:advance(0.2)
    texts = drawn(c)
    for _, label in ipairs(MORE) do check(not texts[label], "drawn after Hide: " .. label) end
    -- Another Edit Mode layout picked: the Use the Pocket layout row is drawn, with its button.
    c.world.layouts.activeLayout = 3
    c:fire("EDIT_MODE_LAYOUTS_UPDATED")
    c:advance(0.2)
    PE:OpenSettings("controller")
    c:advance(0.2)
    texts, buttons = drawn(c)
    check(texts["Use the Pocket layout"], "Use the Pocket layout is not drawn while another layout is active")
    check(buttons["Use it"], "no Use it button")
    c:click(buttons["Use it"])
    c:advance(0.2)
    texts = drawn(c)
    check(not texts["Use the Pocket layout"], "Use the Pocket layout is still drawn after the tap")
    check(c.world.layouts.activeLayout > 3, "the tap did not make ours active")
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("rows: More settings is not saved and is closed each time the window opens", function()
    local c, PE = layoutClient(nil, { "ctrlLayout" })
    PE:OpenSettings("controller")
    c:advance(0.2)
    local _, buttons = drawn(c)
    c:click(buttons["Show"])
    c:advance(0.2)
    check(drawn(c)["Ranged timer"], "not open")
    for k in pairs(opts(PE)) do check(not tostring(k):lower():find("more", 1, true) or k == "b22More", "saved: " .. tostring(k)) end
    -- Another tab and back, the window still open: it stays open.
    PE:OpenSettings("general")
    c:advance(0.2)
    PE:OpenSettings("controller")
    c:advance(0.2)
    check(drawn(c)["Ranged timer"], "closed by a change of tab")
    -- Closed and opened again: closed.
    PE:CloseSettings()
    c:advance(0.2)
    PE:OpenSettings("controller")
    c:advance(0.2)
    local texts, again = drawn(c)
    check(not texts["Ranged timer"], "still open after the window was closed and opened")
    check(again["Show"], "no Show button")
    eq(#PE.errors, 0)
end)

test("rows: with the layout off only More settings shows, and under it Pause without the Gamepad UI", function()
    local c, PE = T.new({})
    check(PE:GetModuleState("ctrlLayout") ~= "on", "the layout is on")
    PE:OpenSettings("controller")
    c:advance(0.2)
    local texts, buttons = drawn(c)
    check(texts["More settings"], "no More settings row")
    for _, label in ipairs(MAIN) do
        if label ~= "More settings" then check(not texts[label], "drawn while the layout is off: " .. label) end
    end
    c:click(buttons["Show"])
    c:advance(0.2)
    texts = drawn(c)
    check(texts["Pause without the Gamepad UI"], "no Step aside row")
    for _, label in ipairs(MORE) do
        if label ~= "Pause without the Gamepad UI" then check(not texts[label], "drawn while the layout is off: " .. label) end
    end
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("rows: a tap on a kept row saves its key and tells the row's listeners", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("ctrlLayout")
    local heard = {}
    for _, key in ipairs(KEPT) do PE.Batch.Listen(key, function(on) heard[#heard + 1] = key .. "=" .. tostring(on) end) end
    for _, key in ipairs(KEPT) do
        local o = row(PE, key)
        eq({ o.choices[1].value, o.choices[1].label, o.choices[2].value, o.choices[2].label }, { 0, "Off", 1, "On" }, key)
        local value = opts(PE)[key] == 1 and 0 or 1
        opts(PE)[key] = value
        PE:Safe("ctrlLayout", o.OnChange, mod, value)
    end
    c:advance(0.2)
    eq(heard, { "b25Party=false", "b25Quests=true", "b22Timers=false", "b24StepAside=true" })
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- A4: the login line
---------------------------------------------------------------------------

local FRESH_LINE = "layout settings: slim=1 map=round size=70 panels=100 team=on quests=off debuffs=auto timers=on aside=off"

test("login line: one layout settings line right after the session's header, and no batch lines", function()
    local c, PE = T.new({ saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 } } })
    local all = rawget(c.env, "PocketEssentialsDB").debug.lines
    local lines = debugLines(c, " core: layout settings: ")
    eq(#lines, 1)
    check(lines[1]:match("^%d%d:%d%d:%d%d%.%d%d%d core: ") ~= nil, lines[1])
    eq(lines[1]:match(" core: (.*)$"), FRESH_LINE)
    eq(all[2], lines[1], "not the line after the header")
    eq(#debugLines(c, "batch: "), 0, "a batch line is still written")
    eq(PE.LayoutPlan.SettingsLine(), FRESH_LINE)
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("login line: it follows the saved settings", function()
    local c, PE = T.new({ saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 }, options = { ctrlLayout = {
        slim = 0, mapLook = 1, mapSize = 120, panelSize = 110, b25Party = 0, b25Quests = 1, debuffMode = 2, b22Timers = 0, b24StepAside = 0 } } } })
    eq(debugLines(c, "layout settings: ")[1]:match(" core: (.*)$"),
        "layout settings: slim=0 map=square size=120 panels=110 team=off quests=on debuffs=off timers=off aside=off")
    opts(PE).mapSize = nil
    opts(PE).debuffMode = 1
    eq(PE.LayoutPlan.SettingsLine(),
        "layout settings: slim=0 map=square size=100 panels=110 team=off quests=on debuffs=on timers=off aside=off")
end)

test("login line: written again when the Debug log is switched on, and never while it is off", function()
    local c, PE = T.new({})
    eq(rawget(c.env, "PocketEssentialsDB").debug.lines, {})
    PE:SetDebug(true)
    local all = rawget(c.env, "PocketEssentialsDB").debug.lines
    local lines = debugLines(c, " core: layout settings: ")
    eq(#lines, 1)
    eq(lines[1]:match(" core: (.*)$"), FRESH_LINE)
    check(all[#all - 1]:find("---- debug log switched on ----", 1, true) ~= nil, "not right after the header")
    eq(all[#all], lines[1])
end)

---------------------------------------------------------------------------
-- C5: eight tabs; C4 (the tab only): Help
---------------------------------------------------------------------------

test("tabs: ten (0.28.0 added Combat, 0.29.0 Quick Menu), in the spec's order, and Quests opens first", function()
    local c, PE = T.new({})
    local got = {}
    for i, t in ipairs(PE.SETTINGS_TABS) do got[i] = t.id .. "=" .. t.label .. "=" .. table.concat(t.features or {}, ",") end
    eq(got, {
        "quests=Quests=questIcons,questArrow,readText",
        "bags=Bags=bagWindow,bags",
        "vendors=Vendors=sellJunk,repair",
        "chat=Chat=chatLook",
        "quickmenu=Quick Menu=chat,shortcuts",
        "controller=Screen layout=ctrlLayout",
        "combat=Combat=",
        "gameFixes=Game fixes=menuBg,sparkles,graphics",
        "social=Social=",
        "general=General=",
        "help=Help=",
    })
    PE:OpenSettings()
    c:advance(0.2)
    eq({ PE:SettingsPage() }, { "quests", "main" })
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("tabs: the ids of the merged tabs still open their new tab, and the Icon key belongs to Quests", function()
    local c, PE = T.new({})
    for _, pair in ipairs({ { "errors", "help" }, { "general", "general" }, { "debug", "help" }, { "controller", "controller" },
        { "questArrow", "quests" }, { "bags", "bags" }, { "questIcons", "quests" }, { "help", "help" }, { "quests", "quests" } }) do
        PE:OpenSettings(pair[1])
        c:advance(0.1)
        eq({ PE:SettingsPage() }, { pair[2], "main" }, pair[1])
    end
    PE:OpenSettings("key")
    c:advance(0.1)
    eq({ PE:SettingsPage() }, { "quests", "key" })
    PE:OpenSettings("nothing like a tab")
    eq({ PE:SettingsPage() }, { "quests", "key" }, "an unknown id changed the page")
    eq(#PE.errors, 0)
end)

test("tabs: the Quests tab holds the Quest icons card, then the Quest arrow card", function()
    local c, PE = T.new({})
    PE:OpenSettings("quests")
    c:advance(0.2)
    local tops = {}
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and r:IsVisible() and (rs.text == "Quest icons" or rs.text == "Quest arrow") then
                local top = select(5, r:GetPoint())
                if tops[rs.text] == nil or top > tops[rs.text] then tops[rs.text] = top end
            end
        end
    end)
    check(tops["Quest icons"] ~= nil and tops["Quest arrow"] ~= nil, "a card is missing")
    check(tops["Quest icons"] > tops["Quest arrow"], "Quest arrow is above Quest icons")
    eq(#PE.errors, 0)
end)

test("help: the tab holds Catch all errors, the Debug log card and the error viewer, in that order", function()
    local c, PE = T.new({})
    PE:OpenSettings("help")
    c:advance(0.2)
    local tops = {}
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and r:IsVisible() and rs.text and tops[rs.text] == nil then tops[rs.text] = select(5, r:GetPoint()) end
        end
    end)
    local catch, debug, viewer = tops["Catch all errors"], tops["Debug log"], tops["No errors recorded."]
    check(catch and debug and viewer, "a card is missing: " .. tostring(catch) .. " " .. tostring(debug) .. " " .. tostring(viewer))
    check(catch > debug and debug > viewer, "out of order")
    local _, buttons = drawn(c)
    for _, label in ipairs({ "Save", "Empty" }) do check(buttons[label], "no button " .. label) end
    eq(#PE.errors, 0)
    c:assertClean()
end)

test("help: the red badge with the error count is on the Help tab", function()
    local c, PE = T.new({})
    PE:Safe("core", function() error("boom one") end)
    PE:Safe("core", function() error("boom two") end)
    PE:OpenSettings("quests")
    c:advance(0.2)
    local shown = {}
    walk(c, rawget(c.env, "PocketEssentialsSettingsPanel"), function(w)
        if rawget(w, "peTabId") and rawget(w, "peCount") and w.peCount:IsShown() then
            shown[#shown + 1] = w.peTabId .. "=" .. tostring(c._state(w.peCount).text)
        end
    end)
    eq(shown, { "help=2" })
end)

test("help: the lines that named the old tabs name Help", function()
    local c, PE = T.new({})
    eq(PE.TEXT_DEBUG_FIRST, "Switch the Debug log on first (Settings, Help tab).")
    PE:Safe("questArrow", function() error("boom") end)
    local said = table.concat(T.chatLines(c), "\n")
    check(said:find("See Settings, Help tab.", 1, true) ~= nil, said)
    check(said:find("Errors", 1, true) == nil, said)
end)

---------------------------------------------------------------------------
-- Second review of 0.26.0: the marks' "Slim bars is off" lines
---------------------------------------------------------------------------

local SLIM_OFF = "Slim bars is off, the game's own frame shows it"

test("marks: with the layout off or blocked the built-in mark rows say nothing about Slim bars, at login or at a change", function()
    local function file(on)
        return { setup = "skipped", debug = { on = true, lines = {}, next = 1 }, enabled = { ctrlLayout = on } }
    end
    local c, PE = T.new({ saved = file(false) })
    check(PE:GetModuleState("ctrlLayout") ~= "on", "the layout is on")
    eq(debugLines(c, SLIM_OFF), {})
    PE.Batch.Changed("b25Quests")
    eq(debugLines(c, SLIM_OFF), {}, "a line at a change of a row")
    local c2, PE2 = T.new({ saved = file(true) }) -- no Gamepad UI: the layout is blocked
    eq(PE2:GetModuleState("ctrlLayout"), "blocked")
    eq(debugLines(c2, SLIM_OFF), {})
    eq(#PE.errors + #PE2.errors, 0)
end)

test("marks: with the layout on and Slim bars Off each mark row says so once at login", function()
    local saved = { setup = "skipped", debug = { on = true, lines = {}, next = 1 }, enabled = { ctrlLayout = true },
        options = { ctrlLayout = { slim = 0 } } }
    local c, PE = layoutClient(saved)
    eq(PE:GetModuleState("ctrlLayout"), "on")
    eq(#debugLines(c, SLIM_OFF), 11)
    eq(#debugLines(c, "combo: " .. SLIM_OFF), 1)
    PE.Batch.Changed("b25Quests")
    eq(#debugLines(c, "combo: " .. SLIM_OFF), 1, "said twice")
    -- With Slim bars On: no line.
    local c2, PE2 = layoutClient({ setup = "skipped", debug = { on = true, lines = {}, next = 1 }, enabled = { ctrlLayout = true } })
    eq(debugLines(c2, SLIM_OFF), {})
    eq(#PE.errors + #PE2.errors, 0)
end)

return { known = KNOWN_FAILURES }
