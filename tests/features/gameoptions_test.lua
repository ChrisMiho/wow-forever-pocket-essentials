-- Rules for the entry in the game's options (GameOptions.lua, row b23Options, 0.23.0).
-- Source: docs/superpowers/specs/2026-11-30-0.23.0-batch.md, item 1 ("Tests (offline)",
-- "Log"), and the constraints' Review Focus 4 (pressed twice, or pressed then /pe: one window,
-- no second wish). The stand-ins are in tests/lib/fakeclient.lua, block "0.23.0: the game's
-- options and the Esc menu".
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local FIGHT = "not during a fight. Press the button again afterwards."

local function saved(on)
    return { setup = "skipped", debug = { on = true, lines = {}, next = 1 },
        options = { ctrlLayout = { b23Options = on and 1 or 0 } } }
end

-- A client logged in with the row On (or Off), and a count of PE:OpenSettings calls.
local function login(on, setup)
    local c, PE = T.new({ saved = saved(on), setup = setup })
    local opens = { n = 0 }
    local open = PE.OpenSettings
    PE.OpenSettings = function(...)
        opens.n = opens.n + 1
        return open(...)
    end
    return c, PE, opens
end

-- The log lines of this entry, without the time stamps.
local function logLines(c)
    local out = {}
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local text = line:match(" options entry: (.*)$")
        if text then out[#out + 1] = text end
    end
    return out
end

local function hasLine(c, text)
    for _, line in ipairs(logLines(c)) do if line == text then return true end end
    return false
end

local function count(list, value)
    local n = 0
    for _, v in ipairs(list) do if v == value then n = n + 1 end end
    return n
end

-- Calls the addon made on the game's two menus (the stand-in logs only the addon's).
local function menuCalls(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if call.name:match("^SettingsPanel:") or call.name:match("^GameMenuFrame:") then out[#out + 1] = call.name end
    end
    return out
end

local function windowShown(c)
    local panel = rawget(c.env, "PocketEssentialsSettingsPanel")
    return panel ~= nil and panel:IsShown() and true or false
end

local function settingsCalls(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if call.name:match("^Settings%.") or call.name:match("^CreateSettings") then out[#out + 1] = call.name end
    end
    return out
end

test("options: row Off, nothing registered and nothing hooked", function()
    local c, PE = login(false)
    eq(PE.GameOptions.state, "off")
    eq(settingsCalls(c), {})
    eq(#c.gameOptions.pages, 0)
    eq(menuCalls(c), {})
    eq(logLines(c), {})
    c:openGameOptions()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(menuCalls(c), {})
    eq(windowShown(c), false)
    c:assertClean()
end)

test("options: row On, the page, two lines and the button are registered once", function()
    local c, PE = login(true)
    eq(PE.GameOptions.state, "added")
    eq(#c.gameOptions.pages, 1)
    local page = c.gameOptions.pages[1]
    eq(page.name, "Pocket Essentials")
    eq(page.addon, true)
    eq(#page.inits, 3)
    eq(page.inits[1].template, "SettingsListSectionHeaderTemplate")
    eq(page.inits[1].data.name, "Press Open, then close the menus.")
    eq(page.inits[2].template, "SettingsListSectionHeaderTemplate")
    eq(page.inits[2].data.name, "/pe and the PE button open the same window.")
    eq(page.inits[3].template, "SettingButtonControlTemplate")
    eq(page.inits[3].data.name, "")
    eq(page.inits[3].data.buttonText, "Open Pocket Essentials")
    eq(page.inits[3].addSearchTags, false)
    eq(type(page.inits[3].data.buttonClick), "function")
    local calls = settingsCalls(c)
    eq(count(calls, "Settings.RegisterVerticalLayoutCategory"), 1)
    eq(count(calls, "Settings.RegisterAddOnCategory"), 1)
    eq(count(calls, "Settings.RegisterInitializer"), 3)
    eq(count(calls, "CreateSettingsListSectionHeaderInitializer"), 2)
    eq(count(calls, "CreateSettingsButtonInitializer"), 1)
    eq(menuCalls(c), {}, "nothing hooked before a press")
    eq(logLines(c), { "the page was added to the game's options" })
    -- The row needs a reload: a change while playing adds nothing.
    PE.Batch.Changed("b23Options")
    PE.db.options.ctrlLayout.b23Options = 0
    PE.Batch.Changed("b23Options")
    c:advance(1)
    eq(#settingsCalls(c), #calls)
    eq(#c.gameOptions.pages, 1)
    c:assertClean()
end)

test("options: press, the options close while the Esc menu is shown: nothing opens; the Esc menu closes: the settings window opens once on the next frame", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    check(c:pressOptionsButton("Open Pocket Essentials"), "the button is there")
    eq(hasLine(c, "pressed: waiting for the menus to close"), true)
    check(PE.GameOptions.wish ~= nil, "a wish is kept")
    eq(menuCalls(c), { "SettingsPanel:HookScript", "GameMenuFrame:HookScript" })
    -- B on the options: the options hide first, then the game shows the Esc menu.
    c:closeGameOptions()
    c:advance(0)
    eq(opens.n, 0)
    eq(windowShown(c), false)
    eq(hasLine(c, "the options closed, the Esc menu is open: waiting"), true)
    check(PE.GameOptions.wish ~= nil, "still waiting")
    -- B on the Esc menu: nothing before the next frame, then the window.
    c:closeGameMenu()
    eq(opens.n, 0, "not in the hook itself")
    c:advance(0)
    eq(opens.n, 1)
    eq(windowShown(c), true)
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "the menus closed: the settings window opened"), true)
    -- Later closes open nothing.
    rawget(c.env, "PocketEssentialsSettingsPanel"):Hide()
    c:openGameOptions()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 1)
    eq(windowShown(c), false)
    -- The menus were only read and hooked: never shown, hidden or written by us.
    eq(menuCalls(c), { "SettingsPanel:HookScript", "GameMenuFrame:HookScript" })
    c:assertClean()
end)

test("options: the options close straight to the game (no Esc menu): the window opens on the next frame", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    rawget(c.env, "SettingsPanel"):Hide()
    c:advance(0)
    eq(hasLine(c, "the options closed, the Esc menu is closed"), true)
    eq(opens.n, 1)
    eq(windowShown(c), true)
    c:assertClean()
end)

test("options: press in a fight prints the line and opens nothing", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:enterCombat()
    c:pressOptionsButton()
    eq(T.chatLines(c), { FIGHT })
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "pressed in a fight: nothing done"), true)
    eq(menuCalls(c), {}, "nothing hooked")
    c:leaveCombat()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 0)
    eq(windowShown(c), false)
    c:assertClean()
end)

test("options: a fight starts before the menus close: nothing opens, the line is printed", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    c:enterCombat()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(0)
    eq(opens.n, 0)
    eq(windowShown(c), false)
    eq(T.chatLines(c), { FIGHT })
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "the menus closed in a fight: nothing done"), true)
    c:leaveCombat()
    c:openGameOptions()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 0, "nothing queued for after the fight")
    c:assertClean()
end)

