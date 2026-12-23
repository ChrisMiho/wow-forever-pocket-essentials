local ADDON_NAME, P = ...

-- The "Experimental" area (probe 0.10.0): the game calls that Pocket Essentials'
-- features still marked Experimental rely on, copied here (the probe uses no
-- Pocket Essentials code). Spec: docs/superpowers/specs/2026-12-21-probe-check-everything.md,
-- "Experimental features the probe can check". Each trial reads only, or writes back
-- the value it read, or undoes its change at once; a refusal is recorded, never tried
-- again in a loop. Nothing here stores a value read from the game: classes
-- ("readable", "secret", "nil"), numbers we turned into our own words, and our own text.
--
-- Proof in Blizzard's source (forever branch, paths under Interface/AddOns):
--   C_Container.CalculateTotalNumberOfFreeBagSlots   Doc/ContainerDocumentation.lua
--   C_MountJournal.GetMountIDs, GetMountInfoByID      Doc/MountJournalDocumentation.lua
--   IsMounted                                         Doc/PlayerScriptDocumentation.lua:1399
--   GetChatWindowInfo, SetChatWindowAlpha             Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.lua (C side)
--   UnitHealthPercent, UnitInRange, UnitClassBase,
--   UnitIsPlayer, UnitIsConnected, UnitCanAttack      Doc/UnitDocumentation.lua (:1506, :1700)
--   CurveConstants.ScaleTo100                         Blizzard_SharedXMLBase/CurveConstants.lua:9-12
--   SetAlphaFromBoolean                               Doc/SimpleFrameAPIDocumentation.lua
--   RAID_CLASS_COLORS                                 Blizzard_SharedXML/ClassColors.lua:1
--   C_NamePlate.GetNamePlates, GetNamePlateForUnit    Doc/NamePlateDocumentation.lua
--   C_QuestLog.UnitIsRelatedToActiveQuest             Doc/QuestLogDocumentation.lua
--   UIErrorsFrame:SetMessageTypeEnabled               Blizzard_UIErrorsFrame/Mainline/UIErrorsFrame.lua:103-107
--                                                     (Blizzard Lua: it writes BLACK_LISTED_MESSAGE_TYPES; risky)
--   QuestFont, QuestFontNormalSmall, MailTextFontNormal   Blizzard_Fonts_Shared/Shared/FontStyles.xml:46,
--                                                     GameFontStyles.xml:94, :102
--   GetMaxBattlefieldID, GetBattlefieldStatus         Blizzard_FrameXMLUtil/PVPUtil.lua:18
--   GetBattlefieldPortExpiration                      only Blizzard_UIPanels_Game/Cata/PVPFrame.lua:1032
--                                                     (not confirmed for this client; asked through pcall)
--   C_CVar.GetCVarInfo                                Doc/CVarDocumentation.lua
--   Enum.EditModeSystem.LossOfControl                 Doc/EditModeManagerConstantsDocumentation.lua:766
--   C_EditMode.GetLayouts (activeLayout counts the presets, Enum.EditModePresetLayoutsMeta.NumValues)
--                                                     Blizzard_EditMode/Shared/EditModeManager.lua
--   C_CooldownViewer.GetLayoutData (no arguments, returns a cstring)
--                                                     Doc/CooldownViewerDocumentation.lua:51; read in
--                                                     Blizzard_CooldownViewer/CooldownViewerSettingsDataStoreSerialization.lua:65
--   C_SpecializationInfo.GetSpecialization            Doc/SpecializationInfoDocumentation.lua:237

local type, pairs, ipairs, pcall, tostring, select = type, pairs, ipairs, pcall, tostring, select
local tconcat, floor, abs, min = table.concat, math.floor, math.abs, math.min
local Find, IsSecret, Num, Str = P.Find, P.IsSecret, P.Num, P.Str
local Add = P.Add

local AREA = "Experimental"
-- No rows (noRow): the panel's twelve tabs are full. They run in the passes (Check everything,
-- Run all safe, Fight tests) and their results are saved.

