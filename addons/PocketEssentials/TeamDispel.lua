local ADDON_NAME, PE = ...

-- Show what you can dispel (0.32.0, option teamDispel "Show what you can dispel"; spec
-- docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md, §3): a teammate's box takes
-- the colour of a harmful effect this character can remove (an edge 2 wide and a light wash),
-- with a small sign for its kind in the top right corner.
--
--   PE.TeamDispel.Sync(why) called by TeamBoxes.lua after a start, a stop, a placing and a group
--                           change (why is "group" then), and by the option's row: starts or
--                           stops with the option and the boxes, and reads every teammate again.
--   PE.TeamDispel.Status()  want, mode, why: the option is On and the boxes run; who draws
--                           ("game", "ours", or nil while nothing is made yet); and, when the
--                           game's box was refused, why (the self-check, Checks.lua).
--
-- It is part of Controller layout (error key "ctrlLayout"; debug lines under "party", each
-- starting "dispel:") and sits on the teammate boxes (TeamBoxes.lua). With the option Off since
-- login nothing is made and no event is held; nothing ticks (the one OnUpdate is set only while
-- a read waits for the next frame).
--
-- Two ways, in this order:
--   1. Drawn by the game, so it holds in fights: one aura box of the game's own
--      (CustomAuraContainerTemplate) for each teammate box, as SlimMarks.lua has for your debuffs.
--      Its one group asks for "HARMFUL|RAID", which is what the game's own party frames ask for:
--      harmful effects this character can remove. The group's one aura button is as large as
--      the teammate box and carries six textures of its own that the game shows, hides and
--      colours by the effect's kind (AddDispelTypeTexture): four white edges and a white wash,
--      style PreserveAsset (the game tints them), and the corner sign, style Icon (the game sets
--      the picture). The button takes no taps and shows no tooltip; no icon, count or time.
--      Made once, out of a fight. Where a box sits is one constant, Dispel.ON_BOX: a child of
--      its teammate box (it moves, hides and fades with the box), or, should the device say
--      that this makes the box protected, on UIParent at the box's spot.
--      0.32.1: the game's box hears UNIT_AURA for its unit and nothing else, so after a group
--      change it would keep the sign of the teammate who stood behind "party1" before until an
--      aura of the new one changes. At a group change each box is asked to draw again
--      (UpdateAllAuras, as the game's own party frames do for theirs), in a fight too.
--   2. Our own read, for the log and as the fallback: UNIT_AURA for party1 to party4 marks a
--      teammate as changed, and each changed teammate is read once on the next frame
--      (C_UnitAuras.GetAuraDataByIndex(unit, 1, "HARMFUL|RAID") in pcall; 0.32.1: only in a
--      party, and only a teammate who is there, UnitExists). It draws, on a plain
--      frame of ours over the box, only when the game's box could not be made. A read the game
--      refuses or hides in a fight clears that box's sign (a sign left behind costs a healer a
--      wasted dispel; a missing one is what he has without this option), and that teammate is
--      not read again until the fight ends.
--
-- A value the game hides is tested with IsSecret before anything is compared, and is never
-- printed.
--
-- Where the facts come from (paths under Interface/AddOns/ of the forever branch, build
-- 1.60.1.71091; A/ = Blizzard_AuraContainer/, DOC/ = Blizzard_APIDocumentationGenerated/):
--   * The aura box: SlimMarks.lua's header gives the lines (AddAuraGroup
--     A/Blizzard_CustomAuraContainer.lua:286-328, the buttons' batches, initializeFrame, and that
--     a button is closed to addons afterwards while auras are secret).
--   * IsMouseEnabled(): DOC/SimpleScriptRegionAPIDocumentation.lua:467, a read.
--   * AddDispelTypeTexture(texture, options): A/Blizzard_CustomAuraButton.lua:112-125; the
--     texture must lie under the button. The styles: DOC/AuraContainerSharedDocumentation.lua:18-29;
--     what each does: A/Blizzard_CustomAuraButton.lua:519-540 (Icon: AuraUtil.SetAuraDispelTypeIcon
--     and a white tint; PreserveAsset: AuraUtil.SetAuraBorderColor, a tint in the kind's colour).
--     Shown only for an effect that has a kind (showWithoutDispelType is false when not given,
--     DOC/AuraContainerUtilDocumentation.lua:289-301).
--   * UpdateAllAuras: A/Blizzard_ManagedAuraContainer.lua:63-65, one line: it marks the box
--     dirty for a full rebuild (Blizzard_SharedXML/MixinUtil.lua:397, two fields of the box's
--     own), and the box rebuilds in its next OnUpdate while it shows. It moves, shows and hides
--     nothing itself, so a fight does not refuse it; SlimMarks.lua calls it in fights for the
--     pet's box. The game's own frames ask at a member change
--     (Blizzard_UnitFrame/Mainline/PartyMemberFrame.lua:481) and a target change
--     (TargetFrame.lua:593-596).
--   * "HARMFUL|RAID": Blizzard_UnitFrame/Shared/PartyMemberFrame.lua:143; "RAID" means harmful
--     effects the player can dispel (Blizzard_FrameXMLUtil/AuraUtil.lua:275).
--   * Our own drawing: AuraUtil.GetAuraBorderColor(dispelName) (AuraUtil.lua:609-612) and the
--     four pictures, the atlases RaidFrame-Icon-DebuffMagic, -DebuffCurse, -DebuffDisease and
--     -DebuffPoison (AuraUtil.lua:5-8). The aura's field dispelName is read by the game's own
--     Lua (A/Blizzard_CustomAuraButton.lua:524); it is not in the generated documentation.
-- Not proven off the device (docs/ARCHITECTURE.md, Unverified API): that a white texture tinted
-- by the game gives the wash, that the four pictures draw, that a teammate box with an aura box
-- on it stays ours to show and hide in a fight, and what "HARMFUL|RAID" answers for a party unit
-- in a fight.

local type, ipairs, pcall, tostring, unpack = type, ipairs, pcall, tostring, unpack

local Dispel = {}
PE.TeamDispel = Dispel

local KEY = "ctrlLayout"             -- the error key: part of Controller layout
local LOG = "party"                  -- the debug lines' key, as the teammate boxes'
local WISH = "ctrlLayout:teamDispel" -- the one wish that waits for a fight's end
local OPTION = "teamDispel"
local GROUP = "peDispel"
local FILTER = "HARMFUL|RAID"
local EDGE = 2      -- the coloured edge, in units
local SIGN = 14     -- the corner sign, in units
local WASH = 0.25   -- the wash over the box
local ABOVE = 5     -- frame levels above the box: over its fills and its tap guard, under the tap buttons
local ERROR_LEN = 120

-- The one constant for where the game's aura box sits: true, a child of its teammate box; false,
-- on UIParent at the box's spot (then placed, and switched off in a raid, out of a fight).
Dispel.ON_BOX = true

local UNITS = { "party1", "party2", "party3", "party4" }
local INDEX = { party1 = 1, party2 = 2, party3 = 3, party4 = 4 }
-- Our own drawing: each kind's colour when the game gives none, its picture and its word in the log.
local LOOK = {
    Magic = { 0.2, 0.6, 1.0, atlas = "RaidFrame-Icon-DebuffMagic", word = "magic" },
    Curse = { 0.6, 0.0, 1.0, atlas = "RaidFrame-Icon-DebuffCurse", word = "curse" },
    Poison = { 0.0, 0.6, 0.0, atlas = "RaidFrame-Icon-DebuffPoison", word = "poison" },
    Disease = { 0.6, 0.4, 0.0, atlas = "RaidFrame-Icon-DebuffDisease", word = "disease" },
}
local OTHER = { 0.8, 0.0, 0.0 } -- a kind that is none of the four
local KINDS = { "Magic", "Curse", "Poison", "Disease" }
-- An edge: its two corners, and whether it lies flat.
local EDGES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
    { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }
local WAITS = { made = "the game's boxes are made then", on = "the signs start then", off = "the signs stop then",
    moved = "the signs move then" }

local running = false  -- the option is On and the boxes run: the event is held
local listener, later  -- our event frame; the frame for the one OnUpdate
local waiting = false  -- a read waits for the next frame
local dirty = {}       -- [i] = true: teammate i is read on the next frame
local stopped = {}     -- [unit] = true: its read was refused or hidden in this fight; not read again until it ends
local seen = {}        -- [i] = the kind last read plain for teammate i, or nil
local counts = { Magic = 0, Curse = 0, Poison = 0, Disease = 0 } -- signs this session, plain reads only
local counted = false  -- a plain sign was read since the last tally line
local ours = {}        -- [i] = { frame, edges, wash, sign }: our own drawing over box i (the fallback)
-- 0.35.0 (1.5, review): sizes[i] = { w, h }, the size box i's aura buttons were given last: each box
-- its own, as a box lifted over the game's timer icons can be shorter than the others.
local game = { made = false, refused = nil, frames = {}, buttons = {}, spots = {}, sizes = {}, on = nil, said = false,
    mouseSaid = false }
local waitSaid
local logged = {}
-- 0.33.1: [teammate * 16 + result * 2 + fight] = true once that read's line went to Once, so its
-- text is built once a session and not at every read (Once writes each text once anyway).
local readSaid = {}
local RESULT_CODE = { none = 1, refused = 2, hidden = 3, plain = 4 }

-- Read only, for the offline tests and for looking around in /dump.
Dispel.view = { game = game, ours = ours, seen = seen, counts = counts }

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- True for a plain nil (a hidden value is never compared, not even with nil).
local function Nothing(v)
    return not IsSecret(v) and v == nil
end

local function PlainNumber(v)
    return not IsSecret(v) and type(v) == "number"
end

local function Note(text)
    if PE.debugOn then PE:Debug(LOG, "dispel: " .. text) end
end

local function Once(text)
    if logged[text] then return end
    logged[text] = true
    Note(text)
end

-- An error's text for the log: without the file and line it was raised at, and not too long.
local function Short(err)
    local text = tostring(err):gsub("^.-%.lua:%d+: ", "")
    if #text > ERROR_LEN then text = text:sub(1, ERROR_LEN) .. "..." end
    return text
end

-- The option: On only when saved 1 (the layout's options, or the saved file before they load).
local function OptionOn()
    local layout = PE.ControllerLayout
    local o = type(layout) == "table" and layout.opts or nil
    if type(o) ~= "table" then
        local db = PE.db
        o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout or nil
    end
    return type(o) == "table" and o[OPTION] == 1
end

-- One function of the teammate boxes (looked up when asked), or nothing.
local function Team(name, ...)
    local team = PE.TeamBoxes
    local fn = type(team) == "table" and team[name] or nil
    if type(fn) ~= "function" then return nil end
    return fn(...)
end

local function Where()
    return PE:InCombat() and "in a fight" or "out of one"
end

---------------------------------------------------------------------------
-- 1. Drawn by the game
---------------------------------------------------------------------------

-- A setting of an aura button the game refused: the first one said, never swallowed.
local function Said(ok, err)
    if not ok and not game.said then
        game.said = true
        Note("a button setting was refused: " .. Short(err))
    end
    return ok
end

-- The two styles, or nothing when this client has not got them.
local function Styles()
    local e = type(Enum) == "table" and Enum.CustomAuraButtonDispelTypeTextureStyle or nil
    if type(e) ~= "table" then return nil end
    local keep, icon = e.PreserveAsset, e.Icon
    if keep == nil or icon == nil then return nil end
    return keep, icon
end

-- 0.32.1: what the first aura button answers about the mouse after EnableMouse(false), said once
-- a session: a sign that takes taps would lie between the finger and the teammate box. In
-- pcall; a hidden answer is tested first and never compared or printed.
local function MouseSaid(b)
    if game.mouseSaid then return end
    game.mouseSaid = true
    local ok, on = pcall(b.IsMouseEnabled, b)
    local read
    if not ok then
        read = "the read was refused: " .. Short(on)
    elseif IsSecret(on) then
        read = "hidden"
    elseif on == false then
        Note("the sign takes no taps")
        return
    else
        read = tostring(on)
    end
    Note("the sign may take taps: " .. read)
end

-- One aura button, set up once as the game makes it: as large as the teammate box, four white
-- edges and a white wash the game tints, the corner sign the game sets the picture of; no icon,
-- count or time; no click to cancel, no tooltip in a fight, and no taps.
local function StyleButton(b, list, i)
    list[#list + 1] = b
    local keep, icon = Styles()
    local size = game.sizes[i]
    Said(pcall(b.SetSize, b, size[1], size[2]))
    for _, e in ipairs(EDGES) do
        local t = b:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 1, 1, 1)
        t:SetPoint(e[1], b, e[1], 0, 0)
        t:SetPoint(e[2], b, e[2], 0, 0)
        if e[3] then t:SetHeight(EDGE) else t:SetWidth(EDGE) end
        Said(pcall(b.AddDispelTypeTexture, b, t, { style = keep }))
    end
    local wash = b:CreateTexture(nil, "ARTWORK")
    wash:SetAllPoints(b)
    wash:SetColorTexture(1, 1, 1, WASH)
    Said(pcall(b.AddDispelTypeTexture, b, wash, { style = keep }))
    local sign = b:CreateTexture(nil, "OVERLAY")
    sign:SetSize(SIGN, SIGN)
    sign:SetPoint("TOPRIGHT", b, "TOPRIGHT", -EDGE, -EDGE)
    Said(pcall(b.AddDispelTypeTexture, b, sign, { style = icon }))
    Said(pcall(b.SetCancelAuraButtons, b, nil))
    Said(pcall(b.SetHideTooltipInCombat, b, true))
    if not PE:InCombat() then Said(pcall(b.EnableMouse, b, false)) end
    MouseSaid(b)
end

-- Where box i's aura box goes: on the teammate box, or on UIParent at the box's spot.
local function Anchor(f, i, l, bottom)
    f:ClearAllPoints()
    if Dispel.ON_BOX then
        f:SetPoint("BOTTOMLEFT", Team("Frame", i), "BOTTOMLEFT", 0, 0)
    else
        f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, bottom)
    end
    game.spots[i] = { l, bottom }
end

local function MakeOne(i)
    local box = Team("Frame", i)
    local l, bottom, w, h, level = Team("Spot", i)
    if type(box) ~= "table" or not l then error("no teammate box " .. i, 0) end
    game.sizes[i] = { w, h }
    local f = CreateFrame("AuraContainer", nil, Dispel.ON_BOX and box or UIParent, "CustomAuraContainerTemplate")
    game.frames[i] = f
    game.buttons[i] = {}
    local list = game.buttons[i]
    f:SetEditModePreviewEnabled(false)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(level + ABOVE)
    Anchor(f, i, l, bottom)
    f:SetFlowLayoutAnchorPoint("BOTTOMLEFT")
    f:SetUnit(UNITS[i])
    f:AddAuraGroup(GROUP, FILTER, {
        maxFrameCount = 1,
        layout = { elementSpacing = 0, lineSpacing = 0, elementWidth = w, elementHeight = h },
        initializeFrame = PE:Wrap(KEY, function(b) StyleButton(b, list, i) end),
    })
end

-- The four aura boxes, made once, out of a fight; false when the game refused (said once, and
-- from then on our own read draws).
local function MakeAll()
    local _, _, w = Team("Spot", 1)
    local ok, err = Styles() ~= nil, "this client has no dispel type texture styles"
    if ok and not w then ok, err = false, "the teammate boxes have no spot" end
    if ok then
        for i = 1, #UNITS do
            ok, err = pcall(MakeOne, i)
            if not ok then break end
        end
    end
    if not ok then
        game.refused = Short(err)
        for _, f in ipairs(game.frames) do pcall(f.Hide, f) end
        Note("the game's box refused: " .. game.refused .. ", drawn by us")
        return false
    end
    game.made, game.on = true, true
    Note("drawn by the game")
    return true
end

-- Whether the game's boxes should draw now.
local function GameWanted()
    return running and (Dispel.ON_BOX or Team("Group") ~= "raid")
end

-- What would change on the game's boxes now, or nil: "made", "on", "off" or "moved".
local function GamePending()
    if game.refused then return nil end
    if not game.made then return running and "made" or nil end
    local want = GameWanted()
    if game.on ~= want then return want and "on" or "off" end
    if want then
        for i = 1, #UNITS do
            local l, bottom, w, h = Team("Spot", i)
            local at, size = game.spots[i], game.sizes[i]
            if l and (w ~= size[1] or h ~= size[2] or (not Dispel.ON_BOX and (at[1] ~= l or at[2] ~= bottom))) then
                return "moved"
            end
        end
    end
    return nil
end

local ClearOurs -- below

-- Everything that makes, switches, sizes or places a box of the game's. Out of a fight only:
-- GameWish hands it to PE:RunOutOfCombat.
local function GameSync()
    waitSaid = nil
    if PE:InCombat() or game.refused then return end
    if not game.made then
        if not running then return end
        if not MakeAll() then return end
    end
    local want = GameWanted()
    if game.on ~= want then
        game.on = want
        for _, f in ipairs(game.frames) do Said(pcall(f.SetAuraGroupEnabled, f, GROUP, want)) end
        Note(want and "the game's boxes on" or "the game's boxes off")
    end
    if not want then return end
    for i, f in ipairs(game.frames) do
        local l, bottom, w, h = Team("Spot", i)
        if l then
            local at = game.spots[i]
            if not Dispel.ON_BOX and (at[1] ~= l or at[2] ~= bottom) then Said(pcall(Anchor, f, i, l, bottom)) end
            local size = game.sizes[i]
            if w ~= size[1] or h ~= size[2] then
                game.sizes[i] = { w, h }
                for _, b in ipairs(game.buttons[i]) do Said(pcall(b.SetSize, b, w, h)) end
                Said(pcall(f.SetAuraGroupLayout, f, GROUP,
                    { elementSpacing = 0, lineSpacing = 0, elementWidth = w, elementHeight = h }))
            end
        end
    end
end

-- 0.32.1: at a group change every box of the game's is asked to draw its unit again, in a fight
-- too (the call only marks the box dirty). A refusal is said once, never swallowed.
local function GameAgain()
    if not (running and game.made and game.on) then return end
    for _, f in ipairs(game.frames) do
        local ok, err = pcall(f.UpdateAllAuras, f)
        if not ok then Once("the game's boxes could not be asked to draw again: " .. Short(err)) end
    end
end

local function GameWish()
    local what = GamePending()
    if not what then return end
    if PE:InCombat() and waitSaid ~= what then
        waitSaid = what
        Note("waits for the fight to end (" .. WAITS[what] .. ")")
    end
    PE:RunOutOfCombat(WISH, GameSync)
end

---------------------------------------------------------------------------
-- 2. Our own read, and our own drawing when the game's box was refused
---------------------------------------------------------------------------

-- Our drawing over box i: a plain frame of ours on the box, with the edges, the wash and the sign.
local function OursFor(i)
    if ours[i] then return ours[i] end
    local box = Team("Frame", i)
    if type(box) ~= "table" then return nil end
    local f = CreateFrame("Frame", nil, box)
    f:SetAllPoints(box)
    f:SetFrameLevel(box:GetFrameLevel() + ABOVE)
    f:Hide()
    local o = { frame = f, edges = {} }
    for n, e in ipairs(EDGES) do
        local t = f:CreateTexture(nil, "OVERLAY")
        t:SetPoint(e[1], f, e[1], 0, 0)
        t:SetPoint(e[2], f, e[2], 0, 0)
        if e[3] then t:SetHeight(EDGE) else t:SetWidth(EDGE) end
        o.edges[n] = t
    end
    o.wash = f:CreateTexture(nil, "ARTWORK")
    o.wash:SetAllPoints(f)
    o.sign = f:CreateTexture(nil, "OVERLAY")
    o.sign:SetSize(SIGN, SIGN)
    o.sign:SetPoint("TOPRIGHT", f, "TOPRIGHT", -EDGE, -EDGE)
    ours[i] = o
    return o
end

-- The kind's colour: the game's (AuraUtil.GetAuraBorderColor), else our own.
local function ColourOf(kind)
    local util = AuraUtil
    local fn = type(util) == "table" and util.GetAuraBorderColor or nil
    if type(fn) == "function" then
        local ok, colour = pcall(fn, kind)
        if ok and not IsSecret(colour) and type(colour) == "table" and type(colour.GetRGB) == "function" then
            local got, r, g, b = pcall(colour.GetRGB, colour)
            if got and PlainNumber(r) and PlainNumber(g) and PlainNumber(b) then return r, g, b end
        end
        Once("the game gave no colour for a kind: ours is used")
    else
        Once("this client has no AuraUtil.GetAuraBorderColor: our own colours are used")
    end
    local c = LOOK[kind] or OTHER
    return c[1], c[2], c[3]
end

-- Box i drawn by us for `kind` (a plain string), or cleared for nil.
local function Draw(i, kind)
    if kind == nil then
        if ours[i] then ours[i].frame:Hide() end
        return
    end
    local o = OursFor(i)
    if not o then return end
    local r, g, b = ColourOf(kind)
    for _, t in ipairs(o.edges) do t:SetColorTexture(r, g, b, 1) end
    o.wash:SetColorTexture(r, g, b, WASH)
    local look = LOOK[kind]
    if look and pcall(o.sign.SetAtlas, o.sign, look.atlas) then o.sign:Show() else o.sign:Hide() end
    o.frame:Show()
end

ClearOurs = function()
    for i = 1, #UNITS do
        seen[i] = nil
        if ours[i] then ours[i].frame:Hide() end
    end
end

-- Teammate i shows `kind` now (a plain string, or nil for none). Counted when a sign appears;
-- drawn by us only when the game's box was refused.
local function Show(i, kind)
    if seen[i] == kind then return end
    seen[i] = kind
    Team("DispelRedrawn", i) -- 0.35.0: the boxes count it for their target log line (spec 1.4)
    if kind ~= nil and counts[kind] ~= nil then
        counts[kind] = counts[kind] + 1
        counted = true
    end
    if game.refused then Draw(i, kind) end
end

-- 0.32.1: false only when the game says plainly that this unit is not there. No answer, a
-- refused one or a hidden one: not known, and the read is made as before.
local function Gone(who)
    local fn = UnitExists
    if type(fn) ~= "function" then return false end
    local ok, there = pcall(fn, who)
    if not ok or IsSecret(there) then return false end
    return there == false
end

-- One read of teammate i: the first harmful effect this character can remove.
-- 0.32.1: only where it can matter. Not in a party (in a raid the boxes are hidden; alone there
-- is nobody) and for a place nobody stands in, nothing is read and no line is written; what was
-- seen there goes.
local function Read(i)
    local who = UNITS[i] -- a plain name of ours
    if Team("Group") ~= "party" or Gone(who) then
        Show(i, nil)
        return
    end
    if stopped[who] then return end
    local api = C_UnitAuras
    local get = type(api) == "table" and api.GetAuraDataByIndex or nil
    if type(get) ~= "function" then
        Once("this client has no C_UnitAuras.GetAuraDataByIndex: nothing is read")
        return
    end
    local fight = PE:InCombat()
    local ok, aura = pcall(get, who, 1, FILTER)
    local result, kind = "none", nil
    if not ok then
        result = "refused"
        Once("the read's error: " .. Short(aura))
    elseif Nothing(aura) then
        result = "none"
    elseif IsSecret(aura) or type(aura) ~= "table" then
        result = "hidden"
    else
        local name = aura.dispelName
        if IsSecret(name) then
            result = "hidden"
        elseif type(name) == "string" and name ~= "" then
            result, kind = "plain", name
        end
    end
    local code = i * 16 + RESULT_CODE[result] * 2 + (fight and 1 or 0)
    if not readSaid[code] then
        readSaid[code] = true
        Once(who .. " read " .. result .. ", " .. (fight and "in a fight" or "out of one"))
    end
    -- Refused or hidden in a fight: the sign goes, and this teammate waits for the fight's end.
    if fight and (result == "refused" or result == "hidden") then stopped[who] = true end
    Show(i, kind)
end

local function DropRead()
    if waiting and later then later:SetScript("OnUpdate", nil) end
    waiting = false
end

local ReadDirty = PE:Wrap(KEY, function()
    DropRead()
    if not running then return end
    for i = 1, #UNITS do
        if dirty[i] then
            dirty[i] = nil
            Read(i)
        end
    end
end)

-- Teammate i (nil: every one) is read once on the next frame, however many events came.
local function Mark(i)
    if i then dirty[i] = true else for n = 1, #UNITS do dirty[n] = true end end
    if waiting then return end
    if not later then later = CreateFrame("Frame") end
    waiting = true
    later:SetScript("OnUpdate", ReadDirty)
end

local function OnEvent(_, event, unit)
    if not running then return end
    if event == "PLAYER_REGEN_ENABLED" then
        -- The fight is over: every teammate is read again.
        for _, u in ipairs(UNITS) do stopped[u] = nil end
        Mark(nil)
        return
    end
    -- UNIT_AURA; a hidden unit: every teammate is read again.
    if IsSecret(unit) or type(unit) ~= "string" then
        Mark(nil)
    elseif INDEX[unit] then
        Mark(INDEX[unit])
    end
end

---------------------------------------------------------------------------
-- Start, Stop, Sync
---------------------------------------------------------------------------

local function Tally()
    if not counted then return end
    counted = false
    local parts = {}
    for n, kind in ipairs(KINDS) do parts[n] = LOOK[kind].word .. " " .. counts[kind] end
    Note("signs this session: " .. table.concat(parts, ", "))
end

local function Start()
    if not listener then
        listener = CreateFrame("Frame")
        listener:SetScript("OnEvent", PE:Wrap(KEY, OnEvent))
    end
    local ok, err = pcall(listener.RegisterUnitEvent, listener, "UNIT_AURA", unpack(UNITS))
    if not ok then Once("the event UNIT_AURA could not be registered: " .. Short(err)) end
    ok, err = pcall(listener.RegisterEvent, listener, "PLAYER_REGEN_ENABLED")
    if not ok then Once("the event PLAYER_REGEN_ENABLED could not be registered: " .. Short(err)) end
    running = true
    Note("on")
end

local function Stop(why)
    running = false
    if listener then listener:UnregisterAllEvents() end
    DropRead()
    for i = 1, #UNITS do dirty[i] = nil end
    for _, u in ipairs(UNITS) do stopped[u] = nil end
    ClearOurs()
    Note("off: " .. why)
    Tally()
end

-- The public functions are set by string key, as in TeamBoxes.lua.
Dispel["Sync"] = function(why)
    local on = OptionOn()
    local want = on and Team("Active") == true
    if want and not running then
        Start()
    elseif not want and running then
        Stop(on and "the teammate boxes are off" or "switched Off")
    end
    -- After a group change another teammate may be behind the same unit: all read again.
    if running then Mark(nil) end
    GameWish()
    if why == "group" then GameAgain() end
end

Dispel["Status"] = function()
    local want = OptionOn() and Team("Active") == true
    local mode = (game.refused and "ours") or (game.made and "game") or nil
    return want, mode, game.refused
end
