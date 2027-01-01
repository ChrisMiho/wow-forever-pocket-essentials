-- Pocket Essentials: the Quick Menu (module "chat", called "Chat picker" before 0.29.0) and the
-- Chat card (module "chatLook").
-- A tap on the PE button opens a window of large buttons made of the Quick Menu's pieces that are
-- on (0.29.0, spec 2026-12-16-0.29.0-after-test-42.md §4), each its own switch, in window order:
--   Talk in         one button for every place the character can talk right now
--   Quick messages  Hello / Bye / Handheld, sent with one tap
--   Whispers        one for each person who whispered recently
--   Mount square    one square, the mount (its rules are in QuickSlots.lua; this file only
--                   draws the square and passes on the tap)
--   Dungeon reset   one button that opens the game's own "reset all instances?" box (0.30.6)
-- A tap on a Talk in or Whispers button closes the window and opens the game's own chat box
-- already pointed at that target. The player then brings up the keyboard (three-finger tap) and
-- types. With no piece on, the tap opens the settings.
--
-- Nothing here hooks, filters or replaces the chat frames. The only game
-- events used are the two character-whisper events, and only while the
-- Whispers piece is on. (Battle.net whispers are not tracked in this version.)
--
-- The Chat card holds what concerns the game's own chat windows: Chat text size and Chat
-- background. It has no switch and works whatever the Quick Menu's pieces are.
local ADDON_NAME, PE = ...

local type, tostring, pcall, select, pairs = type, tostring, pcall, select, pairs
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local tinsert, tremove = table.insert, table.remove
local issecretvalue = issecretvalue -- nil on clients without secret values

local PANEL_NAME = "PocketEssentialsChatPanel"
local PANEL_TITLE = "Quick Menu"
local MAX_WHISPERS = 6 -- whisperers remembered, and name buttons in the window

local mod -- the Quick Menu, set at the bottom of the file
local look -- the Chat card (module chatLook), set at the bottom of the file