test("options: the wish is forgotten after two minutes", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    c:advance(119)
    check(PE.GameOptions.wish ~= nil, "kept for two minutes")
    c:advance(1.5)
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "the wish was forgotten (two minutes passed)"), true)
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 0)
    eq(windowShown(c), false)
    c:assertClean()
end)

test("options: the wish is forgotten when /pe opens the window", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    c.env.SlashCmdList.POCKETESSENTIALS("")
    eq(opens.n, 1)
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "the wish was forgotten (another window was opened)"), true)
    -- The menus closing afterwards open no second window.
    rawget(c.env, "PocketEssentialsSettingsPanel"):Hide()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 1)
    eq(windowShown(c), false)
    -- The two-minute timer of the forgotten wish does nothing either.
    c:advance(121)
    eq(count(logLines(c), "the wish was forgotten (two minutes passed)"), 0)
    c:assertClean()
end)

test("options: the wish is forgotten when another Pocket Essentials window opens", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    -- The setup guide, the chat picker, Arrange and Move all close the settings window first.
    PE:CloseSettings()
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "the wish was forgotten (another window was opened)"), true)
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 0)
    c:assertClean()
end)

test("options: pressed twice, one window", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    local wish = PE.GameOptions.wish
    c:advance(1)
    c:pressOptionsButton()
    check(PE.GameOptions.wish == wish, "the same wish, not a second one")
    eq(count(logLines(c), "pressed: waiting for the menus to close"), 2)
    eq(menuCalls(c), { "SettingsPanel:HookScript", "GameMenuFrame:HookScript" }, "hooked once each")
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(0)
    eq(opens.n, 1)
    eq(count(logLines(c), "the menus closed: the settings window opened"), 1)
    -- A second press after the window opened keeps a new wish, still hooked only once.
    rawget(c.env, "PocketEssentialsSettingsPanel"):Hide()
    c:openGameOptions()
    c:pressOptionsButton()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(0)
    eq(opens.n, 2)
    eq(menuCalls(c), { "SettingsPanel:HookScript", "GameMenuFrame:HookScript" })
    c:assertClean()
end)