local function Has(obj, method)
    return type(obj) == "table" and type(obj[method]) == "function"
end

-- A game function by its dotted name, called inside pcall: true and its answers,
-- or false (missing or raised).
local function Call(name, ...)
    local fn = Find(name)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

-- "yes", "no", "secret" or "nil" for a true/false answer (our own words).
local function YesNo(v)
    if IsSecret(v) then return "secret" end
    if v == nil then return "nil" end
    return v and "yes" or "no"
end

-- A number rounded for a note, or "?".
local function Round(v, places)
    v = Num(v)
    if not v then return "?" end
    local m = 10 ^ (places or 2)
    return tostring(floor(v * m + 0.5) / m)
end

-- A plain true from the game, else false (secret, nil, false, an error).
local function PlainTrue(ok, v)
    return ok and not IsSecret(v) and v == true
end

---------------------------------------------------------------------------
-- Our own frames, all made now (at load, out of a fight)
---------------------------------------------------------------------------

local holder = CreateFrame("Frame", nil, UIParent)         -- hidden home for the frames below
holder:Hide()
local hpFrame = CreateFrame("Frame", nil, holder)          -- Low-health colour: a texture of ours
hpFrame:SetSize(8, 8)
local hpTexture = hpFrame:CreateTexture(nil, "ARTWORK")
hpTexture:SetAllPoints(hpFrame)
hpTexture:SetColorTexture(1, 0, 0, 1)
local rangeFrame = CreateFrame("Frame", nil, holder)       -- Fade teammates out of range: a frame of ours
rangeFrame:SetSize(8, 8)
-- The tooltip's owner: shown (a tooltip on a hidden owner may hide itself), 1 by 1, nothing drawn.
local tipOwner = CreateFrame("Frame", nil, UIParent)
tipOwner:SetSize(1, 1)
tipOwner:SetPoint("TOP", UIParent, "TOP", 0, 0)

---------------------------------------------------------------------------
-- Free slots number (Bags.lua)
---------------------------------------------------------------------------

Add({
    id = "exp.bagfree", area = AREA, label = "Free slots number: read the free bag slots (run it in a fight too)",
    kind = "value", noRow = true, fight = true,
    needs = { "C_Container.CalculateTotalNumberOfFreeBagSlots" },
    read = function(c)
        local ok, n = Call("C_Container.CalculateTotalNumberOfFreeBagSlots")
        if not ok then c:add("free slots", nil) c:note("the call raised") return end
        c:add("free slots", n)
        if Num(n) then c:note("free slots=" .. Round(n, 0)) end
    end,
})

---------------------------------------------------------------------------
-- Mount square (QuickSlots.lua). Never summons.
---------------------------------------------------------------------------

local MOUNT_FIELDS = { { 1, "name" }, { 2, "spell" }, { 3, "icon" }, { 4, "active" }, { 5, "usable" }, { 11, "collected" } }

Add({
    id = "exp.mount", area = AREA, label = "Mount square: read the mount list and whether you are mounted (never summons)",
    kind = "value", noRow = true, fight = true,
    needs = { "C_MountJournal.GetMountIDs", "C_MountJournal.GetMountInfoByID" },
    read = function(c)
        local okM, mounted = Call("IsMounted")
        if okM then c:add("mounted", mounted) else c:add("mounted", nil) end
        c:note("mounted=" .. (okM and YesNo(mounted) or "no answer"))
        local ok, ids = Call("C_MountJournal.GetMountIDs")
        if not ok then c:add("mount ids", nil) c:note("GetMountIDs raised") return end
        if c:add("mount ids", ids) ~= "readable" or type(ids) ~= "table" then return end
        local count = #ids
        c:note("mounts=" .. count)
        for i = 1, min(count, 3) do
            local id = ids[i]
            if IsSecret(id) then
                c:add("mount " .. i .. " id", id)
            else
                local answers = { pcall(Find("C_MountJournal.GetMountInfoByID"), id) }
                if not answers[1] then
                    c:add("mount " .. i, nil)
                    c:note("mount " .. i .. ": GetMountInfoByID raised")
                else
                    for _, f in ipairs(MOUNT_FIELDS) do c:add("mount " .. i .. " " .. f[2], answers[f[1] + 1]) end
                end
            end
        end
    end,
})

