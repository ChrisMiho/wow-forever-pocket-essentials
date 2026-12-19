local ADDON_NAME, PE = ...

-- Enemy nameplates, three small tweaks (0.28.0; spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md
-- section 4 and "Owner decisions" 1, 4 and 7):
--   * "Quest mob marks" (key questMarks): a small yellow sword left of the health bar of an enemy that
--     counts for one of your active quests. The game answers this itself
--     (C_QuestLog.UnitIsRelatedToActiveQuest, QuestLogDocumentation.lua:1287), so it works in a fight,
--     where the npc id from the unit's GUID is often hidden. Open world only: inside an instance
--     (IsInInstance) there are no marks.
--   * "Spot your target" (key spotTarget): a bright arrow above the plate of your locked target.
--   * "Fade other nameplates" (key fadePlates): while you have a target, the other enemy plates at half
--     strength (alpha 0.5). Friendly plates are never faded.
--
-- What it touches: all three are Off until switched on, and while all are Off nothing is registered,
-- made or called. The marks are frames of our own, one per game plate, parented to the plate and
-- anchored to the health bar of the plate's current UnitFrame. The game lends a plate a UnitFrame from a
-- pool on every NAME_PLATE_UNIT_ADDED (Blizzard_NamePlateBase.lua:17-27, Blizzard_NamePlates.lua:158-181),
-- so our frame is anchored again each time a plate is looked at. Nothing is ever written into a Blizzard
-- table. The only thing done to a game frame is SetAlpha on the plate's UnitFrame (in pcall), and alpha 1
-- is written back only to a UnitFrame we faded: when the target changes, when its plate goes, and when
-- the fade switch goes Off. Forbidden or protected plates are left alone.
-- The three switches share one list of plates; a plate leaves it when its plate goes, or when no switch
-- still has a use for it, whatever order the switches run in.
-- The target is found by asking for the "target" plate and comparing plate frames, never with
-- UnitIsUnit (secret when units are compared in a fight). A secret quest answer is handed straight to
-- SetAlphaFromBoolean (AllowedWhenTainted) and never compared. A hidden UnitCanAttack answer (not marked
-- as hidden in UnitDocumentation.lua:763) means "not known to be an enemy": no sword and no fade there.
-- Blizzard's own soft-target icon and selected border stay as they are.
--
-- Debug lines are under "nameplates". Unverified on the device: that the game does not put a faded plate
-- back to alpha 1 by itself (a plate found back at 1 while it should be faded logs "alpha reset seen on").

local KEY = "nameplates"
local ICON_PATH = "Interface\\AddOns\\PocketEssentials\\Icons\\"
local FADE = 0.5            -- other enemy plates (owner decision 4)
local QUEST_DELAY = 0.2     -- quest events are bundled into one pass this much later
local SWORD_SIZE = 14
local ARROW_SIZE = 22
local STATUS_OFF = "Turn on enemy nameplates (the health bars above enemies) in the game's options."

