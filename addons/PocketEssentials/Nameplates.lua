local ADDON_NAME, PE = ...

-- Enemy nameplates, two small tweaks (0.28.0; spec docs/superpowers/specs/2026-12-15-0.28.0-qol.md
-- section 4 and "Owner decisions" 1 and 4):
--   * "Quest mob marks" (key questMarks): a small yellow sword left of the health bar of an enemy that
--     counts for one of your active quests. The game answers this itself
--     (C_QuestLog.UnitIsRelatedToActiveQuest, QuestLogDocumentation.lua:1287), so it works in a fight,
--     where the npc id from the unit's GUID is often hidden. Open world only: inside an instance
--     (IsInInstance) there are no marks.
--   * "Spot your target" (key spotTarget): a bright arrow above the plate of your locked target.
--
-- 0.31.0 (§3, spec docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md):
--   * A protected plate is tracked. On this client every nameplate is protected (restriction probe,
--     exp.plates: "protected=yes explicit=yes"), and until now such a plate was skipped, so neither row
--     ever drew anything. Protected only stops SetPoint and SetParent on the game's own frame in a fight,
--     and we call neither. Only a forbidden plate is skipped (one whose forbidden state cannot be read
--     counts as forbidden).
--   * The anchor to the game's health bar is set in pcall. When the game refuses it, our frame is
--     anchored to the plate itself; the log says once per session which one was used.
--   * "Fade other nameplates" is gone: a write of the plate's alpha in a fight had no effect in the
--     probe's trial, and the game's own target-alpha settings are not in this client's source. Its
--     saved switch is dropped at load (Core.lua).
--
-- What it touches: both are Off until switched on, and while both are Off nothing is registered,
-- made or called. The marks are frames of our own, one per game plate, children of the plate and
-- anchored to the health bar of the plate's current UnitFrame. The game lends a plate a UnitFrame from a
-- pool on every NAME_PLATE_UNIT_ADDED (Blizzard_NamePlateBase.lua:17-27, Blizzard_NamePlates.lua:158-181),
-- so our frame is anchored again each time a plate is looked at. Nothing is ever written into a Blizzard
-- table, and nothing of the game's is moved, shown, hidden or faded: every SetPoint, SetAlpha, Show and
-- Hide here is on a frame or texture of our own. A game frame is only read (IsForbidden and the fields
-- UnitFrame, HealthBarsContainer, healthBar) and named as the anchor of our frame.
-- The two switches share one list of plates; a plate leaves it when its plate goes, or when no switch
-- still has a use for it, whatever order the switches run in.
-- The target is found by asking for the "target" plate and comparing plate frames, never with
-- UnitIsUnit (secret when units are compared in a fight). A secret quest answer is handed straight to
-- SetAlphaFromBoolean (AllowedWhenTainted) and never compared; when the game does not take it, or there
-- is no answer, no sword shows. A hidden UnitCanAttack answer (not marked as hidden in
-- UnitDocumentation.lua:763) means "not known to be an enemy": no sword there.
-- Blizzard's own soft-target icon and selected border stay as they are.
--
-- Debug lines are under "nameplates". Unverified on the device: that the sword and the arrow show on a
-- protected plate, in a fight and out of one, and which anchor the game takes.

local KEY = "nameplates"
local ICON_PATH = "Interface\\AddOns\\PocketEssentials\\Icons\\"
local QUEST_DELAY = 0.2     -- quest events are bundled into one pass this much later
local SWORD_SIZE = 14
local ARROW_SIZE = 22
local STATUS_OFF = "Turn on enemy nameplates (the health bars above enemies) in the game's options."

