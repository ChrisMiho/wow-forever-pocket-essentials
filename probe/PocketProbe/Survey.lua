local ADDON_NAME, P = ...

-- Probe 0.11.0 (spec docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md, section 9).
--
-- 1. The survey: what the game lets an addon read. One list of calls, asked in both taps of
--    Check everything (out of a fight, and in a fight from the round Fight button). Each row
--    is one call inside pcall; what is saved is the kind of its answer and nothing else:
--      plain <type>     an ordinary value
--      hidden <type>    a value the game hides (it cannot be compared or printed)
--      nothing          no value came back
--      raised: <text>   the call raised an error (the game's own words, cut short)
--      missing          the function is not on this client
--      no target / no pet / no party member / no nameplate in view   nothing to ask about
--    Never a name, a text or a number read from the game. The few rows marked `say` are the
--    game's own yes / no answers about what it hides; those say "(yes)" or "(no)".
--    Saved as PocketProbeDB.survey = { list = { { id, area, label }, ... },
--    out = { at, cells = { [id] = text } }, fight = { at, cells = { ... } } }.
--
-- 2. Trials for open questions (area "Open questions", no rows on the panel): a frame of ours
--    on a nameplate and on a friendly one, the nameplate see-through settings, a cast button
--    of ours, a button of ours that would target a unit, a button of ours set to an item and
--    to a spell, a bar of ours fed a hidden value, the line height of a text of ours. No
--    button is ever clicked: each is 1 by 1, draws nothing, takes no mouse and no click. Each touches only frames of the
--    probe's own; a game frame is only read or named as an anchor. None clicks, casts or
--    targets, and none leaves a setting changed.
--
-- Proof in Blizzard's source (forever branch, build 71091; paths under Interface/AddOns,
-- "Doc/" is Blizzard_APIDocumentationGenerated/):
--   UnitHealth, UnitHealthMax, UnitHealthPercent      Doc/UnitDocumentation.lua:1526, :1472, :1506
--   UnitPower, UnitPowerMax, UnitPowerType            Doc/UnitDocumentation.lua:2732, :2801, :2859
--   UnitLevel, UnitName, UnitClassBase                Doc/UnitDocumentation.lua:2474, :2489, :930
--   UnitExists, UnitIsDeadOrGhost, UnitGUID           Doc/UnitDocumentation.lua:1192, :1931, :1241
--   UnitClassification, UnitCreatureType              Doc/UnitDocumentation.lua:966, :1030
--   UnitReaction, UnitCanAttack, UnitIsEnemy          Doc/UnitDocumentation.lua:2983, :763, :1946
--   UnitIsTapDenied, UnitIsPlayer, UnitIsUnit         Doc/UnitDocumentation.lua:2365, :2271, :2410
--   UnitAffectingCombat, UnitPosition                 Doc/UnitDocumentation.lua:614, :2714
--   UnitThreatSituation, UnitDetailedThreatSituation  Doc/UnitDocumentation.lua:3279, :1086
--   UnitCastingInfo, UnitChannelInfo                  Doc/UnitDocumentation.lua:828, :870
--   UnitCastingDuration, UnitChannelDuration          Doc/UnitDocumentation.lua:811, :854
--   UnitInRange, GetComboPoints                       Doc/UnitDocumentation.lua:1700, :91
--   Enum.PowerType.ComboPoints                        Doc/PowerTypeConstantsDocumentation.lua:29
--   CurveConstants.ScaleTo100                         Blizzard_SharedXMLBase/CurveConstants.lua:9-12
--   C_UnitAuras.GetAuraDataByIndex, GetUnitAuraInstanceIDs, GetUnitAuras
--                                                     Doc/UnitAuraDocumentation.lua:208, :475, :495
--   C_UnitAuras.GetAuraDataByAuraInstanceID, GetAuraDuration, GetAuraApplicationDisplayCount
--                                                     Doc/UnitAuraDocumentation.lua:190, :286, :128
--   C_Spell.GetSpellCooldown, GetSpellCooldownDuration, GetSpellCharges, IsSpellUsable,
--   GetSpellInfo, IsSpellInRange                      Doc/SpellDocumentation.lua:309, :327, :291, :980, :416, :948
--   C_ActionBar.HasAction, GetActionCooldown, GetActionCooldownDuration, GetActionDisplayCount,
--   IsUsableAction, IsActionInRange, GetActionTexture Doc/ActionBarFrameDocumentation.lua:467, :164, :181, :199, :919, :624, :270
--   GetActionInfo(slot) -> kind, id                   Blizzard_NewPlayerExperience/Blizzard_TutorialServices.lua:166
--   the main bar's buttons and their .action          Blizzard_GamepadActionBars/ActionBar.lua:8-17,
--                                                     Blizzard_ActionBar/Shared/ActionButton.lua:545
--   C_Container.GetContainerItemCooldown, GetContainerNumSlots, GetContainerItemInfo,
--   GetContainerNumFreeSlots, CalculateTotalNumberOfFreeBagSlots
--                                                     Doc/ContainerDocumentation.lua:122, :313, :192, :297, :11
--   C_Item.GetItemCooldown                            Doc/ItemDocumentation.lua:434
--   GetInventoryItemCooldown("player", slot)          Blizzard_UIPanels_Game/Camelot/PaperDollFrame.lua:2196
--   GetPetActionCooldown(index)                       Blizzard_GamepadActionBars/Camelot/PetActionFlyoutButton.lua:86
--   C_PetInfo.GetPetHappiness                         Doc/PetInfoDocumentation.lua:35
--   GetTotemInfo, GetTotemDuration, GetTotemTimeLeft  Doc/TotemDocumentation.lua:59, :44, :82
--   C_NamePlate.GetNamePlates, GetNamePlateForUnit    Doc/NamePlateDocumentation.lua:37, :11
--   a plate's unitToken, UnitFrame                    Blizzard_NamePlates/Blizzard_NamePlateBase.lua:30
--   UnitFrame.HealthBarsContainer                     Blizzard_NamePlates/Blizzard_NamePlates.xml:103
--   C_QuestLog.GetNumQuestLogEntries, GetInfo, GetQuestObjectives, IsComplete, IsOnQuest,
--   ReadyForTurnIn, UnitIsRelatedToActiveQuest        Doc/QuestLogDocumentation.lua:303, :191, :477, :734, :825, :1174, :1287
--   GetMoney, GetPlayerFacing, IsIndoors, IsMounted, IsResting
--                                                     Doc/PlayerScriptDocumentation.lua:642, :828, :1342, :1399, :1471
--   C_Map.GetBestMapForUnit, GetPlayerMapPosition     Doc/MapDocumentation.lua:49, :437
--   GetZoneText, GetMinimapZoneText                   Doc/ZoneScriptDocumentation.lua:52, :19
--   GetChatWindowInfo(index) (name, size, r, g, b, alpha, shown, locked, docked)
--                                                     Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.lua:461
--   ChatFrame1:GetNumMessages                         Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.lua:330
--   DEFAULT_CHAT_FRAME:GetFont                        Doc/SimpleHTMLAPIDocumentation.lua:23 (a font-holding frame)
--   C_ChatInfo.InChatMessagingLockdown                Doc/ChatInfoDocumentation.lua:293
--   C_Secrets.HasSecretRestrictions, ShouldAurasBeSecret, ShouldCooldownsBeSecret,
--   ShouldUnitHealthMaxBeSecret, ShouldUnitPowerBeSecret, ShouldUnitIdentityBeSecret,
--   ShouldUnitSpellCastBeSecret, ShouldUnitThreatStateBeSecret, ShouldTotemSlotBeSecret
--                                                     Doc/SecretPredicateAPIDocumentation.lua:93, :119, :129, :289, :321, :305, :355, :398, :188
--   region :IsProtected, :IsForbidden                 Doc/SimpleScriptRegionAPIDocumentation.lua:540,
--                                                     Doc/SimpleFrameScriptObjectAPIDocumentation.lua:242
--   region :SetAlphaFromBoolean                       Doc/SimpleRegionAPIDocumentation.lua:134
--   frame :SetAttribute, :GetAttribute                Doc/SimpleFrameAPIDocumentation.lua:1169, :290
--   SecureActionButtonTemplate (a protected frame)    Blizzard_FrameXML/SecureTemplates.xml:4, SecureTemplatesBase.xml:4
--   StatusBar :SetMinMaxValues, :SetValue, :GetValue, :GetMinMaxValues, :SetTimerDuration
--                                                     Doc/SimpleStatusBarAPIDocumentation.lua:229, :355, :162, :38, :334
--   FontString :GetLineHeight, :GetStringHeight, :GetSpacing
--                                                     Doc/SimpleFontStringAPIDocumentation.lua:203, :325, :312
--   C_CVar.GetCVarInfo                                Doc/CVarDocumentation.lua:82
--   "nameplateShowEnemies"                            Blizzard_NewPlayerExperience/Blizzard_Tutorial.lua:49
--   the dispel filters "HARMFUL|RAID" (what the game's own raid frames ask for),
--   "RAID_PLAYER_DISPELLABLE", "DISPELLABLE"         Blizzard_RaidUI/Mainline/Blizzard_RaidUI.xml:314,
--                                                     Blizzard_FrameXMLUtil/AuraUtil.lua:545, :275, :284, :287
--   an aura's dispelName, isHarmful, isRaid, canActivePlayerDispel
--                                                     Blizzard_FrameXMLUtil/AuraUtil.lua:48, :374,
--                                                     Blizzard_FrameXMLUtil/EditModeAuraDataProvider.lua:18-23,
--                                                     Blizzard_CombatAudioAlerts/Blizzard_CombatAudioAlertManager.lua:1196
--   C_UnitAuras.IsAuraFilteredOutByInstanceID         Doc/UnitAuraDocumentation.lua:515 (the nameplates' own check:
--                                                     Blizzard_NamePlates/Blizzard_NamePlateAuras.lua:172)
--   UnitCanAssist, UnitIsFriend                       Doc/UnitDocumentation.lua:745, :1977
--   IsInInstance                                      Doc/InstanceDocumentation.lua:170
--   SecureUnitButtonTemplate; "*type1" = "target" and "unit" make a click target that unit
--                                                     Blizzard_FrameXML/SecureTemplates.xml:21, SecureTemplates.lua:835-837
--   a cast button's "type" = "item" with "item" = "<bag> <slot>" or "item:<number>", and
--   "type" = "spell" with "spell"                     Blizzard_FrameXML/SecureTemplates.lua:418-436, :390-398
--   button :RegisterForClicks                         Doc/SimpleButtonAPIDocumentation.lua:271
--   C_Item.GetItemCount, GetItemIconByID              Doc/ItemDocumentation.lua:451, :611
--   C_Spell.GetSpellTexture                           Doc/SpellDocumentation.lua:595
--   a bag item's .stackCount, .iconFileID             Doc/ContainerDocumentation.lua:771, :770
-- Not proven by the source, asked through pcall (tests/api/unverified.txt has their worst case):
--   the settings nameplateMinAlpha and nameplateOccludedAlphaMult are named only in another
--   flavour's file (Blizzard_Commentator/Classic/Blizzard_Commentator.lua:270-271), and
--   nameplateMaxAlpha, nameplateSelectedAlpha and nameplateNotSelectedAlpha nowhere: a setting
--   this client lacks reads "not on this client".
--   Spell 6603 (the basic attack) is asked about when the main bar's first button holds no
--   spell; on a client without it the answer is "nothing".

local type, ipairs, pcall, tostring, select, unpack, rawget = type, ipairs, pcall, tostring, select, unpack, rawget
local tconcat, floor, abs = table.concat, math.floor, math.abs
local Find, IsSecret, Num, Str, Add = P.Find, P.IsSecret, P.Num, P.Str, P.Add

local SURVEY_AREA = "Survey"
local OPEN_AREA = "Open questions"

local function Has(obj, method)
    return type(obj) == "table" and type(obj[method]) == "function"
end

-- A game function by its dotted name, called inside pcall: true and its answers, or false.
local function Call(name, ...)
    local fn = Find(name)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

local function PlainTrue(ok, v)
    return ok and not IsSecret(v) and v == true
end

local function Pack(...)
    return { n = select("#", ...), ... }
end

-- Our own words for a class of value (Core.lua's P.Class).
local WORD = { readable = "plain", secret = "hidden", ["nil"] = "nothing" }

-- A number of ours rounded for a note.
local function Round(v, places)
    v = Num(v)
    if not v then return "?" end
    local m = 10 ^ (places or 1)
    return tostring(floor(v * m + 0.5) / m)
end

local function InFight()
    local ok, locked = Call("InCombatLockdown")
    return not (ok and not IsSecret(locked) and locked == false)
end

-- One step of a trial, watched the way a trial is (Run.lua, P.Watched): "allowed", or
-- "blocked" / "forbidden" (the game said so) or "raised", and what was named.
local function Try(id, fn)
    local _, _, sig = P.Watched(id, fn)
    if not sig then return "allowed" end
    if sig.kind == "error" then return "raised", sig.message end
    return sig.kind, sig.func
end

-- A step whose effect can be read back: "ignored" when nothing refused it and nothing changed.
local function Verdict(id, act, changed)
    local verdict, why = Try(id, act)
    if verdict ~= "allowed" then return verdict, why end
    local ok, did = pcall(changed)
    if not ok or did == nil then return P.CANT_TELL end
    return did and "allowed" or "ignored"
end

---------------------------------------------------------------------------
-- What the rows ask about
---------------------------------------------------------------------------

-- The first nameplate in view that addons may look at, or nil.
local function FirstPlate()
    local ok, plates = Call("C_NamePlate.GetNamePlates")
    if not ok or IsSecret(plates) or type(plates) ~= "table" then return nil end
    for i = 1, #plates do
        local plate = plates[i]
        if type(plate) == "table" and not IsSecret(plate) and Has(plate, "IsForbidden") then
            local okF, forbidden = pcall(plate.IsForbidden, plate)
            if okF and not IsSecret(forbidden) and forbidden == false then return plate end
        end
    end
    return nil
end

-- The unit a plate shows ("nameplate3"), or nil.
local function PlateUnit(plate)
    local unit = rawget(plate, "unitToken")
    if unit == nil then
        local frame = plate.UnitFrame
        if type(frame) == "table" and not IsSecret(frame) then unit = frame.unit end
    end
    return Str(unit)
end

-- The action slot of the main bar's first button that holds something (else slot 1).
local function FirstSlot()
    local bar = Find("GamepadMainActionBarFrame.PageUnit.TopCenteredAnchor.Bar")
    local buttons = type(bar) == "table" and not IsSecret(bar) and bar.actionButtons or nil
    local has = Find("C_ActionBar.HasAction")
    if type(buttons) == "table" and not IsSecret(buttons) and type(has) == "function" then
        for i = 1, 8 do
            local button = buttons[i]
            local slot = type(button) == "table" and not IsSecret(button) and Num(button.action) or nil
            if slot and slot >= 1 then
                local ok, held = pcall(has, slot)
                if PlainTrue(ok, held) then return slot end
            end
        end
    end
    return 1
end

local ATTACK = 6603   -- the basic attack, asked about when the bar gives no spell

local function FirstSpell(_, ctx)
    local ok, kind, id = Call("GetActionInfo", ctx.slot)
    if ok and Str(kind) == "spell" and Num(id) then return id end
    return ATTACK
end

-- The first bag slot that holds something: bag, slot, or nil.
local function FirstItem()
    local slots, info = Find("C_Container.GetContainerNumSlots"), Find("C_Container.GetContainerItemInfo")
    if type(slots) ~= "function" or type(info) ~= "function" then return nil end
    for bag = 0, 4 do
        local ok, n = pcall(slots, bag)
        n = ok and Num(n) or 0
        if n > 40 then n = 40 end
        for slot = 1, n do
            local okI, item = pcall(info, bag, slot)
            if okI and (IsSecret(item) or item ~= nil) then return bag, slot, item end
        end
    end
    return nil
end

-- The first quest in the log (not a header): its id, or nil.
local function FirstQuest()
    local okN, entries = Call("C_QuestLog.GetNumQuestLogEntries")
    entries = okN and Num(entries) or 0
    if entries > 50 then entries = 50 end
    for i = 1, entries do
        local ok, info = Call("C_QuestLog.GetInfo", i)
        if ok and type(info) == "table" and not IsSecret(info) then
            local header, id = info.isHeader, Num(info.questID)
            if not IsSecret(header) and not header and id and id > 0 then return id, i end
        end
    end
    return nil
end

-- A unit's first buff or debuff as the game numbers them: { unit, id }, or nil and why not.
local function AuraArgs(filter, ...)
    local extra = Pack(...)
    return function(unit)
        local ok, ids = Call("C_UnitAuras.GetUnitAuraInstanceIDs", unit, filter)
        if not ok then return nil, "no list to pick from" end
        if IsSecret(ids) then return nil, "the list is hidden" end
        if type(ids) ~= "table" then return nil, "none on the unit" end
        local id = ids[1]
        if not IsSecret(id) and id == nil then return nil, "none on the unit" end
        local args = { unit, id }
        for i = 1, extra.n do args[2 + i] = extra[i] end
        args.n = 2 + extra.n
        return args
    end
end

---------------------------------------------------------------------------
-- The list. A row: area, id, label, then either
--   call = "Dotted.Name", args = { ... } ("@unit" stands for the row's unit) or a function
--          (unit, ctx) returning the argument list (or nil and why there is nothing to ask), or
--   fn(unit, ctx) for the few rows that ask a frame: it returns the answers, or SKIP and why.
-- pick: which answer is classed (the first unless given). field: a field of that answer.
-- unit: the row is skipped ("no target") when that unit is not there. say: a yes / no answer
-- of the game about its own rules, saved with its value.
---------------------------------------------------------------------------

local U = "@unit"
local SKIP = {}
local survey = {}
P.survey = survey

local function Row(area, id, label, call, args, more)
    local e = more or {}
    e.area, e.id, e.label, e.call, e.args = area, id, label, call, args
    survey[#survey + 1] = e
    return e
end

local UNITS = { { "player", "you" }, { "target", "target" }, { "pet", "pet" }, { "party1", "party member" } }
local NO_UNIT = { target = "no target", pet = "no pet", party1 = "no party member" }

do
    local AREA = "Units"
    local curve = function(unit)
        local curves = Find("CurveConstants")
        return { unit, true, type(curves) == "table" and not IsSecret(curves) and curves.ScaleTo100 or nil, n = 3 }
    end
    local calls = {
        { "health", "health", "UnitHealth", { U } },
        { "healthmax", "full health", "UnitHealthMax", { U } },
        { "healthpct", "health out of 100", "UnitHealthPercent", curve },
        { "power", "power (mana, rage, energy)", "UnitPower", { U } },
        { "powermax", "full power", "UnitPowerMax", { U } },
        { "powertype", "kind of power", "UnitPowerType", { U } },
        { "level", "level", "UnitLevel", { U } },
        { "name", "name", "UnitName", { U } },
        { "class", "class", "UnitClassBase", { U } },
        { "dead", "dead or ghost", "UnitIsDeadOrGhost", { U } },
    }
    for _, unit in ipairs(UNITS) do
        for _, c in ipairs(calls) do
            Row(AREA, "unit." .. unit[1] .. "." .. c[1], unit[2] .. ": " .. c[2] .. " (" .. c[3] .. ")", c[3], c[4], { unit = unit[1] })
        end
    end
    local function Target(key, label, call, args) Row(AREA, "unit.target." .. key, "target: " .. label .. " (" .. call .. ")", call, args, { unit = "target" }) end
    Target("guid", "its id", "UnitGUID", { U })
    Target("kind", "elite or rare", "UnitClassification", { U })
    Target("creature", "kind of creature", "UnitCreatureType", { U })
    Target("reaction", "friend or foe towards you", "UnitReaction", { U, "player" })
    Target("attack", "can be attacked", "UnitCanAttack", { "player", U })
    Target("enemy", "is an enemy", "UnitIsEnemy", { "player", U })
    Target("tapped", "tapped by someone else", "UnitIsTapDenied", { U })
    Target("isplayer", "is a player", "UnitIsPlayer", { U })
    Target("fighting", "is in a fight", "UnitAffectingCombat", { U })
end

do
    local AREA = "Buffs and debuffs"
    for _, unit in ipairs(UNITS) do
        local u, word = unit[1], unit[2]
        local more = function() return { unit = u } end
        Row(AREA, "aura." .. u .. ".buff", word .. ": first buff by its place (GetAuraDataByIndex)",
            "C_UnitAuras.GetAuraDataByIndex", { U, 1, "HELPFUL" }, more())
        Row(AREA, "aura." .. u .. ".debuff", word .. ": first debuff by its place (GetAuraDataByIndex)",
            "C_UnitAuras.GetAuraDataByIndex", { U, 1, "HARMFUL" }, more())
        Row(AREA, "aura." .. u .. ".buffids", word .. ": the game's list of buff numbers (GetUnitAuraInstanceIDs)",
            "C_UnitAuras.GetUnitAuraInstanceIDs", { U, "HELPFUL" }, more())
        Row(AREA, "aura." .. u .. ".debuffids", word .. ": the game's list of debuff numbers (GetUnitAuraInstanceIDs)",
            "C_UnitAuras.GetUnitAuraInstanceIDs", { U, "HARMFUL" }, more())
        Row(AREA, "aura." .. u .. ".bufflist", word .. ": the game's whole buff list (GetUnitAuras)",
            "C_UnitAuras.GetUnitAuras", { U, "HELPFUL" }, more())
    end
    -- The fields of one buff (yours) and one debuff (the target's), read by its place in the list.
    local fields = { { "duration", "how long it lasts" }, { "expirationTime", "when it ends" }, { "icon", "picture" },
        { "applications", "stacks" }, { "name", "name" }, { "spellId", "spell number" }, { "auraInstanceID", "its number" },
        { "sourceUnit", "who cast it" } }
    for _, f in ipairs(fields) do
        Row(AREA, "aura.player.buff." .. f[1], "you: first buff, " .. f[2] .. " (." .. f[1] .. ")",
            "C_UnitAuras.GetAuraDataByIndex", { U, 1, "HELPFUL" }, { unit = "player", field = f[1] })
    end
    for _, f in ipairs(fields) do
        Row(AREA, "aura.target.debuff." .. f[1], "target: first debuff, " .. f[2] .. " (." .. f[1] .. ")",
            "C_UnitAuras.GetAuraDataByIndex", { U, 1, "HARMFUL" }, { unit = "target", field = f[1] })
    end
    -- The same two, asked for by the game's own number for them.
    for _, w in ipairs({ { "player", "you: first buff", "HELPFUL", "buff" }, { "target", "target: first debuff", "HARMFUL", "debuff" } }) do
        local id = "aura." .. w[1] .. "." .. w[4] .. ".byid"
        Row(AREA, id, w[2] .. " by its number (GetAuraDataByAuraInstanceID)",
            "C_UnitAuras.GetAuraDataByAuraInstanceID", AuraArgs(w[3]), { unit = w[1] })
        Row(AREA, id .. ".time", w[2] .. ", its time as the game's own timer (GetAuraDuration)",
            "C_UnitAuras.GetAuraDuration", AuraArgs(w[3]), { unit = w[1] })
        Row(AREA, id .. ".count", w[2] .. ", its stack text (GetAuraApplicationDisplayCount)",
            "C_UnitAuras.GetAuraApplicationDisplayCount", AuraArgs(w[3], 2, 99), { unit = w[1] })
    end
end

do
    -- For a healer's sign on teammates: which debuffs can be told apart as "can be dispelled".
    -- Asked for you and for the first party member (alone, the rows for you still answer).
    local AREA = "Debuffs to dispel"
    local filters = {
        { "all", "HARMFUL", "any debuff" },
        { "raid", "HARMFUL|RAID", "a debuff you can dispel (the raid frames' own filter)" },
        { "group", "HARMFUL|RAID_PLAYER_DISPELLABLE", "a debuff someone in your group can dispel" },
        { "any", "HARMFUL|DISPELLABLE", "a debuff that can be dispelled at all" },
    }
    local fields = { { "dispelName", "its kind (magic, curse, poison, disease)" }, { "canActivePlayerDispel", "you can dispel it" },
        { "isHarmful", "is harmful" }, { "isRaid", "is marked for raid frames" }, { "icon", "picture" },
        { "duration", "how long it lasts" }, { "expirationTime", "when it ends" } }
    for _, unit in ipairs({ UNITS[1], UNITS[4] }) do
        local u, word = unit[1], unit[2]
        for _, f in ipairs(filters) do
            Row(AREA, "dispel." .. u .. "." .. f[1], word .. ": first of " .. f[3] .. " (GetAuraDataByIndex, " .. f[2] .. ")",
                "C_UnitAuras.GetAuraDataByIndex", { U, 1, f[2] }, { unit = u })
        end
        Row(AREA, "dispel." .. u .. ".ids", word .. ": the game's list of debuffs you can dispel (GetUnitAuraInstanceIDs, HARMFUL|RAID)",
            "C_UnitAuras.GetUnitAuraInstanceIDs", { U, "HARMFUL|RAID" }, { unit = u })
        for _, f in ipairs(fields) do
            Row(AREA, "dispel." .. u .. ".field." .. f[1], word .. ": first debuff, " .. f[2] .. " (." .. f[1] .. ")",
                "C_UnitAuras.GetAuraDataByIndex", { U, 1, "HARMFUL" }, { unit = u, field = f[1] })
        end
        Row(AREA, "dispel." .. u .. ".check", word .. ": first debuff is left out by the dispel filter (IsAuraFilteredOutByInstanceID)",
            "C_UnitAuras.IsAuraFilteredOutByInstanceID", AuraArgs("HARMFUL", "HARMFUL|RAID_PLAYER_DISPELLABLE"), { unit = u, say = true })
        Row(AREA, "dispel." .. u .. ".assist", word .. ": you can help this unit (UnitCanAssist)", "UnitCanAssist", { "player", U },
            { unit = u, say = true })
    end
end

do
    local AREA = "Cooldowns"
    local spell = function(unit, ctx) return { FirstSpell(unit, ctx), n = 1 } end
    local slot = function(_, ctx) return { ctx.slot, n = 1 } end
    Row(AREA, "cd.spell", "a spell: its cooldown (C_Spell.GetSpellCooldown)", "C_Spell.GetSpellCooldown", spell)
    Row(AREA, "cd.spell.start", "a spell: when the cooldown began (.startTime)", "C_Spell.GetSpellCooldown", spell, { field = "startTime" })
    Row(AREA, "cd.spell.duration", "a spell: how long the cooldown is (.duration)", "C_Spell.GetSpellCooldown", spell, { field = "duration" })
    Row(AREA, "cd.spell.enabled", "a spell: cooldown running (.isEnabled)", "C_Spell.GetSpellCooldown", spell, { field = "isEnabled" })
    Row(AREA, "cd.spell.timer", "a spell: its cooldown as the game's own timer (GetSpellCooldownDuration)", "C_Spell.GetSpellCooldownDuration", spell)
    Row(AREA, "cd.spell.charges", "a spell: its charges (GetSpellCharges)", "C_Spell.GetSpellCharges", spell)
    Row(AREA, "cd.spell.usable", "a spell: usable now (IsSpellUsable)", "C_Spell.IsSpellUsable", spell)
    Row(AREA, "cd.spell.info", "a spell: its details (GetSpellInfo)", "C_Spell.GetSpellInfo", spell)
    Row(AREA, "cd.slot.has", "a bar button: holds something (HasAction)", "C_ActionBar.HasAction", slot)
    Row(AREA, "cd.slot", "a bar button: its cooldown (GetActionCooldown)", "C_ActionBar.GetActionCooldown", slot)
    Row(AREA, "cd.slot.start", "a bar button: when the cooldown began (.startTime)", "C_ActionBar.GetActionCooldown", slot, { field = "startTime" })
    Row(AREA, "cd.slot.duration", "a bar button: how long the cooldown is (.duration)", "C_ActionBar.GetActionCooldown", slot, { field = "duration" })
    Row(AREA, "cd.slot.timer", "a bar button: its cooldown as the game's own timer (GetActionCooldownDuration)",
        "C_ActionBar.GetActionCooldownDuration", slot)
    Row(AREA, "cd.slot.count", "a bar button: its number (GetActionDisplayCount)", "C_ActionBar.GetActionDisplayCount", slot)
    Row(AREA, "cd.slot.usable", "a bar button: usable now (IsUsableAction)", "C_ActionBar.IsUsableAction", slot)
    Row(AREA, "cd.slot.picture", "a bar button: its picture (GetActionTexture)", "C_ActionBar.GetActionTexture", slot)
    local item = function()
        local bag, slotInBag = FirstItem()
        if not bag then return nil, "no item in the bags" end
        return { bag, slotInBag, n = 2 }
    end
    Row(AREA, "cd.item.start", "a bag item: when its cooldown began (GetContainerItemCooldown)", "C_Container.GetContainerItemCooldown", item)
    Row(AREA, "cd.item.duration", "a bag item: how long its cooldown is (GetContainerItemCooldown)",
        "C_Container.GetContainerItemCooldown", item, { pick = 2 })
    Row(AREA, "cd.item.byid", "a bag item: its cooldown by item number (C_Item.GetItemCooldown)", "C_Item.GetItemCooldown", function()
        local bag, _, info = FirstItem()
        if not bag then return nil, "no item in the bags" end
        if IsSecret(info) or type(info) ~= "table" then return nil, "the item is hidden" end
        return { info.itemID, n = 1 }
    end)
    Row(AREA, "cd.worn.start", "a worn trinket: when its cooldown began (GetInventoryItemCooldown)", "GetInventoryItemCooldown", { "player", 13 })
    Row(AREA, "cd.worn.duration", "a worn trinket: how long its cooldown is (GetInventoryItemCooldown)", "GetInventoryItemCooldown",
        { "player", 13 }, { pick = 2 })
    Row(AREA, "cd.pet.start", "pet: first pet button, when its cooldown began (GetPetActionCooldown)", "GetPetActionCooldown", { 1 }, { unit = "pet" })
    Row(AREA, "cd.pet.duration", "pet: first pet button, how long its cooldown is (GetPetActionCooldown)", "GetPetActionCooldown", { 1 },
        { unit = "pet", pick = 2 })
end

do
    local AREA = "Casting"
    for _, unit in ipairs({ UNITS[1], UNITS[2] }) do
        local u, word = unit[1], unit[2]
        local function Cast(key, label, call, pick) Row(AREA, "cast." .. u .. "." .. key, word .. ": " .. label .. " (" .. call .. ")", call, { U }, { unit = u, pick = pick }) end
        Cast("name", "the spell being cast", "UnitCastingInfo", 1)
        Cast("picture", "the cast's picture", "UnitCastingInfo", 3)
        Cast("start", "when the cast began", "UnitCastingInfo", 4)
        Cast("finish", "when the cast ends", "UnitCastingInfo", 5)
        Cast("locked", "the cast cannot be interrupted", "UnitCastingInfo", 8)
        Cast("timer", "the cast as the game's own timer", "UnitCastingDuration", 1)
        Cast("channel", "the spell being channelled", "UnitChannelInfo", 1)
        Cast("channelend", "when the channel ends", "UnitChannelInfo", 5)
        Cast("channeltimer", "the channel as the game's own timer", "UnitChannelDuration", 1)
    end
end

do
    local AREA = "Threat and range"
    local T = function(pick) return { unit = "target", pick = pick } end
    Row(AREA, "threat.you", "you: threat on anything (UnitThreatSituation)", "UnitThreatSituation", { "player" })
    Row(AREA, "threat.target", "target: your threat on it (UnitThreatSituation)", "UnitThreatSituation", { "player", U }, T())
    Row(AREA, "threat.tanking", "target: it is on you (UnitDetailedThreatSituation)", "UnitDetailedThreatSituation", { "player", U }, T(1))
    Row(AREA, "threat.percent", "target: your threat as a share (UnitDetailedThreatSituation)", "UnitDetailedThreatSituation", { "player", U }, T(3))
    Row(AREA, "threat.fighting", "you: in a fight (UnitAffectingCombat)", "UnitAffectingCombat", { "player" })
    Row(AREA, "range.party", "party member: in range (UnitInRange)", "UnitInRange", { U }, { unit = "party1" })
    Row(AREA, "range.party.checked", "party member: range was checked (UnitInRange)", "UnitInRange", { U }, { unit = "party1", pick = 2 })
    Row(AREA, "range.spell", "target: in range of a spell (C_Spell.IsSpellInRange)", "C_Spell.IsSpellInRange",
        function(unit, ctx) return { FirstSpell(unit, ctx), unit, n = 2 } end, T())
    Row(AREA, "range.slot", "target: in range of a bar button (IsActionInRange)", "C_ActionBar.IsActionInRange",
        function(unit, ctx) return { ctx.slot, unit, n = 2 } end, T())
end

do
    local AREA = "Totems, combo points, pet"
    Row(AREA, "totem.have", "totem 1: standing (GetTotemInfo)", "GetTotemInfo", { 1 })
    Row(AREA, "totem.start", "totem 1: when it was set (GetTotemInfo)", "GetTotemInfo", { 1 }, { pick = 3 })
    Row(AREA, "totem.duration", "totem 1: how long it lasts (GetTotemInfo)", "GetTotemInfo", { 1 }, { pick = 4 })
    Row(AREA, "totem.picture", "totem 1: its picture (GetTotemInfo)", "GetTotemInfo", { 1 }, { pick = 5 })
    Row(AREA, "totem.timer", "totem 1: its time as the game's own timer (GetTotemDuration)", "GetTotemDuration", { 1 })
    Row(AREA, "totem.left", "totem 1: time left (GetTotemTimeLeft)", "GetTotemTimeLeft", { 1 })
    Row(AREA, "combo.points", "target: your combo points on it (GetComboPoints)", "GetComboPoints", { "player", U }, { unit = "target" })
    Row(AREA, "combo.power", "you: combo points as a power (UnitPower)", "UnitPower", function()
        return { "player", Num(Find("Enum.PowerType.ComboPoints")) or 4, n = 2 }
    end)
    Row(AREA, "pet.happy", "pet: happiness (C_PetInfo.GetPetHappiness)", "C_PetInfo.GetPetHappiness", nil, { unit = "pet" })
    Row(AREA, "pet.damage", "pet: damage share from happiness (C_PetInfo.GetPetHappiness)", "C_PetInfo.GetPetHappiness", nil, { unit = "pet", pick = 2 })
end

do
    local AREA = "Nameplates"
    local N = function(more) more = more or {} more.unit = "nameplate" return more end
    Row(AREA, "plate.list", "the nameplates in view (C_NamePlate.GetNamePlates)", "C_NamePlate.GetNamePlates")
    Row(AREA, "plate.target", "target: its nameplate (C_NamePlate.GetNamePlateForUnit)", "C_NamePlate.GetNamePlateForUnit", { U }, { unit = "target" })
    Row(AREA, "plate.protected", "first nameplate: is a protected frame (IsProtected)", nil, nil, N({ say = true, fn = function(_, ctx)
        return ctx.plate:IsProtected()
    end }))
    Row(AREA, "plate.health", "first nameplate: health (UnitHealth)", "UnitHealth", { U }, N())
    Row(AREA, "plate.healthmax", "first nameplate: full health (UnitHealthMax)", "UnitHealthMax", { U }, N())
    Row(AREA, "plate.name", "first nameplate: name (UnitName)", "UnitName", { U }, N())
    Row(AREA, "plate.level", "first nameplate: level (UnitLevel)", "UnitLevel", { U }, N())
    Row(AREA, "plate.kind", "first nameplate: elite or rare (UnitClassification)", "UnitClassification", { U }, N())
    Row(AREA, "plate.attack", "first nameplate: can be attacked (UnitCanAttack)", "UnitCanAttack", { "player", U }, N())
    Row(AREA, "plate.quest", "first nameplate: wanted for a quest (UnitIsRelatedToActiveQuest)", "C_QuestLog.UnitIsRelatedToActiveQuest", { U }, N())
    Row(AREA, "plate.threat", "first nameplate: your threat on it (UnitThreatSituation)", "UnitThreatSituation", { "player", U }, N())
    Row(AREA, "plate.istarget", "first nameplate: is your target (UnitIsUnit)", "UnitIsUnit", { U, "target" }, N())
    Row(AREA, "plate.cast", "first nameplate: the spell being cast (UnitCastingInfo)", "UnitCastingInfo", { U }, N())
    Row(AREA, "plate.debuff", "first nameplate: first debuff by its place (GetAuraDataByIndex)", "C_UnitAuras.GetAuraDataByIndex", { U, 1, "HARMFUL" }, N())
end

do
    local AREA = "Quests"
    local quest = function()
        local id = FirstQuest()
        if not id then return nil, "no quest in the log" end
        return { id, n = 1 }
    end
    local entry = function()
        local _, index = FirstQuest()
        if not index then return nil, "no quest in the log" end
        return { index, n = 1 }
    end
    Row(AREA, "quest.count", "the quest log: how many lines (GetNumQuestLogEntries)", "C_QuestLog.GetNumQuestLogEntries")
    Row(AREA, "quest.info", "first quest: its line (C_QuestLog.GetInfo)", "C_QuestLog.GetInfo", entry)
    Row(AREA, "quest.title", "first quest: title (.title)", "C_QuestLog.GetInfo", entry, { field = "title" })
    Row(AREA, "quest.id", "first quest: number (.questID)", "C_QuestLog.GetInfo", entry, { field = "questID" })
    Row(AREA, "quest.goals", "first quest: its goals (GetQuestObjectives)", "C_QuestLog.GetQuestObjectives", quest)
    Row(AREA, "quest.done", "first quest: finished (IsComplete)", "C_QuestLog.IsComplete", quest)
    Row(AREA, "quest.turnin", "first quest: ready to hand in (ReadyForTurnIn)", "C_QuestLog.ReadyForTurnIn", quest)
    Row(AREA, "quest.on", "first quest: you are on it (IsOnQuest)", "C_QuestLog.IsOnQuest", quest)
    Row(AREA, "quest.target", "target: wanted for a quest (UnitIsRelatedToActiveQuest)", "C_QuestLog.UnitIsRelatedToActiveQuest", { U }, { unit = "target" })
end

do
    local AREA = "Bags and money"
    local item = function()
        local bag, slot = FirstItem()
        if not bag then return nil, "no item in the bags" end
        return { bag, slot, n = 2 }
    end
    Row(AREA, "bag.money", "money (GetMoney)", "GetMoney")
    Row(AREA, "bag.slots", "backpack: how many slots (GetContainerNumSlots)", "C_Container.GetContainerNumSlots", { 0 })
    Row(AREA, "bag.free", "backpack: free slots (GetContainerNumFreeSlots)", "C_Container.GetContainerNumFreeSlots", { 0 })
    Row(AREA, "bag.freeall", "all bags: free slots (CalculateTotalNumberOfFreeBagSlots)", "C_Container.CalculateTotalNumberOfFreeBagSlots")
    Row(AREA, "bag.item", "a bag item: its details (GetContainerItemInfo)", "C_Container.GetContainerItemInfo", item)
    Row(AREA, "bag.item.id", "a bag item: item number (.itemID)", "C_Container.GetContainerItemInfo", item, { field = "itemID" })
    Row(AREA, "bag.item.count", "a bag item: how many (.stackCount)", "C_Container.GetContainerItemInfo", item, { field = "stackCount" })
    Row(AREA, "bag.item.link", "a bag item: its link (.hyperlink)", "C_Container.GetContainerItemInfo", item, { field = "hyperlink" })
end

do
    local AREA = "Map and place"
    Row(AREA, "map.id", "the map you are on (C_Map.GetBestMapForUnit)", "C_Map.GetBestMapForUnit", { "player" })
    Row(AREA, "map.spot", "your spot on that map (C_Map.GetPlayerMapPosition)", "C_Map.GetPlayerMapPosition", function()
        local ok, map = Call("C_Map.GetBestMapForUnit", "player")
        if not ok or IsSecret(map) or map == nil then return nil, "no map to ask about" end
        return { map, "player", n = 2 }
    end)
    Row(AREA, "map.world", "your spot in the world (UnitPosition)", "UnitPosition", { "player" })
    Row(AREA, "map.facing", "the way you face (GetPlayerFacing)", "GetPlayerFacing")
    Row(AREA, "map.zone", "the zone's name (GetZoneText)", "GetZoneText")
    Row(AREA, "map.subzone", "the place's name (GetMinimapZoneText)", "GetMinimapZoneText")
    Row(AREA, "map.indoors", "indoors (IsIndoors)", "IsIndoors")
    Row(AREA, "map.mounted", "mounted (IsMounted)", "IsMounted")
    Row(AREA, "map.resting", "resting (IsResting)", "IsResting")
end

do
    local AREA = "Chat windows"
    local function Chat(key, label, pick) Row(AREA, "chat." .. key, "chat window 1: " .. label .. " (GetChatWindowInfo)", "GetChatWindowInfo", { 1 }, { pick = pick }) end
    Chat("name", "name", 1)
    Chat("size", "text size", 2)
    Chat("alpha", "background see-through", 6)
    Chat("shown", "shown", 7)
    Chat("locked", "locked", 8)
    Chat("docked", "docked", 9)
    Row(AREA, "chat.lines", "chat window 1: how many lines it holds (GetNumMessages)", nil, nil, { fn = function()
        local frame = Find("ChatFrame1")
        if not Has(frame, "GetNumMessages") then return SKIP, "missing" end
        return frame:GetNumMessages()
    end })
    Row(AREA, "chat.visible", "chat window 1: on screen (IsShown)", nil, nil, { fn = function()
        local frame = Find("ChatFrame1")
        if not Has(frame, "IsShown") then return SKIP, "missing" end
        return frame:IsShown()
    end })
    Row(AREA, "chat.box", "the chat box that is open (ChatFrameUtil.GetActiveWindow)", "ChatFrameUtil.GetActiveWindow")
    Row(AREA, "chat.lockdown", "chat is locked down by the game (InChatMessagingLockdown)", "C_ChatInfo.InChatMessagingLockdown", nil, { say = true })
end

do
    local AREA = "The game's own word on what it hides"
    local function Rule(key, label, name, args, unit)
        Row(AREA, "rule." .. key, label .. " (C_Secrets." .. name .. ")", "C_Secrets." .. name, args, { say = true, unit = unit })
    end
    Rule("any", "this client hides values at all", "HasSecretRestrictions")
    Rule("auras", "buffs and debuffs are hidden now", "ShouldAurasBeSecret")
    Rule("cooldowns", "cooldowns are hidden now", "ShouldCooldownsBeSecret")
    Rule("totem", "totem 1 is hidden now", "ShouldTotemSlotBeSecret", { 1 })
    for _, unit in ipairs({ UNITS[1], UNITS[2] }) do
        local u, word = unit[1], unit[2]
        Rule(u .. ".healthmax", word .. ": full health is hidden now", "ShouldUnitHealthMaxBeSecret", { U }, u)
        Rule(u .. ".power", word .. ": power is hidden now", "ShouldUnitPowerBeSecret", { U }, u)
        Rule(u .. ".identity", word .. ": name and class are hidden now", "ShouldUnitIdentityBeSecret", { U }, u)
        Rule(u .. ".cast", word .. ": casts are hidden now", "ShouldUnitSpellCastBeSecret", { U }, u)
        Rule(u .. ".threat", word .. ": threat is hidden now", "ShouldUnitThreatStateBeSecret", { U }, u)
    end
    Row(AREA, "rule.lockdown", "the game says you are in a fight (InCombatLockdown)", "InCombatLockdown", nil, { say = true })
end

---------------------------------------------------------------------------
-- The runner
---------------------------------------------------------------------------

local NONE = { n = 0 }

local function Raised(err)
    return "raised: " .. P.Plain(err, 90)
end

-- One row's answer as the text that is saved.
local function Cell(e, ctx)
    local unit = e.unit
    if unit == "nameplate" then
        unit = ctx.plateUnit
        if not unit then return "no nameplate in view" end
    elseif unit and unit ~= "player" and not ctx.exists[unit] then
        return NO_UNIT[unit] or "nothing to ask about"
    end
    local res
    if e.fn then
        res = Pack(pcall(e.fn, unit, ctx))
    else
        local fn = Find(e.call)
        if type(fn) ~= "function" then return "missing" end
        local args = e.args or NONE
        local sent = args
        if type(args) == "function" then
            local ok, list, why = pcall(args, unit, ctx)
            if not ok then return Raised(list) end
            if list == nil then return why or "nothing to ask about" end
            sent = list
        else
            -- A fixed list: "@unit" stands for the row's unit (our own text, never a game value).
            sent = { n = #args }
            for i = 1, #args do sent[i] = (args[i] == U) and unit or args[i] end
        end
        res = Pack(pcall(fn, unpack(sent, 1, sent.n or #sent)))
    end
    if not res[1] then return Raised(res[2]) end
    if not IsSecret(res[2]) and res[2] == SKIP then return tostring(res[3]) end
    local v = res[(e.pick or 1) + 1]
    local class = P.Class(v)
    if e.field and class == "readable" and type(v) == "table" then
        v = v[e.field]
        class = P.Class(v)
    end
    if class == "nil" then return "nothing" end
    local text = WORD[class] .. " " .. type(v)
    if e.say and class == "readable" and type(v) == "boolean" then text = text .. (v and " (yes)" or " (no)") end
    return text
end

-- Asks every row once and saves the answers under "out" or "fight". Returns the counts.
local function RunSurvey()
    local db = P.db
    if type(db.survey) ~= "table" then db.survey = {} end
    local list = {}
    for i, e in ipairs(survey) do list[i] = { id = e.id, area = e.area, label = e.label } end
    db.survey.list = list
    local ctx = { exists = {}, slot = FirstSlot(), plate = FirstPlate() }
    for unit in pairs(NO_UNIT) do ctx.exists[unit] = PlainTrue(Call("UnitExists", unit)) end
    ctx.plateUnit = ctx.plate and PlateUnit(ctx.plate) or nil
    local cells, counts = {}, { plain = 0, hidden = 0, nothing = 0, raised = 0, other = 0 }
    for _, e in ipairs(survey) do
        -- Watched like a trial: a refusal by the game is pinned on this row, not counted as an after-effect.
        local cell, _, sig = P.Watched("survey.read", function() return Cell(e, ctx) end)
        if sig and sig.kind ~= "error" then
            cell = sig.kind .. (sig.func and (" " .. sig.func) or "")
        elseif type(cell) ~= "string" then
            cell = Raised(sig and sig.message or "the row failed")
        end
        cells[e.id] = cell
        local kind = cell:match("^(%a+)")
        if counts[kind] ~= nil then counts[kind] = counts[kind] + 1 else counts.other = counts.other + 1 end
    end
    db.survey[InFight() and "fight" or "out"] = { at = P.Stamp("%Y-%m-%d %H:%M:%S"), cells = cells }
    return counts, #survey, ctx
end
P.RunSurvey = RunSurvey

Add({
    id = "survey.read", area = SURVEY_AREA, label = "Survey: what the game lets an addon read (run it in a fight too)",
    kind = "info", noRow = true, fight = true,
    run = function()
        local counts, n, ctx = RunSurvey()
        local who = {}
        for _, unit in ipairs({ "target", "pet", "party1" }) do
            if not ctx.exists[unit] then who[#who + 1] = NO_UNIT[unit] end
        end
        if not ctx.plateUnit then who[#who + 1] = "no nameplate in view" end
        return counts.plain .. " plain · " .. counts.hidden .. " hidden · " .. counts.raised .. " raised",
            n .. " calls asked: " .. counts.plain .. " plain, " .. counts.hidden .. " hidden, " .. counts.nothing .. " nothing, "
                .. counts.raised .. " raised, " .. counts.other .. " not asked or missing"
                .. (#who > 0 and ("; " .. tconcat(who, ", ")) or "")
    end,
})

---------------------------------------------------------------------------
-- Our own frames for the trials below, all made now (at load, out of a fight)
---------------------------------------------------------------------------

local holder = CreateFrame("Frame", nil, UIParent)      -- hidden home for the frames below
holder:Hide()

local plateChild = CreateFrame("Frame", nil, holder)    -- the frame put on a nameplate: 1 by 1, nothing drawn
plateChild:SetSize(1, 1)
plateChild:Hide()

local anchorA = CreateFrame("Frame", nil, UIParent)     -- two spots of ours for a button to hang on
anchorA:SetSize(1, 1)
anchorA:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
local anchorB = CreateFrame("Frame", nil, UIParent)
anchorB:SetSize(1, 1)
anchorB:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 2, 0)

-- Two buttons from one template: the first hidden, the second shown. 1 by 1, nothing drawn,
-- no mouse, no click registered and no action set, so nothing can ever press them.
-- A button nothing can press: 1 by 1, no mouse, no click registered.
-- 0.31.0 (review): the mouse setting is read back (ScriptRegion:IsMouseEnabled,
-- SimpleScriptRegionAPIDocumentation.lua:467). A button whose answer is not a plain "off" (the read
-- is missing, raises, is hidden or says on) is listed in mouseOpen: it is hidden here and never
-- shown again (MakePair, PairSteps, ResetPairs), and its trials say so (MouseNote).
local mouseOpen, mouseOpenCount = {}, 0
local function Untouchable(f)
    f:SetSize(1, 1)
    pcall(f.EnableMouse, f, false)
    pcall(f.RegisterForClicks, f)
    local ok, on = pcall(f.IsMouseEnabled, f)
    if not (ok and not IsSecret(on) and on == false) then
        mouseOpen[f] = true
        mouseOpenCount = mouseOpenCount + 1
        pcall(f.Hide, f)
    end
end

-- "; the mouse does not read as off on 2 of our buttons: kept hidden", or "".
local function MouseNote()
    if mouseOpenCount == 0 then return "" end
    return "; the mouse does not read as off on " .. mouseOpenCount .. " of our buttons: kept hidden"
end

local function MakePair(template, setup)
    local pair = {}
    local ok = pcall(function()
        pair.a = CreateFrame("Button", nil, UIParent, template)
        pair.b = CreateFrame("Button", nil, UIParent, template)
    end)
    if not ok or not pair.a or not pair.b then return nil end
    for _, f in ipairs({ pair.a, pair.b }) do
        Untouchable(f)
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
        if setup then pcall(setup, f) end
    end
    pair.a:Hide()
    return pair
end
local securePair = MakePair("SecureActionButtonTemplate")   -- nil on a client without the template
local plainPair = MakePair(nil)

-- What makes a click on a button target a unit (SecureTemplates.lua:835-837). Never clicked.
local function AsUnitButton(f)
    f:SetAttribute("*type1", "target")
    f:SetAttribute("unit", "player")
end
local unitPair = MakePair("SecureUnitButtonTemplate", AsUnitButton)
-- A plain frame of ours with a unit button as its child, anchored to it: is the frame still ours to move in a fight?
local carrier = CreateFrame("Frame", nil, UIParent)
carrier:SetSize(1, 1)
carrier:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 4, 0)
local rider
pcall(function()
    rider = CreateFrame("Button", nil, carrier, "SecureUnitButtonTemplate")
    Untouchable(rider)
    rider:SetPoint("TOPLEFT", carrier, "TOPLEFT", 0, 0)
    pcall(AsUnitButton, rider)
end)

-- A cast button for the quick-slot trial: hidden, and it holds no action until that trial sets one.
local slotButton
pcall(function()
    slotButton = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    Untouchable(slotButton)
    slotButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    slotButton:Hide()
end)

local fillBar
pcall(function()
    fillBar = CreateFrame("StatusBar", nil, holder)
    fillBar:SetSize(8, 8)
end)

local lineText = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
lineText:SetText("Pocket Probe")

---------------------------------------------------------------------------
-- A frame of ours on a nameplate
---------------------------------------------------------------------------

-- Hangs our 1 by 1 frame on a plate, step by step; each step's verdict goes into notes.
-- Returns the first step that was not allowed, or nil.
local function AttachToPlate(id, plate, notes)
    local bad
    local function step(what, fn)
        local verdict, why = Try(id, fn)
        notes[#notes + 1] = what .. " " .. verdict .. ((verdict ~= "allowed" and why) and (" (" .. P.Plain(why, 80) .. ")") or "")
        if verdict ~= "allowed" and not bad then bad = what end
        return verdict == "allowed"
    end
    local okP, protected = false, nil
    if Has(plate, "IsProtected") then okP, protected = pcall(plate.IsProtected, plate) end
    notes[#notes + 1] = "the plate is " .. ((okP and not IsSecret(protected)) and (protected and "protected" or "not protected") or "unreadable")
    step("child of the plate", function() plateChild:SetParent(plate) end)
    step("anchored to the plate", function()
        plateChild:ClearAllPoints()
        plateChild:SetPoint("CENTER", plate, "CENTER", 0, 0)
    end)
    local frame = plate.UnitFrame
    local bars = type(frame) == "table" and not IsSecret(frame) and frame.HealthBarsContainer or nil
    local named = "the health bars container"
    if type(bars) ~= "table" or IsSecret(bars) then
        bars = type(frame) == "table" and not IsSecret(frame) and frame.healthBar or nil
        named = "the health bar (no container on this plate)"
    end
    if type(bars) == "table" and not IsSecret(bars) then
        step("anchored to " .. named, function()
            plateChild:ClearAllPoints()
            plateChild:SetPoint("BOTTOM", bars, "TOP", 0, 2)
        end)
    else
        notes[#notes + 1] = "no health bar found on the plate"
    end
    step("shown", function() plateChild:Show() end)
    local unit = PlateUnit(plate)
    local okQ, related = false, nil
    if unit then okQ, related = Call("C_QuestLog.UnitIsRelatedToActiveQuest", unit) end
    if not okQ then
        notes[#notes + 1] = "no quest answer to show it from"
    elseif not Has(plateChild, "SetAlphaFromBoolean") then
        notes[#notes + 1] = "SetAlphaFromBoolean missing"
    else
        notes[#notes + 1] = "the quest answer is " .. WORD[P.Class(related)]
        step("shown from the quest answer", function() plateChild:SetAlphaFromBoolean(related, 1, 0) end)
    end
    return bad
end

-- Hidden and taken off the plate again, whatever happened.
local function DetachFromPlate(state)
    if not state.touched then return end
    state.touched = nil
    plateChild:Hide()
    plateChild:ClearAllPoints()
    plateChild:SetParent(holder)
    plateChild:SetAlpha(1)
end

Add({
    id = "plate.child", area = OPEN_AREA,
    label = "Nameplate: hang a frame of ours on the first one in view, anchor it to the health bar, show it from the quest answer",
    kind = "info", noRow = true, fight = true,
    needs = { "C_NamePlate.GetNamePlates" },
    run = function(state)
        local plate = FirstPlate()
        if not plate then return "none in view", "no nameplate in view: stand near a creature with nameplates on" end
        local notes = {}
        state.touched = true
        local bad = AttachToPlate("plate.child", plate, notes)
        return bad and ("refused: " .. bad) or "allowed", tconcat(notes, "; ")
    end,
    undo = DetachFromPlate,
})

---------------------------------------------------------------------------
-- Friendly nameplates: does the game hand them to addons at all, and may a frame of
-- ours hang on one? The answer may differ inside a dungeon, so the place is noted.
---------------------------------------------------------------------------

local PLACES = { none = "the open world", party = "a dungeon", raid = "a raid", pvp = "a battleground", arena = "an arena",
    scenario = "a scenario" }

Add({
    id = "plate.friendly", area = OPEN_AREA,
    label = "Friendly nameplates: are they handed to addons, and may a frame of ours hang on one (run it in a fight too)",
    kind = "info", noRow = true, fight = true,
    needs = { "C_NamePlate.GetNamePlates" },
    run = function(state)
        local notes = {}
        local okI, inside, kind = Call("IsInInstance")
        local place = "a place that cannot be read"
        if okI and not IsSecret(inside) and not IsSecret(kind) then
            place = inside and (PLACES[Str(kind) or ""] or "an instance of another kind") or PLACES.none
        end
        notes[#notes + 1] = "in " .. place
        local ok, plates = Call("C_NamePlate.GetNamePlates")
        if not ok or IsSecret(plates) or type(plates) ~= "table" then return "no list", notes[1] .. "; the list of nameplates cannot be read" end
        local counts = { players = 0, friends = 0, others = 0, unreadable = 0 }
        local pick, pickPlayer
        for i = 1, #plates do
            local plate = plates[i]
            local unit = type(plate) == "table" and not IsSecret(plate) and PlateUnit(plate) or nil
            if not unit then
                counts.unreadable = counts.unreadable + 1
            else
                local okF, friend = Call("UnitIsFriend", "player", unit)
                local okP, player = Call("UnitIsPlayer", unit)
                if not okF or not okP or IsSecret(friend) or IsSecret(player) then
                    counts.unreadable = counts.unreadable + 1
                elseif friend and player then
                    counts.players = counts.players + 1
                    pickPlayer = pickPlayer or plate
                elseif friend then
                    counts.friends = counts.friends + 1
                    pick = pick or plate
                else
                    counts.others = counts.others + 1
                end
            end
        end
        notes[#notes + 1] = #plates .. " nameplates handed over: friendly players " .. counts.players .. ", other friends " .. counts.friends
            .. ", not friendly " .. counts.others .. ", unreadable " .. counts.unreadable
        local plate = pickPlayer or pick
        if not plate then return "none in view", tconcat(notes, "; ") .. "; stand near a friendly player with friendly nameplates on" end
        notes[#notes + 1] = "tried on " .. (pickPlayer and "a friendly player's plate" or "a friendly creature's plate")
        state.touched = true
        local bad = AttachToPlate("plate.friendly", plate, notes)
        return bad and ("refused: " .. bad) or (pickPlayer and "allowed" or "allowed (a creature, no player)"), tconcat(notes, "; ")
    end,
    undo = DetachFromPlate,
})

---------------------------------------------------------------------------
-- The nameplate see-through settings: which are on this client. Read only.
---------------------------------------------------------------------------

local PLATE_SETTINGS = { "nameplateShowEnemies", "nameplateMinAlpha", "nameplateMaxAlpha", "nameplateSelectedAlpha",
    "nameplateNotSelectedAlpha", "nameplateOccludedAlphaMult" }

Add({
    id = "plate.settings", area = OPEN_AREA, label = "Nameplate see-through settings: which are on this client (writes nothing)",
    kind = "value", noRow = true,
    needs = { "C_CVar.GetCVarInfo" },
    read = function(c)
        local found = 0
        for _, name in ipairs(PLATE_SETTINGS) do
            local ok, value = Call("C_CVar.GetCVarInfo", name)
            if not ok then
                c:note(name .. " raised")
            elseif not IsSecret(value) and value == nil then
                c:note(name .. " not on this client")
            else
                found = found + 1
                c:add(name, value)
                -- Only a plain number is written into the note.
                local s = Str(value)
                c:note(name .. " " .. ((s and s:match("^%-?[%d%.]+$")) and s or "there"))
            end
        end
        c:note(found .. " of " .. #PLATE_SETTINGS .. " found")
        if found == 0 then c:add("settings", nil) end
    end,
})

---------------------------------------------------------------------------
-- A cast button of ours (made at load): shown, hidden, moved, hung elsewhere and marked.
-- It is never clicked and holds no action. The same steps on a plain button of ours show
-- what an ordinary frame is allowed. Each step is read back: "ignored" means nothing
-- refused it and nothing changed (a silent refusal).
---------------------------------------------------------------------------

local STEPS = { "show", "hide", "move", "anchor", "attribute" }
local buttonRuns = 0

local function ShownNow(f)
    local ok, shown = pcall(f.IsShown, f)
    if not ok or IsSecret(shown) then return nil end
    return shown and true or false
end

-- attr (optional): { name, value(tick) } for the last step, else a mark of our own.
local function PairSteps(id, pair, tick, attr)
    local a, b = pair.a, pair.b
    local name, value = "pocketprobe-mark", tick
    if attr then name, value = attr[1], attr[2](tick) end
    local out = {}
    -- 0.31.0 (review): a button whose mouse does not read as off is never the one shown.
    local hid = (not mouseOpen[a] and ShownNow(a) == false and a) or (not mouseOpen[b] and ShownNow(b) == false and b) or nil
    local vis = (ShownNow(b) == true and b) or (ShownNow(a) == true and a) or nil
    out.show = hid and Verdict(id, function() hid:Show() end, function() return ShownNow(hid) end) or "not tried"
    out.hide = vis and Verdict(id, function() vis:Hide() end, function()
        local shown = ShownNow(vis)
        if shown == nil then return nil end
        return not shown
    end) or "not tried"
    local x = tick % 5 + 1
    out.move = Verdict(id, function() a:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, 0) end, function()
        local _, _, _, px = a:GetPoint(1)
        px = Num(px)
        if not px then return nil end
        return abs(px - x) < 0.01
    end)
    local anchor = (tick % 2 == 0) and anchorA or anchorB
    out.anchor = Verdict(id, function() b:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0) end, function()
        local _, rel = b:GetPoint(1)
        if IsSecret(rel) then return nil end
        return rel == anchor
    end)
    if Has(a, "SetAttribute") and Has(a, "GetAttribute") then
        out.attribute = Verdict(id, function() a:SetAttribute(name, value) end, function()
            local v = a:GetAttribute(name)
            if IsSecret(v) then return nil end
            return v == value
        end)
    else
        out.attribute = "missing"
    end
    return out
end

-- "all blocked", or each step with its verdict.
local function StepsText(out)
    local same, parts = true, {}
    for i, name in ipairs(STEPS) do
        parts[i] = name .. " " .. out[name]
        if out[name] ~= out[STEPS[1]] then same = false end
    end
    if same then return "all " .. out[STEPS[1]] end
    return tconcat(parts, " · ")
end

-- 0.31.0 (review): ResetPairs and ClearSlot do nothing in a fight, so a trial undone in a fight
-- could leave a button shown or a setting on the cast button. Both then run once at the fight's
-- end (PLAYER_REGEN_ENABLED, through P.Guard), and the listening stops again. Nothing listens
-- unless one of the two was held back.
local tidy = CreateFrame("Frame", nil, UIParent)
local tidyWaiting = false
local function TidyLater()
    if tidyWaiting then return end
    if pcall(tidy.RegisterEvent, tidy, "PLAYER_REGEN_ENABLED") then tidyWaiting = true end
end
function P.SurveyTidyWaiting() return tidyWaiting end     -- for the offline tests

-- Out of a fight the two pairs go back to how they were made.
local function ResetPairs()
    if InFight() then return TidyLater() end
    for _, pair in ipairs({ securePair, plainPair, unitPair }) do
        if pair then
            pcall(pair.a.Hide, pair.a)
            -- 0.31.0 (review): a button whose mouse does not read as off stays hidden.
            if mouseOpen[pair.b] then pcall(pair.b.Hide, pair.b) else pcall(pair.b.Show, pair.b) end
        end
    end
end

Add({
    id = "secure.button", area = OPEN_AREA,
    label = "Cast button of ours: show, hide, move, re-anchor and mark it, each read back (never clicked; run it in a fight too)",
    kind = "info", noRow = true, fight = true,
    run = function()
        if not plainPair then return "missing", "CreateFrame" end
        ResetPairs()
        buttonRuns = buttonRuns + 1
        local plain = StepsText(PairSteps("secure.button", plainPair, buttonRuns))
        if not securePair then
            return "no cast button", "SecureActionButtonTemplate is not on this client; a plain button of ours: " .. plain
        end
        local okP, protected = pcall(securePair.a.IsProtected, securePair.a)
        local secure = StepsText(PairSteps("secure.button", securePair, buttonRuns))
        return secure, "cast button (" .. ((okP and not IsSecret(protected) and protected) and "protected" or "not protected")
            .. "): " .. secure .. "; a plain button of ours: " .. plain .. MouseNote()
    end,
    undo = ResetPairs,
})

---------------------------------------------------------------------------
-- A button of ours that would target a unit when tapped (for "tap a teammate's bar to
-- target them"). Made at load with "*type1" = "target" and "unit" = "player"; never clicked.
-- Shown, hidden, moved, hung elsewhere, and its unit changed (to "party1" and back), each
-- read back. Then: a plain frame of ours that carries such a button is moved.
---------------------------------------------------------------------------

local UNIT_ATTRIBUTE = { "unit", function(tick) return (tick % 2 == 0) and "player" or "party1" end }

local function Left(f)
    local ok, x = pcall(f.GetLeft, f)
    return ok and Num(x) or nil
end

Add({
    id = "unit.button", area = OPEN_AREA,
    label = "Unit button of ours (a tap would target a unit): show, hide, move, re-anchor, change its unit, each read back (never clicked; run it in a fight too)",
    kind = "info", noRow = true, fight = true,
    run = function()
        if not unitPair then return "no unit button", "SecureUnitButtonTemplate is not on this client" end
        ResetPairs()
        buttonRuns = buttonRuns + 1
        local okP, protected = pcall(unitPair.a.IsProtected, unitPair.a)
        local steps = StepsText(PairSteps("unit.button", unitPair, buttonRuns, UNIT_ATTRIBUTE))
        local notes = { "unit button (" .. ((okP and not IsSecret(protected) and protected) and "protected" or "not protected")
            .. "; here \"attribute\" is its unit): " .. steps }
        if rider then
            local okC, carried = pcall(carrier.IsProtected, carrier)
            local before = Left(rider)
            local x = 5 + buttonRuns % 5
            local moved = Verdict("unit.button", function() carrier:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, 0) end, function()
                local _, _, _, px = carrier:GetPoint(1)
                px = Num(px)
                if not px then return nil end
                return abs(px - x) < 0.01
            end)
            local after = Left(rider)
            notes[#notes + 1] = "a plain frame of ours carrying a unit button ("
                .. ((okC and not IsSecret(carried)) and (carried and "the game counts it as protected" or "not protected") or "protection unreadable")
                .. "): move " .. moved .. ", "
                .. ((before and after) and ((abs(after - before) > 0.001) and "the button went with it" or "the button stayed where it was")
                    or "the button's place cannot be read")
        else
            notes[#notes + 1] = "no unit button could be made as a child of a frame of ours"
        end
        return steps, tconcat(notes, "; ") .. MouseNote()
    end,
    undo = ResetPairs,
})

---------------------------------------------------------------------------
-- Quick slots: a cast button of ours set to a bag item and to a spell. Can the settings be
-- made, can they be changed in a fight, and what of the item can be read there? The button
-- stays hidden and is never clicked; out of a fight its settings are cleared again.
---------------------------------------------------------------------------

local SLOT_STEPS = { "type item", "item by bag slot", "item by number", "type spell", "spell" }

local function ClearSlot()
    if not slotButton then return end
    if InFight() then return TidyLater() end
    for _, name in ipairs({ "type", "item", "spell" }) do pcall(slotButton.SetAttribute, slotButton, name, nil) end
end

tidy:SetScript("OnEvent", P.Guard(function()
    pcall(tidy.UnregisterEvent, tidy, "PLAYER_REGEN_ENABLED")
    tidyWaiting = false
    ResetPairs()    -- still in a fight (the game says so): each waits for the next end again
    ClearSlot()
end))

-- The probe's own buttons, for the offline tests.
function P.SurveyButtons()
    return { secure = securePair, plain = plainPair, unit = unitPair, slot = slotButton, rider = rider }
end

Add({
    id = "quick.slot", area = OPEN_AREA,
    label = "Quick slot of ours: set a cast button to a bag item and to a spell, read the item's count, cooldown and picture (never clicked; run it in a fight too)",
    kind = "info", noRow = true, fight = true,
    run = function()
        local b = slotButton
        if not (Has(b, "SetAttribute") and Has(b, "GetAttribute")) then
            return "no cast button", "SecureActionButtonTemplate is not on this client"
        end
        buttonRuns = buttonRuns + 1
        local id, out, notes = "quick.slot", {}, {}
        -- A setting that already holds the value cannot show a silent refusal.
        local function set(step, name, value)
            local okB, before = pcall(b.GetAttribute, b, name)
            local same = okB and not IsSecret(before) and before == value
            local verdict = Verdict(id, function() b:SetAttribute(name, value) end, function()
                local v = b:GetAttribute(name)
                if IsSecret(v) then return nil end
                return v == value
            end)
            if same and verdict == "allowed" then verdict = P.CANT_TELL end
            out[step] = verdict
        end
        local bag, slot, info = FirstItem()
        local itemID = (bag and type(info) == "table" and not IsSecret(info)) and Num(info.itemID) or nil
        local spell = FirstSpell(nil, { slot = FirstSlot() })
        set("type item", "type", "item")
        if bag then set("item by bag slot", "item", bag .. " " .. slot) else out["item by bag slot"] = "no item in the bags" end
        if itemID then set("item by number", "item", "item:" .. itemID) else out["item by number"] = "no item number" end
        set("type spell", "type", "spell")
        -- The same spell as a number one time and as text the next, so a change can be read back.
        set("spell", "spell", (buttonRuns % 2 == 0) and spell or tostring(spell))
        local same, parts = true, {}
        for i, step in ipairs(SLOT_STEPS) do
            parts[i] = step .. " " .. out[step]
            if out[step] ~= out[SLOT_STEPS[1]] then same = false end
        end
        local answer = same and ("all " .. out[SLOT_STEPS[1]]) or tconcat(parts, " · ")
        notes[#notes + 1] = "settings: " .. tconcat(parts, ", ")
        -- What a quick slot would draw, by kind only.
        local function read(what, name, pick, ...)
            local fn = Find(name)
            if type(fn) ~= "function" then notes[#notes + 1] = what .. " missing" return end
            local res = Pack(pcall(fn, ...))
            notes[#notes + 1] = what .. " " .. (res[1] and WORD[P.Class(res[pick + 1])] or "raised")
        end
        if itemID then
            read("the item's count", "C_Item.GetItemCount", 1, itemID)
            read("the item's picture", "C_Item.GetItemIconByID", 1, itemID)
        end
        if bag then
            read("the item's cooldown start", "C_Container.GetContainerItemCooldown", 1, bag, slot)
            read("the item's cooldown length", "C_Container.GetContainerItemCooldown", 2, bag, slot)
            local okI, now = Call("C_Container.GetContainerItemInfo", bag, slot)
            if okI and type(now) == "table" and not IsSecret(now) then
                notes[#notes + 1] = "the stack in the bag " .. WORD[P.Class(now.stackCount)] .. ", its picture " .. WORD[P.Class(now.iconFileID)]
            else
                notes[#notes + 1] = "the bag slot " .. ((okI and IsSecret(now)) and "is hidden as a whole" or "gave nothing")
            end
        end
        read("the spell's picture", "C_Spell.GetSpellTexture", 1, spell)
        read("the spell's cooldown", "C_Spell.GetSpellCooldown", 1, spell)
        return answer, tconcat(notes, "; ") .. MouseNote()
    end,
    undo = ClearSlot,
})

---------------------------------------------------------------------------
-- A bar of ours fed a hidden health value and a hidden time
---------------------------------------------------------------------------

Add({
    id = "bar.fill", area = OPEN_AREA,
    label = "Bar of ours: fill it from health and from a buff's time, then read the bar back (run it in a fight too)",
    kind = "info", noRow = true, fight = true,
    run = function(state)
        local bar = fillBar
        if not (Has(bar, "SetMinMaxValues") and Has(bar, "SetValue")) then return "missing", "StatusBar" end
        state.bar = bar
        local id, notes, raised, fed = "bar.fill", {}, nil, 0
        local function feed(what, fn)
            local verdict, why = Try(id, fn)
            notes[#notes + 1] = what .. " " .. (verdict == "allowed" and "accepted" or (verdict .. (why and (" (" .. P.Plain(why, 80) .. ")") or "")))
            if verdict == "allowed" then fed = fed + 1 elseif not raised then raised = what end
            return verdict == "allowed"
        end
        local function back(what)
            if not Has(bar, "GetValue") then return end
            local ok, v = pcall(bar.GetValue, bar)
            notes[#notes + 1] = what .. " reads back " .. (ok and WORD[P.Class(v)] or "raised")
            return ok and WORD[P.Class(v)] or "raised"
        end
        local read
        for _, unit in ipairs({ "player", "target" }) do
            if unit == "player" or PlainTrue(Call("UnitExists", unit)) then
                local okM, most = Call("UnitHealthMax", unit)
                local okH, health = Call("UnitHealth", unit)
                if okM and okH then
                    local word = unit == "player" and "your health" or "the target's health"
                    notes[#notes + 1] = word .. " is " .. WORD[P.Class(health)] .. ", full health " .. WORD[P.Class(most)]
                    if feed(word .. " as the bar's range", function() bar:SetMinMaxValues(0, most) end)
                        and feed(word .. " as the bar's value", function() bar:SetValue(health) end) then
                        read = back("the bar") or read
                    end
                end
            else
                notes[#notes + 1] = "no target"
            end
        end
        -- A time: your first buff's end time as a number, then its time as the game's own timer.
        local okA, aura = Call("C_UnitAuras.GetAuraDataByIndex", "player", 1, "HELPFUL")
        if okA and type(aura) == "table" and not IsSecret(aura) then
            local ends, lasts = aura.expirationTime, aura.duration
            notes[#notes + 1] = "a buff's end time is " .. WORD[P.Class(ends)]
            if feed("a buff's length as the bar's range", function() bar:SetMinMaxValues(0, lasts) end)
                and feed("a buff's end time as the bar's value", function() bar:SetValue(ends) end) then
                read = back("the bar") or read
            end
            local okD, timer = Call("C_UnitAuras.GetAuraDuration", "player", aura.auraInstanceID)
            if not Has(bar, "SetTimerDuration") then
                notes[#notes + 1] = "SetTimerDuration missing"
            elseif okD and not (not IsSecret(timer) and timer == nil) then
                if feed("a buff's timer as the bar's timer", function() bar:SetTimerDuration(timer) end) then
                    read = back("the timed bar") or read
                end
            else
                notes[#notes + 1] = "no timer for the buff"
            end
        else
            notes[#notes + 1] = (okA and IsSecret(aura)) and "your first buff is hidden as a whole" or "no buff on you to take a time from"
        end
        if raised then return "refused: " .. raised, tconcat(notes, "; ") end
        if fed == 0 then return "nothing fed", tconcat(notes, "; ") end
        return "accepted · reads back " .. tostring(read or "?"), tconcat(notes, "; ")
    end,
    undo = function(state)
        if not state.bar then return end
        local bar = state.bar
        state.bar = nil
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
    end,
})

---------------------------------------------------------------------------
-- The line height of a text of ours in the chat's font (the chat height rests on it)
---------------------------------------------------------------------------

Add({
    id = "text.line", area = OPEN_AREA, label = "Text of ours in the chat's font: its line height (changes nothing of the game's)",
    kind = "value", noRow = true,
    read = function(c)
        local chat = Find("DEFAULT_CHAT_FRAME")
        if type(chat) ~= "table" then chat = Find("ChatFrame1") end
        if Has(chat, "GetFont") and Has(lineText, "SetFont") then
            local ok, file, size, flags = pcall(chat.GetFont, chat)
            if ok and Str(file) and Num(size) and not IsSecret(flags) then
                local okSet = pcall(lineText.SetFont, lineText, file, size, flags)
                c:note("the chat's font size " .. Round(size) .. (okSet and "" or " (not taken by our text)"))
            else
                c:note("the chat's font is unreadable")
            end
        else
            c:note("the chat's font was not asked")
        end
        for _, m in ipairs({ { "GetLineHeight", "line height" }, { "GetStringHeight", "text height" }, { "GetSpacing", "spacing" } }) do
            if Has(lineText, m[1]) then
                local ok, v = pcall(lineText[m[1]], lineText)
                if ok then
                    c:add(m[2], v)
                    if Num(v) then c:note(m[2] .. " " .. Round(v, 2)) end
                else
                    c:note(m[2] .. " raised")
                end
            else
                c:note(m[1] .. " missing")
            end
        end
    end,
})