local entries = {}          -- [unit] = { plate, unitFrame, questOn, arrowOn, faded } for every plate we look after
local pieces = setmetatable({}, { __mode = "k" }) -- [plate frame] = our frame on it (kept for the plate's next unit)
local passPending = false
local attackHiddenNoted = false
local questMod, spotMod, fadeMod

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function Note(text)
    if PE.debugOn then PE:Debug(KEY, text) end
end

local function Game(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

local function Plain(ok, v)
    if ok and not IsSecret(v) then return v end
end

local function On(mod)
    return mod ~= nil and mod:IsEnabled()
end

local function AnyOn()
    return On(questMod) or On(spotMod) or On(fadeMod)
end

-- UnitCanAttack("player", unit) as a plain true/false; a hidden answer counts as false (logged once).
local function CanAttack(unit)
    local ok, attack = Game(UnitCanAttack, "player", unit)
    if ok and IsSecret(attack) then
        if not attackHiddenNoted then
            attackHiddenNoted = true
            Note("enemy check hidden on " .. unit .. ": no mark or fade on such plates")
        end
        return false
    end
    return Plain(ok, attack) == true
end

---------------------------------------------------------------------------
-- Plates
---------------------------------------------------------------------------

local function PlateFor(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok and type(plate) == "table" then return plate end
end

-- Debug lines that say why no plate was usable (the log only; nothing here changes what the addon does).
-- Together the first three say whether plates never reach us, reach us and are refused, or are tracked.
local skipLogged = {}      -- [unit token] = true once a refusal on it was logged this session (the game reuses tokens)
local sentLogged = false   -- the game's plate-added event reached us
local trackedLogged = false -- a plate was tracked
local noPlatesLogged = false
-- The switch whose OnEnable runs now: the core marks a module enabled only after its OnEnable returns,
-- so the first switch's own first pass would not count as on.
local enablingMod

local function CVarText(name)
    local ok, v = Game(GetCVar, name)
    if ok and v ~= nil and not IsSecret(v) then return tostring(v) end
    return "?"
end

-- Called from a switch's OnEnable, when that switch counts as on although the core marks it so only afterwards.
local function SettingsLine()
    if not PE.debugOn then return end
    Note("game settings enemies=" .. CVarText("nameplateShowEnemies") .. " all=" .. CVarText("nameplateShowAll"))
end

-- Friendly or hostile as a plain read of the unit (never of the plate frame, so a protected plate is not touched).
local function SideText(unit)
    local ok, attack = Game(UnitCanAttack, "player", unit)
    if not ok then return "unreadable" end
    if IsSecret(attack) or type(attack) ~= "boolean" then return "side unknown" end
    return attack and "hostile" or "friendly"
end

local function Live()
    return enablingMod ~= nil or AnyOn()
end

local function SkipNote(unit, why)
    if not (PE.debugOn and Live()) or skipLogged[unit] then return end
    skipLogged[unit] = true
    Note("plate skipped " .. unit .. " " .. why .. " " .. SideText(unit))
end

-- Once per session, the first time the game's plate-added event reaches us, before any check of the plate.
local function SentNote(unit)
    if sentLogged or not PE.debugOn then return end
    sentLogged = true
    Note("the game sent a plate (" .. ((type(unit) == "string" and not IsSecret(unit)) and unit or "?") .. ")")
end

-- Once per session, the first plate we look after.
local function TrackedNote(unit)
    if trackedLogged or not PE.debugOn then return end
    trackedLogged = true
    Note("first plate tracked (" .. unit .. ")")
end

-- Once per session, the first quest pass that finds no plate tracked while the game's own setting shows
-- enemy plates (no plate may be near: it says only that none was tracked so far).
local function NoPlatesNote(n)
    if n > 0 or noPlatesLogged or not (PE.debugOn and Live()) then return end
    if CVarText("nameplateShowEnemies") ~= "1" then return end
    noPlatesLogged = true
    Note("enemy plates are on in the game; none tracked yet")
end

local function Closed(frame)
    local ok, forbidden = Game(frame.IsForbidden, frame)
    if ok and forbidden == true then return "forbidden" end
    local okP, protected = Game(frame.IsProtected, frame)
    if okP and protected == true then return "protected" end
end

local function Anchor(plate)
    local uf = plate.UnitFrame
    return (type(uf) == "table" and (uf.HealthBarsContainer or uf.healthBar)) or plate
end

-- Anchors our frame on `plate` to the health bar of the plate's current UnitFrame (our own frame, so
-- this is allowed in a fight).
local function Place(f, plate)
    local anchor = Anchor(plate)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "TOPLEFT")
    f:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT")
end

-- Our frame on a plate: made on first need, then kept for that plate.
local function Piece(plate)
    local f = pieces[plate]
    if f then return f end
    f = CreateFrame("Frame", nil, plate)
    Place(f, plate)
    f:EnableMouse(false)
    f.sword = f:CreateTexture(nil, "OVERLAY")
    f.sword:SetTexture(ICON_PATH .. "slay_mono")
    f.sword:SetVertexColor(1, 0.85, 0.1)
    f.sword:SetSize(SWORD_SIZE, SWORD_SIZE)
    f.sword:SetPoint("RIGHT", f, "LEFT", -2, 0)
    f.sword:Hide()
    f.arrow = f:CreateTexture(nil, "OVERLAY")
    f.arrow:SetTexture(ICON_PATH .. "arrow")
    f.arrow:SetVertexColor(1, 0.95, 0.35)
    f.arrow:SetRotation(math.pi) -- the picture points up; this one points down at the plate
    f.arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
    f.arrow:SetPoint("BOTTOM", f, "TOP", 0, 4)
    f.arrow:Hide()
    pieces[plate] = f
    return f
end

local function SyncFrame(e)
    local f = pieces[e.plate]
    if not f then return end
    if e.questOn or e.arrowOn then f:Show() else f:Hide() end
end

local function SetAlphaOn(e, want)
    local ok, cur = Game(e.unitFrame.GetAlpha, e.unitFrame)
    cur = Plain(ok, cur)
    if type(cur) == "number" and math.abs(cur - want) < 0.001 then return end
    Game(e.unitFrame.SetAlpha, e.unitFrame, want)
end

-- Puts a plate we faded back to alpha 1. Plates we never faded are not written to.
local function Unfade(e)
    if not e.faded then return end
    e.faded = false
    if Closed(e.unitFrame) then
        Note("plate left at its alpha: it is closed to addons now")
        return
    end
    SetAlphaOn(e, 1)
end

local function Idle(e)
    return not e.questOn and not e.arrowOn and not e.faded
end

-- Everything of ours leaves the plate, and the plate leaves our list (its plate went, or a stale entry).
local function Release(unit)
    local e = entries[unit]
    if not e then return end
    entries[unit] = nil
    local f = pieces[e.plate]
    if f then
        f.sword:Hide()
        f.sword:SetAlpha(1)
        f.arrow:Hide()
    end
    e.questOn, e.arrowOn = false, false
    Unfade(e)
    SyncFrame(e)
end

-- After a switch went Off: plates no switch has a use for any more leave the list.
local function DropUnused()
    if AnyOn() then return end
    for unit, e in pairs(entries) do
        if Idle(e) then entries[unit] = nil end
    end
end

local function Track(unit)
    if type(unit) ~= "string" or IsSecret(unit) then return nil end
    local plate = PlateFor(unit)
    if not plate then return nil end
    local uf = plate.UnitFrame
    if type(uf) ~= "table" then return nil end
    local e = entries[unit]
    if e and (e.plate ~= plate or e.unitFrame ~= uf) then
        -- The game lent this unit another plate or UnitFrame without telling us it gave the old one back.
        Release(unit)
        e = nil
    end
    local f = pieces[plate]
    if f then Place(f, plate) end
    if e then return e end
    local why = Closed(plate) or Closed(uf)
    if why then
        SkipNote(unit, why)
        return nil
    end
    -- A plate serves one unit at a time: an older unit still listed on it has gone without a removal.
    for other, oe in pairs(entries) do
        if oe.plate == plate then Release(other) end
    end
    e = { plate = plate, unitFrame = uf, questOn = false, arrowOn = false, faded = false }
    entries[unit] = e
    TrackedNote(unit)
    return e
end

---------------------------------------------------------------------------
-- Quest mob marks
---------------------------------------------------------------------------

local function InInstance()
    local ok, inside = Game(IsInInstance)
    return ok and inside == true
end

local function HideSword(e)
    local f = pieces[e.plate]
    e.questOn = false
    if f then
        f.sword:Hide()
        f.sword:SetAlpha(1)
    end
    SyncFrame(e)
end

-- Settles the sword of one plate. `inside`: the player is in an instance.
local function UpdateQuest(unit, e, inside)
    if inside then return HideSword(e) end
    local okP, isPlayer = Game(UnitIsPlayer, unit)
    isPlayer = Plain(okP, isPlayer)
    if not CanAttack(unit) or isPlayer == true then return HideSword(e) end
    if not (C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest) then return HideSword(e) end
    local ok, related = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
    if not ok then return end -- no answer: the mark keeps what it had
    local f = Piece(e.plate)
    if IsSecret(related) then
        -- Never compared: the game turns the answer into the sword's alpha.
        local set = Game(f.sword.SetAlphaFromBoolean, f.sword, related, 1, 0)
        if not set then return HideSword(e) end
        f.sword:Show()
        e.questOn = true
        SyncFrame(e)
        return
    end
    if related == true then
        f.sword:SetAlpha(1)
        f.sword:Show()
        e.questOn = true
        SyncFrame(e)
    else
        HideSword(e)
    end
end

local function QuestPass()
    local inside = InInstance()
    local n = 0
    for unit, e in pairs(entries) do
        UpdateQuest(unit, e, inside)
        n = n + 1
    end
    if PE.debugOn then Note("quest pass " .. n .. " plates") end
    NoPlatesNote(n)
end

local function QueueQuestPass(mod)
    if passPending then return end
    passPending = true
    mod:After(QUEST_DELAY, function()
        passPending = false
        if On(questMod) then QuestPass() end
    end)
end

---------------------------------------------------------------------------
-- Spot your target
---------------------------------------------------------------------------

local function ApplyArrow()
    local tp = PlateFor("target")
    for _, e in pairs(entries) do
        local isTarget = tp ~= nil and e.plate == tp
        if isTarget then
            Piece(e.plate).arrow:Show()
            e.arrowOn = true
        elseif e.arrowOn then
            local f = pieces[e.plate]
            if f then f.arrow:Hide() end
            e.arrowOn = false
        end
        SyncFrame(e)
    end
end

local function HideArrows()
    for _, e in pairs(entries) do
        local f = pieces[e.plate]
        if f then f.arrow:Hide() end
        e.arrowOn = false
        SyncFrame(e)
    end
end

---------------------------------------------------------------------------
-- Fade other nameplates
---------------------------------------------------------------------------

local function ApplyFade()
    local tp = PlateFor("target")
    local fades = 0
    for unit, e in pairs(entries) do
        local fade = tp ~= nil and e.plate ~= tp and CanAttack(unit)
        local why = fade and Closed(e.unitFrame)
        if why then
            fade = false
            SkipNote(unit, why)
        end
        if fade then
            fades = fades + 1
            local okG, cur = Game(e.unitFrame.GetAlpha, e.unitFrame)
            cur = Plain(okG, cur)
            if e.faded and type(cur) == "number" and math.abs(cur - FADE) > 0.001 then
                Note("alpha reset seen on " .. unit)
            end
            e.faded = true
            SetAlphaOn(e, FADE)
        else
            Unfade(e)
        end
    end
    if PE.debugOn then Note("target plate " .. (tp and "found" or "none") .. ", faded " .. fades) end
end

---------------------------------------------------------------------------
-- Shared plate events
---------------------------------------------------------------------------

local function FirstPass(mod, fn)
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then return end
    local seen = {}
    for _, plate in ipairs(plates) do
        if not seen[plate] then
            seen[plate] = true
            local unit = rawget(plate, "unitToken")
            if unit == nil and type(plate.UnitFrame) == "table" then unit = plate.UnitFrame.unit end
            if type(unit) == "string" and Track(unit) then fn(unit) end
        end
    end
end

local function DebugAdded(unit)
    if not PE.debugOn then return end
    local quest = "n/a"
    if C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest then
        local ok, v = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit)
        quest = not ok and "error" or (IsSecret(v) and "secret" or tostring(v))
    end
    local idSecret = "n/a"
    if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret then
        local ok, v = pcall(C_Secrets.ShouldUnitIdentityBeSecret, unit)
        idSecret = not ok and "error" or (IsSecret(v) and "secret" or tostring(v))
    end
    Note("plate added " .. unit .. " quest=" .. quest .. " idSecret=" .. idSecret)
