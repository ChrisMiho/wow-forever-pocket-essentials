-- A stand-in for the WoW Forever game client (interface 16001), for running the
-- whole addon off the device under LuaJIT. Used by tests/smoke/run.lua and the
-- feature tests.
--
--   local Client = dofile(root .. "/tests/lib/fakeclient.lua")
--   local c = Client.new({ root = root, questieDB = dir, saved = db, screen = { w, h }, gamepadUI = false })
--   (questieDB = dir loads the release for each client; shareQuestieDB = true loads it once per process.)
--   local PE = c:loadAddon()
--   c:fire("MERCHANT_SHOW"); c:advance(2); c:assertClean(); c:destroy()
--
-- Strict where Blizzard's source lets it be:
--   * A widget has a method only if (a) the method is listed as `method` in
--     tests/api/verified.txt or unverified.txt, and (b) that widget type has it in
--     Blizzard's generated API documentation. Anything else reads as nil, as
--     on the real client, so `frame:Bogus()` raises "attempt to call method
--     'Bogus' (a nil value)" and `type(frame.Bogus) == "function"` is false.
--   * A C_Namespace function exists only if the snapshot lists it, and a
--     global function only if the snapshot lists it. Unknown globals read nil.
--   * Events: RegisterEvent and c:fire refuse names the snapshot does not list.
--   * The addon runs in its own global table (c.env), which holds only what
--     this file installs plus the Lua functions the game has (no os, io,
--     debug, require, loadfile). Nothing it writes reaches the real _G.
--
-- Every name a lookup asked for and did not find is kept in c.missing
-- (["kind name"] = count): the smoke test checks that list.
--
-- Sections: snapshot, widgets (frames and regions), layout, scripts and
-- dispatch, Blizzard frames, namespaces and globals, world, addon loading,
-- test helpers.

local Client = {}
Client.__index = Client

local unpack = unpack or table.unpack
local floor, max, min, huge = math.floor, math.max, math.min, math.huge

---------------------------------------------------------------------------
-- Snapshot (tests/api/*.txt, from Task 1's audit)
---------------------------------------------------------------------------

local snapshotCache = {}

local function ReadSnapshot(root)
    if snapshotCache[root] then return snapshotCache[root] end
    local s = { method = {}, namespace = {}, global = {}, event = {}, cvar = {}, frame = {}, enum = {} }
    local found = false
    for _, file in ipairs({ "verified.txt", "unverified.txt" }) do
        local f = io.open(root .. "/tests/api/" .. file, "rb")
        if f then
            found = true
            for line in f:lines() do
                local kind, name = line:match("^([^\t]+)\t([^\t]+)")
                if kind and s[kind] then s[kind][name] = true end
            end
            f:close()
        end
    end
    if not found then error("fakeclient: tests/api/verified.txt is missing under " .. tostring(root), 2) end
    snapshotCache[root] = s
    return s
end

---------------------------------------------------------------------------
-- Widget types: which methods each has (Blizzard_APIDocumentationGenerated:
-- Simple*APIDocumentation.lua and MinimapFrameAPIDocumentation.lua). Region
-- types inherit ScriptRegion + Region; frame types inherit ScriptRegion + Frame.
---------------------------------------------------------------------------

local function list(s) local t = {} for w in s:gmatch("%S+") do t[#t + 1] = w end return t end

local M_OBJECT = list("GetParent GetName IsForbidden")
local M_SCRIPT_REGION = list([[Show Hide SetShown IsShown IsVisible GetWidth GetHeight GetCenter GetTop
    GetBottom GetLeft GetRight EnableMouse IsMouseEnabled EnableMouseWheel SetMouseMotionEnabled SetScript GetScript HookScript IsProtected
    SetPoint ClearAllPoints SetAllPoints SetSize SetWidth SetHeight GetPoint GetNumPoints GetRect]])
local M_REGION = list("GetAlpha SetAlpha SetAlphaFromBoolean SetVertexColorFromBoolean GetScale SetScale GetEffectiveScale SetVertexColor GetVertexColor CreateAnimationGroup")
local M_TEXTURE = list("SetColorTexture SetTexture GetTexture SetAtlas GetAtlas SetRotation SetTexCoord GetTexCoord SetDesaturated IsDesaturated AddMaskTexture RemoveMaskTexture GetNumMaskTextures SetSpriteSheetCell")
local M_LINE = list("SetColorTexture SetTexture SetStartPoint SetEndPoint SetThickness")
local M_FONT_INSTANCE = list("SetFont GetFont SetFontObject SetTextColor SetShadowColor SetShadowOffset SetJustifyH SetJustifyV")
local M_FONTSTRING = list("SetText SetFormattedText GetText SetWordWrap SetMaxLines GetStringHeight GetLineHeight GetUnboundedStringWidth SetRotation")
local M_FRAME = list([[GetAlpha SetAlpha SetAlphaFromBoolean GetScale SetScale GetEffectiveScale CreateTexture CreateMaskTexture CreateFontString CreateLine
    CreateAnimationGroup RegisterEvent UnregisterEvent UnregisterAllEvents IsEventRegistered SetFrameStrata
    GetFrameStrata SetFrameLevel GetFrameLevel SetClampedToScreen SetHitRectInsets Raise RegisterUnitEvent GetChildren]])
local M_BUTTON = list("RegisterForClicks IsEnabled SetText GetText GetAttribute SetAttribute")
local M_SCROLLFRAME = list("SetScrollChild SetVerticalScroll")
local M_EDITBOX = list("SetText GetText IsEnabled SetFont GetFont SetFontObject SetTextColor")
local M_MESSAGEFRAME = list("AddMessage SetFont GetFont SetFontObject")
local M_MINIMAP = list([[GetZoom SetMaskTexture SetQuestBlobInsideAlpha SetQuestBlobOutsideAlpha SetQuestBlobRingAlpha
    SetQuestBlobRingScalar SetTaskBlobInsideAlpha SetTaskBlobOutsideAlpha SetTaskBlobRingAlpha SetTaskBlobRingScalar]])
-- 0.30.5: the blob pictures (MinimapFrameAPIDocumentation.lua, TextureAsset).
local M_MINIMAP_TEX = list([[SetQuestBlobInsideTexture SetQuestBlobOutsideTexture SetQuestBlobRingTexture
    SetTaskBlobInsideTexture SetTaskBlobOutsideTexture SetTaskBlobRingTexture]])
-- FrameAPICooldownDocumentation.lua (SetCooldown is added to each Cooldown frame by
-- CreateFrame below, so that a call is recorded rather than raising).
local M_COOLDOWN = list("SetCooldownFromDurationObject Clear SetHideCountdownNumbers SetDrawBling SetDrawEdge SetSwipeTexture SetSwipeColor SetCountdownFont")
-- SimpleStatusBarAPIDocumentation.lua:229, 282, 318, 355 (0.17.0, the slim bars).
local M_STATUSBAR = list("SetMinMaxValues SetValue SetStatusBarTexture SetStatusBarColor GetStatusBarTexture SetOrientation")
-- SimpleAnimGroupAPIDocumentation.lua:316 SetLooping (0.24.0, the pet's attack pulse).
local M_ANIMGROUP = list("CreateAnimation Play Stop SetToFinalAlpha SetLooping SetScript GetScript HookScript GetParent IsForbidden")
local M_ANIM = list("SetFromAlpha SetToAlpha SetDuration Play Stop SetScript GetScript HookScript GetParent IsForbidden")
local M_FONT = list("SetFont GetFont SetFontObject SetTextColor SetShadowColor SetShadowOffset SetJustifyH SetJustifyV GetAlpha SetAlpha IsForbidden")

local function concat(...)
    local out = {}
    for i = 1, select("#", ...) do for _, v in ipairs((select(i, ...))) do out[#out + 1] = v end end
    return out
end

local TYPE_METHODS = {
    Texture = concat(M_OBJECT, M_SCRIPT_REGION, M_REGION, M_TEXTURE),
    MaskTexture = concat(M_OBJECT, M_SCRIPT_REGION, M_REGION, M_TEXTURE),
    Line = concat(M_OBJECT, M_SCRIPT_REGION, M_REGION, M_LINE),
    FontString = concat(M_OBJECT, M_SCRIPT_REGION, M_REGION, M_FONT_INSTANCE, M_FONTSTRING),
    Frame = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME),
    Button = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_BUTTON),
    ScrollFrame = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_SCROLLFRAME),
    EditBox = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_EDITBOX),
    ScrollingMessageFrame = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_MESSAGEFRAME),
    Minimap = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_MINIMAP, M_MINIMAP_TEX),
    Cooldown = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_COOLDOWN),
    AuraContainer = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME),
    StatusBar = concat(M_OBJECT, M_SCRIPT_REGION, M_FRAME, M_STATUSBAR),
    AnimationGroup = M_ANIMGROUP,
    Alpha = M_ANIM,
    Font = M_FONT,
}
local IS_FRAME = { Frame = true, Button = true, ScrollFrame = true, EditBox = true, ScrollingMessageFrame = true, Minimap = true,
    Cooldown = true, StatusBar = true, AuraContainer = true }
local CREATABLE = { Frame = true, Button = true, ScrollFrame = true, Cooldown = true, StatusBar = true,
    AuraContainer = true } -- what CreateFrame accepts here

local FRAME_SCRIPTS = list([[OnEvent OnUpdate OnShow OnHide OnMouseDown OnMouseUp OnMouseWheel OnEnter OnLeave
    OnSizeChanged OnLoad OnAttributeChanged OnDragStart OnDragStop OnReceiveDrag OnKeyDown OnKeyUp
    OnGamePadButtonDown OnGamePadButtonUp OnGamePadStick]])
local SCRIPTS = {
    Frame = FRAME_SCRIPTS,
    Button = concat(FRAME_SCRIPTS, list("OnClick PreClick PostClick OnDoubleClick")),
    ScrollFrame = concat(FRAME_SCRIPTS, list("OnScrollRangeChanged OnVerticalScroll OnHorizontalScroll")),
    EditBox = concat(FRAME_SCRIPTS, list("OnTextChanged OnEnterPressed OnEscapePressed OnEditFocusGained OnEditFocusLost OnChar")),
    ScrollingMessageFrame = concat(FRAME_SCRIPTS, list("OnHyperlinkClick OnHyperlinkEnter OnHyperlinkLeave")),
    Minimap = FRAME_SCRIPTS,
    Cooldown = concat(FRAME_SCRIPTS, list("OnCooldownDone")),
    StatusBar = FRAME_SCRIPTS,
    AuraContainer = FRAME_SCRIPTS,
    AnimationGroup = list("OnPlay OnFinished OnStop OnLoop OnPause OnUpdate"),
    Alpha = list("OnPlay OnFinished OnStop OnLoop OnPause OnUpdate"),
    Texture = {}, MaskTexture = {}, Line = {}, FontString = {},
}
local SCRIPT_SET = {}
for t, names in pairs(SCRIPTS) do
    SCRIPT_SET[t] = {}
    for _, n in ipairs(names) do SCRIPT_SET[t][n] = true end
end

local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
local STRATA = { PARENT = true, BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true,
    FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true }

-- Plain Lua the game provides (WoW's Lua 5.1 has no os, io, debug or require).
local STD = {}
for _, k in ipairs(list([[string table math bit coroutine type pairs ipairs next select tostring tonumber pcall
    xpcall error assert setmetatable getmetatable rawget rawset rawequal unpack loadstring setfenv getfenv
    collectgarbage gcinfo _VERSION]])) do STD[k] = _G[k] end

local function DeepCopy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    for k, x in pairs(v) do out[DeepCopy(k, seen)] = DeepCopy(x, seen) end
    return out
end
Client.DeepCopy = DeepCopy

local function Pack(...) return { n = select("#", ...), ... } end

---------------------------------------------------------------------------
-- Client
---------------------------------------------------------------------------

function Client.new(opts)
    opts = opts or {}
    local root = assert(opts.root, "fakeclient: opts.root (the repo root) is required")
    local snap = ReadSnapshot(root)
    -- 0.28.0: names the round's modules will call, which the audit (scripts/audit-api.sh) lists only
    -- once the addon uses them. The stand-ins below are built from Blizzard's forever source (the
    -- spec cites each file); once the audit lists a name this line changes nothing for it.
    for kind, names in pairs({
        global = [[UnitInRange UnitXP UnitXPMax GetQuestLogRewardXP SendChatMessage AuraUtil AuraContainerSortMethod
            AnchorUtil GamepadMode GetCurrentKeyBoardFocus
            AuraContainerSortDirection UIErrorsFrame LE_PARTY_CATEGORY_INSTANCE C_NamePlate C_Secrets C_CurveUtil
            GetFontInfo RAID_CLASS_COLORS
            GetBattlefieldStatus GetMaxBattlefieldID GetBattlefieldPortExpiration StatusTrackingBarInfo]],
        namespace = [[C_NamePlate.GetNamePlateForUnit C_NamePlate.GetNamePlates C_QuestLog.UnitIsRelatedToActiveQuest
            C_QuestLog.ReadyForTurnIn C_Secrets.ShouldUnitIdentityBeSecret C_ChatInfo.SendChatMessage
            C_CurveUtil.CreateColorCurve C_CurveUtil.CreateCurve]],
        event = [[NAME_PLATE_UNIT_ADDED NAME_PLATE_UNIT_REMOVED PARTY_INVITE_REQUEST UPDATE_BATTLEFIELD_STATUS
            UI_ERROR_MESSAGE UNIT_QUEST_LOG_CHANGED PARTY_INVITE_CANCEL PLAYER_XP_UPDATE]], -- UNIT_QUEST_LOG_CHANGED: UnitDocumentation.lua:4565
        method = [[GetChatType]],
    }) do
        for name in names:gmatch("%S+") do snap[kind][name] = true end
    end
    -- 0.30.0 (QuestAuto.lua, Auto turn-in): the quest giver's names, the same way as above. Built
    -- from Blizzard_UIPanels_Game/Mainline/QuestFrame.lua, Shared/GossipFrameShared.lua and the
    -- generated docs (GossipInfoDocumentation.lua, QuestLogDocumentation.lua:1396,
    -- QuestOfferDocumentation.lua, ContainerDocumentation.lua:11, ItemDocumentation.lua:659,
    -- ItemConstantsDocumentation.lua:288).
    for kind, names in pairs({
        global = [[UnitGUID GetQuestID GetTitleText CompleteQuest GetQuestReward GetNumQuestChoices
            GetQuestMoneyToGet IsQuestCompletable GetNumQuestCurrencies GetNumQuestItems GetQuestItemLink
            GetNumQuestRewards GetNumActiveQuests GetActiveTitle GetActiveQuestID SelectActiveQuest
            QuestFrame GossipFrame C_GossipInfo
            AcceptQuest QuestGetAutoAccept QuestFlagsPVP GetNumAvailableQuests GetAvailableQuestInfo
            SelectAvailableQuest]],
        namespace = [[C_GossipInfo.GetActiveQuests C_GossipInfo.SelectActiveQuest
            C_Container.CalculateTotalNumberOfFreeBagSlots C_Item.GetItemInfoInstant
            C_GossipInfo.GetAvailableQuests C_GossipInfo.SelectAvailableQuest C_QuestLog.GetNumQuestLogEntries]],
        event = [[GOSSIP_SHOW GOSSIP_CLOSED QUEST_GREETING QUEST_PROGRESS QUEST_COMPLETE QUEST_FINISHED
            QUEST_TURNED_IN QUEST_DETAIL QUEST_ACCEPTED QUEST_ACCEPT_CONFIRM]],
        enum = [[Enum.ItemClass.Questitem Constants.QuestLogConsts.MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT]],
    }) do
        for name in names:gmatch("%S+") do snap[kind][name] = true end
    end
    -- 0.30.0 (Social.lua, the social switches): the same way, from the sources named at the
    -- social stand-in below.
    for kind, names in pairs({
        global = [[AcceptGroup DeclineGroup CancelDuel AcceptResurrect IsGuildMember GetNumGuildMembers GetGuildRosterInfo
            BNConnected BNGetNumFriends WillAcceptInviteRemoveQueues UnitAffectingCombat UnitOnTaxi PlayerCanTeleport
            ResurrectHasSickness ResurrectHasTimer GetCorpseRecoveryDelay GetDuelerInfo C_FriendList C_BattleNet
            C_GuildInfo C_SummonInfo C_DeathInfo C_InstanceEncounter C_GameRules C_LFGList]],
        namespace = [[C_FriendList.IsFriend C_FriendList.GetNumFriends C_FriendList.GetFriendInfoByIndex
            C_FriendList.ShowFriends C_BattleNet.GetAccountInfoByGUID C_BattleNet.GetFriendNumGameAccounts
            C_BattleNet.GetAccountInfoByID C_BattleNet.GetFriendAccountInfo
            C_BattleNet.GetFriendGameAccountInfo C_GuildInfo.GuildRoster C_SummonInfo.ConfirmSummon
            C_SummonInfo.GetSummonConfirmSummoner C_SummonInfo.GetSummonConfirmAreaName C_SummonInfo.GetSummonReason
            C_SummonInfo.GetSummonConfirmTimeLeft C_SummonInfo.IsSummonSkippingStartExperience
            C_DeathInfo.GetSelfResurrectOptions C_InstanceEncounter.IsEncounterInProgress C_GameRules.IsHardcoreActive
            C_LFGList.HasActiveEntryInfo C_LFGList.GetApplications C_LFGList.GetApplicationInfo]],
        event = [[DUEL_REQUESTED DUEL_FINISHED CONFIRM_SUMMON CANCEL_SUMMON RESURRECT_REQUEST PLAYER_ALIVE PLAYER_UNGHOST
            FRIENDLIST_UPDATE GUILD_ROSTER_UPDATE CHAT_MSG_BN_WHISPER CHAT_MSG_BN_WHISPER_INFORM]],
        enum = [[Enum.SummonReason.Spell]],
    }) do
        for name in names:gmatch("%S+") do snap[kind][name] = true end
    end
    -- 0.31.0 (§1, the real screen size): the two events that say UIParent's size changed
    -- (UIManagerDocumentation.lua, VideoDocumentation.lua) and a line's height of a font string
    -- (SimpleFontStringAPIDocumentation.lua:203).
    for kind, names in pairs({
        event = [[UI_SCALE_CHANGED DISPLAY_SIZE_CHANGED]],
        method = [[GetLineHeight]],
    }) do
        for name in names:gmatch("%S+") do snap[kind][name] = true end
    end
    -- 0.32.0 (tap a teammate, the dispel sign): the unit watch (Blizzard_RestrictedAddOnEnvironment/
    -- SecureStateDriver.lua:36-49), a frame's attributes (SimpleFrameAPIDocumentation.lua), the aura
    -- button's dispel textures (Blizzard_AuraContainer/Blizzard_CustomAuraButton.lua:112) and their
    -- two styles (AuraContainerSharedDocumentation.lua:18-29).
    for kind, names in pairs({
        global = [[RegisterUnitWatch UnregisterUnitWatch]],
        method = [[SetAttribute AddDispelTypeTexture]],
        enum = [[Enum.CustomAuraButtonDispelTypeTextureStyle.Icon Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset]],
    }) do
        for name in names:gmatch("%S+") do snap[kind][name] = true end
    end
    -- 0.33.0 (the ammo and shard count): the ammo slot as the game's character window reads it
    -- (Blizzard_UIPanels_Game/Camelot/PaperDollFrame.lua:1517, 1953-1958, 2178, 2185;
    -- UnitDocumentation.lua:3359, 4343; PaperDollInfoDocumentation.lua:164) and an item's count and
    -- picture (ItemDocumentation.lua:451, 611).
    for kind, names in pairs({
        global = [[UnitUsesAmmo GetInventoryItemTexture GetInventoryItemCount C_PaperDollInfo]],
        namespace = [[C_PaperDollInfo.GetInventorySlotInfo C_Item.GetItemCount C_Item.GetItemIconByID]],
        event = [[UNIT_INVENTORY_CHANGED BAG_UPDATE_DELAYED]],
    }) do
        for name in names:gmatch("%S+") do snap[kind][name] = true end
    end
    local c = setmetatable({}, Client)
    c.root = root
    c.opts = opts
    c.addonDir = opts.addonDir or (root .. "/addons/PocketEssentials")
    c.snapshot = snap
    c.calls, c.chat, c.errors, c.blocked = {}, {}, {}, {}
    c.missing = {}
    c.now = 1000
    c.stats = { callbacks = 0, addonOnUpdate = 0, addonTimers = 0, timers = 0 }
    c.reloads = 0

    local allowedMethod = {}
    for k in pairs(snap.method) do allowedMethod[k] = true end
    c.allowedMethod = allowedMethod

    local screen = opts.screen or { 1280, 720 }
    local SW, SH = screen.w or screen[1], screen.h or screen[2]
    local UI_H = 768
    local UI_W = UI_H * SW / SH
    -- 0.31.0 (§1): the UI scale (opts.uiScale, c:setUIScale). The screen is always UI_W by UI_H
    -- in units of effective scale 1; UIParent has that scale and is UI_W / scale by UI_H / scale
    -- in its own units, as the game has it (110%: 1241.2 by 698.2 on a 16:9 screen).
    local UI_SCALE = (type(opts.uiScale) == "number" and opts.uiScale > 0) and opts.uiScale or 1

    -----------------------------------------------------------------------
    -- World: what the game functions below read. Scenarios change it freely.
    -----------------------------------------------------------------------
    local world = {
        bags = { [0] = {}, [1] = {}, [2] = {}, [3] = {}, [4] = {} },  -- [bag][slot] = { itemID, quality, price, locked, count, name }
        bagSizes = { [0] = 16, [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
        ignoreJunk = {},             -- [bag] = true: the bag menu's "Ignore when selling junk"
        money = 0,
        merchant = { open = false, canRepair = false, repairCost = 0 },
        inCombat = false,
        mounts = {},                 -- the mount journal: { { id =, name =, icon =, usable =, favourite =, collected = }, ... }
        mounted = nil,               -- the id of the mount the player is on, or nil
        resting = false,             -- IsResting()
        class = "WARRIOR",           -- UnitClassBase("player"): the class's file name; nil: no answer
        -- 0.33.0 (the ammo and shard count). usesAmmo: UnitUsesAmmo("player"). ammoSlot: the
        -- number C_PaperDollInfo.GetInventorySlotInfo("AmmoSlot") gives (nil: nothing comes back).
        -- ammo: what is equipped there, { texture =, count = }, or nil for an empty slot (no
        -- picture, and a count of 1 as the game gives for an empty slot). items: [itemID] =
        -- { count =, icon = } for C_Item.GetItemCount and GetItemIconByID (an item not listed:
        -- 0 and no picture). Each answer is hidden when unitAnswerHidden names its function.
        usesAmmo = false,
        ammoSlot = 0,
        ammo = nil,
        items = {},
        -- 0.24.0, the pet row: C_PetInfo.GetPetHappiness's three answers { happiness, damage
        -- percent, loyalty rate } (nil: nothing), C_PetInfo.GetPetFoodTypes's list, and the totems:
        -- [slot 1-4] = { name =, start =, duration =, icon = } (a slot not listed has none);
        -- totemsHidden: GetTotemInfo answers with secret values. c:layoutTotems() lays out the
        -- game's totem buttons for them (c:addUnitFrames); the game's TotemFrame does it on
        -- PLAYER_TOTEM_UPDATE.
        petHappiness = nil,
        petFood = {},
        totems = {},
        totemsHidden = false,
        group = "none",             -- "none" | "party" | "raid"
        instanceGroup = false,      -- 0.28.0: IsInGroup / IsInRaid with LE_PARTY_CATEGORY_INSTANCE answer true
        channels = {},               -- { { id = 1, name = "General", disabled = false }, ... }
        guild = nil,                 -- guild name, or nil
        player = { map = nil, x = 0, y = 0, facing = 0 },   -- map nil: no position (loading screen)
        maps = {},                   -- [uiMapID] = { name =, width =, height = } (yards)
        -- 0.28.0 stand-ins (read where each is built): nameplates[unit] = the plate (c:addNameplate);
        -- questMobs[unit] = true when C_QuestLog.UnitIsRelatedToActiveQuest says so; plateIdentitySecret[unit]
        -- = true when C_Secrets.ShouldUnitIdentityBeSecret says so; inRange[unit] = false when
        -- UnitInRange says no (true by default); xp = { cur, max }; rewardXP[questID];
        -- readyForTurnIn[questID] = true.
        nameplates = {}, questMobs = {}, plateIdentitySecret = {}, inRange = {}, xp = { cur = 0, max = 1000 },
        rewardXP = {}, readyForTurnIn = {}, battlefields = {},
        -- true: this client has the AuraContainer frame type and CustomAuraContainerTemplate (off by default,
        -- as the probe's tests expect the plain client to refuse them)
        auraContainer = false,
        questLog = { quests = {}, focus = nil, watched = {} }, -- quests: { { id, title, complete, objectives, header } }
        -- 0.25.0 (row b25Quests): the running quest timers, seconds left each; C_QuestLog.GetQuestTimers
        -- answers them as the game's QuestTimerInfo { questID = 900 + place, questTimer = seconds }
        -- (QuestLogDocumentation.lua:540-547, 1620-1627). questTimersSecret: each questTimer comes back
        -- secret. trackerDefault: ObjectiveTrackerFrame stands in its default spot
        -- (IsInDefaultPosition answers true); false is the spot our layout gives it.
        questTimers = {},
        questTimersSecret = false,
        trackerDefault = false,
        -- outlineModeShowLootEffectWhenDisabled: engine-only (Loot sparkles); the two graphics
        -- presets are what reset it (Blizzard_Settings_Shared/Mainline/GraphicsOverrides.lua).
        -- chatStyle: "classic" (the box hides when chat closes) or "im" (it stays shown, dimmed;
        -- ChatFrameEditBox.lua:573-591).
        cvars = { combinedBags = "0", rotateMinimap = "0", outlineModeShowLootEffectWhenDisabled = "0",
                  graphicsQuality = "3", raidGraphicsQuality = "3", chatStyle = "classic" },
        chatLockdown = false,
        cdm = { available = true, sets = {} }, -- the Cooldown Manager (C_CooldownViewer); sets[category] = { cooldownIDs }
        layouts = { layouts = {}, activeLayout = 1 },        -- C_EditMode.GetLayouts(); presets not included
        layoutImport = nil,          -- what C_EditMode.ConvertStringToLayoutInfo returns (a layout table), or nil
        layoutsBroken = false,       -- true: C_EditMode.GetLayouts raises an error
        layoutNameRefused = false,   -- true: C_EditMode.IsValidLayoutName answers false
        layoutCallFails = {},        -- [name] = true: that C_EditMode function ("SaveLayouts", "OnLayoutAdded",
                                     -- "SetActiveLayout", "OnLayoutDeleted") raises an error
        layoutDeleteStale = false,   -- 0.26.0: true: OnLayoutDeleted leaves the active index as it was saved
        layoutsLag = false,          -- true: OnLayoutAdded and SetActiveLayout do not change what GetLayouts
                                     -- reads as active (the game may report it only after a reload)
        characterLayouts = nil,      -- 0.22.0: what SaveLayouts does with a Character layout that is not
                                     -- saved yet: nil keeps it, "drop" leaves it out of what is saved
                                     -- (the game did not keep it), "raise" raises an error
                                     -- (whether the game takes one an addon saves is not known)
        gamepadUI = opts.gamepadUI and true or false,
        instance = false, indoors = false,
        minimapZoom = 0,
        realm = "Camelot",           -- GetRealmName()
        playerName = "Tester",       -- UnitName("player"); nil: not readable yet (early in a login)
        playerSurname = nil,         -- UnitName("player")'s second answer (0.20.0); nil: none
        regionalNames = true,        -- RegionalUniqueNamesEnabled(): a second answer of UnitName is a
                                     -- surname (true, this client) or a realm's name (false)
        editModeReady = true,        -- false: EditModeManagerFrame:IsInitialized() is false (the game has
                                     -- not handed Edit Mode its layouts yet)
        cursor = { SW / 2, SH / 2 },
        mouseDown = false,           -- IsMouseButtonDown(): whether the button (a touch) is held
        secrets = {},                -- [value] = true: issecretvalue(value) is true
        addons = { Blizzard_WorldMap = true },
        editMode = false,
        worldMapID = nil,            -- the map the world map shows (nil: the player's)
        bagProtected = false,
        spellTargeting = false,      -- a spell is waiting for a target (the cursor)
        repairMode = false,          -- the vendor's repair cursor is up
        openMenu = nil,              -- the open root pop-up menu's frame (Menu.GetManager():GetOpenMenu())
        questMenu = nil,             -- c:openMenu options for the quest log's menu ({ silent = true }: no announcement)
        menuArt = false,             -- true: the atlas "common-dropdown-bg" exists
        -- C_ActionBar: [action slot] = { texture =, start =, duration =, count =, usable = } (a slot
        -- not listed is empty). Slots 1-8 are the main gamepad bar's buttons, 9-16 the left bar's ...
        actions = { [1] = { texture = 135274, start = 0, duration = 0, count = "", usable = true },
                    [2] = { texture = 136096, start = 100, duration = 8, count = "", usable = false },
                    [5] = { texture = 135952, start = 0, duration = 0, count = "3", usable = true } },
        iconSet = "Xbox",            -- InputDeviceIconSetManager:GetActiveInputDeviceIconSet()
        barAlphaBlocked = false,     -- true: SetAlpha on a gamepad bar frame in a fight is refused
                                     -- (ADDON_ACTION_BLOCKED) and does nothing
        -- The units the Unit... functions below answer for (0.17.0, the slim bars):
        -- [unit] = { name, surname, level, health, healthMax, power, powerMax, powerToken, attackable,
        -- tapped, cast = { text, startMs, endMs, channel, trade } }; a unit not listed does
        -- not exist. The player's name is world.playerName unless a name is given here.
        -- surname (0.20.0): UnitName's second answer, whatever it stands for (see regionalNames).
        units = { player = { level = 10, health = 100, healthMax = 100, power = 50, powerMax = 100, powerToken = "MANA" } },
        fontUserScaled = {},         -- [font name] = true: GetFontInfo says the game's text-size setting scales it
        unitSecret = false,          -- true: the answers the game may hide in a fight come back as secret
                                     -- values (c:secret; UnitDocumentation.lua: UnitHealth 1526,
                                     -- UnitHealthMax 1472, UnitPower 2732, UnitPowerMax 2801, UnitName 2489,
                                     -- and the cast functions' name, text, picture and two times, 828-894)
        unitCallFails = {},          -- [function name] = true: that Unit... function raises
        unitAnswerHidden = {},       -- [function name] = true: its (documented as never hidden) answer is secret
        barRefusesSecrets = false,   -- true: StatusBar:SetMinMaxValues and SetValue raise for a secret value
        textRefusesSecrets = false,  -- true: FontString:SetText raises for a secret value
        noStatusBars = false,        -- true: CreateFrame("StatusBar") raises
        -- 0.24.0, your debuffs on the target: a unit's auras = { { icon =, id = (its
        -- auraInstanceID; else 1000 + its place), duration =, count =, other = true (cast by
        -- someone else), helpful = true (a buff) }, ... }. The C_UnitAuras functions below read them.
        -- auraSecret: every field of an aura and the answers of GetAuraDuration and
        -- GetAuraApplicationDisplayCount come back secret (auras restricted); auraIdPlain: with
        -- auraSecret, the auraInstanceID stays plain; auraWhole: the aura itself is one secret value.
        auraSecret = false,
        auraIdPlain = false,
        auraWhole = false,
    }
    c.world = world

    -----------------------------------------------------------------------
    -- Errors and protected calls
    -----------------------------------------------------------------------
    local function Record(where, err)
        c.errors[#c.errors + 1] = { where = where, msg = tostring(err), stack = debug.traceback("", 3) }
    end
    -- Runs fn the way the game runs a script handler: an error goes to the
    -- client's error list (the game's error frame) and does not stop anything else.
    local function Protect(where, fn, ...)
        c.stats.callbacks = c.stats.callbacks + 1
        if c.stats.callbacks > (c.callbackLimit or huge) then
            error("fakeclient: more than 100000 callbacks in one c:advance() (a runaway timer or script loop)", 0)
        end
        local res = Pack(xpcall(fn, function(e)
            c.errors[#c.errors + 1] = { where = where, msg = tostring(e), stack = debug.traceback("", 2) }
            -- A test may stand in for the game's error handler (the probe's tests do).
            if c.onError then pcall(c.onError, e, where) end
            return e
        end, ...))
        if res[1] then return unpack(res, 2, res.n) end
    end
    c._protect = Protect
    c._record = Record

    -- A value the game hides from addons in a fight: a table that issecretvalue() knows, and that
    -- raises when addon code adds, joins, compares (<, <=), indexes, calls or converts it, as the
    -- game does. Equality and a plain truth test cannot be caught here. c.secretValue[s] is what
    -- it stands for, for a test to check that the very same value reached a widget.
    c.secretValue = setmetatable({}, { __mode = "k" })
    local secretMeta = {}
    for _, ev in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__concat", "__lt", "__le",
        "__call", "__index", "__newindex", "__tostring" }) do
        secretMeta[ev] = function() error("attempt to use a secret value (" .. ev .. ")", 2) end
    end
    function c:secret(v)
        local s = setmetatable({}, secretMeta)
        world.secrets[s] = true
        c.secretValue[s] = v
        return s
    end

    local function Miss(kind, name)
        local key = kind .. " " .. tostring(name)
        c.missing[key] = (c.missing[key] or 0) + 1
    end

    local function Log(name, ...)
        c.calls[#c.calls + 1] = { name = name, args = Pack(...) }
    end

    -- Where a widget was made: the addon's own file name, or nil.
    -- The first Lua caller outside this file decides (C functions such as pcall are skipped).
    local addonPrefix = "@" .. c.addonDir .. "/"
    local selfSource = debug.getinfo(1, "S").source
    local function CallerFile()
        for level = 3, 30 do
            local info = debug.getinfo(level, "S")
            if not info then return nil end
            local src = info.source or ""
            if info.what ~= "C" and src ~= selfSource then
                if src:sub(1, #addonPrefix) == addonPrefix then return src:sub(#addonPrefix + 1) end
                return nil
            end
        end
        return nil
    end

    -----------------------------------------------------------------------
    -- Widgets
    -----------------------------------------------------------------------
    local W = setmetatable({}, { __mode = "k" }) -- [widget] = state (also the inspection record)
    local allFrames = {}                         -- every frame, in creation order
    local eventOrder = {}                        -- [event] = { frame, ... } in registration order
    local animGroups = {}                        -- playing animation groups
    local env                                    -- the game's global table (made below)
    local UIParent

    local function St(w)
        local st = W[w]
        if not st then error("fakeclient: not a widget of this client: " .. tostring(w), 3) end
        return st
    end

    local function IsWidget(v) return type(v) == "table" and W[v] ~= nil end

    local function IsVisible(w)
        local st = W[w]
        while st do
            if not st.shown then return false end
            local p = st.parent
            if not p then return true end
            st = W[p]
        end
        return false
    end

    local function RunScript(w, name, ...)
        local st = W[w]
        local where = (st.name or st.type) .. ":" .. name
        local main = st.scripts[name]
        if main then Protect(where, main, w, ...) end
        local hooks = st.hooks[name]
        if hooks then
            for i = 1, #hooks do Protect(where .. " (hook)", hooks[i], w, ...) end
        end
    end
    c._runScript = RunScript

    local function VisibilityChanged(w, nowVisible)
        local st = W[w]
        if IS_FRAME[st.type] then RunScript(w, nowVisible and "OnShow" or "OnHide") end
        for _, ch in ipairs(st.children) do
            if W[ch].shown then VisibilityChanged(ch, nowVisible) end
        end
    end

    local function SetShownState(w, v)
        local st = W[w]
        v = v and true or false
        if st.shown == v then return end
        local before = IsVisible(w)
        st.shown = v
        local after = IsVisible(w)
        if before ~= after then VisibilityChanged(w, after) end
    end

    local function EffScale(w)
        local s, st, guard = 1, W[w], 0
        while st do
            s = s * (st.scale or 1)
            if not st.parent then break end
            st = W[st.parent]
            guard = guard + 1
            if guard > 200 then break end
        end
        return s
    end

    -- Screen rectangle (left, right, top, bottom) in UIParent units, or nil
    -- when the region has no position (no anchor), as the game reports it.
    local Rect
    Rect = function(w, depth)
        depth = (depth or 0) + 1
        if depth > 60 then return nil end
        if w == UIParent then return 0, UI_W, UI_H, 0 end
        local st = W[w]
        local s = EffScale(w)
        local pts = st.points
        local width = st.width and st.width * s
        local height = st.height and st.height * s
        if #pts == 0 then
            local sf = st.scrollParent
            if sf then
                local l, _, t = Rect(sf, depth)
                if not l then return nil end
                local top = t + (W[sf].vscroll or 0) * EffScale(sf)
                return l, l + (width or 0), top, top - (height or 0)
            end
            return nil
        end
        local left, right, cx, top, bottom, cy
        for _, p in ipairs(pts) do
            local rel = p.rel or st.parent
            local rl, rr, rt, rb
            if rel then rl, rr, rt, rb = Rect(rel, depth) else rl, rr, rt, rb = 0, UI_W, UI_H, 0 end
            if not rl then return nil end
            local rp = p.relPoint
            local ax = rp:find("LEFT") and rl or rp:find("RIGHT") and rr or (rl + rr) / 2
            local ay = rp:find("TOP") and rt or rp:find("BOTTOM") and rb or (rt + rb) / 2
            ax, ay = ax + p.x * s, ay + p.y * s
            local pt = p.point
            if pt:find("LEFT") then left = ax elseif pt:find("RIGHT") then right = ax else cx = ax end
            if pt:find("TOP") then top = ay elseif pt:find("BOTTOM") then bottom = ay else cy = ay end
        end
        if not (left and right) then
            local wv = width or 0
            if left then right = left + wv
            elseif right then left = right - wv
            else left, right = cx - wv / 2, cx + wv / 2 end
        end
        if not (top and bottom) then
            local hv = height or 0
            if top then bottom = top - hv
            elseif bottom then top = bottom + hv
            else top, bottom = cy + hv / 2, cy - hv / 2 end
        end
        return left, right, top, bottom
    end
    c._rect = Rect

    -- True if `w` (directly or through its anchors) depends on `target`.
    local function DependsOn(w, target, seen)
        if w == nil then return false end
        if w == target then return true end
        seen = seen or {}
        if seen[w] then return false end
        seen[w] = true
        local st = W[w]
        if not st then return false end
        for _, p in ipairs(st.points) do
            if DependsOn(p.rel or st.parent, target, seen) then return true end
        end
        if st.scrollParent and DependsOn(st.scrollParent, target, seen) then return true end
        return false
    end

    local function ResolveRegion(v)
        if type(v) == "string" then
            local r = rawget(env, v)
            if not IsWidget(r) then error("SetPoint(): Couldn't find region named '" .. v .. "'", 3) end
            return r
        end
        return v
    end

    -- Text metrics: about half the font size per character, 1.2 lines.
    local function FontOf(st)
        if st.font then return st.font end
        local obj = st.fontObject
        while obj do
            local ost = W[obj]
            if ost.font then return ost.font end
            obj = ost.fontObject
        end
        return nil
    end
    local function PlainText(text)
        return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("||", "|"))
    end

    local METHODS = {}

    local function CheckNumber(v, what)
        if type(v) ~= "number" or v ~= v then error(what .. ": number expected, got " .. tostring(v), 3) end
    end

    -- Object / ScriptRegion
    function METHODS:GetParent() return St(self).parent end
    -- A frame's own global name, nil for one made without a name.
    function METHODS:GetName() return St(self).name end
    function METHODS:IsForbidden() return false end
    -- showCalls counts every Show, Hide and SetShown call on a widget, changed or not.
    local function CountShow(self) local st = St(self) st.showCalls = (st.showCalls or 0) + 1 end
    function METHODS:Show() CountShow(self) SetShownState(self, true) end
    function METHODS:Hide() CountShow(self) SetShownState(self, false) end
    -- SimpleScriptRegionAPIDocumentation.lua:725: SetShown refuses a secret value from an addon.
    -- Each such call is also kept in c.secretShown (the widget), so a test can see one was made
    -- even when the error was caught.
    c.secretShown = {}
    function METHODS:SetShown(v)
        if v ~= nil and world.secrets[v] then
            c.secretShown[#c.secretShown + 1] = self
            error("SetShown(): a secret value is not allowed", 2)
        end
        CountShow(self) SetShownState(self, v)
    end
    function METHODS:IsShown() return St(self).shown end
    function METHODS:IsVisible() return IsVisible(self) end
    function METHODS:GetWidth()
        local st = St(self)
        if st.width then return st.width end
        local l, r = Rect(self)
        return l and (r - l) / EffScale(self) or 0
    end
    function METHODS:GetHeight()
        local st = St(self)
        if st.height then return st.height end
        local _, _, t, b = Rect(self)
        return t and (t - b) / EffScale(self) or 0
    end
    function METHODS:GetCenter()
        local l, r, t, b = Rect(self)
        if not l then return nil end
        local s = EffScale(self)
        return (l + r) / 2 / s, (t + b) / 2 / s
    end
    function METHODS:GetTop()
        local _, _, t = Rect(self)
        return t and t / EffScale(self) or nil
    end
    function METHODS:GetBottom()
        local _, _, _, b = Rect(self)
        return b and b / EffScale(self) or nil
    end
    function METHODS:GetLeft()
        local l = Rect(self)
        return l and l / EffScale(self) or nil
    end
    function METHODS:GetRight()
        local _, r = Rect(self)
        return r and r / EffScale(self) or nil
    end
    -- SimpleScriptRegionAPIDocumentation.lua:193: left, bottom, width, height; nothing when unanchored.
    function METHODS:GetRect()
        local l, b = METHODS.GetLeft(self), METHODS.GetBottom(self)
        if not l then return end
        return l, b, METHODS.GetWidth(self), METHODS.GetHeight(self)
    end
    -- SimpleFrameAPIDocumentation.lua:323: the frame's child frames, in creation order.
    function METHODS:GetChildren()
        return unpack(St(self).children)
    end
    function METHODS:EnableMouse(v) St(self).mouse = v and true or false end
    -- 0.32.1 (SimpleScriptRegionAPIDocumentation.lua:467): what EnableMouse last set; false before.
    function METHODS:IsMouseEnabled() return St(self).mouse == true end
    function METHODS:EnableMouseWheel(v) St(self).wheel = v and true or false end
    function METHODS:SetMouseMotionEnabled(v) St(self).motion = v and true or false end
    function METHODS:SetScript(name, fn)
        local st = St(self)
        if not SCRIPT_SET[st.type][name] then
            error(st.type .. ":SetScript(): " .. st.type .. " has no '" .. tostring(name) .. "' script", 2)
        end
        if fn ~= nil and type(fn) ~= "function" then error(st.type .. ":SetScript(): function or nil expected", 2) end
        st.scripts[name] = fn
        st.hooks[name] = nil -- SetScript replaces the hooks too
    end
    function METHODS:GetScript(name)
        local st = St(self)
        if not SCRIPT_SET[st.type][name] then
            error(st.type .. ":GetScript(): " .. st.type .. " has no '" .. tostring(name) .. "' script", 2)
        end
        return st.scripts[name]
    end
    function METHODS:HookScript(name, fn)
        local st = St(self)
        if not SCRIPT_SET[st.type][name] then
            error(st.type .. ":HookScript(): " .. st.type .. " has no '" .. tostring(name) .. "' script", 2)
        end
        if type(fn) ~= "function" then error(st.type .. ":HookScript(): function expected", 2) end
        local h = st.hooks[name] or {}
        h[#h + 1] = fn
        st.hooks[name] = h
    end
    -- 0.32.0: (protected, explicitly so). A frame made from a secure template is protected
    -- explicitly; a frame that carries one (its parent, and that one's parents) or that one is
    -- anchored to counts as protected too, as the device probe saw. UIParent is left out.
    local secureFrames = {} -- every frame made from SecureUnitButtonTemplate, in creation order
    local function CountsProtected(w)
        if #secureFrames == 0 then return false end
        local set, queue = {}, {}
        for _, f in ipairs(secureFrames) do set[f] = true queue[#queue + 1] = f end
        local i = 1
        while queue[i] do
            local st = W[queue[i]]
            i = i + 1
            local function add(x)
                if x and x ~= UIParent and W[x] and IS_FRAME[W[x].type] and not set[x] then
                    set[x] = true
                    queue[#queue + 1] = x
                end
            end
            add(st.parent)
            for _, p in ipairs(st.points) do add(p.rel) end
        end
        return set[w] == true
    end
    function METHODS:IsProtected()
        local st = St(self)
        if st.protected then return true, true end
        return CountsProtected(self), false
    end
    -- SimpleFrameAPIDocumentation.lua (SetAttribute): kept in st.attributes, read by GetAttribute.
    function METHODS:SetAttribute(name, value)
        if type(name) ~= "string" then error("SetAttribute(): attribute name expected", 2) end
        local st = St(self)
        st.attributes = st.attributes or {}
        st.attributes[name] = value
    end
    function METHODS:SetPoint(point, a, b, cc, d)
        local st = St(self)
        if not POINTS[point] then error("SetPoint(): Invalid region point '" .. tostring(point) .. "'", 2) end
        local rel, relPoint, x, y
        if type(a) == "number" then
            x, y = a, b
        else
            rel = ResolveRegion(a)
            if rel ~= nil and not IsWidget(rel) then error("SetPoint(): relative region expected", 2) end
            if type(b) == "string" then
                if not POINTS[b] then error("SetPoint(): Invalid relative point '" .. b .. "'", 2) end
                relPoint, x, y = b, cc, d
            else
                x, y = b, cc
            end
        end
        relPoint = relPoint or point
        x, y = x or 0, y or 0
        CheckNumber(x, "SetPoint() x offset")
        CheckNumber(y, "SetPoint() y offset")
        if rel == self then error("SetPoint(): Cannot anchor to itself", 2) end
        if rel and DependsOn(rel, self) then error("SetPoint(): Cannot anchor to a region dependent on it", 2) end
        -- 0.31.0 (§3): a region the game takes no anchor to (a test sets c._state(region).anchorRefused:
        -- SetPoint raises; or .anchorIgnored: it returns and sets no point).
        if rel and W[rel] and W[rel].anchorRefused then error("SetPoint(): refused, the relative region is restricted", 2) end
        if rel and W[rel] and W[rel].anchorIgnored then return end
        local entry = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
        for i, p in ipairs(st.points) do
            if p.point == point then st.points[i] = entry return end
        end
        st.points[#st.points + 1] = entry
    end
    function METHODS:ClearAllPoints() St(self).points = {} end
    function METHODS:SetAllPoints(rel)
        local st = St(self)
        rel = ResolveRegion(rel) or st.parent or UIParent
        if rel == self then error("SetAllPoints(): Cannot anchor to itself", 2) end
        -- 0.28.0: world.fillAnchorRefused: the game takes no anchor to a status bar's fill texture.
        if world.fillAnchorRefused and rel and W[rel] and W[rel].isBarTex then error("SetAllPoints(): refused", 2) end
        st.points = {
            { point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
            { point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
        }
    end
    function METHODS:SetSize(w, h)
        CheckNumber(w, "SetSize() width"); CheckNumber(h, "SetSize() height")
        local st = St(self)
        st.width, st.height = w, h
    end
    function METHODS:SetWidth(w) CheckNumber(w, "SetWidth()"); St(self).width = w end
    function METHODS:SetHeight(h) CheckNumber(h, "SetHeight()"); St(self).height = h end
    function METHODS:GetPoint(i)
        local p = St(self).points[i or 1]
        if not p then return nil end
        return p.point, p.rel, p.relPoint, p.x, p.y
    end
    function METHODS:GetNumPoints() return #St(self).points end

    -- Region / Frame shared
    function METHODS:GetAlpha() return St(self).alpha end
    -- 0.28.0 (SimpleRegionAPIDocumentation.lua:123-126, AllowedWhenTainted): a hidden number is taken
    -- as it came; the alpha is what it stands for and st.alphaSecret says it was hidden.
    function METHODS:SetAlpha(a)
        local secret = a ~= nil and world.secrets[a] == true
        local real = secret and c.secretValue[a] or a
        CheckNumber(real, "SetAlpha()")
        local st = St(self)
        st.alpha = max(0, min(1, real))
        st.alphaSecret = secret or nil
    end
    -- 0.24.0, SimpleRegionAPIDocumentation.lua:134-145, SimpleFrameAPIDocumentation.lua:1145-1156:
    -- (value, alphaIfTrue, alphaIfFalse); takes a secret value from an addon (AllowedWhenTainted).
    -- Kept in st.alphaBool = { value = as it came, secret = whether it was secret }; the alpha is
    -- what it stands for (1 or alphaIfTrue, 0 or alphaIfFalse). A value that is not a boolean
    -- (plain or hidden) raises, as the argument is not nilable. world.alphaBoolRefused: it raises.
    function METHODS:SetAlphaFromBoolean(value, ifTrue, ifFalse)
        if world.alphaBoolRefused then error("SetAlphaFromBoolean(): refused", 2) end
        local secret = value ~= nil and world.secrets[value] == true
        local real = value
        if secret then real = c.secretValue[value] end
        if type(real) ~= "boolean" then error("SetAlphaFromBoolean(): boolean expected", 2) end
        local st = St(self)
        st.alphaSecret = nil
        st.alphaBool = { value = value, secret = secret, ifTrue = ifTrue, ifFalse = ifFalse }
        st.alphaBoolCalls = (st.alphaBoolCalls or 0) + 1
        st.alpha = real and (ifTrue or 1) or (ifFalse or 0)
    end
    -- 0.24.0, SimpleRegionAPIDocumentation.lua:205-216: (value, colorIfTrue, colorIfFalse), the
    -- colours { r, g, b, a } tables; takes a secret value from an addon (AllowedWhenTainted). Kept in
    -- st.vertexBool = { value = as it came, secret, ifTrue, ifFalse }; st.vertexColor is what it
    -- stands for. A value that is not a boolean raises. world.vertexBoolRefused: it raises.
    function METHODS:SetVertexColorFromBoolean(value, ifTrue, ifFalse)
        if world.vertexBoolRefused then error("SetVertexColorFromBoolean(): refused", 2) end
        local secret = value ~= nil and world.secrets[value] == true
        local real = value
        if secret then real = c.secretValue[value] end
        if type(real) ~= "boolean" then error("SetVertexColorFromBoolean(): boolean expected", 2) end
        if type(ifTrue) ~= "table" or type(ifFalse) ~= "table" then error("SetVertexColorFromBoolean(): colour expected", 2) end
        local st = St(self)
        st.vertexBool = { value = value, secret = secret, ifTrue = ifTrue, ifFalse = ifFalse }
        st.vertexBoolCalls = (st.vertexBoolCalls or 0) + 1
        local pick = real and ifTrue or ifFalse
        st.vertexColor = { pick.r, pick.g, pick.b, pick.a or 1 }
    end
    function METHODS:GetScale() return St(self).scale end
    function METHODS:SetScale(s)
        CheckNumber(s, "SetScale()")
        if s <= 0 then error("SetScale(): Scale must be > 0", 2) end
        St(self).scale = s
    end
    function METHODS:GetEffectiveScale() return EffScale(self) end
    function METHODS:SetVertexColor(r, g, b, a) St(self).vertexColor = { r, g, b, a or 1 } end
    function METHODS:GetVertexColor()
        local v = St(self).vertexColor or { 1, 1, 1, 1 }
        return v[1], v[2], v[3], v[4]
    end

    -- Textures and lines
    function METHODS:SetColorTexture(r, g, b, a)
        -- As on the device (probe 0.10.0 found it): numbers, or one color table; anything else raises.
        if type(r) == "table" and g == nil then
            r, g, b, a = r.r, r.g, r.b, a or r.a
        end
        if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
            error("bad argument #1 to 'SetColorTexture' (Usage: self:SetColorTexture(color [, a]))", 2)
        end
        local st = St(self)
        st.color, st.texture = { r, g, b, a or 1 }, nil
    end
    function METHODS:SetTexture(path)
        -- A secret texture goes in as it came (SimpleTextureBaseAPIDocumentation.lua:604-606,
        -- AllowedWhenTainted); world.textureRefusesSecrets: it raises.
        if path ~= nil and world.secrets[path] then
            if world.textureRefusesSecrets then error("SetTexture(): Secret values are only allowed during untainted execution", 2) end
            St(self).texture = path
            return true
        end
        if path ~= nil and type(path) ~= "string" and type(path) ~= "number" then
            error("SetTexture(): file path or file id expected", 2)
        end
        St(self).texture = path
        return path ~= nil
    end
    -- SimpleTextureBaseAPIDocumentation.lua:368-380: (atlas, useAtlasSize, filterMode, resetTexCoords,
    -- wrapModeHorizontal, wrapModeVertical); the wrap modes are kept for the tests.
    function METHODS:SetAtlas(atlas, useAtlasSize, filterMode, resetTexCoords, wrapH, wrapV)
        if type(atlas) ~= "string" then error("SetAtlas(): atlas name expected", 2) end
        local st = St(self)
        st.atlas, st.texture, st.color = atlas, nil, nil
        st.atlasWrap = { wrapH, wrapV }
    end
    -- 0.24.0, SimpleTextureBaseAPIDocumentation.lua:565-578: (cell, numRows, numColumns, cellWidth,
    -- cellHeight). The cell may be a secret value (AllowedWhenTainted); kept as it came in
    -- st.spriteCell, the grid in st.spriteGrid. A cell that stands for nothing (plain or hidden)
    -- raises, as the engine refuses a missing number.
    function METHODS:SetSpriteSheetCell(cell, rows, columns)
        local real = cell
        if cell ~= nil and world.secrets[cell] then real = c.secretValue[cell] end
        if type(real) ~= "number" then error("SetSpriteSheetCell(): cell expected", 2) end
        CheckNumber(rows, "SetSpriteSheetCell()")
        CheckNumber(columns, "SetSpriteSheetCell()")
        local st = St(self)
        st.spriteCell, st.spriteGrid = cell, { rows, columns }
    end
    -- SimpleTextureAPIDocumentation.lua:10-18, 51-58 and the count: the masks a texture carries.
    function METHODS:AddMaskTexture(mask)
        if not IsWidget(mask) or W[mask].type ~= "MaskTexture" then error("AddMaskTexture(): mask texture expected", 2) end
        local st = St(self)
        st.masks = st.masks or {}
        for _, m in ipairs(st.masks) do if m == mask then return end end
        st.masks[#st.masks + 1] = mask
    end
    function METHODS:RemoveMaskTexture(mask)
        if not IsWidget(mask) or W[mask].type ~= "MaskTexture" then error("RemoveMaskTexture(): mask texture expected", 2) end
        local st = St(self)
        for i, m in ipairs(st.masks or {}) do
            if m == mask then table.remove(st.masks, i) break end
        end
    end
    function METHODS:GetNumMaskTextures() return #(St(self).masks or {}) end
    function METHODS:GetAtlas() return St(self).atlas end
    function METHODS:GetTexture() return St(self).texture end
    -- SimpleTextureBaseAPIDocumentation.lua:185: eight numbers, the four corners.
    function METHODS:GetTexCoord()
        local t = St(self).texCoord or { 0, 1, 0, 1 }
        local l, r, top, b = t[1], t[2], t[3], t[4]
        return l, top, l, b, r, top, r, b
    end
    function METHODS:SetDesaturated(v) St(self).desaturated = v and true or false end
    function METHODS:IsDesaturated() return St(self).desaturated == true end
    function METHODS:SetRotation(r) CheckNumber(r, "SetRotation()"); St(self).rotation = r end
    function METHODS:SetTexCoord(left, right, top, bottom)
        CheckNumber(left, "SetTexCoord()"); CheckNumber(right, "SetTexCoord()")
        CheckNumber(top, "SetTexCoord()"); CheckNumber(bottom, "SetTexCoord()")
        St(self).texCoord = { left, right, top, bottom }
    end
    function METHODS:SetStartPoint(point, rel, x, y)
        if not POINTS[point] then error("SetStartPoint(): Invalid point", 2) end
        St(self).startPoint = { point, rel, x or 0, y or 0 }
    end
    function METHODS:SetEndPoint(point, rel, x, y)
        if not POINTS[point] then error("SetEndPoint(): Invalid point", 2) end
        St(self).endPoint = { point, rel, x or 0, y or 0 }
    end
    function METHODS:SetThickness(t) CheckNumber(t, "SetThickness()"); St(self).thickness = t end

    -- Fonts and font strings
    function METHODS:SetFont(file, size, flags)
        local st = St(self)
        if type(file) ~= "string" or file == "" or type(size) ~= "number" or size <= 0 then
            if st.type == "Font" then return end
            return false
        end
        st.font = { file, size, flags or "" }
        if st.type ~= "Font" then return true end
    end
    function METHODS:GetFont()
        local f = FontOf(St(self))
        if not f then return nil end
        return f[1], f[2], f[3]
    end
    function METHODS:SetFontObject(obj)
        if type(obj) == "string" then obj = rawget(env, obj) end
        if obj ~= nil and not (IsWidget(obj) and W[obj].type == "Font") then error("SetFontObject(): Font object expected", 2) end
        local st = St(self)
        st.fontObject, st.font = obj, nil
    end
    function METHODS:SetTextColor(r, g, b, a) St(self).textColor = { r, g, b, a or 1 } end
    function METHODS:SetShadowColor(r, g, b, a) St(self).shadowColor = { r, g, b, a or 1 } end
    function METHODS:SetShadowOffset(x, y) St(self).shadowOffset = { x, y } end
    function METHODS:SetJustifyH(v)
        if v ~= "LEFT" and v ~= "CENTER" and v ~= "RIGHT" then error("SetJustifyH(): LEFT, CENTER or RIGHT expected", 2) end
        St(self).justifyH = v
    end
    function METHODS:SetJustifyV(v)
        if v ~= "TOP" and v ~= "MIDDLE" and v ~= "BOTTOM" then error("SetJustifyV(): TOP, MIDDLE or BOTTOM expected", 2) end
        St(self).justifyV = v
    end
    -- SimpleFontStringAPIDocumentation.lua:664: SetText takes a secret value from addon code
    -- (SecretArguments "AllowedWhenTainted"); it is kept as it came. world.textRefusesSecrets: it raises.
    function METHODS:SetText(text)
        local st = St(self)
        if text ~= nil and world.secrets[text] then
            if world.textRefusesSecrets then error("SetText(): Secret values are only allowed during untainted execution", 2) end
            st.text = text
            return
        end
        if text ~= nil and type(text) ~= "string" and type(text) ~= "number" then error("SetText(): string expected", 2) end
        st.text = text ~= nil and tostring(text) or nil
    end
    -- 0.25.0 (SimpleFontStringAPIDocumentation.lua:539-548): the text of string.format(fmt, ...),
    -- whose arguments may be secret values from addon code ("AllowedWhenTainted"). With one secret
    -- argument the text is kept as a secret value standing for what it would read.
    function METHODS:SetFormattedText(fmt, ...)
        local st = St(self)
        if type(fmt) ~= "string" then error("SetFormattedText(): string expected", 2) end
        local args, hidden = { ... }, false
        for i = 1, select("#", ...) do
            local v = args[i]
            if v ~= nil and world.secrets[v] then
                hidden = true
                args[i] = c.secretValue[v]
            end
        end
        if hidden and world.textRefusesSecrets then error("SetFormattedText(): Secret values are only allowed during untainted execution", 2) end
        local text = string.format(fmt, unpack(args, 1, select("#", ...)))
        st.text = hidden and c:secret(text) or text
    end
    function METHODS:GetText() return St(self).text end
    function METHODS:SetWordWrap(v) St(self).wordWrap = v and true or false end
    function METHODS:SetMaxLines(n) CheckNumber(n, "SetMaxLines()"); St(self).maxLines = n end
    function METHODS:GetUnboundedStringWidth()
        local st = St(self)
        local f = FontOf(st)
        if not f then return 0 end
        local widest = 0
        for line in (PlainText(st.text) .. "\n"):gmatch("(.-)\n") do widest = max(widest, #line) end
        return widest * f[2] * 0.5
    end
    -- 0.31.0 (§1): one line of the font (SimpleFontStringAPIDocumentation.lua GetLineHeight). 0
    -- with no font set. 0.31.0 (§2): 17/18 of the text size, so the stand-in's default chat text
    -- (18, below) has lines 17 high and the layout's built chat height of 170 is ten whole lines:
    -- a test of another chat height changes the chat text size, as a player would.
    function METHODS:GetLineHeight()
        local f = FontOf(St(self))
        if not f then return 0 end
        return f[2] * 17 / 18
    end
    function METHODS:GetStringHeight()
        local st = St(self)
        local f = FontOf(st)
        local text = PlainText(st.text)
        if not f or text == "" then return 0 end
        local size = f[2]
        local width = METHODS.GetWidth(self)
        local lines = 0
        for line in (text .. "\n"):gmatch("(.-)\n") do
            if st.wordWrap ~= false and width and width > 0 then
                lines = lines + max(1, math.ceil(#line * size * 0.5 / width))
            else
                lines = lines + 1
            end
        end
        if st.maxLines and st.maxLines > 0 then lines = min(lines, st.maxLines) end
        return lines * size * 1.2
    end

    -- Frames
    local CreateWidget -- below
    function METHODS:CreateTexture(name, layer, template, sublevel)
        if template ~= nil then error("CreateTexture(): templates are not modelled by the stand-in", 2) end
        return CreateWidget("Texture", name, self, { layer = layer, sublevel = sublevel, level = 3 })
    end
    -- SimpleFrameAPIDocumentation.lua:113-128 (CreateMaskTexture).
    function METHODS:CreateMaskTexture(name, layer, template, sublevel)
        if template ~= nil then error("CreateMaskTexture(): templates are not modelled by the stand-in", 2) end
        return CreateWidget("MaskTexture", name, self, { layer = layer, sublevel = sublevel, level = 3 })
    end
    function METHODS:CreateLine(name, layer, template, sublevel)
        if template ~= nil then error("CreateLine(): templates are not modelled by the stand-in", 2) end
        return CreateWidget("Line", name, self, { layer = layer, sublevel = sublevel, level = 3 })
    end
    function METHODS:CreateFontString(name, layer, fontObject)
        local obj = fontObject
        if type(obj) == "string" then
            obj = rawget(env, fontObject)
            if not (IsWidget(obj) and W[obj].type == "Font") then
                error("CreateFontString(): no font object named '" .. fontObject .. "'", 2)
            end
        end
        local fs = CreateWidget("FontString", name, self, { layer = layer, level = 3 })
        W[fs].fontObject = obj
        return fs
    end
    function METHODS:CreateAnimationGroup(name)
        return CreateWidget("AnimationGroup", name, self, { level = 3 })
    end
    function METHODS:RegisterEvent(event)
        local st = St(self)
        if type(event) ~= "string" or not c.snapshot.event[event] then
            error("Frame:RegisterEvent(): Attempt to register unknown event \"" .. tostring(event) .. "\"", 2)
        end
        if st.unitFilter then st.unitFilter[event] = nil end
        if not st.events[event] then
            st.events[event] = true
            local order = eventOrder[event] or {}
            order[#order + 1] = self
            eventOrder[event] = order
        end
        return true
    end
    -- SimpleFrameAPIDocumentation.lua:1064: the event only for the units named (c:fire looks at
    -- the event's first value).
    function METHODS:RegisterUnitEvent(event, ...)
        METHODS.RegisterEvent(self, event)
        local st = St(self)
        local set = {}
        for i = 1, select("#", ...) do
            local unit = select(i, ...)
            if type(unit) ~= "string" then error("Frame:RegisterUnitEvent(): unit expected", 2) end
            set[unit] = true
        end
        st.unitFilter = st.unitFilter or {}
        st.unitFilter[event] = set
        return true
    end
    local function DropEvent(self, event)
        local st = W[self]
        st.events[event] = nil
        if st.unitFilter then st.unitFilter[event] = nil end
        local order = eventOrder[event]
        if order then
            for i = #order, 1, -1 do if order[i] == self then table.remove(order, i) end end
        end
    end
    function METHODS:UnregisterEvent(event)
        local st = St(self)
        if type(event) ~= "string" or not c.snapshot.event[event] then
            error("Frame:UnregisterEvent(): Attempt to unregister unknown event \"" .. tostring(event) .. "\"", 2)
        end
        if st.events[event] then DropEvent(self, event) end
    end
    function METHODS:UnregisterAllEvents()
        local st = St(self)
        for event in pairs(st.events) do DropEvent(self, event) end
    end
    function METHODS:IsEventRegistered(event)
        local st = St(self)
        if st.events[event] then return true, nil end
        return false, nil
    end
    function METHODS:SetFrameStrata(s)
        if not STRATA[s] then error("SetFrameStrata(): unknown strata '" .. tostring(s) .. "'", 2) end
        St(self).strata = s
    end
    -- A frame that was never given a layer reports the default one.
    function METHODS:GetFrameStrata() return St(self).strata or "MEDIUM" end
    function METHODS:SetFrameLevel(n) CheckNumber(n, "SetFrameLevel()"); St(self).level = floor(n) end
    function METHODS:GetFrameLevel() return St(self).level end
    function METHODS:SetClampedToScreen(v) St(self).clamped = v and true or false end
    function METHODS:SetHitRectInsets(l, r, t, b)
        CheckNumber(l, "SetHitRectInsets()"); CheckNumber(r, "SetHitRectInsets()")
        CheckNumber(t, "SetHitRectInsets()"); CheckNumber(b, "SetHitRectInsets()")
        St(self).hitInsets = { l, r, t, b }
    end
    function METHODS:Raise() local st = St(self); st.raised = (st.raised or 0) + 1 end
    function METHODS:RegisterForClicks(...)
        local st = St(self)
        st.clicks = { ... }
    end
    function METHODS:IsEnabled() return St(self).enabled ~= false end
    -- SimpleFrameAPIDocumentation.lua:290. A test sets c._state(button).attributes = { type =, unit = }
    -- the way the targeting bars do (Blizzard_GamepadActionBars/TargetActionBars/Shared.lua:112-119).
    function METHODS:GetAttribute(name)
        local a = St(self).attributes
        return a and a[name] or nil
    end
    function METHODS:SetScrollChild(child)
        local st = St(self)
        if not IsWidget(child) or not IS_FRAME[W[child].type] then error("SetScrollChild(): frame expected", 2) end
        if st.scrollChild then W[st.scrollChild].scrollParent = nil end
        st.scrollChild = child
        W[child].scrollParent = self
    end
    function METHODS:SetVerticalScroll(v) CheckNumber(v, "SetVerticalScroll()"); St(self).vscroll = v end
    function METHODS:AddMessage(text, r, g, b)
        c.chat[#c.chat + 1] = tostring(text)
    end
    function METHODS:GetZoom() return world.minimapZoom end
    local function BlobSetter(name)
        METHODS[name] = function(self, v)
            CheckNumber(v, name .. "()")
            St(self).blob = St(self).blob or {}
            W[self].blob[name] = v
            Log("Minimap:" .. name, v)
        end
    end
    for _, n in ipairs(M_MINIMAP) do if n ~= "GetZoom" and n ~= "SetMaskTexture" then BlobSetter(n) end end
    for _, n in ipairs(M_MINIMAP_TEX) do
        METHODS[n] = function(self, asset)
            if type(asset) ~= "string" and type(asset) ~= "number" then error(n .. "(): texture asset expected", 2) end
            St(self).blobTex = St(self).blobTex or {}
            W[self].blobTex[n] = asset
            Log("Minimap:" .. n, asset)
        end
    end
    -- MinimapFrameAPIDocumentation.lua:141 (0.19.0, the square map): the asset is kept as
    -- rec.mask and every call goes into c.calls. world.maskRefused: it raises.
    function METHODS:SetMaskTexture(asset)
        Log("Minimap:SetMaskTexture", asset)
        if world.maskRefused then error("SetMaskTexture(): refused by the stand-in", 2) end
        if type(asset) ~= "string" and type(asset) ~= "number" then error("SetMaskTexture(): texture asset expected", 2) end
        St(self).mask = asset
    end

    -- Cooldown frames (FrameAPICooldownDocumentation.lua). A duration object here is
    -- { duration = seconds } (what C_ActionBar.GetActionCooldownDuration returns below);
    -- with clearIfZero (default true) a zero duration clears the frame. Every call is
    -- kept in c.cdCalls = { { frame =, method =, args = }, ... }.
    -- world.durationObjectRefused: SetCooldownFromDurationObject raises, as the game
    -- does for a secret value from tainted code.
    c.cdCalls = {}
    function METHODS:SetCooldownFromDurationObject(object, clearIfZero)
        c.cdCalls[#c.cdCalls + 1] = { frame = self, method = "SetCooldownFromDurationObject", args = Pack(object, clearIfZero) }
        if world.durationObjectRefused then
            error("SetCooldownFromDurationObject(): Secret values are only allowed during untainted execution", 2)
        end
        -- A hidden duration object (0.24.0, the totems) is taken as it came; what it stands for decides.
        if world.secrets[object] then object = c.secretValue[object] end
        if type(object) ~= "table" then error("SetCooldownFromDurationObject(): duration object expected", 2) end
        local st = St(self)
        if (object.duration or 0) <= 0 and clearIfZero ~= false then
            st.cooldown = nil
            SetShownState(self, false)
        else
            st.cooldown = object
            SetShownState(self, true)
        end
    end
    function METHODS:Clear()
        c.cdCalls[#c.cdCalls + 1] = { frame = self, method = "Clear", args = Pack() }
        St(self).cooldown = nil
        SetShownState(self, false)
    end
    function METHODS:SetHideCountdownNumbers(v) St(self).hideNumbers = v and true or false end
    -- FrameAPICooldownDocumentation.lua:359: the font's name (a string), kept as st.countdownFont and
    -- recorded in c.cdCalls. world.noCountdownFont: a Cooldown frame without the method (CreateFrame).
    function METHODS:SetCountdownFont(fontName)
        c.cdCalls[#c.cdCalls + 1] = { frame = self, method = "SetCountdownFont", args = Pack(fontName) }
        if type(fontName) ~= "string" then error("SetCountdownFont(): string expected", 2) end
        St(self).countdownFont = fontName
    end
    -- The star flash and the edge (FrameAPICooldownDocumentation.lua:390, 401); both on by
    -- default with CooldownFrameTemplate (Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3-10).
    function METHODS:SetDrawBling(v) St(self).drawBling = v and true or false end
    function METHODS:SetDrawEdge(v) St(self).drawEdge = v and true or false end
    -- FrameAPICooldownDocumentation.lua:512-537: the sweep's picture and colour.
    function METHODS:SetSwipeTexture(asset, r, g, b, a)
        if asset ~= nil and type(asset) ~= "string" and type(asset) ~= "number" then error("SetSwipeTexture(): file path or file id expected", 2) end
        -- The game's own button passes the texture alone (ActionBarButton.lua:253), so the colour
        -- arguments are optional here and the colour stays as it was.
        St(self).swipeTexture = asset
    end
    function METHODS:SetSwipeColor(r, g, b, a)
        CheckNumber(r, "SetSwipeColor()"); CheckNumber(g, "SetSwipeColor()"); CheckNumber(b, "SetSwipeColor()")
        St(self).swipeColor = { r, g, b, a or 1 }
    end

    -- Animation groups (the button flash): played by c:advance().
    function METHODS:CreateAnimation(kind)
        if kind ~= "Alpha" then error("CreateAnimation(): only 'Alpha' is modelled by the stand-in", 2) end
        local a = CreateWidget("Alpha", nil, self, {})
        local st = St(self)
        st.anims[#st.anims + 1] = a
        return a
    end
    function METHODS:SetFromAlpha(v) CheckNumber(v, "SetFromAlpha()"); St(self).fromAlpha = v end
    function METHODS:SetToAlpha(v) CheckNumber(v, "SetToAlpha()"); St(self).toAlpha = v end
    function METHODS:SetDuration(v) CheckNumber(v, "SetDuration()"); St(self).duration = v end
    function METHODS:SetToFinalAlpha(v) St(self).toFinal = v and true or false end
    -- A looping group ("REPEAT" or "BOUNCE", LoopType) plays until it is stopped: rec.looping;
    -- rec.playing tells whether it plays now.
    function METHODS:SetLooping(kind)
        if kind ~= "NONE" and kind ~= "REPEAT" and kind ~= "BOUNCE" then error("SetLooping(): NONE, REPEAT or BOUNCE expected", 2) end
        St(self).looping = kind
    end
    function METHODS:Play()
        local st = St(self)
        if st.type ~= "AnimationGroup" then return end
        st.playing, st.elapsed = true, 0
        animGroups[self] = true
        RunScript(self, "OnPlay")
    end
    function METHODS:Stop()
        local st = St(self)
        if st.type ~= "AnimationGroup" then return end
        if st.playing then
            st.playing = false
            animGroups[self] = nil
            RunScript(self, "OnStop", true)
        end
    end

    -- Status bars (SimpleStatusBarAPIDocumentation.lua:229, 282, 318, 355). SetMinMaxValues and
    -- SetValue take a secret value from addon code (SecretArguments "AllowedWhenTainted") and keep
    -- it as it came: rec.barMin, rec.barMax, rec.barValue. world.barRefusesSecrets: they raise.
    local function BarNumber(v, what)
        if v ~= nil and world.secrets[v] then
            if world.barRefusesSecrets then error(what .. ": Secret values are only allowed during untainted execution", 3) end
            return
        end
        CheckNumber(v, what)
    end
    function METHODS:SetMinMaxValues(lo, hi)
        BarNumber(lo, "SetMinMaxValues()")
        BarNumber(hi, "SetMinMaxValues()")
        local st = St(self)
        st.barMin, st.barMax = lo, hi
    end
    function METHODS:SetValue(v)
        BarNumber(v, "SetValue()")
        St(self).barValue = v
    end
    -- 0.35.0 (SimpleStatusBarAPIDocumentation.lua SetOrientation): the bar's direction, kept as `orientation`.
    function METHODS:SetOrientation(o)
        if o ~= "HORIZONTAL" and o ~= "VERTICAL" then error("SetOrientation(): HORIZONTAL or VERTICAL expected", 2) end
        St(self).orientation = o
    end
    function METHODS:SetStatusBarTexture(asset)
        if type(asset) ~= "string" then error("SetStatusBarTexture(): texture asset expected", 2) end
        St(self).barTexture = asset
        return true
    end
    function METHODS:SetStatusBarColor(r, g, b, a)
        CheckNumber(r, "SetStatusBarColor()")
        CheckNumber(g, "SetStatusBarColor()")
        CheckNumber(b, "SetStatusBarColor()")
        local st = St(self)
        st.barColor = { r, g, b, a or 1 }
        -- The engine tints the bar's own texture with it: a colour set by SetVertexColorFromBoolean goes.
        if st.barTex then
            local ts = St(st.barTex)
            ts.vertexBool, ts.vertexColor = nil, { r, g, b, a or 1 }
        end
    end
    -- SimpleStatusBarAPIDocumentation.lua:136-147: the bar's own fill texture (made at the first ask).
    function METHODS:GetStatusBarTexture()
        local st = St(self)
        if not st.barTex then
            st.barTex = CreateWidget("Texture", nil, self, { layer = "ARTWORK", level = 3 })
            W[st.barTex].isBarTex = true
        end
        return st.barTex
    end

    -- Per-type method tables, limited to the allowed names.
    local typeIndex = {}
    for t, names in pairs(TYPE_METHODS) do
        local m = {}
        for _, n in ipairs(names) do
            if allowedMethod[n] then
                m[n] = METHODS[n] or error("fakeclient: no implementation for " .. n)
            end
        end
        typeIndex[t] = m
    end
    c.typeMethods = typeIndex

    -- 0.32.0: the calls the game refuses on a protected frame in a fight when addon code makes
    -- them (documented IsProtectedFunction in Blizzard_APIDocumentationGenerated; SetAttribute is
    -- counted with them). On a frame that is protected or counts as protected, in a fight, the
    -- call does nothing and is kept in c.blocked ("Button:Hide"), as the game's "action blocked".
    -- The game's own show and hide (the unit watch) do not come through here. Nothing is
    -- wrapped until the first secure frame is made.
    local GUARDED = {}
    for _, n in ipairs(list([[Show Hide SetShown SetPoint ClearAllPoints SetAllPoints SetSize SetWidth SetHeight
        SetScale SetFrameLevel SetFrameStrata EnableMouse RegisterForClicks SetAttribute]])) do
        local inner = METHODS[n]
        GUARDED[n] = function(self, ...)
            local st = W[self]
            if world.inCombat and st and IS_FRAME[st.type] and (st.protected or CountsProtected(self)) then
                c.blocked[#c.blocked + 1] = { name = st.type .. ":" .. n, stack = debug.traceback("", 2) }
                return
            end
            return inner(self, ...)
        end
    end

    local meta = {}
    for t, m in pairs(typeIndex) do
        meta[t] = {
            __index = function(_, k)
                local f = m[k]
                if f ~= nil then
                    if secureFrames[1] and GUARDED[k] then return GUARDED[k] end
                    return f
                end
                if type(k) == "string" and k:match("^%u") then Miss("method", t .. ":" .. k) end
                return nil
            end,
            __tostring = function(w) return t .. "(" .. tostring(W[w] and W[w].name or "") .. ")" end,
        }
    end

    -- Inspection record: the state table, which also answers frame methods.
    local recordMeta = {
        __index = function(rec, k)
            local w = rawget(rec, "frame")
            local f = w and w[k]
            if type(f) == "function" then
                return function(r, ...) return f(rawget(r, "frame"), ...) end
            end
            return nil
        end,
    }

    CreateWidget = function(kind, name, parent, o)
        if parent ~= nil and not IsWidget(parent) then error("CreateFrame(): parent must be a frame", 3) end
        local w = setmetatable({}, meta[kind])
        local st = setmetatable({
            frame = w, type = kind, name = name, parent = parent,
            shown = true, alpha = 1, scale = 1, points = {}, scripts = {}, hooks = {}, events = {},
            children = {}, regions = {}, anims = {},
            level = (o and o.level) or (parent and W[parent].level and W[parent].level + 1) or 0,
            layer = o and o.layer, blizzard = o and o.blizzard or false,
            addonFile = (not (o and o.blizzard)) and CallerFile(4) or nil,
        }, recordMeta)
        W[w] = st
        if parent then
            local pst = W[parent]
            if IS_FRAME[kind] then pst.children[#pst.children + 1] = w
            elseif kind ~= "Alpha" and kind ~= "AnimationGroup" then pst.regions[#pst.regions + 1] = w end
        end
        if IS_FRAME[kind] then allFrames[#allFrames + 1] = w end
        if type(name) == "string" and env then rawset(env, name, w) end
        return w
    end
    c._createWidget = CreateWidget
    c._state = function(w) return W[w] end
    c._isWidget = IsWidget
    c._allFrames = function() return allFrames end
    c._eventOrder = function(_, event)
        local out = {}
        for i, f in ipairs(eventOrder[event] or {}) do out[i] = f end
        return out
    end
    c._animGroups = function()
        local out = {}
        for g in pairs(animGroups) do out[#out + 1] = W[g] end
        table.sort(out, function(a, b) return tostring(a.frame) < tostring(b.frame) end)
        return out
    end
    c._animDone = function(_, rec)
        animGroups[rec.frame] = nil
        if rec.toFinal then
            local target = rec.parent
            local last = rec.anims[#rec.anims]
            local to = last and W[last].toAlpha
            if target and to then W[target].alpha = to end
        end
        RunScript(rec.frame, "OnFinished", false)
    end

    -----------------------------------------------------------------------
    -- The game's global table
    -----------------------------------------------------------------------
    env = setmetatable({}, {
        __index = function(_, k)
            local v = STD[k]
            if v ~= nil then return v end
            Miss("global", k)
            return nil
        end,
    })
    env._G = env
    c.env = env
    -- 0.26.0 (H7): in the game a secret value keeps its own type: type() of a hidden number says
    -- "number", so a `type(v) == "number"` guard does not stop one (and the arithmetic after it
    -- then fails). The stand-in's secret is a table, so the addon's type() (only the one in the
    -- game's global table; this file and the test runners keep Lua's own) answers the type of
    -- the value the secret stands for.
    do
        local luaType = type
        rawset(env, "type", function(v)
            if v ~= nil and luaType(v) == "table" and getmetatable(v) == secretMeta then
                return luaType(c.secretValue[v])   -- c:secret(nil) stands for nothing: "nil"
            end
            return luaType(v)
        end)
    end

    local definedGlobals = {} -- functions this file installs (checked against the snapshot)
    local function Global(name, fn, side)
        if not snap.global[name] then
            error("fakeclient: global " .. name .. " is not in the API snapshot", 2)
        end
        if side then
            local inner = fn
            fn = function(...) Log(name, ...) return inner(...) end
        end
        rawset(env, name, fn)
        definedGlobals[name] = true
    end

    local function Namespace(ns, fns, side)
        local t = {}
        for k, fn in pairs(fns) do
            local full = ns .. "." .. k
            if snap.namespace[full] then
                if side and side[k] then
                    local inner = fn
                    t[k] = function(...) Log(full, ...) return inner(...) end
                else
                    t[k] = fn
                end
            end
        end
        rawset(env, ns, setmetatable(t, {
            __index = function(_, k) Miss("namespace", ns .. "." .. tostring(k)) return nil end,
            __newindex = function() error(ns .. " is read only in the stand-in", 2) end,
        }))
    end

    -- Blizzard frames and Lua-defined methods on them (each name must be in the snapshot).
    local function Blizz(kind, name, parent, o)
        o = o or {}
        o.blizzard = true
        local w = CreateWidget(kind, name, parent, o)
        return w
    end
    local function BlizzMethod(w, name, fn)
        if not allowedMethod[name] then error("fakeclient: Blizzard method " .. name .. " is not in the API snapshot", 2) end
        rawset(w, name, fn)
    end
    -- Mutating widget methods called on Blizzard frames go into c.calls.
    local function LogBlizzardMutations(w, label)
        local mt = getmetatable(w)
        local base = mt.__index
        setmetatable(w, {
            __index = function(t, k)
                local f = base(t, k)
                if type(f) == "function" and type(k) == "string"
                    and (k:match("^Set") or k:match("^Clear") or k:match("^Hook") or k == "Show" or k == "Hide") then
                    return function(self, ...) Log(label .. ":" .. k, ...) return f(self, ...) end
                end
                return f
            end,
            __tostring = mt.__tostring,
        })
    end
    c._logMutations = LogBlizzardMutations

    -----------------------------------------------------------------------
    -- Blizzard frames the addon touches
    -----------------------------------------------------------------------
    UIParent = Blizz("Frame", "UIParent", nil)
    W[UIParent].width, W[UIParent].height, W[UIParent].scale = UI_W / UI_SCALE, UI_H / UI_SCALE, UI_SCALE
    c.UIParent = UIParent
    -- 0.31.0 (§1): the player changes the UI scale: UIParent takes the new scale and size, then
    -- the game says so (UI_SCALE_CHANGED, UIManagerDocumentation.lua).
    function c:setUIScale(s)
        if type(s) ~= "number" or s <= 0 then error("fakeclient: c:setUIScale(): a scale above 0 expected", 2) end
        UI_SCALE = s
        W[UIParent].width, W[UIParent].height, W[UIParent].scale = UI_W / s, UI_H / s, s
        c.uiScale = s
        if c.snapshot.event.UI_SCALE_CHANGED then c:fire("UI_SCALE_CHANGED") end
    end
    c.uiScale = UI_SCALE

    local function FontObject(name, size, file)
        local f = CreateWidget("Font", name, nil, { blizzard = true })
        W[f].font = { file or "Fonts\\FRIZQT__.TTF", size, "" }
        return f
    end
    FontObject("GameFontNormal", 12)
    FontObject("GameFontHighlight", 12)
    FontObject("GameFontHighlightSmall", 10)
    FontObject("GameFontNormalLarge", 16)
    FontObject("GameFontHighlightLarge", 16)
    -- 0.30.0 (Tweaks.lua, reading text size): the three the addon changes, and two it must never touch.
    -- FontStyles.xml:46 (QuestFont inherits SystemFont_Med2), MailFrame.xml:1017. A test lists the
    -- names in world.fontUserScaled to play the game's own text-size setting taking one.
    FontObject("QuestFont", 13)
    FontObject("QuestFontNormalSmall", 11)
    FontObject("MailTextFontNormal", 14)
    FontObject("SystemFont_Med2", 13)
    FontObject("UserScaledFontBody", 14)

    -- World map (Blizzard_WorldMap / Blizzard_MapCanvas).
    local worldMap = Blizz("Frame", "WorldMapFrame", UIParent)
    worldMap:SetAllPoints(UIParent)
    W[worldMap].shown = false
    local scrollContainer = Blizz("Frame", nil, worldMap)
    scrollContainer:SetAllPoints(worldMap)
    local canvas = Blizz("Frame", nil, scrollContainer)
    canvas:SetSize(1002, 668)
    canvas:SetPoint("TOPLEFT", scrollContainer, "TOPLEFT", 0, 0)
    rawset(scrollContainer, "Child", canvas)
    rawset(worldMap, "ScrollContainer", scrollContainer)
    local blobPin = Blizz("Frame", nil, canvas)
    blobPin:SetAllPoints(canvas)
    local pinLevels = setmetatable({}, { __index = function(_, k) Miss("method", "PinFrameLevelsManager:" .. tostring(k)) end })
    rawset(pinLevels, "GetValidFrameLevel", function(_, kind, index)
        -- MapCanvas_PinFrameLevelsManager.lua: startLevel + (index - 1); quest pings sit around 2400.
        local start = (kind == "PIN_FRAME_LEVEL_QUEST_PING") and 2400 or 2000
        return start + (index or 1) - 1
    end)
    BlizzMethod(worldMap, "GetCanvas", function() return canvas end)
    BlizzMethod(worldMap, "GetMapID", function() return world.worldMapID or world.player.map end)
    BlizzMethod(worldMap, "EnumeratePinsByTemplate", function(_, template)
        if template == "QuestBlobPinTemplate" then return pairs({ [blobPin] = true }) end
        return function() end
    end)
    BlizzMethod(worldMap, "GetPinFrameLevelsManager", function() return pinLevels end)
    BlizzMethod(worldMap, "OnMapChanged", function() end)
    BlizzMethod(worldMap, "OnCanvasScaleChanged", function() end)
    -- The map's border with its book icon (Blizzard_WorldMap.xml:85, a portrait frame,
    -- strata HIGH; PortraitFrame.lua:34 GetPortrait). Full screen hides the book
    -- (Blizzard_WorldMap.lua:62-65, SetPortraitShown(false)).
    -- Its pieces sit well above it (SharedUIPanelTemplates.xml:381, :574;
    -- PortraitFrame.lua:110-115): the ring art (NineSlice) at +500, the book's
    -- container at +400, title and close button at +510.
    local border = Blizz("Frame", nil, worldMap)
    border:SetAllPoints(worldMap)
    border:SetFrameStrata("HIGH")
    border:SetFrameLevel(20)
    local nineSlice = Blizz("Frame", nil, border)
    nineSlice:SetAllPoints(border)
    nineSlice:SetFrameLevel(520)
    local container = Blizz("Frame", nil, border)
    container:SetSize(1, 1)
    container:SetPoint("TOPLEFT", border, "TOPLEFT", 0, 0)
    container:SetFrameLevel(420)
    local title = Blizz("Frame", nil, border)
    title:SetFrameLevel(530)
    local portrait = container:CreateTexture(nil, "OVERLAY")
    portrait:SetSize(60, 60)
    portrait:SetPoint("TOPLEFT", border, "TOPLEFT", -5, 7)
    BlizzMethod(border, "GetPortrait", function() return portrait end)
    rawset(border, "NineSlice", nineSlice)
    rawset(border, "PortraitContainer", container)
    rawset(border, "TitleContainer", title)
    local close = Blizz("Button", nil, border)
    close:SetFrameLevel(530)
    rawset(border, "CloseButton", close)
    rawset(worldMap, "BorderFrame", border)
    -- WorldMapMixin:Maximize / Minimize, in the game's order: the announcement
    -- comes before the book is hidden or shown again.
    BlizzMethod(worldMap, "Maximize", function()
        c:triggerRegistry("WorldMapMaximized")
        portrait:Hide()
    end)
    BlizzMethod(worldMap, "Minimize", function()
        c:triggerRegistry("WorldMapMinimized")
        portrait:Show()
    end)
    c.worldMap, c.worldMapCanvas, c.blobPin = worldMap, canvas, blobPin
    c.worldMapBorder, c.worldMapPortrait = border, portrait
    LogBlizzardMutations(blobPin, "QuestBlobPin")

    -- Minimap (Blizzard_Minimap/Mainline/Minimap.xml: 198 x 198 in MinimapCluster).
    local cluster = Blizz("Frame", "MinimapCluster", UIParent)
    cluster:SetSize(230, 230)
    cluster:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", 0, 0)
    local minimap = Blizz("Minimap", "Minimap", cluster)
    minimap:SetSize(198, 198)
    minimap:SetPoint("CENTER", cluster, "CENTER", 0, 0)
    W[minimap].level = 2
    c.minimap = minimap
    -- The gold ring (Mainline/Minimap.xml:101-125): MinimapBackdrop on the map, holding
    -- MinimapCompassTextureUnderlay (shown by the game only with the map rotating) and
    -- MinimapCompassTexture. MinimapCluster:UpdateMinimapConfig (Camelot/Minimap.lua:31-58)
    -- redraws them; the stand-in's version shows the ring again, so a test can see whether
    -- the addon hides it once more. A plain function on the frame, so hooksecurefunc works on it.
    local backdrop = Blizz("Frame", "MinimapBackdrop", minimap)
    backdrop:SetSize(215, 226)
    backdrop:SetPoint("CENTER", minimap, "CENTER", 0, 0)
    local compassUnder = Blizz("Texture", "MinimapCompassTextureUnderlay", backdrop)
    W[compassUnder].shown = false
    local compass = Blizz("Texture", "MinimapCompassTexture", backdrop)
    LogBlizzardMutations(compass, "MinimapCompassTexture")
    rawset(cluster, "UpdateMinimapConfig", function()
        Log("MinimapCluster:UpdateMinimapConfig")
        compass:Show()
        if world.rotateMinimap then compassUnder:Show() else compassUnder:Hide() end
    end)
    -- The two map buttons beside the place name: the tracking (magnifier) frame
    -- (Mainline/Minimap.xml:25-44, MinimapCluster.Tracking) and the calendar button
    -- (Mainline/GameTime.xml:3, GameTimeFrame), and the addon-count badge anchored under the
    -- calendar button (Camelot/AddonCompartment.xml:3-12; AddonCompartmentFrame, made below).
    local tracking = Blizz("Frame", nil, cluster)
    tracking:SetSize(17, 17)
    rawset(cluster, "Tracking", tracking)
    LogBlizzardMutations(tracking, "MinimapCluster.Tracking")
    local gameTime = Blizz("Button", "GameTimeFrame", cluster)
    gameTime:SetSize(23, 23)
    LogBlizzardMutations(gameTime, "GameTimeFrame")

    -- The combined bag (Blizzard_UIPanels_Game/Mainline/ContainerFrame.xml), hidden until opened.
    local bag = Blizz("Frame", "ContainerFrameCombinedBags", UIParent)
    bag:SetSize(388, 420)
    W[bag].shown = false
    c.bagFrame = bag
    LogBlizzardMutations(bag, "ContainerFrameCombinedBags")

    local merchant = Blizz("Frame", "MerchantFrame", UIParent)
    W[merchant].shown = false
    local trade = Blizz("Frame", "TradeFrame", UIParent)
    W[trade].shown = false
    -- The bank window (Blizzard_UIPanels_Game/Camelot/BankFrame.xml), hidden until c:openBank().
    local bank = Blizz("Frame", "BankFrame", UIParent)
    W[bank].shown = false
    local editMode = Blizz("Frame", "EditModeManagerFrame", UIParent)
    W[editMode].shown = false
    BlizzMethod(editMode, "IsEditModeActive", function() return world.editMode and true or false end)
    -- EditModeManager.lua:216-218: true once UpdateLayoutInfo ran (EDIT_MODE_LAYOUTS_UPDATED).
    BlizzMethod(editMode, "IsInitialized", function() return world.editModeReady ~= false end)
    local compartment = Blizz("Frame", "AddonCompartmentFrame", UIParent)
    LogBlizzardMutations(compartment, "AddonCompartmentFrame")
    -- Blizzard_GamepadActionBars/MainActionBarFrame.xml (that addon loads on this client whatever
    -- the input style: DefaultState enabled, AllowLoadGameType camelot).
    local gamepadBar = Blizz("Frame", "GamepadMainActionBarFrame", UIParent)
    gamepadBar:SetSize(656, 202)
    gamepadBar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 0)
    -- Its PageUnit (ActionBarTemplates.xml GamepadActionBarPageUnitTemplate, 656 x 202) with the
    -- four 50 x 50 bar anchors, CENTER on PageUnit at these offsets, each with a Bar anchored CENTER
    -- on it. Children are reached by key (parentKey) and kept in c.barParts[frame], so that any
    -- key the addon writes on these Blizzard frames is a new key: __newindex records it as an error.
    -- The moving methods are logged as "GamepadBar.<path>:<Method>" and raise in combat (they hold
    -- protected spell buttons); reading methods are logged too.
    c.barParts = {}
    local BAR_LOGGED = { GetPoint = true, GetNumPoints = true, SetPoint = true, ClearAllPoints = true,
        SetScale = true, GetScale = true, SetAllPoints = true, SetAlpha = true, GetAlpha = true }
    local BAR_MOVES = { SetPoint = true, ClearAllPoints = true, SetScale = true, SetAllPoints = true }
    local function GuardBarFrame(w, label)
        local base = getmetatable(w).__index
        local parts = {}
        c.barParts[w] = parts
        setmetatable(w, {
            __index = function(t, k)
                local part = parts[k]
                if part ~= nil then return part end
                local f = base(t, k)
                if type(f) == "function" and BAR_LOGGED[k] then
                    return function(self, ...)
                        Log(label .. ":" .. k, ...)
                        if BAR_MOVES[k] and world.inCombat then
                            error(label .. ":" .. k .. "(): blocked in combat (protected frame)", 2)
                        end
                        if k == "SetAlpha" and world.barAlphaBlocked and world.inCombat then
                            c:fire("ADDON_ACTION_BLOCKED", c.opts.addonName or "PocketEssentials", "SetAlpha()")
                            return
                        end
                        return f(self, ...)
                    end
                end
                return f
            end,
            __newindex = function(_, k)
                Record(label, "the addon wrote the key " .. tostring(k) .. " on a Blizzard frame")
                error("the stand-in's " .. label .. " takes no new key (" .. tostring(k) .. ")", 2)
            end,
            __tostring = getmetatable(w).__tostring,
        })
        return base
    end
    local pageUnit = Blizz("Frame", nil, gamepadBar) -- reached by key only, as the addon does
    pageUnit:SetSize(656, 202)
    pageUnit:SetPoint("BOTTOM", gamepadBar, "BOTTOM", 0, 0)
    local raw = {}            -- [frame] = the frame's own (unlogged) method lookup
    local anchorStart = {}    -- [anchor] = its first point, as the template sets it
    local ANCHORS = { { "TopCenteredAnchor", 0, 58 }, { "LeftCenteredAnchor", -195, 0 },
        { "RightCenteredAnchor", 195, 0 }, { "BottomCenteredAnchor", 0, -58 } }
    local anchorFrames = {}
    for _, a in ipairs(ANCHORS) do
        local anchor = Blizz("Frame", nil, pageUnit)
        anchor:SetSize(50, 50)
        anchor:SetPoint("CENTER", pageUnit, "CENTER", a[2], a[3])
        anchorStart[anchor] = { a[2], a[3] }
        local bar = Blizz("Frame", nil, anchor)
        bar:SetSize(208, 68)
        bar:SetPoint("CENTER", anchor, "CENTER", 0, 0)
        anchorFrames[a[1]] = anchor
        raw[bar] = GuardBarFrame(bar, "GamepadBar." .. a[1] .. ".Bar")
        raw[anchor] = GuardBarFrame(anchor, "GamepadBar." .. a[1])
        c.barParts[anchor].Bar = bar
    end
    -- PageUnit.lua:271-290: InitializeCompactLayout keeps the Top, Left and Right anchors' template
    -- points in self.anchorPoints[anchor] = { { point, relativeTo, relativePoint, x, y }, ... }.
    local anchorPoints = {}
    for _, key in ipairs({ "TopCenteredAnchor", "LeftCenteredAnchor", "RightCenteredAnchor" }) do
        local anchor = anchorFrames[key]
        anchorPoints[anchor] = { { point = "CENTER", relativeTo = pageUnit, relativePoint = "CENTER",
            x = anchorStart[anchor][1], y = anchorStart[anchor][2] } }
    end
    -- PageUnit.lua:292-315: with the gamepad bar's useCompactLayout (Edit Mode's Compact setting,
    -- MainActionBarFrame.lua) on, the three anchors take all points of the bottom anchor; off, they
    -- go back to anchorPoints. Blizzard code: not logged, and allowed in combat.
    BlizzMethod(pageUnit, "RefreshCompactLayout", function(self)
        local compact = c.barParts[gamepadBar].useCompactLayout
        local parts = c.barParts[pageUnit]
        for _, key in ipairs({ "TopCenteredAnchor", "LeftCenteredAnchor", "RightCenteredAnchor" }) do
            local anchor = anchorFrames[key]
            local get = raw[anchor]
            if compact then
                get(anchor, "SetAllPoints")(anchor, anchorFrames.BottomCenteredAnchor)
            else
                get(anchor, "ClearAllPoints")(anchor)
                for _, p in ipairs((parts.anchorPoints or {})[anchor] or {}) do
                    get(anchor, "SetPoint")(anchor, p.point, p.relativeTo, p.relativePoint, p.x, p.y)
                end
            end
        end
    end)
    GuardBarFrame(pageUnit, "GamepadBar.PageUnit")
    for k, anchor in pairs(anchorFrames) do c.barParts[pageUnit][k] = anchor end
    -- MainActionBarFrame.xml:94, 104: the two sub-menu buttons (hidden until a class or pet uses them).
    for _, key in ipairs({ "LeftClassAction", "RightClassAction" }) do
        local b = Blizz("Button", nil, pageUnit)
        b:SetSize(40, 40)
        b:SetPoint("CENTER", anchorFrames.BottomCenteredAnchor, "CENTER", key == "LeftClassAction" and -138 or 138, -50)
        W[b].shown = false
        c.barParts[pageUnit][key] = b
    end
    -- ActionBar.lua:8-17: each bar's eight spell buttons, bar.actionButtons (1-4 the d-pad group,
    -- 5-8 the face buttons). Each has its action slot (.action, ActionButton.lua:545) and its
    -- controller-button picture (.ButtonIcon, InputIconTextureFrameTemplate: .mappedButtonKey and a
    -- .NormalTexture holding the picture's atlas, InputIconTexture.lua:607-613).
    --
    -- 0.13.0 face pictures: each button also carries the regions the game draws on: icon and
    -- Count (Blizzard_ActionBar/Mainline/ActionButtonTemplate.xml:23, 92), SpecialActionIcon and
    -- RangeIndicator (Blizzard_GamepadActionBars/ActionBarButton.xml:7, 78), and GetChecked
    -- (SimpleCheckboxAPIDocumentation.lua:10), UpdateAction and UpdateState (ActionButton.lua:539,
    -- 715). UpdateAction does what the game's Update does with world.actions[button.action]: the
    -- icon's texture and Show / Hide (ActionButton.lua:574, 633-635), its usable colour (:721-734:
    -- 1,1,1; .5,.5,1 with a.noMana; .4,.4,.4 with a.usable == false) and the Count text (:852-854).
    -- GetChecked reads world.actions[slot].checked. The main bar's four face buttons hold no spell
    -- (ActionBarButton.lua:871-878): their icon is hidden and SpecialActionIcon shows the game's
    -- picture (MainActionBarFrame.lua:423-628). Their .action stays 5-8 here (the probe's tests
    -- count those slots); the game's is 0. Every bar has GetActionButtonByIndex (ActionBar.lua:296).
    local PROMPT_KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }
    local SPECIAL = { [5] = { texture = "Interface\\Cursor\\Interact" }, [6] = { atlas = "crosshair_unableinspect_32" },
        [7] = { atlas = "128-redbutton-exit" }, [8] = { atlas = "gamepad-ability-icon-jump" } }
    local buttonInfo = {}   -- [button] = { base = its slot on page 1, reserved =, pet = }
    world.page = 1
    local function ShowAction(b)
        local info = buttonInfo[b]
        local icon, count = rawget(b, "icon"), rawget(b, "Count")
        if info.reserved then
            icon:Hide()
            count:SetText("")
            return
        end
        local a = type(b.action) == "number" and world.actions[b.action] or nil
        if a and a.texture then
            icon:SetTexture(a.texture)
            if a.usable == false then icon:SetVertexColor(0.4, 0.4, 0.4)
            elseif a.noMana then icon:SetVertexColor(0.5, 0.5, 1)
            else icon:SetVertexColor(1, 1, 1) end
            icon:Show()
        else
            icon:Hide()
        end
        count:SetText(a and a.count or "")
    end
    local function MakeButton(bar, i, slot, opts)
        local b = Blizz("Button", nil, bar)
        b:SetSize(46, 46)
        b:SetPoint("CENTER", bar, "CENTER", (i - 4.5) * 24, 0)
        if slot then rawset(b, "action", slot) end
        local prompt = Blizz("Frame", nil, b)
        prompt:SetSize(20, 20)
        local tex = prompt:CreateTexture(nil, "ARTWORK")
        tex:SetAtlas("gamepad-" .. string.lower(world.iconSet) .. "-" .. PROMPT_KEYS[i])
        rawset(prompt, "mappedButtonKey", PROMPT_KEYS[i])
        rawset(prompt, "NormalTexture", tex)
        rawset(b, "ButtonIcon", prompt)
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints(b)
        rawset(b, "icon", icon)
        local count = b:CreateFontString(nil, "OVERLAY")
        count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
        rawset(b, "Count", count)
        local range = b:CreateFontString(nil, "OVERLAY")
        range:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
        range:Hide()
        rawset(b, "RangeIndicator", range)
        local special = b:CreateTexture(nil, "BACKGROUND")
        special:SetAllPoints(b)
        special:Hide()
        rawset(b, "SpecialActionIcon", special)
        buttonInfo[b] = { base = slot, reserved = opts.reserved, pet = opts.pet }
        if opts.reserved then
            local sp = SPECIAL[i]
            if sp.atlas then special:SetAtlas(sp.atlas) else special:SetTexture(sp.texture) end
            special:Show()
        end
        BlizzMethod(b, "GetChecked", function(self)
            local a = type(self.action) == "number" and world.actions[self.action] or nil
            return (a and a.checked) and true or false
        end)
        if not opts.pet then -- pet buttons (PetActionButtonMixin) have neither
            BlizzMethod(b, "UpdateAction", function(self) ShowAction(self) end)
            BlizzMethod(b, "UpdateState", function() end)
        end
        ShowAction(b)
        return b
    end
    local function GiveButtons(bar, list)
        c.barParts[bar].actionButtons = list
        BlizzMethod(bar, "GetActionButtonByIndex", function(_, n) return list[n] end)
    end
    c.barButtons = {}
    for n, a in ipairs(ANCHORS) do
        local bar = c.barParts[anchorFrames[a[1]]].Bar
        local list = {}
        for i = 1, 8 do list[i] = MakeButton(bar, i, (n - 1) * 8 + i, { reserved = n == 1 and i >= 5 }) end
        GiveButtons(bar, list)
        c.barButtons[a[1]] = list
    end
    -- The stance and possess bars (PageUnit.lua:115-116), on the top anchor and hidden until the
    -- game swaps one in (c:showOverrideBar below); stance slots 201-208, possess buttons are pet
    -- buttons with no action slot (PossessBar.lua:61-64, ActionBarTemplates.xml:375-386).
    -- PageUnit.actionBars (PageUnit.lua:108-121) holds the six; c:addTargetingBars() adds the two
    -- targeting bars (the code says they may be missing: PageUnit.lua:136-149).
    local actionBars = {
        topBar = c.barParts[anchorFrames.TopCenteredAnchor].Bar, leftBar = c.barParts[anchorFrames.LeftCenteredAnchor].Bar,
        rightBar = c.barParts[anchorFrames.RightCenteredAnchor].Bar, bottomBar = c.barParts[anchorFrames.BottomCenteredAnchor].Bar,
    }
    c.actionBars = actionBars
    local function MakeOverride(parent, label, slotBase)
        local bar = Blizz("Frame", nil, parent)
        bar:SetSize(208, 68)
        bar:SetPoint("CENTER", parent, "CENTER", 0, 0)
        W[bar].shown = false
        local list = {}
        for i = 1, 8 do list[i] = MakeButton(bar, i, slotBase and (slotBase + i), { pet = slotBase == nil }) end
        raw[bar] = GuardBarFrame(bar, label)
        GiveButtons(bar, list)
        return bar
    end
    do
        local top = anchorFrames.TopCenteredAnchor
        actionBars.stanceBar = MakeOverride(top, "GamepadBar.TopCenteredAnchor.StanceBar", 200)
        actionBars.possessBar = MakeOverride(top, "GamepadBar.TopCenteredAnchor.PossessBar", nil)
        c.barParts[top].StanceBar = actionBars.stanceBar
        c.barParts[top].PossessBar = actionBars.possessBar
    end
    c.barParts[pageUnit].actionBars = actionBars
    -- A frame's new parent, as SetParent does (the stand-in's widgets have no SetParent method).
    local function Reparent(w, parent)
        local st = W[w]
        local old = st.parent
        if old == parent then return end
        local before = IsVisible(w)
        if old then
            local list = W[old].children
            for i = #list, 1, -1 do if list[i] == w then table.remove(list, i) end end
        end
        st.parent = parent
        local plist = W[parent].children
        plist[#plist + 1] = w
        local after = IsVisible(w)
        if before ~= after then VisibilityChanged(w, after) end
    end
    -- The active bar (PageUnit.lua:527-544, 705-707): one callback per name, called as fn(name)
    -- (CallbackRegistry.lua:111-139, 207-211) on every trigger check, changed or not.
    -- world.activeBarError: GetActiveBar raises.
    world.activeBar = actionBars.topBar
    local activeCallbacks = {}
    BlizzMethod(pageUnit, "RegisterActiveActionBarUpdatedCallback", function(_, fn, owner)
        if type(fn) ~= "function" then error("CallbackRegistryMixin::RegisterCallback 'func' requires function type.", 2) end
        if type(owner) == "number" then error("CallbackRegistryMixin:RegisterCallback 'owner' as number is reserved internally.", 2) end
        activeCallbacks[owner == nil and {} or owner] = fn
    end)
    BlizzMethod(pageUnit, "GetActiveBar", function()
        if world.activeBarError then error("GetActiveBar failed", 2) end
        return world.activeBar
    end)
    -- SetCurrentPage (PageUnit.lua:420): every button gets the page's slot (here base + 100 per page)
    -- and runs UpdateAction (ActionBar.lua:242-250, ActionBarButton.lua:1093-1105).
    BlizzMethod(pageUnit, "SetCurrentPage", function(_, n)
        world.page = n
        for b, info in pairs(buttonInfo) do
            if info.base then rawset(b, "action", info.base + (n - 1) * 100) end
            if not info.pet then b:UpdateAction() end
        end
    end)
    -- Test helpers for the face pictures (instance functions, as they need the model's insides).
    -- c:setActiveBar(bar)          the game names a bar active and calls every callback
    -- c:pressTriggers(lt, rt)      PageUnit.lua:546-599: LT beats RT, both bring the LT+RT bar,
    --                              none the main bar; a shown override bar in that anchor wins
    -- c:showOverrideBar(key, anchorKey) / c:hideOverrideBar(key)
    --                              GamepadOverrideBarMixin.lua:59-114: the bar moves to that anchor,
    --                              the anchor's own bar hides, the triggers are checked again
    -- c:addTargetingBars()         FriendlyTargetingActionBar and HostileTargetingActionBar on the
    --                              top anchor, hidden (PageUnit.lua:118-149)
    -- c:setPage(n), c:setAction(slot, fields) (ACTIONBAR_SLOT_CHANGED: UpdateAction, ActionButton.lua:981-984),
    -- c:setRange(button, checksRange, inRange) (ActionBarButton.lua:533-564),
    -- c:spellAlert(button, on) (ActionButtonSpellAlertManager ShowAlert / HideAlert)
    local OVERRIDE_KEYS = { "friendlyTargetingBar", "hostileTargetingBar", "shortcutsBar", "possessBar", "stanceBar" }
    -- PageUnit.lua:527-540: SetActiveActionBar keeps the bar and sends the event to the callbacks.
    -- Set directly, not through BlizzMethod: since 0.20.0 the addon does not name this method
    -- (its hook on it is gone), so it is not in the API snapshot; the game still has it, and the
    -- tests check that it is never hooked.
    rawset(pageUnit, "SetActiveActionBar", function(_, bar)
        world.activeBar = bar
        for owner, fn in pairs(activeCallbacks) do Protect("active bar callback", fn, owner) end
    end)
    function c:setActiveBar(bar)
        Protect("SetActiveActionBar", function() c.barParts[gamepadBar].PageUnit:SetActiveActionBar(bar) end)
    end
    world.triggers = { false, false }
    function c:pressTriggers(lt, rt)
        world.triggers = { lt and true or false, rt and true or false }
        local function pick(bar)
            for _, key in ipairs(OVERRIDE_KEYS) do
                local o = actionBars[key]
                if o and W[o].shown and W[o].parent == W[bar].parent then return o end
            end
            return bar
        end
        local target
        if rt then target = pick(actionBars.rightBar) end
        if lt then target = pick(actionBars.leftBar) end
        if lt and rt then target = pick(actionBars.bottomBar) end
        if not target then target = pick(actionBars.topBar) end
        self:setActiveBar(target)
    end
    function c:showOverrideBar(key, anchorKey)
        local bar, anchor = actionBars[key], anchorFrames[anchorKey]
        Reparent(bar, anchor)
        raw[bar](bar, "ClearAllPoints")(bar)
        raw[bar](bar, "SetPoint")(bar, "CENTER", anchor, "CENTER", 0, 0)
        SetShownState(c.barParts[anchor].Bar, false)
        SetShownState(bar, true)
        self:pressTriggers(world.triggers[1], world.triggers[2])
    end
    function c:hideOverrideBar(key)
        local bar = actionBars[key]
        SetShownState(bar, false)
        local own = c.barParts[W[bar].parent] and c.barParts[W[bar].parent].Bar
        if own then SetShownState(own, true) end
        self:pressTriggers(world.triggers[1], world.triggers[2])
    end
    function c:addTargetingBars()
        local top = anchorFrames.TopCenteredAnchor
        for _, t in ipairs({ { "FriendlyTargetingActionBar", "friendlyTargetingBar", 300 },
            { "HostileTargetingActionBar", "hostileTargetingBar", 310 } }) do
            local bar = MakeOverride(top, "GamepadBar.PageUnit." .. t[1], t[3])
            c.barParts[pageUnit][t[1]] = bar
            actionBars[t[2]] = bar
        end
    end
    -- 0.17.0: the game's player and pet frames, and all three unit frames guarded as Edit Mode
    -- systems (PlayerFrame.xml:14, PetFrame.xml:11, TargetFrame.xml:549). A test calls this in its
    -- setup; without it the stand-in has only the plain target frame above (the probe's tests
    -- count on a missing player frame). On a guarded frame:
    --   * SetAlpha and GetAlpha are logged as "<Name>:SetAlpha" / ":GetAlpha"; SetAlpha in a fight
    --     is refused and kept in c.blocked (nothing of the game's may be changed in a fight);
    --   * SetScale, SetPoint, ClearAllPoints, SetShown and Hide are Lua of the game's on such a
    --     frame (EditModeSystemTemplates.lua:11-18, 33-36): a call is recorded as an error;
    --   * a key written on it is recorded as an error and raises.
    -- The pet frame is on UIParent, as Edit Mode puts it once it has a spot (:335-343).
    function c:addUnitFrames()
        local EDIT_MODE_LUA = { SetScale = true, SetPoint = true, ClearAllPoints = true, SetShown = true, Hide = true }
        local function GuardUnitFrame(w, label)
            local mt = getmetatable(w)
            local base = mt.__index
            setmetatable(w, {
                __index = function(t, k)
                    local f = base(t, k)
                    if type(f) ~= "function" then return f end
                    if EDIT_MODE_LUA[k] then
                        return function(self, ...)
                            Record(label, "the addon called " .. k .. " on an Edit Mode system frame, where it is the game's Lua")
                            return f(self, ...)
                        end
                    end
                    if k == "SetAlpha" or k == "GetAlpha" then
                        return function(self, ...)
                            Log(label .. ":" .. k, ...)
                            if k == "SetAlpha" and world.inCombat then
                                c.blocked[#c.blocked + 1] = { name = label .. ":SetAlpha", stack = debug.traceback("", 2) }
                                return
                            end
                            return f(self, ...)
                        end
                    end
                    return f
                end,
                __newindex = function(_, k)
                    Record(label, "the addon wrote the key " .. tostring(k) .. " on a Blizzard frame")
                    error("the stand-in's " .. label .. " takes no new key (" .. tostring(k) .. ")", 2)
                end,
                __tostring = mt.__tostring,
            })
        end
        local player = Blizz("Button", "PlayerFrame", UIParent)
        player:SetSize(232, 100)
        player:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOM", -395, 56)
        local pet = Blizz("Button", "PetFrame", UIParent)
        pet:SetSize(120, 49)
        pet:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOM", -395, 181)
        -- 0.24.0: the box under the player frame and the game's totem buttons in it
        -- (PlayerFrame.xml:477-483: TOP on the player frame's BOTTOM at 30, 25, fixedWidth 160,
        -- minimumHeight 1, PlayerFrameTemplates.xml:12-31). A shown TotemFrame goes into the box's
        -- bottom row, which is laid out left to right from the box's top left
        -- (ManagedFrameSystem.lua:46-50; LayoutFrame.lua:368-430). TotemFrame (TotemFrame.xml:56-63,
        -- a HorizontalLayoutFrame: leftPadding 15, topPadding -2, spacing -6) is then
        -- 15 + 37 n - 6 (n - 1) wide and 37 - 2 tall for n totems, its buttons (37 by 37, they
        -- take taps, TotemFrame.xml:3-4) each 31 on from the last and 2 above its top; with no
        -- totem it is hidden and has no place (RemoveManagedFrame clears its points). The game's
        -- TotemFrame lays itself out on PLAYER_TOTEM_UPDATE, before any addon's frame hears it.
        local container = Blizz("Frame", "PlayerBottomManagedFrameContainer", player)
        container:SetSize(160, 1)
        container:SetPoint("TOP", player, "BOTTOM", 30, 25)
        local totemFrame = Blizz("Frame", "TotemFrame", container)
        W[totemFrame].shown = false
        local buttons = {}
        for i = 1, 4 do
            local b = Blizz("Button", nil, totemFrame)
            b:SetSize(37, 37)
            W[b].mouse, W[b].shown = true, false
            buttons[i] = b
        end
        c.totemButtons = buttons
        function c:layoutTotems()
            local n = 0
            for slot = 1, 4 do
                local b = buttons[slot]
                if world.totems[slot] then
                    n = n + 1
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", totemFrame, "TOPLEFT", 15 + (n - 1) * 31, 2)
                    W[b].shown = true
                else
                    W[b].shown = false
                end
            end
            totemFrame:ClearAllPoints()
            if n == 0 then
                W[totemFrame].shown = false
                container:SetHeight(1)
                return 0
            end
            totemFrame:SetSize(15 + 37 * n - 6 * (n - 1), 35)
            totemFrame:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
            W[totemFrame].shown = true
            container:SetHeight(35)
            return n
        end
        if snap.event.PLAYER_TOTEM_UPDATE then
            totemFrame:RegisterEvent("PLAYER_TOTEM_UPDATE")
            totemFrame:SetScript("OnEvent", function() c:layoutTotems() end)
        end
        -- 0.25.0: the game's party frames (Blizzard_UnitFrame/Shared/PartyFrame.xml:3, a LOW Edit Mode
        -- system on UIParent, anchored TOPLEFT), here at the preset's spot under the top left corner.
        -- They grow with their members (a VerticalLayoutFrame); a test sets their height.
        local party = Blizz("Frame", "PartyFrame", UIParent)
        party:SetSize(144, 90)
        party:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30, -170)
        GuardUnitFrame(player, "PlayerFrame")
        GuardUnitFrame(pet, "PetFrame")
        GuardUnitFrame(party, "PartyFrame")
        local target = rawget(env, "TargetFrame")
        if target then GuardUnitFrame(target, "TargetFrame") end
        return player, pet, target
    end
    -- The map's pieces as this client builds them, for the square map (MapLook.lua). Without
    -- this call the stand-in's map is the Minimap widget alone, straight on MinimapCluster.
    --   * MinimapCluster placed the way our Edit Mode layout places it: BOTTOM on the screen's
    --     BOTTOM at o.x, o.y (default -10, 0, the square's spot). It is an Edit Mode system:
    --     SetScale, SetPoint, ClearAllPoints, SetShown and Hide are Lua of the game's on it
    --     (EditModeSystemTemplates.lua:11-18, 33-36), so such a call from the addon is recorded
    --     as an error, and so is a key written on it.
    --   * MinimapCluster.MinimapContainer, the map's frame (Blizzard_Minimap/Mainline/Minimap.xml:47-56),
    --     253 by 253 (the probe's measure) at scale o.scale (default 1, Edit Mode Size 100%),
    --     the Minimap widget at its centre. MinimapCluster:SetHeaderUnderneath anchors it the
    --     way the game does with the strip underneath (Camelot/Minimap.lua:68-77): BOTTOM on
    --     the cluster's BOTTOM at 10 / scale, 30 / scale. A plain function on the frame, so
    --     hooksecurefunc works on it; a test calls it to stand for Edit Mode applying a setting.
    --   * MinimapCluster.ZoneTextButton, the strip (152 by 23, BOTTOM -1, 8), and the clock on
    --     it, TimeManagerClockButton (Blizzard_TimeManager.xml:178-203, Camelot overrides 5-7).
    --   * MinimapContainer.PlayerCoords, the game's coordinates text, 90 by 10, 18 under the
    --     map (Mainline/Minimap.xml:287-301).
    --   * the day and night mark (MinimapCluster.DielFrame, Camelot/Diel.lua:18-28), the mail
    --     mark (MinimapCluster.IndicatorFrame) and the two zoom buttons (Minimap.ZoomIn, ZoomOut).
    -- Mutating calls on the strip, the clock, the map's frame and the coordinates go into
    -- c.calls. Returns { cluster, box, strip, clock, coords }.
    -- 0.25.0 (row b25Raid): the game's controller hint box, a plain frame on UIParent, TOPLEFT 5, -5
    -- (Blizzard_Gamepad/UI/PersistentInputLegend/GamepadPersistentInputLegend.xml:38-42). A test calls
    -- this in its setup; without it the stand-in has no such frame. Its moves go into c.calls.
    function c:addHintBox()
        local legend = Blizz("Frame", "GamepadPersistentInputLegend", UIParent)
        legend:SetSize(10, 10)
        legend:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 5, -5)
        LogBlizzardMutations(legend, "GamepadPersistentInputLegend")
        return legend
    end
    function c:addMapParts(o)
        o = o or {}
        local scale = o.scale or 1
        cluster:ClearAllPoints()
        cluster:SetPoint("BOTTOM", UIParent, "BOTTOM", o.x or -10, o.y or 0)
        local box = Blizz("Frame", nil, cluster)
        box:SetSize(253, 253)
        box:SetScale(scale)
        rawset(cluster, "MinimapContainer", box)
        local cst, bst = W[cluster], W[box]
        for i = #cst.children, 1, -1 do
            if cst.children[i] == minimap then table.remove(cst.children, i) end
        end
        W[minimap].parent = box
        bst.children[#bst.children + 1] = minimap
        minimap:ClearAllPoints()
        minimap:SetPoint("CENTER", box, "CENTER", 0, 0)
        local function Underneath()
            local s = box:GetScale()
            box:ClearAllPoints()
            box:SetPoint("BOTTOM", cluster, "BOTTOM", 10 / s, 30 / s)
        end
        Underneath()
        rawset(cluster, "SetHeaderUnderneath", function(_, under)
            Log("MinimapCluster:SetHeaderUnderneath", under)
            Underneath()
        end)
        local strip = Blizz("Button", nil, cluster)
        strip:SetSize(152, 23)
        strip:SetPoint("BOTTOM", cluster, "BOTTOM", -1, 8)
        rawset(cluster, "ZoneTextButton", strip)
        local clock = Blizz("Button", "TimeManagerClockButton", cluster)
        clock:SetSize(40, 16)
        clock:SetPoint("RIGHT", strip, "RIGHT", -3, -1)
        local coords = Blizz("Frame", nil, box)
        coords:SetSize(90, 10)
        coords:SetPoint("BOTTOM", minimap, "BOTTOM", 0, -18)
        rawset(box, "PlayerCoords", coords)
        local diel = Blizz("Frame", nil, box)
        diel:SetSize(42, 42)
        diel:SetScale(1 / scale)
        diel:SetPoint("CENTER", box, "CENTER", 55 * scale, 86 * scale)
        rawset(cluster, "DielFrame", diel)
        local mail = Blizz("Frame", nil, cluster)
        mail:SetSize(32, 24)
        mail:SetPoint("BOTTOMLEFT", strip, "TOPLEFT", 0, 0)
        rawset(cluster, "IndicatorFrame", mail)
        -- The holder for the controller's buttons: empty, under the strip (M/Mainline/Minimap.xml:304-309).
        local holder = Blizz("Frame", nil, cluster)
        holder:SetSize(10, 10)
        holder:SetPoint("TOP", strip, "BOTTOM", 0, -2)
        rawset(cluster, "GamepadButtons", holder)
        local zoomIn = Blizz("Button", nil, minimap)
        zoomIn:SetSize(17, 17)
        zoomIn:SetPoint("CENTER", minimap, "CENTER", 88, -68)
        W[zoomIn].shown = false
        rawset(minimap, "ZoomIn", zoomIn)
        local zoomOut = Blizz("Button", nil, minimap)
        zoomOut:SetSize(17, 9)
        zoomOut:SetPoint("CENTER", minimap, "CENTER", 72, -84)
        W[zoomOut].shown = false
        rawset(minimap, "ZoomOut", zoomOut)
        LogBlizzardMutations(strip, "MinimapCluster.ZoneTextButton")
        LogBlizzardMutations(clock, "TimeManagerClockButton")
        LogBlizzardMutations(box, "MinimapContainer")
        LogBlizzardMutations(coords, "PlayerCoords")
        local EDIT_MODE_LUA = { SetScale = true, SetPoint = true, ClearAllPoints = true, SetShown = true, Hide = true }
        local mt = getmetatable(cluster)
        local base = mt.__index
        setmetatable(cluster, {
            __index = function(t, k)
                local f = base(t, k)
                if type(f) == "function" and EDIT_MODE_LUA[k] then
                    return function(self, ...)
                        Record("MinimapCluster", "the addon called " .. k .. " on an Edit Mode system frame, where it is the game's Lua")
                        return f(self, ...)
                    end
                end
                return f
            end,
            __newindex = function(_, k)
                Record("MinimapCluster", "the addon wrote the key " .. tostring(k) .. " on a Blizzard frame")
                error("the stand-in's MinimapCluster takes no new key (" .. tostring(k) .. ")", 2)
            end,
            __tostring = mt.__tostring,
        })
        return { cluster = cluster, box = box, strip = strip, clock = clock, coords = coords, holder = holder }
    end
    function c:setPage(n)
        Protect("SetCurrentPage", function() c.barParts[gamepadBar].PageUnit:SetCurrentPage(n) end)
    end
    function c:setAction(slot, fields)
        world.actions[slot] = fields
        for b, info in pairs(buttonInfo) do
            if not info.pet and b.action == slot then Protect("UpdateAction", function() b:UpdateAction() end) end
        end
    end
    function c:setRange(b, checksRange, inRange)
        local range = rawget(b, "RangeIndicator")
        if checksRange then
            range:Show()
            if inRange then range:SetVertexColor(0.6, 0.6, 0.6) else range:SetVertexColor(1, 0.1, 0.1) end
        else
            range:Hide()
        end
    end
    function c:spellAlert(b, on)
        local manager = rawget(env, "ActionButtonSpellAlertManager")
        Protect("spell alert", function()
            if on then manager:ShowAlert(b) else manager:HideAlert(b) end
        end)
    end
    c.barParts[pageUnit].anchorPoints = anchorPoints
    GuardBarFrame(gamepadBar, "GamepadBar")
    c.barParts[gamepadBar].PageUnit = pageUnit
    c.barParts[gamepadBar].useCompactLayout = false -- tests set it (c.barParts[GamepadMainActionBarFrame])
    -- MainActionBarFrame.xml:18-26: the LB / RB targeting pictures, textures of PageUnit anchored to
    -- the main bar's anchor (tests remove or break them in their setup).
    do
        local top = anchorFrames.TopCenteredAnchor
        local left = pageUnit:CreateTexture(nil, "BACKGROUND")
        left:SetSize(60, 44)
        left:SetPoint("BOTTOMRIGHT", top, "CENTER", -108, 42)
        local right = pageUnit:CreateTexture(nil, "BACKGROUND")
        right:SetSize(60, 44)
        right:SetPoint("BOTTOMLEFT", top, "CENTER", 108, 42)
        c.barParts[pageUnit].LeftShoulderBackground = left
        c.barParts[pageUnit].RightShoulderBackground = right
    end
    -- The target frame (Blizzard_UnitFrame/Mainline/PlayerFrame.xml:14 size) and its target of
    -- target, TargetFrame.totFrame (TargetFrame.lua:732-737; TargetFrame.xml:397-405: 120 x 49,
    -- TOPRIGHT on the target frame's BOTTOMRIGHT, 12, 10), a secure button: its moves are logged as
    -- "TargetFrame.totFrame:<Method>" and raise in combat.
    local targetFrame = Blizz("Frame", "TargetFrame", UIParent)
    targetFrame:SetSize(232, 100)
    targetFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOM", 300, 250)
    do
        local tot = Blizz("Button", nil, targetFrame)
        tot:SetSize(120, 49)
        tot:SetPoint("TOPRIGHT", targetFrame, "BOTTOMRIGHT", 12, 10)
        raw[tot] = GuardBarFrame(tot, "TargetFrame.totFrame")
        rawset(targetFrame, "totFrame", tot)
    end
    -- More pieces the Controller layout places (sizes read by the probe's layout.sizes).
    for _, f in ipairs({ { "BuffFrame", 260, 80 }, { "DebuffFrame", 260, 40 }, { "ObjectiveTrackerFrame", 250, 400 },
        { "MainStatusTrackingBarContainer", 800, 12 }, { "SecondaryStatusTrackingBarContainer", 800, 12 },
        { "GamepadPetActionFlyout", 160, 160 } }) do
        local frame = Blizz("Frame", f[1], UIParent)
        frame:SetSize(f[2], f[3])
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        if f[1] == "GamepadPetActionFlyout" or f[1]:find("StatusTrackingBarContainer", 1, true) then W[frame].shown = false end
    end
    -- 0.25.0 (row b25Quests): the game's quest list, an Edit Mode system (Blizzard_ObjectiveTracker.xml:3).
    --   * Show and Hide are logged as "ObjectiveTrackerFrame:Show" / ":Hide"; one from the addon in a
    --     fight is refused and kept in c.blocked, as the slim bars' guarded frames are (nothing of
    --     the game's may be changed in a fight).
    --   * IsInDefaultPosition (EditModeSystemTemplates.lua:882-884) answers world.trackerDefault.
    --   * c:trackerShow() is the game's own Show (its Update, Blizzard_ObjectiveTrackerContainer.lua:117-127),
    --     never refused; a hook on Show runs after it as the addon's code, refused in a fight as any.
    --   * SetScaleBase and SetPointBase (0.30.8) are the frame's own SetScale and SetPoint, as the
    --     game keeps them on an Edit Mode system (EditModeSystemMixin:OnSystemLoad,
    --     EditModeSystemTemplates.lua:10, 13).
    do
        local list = rawget(env, "ObjectiveTrackerFrame")
        BlizzMethod(list, "IsInDefaultPosition", function() return world.trackerDefault == true end)
        BlizzMethod(list, "SetScaleBase", list.SetScale)
        BlizzMethod(list, "SetPointBase", list.SetPoint)
        local gameCall = false
        local mt = getmetatable(list)
        local base = mt.__index
        setmetatable(list, {
            __index = function(t, k)
                local f = base(t, k)
                if (k == "Show" or k == "Hide") and type(f) == "function" then
                    return function(self, ...)
                        local fromGame = gameCall
                        gameCall = false
                        Log("ObjectiveTrackerFrame:" .. k, ...)
                        if world.inCombat and not fromGame then
                            c.blocked[#c.blocked + 1] = { name = "ObjectiveTrackerFrame:" .. k, stack = debug.traceback("", 2) }
                            return
                        end
                        return f(self, ...)
                    end
                end
                return f
            end,
            __tostring = mt.__tostring,
        })
        function c:trackerShow()
            gameCall = true
            local ok, err = pcall(list.Show, list)
            gameCall = false
            if not ok then error(err, 2) end
        end
    end
    -- C_ActionBar (ActionBarFrameDocumentation.lua): a slot below 1 raises, as RequiresValidActionSlot does.
    local function ActionAt(slot)
        if type(slot) ~= "number" or slot < 1 then error("C_ActionBar: invalid action slot " .. tostring(slot), 3) end
        return world.actions[slot]
    end
    Namespace("C_ActionBar", {
        HasAction = function(slot) return ActionAt(slot) ~= nil end,
        GetActionTexture = function(slot) local a = ActionAt(slot) return a and a.texture end,
        -- world.cooldownInfoSecret: the answer comes back secret (the whole table).
        GetActionCooldown = function(slot)
            local a = ActionAt(slot) or { start = 0, duration = 0 }
            local info = { startTime = a.start, duration = a.duration, isEnabled = true,
                isActive = (a.duration or 0) > 0, isOnGCD = a.gcd == true, modRate = 1 }
            if world.cooldownInfoSecret then world.secrets[info] = true end
            return info
        end,
        -- ActionBarFrameDocumentation.lua:181: a duration object, here { duration = seconds }
        -- (0 when the slot is not on cooldown; with ignoreGCD a slot on the global cooldown, a.gcd,
        -- reads 0). world.durationFails: it raises; world.durationNil: it returns nil.
        GetActionCooldownDuration = function(slot, ignoreGCD)
            local a = ActionAt(slot) or { duration = 0 }
            if world.durationFails then error("GetActionCooldownDuration failed", 2) end
            if world.durationNil then return nil end
            return { duration = (ignoreGCD and a.gcd) and 0 or (a.duration or 0) }
        end,
        GetActionDisplayCount = function(slot) local a = ActionAt(slot) return a and a.count or "" end,
        IsUsableAction = function(slot) local a = ActionAt(slot) return a ~= nil and a.usable == true, false end,
    })
    -- The proc glows (Blizzard_ActionBar/Shared/ActionButtonSpellAlerts.lua:1-8, 117-139): which
    -- buttons have an alert. Plain functions on the table, so hooksecurefunc works on them.
    if snap.frame.ActionButtonSpellAlertManager then
        local alerts = {}
        rawset(env, "ActionButtonSpellAlertManager", {
            activeAlerts = alerts,
            ShowAlert = function(_, b) alerts[b] = 1 end,
            HideAlert = function(_, b) alerts[b] = nil end,
            HasAlert = function(_, b) return alerts[b] ~= nil, alerts[b] end,
        })
    end
    -- The game's controller-button pictures (InputDeviceIconSetManager.lua, InputIconTexture.lua:565).
    Global("InputDeviceIconSetManager", { GetActiveInputDeviceIconSet = function() return world.iconSet end })
    Global("InputIconTextureSetUtility", { GetNormalActiveInputIconButtonTexture = function(key)
        return "gamepad-" .. string.lower(world.iconSet) .. "-" .. tostring(key)
    end })
    local tooltip = Blizz("Frame", "GameTooltip", UIParent)
    W[tooltip].shown = false
    -- 0.24.0 (the happiness face): the tooltip's own engine methods. Each call goes into c.calls
    -- ("GameTooltip:SetOwner", ...), and what it shows into c.tooltip = { owner =, anchor =,
    -- shown =, lines = { { text =, r =, g =, b = }, ... } }.
    c.tooltip = { shown = false, lines = {} }
    local function TipMethod(name, fn)
        if not allowedMethod[name] then return end
        local base = METHODS[name]
        rawset(tooltip, name, function(self, ...)
            Log("GameTooltip:" .. name, ...)
            if fn then fn(...) end
            if base then return base(self, ...) end
        end)
    end
    TipMethod("SetOwner", function(owner, anchor)
        c.tooltip.owner, c.tooltip.anchor, c.tooltip.lines = owner, anchor, {}
    end)
    TipMethod("SetText", function(text, r, g, b) c.tooltip.lines = { { text = text, r = r, g = g, b = b } } end)
    TipMethod("AddLine", function(text, r, g, b)
        local lines = c.tooltip.lines
        lines[#lines + 1] = { text = text, r = r, g = g, b = b }
    end)
    TipMethod("Show", function() c.tooltip.shown = true end)
    TipMethod("Hide", function() c.tooltip.shown = false end)
    -- The game's own strings the pet row reads (GlobalStrings; the English text).
    for k, v in pairs({ PET_HAPPINESS1 = "Unhappy", PET_HAPPINESS2 = "Content", PET_HAPPINESS3 = "Happy",
        PET_DAMAGE_PERCENTAGE = "Pet is doing %d%% damage", LOSING_LOYALTY = "Losing loyalty",
        GAINING_LOYALTY = "Gaining loyalty", PET_DIET_TEMPLATE = "Diet: %s", PET_FOOD_DELIMIT = ", ", NONE = "None" }) do
        rawset(env, k, v)
    end

    -- Chat frame 1 and its edit box (Blizzard_ChatFrameBase).
    local chatFrame = Blizz("ScrollingMessageFrame", "ChatFrame1", UIParent)
    chatFrame:SetSize(430, 180)
    chatFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 32, 95)
    local editBox = Blizz("EditBox", "ChatFrame1EditBox", chatFrame)
    W[editBox].shown = false
    -- Each window's typing line hangs under its bottom left corner (FloatingChatFrame.xml:555-559;
    -- its width comes from a second anchor there, here from a size).
    editBox:SetSize(440, 32)
    editBox:SetPoint("TOPLEFT", chatFrame, "BOTTOMLEFT", -5, -2)
    rawset(chatFrame, "editBox", editBox)
    rawset(editBox, "chatFrame", chatFrame)
    local box = { chatType = "SAY" }
    c.chatBox = box
    -- ChatFrameEditBoxBaseMixin (Blizzard_ChatFrameBase/Shared/ChatFrameEditBox.lua:18-48, 626)
    BlizzMethod(editBox, "SetChatType", function(_, t) Log("ChatFrame1EditBox:SetChatType", t) box.chatType = t end)
    BlizzMethod(editBox, "SetChannelTarget", function(_, t) Log("ChatFrame1EditBox:SetChannelTarget", t) box.channelTarget = t end)
    BlizzMethod(editBox, "SetTellTarget", function(_, t) Log("ChatFrame1EditBox:SetTellTarget", t) box.tellTarget = t end)
    BlizzMethod(editBox, "UpdateHeader", function() Log("ChatFrame1EditBox:UpdateHeader") end)
    -- GetChatType reads the chatType attribute (ChatFrameEditBox.lua:14-16); here the box table.
    BlizzMethod(editBox, "GetChatType", function() return box.chatType end)
    c.chatFrame, c.editBox = chatFrame, editBox

    -- Chat windows ChatFrame1 .. NUM_CHAT_WINDOWS (Constants.ChatFrameConstants.MaxChatWindows = 10,
    -- ChatConstantsDocumentation.lua:214; Deprecated_ChatFrame.lua:18) with the game's default font
    -- size (CHAT_FRAME_DEFAULT_FONT_SIZE = 18, FloatingChatFrame.lua:31).
    local chatWindows = { chatFrame }
    c.chatWindows, c.chatSizes = chatWindows, {}
    for i = 2, 10 do chatWindows[i] = Blizz("ScrollingMessageFrame", "ChatFrame" .. i, UIParent) end
    for i, f in ipairs(chatWindows) do
        rawset(f, "GetID", function() return i end)
        f:SetFont("Fonts\\ARIALN.TTF", 18, "")
    end
    -- The chat's tab row (GENERAL_CHAT_DOCK, FloatingChatFrame.xml:699): every window is docked
    -- here (isDocked = 1, FloatingChatFrame.lua:2227) and General is the one the row shows
    -- (dock.selected, :2298-2316). (In the game a docked window that is not the selected one is
    -- hidden; the stand-in leaves them shown, as the chat background tests expect.) frame.name is
    -- the tab's title (:1011).
    rawset(chatWindows[1], "name", "General")
    rawset(chatWindows[2], "name", "Combat Log")
    for i = 1, 10 do rawset(chatWindows[i], "isDocked", 1) end
    local dock = { selected = chatFrame }
    c.chatDock = dock
    rawset(env, "GENERAL_CHAT_DOCK", dock)
    rawset(env, "FCFDock_GetSelectedWindow", function(d) return d.selected end)
    rawset(env, "SELECTED_CHAT_FRAME", chatFrame)
    rawset(env, "NUM_CHAT_WINDOWS", 10)
    rawset(env, "CHAT_FONT_HEIGHTS", { 12, 14, 16, 18, 20, 24, 27 })    -- FloatingChatFrame.lua:33
    -- FloatingChatFrame.lua:1090-1109, minus the GM and Communities chat (not in this stand-in).
    -- SetChatWindowSize is the game's own saver (C side): the stand-in records it.
    rawset(env, "FCF_SetChatWindowFontSize", function(self, frame, fontSize)
        if not frame then error("FCF_SetChatWindowFontSize: no frame (the stand-in has no current chat frame)", 2) end
        if not fontSize then fontSize = self.value end
        local fontFile, _, fontFlags = frame:GetFont()
        frame:SetFont(fontFile, fontSize, fontFlags)
        Log("SetChatWindowSize", frame:GetID(), fontSize)
        c.chatSizes[frame:GetID()] = fontSize
    end)
    -- Each window's dark box: the textures named in CHAT_FRAME_TEXTURES (FloatingChatFrame.lua:43-63,
    -- made by FloatingBorderedFrame, FloatingChatFrame.xml:3-), at the game's default see-through
    -- (DEFAULT_CHATFRAME_ALPHA = 0.25, FloatingChatFrame.lua:22).
    local CHAT_TEXTURES = { "Background", "TopLeftTexture", "BottomLeftTexture", "TopRightTexture", "BottomRightTexture",
        "LeftTexture", "RightTexture", "BottomTexture", "TopTexture", "ButtonFrameBackground", "ButtonFrameTopLeftTexture",
        "ButtonFrameBottomLeftTexture", "ButtonFrameTopRightTexture", "ButtonFrameBottomRightTexture", "ButtonFrameLeftTexture",
        "ButtonFrameRightTexture", "ButtonFrameBottomTexture", "ButtonFrameTopTexture" }
    rawset(env, "CHAT_FRAME_TEXTURES", CHAT_TEXTURES)
    rawset(env, "DEFAULT_CHATFRAME_ALPHA", 0.25)
    c.chatAlphas = {} -- what SetChatWindowAlpha (the game's saver) was given, by window number
    for i, f in ipairs(chatWindows) do
        for _, value in ipairs(CHAT_TEXTURES) do
            local t = Blizz("Texture", "ChatFrame" .. i .. value, f)
            t:SetAlpha(0.25)
        end
        rawset(f, "oldAlpha", 0.25)
    end
    -- FCF_SetWindowAlpha (FloatingChatFrame.lua:1053-1063): every box texture to `alpha`,
    -- saved unless doNotSave, and remembered as frame.oldAlpha.
    rawset(env, "FCF_SetWindowAlpha", function(frame, alpha, doNotSave)
        Log("FCF_SetWindowAlpha", frame, alpha, doNotSave)
        local id = frame:GetID()
        for _, value in ipairs(CHAT_TEXTURES) do env["ChatFrame" .. id .. value]:SetAlpha(alpha) end
        if not doNotSave then env.SetChatWindowAlpha(id, alpha) end
        rawset(frame, "oldAlpha", alpha or 0.25)
    end)
    -- SetChatWindowAlpha(id, alpha): the game's saver for a window's see-through (C side, called at
    -- FloatingChatFrame.lua:1059); the stand-in records it.
    rawset(env, "SetChatWindowAlpha", function(id, alpha)
        Log("SetChatWindowAlpha", id, alpha)
        c.chatAlphas[id] = alpha
    end)
    -- GetChatWindowInfo(id): the window's saved settings, the see-through sixth
    -- (FloatingChatFrame.lua:461, read by FloatingChatFrame_Update at 488). Here the
    -- see-through is what SetChatWindowAlpha last saved, else the game's default 0.25.
    rawset(env, "GetChatWindowInfo", function(id)
        local f = chatWindows[id]
        if not f then return nil end
        return "Chat " .. id, 14, 0, 0, 0, c.chatAlphas[id] or 0.25, f:IsShown(), false, false, false
    end)
    -- FCF_FadeInChatFrame's box part (FloatingChatFrame.lua:1237-1246): each shown box texture
    -- goes to max(oldAlpha, DEFAULT_CHATFRAME_ALPHA) when the chat is opened or pointed at
    -- (at once here; the game fades over CHAT_FRAME_FADE_TIME).
    rawset(env, "FCF_FadeInChatFrame", function(frame)
        local id = frame:GetID()
        for _, value in ipairs(CHAT_TEXTURES) do
            local t = env["ChatFrame" .. id .. value]
            if t:IsShown() then t:SetAlpha(max(frame.oldAlpha or 0.25, 0.25)) end
        end
    end)

    -----------------------------------------------------------------------
    -- Constants, enums and Blizzard Lua tables
    -----------------------------------------------------------------------
    rawset(env, "DEFAULT_CHAT_FRAME", chatFrame)
    rawset(env, "STANDARD_TEXT_FONT", "Fonts\\FRIZQT__.TTF")
    rawset(env, "BACKPACK_CONTAINER", 0)
    rawset(env, "NUM_BAG_SLOTS", 4)
    rawset(env, "BAG_COMMAND_CONVERT_TO_COMBINED", "Convert to Combined Bag")
    rawset(env, "ENABLE_GAMEPAD_UI", "Enable Gamepad UI")
    rawset(env, "GAMEPAD_LABEL", "Gamepad")
    rawset(env, "SOUNDKIT", { UI_BAG_SORTING_01 = 43937, READY_CHECK = 8960 }) -- SoundKitConstants.lua:152, :85
    rawset(env, "GAMEPAD_FACE_BOTTOM", "PAD1")              -- GamepadConstants.lua:8
    -- Blizzard_GamepadSmartNavigation/Utility.lua:6. That addon is only loaded with the
    -- Gamepad UI, so the table (and the two setters further down) exist only then.
    if world.gamepadUI then
        rawset(env, "SMART_NAV_INPUT_DIRECTION", {
            UP = { x = 0, y = 1, dirKey = "up" }, DOWN = { x = 0, y = -1, dirKey = "down" },
            LEFT = { x = -1, y = 0, dirKey = "left" }, RIGHT = { x = 1, y = 0, dirKey = "right" },
        })
    end
    rawset(env, "SlashCmdList", {})
    rawset(env, "UISpecialFrames", {})
    -- The game's text for a name it does not know yet (GlobalStrings; compared with
    -- UnitName's answer in Blizzard_RaidUI/Mainline/Blizzard_RaidUI.lua:706).
    rawset(env, "UNKNOWNOBJECT", "Unknown")
    -- Enum and Constants values: only those the audit verified (`enum` rows) are
    -- visible to the addon; the full tables below are what this file itself uses.
    local function Gated(rootName, full)
        local any = next(snap.enum) ~= nil
        local out = {}
        for group, values in pairs(full) do
            local t = {}
            for k, v in pairs(values) do
                if not any or snap.enum[rootName .. "." .. group .. "." .. k] then t[k] = v end
            end
            out[group] = setmetatable(t, { __index = function(_, k) Miss("enum", rootName .. "." .. group .. "." .. tostring(k)) end })
        end
        return setmetatable(out, { __index = function(_, k) Miss("enum", rootName .. "." .. tostring(k)) end })
    end
    local CONSTANTS = { EditModeConsts = { EditModeMaxLayoutsPerType = 5 }, -- EditModeManagerConstantsDocumentation.lua:1044
        -- 0.20.0: "a space" (Blizzard_ChatFrameBase/Shared/SlashCommands.lua:1163-1164); a double
        -- space here, so a test can tell the game's value from the addon's own fallback.
        CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = "  " },
        -- 0.30.0 (Auto accept): QuestConstantsDocumentation.lua:160, MAX_QUESTS in Constants.lua:464.
        QuestLogConsts = { MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT = 40 } }
    rawset(env, "Constants", Gated("Constants", CONSTANTS))
    local Enum = {
        ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Artifact = 6, Heirloom = 7 },
        -- 0.30.0 (Auto turn-in): ItemConstantsDocumentation.lua:288 (a test gives other classes as numbers:
        -- Tradegoods 7, Armor 4, ItemConstantsDocumentation.lua:280-283).
        ItemClass = { Questitem = 12 },
        LuaCurveType = { Linear = 0, Cosine = 1, Constant = 2 }, -- 0.28.0 (CurveConstants.lua:10)
        BagSlotFlags = { DisableAutoSort = 1, ClassEquipment = 2, ClassConsumables = 4, ClassProfessionGoods = 8,
            ClassJunk = 16, ClassQuestItems = 32, ExcludeJunkSell = 64, ClassReagents = 128 },
        -- CooldownViewerConstantsDocumentation / CooldownViewerDocumentation: the four categories.
        CooldownViewerCategory = { Essential = 0, Utility = 1, TrackedBuff = 2, TrackedBar = 3 },
        EditModeLayoutType = { Preset = 0, Account = 1, Character = 2, Override = 3 },
        EditModePresetLayouts = { Modern = 0, Classic = 1, Gamepad = 2 },
        EditModePresetLayoutsMeta = { MinValue = 0, MaxValue = 2, NumValues = 3 },
        InputDeviceInterfaceType = { Mkb = 0, Gamepad = 1 },
        -- EditModeManagerConstantsDocumentation.lua (build 1.60.1.70938): the systems, settings and
        -- indices Controller layout writes.
        EditModeSystem = { ActionBar = 0, CastBar = 1, Minimap = 2, UnitFrame = 3, AuraFrame = 6, ChatFrame = 8,
            HudTooltip = 11, ObjectiveTracker = 12, StatusTrackingBar = 15, CooldownViewer = 20, SwingTimer = 29,
            GamepadMainActionBar = 30, LossOfControl = 28 },
        -- 0.28.0 (smallStun): EditModeManagerConstantsDocumentation.lua:525-532.
        EditModeLossOfControlSetting = { Size = 0 },
        -- 0.22.0: the game's timers (EditModeManagerConstantsDocumentation.lua:377-409).
        EditModeCooldownViewerSetting = { Orientation = 0, IconLimit = 1, IconDirection = 2, IconSize = 3, IconPadding = 4,
            Opacity = 5, VisibleSetting = 6, BarContent = 7, HideWhenInactive = 8, ShowTimer = 9, ShowTooltips = 10,
            BarWidthScale = 11 },
        EditModeCooldownViewerSystemIndices = { Essential = 1, Utility = 2, BuffIcon = 3, BuffBar = 4 },
        EditModeMinimapSetting = { HeaderUnderneath = 0, RotateMinimap = 1, Size = 2, IconScale = 3 },
        EditModeUnitFrameSetting = { HidePortrait = 0, CastBarUnderneath = 1, BuffsOnTop = 2, UseLargerFrame = 3,
            UseRaidStylePartyFrames = 4, FrameWidth = 10, FrameHeight = 11, RaidGroupDisplayType = 13 },
        -- 0.25.0 (row b25Raid): EditModeManagerConstantsDocumentation.lua:985-995.
        RaidGroupDisplayType = { SeparateGroupsVertical = 0, SeparateGroupsHorizontal = 1, CombineGroupsVertical = 2,
            CombineGroupsHorizontal = 3 },
        EditModeChatFrameSetting = { WidthHundreds = 0, WidthTensAndOnes = 1, HeightHundreds = 2, HeightTensAndOnes = 3 },
        EditModeObjectiveTrackerSetting = { Height = 0, Opacity = 1, TextSize = 2 },
        EditModeStatusTrackingBarSetting = { Height = 0, Width = 1, TextSize = 2, Size = 3 },
        EditModeGamepadMainActionBarSetting = { Compact = 0, ShowEmptyBars = 1, ShowButtonPrompts = 2, ShowHighlight = 3,
            ShouldExpand = 4 },
        EditModeSwingTimerSetting = { Scale = 0, Opacity = 1, Visibility = 2, Width = 3, Height = 4, ShowBarTitle = 5,
            ShowTime = 6 },
        EditModeAuraFrameSystemIndices = { BuffFrame = 1, DebuffFrame = 2, ExternalDefensivesFrame = 3 },
        EditModeUnitFrameSystemIndices = { Player = 1, Target = 2, Focus = 3, Party = 4, Raid = 5, Boss = 6, Arena = 7,
            Pet = 8 },
        EditModeSwingTimerSystemIndices = { MainHand = 1, OffHand = 2, Ranged = 3 },
        EditModeStatusTrackingBarSystemIndices = { StatusTrackingBar1 = 1, StatusTrackingBar2 = 2 },
        -- RestrictedActionsConstantsDocumentation.lua
        AddOnRestrictionType = { Combat = 0, Encounter = 1, ChallengeMode = 2, PvPMatch = 3, Map = 4, Chat = 5 },
        -- 0.24.0: PowerTypeConstantsDocumentation.lua:18-30 (the first five).
        PowerType = { Mana = 0, Rage = 1, Focus = 2, Energy = 3, ComboPoints = 4 },
        -- 0.30.0 (Accept summons): SummonConstantsDocumentation.lua:13-14.
        SummonReason = { Spell = 0, Scenario = 1 },
        -- 0.32.0 (the dispel sign): AuraContainerSharedDocumentation.lua:18-29.
        CustomAuraButtonDispelTypeTextureStyle = { Border = 0, BorderWithIcon = 1, Icon = 2, PreserveAsset = 3, CustomAsset = 4 },
    }
    rawset(env, "Enum", Gated("Enum", Enum))

    -- EditModePresetLayoutsManager.lua: three presets, layoutIndex = enum value.
    local PRESETS = {
        { layoutIndex = 0, layoutName = "Modern", layoutType = 0, interfaceStyle = 0, systems = { {} } },
        { layoutIndex = 1, layoutName = "Classic", layoutType = 0, interfaceStyle = 0, systems = { {} } },
        { layoutIndex = 2, layoutName = "Gamepad", layoutType = 0, interfaceStyle = 1, systems = {
            -- a small part of the real Gamepad preset (EditModePresetLayouts.lua): enough for
            -- Controller layout's template to have something to change and something to leave
            { system = 2, isInDefaultPosition = true, settings = { { setting = 2, value = 5 } },
              anchorInfo = { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", offsetX = -10, offsetY = -10 } },
            { system = 0, systemIndex = 1, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 0, offsetY = 0 } },
            -- chat, the player, target and pet frames, and the three swing timers (all in the real
            -- preset: Mainline/EditModePresetLayouts.lua), for the option rows that rewrite them
            { system = 8, isInDefaultPosition = true, settings = { { setting = 0, value = 3 }, { setting = 1, value = 50 } },
              anchorInfo = { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOMLEFT", offsetX = 35, offsetY = 50 } },
            { system = 3, systemIndex = 1, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = -300, offsetY = 250 } },
            { system = 3, systemIndex = 2, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 300, offsetY = 250 } },
            { system = 3, systemIndex = 8, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "TOPRIGHT", relativeTo = "PlayerFrame", relativePoint = "BOTTOMRIGHT", offsetX = 0, offsetY = 0 } },
            { system = 29, systemIndex = 1, isInDefaultPosition = true, settings = { { setting = 2, value = 0 } },
              anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = -200 } },
            { system = 29, systemIndex = 2, isInDefaultPosition = true, settings = { { setting = 2, value = 0 } },
              anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = -215 } },
            { system = 29, systemIndex = 3, isInDefaultPosition = true, settings = { { setting = 2, value = 0 } },
              anchorInfo = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 0, offsetY = -230 } },
            -- the buffs and the debuffs (0.20.0; the Gamepad preset takes them from the Modern one,
            -- Mainline/EditModePresetLayouts.lua:1402, 433-467: TOPRIGHT -255, -10 and -270, -155)
            { system = 6, systemIndex = 1, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", offsetX = -255, offsetY = -10 } },
            { system = 6, systemIndex = 2, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "TOPRIGHT", relativeTo = "UIParent", relativePoint = "TOPRIGHT", offsetX = -270, offsetY = -155 } },
            -- the tooltip's default spot (Mainline/EditModePresetLayouts.lua:543-553)
            { system = 11, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "BOTTOMRIGHT", offsetX = -9, offsetY = 85 } },
            -- 0.22.0 (row b22More): the cast bar and the focus frame as the Gamepad preset has them
            -- (Mainline/EditModePresetLayouts.lua:1289-1298 and 1326-1335)
            { system = 1, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOM", relativeTo = "GamepadMainActionBarFrame", relativePoint = "TOP", offsetX = 0, offsetY = 20 } },
            { system = 3, systemIndex = 3, isInDefaultPosition = true, settings = {},
              anchorInfo = { point = "BOTTOMLEFT", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 386, offsetY = 316 } },
            -- 0.25.0 (row b25Party): the party frames as the Gamepad preset has them
            -- (Mainline/EditModePresetLayouts.lua:1337-1349; UseRaidStylePartyFrames 4 from the Modern map, :292-294)
            { system = 3, systemIndex = 4, isInDefaultPosition = true, settings = { { setting = 4, value = 0 } },
              anchorInfo = { point = "TOPLEFT", relativeTo = "CompactRaidFrameManager", relativePoint = "TOPRIGHT", offsetX = 30, offsetY = -170 } },
            -- 0.25.0 (row b25Raid): the raid frames as the Gamepad preset has them (Mainline/EditModePresetLayouts.lua:1352-1365:
            -- FrameHeight and FrameWidth 0 over the Modern map's settings, :317-338, which group them in columns, 13 = 0)
            { system = 3, systemIndex = 5, isInDefaultPosition = true,
              settings = { { setting = 13, value = 0 }, { setting = 11, value = 0 }, { setting = 10, value = 0 } },
              anchorInfo = { point = "TOPLEFT", relativeTo = "CompactRaidFrameManager", relativePoint = "TOPRIGHT", offsetX = 30, offsetY = -150 } },
            -- 0.28.0 (smallStun): the stun alert, Size 5 = 100% (Mainline/EditModePresetLayouts.lua:1028-1030, 1259)
            { system = 28, isInDefaultPosition = true, settings = { { setting = 0, value = 5 } },
              anchorInfo = { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 0, offsetY = -200 } },
            -- 0.22.0: the game's four timer pieces, as the preset has them (Mainline/EditModePresetLayouts.lua:780-870;
            -- settings: IconSize 3, IconLimit 1, IconPadding 4, BarWidthScale 11, Orientation 0)
            { system = 20, systemIndex = 1, isInDefaultPosition = true,
              settings = { { setting = 0, value = 0 }, { setting = 1, value = 12 }, { setting = 3, value = 5 }, { setting = 4, value = 2 } },
              anchorInfo = { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 0, offsetY = 310 } },
            { system = 20, systemIndex = 2, isInDefaultPosition = true,
              settings = { { setting = 0, value = 0 }, { setting = 1, value = 7 }, { setting = 3, value = 5 }, { setting = 4, value = 2 } },
              anchorInfo = { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 0, offsetY = 240 } },
            { system = 20, systemIndex = 3, isInDefaultPosition = true,
              settings = { { setting = 0, value = 0 }, { setting = 3, value = 5 }, { setting = 4, value = 5 } },
              anchorInfo = { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 0, offsetY = 370 } },
            { system = 20, systemIndex = 4, isInDefaultPosition = true,
              settings = { { setting = 3, value = 5 }, { setting = 4, value = 5 }, { setting = 11, value = 100 } },
              anchorInfo = { point = "BOTTOM", relativeTo = "UIParent", relativePoint = "BOTTOM", offsetX = 420, offsetY = 430 } },
        } },
    }
    -- EditModePresetLayoutsManager.lua:46: a fresh copy of the three presets on each call.
    rawset(env, "EditModePresetLayoutManager", {
        GetCopyOfPresetLayouts = function() return DeepCopy(PRESETS) end,
    })

    -- ChatFrameUtil (Blizzard_ChatFrameBase/Shared/ChatFrameUtil.lua): the
    -- classic chat style always picks DEFAULT_CHAT_FRAME.editBox.
    -- 0.28.0: with the Gamepad UI on, the box's show and focus put the chat frame in the
    -- controller's list of shown frames (FloatingChatFrame.lua:137-147 SetGamepadFocus /
    -- ClearGamepadFocus -> FrameControlsManager.lua:405-410 FrameShown, :484-492 FrameHidden) and
    -- show its footer (FocusGamepad / UnfocusGamepad, :190-205; PromptedBindingFooter.lua:366-388
    -- keeps isShown). world.chatStuck stands for a FrameHidden the game refused: the frame stays
    -- listed and the footer up (the trace's "closed" line reads both a second later). The box's OnShow / OnHide / focus scripts announce themselves on the
    -- EventRegistry (ChatFrameEditBox.lua:389, 394, 407, 415), and the keyboard focus follows the box
    -- (GetCurrentKeyBoardFocus, EventImplementation.lua:119).
    local shownFrames = {}
    c.shownFrames = shownFrames
    local footer = { isShown = false }
    rawset(chatFrame, "footer", footer)
    if snap.global.GamepadMode then
        rawset(env, "GamepadMode", { FrameControlsManager = { shownFrames = shownFrames } })
    end
    local keyboardFocus
    if snap.global.GetCurrentKeyBoardFocus then
        rawset(env, "GetCurrentKeyBoardFocus", function() return keyboardFocus end)
    end
    -- 0.31.0: with the "im" chat style (world.cvars.chatStyle) the box stays shown when chat
    -- closes (ChatFrameEditBox.lua:573-591), so only the focus says that chat opened or closed.
    -- lastBox: LAST_ACTIVE_CHAT_EDIT_BOX (ChatFrameUtil.lua:515); c.chosenBox: what
    -- ChooseBoxForSend returns instead of the main chat's box (c:looseChatWindow sets it).
    local activeBox, lastBox
    local function Announce(event)
        if c.triggerRegistry then c:triggerRegistry(event, editBox) end
    end
    local function OpenChat(text, frame)
        Log("ChatFrameUtil.OpenChat", text, frame)
        local was = activeBox == editBox
        local shown = W[editBox].shown
        activeBox, lastBox = editBox, editBox
        SetShownState(editBox, true)
        box.text = text
        if not shown then Announce("ChatFrame.OnEditBoxShow") end
        if not was then
            keyboardFocus = editBox
            Announce("ChatFrame.OnEditBoxFocusGained")
            if world.gamepadUI then
                local listed = false
                for _, f in ipairs(shownFrames) do if f == chatFrame then listed = true end end
                if not listed then shownFrames[#shownFrames + 1] = chatFrame end
                footer.isShown = true
            end
        end
        return editBox
    end
    rawset(env, "ChatFrameUtil", {
        ChooseBoxForSend = function() return c.chosenBox or editBox end,     -- line 572
        OpenChat = OpenChat,                                                 -- line 448
        GetActiveWindow = function() return activeBox end,                  -- line 511
        GetLastActiveWindow = function() return lastBox end,                -- line 515
        SendTell = function(name, frame)                                     -- line 383
            Log("ChatFrameUtil.SendTell", name, frame)
            OpenChat("", frame)
            box.tellTarget, box.chatType = name, "WHISPER"
        end,
        ResolveChannelName = function(name) return name end,                -- line 987
    })
    c.closeChat = function()
        local was = activeBox == editBox
        local im = world.cvars.chatStyle == "im"
        activeBox = nil
        if was then
            keyboardFocus = nil
            Announce("ChatFrame.OnEditBoxFocusLost")
            if world.gamepadUI and not world.chatStuck then
                for i = #shownFrames, 1, -1 do
                    if shownFrames[i] == chatFrame then table.remove(shownFrames, i) end
                end
                footer.isShown = false
            end
        end
        if im then return end
        local shown = W[editBox].shown
        SetShownState(editBox, false)
        if shown then Announce("ChatFrame.OnEditBoxHide") end
    end
    -- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md §4): chat window i pulled out of the chat's tab
    -- row (FCF_UnDockFrame, FloatingChatFrame.lua:2266: isDocked = nil) to a place of its own.
    --   o.minimized  made small (FCF_MinimizeFrame, :1949-1965: minimized = true, the window
    --                hidden, its small bar minFrame shown)
    --   o.typing     the game's last used typing line is this window's ("im" chat style), so
    --                ChooseBoxForSend returns it; it shows while its window does
    --   o.title      the tab's title (default "Combat Log" for window 2)
    -- Returns the window and its typing line.
    c.looseChatWindow = function(_, i, o)
        o = o or {}
        local f = chatWindows[i]
        rawset(f, "isDocked", nil)
        rawset(f, "name", o.title or (i == 2 and "Combat Log" or ("Window " .. i)))
        f:ClearAllPoints()
        f:SetSize(294, 120)
        f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 149, 265)
        SetShownState(f, not o.minimized)
        if o.minimized then
            rawset(f, "minimized", true)
            local bar = Blizz("Button", "ChatFrame" .. i .. "Minimized", UIParent)
            bar:SetSize(120, 24)
            bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
            rawset(f, "minFrame", bar)
        end
        local eb = rawget(f, "editBox")
        if not eb then
            -- A typing line is UIParent's child (ChatFrameEditBox.lua:363), so it can show while
            -- its window is hidden.
            eb = Blizz("EditBox", "ChatFrame" .. i .. "EditBox", UIParent)
            eb:SetSize(304, 32)
            eb:SetPoint("TOPLEFT", f, "BOTTOMLEFT", -5, -2)
            W[eb].shown = false
            rawset(f, "editBox", eb)
            rawset(eb, "chatFrame", f)
            local own = { chatType = "SAY" }
            local label = "ChatFrame" .. i .. "EditBox"
            BlizzMethod(eb, "SetChatType", function(_, t) Log(label .. ":SetChatType", t) own.chatType = t end)
            BlizzMethod(eb, "SetChannelTarget", function(_, t) Log(label .. ":SetChannelTarget", t) end)
            BlizzMethod(eb, "SetTellTarget", function(_, t) Log(label .. ":SetTellTarget", t) end)
            BlizzMethod(eb, "UpdateHeader", function() Log(label .. ":UpdateHeader") end)
            BlizzMethod(eb, "GetChatType", function() return own.chatType end)
        end
        if o.typing then
            world.cvars.chatStyle = "im"
            c.chosenBox, lastBox = eb, eb
            W[eb].shown = true
        end
        return f, eb
    end
    -- The player sends what is typed: OnPreSendText announces (ChatFrameEditBox.lua:297, 554-558),
    -- the message goes out with the box's type, and the box closes.
    c.sendChat = function(_, text)
        box.text = text
        Announce("ChatFrame.OnEditBoxPreSendText")
        c.sent[#c.sent + 1] = { text = text, chatType = box.chatType }
        c.closeChat()
    end

    -----------------------------------------------------------------------
    -- Pop-up menus (Blizzard_Menu) and the EventRegistry they announce through
    -----------------------------------------------------------------------
    -- EventRegistry (Blizzard_SharedXMLBase/GlobalCallbackRegistry.lua:1, CallbackRegistry.lua:112-240):
    -- one callback per owner per event, called as func(owner, ...).
    local registry = {}          -- [event] = { { owner =, func = }, ... } in registration order
    if snap.global.EventRegistry then
        local reg = {}
        if allowedMethod.RegisterCallback then
            function reg.RegisterCallback(self, event, func, owner)
                if type(event) ~= "string" then error("CallbackRegistryMixin::RegisterCallback 'event' requires string type.", 2) end
                if type(func) ~= "function" then error("CallbackRegistryMixin::RegisterCallback 'func' requires function type.", 2) end
                if type(owner) == "number" then error("CallbackRegistryMixin:RegisterCallback 'owner' as number is reserved internally.", 2) end
                if owner == nil then owner = {} end
                Log("EventRegistry.RegisterCallback", event)
                local list = registry[event] or {}
                registry[event] = list
                for _, e in ipairs(list) do
                    if e.owner == owner then e.func = func return owner end
                end
                list[#list + 1] = { owner = owner, func = func }
                return owner
            end
        end
        if allowedMethod.UnregisterCallback then
            function reg.UnregisterCallback(self, event, owner)
                if type(event) ~= "string" then error("CallbackRegistryMixin:UnregisterCallback 'event' requires string type.", 2) end
                if owner == nil then error("CallbackRegistryMixin:UnregisterCallback 'owner' is required.", 2) end
                Log("EventRegistry.UnregisterCallback", event)
                local list = registry[event] or {}
                for i = #list, 1, -1 do
                    if list[i].owner == owner then table.remove(list, i) end
                end
            end
        end
        rawset(env, "EventRegistry", reg)
    end
    -- What the game does when it triggers a registry event. An error in a
    -- callback goes to the client's error list and the rest still run.
    c.triggerRegistry = function(_, event, ...)
        local list = {}
        for i, e in ipairs(registry[event] or {}) do list[i] = e end
        for _, e in ipairs(list) do Protect("EventRegistry " .. event, e.func, e.owner, ...) end
    end
    c.registryCount = function(_, event) return #(registry[event] or {}) end

    -- A menu frame as MenuManagerMixin:AcquireMenu makes it (Menu.lua:2182-2283): no parent,
    -- layer FULLSCREEN_DIALOG, level owner + 500 + menu level; shown, then announced with
    -- "MenuProxy.OnShow" (Menu.lua:1848). opts: w, h, x, y (TOPLEFT on UIParent), strata, level,
    -- root = false (a side menu: not the manager's open menu), silent = true (a client that
    -- never announces), forbidden = true, breakStrata = true (GetFrameStrata raises).
    -- Every Set*, Clear*, Hook*, Show and Hide called on it afterwards lands in c.calls as "Menu:<name>".
    c.openMenu = function(_, o)
        o = o or {}
        local menu = Blizz("Frame", nil, nil)
        local st = W[menu]
        st.width, st.height = o.w or 200, o.h or 120
        st.points = { { point = "TOPLEFT", rel = UIParent, relPoint = "TOPLEFT", x = o.x or 300, y = o.y or -200 } }
        st.strata, st.level = o.strata or "FULLSCREEN_DIALOG", o.level or 503
        st.shown = true
        if o.forbidden then rawset(menu, "IsForbidden", function() return true end) end
        if o.breakStrata then rawset(menu, "GetFrameStrata", function() error("GetFrameStrata: broken for this test", 2) end) end
        LogBlizzardMutations(menu, "Menu")
        if o.root ~= false then world.openMenu = menu end
        if not o.silent then c:triggerRegistry("MenuProxy.OnShow", menu) end
        return menu
    end
    -- One item button inside a menu frame (a child, as the game's item buttons are children of the
    -- menu's scroll box). opts: x, y (BOTTOMLEFT on UIParent), w, h, shown = false, noRect (GetRect
    -- returns nothing), badRect (GetRect raises).
    c.menuItem = function(_, menu, o)
        o = o or {}
        local item = Blizz("Button", nil, menu)
        W[item].width, W[item].height = o.w or 100, o.h or 20
        item:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", o.x or 0, o.y or 0)
        if o.shown == false then item:Hide() end
        if o.noRect then rawset(item, "GetRect", function() return nil end) end
        if o.badRect then rawset(item, "GetRect", function() error("GetRect: broken for this test", 2) end) end
        return item
    end
    -- "MenuProxy.OnClose" (Menu.lua:1755), the frame hidden, then "MenuProxy.OnHide" (Menu.lua:1852).
    -- opts.noClose / opts.noHide leave an announcement out.
    c.closeMenu = function(_, menu, o)
        o = o or {}
        if not o.noClose then c:triggerRegistry("MenuProxy.OnClose", menu, 1) end
        W[menu].shown = false
        if not o.noHide then c:triggerRegistry("MenuProxy.OnHide", menu) end
        if world.openMenu == menu then world.openMenu = nil end
    end
    -- Menu.GetManager():GetOpenMenu() (Menu.lua:2712, :2667): the open root menu's frame.
    if snap.global.Menu then
        local manager = {}
        if allowedMethod.GetOpenMenu then manager.GetOpenMenu = function() return world.openMenu end end
        local menuTable = {}
        if snap.namespace["Menu.GetManager"] then menuTable.GetManager = function() return manager end end
        rawset(env, "Menu", menuTable)
    end

    -----------------------------------------------------------------------
    -- 0.23.0: the game's options and the Esc menu, for the entry in the game's options
    -- (GameOptions.lua). Everything for it is in this one block.
    -----------------------------------------------------------------------
    -- Settings (Blizzard_Settings_Shared/Blizzard_Settings.lua:134-138, 154-156, 170-172), the
    -- two initializer makers (Blizzard_SettingControls.lua:131-134, 1040-1052), SettingsPanel
    -- (Blizzard_SettingsPanel.xml:4) and GameMenuFrame (Blizzard_GameMenu/Shared/GameMenuFrame.xml:7),
    -- both hidden at login. What was registered is kept in c.gameOptions.pages:
    --   { name =, category =, layout =, addon = true when RegisterAddOnCategory took it, inits = { ... } }
    -- An initializer is { template =, data =, addSearchTags = } (data as the game fills it).
    -- world.settingsRefuse[name] = "text": that Settings function raises the text.
    -- Every call to them lands in c.calls; so do Set*, Clear*, Hook*, Show and Hide on the two
    -- frames when addon code calls them ("SettingsPanel:HookScript"); the helpers below do not.
    local gameOptions = { pages = {} }
    c.gameOptions = gameOptions
    world.settingsRefuse = {}
    do
        local function PageOf(category)
            for _, page in ipairs(gameOptions.pages) do
                if page.category == category then return page end
            end
            error("Settings: the category is not registered", 3)
        end
        local function Refuse(name)
            local err = world.settingsRefuse[name]
            if err then error(err, 3) end
        end
        -- The gateway refuses a function at the top level of its arguments (Blizzard_SettingsInbound.lua:18-31).
        local function NoFunctions(...)
            for i = 1, select("#", ...) do
                if type((select(i, ...))) == "function" then error("Function values are not allowed for settings APIs", 3) end
            end
        end
        if snap.global.Settings then
            Namespace("Settings", {
                RegisterVerticalLayoutCategory = function(name)
                    Refuse("RegisterVerticalLayoutCategory")
                    NoFunctions(name)
                    local page = { name = name, category = { name = name }, layout = {}, inits = {} }
                    gameOptions.pages[#gameOptions.pages + 1] = page
                    return page.category, page.layout
                end,
                RegisterAddOnCategory = function(category)
                    Refuse("RegisterAddOnCategory")
                    NoFunctions(category)
                    PageOf(category).addon = true
                end,
                RegisterInitializer = function(category, initializer)
                    Refuse("RegisterInitializer")
                    NoFunctions(category, initializer)
                    local inits = PageOf(category).inits
                    inits[#inits + 1] = initializer
                end,
            }, { RegisterVerticalLayoutCategory = true, RegisterAddOnCategory = true, RegisterInitializer = true })
        end
        if snap.global.CreateSettingsListSectionHeaderInitializer then
            Global("CreateSettingsListSectionHeaderInitializer", function(name, tooltip, newTagID)
                return { template = "SettingsListSectionHeaderTemplate", data = { name = name, tooltip = tooltip, newTagID = newTagID } }
            end, true)
        end
        if snap.global.CreateSettingsButtonInitializer then
            Global("CreateSettingsButtonInitializer", function(name, buttonText, buttonClick, tooltip, addSearchTags, newTagID)
                if addSearchTags == nil then error("assertion failed!", 2) end -- Blizzard_SettingControls.lua:1045
                return { template = "SettingButtonControlTemplate", addSearchTags = addSearchTags, data = { name = name,
                    buttonText = buttonText, buttonClick = buttonClick, tooltip = tooltip, newTagID = newTagID } }
            end, true)
        end
        -- The mutating methods, logged only when addon code calls them.
        local function LogAddonMutations(w, label)
            local mt = getmetatable(w)
            local base = mt.__index
            setmetatable(w, {
                __index = function(t, k)
                    local f = base(t, k)
                    if type(f) == "function" and type(k) == "string"
                        and (k:match("^Set") or k:match("^Clear") or k:match("^Hook") or k == "Show" or k == "Hide") then
                        return function(self, ...)
                            if CallerFile() then Log(label .. ":" .. k, ...) end
                            return f(self, ...)
                        end
                    end
                    return f
                end,
                __tostring = mt.__tostring,
            })
        end
        local function MenuFrame(name)
            if not snap.frame[name] then return nil end
            local w = Blizz("Frame", name, UIParent)
            W[w].shown = false
            LogAddonMutations(w, name)
            return w
        end
        local options, escMenu = MenuFrame("SettingsPanel"), MenuFrame("GameMenuFrame")
        -- The Esc menu's Options button: the Esc menu goes, the options show.
        c.openGameOptions = function()
            if escMenu then escMenu:Hide() end
            if options then options:Show() end
        end
        -- The options closed with B or Esc (Blizzard_SettingsPanel.lua:295-302): HideUIPanel, then
        -- ToggleGameMenu shows the Esc menu, in that order and in the same frame.
        c.closeGameOptions = function()
            if options then options:Hide() end
            if escMenu then escMenu:Show() end
        end
        c.closeGameMenu = function()
            if escMenu then escMenu:Hide() end
        end
        -- The panel manager's five places and the shown pop-ups, read only by the addon:
        -- GetUIPanel(key) (UIParentPanelManager.lua:946-948, :596-602, keys :32-38) and
        -- StaticPopup_Visible(which) (StaticPopup.lua:170-181). world.uiPanels[place] = frame,
        -- world.popups[which] = true.
        world.uiPanels, world.popups = {}, {}
        local PLACES = { left = true, center = true, right = true, doublewide = true, fullscreen = true }
        if snap.global.GetUIPanel then
            Global("GetUIPanel", function(key)
                if not PLACES[key] then return nil end
                return world.uiPanels[key]
            end)
        end
        if snap.global.StaticPopup_Visible then
            Global("StaticPopup_Visible", function(which)
                if world.popups[which] then return "StaticPopup1", {} end
                return nil
            end)
        end
        -- An Esc menu button (GameMenuFrame.lua:166-171): the Esc menu hides, then its action
        -- runs. "editMode" (:235, center panel), "macros" (:252-259, left panel), "logout" (:265,
        -- the CAMP countdown pop-up).
        c.pressEscMenuButton = function(_, which)
            if escMenu then escMenu:Hide() end
            local editMode = rawget(env, "EditModeManagerFrame")
            if which == "editMode" then
                if editMode then editMode:Show() end
                world.uiPanels.center = editMode
            elseif which == "macros" then
                world.uiPanels.left = Blizz("Frame", nil, UIParent)
            elseif which == "logout" then
                world.popups.CAMP = true
            else
                error("pressEscMenuButton: unknown button " .. tostring(which), 2)
            end
        end
        -- The options closed while Edit Mode is on: Edit Mode shows instead of the Esc menu
        -- (EditModeManagerFrame:ShowIfActive, Blizzard_SettingsPanel.lua:299).
        c.closeGameOptionsToEditMode = function()
            if options then options:Hide() end
            local editMode = rawget(env, "EditModeManagerFrame")
            if editMode then editMode:Show() end
        end
        -- A press on the button of a page (by default the last button registered), as the game's
        -- button runs its OnClick (Blizzard_SettingControls.lua:979). Returns false when there is none.
        c.pressOptionsButton = function(_, buttonText)
            local found
            for _, page in ipairs(gameOptions.pages) do
                for _, init in ipairs(page.inits) do
                    if init.template == "SettingButtonControlTemplate" and (buttonText == nil or init.data.buttonText == buttonText) then
                        found = init
                    end
                end
            end
            if not found or type(found.data.buttonClick) ~= "function" then return false end
            Protect("SettingsButton:OnClick", found.data.buttonClick, nil, "LeftButton", false)
            return true
        end
    end

    -----------------------------------------------------------------------
    -- Timers and clock
    -----------------------------------------------------------------------
    local timers, timerSeq = {}, 0
    local function After(seconds, fn)
        if type(seconds) ~= "number" then error("C_Timer.After(): seconds must be a number", 2) end
        if type(fn) ~= "function" then error("C_Timer.After(): callback must be a function", 2) end
        timerSeq = timerSeq + 1
        timers[#timers + 1] = { due = c.now + max(seconds, 0), fn = fn, seq = timerSeq, addon = CallerFile(3) ~= nil }
    end
    c._timers = timers
    -- C_Timer.NewTicker (UITimerDocumentation.lua:22-37): fn(ticker) every `seconds`, `iterations`
    -- times (nil: until cancelled); the ticker's Cancel stops it. c._tickers lists every ticker
    -- made: { seconds, fn, left, cancelled, addonFile (the addon file that made it, or nil) }.
    local tickers = {}
    c._tickers = tickers
    local function NewTicker(seconds, fn, iterations)
        if type(seconds) ~= "number" then error("C_Timer.NewTicker(): seconds must be a number", 2) end
        if type(fn) ~= "function" then error("C_Timer.NewTicker(): callback must be a function", 2) end
        local t = { seconds = seconds, fn = fn, left = iterations, cancelled = false, addonFile = CallerFile() }
        local handle = {}
        function handle:Cancel() t.cancelled = true end
        function handle:IsCancelled() return t.cancelled end
        local function Tick()
            if t.cancelled then return end
            if t.left then
                t.left = t.left - 1
                if t.left <= 0 then t.cancelled = true end
            end
            fn(handle)
            if not t.cancelled then After(seconds, Tick) end
        end
        tickers[#tickers + 1] = t
        After(seconds, Tick)
        return handle
    end

    -----------------------------------------------------------------------
    -- Namespaces
    -----------------------------------------------------------------------
    Namespace("C_Timer", { After = After, NewTicker = NewTicker })

    Namespace("C_UI", { Reload = function() c.reloads = c.reloads + 1 end }, { Reload = true })

    Namespace("C_AddOns", {
        IsAddOnLoaded = function(name)
            local on = world.addons[name] and true or false
            return on, on
        end,
        -- The addon's own version line, and QuestieDB's (c.world.questieVersion, set when the
        -- real release is loaded or by a test).
        GetAddOnMetadata = function(name, field)
            if name == "PocketEssentials" and field == "Version" then return "0.0.0-test" end
            if name == "QuestieDB" and field == "Version" then return world.questieVersion end
            return nil
        end,
    })

    Namespace("C_CVar", {
        GetCVar = function(name) return world.cvars[name] end,
        -- value, default, account, character, locked, secure, read-only (CVarDocumentation.lua).
        -- world.cvarInfo[name] = { locked = true, secure = true, readOnly = true } changes those flags;
        -- a missing setting gives nothing.
        GetCVarInfo = function(name)
            local value = world.cvars[name]
            if value == nil then return nil end
            local flags = world.cvarInfo and world.cvarInfo[name] or {}
            return value, "0", false, false, flags.locked == true, flags.secure == true, flags.readOnly == true
        end,
        SetCVar = function(name, value)
            if world.cvars[name] == nil then return false end
            local flags = world.cvarInfo and world.cvarInfo[name] or {}
            -- A secure or read-only setting gives nothing back and raises nothing (the real call).
            if flags.secure or flags.readOnly then return nil end
            -- world.cvarIgnore[name]: the call says yes and the value does not change.
            if world.cvarIgnore and world.cvarIgnore[name] then return true end
            world.cvars[name] = tostring(value)
            -- The game announces the change at once, inside the call
            -- (CVAR_UPDATE is a SynchronousEvent, ConsoleDocumentation.lua).
            if c.snapshot and c.snapshot.event.CVAR_UPDATE then c:fire("CVAR_UPDATE", name, tostring(value)) end
            return true
        end,
    }, { SetCVar = true })

    -- CooldownViewerDocumentation.lua:11 and :76. world.cdm = { available = true, sets = { [category] = { ids } } }.
    Namespace("C_CooldownViewer", {
        IsCooldownViewerAvailable = function()
            local cdm = world.cdm or {}
            if cdm.available == false then return false, "not available" end
            return true, ""
        end,
        GetCooldownViewerCategorySet = function(category)
            local cdm = world.cdm or {}
            local set = cdm.sets and cdm.sets[category]
            if cdm.failCall then error("GetCooldownViewerCategorySet failed", 2) end
            if world.secrets[set] then return set end
            return set or {}
        end,
    })

    -- 0.28.0: C_ChatInfo.SendChatMessage(text, chatType) (ChatInfoDocumentation.lua:564-577), recorded
    -- in c.calls and kept in c.sent as { text =, chatType = }; world.chatLockdown refuses it, as the
    -- game does while chat is restricted.
    c.sent = {}
    Namespace("C_ChatInfo", {
        InChatMessagingLockdown = function() return world.chatLockdown and true or false end,
        SendChatMessage = function(text, chatType)
            if world.chatLockdown then error("C_ChatInfo.SendChatMessage(): chat messaging is restricted", 2) end
            c.sent[#c.sent + 1] = { text = text, chatType = chatType }
        end,
    }, { SendChatMessage = true })

    -- The mount journal (MountJournalDocumentation.lua: GetMountIDs 264, GetMountInfoByID 273,
    -- SummonByID 614, Dismiss 49), over world.mounts; none owned unless a test adds some.
    -- SummonByID puts the player on an owned, usable mount (world.mounted); Dismiss takes them off.
    local function MountById(id)
        for _, m in ipairs(world.mounts) do
            if m.id == id then return m end
        end
    end
    Namespace("C_MountJournal", {
        GetMountIDs = function()
            local out = {}
            for i, m in ipairs(world.mounts) do out[i] = m.id end
            return out
        end,
        GetMountInfoByID = function(id)
            local m = MountById(id)
            if not m then return end
            return m.name, 5000 + id, m.icon or (1000 + id), world.mounted == id, m.usable ~= false, 1,
                m.favourite and true or false, false, nil, false, m.collected ~= false, id, false
        end,
        SummonByID = function(id)
            local m = MountById(id)
            if m and m.collected ~= false and m.usable ~= false then world.mounted = id end
        end,
        Dismiss = function() world.mounted = nil end,
    }, { SummonByID = true, Dismiss = true })
    -- PlayerScriptDocumentation.lua:1399.
    Global("IsMounted", function() return world.mounted ~= nil end)
    -- PlayerScriptDocumentation.lua:1471-1478. world.resting is the state; c:fire("PLAYER_UPDATE_RESTING")
    -- (UnitDocumentation.lua:3992, no payload) is the event.
    Global("IsResting", function() return world.resting == true end)

    local function ItemAt(bag, slot)
        local b = world.bags[bag]
        return b and b[slot]
    end
    local function ItemData(itemID)
        for _, b in pairs(world.bags) do
            for _, it in pairs(b) do
                if type(it) == "table" and it.itemID == itemID then return it end
            end
        end
        return world.items and world.items[itemID]
    end
    Namespace("C_Container", {
        GetContainerNumSlots = function(bag) return world.bagSizes[bag] or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local it = ItemAt(bag, slot)
            if not it then return nil end
            return {
                iconFileID = 134400, stackCount = it.count or 1, isLocked = it.locked and true or false,
                quality = it.quality, isReadable = false, hasLoot = false,
                hyperlink = "|cff9d9d9d|Hitem:" .. it.itemID .. "::::::::|h[" .. (it.name or "Item") .. "]|h|r",
                isFiltered = false, hasNoValue = not (it.price and it.price > 0), itemID = it.itemID,
                isBound = false, itemName = it.name or "Item",
            }
        end,
        UseContainerItem = function(bag, slot)
            local it = ItemAt(bag, slot)
            if not it or it.locked then return end
            -- world.forbidUse: a test's function standing in for the game refusing the
            -- call (it fires ADDON_ACTION_FORBIDDEN synchronously, inside the call).
            if world.forbidUse then world.forbidUse(bag, slot) return end
            if world.merchant.open then
                world.money = world.money + (it.price or 0) * (it.count or 1)
                world.bags[bag][slot] = nil
            end
        end,
        SortBags = function() end,
        GetBackpackSellJunkDisabled = function() return world.ignoreJunk[0] and true or false end,
        GetBagSlotFlag = function(bag, flag)
            return flag == Enum.BagSlotFlags.ExcludeJunkSell and world.ignoreJunk[bag] and true or false
        end,
        -- 0.30.0 (ContainerDocumentation.lua:11): world.questGiver.freeSlots when a test gives it,
        -- else the empty slots of the backpack and the four bags.
        CalculateTotalNumberOfFreeBagSlots = function()
            local qg = world.questGiver
            if qg and qg.freeSlots ~= nil then return qg.freeSlots end
            local free = 0
            for bag = 0, 4 do
                for slot = 1, world.bagSizes[bag] or 0 do
                    if not ItemAt(bag, slot) then free = free + 1 end
                end
            end
            return free
        end,
    }, { UseContainerItem = true, SortBags = true })

    Namespace("C_Item", {
        -- name, link, quality, level, minLevel, type, subType, stackCount, equipLoc, texture, sellPrice, ...
        GetItemInfo = function(item)
            local it = ItemData(item)
            if not it or it.noData then return nil end -- noData: the item's data has not arrived from the server
            -- dbQuality / dbPrice: what the item database says when it differs from the bag slot.
            local quality, price = it.dbQuality or it.quality, it.dbPrice or it.price
            return it.name or "Item", "|Hitem:" .. it.itemID .. "|h", quality, 1, 1, "Junk", "Junk", 20, "",
                134400, price or 0, 15, 0, 0, 0, nil, false
        end,
        -- 0.30.0 (ItemDocumentation.lua:659-679): itemID, type, subtype, equip slot, icon, classID,
        -- subclassID for a required item of the quest giver's quests (looked up by its link);
        -- nothing for any other item.
        -- 0.33.0 (ItemDocumentation.lua:451-467 and 611-624): how many of an item the bags hold,
        -- and its picture (nothing for an unknown item), from world.items. Hidden when
        -- unitAnswerHidden names "GetItemCount" or "GetItemIconByID"; raises when unitCallFails does.
        GetItemCount = function(item)
            if world.unitCallFails.GetItemCount then error("GetItemCount failed", 2) end
            local it = world.items[item]
            local n = it and it.count or 0
            if world.unitAnswerHidden.GetItemCount then return c:secret(n) end
            return n
        end,
        GetItemIconByID = function(item)
            if world.unitCallFails.GetItemIconByID then error("GetItemIconByID failed", 2) end
            local it = world.items[item]
            local icon = it and it.icon or nil
            if icon ~= nil and world.unitAnswerHidden.GetItemIconByID then return c:secret(icon) end
            return icon
        end,
        GetItemInfoInstant = function(link)
            local qg = world.questGiver
            for _, q in ipairs(qg and qg.quests or {}) do
                for i, it in ipairs(q.page and q.page.items or {}) do
                    if it.link == link then return 5000 + i, "Quest", "Quest", "", 134400, it.classID, 0 end
                end
            end
            return nil
        end,
    })

    local function CoinText(copper)
        local g, s, cc = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
        local parts = {}
        if g > 0 then parts[#parts + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
        if s > 0 then parts[#parts + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
        if cc > 0 or #parts == 0 then parts[#parts + 1] = cc .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
        return table.concat(parts, " ")
    end
    Namespace("C_CurrencyInfo", { GetCoinTextureString = function(amount) return CoinText(amount) end })
    -- TextureUtilsDocumentation.lua: an AtlasInfo table, or nothing for an unknown atlas.
    Namespace("C_Texture", { GetAtlasInfo = function(atlas)
        if atlas == "bags-button-autosort-up" then return { width = 28, height = 26 } end
        -- The item buttons' JunkIcon (ContainerFrame.xml:139). world.noJunkCoin: a client without it.
        if atlas == "bags-junkcoin" and not world.noJunkCoin then return { width = 20, height = 18 } end
        if atlas == "common-dropdown-bg" and world.menuArt then return { width = 32, height = 32 } end
    end })

    local function NumPresets() return #PRESETS end
    -- 0.26.0 (H7): the project's rule is that the addon writes Edit Mode layouts only out of a
    -- fight (PE:RunOutOfCombat). EditModeManagerDocumentation.lua (forever branch) marks none of
    -- these four calls as protected or restricted, so the game would most likely take them; the
    -- stand-in still lets the call through, but records it as an error ("written in a fight"),
    -- so c:problems() and c:assertClean fail a test whose code skips the wait. Each such call is
    -- also kept in c.combatWrites (the call's name). Only with opts.combatWriteRule (the rule
    -- tests and the smoke test set it): the restriction probe makes such calls in fights on
    -- purpose, to see what the game allows.
    c.combatWrites = {}
    local function CombatWrite(name)
        if not world.inCombat then return end
        if not opts.combatWriteRule then return end
        c.combatWrites[#c.combatWrites + 1] = name
        Record("C_EditMode." .. name, "an Edit Mode layout written in a fight (the addon must wait with PE:RunOutOfCombat)")
    end
    Namespace("C_EditMode", {
        GetLayouts = function()
            if world.layoutsBroken then error("the stand-in's layout list is broken") end
            return DeepCopy(world.layouts)
        end,
        -- EditModeManagerDocumentation.lua:69: true for a name the game accepts.
        IsValidLayoutName = function(name)
            return type(name) == "string" and name ~= "" and not world.layoutNameRefused
        end,
        SetActiveLayout = function(index)
            CombatWrite("SetActiveLayout")
            if world.layoutCallFails.SetActiveLayout then error("the stand-in's SetActiveLayout fails") end
            if world.layoutsLag then return end
            if type(index) == "number" and index >= 1 and index <= NumPresets() + #world.layouts.layouts then
                world.layouts.activeLayout = index
            end
        end,
        -- Blizzard always sends the whole list, the presets first (EditModeManager.lua:1006-1009,
        -- 1567-1589), and activeLayout counts them. What the game does with any other list is
        -- unknown, so a list that does not start with the presets is recorded as an error.
        SaveLayouts = function(info)
            CombatWrite("SaveLayouts")
            if world.layoutCallFails.SaveLayouts then error("the stand-in's SaveLayouts fails") end
            local list = type(info) == "table" and info.layouts or {}
            for i = 1, NumPresets() do
                local l = list[i]
                if type(l) ~= "table" or l.layoutType ~= Enum.EditModeLayoutType.Preset or l.layoutIndex ~= i - 1 then
                    Record("C_EditMode.SaveLayouts", "the list does not start with the " .. NumPresets() .. " presets")
                    error("C_EditMode.SaveLayouts(): the list does not start with the presets", 2)
                end
            end
            local had = {}
            for _, l in ipairs(world.layouts.layouts) do
                if l.layoutType == Enum.EditModeLayoutType.Character then had[l.layoutName] = true end
            end
            local saved = {}
            for _, l in ipairs(list) do
                local new = l.layoutType == Enum.EditModeLayoutType.Character and not had[l.layoutName]
                if new and world.characterLayouts == "raise" then error("the stand-in's SaveLayouts refuses a new character layout") end
                if l.layoutType ~= Enum.EditModeLayoutType.Preset and not (new and world.characterLayouts == "drop") then
                    saved[#saved + 1] = DeepCopy(l)
                end
            end
            world.layouts = { layouts = saved, activeLayout = info.activeLayout or world.layouts.activeLayout }
        end,
        OnLayoutAdded = function(index, activate)
            CombatWrite("OnLayoutAdded")
            if world.layoutCallFails.OnLayoutAdded then error("the stand-in's OnLayoutAdded fails") end
            -- An index that holds no saved layout (counting the presets) is refused, as a real call
            -- on a missing layout plausibly would be.
            if type(index) ~= "number" or index <= NumPresets() or index > NumPresets() + #world.layouts.layouts then
                error("C_EditMode.OnLayoutAdded(): no layout at index " .. tostring(index), 2)
            end
            if activate and not world.layoutsLag then world.layouts.activeLayout = index end
        end,
        -- 0.26.0: what Blizzard's DeleteLayout calls after saving the list without the layout
        -- (EditModeManager.lua:1591-1597); the index counts the presets and is the layout's place
        -- before it was removed. What the game does with the active layout is not known. Blizzard's
        -- Lua never corrects activeLayout itself, so the stand-in's guess is that the game does:
        -- a layout removed before the active one moves the active index one down, and removing
        -- the active layout itself makes the first preset active. world.layoutDeleteStale = true
        -- is the other guess: the active index is left as SaveLayouts got it (it then names the
        -- next layout, or nothing), so the addon's own repair is tested too. A preset's index, or
        -- an index beyond where the list ended before the removal, is recorded as an error.
        OnLayoutDeleted = function(index)
            CombatWrite("OnLayoutDeleted")
            if world.layoutCallFails.OnLayoutDeleted then error("the stand-in's OnLayoutDeleted fails") end
            if type(index) ~= "number" or index <= NumPresets() or index > NumPresets() + #world.layouts.layouts + 1 then
                Record("C_EditMode.OnLayoutDeleted", "no layout was at index " .. tostring(index))
                error("C_EditMode.OnLayoutDeleted(): no layout was at index " .. tostring(index), 2)
            end
            if world.layoutDeleteStale or world.layoutsLag then return end
            local active = world.layouts.activeLayout
            if active == index then
                world.layouts.activeLayout = 1
            elseif active > index then
                world.layouts.activeLayout = active - 1
            end
        end,
        -- world.layoutImport: the layout the game would read out of any string (nil: the string is refused).
        ConvertStringToLayoutInfo = function(text) return world.layoutImport and DeepCopy(world.layoutImport) or nil end,
    }, { SetActiveLayout = true, SaveLayouts = true, OnLayoutAdded = true, OnLayoutDeleted = true })

    -- world.combatRestricted: the game's "Combat" addon restriction, which Blizzard's controller
    -- navigation asks instead of InCombatLockdown (RestrictedActionsDocumentation.lua).
    Namespace("C_RestrictedActions", {
        IsAddOnRestrictionActive = function(kind)
            return kind == 0 and (world.combatRestricted or world.inCombat) and true or false
        end,
    })

    Namespace("C_InputInterfaceStyle", {
        -- world.styleAnswer (0.24.0): "raise" raises, "secret" gives the style as a hidden value,
        -- "nil" gives nothing; nil answers the style plainly.
        GetCurrentStyle = function()
            local style = world.gamepadUI and Enum.InputDeviceInterfaceType.Gamepad or Enum.InputDeviceInterfaceType.Mkb
            if world.styleAnswer == "raise" then error("the stand-in's GetCurrentStyle fails") end
            if world.styleAnswer == "secret" then return c:secret(style) end
            if world.styleAnswer == "nil" then return nil end
            return style
        end,
    })

    Namespace("C_Map", {
        GetBestMapForUnit = function(unit)
            if unit ~= "player" then return nil end
            return world.player.map
        end,
        GetPlayerMapPosition = function(mapID, unit)
            local p = world.player
            if unit ~= "player" or world.instance or mapID ~= p.map or p.map == nil then return nil end
            return { x = p.x, y = p.y, GetXY = function(self) return self.x, self.y end }
        end,
        GetMapWorldSize = function(mapID)
            local m = world.maps[mapID]
            if not m then return 0, 0 end
            return m.width, m.height
        end,
        GetMapInfo = function(mapID)
            local m = world.maps[mapID]
            if not m then return nil end
            return { mapID = mapID, name = m.name, mapType = 3, parentMapID = m.parent or 0, flags = 0 }
        end,
    })

    local function QuestEntries() return world.questLog.quests end
    local function FindQuest(id)
        for _, q in ipairs(QuestEntries()) do
            if not q.header and q.id == id then return q end
        end
    end
    Namespace("C_QuestLog", {
        GetNumQuestLogEntries = function()
            local n, quests = 0, 0
            for _, q in ipairs(QuestEntries()) do
                n = n + 1
                if not q.header then quests = quests + 1 end
            end
            return n, quests
        end,
        GetInfo = function(i)
            local q = QuestEntries()[i]
            if not q then return nil end
            return {
                title = q.title or "", questLogIndex = i, questID = q.header and 0 or q.id, level = q.level or 10,
                difficultyLevel = q.level or 10, suggestedGroup = 0, isHeader = q.header and true or false,
                useMinimalHeader = false, sortAsNormalQuest = false, isTask = false, isBounty = false,
                isStory = false, isScaling = false, isOnMap = true, hasLocalPOI = false, isHidden = false,
                isAutoComplete = false, overridesSortOrder = false, readyForTranslation = true,
                isCollapsed = false, isInternalOnly = false, isAbandonOnDisable = false,
            }
        end,
        IsComplete = function(id) local q = FindQuest(id) return q and q.complete and true or false end,
        GetQuestObjectives = function(id)
            local q = FindQuest(id)
            local out = {}
            for i, o in ipairs(q and q.objectives or {}) do
                out[i] = { text = o.text or "", type = o.type or "monster", finished = o.finished and true or false,
                    numFulfilled = o.numFulfilled or (o.finished and 1 or 0), numRequired = o.numRequired or 1 }
            end
            return out
        end,
        IsOnQuest = function(id) return FindQuest(id) ~= nil end,
        -- 0.28.0 (QuestLogDocumentation.lua:1287, :1174): world.questMobs[unit], world.readyForTurnIn[id].
        UnitIsRelatedToActiveQuest = function(unit)
            if world.unitCallFails.UnitIsRelatedToActiveQuest then error("UnitIsRelatedToActiveQuest failed", 2) end
            return world.questMobs[unit] and true or false
        end,
        ReadyForTurnIn = function(id) return world.readyForTurnIn[id] and true or false end,
        GetTitleForQuestID = function(id) local q = FindQuest(id) return q and q.title or nil end,
        GetNumQuestWatches = function() return #(world.questLog.watched or {}) end,
        GetQuestIDForQuestWatchIndex = function(i) return (world.questLog.watched or {})[i] end,
        GetQuestTimers = function()
            local out = {}
            for i, seconds in ipairs(world.questTimers or {}) do
                out[i] = { questID = 900 + i, questTimer = world.questTimersSecret and c:secret(seconds) or seconds }
            end
            return out
        end,
    }, { GetQuestTimers = true })

    Namespace("C_SuperTrack", {
        GetSuperTrackedQuestID = function() return world.questLog.focus or 0 end,
        SetSuperTrackedQuestID = function(id) world.questLog.focus = (id ~= 0) and id or nil end,
    }, { SetSuperTrackedQuestID = true })

    -----------------------------------------------------------------------
    -- 0.30.0 (QuestAuto.lua, Auto turn-in): a quest giver and the game's quest window, from
    -- Blizzard_UIPanels_Game/Mainline/QuestFrame.lua (one window for mouse and controller: the
    -- greeting list, the progress page, the reward page), Shared/GossipFrameShared.lua (the gossip
    -- list; a quest button's ID is its quest ID, :55-63) and GossipInfoDocumentation.lua.
    --
    -- world.questGiver (c:questGiver(def) sets it; nil: nobody to talk to) = {
    --   guid       UnitGUID("npc") / ("questnpc") while one of its windows is open (nil: no NPC,
    --              as for the tracker's completion popup or a quest from an item)
    --   kind       "gossip" (GossipFrame, C_GossipInfo) or "greeting" (QuestFrame's greeting list)
    --   textureKit GOSSIP_SHOW's payload (set: a custom gossip window, CustomGossipFrameBase.lua:46-55)
    --   quests     { { id, title, complete, ignored, page = { completable (nil reads true), money,
    --              currencies, items = { { link, classID } } (the required items; numItems overrides
    --              their count), choices, rewards } } }. Any value may be a c:secret or the wrong type.
    --   window     nil | "gossip" | "greeting" | "progress" | "reward"; current: the quest on a page
    --   freeSlots  C_Container.CalculateTotalNumberOfFreeBagSlots's answer (nil: counted from the bags)
    --   react      true: the game answers the addon's calls 0.2 s later: a select opens the quest's
    --              progress page (a gossip list closes first, GOSSIP_CLOSED continuing), CompleteQuest
    --              its reward page, GetQuestReward hands it in (out of the quest log, QUEST_TURNED_IN,
    --              QUEST_FINISHED, then the list again while quests are left)
    --   refuse     { [function name] = true }: that call fires ADDON_ACTION_FORBIDDEN inside it (the
    --              game refusing an addon) and does nothing
    --   offers     (Auto accept) the quests it offers: { { id, title, trivial, repeatable, frequency,
    --              ignored, legendary, important, meta, page = { autoAccept, pvp } } }; the "detail" window shows one (QUEST_DETAIL, its
    --              payload the quest's startItem). With react, a select of an offer opens its detail
    --              page and AcceptQuest takes it (into the quest log, QUEST_ACCEPTED, QUEST_FINISHED,
    --              then the list again while quests or offers are left)
    -- }
    -- The windows' shown state is set directly (no Show or Hide call is logged for the stand-in);
    -- a Set..., Show or Hide the addon calls on QuestFrame or GossipFrame is logged in c.calls.
    -----------------------------------------------------------------------
    local questFrame = Blizz("Frame", "QuestFrame", UIParent)
    W[questFrame].shown = false
    LogBlizzardMutations(questFrame, "QuestFrame")
    local gossipFrame = Blizz("Frame", "GossipFrame", UIParent)
    W[gossipFrame].shown = false
    LogBlizzardMutations(gossipFrame, "GossipFrame")

    local function QG() return world.questGiver end
    -- The quest on the progress or reward page, and its page table.
    local function OnPage()
        local qg = QG()
        local q = qg and (qg.window == "progress" or qg.window == "reward" or qg.window == "detail") and qg.current or nil
        return q, (q and q.page) or {}
    end
    local function ListQuests(window)
        local qg = QG()
        if not qg or qg.window ~= window then return {} end
        return qg.quests
    end
    local function Refused(name)
        local qg = QG()
        if qg and qg.refuse and qg.refuse[name] then
            c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", name .. "()")
            return true
        end
        return false
    end
    local function Later(fn)
        local qg = QG()
        if qg and qg.react then After(0.2, fn) end
    end
    local function ShowWindow(window, quest)
        local qg = QG()
        qg.window, qg.current = window, quest
        W[questFrame].shown = window == "greeting" or window == "progress" or window == "reward" or window == "detail"
        W[gossipFrame].shown = window == "gossip"
        if window == "gossip" then c:fire("GOSSIP_SHOW", qg.textureKit)
        elseif window == "greeting" then c:fire("QUEST_GREETING")
        elseif window == "detail" then c:fire("QUEST_DETAIL", quest.startItem)
        elseif window == "progress" then c:fire("QUEST_PROGRESS")
        elseif window == "reward" then c:fire("QUEST_COMPLETE") end
    end
    local function CloseWindows(continuing)
        local qg = QG()
        local was = qg.window
        qg.window, qg.current = nil, nil
        W[questFrame].shown, W[gossipFrame].shown = false, false
        if was == "gossip" then c:fire("GOSSIP_CLOSED", continuing and true or false)
        elseif was then c:fire("QUEST_FINISHED") end
    end
    c._questWindow = { show = ShowWindow, close = CloseWindows }
    local function ByID(id)
        for _, q in ipairs(QG().quests) do if q.id == id then return q end end
    end
    local function HandIn(q)
        local qg = QG()
        for i = #qg.quests, 1, -1 do if qg.quests[i] == q then table.remove(qg.quests, i) end end
        local log = world.questLog.quests
        for i = #log, 1, -1 do if log[i].id == q.id then table.remove(log, i) end end
        c:fire("QUEST_TURNED_IN", q.id, 0, 0)
        CloseWindows(false)
        if #qg.quests > 0 or #(qg.offers or {}) > 0 then ShowWindow(qg.kind) end
    end
    -- The offered quests of a list window, and one by its quest ID.
    local function Offers(window)
        local qg = QG()
        if not qg or qg.window ~= window then return {} end
        return qg.offers or {}
    end
    local function OfferByID(id)
        for _, q in ipairs(QG().offers or {}) do if q.id == id then return q end end
    end
    -- AcceptQuest went through: the quest leaves the offers for the quest log.
    local function Accept(q)
        local qg = QG()
        for i = #qg.offers, 1, -1 do if qg.offers[i] == q then table.remove(qg.offers, i) end end
        local log = world.questLog.quests
        log[#log + 1] = { id = q.id, title = q.title, complete = false, objectives = {} }
        c:fire("QUEST_ACCEPTED", q.id)
        CloseWindows(false)
        if #qg.quests > 0 or #qg.offers > 0 then ShowWindow(qg.kind) end
    end

    Global("UnitGUID", function(unit)
        local qg = QG()
        if unit == "npc" or unit == "questnpc" then return qg and qg.window and qg.guid or nil end
        if unit == "player" then return "Player-1-00000001" end
        local u = world.units[unit]
        return u and u.guid or nil
    end)
    -- QuestFrame.lua's pages read these; 0 / "" when no quest page is open.
    Global("GetQuestID", function() local q = OnPage() return q and q.id or 0 end)
    Global("GetTitleText", function() local q = OnPage() return q and q.title or "" end)
    Global("IsQuestCompletable", function()
        local _, p = OnPage()
        if p.completable == nil then return true end
        return p.completable
    end)
    Global("GetQuestMoneyToGet", function() local _, p = OnPage() return p.money or 0 end)
    Global("GetNumQuestCurrencies", function() local _, p = OnPage() return p.currencies or 0 end)
    Global("GetNumQuestItems", function()
        local _, p = OnPage()
        if p.numItems ~= nil then return p.numItems end
        return #(p.items or {})
    end)
    Global("GetQuestItemLink", function(kind, i)
        local _, p = OnPage()
        local it = kind == "required" and p.items and p.items[i]
        return it and it.link or nil
    end)
    Global("GetNumQuestChoices", function() local _, p = OnPage() return p.choices or 0 end)
    Global("GetNumQuestRewards", function() local _, p = OnPage() return p.rewards or 0 end)
    -- The detail page (QuestFrame.lua:570, :640): false when no offer's page is open.
    Global("QuestGetAutoAccept", function()
        local q, p = OnPage()
        if not q or QG().window ~= "detail" or p.autoAccept == nil then return false end
        return p.autoAccept
    end)
    Global("QuestFlagsPVP", function()
        local q, p = OnPage()
        if not q or QG().window ~= "detail" or p.pvp == nil then return false end
        return p.pvp
    end)
    Global("AcceptQuest", function()
        if Refused("AcceptQuest") then return end
        local q = OnPage()
        if q and QG().window == "detail" then Later(function() Accept(q) end) end
    end, true)
    -- The greeting list's offers (QuestFrame.lua:337, :393-396, :476).
    Global("GetNumAvailableQuests", function() return #Offers("greeting") end)
    Global("GetAvailableQuestInfo", function(i)
        local q = Offers("greeting")[i]
        if not q then return nil end
        return q.trivial or false, q.frequency or 0, q.repeatable or false, q.legendary or false, q.id,
            q.important or false, q.meta or false, 0
    end)
    Global("SelectAvailableQuest", function(i)
        if Refused("SelectAvailableQuest") then return end
        local q = Offers("greeting")[i]
        if q then Later(function() ShowWindow("detail", q) end) end
    end, true)
    -- The greeting list (QuestFrame.lua:333-370).
    Global("GetNumActiveQuests", function() return #ListQuests("greeting") end)
    Global("GetActiveTitle", function(i)
        local q = ListQuests("greeting")[i]
        if not q then return nil end
        return q.title, q.complete
    end)
    Global("GetActiveQuestID", function(i)
        local q = ListQuests("greeting")[i]
        return q and q.id or nil
    end)
    Global("SelectActiveQuest", function(i)
        if Refused("SelectActiveQuest") then return end
        local q = ListQuests("greeting")[i]
        if q then Later(function() ShowWindow("progress", q) end) end
    end, true)
    Global("CompleteQuest", function()
        if Refused("CompleteQuest") then return end
        local q = OnPage()
        if q and QG().window == "progress" then Later(function() ShowWindow("reward", q) end) end
    end, true)
    Global("GetQuestReward", function()
        if Refused("GetQuestReward") then return end
        local q = OnPage()
        if q and QG().window == "reward" then Later(function() HandIn(q) end) end
    end, true)
    Namespace("C_GossipInfo", {
        -- GossipQuestUIInfo (GossipInfoDocumentation.lua:403-419).
        GetActiveQuests = function()
            local out = {}
            for i, q in ipairs(ListQuests("gossip")) do
                out[i] = { title = q.title, questLevel = 10, isTrivial = false, frequency = 0, repeatable = false,
                    isComplete = q.complete, isLegendary = false, isIgnored = q.ignored or false, questID = q.id,
                    isImportant = false, isMeta = false, questInfoID = 0 }
            end
            return out
        end,
        GetAvailableQuests = function()
            local out = {}
            for i, q in ipairs(Offers("gossip")) do
                out[i] = { title = q.title, questLevel = 10, isTrivial = q.trivial or false, frequency = q.frequency or 0,
                    repeatable = q.repeatable or false, isComplete = false, isLegendary = q.legendary or false,
                    isIgnored = q.ignored or false, questID = q.id, isImportant = q.important or false,
                    isMeta = q.meta or false, questInfoID = 0 }
            end
            return out
        end,
        -- The game's gossip button passes the quest ID (GossipFrameShared.lua:45-52).
        SelectAvailableQuest = function(questID)
            if Refused("C_GossipInfo.SelectAvailableQuest") then return end
            local q = QG() and QG().window == "gossip" and OfferByID(questID)
            if q then
                Later(function()
                    CloseWindows(true)
                    ShowWindow("detail", q)
                end)
            end
        end,
        SelectActiveQuest = function(questID)
            if Refused("C_GossipInfo.SelectActiveQuest") then return end
            local q = QG() and QG().window == "gossip" and ByID(questID)
            if q then
                Later(function()
                    CloseWindows(true)
                    ShowWindow("progress", q)
                end)
            end
        end,
    }, { SelectActiveQuest = true, SelectAvailableQuest = true })

    -----------------------------------------------------------------------
    -- Global functions (each must be in the snapshot)
    -----------------------------------------------------------------------
    -- The one template modelled: CooldownFrameTemplate (Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3:
    -- hidden, all points on its parent). world.noCooldownFrames: this client has no
    -- Cooldown frame type; world.noCooldownTemplate: it has no such template.
    Global("CreateFrame", function(kind, name, parent, template)
        if not CREATABLE[kind] or (kind == "Cooldown" and world.noCooldownFrames)
            or (kind == "StatusBar" and world.noStatusBars) then
            error("CreateFrame(): Unknown frame type '" .. tostring(kind) .. "'", 2)
        end
        local cooldownTemplate = kind == "Cooldown" and template == "CooldownFrameTemplate" and not world.noCooldownTemplate
        local auraTemplate = kind == "AuraContainer" and template == "CustomAuraContainerTemplate" and world.auraContainer
        if kind == "AuraContainer" and not world.auraContainer then
            error("CreateFrame(): Unknown frame type 'AuraContainer'", 2)
        end
        -- 0.32.0: SecureUnitButtonTemplate (Blizzard_FrameXML/SecureTemplates.xml:21-25), a
        -- protected button whose click is the game's own (c:click). world.noSecureTemplate: this
        -- client has no such template.
        local unitTemplate = kind == "Button" and template == "SecureUnitButtonTemplate" and not world.noSecureTemplate
        if template ~= nil and not cooldownTemplate and not auraTemplate and not unitTemplate then
            error("CreateFrame(): templates are not modelled by the stand-in (" .. tostring(template) .. ")", 2)
        end
        if name ~= nil and type(name) ~= "string" then error("CreateFrame(): name must be a string", 2) end
        local w = CreateWidget(kind, name, parent)
        if unitTemplate then
            W[w].protected, W[w].secureUnit, W[w].attributes = true, true, {}
            secureFrames[#secureFrames + 1] = w
        end
        if kind == "AuraContainer" then c:_makeAuraContainer(w) end
        if kind == "Cooldown" then
            -- Documented as protected (FrameAPICooldownDocumentation.lua:281; refused with the
            -- game's secret numbers): a call is recorded in c.cdCalls, so a test can see whether
            -- one was made. A secret number raises, as the game refuses one from addon code.
            -- 0.31.0 (the totems' second way): in a fight it raises (what the restriction probe
            -- saw on the device), and with world.cooldownNumbersRefused it raises out of one too.
            -- rec.cooldown = { start =, duration = }, and the frame shows.
            rawset(w, "SetCooldown", function(self, start, duration)
                c.cdCalls[#c.cdCalls + 1] = { frame = self, method = "SetCooldown", args = Pack(start, duration) }
                if world.secrets[start] or world.secrets[duration] then
                    error("SetCooldown(): Secret values are only allowed during untainted execution", 2)
                end
                if world.inCombat then error("SetCooldown(): not allowed from addon code in a fight", 2) end
                if world.cooldownNumbersRefused then error("SetCooldown(): refused", 2) end
                W[self].cooldown = { start = start, duration = duration }
                W[self].shown = true
            end)
            if world.noCountdownFont then rawset(w, "SetCountdownFont", false) end
            if cooldownTemplate then
                W[w].shown = false
                W[w].drawBling, W[w].drawEdge = true, true
                if parent then w:SetAllPoints(parent) end
            end
        end
        return w
    end)
    -- FontDocumentation.lua:26-87: the font's facts, and whether the game's own text-size setting
    -- scales it. Takes the object or its name; nothing for one that is not there.
    if snap.global.GetFontInfo then
        Global("GetFontInfo", function(font)
            if world.unitCallFails.GetFontInfo then error("GetFontInfo failed", 2) end
            if type(font) == "string" then font = rawget(env, font) end
            if not IsWidget(font) or W[font].type ~= "Font" then return nil end
            local f = FontOf(W[font])
            local name = W[font].name
            return { height = f and f[2] or 0, outline = "", fontObject = font,
                canBeUserScaled = world.fontUserScaled[name] == true }
        end)
    end
    -- ClassColors.lua:1-30: a colour for each class file name; a hidden key is an error, as a hidden
    -- value used as a table key is in the game.
    if snap.global.RAID_CLASS_COLORS then
        local colours = {
            WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 },
            HUNTER = { r = 0.67, g = 0.83, b = 0.45 }, PRIEST = { r = 1.00, g = 1.00, b = 1.00 },
            DRUID = { r = 1.00, g = 0.49, b = 0.04 }, ROGUE = { r = 1.00, g = 0.96, b = 0.41 },
        }
        rawset(env, "RAID_CLASS_COLORS", setmetatable(colours, { __index = function(_, k)
            if world.secrets[k] then error("attempt to use a secret value as a table key", 2) end
            return nil
        end }))
    end
    Global("CreateFont", function(name)
        if type(name) ~= "string" then error("CreateFont(): name expected", 2) end
        local f = CreateWidget("Font", name, nil, {})
        return f
    end)
    Global("Ambiguate", function(name, context)
        local short, realm = name:match("^([^%-]+)%-(.+)$")
        if short and (realm == world.realm or context == "short") then return short end
        return name
    end)
    -- UnitDocumentation.lua:2489-2503 (the stand-in knows only the player's own name;
    -- the realm is not returned for the player, as in the game) and ConnectionDocumentation.lua:69-75.
    -- UnitDocumentation.lua:572: the unit's portrait drawn on a texture. Kept as the texture's
    -- `portrait`; world.portraitError: the call raises.
    Global("SetPortraitTexture", function(texture, unit)
        if world.portraitError then error("SetPortraitTexture failed", 2) end
        if not IsWidget(texture) or W[texture].type ~= "Texture" then error("SetPortraitTexture(): texture expected", 2) end
        local st = W[texture]
        st.portrait, st.atlas, st.color = unit, nil, nil
        st.texture = "Portrait:" .. tostring(unit)
    end, true)
    -- 0.17.0: the unit functions the slim bars read (UnitDocumentation.lua; see world.units).
    local function UnitFn(name, fn)
        Global(name, function(...)
            if world.unitCallFails[name] then error(name .. " failed", 2) end
            return fn(...)
        end)
    end
    -- A value the game may hide in a fight: secret while world.unitSecret is set.
    local function Hid(v)
        if world.unitSecret and v ~= nil then return c:secret(v) end
        return v
    end
    -- An answer documented as never hidden: secret only when a test says so (unitAnswerHidden).
    local function Open(name, v)
        if world.unitAnswerHidden[name] then return c:secret(v) end
        return v
    end
    UnitFn("UnitName", function(unit)
        local u = world.units[unit]
        if unit == "player" and not (u and u.name) then return world.playerName, world.playerSurname end
        if not u then return nil end
        return Hid(u.name), Hid(u.surname)
    end)
    -- 0.20.0 (UnitDocumentation.lua:536; how the game tells a surname from a realm's name,
    -- Blizzard_UnitPopup/Mainline/UnitPopupUtils.lua:126-131). Only once the audit lists it.
    if snap.global.RegionalUniqueNamesEnabled then
        Global("RegionalUniqueNamesEnabled", function()
            if world.unitCallFails.RegionalUniqueNamesEnabled then error("RegionalUniqueNamesEnabled failed", 2) end
            return Open("RegionalUniqueNamesEnabled", world.regionalNames)
        end, true)
    end
    UnitFn("UnitExists", function(unit) return Open("UnitExists", world.units[unit] ~= nil) end)
    -- 0.25.0 (UnitDocumentation.lua:1506-1522; CurveConstants.lua:9-12): the health left as a part of
    -- 1, or from 0 to 100 with the game's curve CurveConstants.ScaleTo100; hidden as the health is.
    -- Logged in c.calls.
    if snap.global.CurveConstants then rawset(env, "CurveConstants", { ScaleTo100 = { curve = "ScaleTo100" } }) end
    if snap.global.UnitHealthPercent then
        Global("UnitHealthPercent", function(unit, usePredicted, curve)
            if world.unitCallFails.UnitHealthPercent then error("UnitHealthPercent failed", 2) end
            local u = world.units[unit]
            local most = u and u.healthMax or 0
            local v = most > 0 and (u.health or 0) / most or 0
            local curves = rawget(env, "CurveConstants")
            if curve ~= nil and curves and curve == curves.ScaleTo100 then v = v * 100
            elseif type(curve) == "table" and type(curve.Evaluate) == "function" then v = curve:Evaluate(v) end -- 0.28.0: a curve of our own
            return Hid(v)
        end, true)
    end
    UnitFn("UnitHealth", function(unit) local u = world.units[unit] return Hid(u and u.health or 0) end)
    UnitFn("UnitHealthMax", function(unit) local u = world.units[unit] return Hid(u and u.healthMax or 0) end)
    -- 0.24.0: with a power type of 0 (Enum.PowerType.Mana) the unit's `mana` when it has one (a
    -- druid in a form: UnitDocumentation.lua:2732-2747, the second argument).
    UnitFn("UnitPower", function(unit, kind)
        local u = world.units[unit]
        if kind == 0 and u and u.mana ~= nil then return Hid(u.mana) end
        return Hid(u and u.power or 0)
    end)
    -- 0.24.0 (UnitDocumentation.lua:91-106): the unit's comboPoints on `target`; 0 when that target
    -- is not there. Hidden with world.unitSecret (power restricted). Logged in c.calls.
    if snap.global.GetComboPoints then
        Global("GetComboPoints", function(unit, target)
            if world.unitCallFails.GetComboPoints then error("GetComboPoints failed", 2) end
            local u = world.units[unit]
            local n = (u and world.units[target]) and (u.comboPoints or 0) or 0
            return Hid(n)
        end, true)
    end
    UnitFn("UnitPowerMax", function(unit, kind)
        local u = world.units[unit]
        if kind == 0 and u and u.manaMax ~= nil then return Hid(u.manaMax) end
        return Hid(u and u.powerMax or 0)
    end)
    -- :2859: the power's number and its token; nothing for a unit that is not there.
    UnitFn("UnitPowerType", function(unit)
        local u = world.units[unit]
        if not u then return end
        local token = u.powerToken or "MANA"
        return ({ MANA = 0, RAGE = 1, FOCUS = 2, ENERGY = 3 })[token] or 0, Open("UnitPowerType", token)
    end)
    UnitFn("UnitLevel", function(unit) local u = world.units[unit] return Open("UnitLevel", u and u.level or 0) end)
    UnitFn("UnitCanAttack", function(_, unit)
        local u = world.units[unit]
        return Open("UnitCanAttack", u ~= nil and u.attackable == true)
    end)
    UnitFn("UnitIsTapDenied", function(unit) local u = world.units[unit] return u ~= nil and u.tapped == true end)
    -- 0.24.0, the target bar's marks (UnitDocumentation.lua:966, 1824, 1931, 2319, 2983, 3034;
    -- PlayerInfoDocumentation.lua:64; RaidMarkersDocumentation.lua:55-68), from the unit's
    -- classification ("normal" when not given), boss, dead, questBoss, reaction (UnitReaction's
    -- answer toward the player; nil: none), selection ({ r, g, b }; else red, yellow or green by
    -- the reaction), difficulty (0-4; 2 when not given) and raidMarker (an index, always given back
    -- as a secret value; nil: a plain nil). world.raidMarkerHiddenNil: a target with no marker
    -- gives a secret that stands for nothing. Each is documented as never hidden except the marker.
    local function Unit(name, fn)
        if snap.global[name] then UnitFn(name, fn) end
    end
    Unit("UnitClassification", function(unit)
        local u = world.units[unit]
        return Open("UnitClassification", u and u.classification or "normal")
    end)
    Unit("UnitIsBossMob", function(unit) local u = world.units[unit] return Open("UnitIsBossMob", u ~= nil and u.boss == true) end)
    Unit("UnitIsDeadOrGhost", function(unit)
        local u = world.units[unit]
        return Open("UnitIsDeadOrGhost", u ~= nil and (u.dead == true or u.ghost == true))
    end)
    -- 0.24.0, the small states and the PvP mark (UnitDocumentation.lua:1207, 1855, 1916, 2008,
    -- 2225, 2241, 2271, 2395, 3279; ThreatDocumentation.lua:10), from the unit's player (true for a
    -- player; "player" always is one), offline, dead, ghost (UnitIsDead is false for a ghost, as
    -- the game's), unconscious, pvp, ffa, faction ("Alliance" for the player when not given; nil:
    -- "Neutral") and threat (0-3, nil: none). world.threatSecret: UnitThreatSituation's answer is
    -- secret (threat restricted); world.identitySecret: UnitIsPVP's is (identity restricted).
    -- Each other answer is documented as never hidden (unitAnswerHidden makes it secret).
    -- UnitThreatSituation, UnitIsPVP and GetThreatStatusColor are logged in c.calls.
    Unit("UnitIsPlayer", function(unit)
        local u = world.units[unit]
        return Open("UnitIsPlayer", u ~= nil and (unit == "player" or u.player == true))
    end)
    -- 0.32.1 (UnitDocumentation.lua:2410; SecretWhenUnitComparisonRestricted): whether two unit
    -- names stand for the same one. "target" is the unit a secure unit button's click last
    -- targeted (c.targeted). Hidden with world.unitSecret. Logged in c.calls.
    Unit("UnitIsUnit", function(a, b)
        Log("UnitIsUnit", a, b)
        local function Real(u)
            if u == "target" and c.targeted ~= nil then return world.units[c.targeted] end
            return world.units[u]
        end
        local ua, ub = Real(a), Real(b)
        return Hid(Open("UnitIsUnit", ua ~= nil and ua == ub))
    end)
    Unit("UnitIsConnected", function(unit)
        local u = world.units[unit]
        return Open("UnitIsConnected", u ~= nil and u.offline ~= true)
    end)
    Unit("UnitIsDead", function(unit)
        local u = world.units[unit]
        return Open("UnitIsDead", u ~= nil and u.dead == true and u.ghost ~= true)
    end)
    Unit("UnitIsGhost", function(unit) local u = world.units[unit] return Open("UnitIsGhost", u ~= nil and u.ghost == true) end)
    Unit("UnitIsUnconscious", function(unit)
        local u = world.units[unit]
        return Open("UnitIsUnconscious", u ~= nil and u.unconscious == true)
    end)
    Unit("UnitIsPVPFreeForAll", function(unit) local u = world.units[unit] return Open("UnitIsPVPFreeForAll", u ~= nil and u.ffa == true) end)
    Unit("UnitFactionGroup", function(unit)
        local u = world.units[unit]
        if not u then return nil end
        local tag = u.faction or (unit == "player" and "Alliance") or "Neutral"
        return Open("UnitFactionGroup", tag), tag
    end)
    if snap.global.UnitIsPVP then
        Global("UnitIsPVP", function(unit)
            if world.unitCallFails.UnitIsPVP then error("UnitIsPVP failed", 2) end
            local u = world.units[unit]
            local v = u ~= nil and u.pvp == true
            if world.identitySecret then return c:secret(v) end
            return v
        end, true)
    end
    if snap.global.UnitThreatSituation then
        Global("UnitThreatSituation", function(unit)
            if world.unitCallFails.UnitThreatSituation then error("UnitThreatSituation failed", 2) end
            local u = world.units[unit]
            local v = u and u.threat
            if world.threatSecret then return c:secret(v) end
            return v
        end, true)
    end
    -- The game's colours for the four states (the threat indicator's, as the game gives them); a
    -- secret argument raises (SecretArguments "AllowedWhenUntainted": not from an addon).
    if snap.global.GetThreatStatusColor then
        local THREAT = { [0] = { 0.69, 0.69, 0.69 }, { 1, 1, 0.47 }, { 1, 0.6, 0 }, { 1, 0, 0 } }
        Global("GetThreatStatusColor", function(status)
            if status ~= nil and world.secrets[status] then error("GetThreatStatusColor(): a secret value is not allowed", 2) end
            local col = THREAT[status]
            if not col then error("GetThreatStatusColor(): status 0-3 expected", 2) end
            return col[1], col[2], col[3]
        end, true)
    end
    Unit("UnitIsQuestBoss", function(unit) local u = world.units[unit] return Open("UnitIsQuestBoss", u ~= nil and u.questBoss == true) end)
    Unit("UnitReaction", function(unit)
        local u = world.units[unit]
        if not u or u.reaction == nil then return nil end
        return Open("UnitReaction", u.reaction)
    end)
    Unit("UnitSelectionColor", function(unit)
        local u = world.units[unit]
        local col = u and u.selection
        if not col then
            local r = u and u.reaction or 4
            col = (r < 4 and { 1, 0, 0 }) or (r == 4 and { 1, 1, 0 }) or { 0, 1, 0 }
        end
        return Open("UnitSelectionColor", col[1]), Open("UnitSelectionColor", col[2]), Open("UnitSelectionColor", col[3]), 1
    end)
    if snap.global.GetRaidTargetIndex then
        Global("GetRaidTargetIndex", function(unit)
            if world.unitCallFails.GetRaidTargetIndex then error("GetRaidTargetIndex failed", 2) end
            local u = world.units[unit]
            local index = u and u.raidMarker
            if index == nil then
                if world.raidMarkerHiddenNil then return c:secret(nil) end
                return nil
            end
            return c:secret(index)
        end, true)
    end
    Namespace("C_PlayerInfo", {
        GetContentDifficultyCreatureForPlayer = function(unit)
            local u = world.units[unit]
            return u and u.difficulty or 2
        end,
    }, { GetContentDifficultyCreatureForPlayer = true })
    -- Blizzard_FrameXMLBase/Constants.lua:195-203 (the colours only).
    if snap.global.QuestDifficultyColors then
        rawset(env, "QuestDifficultyColors", {
            impossible = { r = 1.00, g = 0.10, b = 0.10 }, verydifficult = { r = 1.00, g = 0.50, b = 0.25 },
            difficult = { r = 1.00, g = 0.82, b = 0.00 }, standard = { r = 0.25, g = 0.75, b = 0.25 },
            trivial = { r = 0.50, g = 0.50, b = 0.50 }, header = { r = 0.70, g = 0.70, b = 0.70 },
            disabled = { r = 0.498, g = 0.498, b = 0.498 },
        })
    end
    -- 0.24.0 (UnitDocumentation.lua:930-946): the class's file name and its number; nothing when
    -- world.class is nil; hidden when a test says so (unitAnswerHidden, as identity restricted).
    -- Logged in c.calls, so a test can see when the class is read.
    if snap.global.UnitClassBase then
        local CLASS_ID = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
        Global("UnitClassBase", function(unit)
            if world.unitCallFails.UnitClassBase then error("UnitClassBase failed", 2) end
            local u = world.units[unit]
            local file = (u and u.class) or (unit == "player" and world.class) or nil
            if file == nil then return end
            return Open("UnitClassBase", file), CLASS_ID[file] or 0
        end, true)
    end
    -- 0.33.0 (the ammo and shard count): whether the player's class uses ammo
    -- (UnitDocumentation.lua:3359-3372), the ammo slot's number, and what is equipped in it, as the
    -- game's character window reads them (PaperDollFrame.lua:1517, 1958, 2178, 2185). Each call
    -- is logged in c.calls.
    if snap.global.UnitUsesAmmo then
        Global("UnitUsesAmmo", function(unit)
            if world.unitCallFails.UnitUsesAmmo then error("UnitUsesAmmo failed", 2) end
            return Open("UnitUsesAmmo", unit == "player" and world.usesAmmo == true)
        end, true)
    end
    Namespace("C_PaperDollInfo", {
        GetInventorySlotInfo = function(name)
            if world.unitCallFails.GetInventorySlotInfo then error("GetInventorySlotInfo failed", 2) end
            if name ~= "AmmoSlot" or world.ammoSlot == nil then return end
            return Open("GetInventorySlotInfo", world.ammoSlot), 136520, false
        end,
    }, { GetInventorySlotInfo = true })
    if snap.global.GetInventoryItemTexture then
        Global("GetInventoryItemTexture", function(unit, slot)
            if world.unitCallFails.GetInventoryItemTexture then error("GetInventoryItemTexture failed", 2) end
            local a = (unit == "player" and slot == world.ammoSlot) and world.ammo or nil
            if not (a and a.texture ~= nil) then return nil end
            return Open("GetInventoryItemTexture", a.texture)
        end, true)
    end
    if snap.global.GetInventoryItemCount then
        Global("GetInventoryItemCount", function(unit, slot)
            if world.unitCallFails.GetInventoryItemCount then error("GetInventoryItemCount failed", 2) end
            local a = (unit == "player" and slot == world.ammoSlot) and world.ammo or nil
            return Open("GetInventoryItemCount", a and a.count or 1)
        end, true)
    end
    -- 0.24.0, the pet row (PetInfoDocumentation.lua:26-45; TotemDocumentation.lua:59-80), from
    -- world.petHappiness, world.petFood and world.totems; each call is logged in c.calls.
    Namespace("C_PetInfo", {
        GetPetHappiness = function()
            if world.unitCallFails.GetPetHappiness then error("GetPetHappiness failed", 2) end
            local h = world.petHappiness
            if not h then return end
            return h[1], h[2], h[3]
        end,
        GetPetFoodTypes = function()
            local out = {}
            for i, food in ipairs(world.petFood or {}) do out[i] = food end
            return out
        end,
    }, { GetPetHappiness = true, GetPetFoodTypes = true })
    if snap.global.GetTotemInfo then
        Global("GetTotemInfo", function(slot)
            if world.unitCallFails.GetTotemInfo then error("GetTotemInfo failed", 2) end
            local function S(v) if world.totemsHidden then return c:secret(v) end return v end
            local t = world.totems[slot]
            if not t then return S(false), S(""), S(0), S(0), S(0), S(1), S(0) end
            local function N(v) if world.totemNumbersHidden then return c:secret(v) end return S(v) end
            return S(true), S(t.name or "Totem"), N(t.start or 0), N(t.duration or 0), S(t.icon or 0), S(1), S(t.spellID or 0)
        end, true)
    end
    -- TotemDocumentation.lua:44-57: the slot's duration object, { duration = seconds } as the
    -- stand-in's duration objects are (C_ActionBar.GetActionCooldownDuration below); a slot with
    -- no totem gives a zero one. world.totemDurationHidden: a secret value; world.totemDurationNil:
    -- nothing (a plain nil). The failing cases (0.31.0): world.unitCallFails.GetTotemDuration (it
    -- raises), world.durationObjectRefused (the Cooldown refuses the object), and
    -- world.totemNumbersHidden (GetTotemInfo's start time and length alone are secret values).
    if snap.global.GetTotemDuration then
        Global("GetTotemDuration", function(slot)
            if world.unitCallFails.GetTotemDuration then error("GetTotemDuration failed", 2) end
            if world.totemDurationNil then return nil end
            local t = world.totems[slot]
            local object = { duration = t and t.duration or 0, start = t and t.start or 0 }
            if world.totemDurationHidden then return c:secret(object) end
            return object
        end, true)
    end
    -- 0.24.0, your debuffs on the target (UnitAuraDocumentation.lua:208, 286, 128), from a unit's
    -- auras (see world). GetAuraDataByIndex: the index-th aura that passes the filter ("HARMFUL"
    -- leaves out the buffs, "PLAYER" the auras of others), as an AuraData table { icon,
    -- auraInstanceID, applications, duration, expirationTime, sourceUnit }; nothing past the last.
    -- GetAuraDuration and GetAuraApplicationDisplayCount take the aura's instance ID; both refuse
    -- a secret one (SecretArguments "AllowedWhenUntainted": not from an addon) and an ID the unit
    -- does not have (RequiresValidUnitAuraInstance). The duration object is { duration =, start = }
    -- as the stand-in's others; the count is "" under minDisplayCount (2 when not given), "*" over
    -- maxDisplayCount. Each call is logged in c.calls; world.unitCallFails[name]: it raises.
    local function AuraList(unit, filter)
        local u = world.units[unit]
        local out = {}
        filter = type(filter) == "string" and filter or ""
        for i, a in ipairs(u and u.auras or {}) do
            local pass = not (filter:find("HARMFUL", 1, true) and a.helpful)
                and not (filter:find("HELPFUL", 1, true) and not a.helpful)
                and not (filter:find("PLAYER", 1, true) and a.other)
                -- 0.32.0: "RAID" (AuraUtil.lua:275): harmful ones this character can remove
                -- (a.canDispel), helpful ones it can cast (a.canApply).
                and not (filter:find("RAID", 1, true) and not ((a.helpful and a.canApply) or (not a.helpful and a.canDispel)))
            if pass then out[#out + 1] = { a = a, id = a.id or (1000 + i) } end
        end
        return out
    end
    local function AuraById(unit, id)
        if id ~= nil and world.secrets[id] then error("Secret values are only allowed during untainted execution", 3) end
        for _, e in ipairs(AuraList(unit, "")) do
            if e.id == id then return e.a end
        end
        error("invalid aura instance " .. tostring(id), 3)
    end
    local function AuraHid(v)
        if world.auraSecret and v ~= nil then return c:secret(v) end
        return v
    end
    Namespace("C_UnitAuras", {
        GetAuraDataByIndex = function(unit, index, filter)
            if world.unitCallFails.GetAuraDataByIndex then error("GetAuraDataByIndex failed", 2) end
            -- 0.32.0: world.auraFightRaises: in a fight the game raises for addon code.
            if world.auraFightRaises and world.inCombat then
                error("Auras cannot be accessed when secret while tainted by PocketEssentials", 2)
            end
            local e = AuraList(unit, filter)[index]
            if not e then return nil end
            local a = e.a
            local id = e.id
            if world.auraSecret and not world.auraIdPlain then id = c:secret(id) end
            local data = { icon = AuraHid(a.icon or 136118), auraInstanceID = id, applications = AuraHid(a.count or 0),
                duration = AuraHid(a.duration or 0), expirationTime = AuraHid((a.start or 0) + (a.duration or 0)),
                sourceUnit = AuraHid(a.other and "party1" or "player"),
                -- 0.32.0: the kind a dispel removes ("Magic", "Curse", "Disease", "Poison"; nil: none)
                -- and whether this character can remove it (a.dispelName, a.canDispel).
                dispelName = AuraHid(a.dispelName), canActivePlayerDispel = AuraHid(a.canDispel == true) }
            if world.auraWhole then return c:secret(data) end
            return data
        end,
        GetAuraDuration = function(unit, id)
            if world.unitCallFails.GetAuraDuration then error("GetAuraDuration failed", 2) end
            local a = AuraById(unit, id)
            return AuraHid({ duration = a.duration or 0, start = a.start or 0 })
        end,
        GetAuraApplicationDisplayCount = function(unit, id, minCount, maxCount)
            if world.unitCallFails.GetAuraApplicationDisplayCount then error("GetAuraApplicationDisplayCount failed", 2) end
            local a = AuraById(unit, id)
            local n = a.count or 0
            local text = (n < (minCount or 2)) and "" or ((maxCount and n > maxCount) and "*" or tostring(n))
            return AuraHid(text)
        end,
    }, { GetAuraDataByIndex = true, GetAuraDuration = true, GetAuraApplicationDisplayCount = true })
    -- :828-852 and :870-894. Nothing while the unit casts nothing. isTradeskill (the sixth answer)
    -- is never hidden; the name, the text, the picture and the two times may be.
    UnitFn("UnitCastingInfo", function(unit)
        local u = world.units[unit]
        local k = u and u.cast
        if not k or k.channel then return end
        return Hid(k.text), Hid(k.text), Hid(k.icon or 136243), Hid(k.startMs), Hid(k.endMs), k.trade == true,
            Hid("Cast-3-0"), Hid(k.notInterruptible), Hid(133), nil, 0
    end)
    UnitFn("UnitChannelInfo", function(unit)
        local u = world.units[unit]
        local k = u and u.cast
        if not k or not k.channel then return end
        return Hid(k.text), Hid(k.text), Hid(k.icon or 136243), Hid(k.startMs), Hid(k.endMs), k.trade == true,
            Hid(k.notInterruptible), Hid(5143), false, 0
    end)
    Global("GetRealmName", function() return world.realm end)
    Global("CanMerchantRepair", function() return world.merchant.open and world.merchant.canRepair and true or false end)
    Global("GetRepairAllCost", function()
        local cost = world.merchant.repairCost or 0
        -- The second value means "something is repairable", not "affordable"
        -- (Blizzard_UIPanels_Game/Vanilla/MerchantFrame.lua:732-734; MerchantFrame.xml:217-218).
        -- world.merchant.canRepairAll overrides it.
        local can = world.merchant.canRepairAll
        if can == nil then can = cost > 0 end
        return cost, can
    end)
    Global("RepairAllItems", function(guildBank)
        local cost = world.merchant.repairCost or 0
        if world.merchant.open and world.merchant.canRepair and cost > 0 and world.money >= cost then
            world.money = world.money - cost
            world.merchant.repairCost = 0
        end
    end, true)
    Global("GetMoney", function() return world.money end)
    Global("InRepairMode", function() return world.repairMode and true or false end)
    Global("SpellIsTargeting", function() return world.spellTargeting and true or false end)
    Global("InCombatLockdown", function() return world.inCombat and true or false end)
    -- 0.32.0: the unit watch (SecureStateDriver.lua:36-49, :58-80, :171-175). RegisterUnitWatch
    -- writes an attribute on the game's own manager, a protected frame: refused in a fight and
    -- kept in c.blocked. A watched frame is shown while its unit (its "unit" attribute) is there
    -- and hidden while not, by the game itself: at once when registered, at GROUP_ROSTER_UPDATE
    -- (before any addon frame hears it: the manager registered first) and at the manager's own
    -- tick (c:advance). Those shows and hides are the game's, in a fight too, and no refusal.
    -- c.unitWatch[frame] = true while watched.
    c.unitWatch = {}
    local watchOrder = {}
    local function WatchUpdate(frame)
        local st = W[frame]
        local unit = st.attributes and st.attributes.unit
        local there = unit ~= nil and world.units[unit] ~= nil
        st.attributes = st.attributes or {}
        st.attributes.statehidden = (not there) and true or nil
        SetShownState(frame, there)
    end
    function c:_runUnitWatch()
        for _, frame in ipairs(watchOrder) do
            if c.unitWatch[frame] then WatchUpdate(frame) end
        end
    end
    local function WatchCall(name, fn)
        Global(name, function(frame, asState)
            if world.inCombat then
                c.blocked[#c.blocked + 1] = { name = name, stack = debug.traceback("", 2) }
                return
            end
            if not IsWidget(frame) then error(name .. "(): frame expected", 2) end
            return fn(frame, asState)
        end, true)
    end
    WatchCall("RegisterUnitWatch", function(frame)
        if not c.unitWatch[frame] then watchOrder[#watchOrder + 1] = frame end
        c.unitWatch[frame] = true
        WatchUpdate(frame)
    end)
    WatchCall("UnregisterUnitWatch", function(frame) c.unitWatch[frame] = nil end)
    -- 0.28.0: the group the dungeon finder made (LE_PARTY_CATEGORY_INSTANCE = 2) is world.instanceGroup.
    Global("IsInGroup", function(category)
        if category == 2 then return world.instanceGroup and true or false end
        return world.group ~= "none"
    end)
    Global("IsInRaid", function(category)
        if category == 2 then return world.instanceGroup and world.group == "raid" or false end
        return world.group == "raid"
    end)
    -- 0.35.0 (spec 3.2): the game's raid panel, CompactRaidFrameManager (Mainline/Blizzard_CompactRaidFrameManager
    -- .xml:112-118 and .lua:298-346): 222 by 140, TOPLEFT on UIParent at y -140, x 0 open or -200
    -- collapsed (a 22-wide tab stays), shown by the game while IsInGroup(), the `collapsed` field.
    -- c:addRaidPanel{ collapsed = true } makes it (call it in T.new's setup); c:setGroup("party" |
    -- "raid" | "none") changes the group the way the game hears it (the panel first, then the event);
    -- c:collapseRaidPanel(true | false) stands for the player's tap. Every write on it goes into c.calls.
    function c:addRaidPanel(o)
        o = o or {}
        local panel = Blizz("Frame", "CompactRaidFrameManager", UIParent)
        panel:SetSize(222, 140)
        panel.collapsed = o.collapsed == true
        local function Put() -- the game's own move: not logged as ours
            METHODS.ClearAllPoints(panel)
            METHODS.SetPoint(panel, "TOPLEFT", UIParent, "TOPLEFT", panel.collapsed and -200 or 0, -140)
        end
        Put()
        rawset(env, "CompactRaidFrameManager_UpdateShown", function() METHODS.SetShown(panel, world.group ~= "none") end)
        rawset(env, "CompactRaidFrameManager_Expand", function() panel.collapsed = false Put() end)
        rawset(env, "CompactRaidFrameManager_Collapse", function() panel.collapsed = true Put() end)
        env.CompactRaidFrameManager_UpdateShown()
        -- The game made it: its own setup is not in the log; from here, any write on it is ours.
        for i = #c.calls, 1, -1 do
            if tostring(c.calls[i].name):match("^CompactRaidFrameManager") then table.remove(c.calls, i) end
        end
        LogBlizzardMutations(panel, "CompactRaidFrameManager")
        c.raidPanel = panel
        return panel
    end
    function c:collapseRaidPanel(v)
        if v then env.CompactRaidFrameManager_Collapse() else env.CompactRaidFrameManager_Expand() end
    end
    function c:setGroup(kind)
        world.group = kind
        if env.CompactRaidFrameManager_UpdateShown then env.CompactRaidFrameManager_UpdateShown() end
        c:fire("GROUP_ROSTER_UPDATE")
    end
    rawset(env, "LE_PARTY_CATEGORY_INSTANCE", 2)
    Global("IsInGuild", function() return world.guild ~= nil end)
    Global("IsInInstance", function()
        if world.instance then return true, "party" end
        return false, "none"
    end)

    -- 0.30.6 part 5 (Chat.lua, Dungeon reset): the player portrait menu's reset
    -- (UnitPopupSharedButtonMixins.lua:1189-1215): StaticPopup_Show (StaticPopup.lua:309) opens
    -- the game's box (world.popups[which] = true, read by StaticPopup_Visible) and is noted in
    -- c.calls; UnitIsGroupLeader (UnitDocumentation.lua:2039) answers world.groupLeader for
    -- "player"; ResetInstances (InstanceDocumentation.lua:195, run by the box's Yes,
    -- GameDialogDefs.lua:657-666) is noted only, so a test can see the addon never calls it.
    for _, name in ipairs({ "StaticPopup_Show", "UnitIsGroupLeader", "ResetInstances" }) do snap.global[name] = true end
    if rawget(env, "StaticPopup_Show") == nil then
        Global("StaticPopup_Show", function(which)
            if type(which) == "string" then world.popups = world.popups or {} world.popups[which] = true end
            return "StaticPopup1"
        end, true)
    end
    if rawget(env, "UnitIsGroupLeader") == nil then
        Global("UnitIsGroupLeader", function(unit)
            return unit == "player" and world.group ~= "none" and world.groupLeader == true
        end)
    end
    if rawget(env, "ResetInstances") == nil then Global("ResetInstances", function() end, true) end
    -- end 0.30.6 part 5

    -----------------------------------------------------------------------
    -- 0.30.0 (Social.lua): who the player knows, and the requests other players send. Built from
    -- the generated docs (FriendListDocumentation.lua, BattleNetDocumentation.lua,
    -- GuildInfoDocumentation.lua, SummonInfoDocumentation.lua, DeathInfoDocumentation.lua,
    -- PlayerScriptDocumentation.lua, InstanceEncounterDocumentation.lua, GameRulesDocumentation.lua,
    -- LFGListInfoDocumentation.lua, UnitDocumentation.lua, PartyInfoDocumentation.lua:767,
    -- DuelInfoDocumentation.lua) and Blizzard's Lua that calls the others (SocialQueue.lua:177-206
    -- IsGuildMember, FriendsFrame.lua BNConnected / BNGetNumFriends, GameDialogDefs.lua:1309-1332
    -- AcceptGroup / DeclineGroup, :2031-2045 CancelDuel, :3603 GetDuelerInfo, LFGUtil.lua:56
    -- WillAcceptInviteRemoveQueues, MailFrame.lua:107 GetNumGuildMembers).
    --
    -- world.social = {
    --   friends    { { name, guid } }: the friends list (C_FriendList)
    --   guild      { { name, guid } }: the guild roster (world.guild must name a guild for IsInGuild)
    --   bnet       { { guid, accounts = { { characterName, realmName } }, battleTag, token } }: Battle.net
    --              friends; account ID = the index; battleTag defaults to "Friend<i>#1234", token (the
    --              accountName, a |K string in the game) to "|Kq<i>|k" (0.30.3, Chat.lua)
    --   bnConnected  BNConnected()'s answer
    --   answer     true: C_FriendList.ShowFriends / C_GuildInfo.GuildRoster bring their update event
    --              0.1 s later; false: the list never answers
    --   guildReady  false: IsGuildMember answers false for everyone (the roster has not come yet)
    --   queues     WillAcceptInviteRemoveQueues()'s answer; lfgListed C_LFGList.HasActiveEntryInfo()'s;
    --              applications { { id, status } } (C_LFGList.GetApplications / GetApplicationInfo)
    --   onTaxi     UnitOnTaxi("player"); canTeleport PlayerCanTeleport(); encounter
    --              C_InstanceEncounter.IsEncounterInProgress(); hardcore C_GameRules.IsHardcoreActive()
    --   dueler     GetDuelerInfo()'s GUID (nil: none)
    --   summon     nil, or { summoner, area, reason (0 a spell), skipStart, timeLeft } (C_SummonInfo)
    --   res        { sickness, timer, delay, options } (ResurrectHasSickness, ResurrectHasTimer,
    --              GetCorpseRecoveryDelay, C_DeathInfo.GetSelfResurrectOptions; options nil: nothing)
    --   refuse     { [function name] = true }: that call fires ADDON_ACTION_FORBIDDEN inside it and does nothing
    --   react      true: AcceptGroup joins the group (world.group = "party", GROUP_ROSTER_UPDATE)
    -- }
    -- A group member is world.units.party1 (or raid1 ...) = { name, surname, guid, combat }.
    -- Any answer may be made a c:secret by a test. The acting calls are logged in c.calls.
    -----------------------------------------------------------------------
    world.social = { friends = {}, guild = {}, bnet = {}, bnConnected = true, answer = true, guildReady = true,
        queues = false, lfgListed = false, onTaxi = false, canTeleport = true, encounter = false, hardcore = false,
        dueler = nil, summon = nil, res = { sickness = false, timer = true, delay = 0, options = nil }, refuse = {} }
    local function SW() return world.social end
    local function SocialRefused(name)
        if SW().refuse[name] then
            c:fire("ADDON_ACTION_FORBIDDEN", "PocketEssentials", name .. "()")
            return true
        end
        return false
    end
    local function Optional(name, fn, side)
        if snap.global[name] then Global(name, fn, side) end
    end
    Optional("AcceptGroup", function()
        if SocialRefused("AcceptGroup") then return end
        if SW().react then
            world.group = "party" -- the game's box is left as it is: it does not know (spec section 3)
            After(0.2, function() c:fire("GROUP_ROSTER_UPDATE") end)
        end
    end, true)
    Optional("DeclineGroup", function() SocialRefused("DeclineGroup") end, true)
    Optional("CancelDuel", function() SocialRefused("CancelDuel") end, true)
    Optional("AcceptResurrect", function() SocialRefused("AcceptResurrect") end, true)
    Optional("IsGuildMember", function(guid)
        if not SW().guildReady or world.guild == nil then return false end
        for _, m in ipairs(SW().guild) do if m.guid == guid then return true end end
        return false
    end)
    Optional("GetNumGuildMembers", function()
        if not SW().guildReady or world.guild == nil then return 0, 0, 0 end
        return #SW().guild, #SW().guild, #SW().guild
    end)
    -- (name ("Name-Realm"), rankName, rankIndex, level, classDisplayName, zone, ...)
    Optional("GetGuildRosterInfo", function(i)
        local m = SW().guildReady and world.guild ~= nil and SW().guild[i]
        if not m then return nil end
        return m.name, "Member", 1, 10, "Warrior", "Elwynn Forest"
    end)
    Optional("BNConnected", function() return SW().bnConnected end)
    Optional("BNGetNumFriends", function() return #SW().bnet, #SW().bnet, 0, 0 end)
    Optional("WillAcceptInviteRemoveQueues", function() return SW().queues end)
    Optional("UnitAffectingCombat", function(unit)
        if unit == "player" then return world.inCombat or (world.units.player and world.units.player.combat == true) or false end
        local u = world.units[unit]
        return u ~= nil and u.combat == true
    end)
    Optional("UnitOnTaxi", function(unit) return unit == "player" and SW().onTaxi or false end)
    Optional("PlayerCanTeleport", function() return SW().canTeleport end)
    Optional("ResurrectHasSickness", function() return SW().res.sickness end)
    Optional("ResurrectHasTimer", function() return SW().res.timer end)
    Optional("GetCorpseRecoveryDelay", function() return SW().res.delay end)
    Optional("GetDuelerInfo", function() return SW().dueler, 10 end)
    if snap.global.C_FriendList then
        Namespace("C_FriendList", {
            IsFriend = function(guid)
                for _, f in ipairs(SW().friends) do if f.guid == guid then return true end end
                return false
            end,
            GetNumFriends = function() return #SW().friends end,
            -- FriendInfo (FriendListDocumentation.lua): the fields read here.
            GetFriendInfoByIndex = function(i)
                local f = SW().friends[i]
                if not f then return nil end
                return { name = f.name, guid = f.guid, connected = true, level = 10, className = "Warrior" }
            end,
            ShowFriends = function()
                if SW().answer then After(0.1, function() c:fire("FRIENDLIST_UPDATE") end) end
            end,
        }, { ShowFriends = true })
    end
    if snap.global.C_BattleNet then
        Namespace("C_BattleNet", {
            -- BNetAccountInfo, or nil for a character that is no Battle.net friend.
            GetAccountInfoByGUID = function(guid)
                for i, b in ipairs(SW().bnet) do
                    if b.guid == guid then return { bnetAccountID = i, accountName = "Friend#" .. i, isFriend = true } end
                end
                return nil
            end,
            -- 0.30.3 (Chat.lua, Battle.net whispers): BNetAccountInfo, BattleNetDocumentation.lua:100, 148.
            GetAccountInfoByID = function(id)
                local b = SW().bnet[id]
                if not b then return nil end
                return { bnetAccountID = id, accountName = b.token or ("|Kq" .. id .. "|k"),
                    battleTag = b.battleTag or ("Friend" .. id .. "#1234"), isFriend = true }
            end,
            GetFriendAccountInfo = function(i)
                local b = SW().bnet[i]
                if not b then return nil end
                return { bnetAccountID = i, accountName = b.token or ("|Kq" .. i .. "|k"),
                    battleTag = b.battleTag or ("Friend" .. i .. "#1234"), isFriend = true }
            end,
            GetFriendNumGameAccounts = function(i)
                local b = SW().bnet[i]
                return b and #(b.accounts or {}) or 0
            end,
            -- BNetGameAccountInfo: the fields read here.
            GetFriendGameAccountInfo = function(i, j)
                local b = SW().bnet[i]
                local a = b and b.accounts and b.accounts[j]
                if not a then return nil end
                return { characterName = a.characterName, realmName = a.realmName, playerGuid = b.guid, isOnline = true }
            end,
        })
    end
    if snap.global.C_GuildInfo then
        Namespace("C_GuildInfo", {
            GuildRoster = function()
                if SW().answer and world.guild ~= nil then After(0.1, function() c:fire("GUILD_ROSTER_UPDATE", false) end) end
            end,
        }, { GuildRoster = true })
    end
    if snap.global.C_SummonInfo then
        Namespace("C_SummonInfo", {
            ConfirmSummon = function() SocialRefused("C_SummonInfo.ConfirmSummon") end,
            GetSummonConfirmSummoner = function() local s = SW().summon return s and s.summoner or nil end,
            GetSummonConfirmAreaName = function() local s = SW().summon return s and s.area or "" end,
            GetSummonReason = function() local s = SW().summon return s and s.reason or 0 end,
            GetSummonConfirmTimeLeft = function() local s = SW().summon return s and s.timeLeft or 0 end,
            IsSummonSkippingStartExperience = function() local s = SW().summon return s and s.skipStart or false end,
        }, { ConfirmSummon = true })
    end
    if snap.global.C_DeathInfo then
        Namespace("C_DeathInfo", { GetSelfResurrectOptions = function() return SW().res.options end })
    end
    if snap.global.C_InstanceEncounter then
        Namespace("C_InstanceEncounter", { IsEncounterInProgress = function() return SW().encounter end })
    end
    if snap.global.C_GameRules then
        Namespace("C_GameRules", { IsHardcoreActive = function() return SW().hardcore end })
    end
    if snap.global.C_LFGList then
        Namespace("C_LFGList", {
            HasActiveEntryInfo = function() return SW().lfgListed end,
            -- The player's applications in the group finder: world.social.applications = { { id, status } }
            -- (LFGUtil.lua:68-74 reads the second answer of GetApplicationInfo: "applied", "invited", ...).
            GetApplications = function()
                local out = {}
                for i, a in ipairs(SW().applications or {}) do out[i] = a.id end
                return out
            end,
            GetApplicationInfo = function(id)
                for _, a in ipairs(SW().applications or {}) do
                    if a.id == id then return id, a.status, "none", 300 end
                end
                return id, "none", "none", 0
            end,
        })
    end
    Global("IsIndoors", function() return world.indoors and true or false end)
    Global("IsModifierKeyDown", function() return false end)
    Global("GetChannelList", function()
        local out = {}
        for _, ch in ipairs(world.channels) do
            out[#out + 1] = ch.id
            out[#out + 1] = ch.name
            out[#out + 1] = ch.disabled and true or false
        end
        return unpack(out)
    end)
    Global("GetCVar", function(name) return world.cvars[name] end)
    Global("GetCursorPosition", function() return world.cursor[1], world.cursor[2] end)
    -- IsMouseButtonDown(button): world.mouseDown, for every button.
    Global("IsMouseButtonDown", function() return world.mouseDown and true or false end)
    Global("GetPlayerFacing", function()
        if world.instance or world.player.map == nil then return nil end
        return world.player.facing
    end)
    Global("GetTime", function() return c.now end)
    -- debugprofilestop(): milliseconds on a clock of its own. Here it reads c.profileMs
    -- when a test has set it (and moves it on by hand), else the client's time.
    Global("debugprofilestop", function() return c.profileMs or c.now * 1000 end)
    -- time() counts whole seconds on its own clock: c.wallOffset (default 0) shifts its
    -- second boundaries against GetTime(), as in the game where the two are not aligned.
    Global("time", function() return 1763200000 + floor(c.now + (c.wallOffset or 0)) end)
    Global("date", function(fmt, t) return os.date(fmt, t) end)
    -- 0.19.0, the words inside the square map (MapLook.lua): the place name
    -- (ZoneScriptDocumentation.lua:19; world.zoneText), the zone's kind
    -- (PvpInfoDocumentation.lua:847; world.pvpType, nil for none), the realm's time
    -- (SystemTimeDocumentation.lua:10; world.gameTime = { hour, minute }), and the two formats
    -- and the colour the game's own strip uses (Blizzard_FrameXMLUtil/GameTimeUtil.lua:11, 30,
    -- Blizzard_Minimap/Mainline/Minimap.lua:184).
    Global("GetMinimapZoneText", function() return world.zoneText or "Elwynn Forest" end)
    Global("GetGameTime", function()
        local t = world.gameTime or { 14, 5 }
        return t[1], t[2]
    end)
    Namespace("C_PvP", { GetZonePVPInfo = function() return world.pvpType end })
    rawset(env, "TIMEMANAGER_TICKER_24HOUR", "%02d:%02d")
    rawset(env, "TIMEMANAGER_TICKER_12HOUR", "%d:%02d")
    rawset(env, "NORMAL_FONT_COLOR", { r = 1.0, g = 0.82, b = 0.0 })
    -- debugstack([start[, count1[, count2]]]): the top count1 lines (default 12) and the
    -- bottom count2 (default 10), "..." between when lines are left out, as in the game.
    Global("debugstack", function(level, top, bottom)
        top, bottom = top or 12, bottom or 10
        local lines = {}
        local i = (level or 1) + 1
        while true do
            local info = debug.getinfo(i, "Sln")
            if not info then break end
            lines[#lines + 1] = info.short_src .. ":" .. (info.currentline or 0) .. ": in function "
                .. (info.name and ("'" .. info.name .. "'") or "<anonymous>")
            i = i + 1
        end
        if #lines > top + bottom then
            local kept = {}
            for j = 1, top do kept[#kept + 1] = lines[j] end
            kept[#kept + 1] = "..."
            for j = #lines - bottom + 1, #lines do kept[#kept + 1] = lines[j] end
            lines = kept
        end
        return table.concat(lines, "\n") .. "\n"
    end)
    Global("wipe", function(t) for k in pairs(t) do t[k] = nil end return t end)
    Global("print", function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
        c.chat[#c.chat + 1] = table.concat(parts, " ")
    end)
    Global("issecretvalue", function(v) return v ~= nil and world.secrets[v] == true end)
    -- version, build, date, interface number
    Global("GetBuildInfo", function() return "1.16.0", "60000", "Nov 1 2026", 16001 end)
    Global("PlaySound", function() return true end, true) -- c.calls: { name = "PlaySound", args = { kit, channel } }
    Global("UnitInRange", function(unit)
        if world.unitCallFails.UnitInRange then error("UnitInRange failed", 2) end
        return world.inRange[unit] ~= false, true
    end, true)
    -- UnitDocumentation.lua:3474 and following: the player's experience.
    Global("UnitXP", function() return world.xp.cur end)
    Global("UnitXPMax", function() return world.xp.max end)
    -- Undocumented; Blizzard calls it at Blizzard_FrameXMLUtil/Mainline/QuestUtils.lua:771.
    Global("GetQuestLogRewardXP", function(id) return world.rewardXP[id] or 0 end)
    -- 0.28.0 queue alert: battleground slots as the game's old calls answer them (read in Blizzard code
    -- only: PVPHelper.lua:342, Blizzard_Game/Mainline/EventImplementation.lua:355-356; undocumented).
    -- world.battlefields[i] = { status = "confirm" | "queued" | "none", expires = seconds }.
    -- GetBattlefieldPortExpiration is not in the Forever source (spec section 7): a test removes it with
    -- rawset(env, "GetBattlefieldPortExpiration", nil) to play a client without it.
    Global("GetMaxBattlefieldID", function() return #world.battlefields end)
    Global("GetBattlefieldStatus", function(i)
        local b = world.battlefields[i]
        return b and b.status or "none"
    end)
    Global("GetBattlefieldPortExpiration", function(i)
        local b = world.battlefields[i]
        return b and b.expires or 0
    end)
    -- Blizzard_StatusTrackingBar/Shared/StatusTrackingBarConstants.lua:4-12.
    rawset(env, "StatusTrackingBarInfo", { BarsEnum = { None = -1, Reputation = 1, Honor = 2, Artifact = 3,
        Experience = 4, Azerite = 5, HouseFavor = 6 } })
    definedGlobals.StatusTrackingBarInfo = true

    -- 0.28.0 nameplates (NamePlateManagerDocumentation.lua:120, :141; the game's plate has a
    -- UnitFrame with a healthBar). c:addNameplate(unit, o) makes the plate and fires
    -- NAME_PLATE_UNIT_ADDED, c:removeNameplate(unit) fires NAME_PLATE_UNIT_REMOVED then drops it.
    Namespace("C_NamePlate", {
        GetNamePlateForUnit = function(unit) return world.nameplates[unit] end,
        GetNamePlates = function()
            local out = {}
            for _, plate in pairs(world.nameplates) do out[#out + 1] = plate end
            table.sort(out, function(a, b) return W[a].unit < W[b].unit end)
            return out
        end,
    })
    function c:addNameplate(unit, o)
        local plate = Blizz("Frame", nil, UIParent)
        W[plate].unit = unit
        rawset(plate, "unitToken", unit)
        local unitFrame = Blizz("Frame", nil, plate)
        unitFrame:SetAllPoints(plate)
        rawset(unitFrame, "unit", unit)
        local healthBar = Blizz("StatusBar", nil, unitFrame)
        healthBar:SetAllPoints(unitFrame)
        rawset(unitFrame, "healthBar", healthBar)
        rawset(plate, "UnitFrame", unitFrame)
        plate:SetSize((o and o.w) or 110, (o and o.h) or 12)
        -- 0.31.0 (§3): every changing call on the game's plate pieces goes into c.calls ("Nameplate...:<call>").
        LogBlizzardMutations(plate, "Nameplate")
        LogBlizzardMutations(unitFrame, "Nameplate.UnitFrame")
        LogBlizzardMutations(healthBar, "Nameplate.UnitFrame.healthBar")
        world.nameplates[unit] = plate
        if o and o.units ~= false then world.units[unit] = world.units[unit] or { level = 10, health = 100, healthMax = 100 } end
        self:fire("NAME_PLATE_UNIT_ADDED", unit)
        return plate
    end
    function c:removeNameplate(unit)
        if not world.nameplates[unit] then return end
        self:fire("NAME_PLATE_UNIT_REMOVED", unit)
        world.nameplates[unit] = nil
    end
    Namespace("C_Secrets", {
        ShouldUnitIdentityBeSecret = function(unit) return world.plateIdentitySecret[unit] and true or false end,
    })
    -- A colour curve (CurveConstants.lua; C_CurveUtil): points kept, Evaluate steps to the last point
    -- at or below x. Colours are whatever the caller passes.
    Namespace("C_CurveUtil", {
        -- 0.28.0 (CurveConstants.lua:4-11): a number curve; Linear between its points, else a step.
        CreateCurve = function()
            local curve = { points = {}, kind = nil, isNumberCurve = true }
            function curve:SetType(kind) self.kind = kind end
            function curve:GetType() return self.kind end
            function curve:AddPoint(x, y)
                self.points[#self.points + 1] = { x = x, y = y }
                table.sort(self.points, function(a, b) return a.x < b.x end)
            end
            function curve:GetPointCount() return #self.points end
            function curve:Evaluate(x)
                local pts = self.points
                if #pts == 0 then return 0 end
                if x <= pts[1].x then return pts[1].y end
                for i = 2, #pts do
                    local a, b = pts[i - 1], pts[i]
                    if x <= b.x then
                        if self.kind == 0 then return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) end
                        return a.y
                    end
                end
                return pts[#pts].y
            end
            return curve
        end,
        CreateColorCurve = function()
            local curve = { points = {}, kind = nil }
            function curve:SetType(kind) self.kind = kind end
            function curve:GetType() return self.kind end
            function curve:AddPoint(x, color)
                self.points[#self.points + 1] = { x = x, color = color }
                table.sort(self.points, function(a, b) return a.x < b.x end)
            end
            function curve:GetPointCount() return #self.points end
            function curve:Evaluate(x)
                local hit = self.points[1]
                for _, pt in ipairs(self.points) do if pt.x <= x then hit = pt end end
                return hit and hit.color
            end
            return curve
        end,
    })

    -- 0.28.0 UIErrorsFrame (Blizzard_UIErrorsFrame/Mainline/UIErrorsFrame.lua:103): a frame with
    -- OnEvent (the addon may hook it), AddMessage (recorded in c.errorsShown) and
    -- SetMessageTypeEnabled(type, enabled) (recorded; c.messageTypes[type] = enabled).
    -- c:uiError(type, text) is UI_ERROR_MESSAGE reaching OnEvent and its hooks. The frame does not
    -- RegisterEvent it here: the whole-addon smoke test fires every event a frame holds, and it has
    -- no plausible arguments for this one.
    c.errorsShown, c.messageTypes = {}, {}
    local errorsFrame = Blizz("Frame", "UIErrorsFrame", UIParent)
    rawset(errorsFrame, "AddMessage", function(_, text, r, g, b)
        Log("UIErrorsFrame:AddMessage", text)
        c.errorsShown[#c.errorsShown + 1] = { text = text, r = r, g = g, b = b }
    end)
    -- The error types are numbers (the names are the game's LE_GAME_ERR_*; the values here are
    -- made up, the game's own list is read by name). BLACK_LISTED_MESSAGE_TYPES is the table
    -- SetMessageTypeEnabled writes (UIErrorsFrame.lua:103-107); Forever's Camelot override leaves
    -- ANOTHER_IN_PROGRESS in it (Camelot/UIErrorsFrameOverrides.lua:1-3).
    local errNames = { "OUT_OF_RANGE", "SPELL_OUT_OF_RANGE", "OUT_OF_ENERGY", "OUT_OF_RAGE", "OUT_OF_MANA",
        "OUT_OF_FOCUS", "OUT_OF_COMBO_POINTS", "OUT_OF_RUNIC_POWER", "OUT_OF_POWER_DISPLAY", "ABILITY_COOLDOWN",
        "SPELL_COOLDOWN", "ITEM_COOLDOWN", "GENERIC_NO_VALID_TARGETS", "SPELL_FAILED_ANOTHER_IN_PROGRESS",
        "INV_FULL", "QUEST_LOG_FULL", "YOU_ARE_DEAD" }
    for i, name in ipairs(errNames) do rawset(env, "LE_GAME_ERR_" .. name, 100 + i) end
    local blackListed = { [env.LE_GAME_ERR_SPELL_FAILED_ANOTHER_IN_PROGRESS] = true }
    rawset(env, "BLACK_LISTED_MESSAGE_TYPES", blackListed)
    rawset(errorsFrame, "SetMessageTypeEnabled", function(_, kind, enabled)
        Log("UIErrorsFrame:SetMessageTypeEnabled", kind, enabled)
        c.messageTypes[kind] = enabled and true or false
        if kind then blackListed[kind] = not enabled end
    end)
    errorsFrame:SetScript("OnEvent", function(self, _, kind, text)
        if not blackListed[kind] then self:AddMessage(text, 1, 0.1, 0.1) end
    end)
    function c:uiError(kind, text)
        local rec = W[errorsFrame]
        local fn = rec.scripts.OnEvent
        if fn then Protect("UIErrorsFrame:OnEvent", fn, errorsFrame, "UI_ERROR_MESSAGE", kind, text) end
        for _, h in ipairs(rec.hooks.OnEvent or {}) do
            Protect("UIErrorsFrame OnEvent hook", h, errorsFrame, "UI_ERROR_MESSAGE", kind, text)
        end
    end
    -- GameTooltip already has Hide, IsShown and HookScript (above).

    -- 0.28.0 aura container (Blizzard_AuraContainer/Blizzard_CustomAuraContainer.lua:286-420,
    -- Blizzard_AuraContainer.lua:40; frame type "AuraContainer", template
    -- "CustomAuraContainerTemplate"). Each call is in c.calls as "AuraContainer:<method>", and the
    -- state in c.auraContainers[i] = { frame =, unit =, enabled =, groups = { [key] = { filter =,
    -- opts =, enabled =, max =, sort = {}, layout =, frames = { ... } } } }. AddAuraGroup makes one
    -- batch of 10 buttons at once and calls opts.initializeFrame(button) once each, as the game does
    -- (CustomAuraContainer.lua:292-302, FrameProviders.lua:75-80, 96-100; the batch size is
    -- CustomAuraContainerConstants.FrameCreationBatchSize, Shared.lua:105). c:fillAuraGroup(container,
    -- key, n) makes n more (a later batch). Each button is a CustomAuraButton (CustomAuraButton.lua):
    -- SetIcon (:243, a Texture), SetDurationCooldown (:159, a Cooldown), SetApplicationCount (:87, a
    -- FontString), each refused unless the object is of that type and lies under the button
    -- (AuraContainerUtil.lua:311-341); SetCancelAuraButtons and SetHideTooltipInCombat
    -- (AuraButton.lua:22, :66). What they were given is in c._state(button).aura; each call is in
    -- c.calls as "AuraButton:<method>".
    c.auraContainers = {}
    -- The game's enums (Blizzard_AuraContainerShared.lua:40-57) and AnchorUtil's flow values
    -- (Blizzard_SharedXMLBase/AnchorUtil.lua:465-477).
    rawset(env, "AuraContainerSortMethod", { Default = 0, BigDefensive = 1, UnitFrameDebuff = 2, ImportantOnly = 3,
        Expiration = 4, ExpirationOnly = 5, Name = 6, NameOnly = 7, AuraInstanceIDOnly = 8 })
    rawset(env, "AuraContainerSortDirection", { Normal = 0, Reverse = 1 })
    rawset(env, "AnchorUtil", { FlowLayoutAxis = { Horizontal = 0, Vertical = 1 },
        FlowDirection = { Left = -1, Right = 1, Up = 1, Down = -1 } })
    local function ValidEnum(enum, v)
        for _, x in pairs(enum) do if x == v then return true end end
        return false
    end
    -- 0.32.0: AuraContainerSharedDocumentation.lua:18-29 (the addon sees the two in the snapshot).
    local DISPEL_STYLE = { Border = 0, BorderWithIcon = 1, Icon = 2, PreserveAsset = 3, CustomAsset = 4 }
    -- The game's colours and pictures for each kind (AuraUtil.lua:4-11; the colours are the
    -- engine's DEBUFF_TYPE_*_COLOR, here the long-standing values of DebuffTypeColor).
    local DISPEL_INFO = {
        Magic = { 0.2, 0.6, 1.0, icon = "RaidFrame-Icon-DebuffMagic" },
        Curse = { 0.6, 0.0, 1.0, icon = "RaidFrame-Icon-DebuffCurse" },
        Disease = { 0.6, 0.4, 0.0, icon = "RaidFrame-Icon-DebuffDisease" },
        Poison = { 0.0, 0.6, 0.0, icon = "RaidFrame-Icon-DebuffPoison" },
        Bleed = { 0.8, 0.0, 0.0, icon = "RaidFrame-Icon-DebuffBleed" },
        None = { 0.8, 0.0, 0.0 },
    }
    local function Under(object, owner)
        local st = W[object]
        while st and st.parent do
            if st.parent == owner then return true end
            st = W[st.parent]
        end
        return false
    end
    local function AuraButton(container)
        local button = Blizz("Button", nil, container)
        local rec = W[button]
        rec.aura = {}
        -- 0.32.1: world.auraButtonKeepsMouse: the button answers that it still takes the mouse,
        -- whatever EnableMouse was given.
        -- world.auraButtonMouseAnswer: that answer instead (a hidden value, say).
        if world.auraButtonKeepsMouse then
            rawset(button, "IsMouseEnabled", function()
                if world.auraButtonMouseAnswer ~= nil then return world.auraButtonMouseAnswer end
                return true
            end)
        end
        local function Takes(name, field, kind)
            rawset(button, name, function(self, object)
                Log("AuraButton:" .. name, object)
                if not IsWidget(object) or W[object].type ~= kind then
                    error("bad object in function call (expected object type '" .. kind .. "')", 2)
                end
                if not Under(object, self) then
                    error("bad object in function call (must be the owner or a direct or indirect descendant of owner)", 2)
                end
                rec.aura[field] = object
            end)
        end
        Takes("SetIcon", "icon", "Texture")
        Takes("SetDurationCooldown", "cooldown", "Cooldown")
        Takes("SetApplicationCount", "count", "FontString")
        rawset(button, "SetCancelAuraButtons", function(self, v)
            Log("AuraButton:SetCancelAuraButtons", v)
            if v ~= nil and type(v) ~= "string" then error("cancelAuraButtons must be a string or nil.", 2) end
            rec.aura.cancel = v
        end)
        rawset(button, "SetHideTooltipInCombat", function(self, v)
            Log("AuraButton:SetHideTooltipInCombat", v)
            rec.aura.hideTooltipInCombat = (v == true)
        end)
        -- 0.32.0 (CustomAuraButton.lua:112-125): a Texture under the button, and options whose
        -- style, when given, is one of the game's. Kept in rec.aura.dispel[i] = { texture, options }.
        rec.aura.dispel = {}
        rawset(button, "AddDispelTypeTexture", function(self, object, options)
            Log("AuraButton:AddDispelTypeTexture", object, options)
            if not IsWidget(object) or W[object].type ~= "Texture" then
                error("bad object in function call (expected object type 'Texture')", 2)
            end
            if not Under(object, self) then
                error("bad object in function call (must be the owner or a direct or indirect descendant of owner)", 2)
            end
            if options ~= nil and type(options) ~= "table" then error("options must be a table or nil.", 2) end
            local copy = {}
            for k, v in pairs(options or {}) do copy[k] = v end
            if copy.style == nil then copy.style = DISPEL_STYLE.BorderWithIcon end
            if not ValidEnum(DISPEL_STYLE, copy.style) then
                error("style must be a valid CustomAuraButtonDispelTypeTextureStyle.", 2)
            end
            rec.aura.dispel[#rec.aura.dispel + 1] = { texture = object, options = copy }
        end)
        return button
    end
    local function MakeButtons(st, g, n)
        for _ = 1, n do
            local button = AuraButton(st.frame)
            g.frames[#g.frames + 1] = button
            if g.opts.initializeFrame then Protect("AuraContainer initializeFrame", g.opts.initializeFrame, button) end
        end
    end
    rawset(env, "AuraUtil", { CreateFilterString = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
        return table.concat(parts, "|")
    end,
    -- 0.32.0 (AuraUtil.lua:609-612): a colour object for the kind; no kind, or one not known, the
    -- plain debuff red. world.noBorderColour: this client's AuraUtil has no such function.
    GetAuraBorderColor = function(kind)
        if kind ~= nil and world.secrets[kind] then error("attempt to use a secret value as a table key", 2) end
        local info = DISPEL_INFO[kind] or DISPEL_INFO.None
        local r, g, b = info[1], info[2], info[3]
        return { r = r, g = g, b = b, GetRGB = function() return r, g, b end, GetRGBA = function() return r, g, b, 1 end }
    end })
    -- 0.32.0: what the game draws for one group of a container now (CustomAuraButton.lua:519-560,
    -- :694-705): the group's first button shows while its unit has an aura that passes the filter,
    -- and each dispel texture of it shows while that aura has a kind: style Icon gets the kind's
    -- picture and a white tint, PreserveAsset keeps its asset and gets the kind's colour. The
    -- game does this by itself at UNIT_AURA for the container's unit, in a fight too.
    -- 0.32.1: the container remembers whose auras it last drew (st.drawnFor, the unit's record in
    -- world.units, or false for nobody) and draws again only at UNIT_AURA for its unit
    -- (c:fire) or, on the next frame (c:advance), after something marked it dirty: UpdateAllAuras
    -- (ManagedAuraContainer.lua:63), and SetUnit, SetEnabled, AddAuraGroup and SetAuraGroupEnabled,
    -- which end with it. A group change alone draws nothing: the unit behind "party1" may be
    -- another teammate while the container still shows the one before.
    -- c:drawAuraGroup(container, key) draws one group now, as UNIT_AURA for its unit would.
    local function DrawGroup(st, g)
        st.drawnFor = world.units[st.unit] or false
        local e = (st.enabled and g.enabled) and AuraList(st.unit, g.filter)[1] or nil
        local button = g.frames[1]
        if not button then return end
        W[button].shown = e ~= nil
        for _, d in ipairs(W[button].aura.dispel) do
            local ts = W[d.texture]
            local kind = e and e.a.dispelName or nil
            if e and (kind or d.options.showWithoutDispelType or d.options.showAlways) then
                local info = DISPEL_INFO[kind] or DISPEL_INFO.None
                if d.options.style == DISPEL_STYLE.Icon then
                    ts.atlas, ts.texture, ts.color = info.icon, nil, nil
                    ts.vertexColor = { 1, 1, 1, 1 }
                elseif d.options.style == DISPEL_STYLE.PreserveAsset then
                    ts.vertexColor = { info[1], info[2], info[3], 1 }
                end
                ts.shown = true
            else
                ts.shown = false
            end
        end
    end
    local function DrawAll(st)
        st.dirty = nil
        for _, g in pairs(st.groups) do DrawGroup(st, g) end
    end
    function c:drawAuraGroup(container, key)
        local st
        for _, a in ipairs(c.auraContainers) do if a.frame == container then st = a end end
        local g = st and st.groups[key]
        if not g then error("fakeclient: drawAuraGroup(): no such group " .. tostring(key), 2) end
        DrawGroup(st, g)
    end
    -- UNIT_AURA for `unit`: every container of that unit draws again.
    function c:_auraEvent(unit)
        for _, st in ipairs(c.auraContainers) do if st.unit == unit then DrawAll(st) end end
    end
    -- The next frame: every container marked dirty draws again.
    function c:_auraFrame()
        for _, st in ipairs(c.auraContainers) do if st.dirty then DrawAll(st) end end
    end
    function c:_makeAuraContainer(w)
        local st = { frame = w, groups = {}, enabled = true, preview = true, flow = {} }
        c.auraContainers[#c.auraContainers + 1] = st
        local function Group(key, fname)
            local g = st.groups[key]
            if not g then error("AuraContainer:" .. fname .. "(): no aura group '" .. tostring(key) .. "'", 3) end
            return g
        end
        local function M(name, fn)
            rawset(w, name, function(self, ...)
                Log("AuraContainer:" .. name, ...)
                if fn then return fn(...) end
            end)
        end
        M("SetUnit", function(unit) st.unit, st.dirty = unit, true end)
        M("SetEnabled", function(on) st.enabled, st.dirty = on and true or false, true end)
        M("SetEditModePreviewEnabled", function(on) st.preview = on and true or false end)
        M("SetFlowLayoutAnchorPoint", function(p) st.flow.anchor = p end)
        M("SetFlowLayoutGrowthDirection", function(h, v) st.flow.h, st.flow.v = h, v end)
        M("SetFlowLayoutMaximumLineSize", function(n) st.flow.maxLine = n end)
        M("UpdateAllAuras", function() st.updates, st.dirty = (st.updates or 0) + 1, true end)
        M("AddAuraGroup", function(key, filter, opts)
            if type(key) ~= "string" or key == "" then error("groupKey must be a non-empty string.", 3) end
            if type(filter) ~= "string" then error("AuraUtil.IsValidFilterString failed", 3) end
            if st.groups[key] then error("aura group '" .. key .. "' already exists with this key.", 3) end
            opts = opts or {}
            -- CustomAuraContainer.lua:29-36, 143-194: the sort values must be the game's, the layout's
            -- numbers numbers.
            local method = opts.sortMethod == nil and 0 or opts.sortMethod
            local direction = opts.sortDirection == nil and 0 or opts.sortDirection
            if not ValidEnum(env.AuraContainerSortMethod, method) then
                error("sortMethod must be a valid AuraContainerSortMethod.", 3)
            end
            if not ValidEnum(env.AuraContainerSortDirection, direction) then
                error("sortDirection must be a valid AuraContainerSortDirection.", 3)
            end
            if opts.layout ~= nil and type(opts.layout) ~= "table" then error("layout must be a table or nil.", 3) end
            for _, k in ipairs({ "elementSpacing", "lineSpacing", "elementWidth", "elementHeight" }) do
                local v = opts.layout and opts.layout[k]
                if v ~= nil and type(v) ~= "number" then error(k .. " must be a number.", 3) end
            end
            local g = { filter = filter, opts = opts, enabled = true, max = opts.maxFrameCount,
                sort = { method = method, direction = direction }, layout = opts.layout, frames = {} }
            st.groups[key] = g
            MakeButtons(st, g, 10)
            st.updates, st.dirty = (st.updates or 0) + 1, true -- AddAuraGroup ends with UpdateAllAuras (:327)
        end)
        M("HasAuraGroup", function(key) return st.groups[key] ~= nil end)
        M("GetAuraGroupFrame", function(key, i) return Group(key, "GetAuraGroupFrame").frames[i] end)
        M("GetAuraGroupFrameCount", function(key) return #Group(key, "GetAuraGroupFrameCount").frames end)
        M("SetAuraGroupEnabled", function(key, on)
            Group(key, "SetAuraGroupEnabled").enabled = on and true or false
            st.dirty = true
        end)
        M("SetAuraGroupFilterString", function(key, f) Group(key, "SetAuraGroupFilterString").filter = f end)
        M("SetAuraGroupMaxFrameCount", function(key, n) Group(key, "SetAuraGroupMaxFrameCount").max = n end)
        M("SetAuraGroupSortMethod", function(key, m, d)
            Group(key, "SetAuraGroupSortMethod").sort = { method = m, direction = d }
        end)
        M("SetAuraGroupLayout", function(key, layout) Group(key, "SetAuraGroupLayout").layout = layout end)
    end
    function c:fillAuraGroup(container, key, n)
        local st
        for _, a in ipairs(c.auraContainers) do if a.frame == container then st = a end end
        local g = st and st.groups[key]
        if not g then error("fakeclient: fillAuraGroup(): no such group " .. tostring(key), 2) end
        MakeButtons(st, g, n or 10)
        return g.frames
    end
    Global("ReloadUI", function() c.reloads = c.reloads + 1 end, true)
    -- Protected: in combat the game refuses ("action blocked"), it does not raise.
    local function Protected(name, fn)
        Global(name, function(...)
            if world.inCombat then
                c.blocked[#c.blocked + 1] = { name = name, stack = debug.traceback("", 2) }
                return
            end
            return fn(...)
        end, true)
    end
    Protected("SetOverrideBindingClick", function(owner, isPriority, key, buttonName, mouseButton)
        if not IsWidget(owner) then error("SetOverrideBindingClick(): owner must be a frame", 2) end
        if type(key) ~= "string" or type(buttonName) ~= "string" then error("SetOverrideBindingClick(): key and button name expected", 2) end
        local st = W[owner]
        st.bindings = st.bindings or {}
        st.bindings[key] = buttonName
    end)
    -- A key pointed at one of the game's own binding commands (stored as "command:NAME").
    Protected("SetOverrideBinding", function(owner, isPriority, key, command)
        if not IsWidget(owner) then error("SetOverrideBinding(): owner must be a frame", 2) end
        if type(key) ~= "string" then error("SetOverrideBinding(): key expected", 2) end
        local st = W[owner]
        st.bindings = st.bindings or {}
        st.bindings[key] = command and ("command:" .. tostring(command)) or nil
    end)
    Protected("ClearOverrideBindings", function(owner)
        if not IsWidget(owner) then error("ClearOverrideBindings(): owner must be a frame", 2) end
        W[owner].bindings = nil
    end)
    -- What the game says a key does (override bindings looked at when checkOverride is true):
    -- here, the click target of the stand-in's override for the key, or "" (as the game answers).
    Global("GetBindingAction", function(key, checkOverride)
        if not checkOverride then return "" end
        for _, f in ipairs(allFrames) do
            local b = W[f].bindings
            if b and b[key] then return "CLICK " .. tostring(b[key]) .. ":LeftButton" end
        end
        return ""
    end)
    -- Blizzard's jump-override setters (Blizzard_GamepadSmartNavigation/Utility.lua:414, :470). They
    -- hand the write to SecureHelper:SetSecureValue, which refuses an addon's call while the game's
    -- combat restriction is on (SecureHelper.lua:26; device: probe trial pad.mark) and otherwise
    -- stores the value on the button. A function as the target is legal in the game but is
    -- the one thing the addon must never pass (its return value would be tainted): the stand-in
    -- records an error for it, which no pcall in the addon can hide.
    if world.gamepadUI then
        local function NavSetter(name, clears)
            Global(name, function(button, direction, value)
                if not button or not direction then return end
                if clears then value = nil end
                if type(value) == "function" then
                    Record(name, "a function was passed as the jump target")
                    error(name .. "(): the stand-in refuses a function as the jump target", 2)
                end
                if world.inCombat or world.combatRestricted then
                    c.blocked[#c.blocked + 1] = { name = name, stack = debug.traceback("", 2) }
                    return
                end
                rawset(button, "smartNavigationOverride-" .. direction.dirKey, value)
            end, true)
        end
        NavSetter("SmartNavigation_AddJumpNavigationOverride", false)
        NavSetter("SmartNavigation_ClearJumpNavigationOverridesInDirection", true)
    end
    -- Blizzard's layout pass for open bags (ContainerFrame.lua:1380-1405).
    Global("UpdateContainerFrameAnchors", function()
        if not W[bag].shown then return end
        local scale = 1
        bag:SetScale(scale)
        bag:ClearAllPoints()
        bag:SetPoint("BOTTOMRIGHT", bag:GetParent(), "BOTTOMRIGHT", 4 / scale, 85 / scale)
    end)
    -- The quest log's menu (Blizzard_UIPanels_Game/Mainline/QuestMapFrame.lua:2367): opens a
    -- menu with world.questMenu as its c:openMenu options.
    if snap.global.QuestMapLogTitleButton_CreateContextMenu then
        Global("QuestMapLogTitleButton_CreateContextMenu", function(button, parent)
            local o = {}
            for k, v in pairs(world.questMenu or {}) do o[k] = v end
            c.lastQuestMenu = c:openMenu(o)
        end)
    end
    -- ChatFrameUtil.lua (Shared): prints INTERFACE_ACTION_BLOCKED once, then turns itself off.
    Global("DisplayInterfaceActionBlockedMessage", function()
        c.chat[#c.chat + 1] = "Interface action failed because of an AddOn"
        rawset(env, "DisplayInterfaceActionBlockedMessage", function() end)
    end)
    Global("hooksecurefunc", function(a, b, cc)
        local tbl, name, hook = a, b, cc
        if type(a) == "string" then tbl, name, hook = env, a, b end
        if type(tbl) ~= "table" or type(name) ~= "string" or type(hook) ~= "function" then
            error("hooksecurefunc(): usage: hooksecurefunc([table,] \"name\", function)", 2)
        end
        -- The game reads the method the normal way (a widget's comes from its type) and
        -- puts the wrapper on the table itself.
        local orig = tbl[name]
        if type(orig) ~= "function" then error("hooksecurefunc(): " .. name .. " is not a function", 2) end
        rawset(tbl, name, function(...)
            local res = Pack(orig(...))
            Protect("hooksecurefunc " .. name, hook, ...)
            return unpack(res, 1, res.n)
        end)
    end, true)
    -- The game's error path (Blizzard_ScriptErrors/Blizzard_ScriptErrors.lua:71-101,
    -- Blizzard_ScriptErrorsFrame/Blizzard_ScriptErrorsFrame.lua:88-160): the handler set with
    -- seterrorhandler gets the message; Blizzard's works out the stack and passes message, type,
    -- stack and locals to the error box, which keeps an entry per new message (a repeat counts
    -- up) and shows itself when the "scriptErrors" setting is on. Lua warnings come with type 1.
    -- c:luaError(text, stack) raises an error the way the game passes one on; c:otherError(source,
    -- text) one from another addon's folder. The stand-in's own script errors (Protect above) are
    -- not sent here unless a test sets c.onError.
    world.cvars.scriptErrors = "1"
    local box = { errorData = {}, seen = {}, shown = false }
    function box:IsShown() return self.shown end
    function box:Show() self.shown = true end
    function box:Hide() self.shown = false end
    function box:DisplayMessageInternal(message, messageType, stack, locals)
        stack = stack or ""
        local key = (not world.secrets[message] and not world.secrets[stack]) and (tostring(message) .. "\n" .. tostring(stack)) or nil
        local index = key and self.seen[key]
        if index then
            self.errorData[index].count = self.errorData[index].count + 1
        else
            self.errorData[#self.errorData + 1] = { count = 1, message = message, messageType = messageType,
                time = "now", stack = stack, locals = locals or "<none>" }
            if key then self.seen[key] = #self.errorData end
        end
        if not self.shown and world.cvars.scriptErrors ~= "0" then self.shown = true end
    end
    c.errorBox = box
    rawset(env, "ScriptErrorsFrame", box)
    local errorHandler
    local function BlizzardHandler(message)
        local stack = c.nextStack or "[string \"/run x()\"]:1: in main chunk\n"
        c.nextStack = nil
        box:DisplayMessageInternal(message, 0, stack, "locals of " .. tostring(message))
    end
    errorHandler = BlizzardHandler
    Global("geterrorhandler", function() return errorHandler end)
    Global("seterrorhandler", function(fn) errorHandler = fn end, true)
    function c:luaError(text, stack)
        c.nextStack = stack
        errorHandler(text)
    end
    function c:otherError(source, text)
        c.nextStack = "Interface/AddOns/" .. source .. "/Main.lua:12: in function <Interface/AddOns/" .. source
            .. "/Main.lua:10>\nInterface/AddOns/" .. source .. "/Main.lua:5: in main chunk\n"
        errorHandler(text)
    end
    function c:luaWarning(text)
        box:DisplayMessageInternal(text, 1)
        c:fire("LUA_WARNING", text)
    end

    c.definedGlobals = definedGlobals

    -----------------------------------------------------------------------
    -- QuestieDB: the real release, loaded through tests/questiedb/stubs.lua
    -- into the real _G (it runs there, with the stand-ins that harness
    -- provides). The addon sees only LibQuestieDB.
    -----------------------------------------------------------------------
    c._realG = {}
    for k, v in pairs(_G) do c._realG[k] = v end
    if opts.questieDB then
        local S = Client._stubs
        if not S then
            S = dofile(root .. "/tests/questiedb/stubs.lua")
            S.init(root)
            Client._stubs = S
        end
        c._stubsS = S
        S.install(opts.persona)
        -- opts.shareQuestieDB: load the release once per process and give later
        -- clients the same loaded data (what the load wrote into _G is put back
        -- after each install). The rule tests use it; QuestieDB's data is only read.
        local sharedKey = opts.shareQuestieDB and (opts.questieDB .. "|" .. tostring((opts.persona or {}).faction)
            .. "|" .. tostring((opts.persona or {}).class))
        Client._shared = Client._shared or {}
        local shared = sharedKey and Client._shared[sharedKey]
        local lib
        if shared then
            for k, v in pairs(shared.globals) do _G[k] = v end
            lib = shared.lib
        else
            local before = {}
            for k, v in pairs(_G) do before[k] = v end
            lib = S.loadQuestieDB(opts.questieDB)
            S.runTimers()
            if sharedKey then
                local globals = {}
                for k, v in pairs(_G) do if before[k] ~= v then globals[k] = v end end
                Client._shared[sharedKey] = { lib = lib, globals = globals }
            end
        end
        if type(lib) ~= "table" then error("fakeclient: QuestieDB did not load from " .. tostring(opts.questieDB), 2) end
        rawset(env, "LibQuestieDB", lib)
        world.addons.QuestieDB = true
        world.questieVersion = "1.1.7"   -- the pinned release (scripts/fetch-questiedb.sh)
    end

    return c
end

---------------------------------------------------------------------------
-- Addon loading
---------------------------------------------------------------------------

local function ReadToc(dir, name)
    local f = assert(io.open(dir .. "/" .. name .. ".toc", "rb"), "fakeclient: no " .. name .. ".toc in " .. dir)
    local files = {}
    for line in f:lines() do
        line = line:gsub("\r$", ""):gsub("%s+$", "")
        if line ~= "" and not line:match("^#") then files[#files + 1] = line end
    end
    f:close()
    return files
end

-- Runs the TOC's files in order with ("PocketEssentials", PE), sets the saved
-- variables, then fires ADDON_LOADED, PLAYER_LOGIN and PLAYER_ENTERING_WORLD as
-- the client does at login. A file that fails to load is recorded in c.errors
-- and the rest still load (as in the game). Returns PE.
-- opts.addonName loads another addon the same way (its <name>.toc from
-- opts.addonDir, saved variables <name>DB): the restriction probe's tests use it.
-- opts.savedChar is this character's saved table (<name>CharDB).
function Client:loadAddon()
    if self.PE then error("fakeclient: loadAddon() was already called on this client", 2) end
    local PE = {}
    self.PE = PE
    local addonName = self.opts.addonName or "PocketEssentials"
    for _, file in ipairs(ReadToc(self.addonDir, addonName)) do
        local path = self.addonDir .. "/" .. file
        local chunk, err = loadfile(path)
        if not chunk then
            self._record("loading " .. file, err)
        else
            setfenv(chunk, self.env)
            self._protect("loading " .. file, chunk, addonName, PE)
        end
    end
    -- c.afterFiles(c, PE) (set by a test's setup): runs once the files are loaded, before the
    -- saved variables arrive (0.26.0: the rule tests' "rows as 0.25.0 had them", tests/features/run.lua).
    -- opts.testBuild = true: the addon as a test build (PE.TEST_BUILD, 0.26.0 C1: a test build
    -- switches the Debug log on by itself and has "Start as a new player"). Without it the addon
    -- is a release, whatever its Core.lua says today: so every test and the smoke test give the
    -- same answer before and after the maintainer sets the constant for a release.
    if type(PE) == "table" then PE.TEST_BUILD = self.opts.testBuild == true end
    if type(self.afterFiles) == "function" then self.afterFiles(self, PE) end
    if self.opts.saved ~= nil then rawset(self.env, addonName .. "DB", self.opts.saved) end
    -- The per-character saved variables (SavedVariablesPerCharacter): one table per character.
    if self.opts.savedChar ~= nil then rawset(self.env, addonName .. "CharDB", self.opts.savedChar) end
    self:fire("ADDON_LOADED", addonName, false)
    self:fire("PLAYER_LOGIN")
    -- c.beforeWorld(c) (set by a test's setup): runs between the two, for a world that changes
    -- there (0.24.0: a Gamepad UI that reads off at PLAYER_LOGIN and on at PLAYER_ENTERING_WORLD).
    if type(self.beforeWorld) == "function" then self.beforeWorld(self) end
    self:fire("PLAYER_ENTERING_WORLD", true, false)
    return PE
end

-- For c.afterFiles: the addon with the settings kept from the batch as 0.25.0 had them. 0.26.0
-- folded the batch rows in and changed the defaults (two of the four kept rows On, Slim bars On);
-- 0.29.0 took the built-in switches out of the code. With this, the four kept rows and Slim bars
-- are Off when not saved. Only two tables of the addon are changed, between loading its files and
-- its login; no addon code knows about it.
function Client.OldRows(c, PE)
    local mod, plan = PE.modules and PE.modules.ctrlLayout, PE.LayoutPlan
    if type(mod) ~= "table" or type(mod.defaults) ~= "table" then return end
    for _, key in ipairs({ "b25Party", "b25Quests", "b22Timers", "b24StepAside" }) do mod.defaults[key] = 0 end
    mod.defaults.slim = 0
    if type(plan) == "table" and type(plan.DEFAULTS) == "table" then plan.DEFAULTS.slim = 0 end
end

---------------------------------------------------------------------------
-- Dispatch
---------------------------------------------------------------------------

-- Delivers an event to every frame registered for it, in registration order.
function Client:fire(event, ...)
    if not self.snapshot.event[event] then error("fakeclient: c:fire(): unknown event " .. tostring(event), 2) end
    -- 0.32.0: the game's unit watch hears the group change before any addon frame.
    if event == "GROUP_ROSTER_UPDATE" and self._runUnitWatch then self:_runUnitWatch() end
    -- 0.32.1: the game's aura containers of that unit draw again (a hidden unit: of the real one).
    if event == "UNIT_AURA" and self._auraEvent then
        local who = (...)
        if who ~= nil and self.world.secrets[who] then who = self.secretValue[who] end
        self:_auraEvent(who)
    end
    for _, f in ipairs(self:_eventOrder(event)) do
        local rec = self._state(f)
        local units = rec.unitFilter and rec.unitFilter[event]
        -- an earlier handler may have unregistered it; a unit event only for its units
        -- 0.28.0: the game filters on the real unit; a hidden unit is delivered hidden, to the frames of the real one.
        local unit = (...)
        if unit ~= nil and self.world.secrets[unit] then unit = self.secretValue[unit] end
        if rec.events[event] and (not units or units[unit]) then
            local fn = rec.scripts.OnEvent
            if fn then self._protect(rec.type .. ":OnEvent " .. event, fn, rec.frame, event, ...) end
            local hooks = rec.hooks.OnEvent
            if hooks then for _, h in ipairs(hooks) do self._protect("OnEvent hook " .. event, h, rec.frame, event, ...) end end
        end
    end
end

-- Moves the clock in 0.1 s steps; each step runs the timers that are due,
-- the playing animations and every visible frame's OnUpdate.
function Client:advance(seconds)
    local steps = math.max(1, math.floor((seconds or 0) / 0.1 + 0.5))
    if (seconds or 0) <= 0 then steps = 1 end
    local dt = (seconds or 0) <= 0 and 0 or 0.1
    self.stats.callbacks = 0
    self.callbackLimit = 100000
    local ok, err = pcall(function()
        for _ = 1, steps do
            self.now = self.now + dt
            if self._runUnitWatch and next(self.unitWatch) then self:_runUnitWatch() end -- 0.32.0: the unit watch's own tick
            if self._auraFrame then self:_auraFrame() end -- 0.32.1: aura containers marked dirty draw again
            -- timers due now (callbacks added meanwhile wait for the next step)
            local timers = self._timers
            local due = {}
            local i = 1
            while i <= #timers do
                if timers[i].due <= self.now + 1e-9 then
                    due[#due + 1] = table.remove(timers, i)
                else
                    i = i + 1
                end
            end
            table.sort(due, function(a, b)
                if a.due ~= b.due then return a.due < b.due end
                return a.seq < b.seq
            end)
            for _, t in ipairs(due) do
                self.stats.timers = self.stats.timers + 1
                if t.addon then self.stats.addonTimers = self.stats.addonTimers + 1 end
                self._protect("C_Timer callback", t.fn)
            end
            -- animations
            for _, rec in ipairs(self:_animGroups()) do
                rec.elapsed = rec.elapsed + dt
                local duration = 0
                for _, a in ipairs(rec.anims) do duration = math.max(duration, self._state(a).duration or 0) end
                local loops = (rec.looping == "REPEAT" or rec.looping == "BOUNCE") and duration > 0
                if loops and rec.elapsed >= duration then
                    rec.elapsed = rec.elapsed - duration
                    rec.loops = (rec.loops or 0) + 1
                    self._runScript(rec.frame, "OnLoop", "FORWARD")
                elseif rec.elapsed >= duration then
                    rec.playing = false
                    self:_animDone(rec)
                end
            end
            -- OnUpdate on visible frames
            for _, rec in ipairs(self:frames()) do
                local fn = rec.scripts.OnUpdate
                if fn and rec.frame:IsVisible() then
                    if rec.addonFile then self.stats.addonOnUpdate = self.stats.addonOnUpdate + 1 end
                    self._protect((rec.name or rec.type) .. ":OnUpdate", fn, rec.frame, dt)
                end
            end
            if self._stubsS then self._stubsS.runTimers() end
        end
    end)
    self.callbackLimit = nil
    if not ok then error(err, 0) end
end

---------------------------------------------------------------------------
-- Test helpers
---------------------------------------------------------------------------

-- Every frame created (Blizzard's stand-ins and the addon's), as inspection
-- records: rec.frame, rec.type, rec.name, rec.shown, rec.scripts, rec.hooks,
-- rec.events, rec.children, rec.regions, rec.addonFile (the addon file that
-- made it, or nil), rec.blizzard; frame methods work on the record too
-- (rec:IsShown()).
function Client:frames()
    local out = {}
    for _, w in ipairs(self:_allFrames()) do out[#out + 1] = self._state(w) end
    return out
end

function Client:find(pred)
    for _, rec in ipairs(self:frames()) do
        if pred(rec) then return rec end
    end
    return nil
end

local function Frame(c, f)
    if type(f) == "table" and rawget(f, "frame") then return rawget(f, "frame") end
    return f
end

-- Runs one script of a frame (and its hooks), as the game would.
function Client:script(f, name, ...)
    f = Frame(self, f)
    local st = self._state(f)
    if not st then error("fakeclient: c:script(): not a frame", 2) end
    self._runScript(f, name, ...)
end

-- A tap: OnMouseDown, OnMouseUp, OnClick("LeftButton", false). The button must be visible.
function Client:click(f, button)
    f = Frame(self, f)
    local st = self._state(f)
    if not st or st.type ~= "Button" then error("fakeclient: c:click(): not a button", 2) end
    if not f:IsVisible() then error("fakeclient: c:click(): the button is not visible", 2) end
    -- 0.32.0: a button from SecureUnitButtonTemplate. Only a click it is registered for reaches
    -- it; then PreClick, the game's own click (SecureUnitButton_OnClick, SecureTemplates.lua:841:
    -- the action of "*type1" / "type1" / "type" for the left button; "target" on a unit that is
    -- there calls TargetUnit, logged in c.calls; a unit that is not there does nothing, :719),
    -- PostClick. In a fight too: the click is the game's.
    if st.secureUnit then
        button = button or "LeftButton"
        local takes = false
        for _, kind in ipairs(st.clicks or { "LeftButtonUp" }) do
            if kind == "AnyUp" or kind == button .. "Up" then takes = true end
        end
        if not takes then return end
        self._runScript(f, "PreClick", button, false)
        local a = st.attributes or {}
        local n = ({ LeftButton = "1", RightButton = "2", MiddleButton = "3" })[button] or ""
        local action = a["type" .. n] or a["*type" .. n] or a.type
        local unit = a.unit
        -- 0.32.1: world.tapTargetsNobody: the game's click runs and the target stays as it was.
        if action == "target" and unit ~= nil and self.world.units[unit] ~= nil and not self.world.tapTargetsNobody then
            self.calls[#self.calls + 1] = { name = "TargetUnit", args = { unit, n = 1 } }
            self.targeted = unit
        end
        self._runScript(f, "PostClick", button, false)
        return
    end
    self._runScript(f, "OnMouseDown", button or "LeftButton")
    self._runScript(f, "OnMouseUp", button or "LeftButton")
    self._runScript(f, "OnClick", button or "LeftButton", false)
end

function Client:callsTo(name)
    local out = {}
    for _, call in ipairs(self.calls) do
        if call.name == name then out[#out + 1] = call end
    end
    return out
end

-- The errors that count: the client's own (script errors) plus the addon's
-- error log and any action the game would have blocked. Empty table if clean.
function Client:problems()
    local out = {}
    for _, e in ipairs(self.errors) do out[#out + 1] = "Lua error in " .. e.where .. ": " .. e.msg end
    local PE = self.PE
    local list = PE and PE.errors
    if type(list) == "table" then
        for _, e in ipairs(list) do
            out[#out + 1] = "PE:LogError(" .. tostring(e.module) .. "): " .. tostring(e.msg)
                .. (e.stack and e.stack ~= "" and ("\n      " .. e.stack:gsub("\n", "\n      ")) or "")
        end
    end
    for _, b in ipairs(self.blocked) do out[#out + 1] = "action blocked in combat: " .. b.name end
    return out
end

function Client:assertClean(where)
    local p = self:problems()
    if #p > 0 then
        error((where and (where .. ": ") or "") .. table.concat(p, "\n  "), 2)
    end
end

-- Puts back the real _G (QuestieDB's loader writes there).
function Client:destroy()
    local saved = self._realG
    if not saved then return end
    for k in pairs(_G) do if saved[k] == nil then _G[k] = nil end end
    for k, v in pairs(saved) do if _G[k] ~= v then _G[k] = v end end
    self._realG = nil
end

---------------------------------------------------------------------------
-- World actions (the things a player does), so tests read like play
---------------------------------------------------------------------------

function Client:openWorldMap(mapID)
    self.world.worldMapID = mapID
    self.worldMap:Show()
    self._protect("WorldMapFrame:OnMapChanged", self.worldMap.OnMapChanged, self.worldMap)
end

function Client:zoomWorldMap(scale)
    self._state(self.worldMapCanvas).scale = scale
    self._protect("WorldMapFrame:OnCanvasScaleChanged", self.worldMap.OnCanvasScaleChanged, self.worldMap)
end

function Client:closeWorldMap()
    self.worldMap:Hide()
end

-- WorldMapMixin:Maximize / Minimize (Blizzard_WorldMap.lua:40-73).
function Client:maximizeWorldMap()
    self.worldMap:Maximize()
end

function Client:minimizeWorldMap()
    self.worldMap:Minimize()
end

function Client:openBag()
    -- ContainerFrameCombinedBagsMixin:OnShow lays the items out, then runs the layout pass.
    if self.bagButtons then self:layoutBagItems() end
    self._state(self.bagFrame).shown = false
    self.bagFrame:Show()
    self._protect("UpdateContainerFrameAnchors", self.env.UpdateContainerFrameAnchors)
end

function Client:closeBag()
    self.bagFrame:Hide()
end

-- Gives the combined bag item buttons on a grid (ContainerFrame.lua: the frame's `Items` array,
-- AcquireNewItemButton). Returns them as grid[column][row], column 1 leftmost, row 1 at the top.
function Client:fillBag(columns, rows)
    local bag = self.bagFrame
    local items, grid = {}, {}
    for col = 1, columns do grid[col] = {} end
    for row = 1, rows do
        for col = 1, columns do
            local b = self._createWidget("Button", nil, bag, { blizzard = true })
            b:SetSize(37, 37)
            b:SetPoint("TOPLEFT", bag, "TOPLEFT", 8 + (col - 1) * 42, -60 - (row - 1) * 42)
            items[#items + 1] = b
            grid[col][row] = b
        end
    end
    rawset(bag, "Items", items)
    return grid
end

-- The combined bag as the game builds it, in place of fillBag's plain grid: a money frame,
-- `GamepadBagBar` with its seven bag buttons in `BagButtonArray` (backpack, four bags, reagent
-- bag, key ring: Blizzard_MainMenuBarBagButtons/Camelot/MainMenuBarBagButtons.xml:99-138) and
-- one item button per slot in the bag's `Items` (ContainerFrame.lua:1058-1078).
-- `sizes`: the slot counts of the backpack and the four bags (default 16, 12, 12, 10, 10);
-- `keyring`: the key ring's slot count (default 4; it starts collapsed, as in the game).
-- world.collapsed[bagID] = true leaves that bag's slots out of the layout (bag IDs 0 to 5, key
-- ring -2). Widget calls the addon makes on these buttons go into c.calls as
-- "GamepadBagButton:<method>" and "ContainerItemButton:<method>"; the stand-in's own layout
-- writes the anchors directly, so everything logged is the addon's doing.
local KEYRING = -2
function Client:buildBag(sizes, keyring)
    if not self.snapshot.frame.GamepadBagBar then
        error("fakeclient: frame GamepadBagBar is not in the API snapshot", 2)
    end
    sizes = sizes or { 16, 12, 12, 10, 10 }
    local bag, world = self.bagFrame, self.world
    local make, state = self._createWidget, self._state
    local money = make("Frame", nil, bag, { blizzard = true })
    money:SetSize(168, 17)
    money:SetPoint("BOTTOMRIGHT", bag, "BOTTOMRIGHT", -7, 7)
    rawset(bag, "MoneyFrame", money)
    local bar = make("Frame", "GamepadBagBar", bag, { blizzard = true })
    bar:SetSize(215, 50)
    local info, all, icons, array = {}, {}, {}, {}
    local function Button(parent, label, entry)
        local b = make("Button", nil, parent, { blizzard = true })
        b:SetSize(37, 37)
        self._logMutations(b, label)
        entry.button = b
        info[b] = entry
        all[#all + 1] = b
        return b
    end
    for i, bagID in ipairs({ 0, 1, 2, 3, 4, 5, KEYRING }) do
        local b = Button(bar, "GamepadBagButton", { kind = "icon", bag = bagID })
        -- GamepadBagBarMixin:OnLoad: hidden unless the Gamepad UI is on.
        if not world.gamepadUI then state(b).shown = false end
        icons[bagID], array[i] = b, b
    end
    rawset(bar, "BagButtonArray", array)
    -- UpdateItemSlots: bags from the last to the first, each bag's slots from the last to the first.
    local size = { [KEYRING] = keyring or 4, [5] = 0 }
    for i = 1, 5 do size[i - 1] = sizes[i] or 0 end
    local items, slots = {}, {}
    for _, bagID in ipairs({ 5, 4, 3, 2, 1, 0, KEYRING }) do
        slots[bagID] = {}
        for slot = size[bagID], 1, -1 do
            local b = Button(bag, "ContainerItemButton", { kind = "slot", bag = bagID, slot = slot })
            state(b).shown = false
            -- ContainerFrameItemButtonMixin:Initialize (ContainerFrame.lua:1857-1864): the bag
            -- goes into the plain field bagID (through the "bagid" attribute, :1824-1843), the
            -- slot is the button's ID. Both follow c:shuffleBagButtons().
            rawset(b, "bagID", bagID)
            rawset(b, "GetID", function(w) return info[w].slot end)
            items[#items + 1] = b
            slots[bagID][slot] = b
        end
    end
    rawset(bag, "Items", items)
    world.collapsed = world.collapsed or {}
    if world.collapsed[KEYRING] == nil then world.collapsed[KEYRING] = true end
    self.bagButtons, self.bagInfo, self.bagIcons, self.bagSlots, self.bagMoney = all, info, icons, slots, money
    self.bagSizes = size
    return self
end

-- Blizzard's item layout (ContainerFrameMixin:UpdateItemLayout, ContainerFrame.lua:1080-1106):
-- one list of every slot of every bag that is not collapsed plus, with the Gamepad UI on, one
-- bag button per bag; sorted by bag from the last to the first (key ring ahead of all), a bag's
-- slots ahead of its own button; laid out ten to a row from the bottom right upward, 42 apart,
-- each button with the one point BOTTOMRIGHT on the money frame's TOPRIGHT (AnchorUtil.GridLayout,
-- ContainerFrame.lua:3032-3034). Buttons left out have no points (Pool_HideAndClearAnchors).
function Client:layoutBagItems()
    assert(self.bagButtons, "fakeclient: buildBag first")
    local world, state = self.world, self._state
    local list = {}
    for _, bagID in ipairs({ KEYRING, 5, 4, 3, 2, 1, 0 }) do
        -- Mouse style: no bag is collapsed, and the key ring is not part of the combined bag.
        local absent = not world.gamepadUI and bagID == KEYRING
        local collapsed = absent or (world.gamepadUI and world.collapsed[bagID])
        for slot = self.bagSizes[bagID], 1, -1 do
            local b = self.bagSlots[bagID][slot]
            local st = state(b)
            -- A collapsed bag's buttons are still shown (ContainerFrameItemButtonMixin:Initialize)
            -- but have no place: the pool cleared their points and the layout skips them.
            st.points, st.shown = {}, not absent
            if not collapsed then list[#list + 1] = b end
        end
        if world.gamepadUI then list[#list + 1] = self.bagIcons[bagID] end
    end
    for i, b in ipairs(list) do
        local row, col = math.floor((i - 1) / 10), (i - 1) % 10
        state(b).points = { { point = "BOTTOMRIGHT", rel = self.bagMoney, relPoint = "TOPRIGHT",
            x = -col * 42, y = 4 + row * 42 } }
        self.bagInfo[b].order = #list - i + 1   -- reading order: 1 is the top left button
    end
    -- UpdateFrameSize: the window is as tall as its rows.
    local bst = state(self.bagFrame)
    bst.width, bst.height = 436, 96 + math.ceil(#list / 10) * 42
end

-- Blizzard's X on a bag button (Gamepad_ToggleCollapseBag, ContainerFrame.lua:3345-3354): the
-- bag is collapsed or expanded, the items are laid out again and the layout pass runs.
function Client:collapseBag(bagID, collapsed)
    self.world.collapsed[bagID] = collapsed and true or nil
    self:relayoutBag()
end

-- A full Blizzard layout of the open bag: the items, then the layout pass.
function Client:relayoutBag()
    self:layoutBagItems()
    self._protect("UpdateContainerFrameAnchors", self.env.UpdateContainerFrameAnchors)
end

-- Blizzard hands its pooled item buttons back to the slots in no fixed order each time the
-- bag is generated (ContainerFrame_GenerateFrame; the pool's free list is walked with pairs,
-- Pools.lua), so after the bag is closed and opened, or a bag is folded, a slot may be served
-- by another button. This changes which button serves which slot: every slot gets the button
-- that served the slot `by` places on (default 7), over all bags together. Nothing is laid out
-- here; follow it with c:openBag(), c:collapseBag() or c:relayoutBag(). c.bagSlots and
-- c.bagInfo follow, so c:bagCells() still tells the truth.
function Client:shuffleBagButtons(by)
    assert(self.bagButtons, "fakeclient: buildBag first")
    local places, buttons = {}, {}
    for _, bagID in ipairs({ KEYRING, 5, 4, 3, 2, 1, 0 }) do
        for slot = 1, self.bagSizes[bagID] do
            places[#places + 1] = { bag = bagID, slot = slot }
            buttons[#buttons + 1] = self.bagSlots[bagID][slot]
        end
    end
    local n = #places
    if n < 2 then return end
    by = (by or 7) % n
    if by == 0 then by = 1 end
    for i, place in ipairs(places) do
        local b = buttons[(i - 1 + by) % n + 1]
        self.bagSlots[place.bag][place.slot] = b
        local e = self.bagInfo[b]
        e.bag, e.slot = place.bag, place.slot
        rawset(b, "bagID", place.bag)
    end
end

-- A client whose bag has no bag bar (the name is gone, the buttons stay where they are).
function Client:removeBagBar()
    rawset(self.env, "GamepadBagBar", nil)
end

-- Where every laid-out button of the built bag is now, in Blizzard's reading order (the order
-- its own layout gives: backpack button, backpack slots 1.., first bag's button, ...). Each
-- entry: button, kind ("icon" or "slot"), bag, slot, x, y (the anchor's offsets), col (1 is the
-- leftmost of the ten columns) and row (1 is the top row in use). Buttons that are hidden or
-- have no point (a collapsed bag's slots) are left out.
function Client:bagCells()
    local out, top = {}, nil
    for _, b in ipairs(self.bagButtons) do
        local st = self._state(b)
        local p = st.points[1]
        if st.shown and #st.points == 1 then
            local e = self.bagInfo[b]
            out[#out + 1] = { button = b, kind = e.kind, bag = e.bag, slot = e.slot, order = e.order,
                point = p.point, rel = p.rel, relPoint = p.relPoint, x = p.x, y = p.y }
            if not top or p.y > top then top = p.y end
        end
    end
    for _, e in ipairs(out) do
        e.col = 10 + e.x / 42
        e.row = 1 + (top - e.y) / 42
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    return out
end

-- A client without Blizzard's controller navigation helpers (world.noSmartNav).
function Client:removeSmartNav()
    self.world.noSmartNav = true
    rawset(self.env, "SMART_NAV_INPUT_DIRECTION", nil)
    rawset(self.env, "SmartNavigation_AddJumpNavigationOverride", nil)
    rawset(self.env, "SmartNavigation_ClearJumpNavigationOverridesInDirection", nil)
end

-- The controller cursor leaves the button it is on (SmartNavigation.lua:680: the button's
-- optional OnSmartNavDeselect is called).
function Client:padLeave()
    local prev = self.padFocus
    self.padFocus = nil
    local fn = prev and rawget(prev, "OnSmartNavDeselect")
    if type(fn) == "function" then self._protect("OnSmartNavDeselect", fn, prev) end
end

-- One d-pad press with the cursor on `from`, by the rule at the top of Blizzard's Navigate
-- (SmartNavigation.lua:1503-1530): a jump override for that direction ("left", "right", "up",
-- "down") that is a visible frame takes the cursor there, whatever window it belongs to.
-- Returns the button the cursor went to, or nil when there is no usable override (the game
-- then moves inside the window's own grid, which the stand-in does not model).
function Client:padMove(from, dir)
    local target = rawget(from, "smartNavigationOverride-" .. dir)
    if not (self._isWidget(target) and target:IsVisible()) then return nil end
    if self.padFocus == nil then self.padFocus = from end
    self:padLeave()
    self.padFocus = target
    local fn = rawget(target, "OnSmartNavSelect")
    if type(fn) == "function" then self._protect("OnSmartNavSelect", fn, target) end
    return target
end

function Client:openMerchant()
    self.world.merchant.open = true
    self.env.MerchantFrame:Show()
    self:fire("MERCHANT_SHOW")
end

function Client:closeMerchant()
    self.world.merchant.open = false
    self.env.MerchantFrame:Hide()
    self:fire("MERCHANT_CLOSED")
end

-- 0.30.0 (Auto turn-in): a quest giver (world.questGiver, described in Client.new). def.quests
-- are put in the quest log too (complete as given) unless def.notInLog. Returns the table.
function Client:questGiver(def)
    def = def or {}
    def.kind = def.kind or "gossip"
    if def.guid == nil and not def.noGuid then def.guid = "Creature-0-1-2-3-100-0000000001" end
    def.quests = def.quests or {}
    def.offers = def.offers or {}
    for _, q in ipairs(def.offers) do q.page = q.page or {} end
    for _, q in ipairs(def.quests) do
        q.page = q.page or {}
        if not def.notInLog then
            local log = self.world.questLog.quests
            log[#log + 1] = { id = q.id, title = q.title, complete = q.complete == true, objectives = {} }
        end
    end
    self.world.questGiver = def
    return def
end

-- Talks to the quest giver: its list window opens (GOSSIP_SHOW with its textureKit, or QUEST_GREETING).
function Client:talkToQuestGiver()
    local qg = assert(self.world.questGiver, "c:talkToQuestGiver(): no c:questGiver set")
    self._questWindow.show(qg.kind)
end

-- Opens a quest's page ("progress" or "reward") as the game does (QUEST_PROGRESS / QUEST_COMPLETE);
-- quest is one of world.questGiver.quests.
function Client:openQuestPage(page, quest)
    self._questWindow.show(page, quest)
end

-- Opens an offered quest's detail page as the game does (QUEST_DETAIL, its payload the quest's
-- startItem); quest is one of world.questGiver.offers.
function Client:openQuestDetail(quest)
    self._questWindow.show("detail", quest)
end

-- Changes the quest on the open page without any event (a stale timer's test).
function Client:swapQuestOnPage(quest)
    self.world.questGiver.current = quest
end

-- The window closes (GOSSIP_CLOSED or QUEST_FINISHED).
function Client:closeQuestGiver()
    self._questWindow.close(false)
end

-- The bank window shown and hidden (the game opens the bag beside it; open that with c:openBag()).
function Client:openBank()
    self.env.BankFrame:Show()
end

function Client:closeBank()
    self.env.BankFrame:Hide()
end

-- The quest log's menu, opened the way the game does (by the global name, so a
-- hook on it runs). Returns the menu frame.
function Client:openQuestMenu()
    local fn = rawget(self.env, "QuestMapLogTitleButton_CreateContextMenu")
    if type(fn) ~= "function" then error("fakeclient: c:openQuestMenu(): this client has no quest menu function", 2) end
    self.lastQuestMenu = nil
    self._protect("QuestMapLogTitleButton_CreateContextMenu", fn, { questID = 1 })
    return self.lastQuestMenu
end

function Client:enterCombat()
    self:fire("PLAYER_REGEN_DISABLED") -- lockdown starts after this event's handlers
    self.world.inCombat = true
end

function Client:leaveCombat()
    self.world.inCombat = false
    self:fire("PLAYER_REGEN_ENABLED")
end

-- 0.24.0 (step aside): the game's Gamepad UI box changed to `style`
-- (Enum.InputDeviceInterfaceType: 0 keyboard and mouse, 1 Gamepad). The box sets the setting
-- InputDeviceInterfaceStyle (Blizzard_SettingsDefinitions_Shared/Gamepad.lua:276-286) and the
-- game announces it at once (CVAR_UPDATE is a SynchronousEvent, ConsoleDocumentation.lua:174-183).
-- C_InputInterfaceStyle.GetCurrentStyle reads world.gamepadUI, so it answers the new style from
-- here on (on the device it may answer it a little later; the addon reads it a frame later).
-- The game sends no event of its own for the change (InputInterfaceStyleDocumentation.lua).
-- Whether the game reloads the UI then is not known: a test that wants that makes a new client.
function Client:setStyle(style)
    self.world.gamepadUI = style == 1
    self.world.cvars.InputDeviceInterfaceStyle = tostring(style)
    self:fire("CVAR_UPDATE", "InputDeviceInterfaceStyle", tostring(style))
end

-- 0.24.0: the restricted mode of a fight in an instance (on true, off false): every answer the
-- game may hide comes back secret at once: health, power, names, the cast's fields and the
-- combo points (unitSecret), threat (threatSecret), PvP identity (identitySecret), every aura
-- field with its instance ID (auraSecret), the totems and their time (totemsHidden,
-- totemDurationHidden). The raid marker is always secret.
function Client:restrict(on)
    local w = self.world
    on = on and true or false
    w.unitSecret, w.threatSecret, w.identitySecret, w.auraSecret = on, on, on, on
    w.totemsHidden, w.totemDurationHidden = on, on
    w.auraIdPlain = false
end

-- (text, playerName, languageName, channelName, playerName2, specialFlags,
-- zoneChannelID, channelIndex, channelBaseName, languageID, lineID, guid, ...)
-- (ChatInfoDocumentation.lua CHAT_MSG_WHISPER payload)
-- guid (0.30.0): the payload's GUID (default a fixed one).
function Client:whisperIn(from, text, guid)
    self.lineID = (self.lineID or 0) + 1
    self:fire("CHAT_MSG_WHISPER", text or "hi", from, "Common", "", from, "", 0, 0, "", 7, self.lineID,
        guid or "Player-1-0000ABCD", 0, false, false, false, false)
end

-- 0.30.0 (Social.lua): another player's requests, as the game sends them (world.social describes
-- the rest). Each shows the game's own box (world.popups, StaticPopup_Visible) and fires the event.
-- A party invite: PARTY_INVITE_REQUEST (name, isTank, isHealer, isDamage, isNativeRealm,
-- isCrossShard, allowMultipleRoles, inviterGUID, questSessionActive) (PartyInfoDocumentation.lua:767-781).
-- opts.tank / healer / damage / quest: a role or quest-session invite (the game shows another box
-- then, Mainline/EventImplementation.lua:757-778); opts.noBox: no box at all.
function Client:inviteFrom(name, guid, opts)
    opts = opts or {}
    local roles = opts.tank or opts.healer or opts.damage
    if not opts.noBox and not roles and not opts.quest then self.world.popups.PARTY_INVITE = true end
    self:fire("PARTY_INVITE_REQUEST", name, opts.tank or false, opts.healer or false, opts.damage or false, false, false,
        false, guid, opts.quest or false)
end

-- The inviter took the invite back (the game hides its box, Shared/EventImplementation.lua:155-157).
function Client:cancelInvite()
    self.world.popups.PARTY_INVITE = nil
    self:fire("PARTY_INVITE_CANCEL")
end

-- DUEL_REQUESTED (playerName) (DuelInfoDocumentation.lua:35-42), with the game's box.
function Client:duelFrom(name)
    self.world.popups.DUEL_REQUESTED = true
    self:fire("DUEL_REQUESTED", name)
end

-- CONFIRM_SUMMON (summonReason, skippingStartExperience) (UnitDocumentation.lua:3585-3594); def
-- overrides { area, reason (0 a spell), skipStart, timeLeft }. The box: GameDialogDefs.lua:131-139.
function Client:summonFrom(name, def)
    def = def or {}
    local s = { summoner = name, area = def.area or "Goldshire", reason = def.reason or 0,
        skipStart = def.skipStart or false, timeLeft = def.timeLeft or 120 }
    self.world.social.summon = s
    local which = "CONFIRM_SUMMON"
    if s.skipStart == true then which = "CONFIRM_SUMMON_STARTING_AREA" elseif s.reason == 1 then which = "CONFIRM_SUMMON_SCENARIO" end
    self.world.popups[which] = true
    self:fire("CONFIRM_SUMMON", s.reason, s.skipStart)
end

function Client:cancelSummon()
    self.world.social.summon = nil
    self.world.popups.CONFIRM_SUMMON, self.world.popups.CONFIRM_SUMMON_SCENARIO = nil, nil
    self.world.popups.CONFIRM_SUMMON_STARTING_AREA = nil
    self:fire("CANCEL_SUMMON")
end

-- The player is dead and someone offers a resurrection: RESURRECT_REQUEST (inviter)
-- (DeathInfoDocumentation.lua:161-169), with the box the game picks (Mainline/EventImplementation.lua:743-755).
function Client:resurrectFrom(name)
    local w = self.world
    w.units.player.dead = true
    local r = w.social.res
    if not w.social.hardcore then
        local which = "RESURRECT_NO_TIMER"
        if r.sickness == true then which = "RESURRECT" elseif r.timer == true then which = "RESURRECT_NO_SICKNESS" end
        w.popups[which] = true
    end
    self:fire("RESURRECT_REQUEST", name)
end

-- The player is alive again (the game hides the resurrection boxes, Camelot/EventImplementation.lua:37-46).
function Client:standUp()
    local w = self.world
    w.units.player.dead = false
    w.popups.RESURRECT, w.popups.RESURRECT_NO_SICKNESS, w.popups.RESURRECT_NO_TIMER = nil, nil, nil
    self:fire("PLAYER_ALIVE")
end

-- 0.30.3: a Battle.net whisper from / to Battle.net friend number id (world.social.bnet[id]):
-- CHAT_MSG_BN_WHISPER(_INFORM), the payload of ChatInfoDocumentation.lua:1086-1111 (arg 2 the name
-- token, arg 13 bnSenderID). opts.secretID: arg 13 is a secret.
function Client:bnWhisperIn(id, text, opts)
    self:_bnWhisper("CHAT_MSG_BN_WHISPER", id, text or "hi", opts)
end

function Client:bnWhisperOut(id, text, opts)
    self:_bnWhisper("CHAT_MSG_BN_WHISPER_INFORM", id, text or "hello", opts)
end

function Client:_bnWhisper(event, id, text, opts)
    self.lineID = (self.lineID or 0) + 1
    local b = self.world.social.bnet[id] or {}
    local token = b.token or ("|Kq" .. id .. "|k")
    local sender = (opts and opts.secretID) and self:secret(id) or id
    self:fire(event, text, token, "", "", token, "", 0, 0, "", 0, self.lineID, "", sender, false, false, false, false)
end

function Client:whisperOut(to, text, guid)
    self.lineID = (self.lineID or 0) + 1
    self:fire("CHAT_MSG_WHISPER_INFORM", text or "hello", to, "Common", "", to, "", 0, 0, "", 7, self.lineID,
        guid or "Player-1-0000ABCE", 0, false, false, false, false)
end

return Client