---------------------------------------------------------------------------
-- Chat background (Chat.lua): window 1's see-through, written back unchanged
---------------------------------------------------------------------------

Add({
    id = "exp.chatalpha", area = AREA, label = "Chat background: read chat window 1's see-through and save it back unchanged",
    kind = "action", noRow = true, noFight = true,
    needs = { "GetChatWindowInfo", "SetChatWindowAlpha" },
    run = function()
        local answers = { pcall(Find("GetChatWindowInfo"), 1) }
        if not answers[1] then return false, "GetChatWindowInfo raised" end
        local alpha = answers[7]
        if IsSecret(alpha) then return false, "see-through unreadable (secret)" end
        alpha = Num(alpha)
        if not alpha then return false, "see-through unreadable" end
        local okSet = pcall(Find("SetChatWindowAlpha"), 1, alpha)
        if not okSet then return false, "SetChatWindowAlpha raised" end
        local again = { pcall(Find("GetChatWindowInfo"), 1) }
        local now = again[1] and Num(again[7]) or nil
        if now == nil then return P.CANT_TELL, "see-through unreadable afterwards" end
        return abs(now - alpha) < 0.001, "see-through=" .. Round(alpha)
    end,
})

---------------------------------------------------------------------------
-- Low-health colour (SlimBars.lua): the health left, put through SetAlpha
---------------------------------------------------------------------------