end

---------------------------------------------------------------------------
-- The three modules
---------------------------------------------------------------------------

local function StatusLine()
    local plates = 0
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, list = pcall(C_NamePlate.GetNamePlates)
        if ok and type(list) == "table" then plates = #list end
    end
    if plates > 0 then return nil end
    local okC, show = Game(GetCVar, "nameplateShowEnemies")
    if okC and show == "1" then return nil end
    return STATUS_OFF
end

-- A plate went: whichever switch hears it first takes everything of ours off it.
local function PlateRemoved(mod, _, unit)
    Release(unit)
end

local function QuestAdded(mod, _, unit)
    SentNote(unit)
    local e = Track(unit)
    if not e then return end
    DebugAdded(unit)
    UpdateQuest(unit, e, InInstance())
end

local function QuestOnEvent(mod, event, unit)
    if event == "UNIT_QUEST_LOG_CHANGED" and unit ~= "player" then return end
    QueueQuestPass(mod)
end

-- A module is not marked enabled until its OnEnable returns, and at login the others come after it: on the
-- "on" line the one switching on and every saved-On switch count as on.
local function Switches(enabling)
    local function s(mod, key)
        if enabling then return tostring(mod == enabling or On(mod) or PE:IsModuleSavedOn(key)) end
        return tostring(On(mod))
    end
    return "questMobs=" .. s(questMod, "questMarks") .. ", targetSpot=" .. s(spotMod, "spotTarget")
        .. ", fadePlates=" .. s(fadeMod, "fadePlates")