---------------------------------------------------------------------------
-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42.md §4): the Quick Menu's four pieces. Each is its
-- own switch, saved in this module's options as 1 for On (nothing saved means Off):
--   talk      qmTalk      the channel list ("Talk in")
--   whispers  qmWhispers  the recent whisperers
--   quick     c28Quick    Hello / Bye / Handheld (the 0.28.0 row's saved value, kept)
--   mount     quickSlots  the mount square (the 0.21.0 row's saved value, kept)
--   reset     qmReset     0.30.6: the Reset dungeons button (DR below)
-- The module is on exactly while at least one piece is: a piece's switch updates the core's
-- saved switch (PiecesChanged below), and the card has no master switch of its own.
---------------------------------------------------------------------------

local PIECE_KEYS = { talk = "qmTalk", whispers = "qmWhispers", quick = "c28Quick", mount = "quickSlots", reset = "qmReset" }
local PIECE_ORDER = { "talk", "quick", "whispers", "mount", "reset" } -- the window's order (0.28.0's, then 0.30.6's)

PE.Chat = PE.Chat or {}
local Chat = PE.Chat

-- name: "talk", "whispers", "quick", "mount" or "reset". The saved switch, read on every call.
function Chat.PieceOn(name)
    local key = PIECE_KEYS[name]
    return key ~= nil and mod ~= nil and type(mod.opts) == "table" and mod.opts[key] == 1
end

function Chat.AnyPieceOn()
    for _, name in ipairs(PIECE_ORDER) do
        if Chat.PieceOn(name) then return true end
    end
    return false
end

-- The pieces that open the game's chat box or send into it: only they need the A button's
-- lending, the fight rails and the Chat trace (Mount square alone needs none of them).
local function OpensChat()
    return Chat.PieceOn("talk") or Chat.PieceOn("whispers") or Chat.PieceOn("quick")
end

-- True from the start of the Quick Menu's OnEnable to the start of its OnDisable: what may be
-- registered is registered only then.
local running = false

---------------------------------------------------------------------------
-- Secret values and the chat lockdown.
-- In dungeons, raids, boss fights and PvP matches this client hides chat
-- details from addons: the whisper events still fire, but the sender arrives
-- as a "secret" value that addon code may not compare, store or join. So
-- while C_ChatInfo.InChatMessagingLockdown() is true nothing is tracked, and
-- a value is never looked at before IsSecret() said it is safe.
---------------------------------------------------------------------------

local function IsSecret(value)
    if not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, value)
    if not ok then return true end
    return secret and true or false
end

local function InLockdown()
    local info = C_ChatInfo
    local check = info and info.InChatMessagingLockdown
    if type(check) ~= "function" then return false end
    local ok, locked = pcall(check)
    return (ok and locked) and true or false
end

local function Escape(text)
    return (tostring(text):gsub("|", "||"))
end

---------------------------------------------------------------------------
-- The saved whisper list: PE.charDB.chatWhispers, in this character's own
-- saved file (PocketEssentialsCharDB), so an alt never sees the names and
-- they stay out of the account-wide file that goes with a debug log. Newest
-- first, at most MAX_WHISPERS long, so every counted mark has a button in
-- the window.
--   { name = "Thrall", target = "Thrall-Realm", unanswered = true, time = ... }
-- `name` is the short form: the button label, and what an incoming and an
-- outgoing whisper are matched by. `target` is the sender exactly as the game
-- delivered it, and is what the chat box gets addressed to. The unanswered
-- mark lives in the entry, so it moves with it.
-- 0.30.3 (spec 2026-12-21-battle-net-whispers.md): a Battle.net friend is
--   { bn = true, battleTag = "Name#1234", name = "Name#1234", unanswered = ..., time = ... }
-- matched by BattleTag (a character name never holds "#"). The game's name token
-- (a |K...|k string, good for one login only) is never saved: it is looked up
-- among the Battle.net friends each time the window is drawn and on a tap.
---------------------------------------------------------------------------

-- PE.charDB is read on every call: Core sets it again when the saved
-- variables load.
local function List()
    local charDB = PE.charDB
    if type(charDB) ~= "table" then return nil end
    local list = charDB.chatWhispers
    if type(list) ~= "table" then
        list = {}
        charDB.chatWhispers = list
    end
    return list
end

-- Drop anything that is not a well-formed entry (hand-edited or damaged
-- saved data, or Battle.net entries from an earlier version) and keep at
-- most MAX_WHISPERS.
local function CleanList()
    local list = List()
    if not list then return end
    local good = {}
    for i = 1, #list do
        local e = list[i]
        local ok = #good < MAX_WHISPERS and type(e) == "table"
        if ok and e.bn ~= nil then
            -- 0.30.3: a Battle.net entry needs its BattleTag; older Battle.net shapes are dropped.
            ok = e.bn == true and type(e.battleTag) == "string" and e.battleTag ~= ""
            if ok then e.name, e.target = e.battleTag, nil end
        end
        if ok and type(e.name) == "string" and e.name ~= "" then
            if not e.bn and (type(e.target) ~= "string" or e.target == "") then e.target = e.name end
            e.unanswered = e.unanswered and true or false
            if type(e.time) ~= "number" then e.time = 0 end
            good[#good + 1] = e
        end
    end
    for key in pairs(list) do list[key] = nil end
    for i = 1, #good do list[i] = good[i] end
end

local function CountUnanswered(list)
    local count = 0
    if list then
        for i = 1, #list do
            local e = list[i]
            if type(e) == "table" and e.unanswered then count = count + 1 end
        end
    end
    return count
end

local function FindEntry(list, name)
    local key = name:lower()
    for i = 1, #list do
        local e = list[i]
        if type(e) == "table" and type(e.name) == "string" and e.name:lower() == key then return i end
    end
    return nil
end

local function UpdateBadge()
    local hub = PE.Hub
    if not (hub and hub.SetBadge) then return end
    -- 0.29.0: the count belongs to the Whispers piece; without it, no badge.
    local count = Chat.PieceOn("whispers") and CountUnanswered(List()) or 0
    hub:SetBadge(count > 0 and tostring(count) or nil)
end

-- incoming: they whispered us (marked as waiting for an answer).
-- not incoming: we whispered them (that answers them).
-- Either way that person moves to the top of the list.
-- Only the badge changes here. If the window is open its buttons stay exactly
-- where they are (a button must never change who it whispers under the
-- player's finger); the new order is drawn the next time the window opens.
-- bn: name is a Battle.net friend's BattleTag (0.30.3); target is then nil.
local function Touch(name, target, incoming, bn)
    local list = List()
    if not list then return end
    local index = FindEntry(list, name)
    local entry = index and tremove(list, index)
    if type(entry) ~= "table" then entry = {} end
    entry.name = name
    entry.bn = bn and true or nil
    entry.battleTag = bn and name or nil
    entry.target = (not bn) and target or nil
    entry.unanswered = incoming and true or false
    entry.time = time()
    tinsert(list, 1, entry)
    for i = #list, MAX_WHISPERS + 1, -1 do list[i] = nil end
    UpdateBadge()
end

---------------------------------------------------------------------------
-- Whisper events
---------------------------------------------------------------------------

-- "Name-Realm" as the events deliver it -> the short form ("Name" on our own
-- realm), so the incoming and the outgoing event for one person match.
-- Returns the short form and the untouched original, or nil.
local function CleanName(name)
    if IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    local short = name
    if type(Ambiguate) == "function" then
        local ok, result = pcall(Ambiguate, name, "none")
        if ok and not IsSecret(result) and type(result) == "string" and result ~= "" then short = result end
    end
    return short, name
end

---------------------------------------------------------------------------
-- 0.30.3 (spec 2026-12-21-battle-net-whispers.md): Battle.net friends.
-- C_BattleNet.GetAccountInfoByID and GetFriendAccountInfo give a BNetAccountInfo
-- (BattleNetDocumentation.lua:100, 148, 491-512): its battleTag is what is saved,
-- its accountName the name token the game's own friends list replies with
-- (ChatFrameUtil.SendBNetTell(accountInfo.accountName), Camelot/FriendsFrame.lua:1178).
-- Every read is guarded; a secret or missing answer reads as nothing.
---------------------------------------------------------------------------

local BN = {} -- the helpers below, one local (the file is near Lua's 200 locals)

function BN.Info(get, arg)
    if type(get) ~= "function" then return nil end
    local ok, info = pcall(get, arg)
    if ok and type(info) == "table" then return info end
    return nil
end

function BN.Text(v)
    if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

-- The BattleTag of a Battle.net account ID (a whisper's bnSenderID), or nil.
function BN.TagOf(id)
    if IsSecret(id) or type(id) ~= "number" then return nil end
    local bn = C_BattleNet
    local info = BN.Info(type(bn) == "table" and bn.GetAccountInfoByID, id)
    local tag = info and BN.Text(info.battleTag)
    return tag
end

-- [lowercased BattleTag] = name token, for every Battle.net friend, read now. Empty while
-- Battle.net is not connected or cannot be read.
function BN.Tokens()
    local out = {}
    if type(BNConnected) == "function" then
        local ok, on = pcall(BNConnected)
        if not ok or IsSecret(on) or on ~= true then return out end
    end
    local bn = C_BattleNet
    local get = type(bn) == "table" and bn.GetFriendAccountInfo
    if type(get) ~= "function" or type(BNGetNumFriends) ~= "function" then return out end
    local ok, n = pcall(BNGetNumFriends)
    if not ok or IsSecret(n) or type(n) ~= "number" then return out end
    for i = 1, n do
        local info = BN.Info(get, i)
        local tag, token = info and BN.Text(info.battleTag), info and BN.Text(info.accountName)
        if tag and token then out[tag:lower()] = token end
    end
    return out
end

-- "Name#1234" -> "Name", drawn (escaped) on a friend's button while no token is found.
function BN.Short(tag)
    return (tostring(tag):match("^([^#]+)") or tostring(tag))
end

BN.MARK = " |cff82c5ffBN|r"

-- Payload (Blizzard_APIDocumentationGenerated/ChatInfoDocumentation.lua):
-- 1 text, 2 playerName, ... 13 bnSenderID (the Battle.net events, :1086-1111).
local function OnWhisper(_, event, ...)
    if InLockdown() then
        if PE.debugOn then PE:Debug("chat", "whisper skipped: chat lockdown") end
        return
    end
    if event == "CHAT_MSG_BN_WHISPER" or event == "CHAT_MSG_BN_WHISPER_INFORM" then
        local incoming = event == "CHAT_MSG_BN_WHISPER"
        local tag = BN.TagOf((select(13, ...)))
        if tag then
            if PE.debugOn then
                PE:Debug("chat", incoming and "Battle.net whisper noted (incoming)" or "Battle.net whisper noted (outgoing)")
            end
            Touch(tag, nil, incoming, true)
        elseif PE.debugOn then
            PE:Debug("chat", "Battle.net whisper skipped: secret or unreadable")
        end
        return
    end
    local short, raw = CleanName((select(2, ...)))
    if short then
        if PE.debugOn then
            PE:Debug("chat", event == "CHAT_MSG_WHISPER" and "whisper noted (incoming)" or "whisper noted (outgoing)")
        end
        Touch(short, raw, event == "CHAT_MSG_WHISPER")
    elseif PE.debugOn then
        PE:Debug("chat", "whisper skipped: secret")
    end
end

---------------------------------------------------------------------------
-- Opening the game's chat box pointed at a target.
--
-- Done the way Blizzard's own chat menu and Reply key do it
-- (ChatFrameMenuButtonMixin.SetChatTypeAttribute, ChatFrameUtil.ReplyTell):
-- pick the edit box with ChooseBoxForSend, open it with OpenChat(nil) (what
-- the Enter key binding runs), then set its chat type / target, which are
-- frame attributes, through the edit box's own methods. This file writes no
-- field on a Blizzard frame and pushes no text into the box. (OpenChat
-- itself notes which box is active in two globals, as it does for every
-- addon that opens chat; the path that sends a typed line or runs a typed
-- /cast never reads those.)
--
-- With the Gamepad UI on, the box is never opened from here. On the device
-- (Pocket Probe, 2026-11-17, in town, no fight) an addon opening, focusing
-- or closing the chat box was blocked inside Blizzard's controller code
-- (FrameControlsManager:FrameShown > SmartNavigation ActivateBinding), and
-- afterwards the game forbade its own controller actions
-- (SetPreferredGamepadInteractTarget, InteractUnit, ClearTarget,
-- SpellStopCasting) in the addon's name until a reload. Setting the chat type
-- on the closed box was allowed. So in that mode a tap only sets where the
-- chat goes, and the player opens chat with the game's own button; the box
-- keeps the type when it opens (ChatFrameEditBoxMixin:OnShow > ResetChatType
-- only changes a group type the player is no longer in).
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- "Press A to type" (Gamepad UI on).
--
-- An addon may not open the chat box, but the game's own "open chat" key
-- binding may, and an addon may point a controller button at a binding (the
-- probe: override bindings are allowed out of a fight). So after a target is
-- picked, the A button is lent to the game's OPENCHAT binding for a few
-- seconds: the press runs Blizzard's code, not ours. It is given back when
-- chat opens, when the time is up, when a fight starts and on switch-off.
-- Not in a fight: bindings cannot be changed then.
---------------------------------------------------------------------------

local TYPE_KEY = "PAD1"            -- the controller's A button
local TYPE_KEY_SECONDS = 12
local typeKeyOwner = CreateFrame("Frame", "PocketEssentialsChatKeyOwner", UIParent)
local typeKeyArmed, typeKeySerial, openChatHooked = false, 0, false

-- The "Press A to type" prompt: the addon's own display-only frame. It is
-- shown when the A button is lent and hidden when it is given back, and
-- nowhere else.
local prompt
local PromptLayout
local PROMPT_KEY = "chatPrompt"
local PROMPT_SAMPLE = "Chat is set to Say"      -- the second line's size when no prompt is up

-- Creates the prompt hidden. It is shown only by PromptShow.
local function PromptBuild()
    local UI = PE.UI
    if prompt or not UI then return end
    prompt = CreateFrame("Frame", nil, UIParent)
    prompt:Hide()                -- a new frame starts shown; only PromptShow may show it
    prompt:SetFrameStrata("HIGH")
    prompt:EnableMouse(false)
    prompt.back = prompt:CreateTexture(nil, "BACKGROUND")
    prompt.back:SetAllPoints(prompt)
    prompt.back:SetColorTexture(0, 0, 0, 0.75)
    prompt.title = UI:CreateText(prompt, "title")
    prompt.title:SetJustifyH("CENTER")
    prompt.font = UI:CreateText(prompt, "font")
    prompt.font:SetJustifyH("CENTER")
    UI:OnMetricsChanged(mod:Wrap(PromptLayout))
end

-- The prompt's size, text width, padding and anchor offset (the moved offset
-- included). Shared by PromptLayout and the "Move on screen" outline.
local function PromptGeometry()
    local UI = PE.UI
    local pad = UI:Px(14)
    local titleHeight = prompt.title:GetStringHeight() or UI:Px(24)
    local fontHeight = prompt.font:GetStringHeight() or UI:Px(18)
    local width = max(prompt.title:GetUnboundedStringWidth() or 0, prompt.font:GetUnboundedStringWidth() or 0)
    width = max(width, UI:Px(240))
    local Move, dx, dy = PE.Move, 0, 0
    if Move and Move.GetOffset then dx, dy = Move:GetOffset(PROMPT_KEY) end
    return width, pad, width + pad * 2, titleHeight + fontHeight + pad * 3, dx, UI:Px(110) + dy
end

PromptLayout = function()
    if not prompt then return end
    local width, pad, w, h, x, y = PromptGeometry()
    prompt:SetSize(w, h)
    prompt:ClearAllPoints()
    prompt:SetPoint("CENTER", UIParent, "CENTER", x, y)
    prompt.title:ClearAllPoints()
    prompt.title:SetPoint("TOP", prompt, "TOP", 0, -pad)
    prompt.title:SetWidth(width)
    prompt.font:ClearAllPoints()
    prompt.font:SetPoint("TOP", prompt.title, "BOTTOM", 0, -pad)
    prompt.font:SetWidth(width)
end

-- 0.28.0: title and line replace the usual two lines (the fight notice).
local function PromptShow(name, title, line)
    local UI = PE.UI
    if not UI then return end
    PromptBuild()
    prompt.title:SetText(title or "Press A to type")
    prompt.font:SetText(line or ("Chat is set to " .. tostring(name)))
    PromptLayout()
    prompt:Show()
end

-- 0.31.0 (§4): no log line of its own; TypeKeyDisarm says why the A button was given back.
local function PromptHide()
    if not (prompt and prompt:IsShown()) then return end
    prompt:Hide()
end

-- Only out of a fight, or from PLAYER_REGEN_DISABLED (lockdown starts after it).
local function TypeKeyDisarm(why)
    if not typeKeyArmed then return end
    typeKeyArmed = false
    typeKeySerial = typeKeySerial + 1
    -- The A button first: a prompt that fails to hide must not keep it lent.
    if ClearOverrideBindings then pcall(ClearOverrideBindings, typeKeyOwner) end
    PromptHide(why)
    -- 0.31.0 (§4): "chat opened" is the usual end and is not written; the trace's "opened" line says it.
    if PE.debugOn and why ~= "chat opened" then PE:Debug("chat", "A button given back: " .. tostring(why)) end
end

local C28 -- the Chat trace row's state and what reads the game's chat windows (below)

-- Returns true if the A button now opens chat. name says where the chat goes.
-- 0.30.3: the test row "Chat: A only" is gone (spec 2026-12-21-0.30.3-chat-picks-set-the-channel.md):
-- every pick sets its channel.
local function TypeKeyArm(name)
    if not (SetOverrideBinding and ClearOverrideBindings) or PE:InCombat() then return false end
    if not openChatHooked and type(hooksecurefunc) == "function"
            and type(ChatFrameUtil) == "table" and type(ChatFrameUtil.OpenChat) == "function" then
        -- Runs after the game's own function, and only to give the button back.
        openChatHooked = true
        hooksecurefunc(ChatFrameUtil, "OpenChat", function()
            if typeKeyArmed and not PE:InCombat() then PE:Safe("chat", TypeKeyDisarm, "chat opened") end
        end)
    end
    if not pcall(SetOverrideBinding, typeKeyOwner, true, TYPE_KEY, "OPENCHAT") then return false end
    typeKeyArmed = true
    mod:Safe(PromptShow, name)
    typeKeySerial = typeKeySerial + 1
    local serial = typeKeySerial
    mod:After(TYPE_KEY_SECONDS, function()
        if typeKeyArmed and typeKeySerial == serial then
            PE:RunOutOfCombat("chat:typekey", function() TypeKeyDisarm("time up") end)
        end
    end)
    return true
end

local function CanAddress(box, chatType)
    if type(box) ~= "table" then return false end
    if type(box.SetChatType) ~= "function" or type(box.UpdateHeader) ~= "function" then return false end
    if chatType == "CHANNEL" then return type(box.SetChannelTarget) == "function" end
    if chatType == "WHISPER" or chatType == "BN_WHISPER" then return type(box.SetTellTarget) == "function" end
    return true
end

-- Returns true if the chat box was opened and pointed at the target, "set"
-- if it was only pointed (Gamepad UI on, box closed), false if neither.
-- 0.24.0: a second answer: true if the box was already open before this.
local function OpenChatTo(chatType, target, slash)
    -- 0.24.0: the second answer: was the box already open (its `ready`, read before anything).
    local wasOpen = false
    local util = ChatFrameUtil
    if type(util) ~= "table" then
        if PE.debugOn then PE:Debug("chat", "chat box not opened: no ChatFrameUtil") end
        return false
    end
    local choose, open, active = util.ChooseBoxForSend, util.OpenChat, util.GetActiveWindow
    if type(open) ~= "function" then
        if PE.debugOn then PE:Debug("chat", "chat box not opened: no ChatFrameUtil.OpenChat") end
        return false
    end

    if type(choose) == "function" and type(active) == "function" then
        local box = choose()
        if CanAddress(box, chatType) then
            local ready = (box == active())
            wasOpen = ready
            if not ready and PE:GamepadUI() then
                -- Closed box, controller style: point it, do not open it.
                -- No UpdateHeader either: the box redraws its header itself
                -- when the player opens it.
                if chatType == "CHANNEL" then
                    box:SetChannelTarget(target)
                elseif chatType == "WHISPER" or chatType == "BN_WHISPER" then
                    box:SetTellTarget(target)
                end
                box:SetChatType(chatType)
                return "set", wasOpen
            end
            if not ready and box.chatFrame ~= nil then
                -- Naming the chat frame keeps this out of any other window's
                -- chat line (the guild window has one).
                local opened = open(nil, box.chatFrame)
                if CanAddress(opened, chatType) and type(opened.IsShown) == "function" and opened:IsShown() then
                    box, ready = opened, true
                end
            end
            if ready then
                if chatType == "CHANNEL" then
                    box:SetChannelTarget(target)
                elseif chatType == "WHISPER" or chatType == "BN_WHISPER" then
                    box:SetTellTarget(target)
                end
                box:SetChatType(chatType)
                box:UpdateHeader()
                return true, wasOpen
            end
            if PE.debugOn then PE:Debug("chat", "chat box not opened: it did not open") end
        elseif PE.debugOn then
            PE:Debug("chat", "chat box not opened: box shape unexpected")
        end
    elseif PE.debugOn then
        PE:Debug("chat", "chat box not opened: ChatFrameUtil has no ChooseBoxForSend or GetActiveWindow")
    end

    -- The edit box does not look the way this file expects, or it did not
    -- open. Nothing else is tried: having the game read a typed command for
    -- us (SendTell, OpenChat with text) leaves our mark on the box's own
    -- fields, which a later typed /cast or /target then runs into.
    return false
end

---------------------------------------------------------------------------
-- 0.28.0 (spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md §1), made slimmer in 0.31.0 (spec
-- docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md §4): the Chat trace row (c28Trace, on the
-- Help tab, Off) and what reads the game's chat windows.
--   With the row On (and the Debug log on, and a piece that opens chat on), in the Debug log:
--     picked <label>, ...                       one line for each pick (TargetClicked)
--     opened: <snapshot>                        one frame after the typing line took the focus
--     sent (type X, N letters)                  on every Send, before the game reads the text
--     text arrived after Send: N letters        only when it happens
--     closed: open N s, N Sends, held=? foot=?  one second after the focus left
--     typing line ...                           when a typing line that is not the main chat's
--                                               shows or hides, and when the game's last used
--                                               typing line is another one than before
--   Whatever the row says, while the Debug log is on: the typing line lines at each pick and at
--   each flag, and the two self-checks (Checks.lua). The guard's note (C28.Guard) needs no log.
-- Removed in 0.31.0, because they never fired on a device or only wrongly: the looks once a
-- second, the STUCK SIGN lines, the stuck check with its Fix chat (reload) chip, the watch for
-- refused steps (Catch all errors saves refusals since 0.30.8) and the taint words.
-- Nothing registers while the row is Off (the Late text note registers its one callback while its
-- own row is On). The EventRegistry callbacks (ChatFrameEditBox.lua:389, 394, 407, 415, 558;
-- dispatched by secureexecuterange, CallbackRegistry.lua:204-213) only read: no Show, Hide, focus
-- or binding in them. Every read of a Blizzard table is guarded and reads "?" when it fails; no
-- field of a chat window is ever written and no docking function is ever called. Lines never
-- hold chat text or a player's name: the chat type is a kind ("WHISPER"), never its target, and
-- a whisper's own window (named after a player) is written as "a temporary window".
---------------------------------------------------------------------------

C28 = {
    registered = {},     -- [event] = true while our callback is on the EventRegistry
    owner = {},          -- our owner key on the EventRegistry
    handlers = nil,      -- [event] = wrapped callback, made the first time
    guardSaid = false,   -- the guard's note was said this session
}

C28.PRESEND = "ChatFrame.OnEditBoxPreSendText" -- a field, not a local: the file is at Lua's 200
local C28_EVENTS = { "ChatFrame.OnEditBoxShow", "ChatFrame.OnEditBoxHide", "ChatFrame.OnEditBoxFocusGained",
    "ChatFrame.OnEditBoxFocusLost", C28.PRESEND }

local function Now()
    return (GetTime and GetTime()) or 0
end

local function RowOn(key)
    return mod ~= nil and type(mod.opts) == "table" and mod.opts[key] == 1
end
C28.RowOn = RowOn

-- Is the chat window in the game's controller list of shown frames
-- (GamepadMode.FrameControlsManager.shownFrames, FrameControlsManager.lua:153, 405-410, 484-492)?
-- true, false, or nil when it cannot be read. Read only.
local function Held(frame)
    if type(frame) ~= "table" then return nil end
    local ok, held = pcall(function()
        local manager = GamepadMode and GamepadMode.FrameControlsManager
        local list = type(manager) == "table" and manager.shownFrames
        if type(list) ~= "table" then return nil end
        for _, f in ipairs(list) do
            if f == frame then return true end
        end
        return false
    end)
    if ok then return held end
    return nil
end

-- Is the chat window's controller footer (A = Send, FloatingChatFrame.lua:206-219) still up?
-- Its isShown (PromptedBindingFooter.lua:366-388). true, false, or nil when it cannot be read.
local function FooterUp(frame)
    if type(frame) ~= "table" then return nil end
    local ok, up = pcall(function()
        local footer = frame.footer
        if type(footer) ~= "table" then return nil end
        local v = footer.isShown
        if IsSecret(v) then return nil end
        return v == true
    end)
    if ok then return up end
    return nil
end

local function BoxShown(box)
    if type(box) ~= "table" or type(box.IsShown) ~= "function" then return nil end
    local ok, shown = pcall(box.IsShown, box)
    if not ok or IsSecret(shown) then return nil end
    return shown and true or false
end

local function KeyFocusIs(box)
    if type(GetCurrentKeyBoardFocus) ~= "function" then return nil end
    local ok, focus = pcall(GetCurrentKeyBoardFocus)
    if not ok then return nil end
    return focus == box
end

-- The chat window a typing line belongs to (box.chatFrame, FloatingChatFrame.xml:555), or nil.
local function FrameOf(box)
    if type(box) ~= "table" then return nil end
    local ok, frame = pcall(function() return box.chatFrame end)
    if not ok or IsSecret(frame) or type(frame) ~= "table" then return nil end
    return frame
end

---------------------------------------------------------------------------
-- What is read from the game's chat windows. Read only; every read guarded; kinds, counts and
-- window names only, never text or a player's name.
---------------------------------------------------------------------------

-- open: the typing line has the focus ({ at =, sends =, box =, said = }); close: a close whose
-- line waits for its look a second later; lastBox: the game's last used typing line at the last
-- look (false: none); lastAt: the last "typing line at" text written this session.
C28.deep = { open = nil, close = nil, serial = 0, sentSerial = 0, lastBox = nil, lastAt = nil }
-- One local for the helpers (Lua's 200). CLOSE_LOOK: seconds after the focus left for the close
-- line; AFTER_SEND: seconds after a Send for the looks at the letter count; NAME, FOCUS: the most
-- letters of a window's title and of the controller's focused frame in a line (the log cuts a
-- line at 200); NEAR: units the typing line's top may be from the main chat's bottom.
local DT = { CLOSE_LOOK = 1, AFTER_SEND = { 0, 0.3, 1.5 }, NAME = 16, FOCUS = 16, NEAR = 4 }

function C28.DeepOn()
    return running and OpensChat() and RowOn("c28Trace") and PE.debugOn == true
end

function DT.Kind(box, method)
    if type(box) ~= "table" or type(box[method]) ~= "function" then return "?" end
    local ok, v = pcall(box[method], box)
    if not ok then return "?" end
    if IsSecret(v) then return "hidden" end
    if v == nil then return "none" end
    return PE.Plain(v)
end

-- The box's chat type: the kind only (never a target). A hidden value reads "hidden".
function DT.Type(box)
    if type(box) ~= "table" or type(box.GetChatType) ~= "function" then return "?" end
    local ok, kind = pcall(box.GetChatType, box)
    if not ok then return "?" end
    if IsSecret(kind) then return "hidden" end
    if kind == nil then return "none" end
    return PE.Plain(kind)
end

function DT.YN(v) return (v == true and "y") or (v == false and "n") or "?" end

-- The box's letter count (EditBox:GetNumLetters): a number, never the words. nil when it cannot
-- be read (no box, a failed call, a hidden value).
function DT.Letters(box)
    if type(box) ~= "table" or type(box.GetNumLetters) ~= "function" then return nil end
    local ok, n = pcall(box.GetNumLetters, box)
    if not ok or IsSecret(n) or type(n) ~= "number" then return nil end
    return n
end

-- One field of a game table. nil when it is not there, cannot be read or is hidden.
function DT.Field(t, key)
    if type(t) ~= "table" then return nil end
    local ok, v = pcall(function() return t[key] end)
    if not ok or IsSecret(v) then return nil end
    return v
end

-- A field that is set or not, as "y" or "n"; "?" without a frame.
function DT.Flag(frame, key)
    if type(frame) ~= "table" then return "?" end
    return DT.Field(frame, key) and "y" or "n"
end

-- A game frame's own name ("ChatFrame2"): "none" without a frame, "?" when it cannot be read.
function DT.Name(frame)
    if frame == nil then return "none" end
    if type(frame) ~= "table" or type(frame.GetName) ~= "function" then return "?" end
    local ok, name = pcall(frame.GetName, frame)
    if not ok or IsSecret(name) or type(name) ~= "string" or name == "" then return "?" end
    return name:sub(1, 20)
end

-- A chat window's title as its tab says it ("Combat Log"; frame.name, FloatingChatFrame.lua:1011),
-- or nil. A whisper's own window is named after a player (:1012), so a temporary window has none.
function DT.Title(frame)
    if DT.Field(frame, "isTemporary") then return nil end
    local name = DT.Field(frame, "name")
    if type(name) ~= "string" or name == "" then return nil end
    return name
end

-- The title for a log line: cut short, "a temporary window" or "?".
function DT.TitleWord(frame)
    if DT.Field(frame, "isTemporary") then return "a temporary window" end
    local title = DT.Title(frame)
    return title and title:sub(1, DT.NAME) or "?"
end

function DT.Visible(frame)
    if type(frame) ~= "table" or type(frame.IsVisible) ~= "function" then return nil end
    local ok, v = pcall(frame.IsVisible, frame)
    if not ok or IsSecret(v) then return nil end
    return v and true or false
end

-- Where a frame is, in the screen's units: left, bottom, width, height. nil when it has no place
-- yet or a value is hidden.
function DT.Rect(frame)
    if type(frame) ~= "table" then return nil end
    local ok, l, b, w, h = pcall(function()
        local vals = { frame:GetLeft(), frame:GetBottom(), frame:GetWidth(), frame:GetHeight(),
            frame:GetEffectiveScale(), UIParent:GetEffectiveScale() }
        for i = 1, 6 do
            if IsSecret(vals[i]) or type(vals[i]) ~= "number" then return nil end
        end
        if vals[6] <= 0 then return nil end
        local k = vals[5] / vals[6]
        return vals[1] * k, vals[2] * k, vals[3] * k, vals[4] * k
    end)
    if not ok or not l then return nil end
    return l, b, w, h
end

-- "17,245 450x170" (left, bottom, width by height), or "?".
function DT.RectText(frame)
    local l, b, w, h = DT.Rect(frame)
    if not l then return "?" end
    return string.format("%d,%d %dx%d", floor(l + 0.5), floor(b + 0.5), floor(w + 0.5), floor(h + 0.5))
end

-- A frame's first anchor: "TOPLEFT>ChatFrame2.BOTTOMLEFT -5,-2", or "?".
function DT.Anchor(frame)
    if type(frame) ~= "table" or type(frame.GetPoint) ~= "function" then return "?" end
    local ok, point, to, toPoint, x, y = pcall(frame.GetPoint, frame, 1)
    if not ok or IsSecret(point) or IsSecret(to) or IsSecret(toPoint) or IsSecret(x) or IsSecret(y) then return "?" end
    if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return "?" end
    return string.format("%s>%s.%s %d,%d", point, DT.Name(to), tostring(toPoint), floor(x + 0.5), floor(y + 0.5))
end

-- The box the game would type in now (ChooseBoxForSend), for looks made without a box in hand.
function DT.CurrentBox()
    local util = ChatFrameUtil
    if type(util) ~= "table" or type(util.ChooseBoxForSend) ~= "function" then return nil end
    local ok, box = pcall(util.ChooseBoxForSend)
    if not ok or IsSecret(box) or type(box) ~= "table" then return nil end
    return box
end

-- The typing line the game says is in use (GetActiveWindow) or, with last, the one it used last
-- (GetLastActiveWindow; ChatFrameUtil.lua:511-517), or nil.
function DT.Util(last)
    local util = ChatFrameUtil
    if type(util) ~= "table" then return nil end
    local ok, box
    if last then
        if type(util.GetLastActiveWindow) ~= "function" then return nil end
        ok, box = pcall(util.GetLastActiveWindow)
    else
        if type(util.GetActiveWindow) ~= "function" then return nil end
        ok, box = pcall(util.GetActiveWindow)
    end
    if not ok or IsSecret(box) or type(box) ~= "table" then return nil end
    return box
end

-- The main chat window (DEFAULT_CHAT_FRAME, else ChatFrame1) and its typing line; nil without one.
function DT.Main()
    local frame = DEFAULT_CHAT_FRAME
    if type(frame) ~= "table" then frame = ChatFrame1 end
    if type(frame) ~= "table" then return nil end
    return frame, DT.Field(frame, "editBox")
end

-- The window the chat's tab row shows now (FCFDock_GetSelectedWindow(GENERAL_CHAT_DOCK),
-- FloatingChatFrame.lua:2314: it returns dock.selected and writes nothing), or nil.
function DT.DockWindow()
    if type(FCFDock_GetSelectedWindow) ~= "function" or type(GENERAL_CHAT_DOCK) ~= "table" then return nil end
    local ok, frame = pcall(FCFDock_GetSelectedWindow, GENERAL_CHAT_DOCK)
    if not ok or IsSecret(frame) or type(frame) ~= "table" then return nil end
    return frame
end

-- The game's chat style setting: "im" (each window has its own typing line, and the last one used
-- is typed in) or "classic" (always the main chat's; ChatFrameUtil.lua:572-583). "?" when unread.
function DT.Style()
    if not (C_CVar and type(C_CVar.GetCVar) == "function") then return "?" end
    local ok, v = pcall(function() return C_CVar.GetCVar("chatStyle") end) -- the audit reads the name
    if not ok or IsSecret(v) or type(v) ~= "string" or v == "" then return "?" end
    return v:sub(1, 8)
end

-- The built-in chat windows after the first that are out of the chat's tab row: not docked
-- (isDocked, FloatingChatFrame.lua:2227, 2266), not temporary, and shown or minimized (minimized,
-- :1963). A window never used is hidden and not listed.
function DT.Loose()
    local out = {}
    local n = NUM_CHAT_WINDOWS
    if IsSecret(n) or type(n) ~= "number" or n < 2 or n > 40 then n = 10 end
    for i = 2, n do
        local frame = _G["ChatFrame" .. i]
        if type(frame) == "table" and not DT.Field(frame, "isDocked") and not DT.Field(frame, "isTemporary")
            and (BoxShown(frame) == true or DT.Field(frame, "minimized") == true) then
            out[#out + 1] = frame
        end
    end
    return out
end

-- The controller's focus (GamepadMode.FrameControlsManager): "chat" when it is on `frame`, the
-- focused frame's name, "none", "hidden" or "?"; and whether the controller steers the interface.
function DT.Focus(frame)
    local cf, ui = "?", nil
    pcall(function()
        local manager = GamepadMode and GamepadMode.FrameControlsManager
        if type(manager) ~= "table" then return end
        local focused = manager.focusedFrame
        if IsSecret(focused) then cf = "hidden"
        elseif focused == nil then cf = "none"
        elseif focused == frame then cf = "chat"
        elseif type(focused) == "table" and type(focused.GetName) == "function" then
            local name = focused:GetName()
            cf = (type(name) == "string" and not IsSecret(name)) and name:sub(1, DT.FOCUS) or "other"
        else cf = "other" end
        local f = manager.isUIFocused
        if not IsSecret(f) then ui = (f == true) end
    end)
    return cf, ui
end

-- The chat-related state as one short line.
function C28.Snapshot(box)
    local frame = FrameOf(box)
    local active, last = DT.Util(), DT.Util(true)
    local cf, ui = DT.Focus(frame)
    local len = "?"
    local n = DT.Letters(box)
    -- Typed or not only: the count itself is in the sent line.
    if n then len = (n > 0) and "y" or "0" end
    return "t=" .. DT.Type(box) .. "/" .. DT.Kind(box, "GetStickyType")
        .. " f=" .. DT.YN(KeyFocusIs(box)) .. " sh=" .. DT.YN(BoxShown(box)) .. " act=" .. DT.YN(active == box)
        .. " last=" .. DT.YN(last == box) .. " held=" .. DT.YN(Held(frame)) .. " cf=" .. cf .. " ui=" .. DT.YN(ui)
        .. " foot=" .. DT.YN(FooterUp(frame)) .. " txt=" .. len
        .. " box=" .. DT.Name(frame) .. " dock=" .. DT.Name(DT.DockWindow())
end

-- 0.31.0 (§4): the typing line lines. Which window the typing line belongs to and where it is:
--   typing line: box=ChatFrame2 "Combat Log" docked=n minimized=y bar=y ownerShown=n boxShown=y
--       boxVisible=n style=im last=ChatFrame2 ui=y cf=chat why=pick
--   typing line at: box 144,231 315x32 TOPLEFT>ChatFrame2.BOTTOMLEFT -5,-2 | owner 149,265 294x120
--       | main 17,245 450x170 | active=none selected=ChatFrame2 dock=ChatFrame1
-- Two lines, because the log cuts a line at 200 letters. The second is written only when it is
-- not the one written last in this session. box: the typing line to describe; nil asks the game
-- which one it would use. why: pick, flag, shown, hidden or changed.
function C28.TypingLine(why, box)
    if not PE.debugOn then return end
    box = box or DT.CurrentBox()
    local d = C28.deep
    local owner, main = FrameOf(box), DT.Main()
    local last, active = DT.Util(true), DT.Util()
    d.lastBox = last or false
    local cf, ui = DT.Focus(owner)
    local bar = DT.Field(owner, "minFrame")
    PE:Debug("chat", "typing line: box=" .. DT.Name(owner) .. " \"" .. DT.TitleWord(owner) .. "\""
        .. " docked=" .. DT.Flag(owner, "isDocked") .. " minimized=" .. DT.Flag(owner, "minimized")
        .. " bar=" .. DT.YN(type(bar) == "table" and BoxShown(bar) == true)
        .. " ownerShown=" .. DT.YN(BoxShown(owner)) .. " boxShown=" .. DT.YN(BoxShown(box))
        .. " boxVisible=" .. DT.YN(DT.Visible(box)) .. " style=" .. DT.Style()
        .. " last=" .. DT.Name(FrameOf(last)) .. " ui=" .. DT.YN(ui) .. " cf=" .. cf .. " why=" .. tostring(why))
    local selected = SELECTED_CHAT_FRAME
    if IsSecret(selected) then selected = nil end
    local at = "box " .. DT.RectText(box) .. " " .. DT.Anchor(box) .. " | owner " .. DT.RectText(owner)
        .. " | main " .. DT.RectText(main) .. " | active=" .. DT.Name(FrameOf(active))
        .. " selected=" .. DT.Name(selected) .. " dock=" .. DT.Name(DT.DockWindow())
    if at ~= d.lastAt then
        d.lastAt = at
        PE:Debug("chat", "typing line at: " .. at)
    end
end

-- "box=ChatFrame1 dock=ChatFrame1": the window of the typing line the game would use, and the
-- window the chat's tab row shows.
function C28.Windows()
    return "box=" .. DT.Name(FrameOf(DT.CurrentBox())) .. " dock=" .. DT.Name(DT.DockWindow())
end

-- The game's last used typing line is another one than at the last look: the typing line lines.
-- The first look of a session only remembers it.
function C28.LastLook()
    local d = C28.deep
    local last = DT.Util(true) or false
    if d.lastBox ~= nil and last ~= d.lastBox then
        C28.TypingLine("changed")
    end
    d.lastBox = last
end

-- 0.31.0 (§4): the guard, asked before a pick opens chat. What is wrong with the chat windows
-- for typing, as the text of a note and a short reason for the log; nil when nothing is.
--   The typing line the game would use belongs to a window that is not the one the chat's tab
--   row shows, or a chat window is out of the tab row, or the main chat is minimized.
-- With the "classic" chat style the game always types in the main chat's line, whatever the
-- other windows do (ChatFrameUtil.lua:574), so only a minimized main chat counts there.
function C28.GuardText()
    local RESET = " To put it back: the game's Options, Social, \"Reset Chat Positions\"."
    local main = DT.Main()
    if DT.Field(main, "minimized") == true then
        return "The main chat window is minimized, so typing may open in the wrong place." .. RESET, "main chat minimized"
    end
    if DT.Style() == "classic" then return nil end
    local owner, dock = FrameOf(DT.CurrentBox()), DT.DockWindow()
    local loose = DT.Loose()
    if type(owner) == "table" and type(dock) == "table" and owner ~= dock and not DT.Field(owner, "isTemporary") then
        local which = "not the one the chat's tab row shows"
        for _, frame in ipairs(loose) do
            if frame == owner then which = "out of the chat's tab row" end
        end
        local title = DT.Title(owner)
        return (title and ("Chat typing is set to your \"" .. Escape(title) .. "\" chat window, which is " .. which)
                or ("Chat typing is set to a chat window that is " .. which))
            .. ", so the typing line may open in the wrong place." .. RESET,
            "typing line on " .. DT.Name(owner) .. ", tab row shows " .. DT.Name(dock)
    end
    local frame = loose[1]
    if frame then
        local title = DT.Title(frame)
        return (title and ("Your \"" .. Escape(title) .. "\" chat window is") or "One of your chat windows is")
            .. " out of the chat's tab row" .. (DT.Field(frame, "minimized") == true and " and minimized" or "")
            .. ", so typing may open in the wrong place." .. RESET,
            DT.Name(frame) .. " out of the tab row"
    end
    return nil
end

-- The note, at most once a session and never in a fight (a pick in a fight asks again at the
-- next pick). It stops nothing: the pick goes on. Read only.
function C28.Guard()
    if C28.guardSaid then return end
    local okFight, fight = pcall(PE.InCombat, PE)
    if not okFight or fight ~= false then return end
    local text, why = C28.GuardText()
    if not text then return end
    C28.guardSaid = true
    mod:Print(text)
    if PE.debugOn then PE:Debug("chat", "guard note said: " .. tostring(why)) end
end

-- One frame after the typing line took the focus: "<step>: <snapshot>". A focus that came and
-- went in the same instant (the game does that about ten times at login) writes nothing.
function C28.AfterStep(step, box)
    if not C28.DeepOn() then return end
    local d = C28.deep
    local open = d.open
    if not open then return end
    mod:After(0, function()
        if d.open ~= open or open.said or not C28.DeepOn() then return end
        open.said = true
        C28.CloseLine() -- a close still waiting for its look is written first
        PE:Debug("chat", step .. ": " .. C28.Snapshot(box))
        C28.LastLook()
    end)
end

-- The typing line took the focus: chat is open.
function C28.Opened(box)
    if not C28.DeepOn() then return end
    local d = C28.deep
    if d.open and d.open.box == box then return end
    d.open = { at = Now(), sends = 0, box = box, said = false }
    C28.AfterStep("opened", box)
end

-- "closed: open 4.9 s, 1 Send, held=n foot=n": how long chat was open, the Sends in it, and
-- whether the controller still lists the chat window or its footer is still up at the look.
function C28.CloseLine()
    local d = C28.deep
    local close = d.close
    if not close then return end
    d.close = nil
    if not C28.DeepOn() then return end
    local frame = FrameOf(close.box)
    PE:Debug("chat", string.format("closed: open %.1f s, %d Send%s, held=%s foot=%s", close.seconds, close.sends,
        close.sends == 1 and "" or "s", DT.YN(Held(frame)), DT.YN(FooterUp(frame))))
end

-- The focus left the typing line: chat is closed. Its line is written a second later.
function C28.Closed(box)
    local d = C28.deep
    local open = d.open
    if not open then return end
    d.open = nil
    if not (open.said and C28.DeepOn()) then return end
    C28.CloseLine()
    d.close = { seconds = Now() - open.at, sends = open.sends, box = box }
    d.serial = d.serial + 1
    local serial = d.serial
    mod:After(DT.CLOSE_LOOK, function()
        if serial == d.serial then C28.CloseLine() end
    end)
end

-- A typing line that is not the main chat's was shown or hidden: the typing line lines.
function C28.Moved(box, word)
    if not C28.DeepOn() then return end
    local _, mainBox = DT.Main()
    if box == mainBox then return end
    C28.TypingLine(word, box)
end
---------------------------------------------------------------------------
-- 0.30.7 (spec 2026-12-22-0.30.7-cleanup-round.md §3): Late text note, an experimental row of the
-- Quick Menu card, Off. Apart from the trace and the Debug log. While it is On (and a piece that
-- opens chat is on), only the game's "about to send" callback is registered for it; 0.3 s and
-- 1.5 s after a send, one look at the box's letter count. Letters there again: one line in the
-- chat window, at most once per send. It never sends, types, clears or focuses anything, and no
-- look is made in a fight. Every read is guarded.
---------------------------------------------------------------------------

-- Fields, not locals: the file is at Lua's 200.
C28.late = { serial = 0, looks = { 0.3, 1.5 }, KEY = "chatLateNote",
    TEXT = "Part of your message reached the box after Send: press Send again." }

function C28.late.On()
    return running and OpensChat() and RowOn(C28.late.KEY)
end

-- A fight, or no clear answer: no look.
function C28.late.Fight()
    local ok, fight = pcall(PE.InCombat, PE)
    return not ok or fight ~= false
end

function C28.LateSent(box)
    local L = C28.late
    if not L.On() or L.Fight() then return end
    L.serial = L.serial + 1
    local serial = L.serial
    for _, delay in ipairs(L.looks) do
        mod:After(delay, function()
            if serial ~= L.serial or not L.On() or L.Fight() then return end
            local n = DT.Letters(box)
            if not (n and n > 0) then return end
            L.serial = L.serial + 1 -- once per send: the other look does nothing
            mod:Print(L.TEXT)
            if PE.debugOn then PE:Debug("chat", string.format("late text note said: %d letters %.1f s after Send", n, delay)) end
        end)
    end
end

-- The game's "about to send" callback: it fires on every Send press, before the text is read,
-- so the box still holds it. 0.31.0 (§4): the line says how many letters went (0: the handheld's
-- keyboard handed nothing over), never the words, the type or who a whisper is for. Then three
-- looks at the box: letters in it again within 1.5 s are "text arrived after Send", once a Send.
function C28.Sent(box)
    -- 0.30.7: the Late text note has its own row, apart from the trace and the Debug log.
    C28.LateSent(box)
    if not C28.DeepOn() then return end
    local d = C28.deep
    if d.open then d.open.sends = d.open.sends + 1 end
    local n = DT.Letters(box)
    PE:Debug("chat", "sent (type " .. DT.Type(box) .. ", " .. (n and tostring(n) or "?") .. " letters)")
    d.sentSerial = d.sentSerial + 1
    local serial = d.sentSerial
    for _, delay in ipairs(DT.AFTER_SEND) do
        mod:After(delay, function()
            if serial ~= d.sentSerial or not C28.DeepOn() then return end
            local late = DT.Letters(box)
            if not (late and late > 0) then return end
            d.sentSerial = d.sentSerial + 1 -- once a Send: the other looks do nothing
            PE:Debug("chat", "text arrived after Send: " .. late .. " letters")
        end)
    end
end

-- A field, not a local: the file is at Lua's 200.
C28.actions = {
    ["ChatFrame.OnEditBoxShow"] = function(box) C28.Moved(box, "shown") end,
    ["ChatFrame.OnEditBoxHide"] = function(box) C28.Moved(box, "hidden") end,
    ["ChatFrame.OnEditBoxFocusGained"] = function(box) C28.Opened(box) end,
    ["ChatFrame.OnEditBoxFocusLost"] = function(box) C28.Closed(box) end,
    [C28.PRESEND] = function(box) C28.Sent(box) end,
}

-- Puts our callbacks on the EventRegistry or takes them off, as the rows and the pieces say: all
-- five while the trace is On, only the Send one for the Late text note otherwise, none with both
-- Off. Only while a piece that opens chat is on. on: the Quick Menu's state (OnEnable /
-- OnDisable pass it; nil asks).
function C28.Sync(on)
    if on == nil then on = running end
    on = on and OpensChat()
    local trace = on and RowOn("c28Trace")
    local late = on and RowOn(C28.late.KEY)
    local reg = EventRegistry
    local usable = type(reg) == "table" and type(reg.RegisterCallback) == "function"
        and type(reg.UnregisterCallback) == "function"
    if not C28.handlers then
        C28.handlers = {}
        for event, fn in pairs(C28.actions) do
            -- Called as func(owner, box) (CallbackRegistry.lua:112-240).
            C28.handlers[event] = mod:Wrap(function(_, box) fn(box) end)
        end
    end
    for _, event in ipairs(C28_EVENTS) do
        local want = trace or (late and event == C28.PRESEND)
        if want and not C28.registered[event] and usable then
            if pcall(reg.RegisterCallback, reg, event, C28.handlers[event], C28.owner) then
                C28.registered[event] = true
            end
        elseif not want and C28.registered[event] then
            if usable then pcall(reg.UnregisterCallback, reg, event, C28.owner) end
            C28.registered[event] = nil
        end
    end
    if not trace then
        -- The trace's looks stop with the row.
        local d = C28.deep
        d.open, d.close = nil, nil
        d.serial, d.sentSerial = d.serial + 1, d.sentSerial + 1
    end
    -- 0.30.7: the Late text note's looks stop with its row.
    if not late then C28.late.serial = C28.late.serial + 1 end
end

-- What a tap on one of the rows does after saving it.
function PE.Chat.RowsChanged()
    C28.Sync()
end

-- 0.31.0 (§4), read only, for Checks.lua: the chat windows as the two self-checks need them.
--   loose   the windows out of the chat's tab row: { name =, title =, minimized =, shown =, rect = }
--   owner, docked   the window of the typing line the game would use, and whether it is docked
--   offRow  true: that window is not the one the tab row shows (never said for the "classic"
--           chat style, where the main chat's line is always the one)
--   over    the visible typing line's top, in units over the main chat's bottom (the game puts
--           it 2 under); nil while the line is not visible or has no place
--   main    the main chat's rectangle as text
function Chat.TypingState()
    local box = DT.CurrentBox()
    local owner, dock, main = FrameOf(box), DT.DockWindow(), DT.Main()
    local out = { loose = {}, owner = DT.Name(owner), docked = DT.Field(owner, "isDocked") and true or false,
        main = DT.RectText(main), near = DT.NEAR }
    for i, frame in ipairs(DT.Loose()) do
        out.loose[i] = { name = DT.Name(frame), title = DT.TitleWord(frame), minimized = DT.Field(frame, "minimized") == true,
            shown = BoxShown(frame) == true, rect = DT.RectText(frame) }
    end
    out.offRow = type(owner) == "table" and type(dock) == "table" and owner ~= dock and DT.Style() ~= "classic"
    if DT.Visible(box) == true then
        local _, bottom, _, height = DT.Rect(box)
        local _, mainBottom = DT.Rect(main)
        if bottom and mainBottom then out.over = bottom + height - mainBottom end
    end
    return out
end

-- For Checks.lua at a flag: the typing line lines.
function Chat.TypingLine(why)
    C28.TypingLine(why)
end

-- For the layout's snapshot (ControllerLayout.lua): { { name, frame, flags }, ... }. The typing
-- line the game would use, while it is visible, and each window out of the chat's tab row (its
-- small bar when it is minimized). Written as lines only: they take no part in the overlap and
-- off-screen checks.
function Chat.SnapshotPieces()
    local out = {}
    local box = DT.CurrentBox()
    if DT.Visible(box) == true then out[#out + 1] = { "chat typing line", box, { skip = true } } end
    for i, frame in ipairs(DT.Loose()) do
        local bar = DT.Field(frame, "minFrame")
        local shown = (DT.Field(frame, "minimized") == true and type(bar) == "table") and bar or frame
        out[#out + 1] = { i == 1 and "loose chat window" or ("loose chat window " .. i), shown, { skip = true } }
    end
    return out
end

---------------------------------------------------------------------------
-- What the character can talk in right now
---------------------------------------------------------------------------

local function AddTarget(list, label, chatType, target, slash)
    list[#list + 1] = { label = label, chatType = chatType, target = target, slash = slash }
end

local function Pack(...)
    return select("#", ...), { ... }
end

local function ChannelList()
    return Pack(GetChannelList())
end

local function ChannelLabel(name)
    -- Community channels arrive as "Community:1:2"; the game has the real name.
    local resolve = ChatFrameUtil and ChatFrameUtil.ResolveChannelName
    if type(resolve) == "function" then
        local ok, nice = pcall(resolve, name)
        if ok and type(nice) == "string" and nice ~= "" then name = nice end
    end
    return name
end

local function GatherTargets()
    local list = {}
    AddTarget(list, "Say", "SAY", nil, "/s")
    AddTarget(list, "Yell", "YELL", nil, "/y")
    if type(IsInGroup) == "function" and IsInGroup() then AddTarget(list, "Party", "PARTY", nil, "/p") end
    if type(IsInRaid) == "function" and IsInRaid() then AddTarget(list, "Raid", "RAID", nil, "/raid") end
    if type(IsInGuild) == "function" and IsInGuild() then AddTarget(list, "Guild", "GUILD", nil, "/g") end
    if type(GetChannelList) == "function" then
        -- id, name, disabled, id, name, disabled, ...
        local ok, count, channels = pcall(ChannelList)
        if ok and type(count) == "number" and type(channels) == "table" then
            for i = 1, count, 3 do
                local id, name, disabled = channels[i], channels[i + 1], channels[i + 2]
                if type(id) == "number" and id > 0 and type(name) == "string" and name ~= "" and not disabled then
                    AddTarget(list, id .. ". " .. Escape(ChannelLabel(name)), "CHANNEL", id, "/" .. id)
                end
            end
        end
    end
    return list
end

---------------------------------------------------------------------------
-- The window
-- As big as its content and centred: the pieces that are on, in this order and with
-- no gap or heading for one that is off: a "Talk in" heading and the targets, the
-- quick messages, a "Whispers" heading and the names, the mount square, in three
-- columns of chips. Every size in it is the shared size times the "Window size"
-- setting (opts.scale, 70 to 150 per cent), except the border. So the window
-- lays out its own title bar and has its own three fonts, set again only when
-- it opens or redraws and a size has changed.
---------------------------------------------------------------------------

local UI, M, S
local panel, area
local settingsButton, clearButton
local talkText, whispersText, emptyText
local quickText, slotButton, slotText -- the "Quick slots" line; made the first time it is drawn
local targetButtons = {} -- reused on every redraw
local navList = {}       -- tappable buttons in reading order
local built, buildFailed = false, false
local onTargetClick, hubClick
local settingsHooked = false

local COLS = 3
local CHIP_WIDTH = 3.4                  -- in buttons
local SCALE_MIN, SCALE_MAX, SCALE_DEFAULT = 70, 150, 100

local COLOR_HEAD = { 1, 0.82, 0 }
local COLOR_DIM = { 0.62, 0.62, 0.62 }
local COLOR_DOT = { 0.88, 0.08, 0.08 }
local COLOR_PLAIN = { 1, 1, 1 }

local SLOT_SIZE = 1.5                   -- the mount square's side, in buttons
local NOTE_FIGHT = "Not in a fight"
local NOTE_MISSING = "Not available on this version of the game"

local function Scale()
    local n = tonumber(mod and mod.opts and mod.opts.scale)
    if not n then return SCALE_DEFAULT end
    return min(max(n, SCALE_MIN), SCALE_MAX)
end

-- The window's sizes (S): the shared ones times the scale, the border as it
-- is. A window that would be wider than the screen is made smaller to fit.
local function ScaledMetrics(withBar)
    M = UI:Metrics()
    local s = Scale() / 100
    local screenWidth = UIParent:GetWidth()
    if type(screenWidth) ~= "number" or screenWidth < 100 then screenWidth = 1024 end
    local width = (2 * M.pad + COLS * CHIP_WIDTH * M.button + (COLS - 1) * M.gap) * s
    -- A controller player with the arrows row On may get the scroll bar: its
    -- room counts too, so the window with the bar still fits. 0.24.0: only when
    -- the list scrolls (withBar, DoRefresh's second pass). A touch player's
    -- window fits as in 0.22.0 (its bar was never counted here).
    if withBar and not PE:UsesTouch() then width = width + (M.button * 0.75 + M.gap) * s end
    if width > screenWidth * 0.96 then s = s * screenWidth * 0.96 / width end
    S = S or {}
    S.scale = s
    S.button, S.gap, S.pad, S.row = M.button * s, M.gap * s, M.pad * s, M.row * s
    S.fontSize, S.smallFontSize = M.fontSize * s, M.smallFontSize * s
    S.border = M.border
    return S
end

-- The window's own fonts. Each copies the face of the shared font of its
-- kind at the window's size. false when one could not be made: that kind
-- then keeps the shared font (the right face, at the normal size).
local FONT_NAMES = {
    font = "PocketEssentialsChatFont",
    small = "PocketEssentialsChatFontSmall",
    title = "PocketEssentialsChatFontTitle",
}
local FONT_SHARED = { font = "font", small = "smallFont", title = "titleFont" } -- fields of UI:Metrics()
local FONT_COLOR = { font = { 1, 1, 1 }, small = { 0.84, 0.84, 0.84 }, title = { 1, 0.82, 0 } }
local fonts, fontSizes = {}, {}

local function SharedFont(kind)
    local object = _G[M[FONT_SHARED[kind]]]
    if type(object) == "table" and type(object.GetFont) == "function" then return object end
    return nil
end

local function UpdateFonts()
    local sizes = { font = S.fontSize, small = S.smallFontSize, title = S.fontSize * 1.12 }
    for kind, name in pairs(FONT_NAMES) do
        local object = fonts[kind]
        if object == nil then
            local ok, made = false, nil
            if type(CreateFont) == "function" then ok, made = pcall(CreateFont, name) end
            object = (ok and made) or false
            if object then
                local c = FONT_COLOR[kind]
                pcall(object.SetTextColor, object, c[1], c[2], c[3], 1)
                pcall(object.SetShadowColor, object, 0, 0, 0, 1)
                pcall(object.SetShadowOffset, object, 1, -1)
            end
            fonts[kind] = object
        end
        if object and (not fontSizes[kind] or abs(fontSizes[kind] - sizes[kind]) > 0.001) then
            local shared = SharedFont(kind)
            local ok, file, _, flags = false, nil, nil, nil
            if shared then ok, file, _, flags = pcall(shared.GetFont, shared) end
            if ok and type(file) == "string" and file ~= "" then
                local set = pcall(object.SetFont, object, file, sizes[kind], type(flags) == "string" and flags or "")
                if set and object:GetFont() then
                    fontSizes[kind] = sizes[kind]
                else
                    fonts[kind] = false
                end
            else
                fonts[kind] = false
            end
        end
    end
end

-- The font object for a kind: the window's own, or the shared one.
local function FontFor(kind)
    return fonts[kind] or SharedFont(kind)
end

-- Set once, when the text is made: the object stays the same and its size
-- follows the window. (Setting a font object again could reset the colour a
-- button's style gave its label.)
local function UseFont(fontString, kind)
    local object = FontFor(kind)
    if object then fontString:SetFontObject(object) end
end

-- A button's label inset at the window's size.
local function FitLabel(btn)
    btn.peText:ClearAllPoints()
    btn.peText:SetPoint("LEFT", btn, "LEFT", S.gap * 0.5, 0)
    btn.peText:SetPoint("RIGHT", btn, "RIGHT", -S.gap * 0.5, 0)
end

-- The title bar at the window's size: what UI.lua's panel layout does with
-- the shared sizes, with Settings left of Close.
local function LayoutChrome(width, height)
    panel:SetPanelSize(width, height)
    local b, bar = S.border, S.button + S.gap
    local close = panel.closeButton
    close:SetSize(S.button * 2, S.button)
    close:ClearAllPoints()
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(b + S.gap * 0.5), -(b + S.gap * 0.5))
    FitLabel(close)

    settingsButton:SetSize(S.button * 2.6, S.button)
    settingsButton:ClearAllPoints()
    settingsButton:SetPoint("RIGHT", close, "LEFT", -S.gap, 0)
    FitLabel(settingsButton)

    panel.peTitle:ClearAllPoints()
    panel.peTitle:SetPoint("LEFT", panel, "TOPLEFT", S.pad, -(b + bar * 0.5))
    panel.peTitle:SetPoint("RIGHT", settingsButton, "LEFT", -S.gap, 0)

    panel.peLine:ClearAllPoints()
    panel.peLine:SetPoint("TOPLEFT", panel, "TOPLEFT", b, -(b + bar))
    panel.peLine:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -b, -(b + bar))

    panel.content:ClearAllPoints()
    panel.content:SetPoint("TOPLEFT", panel, "TOPLEFT", S.pad, -(b + bar + S.gap))
    panel.content:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -S.pad, S.pad)
end

local function PlaceText(fontString, text, y, width, color)
    fontString:ClearAllPoints()
    fontString:SetPoint("TOPLEFT", area.child, "TOPLEFT", 0, -y)
    fontString:SetWidth(max(width, 10))
    fontString:SetText(text)
    fontString:SetTextColor(color[1], color[2], color[3], 1)
    fontString:Show()
end

-- The round red dot at a chip's top-right, for a name waiting for an answer.
local function SetDot(btn, shown)
    local dot = btn.peChatDot
    if not shown then
        if dot then dot:SetShown(false) end
        return
    end
    if not dot then
        dot = UI:CreateDisc(btn, "OVERLAY", 5)
        dot:SetColor(COLOR_DOT[1], COLOR_DOT[2], COLOR_DOT[3], 1)
        btn.peChatDot = dot
    end
    local size, inset = S.smallFontSize * 0.7, S.gap * 0.6
    dot:Layout(btn, size)
    dot.texture:ClearAllPoints()
    dot.texture:SetPoint("CENTER", btn, "TOPRIGHT", -(inset + size * 0.5), -(inset + size * 0.5))
    dot:SetShown(true)
end

-- index counts from 1 in a grid whose top is at y.
local function PlaceChip(btn, label, index, y, style)
    local chip = S.button * CHIP_WIDTH
    local col, row = (index - 1) % COLS, floor((index - 1) / COLS)
    local top = y + row * (S.button + S.gap)
    btn:SetSelected(false)
    btn:SetStyle(style or "normal")
    btn:SetBadgeText(nil)
    SetDot(btn, false)
    btn:ClearAllPoints()
    btn:SetLabel(label)
    btn:SetSize(chip, S.button)
    btn:SetPoint("TOPLEFT", area.child, "TOPLEFT", col * (chip + S.gap), -top)
    FitLabel(btn)
    btn.peScrollTop, btn.peScrollBottom = top, top + S.button
    btn:Show()
    navList[#navList + 1] = btn
end

local function TargetButton(index)
    local btn = targetButtons[index]
    if not btn then
        btn = UI:CreateButton(area.child, "")
        UseFont(btn.peText, "font")
        btn:SetScript("OnClick", onTargetClick)
        targetButtons[index] = btn
    end
    return btn
end

---------------------------------------------------------------------------
-- The mount square's line: a heading and one square, the mount, the last piece.
-- Drawn only while the piece "Mount square" is On. The square is
-- a button of our own from the window's button maker with a picture of our
-- own on it; QuickSlots.lua says what it shows (QS:Line) and does the tap
-- (QS:Tap). The game is asked when the window is drawn and on a tap, never
-- in between, except with the row "Mount square, live" On (see Live below).
---------------------------------------------------------------------------

local function QuickOn()
    return PE.QuickSlots ~= nil and Chat.PieceOn("mount")
end

-- What the square should show right now, or nil when the line is not drawn.
-- fight: true or false when the caller knows better than InCombatLockdown (see Live below).
local function QuickState(fight)
    if not QuickOn() then return nil end
    local ok, state = mod:Safe(PE.QuickSlots.Line, PE.QuickSlots, fight)
    if ok and type(state) == "table" then return state end
    return nil
end

local Refresh

-- "Mount square, live" (0.22.0, built in at 0.26.0): while the mount square
-- is On and the window is open, the square is drawn again when a fight starts
-- or ends, when the player mounts or gets off, and when the game says whether
-- a mount can be used here has changed (going indoors or outdoors). The events
-- are registered only for that time. No timer. registered: whether they are;
-- fight: what to draw as "in a fight" while the answer of InCombatLockdown is
-- not yet right; last: the state of the latest drawing, for the log line.
local Live = { registered = false, fight = nil, last = nil }

-- A tap on the square. Getting on or off closes the window. In a fight
-- nothing is asked of the game and the line says so; the window stays open.
local function SlotClicked()
    local QS = PE.QuickSlots
    if not QS then return end
    local action = QS:Tap()
    if action == "summon" or action == "dismiss" then
        panel:Hide()
        return
    end
    -- Drawn again first: a fight may have started since the window opened.
    Refresh()
    if not (slotText and slotText:IsShown()) then
        -- 0.33.2: on the shared line there is no text beside the square; the note goes to chat,
        -- as the Reset dungeons button's does.
        if panel:IsShown() and slotButton and slotButton:IsShown() then
            if action == "combat" then mod:Print("Mount: " .. NOTE_FIGHT:lower() .. ".")
            elseif action == "missing" then mod:Print("Mount: " .. NOTE_MISSING:lower() .. ".") end
        end
        return
    end
    if action == "combat" then
        slotText:SetText(NOTE_FIGHT)
    elseif action == "missing" then
        slotText:SetText(NOTE_MISSING)
    end
    slotText:SetTextColor(COLOR_HEAD[1], COLOR_HEAD[2], COLOR_HEAD[3], 1)
end

local function QuickBuild()
    if slotButton then return end
    quickText = UI:CreateText(area.child, "small")
    UseFont(quickText, "small")
    quickText:SetWordWrap(false)
    slotText = UI:CreateText(area.child, "font")
    UseFont(slotText, "font")
    slotText:SetWordWrap(false)
    slotText:SetJustifyH("LEFT")
    local btn = UI:CreateButton(area.child, "")
    UseFont(btn.peText, "font")
    -- Above the button's fill, under its pressed flash.
    btn.peSlotIcon = btn:CreateTexture(nil, "BORDER", nil, 1)
    btn:SetScript("OnClick", mod:Wrap(SlotClicked))
    slotButton = btn
end

local function QuickHide()
    if not slotButton then return end
    quickText:Hide()
    slotText:Hide()
    slotButton:Hide()
end

-- The height of the line (the gap before it is the caller's).
local function QuickHeight(head)
    return head + S.button * SLOT_SIZE
end

-- Draws the line with its heading's top at y. Returns the y under the square.
-- 0.35.0: shared (the Dungeon reset piece is On too) draws the mount as the first of three equal
-- buttons, one chip wide and one button high: its picture at the left and the word Mount, or Dismount
-- while mounted, beside it. Reset dungeons and Flag this take the next two places (DoRefresh).
local function PlaceQuick(state, y, head, contentWidth, shared)
    QuickBuild()
    -- 0.33.3: on the shared line the heading is the Dungeon reset piece's ("Mount and dungeons",
    -- DR.Place): the square is too narrow for a heading of its own (on the device the two ran
    -- together as "MountDungeons").
    if shared then quickText:Hide() else PlaceText(quickText, "Mount", y, contentWidth, COLOR_HEAD) end
    local top = y + head
    local side = S.button * (shared and 1 or SLOT_SIZE)
    local btn = slotButton
    btn:SetStyle(state.greyed and "disabled" or "normal")
    btn:SetSelected(state.bright and true or false)   -- the bright edge while mounted
    btn:ClearAllPoints()
    btn:SetSize(shared and S.button * CHIP_WIDTH or side, side)
    btn:SetPoint("TOPLEFT", area.child, "TOPLEFT", 0, -top)
    FitLabel(btn)
    btn.peText:SetJustifyH("CENTER")
    local icon = btn.peSlotIcon
    if state.icon ~= nil then
        -- Inside the button's edge, so the edge (gold while mounted) shows round it.
        local inset = S.border * 3
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", btn, "TOPLEFT", inset, -inset)
        if shared then
            -- A square picture at the left; the word sits between it and the right edge.
            local pic = side - 2 * inset
            icon:SetSize(pic, pic)
            btn.peText:ClearAllPoints()
            btn.peText:SetPoint("LEFT", btn, "LEFT", inset + pic + S.gap, 0)
            btn.peText:SetPoint("RIGHT", btn, "RIGHT", -S.gap * 0.5, 0)
            btn.peText:SetJustifyH("LEFT")
        else
            icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -inset, inset)
        end
        icon:SetTexture(state.icon)
        icon:SetDesaturated(state.greyed and true or false)
        local shade = state.greyed and 0.45 or 1
        icon:SetVertexColor(shade, shade, shade, 1)
        icon:Show()
        btn:SetLabel(shared and (state.action == "dismiss" and "Dismount" or "Mount") or "")
    else
        icon:Hide()
        btn:SetLabel(shared and (state.action == "dismiss" and "Dismount" or "Mount") or "?")
    end
    -- The heading counts as part of the stop, so the d-pad brings it into view too.
    btn.peScrollTop, btn.peScrollBottom = y, top + side
    btn:Show()
    navList[#navList + 1] = btn

    if shared then
        slotText:Hide()
        return top + side
    end
    local color = state.greyed and COLOR_DIM or COLOR_PLAIN
    slotText:ClearAllPoints()
    slotText:SetPoint("LEFT", btn, "RIGHT", S.gap, 0)
    slotText:SetWidth(max(contentWidth - side - S.gap, 10))
    slotText:SetText(state.label)
    slotText:SetTextColor(color[1], color[2], color[3], 1)
    slotText:Show()
    return top + side
end

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, C3): "Flag this", the last button of the window,
-- drawn only while the Debug log is on. A tap closes the window (so a screenshot shows the
-- screen, not this window) and flags the moment (PE:Flag, Core.lua). Made the first time it is
-- drawn; the game is asked nothing.
local FlagLine = { button = nil }

function FlagLine.On()
    return PE.debugOn == true and type(PE.Flag) == "function"
end

function FlagLine.Height()
    return S.button
end

function FlagLine.Tapped()
    panel:Hide()
    PE:Flag()
end

-- Draws the button with its top at y, as chip number index of its line (1 when not given; 3 on
-- the line shared with Reset dungeons, 0.33.2). Returns the y under it.
function FlagLine.Place(y, index)
    if not FlagLine.button then
        local btn = UI:CreateButton(area.child, "Flag this")
        UseFont(btn.peText, "font")
        btn:SetScript("OnClick", mod:Wrap(FlagLine.Tapped))
        FlagLine.button = btn
    end
    PlaceChip(FlagLine.button, "Flag this", index or 1, y)
    return y + S.button
end

function FlagLine.Away()
    if FlagLine.button then FlagLine.button:Hide() end
end

-- The height of n chips in rows of three.
local function GridHeight(n)
    local rows = ceil(n / COLS)
    if rows < 1 then return 0 end
    return rows * S.button + (rows - 1) * S.gap
end

---------------------------------------------------------------------------
-- 0.28.0, row "Quick messages" (c28Quick, spec §3), a Quick Menu piece since 0.29.0: three chips,
-- Hello, Bye and Handheld. A tap sends one fixed line, inside
-- the tap itself (Say needs a real button press, so nothing here is put off to a timer). It
-- never touches the chat box or the A key. Refused in a fight and while the game blocks addon
-- chat; a line can go once every 10 s and any two lines need 3 s between them. No events, no
-- timer: the game is asked when the window is drawn and on a tap.
---------------------------------------------------------------------------

local QM = {
    lines = {
        { key = "hello", label = "Hello", text = "Hi everyone!" },
        { key = "bye", label = "Bye", text = "Thanks, take care. Bye!" },
        { key = "handheld", label = "Handheld", text = "I'm playing on a handheld, so my replies may be slow." },
    },
    names = { SAY = "Say", PARTY = "Party", RAID = "Raid", INSTANCE_CHAT = "Instance" },
    buttons = {},       -- the three chips, made the first time they are drawn
    heading = nil,
    lastAt = nil,       -- GetTime() of the latest line sent
    lastBy = {},        -- [key] = GetTime() of the latest send of that line
}
local QM_EACH, QM_ANY = 10, 3 -- seconds between the same line, between any two lines

function QM.On()
    return C28.RowOn("c28Quick")
end

-- Where a line goes now: the instance group first, then raid, party, else Say
-- (the order of Forever's own radial, GamepadRadial.lua:1038-1054). 0.29.0: the same whether
-- Talk in is on or off (the pieces are independent).
function QM.Channel()
    local inst = LE_PARTY_CATEGORY_INSTANCE
    if inst ~= nil and type(IsInGroup) == "function" and IsInGroup(inst) then
        return (type(IsInRaid) == "function" and IsInRaid(inst)) and "RAID" or "INSTANCE_CHAT"
    end
    if type(IsInRaid) == "function" and IsInRaid() then return "RAID" end
    if type(IsInGroup) == "function" and IsInGroup() then return "PARTY" end
    return "SAY"
end

-- nil when a line may be sent, else "fight" or "lockdown".
function QM.Blocked()
    if PE:CombatRestricted() then return "fight" end
    if InLockdown() then return "lockdown" end
    local kinds = Enum and Enum.AddOnRestrictionType
    local chatKind = kinds and kinds["Chat"]
    if C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and chatKind ~= nil then
        local ok, active = pcall(C_RestrictedActions.IsAddOnRestrictionActive, chatKind)
        if ok and (active == true or IsSecret(active)) then return "lockdown" end
    end
    return nil
end

function QM.Height(head)
    return head + S.button
end

function QM.Tapped(btn)
    local line = btn.peQuick
    if not line then return end
    local blocked = QM.Blocked()
    if blocked then
        if PE.debugOn then
            PE:Debug("chat", "quick message refused: " .. (blocked == "fight" and "in a fight" or "chat lockdown"))
        end
        if blocked == "fight" then
            mod:Print("Not during a fight.")
            btn:SetLabel("Not in a fight")
        else
            mod:Print("The game blocks addon chat here right now.")
            btn:SetLabel("Chat blocked")
        end
        FitLabel(btn)
        return
    end
    local now = Now()
    local wait = 0
    if QM.lastBy[line.key] then wait = max(wait, QM_EACH - (now - QM.lastBy[line.key])) end
    if QM.lastAt then wait = max(wait, QM_ANY - (now - QM.lastAt)) end
    if wait > 0 then
        if PE.debugOn then PE:Debug("chat", "quick message " .. line.key .. " held: wait " .. ceil(wait) .. " s") end
        mod:Print("Wait a moment before sending that again.")
        return
    end
    local channel = QM.Channel()
    -- Sent right here, in the tap: never put off.
    local ok, err = pcall(C_ChatInfo.SendChatMessage, line.text, channel)
    if not ok then
        if PE.debugOn then PE:Debug("chat", "quick message send failed: " .. PE.Plain(err)) end
        mod:Print("The message could not be sent.")
        return
    end
    QM.lastAt, QM.lastBy[line.key] = now, now
    if PE.debugOn then PE:Debug("chat", "quick message " .. line.key .. " sent to " .. channel) end
    panel:Hide()
end

-- Draws the heading and the chips with the heading's top at y. Returns the y under the chips.
function QM.Place(y, head, contentWidth)
    if not QM.heading then
        QM.heading = UI:CreateText(area.child, "small")
        UseFont(QM.heading, "small")
        QM.heading:SetWordWrap(false)
        for i, line in ipairs(QM.lines) do
            local btn = UI:CreateButton(area.child, line.label)
            UseFont(btn.peText, "font")
            btn.peQuick = line
            btn:SetScript("OnClick", mod:Wrap(function() QM.Tapped(btn) end))
            QM.buttons[i] = btn
        end
    end
    PlaceText(QM.heading, "Quick messages: to " .. (QM.names[QM.Channel()] or "Say"), y, contentWidth, COLOR_HEAD)
    local style = QM.Blocked() and "disabled" or "normal"
    for i, btn in ipairs(QM.buttons) do PlaceChip(btn, QM.lines[i].label, i, y + head, style) end
    return y + head + S.button
end

function QM.Away()
    if not QM.heading then return end
    QM.heading:Hide()
    for _, btn in ipairs(QM.buttons) do btn:Hide() end
end

---------------------------------------------------------------------------
-- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md §5), piece "Dungeon reset"
-- (qmReset): one button. Until 0.33.3 it opened the game's own box,
-- StaticPopup_Show("CONFIRM_RESET_INSTANCES") (StaticPopup.lua:309, GameDialogDefs.lua:657-666);
-- since 0.33.4 it asks for a second tap and calls ResetInstances itself (DR.Tapped). The game offers the reset (the player portrait's menu,
-- UnitPopupSharedButtonMixins.lua:1189-1215) only outside an instance (IsInInstance,
-- InstanceDocumentation.lua:170) and, in a group, only to its leader (IsInGroup,
-- UnitIsGroupLeader, UnitDocumentation.lua:2039). The same rule, and a fight, dim the button
-- here; a dimmed button can still be tapped and only says why. No events, no timer: the game is
-- asked when the window is drawn and on a tap.
---------------------------------------------------------------------------

local DR = {
    button = nil, heading = nil, -- made the first time they are drawn
    -- [why] = { heading, the chat line for a tap, the log's reason }
    why = {
        fight = { "Dungeons: after the fight", "In a fight: try again when it ends", "in a fight" },
        inside = { "Dungeons: from outside only", "Leave the dungeon first: the game resets dungeons from outside.", "inside an instance" },
        leader = { "Dungeons: leader only", "Only the group leader can reset dungeons.", "in a group, not the leader" },
        unread = { "Dungeons: not now", "The game did not say whether a reset is possible here.", "unreadable" },
    },
}

function DR.On()
    return Chat.PieceOn("reset")
end

-- A plain true or false from a game call; nil when it failed or the answer is hidden.
function DR.Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or IsSecret(v) then return nil end
    return v and true or false
end

-- nil when the reset may be offered now, else a key of DR.why. Read again on every call.
function DR.Blocked()
    if PE:CombatRestricted() then return "fight" end
    local inside = DR.Ask(IsInInstance)
    if inside == nil then return "unread" end
    if inside then return "inside" end
    local grouped = DR.Ask(IsInGroup)
    if grouped == nil then return "unread" end
    if grouped then
        local leader = DR.Ask(UnitIsGroupLeader, "player")
        if leader == nil then return "unread" end
        if not leader then return "leader" end
    end
    return nil
end

-- 0.33.4: the game's own box is no longer opened. On the device a tap gave a refused action:
-- StaticPopup_Show from addon code writes the box's fields in the addon's name, and the game's
-- controller code reads them afterwards. The button asks for a second tap instead (it reads
-- "Tap again to reset" until the window closes), and that tap calls ResetInstances
-- (InstanceDocumentation.lua:195, no restriction listed; the box's own Yes calls the same,
-- GameDialogDefs.lua:662). Not allowed: one chat line, and the window is drawn again (the reason
-- may have changed since it opened).
DR.CONFIRM = "Tap again to reset"

function DR.Tapped()
    local why = DR.Blocked()
    if why then
        DR.armed = nil
        if PE.debugOn then PE:Debug("chat", "dungeon reset: not offered (" .. DR.why[why][3] .. ")") end
        mod:Print(DR.why[why][2])
        Refresh()
        return
    end
    if not DR.armed then
        DR.armed = true
        if PE.debugOn then PE:Debug("chat", "dungeon reset: asked to confirm") end
        Refresh()
        return
    end
    DR.armed = nil
    panel:Hide()
    local ok = type(ResetInstances) == "function" and pcall(ResetInstances)
    if PE.debugOn then PE:Debug("chat", ok and "dungeon reset: asked of the game" or "dungeon reset: call failed") end
    if not ok then mod:Print("Dungeons could not be reset on this version of the game.") end
end

function DR.Height(head)
    return head + S.button
end

-- Draws the heading and the button with the heading's top at y. Returns the y under the button.
-- 0.35.0: shared (the mount button is on the same line) puts the button in the second column, one
-- chip wide like the others; alone it is the first. The label may use two lines, never cut.
function DR.Place(y, head, contentWidth, shared)
    if not DR.button then
        DR.heading = UI:CreateText(area.child, "small")
        UseFont(DR.heading, "small")
        DR.heading:SetWordWrap(false)
        local btn = UI:CreateButton(area.child, "Reset dungeons")
        UseFont(btn.peText, "font")
        btn.peText:SetWordWrap(true)
        btn:SetScript("OnClick", mod:Wrap(DR.Tapped))
        DR.button = btn
    end
    local why = DR.Blocked()
    -- 0.33.3: one heading for the shared line, from the left edge; a reason still reads
    -- "Dungeons: ...", because it is about the reset only.
    local title = why and DR.why[why][1] or (shared and "Mount and dungeons" or "Dungeons")
    PlaceText(DR.heading, title, y, contentWidth, COLOR_HEAD)
    if why then DR.armed = nil end
    PlaceChip(DR.button, DR.armed and DR.CONFIRM or "Reset dungeons", shared and 2 or 1, y + head,
        why and "disabled" or (DR.armed and "warn" or "normal"))
    return y + head + S.button
end

function DR.Away()
    if not DR.button then return end
    DR.heading:Hide()
    DR.button:Hide()
end

local function DoRefresh()
    ScaledMetrics()
    UpdateFonts()
    for i = #navList, 1, -1 do navList[i] = nil end

    -- 0.29.0: only the pieces that are on are asked about and drawn.
    local talk, whisper, quickLines = Chat.PieceOn("talk"), Chat.PieceOn("whispers"), QM.On()
    local reset = DR.On()
    local targets = talk and GatherTargets() or {}
    local list = whisper and List() or nil
    local shown = {}
    if list then
        for i = 1, #list do
            local e = list[i]
            if #shown < MAX_WHISPERS and type(e) == "table" and type(e.name) == "string" then shown[#shown + 1] = e end
        end
    end
    local marked = CountUnanswered(list)
    -- 0.31.0 (§4): one line when the window opens, with what it drew; a redraw writes none.
    if Chat.openNote then
        Chat.openNote = nil
        if PE.debugOn then
            PE:Debug("chat", "picker opened: " .. #targets .. " targets, " .. #shown .. " whisper entries, " .. marked .. " marked"
                .. ", quick messages " .. (quickLines and ("to " .. QM.Channel()) or "off"))
        end
    end

    -- 0.24.0: measured without the arrows bar's room first; when the list scrolls and the
    -- bar will show (controller player), measured again with it, and that
    -- pass's answer is used. A touch player's window is measured once, as 0.23.0.
    -- 0.29.0: each part drawn adds its height, and one gap before it unless it is the first.
    local gap, b, contentWidth, lineHeight, head, contentHeight, quick, chrome, maxHeight, scroll
    for pass = 1, 2 do
        gap, b = S.gap, S.border
        contentWidth = COLS * S.button * CHIP_WIDTH + (COLS - 1) * gap
        lineHeight = S.smallFontSize * 1.15
        head = lineHeight + gap * 0.4
        quick = QuickState(Live.fight)
        -- 0.33.4: a character with no mount yet gets no square. It stays only when the mount
        -- square is the one piece On, so the window is never empty.
        if quick and quick.action == "none" and (talk or quickLines or whisper or reset) then quick = nil end
        Live.last = quick
        local parts = {}
        if talk then parts[#parts + 1] = head + GridHeight(#targets) end
        if quickLines then parts[#parts + 1] = QM.Height(head) end
        if whisper then parts[#parts + 1] = head + (#shown > 0 and GridHeight(#shown + 1) or lineHeight) end
        -- 0.33.2: with Dungeon reset On, the mount square and "Flag this" share its line, so
        -- the three take one line of the window instead of three.
        if reset then
            parts[#parts + 1] = DR.Height(head)
        else
            if quick then parts[#parts + 1] = QuickHeight(head) end
            if FlagLine.On() then parts[#parts + 1] = FlagLine.Height() end
        end
        contentHeight = 0
        for i, h in ipairs(parts) do contentHeight = contentHeight + h + (i > 1 and gap * 1.5 or 0) end

        -- As tall as the content. Only if that is taller than the screen allows
        -- does the list scroll, with its bar beside the chips.
        chrome = b + S.button + gap + gap + S.pad
        local screenHeight = UIParent:GetHeight()
        if type(screenHeight) ~= "number" or screenHeight < 100 then screenHeight = 768 end
        maxHeight = screenHeight * 0.92
        scroll = chrome + contentHeight > maxHeight
        if pass == 1 and scroll and not PE:UsesTouch() then
            ScaledMetrics(true)
            UpdateFonts()
        else
            break
        end
    end
    -- The scroll bar follows the window's own scale, like its chips.
    local barWidth = scroll and (S.button * 0.75 + S.gap) or 0
    local viewHeight = scroll and max(maxHeight - chrome, S.button) or contentHeight

    LayoutChrome(2 * S.pad + contentWidth + barWidth, chrome + viewHeight)
    area:ClearAllPoints()
    area:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, 0)
    area:Layout(contentWidth + barWidth, viewHeight, not scroll, S)

    -- The top of the next part: the first starts at the top of the list, each later one a gap
    -- under the one before.
    local y, drawn = 0, false
    local function PartTop()
        local top = drawn and (y + gap * 1.5) or y
        drawn = true
        return top
    end

    local used = 0
    -- 0.30.4: opened in a fight (Gamepad UI), the channel and whisper buttons are dimmed and the
    -- headings say why; a tap gives the fight note (TargetClicked).
    local inFight = PE:GamepadUI() and PE:InCombat()
    if talk then
        y = PartTop()
        PlaceText(talkText, inFight and "Talk in: after the fight" or "Talk in", y, contentWidth, COLOR_HEAD)
        y = y + head
        for i = 1, #targets do
            local btn = TargetButton(i)
            PlaceChip(btn, targets[i].label, i, y, inFight and "disabled" or nil)
            btn.peChatTarget, btn.peChatEntry = targets[i], nil
        end
        y = y + GridHeight(#targets)
        used = #targets
    else
        talkText:Hide()
    end

    -- 0.29.0: the 0.28.0 order stays (a window looks the same after the update): Quick messages under
    -- Talk in, above Whispers.
    if quickLines then
        y = QM.Place(PartTop(), head, contentWidth)
    else
        QM.Away()
    end

    if whisper then
        y = PartTop()
        PlaceText(whispersText, inFight and "Whispers: after the fight" or "Whispers", y, contentWidth, COLOR_HEAD)
        y = y + head
        if #shown == 0 then
            PlaceText(emptyText, "No whispers yet.", y, contentWidth, COLOR_DIM)
            clearButton:Hide()
            y = y + lineHeight
        else
            emptyText:Hide()
            local tokens
            for i = 1, #shown do
                local entry = shown[i]
                local btn = TargetButton(used + i)
                if entry.bn then
                    -- 0.30.3: the name token for this login; greyed while the friend is not found.
                    tokens = tokens or BN.Tokens()
                    local token = tokens[tostring(entry.battleTag):lower()]
                    if token and not inFight then
                        PlaceChip(btn, token .. BN.MARK, i, y, entry.unanswered and "warn" or "normal")
                    elseif token then
                        PlaceChip(btn, token .. BN.MARK, i, y, "disabled")
                    else
                        PlaceChip(btn, Escape(BN.Short(entry.battleTag)) .. BN.MARK, i, y, "disabled")
                    end
                else
                    PlaceChip(btn, Escape(entry.name), i, y, inFight and "disabled" or (entry.unanswered and "warn" or "normal"))
                end
                btn.peChatTarget, btn.peChatEntry = nil, entry
                if entry.unanswered then SetDot(btn, true) end
            end
            -- Always the last chip, so it is always in the same place. Dimmed
            -- (still tappable) while nothing is marked.
            PlaceChip(clearButton, "Clear marks", #shown + 1, y, marked > 0 and "off" or "disabled")
            y = y + GridHeight(#shown + 1)
            used = used + #shown
        end
    else
        whispersText:Hide()
        emptyText:Hide()
        clearButton:Hide()
    end

    for i = used + 1, #targetButtons do targetButtons[i]:Hide() end

    -- 0.33.2: with Dungeon reset On, one line holds the mount square (one button high, no name
    -- beside it), the Reset dungeons button and "Flag this" (third chip). With it Off the mount
    -- line and "Flag this" are as before, each on its own line.
    local lineTop
    if quick then
        lineTop = PartTop()
        y = PlaceQuick(quick, lineTop, head, contentWidth, reset)
    else
        QuickHide()
    end
    if reset then
        lineTop = lineTop or PartTop()
        y = DR.Place(lineTop, head, contentWidth, quick ~= nil)
    else
        DR.Away()
    end
    if FlagLine.On() then
        if reset then FlagLine.Place(lineTop + head, quick and 3 or 2) else y = FlagLine.Place(PartTop()) end
    else
        FlagLine.Away()
    end
    area:SetContentHeight(max(y, 1))

    if scroll and area.upButton:IsShown() then
        navList[#navList + 1] = area.upButton
        navList[#navList + 1] = area.downButton
    end
    navList[#navList + 1] = settingsButton
    navList[#navList + 1] = panel.closeButton
    panel:NavRefresh()
end

-- Does nothing unless the window is open.
Refresh = function()
    if built and panel:IsShown() then mod:Safe(DoRefresh) end
end

-- True if a target drawn earlier is still there now: the same kind, number
-- and name. Channel numbers shift when a city channel is left, and Party goes
-- when the group does.
local function StillThere(target)
    local now = GatherTargets()
    for i = 1, #now do
        local t = now[i]
        if t.chatType == target.chatType and t.target == target.target and t.label == target.label then return true end
    end
    return false
end

-- 0.30.4: the note for a pick in a fight: our prompt for 4 s and one chat line.
Chat.fightNoteSerial = 0
function Chat.FightNote()
    if PE.debugOn then PE:Debug("chat", "pick in a fight: refused, nothing set") end
    mod:Safe(PromptShow, nil, "In a fight", "Try again when it ends")
    Chat.fightNoteSerial = Chat.fightNoteSerial + 1
    local serial = Chat.fightNoteSerial
    mod:After(4, function()
        -- Only our note: a prompt shown since (a pick after the fight) is left alone.
        if serial == Chat.fightNoteSerial and not typeKeyArmed then PromptHide("fight note over") end
    end)
    mod:Print("In a fight: chat from the Quick Menu works again after it.")
end

local function TargetClicked(btn)
    local entry, target = btn.peChatEntry, btn.peChatTarget
    if not (entry or target) then return end
    if not entry and not StillThere(target) then
        if PE.debugOn then PE:Debug("chat", "tapped target is gone: window redrawn") end
        Refresh()
        mod:Print("That channel is gone.")
        return
    end
    if PE:CombatRestricted() and not PE:GamepadUI() then
        -- Opening the chat box from an addon during a fight is refused by the
        -- game. (With the Gamepad UI on the box is never opened from here,
        -- so a tap is fine in a fight too.)
        panel:Hide()
        if PE.debugOn then PE:Debug("chat", "refused: in a fight") end
        mod:Print("Not during a fight. Open chat the usual way, or try again afterwards.")
        return
    end
    -- 0.30.4 (spec 2026-12-21-0.30.4-experimental-switch-and-fight-picks.md §3): with the Gamepad
    -- UI, a pick in a fight is refused with a note. No chat type is set, nothing is lent, nothing
    -- waits for the fight's end.
    if PE:GamepadUI() and PE:InCombat() then
        panel:Hide()
        Chat.FightNote()
        return
    end
    -- 0.30.3: a Battle.net friend is looked up again on the tap (the token is for this login).
    local bnToken
    if entry and entry.bn then
        bnToken = BN.Tokens()[tostring(entry.battleTag):lower()]
        if not bnToken then
            if PE.debugOn then PE:Debug("chat", "Battle.net friend not found: not on the friends list, or Battle.net not ready") end
            mod:Print("That Battle.net friend cannot be reached right now (not on your friends list, or Battle.net is not connected).")
            Refresh()
            return
        end
    end
    local opened, wasOpen, lent
    -- 0.31.0 (§4): before chat is opened, one look at the game's chat windows. Read only: a note
    -- when typing may land on a window out of the chat's tab row, and the typing line lines.
    mod:Safe(C28.Guard)
    mod:Safe(C28.TypingLine, "pick")
    if bnToken then
        panel:Hide()
        opened, wasOpen = OpenChatTo("BN_WHISPER", bnToken)
    elseif entry then
        panel:Hide()
        opened, wasOpen = OpenChatTo("WHISPER", entry.target or entry.name)
    elseif target then
        panel:Hide()
        opened, wasOpen = OpenChatTo(target.chatType, target.target, target.slash)
    else
        return
    end

    if opened == "set" then
        local name = (bnToken and ("a Battle.net whisper to " .. bnToken))
            or (entry and ("a whisper to " .. Escape(entry.name)))
            or (type(target.label) == "string" and target.label or "that")
        lent = TypeKeyArm(name)
        if lent then
            mod:Print("Chat is set to " .. name .. ". Press A to type.")
        else
            mod:Print("Chat is set to " .. name .. ". Open chat to type your message.")
        end
    elseif not opened then
        mod:Print("The chat box could not be opened.")
    end
    if RowOn("c28Trace") and PE.debugOn then
        -- 0.24.0: the chip's label only (never who a whisper is for). 0.31.0 (§4): with Chat trace
        -- On only, and with the typing line's window and the window the chat's tab row shows.
        local label = entry and "a whisper" or (type(target.label) == "string" and PE.Plain(target.label) or "that")
        PE:Debug("chat", "picked " .. label .. ", box already open " .. (wasOpen and "yes" or "no")
            .. ", A lent " .. (lent and "yes" or "no") .. ", " .. C28.Windows())
    end
end

local function ClearMarks()
    local list = List()
    if list then
        for i = 1, #list do
            if type(list[i]) == "table" then list[i].unanswered = false end
        end
    end
    if PE.debugOn then PE:Debug("chat", "marks cleared") end
    UpdateBadge()
    Refresh()
end

-- Only one of our two windows at a time: when the settings window shows
-- (holding the round button opens it), this one closes. The settings window
-- is our own frame and only exists after its first opening, so this is tried
-- again until it can be hooked.
local function HookSettings()
    if settingsHooked then return end
    local settings = _G["PocketEssentialsSettingsPanel"]
    if type(settings) ~= "table" or type(settings.HookScript) ~= "function" then return end
    settingsHooked = true
    settings:HookScript("OnShow", mod:Wrap(function()
        if built and panel:IsShown() then panel:Hide() end
    end))
end

---------------------------------------------------------------------------
-- The row "Mount square, live"
-- Events, from the pinned source (Blizzard_APIDocumentationGenerated):
--   PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED: UnitDocumentation.lua:3887, :3893
--   PLAYER_MOUNT_DISPLAY_CHANGED: UnitDocumentation.lua:3861
--   MOUNT_JOURNAL_USABILITY_CHANGED: MountJournalDocumentation.lua:650; the
--   game's own Mount list redraws on it (Blizzard_Collections/Classic/
--   Blizzard_MountCollection.lua:22 and :222). It also covers going indoors
--   and outdoors, which is when a mount stops or starts being usable.
-- PLAYER_REGEN_DISABLED is listened to while a piece that opens chat is on (the
-- "press A to type" prompt) or while the live square is (FightSync below); its
-- handler calls LiveRedraw too, which does nothing unless Live.registered. It
-- arrives before the game's combat lock is on, so that call says "in a fight" itself.
---------------------------------------------------------------------------

local LIVE_EVENTS = { "PLAYER_REGEN_ENABLED", "PLAYER_MOUNT_DISPLAY_CHANGED", "MOUNT_JOURNAL_USABILITY_CHANGED" }

-- The word for the log: what the square says now.
local function LiveWord(state)
    if state.bright then return "mounted" end
    if state.action == "combat" then return "in a fight" end
    if state.greyed then return "cannot mount here" end
    return "ready"
end

local function LiveRedraw(fight)
    if not Live.registered then return end
    Live.fight, Live.last = fight, nil
    Refresh()
    Live.fight = nil
    local state = Live.last
    if state and PE.debugOn then
        PE:Debug("chat", "quick slots: mount square redrawn: " .. LiveWord(state))
    end
end

local function LiveWanted()
    return running and built and panel:IsShown() and QuickOn()
end

-- A fight starts: the A button is given back and the live square says "in a fight".
local function OnFightStart()
    TypeKeyDisarm("fight started")
    LiveRedraw(true)
end

-- 0.29.0: PLAYER_REGEN_DISABLED only while a piece that opens chat is on, or the live square is.
local function FightSync()
    if running and (OpensChat() or Live.registered) then
        mod:RegisterEvent("PLAYER_REGEN_DISABLED", OnFightStart)
    else
        mod:UnregisterEvent("PLAYER_REGEN_DISABLED")
    end
end

-- Registers or drops the events to match: called when the window opens or
-- closes, and when the pieces change.
local function LiveSync()
    local want = LiveWanted() and true or false
    if want == Live.registered then return end
    Live.registered = want
    if want then
        Live.handler = Live.handler or mod:Wrap(function() LiveRedraw(nil) end)
        for _, event in ipairs(LIVE_EVENTS) do mod:RegisterEvent(event, Live.handler) end
    else
        for _, event in ipairs(LIVE_EVENTS) do mod:UnregisterEvent(event) end
    end
    FightSync()
end

local function Build()
    UI = PE.UI
    onTargetClick = mod:Wrap(TargetClicked)
    ScaledMetrics()
    UpdateFonts()

    -- The size is set each time the window is drawn (DoRefresh).
    panel = UI:CreatePanel(PANEL_NAME, PANEL_TITLE, UI:Px(600), UI:Px(400))
    area = UI:CreateScrollArea(panel.content)
    UseFont(panel.peTitle, "title")
    UseFont(panel.closeButton.peText, "font")

    talkText = UI:CreateText(area.child, "small")
    whispersText = UI:CreateText(area.child, "small")
    emptyText = UI:CreateText(area.child, "small")
    for _, text in ipairs({ talkText, whispersText, emptyText }) do
        UseFont(text, "small")
        text:SetWordWrap(false)
    end

    clearButton = UI:CreateButton(area.child, "Clear marks")
    UseFont(clearButton.peText, "font")
    clearButton:SetScript("OnClick", mod:Wrap(ClearMarks))

    settingsButton = UI:CreateButton(panel, "Settings")
    UseFont(settingsButton.peText, "font")
    settingsButton:SetScript("OnClick", mod:Wrap(function()
        panel:Hide()
        PE:OpenSettings()
        HookSettings()
    end))

    panel:HookScript("OnShow", mod:Wrap(LiveSync))
    panel:HookScript("OnHide", mod:Wrap(LiveSync))

    UI:AttachNav(panel, function() return navList end)
    panel.peNavArea = area   -- lets the d-pad page the list when touch is off (UI.lua NavMove)
    panel.navOnFocus = function(btn)
        if btn.peScrollTop then area:ScrollIntoView(btn) end
    end

    -- A new button size or screen: drawn again if open, else when it next opens.
    UI:OnMetricsChanged(mod:Wrap(function()
        if built then Refresh() end
    end))
end

local function OpenPanel()
    if not built and not buildFailed then
        if PE.UI and mod:Safe(Build) then
            built = true
        else
            buildFailed = true
            if panel then pcall(panel.Hide, panel) end
        end
    end
    if not built then
        -- Never leave the round button dead.
        if PE.debugOn then PE:Debug("chat", "picker could not be built: opening the settings instead") end
        PE:OpenSettings()
        return
    end
    PE:CloseSettings()
    -- Only one Pocket Essentials window at a time: the setup guide goes too.
    if PE.Setup and PE.Setup.Close then PE.Setup:Close() end
    HookSettings()
    area.offset = 0
    DR.armed = nil -- 0.33.4: a first tap on Reset dungeons counts only until the window closes
    Chat.openNote = true -- the redraw below writes "picker opened" with what it drew
    if not panel:IsShown() then panel:Show() end
    panel:Raise()
    Refresh()
    if Chat.openNote then
        -- The redraw did not get that far.
        Chat.openNote = nil
        if PE.debugOn then PE:Debug("chat", "picker opened") end
    end
end

-- What a tap on the round button does while a piece is on.
local function TogglePanel()
    if built and panel:IsShown() then
        if PE.debugOn then PE:Debug("chat", "picker closed by the round button") end
        panel:Hide()
    else
        OpenPanel()
    end
end

---------------------------------------------------------------------------
-- Chat text size.
-- The game's own function FCF_SetChatWindowFontSize(nil, chatFrame, size)
-- (Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.lua) sets the font of
-- one chat window and tells the game to remember the size. By Blizzard's
-- source it makes no protected call and never touches the chat box. The
-- game's chat tab menu (Font Size) does one window; here it is called for
-- every chat window so all tabs match, and only out of a fight.
-- The settings row is a number control: -, the size the game is using, +.
-- The steps are the game's own list, read when the row is drawn or tapped,
-- then two larger sizes. Nothing is saved here: the game keeps the size, and
-- nothing is changed until one of the two buttons is tapped. The row is on the
-- Chat card (module chatLook), which has no switch.
---------------------------------------------------------------------------

-- Our copy of the game's list (CHAT_FONT_HEIGHTS, FloatingChatFrame.lua:33),
-- used when the game's list is missing, and two larger sizes of our own.
local FALLBACK_SIZES = { 12, 14, 16, 18, 20, 24, 27 }
local EXTRA_SIZES = { 30, 34 }

-- The game's sizes as a new sorted list of whole numbers, and whether they
-- came from the game. The game's table is only read, never kept or written.
local function GameSizes()
    local out = {}
    local source = CHAT_FONT_HEIGHTS
    if type(source) == "table" then
        local seen = {}
        for i = 1, #source do
            local n = source[i]
            if type(n) == "number" and n > 0 then
                n = floor(n + 0.5)
                if n > 0 and not seen[n] then
                    seen[n] = true
                    out[#out + 1] = n
                end
            end
        end
        table.sort(out)
    end
    if #out > 0 then return out, true end
    for i = 1, #FALLBACK_SIZES do out[i] = FALLBACK_SIZES[i] end
    return out, false
end

-- Every step of the stepper: the game's sizes, then ours that are larger.
local function StepSizes()
    local list, fromGame = GameSizes()
    local last = list[#list]
    for i = 1, #EXTRA_SIZES do
        if EXTRA_SIZES[i] > last then list[#list + 1] = EXTRA_SIZES[i] end
    end
    return list, fromGame
end

local FALLBACK_WINDOWS = 10 -- Constants.ChatFrameConstants.MaxChatWindows

local function WindowCount()
    local n = tonumber(NUM_CHAT_WINDOWS)
    if n and n >= 1 then return floor(n) end
    return FALLBACK_WINDOWS
end

-- The main chat window, or nil when this version of the game has none.
local function MainChatWindow()
    local frame = DEFAULT_CHAT_FRAME
    if type(frame) == "table" and type(frame.GetFont) == "function" then return frame end
    return nil
end

local function TextSizeAvailable()
    return type(FCF_SetChatWindowFontSize) == "function" and MainChatWindow() ~= nil
end

-- The main window's font height as a whole number, or nil.
local function CurrentTextSize()
    local frame = MainChatWindow()
    if not frame then return nil end
    local ok, _, size = pcall(frame.GetFont, frame)
    if ok and type(size) == "number" and size > 0 then return floor(size + 0.5) end
    return nil
end

-- The next size of a list in a direction (1 bigger, -1 smaller), or nil at the end.
local function NextTextSize(sizes, current, direction)
    if direction > 0 then
        for i = 1, #sizes do
            if sizes[i] > current then return sizes[i] end
        end
    else
        for i = #sizes, 1, -1 do
            if sizes[i] < current then return sizes[i] end
        end
    end
    return nil
end

-- Sizes picked during a fight, waiting for it to end: the size the last tap
-- will set. Taps in a fight step from here, so two taps are two steps.
local pendingSize

-- Sets one size on every chat window. Runs out of a fight only.
local function ApplyTextSize(size)
    local waited = pendingSize ~= nil
    pendingSize = nil
    if waited then PE:RefreshSettings() end -- the "(after the fight)" note goes away
    if not TextSizeAvailable() then
        if PE.debugOn then PE:Debug("chat", "text size: not available") end
        return
    end
    local current = CurrentTextSize() or size
    local done = 0
    for i = 1, WindowCount() do
        local frame = _G["ChatFrame" .. i]
        if type(frame) == "table" then
            local ok = pcall(FCF_SetChatWindowFontSize, nil, frame, size)
            if ok then done = done + 1 end
        end
    end
    if PE.debugOn then
        PE:Debug("chat", "text size " .. current .. " -> " .. size .. " (" .. done .. " windows)")
    end
end

-- The one way in: sets a size now, or holds it until the fight ends.
local function SetTextSize(size)
    if not TextSizeAvailable() then
        if PE.debugOn then PE:Debug("chat", "text size: not available") end
        return
    end
    if PE:InCombat() then
        pendingSize = size
        if PE.debugOn then PE:Debug("chat", "text size change held for after the fight") end
    end
    PE:RunOutOfCombat("chat:fontsize", function() ApplyTextSize(size) end)
end

local function ChangeTextSize(direction)
    local current = TextSizeAvailable() and CurrentTextSize()
    if not current then
        if PE.debugOn then PE:Debug("chat", "text size: not available") end
        return
    end
    local sizes, fromGame = StepSizes()
    if not fromGame and PE.debugOn then
        PE:Debug("chat", "text size: the game's size list is missing, using our own")
    end
    local base = pendingSize or current
    local size = NextTextSize(sizes, base, direction)
    if not size then
        if PE.debugOn then
            PE:Debug("chat", "text size " .. base .. ": already the " .. (direction > 0 and "biggest" or "smallest"))
        end
        return
    end
    SetTextSize(size)
end

-- The text after the row's label: nothing while the stepper shows the size,
-- the waiting size during a fight, or why there is no stepper.
local function TextSizeValue()
    local size = TextSizeAvailable() and CurrentTextSize()
    if size then
        if pendingSize and pendingSize ~= size then return pendingSize .. " (after the fight)" end
        return nil
    end
    return "Not available on this version of the game"
end

-- The number control (Settings.lua, stepper row): the size the game is
-- using right now between - and +. A side with no further step (counting a
-- step that waits for the end of a fight) is a dimmed end; a press on it
-- changes nothing. nil when there is no size to show.
local function TextSizeStepper()
    local size = TextSizeAvailable() and CurrentTextSize()
    if not size then return nil end
    local sizes = StepSizes()
    local base = pendingSize or size
    return {
        text = tostring(size),
        unit = "text size",
        -- A dimmed end still calls ChangeTextSize, which only writes the
        -- debug line saying there is no further step.
        down = function() ChangeTextSize(-1) end,
        up = function() ChangeTextSize(1) end,
        downDim = not NextTextSize(sizes, base, -1),
        upDim = not NextTextSize(sizes, base, 1),
    }
end

---------------------------------------------------------------------------
-- The Quick Menu's pieces at work (0.29.0, spec §4).
---------------------------------------------------------------------------

-- With the Quick Menu running: each piece's events, the badge, the fight rails and the stuck
-- check, to match the pieces that are on. on: true from OnEnable (where IsEnabled is still false).
local function SyncPieces(on)
    if not running then return end
    if Chat.PieceOn("whispers") then
        CleanList()
        mod:RegisterEvent("CHAT_MSG_WHISPER", OnWhisper)
        mod:RegisterEvent("CHAT_MSG_WHISPER_INFORM", OnWhisper)
        mod:RegisterEvent("CHAT_MSG_BN_WHISPER", OnWhisper)
        mod:RegisterEvent("CHAT_MSG_BN_WHISPER_INFORM", OnWhisper)
    else
        mod:UnregisterEvent("CHAT_MSG_WHISPER")
        mod:UnregisterEvent("CHAT_MSG_WHISPER_INFORM")
        mod:UnregisterEvent("CHAT_MSG_BN_WHISPER")
        mod:UnregisterEvent("CHAT_MSG_BN_WHISPER_INFORM")
    end
    UpdateBadge()
    FightSync()
    C28.Sync(on)
    if not OpensChat() then
        -- Our own frame: fine in a fight. The A button is given back out of a fight only.
        PromptHide("no chat piece on")
        if typeKeyArmed then
            PE:RunOutOfCombat("chat:typekey", function() TypeKeyDisarm("no chat piece on") end)
        end
    end
    LiveSync()
end

-- After a piece's switch was saved: the core's saved switch follows the pieces (the module is
-- on exactly while one is), then the parts and an open window follow. Waits for a fight to end;
-- the saved value is kept at once. The core is called only when the saved switch changes: while
-- stepped aside or after a failed start it would refuse the start anyway.
local function PiecesChanged()
    PE:RunOutOfCombat("chat:pieces", function()
        local want = Chat.AnyPieceOn()
        if want ~= PE:IsModuleSavedOn("chat") then
            PE:SetModuleEnabled("chat", want) -- OnEnable / OnDisable do the rest
        else
            SyncPieces() -- does nothing unless the Quick Menu runs
        end
        Refresh()
        PE:RefreshSettings()
    end)
end

-- The one way a piece is switched: the settings rows and the setup guide.
function Chat.SetPiece(name, on)
    local key = PIECE_KEYS[name]
    if not (key and mod and type(mod.opts) == "table") then return end
    mod.opts[key] = on and 1 or 0
    if PE.debugOn then PE:Debug("chat", "quick menu: " .. name .. " " .. (on and "on" or "off")) end
    PiecesChanged()
end

local OFF_ON = { { value = 0, label = "Off" }, { value = 1, label = "On" } }

-- A piece's row: Off / On.
local function PieceRow(name, label, help, extra)
    local row = {
        label = label, help = help, choices = OFF_ON, always = true, guide = false,
        get = function() return Chat.PieceOn(name) and 1 or 0 end,
        set = function(_, value) Chat.SetPiece(name, value == 1) end,
    }
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end

-- 0.29.0 carry-over, once (opts.qmCarried): the Chat picker's switch (PE.db.enabled.chat)
-- becomes Talk in and Whispers; Quick messages and Mount square keep their saved state, so the
-- window looks as it did. With the Chat picker off nothing of its window could be seen: every
-- piece starts Off, a saved On for Quick messages or Mount square is cleared (else the PE button
-- would start opening a window where it opened the settings), and a leftover chat background
-- (live only with the picker on) is set Off. A new player (nothing saved) gets every piece Off
-- the same way. Run at load by both modules' OnLoad, whichever comes first, before any feature
-- starts.
local function CarryOver()
    local opts, db = mod and mod.opts, PE.db
    if type(opts) ~= "table" or type(db) ~= "table" or type(db.enabled) ~= "table" then return end
    if opts.qmCarried == 1 then return end
    opts.qmCarried = 1
    opts.c28Stuck = nil -- its row is gone: the check runs with every piece that opens chat
    local picker = db.enabled.chat == true
    if picker then
        opts.qmTalk, opts.qmWhispers = 1, 1
    else
        opts.c28Quick, opts.quickSlots, opts.chatDark = nil, nil, nil
    end
    if PE.debugOn then PE:Debug("chat", "quick menu: carried over, the Chat picker was " .. (picker and "on" or "off")) end
end

-- The login line: which pieces are on.
local function PiecesLine()
    local out = {}
    -- The order the spec gives for this line (section 4), not the window's.
    for i, name in ipairs({ "talk", "whispers", "quick", "mount", "reset" }) do out[i] = name .. "=" .. (Chat.PieceOn(name) and 1 or 0) end
    -- 0.31.0 (§4): the two rows on the same line (they had a line of their own at every login).
    return "quick menu: pieces " .. table.concat(out, " ") .. ", trace " .. (RowOn("c28Trace") and "on" or "off")
        .. ", late text note " .. (RowOn(C28.late.KEY) and "on" or "off")
end

---------------------------------------------------------------------------
-- The Mount row. "Mount" steps through the mounts this character owns
-- (QuickSlots.lua keeps the choice in the character's own saved file).
---------------------------------------------------------------------------

-- The text after "Mount": nothing, the control shows the choice.
local function MountValue()
    local QS = PE.QuickSlots
    if QS == nil then return "Not available" end
    return nil
end

-- The number control with the chosen mount between - and +, and under it
-- which mount "First favourite" stands for, or the mount's place in the
-- list. With no mount owned it reads "No mount yet" and both ends are dim:
-- there is nothing to step through.
local function MountStepper()
    local QS = PE.QuickSlots
    if not QS then return nil end
    -- With Mount square Off the journal is not read: the row only says how to start.
    if not Chat.PieceOn("mount") then return { text = "Turn Mount square on", downDim = true, upDim = true } end
    local label, note = QS:MountLabel()
    if note == nil then return { text = label, downDim = true, upDim = true } end
    return {
        text = Escape(label),
        unit = Escape(note),
        down = function() QS:StepMount(-1) Refresh() end,
        up = function() QS:StepMount(1) Refresh() end,
    }
end

-- 0.28.0, row "Chat background" (chatDark, spec §10, owner decision 5): how dark the chat
-- windows' own background is. A change writes only the game's saved value
-- (SetChatWindowAlpha, as FCF_SetWindowAlpha does, FloatingChatFrame.lua:1053-1063) for every
-- window that is shown, and asks for one reload: the game reads that value at login and keeps it
-- through its own fades (FCF_FadeInChatFrame / FCF_FadeOutChatFrame use frame.oldAlpha, set from
-- the saved value). No texture alpha is set here: the next fade would undo it. FCF_SetWindowAlpha
-- is not called and nothing is written on a game frame (frame.oldAlpha: the 0.16.2 lesson).
-- While the row is On, the Screen layout leaves the chat's box shown (PE.Chat.BoxShown,
-- ControllerLayout.lua PlaceChat), so the game's box shows at this darkness.
-- 0.29.0 (spec §1): the row is Off / Light / Medium / Dark = 0, 25, 40, 60 percent. The first
-- switch-on is Light whatever the game had. opts.chatDark: nil or 0 is Off, else the percent
-- (account-wide). PE.charDB.chatDarkWrote: the last percent written for this character. A login
-- writes only when the row changed since that write, so a change made with the game's own colour
-- picker is left alone and shown as "Custom (NN%)". PE.charDB.chatDarkWas: the value each of this
-- character's windows had before the first switch-on, written back when it goes Off (the game
-- keeps chat windows per character). Out of a fight only. Nothing ticks.
-- 0.29.0 (spec §1, §4): the row is on the Chat card (module chatLook) and works whatever the
-- Quick Menu's pieces are; its saved value stays in the Quick Menu's options (opts.chatDark in
-- PE.db.options.chat), and its login path is the Chat card's OnLoad.
local Dark = { STEPS = { light = 25, medium = 40, dark = 60 }, RELOAD = "Reload to show the new chat background." }

local function Percent(alpha)
    return floor(alpha * 100 + 0.5)
end

-- The windows that are shown (or docked), as { id, alpha } in order. Read only.
function Dark.Windows()
    local list = {}
    if type(GetChatWindowInfo) ~= "function" then return list end
    local count = type(NUM_CHAT_WINDOWS) == "number" and NUM_CHAT_WINDOWS or 10
    for id = 1, count do
        local ok, _, _, _, _, _, alpha, shown, _, docked = pcall(GetChatWindowInfo, id)
        if ok and type(alpha) == "number" and (shown or docked) then list[#list + 1] = { id = id, alpha = alpha } end
    end
    return list
end

-- The game's saved value only (it shows after the reload).
function Dark.Put(id, alpha)
    if type(SetChatWindowAlpha) == "function" then pcall(SetChatWindowAlpha, id, alpha) end
end

-- This character's "value before" table (PE.charDB.chatDarkWas), made when make is set.
-- A table from a 0.28.0 test build in the account-wide options moves here once.
function Dark.Was(make)
    local charDB = PE.charDB
    if type(charDB) ~= "table" then return nil end
    local opts = mod and mod.opts
    if type(opts) == "table" and type(opts.chatDarkWas) == "table" then
        if type(charDB.chatDarkWas) ~= "table" then charDB.chatDarkWas = opts.chatDarkWas end
        opts.chatDarkWas = nil
    end
    if make and type(charDB.chatDarkWas) ~= "table" then charDB.chatDarkWas = {} end
    local was = charDB.chatDarkWas
    return type(was) == "table" and was or nil
end

-- Whether the row is On: a percent saved. Read by the Screen layout.
function Dark.On()
    return Dark.Value() > 0
end

-- The Screen layout looks at the chat's box again (it hides it only while the row is Off).
function Dark.TellLayout()
    local relay = PE.LayoutChatBox
    if type(relay) == "function" then PE:Safe("chat", relay) end
end

-- The saved values as the game loaded them this session (read once, before our first write):
-- a change that ends back on them needs no reload.
function Dark.Loaded()
    if Dark.loaded then return Dark.loaded end
    local loaded = {}
    for _, w in ipairs(Dark.Windows()) do loaded[w.id] = w.alpha end
    Dark.loaded = loaded
    return loaded
end

-- After a write: one reload asked, or withdrawn when every window is back to what the game loaded.
function Dark.AskReload()
    local loaded = Dark.Loaded()
    for _, w in ipairs(Dark.Windows()) do
        local at = loaded[w.id]
        if type(at) ~= "number" or abs(at - w.alpha) > 0.001 then
            look:RequestReload(Dark.RELOAD)
            return
        end
    end
    look:CancelReload()
end

-- Puts the saved values to the percent, or back to what they were when it is Off. A login
-- writes only when the row changed since the last write (chatDarkWrote); a pick (force) always
-- writes. Waits for a fight to end. Returns nothing; asks for a reload when it wrote something.
function Dark.Sync(off, force)
    if not (mod and type(mod.opts) == "table") then return end
    local percent = Dark.Value()
    local on = not off and percent > 0
    -- Nothing to write and nothing to put back: no line, no wait (final review finding 18).
    if not on and Dark.Was(false) == nil then return end
    if on and not force and PE.charDB and PE.charDB.chatDarkWrote == percent then return end
    if PE:InCombat() then
        if PE.debugOn then PE:Debug("chat", "background waits for the fight") end
        PE:RunOutOfCombat("chat:dark", function() Dark.Sync(off, force) end)
        return
    end
    Dark.Loaded()
    local wrote = 0
    if on then
        local was = Dark.Was(true)
        if not was then return end
        local windows, from = Dark.Windows(), nil
        for _, w in ipairs(windows) do
            if was[w.id] == nil then was[w.id] = w.alpha end
            from = from or Percent(w.alpha)
            if abs(w.alpha - percent / 100) > 0.001 then Dark.Put(w.id, percent / 100) wrote = wrote + 1 end
        end
        PE.charDB.chatDarkWrote = percent
        if PE.debugOn and wrote > 0 then
            PE:Debug("chat", "background " .. tostring(from) .. "% -> " .. percent .. "% (" .. #windows
                .. " windows), shows after a reload")
        end
    else
        local was = Dark.Was(false)
        local n = 0
        for id, alpha in pairs(was) do
            if type(id) == "number" and type(alpha) == "number" then Dark.Put(id, alpha) n = n + 1 end
        end
        wrote = n
        PE.charDB.chatDarkWas = nil
        PE.charDB.chatDarkWrote = nil
        if PE.debugOn then PE:Debug("chat", "background back to what it was (" .. n .. " windows), shows after a reload") end
    end
    if wrote > 0 then Dark.AskReload() end
end

-- The row's saved value: 0 (Off) or 25, 40, 60.
function Dark.Value()
    local v = type(mod.opts) == "table" and mod.opts.chatDark or nil
    if type(v) == "number" and v > 0 and v <= 100 then return v end
    return 0
end

-- The old 0.28.0 value (0 to 100) as a strength: 1-32 Light, 33-50 Medium, 51-60 Dark. Above 60
-- is Light: that value came from the old first press (the game's value plus 10: a player's
-- 76% became 85%) and cannot be told from a chosen one.
function Dark.Carry(old)
    if type(old) ~= "number" or old <= 0 then return 0 end
    if old <= 32 then return Dark.STEPS.light end
    if old <= 50 then return Dark.STEPS.medium end
    if old <= 60 then return Dark.STEPS.dark end
    return Dark.STEPS.light
end
PE.Chat.DarkCarry = Dark.Carry

-- Once (opts.chatCarried), after the Quick Menu's carry-over: the saved value becomes a strength.
-- The login then writes it once (this character has no chatDarkWrote yet).
function Dark.CarryOnce()
    local opts = mod and mod.opts
    if type(opts) ~= "table" or opts.chatCarried == 1 then return end
    opts.chatCarried = 1
    if type(opts.chatDark) == "number" then
        local new = Dark.Carry(opts.chatDark)
        if PE.debugOn then PE:Debug("chat", "background: carried " .. opts.chatDark .. " to " .. new) end
        opts.chatDark = new
    end
end

function Dark.Set(percent)
    if percent ~= 0 and percent ~= Dark.STEPS.light and percent ~= Dark.STEPS.medium and percent ~= Dark.STEPS.dark then
        return
    end
    local wasOn = Dark.On()
    mod.opts.chatDark = percent
    Dark.Sync(false, true)
    if Dark.On() ~= wasOn then Dark.TellLayout() end
end

-- Read only, for the Screen layout (ControllerLayout.lua PlaceChat): while the row is On the
-- chat's own box stays shown.
function PE.Chat.BoxShown()
    return Dark.On()
end

-- The game's value when the player changed it with the colour picker since our last write: the
-- row is On, we wrote before, and a shown window now has another value. Else nil.
function Dark.Custom()
    local wrote = PE.charDB and PE.charDB.chatDarkWrote
    if not (Dark.On() and type(wrote) == "number") then return nil end
    for _, w in ipairs(Dark.Windows()) do
        if abs(w.alpha - wrote / 100) > 0.001 then return Percent(w.alpha) end
    end
    return nil
end

local function DarkChoices()
    local list = {
        { value = 0, label = "Off" },
        { value = Dark.STEPS.light, label = "Light" },
        { value = Dark.STEPS.medium, label = "Medium" },
        { value = Dark.STEPS.dark, label = "Dark" },
    }
    local custom = Dark.Custom()
    if custom then list[#list + 1] = { value = "custom", label = "Custom (" .. custom .. "%)" } end
    return list
end

local function DarkGet()
    if Dark.Custom() then return "custom" end
    return Dark.Value()
end

---------------------------------------------------------------------------
-- 0.30.0 (spec §6): "Keep chat over a reload", a row of the Chat card (module chatLook).
-- At PLAYER_LOGOUT (it also fires on a reload) the last Keep.LINES lines of each shown or docked
-- chat window, except the combat log (ChatFrame2), go into PE.charDB.chatKeep[window number] =
-- { tab = <tab name>, lines = { { text, r, g, b }, ... } }. The lines are read with
-- GetNumMessages and GetMessageInfo (Blizzard_SharedXML/ScrollingMessageFrame.lua); a line that
-- is secret, is not text or carries a |K Battle.net name code is left out. At the next login each
-- window whose tab name still matches gets its lines back with BackFillMessage, which adds them
-- BEHIND the lines already there (CircularBuffer PushBack), so the order is: the marker line
-- first, then the saved lines newest to oldest. A full window takes none (PushBack returns nothing
-- and does not overwrite), so each window gets at most what fits below its own maximum
-- (GetMaxLines, 128 in the game) less Keep.ROOM lines left for new ones; SetMaxLines is not
-- called. The saved copy is cleared as the restore starts, and when the row is Off. The lines are
-- private: nothing here writes them to the debug log, and scripts/read-log.lua never reads that table.
-- Nothing is registered or timed while the row is Off.
---------------------------------------------------------------------------
local Keep = {}
Keep.LINES = 100 -- saved per window (the game keeps 128; room is left for new lines)
Keep.BATCH = 25  -- lines restored per timer tick
Keep.ROOM = 20   -- lines of each window kept free for new ones
Keep.START = 1   -- seconds after login before the restore starts
Keep.TICK = 0.1  -- seconds between batches
Keep.MARKER = "-- earlier --"
Keep.GREY = 0.6
Keep.KEY = "chatKeep:restore"


function Keep.Say(text)
    if PE.debugOn then PE:Debug("chat", "chatKeep: " .. text) end
end

function Keep.On()
    return look ~= nil and type(look.opts) == "table" and look.opts.chatKeep == 1
end

-- The windows to save or restore: shown or docked, not the combat log, tab name and frame
-- readable. As { id, frame, tab } in order.
function Keep.Windows()
    local list = {}
    if type(GetChatWindowInfo) ~= "function" then return list end
    local count = type(NUM_CHAT_WINDOWS) == "number" and NUM_CHAT_WINDOWS or FALLBACK_WINDOWS
    for id = 1, count do
        if id ~= 2 then
            local ok, name, _, _, _, _, _, shown, _, docked = pcall(GetChatWindowInfo, id)
            local frame = _G["ChatFrame" .. id]
            if ok and (shown or docked) and type(name) == "string" and not IsSecret(name)
                and type(frame) == "table" and type(frame.GetNumMessages) == "function"
                and type(frame.GetMessageInfo) == "function" then
                list[#list + 1] = { id = id, frame = frame, tab = name }
            end
        end
    end
    return list
end

function Keep.Plain(v)
    return type(v) == "number" and not IsSecret(v) and v == v
end

-- The last Keep.LINES lines of one window as { { text, r, g, b }, ... }. May raise.
function Keep.Read(frame)
    local n = frame:GetNumMessages()
    if not Keep.Plain(n) then return {} end
    local out = {}
    for i = max(1, n - Keep.LINES + 1), n do
        local text, r, g, b = frame:GetMessageInfo(i)
        if type(text) == "string" and not IsSecret(text) and not text:find("|K", 1, true)
            and text ~= Keep.MARKER and Keep.Plain(r) and Keep.Plain(g) and Keep.Plain(b) then
            out[#out + 1] = { text, r, g, b }
        end
    end
    return out
end

-- PLAYER_LOGOUT: the copy of every window. Cannot raise: a window that errors is skipped.
function Keep.Save()
    if not Keep.On() then return end
    local charDB = PE.charDB
    if type(charDB) ~= "table" then return end
    -- This session's restore has not run yet: the copy still holds the lines of the last one.
    if Keep.waiting then
        Keep.Say("kept the saved copy: this session's restore has not run")
        return
    end
    local out, windows, skipped = {}, 0, 0
    for _, w in ipairs(Keep.Windows()) do
        local ok, lines = pcall(Keep.Read, w.frame)
        if ok and type(lines) == "table" and #lines > 0 then
            out[w.id] = { tab = w.tab, lines = lines }
            windows = windows + 1
        elseif not ok then
            skipped = skipped + 1
        end
    end
    charDB.chatKeep = next(out) ~= nil and out or nil
    Keep.Say("saved " .. windows .. " windows, " .. skipped .. " skipped")
end

-- The logout listener is ours alone (the Chat card is never switched on, so a module event
-- would not arrive), and is registered only while the row is On.
function Keep.Watch(want)
    want = want and true or false
    if want == (Keep.watching or false) then return end
    if want and not Keep.frame then
        Keep.frame = CreateFrame("Frame")
        Keep.frame:SetScript("OnEvent", look:Wrap(Keep.Save))
    end
    if not Keep.frame then return end
    if want then
        Keep.watching = pcall(Keep.frame.RegisterEvent, Keep.frame, "PLAYER_LOGOUT") and true or false
    else
        pcall(Keep.frame.UnregisterEvent, Keep.frame, "PLAYER_LOGOUT")
        Keep.watching = false
    end
end

function Keep.Forget()
    if type(PE.charDB) == "table" then PE.charDB.chatKeep = nil end
end

-- The restore stops at once (a pending tick sees another run, or the row Off).
function Keep.Halt(why)
    if Keep.run ~= nil and why then Keep.Say("restore stopped: " .. why) end
    Keep.run = nil
end

function Keep.Add(job, text, r, g, b)
    local ok, err = pcall(job.frame.BackFillMessage, job.frame, text, r, g, b)
    if not ok then
        Keep.Forget()
        Keep.Halt("a call failed (" .. tostring(err):sub(1, 60) .. ")")
    end
    return ok
end

-- One batch of up to Keep.BATCH lines, then the next tick.
function Keep.Tick(run)
    if Keep.run ~= run or not Keep.On() then return end
    -- A fight began after the restore did: hold this run until it ends.
    if PE:InCombat() then
        PE:RunOutOfCombat(Keep.KEY, function() Keep.Tick(run) end)
        return
    end
    local spend = Keep.BATCH
    local jobs = run.jobs
    while spend > 0 and run.at <= #jobs do
        local job = jobs[run.at]
        if job.marker then
            if not Keep.Add(job, Keep.MARKER, Keep.GREY, Keep.GREY, Keep.GREY) then return end
            job.marker = false
            spend = spend - 1
        elseif job.next >= job.stop then
            local e = job.lines[job.next]
            job.next = job.next - 1
            if type(e) == "table" and type(e[1]) == "string" and Keep.Plain(e[2]) and Keep.Plain(e[3]) and Keep.Plain(e[4]) then
                if not Keep.Add(job, e[1], e[2], e[3], e[4]) then return end
                run.lines = run.lines + 1
                spend = spend - 1
            end
        else
            run.at = run.at + 1
            run.windows = run.windows + 1
        end
    end
    if run.at <= #jobs then
        look:After(Keep.TICK, function() Keep.Tick(run) end)
        return
    end
    Keep.run = nil
    Keep.Say("restored " .. run.lines .. " lines in " .. run.windows .. " windows, skipped " .. run.skipped)
end

-- Out of a fight: the copy is read into a plan, cleared, and the first batch is timed.
function Keep.Begin()
    Keep.waiting = false
    if not Keep.On() then
        Keep.Forget()
        return
    end
    local charDB = PE.charDB
    local copy = type(charDB) == "table" and charDB.chatKeep or nil
    if type(copy) ~= "table" then return end
    Keep.Forget()
    local jobs, seen, skipped = {}, {}, 0
    for _, w in ipairs(Keep.Windows()) do
        local e = copy[w.id]
        seen[w.id] = true
        if type(e) == "table" and type(e.tab) == "string" and e.tab == w.tab and type(e.lines) == "table" then
            local good = {}
            for _, line in ipairs(e.lines) do
                if type(line) == "table" and type(line[1]) == "string" and Keep.Plain(line[2])
                    and Keep.Plain(line[3]) and Keep.Plain(line[4]) then
                    good[#good + 1] = line
                end
            end
            e = { tab = e.tab, lines = good }
        end
        if type(e) == "table" and e.tab == w.tab and type(e.lines) == "table" and #e.lines > 0 then
            if type(w.frame.BackFillMessage) ~= "function" then
                Keep.Say("this game has no BackFillMessage, nothing restored")
                return
            end
            local ok, maxLines = pcall(function() return w.frame:GetMaxLines() end)
            if not (ok and Keep.Plain(maxLines) and maxLines > 0) then maxLines = 128 end
            local ok2, have = pcall(w.frame.GetNumMessages, w.frame)
            if not (ok2 and Keep.Plain(have)) then have = maxLines end
            local take = min(#e.lines, maxLines - Keep.ROOM - have - 1) -- 1: the marker
            if take > 0 then
                jobs[#jobs + 1] = { frame = w.frame, lines = e.lines, next = #e.lines, stop = #e.lines - take + 1, marker = true }
            else
                skipped = skipped + 1
            end
        elseif e ~= nil then
            skipped = skipped + 1
        end
    end
    for id in pairs(copy) do
        if not seen[id] then skipped = skipped + 1 end
    end
    local run = { jobs = jobs, at = 1, lines = 0, windows = 0, skipped = skipped }
    Keep.run = run
    Keep.Tick(run)
end

-- The row's change, and the login path: the listener follows the row, a switch-off clears
-- the copy and ends a restore under way.
function Keep.Sync()
    if Keep.On() then
        Keep.Watch(true)
    else
        Keep.Watch(false)
        Keep.run = nil
        Keep.waiting = false
        Keep.Forget()
    end
end

-- Login: the listener, then the restore (after a short wait, out of a fight only).
function Keep.Login()
    Keep.Sync()
    if Keep.On() and type(PE.charDB) == "table" and type(PE.charDB.chatKeep) == "table" then
        Keep.waiting = true
        look:After(Keep.START, function()
            PE:RunOutOfCombat(Keep.KEY, Keep.Begin)
        end)
    end
end

function Keep.RowOn()
    return Keep.On() and 1 or 0
end

function Keep.RowSet(self, value)
    if type(self.opts) ~= "table" then return end
    self.opts.chatKeep = (value == 1) and 1 or 0
    if PE.debugOn then PE:Debug("chat", "chatKeep: " .. (value == 1 and "on" or "off")) end
    Keep.Sync()
end

-- 0.28.0 (spec §1): the chat test rows, Off / On. Each is saved as opts[key] = 1 for On (nothing
-- saved means Off). 0.29.0 (spec §5): Chat trace is on the Help tab's "Report a problem" card
-- (Chat.HelpRows, drawn by Settings.lua).
local function C28Row(row)
    return {
        c28 = row.key, label = row.label, help = row.help, choices = OFF_ON,
        experimental = row.experimental ~= false, guide = false,
        get = function(self) return (type(self.opts) == "table" and self.opts[row.key] == 1) and 1 or 0 end,
        set = function(self, value)
            self.opts[row.key] = (value == 1) and 1 or 0
            if PE.debugOn then PE:Debug("chat", row.key .. ": " .. (value == 1 and "on" or "off")) end
            C28.Sync()
            Refresh()
        end,
    }
end

-- Drawn on the Help tab with the Quick Menu module (its options hold the values).
Chat.HelpRows = {
    C28Row({ key = "c28Trace", label = "Chat trace", help = "For chat bug reports: notes each chat box step in the Debug log. Needs the Debug log on.", experimental = false }),
}

---------------------------------------------------------------------------
-- The modules
---------------------------------------------------------------------------

mod = PE:RegisterModule({
    key = "chat",
    label = "Quick Menu",
    desc = "A small window that opens when you tap the PE button. Switch on the pieces you want in it.",
    order = 60,
    -- 0.29.0: no master switch: the module is on exactly while a piece is (Settings.lua draws no
    -- switch on its card). The setup guide keeps one: guideSwitch below.
    noSwitch = true,
    defaults = { scale = SCALE_DEFAULT },

    -- The four pieces in window order, then the rows that matter while the window can open. The
    -- pieces show with every piece off; the rest only while the Quick Menu is on.
    options = {
        PieceRow("talk", "Talk in", "Pick where to talk (Say, Party, Guild and so on), then type in the game's chat box."),
        PieceRow("quick", "Quick messages", "Hello, Bye and Handheld, one tap each."),
        PieceRow("whispers", "Whispers", "The last six people you whispered with. Tap one to whisper them."),
        -- 0.30.4: Mount square and its Mount row are proven (confirmed on the device, 2026-12-21).
        PieceRow("mount", "Mount square", "One tap gets you on or off your mount. Pick the mount in the Mount row."),
        { label = "Mount", value = MountValue, stepper = MountStepper, guide = false,
          help = "The mount the square uses." },
        -- 0.30.6 (spec §5): Off, experimental, not in the setup guide (PieceRow sets guide = false).
        PieceRow("reset", "Dungeon reset", "A Reset dungeons button, like the one in your portrait's menu. Tap it twice: the second tap resets. Works outside dungeons, and in a group only for the leader.", { experimental = true }),
        -- 0.30.7 (spec 2026-12-22-0.30.7-cleanup-round.md §3): Off, experimental, not in the setup guide.
        C28Row({ key = "chatLateNote", label = "Late text note",
            help = "If your handheld keyboard hands over part of a message after Send, says so in chat. Off: no note." }),
        { key = "scale", label = "Window size",
          number = { min = SCALE_MIN, max = SCALE_MAX, step = 10, default = SCALE_DEFAULT, suffix = "%", unit = "of normal" } },
    },

    -- The setup guide's switch on this card (Setup.lua): Yes is Talk in, Whispers and Quick
    -- messages; No is every piece off. Mount square and Dungeon reset are in the settings only.
    guideSwitch = function(self, on)
        if type(self.opts) ~= "table" then return end
        for _, name in ipairs(PIECE_ORDER) do
            if on then
                if name ~= "mount" and name ~= "reset" then self.opts[PIECE_KEYS[name]] = 1 end
            else
                self.opts[PIECE_KEYS[name]] = 0
            end
        end
        if PE.debugOn then PE:Debug("chat", "quick menu: setup guide " .. (on and "yes" or "no")) end
        PiecesChanged()
    end,

    -- Before 0.15.0 the whisper list was in the account-wide file
    -- (opts.whispers). It is dropped there, on or off, so names leave that
    -- file; each character starts with an empty list once.
    -- 0.29.0: the carry-over, then the core's saved switch is made to match the pieces (a saved
    -- table from another version, or a reload in a fight, may differ), before any feature starts.
    OnLoad = function(self)
        if type(self.opts) == "table" then self.opts.whispers = nil end
        CarryOver()
        local enabled = PE.db and PE.db.enabled
        local any = Chat.AnyPieceOn()
        if type(enabled) == "table" and (enabled.chat == true) ~= any then enabled.chat = any end
        if PE.debugOn then PE:Debug("chat", PiecesLine()) end
    end,

    OnEnable = function(self)
        running = true
        -- Switched on as a whole (the core's switch, not a piece): the Chat picker's two pieces.
        -- No player control reaches this (the card has no switch; the guide uses guideSwitch): a
        -- guard that keeps the saved switch and the pieces in agreement.
        if not Chat.AnyPieceOn() then
            self.opts.qmTalk, self.opts.qmWhispers = 1, 1
            if PE.debugOn then PE:Debug("chat", "quick menu: switched on with no piece, Talk in and Whispers on") end
        end
        SyncPieces(true)
        hubClick = hubClick or self:Wrap(TogglePanel)
        local hub = PE.Hub
        if hub and hub.SetClickHandler then hub:SetClickHandler(hubClick) end
        HookSettings()
    end,

    -- Also runs after a half-finished OnEnable.
    OnDisable = function(self)
        running = false
        local hub = PE.Hub
        if hub then
            if hub.SetClickHandler then hub:SetClickHandler(nil) end
            if hub.SetBadge then hub:SetBadge(nil) end
        end
        if built and panel then panel:Hide() end
        Live.registered = false -- the core drops every event of the module after this
        -- Final review finding 11: the fight notice goes with the window (our own frame, fine in a fight).
        PromptHide("switched off")
        C28.Sync(false)
        if typeKeyArmed then
            PE:RunOutOfCombat("chat:typekey", function() TypeKeyDisarm("switched off") end)
        end
        -- Switched off as a whole (the core's switch, not the last piece): every piece goes with
        -- it, so the saved switch and the pieces agree at the next login. No player control reaches
        -- this; it is a guard for the saved switch. A step aside or a failed start keeps the saved
        -- switch On and the pieces as they are.
        local enabled = PE.db and PE.db.enabled
        if type(enabled) == "table" and enabled.chat ~= true and type(self.opts) == "table" then
            for _, name in ipairs(PIECE_ORDER) do self.opts[PIECE_KEYS[name]] = 0 end
        end
    end,
})

-- 0.29.0 (spec §1, §4): the Chat card. What concerns the game's own chat windows, whatever the
-- Quick Menu's pieces are. No switch: the module is never switched on; its rows are drawn as
-- `always` rows, and its login path is OnLoad (the carry-over first, so a background the Chat
-- picker kept from showing is Off before it is written).
look = PE:RegisterModule({
    key = "chatLook",
    label = "Chat",
    desc = "The game's own chat windows.",
    order = 59,
    noSwitch = true,
    options = {
        { label = "Chat text size", value = TextSizeValue, stepper = TextSizeStepper, always = true,
          help = "All chat windows." },
        { c28 = "chatDark", label = "Chat background", choices = DarkChoices, get = DarkGet,
          set = function(_, value) Dark.Set(value) end, guide = false,
          always = true, help = "How dark the box behind chat text is. Applies after a reload." },
        { label = "Keep chat over a reload", choices = OFF_ON, get = Keep.RowOn, set = Keep.RowSet,
          experimental = true, guide = false, always = true,
          help = "Brings back up to the last " .. Keep.LINES .. " lines of each chat window after a reload or relog. Other players' messages are saved too." },
    },
    -- A dot for the tab (Settings.lua): green while the background is not Off.
    dotOn = function() return Dark.On() end,
    OnLoad = function()
        CarryOver()
        Dark.CarryOnce()
        Dark.Sync()
        Dark.TellLayout()
        Keep.Login()
    end,
})

-- "Move on screen": the prompt's backdrop can be nudged from its usual spot.
if PE.Move and PE.Move.Register then
    PE.Move:Register({
        key = PROMPT_KEY, label = "\"Press A to type\"", order = 20,
        available = function() return running and OpensChat() end,
        apply = function() PromptLayout() end,      -- does nothing until the prompt is built
        outline = function(box)
            -- Works before the prompt was ever shown: it is built hidden and, while
            -- it is not up, holds sample text so the size is the real one.
            PromptBuild()
            if not prompt then return end
            if not prompt:IsShown() then
                prompt.title:SetText("Press A to type")
                prompt.font:SetText(PROMPT_SAMPLE)
            end
            local _, _, w, h, x, y = PromptGeometry()
            box:ClearAllPoints()
            box:SetPoint("CENTER", UIParent, "CENTER", x, y)
            box:SetSize(w, h)
        end,
    })
end