local entries = {}          -- [unit] = { plate, unitFrame, questOn, arrowOn } for every plate we look after
local pieces = setmetatable({}, { __mode = "k" }) -- [plate frame] = our frame on it (kept for the plate's next unit)
local passPending = false
-- 0.33.1: the plate-added event being handled, for the second switch that hears it (TrackOnce):
-- .unit, .at (the game's clock), .by (the switch that tracked), .e (its answer, false: none).
local heard = {}
local attackHiddenNoted = false
local questMod, spotMod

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
    return On(questMod) or On(spotMod)
end

-- UnitCanAttack("player", unit) as a plain true/false; a hidden answer counts as false (logged once).
local function CanAttack(unit)
    local ok, attack = Game(UnitCanAttack, "player", unit)
    if ok and IsSecret(attack) then
        if not attackHiddenNoted then
            attackHiddenNoted = true
            Note("enemy check hidden on " .. unit .. ": no mark on such plates")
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

-- Friendly or hostile as a plain read of the unit (never of the plate frame).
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

-- 0.31.0 (§3): why a frame is closed to addons, or nil. Only forbidden counts; a protected plate is used
-- like any other. A forbidden state that cannot be read (the read raises, or the answer is hidden or
-- not true/false) counts as closed.
local function Closed(frame)
    local ok, forbidden = Game(frame.IsForbidden, frame)
    if not ok or IsSecret(forbidden) or type(forbidden) ~= "boolean" then return "forbidden state unreadable" end
    if forbidden then return "forbidden" end
end

local function Anchor(plate)
    local uf = plate.UnitFrame
    return (type(uf) == "table" and (uf.HealthBarsContainer or uf.healthBar)) or plate
end

-- Both corners of our frame on `anchor`, in pcall. True when the game took both points (a refusal can
-- raise, or return with no point set).
-- 0.31.0 (review): when it did not, the second answer says why in at most 100 letters: the game's own
-- error text on one line, or "no error, 0 points set" when nothing raised.
local function Pin(f, anchor)
    f:ClearAllPoints()
    local ok, err = pcall(f.SetPoint, f, "TOPLEFT", anchor, "TOPLEFT")
    if ok then ok, err = pcall(f.SetPoint, f, "BOTTOMRIGHT", anchor, "BOTTOMRIGHT") end
    if not ok then
        local why = (IsSecret(err) and "hidden error text") or (type(err) == "string" and err) or tostring(err)
        why = why:gsub("%s+", " ")
        if #why > 100 then why = why:sub(1, 100) end
        return false, why
    end
    local okN, n = pcall(f.GetNumPoints, f)
    if okN and not IsSecret(n) and n == 2 then return true end
    return false, "no error, " .. ((okN and not IsSecret(n) and type(n) == "number") and tostring(n) or "?") .. " points set"
end

local anchorLogged = {}    -- [text] = true once that anchor was logged this session

-- 0.31.0 (review): `why` (Pin's reason) is added to the line; the once-a-session rule goes by `text`
-- alone, so two reasons for the same fallback write one line.
local function AnchorNote(text, why)
    if anchorLogged[text] or not PE.debugOn then return end
    anchorLogged[text] = true
    Note(why and (text .. ": " .. why) or text)
end

-- 0.31.0 (§3): anchors our frame on `plate` to the health bar of the plate's current UnitFrame. The
-- game can refuse an anchor to one of its restricted regions: then our frame goes on the plate
-- itself, which is its parent. Only our own frame is placed; nothing of the game's is moved.
local function Place(f, plate)
    local anchor = Anchor(plate)
    local barWhy
    if anchor ~= plate then
        local pinned, why = Pin(f, anchor)
        if pinned then
            AnchorNote("marks anchored to the health bar")
            return
        end
        barWhy = why
    end
    local pinned, why = Pin(f, plate)
    if pinned then
        if anchor ~= plate then
            AnchorNote("marks anchored to the plate: the health bar refused the anchor", barWhy)
        else
            AnchorNote("marks anchored to the plate: it has no health bar to read")
        end
        return
    end
    pcall(f.ClearAllPoints, f)
    AnchorNote("marks not anchored: the plate refused the anchor too", why)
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

local function Idle(e)
    return not e.questOn and not e.arrowOn
end

-- Everything of ours leaves the plate, and the plate leaves our list (its plate went, or a stale entry).
local function Release(unit)
    heard.by = nil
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
    -- 0.31.0 (§3): only a forbidden plate is skipped; a protected one is tracked.
    local why = Closed(plate) or Closed(uf)
    if why then
        SkipNote(unit, why)
        return nil
    end
    -- A plate serves one unit at a time: an older unit still listed on it has gone without a removal.
    for other, oe in pairs(entries) do
        if oe.plate == plate then Release(other) end
    end
    e = { plate = plate, unitFrame = uf, questOn = false, arrowOn = false }
    entries[unit] = e
    TrackedNote(unit)
    return e
end

-- 0.33.1: both switches hear the same plate-added event. The second one to hear it takes the
-- first one's answer instead of tracking the plate again: same unit, same frame of the game
-- (its clock stands still within a frame), the other switch, and nothing released in between.
local function TrackOnce(mod, unit)
    if type(unit) ~= "string" or IsSecret(unit) then return Track(unit) end
    local now = type(GetTime) == "function" and GetTime() or nil
    if IsSecret(now) or type(now) ~= "number" then now = nil end
    if now and heard.by ~= nil and heard.by ~= mod and heard.at == now and heard.unit == unit then
        local e = heard.e
        heard.by = nil
        if e == false then return nil end
        if entries[unit] == e then return e end
    end
    local e = Track(unit)
    heard.unit, heard.at, heard.by, heard.e = unit, now, now and mod or nil, e or false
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
-- 0.33.1: `asked`: the log line of a new plate (DebugAdded) asked the game's quest question a
-- moment ago in the same event; its answer (ok, related) is used and the game is not asked twice.
-- Our frame on the plate is made when the answer is yes or hidden, not before.
local function UpdateQuest(unit, e, inside, asked, ok, related)
    if inside then return HideSword(e) end
    local okP, isPlayer = Game(UnitIsPlayer, unit)
    isPlayer = Plain(okP, isPlayer)
    if not CanAttack(unit) or isPlayer == true then return HideSword(e) end
    if not (C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest) then return HideSword(e) end
    if not asked then ok, related = pcall(C_QuestLog.UnitIsRelatedToActiveQuest, unit) end
    if not ok then return end -- no answer: the mark keeps what it had
    if IsSecret(related) then
        local f = Piece(e.plate)
        -- Never compared: the game turns the answer into the sword's alpha.
        local set = Game(f.sword.SetAlphaFromBoolean, f.sword, related, 1, 0)
        if not set then return HideSword(e) end
        f.sword:Show()
        e.questOn = true
        SyncFrame(e)
        return
    end
    if related == true then
        local f = Piece(e.plate)
        f.sword:SetAlpha(1)
        f.sword:Show()
        e.questOn = true
        SyncFrame(e)
    else
        HideSword(e)
    end
end

local function QuestPass()
    local n = 0
    -- 0.33.1: with no plate tracked the game is asked nothing.
    if next(entries) ~= nil then
        local inside = InInstance()
        for unit, e in pairs(entries) do
            UpdateQuest(unit, e, inside)
            n = n + 1
        end
    end
    -- 0.31.0 (§7): only when "any plates" changes, not after every pass.
    if PE.debugOn and PE:DebugNews("plates.pass", n > 0) then Note("quest pass " .. n .. " plates") end
    NoPlatesNote(n)
end

-- 0.33.1: one function for every pass (no new one made per pass).
local function PassDue()
    passPending = false
    if On(questMod) then QuestPass() end
end

local function QueueQuestPass(mod)
    if passPending then return end
    passPending = true
    mod:After(QUEST_DELAY, PassDue)
end

---------------------------------------------------------------------------
-- Spot your target
---------------------------------------------------------------------------

-- The arrow of one plate; `tp` is the target's plate (nil: no target, or its plate is not up).
local function ArrowOf(e, tp)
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

-- Every plate (a change of target), or with `only` just that one (0.33.1: a plate that came up
-- is compared with the target's plate; the others were settled when the target last changed).
local function ApplyArrow(only)
    local tp = PlateFor("target")
    if only and not (tp ~= nil and only.plate == tp) then
        ArrowOf(only, tp)
    else
        -- Also when the plate that came up IS the target's: every other plate is settled again,
        -- so an arrow cannot stay on a plate the game moved the target away from without saying so.
        for _, e in pairs(entries) do ArrowOf(e, tp) end
    end
    -- 0.31.0 (§3): the line the fade's pass wrote, without its fade count.
    -- 0.31.0 (§6): only when the answer differs from the last one written this session.
    if PE.debugOn and PE:DebugNews("plates.target", tp ~= nil) then Note("target plate " .. (tp and "found" or "none")) end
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

-- 0.31.0 (§7): plates are really tracked now, so this line would be written for every plate that comes
-- up. With the log off it does nothing. With it on, each of the two answers becomes a small number
-- (no text is built), and the line is written only when the pair differs from the last plate's.
local ANSWER_TEXT = { "n/a", "error", "secret", "true", "false" }

-- 1 no such call, 2 the call failed, 3 a hidden value, 4 true, 5 false, 6 anything else (given back too).
local function Code(ok, v)
    if not ok then return 2 end
    if IsSecret(v) then return 3 end
    if v == true then return 4 end
    if v == false then return 5 end
    return 6, v
end

local function Answer(fn, unit)
    if type(fn) ~= "function" then return 1 end
    return Code(pcall(fn, unit))
end

-- 0.33.1: returns asked, ok, related: whether the game's quest question was asked here, and its
-- raw answer, for UpdateQuest in the same event (so the game is asked once, not twice).
local function DebugAdded(unit)
    if not PE.debugOn then return false end
    local fn = C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest
    local asked, ok, related = false, nil, nil
    local quest, questOther = 1, nil
    if type(fn) == "function" then
        asked = true
        ok, related = pcall(fn, unit)
        quest, questOther = Code(ok, related)
    end
    local id, idOther = Answer(C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret, unit)
    if PE:DebugNews("plates.added", quest * 8 + id) then
        Note("plate added " .. unit .. " quest=" .. (ANSWER_TEXT[quest] or tostring(questOther))
            .. " idSecret=" .. (ANSWER_TEXT[id] or tostring(idOther)))
    end
    return asked, ok, related
end

---------------------------------------------------------------------------
-- The two modules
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
    local e = TrackOnce(mod, unit)
    if not e then return end
    local asked, ok, related = DebugAdded(unit)
    UpdateQuest(unit, e, InInstance(), asked, ok, related)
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
        heard.by = nil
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
        heard.by = nil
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
        heard.by = nil
        enablingMod = mod
        mod:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, _, unit)
            SentNote(unit)
            local e = TrackOnce(mod, unit)
            if e then ApplyArrow(e) end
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
        heard.by = nil
        HideArrows()
        DropUnused()
        Note("watcher off (" .. Switches() .. ")")
    end,
})