end

questMod = PE:RegisterModule({
    key = "questMarks",
    label = "Quest mob marks",
    desc = "A small yellow sword on the health bar above an enemy you need for a quest. Not in dungeons or raids.",
    order = 90,
    tweak = true,
    experimental = true,
    status = StatusLine,

    OnEnable = function(mod)
        enablingMod = mod
        mod:RegisterEvent("NAME_PLATE_UNIT_ADDED", QuestAdded)
        mod:RegisterEvent("NAME_PLATE_UNIT_REMOVED", PlateRemoved)
        mod:RegisterEvent("QUEST_LOG_UPDATE", QuestOnEvent)
        mod:RegisterEvent("UNIT_QUEST_LOG_CHANGED", QuestOnEvent)
        mod:RegisterEvent("PLAYER_ENTERING_WORLD", QuestOnEvent)
        mod:RegisterEvent("ZONE_CHANGED_NEW_AREA", QuestOnEvent)
        Note("watcher on (" .. Switches(mod) .. ")")
        SettingsLine()
        local inside = InInstance()
        FirstPass(mod, function(unit) UpdateQuest(unit, entries[unit], inside) end)
        enablingMod = nil
    end,

    OnDisable = function(mod)
        passPending = false
        for _, e in pairs(entries) do HideSword(e) end
        DropUnused()
        Note("watcher off (" .. Switches() .. ")")
    end,
})

