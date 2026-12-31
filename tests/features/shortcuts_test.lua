-- Rules for "Shortcuts" (Shortcuts.lua): the mount square on the screen and the stick clicks.
-- Source: docs/superpowers/specs/2026-12-31-0.34.0-shortcuts.md. Fresh client and addon per test.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local MOUNT_KEY, MENU_KEY = "PocketEssentialsMountKey", "PocketEssentialsMenuKey"
local SQUARE_EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_MOUNT_DISPLAY_CHANGED",
    "MOUNT_JOURNAL_USABILITY_CHANGED" }

local function start(on)
    return T.new({ on = on, setup = function(c)
        c.world.mounts = { { id = 11, name = "Brown Horse" }, { id = 22, name = "Gray Ram", favourite = true } }
    end })
end

-- Sets a row of the card the way the settings window does: the value, then the row's OnChange.
local function choose(PE, key, value)
    local mod = PE:GetModule("shortcuts")
    mod.opts[key] = value
    for _, opt in ipairs(mod.options) do
        if opt.key == key then opt.OnChange(mod, value) end
    end
end

local function listeners(c, event)
    local n = 0
    for _, rec in ipairs(c:frames()) do
        if rec.events and rec.events[event] then n = n + 1 end
    end
    return n
end

-- The square: the one shown button of ours with a mount picture that is not in the PE window.
local function square(c)
    for _, rec in ipairs(c:frames()) do
        local f = rec.frame
        if f and f.peSlotIcon and f:GetParent() == c.env.UIParent then return f end
    end
    return nil
end

local function bindings(c, name)
    local btn = rawget(c.env, name)
    if not btn then return nil end
    return c._state(btn).bindings
end

local function summons(c) return #c:callsTo("C_MountJournal.SummonByID") end
local function dismisses(c) return #c:callsTo("C_MountJournal.Dismiss") end

