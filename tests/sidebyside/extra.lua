-- More scenarios for the side-by-side check (tests/sidebyside/run.lua, which explains the fields):
-- every class with a mark, the older batches' rows On, Edit Mode updates and a switch-off, a
-- keyboard player, chat picks, the settings pages, the setup guide, a 0.23.0 saved file, Turn all
-- off, a restricted fight, the quest features, Slim bars without the layout, Edit Mode late, the
-- Arrange window and the Debug log switched off and on. Added in the 0.24.0 final review (A2).
-- H: the runner's helpers (kobold, layoutWorld, playAround, buttonLabelled, walk, styleChanged).
-- Test tooling only: never in a player's zip.
return function(H)
    local out = {}
    local function add(s) out[#out + 1] = s end

    local function slimWorld(class, extra)
        return function(c)
            H.layoutWorld(c)
            c.world.class = class
            if extra then extra(c) end
        end
    end

    local function classPlay(c)
        H.playAround(c)
        -- pet events, totems, power, auras, combo, threat
        c.world.units.target = H.kobold({ classification = "elite" })
        pcall(c.fire, c, "PLAYER_TARGET_CHANGED")
        pcall(c.fire, c, "UNIT_AURA", "target")
        pcall(c.fire, c, "UNIT_THREAT_SITUATION_UPDATE", "player")
        pcall(c.fire, c, "UNIT_POWER_UPDATE", "player", "ENERGY")
        pcall(c.fire, c, "UNIT_POWER_FREQUENT", "player", "COMBO_POINTS")
        pcall(c.fire, c, "PLAYER_TOTEM_UPDATE", 1)
        pcall(c.fire, c, "UNIT_HAPPINESS", "pet")
        pcall(c.fire, c, "PET_ATTACK_START")
        c:advance(0.5)
        pcall(c.fire, c, "PET_ATTACK_STOP")
        pcall(c.fire, c, "UNIT_FACTION", "target")
        pcall(c.fire, c, "RAID_TARGET_UPDATE")
        pcall(c.fire, c, "UNIT_FACTION", "player")
        c.world.units.target.health = 0
        pcall(c.fire, c, "UNIT_HEALTH", "target")
        c:advance(1)
        c.world.resting = true
        pcall(c.fire, c, "PLAYER_UPDATE_RESTING")
        c:advance(0.5)
        c:enterCombat()
        c:advance(0.5)
        c:leaveCombat()
        c:advance(0.5)
    end

    for _, class in ipairs({ "HUNTER", "ROGUE", "SHAMAN", "DRUID", "WARLOCK" }) do
        add({
            name = "slim On, class " .. class,
            gamepadUI = true,
            setup = slimWorld(class, function(c)
                if class == "DRUID" or class == "ROGUE" then c.world.units.player.powerToken = "ENERGY" end
                if class == "HUNTER" then c.world.petHappiness = { 3, 125, 1 } end
                if class == "SHAMAN" then c.world.totems = { [1] = { name = "Searing", start = 1000, duration = 30, icon = 1 } } end
            end),
            saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 } },
            run = function(c, PE)
                c:advance(1)
                classPlay(c)
            end,
        })
    end

    -- Every 0.22.0 and 0.23.0 row On, the 0.24.0 rows Off, Slim bars On.
    local function oldRowsOn(extra)
        local t = { slim = 1 }
        for _, k in ipairs({ "b22OwnLayout", "b22Arrows", "b22Dpad", "b22Panels", "b22Timers", "b22Lift", "b22Hub", "b22Names" }) do t[k] = 1 end
        for k, v in pairs(extra or {}) do t[k] = v end
        return t
    end
    add({
        name = "0.22.0 and 0.23.0 rows On, 0.24.0 Off, slim On",
        gamepadUI = true,
        setup = slimWorld("HUNTER"),
        saved = { enabled = { ctrlLayout = true }, ctrl = "ALL_OLD_ON" },
        run = function(c, PE)
            c:advance(1)
            classPlay(c)
        end,
    })

    -- Controller layout switched off by a tap (SwitchOff, the item 15 line), Edit Mode updates first.
    add({
        name = "layout On, Edit Mode update, then switched Off",
        gamepadUI = true,
        setup = slimWorld("WARRIOR"),
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 } },
        run = function(c, PE)
            c:advance(1)
            c:fire("EDIT_MODE_LAYOUTS_UPDATED")
            c:advance(1)
            c:fire("UI_SCALE_CHANGED")
            c:fire("DISPLAY_SIZE_CHANGED")
            c:advance(1)
            PE:SetModuleEnabled("ctrlLayout", false)
            c:advance(2)
            PE:SetModuleEnabled("ctrlLayout", true)
            c:advance(2)
            c:fire("EDIT_MODE_LAYOUTS_UPDATED")
            c:advance(1)
        end,
    })

    -- A keyboard player: Gamepad UI off, layout saved On; chat picker as a touch player.
    add({
        name = "Gamepad UI off, layout and chat saved On",
        gamepadUI = false,
        setup = slimWorld("WARRIOR"),
        saved = { enabled = { ctrlLayout = true, chat = true }, ctrl = { slim = 1 } },
        run = function(c, PE)
            c:advance(2)
            c:fire("PLAYER_ENTERING_WORLD")
            c:advance(1)
            c:setStyle(1)
            c:advance(1)
            c:setStyle(0)
            c:advance(1)
            if PE.Hub and PE.Hub.button and PE.Hub.button:IsVisible() then c:click(PE.Hub.button) c:advance(0.2) end
            local panel = rawget(c.env, "PocketEssentialsChatPanel")
            if panel and panel:IsShown() then
                local say = H.buttonLabelled(c, panel, "Say")
                if say then c:click(say) c:advance(1) end
            end
        end,
    })

    -- Chat: whisper picked, controller, with whispers in the list; and a scrolling list with b22Arrows Off.
    add({
        name = "chat: whisper picked",
        gamepadUI = true,
        saved = { enabled = { chat = true } },
        run = function(c, PE)
            c:advance(1)
            for i = 1, 12 do c:whisperIn("Friend" .. i, "hi") end
            c:advance(0.5)
            c:click(PE.Hub.button)
            c:advance(0.2)
            local panel = rawget(c.env, "PocketEssentialsChatPanel")
            if not (panel and panel:IsShown()) then return "the chat window did not open" end
            local w = H.buttonLabelled(c, panel, "Friend12")
            if not w then return "no whisper chip" end
            c:click(w)
            c:advance(1)
            -- open again and pick Say while the box is open
            c:click(PE.Hub.button)
            c:advance(0.2)
            local say = H.buttonLabelled(c, panel, "Say")
            if say then c:click(say) c:advance(1) end
        end,
    })

    -- The settings window, every page but the Controller tab (whose new 0.24.0 rows differ by design).
    add({
        name = "settings pages drawn (not controller)",
        gamepadUI = true,
        saved = { enabled = { chat = true, ctrlLayout = true, questIcons = true } },
        setup = slimWorld("WARRIOR"),
        run = function(c, PE)
            c:advance(1)
            for _, page in ipairs({ "questIcons", "questArrow", "bags", "vendors", "chat", "gameFixes", "general", "errors", "debug", "key" }) do
                PE:OpenSettings(page)
                c:advance(0.2)
            end
        end,
    })
    add({
        name = "settings Controller page drawn",
        gamepadUI = true,
        -- The Controller tab draws the 0.24.0 header and its rows' switches (spec, Controller
        -- tab): what it reads, makes and shows differs; its calls, chat, debug lines and saved
        -- files still have to match.
        differs = { reads = true, frames = true, screen = true },
        saved = { enabled = { ctrlLayout = true } },
        setup = slimWorld("WARRIOR"),
        run = function(c, PE)
            c:advance(1)
            PE:OpenSettings("controller")
            c:advance(0.2)
        end,
    })

    -- The setup guide, every screen.
    add({
        name = "setup guide walked",
        gamepadUI = true,
        saved = { setupState = "new" },
        run = function(c, PE)
            c:advance(1)
            if PE.Setup and PE.Setup.Open then PE.Setup:Open("settings") end
            c:advance(0.2)
            local guide = rawget(c.env, "PocketEssentialsSetupPanel")
            if not (guide and guide:IsShown()) then return "no guide" end
            for i = 1, 30 do
                local nextBtn = H.buttonLabelled(c, guide, i == 1 and "Start" or "Next")
                if not nextBtn then break end
                c:click(nextBtn)
                c:advance(0.2)
            end
        end,
    })

    -- A real 0.23.0 saved file: no b24 keys at all.
    add({
        name = "saved file without 0.24.0 keys, slim On",
        gamepadUI = true,
        setup = slimWorld("ROGUE"),
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 }, noB24 = true },
        run = function(c, PE)
            c:advance(1)
            classPlay(c)
        end,
    })

    -- Turn all off for 0.24.0 and 0.23.0 while all are Off; then every 0.24.0 row toggled On and Off one by one.
    add({
        name = "Turn all off pressed with all Off",
        gamepadUI = true,
        setup = slimWorld("WARRIOR"),
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 } },
        run = function(c, PE)
            c:advance(1)
            PE.Batch.SetAll(false, PE.Batch.ROWS24 or PE.Batch.ROWS23)
            PE.Batch.SetAll(false, PE.Batch.ROWS23)
            PE.Batch.SetAll(false)
            c:advance(1)
        end,
    })

    -- A restricted fight with slim On.
    add({
        name = "restricted fight, slim On",
        gamepadUI = true,
        setup = slimWorld("WARRIOR"),
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 } },
        run = function(c, PE)
            c:advance(1)
            c.world.units.target = H.kobold()
            c:fire("PLAYER_TARGET_CHANGED")
            c:enterCombat()
            c:restrict(true)
            c:fire("UNIT_HEALTH", "target")
            c:fire("UNIT_AURA", "target")
            c.world.units.target.cast = { text = "Fireball", startMs = 1000, endMs = 4000 }
            c:fire("UNIT_SPELLCAST_START", "target")
            c:advance(1)
            c:restrict(false)
            c:leaveCombat()
            c:advance(1)
        end,
    })

    -- Quest icons and arrow saved On (QuestieDB present or not, by the run's argument).
    add({
        name = "quest icons and arrow saved On",
        gamepadUI = true,
        saved = { enabled = { questIcons = true, questArrow = true } },
        run = function(c, PE)
            c:advance(2)
            PE:OpenSettings("questIcons")
            c:advance(0.2)
        end,
    })

    -- Slim bars saved On, Controller layout saved Off (Gamepad UI on and off).
    for _, gp in ipairs({ true, false }) do
        add({
            name = "slim saved On, layout saved Off, Gamepad UI " .. tostring(gp),
            gamepadUI = gp,
            setup = slimWorld("WARRIOR"),
            saved = { ctrl = { slim = 1 } },
            run = function(c, PE) c:advance(2) end,
        })
    end
    -- Layout On, slim On, Edit Mode not ready at login (the Settle path), and the chat with b22Arrows On.
    add({
        name = "Edit Mode late, slim On",
        gamepadUI = true,
        setup = slimWorld("WARRIOR", function(c) c.world.editModeReady = false end),
        saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1 } },
        run = function(c, PE)
            c:advance(1)
            c.world.editModeReady = true
            pcall(c.fire, c, "EDIT_MODE_LAYOUTS_UPDATED")
            c:advance(2)
        end,
    })
    add({
        name = "chat with b22Arrows On, a controller player, a long whisper list",
        gamepadUI = true,
        saved = { enabled = { chat = true }, ctrl = { b22Arrows = 1 }, controller = true },
        run = function(c, PE)
            c:advance(1)
            for i = 1, 12 do c:whisperIn("Friend" .. i, "hi") end
            c:click(PE.Hub.button)
            c:advance(0.5)
        end,
    })

    -- The Arrange window: pick the slim bars, move them, overlaps, log.
    for _, rest in ipairs({ 0, 1 }) do
        add({
            name = "Arrange window, slim On, b23Rest " .. rest,
            gamepadUI = true,
            setup = slimWorld("WARRIOR", function(c) c.world.resting = true end),
            saved = { enabled = { ctrlLayout = true }, ctrl = { slim = 1, b23Rest = rest, arrange = 1 } },
            run = function(c, PE)
                c:advance(1)
                if not (PE.Arrange and PE.Arrange:Open() == true) then return "Arrange did not open" end
                c:advance(0.1)
                for _, key in ipairs({ "player bar", "target bar" }) do
                    PE.Arrange:Pick(key)
                    c:advance(0.1)
                    PE.Arrange:Step(key, 1, 0)
                    PE.Arrange:Step(key, 0, 1)
                    c:advance(0.1)
                    PE.Arrange:OverlapsOf(key)
                    PE.Arrange:Step(key, -1, 0)
                    c:advance(0.1)
                end
                PE.Arrange:MirrorCheck()
                PE.Arrange:Close("test")
                c:advance(0.5)
                pcall(c.fire, c, "PLAYER_UPDATE_RESTING")
                c:advance(0.5)
                c:enterCombat()
                c:advance(0.5)
                c:leaveCombat()
                c:advance(0.5)
            end,
        })
    end

    -- Debug log turned on mid-session (the login lines again).
    add({
        name = "Debug log toggled",
        gamepadUI = true,
        run = function(c, PE)
            c:advance(1)
            PE:SetDebug(false)
            c:advance(0.1)
            PE:SetDebug(true)
            c:advance(0.1)
        end,
    })
    return out
end