spotMod = PE:RegisterModule({
    key = "spotTarget",
    label = "Spot your target",
    desc = "A bright arrow above your target's floating health bar, so you can find it in a crowd.",
    order = 91,
    tweak = true,
    experimental = true,
    status = StatusLine,

    OnEnable = function(mod)
        enablingMod = mod
        mod:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, _, unit)
            SentNote(unit)
            if Track(unit) then ApplyArrow() end
        end)
        mod:RegisterEvent("NAME_PLATE_UNIT_REMOVED", PlateRemoved)
        mod:RegisterEvent("PLAYER_TARGET_CHANGED", function() ApplyArrow() end)
        Note("watcher on (" .. Switches(mod) .. ")")
        SettingsLine()
        FirstPass(mod, function() end)
        ApplyArrow()
        enablingMod = nil
    end,

    OnDisable = function(mod)
        HideArrows()
        DropUnused()
        Note("watcher off (" .. Switches() .. ")")
    end,
})

fadeMod = PE:RegisterModule({
    key = "fadePlates",
    label = "Fade other nameplates",
    desc = "While you have a target, the floating health bars of other enemies fade to half strength.",
    order = 92,
    tweak = true,
    experimental = true,
    status = StatusLine,

    OnEnable = function(mod)
        enablingMod = mod
        mod:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, _, unit)
            SentNote(unit)
            if Track(unit) then ApplyFade() end
        end)
        mod:RegisterEvent("NAME_PLATE_UNIT_REMOVED", PlateRemoved)
        mod:RegisterEvent("PLAYER_TARGET_CHANGED", function() ApplyFade() end)
        Note("watcher on (" .. Switches(mod) .. ")")
        SettingsLine()
        FirstPass(mod, function() end)
        ApplyFade()
        enablingMod = nil
    end,

    OnDisable = function(mod)
        for _, e in pairs(entries) do Unfade(e) end
        DropUnused()
        Note("watcher off (" .. Switches() .. ")")
    end,
})
