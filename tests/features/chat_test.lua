-- Rules for "Chat picker" (Chat.lua), called "Chat from round button" before 0.9.0.
-- Sources: Chat.lua's header and comments; docs/DECISIONS.md, part "Chat" of
-- "Decisions made without the maintainer"; PRD.md goals 3 and 4.
-- Each test names its source in a comment. Fresh client and addon per test.
--
-- Differences from the task brief (the documents win): the picker also lists
-- "Yell" after "Say" (Chat.lua GatherTargets lines 261-262), which the brief
-- left out.
local T = ...
local test, eq, check = T.test, T.eq, T.check

local KNOWN_FAILURES = {
}

local function newChat(setup)
    return T.new({ on = { "chat" }, setup = setup })
end

local function panelOf(c) return rawget(c.env, "PocketEssentialsChatPanel") end

local function walk(c, w, fn, seen)
    seen = seen or {}
    if seen[w] then return end
    seen[w] = true
    fn(w)
    local st = c._state(w)
    for _, ch in ipairs(st.children) do walk(c, ch, fn, seen) end
    if st.scrollChild then walk(c, st.scrollChild, fn, seen) end
end

-- Visible buttons under a frame, in reading order (top to bottom, left to right).
local function visibleButtons(c, top)
    local out, pos = {}, {}
    walk(c, top, function(w)
        if c._state(w).type == "Button" and w:IsVisible() then
            out[#out + 1] = w
            local l, _, t = c._rect(w)
            pos[w] = { l or 0, t or 0 }
        end
    end)
    table.sort(out, function(a, b)
        if math.abs(pos[a][2] - pos[b][2]) > 0.5 then return pos[a][2] > pos[b][2] end
        return pos[a][1] < pos[b][1]
    end)
    return out
end

-- A tap on the round button.
local function tapHub(c, PE)
    c:click(PE.Hub.button)
    c:advance(0.2)
end

-- Opens the picker and returns { targets = {labels}, whispers = {labels}, buttons = {...} }.
local function readPicker(c)
    local panel = panelOf(c)
    check(panel and panel:IsShown(), "the chat window is not open")
    local out = { targets = {}, whispers = {}, kinds = {}, buttons = {} }
    for _, b in ipairs(visibleButtons(c, panel)) do
        out.buttons[#out.buttons + 1] = b
        if b.peChatTarget then
            out.targets[#out.targets + 1] = T.labelOf(b)
            out.kinds[#out.kinds + 1] = b.peChatTarget.chatType
        elseif b.peChatEntry then
            out.whispers[#out.whispers + 1] = T.labelOf(b)
        end
    end
    return out
end

local function openPicker(c, PE)
    tapHub(c, PE)
    return readPicker(c)
end

local function buttonLabelled(c, label)
    for _, b in ipairs(visibleButtons(c, panelOf(c))) do
        if T.labelOf(b) == label then return b end
    end
    error("no visible button labelled " .. label, 2)
end

-- The red number on the round button, or nil.
local function badge(c, PE)
    local hub = PE.Hub.button
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile == "Hub.lua" and rec.parent == hub and rec.frame:IsVisible() then
            for _, r in ipairs(rec.regions) do
                local st = c._state(r)
                if st.type == "FontString" and st.text and st.text ~= "" then return st.text end
            end
        end
    end
    return nil
end

-- The character's saved whisper list (spec 0.15.0 D1: PocketEssentialsCharDB.chatWhispers),
-- or {} when nothing was written yet.
local function whispers(PE)
    local list = type(PE.charDB) == "table" and PE.charDB.chatWhispers
    return type(list) == "table" and list or {}
end

local function savedList(PE)
    local out = {}
    for i, e in ipairs(whispers(PE)) do
        out[i] = { name = e.name, unanswered = e.unanswered }
    end
    return out
end

---------------------------------------------------------------------------
-- Who can be talked to
---------------------------------------------------------------------------

-- Chat.lua GatherTargets lines 261-262: Say and Yell are always there.
test("chat: alone, not grouped, no guild, no channels: only Say and Yell are listed", function()
    local c, PE = newChat()
    local p = openPicker(c, PE)
    eq(p.targets, { "Say", "Yell" })
end)

-- DECISIONS "Chat": "Party shows when grouped"; Chat.lua line 263.
test("chat: Party is listed only when grouped", function()
    local c, PE = newChat(function(c) c.world.group = "party" end)
    eq(openPicker(c, PE).targets, { "Say", "Yell", "Party" })
end)

-- DECISIONS "Chat": "Raid when in a raid"; Chat.lua line 264 (a raid is also a group).
test("chat: Raid is listed only in a raid", function()
    local c, PE = newChat(function(c) c.world.group = "raid" end)
    eq(openPicker(c, PE).targets, { "Say", "Yell", "Party", "Raid" })
    local c2, PE2 = newChat(function(c) c.world.group = "party" end)
    local labels = openPicker(c2, PE2).targets
    for _, l in ipairs(labels) do check(l ~= "Raid", "Raid listed in a party") end
end)

-- Chat.lua line 265.
test("chat: Guild is listed only in a guild", function()
    local c, PE = newChat(function(c) c.world.guild = "Pocket Guild" end)
    eq(openPicker(c, PE).targets, { "Say", "Yell", "Guild" })
end)

-- Chat.lua GatherTargets lines 266-277: joined channels last, with their number; disabled ones left out.
test("chat: joined channels come after the others, numbered, and disabled ones are left out", function()
    local c, PE = newChat(function(c)
        c.world.group, c.world.guild = "raid", "Pocket Guild"
        c.world.channels = {
            { id = 1, name = "General - Elwynn Forest" },
            { id = 2, name = "Trade - City", disabled = true },
            { id = 4, name = "LookingForGroup" },
        }
    end)
    eq(openPicker(c, PE).targets,
        { "Say", "Yell", "Party", "Raid", "Guild", "1. General - Elwynn Forest", "4. LookingForGroup" })
end)

-- DECISIONS "Chat": "Instance and Officer chat are not in the picker."
test("chat: no Instance or Officer chat, even in an instance, a raid and a guild", function()
    local c, PE = newChat(function(c)
        c.world.group, c.world.guild, c.world.instance = "raid", "Pocket Guild", true
    end)
    local p = openPicker(c, PE)
    local allowed = { SAY = true, YELL = true, PARTY = true, RAID = true, GUILD = true, CHANNEL = true }
    for i, kind in ipairs(p.kinds) do
        check(allowed[kind], "unexpected chat type in the picker: " .. tostring(kind))
        check(not p.targets[i]:find("Instance") and not p.targets[i]:find("Officer"), "listed: " .. p.targets[i])
    end
    eq(p.targets, { "Say", "Yell", "Party", "Raid", "Guild" })
end)

---------------------------------------------------------------------------
-- Whisperers
---------------------------------------------------------------------------

-- DECISIONS "Chat" and Chat.lua line 54: newest first.
test("chat: whisperers are listed newest first", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    c:whisperIn("Cy", "hi")
    eq(openPicker(c, PE).whispers, { "Cy", "Bob", "Ann" })
    eq(savedList(PE), { { name = "Cy", unanswered = true }, { name = "Bob", unanswered = true },
        { name = "Ann", unanswered = true } })
end)

-- DECISIONS "Chat": "Six whisperers are remembered; a seventh pushes out the oldest."
test("chat: a seventh whisperer pushes out the oldest", function()
    local c, PE = newChat()
    for i = 1, 7 do c:whisperIn("W" .. i, "hi") end
    eq(openPicker(c, PE).whispers, { "W7", "W6", "W5", "W4", "W3", "W2" })
    eq(#whispers(PE), 6)
    eq(badge(c, PE), "6", "the badge counts only the six that have buttons")
end)

-- Chat.lua Touch lines 127-140: "that person moves to the top of the list".
test("chat: a repeat whisperer moves to the front without being listed twice", function()
    local c, PE = newChat()
    c:whisperIn("W1", "hi")
    c:whisperIn("W2", "hi")
    c:whisperIn("W3", "hi")
    c:whisperIn("W1", "again")
    eq(openPicker(c, PE).whispers, { "W1", "W3", "W2" })
    eq(#whispers(PE), 3)
    eq(badge(c, PE), "3")
end)

-- Chat.lua CleanName lines 146-157: the short form on our own realm; the full address is kept.
test("chat: a whisperer on our realm shows by short name, another realm by full name", function()
    local c, PE = newChat()
    c:whisperIn("Thrall-Camelot", "hi")
    c:whisperIn("Jaina-Otherrealm", "hi")
    eq(openPicker(c, PE).whispers, { "Jaina-Otherrealm", "Thrall" })
    c:whisperOut("Thrall-Camelot", "hello")  -- our reply is matched to the same person
    eq(#whispers(PE), 2)
end)

---------------------------------------------------------------------------
-- The badge and "Clear marks"
---------------------------------------------------------------------------

-- Chat.lua UpdateBadge; Hub:SetBadge: "1" on an incoming whisper.
test("chat: an incoming whisper puts its count on the round button", function()
    local c, PE = newChat()
    eq(badge(c, PE), nil, "no badge before any whisper")
    c:whisperIn("Ann", "hi")
    eq(badge(c, PE), "1")
    c:whisperIn("Bob", "hi")
    eq(badge(c, PE), "2")
end)

-- Chat.lua Touch: "not incoming: we whispered them (that answers them)".
test("chat: replying to a person clears that person's mark and the badge", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    c:whisperOut("Ann", "on my way")
    eq(badge(c, PE), "1")
    eq(savedList(PE), { { name = "Ann", unanswered = false }, { name = "Bob", unanswered = true } })
    c:whisperOut("Bob", "hello")
    eq(badge(c, PE), nil)
end)

-- DECISIONS "Chat": 'A "Clear marks" button was added so the unanswered badge cannot get stuck.'
test("chat: Clear marks clears every mark and the badge, and keeps the whisperers", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    local p = openPicker(c, PE)
    eq(p.whispers, { "Bob", "Ann" })
    eq(badge(c, PE), "2")
    c:click(buttonLabelled(c, "Clear marks"))
    c:advance(0.2)
    eq(badge(c, PE), nil)
    eq(savedList(PE), { { name = "Bob", unanswered = false }, { name = "Ann", unanswered = false } })
    eq(readPicker(c).whispers, { "Bob", "Ann" })
    -- Spec 0.9.0 "Chat window": Clear marks is always the last chip while names are listed.
    check(buttonLabelled(c, "Clear marks"), "Clear marks went away while names are listed")
end)

-- DECISIONS "Chat": "A whisper arriving while the picker is open updates the badge only".
test("chat: a whisper arriving while the picker is open changes the badge but not the buttons until reopened", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    local p = openPicker(c, PE)
    eq(p.whispers, { "Ann" })
    eq(badge(c, PE), "1")
    c:whisperIn("Bob", "hi")
    c:advance(0.5)
    eq(badge(c, PE), "2", "the badge changed")
    eq(readPicker(c).whispers, { "Ann" }, "the buttons did not")
    tapHub(c, PE)   -- closes it
    check(not panelOf(c):IsShown(), "the second tap should close the window")
    tapHub(c, PE)   -- reopens it
    eq(readPicker(c).whispers, { "Bob", "Ann" })
end)

---------------------------------------------------------------------------
-- Chat lockdown and the feature switch
---------------------------------------------------------------------------

-- Chat.lua lines 25-32 and OnWhisper line 162: "while ... InChatMessagingLockdown() is true nothing is tracked".
test("chat: during chat lockdown nothing is recorded and nothing errors", function()
    local c, PE = newChat()
    c.world.chatLockdown = true
    c:whisperIn("Ann", "hi")
    c:whisperOut("Bob", "hello")
    c:advance(0.5)
    eq(whispers(PE), {})
    eq(badge(c, PE), nil)
    c:assertClean("lockdown")
    -- and it records again once the lockdown ends
    c.world.chatLockdown = false
    c:whisperIn("Cy", "hi")
    eq(savedList(PE), { { name = "Cy", unanswered = true } })
end)

-- Chat.lua header: "only while the feature is on"; PRD goal 3 (nothing runs while a feature is off).
test("chat: with the feature off, whispers are not recorded and no whisper event is registered", function()
    local c, PE = T.new({})
    c:whisperIn("Ann", "hi")
    eq(whispers(PE), {})
    eq(badge(c, PE), nil)
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then
            check(not rec.events.CHAT_MSG_WHISPER and not rec.events.CHAT_MSG_WHISPER_INFORM,
                rec.addonFile .. " listens for whispers with chat off")
        end
    end
end)

---------------------------------------------------------------------------
-- A tap on a target
---------------------------------------------------------------------------

-- The chat calls, in order, as (name, arguments).
local function chatCalls(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if call.name:find("^ChatFrame") then out[#out + 1] = call end
    end
    return out
end

-- Chat.lua TargetClicked: with the Gamepad UI on, the game refuses the chat box's controller focus
-- to addons during a fight (Blizzard_GamepadSharedUtility/FrameControlsManager.lua FrameShown), so
-- a tap in combat opens nothing and says why.
test("chat: a tap during a fight does not open the chat box, and says so", function()
    local c, PE = newChat()
    openPicker(c, PE)
    c:enterCombat()
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    eq(#chatCalls(c), 0, "the chat box was touched in combat")
    local said = false
    for _, line in ipairs(T.chatLines(c)) do
        if line:find("Not during a fight", 1, true) then said = true end
    end
    check(said, "no chat line explains why nothing opened")
    c:leaveCombat()
end)

-- Chat.lua TargetClicked, Core.lua PE:CombatRestricted. 0.0.7 on the device: the block came with
-- no fight going by InCombatLockdown. Blizzard's check is the "Combat" addon restriction
-- (Blizzard_GamepadSmartNavigation/SecureHelper.lua IsSecureOrOutOfCombatRestriction).
test("chat: a tap while the game's combat restriction is active opens nothing, even with no lockdown", function()
    local c, PE = newChat()
    openPicker(c, PE)
    c.world.combatRestricted = true
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    eq(#chatCalls(c), 0, "the chat box was touched under the combat restriction")
    c.world.combatRestricted = false
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    check(#chatCalls(c) > 0, "the chat box did not open once the restriction was over")
end)

-- Chat.lua OpenChatTo, Gamepad UI on. Pocket Probe on the device (docs/errorLogs/PocketProbe.lua,
-- 2026-11-17): an addon opening the chat box is blocked in Blizzard's controller code and the game
-- then forbids its own controller actions until a reload; setting the chat type on the closed box
-- is allowed. So the tap sets the type and never calls OpenChat.
test("chat: with the Gamepad UI on, a tap sets the chat type and never opens the chat box", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    local names = {}
    for _, call in ipairs(chatCalls(c)) do names[#names + 1] = call.name end
    eq(names, { "ChatFrame1EditBox:SetChatType" })
    eq(chatCalls(c)[1].args[1], "SAY")
    local said = false
    for _, line in ipairs(T.chatLines(c)) do
        if line:find("Chat is set to Say. Press A to type.", 1, true) then said = true end
    end
    check(said, "no chat line tells the player how to open chat: " .. table.concat(T.chatLines(c), " / "))
end)

-- Chat.lua TypeKeyArm / TypeKeyDisarm: the A button is lent to the game's own OPENCHAT binding
-- (an addon may not open the chat box; the game's binding may), and given back when chat opens.
test("chat: with the Gamepad UI on, the A button is lent to the game's open-chat binding and given back", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    local owner = rawget(c.env, "PocketEssentialsChatKeyOwner")
    local function bound() local b = c._state(owner).bindings return b and b.PAD1 or nil end
    eq(bound(), nil, "before any tap")
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    eq(bound(), "command:OPENCHAT")
    c.env.ChatFrameUtil.OpenChat(nil) -- the player's press runs the game's binding
    eq(bound(), nil, "after chat opened")
    c.closeChat()
    -- and by itself when the time is up
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    eq(bound(), "command:OPENCHAT")
    c:advance(13)
    eq(bound(), nil, "after 12 seconds")
    -- and when a fight starts
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    c:enterCombat()
    eq(bound(), nil, "when a fight starts")
    c:leaveCombat()
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

-- Chat.lua TypeKeyArm / TypeKeyDisarm: the on-screen "Press A to type" prompt is tied to the lending.
local function promptLines(c)
    local lines, frame = {}, nil
    for _, ch in ipairs(c._state(c.env.UIParent).children) do
        local shown = false
        for _, r in ipairs(c._state(ch).regions) do
            local t = c._state(r).type == "FontString" and r:GetText()
            if t == "Press A to type" then shown = true end
        end
        if shown then
            frame = ch
            for _, r in ipairs(c._state(ch).regions) do
                if c._state(r).type == "FontString" then lines[#lines + 1] = r:GetText() end
            end
        end
    end
    return frame, lines
end
local function promptShown(c)
    local f = promptLines(c)
    return f ~= nil and f:IsShown()
end
local function tapLabel(c, PE, label)
    openPicker(c, PE)
    c:click(buttonLabelled(c, label))
end

test("chat: prompt: with the Gamepad UI on, a tap shows 'Press A to type' naming the target", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    check(not promptShown(c), "shown before any tap")
    tapLabel(c, PE, "Say")
    check(promptShown(c), "not shown after a tap")
    local f, lines = promptLines(c)
    eq(lines, { "Press A to type", "Chat is set to Say" })
    eq(c._state(f).mouse, false)
    eq(c._state(f).strata, "HIGH")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

-- Spec 0.15.0 D5: "Chat is set to a whisper to <name>."
test("chat: prompt: a whisper prompt names who the whisper is to", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    c:fire("CHAT_MSG_WHISPER", "hello", "Bobby-Realm", "", "", "Bobby-Realm", "", 0, 0, "", 0, 1, "guid")
    openPicker(c, PE)
    local btn
    for _, b in ipairs(visibleButtons(c, panelOf(c))) do
        if b.peChatEntry then btn = b break end
    end
    check(btn, "no whisper button")
    c:click(btn)
    local _, lines = promptLines(c)
    eq(lines[2], "Chat is set to a whisper to Bobby-Realm")
    local said = false
    for _, line in ipairs(T.chatLines(c)) do
        if line == "Chat is set to a whisper to Bobby-Realm. Press A to type." then said = true end
    end
    check(said, "the chat line does not name the whisper: " .. table.concat(T.chatLines(c), " / "))
end)

test("chat: prompt: no prompt when the A button could not be lent (in a fight)", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    openPicker(c, PE)
    c:enterCombat()
    c:click(buttonLabelled(c, "Say"))
    check(not promptShown(c), "shown although the button was not lent")
    c:leaveCombat()
end)

test("chat: prompt: hidden when chat opens, after 12 seconds, when a fight starts, and on switch-off", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    tapLabel(c, PE, "Say")
    check(promptShown(c))
    c.env.ChatFrameUtil.OpenChat(nil)
    check(not promptShown(c), "still shown after chat opened")
    c.closeChat()
    tapLabel(c, PE, "Say")
    check(promptShown(c))
    c:advance(13)
    check(not promptShown(c), "still shown after 12 seconds")
    tapLabel(c, PE, "Say")
    check(promptShown(c))
    c:enterCombat()
    check(not promptShown(c), "still shown when a fight started")
    c:leaveCombat()
    tapLabel(c, PE, "Say")
    check(promptShown(c))
    PE:SetModuleEnabled("chat", false)
    check(not promptShown(c), "still shown after switch-off")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat: prompt: a second tap replaces the text and restarts the 12 seconds", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    tapLabel(c, PE, "Say")
    c:advance(8)
    tapLabel(c, PE, "Yell")
    local _, lines = promptLines(c)
    eq(lines[2], "Chat is set to Yell")
    c:advance(8) -- 16 s after the first tap, 8 after the second
    check(promptShown(c), "hidden by the first tap's timer")
    c:advance(5)
    check(not promptShown(c), "still shown 13 s after the second tap")
end)

test("chat: prompt: with the Gamepad UI off, a tap shows no prompt", function()
    local c = T.new({ on = { "chat" }, gamepadUI = false })
    local PE = c.PE
    tapLabel(c, PE, "Say")
    check(not promptShown(c), "prompt shown with the Gamepad UI off")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat: prompt: its parent is UIParent", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    tapLabel(c, PE, "Say")
    local f = promptLines(c)
    check(f ~= nil, "no prompt frame")
    check(f:GetParent() == c.env.UIParent, "parent is not UIParent")
end)

test("chat: prompt: no frame made by Chat.lua has an OnUpdate script", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    local owner = rawget(c.env, "PocketEssentialsChatKeyOwner")
    tapLabel(c, PE, "Say")
    local f = promptLines(c)
    check(f ~= nil, "no prompt frame")
    check(f:GetScript("OnUpdate") == nil, "prompt has OnUpdate while up")
    check(owner:GetScript("OnUpdate") == nil, "key owner has OnUpdate while up")
    c:advance(13)
    check(not promptShown(c), "prompt still up")
    check(f:GetScript("OnUpdate") == nil, "prompt has OnUpdate after hiding")
    check(owner:GetScript("OnUpdate") == nil, "key owner has OnUpdate after hiding")
end)

-- 0.30.4 (spec 2026-12-21-0.30.4-experimental-switch-and-fight-picks.md §3): a tap during a
-- fight sets nothing; it says to try again after the fight.
test("chat: with the Gamepad UI on, a tap during a fight sets no chat type", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    openPicker(c, PE)
    c:enterCombat()
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    eq(#chatCalls(c), 0)
    c:leaveCombat()
end)

-- Chat.lua OpenChatTo: choose the box, open it with OpenChat(nil, frame), then set the
-- type and call UpdateHeader; nothing typed into the box.
test("chat: tapping Say opens the chat box set to Say", function()
    local c, PE = newChat()
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    local calls = chatCalls(c)
    eq({ calls[1].name, calls[2].name, calls[3].name },
        { "ChatFrameUtil.OpenChat", "ChatFrame1EditBox:SetChatType", "ChatFrame1EditBox:UpdateHeader" })
    eq(#calls, 3)
    eq(calls[1].args[1], nil, "no text is pushed into the box")
    check(calls[1].args[2] == c.chatFrame, "the box is opened on the main chat frame")
    eq(calls[2].args[1], "SAY")
    eq(c.chatBox.chatType, "SAY")
    check(c.editBox:IsShown(), "the chat box is not open")
    check(not panelOf(c):IsShown(), "the picker did not close after a tap")
end)

test("chat: tapping Party opens the chat box set to Party", function()
    local c, PE = newChat(function(c) c.world.group = "party" end)
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Party"))
    eq(c.chatBox.chatType, "PARTY")
    eq(#c:callsTo("ChatFrame1EditBox:SetChatType"), 1)
    eq(c:callsTo("ChatFrame1EditBox:SetChatType")[1].args[1], "PARTY")
end)

test("chat: tapping a channel opens the chat box set to that channel number", function()
    local c, PE = newChat(function(c) c.world.channels = { { id = 1, name = "General - Elwynn Forest" } } end)
    openPicker(c, PE)
    c:click(buttonLabelled(c, "1. General - Elwynn Forest"))
    local target = c:callsTo("ChatFrame1EditBox:SetChannelTarget")
    eq(#target, 1)
    eq(target[1].args[1], 1)
    eq(c:callsTo("ChatFrame1EditBox:SetChatType")[1].args[1], "CHANNEL")
    eq(c.chatBox.channelTarget, 1)
end)

-- Spec 0.15.0 D3: a tapped channel that is gone (left a city, channel numbers shifted) is not
-- used; the window redraws with what is there now and says so.
test("chat: a channel that is gone since the window was drawn is not used, and the window redraws", function()
    local c, PE = newChat(function(c)
        c.world.channels = { { id = 1, name = "General" }, { id = 2, name = "Trade" } }
    end)
    openPicker(c, PE)
    local trade = buttonLabelled(c, "2. Trade")
    c.world.channels = { { id = 1, name = "General" } }   -- left the city
    c:click(trade)
    eq(chatCalls(c), {}, "the chat box was pointed at a channel that is gone")
    check(panelOf(c):IsShown(), "the window closed")
    eq(readPicker(c).targets, { "Say", "Yell", "1. General" })
    eq(T.chatLines(c), { "That channel is gone." })
end)

test("chat: a channel whose number now names another channel is not used", function()
    local c, PE = newChat(function(c)
        c.world.channels = { { id = 1, name = "General" }, { id = 2, name = "Trade" } }
    end)
    openPicker(c, PE)
    local trade = buttonLabelled(c, "2. Trade")
    c.world.channels = { { id = 1, name = "General" }, { id = 2, name = "LookingForGroup" } }
    c:click(trade)
    eq(chatCalls(c), {})
    eq(readPicker(c).targets, { "Say", "Yell", "1. General", "2. LookingForGroup" })
    eq(T.chatLines(c), { "That channel is gone." })
end)

test("chat: Party after leaving the group is not used", function()
    local c, PE = newChat(function(c) c.world.group = "party" end)
    openPicker(c, PE)
    local party = buttonLabelled(c, "Party")
    c.world.group = "none"
    c:click(party)
    eq(chatCalls(c), {})
    eq(readPicker(c).targets, { "Say", "Yell" })
    eq(T.chatLines(c), { "That channel is gone." })
end)

test("chat: a channel still there is used as before", function()
    local c, PE = newChat(function(c)
        c.world.channels = { { id = 1, name = "General" }, { id = 2, name = "Trade" } }
    end)
    openPicker(c, PE)
    c:click(buttonLabelled(c, "2. Trade"))
    eq(c.chatBox.channelTarget, 2)
    check(not panelOf(c):IsShown(), "the picker did not close after a tap")
    eq(T.chatLines(c), {})
end)

-- Chat.lua TargetClicked: a whisper button addresses the sender exactly as the game delivered it.
test("chat: tapping a whisperer opens the chat box set to a whisper to that person's full name", function()
    local c, PE = newChat()
    c:whisperIn("Thrall-Camelot", "hello")
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Thrall"))
    local tell = c:callsTo("ChatFrame1EditBox:SetTellTarget")
    eq(#tell, 1)
    eq(tell[1].args[1], "Thrall-Camelot")
    eq(c:callsTo("ChatFrame1EditBox:SetChatType")[1].args[1], "WHISPER")
    eq(c.chatBox.tellTarget, "Thrall-Camelot")
    eq(c.chatBox.chatType, "WHISPER")
    check(not panelOf(c):IsShown(), "the picker did not close after a tap")
end)


---------------------------------------------------------------------------
-- After a reload, Battle.net, self
---------------------------------------------------------------------------

-- Chat.lua OnEnable line 594 (UpdateBadge) and CleanList lines 76-92.
test("chat: saved unanswered whispers show the badge when chat is enabled at login", function()
    local saved = { version = 1, enabled = { chat = true }, ui = { size = "medium", hubPos = "LEFT" }, errors = {} }
    local savedChar = { chatWhispers = {
        { name = "Ann", target = "Ann", unanswered = true, time = 1 },
        { name = "Bob", target = "Bob", unanswered = false, time = 2 },
        { name = "Cy", target = "Cy-Realm", unanswered = true, time = 3 },
    } }
    local c, PE = T.new({ saved = saved, savedChar = savedChar })
    eq(badge(c, PE), "2")
    eq(openPicker(c, PE).whispers, { "Ann", "Bob", "Cy" })
end)

test("chat: a saved list longer than six, with Battle.net or damaged entries, is cleaned at login", function()
    local list = { { name = "A1", target = "A1", unanswered = true, time = 1 }, { bn = true, name = "BN", unanswered = true },
        { name = "", unanswered = true }, "junk" }
    for i = 2, 8 do list[#list + 1] = { name = "A" .. i, target = "A" .. i, unanswered = true, time = i } end
    local saved = { version = 1, enabled = { chat = true }, ui = { size = "medium", hubPos = "LEFT" }, errors = {} }
    local c, PE = T.new({ saved = saved, savedChar = { chatWhispers = list } })
    eq(openPicker(c, PE).whispers, { "A1", "A2", "A3", "A4", "A5", "A6" })
    eq(badge(c, PE), "6")
end)

-- Spec 0.15.0 D1: the whisper list belongs to the character, in PocketEssentialsCharDB,
-- not the account-wide file players send with the debug log.
test("chat: whispers are saved in the character's own file, not the shared one", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    eq(savedList(PE), { { name = "Ann", unanswered = true } })
    check(rawget(c.env, "PocketEssentialsCharDB").chatWhispers == PE.charDB.chatWhispers, "not in PocketEssentialsCharDB")
    eq(rawget(c.env, "PocketEssentialsDB").options.chat.whispers, nil, "a name went into the shared file")
end)

test("chat: an alt does not see the main's whisperers", function()
    local main, PEmain = newChat()
    main:whisperIn("Ann", "hi")
    local shared = rawget(main.env, "PocketEssentialsDB")
    -- The alt logs in with the same account file and its own (empty) character file.
    local alt, PEalt = T.new({ saved = shared, savedChar = {} })
    eq(openPicker(alt, PEalt).whispers, {})
    eq(badge(alt, PEalt), nil)
end)

test("chat: an old shared whisper list is removed at login and not shown", function()
    local saved = { version = 1, enabled = { chat = true }, ui = { size = "medium", hubPos = "LEFT" }, errors = {},
        options = { chat = { scale = 100, whispers = {
            { name = "Ann", target = "Ann", unanswered = true, time = 1 },
        } } } }
    local c, PE = T.new({ saved = saved })
    eq(rawget(c.env, "PocketEssentialsDB").options.chat.whispers, nil, "the old list is still in the shared file")
    eq(openPicker(c, PE).whispers, {})
    eq(badge(c, PE), nil)
    -- With the feature off the old list goes too.
    local saved2 = { version = 1, enabled = {}, ui = { size = "medium", hubPos = "LEFT" }, errors = {},
        options = { chat = { whispers = { { name = "Bob", target = "Bob", unanswered = true, time = 1 } } } } }
    local c2 = T.new({ saved = saved2 })
    eq(rawget(c2.env, "PocketEssentialsDB").options.chat.whispers, nil, "the old list stayed with chat off")
end)

-- 0.30.3 (spec 2026-12-21-battle-net-whispers.md): the two character-whisper events and the two
-- Battle.net ones, nothing else.
test("chat: the character and the Battle.net whisper events are listened for", function()
    local c, PE = newChat()
    local listened = {}
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then
            for e in pairs(rec.events) do
                if e:find("WHISPER") or e:find("BN_") then listened[e] = true end
            end
        end
    end
    eq(listened, { CHAT_MSG_WHISPER = true, CHAT_MSG_WHISPER_INFORM = true,
        CHAT_MSG_BN_WHISPER = true, CHAT_MSG_BN_WHISPER_INFORM = true })
end)

---------------------------------------------------------------------------
-- 0.30.3: Battle.net whispers (spec 2026-12-21-battle-net-whispers.md)
---------------------------------------------------------------------------

local function bnChat(friends)
    return newChat(function(c) c.world.social.bnet = friends or { { battleTag = "Tim#1234", token = "|Kq7|k" } } end)
end

local BNLABEL = "|Kq7|k |cff82c5ffBN|r"

test("chat 0.30.3: a Battle.net whisper lists the friend, marked, with the badge; the BattleTag is saved, never the token", function()
    local c, PE = bnChat()
    c:whisperIn("Ann", "hi")
    c:bnWhisperIn(1)
    eq(openPicker(c, PE).whispers, { BNLABEL, "Ann" })
    eq(badge(c, PE), "2")
    local e = whispers(PE)[1]
    eq(e.bn, true)
    eq(e.battleTag, "Tim#1234")
    eq(e.name, "Tim#1234")
    eq(e.unanswered, true)
    for _, entry in ipairs(whispers(PE)) do
        for k, v in pairs(entry) do
            check(not tostring(v):find("|K", 1, true), "a token was saved in " .. k)
        end
    end
end)

test("chat 0.30.3: tapping a Battle.net friend sets a Battle.net whisper to the friend's token", function()
    local c, PE = bnChat()
    c:bnWhisperIn(1)
    openPicker(c, PE)
    c:click(buttonLabelled(c, BNLABEL))
    eq(c:callsTo("ChatFrame1EditBox:SetTellTarget")[1].args[1], "|Kq7|k")
    eq(c:callsTo("ChatFrame1EditBox:SetChatType")[1].args[1], "BN_WHISPER")
    eq(c.chatBox.chatType, "BN_WHISPER")
    check(not panelOf(c):IsShown(), "the picker did not close after a tap")
    eq(#PE.errors, 0)
end)

test("chat 0.30.3: a reply to a Battle.net friend clears the mark; the same friend is listed once", function()
    local c, PE = bnChat()
    c:bnWhisperIn(1)
    c:bnWhisperIn(1)
    c:bnWhisperOut(1)
    eq(#whispers(PE), 1)
    eq(whispers(PE)[1].unanswered, false)
    eq(badge(c, PE), nil)
end)

test("chat 0.30.3: after a reload a saved Battle.net friend is found again by BattleTag, with this login's token", function()
    local saved = { version = 1, enabled = { chat = true }, ui = { size = "medium", hubPos = "LEFT" }, errors = {} }
    local savedChar = { chatWhispers = { { bn = true, battleTag = "Tim#1234", name = "Tim#1234", unanswered = true, time = 5 } } }
    local c, PE = T.new({ saved = saved, savedChar = savedChar, setup = function(cl)
        cl.world.social.bnet = { { battleTag = "Other#1", token = "|Kq1|k" }, { battleTag = "tim#1234", token = "|Kq99|k" } }
    end })
    eq(badge(c, PE), "1")
    eq(openPicker(c, PE).whispers, { "|Kq99|k |cff82c5ffBN|r" })
    c:click(buttonLabelled(c, "|Kq99|k |cff82c5ffBN|r"))
    eq(c.chatBox.tellTarget, "|Kq99|k")
    eq(c.chatBox.chatType, "BN_WHISPER")
end)

test("chat 0.30.3: a saved friend no longer on the friends list is greyed and a tap says so, addressing nobody", function()
    local saved = { version = 1, enabled = { chat = true }, ui = { size = "medium", hubPos = "LEFT" }, errors = {} }
    local savedChar = { chatWhispers = { { bn = true, battleTag = "Gone#42", name = "Gone#42", unanswered = false, time = 5 } } }
    local c, PE = T.new({ saved = saved, savedChar = savedChar })
    local label = "Gone |cff82c5ffBN|r"
    eq(openPicker(c, PE).whispers, { label })
    local btn = buttonLabelled(c, label)
    eq(btn.peStyle, "disabled")
    c:click(btn)
    eq(#c:callsTo("ChatFrame1EditBox:SetTellTarget"), 0)
    eq(#c:callsTo("ChatFrame1EditBox:SetChatType"), 0)
    local said = false
    for _, line in ipairs(T.chatLines(c)) do
        if line:find("That Battle.net friend cannot be reached right now", 1, true) then said = true end
    end
    check(said, table.concat(T.chatLines(c), " / "))
    eq(#PE.errors, 0)
end)

test("chat 0.30.3: Battle.net not connected: saved friends are greyed, no error", function()
    local saved = { version = 1, enabled = { chat = true }, ui = { size = "medium", hubPos = "LEFT" }, errors = {} }
    local savedChar = { chatWhispers = { { bn = true, battleTag = "Tim#1234", name = "Tim#1234", unanswered = false, time = 5 } } }
    local c, PE = T.new({ saved = saved, savedChar = savedChar, setup = function(cl)
        cl.world.social.bnet = { { battleTag = "Tim#1234", token = "|Kq7|k" } }
        cl.world.social.bnConnected = false
    end })
    eq(openPicker(c, PE).whispers, { "Tim |cff82c5ffBN|r" })
    eq(#PE.errors, 0)
end)

test("chat 0.30.3: a Battle.net whisper with a secret sender ID is skipped", function()
    local c, PE = bnChat()
    c:bnWhisperIn(1, "hi", { secretID = true })
    eq(#whispers(PE), 0)
    eq(#PE.errors, 0)
end)

test("chat 0.30.3: Clear marks clears a Battle.net friend's mark and keeps the friend", function()
    local c, PE = bnChat()
    c:bnWhisperIn(1)
    eq(badge(c, PE), "1")
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Clear marks"))
    eq(badge(c, PE), nil)
    eq(#whispers(PE), 1)
    eq(whispers(PE)[1].unanswered, false)
end)

test("chat 0.30.4: a Battle.net pick in a fight (Gamepad UI) is refused; nothing lent after the fight", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true, setup = function(cl)
        cl.world.social.bnet = { { battleTag = "Tim#1234", token = "|Kq7|k" } }
    end })
    local PE = c.PE
    c:bnWhisperIn(1)
    openPicker(c, PE)
    c:enterCombat()
    c:click(buttonLabelled(c, BNLABEL))
    eq(#c:callsTo("ChatFrame1EditBox:SetTellTarget"), 0, "a friend was set in the fight")
    local owner = rawget(c.env, "PocketEssentialsChatKeyOwner")
    c:leaveCombat()
    c:advance(2)
    eq(c._state(owner).bindings, nil, "A lent after the fight")
    eq(#PE.errors, 0)
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.30.3: the Debug log holds no BattleTag, token or text for Battle.net whispers", function()
    local c, PE = bnChat()
    PE:SetDebug(true)
    -- 0.31.0: the pick's own line needs Chat trace On.
    PE.modules.chat.opts.c28Trace = 1
    PE.Chat.RowsChanged()
    c:bnWhisperIn(1, "secret words")
    openPicker(c, PE)
    c:click(buttonLabelled(c, BNLABEL))
    local all = table.concat(rawget(c.env, "PocketEssentialsDB").debug.lines, "\n")
    check(all:find("Battle.net whisper noted (incoming)", 1, true), "no noted line")
    check(all:find("picked a whisper, ", 1, true), "no picked line")
    for _, bad in ipairs({ "Tim", "|Kq7", "secret words" }) do
        check(not all:find(bad, 1, true), "the Debug log holds " .. bad)
    end
end)

-- The debug log's lines for one feature, without the time and the feature's name.
local function debugLines(c, key)
    local out = {}
    local prefix = " " .. key .. ": "
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        local at = line:find(prefix, 1, true)
        if at and at <= 14 then out[#out + 1] = line:sub(at + #prefix) end
    end
    return out
end

-- Spec 2026-11-17-debug-log, "Rules for every line": no names of players and no chat text; a
-- whisper target is written as "whisper".
test("debug log: a whisper and a tap on its button are written without the name or the text", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    -- 0.31.0: the pick's own line needs Chat trace On.
    PE.modules.chat.opts.c28Trace = 1
    PE.Chat.RowsChanged()
    c:whisperIn("Zugzug-Camelot", "meet me at the bank")
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Zugzug"))
    c:advance(0.2)
    local lines = debugLines(c, "chat")
    local noted, tapped = false, false
    for _, line in ipairs(lines) do
        if line == "whisper noted (incoming)" then noted = true end
        if line:find("^picked a whisper, ") then tapped = true end
    end
    check(noted and tapped, "missing whisper lines: " .. table.concat(lines, " / "))
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not line:lower():find("zugzug", 1, true), "a player's name is in the log: " .. line)
        check(not line:find("bank", 1, true), "chat text is in the log: " .. line)
    end
end)

-- Spec 2026-11-17-debug-log, row "Chat buttons": picker opened, the kind of target tapped, chat
-- box opened or not. 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): the window's opening is one
-- line with what it drew (a redraw writes none); a pick writes the typing line lines, and its own
-- line only with Chat trace On.
test("debug log: opening the picker and tapping Say writes the counts and whose typing line it is", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    openPicker(c, PE)
    c:whisperIn("Ann", "hi") -- the open window is drawn again: no second line
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    eq(debugLines(c, "chat"), {
        "picker opened: 2 targets, 0 whisper entries, 0 marked, quick messages off",
        "whisper noted (incoming)",
        "typing line: box=ChatFrame1 \"General\" docked=y minimized=n bar=n ownerShown=y boxShown=n boxVisible=n style=classic"
            .. " last=none ui=n cf=none why=pick",
        "typing line at: box 27,61 440x32 TOPLEFT>ChatFrame1.BOTTOMLEFT -5,-2 | owner 32,95 430x180 | main 32,95 430x180"
            .. " | active=none selected=ChatFrame1 dock=ChatFrame1",
    })
    PE.modules.chat.opts.c28Trace = 1
    PE.Chat.RowsChanged()
    c:advance(20)
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    local lines = debugLines(c, "chat")
    eq(lines[#lines], "picked Say, box already open yes, A lent no, box=ChatFrame1 dock=ChatFrame1")
end)


---------------------------------------------------------------------------
-- Spec 2026-11-17-post-0.0.9-batch, section 3: "Chat text size" (Chat.lua, Settings.lua).
---------------------------------------------------------------------------

local function settingsOf(c) return rawget(c.env, "PocketEssentialsSettingsPanel") end

-- Opens the settings window on its Chat tab and returns a button with that label (any, shown or scrolled away).
local function settingsButton(c, PE, label)
    PE:OpenSettings("chat")
    c:advance(0.2)
    local found
    walk(c, settingsOf(c), function(w)
        if not found and c._state(w).type == "Button" and T.labelOf(w) == label then found = w end
    end)
    return found
end

-- Every text drawn in the settings window.
local function settingsTexts(c)
    local out = {}
    walk(c, settingsOf(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.text and st.text ~= "" then out[#out + 1] = st.text end
        end
    end)
    return out
end

local function hasText(c, text)
    for _, t in ipairs(settingsTexts(c)) do if t == text then return true end end
    return false
end

local function sizeCalls(c)
    local out = {}
    for _, call in ipairs(c.calls) do
        if call.name == "SetChatWindowSize" then out[#out + 1] = call.args[1] .. "=" .. call.args[2] end
    end
    return out
end

local function setAllTo(c, size)
    for _, f in ipairs(c.chatWindows) do f:SetFont("Fonts\\ARIALN.TTF", size, "") end
end

local function mainSize(c) return (select(2, c.chatFrame:GetFont())) end

-- A shown settings button with that label, without opening or redrawing anything.
local function shownButton(c, label)
    local found
    walk(c, settingsOf(c), function(w)
        local st = c._state(w)
        if not found and st.type == "Button" and st.shown and T.labelOf(w) == label then found = w end
    end)
    return found
end

-- The stepper's number: the one shown text that sits between "-" and
-- "+" on their line (spec 2026-11-17-0.4.0, Rulings). nil when there is none.
local function stepperText(c)
    local smaller, bigger = shownButton(c, "-"), shownButton(c, "+")
    if not (smaller and bigger) then return nil end
    local _, sr, st, sb = c._rect(smaller)
    local bl = c._rect(bigger)
    local found, count = nil, 0
    walk(c, settingsOf(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local rs = c._state(r)
            if rs.type == "FontString" and rs.shown and rs.text and rs.text ~= "" and rs.text ~= "text size" then
                local l, rr, t = c._rect(r)
                if l and rr and t and l >= sr - 0.01 and rr <= bl + 0.01 and t <= st + 0.01 and t >= sb - 0.01 then
                    found, count = rs.text, count + 1
                end
            end
        end
    end)
    if count ~= 1 then return nil end
    return found
end

-- Spec 3 "Behaviour": each tap moves one step and every chat window gets the same size.
test("chat size: Bigger moves one step and all ten chat windows follow", function()
    local c, PE = newChat()
    c:click(settingsButton(c, PE, "+"))
    c:advance(0.5)
    for i, f in ipairs(c.chatWindows) do eq(select(2, f:GetFont()), 20, "window " .. i) end
    eq(c.chatSizes[1], 20)
    eq(c.chatSizes[10], 20)
    eq(#sizeCalls(c), 10)
    eq(stepperText(c), "20", "the row does not show the new size: " .. table.concat(settingsTexts(c), " | "))
end)

test("chat size: Smaller moves one step down", function()
    local c, PE = newChat()
    c:click(settingsButton(c, PE, "-"))
    eq(mainSize(c), 16)
    eq(c.chatSizes[3], 16)
end)

-- Spec 3: the list goes on from 27 to 30 and 34, and at either end the button does nothing more.
test("chat size: the steps run 12 14 16 18 20 24 27 30 34 and stop at both ends", function()
    local c, PE = newChat()
    local seen = { mainSize(c) }
    for _ = 1, 10 do
        c:click(settingsButton(c, PE, "+"))
        seen[#seen + 1] = mainSize(c)
    end
    eq(seen, { 18, 20, 24, 27, 30, 34, 34, 34, 34, 34, 34 })
    local before = #sizeCalls(c)
    c:click(settingsButton(c, PE, "+"))
    eq(#sizeCalls(c), before, "a tap at the top still called the game")
    seen = {}
    for _ = 1, 10 do
        c:click(settingsButton(c, PE, "-"))
        seen[#seen + 1] = mainSize(c)
    end
    eq(seen, { 30, 27, 24, 20, 18, 16, 14, 12, 12, 12 })
end)

-- Spec 3: a size that is not on the list moves to the next listed size in the tapped direction.
test("chat size: a size between steps moves to the next listed size in the tapped direction", function()
    local cases = {
        { 19, "+", 20 }, { 19, "-", 18 }, { 13, "-", 12 }, { 13, "+", 14 },
        { 11, "+", 12 }, { 40, "-", 34 }, { 28.4, "+", 30 }, { 17.6, "-", 16 },
    }
    for _, case in ipairs(cases) do
        local c, PE = newChat()
        setAllTo(c, case[1])
        c:click(settingsButton(c, PE, case[2]))
        eq(mainSize(c), case[3], case[1] .. " " .. case[2])
    end
end)

-- Spec 3: below the first and above the last step nothing is done.
test("chat size: a size beyond the list in the tapped direction does nothing", function()
    for _, case in ipairs({ { 35, "+" }, { 11, "-" } }) do
        local c, PE = newChat()
        setAllTo(c, case[1])
        c:click(settingsButton(c, PE, case[2]))
        eq(#sizeCalls(c), 0, case[1] .. " " .. case[2])
        eq(mainSize(c), case[1])
    end
end)

-- Spec 3 "How": applied only out of a fight.
test("chat size: a tap in a fight is held until the fight ends", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    local bigger = settingsButton(c, PE, "+")
    c:enterCombat()
    c:click(bigger)
    eq(#sizeCalls(c), 0, "the game was called during the fight")
    eq(mainSize(c), 18)
    c:leaveCombat()
    c:advance(0.5)
    eq(mainSize(c), 20)
    eq(#sizeCalls(c), 10)
    local lines = debugLines(c, "chat")
    local held = false
    for _, l in ipairs(lines) do if l == "text size change held for after the fight" then held = true end end
    check(held, "no held line: " .. table.concat(lines, " / "))
end)

test("chat size: two taps in one fight are two steps once it ends", function()
    local c, PE = newChat()
    local bigger = settingsButton(c, PE, "+")
    c:enterCombat()
    c:click(bigger)
    c:click(bigger)
    eq(mainSize(c), 18, "changed during the fight")
    c:leaveCombat()
    c:advance(0.5)
    eq(mainSize(c), 24)
end)

test("chat size: a bigger and a smaller tap in one fight cancel out", function()
    local c, PE = newChat()
    local bigger = settingsButton(c, PE, "+")
    local smaller = settingsButton(c, PE, "-")
    c:enterCombat()
    c:click(bigger)
    c:click(smaller)
    c:leaveCombat()
    c:advance(0.5)
    eq(mainSize(c), 18)
end)

test("chat size: in a fight the value text shows the size that is waiting; afterwards just the size", function()
    local c, PE = newChat()
    local bigger = settingsButton(c, PE, "+")
    check(hasText(c, "Chat text size"))
    eq(stepperText(c), "18")
    c:enterCombat()
    c:click(bigger)
    c:advance(0.5)
    check(hasText(c, "Chat text size: 20 (after the fight)"), table.concat(settingsTexts(c), " | "))
    c:click(bigger)
    c:advance(0.5)
    check(hasText(c, "Chat text size: 24 (after the fight)"), table.concat(settingsTexts(c), " | "))
    c:leaveCombat()
    c:advance(0.5)
    check(hasText(c, "Chat text size"), table.concat(settingsTexts(c), " | "))
    check(not hasText(c, "Chat text size: 24 (after the fight)"), "the waiting note stayed")
    eq(stepperText(c), "24")
end)

test("chat size: taps in a fight stop at the end of the list", function()
    local c, PE = newChat()
    setAllTo(c, 30)
    local bigger = settingsButton(c, PE, "+")
    c:enterCombat()
    c:click(bigger)
    c:click(bigger)
    c:click(bigger)
    c:leaveCombat()
    c:advance(0.5)
    eq(mainSize(c), 34)
end)

-- Spec 3 "Debug log".
test("chat size: the debug log has one line for the change, without a player's name", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    c:click(settingsButton(c, PE, "+"))
    eq(debugLines(c, "chat"), { "text size 18 -> 20 (10 windows)" })
end)

test("chat size: a tap at the end writes a line and calls nothing", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    setAllTo(c, 34)
    c:click(settingsButton(c, PE, "+"))
    eq(debugLines(c, "chat"), { "text size 34: already the biggest" })
    eq(#sizeCalls(c), 0)
end)

-- Spec 3: "The addon stores nothing" and "With no tap, nothing is changed".
test("chat size: nothing is called or saved until a button is tapped", function()
    local c, PE = newChat()
    settingsButton(c, PE, "+")
    eq(#sizeCalls(c), 0)
    local saved = rawget(c.env, "PocketEssentialsDB").options.chat
    -- The window size (spec 0.9.0, key scale) is the picker's own setting, not the text size.
    -- The whisper list is in the character's file (spec 0.15.0 D1). 0.29.0: the Quick Menu's
    -- pieces and its carry-over mark.
    local own = { scale = true, qmTalk = true, qmWhispers = true, qmCarried = true, chatCarried = true }
    for key in pairs(saved) do check(own[key], "the chat feature saved something besides its own settings: " .. key) end
    eq(rawget(c.env, "PocketEssentialsDB").options.chatLook, {}, "the Chat card saved something")
end)

-- Spec 3 "Rules": the edit box is never touched; the game's own size list is not written to.
test("chat size: the edit box is not touched and the game's own size list stays as it is", function()
    local c, PE = newChat()
    c:click(settingsButton(c, PE, "+"))
    for _, call in ipairs(c.calls) do
        check(not tostring(call.name):find("EditBox", 1, true) and not tostring(call.name):find("OpenChat", 1, true),
            "touched the chat box: " .. tostring(call.name))
    end
    eq(rawget(c.env, "CHAT_FONT_HEIGHTS"), { 12, 14, 16, 18, 20, 24, 27 })
    c:assertClean("chat size")
end)

-- Review of 0.4.0, point 5: at either end the button that can go no further is dimmed (the
-- kit's "disabled" look, which can still be pressed and does nothing).
test("chat size: at the smallest and the biggest size the end button is dimmed and a press does nothing", function()
    local function styles(c, PE)
        return { settingsButton(c, PE, "-").peStyle, shownButton(c, "+").peStyle }
    end
    local c, PE = newChat()
    eq(styles(c, PE), { "step", "step" }, "in the middle")
    setAllTo(c, 34)
    PE:RefreshSettings()
    c:advance(0.1)
    eq(styles(c, PE), { "step", "stepDim" }, "at the biggest")
    c:click(shownButton(c, "+"))
    c:advance(0.1)
    eq(#sizeCalls(c), 0, "a press on the dimmed Bigger called the game")
    eq(mainSize(c), 34)
    eq(styles(c, PE), { "step", "stepDim" }, "after the press")
    -- one step down and Bigger is a plain button again
    c:click(shownButton(c, "-"))
    c:advance(0.1)
    eq(mainSize(c), 30)
    eq(styles(c, PE), { "step", "step" }, "one step below the biggest")
    setAllTo(c, 12)
    PE:RefreshSettings()
    c:advance(0.1)
    eq(styles(c, PE), { "stepDim", "step" }, "at the smallest")
    local before = #sizeCalls(c)
    c:click(shownButton(c, "-"))
    c:advance(0.1)
    eq(#sizeCalls(c), before, "a press on the dimmed Smaller called the game")
    eq(mainSize(c), 12)
    -- beyond the list the same holds
    setAllTo(c, 40)
    PE:RefreshSettings()
    c:advance(0.1)
    eq(styles(c, PE), { "step", "stepDim" }, "above the biggest")
    c:assertClean("dimmed ends")
end)

-- The step waiting for the end of a fight counts: the last step taken in a fight dims the button.
test("chat size: in a fight the end button dims as soon as the waiting size is the last one", function()
    local c, PE = newChat()
    setAllTo(c, 30)
    local bigger = settingsButton(c, PE, "+")
    eq(bigger.peStyle, "step")
    c:enterCombat()
    c:click(bigger)
    c:advance(0.1)
    eq(shownButton(c, "+").peStyle, "stepDim", "34 is waiting, Bigger is not dimmed")
    eq(shownButton(c, "-").peStyle, "step")
    c:leaveCombat()
    c:advance(0.1)
    eq(mainSize(c), 34)
    eq(shownButton(c, "+").peStyle, "stepDim")
end)

-- Spec 0.4.0 Rulings: one stepper, "Chat text size", then Smaller, the size, Bigger.
test("chat size: the row in the chat block shows the label, Smaller, the size and Bigger, in that order", function()
    local c, PE = newChat()
    check(settingsButton(c, PE, "-") and settingsButton(c, PE, "+"), "buttons missing")
    check(hasText(c, "Chat text size"), "no label: " .. table.concat(settingsTexts(c), " | "))
    eq(stepperText(c), "18", "no number between the buttons: " .. table.concat(settingsTexts(c), " | "))
    local sl, sr, st = c._rect(shownButton(c, "-"))
    local bl, _, bt = c._rect(shownButton(c, "+"))
    check(sl < sr and sr < bl, "Smaller is not left of Bigger")
    check(math.abs(st - bt) < 0.01, "the two buttons are not on one line")
end)

-- Rulings: "not a button per size".
test("chat size: there is no button per size, only Smaller and Bigger", function()
    local c, PE = newChat()
    for _, n in ipairs({ 12, 14, 16, 18, 20, 24, 27, 30, 34 }) do
        check(not settingsButton(c, PE, tostring(n)), "a button labelled " .. n)
    end
end)

-- Rulings: one press moves one step through the whole list, both ways, and the number follows.
test("chat size: the number steps through the full list both ways and stops at the ends", function()
    local c, PE = newChat()
    setAllTo(c, 12)
    PE:OpenSettings("chat")
    c:advance(0.2)
    local seen = { stepperText(c) }
    for _ = 1, 10 do
        c:click(shownButton(c, "+"))
        c:advance(0.2)
        seen[#seen + 1] = stepperText(c)
    end
    eq(seen, { "12", "14", "16", "18", "20", "24", "27", "30", "34", "34", "34" })
    eq(#sizeCalls(c), 80, "a tap at the top still called the game")
    seen = {}
    for _ = 1, 10 do
        c:click(shownButton(c, "-"))
        c:advance(0.2)
        seen[#seen + 1] = stepperText(c)
    end
    eq(seen, { "30", "27", "24", "20", "18", "16", "14", "12", "12", "12" })
    eq(#sizeCalls(c), 160, "a tap at the bottom still called the game")
    c:assertClean("chat size stepper")
end)

-- Rulings: "The number shown is the size the game is using, read from the game."
test("chat size: the number is read from the game, not from anything the addon keeps", function()
    local c, PE = newChat()
    c:click(settingsButton(c, PE, "+"))
    c:advance(0.2)
    eq(stepperText(c), "20")
    local before = #sizeCalls(c)
    setAllTo(c, 14) -- the game's own tab menu, behind the addon's back
    PE:CloseSettings()
    PE:OpenSettings("chat")
    c:advance(0.2)
    eq(stepperText(c), "14")
    eq(#sizeCalls(c), before, "drawing the row called the game")
end)

-- Rulings: a size that is not in the list is shown as it is and steps to its neighbour.
test("chat size: a size that is not in the list is shown, and one press goes to the neighbour that way", function()
    for _, case in ipairs({ { 19, "+", "20" }, { 19, "-", "18" }, { 22, "+", "24" }, { 40, "-", "34" } }) do
        local c, PE = newChat()
        setAllTo(c, case[1])
        PE:OpenSettings("chat")
        c:advance(0.2)
        eq(stepperText(c), tostring(case[1]))
        c:click(shownButton(c, case[2]))
        c:advance(0.2)
        eq(stepperText(c), case[3], case[1] .. " " .. case[2])
        eq(mainSize(c), tonumber(case[3]))
    end
end)

-- Spec 1 rule 6 and the Rulings: in a fight the number stays the game's size; the label has the waiting size.
test("chat size: in a fight the number stays the game's size until the change is applied", function()
    local c, PE = newChat()
    local bigger = settingsButton(c, PE, "+")
    c:enterCombat()
    c:click(bigger)
    c:advance(0.2)
    eq(stepperText(c), "18")
    check(hasText(c, "Chat text size: 20 (after the fight)"), table.concat(settingsTexts(c), " | "))
    c:leaveCombat()
    c:advance(0.5)
    eq(stepperText(c), "20")
end)

-- Spec 1 rule 1: the steps come from the game's list when it is there; the list is never written to.
test("chat size: the steps follow the game's list when it differs, then 30 and 34", function()
    local c, PE = newChat(function(cc) rawset(cc.env, "CHAT_FONT_HEIGHTS", { 22, 10, 15.2, 15, "x", -3 }) end)
    setAllTo(c, 10)
    local seen = {}
    for _ = 1, 5 do
        c:click(settingsButton(c, PE, "+"))
        seen[#seen + 1] = mainSize(c)
    end
    eq(seen, { 15, 22, 30, 34, 34 })
    eq(rawget(c.env, "CHAT_FONT_HEIGHTS"), { 22, 10, 15.2, 15, "x", -3 })
end)

test("chat size: a game list that already goes past 30 gets only the larger extra size", function()
    local c, PE = newChat(function(cc) rawset(cc.env, "CHAT_FONT_HEIGHTS", { 12, 32 }) end)
    setAllTo(c, 12)
    local seen = {}
    for _ = 1, 3 do
        c:click(settingsButton(c, PE, "+"))
        seen[#seen + 1] = mainSize(c)
    end
    eq(seen, { 32, 34, 34 })
end)

-- Spec 1 rule 1 and "Debug log lines": a missing or damaged list falls back to the seven known sizes.
test("chat size: without the game's list the known sizes are used, and the log says so", function()
    local empty = {}
    for name, value in pairs({ missing = false, text = "12,14", empty = empty, junk = { "a", 0 } }) do
        local c, PE = newChat(function(cc) rawset(cc.env, "CHAT_FONT_HEIGHTS", value or nil) end)
        setAllTo(c, 12)
        local seen = {}
        for _ = 1, 9 do
            c:click(settingsButton(c, PE, "+"))
            seen[#seen + 1] = mainSize(c)
        end
        eq(seen, { 14, 16, 18, 20, 24, 27, 30, 34, 34 }, name)
        PE:SetDebug(true)
        c:click(settingsButton(c, PE, "-"))
        eq(debugLines(c, "chat"), { "text size: the game's size list is missing, using our own",
            "text size 34 -> 30 (10 windows)" }, name)
    end
end)

-- Spec 1 "What the player sees": the row is shown whether "Chat from round button" is on or off
-- (this reverses the 0.1.0 rule that hid it while the feature was off).
test("chat size: the row is drawn and works while the chat feature is off", function()
    local c, PE = T.new({})
    PE:OpenSettings("chat")
    c:advance(0.2)
    check(hasText(c, "Chat text size"), "not drawn with the feature off: " .. table.concat(settingsTexts(c), " | "))
    eq(stepperText(c), "18")
    c:click(shownButton(c, "-"))
    c:advance(0.2)
    eq(stepperText(c), "16")
    eq(#sizeCalls(c), 10)
    for i, f in ipairs(c.chatWindows) do eq(select(2, f:GetFont()), 16, "window " .. i) end
    for _, rec in ipairs(c:frames()) do
        if rec.addonFile then
            check(not rec.events.CHAT_MSG_WHISPER and not rec.events.CHAT_MSG_WHISPER_INFORM,
                rec.addonFile .. " listens for whispers with chat off")
        end
    end
    eq(PE:GetModuleState("chat") == "on", false, "the tap switched the feature on")
    c:assertClean("chat size with the feature off")
end)

-- Spec 1 rule 7: nothing on login, nothing saved, with the feature off.
test("chat size: with the feature off nothing is saved and nothing is called until a tap", function()
    local c, PE = T.new({})
    PE:OpenSettings("chat")
    c:advance(0.2)
    eq(#sizeCalls(c), 0)
    c:click(shownButton(c, "+"))
    local saved = rawget(c.env, "PocketEssentialsDB").options.chat
    for key in pairs(type(saved) == "table" and saved or {}) do
        -- scale: the picker window's size (spec 0.9.0), not the text size; 0.29.0: the
        -- carry-over mark.
        check(key == "scale" or key == "qmCarried" or key == "chatCarried", "the chat feature saved something besides its own settings: " .. key)
    end
end)

test("chat size: a tap in a fight with the feature off is held and applied when the fight ends", function()
    local c, PE = T.new({})
    PE:OpenSettings("chat")
    c:advance(0.2)
    local bigger = shownButton(c, "+")
    c:enterCombat()
    c:click(bigger)
    eq(#sizeCalls(c), 0, "the game was called during the fight")
    c:leaveCombat()
    c:advance(0.5)
    eq(mainSize(c), 20)
    eq(#sizeCalls(c), 10)
end)

-- The shown buttons of the settings window with that label.
local function shownCount(c, label)
    local n = 0
    walk(c, settingsOf(c), function(w)
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() and T.labelOf(w) == label then n = n + 1 end
    end)
    return n
end

-- Spec 3: "If the function or the main chat window is missing, the row says 'Not available...'".
-- 0.29.0: the Chat card's other row, Chat background, is a choice (Off / Light / Medium / Dark):
-- no - or + is drawn without the text size row's buttons.
test("chat size: without the game's function the row says so and has no buttons", function()
    local c, PE = T.new({ setup = function(cc) rawset(cc.env, "FCF_SetChatWindowFontSize", nil) end })
    PE:OpenSettings("chat")
    c:advance(0.2)
    check(hasText(c, "Chat text size: Not available on this version of the game"), table.concat(settingsTexts(c), " | "))
    eq(shownCount(c, "+"), 0, "buttons drawn")
    eq(shownCount(c, "-"), 0, "buttons drawn")
end)

test("chat size: without a main chat window the row says so and has no buttons", function()
    local c, PE = T.new({ setup = function(cc) rawset(cc.env, "DEFAULT_CHAT_FRAME", nil) end })
    PE:OpenSettings("chat")
    c:advance(0.2)
    check(hasText(c, "Chat text size: Not available on this version of the game"), table.concat(settingsTexts(c), " | "))
    eq(shownCount(c, "+"), 0, "buttons drawn")
end)

-- Guard: a window that fails does not stop the others.
test("chat size: one chat window that raises an error does not stop the rest", function()
    local c, PE = newChat()
    local real = rawget(c.env, "FCF_SetChatWindowFontSize")
    rawset(c.env, "FCF_SetChatWindowFontSize", function(self, f, size)
        if f:GetID() == 2 then error("boom") end
        return real(self, f, size)
    end)
    c:click(settingsButton(c, PE, "+"))
    eq(c.chatSizes[1], 20)
    eq(c.chatSizes[3], 20)
    eq(c.chatSizes[2], nil)
end)

-- Settings.lua: the new row kind works for any feature (no chat code involved in the drawing).
test("settings: an option row with a value and buttons draws the text and runs each action then redraws", function()
    local c, PE = T.new({ on = { "bags" } })
    local mod = PE:GetModule("bags")
    local n = 0
    mod.options[#mod.options + 1] = { label = "Test row", value = function() return "n = " .. n end,
        buttons = { { label = "Add one", action = function() n = n + 1 end }, { label = "Add ten", action = function() n = n + 10 end } } }
    PE:OpenSettings("bags")
    c:advance(0.2)
    check(hasText(c, "Test row: n = 0"), table.concat(settingsTexts(c), " | "))
    local one
    walk(c, settingsOf(c), function(w) if c._state(w).type == "Button" and T.labelOf(w) == "Add one" then one = w end end)
    c:click(one)
    c:advance(0.5)
    check(hasText(c, "Test row: n = 1"), "not redrawn: " .. table.concat(settingsTexts(c), " | "))
end)

-- Settings.lua: an entry { text = } in a buttons row is a text at that place, not a button.
test("settings: a text entry in a buttons row is drawn between the buttons and read again after a press", function()
    local c, PE = T.new({ on = { "bags" } })
    local mod = PE:GetModule("bags")
    local n = 7
    mod.options[#mod.options + 1] = { label = "Test row", buttons = function()
        return { { label = "-", action = function() n = n - 1 end }, { text = "n" .. n },
            { label = "+", action = function() n = n + 1 end } }
    end }
    PE:OpenSettings("bags")
    c:advance(0.2)
    check(hasText(c, "Test row"), table.concat(settingsTexts(c), " | "))
    eq(stepperText(c), "n7")
    check(not shownButton(c, "n7"), "the text was drawn as a button")
    c:click(shownButton(c, "+"))
    c:advance(0.2)
    eq(stepperText(c), "n8")
    c:assertClean("settings text entry")
end)

-- Settings.lua: `always = true` on an option row.
test("settings: an option row marked always is drawn with its feature off, others are not", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("bags")
    local taps = 0
    mod.options[#mod.options + 1] = { label = "Plain row", value = function() return "x" end,
        buttons = { { label = "Plain tap", action = function() end } } }
    mod.options[#mod.options + 1] = { label = "Always row", value = function() return "y" end, always = true,
        buttons = { { label = "Always tap", action = function() taps = taps + 1 end } } }
    PE:OpenSettings("bags")
    c:advance(0.2)
    check(hasText(c, "Always row: y"), table.concat(settingsTexts(c), " | "))
    check(not hasText(c, "Plain row: x"), "a row without the mark was drawn with the feature off")
    check(not shownButton(c, "Plain tap"), "a button without the mark was drawn with the feature off")
    c:click(shownButton(c, "Always tap"))
    eq(taps, 1)
    -- With the feature on, both are drawn.
    PE:SetModuleEnabled("bags", true)
    c:advance(0.2)
    check(hasText(c, "Always row: y") and hasText(c, "Plain row: x"), table.concat(settingsTexts(c), " | "))
end)

-- Spec 2026-11-20-0.9.0-ui-redesign: no fold buttons; an always row shows on the Chat tab with the feature off.
test("settings: the Chat tab shows Chat text size with the chat feature off, and has no fold button", function()
    local c, PE = T.new({})
    PE:OpenSettings("chat")
    c:advance(0.2)
    check(hasText(c, "Chat text size") and stepperText(c) == "18", "the row is not drawn with the feature off")
    check(not shownButton(c, "Hide options") and not shownButton(c, "Show options"), "a fold button")
end)

test("settings: a feature that is off with no always row draws no option rows", function()
    local c, PE = T.new({})
    local chat = PE:GetModule("chatLook")
    for i = #chat.options, 1, -1 do chat.options[i] = nil end
    PE:OpenSettings("chat")
    c:advance(0.2)
    check(not hasText(c, "Chat text size"), "a row drawn")
    check(not shownButton(c, "-"), "a control drawn")
end)

---------------------------------------------------------------------------
-- Move on screen: the chat prompt as a movable piece (docs/superpowers/specs/2026-11-17-move-things.md)
---------------------------------------------------------------------------

local function movePanel(c) return rawget(c.env, "PocketEssentialsMovePanel") end
local PROMPT_LABEL = "\"Press A to type\""
local function moveButton(c, label)
    local found
    local function walk(w, seen)
        if seen[w] then return end
        seen[w] = true
        local st = c._state(w)
        if st.type == "Button" and w:IsVisible() and T.labelOf(w) == label then found = w end
        for _, ch in ipairs(st.children) do walk(ch, seen) end
    end
    walk(movePanel(c), {})
    return found
end
local function moveOutline(c)
    for _, rec in ipairs(c:frames()) do
        if rec.name == "PocketEssentialsMoveOutline" then return rec.frame end
    end
end
local function openMove(c, PE)
    PE.Move:Open()
    c:advance(0.1)
    check(movePanel(c) and movePanel(c):IsShown(), "the Move on screen panel did not open")
end
local function nudge(c, label)
    local b = moveButton(c, label)
    check(b, "no '" .. label .. "' button")
    c:script(b, "OnMouseDown", "LeftButton")
    c:script(b, "OnMouseUp", "LeftButton")
    c:script(b, "OnClick", "LeftButton", false)
end
local function rect(c, w)
    local l, r, t, b = c._rect(w)
    return { l = l, r = r, t = t, b = b }
end
local function sameRect(a, b)
    return math.abs(a.l - b.l) < 1e-3 and math.abs(a.r - b.r) < 1e-3
        and math.abs(a.t - b.t) < 1e-3 and math.abs(a.b - b.b) < 1e-3
end

local function promptSelected(c, PE)
    openMove(c, PE)
    c:click(moveButton(c, PROMPT_LABEL))
end

test("chat: move: no saved offset leaves the prompt where it was", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    tapLabel(c, PE, "Say")
    local f = promptLines(c)
    local point, rel, relPoint, x, y = f:GetPoint(1)
    eq({ point, rel, relPoint }, { "CENTER", c.UIParent, "CENTER" })
    check(math.abs(x) < 0.01 and math.abs(y - PE.UI:Px(110)) < 0.01, "at " .. x .. "," .. y)
end)

test("chat: move: a saved offset is added when the prompt is laid out", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    PE.db.ui.moved.chatPrompt = { x = -20, y = 8 }
    local dx, dy = PE.Move:GetOffset("chatPrompt")
    tapLabel(c, PE, "Say")
    local _, _, _, x, y = promptLines(c):GetPoint(1)
    check(dx ~= 0 and math.abs(x - dx) < 0.01 and math.abs(y - (PE.UI:Px(110) + dy)) < 0.01, "at " .. x .. "," .. y)
end)

-- Spec 2026-11-20-0.9.0-ui-redesign, "Move on screen": always listed, as "Press A to type";
-- with Chat picker off it reads "(off)", is dimmed and a tap does nothing.
test("chat: move: listed as Press A to type while Chat picker is on, and dimmed with (off) while it is off", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    openMove(c, c.PE)
    local on = moveButton(c, PROMPT_LABEL)
    check(on, "not listed while on")
    eq(on.peStyle, "normal")
    c.PE.Move:Close("test")
    local c2 = T.new({ on = {}, gamepadUI = true })
    openMove(c2, c2.PE)
    local off = moveButton(c2, PROMPT_LABEL .. " (off)")
    check(off, "not listed as off while off")
    eq(off.peStyle, "disabled")
    check(moveButton(c2, PROMPT_LABEL) == nil, "listed as on while off")
    c2:click(off)
    check(not off.peSelected, "a tap picked the prompt while Chat picker is off")
end)

test("chat: move: the outline shows over the prompt's place before any prompt, and shows no prompt", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    check(not promptShown(c), "setup")
    promptSelected(c, PE)
    local outline = moveOutline(c)
    check(outline and outline:IsVisible(), "no outline")
    local r = rect(c, outline)
    check(r.r - r.l > 50 and r.t - r.b > 20, "empty outline")
    check(not promptShown(c), "the prompt was shown by the outline")
    nudge(c, "Up")
    check(not promptShown(c), "the prompt was shown by a move")
    -- the prompt then appears where the outline was, 2 pixels higher (one Up press after r was read)
    PE.Move:Close("test")
    tapLabel(c, PE, "Say")
    local shown = rect(c, promptLines(c))
    check(math.abs((shown.l + shown.r) / 2 - (r.l + r.r) / 2) < 0.01, "centre differs from the outline")
    check(math.abs(shown.t - (r.t + PE.UI:Px(2))) < 0.01, "the prompt is not where the outline showed, moved up 2 pixels")
end)

test("chat: move: a press while the prompt shows moves it 2 pixels, and it stays shown and unhidden by the panel", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    tapLabel(c, PE, "Say")
    local f = promptLines(c)
    local _, _, _, x0, y0 = f:GetPoint(1)
    promptSelected(c, PE)
    nudge(c, "Right")
    local _, _, _, x1, y1 = f:GetPoint(1)
    check(math.abs(x1 - x0 - PE.UI:Px(2)) < 0.01 and math.abs(y1 - y0) < 0.01, "moved " .. (x1 - x0))
    check(f:IsShown(), "prompt hidden by a move")
    check(sameRect(rect(c, moveOutline(c)), rect(c, f)), "outline differs from the shown prompt")
end)

test("chat: move: moving with no prompt showing never shows or hides it", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    promptSelected(c, PE)
    nudge(c, "Left"); nudge(c, "Down")
    check(not promptShown(c), "shown")
    eq(PE.db.ui.moved.chatPrompt, { x = -2, y = -2 })
    PE.Move:Close("test")
    c:advance(0.5)
    check(not promptShown(c), "shown after the panel closed")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

-- Spec 2026-11-20-0.9.0-ui-redesign, "Feature names and lines"; 0.29.0 (spec §4): Quick Menu.
test("chat: the card is called Quick Menu, with its line under it; the Chat card has no switch either", function()
    local c, PE = T.new({})
    local mod = PE:GetModule("chat")
    eq(mod.label, "Quick Menu")
    eq(mod.desc, "A small window that opens when you tap the PE button. Switch on the pieces you want in it.")
    eq(mod.noSwitch, true)
    local look = PE:GetModule("chatLook")
    eq(look.label, "Chat")
    eq(look.noSwitch, true)
end)

---------------------------------------------------------------------------
-- Spec 2026-11-20-0.9.0-ui-redesign: "Chat window" and the Chat picker rows.
---------------------------------------------------------------------------

-- The window's size rules at a scale (s = scale/100), straight from the spec.
local function expectedWidth(PE, s)
    local M = PE.UI:Metrics()
    return 2 * M.pad * s + 3 * (3.4 * M.button * s) + 2 * M.gap * s
end
-- Rows of targets, and of names plus Clear marks (0: the "No whispers yet." line).
local function expectedHeight(PE, s, targetRows, nameRows)
    local M = PE.UI:Metrics()
    local button, gap, pad, small = M.button * s, M.gap * s, M.pad * s, M.smallFontSize * s
    local head = small * 1.15 + gap * 0.4
    local function grid(rows) return rows * button + (rows - 1) * gap end
    local content = head + grid(targetRows) + gap * 1.5 + head
        + (nameRows > 0 and grid(nameRows) or small * 1.15)
    return M.border + (button + gap) + gap + content + pad
end

local function panelSize(c)
    local l, r, t, b = c._rect(panelOf(c))
    return r - l, t - b
end

local function near(a, b, what)
    check(type(a) == "number" and math.abs(a - b) < 0.01, what .. ": " .. tostring(a) .. ", wanted " .. tostring(b))
end

-- Every shown text in the chat window.
local function windowTexts(c)
    local out = {}
    walk(c, panelOf(c), function(w)
        if not w:IsVisible() then return end
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.shown and st.text and st.text ~= "" then out[#out + 1] = st.text end
        end
    end)
    return out
end

-- The chips: the buttons in the window's list (not Settings and Close in the title bar).
local function chips(c)
    local out = {}
    for _, b in ipairs(visibleButtons(c, panelOf(c))) do
        local l = T.labelOf(b)
        if l ~= "Settings" and l ~= "Close" then out[#out + 1] = b end
    end
    return out
end

-- A shown red dot on a button: a texture tinted (.88, .08, .08).
local function redDot(c, btn)
    for _, r in ipairs(c._state(btn).regions) do
        local st = c._state(r)
        local v = st.vertexColor
        if st.type == "Texture" and st.shown and v and math.abs(v[1] - 0.88) < 0.001
            and math.abs(v[2] - 0.08) < 0.001 and math.abs(v[3] - 0.08) < 0.001 then return r end
    end
    return nil
end

test("chat window: the width is 3 chips of 3.4 buttons plus the gaps and padding, at the normal size", function()
    local c, PE = newChat()
    openPicker(c, PE)
    local w = panelSize(c)
    near(w, expectedWidth(PE, 1), "width")
    local M = PE.UI:Metrics()
    local l, r, t, b = c._rect(buttonLabelled(c, "Say"))
    near(r - l, 3.4 * M.button, "chip width")
    near(t - b, M.button, "chip height")
end)

test("chat window: the size follows the Chat picker size setting", function()
    local c, PE = newChat()
    eq(PE:GetModule("chat").opts.scale, 100, "the default")
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    PE:GetModule("chat").opts.scale = 150
    openPicker(c, PE)
    local w, h = panelSize(c)
    near(w, expectedWidth(PE, 1.5), "width at 150%")
    near(h, expectedHeight(PE, 1.5, 1, 1), "height at 150%")
    local M = PE.UI:Metrics()
    local l, r, t, b = c._rect(buttonLabelled(c, "Say"))
    near(r - l, 3.4 * M.button * 1.5, "chip width at 150%")
    near(t - b, M.button * 1.5, "chip height at 150%")
    tapHub(c, PE)
    PE:GetModule("chat").opts.scale = 70
    openPicker(c, PE)
    w, h = panelSize(c)
    near(w, expectedWidth(PE, 0.7), "width at 70%")
    near(h, expectedHeight(PE, 0.7, 1, 1), "height at 70%")
end)

test("chat window: the text follows the window's size too", function()
    local c, PE = newChat()
    PE:GetModule("chat").opts.scale = 150
    openPicker(c, PE)
    local M = PE.UI:Metrics()
    local _, size = buttonLabelled(c, "Say").peText:GetFont()
    near(size, M.fontSize * 1.5, "chip text size at 150%")
    tapHub(c, PE)
    PE:GetModule("chat").opts.scale = 100
    openPicker(c, PE)
    _, size = buttonLabelled(c, "Say").peText:GetFont()
    near(size, M.fontSize, "chip text size back at 100%")
end)

test("chat window: the height follows the content", function()
    local c, PE = newChat()
    openPicker(c, PE)
    local _, h = panelSize(c)
    near(h, expectedHeight(PE, 1, 1, 0), "Say and Yell, no whispers")
    tapHub(c, PE)
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    openPicker(c, PE)
    _, h = panelSize(c)
    near(h, expectedHeight(PE, 1, 1, 1), "two names and Clear marks: one row")
    tapHub(c, PE)
    c:whisperIn("Cat", "hi")
    openPicker(c, PE)
    _, h = panelSize(c)
    near(h, expectedHeight(PE, 1, 1, 2), "three names and Clear marks: two rows")
    local w = panelSize(c)
    near(w, expectedWidth(PE, 1), "the width does not change with the content")
end)

test("chat window: content taller than the screen scrolls inside a window that fits", function()
    local c, PE = newChat(function(c)
        c.world.group, c.world.guild = "raid", "Pocket Guild"
        local list = {}
        for i = 1, 10 do list[i] = { id = i, name = "Channel " .. i } end
        c.world.channels = list
    end)
    for _, n in ipairs({ "Ann", "Bob", "Cat", "Dan", "Eve", "Fay" }) do c:whisperIn(n, "hi") end
    PE:GetModule("chat").opts.scale = 150
    local p = openPicker(c, PE)
    eq(#p.whispers, 6)
    local _, h = panelSize(c)
    local screenHeight = rawget(c.env, "UIParent"):GetHeight()
    check(h <= screenHeight * 0.92 + 0.01, "the window is taller than the screen: " .. h)
    local w = panelSize(c)
    check(w <= rawget(c.env, "UIParent"):GetWidth(), "the window is wider than the screen: " .. w)
    c:assertClean("a long chat picker")
end)

-- Review fix: the scroll bar follows the window's own scale, like its chips
-- (Chat.lua DoRefresh, UI.lua area:Layout metrics).
test("chat window: the scroll bar's width follows the window's size", function()
    for _, scale in ipairs({ 100, 150 }) do
        local c, PE = newChat(function(c)
            c.world.group, c.world.guild = "raid", "Pocket Guild"
            local list = {}
            for i = 1, 10 do list[i] = { id = i, name = "Channel " .. i } end
            c.world.channels = list
        end)
        PE:SetUISetting("touch", true)
        for _, n in ipairs({ "Ann", "Bob", "Cat", "Dan", "Eve", "Fay", "Hal", "Ivy", "Kim", "Lou" }) do
            c:whisperIn(n, "hi")
        end
        PE:GetModule("chat").opts.scale = scale
        openPicker(c, PE)
        local area = rawget(c.env, "PocketEssentialsChatPanel").peNavArea
        check(area.upButton:IsShown(), scale .. ": the list does not scroll")
        local M = PE.UI:Metrics()
        local s = scale / 100
        local l, r, t, b = c._rect(area.upButton)
        near(r - l, M.button * 0.75 * s, "the bar's width at " .. scale .. "%")
        near(t - b, M.button * s, "the bar's tab height at " .. scale .. "%")
        c:assertClean("chat bar at " .. scale)
    end
end)

test("chat window: the chips are in 3 columns", function()
    local c, PE = newChat(function(c)
        c.world.group, c.world.guild = "party", "Pocket Guild"
        c.world.channels = { { id = 1, name = "General" }, { id = 2, name = "Trade" } }
    end)
    local p = openPicker(c, PE)
    eq(#p.targets, 6, "targets: " .. table.concat(p.targets, ", "))
    local xs, ys = {}, {}
    for i, label in ipairs(p.targets) do
        local l, _, t = c._rect(buttonLabelled(c, label))
        xs[i], ys[i] = l, t
    end
    check(xs[1] < xs[2] and xs[2] < xs[3], "the first row is not three across")
    near(ys[1], ys[3], "first row")
    near(xs[4], xs[1], "the fourth chip starts the second row")
    check(ys[4] < ys[1], "the fourth chip is not below the first")
end)

test("chat window: the keyboard hint is gone, the headings are Talk in and Whispers", function()
    local c, PE = newChat()
    openPicker(c, PE)
    local texts = table.concat(windowTexts(c), " | ")
    check(not texts:find("Three-finger", 1, true), "the hint is still there: " .. texts)
    check(texts:find("Talk in", 1, true), "no Talk in heading: " .. texts)
    check(texts:find("Whispers", 1, true), "no Whispers heading: " .. texts)
    check(texts:find("No whispers yet.", 1, true), "no empty line: " .. texts)
    check(not texts:find("Clear marks", 1, true), "Clear marks with no names: " .. texts)
end)

-- Spec 0.15.0 D5: dimmed (the disabled style) when nothing is marked.
test("chat window: Clear marks is the last chip, in the off style, dimmed when nothing is marked", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    c:whisperOut("Bob", "hello")
    openPicker(c, PE)
    local list = chips(c)
    local last = list[#list]
    eq(T.labelOf(last), "Clear marks")
    eq(last.peStyle, "off")
    local texts = table.concat(windowTexts(c), " | ")
    check(not texts:find("No whispers yet.", 1, true), "the empty line shows with names listed")
    c:whisperOut("Ann", "hello")
    tapHub(c, PE)
    openPicker(c, PE)
    list = chips(c)
    eq(T.labelOf(list[#list]), "Clear marks", "with no marks at all")
    eq(list[#list].peStyle, "disabled", "not dimmed with nothing marked")
    -- A new whisper marks a name again: the chip is no longer dimmed.
    c:whisperIn("Cy", "hi")
    tapHub(c, PE)
    openPicker(c, PE)
    list = chips(c)
    eq(list[#list].peStyle, "off")
end)

test("chat window: an unanswered name has the warn style and a red dot at its top-right, no NEW", function()
    local c, PE = newChat()
    c:whisperIn("Ann", "hi")
    c:whisperIn("Bob", "hi")
    c:whisperOut("Bob", "hello")
    openPicker(c, PE)
    local ann, bob = buttonLabelled(c, "Ann"), buttonLabelled(c, "Bob")
    eq(ann.peStyle, "warn")
    eq(bob.peStyle, "normal")
    check(redDot(c, bob) == nil, "a dot on an answered name")
    local dot = redDot(c, ann)
    check(dot, "no red dot on the unanswered name")
    local M = PE.UI:Metrics()
    local d, inset = M.smallFontSize * 0.7, M.gap * 0.6
    local _, br, bt = c._rect(ann)
    local dl, dr, dt, db = c._rect(dot)
    near((dl + dr) / 2, br - inset - d / 2, "dot centre x")
    near((dt + db) / 2, bt - inset - d / 2, "dot centre y")
    check(dr - dl >= d - 0.01 and dr - dl <= d * 1.05, "dot size " .. (dr - dl))
    local texts = table.concat(windowTexts(c), " | ")
    check(not texts:find("NEW", 1, true), "NEW is still shown: " .. texts)
end)

test("chat window: Settings and Close stay in the title bar", function()
    local c, PE = newChat()
    openPicker(c, PE)
    local M = PE.UI:Metrics()
    local _, pr, pt = c._rect(panelOf(c))
    local close, settings = buttonLabelled(c, "Close"), buttonLabelled(c, "Settings")
    local _, cr, ct = c._rect(close)
    local _, sr, st = c._rect(settings)
    check(pt - ct < M.button, "Close is not in the title bar")
    near(st, ct, "Settings is not beside Close")
    check(sr < cr and cr < pr, "Settings is not left of Close")
end)

test("chat options: Chat text size keeps always and gains help; the window size is a number from 70 to 150", function()
    local c, PE = T.new({})
    local look = PE:GetModule("chatLook").options
    eq(look[1].label, "Chat text size")
    eq(look[1].always, true)
    eq(look[1].help, "All chat windows.")
    local n
    for _, opt in ipairs(PE:GetModule("chat").options) do if opt.key == "scale" then n = opt end end
    eq(n.label, "Window size")
    eq(n.number, { min = 70, max = 150, step = 10, default = 100, suffix = "%", unit = "of normal" })
    eq(PE:GetModule("chat").opts.scale, 100)
end)

-- 0.23.0: row b22Arrows in the chat window: a controller player gets the bar,
-- and the chips' columns leave its width free.
local function longChat(on)
    local c, PE = newChat(function(c)
        c.world.group, c.world.guild = "raid", "Pocket Guild"
        local list = {}
        for i = 1, 10 do list[i] = { id = i, name = "Channel " .. i } end
        c.world.channels = list
    end)
    PE:SetUISetting("touch", false)
    if on then PE.db.options.ctrlLayout.b22Arrows = 1 end
    for _, n in ipairs({ "Ann", "Bob", "Cat", "Dan", "Eve", "Fay", "Hal", "Ivy", "Kim", "Lou" }) do
        c:whisperIn(n, "hi")
    end
    PE:GetModule("chat").opts.scale = 150
    local p = openPicker(c, PE)
    return c, PE, p
end

test("arrows 0.23: chat, controller player, row On, the arrows show and no chip lies under them", function()
    local c, PE, p = longChat(true)
    local area = panelOf(c).peNavArea
    check(area.upButton:IsShown(), "no arrows on a long list")
    local barLeft = c._rect(area.upButton)
    local n = 0
    for _, b in ipairs(p.buttons) do
        if b.peChatTarget or b.peChatEntry then
            local _, right = c._rect(b)
            n = n + 1
            check(right <= barLeft + 0.01, "a chip lies under the bar: " .. T.labelOf(b))
        end
    end
    check(n > 3, "too few chips seen: " .. n)
    c:assertClean("chat arrows on")
end)

test("arrows 0.23: chat, narrow screen, scale 150, row On, the window with its bar fits the screen", function()
    for _, on in ipairs({ true }) do -- 0.26.0: b22Arrows is built in, so Off no longer ships
        local c, PE = newChat(function(c)
            c.world.group, c.world.guild = "raid", "Pocket Guild"
            local list = {}
            for i = 1, 10 do list[i] = { id = i, name = "Channel " .. i } end
            c.world.channels = list
        end)
        PE:SetUISetting("touch", false)
        if on then PE.db.options.ctrlLayout.b22Arrows = 1 end
        for _, n in ipairs({ "Ann", "Bob", "Cat", "Dan", "Eve", "Fay", "Hal", "Ivy", "Kim", "Lou" }) do
            c:whisperIn(n, "hi")
        end
        rawget(c.env, "UIParent"):SetSize(900, 400)
        PE:GetModule("chat").opts.scale = 150
        openPicker(c, PE)
        local w = panelSize(c)
        check(w <= 900 + 0.01, (on and "row On" or "row Off") .. ": the window is wider than the screen: " .. w)
        eq(panelOf(c).peNavArea.upButton:IsShown(), on, "arrows shown")
        c:assertClean("chat narrow " .. tostring(on))
    end
end)

-- Final review F1: the bar's room in the fit counts only for the controller
-- player with the row On. A touch player with the row Off keeps 0.22.0's
-- window: on a 1280x800 screen at Large and 150 the short list's window is
-- 1199.36 wide in this stand-in, as 0.22.0's Chat.lua makes it (measured with
-- 1b93ef1's Chat.lua). The touch player's window that does not count its bar
-- is older than 0.23.0, known and not changed here.
test("arrows 0.23: chat, touch player, row Off, 1280x800, Large 150, the window as 0.22.0", function()
    for _, arrows in ipairs({ false, true }) do
        local c, PE = newChat(function(c)
            c.world.group, c.world.guild = "party", "Pocket Guild"
            c.world.channels = { { id = 1, name = "General" }, { id = 2, name = "Trade" } }
        end)
        PE:SetUISetting("touch", true)
        PE:SetUISetting("size", "large")
        if arrows then PE.db.options.ctrlLayout.b22Arrows = 1 end
        rawget(c.env, "UIParent"):SetSize(1280, 800)
        PE.UI:Refresh(true)
        PE:GetModule("chat").opts.scale = 150
        openPicker(c, PE)
        check(not panelOf(c).peNavArea.upButton:IsShown(), "the short list scrolls")
        local w = panelSize(c)
        check(math.abs(w - 1199.36) < 0.01, "arrows row " .. tostring(arrows) .. ": the window is "
            .. w .. " wide, 0.22.0 made it 1199.36")
        c:assertClean("chat touch 1280 " .. tostring(arrows))
    end
end)

-- 0.24.0 (item 15): the Debug log's line for a pick.
test("chat 0.24: a pick writes the line with the box closed and A lent; nothing with the Debug log off", function()
    for _, debug in ipairs({ true, false }) do
        local c = T.new({ on = { "chat" }, gamepadUI = true })
        local PE = c.PE
        if debug then PE:SetDebug(true) end
        PE.modules.chat.opts.c28Trace = 1 -- 0.31.0: the line needs Chat trace On
        PE.Chat.RowsChanged()
        tapLabel(c, PE, "Say")
        c:advance(0.2)
        local picked = {}
        for _, line in ipairs(debug and debugLines(c, "chat") or {}) do
            if line:find("^picked") then picked[#picked + 1] = line end
        end
        if debug then
            eq(picked, { "picked Say, box already open no, A lent yes, box=ChatFrame1 dock=ChatFrame1" })
        else
            eq(#(rawget(c.env, "PocketEssentialsDB").debug.lines or {}), 0, "the log has lines with the Debug log off")
        end
    end
end)

test("chat 0.24: a pick with the box already open says so", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    PE.modules.chat.opts.c28Trace = 1 -- 0.31.0: the line needs Chat trace On
    PE.Chat.RowsChanged()
    openPicker(c, PE)
    rawget(c.env, "ChatFrameUtil").OpenChat("") -- the box is open before the pick
    c:click(buttonLabelled(c, "Say"))
    c:advance(0.2)
    local picked = {}
    for _, line in ipairs(debugLines(c, "chat")) do
        if line:find("^picked") then picked[#picked + 1] = line end
    end
    eq(#picked, 1)
    check(picked[1]:find("^picked Say, box already open yes, A lent no"), picked[1])
end)

-- Final review (C4): a whisper pick's line says "a whisper" and never who it is for.
test("chat 0.24: a whisper pick's line says a whisper and holds no name", function()
    local c, PE = newChat()
    PE:SetDebug(true)
    PE.modules.chat.opts.c28Trace = 1 -- 0.31.0: the line needs Chat trace On
    PE.Chat.RowsChanged()
    c:whisperIn("Zelda", "hi")
    openPicker(c, PE)
    local chip = buttonLabelled(c, "Zelda")
    check(chip ~= nil, "no whisper chip")
    c:click(chip)
    c:advance(0.2)
    local picked = {}
    for _, line in ipairs(debugLines(c, "chat")) do
        if line:find("^picked") then picked[#picked + 1] = line end
    end
    eq(#picked, 1, table.concat(picked, " / "))
    check(picked[1]:find("^picked a whisper, box already open no, A lent "), picked[1])
    check(not picked[1]:find("Zelda", 1, true), "the line names who: " .. picked[1])
    c:assertClean()
end)

-- 0.24.0 (item 16): the bar's room counts only when the list scrolls.
local function shortWidth(touch, on, screenW, screenH, scale)
    local c, PE = newChat(function(c) c.world.group, c.world.guild = "party", "Pocket Guild" end)
    PE:SetUISetting("touch", touch)
    -- 0.26.0: b22Arrows is built in (On at every load); Off is set by hand after the load, only as
    -- the reference window without the bar.
    PE.db.options.ctrlLayout.b22Arrows = on and 1 or 0
    if screenW then rawget(c.env, "UIParent"):SetSize(screenW, screenH) end
    PE:GetModule("chat").opts.scale = scale or 100
    openPicker(c, PE)
    return panelSize(c), panelOf(c).peNavArea.upButton:IsShown(), c
end

test("arrows 0.24: chat, controller player, row On, a short list: no room for the bar", function()
    local wOff, shownOff = shortWidth(false, false, 800, 1200, 150)
    local wOn, shownOn, c = shortWidth(false, true, 800, 1200, 150)
    check(not shownOn and not shownOff, "a short list shows arrows")
    near(wOn, wOff, "the short list's window counts room for a bar it does not show")
    c:assertClean("chat short on")
end)

test("arrows 0.24: chat, controller player, row On, a long list: the bar's room counted, no chip under it", function()
    local c, PE, p = longChat(true)
    local area = panelOf(c).peNavArea
    check(area.upButton:IsShown(), "no arrows on a long list")
    check(area.viewWidth <= area:GetWidth() + 0.01, "no room kept for the bar")
    local barLeft = c._rect(area.upButton)
    for _, b in ipairs(p.buttons) do
        if b.peChatTarget or b.peChatEntry then
            local _, right = c._rect(b)
            check(right <= barLeft + 0.01, "a chip lies under the bar: " .. T.labelOf(b))
        end
    end
    -- The window with its bar still fits a narrow screen.
    local c2, PE2 = newChat(function(c)
        c.world.group, c.world.guild = "raid", "Pocket Guild"
        local list = {}
        for i = 1, 10 do list[i] = { id = i, name = "Channel " .. i } end
        c.world.channels = list
    end)
    PE2:SetUISetting("touch", false)
    PE2.db.options.ctrlLayout.b22Arrows = 1
    for _, n in ipairs({ "Ann", "Bob", "Cat", "Dan", "Eve", "Fay", "Hal", "Ivy", "Kim", "Lou" }) do c2:whisperIn(n, "hi") end
    rawget(c2.env, "UIParent"):SetSize(900, 400)
    PE2:GetModule("chat").opts.scale = 150
    openPicker(c2, PE2)
    check(panelSize(c2) <= 900 + 0.01, "the window with its bar is wider than the screen")
end)

test("arrows 0.24: a touch player's window is the same with or without the bar row", function()
    -- A touch player's short list: the row changes nothing, and the width is 0.23.0's.
    local a = shortWidth(true, false, 1280, 800, 150)
    local b = shortWidth(true, true, 1280, 800, 150)
    near(a, b, "the row changed a touch player's window")
end)

-- 0.25.0 item 9 (built in at 0.26.0): a pick in a fight with the Gamepad UI on lends A when the fight ends.
local function fightChat()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    PE:SetDebug(true)
    return c, PE, rawget(c.env, "PocketEssentialsChatKeyOwner")
end
local function saidLine(c, text)
    for _, line in ipairs(T.chatLines(c)) do
        if line:find(text, 1, true) then return true end
    end
    return false
end
local function hasLine(c, text)
    for _, line in ipairs(debugLines(c, "chat")) do
        if line == text then return true end
    end
    return false
end


-- Final review Minor 8: at the fight's end the Gamepad UI is asked again, and a lend that fails
-- says so (0.29.0: the "Chat in a fight" switch is built in, so only the Gamepad UI can have gone).
---------------------------------------------------------------------------
-- 0.28.0 (spec 2026-12-15-0.28.0-qol.md §1): the four chat rows on the Chat card, all Off.
---------------------------------------------------------------------------


local TRACE_EVENTS = { "ChatFrame.OnEditBoxShow", "ChatFrame.OnEditBoxHide", "ChatFrame.OnEditBoxFocusGained",
    "ChatFrame.OnEditBoxFocusLost", "ChatFrame.OnEditBoxPreSendText" }

-- A Gamepad UI client with the Chat picker on, the Debug log on and the given rows On.
local function rows28(on, setup)
    local c = T.new({ on = { "chat" }, gamepadUI = true, setup = setup })
    local PE = c.PE
    PE:SetDebug(true)
    local chat = PE.modules.chat
    for _, key in ipairs(on or {}) do chat.opts[key] = 1 end
    -- What a tap on the row does after saving: the module looks at its rows again.
    if PE.Chat and PE.Chat.RowsChanged then PE.Chat.RowsChanged() end
    return c, PE, rawget(c.env, "PocketEssentialsChatKeyOwner")
end

local function callbacks(c)
    local n = 0
    for _, ev in ipairs(TRACE_EVENTS) do n = n + c:registryCount(ev) end
    return n
end

local function calledNamed(c, name)
    local n = 0
    for _, call in ipairs(c.calls) do if call.name == name then n = n + 1 end end
    return n
end

-- The prompt frame whose first line is title, and its lines.
local function promptWith(c, title)
    for _, ch in ipairs(c._state(c.env.UIParent).children) do
        local lines, match = {}, false
        for _, r in ipairs(c._state(ch).regions) do
            if c._state(r).type == "FontString" then
                local t = r:GetText()
                lines[#lines + 1] = t
                if t == title then match = true end
            end
        end
        if match then return ch, lines end
    end
    return nil, {}
end

-- 0.30.4 (spec 2026-12-21-0.30.4-experimental-switch-and-fight-picks.md §3): a pick in a fight is
-- refused with a note; nothing is set, nothing is lent, nothing waits for the fight's end.
test("chat 0.30.4: a pick in a fight is refused with a note; nothing set, nothing lent, nothing waits", function()
    local c, PE, owner = fightChat()
    openPicker(c, PE)
    c:enterCombat()
    c:click(buttonLabelled(c, "Say"))
    eq(#c:callsTo("ChatFrame1EditBox:SetChatType"), 0, "a chat type was set in the fight")
    eq(c._state(owner).bindings, nil, "A lent in the fight")
    local f, lines = promptWith(c, "In a fight")
    check(f and f:IsShown(), "no note on screen")
    eq(lines, { "In a fight", "Try again when it ends" })
    check(saidLine(c, "In a fight: chat from the Quick Menu works again after it."), table.concat(T.chatLines(c), " / "))
    check(hasLine(c, "pick in a fight: refused, nothing set"), table.concat(debugLines(c, "chat"), " / "))
    c:advance(4.2)
    check(not f:IsShown(), "the note stayed")
    c:leaveCombat()
    c:advance(2)
    eq(c._state(owner).bindings, nil, "A lent after the fight")
    eq(#c:callsTo("ChatFrame1EditBox:SetChatType"), 0)
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.30.4: the Quick Menu opened in a fight dims the channels and whispers; after it they work", function()
    local c, PE, owner = fightChat()
    c:whisperIn("Ann", "hi")
    c:enterCombat()
    openPicker(c, PE)
    local say = buttonLabelled(c, "Say")
    eq(say.peStyle, "disabled")
    eq(buttonLabelled(c, "Ann").peStyle, "disabled")
    c:click(buttonLabelled(c, "Ann"))
    eq(#c:callsTo("ChatFrame1EditBox:SetTellTarget"), 0, "a whisper was set in the fight")
    c:leaveCombat()
    c:advance(1)
    openPicker(c, PE)
    eq(buttonLabelled(c, "Say").peStyle, "normal")
    c:click(buttonLabelled(c, "Say"))
    check(c._state(owner).bindings ~= nil, "A not lent out of the fight")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.30.4: a fight starting while A is lent gives A back", function()
    local c, PE, owner = fightChat()
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Say"))
    check(c._state(owner).bindings ~= nil, "A not lent")
    c:enterCombat()
    eq(c._state(owner).bindings, nil, "A kept in the fight")
    c:leaveCombat()
    c:advance(2)
    eq(c._state(owner).bindings, nil, "A lent again after the fight")
end)

local function lineLike(c, pattern)
    for _, line in ipairs(debugLines(c, "chat")) do
        if line:find(pattern) then return line end
    end
    return nil
end

-- 0.29.0 (spec §4, §5): the fight notice on the Quick Menu card, the background on the Chat card,
-- both out of the guide; trace on the Help tab (A only gone in 0.30.3); no stuck check row.
-- 0.31.0 (§5): the Chat background left the Experimental section; the Late text note stays in it.
test("chat 0.28.0: the rows are where 0.29.0 put them, Off, out of the setup guide", function()
    local c, PE = rows28()
    local function c28Of(mod)
        local out = {}
        for _, opt in ipairs(mod.options) do
            if type(opt.c28) == "string" then
                out[#out + 1] = opt.c28
                if opt.c28 == "chatDark" then
                    eq(opt.experimental, nil, opt.c28)
                else
                    eq(opt.experimental, true, opt.c28)
                end
                eq(opt.guide, false, opt.c28)
                if opt.get then eq(opt.get(mod), 0, opt.c28 .. " is not Off") end
            end
        end
        return out
    end
    eq(c28Of(PE.modules.chat), { "chatLateNote" }, "0.30.4: the fight notice row is gone; 0.30.7: Late text note")
    eq(c28Of(PE.modules.chatLook), { "chatDark" })
    local help = {}
    for i, opt in ipairs(PE.Chat.HelpRows) do
        help[i] = opt.c28
        eq(opt.experimental, false, opt.c28)
        eq(opt.get(PE.modules.chat), 0, opt.c28 .. " is not Off")
    end
    eq(help, { "c28Trace" })
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    local labels = {}
    for _, t in ipairs(settingsTexts(c)) do labels[t] = true end
    check(not labels["Chat fight notice"], "the Chat fight notice row is still on the Quick Menu tab")
    check(not labels["Chat stuck check"], "the stuck check still has a row")
end)

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): the trace's own lines. Everything else in the
-- chat log is written whatever the row says.
local TRACE_SHAPES = { "^picked ", "^opened: ", "^sent %(", "^closed: ", "^text arrived" }
local function traceLines(c)
    local out = {}
    for _, line in ipairs(debugLines(c, "chat")) do
        for _, shape in ipairs(TRACE_SHAPES) do
            if line:find(shape) then out[#out + 1] = line break end
        end
    end
    return out
end

-- The stand-in box gets a letter count the test sets (EditBox:GetNumLetters).
local function letters(c)
    local box = { n = 0 }
    rawset(c.editBox, "GetNumLetters", function() return box.n end)
    return box
end

local function arrivedLines(c)
    local out = {}
    for _, line in ipairs(debugLines(c, "chat")) do
        if line:find("^text arrived") then out[#out + 1] = line end
    end
    return out
end

local LATE_NOTE = "Part of your message reached the box after Send: press Send again."
local function lateNotes(c)
    local n = 0
    for _, line in ipairs(T.chatLines(c)) do
        if line == LATE_NOTE then n = n + 1 end
    end
    return n
end

-- 0.31.0 (§4): the stuck check is gone, so with the rows Off nothing is on the EventRegistry and
-- no trace line is written.
test("chat 0.31.0: rows Off register no chat box callback, make no timer and write no trace line", function()
    local c, PE = rows28()
    PE:SetModuleEnabled("chat", false)
    eq(callbacks(c), 0, "callbacks left with the Quick Menu off")
    local before, timers = calledNamed(c, "EventRegistry.RegisterCallback"), #c._timers
    PE:SetModuleEnabled("chat", true)
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    box.n = 5
    c:sendChat("hello")
    eq(calledNamed(c, "EventRegistry.RegisterCallback"), before)
    eq(callbacks(c), 0)
    -- Only the existing 12 s give-back timer of the tap (it was given back when chat opened).
    check(#c._timers <= timers + 1, "Chat made timers: " .. (#c._timers - timers))
    box.n = 2
    c:advance(5)
    eq(traceLines(c), {})
    check(not lineLike(c, "^A button given back"), "the usual give-back is written")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.28.0: trace adds and removes callbacks", function()
    local c, PE = rows28({ "c28Trace" })
    eq(callbacks(c), 5)
    for _, ev in ipairs(TRACE_EVENTS) do eq(c:registryCount(ev), 1, ev) end
    PE.modules.chat.opts.c28Trace = 0
    PE.Chat.RowsChanged()
    eq(callbacks(c), 0, "0.31.0: nothing stays with the row Off")
    PE.modules.chat.opts.c28Trace = 1
    PE.Chat.RowsChanged()
    eq(callbacks(c), 5)
    PE:SetModuleEnabled("chat", false)
    eq(callbacks(c), 0, "callbacks left with the Quick Menu off")
end)

test("chat 0.31.0 trace: a pick, the open, a Send and the close write one line each, with no text or names", function()
    local c, PE = rows28({ "c28Trace" })
    local box = letters(c)
    c:whisperIn("Somebody-Camelot", "hi")
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Somebody"))
    eq(traceLines(c), { "picked a whisper, box already open no, A lent yes, box=ChatFrame1 dock=ChatFrame1" })
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    box.n = 12
    c:advance(1.95)
    c:sendChat("secret words")
    box.n = 0
    c:advance(1.1)
    local got = traceLines(c)
    eq(#got, 4, table.concat(got, " / "))
    eq(got[2], "opened: t=WHISPER/? f=y sh=y act=y last=y held=y cf=none ui=n foot=y txt=0 box=ChatFrame1 dock=ChatFrame1")
    eq(got[3], "sent (type WHISPER, 12 letters)")
    check(got[4]:find("^closed: open 2%.%d s, 1 Send, held=n foot=n$"), got[4])
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not line:find("secret", 1, true), "chat text in the log: " .. line)
        check(not line:lower():find("somebody", 1, true), "a name in the log: " .. line)
        check(#line < 200, "a line the log would cut: " .. line)
    end
    -- Gone in 0.31.0: the lines that said the same at every pick, and the fields that never varied.
    for _, gone in ipairs({ "^tapped", "^chat type set", "^prompt ", "^A button ", "^box shown", "^box hidden", "^focus ",
        "^after ", "^now: ", "STUCK", "taint", " A=", " X=", " m=", " ch=" }) do
        check(not lineLike(c, gone), "still written: " .. tostring(lineLike(c, gone)))
    end
    eq(#PE.errors, 0)
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.31.0 trace: the sent line counts the letters, and 0 when the box is empty", function()
    local c, PE = rows28({ "c28Trace" })
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    box.n = 5
    c:sendChat("hello")
    box.n = 0
    c:advance(2)
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    c:sendChat("")
    c:advance(2)
    local sent = {}
    for _, line in ipairs(traceLines(c)) do
        if line:find("^sent ") then sent[#sent + 1] = line end
    end
    eq(sent, { "sent (type SAY, 5 letters)", "sent (type SAY, 0 letters)" })
    -- A box whose count cannot be read says so and raises nothing.
    rawset(c.editBox, "GetNumLetters", function() error("no count") end)
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    c:sendChat("x")
    check(lineLike(c, "^sent %(type SAY, %? letters%)$"), table.concat(traceLines(c), " / "))
    eq(#PE.errors, 0)
end)

-- The game's chat box takes and gives back the focus about ten times in one instant at login.
test("chat 0.31.0 trace: the focus flicker at login writes nothing", function()
    local c, PE = rows28({ "c28Trace" })
    for _ = 1, 10 do
        c:triggerRegistry("ChatFrame.OnEditBoxFocusGained", c.editBox)
        c:triggerRegistry("ChatFrame.OnEditBoxFocusLost", c.editBox)
    end
    c:advance(3)
    eq(traceLines(c), {})
    check(not lineLike(c, "^focus "), "a focus line is written")
    eq(#PE.errors, 0)
end)

-- The devices use the "im" chat style: the box stays shown when chat closes, so only the focus
-- says that chat opened or closed.
test("chat 0.31.0 trace: with the im chat style, where the box stays shown, an open and a close are still one line each", function()
    local c, PE = rows28({ "c28Trace" }, function(cl) cl.world.cvars.chatStyle = "im" end)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(11)
    c.closeChat()
    check(c.editBox:IsShown(), "the stand-in hid the box in the im style")
    c:advance(1.1)
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.5)
    c.closeChat()
    c:advance(1.1)
    local got = traceLines(c)
    eq(#got, 5, table.concat(got, " / "))
    check(got[2]:find("^opened: t=SAY/"), got[2])
    eq(got[3], "closed: open 11.0 s, 0 Sends, held=n foot=n")
    check(got[4]:find("^opened: t=SAY/.* sh=y "), got[4])
    eq(got[5], "closed: open 0.5 s, 0 Sends, held=n foot=n")
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 trace: the close line says what the controller still holds a second later", function()
    local c, PE = rows28({ "c28Trace" })
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(1)
    c.world.chatStuck = true
    c.closeChat()
    check(not lineLike(c, "^closed: "), "the close line did not wait for its look")
    c:advance(1.1)
    check(lineLike(c, "^closed: open 1%.0 s, 0 Sends, held=y foot=y$"), table.concat(traceLines(c), " / "))
    eq(#T.chatLines(c), 1, "something about it was said in chat: " .. table.concat(T.chatLines(c), " / "))
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 trace: an open within the second after a close comes after that close's line", function()
    local c, PE = rows28({ "c28Trace" })
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(2)
    c.closeChat()
    c:advance(0.3)
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(3)
    local got = traceLines(c)
    eq(#got, 4, table.concat(got, " / "))
    check(got[3]:find("^closed: open 2%.0 s"), got[3])
    check(got[4]:find("^opened: "), got[4])
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 trace: with Chat trace Off nothing of it runs", function()
    local c, PE = rows28({})
    tapLabel(c, PE, "Say")
    c.world.chatStuck = true
    c.env.ChatFrameUtil.OpenChat(nil)
    c.closeChat()
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(5)
    eq(traceLines(c), {})
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 trace: Chat trace switched Off drops the close line that waited, and its timers do nothing", function()
    local c, PE = rows28({ "c28Trace" })
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(1.5)
    c:sendChat("hello")
    PE.modules.chat.opts.c28Trace = 0
    PE.Chat.RowsChanged()
    local n = #traceLines(c)
    box.n = 3
    c:advance(10)
    eq(#traceLines(c), n)
    local before = #c._timers
    c:advance(10)
    check(#c._timers <= before, "a timer was made after the row went Off")
    eq(#PE.errors, 0)
end)

test("chat 0.30.7 trace: with Chat trace Off no text arrived line", function()
    local c, PE = rows28({})
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    box.n = 4
    c:advance(2.2)
    box.n = 0
    c:sendChat("abcd")
    box.n = 1
    c:advance(3)
    eq(arrivedLines(c), {})
    eq(#PE.errors, 0)
end)

-- 0.31.0 (§4): typing itself writes nothing (the looks once a second are gone).
test("chat 0.31.0 trace: typing writes no line", function()
    local c, PE = rows28({ "c28Trace" })
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    local n = #debugLines(c, "chat")
    local timers = #c._timers
    for i = 1, 9 do
        box.n = i
        c:advance(1)
    end
    eq(#debugLines(c, "chat"), n, "a line was written while typing")
    check(#c._timers <= timers, "a timer was made while typing")
    eq(#PE.errors, 0)
end)

test("chat 0.30.7 trace: letters in the box just after a send write the after-Send line once", function()
    local c, PE = rows28({ "c28Trace" })
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    box.n = 6
    c:sendChat("did fi")
    box.n = 0
    c:advance(0.1)
    eq(arrivedLines(c), {}, "an empty box after Send wrote a line")
    box.n = 1 -- the "x" lands after Send
    c:advance(0.3)
    eq(arrivedLines(c), { "text arrived after Send: 1 letters" })
    box.n = 2
    c:advance(3)
    eq(#arrivedLines(c), 1, table.concat(arrivedLines(c), " / "))
    for _, line in ipairs(debugLines(c, "chat")) do
        check(not line:find("did fi", 1, true), "chat text in the log")
    end
    eq(lateNotes(c), 0, "the trace said the note")
    eq(#PE.errors, 0)
end)

---------------------------------------------------------------------------
-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): a chat window out of the chat's tab row. The
-- guard's note at a pick, the typing line lines, the snapshot's pieces. (The two self-checks are
-- in checks_test.lua.)
---------------------------------------------------------------------------

local RESET = " To put it back: the game's Options, Social, \"Reset Chat Positions\"."
local function guardNotes(c)
    local out = {}
    for _, line in ipairs(T.chatLines(c)) do
        local at = line:find(RESET, 1, true)
        if at then out[#out + 1] = line:sub(1, at - 1) end
    end
    return out
end

-- What must never happen: a field of a chat window written, or a docking function called.
local function windowFields(c)
    local out = {}
    for i, f in ipairs(c.chatWindows) do
        out[i] = { tostring(rawget(f, "isDocked")), tostring(rawget(f, "minimized")), tostring(rawget(f, "name")),
            tostring(rawget(f, "minFrame")), f:IsShown() }
    end
    out.selected = tostring(c.chatDock.selected)
    return out
end
local function noDocking(c)
    for _, call in ipairs(c.calls) do
        check(not tostring(call.name):find("^FCF"), "a chat window function was called: " .. tostring(call.name))
    end
end

test("chat 0.31.0 guard: with every chat window in the tab row a pick says no note", function()
    for _, style in ipairs({ "classic", "im" }) do
        local c, PE = rows28({}, function(cl) cl.world.cvars.chatStyle = style end)
        tapLabel(c, PE, "Say")
        eq(guardNotes(c), {}, style)
        check(not lineLike(c, "^guard note"), style)
        eq(#PE.errors, 0)
    end
end)

test("chat 0.31.0 guard: the typing line on a minimized Combat Log out of the tab row: one note a session, and the pick goes on", function()
    local c, PE, owner = rows28()
    c:looseChatWindow(2, { minimized = true, typing = true })
    local before = windowFields(c)
    tapLabel(c, PE, "Say")
    eq(guardNotes(c), { "Chat typing is set to your \"Combat Log\" chat window, which is out of the chat's tab row, "
        .. "so the typing line may open in the wrong place." })
    check(hasLine(c, "guard note said: typing line on ChatFrame2, tab row shows ChatFrame1"), table.concat(debugLines(c, "chat"), " / "))
    -- The pick was not stopped: the chat type is set on the box the game chose and A is lent.
    eq(calledNamed(c, "ChatFrame2EditBox:SetChatType"), 1)
    eq(c._state(owner).bindings ~= nil, true, "A not lent")
    tapLabel(c, PE, "Yell")
    c:advance(20)
    tapLabel(c, PE, "Say")
    eq(#guardNotes(c), 1, "said again in the same session")
    eq(windowFields(c), before, "a chat window's field was written")
    noDocking(c)
    eq(#PE.errors, 0)
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.31.0 guard: the note needs no Debug log", function()
    local c = T.new({ on = { "chat" }, gamepadUI = true })
    local PE = c.PE
    c:looseChatWindow(2, { typing = true })
    tapLabel(c, PE, "Say")
    eq(#guardNotes(c), 1)
    eq(#(rawget(c.env, "PocketEssentialsDB").debug.lines or {}), 0, "the log has lines with the Debug log off")
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 guard: a window out of the tab row while typing stays on the main chat, im style", function()
    local c, PE = rows28({}, function(cl) cl.world.cvars.chatStyle = "im" end)
    c:looseChatWindow(3, { title = "Loot", minimized = true })
    tapLabel(c, PE, "Say")
    eq(guardNotes(c), { "Your \"Loot\" chat window is out of the chat's tab row and minimized, so typing may open in the wrong place." })
    check(hasLine(c, "guard note said: ChatFrame3 out of the tab row"), table.concat(debugLines(c, "chat"), " / "))
    eq(calledNamed(c, "ChatFrame1EditBox:SetChatType"), 1, "the pick was stopped")
    noDocking(c)
    eq(#PE.errors, 0)
end)

-- With the "classic" chat style the game always types in the main chat's line
-- (ChatFrameUtil.lua:574), so a window pulled out on purpose is no reason for a note.
test("chat 0.31.0 guard: classic chat style: a window out of the tab row gives no note, a minimized main chat does", function()
    local c, PE = rows28()
    c:looseChatWindow(2)
    tapLabel(c, PE, "Say")
    eq(guardNotes(c), {})
    rawset(c.chatFrame, "minimized", true)
    c:advance(20)
    tapLabel(c, PE, "Say")
    eq(guardNotes(c), { "The main chat window is minimized, so typing may open in the wrong place." })
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 guard: never in a fight; the first pick after it says the note", function()
    for _, pad in ipairs({ true, false }) do
        local c = T.new({ on = { "chat" }, gamepadUI = pad })
        local PE = c.PE
        PE:SetDebug(true)
        c:looseChatWindow(2, { typing = true })
        openPicker(c, PE)
        c:enterCombat()
        c:click(buttonLabelled(c, "Say"))
        c:advance(5)
        eq(guardNotes(c), {}, "a note in a fight, Gamepad UI " .. tostring(pad))
        c:leaveCombat()
        c:advance(5)
        eq(guardNotes(c), {}, "a note at the fight's end, Gamepad UI " .. tostring(pad))
        tapLabel(c, PE, "Say")
        eq(#guardNotes(c), 1, "no note at the pick after the fight, Gamepad UI " .. tostring(pad))
        eq(#PE.errors, 0)
    end
end)

test("chat 0.31.0 guard: a title with a pipe is written plain, a whisper's own window is not named, a broken read says nothing", function()
    local c, PE = rows28()
    c:looseChatWindow(2, { typing = true, title = "My |cffff0000log" })
    tapLabel(c, PE, "Say")
    eq(guardNotes(c), { "Chat typing is set to your \"My ||cffff0000log\" chat window, which is out of the chat's tab row, "
        .. "so the typing line may open in the wrong place." })
    -- The typing line on a whisper's own window (named after a player): that is the player's own
    -- doing and no note; the log never holds the name.
    local c2, PE2 = rows28()
    local f = c2:looseChatWindow(4, { typing = true, title = "Zugzug" })
    rawset(f, "isTemporary", true)
    tapLabel(c2, PE2, "Say")
    eq(guardNotes(c2), {})
    for _, line in ipairs(rawget(c2.env, "PocketEssentialsDB").debug.lines) do
        check(not line:lower():find("zugzug", 1, true), "a player's name in the log: " .. line)
    end
    check(lineLike(c2, "^typing line: box=ChatFrame4 \"a temporary window\" "), table.concat(debugLines(c2, "chat"), " / "))
    -- The game's own functions missing or raising: no note, no error, the pick goes on.
    local c3, PE3 = rows28()
    c3:looseChatWindow(2, { typing = true })
    rawset(c3.env, "FCFDock_GetSelectedWindow", function() error("no dock") end)
    rawset(c3.env, "NUM_CHAT_WINDOWS", nil)
    c3.env.ChatFrameUtil.GetLastActiveWindow = nil
    tapLabel(c3, PE3, "Say")
    eq(#guardNotes(c3), 1, "the window out of the tab row is still seen")
    eq(calledNamed(c3, "ChatFrame2EditBox:SetChatType"), 1)
    eq(#PE3.errors, 0)
    eq(#PE2.errors, 0)
    eq(#PE.errors, 0)
end)

test("chat 0.31.0: the typing line lines at a pick say whose line it is and where, whatever the trace row says", function()
    local c, PE = rows28()
    c:looseChatWindow(2, { minimized = true, typing = true })
    tapLabel(c, PE, "Say")
    eq(lineLike(c, "^typing line: "), "typing line: box=ChatFrame2 \"Combat Log\" docked=n minimized=y bar=y ownerShown=n boxShown=y"
        .. " boxVisible=y style=im last=ChatFrame2 ui=n cf=none why=pick")
    eq(lineLike(c, "^typing line at: "), "typing line at: box 144,231 304x32 TOPLEFT>ChatFrame2.BOTTOMLEFT -5,-2 | owner 149,265 294x120"
        .. " | main 32,95 430x180 | active=none selected=ChatFrame1 dock=ChatFrame1")
    -- The second line only when it changed; the first at each pick.
    c:advance(20)
    tapLabel(c, PE, "Yell")
    local first, second = 0, 0
    for _, line in ipairs(debugLines(c, "chat")) do
        if line:find("^typing line: ") then first = first + 1 end
        if line:find("^typing line at: ") then second = second + 1 end
        check(#line < 181, "a line the log would cut: " .. line)
    end
    eq({ first, second }, { 2, 1 })
    eq(traceLines(c), {}, "a trace line with the row Off")
    eq(#PE.errors, 0)
end)

test("chat 0.31.0: the longest typing line still fits the log's line", function()
    local c, PE = rows28()
    local f = c:looseChatWindow(10, { minimized = true, typing = true, title = "A very long window title indeed" })
    c.world.cvars.chatStyle = "classic"
    c.env.GamepadMode.FrameControlsManager.focusedFrame = { GetName = function() return string.rep("F", 40) end }
    c.env.GamepadMode.FrameControlsManager.isUIFocused = true
    PE.Chat.TypingLine("changed")
    local line = lineLike(c, "^typing line: ")
    check(line and #line < 181, tostring(line))
    check(line:find("\"A very long windo\"", 1, true) == nil and line:find("\"A very long wind\"", 1, true), line)
    eq(#PE.errors, 0)
end)

test("chat 0.31.0 trace: a typing line that is not the main chat's shown or hidden, and another last used line, write the typing line lines", function()
    local c, PE = rows28({ "c28Trace" })
    local _, loose = c:looseChatWindow(2)
    c:triggerRegistry("ChatFrame.OnEditBoxShow", c.editBox)
    c:triggerRegistry("ChatFrame.OnEditBoxHide", c.editBox)
    check(not lineLike(c, "^typing line"), "the main chat's own line wrote one")
    c:triggerRegistry("ChatFrame.OnEditBoxShow", loose)
    check(lineLike(c, "^typing line: box=ChatFrame2 .* why=shown$"), table.concat(debugLines(c, "chat"), " / "))
    c:triggerRegistry("ChatFrame.OnEditBoxHide", loose)
    check(lineLike(c, "^typing line: box=ChatFrame2 .* why=hidden$"), table.concat(debugLines(c, "chat"), " / "))
    -- The game's last used typing line is another one at the next open.
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    check(lineLike(c, "^typing line: box=ChatFrame1 .* last=ChatFrame1 .* why=changed$"), table.concat(debugLines(c, "chat"), " / "))
    local n = #debugLines(c, "chat")
    c.closeChat()
    c:advance(2)
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    for i, line in ipairs(debugLines(c, "chat")) do
        check(i <= n or not line:find("^typing line"), "written again with nothing changed: " .. line)
    end
    -- With the row Off none of it.
    local c2 = rows28()
    local _, loose2 = c2:looseChatWindow(2)
    c2:triggerRegistry("ChatFrame.OnEditBoxShow", loose2)
    check(not lineLike(c2, "^typing line"), "written with the row Off")
    eq(#PE.errors, 0)
end)

test("chat 0.31.0: the snapshot lists the visible typing line and a window out of the tab row, and judges neither", function()
    local c, PE = rows28()
    eq(PE.Chat.SnapshotPieces(), {}, "pieces with the box closed and every window in the tab row")
    c:looseChatWindow(2, { minimized = true, typing = true })
    local pieces = PE.Chat.SnapshotPieces()
    eq(#pieces, 2)
    eq({ pieces[1][1], pieces[1][3].skip }, { "chat typing line", true })
    eq({ pieces[2][1], pieces[2][3].skip }, { "loose chat window", true })
    check(pieces[1][2] == rawget(c.chatWindows[2], "editBox"), "not the typing line the game would use")
    check(pieces[2][2] == rawget(c.chatWindows[2], "minFrame"), "not the minimized window's small bar")
    eq(#PE.errors, 0)
end)

test("chat 0.30.7 late text note: an experimental row of the Quick Menu, Off", function()
    local c, PE = rows28()
    local row
    for _, opt in ipairs(PE.modules.chat.options) do
        if opt.c28 == "chatLateNote" then row = opt end
    end
    check(row, "no Late text note row")
    eq(row.label, "Late text note")
    eq(row.help, "If your handheld keyboard hands over part of a message after Send, says so in chat. Off: no note.")
    eq(row.experimental, true)
    eq(row.guide, false)
    eq(row.get(PE.modules.chat), 0)
    PE.db.ui.showExperimental = 1
    PE:OpenSettings("quickmenu")
    c:advance(0.2)
    local labels = {}
    for _, t in ipairs(settingsTexts(c)) do labels[t] = true end
    check(labels["Late text note"], "Late text note not drawn on the Quick Menu tab")
end)

test("chat 0.30.7 late text note: row Off registers no send callback", function()
    local c = rows28({})
    eq(c:registryCount("ChatFrame.OnEditBoxPreSendText"), 0)
    eq(callbacks(c), 0, "0.31.0: nothing is registered with every row Off")
end)

test("chat 0.30.7 late text note: row On with the trace Off registers only the send callback for it", function()
    local c, PE = rows28({ "chatLateNote" })
    eq(c:registryCount("ChatFrame.OnEditBoxPreSendText"), 1)
    eq(c:registryCount("ChatFrame.OnEditBoxShow"), 0)
    eq(c:registryCount("ChatFrame.OnEditBoxFocusGained"), 0)
    eq(c:registryCount("ChatFrame.OnEditBoxFocusLost"), 0)
    eq(c:registryCount("ChatFrame.OnEditBoxHide"), 0, "0.31.0: the stuck check and its hide callback are gone")
    PE.modules.chat.opts.chatLateNote = 0
    PE.Chat.RowsChanged()
    eq(c:registryCount("ChatFrame.OnEditBoxPreSendText"), 0)
    PE.modules.chat.opts.chatLateNote = 1
    PE.Chat.RowsChanged()
    PE:SetModuleEnabled("chat", false)
    eq(callbacks(c), 0, "callbacks left with the Quick Menu off")
end)

test("chat 0.30.7 late text note: letters back after Send say the note once, with the Debug log off", function()
    local c, PE = rows28({ "chatLateNote" })
    PE:SetDebug(false)
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    box.n = 0
    c:sendChat("did fi")
    box.n = 1
    c:advance(0.2)
    eq(lateNotes(c), 0, "said before the first look")
    c:advance(0.2)
    eq(lateNotes(c), 1)
    c:advance(2)
    eq(lateNotes(c), 1, "said twice for one send")
    eq(c.sent, { { text = "did fi", chatType = "SAY" } }, "something was sent")
    eq(#c:callsTo("ChatFrame1EditBox:SetText"), 0, "the box was changed")
    eq(#c:callsTo("ChatFrame1EditBox:SetFocus"), 0, "the box was focused")
    eq(#PE.errors, 0)
end)

test("chat 0.30.7 late text note: letters only at the second look still say it", function()
    local c, PE = rows28({ "chatLateNote" })
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:sendChat("hello")
    c:advance(1)
    eq(lateNotes(c), 0)
    box.n = 2
    c:advance(0.6)
    eq(lateNotes(c), 1)
end)

test("chat 0.30.7 late text note: an empty box after Send says nothing", function()
    local c, PE = rows28({ "chatLateNote" })
    letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:sendChat("hello")
    c:advance(3)
    eq(lateNotes(c), 0)
    eq(#PE.errors, 0)
end)

test("chat 0.30.7 late text note: nothing in a fight", function()
    local c, PE = rows28({ "chatLateNote" })
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:enterCombat()
    c:sendChat("hello")
    box.n = 1
    c:advance(3)
    eq(lateNotes(c), 0, "said in a fight")
    -- A fight starting between the send and the looks.
    c:leaveCombat()
    c:advance(1)
    box.n = 0
    c.env.ChatFrameUtil.OpenChat(nil)
    c:sendChat("again")
    box.n = 1
    c:enterCombat()
    c:advance(3)
    eq(lateNotes(c), 0, "said after a fight started")
    eq(#PE.errors, 0)
end)

test("chat 0.30.7 late text note: row Off says nothing", function()
    local c, PE = rows28({})
    local box = letters(c)
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:sendChat("hello")
    box.n = 1
    c:advance(3)
    eq(lateNotes(c), 0)
end)

-- 0.30.3 (spec 2026-12-21-0.30.3-chat-picks-set-the-channel.md): the A only row is gone; a value
-- saved by 0.28.0 to 0.30.2 is not read, so every pick sets its channel.
test("chat 0.30.3: a saved A only On still sets the channel", function()
    local c, PE, owner = rows28({ "c28AOnly" }, function(cl) cl.world.group = "party" end)
    c:whisperIn("Somebody-Camelot", "hi")
    tapLabel(c, PE, "Party")
    eq(c._state(owner).bindings ~= nil, true, "A not lent")
    local f = promptWith(c, "Press A to type")
    check(f and f:IsShown(), "no usual prompt")
    check(promptWith(c, "Press A, then X to pick the channel") == nil, "the A only prompt is back")
    eq(calledNamed(c, "ChatFrame1EditBox:SetChatType"), 1, "Party did not set the chat type")
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Somebody"))
    eq(calledNamed(c, "ChatFrame1EditBox:SetTellTarget"), 1, "the whisper did not set its target")
    check(not lineLike(c, "A only"), "an A only line in the Debug log")
    check(not saidLine(c, "A only"), "an A only line in chat")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

---------------------------------------------------------------------------
-- 0.28.0 (spec §3): quick messages.
---------------------------------------------------------------------------

local function quickPicker(setup)
    local c, PE = rows28({ "c28Quick" }, setup)
    openPicker(c, PE)
    return c, PE
end

local function quickChannelIs(setup, want)
    local c = quickPicker(setup)
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 1)
    eq(c.sent[1].chatType, want)
end

test("chat 0.28.0: quick channel: instance group, raid, party, solo", function()
    quickChannelIs(function(cl) cl.world.group = "party" cl.world.instanceGroup = true end, "INSTANCE_CHAT")
    quickChannelIs(function(cl) cl.world.group = "raid" cl.world.instanceGroup = true end, "RAID")
    quickChannelIs(function(cl) cl.world.group = "raid" end, "RAID")
    quickChannelIs(function(cl) cl.world.group = "party" end, "PARTY")
    quickChannelIs(nil, "SAY")
end)

test("chat 0.28.0: quick heading names the channel", function()
    local c = quickPicker(function(cl) cl.world.group = "party" end)
    local found
    for _, rec in ipairs(c:frames()) do
        for _, r in ipairs(rec.regions) do
            local st = c._state(r)
            if st.type == "FontString" and st.text == "Quick messages: to Party" and r:IsVisible() then found = true end
        end
    end
    check(found, "no heading 'Quick messages: to Party'")
end)

test("chat 0.28.0: quick sends inside the tap: one line, no A lent, no keyboard", function()
    local c = quickPicker()
    local binds, opens = calledNamed(c, "SetOverrideBindingClick"), calledNamed(c, "OpenChat")
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 1)
    eq(c.sent[1], { text = "Hi everyone!", chatType = "SAY" })
    eq(calledNamed(c, "SetOverrideBindingClick"), binds)
    eq(calledNamed(c, "OpenChat"), opens)
    check(not panelOf(c):IsShown(), "the window is still open after a sent line (it closes on a send)")
    -- the other two exact lines
    c:advance(11)
    openPicker(c, c.PE)
    c:click(buttonLabelled(c, "Bye"))
    c:advance(11)
    openPicker(c, c.PE)
    c:click(buttonLabelled(c, "Handheld"))
    eq(c.sent[2].text, "Thanks, take care. Bye!")
    eq(c.sent[3].text, "I'm playing on a handheld, so my replies may be slow.")
end)

test("chat 0.28.0: quick guard: 10 s per line, 3 s between lines", function()
    local c, PE = quickPicker()
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 1)
    c:advance(5)
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 1, "the same line went twice inside 10 s")
    check(saidLine(c, "Wait a moment before sending that again."), table.concat(T.chatLines(c), " / "))
    c:advance(1)
    c:click(buttonLabelled(c, "Bye"))
    eq(#c.sent, 2, "another line is fine after 3 s")
    c:advance(2)
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Handheld"))
    eq(#c.sent, 2, "two lines went inside 3 s")
    c:advance(11)
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 3, "Hello after 10 s")
end)

test("chat 0.28.0: quick refused in a fight: not sent, the chip says so", function()
    local c, PE = quickPicker()
    c:enterCombat()
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 0)
    check(saidLine(c, "Not during a fight."), table.concat(T.chatLines(c), " / "))
    check(buttonLabelled(c, "Not in a fight") ~= nil)
    c:leaveCombat()
end)

test("chat 0.28.0: quick refused while the game blocks chat", function()
    local c = quickPicker()
    c.world.chatLockdown = true
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 0)
    check(saidLine(c, "The game blocks addon chat here right now."), table.concat(T.chatLines(c), " / "))
end)

test("chat 0.28.0: quick send that throws logs a line, no Lua error", function()
    local c = quickPicker()
    c.world.chatLockdown = false
    rawset(c.env.C_ChatInfo, "SendChatMessage", function() error("boom") end)
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 0)
    check(lineLike(c, "^quick message send failed"), table.concat(debugLines(c, "chat"), " / "))
    c:assertClean()
end)

test("chat 0.28.0: quick Off draws nothing", function()
    local c, PE = rows28({})
    openPicker(c, PE)
    for _, b in ipairs(visibleButtons(c, panelOf(c))) do
        local l = T.labelOf(b)
        check(l ~= "Hello" and l ~= "Bye" and l ~= "Handheld", "chip " .. tostring(l))
    end
    eq(#c.sent, 0)
end)

---------------------------------------------------------------------------
-- 0.28.0 (spec §10): chat background darkness.
---------------------------------------------------------------------------

-- 0.29.0: on the Chat card (module chatLook).
local function darkRow(PE)
    for _, opt in ipairs(PE.modules.chatLook.options) do
        if opt.c28 == "chatDark" then return opt end
    end
end

local function darkClient(setup)
    return rows28({}, function(cl)
        for i = 4, 10 do cl.chatWindows[i]:Hide() end
        if setup then setup(cl) end
    end)
end

-- The Chat card's pending reload reason, or nil.
local function chatReload(PE)
    for _, r in ipairs(PE.reloadReasons) do if r.key == "chatLook" then return r.reason end end
    return nil
end

-- 0.29.0 (spec §1): the row is Off / Light / Medium / Dark (0, 25, 40, 60), a choices row read
-- through its `get` and `set`.
local function darkLabels(PE)
    local look = PE.modules.chatLook
    local row = darkRow(PE)
    local out = {}
    for i, choice in ipairs(row.choices(look)) do out[i] = choice.label end
    return out
end

-- Taps the choice with this label, as the settings window does.
local function darkPick(PE, label)
    local look = PE.modules.chatLook
    local row = darkRow(PE)
    for _, choice in ipairs(row.choices(look)) do
        if choice.label == label then row.set(look, choice.value) return end
    end
    error("no choice " .. label .. " in " .. table.concat(darkLabels(PE), ", "))
end

local function darkShown(PE)
    local look = PE.modules.chatLook
    local row = darkRow(PE)
    local got = row.get(look)
    for _, choice in ipairs(row.choices(look)) do
        if choice.value == got then return choice.label end
    end
    return nil
end

test("chat 0.29.0: chat background Off writes nothing and asks no reload", function()
    local c, PE = darkClient()
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
    eq(darkLabels(PE), { "Off", "Light", "Medium", "Dark" })
    eq(darkShown(PE), "Off")
    eq(c.env.ChatFrame1Background:GetAlpha(), 0.25)
    eq(chatReload(PE), nil)
    eq(PE.Chat.BoxShown(), false)
    eq(darkRow(PE).help, "How dark the box behind chat text is. Applies after a reload.")
end)

test("test_first_on_is_25_whatever_the_game_had", function()
    local c, PE = darkClient(function(cl) for i = 1, 3 do cl.chatAlphas[i] = 0.76 end end)
    darkPick(PE, "Light")
    eq({ c.chatAlphas[1], c.chatAlphas[2], c.chatAlphas[3] }, { 0.25, 0.25, 0.25 })
    eq(c.chatAlphas[4], nil, "a hidden window was written")
    eq(c.env.ChatFrame1Background:GetAlpha(), 0.25, "a texture alpha was set live")
    eq(darkShown(PE), "Light")
    eq(PE.modules.chat.opts.chatDark, 25)
    eq(PE.charDB.chatDarkWrote, 25)
    eq(chatReload(PE), "Reload to show the new chat background.")
    eq(PE.Chat.BoxShown(), true)
    check(lineLike(c, "^background 76%% %-> 25%% %(3 windows%), shows after a reload"), table.concat(debugLines(c, "chat"), " / "))
    eq(#c:callsTo("FCF_SetWindowAlpha"), 0)
end)

test("chat 0.29.0: the three strengths write 25, 40 and 60, one reload asked", function()
    local c, PE = darkClient()
    darkPick(PE, "Medium")
    eq({ c.chatAlphas[1], c.chatAlphas[2], c.chatAlphas[3] }, { 0.4, 0.4, 0.4 })
    darkPick(PE, "Dark")
    eq(c.chatAlphas[2], 0.6)
    eq(PE.charDB.chatDarkWrote, 60)
    local n = 0
    for _, r in ipairs(PE.reloadReasons) do if r.key == "chatLook" then n = n + 1 end end
    eq(n, 1)
end)

test("chat 0.29.0: chat background Off puts back each window's own value and withdraws the reload", function()
    local c, PE = darkClient(function(cl) cl.chatAlphas[2] = 0.5 cl.chatAlphas[3] = 0.1 end)
    darkPick(PE, "Medium")
    eq({ c.chatAlphas[1], c.chatAlphas[2], c.chatAlphas[3] }, { 0.4, 0.4, 0.4 })
    darkPick(PE, "Off")
    eq(darkShown(PE), "Off")
    eq({ c.chatAlphas[1], c.chatAlphas[2], c.chatAlphas[3] }, { 0.25, 0.5, 0.1 })
    eq(PE.charDB.chatDarkWas, nil)
    eq(PE.charDB.chatDarkWrote, nil)
    eq(PE.modules.chat.opts.chatDarkWas, nil)
    eq(chatReload(PE), nil, "back to what the game loaded: no reload needed")
    eq(PE.Chat.BoxShown(), false)
end)

test("chat 0.29.0: chat background waits for the fight", function()
    local c, PE = darkClient()
    c:enterCombat()
    darkPick(PE, "Medium")
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
    eq(chatReload(PE), nil)
    c:leaveCombat()
    eq(c.chatAlphas[1], 0.4)
    eq(PE.charDB.chatDarkWrote, 40)
    eq(chatReload(PE), "Reload to show the new chat background.")
end)

test("test_change_in_fight_waits", function()
    local c, PE = darkClient()
    c:enterCombat()
    darkPick(PE, "Dark")
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
    c:leaveCombat()
    eq(c.chatAlphas[3], 0.6)
end)

test("chat 0.29.0: chat background writes no oldAlpha and never calls FCF_SetWindowAlpha", function()
    local c, PE = darkClient()
    darkPick(PE, "Light")
    eq(rawget(c.chatWindows[1], "oldAlpha"), 0.25)
    eq(#c:callsTo("FCF_SetWindowAlpha"), 0)
end)

-- Final review finding 28: the game keeps chat windows per character, so the value before is too.
test("chat 0.29.0: chat background keeps the value before in this character's saved table", function()
    local c, PE = darkClient(function(cl) cl.chatAlphas[1] = 0.6 end)
    darkPick(PE, "Light")
    eq(type(PE.charDB.chatDarkWas), "table")
    eq(PE.charDB.chatDarkWas[1], 0.6)
    eq(PE.modules.chat.opts.chatDarkWas, nil, "kept in the account-wide options")
end)

test("chat 0.29.0: chat background: a value before left in the account-wide options moves to this character", function()
    local c, PE = darkClient(function(cl) cl.chatAlphas[1] = 0.7 end)
    local chat = PE.modules.chat
    chat.opts.chatDark = 25
    chat.opts.chatDarkWas = { [1] = 0.2 }
    darkPick(PE, "Off")
    eq(c.chatAlphas[1], 0.2)
    eq(chat.opts.chatDarkWas, nil)
    eq(PE.charDB.chatDarkWas, nil)
end)

-- 0.29.0 (spec §1): the row is independent of the Quick Menu: every piece Off and On again
-- leaves the background as it is.
test("chat 0.29.0: chat background: the Quick Menu Off and On leaves it alone", function()
    local c, PE = darkClient()
    darkPick(PE, "Medium")
    eq(c.chatAlphas[1], 0.4)
    local writes = #c:callsTo("SetChatWindowAlpha")
    PE:SetModuleEnabled("chat", false)
    eq(c.chatAlphas[1], 0.4)
    eq(PE.Chat.BoxShown(), true)
    PE:SetModuleEnabled("chat", true)
    eq(#c:callsTo("SetChatWindowAlpha"), writes, "the Quick Menu wrote the background")
    eq(PE.Chat.BoxShown(), true)
    eq(chatReload(PE), "Reload to show the new chat background.")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("test_off_with_all_quick_menu_pieces_off_still_works", function()
    local c, PE = darkClient()
    PE:SetModuleEnabled("chat", false)
    darkPick(PE, "Medium")
    eq(c.chatAlphas[1], 0.4)
    darkPick(PE, "Off")
    eq(c.chatAlphas[1], 0.25)
    eq(darkShown(PE), "Off")
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.29.0: a login with the row On and the value already written asks no reload", function()
    local c, PE = T.new({
        saved = { options = { chat = { chatDark = 40, qmCarried = 1, chatCarried = 1 } } },
        savedChar = { chatDarkWas = { [1] = 0.25, [2] = 0.25, [3] = 0.25 }, chatDarkWrote = 40 },
        setup = function(cl)
            for i = 4, 10 do cl.chatWindows[i]:Hide() end
            for i = 1, 3 do cl.chatAlphas[i] = 0.4 end
        end,
    })
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
    eq(c.chatAlphas[1], 0.4)
    eq(PE.Chat.BoxShown(), true)
    eq(chatReload(PE), nil)
    eq(darkShown(PE), "Medium")
end)

test("test_picker_change_survives_login", function()
    local c, PE = T.new({
        saved = { options = { chat = { chatDark = 25, qmCarried = 1, chatCarried = 1 } } },
        savedChar = { chatDarkWas = { [1] = 0.25, [2] = 0.25, [3] = 0.25 }, chatDarkWrote = 25 },
        setup = function(cl)
            for i = 4, 10 do cl.chatWindows[i]:Hide() end
            for i = 1, 3 do cl.chatAlphas[i] = 0.5 end -- changed with the game's colour picker
        end,
    })
    eq(#c:callsTo("SetChatWindowAlpha"), 0, "the login wrote over the picker's value")
    eq(c.chatAlphas[1], 0.5)
    eq(darkShown(PE), "Custom (50%)")
    eq(chatReload(PE), nil)
    -- Off with the picker's value: put the earlier one back, never shown as Custom after.
    darkPick(PE, "Off")
    eq(darkShown(PE), "Off")
end)

test("test_choice_after_custom_takes_over", function()
    local c, PE = T.new({
        saved = { options = { chat = { chatDark = 25, qmCarried = 1, chatCarried = 1 } } },
        savedChar = { chatDarkWas = { [1] = 0.25, [2] = 0.25, [3] = 0.25 }, chatDarkWrote = 25 },
        setup = function(cl)
            for i = 4, 10 do cl.chatWindows[i]:Hide() end
            for i = 1, 3 do cl.chatAlphas[i] = 0.5 end
        end,
    })
    eq(darkShown(PE), "Custom (50%)")
    darkPick(PE, "Light") -- the same step as saved still takes over
    eq({ c.chatAlphas[1], c.chatAlphas[2], c.chatAlphas[3] }, { 0.25, 0.25, 0.25 })
    eq(darkShown(PE), "Light")
    eq(PE.charDB.chatDarkWrote, 25)
    darkPick(PE, "Dark")
    eq(c.chatAlphas[1], 0.6)
    eq(darkShown(PE), "Dark")
end)

test("test_custom_never_shows_with_the_row_off", function()
    local c, PE = darkClient(function(cl) for i = 1, 3 do cl.chatAlphas[i] = 0.5 end end)
    eq(darkShown(PE), "Off")
    eq(darkLabels(PE), { "Off", "Light", "Medium", "Dark" })
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
end)

test("test_picker_was_off_before_update_clears_chatDark", function()
    local c, PE = T.new({ saved = { options = { chat = { chatDark = 85 } } } })
    eq(PE.modules.chat.opts.chatDark, nil)
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
    eq(darkShown(PE), "Off")
end)

-- The old 0-100 saved value becomes 0, 25, 40 or 60, once.
test("test_carry", function()
    local want = { [0] = 0, [20] = 25, [40] = 40, [55] = 60, [76] = 25, [85] = 25 }
    for old, new in pairs(want) do
        local c, PE = T.new({
            saved = { enabled = { chat = true }, options = { chat = { chatDark = old, qmCarried = 1 } } },
        })
        eq(PE.Chat.DarkCarry(old), new, "Carry(" .. old .. ")")
        eq(PE.modules.chat.opts.chatDark, new, "saved " .. old)
        eq(PE.modules.chat.opts.chatCarried, 1)
    end
end)

test("test_carry_writes_the_new_percent_once_and_not_again", function()
    local setup = function(cl)
        for i = 4, 10 do cl.chatWindows[i]:Hide() end
        for i = 1, 3 do cl.chatAlphas[i] = 0.85 end
    end
    local c, PE = T.new({
        saved = { enabled = { chat = true }, options = { chat = { chatDark = 85, qmCarried = 1 } } },
        savedChar = { chatDarkWas = { [1] = 0.25, [2] = 0.25, [3] = 0.25 } },
        setup = setup,
    })
    eq(PE.modules.chat.opts.chatDark, 25)
    eq({ c.chatAlphas[1], c.chatAlphas[2], c.chatAlphas[3] }, { 0.25, 0.25, 0.25 })
    eq(PE.charDB.chatDarkWrote, 25)
    eq(chatReload(PE), "Reload to show the new chat background.", "the game loaded 85%, shows 25% after a reload")
end)

-- Final review finding 18.
test("chat 0.28.0: Chat picker Off in a fight with the background never used logs no wait", function()
    local c, PE = darkClient()
    c:enterCombat()
    PE:SetModuleEnabled("chat", false)
    check(not hasLine(c, "background waits for the fight"), table.concat(debugLines(c, "chat"), " / "))
    c:leaveCombat()
    eq(#c:callsTo("SetChatWindowAlpha"), 0)
end)

-- Final review finding 11.
---------------------------------------------------------------------------
-- Final review finding 13: the 0.28.0 chat rows with the game's Gamepad UI off.
---------------------------------------------------------------------------

local function rows28NoPad(on, setup)
    local c = T.new({ on = { "chat" }, gamepadUI = false, setup = setup })
    local PE = c.PE
    PE:SetDebug(true)
    local chat = PE.modules.chat
    for _, key in ipairs(on or {}) do chat.opts[key] = 1 end
    if PE.Chat and PE.Chat.RowsChanged then PE.Chat.RowsChanged() end
    return c, PE, rawget(c.env, "PocketEssentialsChatKeyOwner")
end

test("chat 0.28.0, Gamepad UI off: trace lines are written without errors", function()
    local c, PE = rows28NoPad({ "c28Trace" })
    tapLabel(c, PE, "Say")
    c.env.ChatFrameUtil.OpenChat(nil)
    c:advance(0.05)
    c:sendChat("secret words")
    c.closeChat()
    c:advance(1.1)
    check(lineLike(c, "^picked Say, box already open no, A lent no, box=ChatFrame1 dock=ChatFrame1$"), table.concat(debugLines(c, "chat"), " / "))
    check(lineLike(c, "^sent %(type SAY, "), table.concat(debugLines(c, "chat"), " / "))
    check(lineLike(c, "^closed: open "), table.concat(debugLines(c, "chat"), " / "))
    for _, line in ipairs(rawget(c.env, "PocketEssentialsDB").debug.lines) do
        check(not line:find("secret", 1, true), "chat text in the log: " .. line)
    end
    eq(#PE.errors, 0)
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

test("chat 0.28.0, Gamepad UI off: quick messages still send", function()
    local c, PE = rows28NoPad({ "c28Quick" })
    openPicker(c, PE)
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 1)
    eq(c.sent[1], { text = "Hi everyone!", chatType = "SAY" })
    eq(#PE.errors, 0)
end)

test("chat 0.28.0, Gamepad UI off: a saved fight notice and A only step aside without errors", function()
    local c, PE, owner = rows28NoPad({ "c28AOnly", "c28Fight" }, function(cl) cl.world.group = "party" end)
    tapLabel(c, PE, "Party")
    eq(c._state(owner).bindings, nil, "A lent without the Gamepad UI")
    openPicker(c, PE)
    c:enterCombat()
    c:click(buttonLabelled(c, "Party"))
    check(promptWith(c, "In a fight") == nil or not promptWith(c, "In a fight"):IsShown(), "fight notice without the Gamepad UI")
    c:leaveCombat()
    eq(c._state(owner).bindings, nil, "A lent after the fight without the Gamepad UI")
    eq(#PE.errors, 0)
    eq(#c:problems(), 0, table.concat(c:problems(), " / "))
end)

---------------------------------------------------------------------------
-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42.md §4): the Quick Menu, four independent pieces
-- in the PE button's window. Each piece is its own switch (a row of the Quick Menu card); the
-- window opens while at least one is on and draws only those.
---------------------------------------------------------------------------

local QM_LABELS = { talk = "Talk in", whispers = "Whispers", quick = "Quick messages", mount = "Mount square" }

-- The Quick Menu card's row for a piece.
local function pieceRow(PE, name)
    for _, opt in ipairs(PE.modules.chat.options) do
        if opt.label == QM_LABELS[name] then return opt end
    end
    error("no Quick Menu row " .. tostring(QM_LABELS[name]), 2)
end

-- A tap on a piece's On or Off, the way the settings row saves it (Settings.lua ChooseHandler).
local function setPiece(c, PE, name, on)
    pieceRow(PE, name).set(PE.modules.chat, on and 1 or 0)
    c:advance(0.1)
end

-- Which events the Quick Menu (module "chat") has registered: its own RegisterEvent and
-- UnregisterEvent are watched; a switch-off forgets them all, as the core does.
local function spyEvents(PE)
    local chat = PE.modules.chat
    local reg = {}
    local register, unregister, onDisable = chat.RegisterEvent, chat.UnregisterEvent, chat.OnDisable
    chat.RegisterEvent = function(self, event, ...) reg[event] = true return register(self, event, ...) end
    chat.UnregisterEvent = function(self, event, ...) reg[event] = nil return unregister(self, event, ...) end
    chat.OnDisable = function(self, ...)
        onDisable(self, ...)
        for k in pairs(reg) do reg[k] = nil end
    end
    return function(event) return PE:IsModuleEnabled("chat") and reg[event] == true end
end

-- A client with no piece on, then the given pieces switched on through their rows.
local function qmClient(pieces, o)
    o = o or {}
    local c, PE = T.new({ gamepadUI = o.gamepadUI, setup = o.setup })
    local isReg = spyEvents(PE)
    for _, name in ipairs(pieces or {}) do setPiece(c, PE, name, true) end
    return c, PE, isReg
end

-- The window's visible texts, as a set.
local function windowShown(c)
    local out = {}
    walk(c, panelOf(c), function(w)
        for _, r in ipairs(c._state(w).regions) do
            local st = c._state(r)
            if st.type == "FontString" and r:IsVisible() and st.text and st.text ~= "" then out[st.text] = r end
        end
    end)
    return out
end

local function chipLabels(c)
    local out = {}
    for _, b in ipairs(visibleButtons(c, panelOf(c))) do
        local l = T.labelOf(b)
        if l ~= "Settings" and l ~= "Close" then out[#out + 1] = l end
    end
    return out
end

local PIECE_HEAD = { talk = "Talk in", whispers = "Whispers", quick = "Quick messages: to Say", mount = "Mount" }

test("test_each_piece_alone_opens_window_and_draws_only_itself", function()
    for _, name in ipairs({ "talk", "whispers", "quick", "mount" }) do
        local c, PE = qmClient({ name })
        check(PE:IsModuleEnabled("chat"), name .. ": the Quick Menu is not on")
        tapHub(c, PE)
        check(panelOf(c) and panelOf(c):IsShown(), name .. ": the window did not open")
        check(not (settingsOf(c) and settingsOf(c):IsShown()), name .. ": the settings opened")
        local shown = windowShown(c)
        for other, head in pairs(PIECE_HEAD) do
            if other == name then
                check(shown[head], name .. ": no heading " .. head)
            else
                check(not shown[head], name .. ": the heading of " .. other .. " is drawn: " .. head)
            end
        end
        if name == "whispers" then
            check(shown["No whispers yet."], "whispers: no 'No whispers yet.'")
        else
            check(not shown["No whispers yet."], name .. ": 'No whispers yet.' with Whispers off")
        end
        local want = ({ talk = { "Say", "Yell" }, whispers = {}, quick = { "Hello", "Bye", "Handheld" }, mount = { "?" } })[name]
        eq(chipLabels(c), want, name .. ": the chips")
        -- No gap above the first piece: its heading starts at the top of the list.
        local _, _, headTop = c._rect(shown[PIECE_HEAD[name]])
        local _, _, childTop = c._rect(panelOf(c).peNavArea.child)
        check(math.abs(headTop - childTop) < 0.01, name .. ": the first piece starts " .. (childTop - headTop) .. " below the top")
        c:assertClean(name)
    end
end)

test("test_each_piece_alone: two pieces stack with one gap, in the window's order", function()
    local c, PE = qmClient({ "quick", "talk" })
    tapHub(c, PE)
    local shown = windowShown(c)
    check(shown["Talk in"] and shown["Quick messages: to Say"], "both headings")
    check(not shown["Whispers"] and not shown["No whispers yet."], "Whispers drawn while off")
    local _, _, talkTop = c._rect(shown["Talk in"])
    local _, _, quickTop = c._rect(shown["Quick messages: to Say"])
    check(talkTop > quickTop, "Talk in is not above Quick messages")
    local c2, PE2 = qmClient({ "talk", "whispers", "quick", "mount" })
    -- 0.33.4: the square is drawn beside other pieces only when the character owns a mount.
    rawset(c2.env, "C_MountJournal", {
        GetMountIDs = function() return { 11 } end,
        GetMountInfoByID = function(id) return "Brown Horse", 5011, 1011, false, true, 1, false, false, nil, false, true, id end,
        SummonByID = function() end, Dismiss = function() end,
    })
    tapHub(c2, PE2)
    local all = windowShown(c2)
    local tops = {}
    for _, head in ipairs({ "Talk in", "Quick messages: to Say", "Whispers", "Mount" }) do
        check(all[head], "no heading " .. head)
        local _, _, t = c2._rect(all[head])
        tops[#tops + 1] = t
    end
    for i = 2, #tops do check(tops[i - 1] > tops[i], "the pieces are not in the order Talk in, Quick messages, Whispers, Mount") end
end)

-- Ruling after the review: the 0.28.0 window stays as it was (the owner's window looks the same):
-- with Talk in, Quick messages and Whispers on, every heading and the first chip of each sit where
-- 0.28.0 (commit 40b80b9) put them: Talk in at the top, Quick messages one grid and a gap under
-- it, Whispers one heading, one chip row and a gap under that.
test("test_window_keeps_the_0.28.0_order_and_places", function()
    local c, PE = qmClient({ "talk", "quick", "whispers" })
    tapHub(c, PE)
    local M = PE.UI:Metrics()
    local gap, head = M.gap, M.smallFontSize * 1.15 + M.gap * 0.4
    local shown = windowShown(c)
    local _, _, childTop = c._rect(panelOf(c).peNavArea.child)
    local function below(region) local _, _, t = c._rect(region) return childTop - t end
    local function near(a, b, what) check(math.abs(a - b) < 0.01, what .. ": " .. a .. ", expected " .. b) end
    -- Say and Yell: one row of chips (GridHeight(2) = one button).
    local quickTop = head + M.button + gap * 1.5
    local whispersTop = quickTop + head + M.button + gap * 1.5
    near(below(shown["Talk in"]), 0, "Talk in")
    near(below(buttonLabelled(c, "Say")), head, "Say")
    near(below(shown["Quick messages: to Say"]), quickTop, "Quick messages")
    near(below(buttonLabelled(c, "Hello")), quickTop + head, "Hello")
    near(below(shown["Whispers"]), whispersTop, "Whispers")
    near(below(shown["No whispers yet."]), whispersTop + head, "No whispers yet.")
    -- The Quick Menu tab's switches follow the same order.
    local labels = {}
    for _, opt in ipairs(PE.modules.chat.options) do
        for _, l in pairs(QM_LABELS) do if opt.label == l then labels[#labels + 1] = l end end
    end
    eq(labels, { "Talk in", "Quick messages", "Whispers", "Mount square" })
    c:assertClean()
end)

test("test_no_piece_on_tap_opens_settings", function()
    local c, PE = qmClient({})
    check(not PE:IsModuleEnabled("chat"), "the Quick Menu is on with no piece")
    tapHub(c, PE)
    check(settingsOf(c) and settingsOf(c):IsShown(), "the tap did not open the settings")
    check(not (panelOf(c) and panelOf(c):IsShown()), "the window opened with no piece on")
    PE:CloseSettings()
    -- On, then Off again: the handler goes with the last piece.
    setPiece(c, PE, "talk", true)
    tapHub(c, PE)
    check(panelOf(c):IsShown(), "Talk in on: the window did not open")
    tapHub(c, PE)
    setPiece(c, PE, "talk", false)
    check(not PE:IsModuleEnabled("chat"), "the Quick Menu stayed on with its last piece off")
    eq(PE:IsModuleSavedOn("chat"), false)
    tapHub(c, PE)
    check(settingsOf(c):IsShown(), "the tap did not open the settings after the last piece went off")
    check(not panelOf(c):IsShown(), "the window opened with no piece on")
    c:assertClean()
end)

test("test_whisper_events_only_with_whispers_piece", function()
    local c, PE, isReg = qmClient({ "talk" })
    check(not isReg("CHAT_MSG_WHISPER") and not isReg("CHAT_MSG_WHISPER_INFORM"), "whisper events with Whispers off")
    check(not isReg("CHAT_MSG_BN_WHISPER") and not isReg("CHAT_MSG_BN_WHISPER_INFORM"), "Battle.net whisper events with Whispers off")
    c:whisperIn("Ann", "hi")
    eq(whispers(PE), {}, "a whisper was noted with Whispers off")
    eq(badge(c, PE), nil)
    setPiece(c, PE, "whispers", true)
    check(isReg("CHAT_MSG_WHISPER") and isReg("CHAT_MSG_WHISPER_INFORM"), "no whisper events with Whispers on")
    check(isReg("CHAT_MSG_BN_WHISPER") and isReg("CHAT_MSG_BN_WHISPER_INFORM"), "no Battle.net whisper events with Whispers on")
    c:whisperIn("Bob", "hi")
    eq(savedList(PE), { { name = "Bob", unanswered = true } })
    eq(badge(c, PE), "1")
    setPiece(c, PE, "whispers", false)
    check(not isReg("CHAT_MSG_WHISPER") and not isReg("CHAT_MSG_WHISPER_INFORM"), "whisper events stay after Whispers off")
    check(not isReg("CHAT_MSG_BN_WHISPER") and not isReg("CHAT_MSG_BN_WHISPER_INFORM"), "Battle.net whisper events stay after Whispers off")
    eq(badge(c, PE), nil, "the badge stays with Whispers off")
    c:whisperIn("Cy", "hi")
    eq(#whispers(PE), 1, "a whisper was noted after Whispers went off")
    c:assertClean()
end)

test("test_type_key_and_fight_rails_only_with_a_chat_opening_piece", function()
    local c, PE, isReg = qmClient({ "mount" }, { gamepadUI = true })
    check(PE:IsModuleEnabled("chat"), "Mount square alone did not switch the Quick Menu on")
    check(not isReg("PLAYER_REGEN_DISABLED"), "Mount square alone listens for fights")
    eq(c:registryCount("ChatFrame.OnEditBoxHide"), 0, "Mount square alone watches the chat box")
    for _, name in ipairs({ "talk", "whispers", "quick" }) do
        setPiece(c, PE, name, true)
        check(isReg("PLAYER_REGEN_DISABLED"), name .. ": no fight rail")
        eq(c:registryCount("ChatFrame.OnEditBoxHide"), 0, name .. ": 0.31.0: no stuck check any more")
        setPiece(c, PE, name, false)
        check(not isReg("PLAYER_REGEN_DISABLED"), name .. " off: the fight rail stays")
        eq(c:registryCount("ChatFrame.OnEditBoxHide"), 0, name .. " off: the stuck check stays")
    end
    c:assertClean()
end)

-- Ruling after the review: Quick messages follow the group as in 0.28.0 (instance group, raid,
-- party, otherwise Say), whether Talk in is on or off.
test("test_quick_message_follows_the_group_with_talk_off", function()
    local c, PE = qmClient({ "quick" }, { setup = function(cl) cl.world.group = "party" end })
    tapHub(c, PE)
    check(windowShown(c)["Quick messages: to Party"], "the heading does not say Party")
    c:click(buttonLabelled(c, "Hello"))
    eq(#c.sent, 1)
    eq(c.sent[1], { text = "Hi everyone!", chatType = "PARTY" })
    -- Alone: Say.
    local c2, PE2 = qmClient({ "quick" })
    tapHub(c2, PE2)
    check(windowShown(c2)["Quick messages: to Say"], "the heading does not say Say")
    c2:click(buttonLabelled(c2, "Hello"))
    eq(c2.sent[1], { text = "Hi everyone!", chatType = "SAY" })
end)

-- The saved settings of an older version: enabled.chat is the old Chat picker switch.
local function carried(enabled, options, debugOn)
    local saved = { enabled = { chat = enabled }, options = { chat = options } }
    if debugOn then saved.debug = { on = true } end
    local c, PE = T.new({ saved = saved })
    return c, PE, PE.modules.chat.opts
end

test("test_carry_over", function()
    -- Chat picker on, Quick messages and Quick slots on: all four kept; the stuck check's old row
    -- value is dropped.
    local c, PE, o = carried(true, { c28Quick = 1, quickSlots = 1, chatDark = 40, c28Stuck = 1 })
    eq({ o.qmTalk, o.qmWhispers, o.c28Quick, o.quickSlots, o.qmCarried, o.chatDark }, { 1, 1, 1, 1, 1, 40 })
    eq(o.c28Stuck, nil, "c28Stuck kept")
    check(PE:IsModuleEnabled("chat"), "picker on: the Quick Menu is off")
    eq(PE.db.enabled.chat, true)
    -- Chat picker on, nothing else: Talk in and Whispers.
    c, PE, o = carried(true, {})
    eq({ o.qmTalk, o.qmWhispers, o.c28Quick == 1, o.quickSlots == 1, o.qmCarried }, { 1, 1, false, false, 1 })
    tapHub(c, PE)
    eq(readPicker(c).targets, { "Say", "Yell" })
    check(windowShown(c)["Whispers"], "the owner's window lost its Whispers")
    -- Chat picker off, Quick messages and Quick slots on: all four off, both cleared, the
    -- background Off.
    c, PE, o = carried(nil, { c28Quick = 1, quickSlots = 1, chatDark = 40, c28Stuck = 1 })
    eq({ o.qmTalk == 1, o.qmWhispers == 1, o.c28Quick == 1, o.quickSlots == 1, o.chatDark, o.qmCarried },
        { false, false, false, false, nil, 1 })
    eq(o.c28Stuck, nil, "c28Stuck kept")
    eq(#c:callsTo("SetChatWindowAlpha"), 0, "the leftover chat background was written to the game at login")
    check(not PE:IsModuleEnabled("chat"), "picker off: the Quick Menu is on")
    eq(PE:IsModuleSavedOn("chat"), false)
    tapHub(c, PE)
    check(settingsOf(c):IsShown(), "picker off: the PE button no longer opens the settings")
    -- Once: a carried table keeps what the player chose since.
    c, PE, o = carried(false, { qmCarried = 1, c28Quick = 1 })
    eq(o.c28Quick, 1, "carried again")
    check(PE:IsModuleEnabled("chat"), "Quick messages alone did not switch the Quick Menu on")
    eq(PE.db.enabled.chat, true)
    c, PE, o = carried(true, { qmCarried = 1, qmTalk = 0, qmWhispers = 0 })
    eq({ o.qmTalk, o.qmWhispers }, { 0, 0 }, "carried again")
    check(not PE:IsModuleEnabled("chat"), "no piece on, but the Quick Menu is on")
    eq(PE:IsModuleSavedOn("chat"), false)
    -- A new player: nothing saved, every piece off.
    local c3, PE3 = T.new({})
    local o3 = PE3.modules.chat.opts
    eq({ o3.qmTalk == 1, o3.qmWhispers == 1, o3.c28Quick == 1, o3.quickSlots == 1, o3.qmCarried }, { false, false, false, false, 1 })
    check(not PE3:IsModuleEnabled("chat"), "a new player has the Quick Menu on")
    c3:assertClean()
end)

-- 0.31.0 (§5): the saved values of three rows that are gone (A only, the fight notice, the stuck
-- check) are dropped at every load, also from a table the carry-over already went through; what
-- the player still uses stays.
test("0.31.0: the dead saved chat keys are dropped at load, the others stay", function()
    local c, PE, o = carried(true, { qmCarried = 1, qmTalk = 1, c28Quick = 1, c28Trace = 1, chatDark = 40,
        c28AOnly = 1, c28Fight = 1, c28Stuck = 1 })
    eq({ o.c28AOnly, o.c28Fight, o.c28Stuck }, {}, "a dead key is still saved")
    eq({ o.qmTalk, o.c28Quick, o.c28Trace, o.chatDark, o.qmCarried }, { 1, 1, 1, 40, 1 })
    local saved = PE.db.options.chat
    eq({ saved.c28AOnly, saved.c28Fight, saved.c28Stuck }, {}, "a dead key is still in the saved table")
    -- A 0 (the row was Off) goes as well.
    c, PE, o = carried(nil, { c28AOnly = 0, c28Fight = 0, c28Stuck = 0 })
    eq({ o.c28AOnly, o.c28Fight, o.c28Stuck }, {})
    c:assertClean()
end)

test("test_login_line_names_the_pieces", function()
    local c = carried(true, { c28Quick = 1 }, true)
    -- 0.31.0 (§4): the two rows are on the same line; no line of their own at login.
    check(lineLike(c, "^quick menu: pieces talk=1 whispers=1 quick=1 mount=0 reset=0, trace off, late text note off$"), table.concat(debugLines(c, "chat"), " / "))
    check(not lineLike(c, "rows: "), "the rows still have a login line of their own")
end)

test("test_piece_switched_in_a_fight_waits", function()
    -- From nothing: saved at once, the Quick Menu starts when the fight ends.
    local c, PE, isReg = qmClient({})
    c:enterCombat()
    setPiece(c, PE, "talk", true)
    eq(PE.modules.chat.opts.qmTalk, 1, "not saved at once")
    check(not PE:IsModuleEnabled("chat"), "the Quick Menu started in the fight")
    c:leaveCombat()
    c:advance(0.1)
    check(PE:IsModuleEnabled("chat"), "the Quick Menu did not start when the fight ended")
    -- An open window is drawn again only after the fight.
    tapHub(c, PE)
    c:enterCombat()
    setPiece(c, PE, "quick", true)
    setPiece(c, PE, "whispers", true)
    eq(PE.modules.chat.opts.c28Quick, 1)
    check(not windowShown(c)["Quick messages: to Say"], "the window was drawn again in the fight")
    check(not isReg("CHAT_MSG_WHISPER"), "whisper events registered in the fight")
    c:leaveCombat()
    c:advance(0.1)
    check(windowShown(c)["Quick messages: to Say"], "the window was not drawn again after the fight")
    check(isReg("CHAT_MSG_WHISPER"), "no whisper events after the fight")
    c:assertClean()
end)

-- Review minor 2: after a failed start (or while stepped aside) the core would refuse to start
-- the Quick Menu, so a piece tap that leaves the saved switch as it is does not call it (no
-- misleading "switched on in the settings" line).
test("test_piece_tap_after_a_failed_start_leaves_the_core_alone", function()
    local c, PE = qmClient({})
    PE:SetDebug(true)
    PE.modules.chat.OnEnable = function() error("start broke", 0) end
    setPiece(c, PE, "talk", true)
    eq(PE:IsModuleSavedOn("chat"), true)
    eq((PE:GetModuleState("chat")), "failed")
    local function switchedLines()
        local n = 0
        for _, line in ipairs(debugLines(c, "chat")) do if line == "switched on in the settings" then n = n + 1 end end
        return n
    end
    eq(switchedLines(), 1)
    setPiece(c, PE, "quick", true)
    setPiece(c, PE, "whispers", true)
    eq(switchedLines(), 1, "a piece tap called the core again")
    eq(PE.modules.chat.opts.c28Quick, 1)
end)

---------------------------------------------------------------------------
-- 0.30.0 (spec §6): chat kept over a reload (the Chat card, module chatLook)
---------------------------------------------------------------------------

local KEEP_ROW = "Keep chat over a reload"

local function keepRow(PE)
    for _, opt in ipairs(PE.modules.chatLook.options) do
        if opt.label == KEEP_ROW then return opt end
    end
end

-- A stand-in for a game chat window's history, the way ScrollingMessageFrame.lua keeps it:
-- GetMessageInfo(1) is the oldest line; AddMessage adds at the newest end; BackFillMessage
-- inserts BEHIND the oldest and does nothing when the buffer is full (CircularBuffer PushBack).
-- m.lines[i] = { text, r, g, b }; m.backfills counts the calls; m.fail makes BackFillMessage raise.
local function modelFrame(frame, max, withBackFill)
    local m = { lines = {}, backfills = 0, max = max or 128 }
    rawset(frame, "GetNumMessages", function() return #m.lines end)
    rawset(frame, "GetMaxLines", function() return m.max end)
    rawset(frame, "GetMessageInfo", function(_, i)
        local e = m.lines[i]
        if e then return e[1], e[2], e[3], e[4] end
    end)
    rawset(frame, "AddMessage", function(_, text, r, g, b)
        table.insert(m.lines, { text, r, g, b })
        if #m.lines > m.max then table.remove(m.lines, 1) end
    end)
    if withBackFill ~= false then
        rawset(frame, "BackFillMessage", function(_, text, r, g, b)
            m.backfills = m.backfills + 1
            if m.fail then error("backfill refused") end
            if #m.lines < m.max then table.insert(m.lines, 1, { text, r, g, b }) end
        end)
    end
    return m
end

local function texts(m)
    local out = {}
    for i, e in ipairs(m.lines) do out[i] = e[1] end
    return out
end

-- A client with the windows modelled. opts.on: the row On at login; opts.keep: the saved copy;
-- opts.setup(c, models): more set-up before the addon loads. Windows 1, 2 (the combat log) and 3
-- are shown, the others hidden. Returns c, PE, models.
local function keepClient(opts)
    opts = opts or {}
    local models = {}
    local saved = { options = {} }
    if opts.on then saved.options.chatLook = { chatKeep = 1 } end
    local charDB = opts.keep and { chatKeep = opts.keep } or {}
    local c, PE = T.new({ saved = saved, savedChar = charDB, setup = function(cl)
        for i = 4, 10 do cl.chatWindows[i]:Hide() end
        for i = 1, 3 do models[i] = modelFrame(cl.chatWindows[i], opts.max, not (opts.noBackFill and i == 1)) end
        if opts.setup then opts.setup(cl, models) end
    end })
    PE:SetDebug(true)
    return c, PE, models
end

local function numbered(prefix, n)
    local out = {}
    for i = 1, n do out[i] = { prefix .. i, 0.5, 0.25, 1 } end
    return out
end

local function fill(m, prefix, n)
    for i = 1, n do table.insert(m.lines, { prefix .. i, 0.5, 0.25, 1 }) end
end

local function charSaved(c) return rawget(c.env, "PocketEssentialsCharDB") end

test("chat 0.30.0: the keep row is Off, experimental, out of the setup guide, with the real line count", function()
    local _, PE = keepClient()
    local row = keepRow(PE)
    check(row, "no Keep chat over a reload row")
    eq(row.experimental, true)
    eq(row.guide, false)
    eq(row.get(PE.modules.chatLook), 0)
    eq(row.help, "Brings back up to the last 100 lines of each chat window after a reload or relog. Other players' messages are saved too.")
end)

test("test_save_at_logout_last_100_per_window", function()
    local c, PE, models = keepClient({ on = true, setup = function(_, mm) fill(mm[1], "a", 150) fill(mm[3], "c", 5) end })
    c:fire("PLAYER_LOGOUT")
    local keep = charSaved(c).chatKeep
    eq(#keep[1].lines, 100)
    eq(keep[1].tab, "Chat 1")
    eq(keep[1].lines[1], { "a51", 0.5, 0.25, 1 })
    eq(keep[1].lines[100], { "a150", 0.5, 0.25, 1 })
    eq(#keep[3].lines, 5)
    eq(keep[4], nil, "a hidden window was saved")
    eq(#models[1].lines, 150, "the window itself was changed")
end)

test("test_combat_log_window_never_saved", function()
    local c = keepClient({ on = true, setup = function(_, mm) fill(mm[1], "a", 3) fill(mm[2], "log", 10) end })
    c:fire("PLAYER_LOGOUT")
    local keep = charSaved(c).chatKeep
    eq(keep[2], nil)
    eq(#keep[1].lines, 3)
end)

test("test_secret_and_bn_code_lines_skipped", function()
    local c = keepClient({ on = true, setup = function(cl, mm)
        fill(mm[1], "a", 2)
        table.insert(mm[1].lines, { "|Kg12|k said hi", 1, 1, 1 })
        table.insert(mm[1].lines, { cl:secret("hidden"), 1, 1, 1 })
        table.insert(mm[1].lines, { "ok", cl:secret(1), 1, 1 })
        table.insert(mm[1].lines, { 42, 1, 1, 1 })
        table.insert(mm[1].lines, { "last", 1, 1, 1 })
    end })
    c:fire("PLAYER_LOGOUT")
    local got = {}
    for i, e in ipairs(charSaved(c).chatKeep[1].lines) do got[i] = e[1] end
    eq(got, { "a1", "a2", "last" })
    c:assertClean("save with odd lines")
end)

test("chat 0.30.0: a window that raises at logout is skipped, the others are saved", function()
    local c = keepClient({ on = true, setup = function(cl, mm)
        fill(mm[1], "a", 2) fill(mm[3], "c", 2)
        rawset(cl.chatWindows[1], "GetMessageInfo", function() error("not now") end)
    end })
    c:fire("PLAYER_LOGOUT")
    local keep = charSaved(c).chatKeep
    eq(keep[1], nil)
    eq(#keep[3].lines, 2)
    c:assertClean("logout save")
end)

local function savedCopy()
    return {
        [1] = { tab = "Chat 1", lines = numbered("old", 60) },
        [3] = { tab = "Renamed", lines = numbered("other", 4) },
    }
end

test("test_restore_only_into_a_window_whose_tab_name_matches", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy() })
    c:advance(10)
    eq(#models[1].lines, 61, "window 1: 60 lines and the marker")
    eq(#models[3].lines, 0, "window 3 has another tab name and got lines")
    local line
    for _, l in ipairs(debugLines(c, "chat")) do if l:find("^chatKeep:") then line = l end end
    eq(line, "chatKeep: restored 60 lines in 1 windows, skipped 1")
end)

test("test_restore_in_batches_of_25_after_one_earlier_line", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy(), setup = function(_, mm)
        table.insert(mm[1].lines, { "new1", 1, 1, 1 })
        table.insert(mm[1].lines, { "new2", 1, 1, 1 })
    end })
    local steps, last, biggest = 0, 2, 0
    for _ = 1, 100 do
        c:advance(0.1)
        local now = #models[1].lines
        if now ~= last then
            steps = steps + 1
            biggest = math.max(biggest, now - last)
            last = now
        end
    end
    eq(last, 63)
    check(steps >= 3, "the restore did not come in batches: " .. steps)
    check(biggest <= 25, "a batch was bigger than 25: " .. biggest)
    -- oldest -> newest -> the marker -> the new session's lines
    local got = texts(models[1])
    eq(got[1], "old1")
    eq(got[60], "old60")
    eq(got[61], "-- earlier --")
    eq(got[62], "new1")
    eq(got[63], "new2")
    eq(models[1].lines[61][2], 0.6, "the marker is not grey")
    local n = 0
    for _, t in ipairs(got) do if t == "-- earlier --" then n = n + 1 end end
    eq(n, 1, "the marker is there once")
    c:assertClean("restore")
end)

test("test_restore_once_then_saved_copy_cleared", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy() })
    c:advance(10)
    eq(charSaved(c).chatKeep, nil)
    local after = #models[1].lines
    c:advance(10)
    eq(#models[1].lines, after, "restored a second time")
    -- the next login starts from what logout saved, not from the old copy
    local c2, _, models2 = keepClient({ on = true })
    c2:advance(10)
    eq(#models2[1].lines, 0)
end)

test("chat 0.30.0: a restore never adds more than the window can hold (room is left for new lines)", function()
    local c, PE, models = keepClient({ on = true, max = 128, keep = { [1] = { tab = "Chat 1", lines = numbered("old", 200) } } })
    c:advance(20)
    check(#models[1].lines <= 128 - 20, "the window is nearly full: " .. #models[1].lines)
    local got = texts(models[1])
    eq(got[#got], "-- earlier --")
    eq(got[#got - 1], "old200", "the newest saved line is next to the marker")
end)

test("test_login_in_a_fight_waits", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy(), setup = function(cl) cl:enterCombat() end })
    c:advance(10)
    eq(#models[1].lines, 0, "restored in a fight")
    eq(models[1].backfills, 0)
    c:leaveCombat()
    c:advance(10)
    eq(#models[1].lines, 61)
end)

test("test_switch_off_mid_restore_stops_and_clears", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy() })
    local row, look = keepRow(PE), PE.modules.chatLook
    -- let the first batch land
    for _ = 1, 40 do
        c:advance(0.1)
        if #models[1].lines > 0 then break end
    end
    local part = #models[1].lines
    check(part > 0 and part < 61, "no batch landed first: " .. part)
    row.set(look, 0)
    c:advance(10)
    eq(#models[1].lines, part, "the restore went on after the row went Off")
    eq(charSaved(c).chatKeep, nil)
    c:fire("PLAYER_LOGOUT")
    eq(charSaved(c).chatKeep, nil, "saved with the row Off")
end)

test("test_backfill_missing_does_nothing_and_says_so_in_debug", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy(), noBackFill = true })
    c:advance(10)
    eq(#models[1].lines, 0)
    eq(charSaved(c).chatKeep, nil)
    local said = false
    for _, l in ipairs(debugLines(c, "chat")) do
        if l == "chatKeep: this game has no BackFillMessage, nothing restored" then said = true end
    end
    check(said, table.concat(debugLines(c, "chat"), " / "))
    c:assertClean("no BackFillMessage")
end)

test("chat 0.30.0: the first error stops the whole restore with one debug line and nothing on screen", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy(), setup = function(_, mm) mm[1].fail = true end })
    local chatBefore = #c.chat
    c:advance(10)
    eq(models[1].backfills, 1, "went on after the error")
    eq(#models[3].lines, 0)
    local n = 0
    for _, l in ipairs(debugLines(c, "chat")) do if l:find("^chatKeep: restore stopped") then n = n + 1 end end
    eq(n, 1)
    eq(charSaved(c).chatKeep, nil)
    eq(#c.chat, chatBefore, "something was printed")
    c:assertClean("restore error")
end)

test("test_off_saves_nothing_and_clears_an_old_copy", function()
    local c, PE, models = keepClient({ keep = savedCopy(), setup = function(_, mm) fill(mm[1], "a", 5) end })
    eq(charSaved(c).chatKeep, nil, "an old copy was kept with the row Off")
    c:advance(10)
    eq(#models[1].lines, 5, "restored with the row Off")
    c:fire("PLAYER_LOGOUT")
    eq(charSaved(c).chatKeep, nil)
    eq(c:_eventOrder("PLAYER_LOGOUT") ~= nil and #c:_eventOrder("PLAYER_LOGOUT"), 0, "listening for the logout with the row Off")
end)

test("chat 0.30.0: switching the row On saves at the next logout, Off clears it", function()
    local c, PE, models = keepClient({ setup = function(_, mm) fill(mm[1], "a", 5) end })
    local row, look = keepRow(PE), PE.modules.chatLook
    row.set(look, 1)
    eq(row.get(look), 1)
    c:fire("PLAYER_LOGOUT")
    eq(#charSaved(c).chatKeep[1].lines, 5)
    row.set(look, 0)
    eq(charSaved(c).chatKeep, nil)
    eq(row.get(look), 0)
end)

test("chat 0.30.0 fix: a fight that starts after the restore began holds it until the fight ends", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy() })
    for _ = 1, 40 do
        c:advance(0.1)
        if models[1].backfills > 0 then break end
    end
    local calls = models[1].backfills
    check(calls > 0 and #models[1].lines < 61, "no batch landed first")
    c:enterCombat()
    c:advance(5)
    eq(models[1].backfills, calls, "wrote in a fight")
    c:leaveCombat()
    c:advance(5)
    eq(#models[1].lines, 61, "did not finish after the fight")
end)

test("chat 0.30.0 fix: switching Off during the fight wait stops the restore", function()
    local c, PE, models = keepClient({ on = true, keep = savedCopy() })
    for _ = 1, 40 do
        c:advance(0.1)
        if models[1].backfills > 0 then break end
    end
    c:enterCombat()
    c:advance(1)
    local calls = models[1].backfills
    keepRow(PE).set(PE.modules.chatLook, 0)
    c:leaveCombat()
    c:advance(5)
    eq(models[1].backfills, calls)
end)

test("chat 0.30.0 fix: two reloads in a row leave exactly one marker", function()
    local c, PE, models = keepClient({ on = true, setup = function(_, mm) fill(mm[1], "a", 10) end })
    c:fire("PLAYER_LOGOUT")
    local c2, _, m2 = keepClient({ on = true, keep = charSaved(c).chatKeep, setup = function(_, mm) end })
    c2:advance(5)
    eq(#m2[1].lines, 11)
    c2:fire("PLAYER_LOGOUT")
    local c3, _, m3 = keepClient({ on = true, keep = charSaved(c2).chatKeep })
    c3:advance(5)
    local n = 0
    for _, t in ipairs(texts(m3[1])) do if t == "-- earlier --" then n = n + 1 end end
    eq(n, 1)
    eq(#m3[1].lines, 11)
end)

test("chat 0.30.0 fix: a logout before this session's restore ran keeps the saved copy", function()
    local c = keepClient({ on = true, keep = savedCopy() })
    c:fire("PLAYER_LOGOUT") -- 0.1 s after login: the 1 s wait is not over
    local kept = charSaved(c).chatKeep
    check(kept and #kept[1].lines == 60, "the copy was lost")
    local c2, _, m2 = keepClient({ on = true, keep = kept })
    c2:advance(5)
    eq(#m2[1].lines, 61)
end)

test("chat 0.30.0 fix: a logout while a fight holds the restore keeps the saved copy", function()
    local c = keepClient({ on = true, keep = savedCopy(), setup = function(cl) cl:enterCombat() end })
    c:advance(5)
    c:fire("PLAYER_LOGOUT")
    check(charSaved(c).chatKeep and #charSaved(c).chatKeep[1].lines == 60, "the copy was lost")
end)

test("chat 0.30.0 fix: a corrupt or old-shaped saved copy raises nothing and restores only the good", function()
    for _, bad in ipairs({ "junk", 5, true }) do
        local c, _, models = keepClient({ on = true, keep = bad })
        c:advance(5)
        eq(models[1].backfills, 0)
        c:assertClean("copy " .. tostring(bad))
    end
    local c, _, models = keepClient({ on = true, keep = {
        [1] = { tab = "Chat 1", lines = "x" },
        [3] = { tab = nil, lines = numbered("z", 3) },
        ["junk"] = { tab = "Chat 1", lines = numbered("z", 3) },
        [4] = "text",
    } })
    c:advance(5)
    eq(models[1].backfills, 0, "a window with lines = x got lines or a marker")
    eq(models[3].backfills, 0)
    c:assertClean("bad entries")
    local c2, _, m2 = keepClient({ on = true, keep = { [1] = { tab = "Chat 1", lines = {
        { 42, 1, 1, 1 }, { {}, 1, 1, 1 }, { "colour", "red", 1, 1 }, { "colour2", 1, "g", 1 }, "plain", { "good", 1, 1, 1 },
    } } } })
    c2:advance(5)
    eq(texts(m2[1]), { "good", "-- earlier --" })
    c2:assertClean("bad lines")
end)

return { known = KNOWN_FAILURES }