test("options: a client without Settings adds nothing and logs why", function()
    local c, PE = login(true, function(cl) rawset(cl.env, "Settings", nil) end)
    eq(PE.GameOptions.state, "missing")
    eq(settingsCalls(c), {})
    eq(logLines(c), { "not added: the game has no Settings" })
    eq(c:pressOptionsButton(), false)
    c:assertClean()
end)

test("options: a client without the Esc menu adds nothing and logs why", function()
    local c, PE = login(true, function(cl) rawset(cl.env, "GameMenuFrame", nil) end)
    eq(PE.GameOptions.state, "missing")
    eq(settingsCalls(c), {})
    eq(logLines(c), { "not added: the game has no GameMenuFrame" })
    c:assertClean()
end)

test("options: the game refusing a call stops there and logs it", function()
    local c, PE = login(true, function(cl) cl.world.settingsRefuse.RegisterInitializer = "refused for this test" end)
    eq(PE.GameOptions.state, "refused")
    local lines = logLines(c)
    eq(#lines, 1)
    check(lines[1]:find("not added: the game refused: ", 1, true) == 1, lines[1])
    check(lines[1]:find("refused for this test", 1, true), lines[1])
    eq(count(settingsCalls(c), "Settings.RegisterInitializer"), 1, "stops at the first refusal")
    c:assertClean()
end)

-- Review fixes: every Esc menu button hides the Esc menu and then opens its own window
-- (GameMenuFrame.lua:166-171). Ours must not open on top of it.
for _, case in ipairs({ { "editMode", "Edit Mode" }, { "macros", "Macros" }, { "logout", "Log Out" } }) do
    test("options: the Esc menu closed by its " .. case[2] .. " button: nothing opens, the wish is forgotten", function()
        local c, PE, opens = login(true)
        c:openGameOptions()
        c:pressOptionsButton()
        c:closeGameOptions()
        c:advance(0)
        c:pressEscMenuButton(case[1])
        c:advance(0)
        eq(opens.n, 0)
        eq(windowShown(c), false)
        eq(PE.GameOptions.wish, nil)
        eq(hasLine(c, "the wish was forgotten (another game window opened)"), true)
        eq(hasLine(c, "the menus closed: the settings window opened"), false)
        eq(T.chatLines(c), {})
        c:advance(121)
        eq(opens.n, 0)
        c:assertClean()
    end)
end

test("options: the options closed back into Edit Mode: nothing opens", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    c:closeGameOptionsToEditMode()
    c:advance(0)
    eq(opens.n, 0)
    eq(windowShown(c), false)
    eq(PE.GameOptions.wish, nil)
    eq(hasLine(c, "the options closed, the Esc menu is closed"), true)
    eq(hasLine(c, "the wish was forgotten (another game window opened)"), true)
    c:assertClean()
end)

test("options: a press in a fight forgets a wish kept before it", function()
    local c, PE, opens = login(true)
    c:openGameOptions()
    c:pressOptionsButton()
    check(PE.GameOptions.wish ~= nil, "kept before the fight")
    c:enterCombat()
    c:pressOptionsButton()
    eq(PE.GameOptions.wish, nil)
    eq(T.chatLines(c), { FIGHT })
    eq(hasLine(c, "the wish was forgotten (pressed in a fight)"), true)
    c:leaveCombat()
    c:closeGameOptions()
    c:closeGameMenu()
    c:advance(1)
    eq(opens.n, 0, "the chat line said to press again afterwards")
    eq(windowShown(c), false)
    c:assertClean()
end)

test("options: a refused hook is logged", function()
    local c, PE = login(true, function(cl)
        rawset(rawget(cl.env, "SettingsPanel"), "HookScript", function() error("hook refused for this test") end)
    end)
    eq(PE.GameOptions.state, "added")
    c:openGameOptions()
    c:pressOptionsButton()
    local found = false
    for _, line in ipairs(logLines(c)) do
        if line:find("hook refused: ", 1, true) == 1 and line:find("hook refused for this test", 1, true) then found = true end
    end
    check(found, T.show(logLines(c)))
    c:assertClean()
end)

return { known = KNOWN_FAILURES }