Add({
    id = "exp.hp", area = AREA, label = "Low-health colour: read the health left and feed it to a texture of ours (run it in a fight too)",
    kind = "action", noRow = true, fight = true,
    needs = { "UnitHealthPercent" },
    run = function()
        local notes = {}
        local curves = Find("CurveConstants")
        local curve = type(curves) == "table" and not IsSecret(curves) and curves.ScaleTo100 or nil
        notes[#notes + 1] = "ScaleTo100 " .. (curve ~= nil and "there" or "missing")
        local ok, scaled = Call("UnitHealthPercent", "player", true, curve)
        notes[#notes + 1] = "player 0-100 " .. (ok and P.Class(scaled) or "raised")
        local okT, hasTarget = Call("UnitExists", "target")
        if PlainTrue(okT, hasTarget) then
            local okTg, target = Call("UnitHealthPercent", "target", true, curve)
            notes[#notes + 1] = "target 0-100 " .. (okTg and P.Class(target) or "raised")
        else
            notes[#notes + 1] = "no target"
        end
        -- The 0 to 1 answer (no curve) is what a see-through takes.
        local okP, part = Call("UnitHealthPercent", "player", true)
        if not okP then return false, tconcat(notes, ", ") .. ", player 0-1 raised" end
        notes[#notes + 1] = "player 0-1 " .. P.Class(part)
        local okA = pcall(hpTexture.SetAlpha, hpTexture, part)
        pcall(hpTexture.SetAlpha, hpTexture, 1)
        notes[#notes + 1] = "Texture:SetAlpha " .. (okA and "accepted" or "refused")
        return okA, tconcat(notes, ", ")
    end,
})

---------------------------------------------------------------------------
-- Fade teammates out of range (TeamBoxes.lua)
---------------------------------------------------------------------------

Add({
    id = "exp.range", area = AREA, label = "Fade teammates out of range: ask the range and fade a frame of ours with it (run it in a fight too)",
    kind = "action", noRow = true, fight = true,
    needs = { "UnitInRange" },
    run = function()
        local ok, inRange, checked = Call("UnitInRange", "player")
        if not ok then return false, "UnitInRange raised" end
        local text = "in range " .. P.Class(inRange) .. ", checked " .. P.Class(checked)
        if not Has(rangeFrame, "SetAlphaFromBoolean") then return "missing", "SetAlphaFromBoolean" end
        local okA = pcall(rangeFrame.SetAlphaFromBoolean, rangeFrame, inRange, 1, 0.5)
        pcall(rangeFrame.SetAlpha, rangeFrame, 1)
        return okA, text .. ", SetAlphaFromBoolean " .. (okA and "accepted" or "refused")
    end,
})

---------------------------------------------------------------------------
-- Class colours (SlimBars.lua)
---------------------------------------------------------------------------

Add({
    id = "exp.class", area = AREA, label = "Class colours: read the class, player and online answers (run it in a fight too)",
    kind = "value", noRow = true, fight = true,
    needs = { "UnitClassBase" },
    read = function(c)
        local colours = Find("RAID_CLASS_COLORS")
        c:note("RAID_CLASS_COLORS " .. ((type(colours) == "table" and not IsSecret(colours)) and "there" or "missing"))
        for _, unit in ipairs({ "player", "target" }) do
            local okE, exists = Call("UnitExists", unit)
            if unit == "target" and not PlainTrue(okE, exists) then
                c:note("no target")
            else
                for _, name in ipairs({ "UnitClassBase", "UnitIsPlayer", "UnitIsConnected" }) do
                    local ok, v = Call(name, unit)
                    if ok then c:add(unit .. " " .. name, v) else c:note(unit .. " " .. name .. " missing or raised") end
                end
            end
        end
    end,
})

---------------------------------------------------------------------------
-- Nameplates (Nameplates.lua): Quest mob marks, Spot your target, Fade other nameplates
---------------------------------------------------------------------------

-- A plain true when there is a target the player can attack.
local function EnemyTarget()
    local okE, exists = Call("UnitExists", "target")
    if not PlainTrue(okE, exists) then return false, "no target" end
    local okA, attack = Call("UnitCanAttack", "player", "target")
    if not PlainTrue(okA, attack) then return false, "the target is no enemy (or that answer is hidden)" end
    return true
end

-- The target's plate, or nil.
local function TargetPlate()
    local ok, plate = Call("C_NamePlate.GetNamePlateForUnit", "target")
    if ok and type(plate) == "table" and not IsSecret(plate) then return plate end
    return nil
end

Add({
    id = "exp.plates", area = AREA, label = "Nameplates: count the plates, find the target's, ask its quest and enemy answers (run it in a fight too)",
    kind = "value", noRow = true, fight = true,
    needs = { "C_NamePlate.GetNamePlates", "C_NamePlate.GetNamePlateForUnit" },
    read = function(c)
        local ok, plates = Call("C_NamePlate.GetNamePlates")
        if not ok then c:add("plates", nil) c:note("GetNamePlates raised")
        elseif c:add("plates", plates) == "readable" and type(plates) == "table" then c:note("plates=" .. #plates) end
        local okE, exists = Call("UnitExists", "target")
        if not PlainTrue(okE, exists) then c:note("no target") return end
        local okP, plate = Call("C_NamePlate.GetNamePlateForUnit", "target")
        if okP then c:add("target plate", plate) else c:add("target plate", nil) end
        if okP and type(plate) == "table" and not IsSecret(plate) and Has(plate, "IsProtected") then
            local okPr, protected, explicit = pcall(plate.IsProtected, plate)
            if okPr then
                c:add("target plate protected", protected)
                c:note("target plate protected=" .. YesNo(protected) .. " explicit=" .. YesNo(explicit))
            end
            c:note("target plate UnitFrame " .. (type(plate.UnitFrame) == "table" and "there" or "missing"))
        elseif not (okP and plate) then
            c:note("the target has no plate")
        end
        local okQ, related = Call("C_QuestLog.UnitIsRelatedToActiveQuest", "target")
        if okQ then c:add("target quest", related) else c:note("UnitIsRelatedToActiveQuest missing or raised") end
        local okA, attack = Call("UnitCanAttack", "player", "target")
        if okA then c:add("target enemy", attack) else c:note("UnitCanAttack missing or raised") end
    end,
})

-- Fade other nameplates: the target plate's UnitFrame to 0.5 and straight back.
-- It changes one of the game's frames, so it is risky (Risky on, last in a pass).
Add({
    id = "exp.platealpha", area = AREA, label = "Fade other nameplates: fade the target's plate to half and back (run it in a fight too)",
    kind = "action", noRow = true, fight = true, risky = true,
    needs = { "C_NamePlate.GetNamePlateForUnit", "UnitCanAttack" },
    ready = EnemyTarget,
    run = function(state)
        local plate = TargetPlate()
        if not plate then return false, "the target has no plate" end
        local frame = plate.UnitFrame
        if type(frame) ~= "table" or IsSecret(frame) then return false, "the plate has no UnitFrame" end
        if not (Has(frame, "GetAlpha") and Has(frame, "SetAlpha")) then return "missing", "frame alpha methods" end
        local ok, alpha = pcall(frame.GetAlpha, frame)
        if not ok then return false, "GetAlpha raised" end
        if IsSecret(alpha) then return false, "see-through unreadable (secret)" end
        alpha = Num(alpha)
        if not alpha then return false, "see-through unreadable" end
        state.frame, state.alpha = frame, alpha
        frame:SetAlpha(0.5)
        local okN, now = pcall(frame.GetAlpha, frame)
        if not okN or IsSecret(now) then return P.CANT_TELL, "see-through unreadable afterwards" end
        now = Num(now)
        return now ~= nil and abs(now - 0.5) < 0.001, "was " .. Round(alpha)
    end,
    undo = function(state)
        if state.frame then
            local frame, alpha = state.frame, state.alpha
            state.frame = nil
            frame:SetAlpha(alpha)
        end
    end,
})

---------------------------------------------------------------------------
-- Quiet red errors (Tweaks.lua): one error type off and straight back on
---------------------------------------------------------------------------

-- The names Pocket Essentials looks up, written in lower case like Tweaks.lua does
-- (upper-cased at the lookup). The last three are not named in the Forever source.
local ERR_NAMES = {
    "out_of_range", "spell_out_of_range",
    "out_of_energy", "out_of_rage", "out_of_mana", "out_of_focus", "out_of_combo_points",
    "out_of_runic_power", "out_of_power_display",
    "ability_cooldown", "spell_cooldown", "item_cooldown", "generic_no_valid_targets",
    "badattackfacing", "badattackpos", "generic_no_target",
}

-- The game hides a type now: it is in its black list (UIErrorsFrame.lua:77-107).
local function Hidden(kind)
    local list = Find("BLACK_LISTED_MESSAGE_TYPES")
    if type(list) ~= "table" or IsSecret(list) then return nil end
    local v = list[kind]
    if IsSecret(v) then return nil end
    return v and true or false
end

Add({
    id = "exp.errors", area = AREA, label = "Quiet red errors: turn one red error off and straight back on",
    kind = "action", noRow = true, risky = true, noFight = true,
    needs = { "UIErrorsFrame" },
    run = function(state)
        local frame = Find("UIErrorsFrame")
        if not Has(frame, "SetMessageTypeEnabled") then return "missing", "UIErrorsFrame:SetMessageTypeEnabled" end
        local present, missing, pick = 0, {}, nil
        for _, name in ipairs(ERR_NAMES) do
            local kind = Find(("le_game_err_" .. name):upper())
            if type(kind) == "number" and not IsSecret(kind) then
                present = present + 1
                -- Only a type the game shows now is tried: one it already hides is never written.
                if not pick and Hidden(kind) == false then pick = name end
            else
                missing[#missing + 1] = name
            end
        end
        local text = present .. " of " .. #ERR_NAMES .. " names there"
            .. (#missing > 0 and (", missing: " .. tconcat(missing, " ")) or "")
        if not pick then return false, text .. "; none shown now to try" end
        local kind = Find(("le_game_err_" .. pick):upper())
        state.frame, state.kind = frame, kind
        frame:SetMessageTypeEnabled(kind, false)
        local off = Hidden(kind)
        text = text .. "; tried " .. pick
        if off == nil then return P.CANT_TELL, text .. ", the list is unreadable" end
        return off == true, text
    end,
    undo = function(state)
        if state.frame then
            local frame, kind = state.frame, state.kind
            state.frame = nil
            frame:SetMessageTypeEnabled(kind, true)
        end
    end,
})

---------------------------------------------------------------------------
-- No tooltips in fights (Tweaks.lua): the game's tooltip on a frame of ours
---------------------------------------------------------------------------

Add({
    id = "exp.tooltip", area = AREA, label = "No tooltips in fights: show the game's tooltip on a frame of ours and hide it (run it in a fight too)",
    kind = "action", noRow = true, fight = true,
    needs = { "GameTooltip" },
    run = function(state)
        local tip = Find("GameTooltip")
        for _, m in ipairs({ "SetOwner", "SetText", "Show", "Hide", "IsShown" }) do
            if not Has(tip, m) then return "missing", "GameTooltip:" .. m end
        end
        local shown = tip:IsShown()
        if IsSecret(shown) then return false, "the tooltip's shown state is unreadable; not touched" end
        if shown then return false, "the tooltip was showing something else; not touched" end
        state.tip = tip
        tip:SetOwner(tipOwner, "ANCHOR_NONE")
        tip:SetText("Pocket Probe")
        tip:Show()
        local now = tip:IsShown()
        if IsSecret(now) then return P.CANT_TELL, "shown state unreadable afterwards" end
        return now and true or false
    end,
    undo = function(state)
        if state.tip then
            local tip = state.tip
            state.tip = nil
            tip:Hide()
        end
    end,
})

---------------------------------------------------------------------------
-- Reading text (Tweaks.lua): three fonts set back to what they are
---------------------------------------------------------------------------

local READ_FONTS = { "QuestFont", "QuestFontNormalSmall", "MailTextFontNormal" }

Add({
    id = "exp.font", area = AREA, label = "Reading text: read three text fonts and set each back to what it is",
    kind = "action", noRow = true, risky = true, noFight = true,
    run = function()
        local notes, tried, good = {}, 0, 0
        for _, name in ipairs(READ_FONTS) do
            local obj = Find(name)
            if not (Has(obj, "GetFont") and Has(obj, "SetFont")) then
                notes[#notes + 1] = name .. " missing"
            else
                local ok, file, size, flags = pcall(obj.GetFont, obj)
                if not ok then
                    notes[#notes + 1] = name .. " GetFont raised"
                elseif IsSecret(file) or IsSecret(size) or IsSecret(flags) then
                    notes[#notes + 1] = name .. " unreadable (secret)"
                elseif type(file) ~= "string" or not Num(size) or size <= 0 then
                    notes[#notes + 1] = name .. " unreadable"
                else
                    tried = tried + 1
                    local okSet = pcall(obj.SetFont, obj, file, size, flags)
                    local okBack, file2, size2 = pcall(obj.GetFont, obj)
                    local same = okSet and okBack and not IsSecret(file2) and file2 == file and Num(size2) ~= nil
                        and abs(size2 - size) < 0.01
                    if same then good = good + 1 end
                    notes[#notes + 1] = name .. " size " .. Round(size, 1) .. (okSet and (same and " set back" or " changed")
                        or " SetFont raised")
                end
            end
        end
        if tried == 0 then return false, tconcat(notes, ", ") end
        return good == tried, tconcat(notes, ", ")
    end,
})

---------------------------------------------------------------------------
-- Queue and invite alert (Alerts.lua): battleground slots. No sound.
---------------------------------------------------------------------------

Add({
    id = "exp.queue", area = AREA, label = "Queue alert: read the battleground queue slots (run it in a fight too)",
    kind = "value", noRow = true, fight = true,
    needs = { "GetMaxBattlefieldID", "GetBattlefieldStatus" },
    read = function(c)
        local ok, n = Call("GetMaxBattlefieldID")
        if not ok then c:add("slots", nil) c:note("GetMaxBattlefieldID raised") return end
        c:add("slots", n)
        n = Num(n)
        if not n then return end
        c:note("slots=" .. Round(n, 0))
        c:note("GetBattlefieldPortExpiration " .. (type(Find("GetBattlefieldPortExpiration")) == "function" and "there" or "missing"))
        for i = 1, min(n, 3) do
            local okS, status = Call("GetBattlefieldStatus", i)
            if okS then c:add("slot " .. i .. " status", status) else c:note("slot " .. i .. " status raised") end
            if type(Find("GetBattlefieldPortExpiration")) == "function" then
                local okX, left = Call("GetBattlefieldPortExpiration", i)
                if okX then c:add("slot " .. i .. " time left", left) else c:note("slot " .. i .. " time left raised") end
            end
        end
    end,
})

---------------------------------------------------------------------------
-- Graphics steps (Graphics.lua): the eight rows' settings. Read only.
---------------------------------------------------------------------------

local GFX = {
    "graphicsGroundClutter", "raidGraphicsGroundClutter", "graphicsViewDistance", "raidGraphicsViewDistance",
    "graphicsShadowQuality", "raidGraphicsShadowQuality", "graphicsParticleDensity", "raidGraphicsParticleDensity",
    "graphicsSpellDensity", "raidGraphicsSpellDensity", "graphicsSSAO", "raidGraphicsSSAO",
    "graphicsLiquidDetail", "raidGraphicsLiquidDetail", "maxFPS", "useMaxFPS",
}

Add({
    id = "exp.graphics", area = AREA, label = "Graphics steps: read the eight rows' settings and their raid twins (writes nothing)",
    kind = "value", noRow = true, noFight = true,
    needs = { "C_CVar.GetCVarInfo" },
    read = function(c)
        local found, absent = 0, 0
        for _, name in ipairs(GFX) do
            local ok, value = Call("C_CVar.GetCVarInfo", name)
            if not ok then
                c:note(name .. " raised")
            elseif value == nil then
                absent = absent + 1
                c:note(name .. " not on this client")
            else
                found = found + 1
                c:add(name, value)
                -- Only a plain number is written into the note (our own words for it).
                local s = Str(value)
                c:note(name .. " " .. ((s and s:match("^%-?[%d%.]+$")) and s or "unreadable"))
            end
        end
        c:note(found .. " found, " .. absent .. " not on this client")
    end,
})

---------------------------------------------------------------------------
-- Cooldown Settings layout (probe 0.10.3, spec 2026-12-22-0.30.7-cleanup-round.md section 5):
-- is the game's saved layout data kept per character or per account? Read only: it asks for
-- the data once and keeps its length and a checksum (Adler-32), never the data itself, plus
-- the class and spec tag the game files layouts under (CooldownViewerUtil.lua:14-17, 27-31,
-- 57-64: class number * 10 + spec), or else the class file name. Never the character's name;
-- the layout is never written. Two characters' saved files are then compared: the same
-- checksum on both points to one copy for the account.
---------------------------------------------------------------------------

-- Adler-32 of a string as eight hex digits (plain sums, so no bit library is needed).
local function Checksum(s)
    local a, b = 1, 0
    local byte = string.byte
    for i = 1, #s do
        a = (a + byte(s, i)) % 65521
        b = (b + a) % 65521
    end
    return ("%04x%04x"):format(b, a)
end
P.LayoutChecksum = Checksum

-- Who is asking, in our own words: "tag=112 (class 11, spec 2)", "class=DRUID" or "class unreadable".
local function WhoNote()
    local okC, file, classID = Call("UnitClassBase", "player")
    classID = okC and Num(classID) or nil
    local okS, spec = Call("C_SpecializationInfo.GetSpecialization")
    spec = okS and Num(spec) or nil
    if classID and spec and spec >= 0 and spec < 10 then
        return "tag=" .. Round(classID * 10 + spec, 0) .. " (class " .. Round(classID, 0) .. ", spec " .. Round(spec, 0) .. ")"
    end
    -- A class file name is one of the game's fixed words (WARRIOR, DRUID); anything else is not kept.
    file = okC and Str(file) or nil
    if file and #file <= 20 and file:match("^%u+$") then return "class=" .. file end
    return "class unreadable"
end

Add({
    id = "exp.cdmlayout", area = AREA, label = "Cooldown Settings layout: read its saved data's size and checksum (changes nothing)",
    kind = "value", noRow = true, noFight = true,
    needs = { "C_CooldownViewer.GetLayoutData" },
    read = function(c)
        c:note(WhoNote())
        local ok, data = Call("C_CooldownViewer.GetLayoutData")
        if not ok then
            c:add("layout data", nil)
            c:note("GetLayoutData raised")
            return
        end
        local class = c:add("layout data", data)
        if class == "secret" then c:note("the layout data is secret (no length or checksum)") return end
        local text = Str(data)
        if not text then c:note("the layout data is not text (" .. type(data) .. ")") return end
        c:note("length=" .. #text)
        c:note("checksum=" .. Checksum(text))
    end,
})

---------------------------------------------------------------------------
-- Smaller stun alert (Tweaks.lua, ControllerLayout.lua). Read only; the size
-- itself needs a reload, so it is not tried.
---------------------------------------------------------------------------

Add({
    id = "exp.stun", area = AREA, label = "Smaller stun alert: look for the stun alert piece in the active layout (changes nothing)",
    kind = "value", noRow = true, noFight = true,
    needs = { "C_EditMode.GetLayouts" },
    read = function(c)
        local system = Find("Enum.EditModeSystem.LossOfControl")
        c:add("LossOfControl", system)
        c:note("Enum.EditModeSystem.LossOfControl " .. (Num(system) and "there" or "missing"))
        local ok, info = Call("C_EditMode.GetLayouts")
        if not ok then c:add("layouts", nil) c:note("GetLayouts raised") return end
        if c:add("layouts", info) ~= "readable" or type(info) ~= "table" or type(info.layouts) ~= "table" then return end
        local active, presets = Num(info.activeLayout), Num(Find("Enum.EditModePresetLayoutsMeta.NumValues"))
        if not active or not presets then c:note("the active layout or the preset count is unreadable") return end
        if active <= presets then
            c:note("a preset layout is active (the game's own; not in the saved list)")
            return
        end
        local layout = info.layouts[active - presets]
        if type(layout) ~= "table" or IsSecret(layout) or type(layout.systems) ~= "table" then
            c:note("the active layout is not in the list")
            return
        end
        if not Num(system) then return end
        local held, size = false, nil
        local sizeKey = Num(Find("Enum.EditModeLossOfControlSetting.Size"))
        for _, entry in ipairs(layout.systems) do
            if type(entry) == "table" and not IsSecret(entry.system) and entry.system == system then
                held = true
                if sizeKey and type(entry.settings) == "table" then
                    for _, s in ipairs(entry.settings) do
                        if type(s) == "table" and not IsSecret(s.setting) and s.setting == sizeKey then size = Num(s.value) end
                    end
                end
                break
            end
        end
        c:add("stun piece", held)
        c:note("the active layout " .. (held and "holds" or "does not hold") .. " the stun alert piece"
            .. (size and (", size setting " .. Round(size, 0)) or ""))
    end,
})