test("shortcuts: registered as an experimental card on the Quick Menu tab, off by default, nothing made", function()
    local c, PE = start()
    local mod = PE:GetModule("shortcuts")
    check(mod ~= nil, "the feature did not register")
    eq(mod.label, "Shortcuts")
    eq(mod.experimental, true)
    check(not PE:IsModuleEnabled("shortcuts"), "on at first install")
    eq({ mod.opts.square, mod.opts.mountKey, mod.opts.menuKey }, { true, "off", "off" })
    eq(square(c), nil, "a square was made with the card off")
    eq(rawget(c.env, MOUNT_KEY), nil)
    eq(rawget(c.env, MENU_KEY), nil)
    eq(#c:callsTo("C_MountJournal.GetMountIDs"), 0, "the mount list was read with the card off")
    c:assertClean()
end)

test("shortcuts: the square shows under the PE button, one tap gets on, the next gets off", function()
    local c, PE = start({ "shortcuts" })
    local sq = square(c)
    check(sq and sq:IsVisible(), "no square on the screen")
    local hub = PE.Hub.button
    eq(sq:GetWidth(), hub:GetWidth(), "not the PE button's size")
    check(sq:GetTop() <= hub:GetBottom(), "the square is not under the PE button")
    c:click(sq)
    eq(summons(c), 1)
    eq(c:callsTo("C_MountJournal.SummonByID")[1].args[1], 22, "not the first favourite")
    c:fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    eq(sq.peSelected, true, "no bright edge while mounted")
    c:click(sq)
    eq(dismisses(c), 1)
    eq(summons(c), 1)
    c:assertClean()
end)

test("shortcuts: in a fight the square is grey and a tap asks nothing of the game", function()
    local c, PE = start({ "shortcuts" })
    local sq = square(c)
    c:enterCombat()
    eq(sq.peStyle, "disabled")
    c:click(sq)
    eq(summons(c) + dismisses(c), 0)
    c:leaveCombat()
    eq(sq.peStyle, "normal")
    c:assertClean()
end)

test("shortcuts: Hide takes the square and its events away; Off does too", function()
    local c, PE = start({ "shortcuts" })
    for _, event in ipairs(SQUARE_EVENTS) do check(listeners(c, event) > 0, event .. " not listened to with the square shown") end
    local before = {}
    for _, event in ipairs(SQUARE_EVENTS) do before[event] = listeners(c, event) end
    choose(PE, "square", false)
    check(not square(c):IsVisible(), "the square still shows after Hide")
    choose(PE, "square", true)
    check(square(c):IsVisible(), "the square did not come back")
    PE:SetModuleEnabled("shortcuts", false)
    check(not square(c):IsVisible(), "the square still shows with the card off")
    local c0 = start()
    for _, event in ipairs(SQUARE_EVENTS) do
        eq(listeners(c, event), listeners(c0, event), event .. " still listened to with the card off")
    end
    c:assertClean()
end)

test("shortcuts: a stick is taken only while its row says so, and one stick has one job", function()
    local c, PE = start({ "shortcuts" })
    eq(rawget(c.env, MOUNT_KEY), nil, "a key button before a stick was chosen")
    choose(PE, "mountKey", "r3")
    eq(bindings(c, MOUNT_KEY), { PADRSTICK = MOUNT_KEY })
    choose(PE, "menuKey", "l3")
    eq(bindings(c, MENU_KEY), { PADLSTICK = MENU_KEY })
    -- The same stick for the PE menu: the mount row goes Off.
    choose(PE, "menuKey", "r3")
    eq(PE:GetModule("shortcuts").opts.mountKey, "off")
    eq(bindings(c, MOUNT_KEY), nil)
    eq(bindings(c, MENU_KEY), { PADRSTICK = MENU_KEY })
    choose(PE, "menuKey", "off")
    eq(bindings(c, MENU_KEY), nil)
    choose(PE, "mountKey", "l3")
    PE:SetModuleEnabled("shortcuts", false)
    eq(bindings(c, MOUNT_KEY), nil, "the stick is still taken with the card off")
    c:assertClean()
end)

test("shortcuts: the mount stick gets on and off, does nothing in a fight, and works with the square hidden", function()
    local c, PE = start({ "shortcuts" })
    choose(PE, "square", false)
    choose(PE, "mountKey", "r3")
    local key = rawget(c.env, MOUNT_KEY)
    c:script(key, "OnClick", "LeftButton", true)
    eq(summons(c), 0, "acted on the press, not the release")
    c:script(key, "OnClick", "LeftButton", false)
    eq(summons(c), 1)
    c:script(key, "OnClick", "LeftButton", false)
    eq(dismisses(c), 1)
    c:enterCombat()
    c:script(key, "OnClick", "LeftButton", false)
    eq(summons(c), 1)
    eq(dismisses(c), 1)
    c:leaveCombat()
    c:assertClean()
end)

test("shortcuts: a stick chosen in a fight is taken when the fight ends", function()
    local c, PE = start({ "shortcuts" })
    c:enterCombat()
    choose(PE, "mountKey", "l3")
    eq(bindings(c, MOUNT_KEY), nil, "a key was set in a fight")
    c:leaveCombat()
    eq(bindings(c, MOUNT_KEY), { PADLSTICK = MOUNT_KEY })
    c:assertClean()
end)

test("shortcuts: with the bag open and its Sort on the same stick, the click sorts and does not mount", function()
    local c, PE = start({ "shortcuts", "bags" })
    PE:GetModule("bags").opts.sortKey = "r3"
    choose(PE, "mountKey", "r3")
    c:openBag()
    c:script(rawget(c.env, MOUNT_KEY), "OnClick", "LeftButton", false)
    eq(#c:callsTo("C_Container.SortBags"), 1, "the bag was not sorted")
    eq(summons(c), 0, "mounted with the bag open")
    c:closeBag()
    c:script(rawget(c.env, MOUNT_KEY), "OnClick", "LeftButton", false)
    eq(summons(c), 1)
    eq(#c:callsTo("C_Container.SortBags"), 1)
    c:assertClean()
end)

test("shortcuts: the PE menu stick does what a tap on the PE button does", function()
    local c, PE = start({ "shortcuts", "chat" })
    PE:GetModule("chat").opts.qmTalk = 1
    choose(PE, "menuKey", "l3")
    local key = rawget(c.env, MENU_KEY)
    local function panelShown()
        local n = 0
        for _, t in ipairs(c:frames()) do
            local f = t.frame
            if f and f.peNavArmed and f:IsVisible() then n = n + 1 end
        end
        return n
    end
    eq(panelShown(), 0)
    c:script(key, "OnClick", "LeftButton", false)
    eq(panelShown(), 1, "the PE window did not open")
    c:script(key, "OnClick", "LeftButton", false)
    eq(panelShown(), 0, "the PE window did not close")
    c:assertClean()
end)
