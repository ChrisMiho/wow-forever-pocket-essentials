local ADDON_NAME, PE = ...

-- Controller layout: a ready-made screen arrangement for playing with a
-- controller (spec 2026-11-21-controller-layout.md; the sizes are from
-- 2026-11-22-controller-layout-measured-sizes.md).
--
-- This file has two halves.
--
--   * PE.LayoutPlan: plain functions that work out the numbers (sizes, bar
--     spots, the list of pieces to place) and write them into an Edit Mode
--     layout table. They make no game calls and read no frame; system and
--     setting names are plain strings, and the caller passes an `enums` table
--     it filled from the game's Enum:
--       enums.system[name]                 -> number
--       enums.setting[system][setting]     -> number
--       enums.index[system][indexName]     -> number
--       enums.layoutType.Account, enums.style.Gamepad
--   * The module: the switch, and the bars. Nothing runs while it is off: its
--     two events are registered only while it is on, it has no timers, and
--     its one hook (installed the first time it is switched on) does nothing
--     while it is off. The one exception is a check at login when a layout to
--     go back to is remembered for this character (see Settle); it listens
--     for two events until that check has run, then for nothing.
--
-- Sizes come from Blizzard's source and the probe's measurements (see MAP,
-- TIMER, UNIT, BAR below); every spot is the mockup's, moved only where a real
-- size does not fit (0.12.0 spec, "As built").
--
-- 0.11.1 (spec 2026-11-23-controller-layout-0.11.1.md): the XP bars top middle,
-- the map's title strip under the map, the buffs clear of the chat, and each
-- character's own layout to go back to.
--
-- The map's title strip under the map: Enum.EditModeMinimapSetting.HeaderUnderneath
-- (Blizzard_APIDocumentationGenerated/EditModeManagerConstantsDocumentation.lua:580; the
-- Minimap system's setting in Blizzard_EditMode/Shared/EditModeSettingDisplayInfo.lua:131,
-- applied by EditModeSystemTemplates.lua:1794-1795). The Forever client's own map code
-- (Blizzard_Minimap/Camelot/Minimap.lua:68-84) then puts the title strip at the map frame's
-- bottom (8 up) and the map itself 30 up from that bottom, the mirror of the title on top
-- (the title at the top edge, the map 30 down: Mainline/Minimap.xml:50 and
-- Camelot/MinimapZoneTextButton.xml:11). The strip stays inside the map frame, whose bottom
-- edge is the spot written here, so nothing under the map moves and MapY is not raised.
--
-- 0.13.0 (spec 2026-11-23-controller-layout-0.13.0-face-bars.md): Pocket Essentials draws
-- its own spell pictures (the "face", FaceBars.lua) and the game's four bars sit invisible
-- under them. Split the way the controller is held: the d-pad halves of all four bars left
-- of the map, the face-button halves right of it, in two 2 by 2 grids.
-- The real bars sit under the grids at 90%, two a side; the frames moved down beside the
-- grids, so frames, spells and map share one low band and the middle of the screen is free.
-- The quest tracker moved top left, where the game's controller hint box was; that box is
-- hidden while the layout is placed (the game's own setting, put back when off).
-- This file places everything; FaceBars.lua draws the pictures and fades the real bars.
-- It is started after a placement and stopped before a put-back (see StartFace).
--
-- 0.14.0 (spec 2026-11-23-controller-layout-0.14.0-console.md): one panel a side, the
-- triggers swap it. At rest only the main bar shows: its d-pad diamond inner-left of the
-- map, its face diamond inner-right. Holding a trigger opens that trigger's bar into two
-- diamonds on its own side (LT: outer-left and inner-left; RT: inner-right and
-- outer-right) and the main diamond left on the other side goes quiet; both triggers
-- show the LT+RT bar in the two inner spots (Plan.FaceStates). The pictures grew to 42
-- (Plan.FACE). The real bars sit at 60% under the two inner diamonds, two a side; the
-- frames moved out past the outer diamonds (FRAME_X 395) and the LB / RB targeting
-- pictures in beside the map (Plan.SHOULDERS).
--
-- 0.16.0 (spec 2026-11-24-playing-screen-layout-design.md, "0.16.0: the arrangement"): the
-- playing screen. The map drops to the bottom edge, its place-name strip where the swing
-- timers were, and the timers go above the round map. The chat moves bottom left, above the
-- PE button and the pet frame; the quest tracker top right, the buffs beside it under the XP
-- bars; the tooltip (a new piece) above the target of target. The LB / RB targeting pictures
-- move off the "LB + LT" / "RB + RT" prompts. Plan.Rects also lists the prompts, the tooltip,
-- the game's hint box (while the "Controls reminder" option shows it) and the place-name
-- strip with its two buttons (while "Map buttons" shows them), so the overlap check covers
-- every state.
--
-- 0.17.0 (spec 2026-11-24-0.17.0-slim-bars.md): the slim bars. This file holds their numbers
-- (Plan.SLIM, Plan.SlimRects), their switch (opts.slim, the row "Slim bars", Off by default,
-- counts from the next reload) and the tooltip's corner spot that goes with them; SlimBars.lua
-- (PE.SlimBars) draws them and makes the game's four unit frames invisible. It is started
-- when the layout is placed and stopped when it is put back (Snap.SlimCall), and never
-- called at all in a session that began with the switch Off.
--
-- 0.18.0 (spec 2026-11-24-0.18.0-arrange.md): arrange it yourself. This file holds the list
-- of pieces that can be moved (Plan.ARRANGE), adds each one's saved offset inside the plan
-- (Plan.Moved), and has the switch (opts.arrange, Off by default; until 0.19.0 a second one,
-- opts.arrangeWheel, for the spell wheels) and the "Arrange the screen" row. Arrange.lua (PE.Arrange) is the window and its
-- rules; it is never called in a session that began with the switch Off, and Plan.session
-- is never set then, so every number of the plan is the built-in one.
--
-- 0.20.0 (spec 2026-11-25-0.20.0-after-first-sitting.md, 2): the arrangement of the first
-- device sitting is the built-in one (Plan.BASE_2, added by Plan.Moved wherever a saved
-- offset is), and offsets saved by 0.18.0 and 0.19.0 are carried over once (Plan.MigrateBase,
-- Snap.Carry) so that nobody's screen moves twice.
--
-- 0.19.0 (spec 2026-11-25-0.19.0-square-map.md): the square map. This file holds its numbers
-- (MAP.square, Plan.MAP_SQUARE, Plan.MapBox) and its switch (opts.mapLook, the row "Map look",
-- Round by default: with Round every number, rectangle and written layout is 0.18.0's).
-- MapLook.lua (PE.MapLook) changes the map itself: the square mask, the edge, the words inside
-- it. It is called where the ring is placed and put back (PlaceRing, RestoreRing).

local type, pairs, ipairs = type, pairs, ipairs
local sort = table.sort

local Plan = {}
PE.LayoutPlan = Plan

Plan.NAME = "Pocket Essentials"

-- 0.22.0 (spec item 9, a layout for each character): a layout for each character, of the
-- game's type Character, named "<first name> <surname> -PE" (spec item 9, 2026-11-27: one pattern
-- for every character, the tag " -PE" always). The game's own name box takes 30 letters
-- (Blizzard_EditMode/Shared/EditModeDialogs.xml:12, letters="30"); whether a longer name saved
-- by an addon is taken is not known, so the name stays within 30. Whether the box counts letters
-- or bytes is not known either, so it is counted in bytes (never more than letters), and cut only
-- at whole letters (a UTF-8 letter's later bytes are 128 to 191), as the slim bars cut a name
-- (SlimBars.lua, FitName). When something must go, the first name is cut, never the tag and
-- never the surname, unless the surname with the tag alone is too long.
Plan.OWN_TAG = " -PE"
Plan.OWN_NAME_MAX = 30

-- s cut to at most n bytes, at a whole letter.
function Plan.CutName(s, n)
    if #s <= n then return s end
    while n > 0 do
        local b = s:byte(n + 1)
        if b and b >= 128 and b <= 191 then n = n - 1 else break end
    end
    return s:sub(1, n)
end

-- The name of a character's own layout, or nil when there is no name to give it. first, last:
-- the first name and the surname (nil or "" for none).
function Plan.LayoutName(first, last)
    if type(first) ~= "string" or first == "" then first = nil end
    if type(last) ~= "string" or last == "" then last = nil end
    local room = Plan.OWN_NAME_MAX - #Plan.OWN_TAG
    if not last then
        if not first then return nil end
        return Plan.CutName(first, room) .. Plan.OWN_TAG
    end
    if not first or #last + 2 > room then return Plan.CutName(last, room) .. Plan.OWN_TAG end
    return Plan.CutName(first, room - #last - 1) .. " " .. last .. Plan.OWN_TAG
end

-- The character's own layout this session, set by the module (a layout for each character, in use at login):
-- { rec = the character's saved record, name = the layout's name once known }; nil otherwise,
-- and then the layout is the shared account-wide one, as before 0.22.0.
Plan.own = nil

-- 0.12.0 (spec 2026-11-23-controller-layout-0.12.0-mockup-setup.md): one setup,
-- the mockup's "Face bars (one setup)" with the game's real bars. The only options left are the three
-- swing timers' visibility. Every spot below is in UI units at UI scale 1
-- (1365 by 768): x from the screen's centre, y ("up") from its bottom edge.
-- How each number follows from the Camelot source is in
-- docs/superpowers/plans/2026-11-23-controller-layout-0.12.0.md.

Plan.DEFAULTS = {
    ranged = 1,         -- timer visibility: 0 Always, 1 In combat, 2 Hidden
    mainHand = 1,
    offHand = 2,
    hints = 0,          -- 0.16.0: the game's hint box ("Controls reminder"): 0 Off, 1 On
    mapButtons = 0,     -- 0.16.0: the magnifier and calendar beside the place name: 0 Hidden, 1 Shown
    -- 0.17.0: the slim bars (SlimBars.lua): 0 Off, 1 On. Off, the game's unit frames and the
    -- tooltip are as 0.16.4 has them and SlimBars.lua is never called. 0.26.0: On for a new
    -- player (almost every part since draws on the slim bars); a saved value is kept.
    slim = 1,
    -- 0.20.0: the names on the slim bars: 1 Whole name (first name and surname), 0 First name.
    slimNames = 1,
    -- 0.18.0: arrange it yourself (Arrange.lua): 0 Off, 1 On. Off, no saved offset is added
    -- anywhere and Arrange.lua is never called. (0.20.0: the second switch, arrangeWheel, is
    -- gone: the spell wheels are a piece like the others. See Snap.Carry for a saved value.)
    arrange = 0,
    -- 0.19.0: the map's look: 0 Round (as 0.18.0 has it), 1 Square, bigger (MapLook.lua).
    mapLook = 0,
    -- 0.25.0 (bigger debuffs): your debuffs on the target: 0 Auto, 1 On, 2 Off (Plan.DebuffMode).
    debuffMode = 0,
    -- 0.28.0 (spec §2): your debuffs drawn by the game's aura box (SlimMarks.lua): 0 Off (our own
    -- icons, as 0.27.0), 1 On.
    gameDebuffs = 0,
    -- 0.28.0 (spec §5): the target bar's fill turns violet under 20% health (SlimBars.lua), and a
    -- teammate's box fades to half when out of range (TeamBoxes.lua): 0 Off, 1 On.
    lowTint = 0,
    rangeFade = 0,
    -- 0.30.0 (spec §8): a friendly player's health fill in the class colour on the slim bars and the
    -- teammate boxes (SlimBars.lua, TeamBoxes.lua): 0 Off, 1 On.
    classColour = 0,
    -- 0.32.0 (spec 2026-12-28-0.32.0-healer-taps-and-dispel.md, §2): a tap on a teammate's box
    -- targets that player (TeamTaps.lua): 0 Off, 1 On.
    teamTaps = 0,
    -- 0.32.0 (§3): a teammate's box takes the colour of a harmful effect this character can
    -- remove, with a sign in its corner (TeamDispel.lua): 0 Off, 1 On.
    teamDispel = 0,
    -- 0.35.0 (spec 2026-01-01 0.35.0, §1.1): a teammate's health fill in the boxes: 0 Top to bottom
    -- (upright, empties from the top), 1 Sideways (as 0.34.0; TeamBoxes.lua).
    teamHealth = 0,
    -- 0.33.0 (spec 2026-12-29-0.33.0-count-and-combo-max.md, §1): the equipped ammo's or the soul
    -- shards' count in a small box under your bar's left end (SlimCount.lua): 0 Off, 1 On.
    ammoCount = 0,
    -- 0.25.0 (raid frames): the game's hint box in a raid: 0 Off (hidden), 1 Under the raid frames
    -- (Plan.RaidHints).
    raidHints = 0,
    -- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §3): the pet's buffs and debuffs
    -- drawn by the game's aura box over the pet bar (SlimMarks.lua, "pet buffs"): 0 Off, 1 On.
    petBuffs = 0,
    -- 0.30.6 (§3): the game's large timer row (Cooldown Manager, Essential) shown 0 Always or 1 only
    -- in fights: its Edit Mode setting VisibleSetting (Plan.CDM's notes, Plan.BigCooldowns).
    bigCooldowns = 0,
    -- 0.30.7 (spec 2026-12-22-0.30.7-cleanup-round.md, §1): the tracked buff icons' size, 0 Small
    -- 60% (as 0.30.6), 1 Medium 80%, 2 Large 100% (Plan.BuffSize); the chat rises with them.
    buffSize = 0,
}
-- 0.20.0: option keys of rows that are gone; a value an older version saved is removed at
-- load (OnLoad). The seven "Part: ..." rows: 0.16.2's testing rows that left a part of the
-- layout out, to find the part that made the game refuse its controller actions (the chat's
-- box: docs/superpowers/plans/2026-11-24-blocked-action-0.16.1.md), and 0.16.4's row for a
-- hook on the triggers that never ran on a device. Every part is always placed now. If
-- refused actions come back, docs/ARCHITECTURE.md ("A refusal's call stack...") has the method.
Plan.GONE = { "tHints", "tChat", "tMap", "tBars", "tExtras", "tFace", "tHook" }

-- The template's version, saved with our layout whenever it is built
-- (opts.template). A login that finds an older one rebuilds our layout once.
-- 1: 0.11.x (no number saved). 2: 0.12.0, the mockup's one setup. 3: 0.13.0, the
-- face bars (frames and the quest tracker moved). 4: 0.14.0, the console (frames moved
-- out past the outer diamonds). 5: 0.16.0, the playing screen.
Plan.TEMPLATE = 5

-- An XP bar: 17 high (STATUS_BAR_CONTAINER_HEIGHT,
-- Blizzard_StatusTrackingBar/Camelot/StatusTrackingBarConstants.lua:2), 596 wide at 100%
-- with the Gamepad UI (STATUS_BAR_CONTAINER_WIDTH_GAMEPAD, same file, line 12, and
-- StatusTrackingManagerOverrides.lua:80-81). The game's Gamepad preset stacks bar 2 one bar
-- height above bar 1 (Blizzard_EditMode/Mainline/EditModePresetLayouts.lua:1441-1461, offsetY 0
-- and 17 on StatusTrackingBarManager's bottom); with a Gamepad layout the game places both
-- by their saved spot (Blizzard_EditMode/Camelot/EditModeUtil.lua:5-9). At the screen's top
-- edge there is no room above, so here bar 2 sits one bar height under bar 1.
local XP_H = 17
local XP_TOP_Y = -2 -- the first XP bar's top edge, from the screen's top

local UI = "UIParent"
local SCREEN_W, SCREEN_H = 1365.33, 768

-- The map: Edit Mode Size 2 (70%; the stored Size counts in steps of 10% from 50%),
-- its title strip underneath. With the strip underneath, the Forever map code puts
-- the round map's frame 30 up and 10 right of the map's own bottom
-- (Blizzard_Minimap/Camelot/Minimap.lua:72-73), scaled to 70%: a 253 frame (probe,
-- 2026-11-23) holding the 198 round map at its centre (Mainline/Minimap.xml:60-62).
-- 0.16.0: at the screen's bottom edge (y 0), so the strip sits 8 to 31 up, where the swing
-- timers were, and the round map 49 to 188 up. 6 left of the centre (until 0.15.0: 10, the
-- round map centred): with the map buttons shown the magnifier then ends at x -103, the inner
-- left diamond's edge at every Spell panel size (see STRIP_OUT); the round map is 4 right of
-- the centre.
local MAP = { size = 70, x = -6, y = 0, frame = 253, round = 198, frameUp = 30, frameRight = 10 }
-- The title strip (zone, clock): 152 by 23, 8 up and 1 left of the map's bottom
-- (Camelot/MinimapZoneTextButton.xml:9, Camelot/Minimap.lua:75-76).
local STRIP = { w = 152, h = 23, up = 8, x = -1 }
-- 0.16.0: the two buttons beside it. The magnifier: a 17 wide holder whose right edge is the
-- strip's left (Mainline/Minimap.xml:25-31, the file Camelot loads, Blizzard_Minimap.toc), the
-- 23 by 23 button centred on it (Mainline/Minimap.xml:39-41, Camelot/MinimapTrackingButton.xml:11):
-- 20 out past the strip's left edge. The calendar: 23 by 23, its left edge 4 inside the strip's
-- right (Camelot/GameTimeFrameTemplate.xml:8-10): 19 out past the right edge. Both 23 high, level
-- with the strip.
local STRIP_OUT = { left = 20, right = 19 }
-- The strip's width without and with its two buttons ("Map buttons" Hidden / Shown).
Plan.STRIP_W = { [0] = STRIP.w, [1] = STRIP.w + STRIP_OUT.left + STRIP_OUT.right }

-- 0.19.0, the square map (spec 2026-11-25-0.19.0-square-map.md, "Size and spot"): Edit Mode
-- Size 5 (100%), the map 198 across (Mainline/Minimap.xml:60) with a 1 unit edge of ours all
-- round, so 200; its edge box centred on the screen's middle, its bottom 4 up: x -100 to 100,
-- y 4 to 204. The strip stays underneath (HeaderUnderneath 1) and is hidden by MapLook.lua.
--
-- How the spot written into the layout follows. With the strip underneath the game puts the
-- map's frame (253, the 198 map at its centre) 10 right and 30 up of the spot. Neither number
-- grows with Size: SetHeaderUnderneath divides both by the frame's own scale and the frame
-- multiplies them back (Blizzard_Minimap/Camelot/Minimap.lua:70-73), which is why MAP has them
-- unscaled for 70% too.
--   x: the map's centre is x + 10 (frameRight). Wanted 0, so x = -10.
--   y: at 100% the map's bottom is y + 30 + (253 - 198) / 2 = y + 57.5. Wanted 5 (the edge
--      box's bottom, 4, plus the edge, 1), which asks for y = -52.5. The game does not allow
--      that: every Edit Mode piece is held wholly on the screen (clampedToScreen on
--      EditModeSystemTemplate, Blizzard_EditMode/Shared/EditModeSystemTemplates.xml:4; the
--      room it is given is its selection box, which covers the whole piece: the same file,
--      line 113, and EditModeSystemTemplates.lua:174-185), and the map's piece starts at the
--      spot written here, so a spot under the screen's edge is pushed back up to it. So y
--      stays 0, the lowest spot there is, and MapLook.lua lowers the map's frame inside its
--      piece by the rest (57.5 - 5 = 52.5 at 100%), worked out there from the frame's real
--      size and scale, so the map's bottom lands 5 up whatever they are.
MAP.square = { size = 100, x = -MAP.frameRight, y = 0 }
-- The square's own numbers: its Edit Mode size in percent, the edge's width, the edge box's
-- bottom above the screen's (so the map's bottom is bottom + edge), and what moves with it:
--   timersUp      the three swing timers, 14 up. Round has the lowest one's bottom at 194; the
--                 square's edge box ends at 204 and the timer sits 4 over it: 208 = 194 + 14.
--                 Across they stay where they are (centred on x 4).
--   shouldersOut  the LB and RB targeting pictures, 20 further out each, before a saved offset
--                 is added: a picture moved in beside the round map (94 in and 56 down, the
--                 arrangement of the 2026-11-25 sitting) then ends 4 short of the square
--                 (-140 to -104 against -100) instead of 16 inside it.
Plan.MAP_SQUARE = { size = MAP.square.size, edge = 1, bottom = 4, timersUp = 14, shouldersOut = 20 }
-- Spell panel sizes at which a spell panel reaches the square map: none. The inner panels'
-- inner edge is at 103 at every size (INNER_EDGE below), 3 clear of the edge box.
Plan.SQUARE_TIGHT_SIZES = {}
-- The map look as the module last placed it (1 Square; nil Round), for the callers that
-- pass no options (the targeting pictures' spots). Set by Snap.View.
Plan.look = nil
-- 0.22.0: the Spell panel size of this session the same way (nil: 100%), for the two lifts of the
-- large spell panels (Plan.PanelLift, Plan.SlimLift) when they are asked with no options. Set by Snap.View.
Plan.size = nil
-- 0.30.2: 1 while the row "Button style" was at Switch when the spell pictures were first started
-- this session, else nil. FaceBars.lua reads it once, when it builds the pictures.
Plan.buttons = nil

-- The map look: 1 Square, 0 Round. v: an options table decides for itself (mapLook 1 is
-- Square, anything else Round); any other v (a Spell panel size, nil) means the session's.
function Plan.MapLook(v)
    if type(v) == "table" then return v.mapLook == 1 and 1 or 0 end
    return Plan.look == 1 and 1 or 0
end

-- The map's numbers for that look: { size, x, y } (the Edit Mode size in percent and the
-- spot written into the layout). Every reader of the three goes through here, except the
-- swing timers, which keep the round map's spot and are only lifted (see Timers).
-- 0.25.0 (spec item 6, built in at 0.26.0): the size is the Map size setting's (Plan.MapSize) in a
-- copy of the look's table.
function Plan.MapOf(v)
    local base = Plan.MapLook(v) == 1 and MAP.square or MAP
    local m = {}
    for k, val in pairs(base) do m[k] = val end
    m.size = Plan.MapSize(v)
    return m
end

-- 0.25.0: the map's size in percent. The saved
-- opts.mapSize counts when it is one of the game's steps (Plan.B25.map: min, max, step); anything
-- else, or none, is the look's own size (round 70, square 100), where the row starts. Not in
-- Plan.DEFAULTS (Fill keeps only 0, 1 and 2). v: an options table (else the session's, Plan.mapSize,
-- once the session has placed its pieces; before that the saved options).
-- 0.29.0 (review): the session's size is the one the map has on screen. The row's change is written
-- into the layout at once but the map takes it at the reload, so the pieces beside it (Plan.SizeShift)
-- follow it then too. Set by Snap.View; Snap.view carries it as mapSize.
Plan.mapSize = nil
function Plan.MapSize(v)
    if type(v) ~= "table" and Plan.mapSize ~= nil then return Plan.mapSize end
    local m = type(v) == "table" and v.mapSize or nil
    if m == nil then
        local db = PE.db
        local saved = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout
        m = type(saved) == "table" and saved.mapSize or nil
    end
    local B = Plan.B25.map
    if type(m) == "number" and m == math.floor(m) and m >= B.min and m <= B.max and (m - B.min) % B.step == 0 then
        return m
    end
    return (Plan.MapLook(v) == 1 and MAP.square or MAP).size
end

-- The map's box at its built-in spot, { left, bottom, right, top } in UI units from the
-- screen's bottom centre: for Square the edge box (the map and its 1 unit edge), for Round
-- the round map. A saved offset is not added here (Plan.Rects does that).
function Plan.MapBox(v)
    local m = Plan.MapOf(v)
    local cx = m.x + MAP.frameRight
    if Plan.MapLook(v) == 1 then
        local q = Plan.MAP_SQUARE
        local half = MAP.round * m.size / 100 / 2 + q.edge
        return { cx - half, m.y + q.bottom, cx + half, m.y + q.bottom + 2 * half }
    end
    local cy = m.y + MAP.frameUp + MAP.frame * m.size / 100 / 2
    local round = MAP.round * m.size / 100
    return { cx - round / 2, cy - round / 2, cx + round / 2, cy + round / 2 }
end

-- Swing timers: Scale 3 (80%), Width 0 (213), Height 0 (15): 170.4 by 12 each
-- (Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:2784-2804, settings at
-- EditModeSettingDisplayInfo.lua:777-830). Edit Mode places a frame's spot in UI
-- units whatever its scale (EditModeSystemTemplates.lua:373-375). 0.16.0: stacked
-- directly above the round map and centred on it, Main Hand lowest, 6 over the round
-- map's top (187.85, rounded up to 194) and 2 between: 194, 208 and 222 up.
local TIMER = { w = 213 * 0.8, h = 15 * 0.8, over = 6, gap = 2, order = { "MainHand", "OffHand", "Ranged" } }

-- The unit frames: player and target 232 by 100
-- (Blizzard_UnitFrame/Mainline/PlayerFrame.xml:14), pet and target of target 120 by
-- 49 (probe; TargetofTargetFrameTemplate, Mainline/TargetFrame.xml:398). Since 0.14.0
-- they sit out past the outer diamonds, their inner edges at x -395 and +395 (the outer
-- diamonds end at -383 and +383).
local UNIT = { w = 232, h = 100 }
local SMALL = { w = 120, h = 49 }

-- What the target frame puts around itself in a fight:
--   * Its auras: with Edit Mode's BuffsOnTop (EditModeSettingDisplayInfo.lua:215-219, set on
--     the target by the game's own Gamepad preset, Mainline/EditModePresetLayouts.lua:1312-1316)
--     they grow up from the frame picture's top, 6 into it
--     (TargetFrame.lua:538-555, AURA_START_X 5, AURA_MIRRORED_START_Y -6, lines 5-7), in rows
--     of at most 122 (101 for the first two while the target of target shows) with 21
--     icons, 3 apart (Shared/TargetFrameAuraShared.lua:6-19). Two rows reach 22.5 above
--     the frame's top. The frame picture is centred in the frame
--     (Mainline/TargetFrame.xml:78-81); its size, 192 by 67, is the retail atlas (not in
--     this source).
--   * Its cast bar, 150 by 10 (Mainline/TargetFrame.xml:536-537): with the target of
--     target shown and the Gamepad UI on, 123 right of and 46 under the frame's bottom
--     left (TargetFrame.lua:830-852, from TargetOfTargetMixin:Update, line 914). With the
--     auras on top it never hangs under the aura rows (TargetFrame.lua:561-568).
local TARGET_AURAS = { picture = { w = 192, h = 67 }, startX = 5, startY = -6, rowWidth = 122, rows = 2, size = 21, spacing = 3 }
local TARGET_CAST = { x = 123, y = -46, w = 150, h = 10 }

-- 0.14.0: player and target 56 up, out past the outer diamonds (x -395 / +395). The
-- target's cast bar, with the target of target shown, then takes 518 to 668 across and 0
-- to 10 up: on screen (the edge is 682.7), in the free corner right of the outer diamond.
-- The player side is the mirror. The
-- pet and the target of target sit above the target's two aura rows (25 over the frames'
-- tops), the pet right-aligned and the target of target left-aligned with the frames'
-- inner edges. 0.15.0: at a Spell panel size whose outer diamonds pass 383 (110% and
-- 120%) the frames rise instead of moving out (see Geometry).
local FRAME_X = 395
local FRAME_Y = 56
local SMALL_GAP = 25 -- the pet and the target of target over the frames' tops

-- The target of target, placed by the module on the target frame (see EXTRAS).
Plan.TOT_SPOT = { point = "BOTTOMLEFT", relativePoint = "TOPLEFT", x = 0, y = SMALL_GAP }
-- The game's "LB + LT" / "RB + RT" prompts under the two sub-menu buttons: 72 by 24, centred
-- 138 either side of the centre and 80 under the bottom anchor (238 up), so 158 up
-- (Blizzard_GamepadActionBars/MainActionBarFrame.xml:119-135): 102 to 174 either side, 146 to
-- 170 up. Not moved by the addon.
local PROMPT = { x = 138, y = 238 - 80, w = 72, h = 24 }
-- The two LB / RB targeting pictures, placed by the module on UIParent's bottom (see EXTRAS).
-- 0.16.0: off the prompts they covered in 0.14.0 and 0.15.0 (76 to 112, 128 to 160 up), on the
-- prompts' outer sides, 4 clear of them: 178 to 214 either side. 155 to 187 up, level with the
-- prompts' top half: centred on the prompts (142 up) they would reach 13 into the game's own
-- bars at full size (FULL_SPOTS, up to 155), which show while our pictures are off.
Plan.SHOULDERS = { left = { "BOTTOMRIGHT", -178, 155 }, right = { "BOTTOMLEFT", 178, 155 } }
-- Their size: 36 by 32, as measured on the device photos (the pictures use their atlas
-- size, gamepad-targeting-left/right-shoulder-bg, MainActionBarFrame.xml:18-26; the atlas
-- itself is not in this source).
local SHOULDER = { w = 36, h = 32 }

-- A bar that does not grow: 208 by 68 (Blizzard_GamepadActionBars/ActionBarStyles.lua:172;
-- the template switches growing off, ShouldExpand 0).
local BAR = { w = 208, h = 68 }

-- 0.14.0: our own spell pictures. A picture is 42 across (0.13.0: 28, too small to read
-- on the device); a diamond puts its four 46 left / right and 28 up / down of its
-- centre, so a diamond is 134 by 98. These are the 100% numbers; Plan.Face(size) gives
-- them at a Spell panel size.
local FACE = { button = 42, dx = 46, dy = 28 }
Plan.FACE = { button = FACE.button, dx = FACE.dx, dy = FACE.dy }

-- The four spots a diamond can be drawn at (Plan.FaceSpots): their centres, in UI units
-- from the screen's bottom centre. At 100% the inner ones span 103 to 237 either side of
-- the centre and 17 to 115 up: clear of the title strip (0.16.0: -83 to 69, 8 to 31 up;
-- -103 to 88 with the map buttons) and the round map (-65 to 73, 49 to 188 up). The outer
-- ones 249 to 383, 12 apart from the inner ones and 12 short of the frames (FRAME_X).
local INNER_EDGE = 103 -- the inner diamonds' inner edge, at every size
local RING_GAP = 12    -- between an inner and an outer diamond, and an outer one and the frames
local FACE_Y = 66      -- every diamond's centre, at every size
Plan.FACE_Y = FACE_Y

-- Which bar half is drawn at which spot for each state of the triggers (spec, "The new
-- arrangement"). The d-pad half always left of its own face half, the way the controller
-- is held; quiet halves are drawn see-through (FaceBars.lua). Halves not listed hide.
local FACE_STATES = {
    rest = {
        { group = "main", half = "dpad", spot = "innerLeft" },
        { group = "main", half = "face", spot = "innerRight" },
    },
    lt = {
        { group = "lt", half = "dpad", spot = "outerLeft" },
        { group = "lt", half = "face", spot = "innerLeft" },
        { group = "main", half = "face", spot = "innerRight", quiet = true },
    },
    rt = {
        { group = "main", half = "dpad", spot = "innerLeft", quiet = true },
        { group = "rt", half = "dpad", spot = "innerRight" },
        { group = "rt", half = "face", spot = "outerRight" },
    },
    both = {
        { group = "both", half = "dpad", spot = "innerLeft" },
        { group = "both", half = "face", spot = "innerRight" },
    },
}

-- The game's four bars, whole and invisible under the two inner diamonds, at 60% (124.8
-- by 40.8 each) at 100%: the main and LT bars under the left one, RT and LT+RT under the
-- right one, centred on it (x -170 / +170), one above the other (87 and 45 up; the
-- diamond spans 17 to 115). At another Spell panel size s they are at 60% times s, 21s
-- above and under the diamond's centre (Plan.BarSpots). Put divides the spot by the
-- scale, since a frame's offsets count in its own scale. The bottom anchor carries the
-- two sub-menu buttons (at -138 / +138, -50 from it:
-- Blizzard_GamepadActionBars/MainActionBarFrame.xml:94-112), so they sit 138 either side
-- of the centre, 188 up.
local REAL_BAR_SCALE = 0.6
local REAL_BAR_STEP = 21 -- each bar's centre above or under the diamond's, at 100%
local SPOTS = {
    bottom = { x = 0, y = 238, s = 1 },                -- sub-menu buttons at (±138, 188)
}
-- Which face group each real bar spot is.
local SPOT_FACE = { top = "main", left = "lt", right = "rt", both = "both" }

-- 0.15.0: the four bars when our pictures are off (FaceBars.lua could not make them, or
-- its safety net turned them off): the game's bars show again, so at full size (208 by
-- 68), two a side, 8 apart: 116 to 324 either side of the centre, 11 to 79 and 87 to 155
-- up. Clear of the LB / RB targeting pictures (0.16.0: 155 up and higher), the timers, the
-- map, the sub-menu buttons (169 up) and the frames (395); only the diamonds, hidden then,
-- share the place, and the game's own "LB + LT" / "RB + RT" prompts (146 to 170 up, see
-- PROMPT) reach 9 into the top two. (The bars-high block, when it is wanted, is Plan.FULL_HIGH.)
local FULL_SPOTS = {
    top = { x = -220, y = 121, s = 1 },
    left = { x = -220, y = 45, s = 1 },
    right = { x = 220, y = 121, s = 1 },
    both = { x = 220, y = 45, s = 1 },
    bottom = SPOTS.bottom,
}

-- Pocket Essentials' own round button. 0.16.0: its default spot while the layout is placed
-- (Plan.HubSpot): BOTTOMLEFT, 10 in, its bottom 6 over the player frame's top, left of the
-- pet frame (the corner itself is inside the player frame's rectangle). The size presets of
-- UI.lua:22-24 are 56, 60 and 72 px on a 720 px screen, 768 / 720 UI units each; the
-- largest one is used. 0.31.0 (§1): HUB.size is the largest button at UI scale 1 (100%); at a
-- higher UI scale the real button is fewer units across (UI.lua counts in pixels), so the plan
-- keeps a little more room for it than it takes.
local HUB = { x = 10, over = 6, size = 72 * 768 / 720 }

-- The quest tracker. 0.16.0: top right, TOPRIGHT -5, -5 (until 0.15.0 top left, where the
-- game's controller hint box is). With Height 0 the tracker is 400 tall (the Edit Mode
-- setting's least, EditModeSettingDisplayInfo.lua:609-618, and
-- Blizzard_ObjectiveTracker/Blizzard_ObjectiveTrackerContainer.lua:206-217): 363 to 763 up.
-- 260 wide (probe).
local TRACKER = { x = -5, y = -5, w = 260, h = 400 }

-- The game's controller hint box ("Controls reminder", shown only while opts.hints is 1):
-- TOPLEFT 5, -5 (Blizzard_Gamepad/UI/PersistentInputLegend/GamepadPersistentInputLegend.xml:40-42),
-- taken at its background's size, 200 by 100 (same file, line 5; the game sizes it to what it
-- lists, GamepadPersistentInputLegend.lua:119-123).
local HINTS = { x = 5, y = -5, w = 200, h = 100 }
-- 0.23.0: the same box at its tallest, while LB or RB is held: 520 wide and 188 tall, from the
-- same corner (GamepadPersistentInputLegend.lua:312-320, 335-381). The PE button stands under it
-- while the game's timers are placed (Plan.CDM.hub, Plan.HubSpot).
Plan.HINTS_TALLEST = { w = 520, h = 188 }

-- The options with every missing or unusable value replaced by its default.
-- Values saved by older versions for rows that are gone are ignored.
local function Fill(opts)
    local out = {}
    opts = type(opts) == "table" and opts or {}
    for k, default in pairs(Plan.DEFAULTS) do
        local v = opts[k]
        local onOff = k == "hints" or k == "mapButtons" or k:sub(1, 4) == "slim" or k:sub(1, 7) == "arrange"
            or k == "mapLook" or k == "raidHints"
        if v == 0 or v == 1 or (v == 2 and not onOff) then out[k] = v else out[k] = default end
    end
    return out
end

local function DeepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = DeepCopy(x) end
    return out
end

-- 0.18.0 (spec 2026-11-24-0.18.0-arrange.md): the pieces that can be arranged, in the order
-- the Arrange screen lists them. On tables, not locals (this file is at Lua's limit of 200).
--   key    the name its offset is saved under
--   label  the name on screen
--   kind   "apply": a piece of the Edit Mode layout, moved by rewriting the layout and a
--          reload (its offset is saved with the options, opts.offsets); "live": placed by the
--          addon, moved at once (its offset is saved per character)
--   twin   the key of its mirror on the other side of the screen; pair: the pair's name (the
--          left one's key)
--   rects  the rectangles of Plan.Rects that move with it, the first one its main one
--   when   listed only then: "slim" (Slim bars On), "noslim" (Off),
--          "face" (our spell pictures show: with them off nothing is drawn at the panels' spots),
--          "timers" (0.22.0: the game's timers are placed, Plan.TimersActive),
--          "more" (0.22.0: the cast bar and the focus frame have joined the layout, Plan.MoreActive),
--          "party" (0.25.0: the teammate boxes show, Plan.TeamShown)
--   axis   "y": moves up and down only
--   note   a line the Arrange window shows while the piece is picked
Plan.ARRANGE = {
    { key = "map", label = "Map", kind = "apply", rects = { "map", "title strip" } },
    { key = "swing timers", label = "Swing timers", kind = "apply", rects = { "MainHand timer", "OffHand timer", "Ranged timer" } },
    { key = "XP bars", label = "XP bars", kind = "apply", rects = { "XP bars" } },
    { key = "chat", label = "Chat", kind = "apply", rects = { "chat" } },
    { key = "quest tracker", label = "Quest list", kind = "apply", rects = { "quest tracker" } },
    { key = "buffs and debuffs", label = "Buffs and debuffs", kind = "apply", rects = { "buffs and debuffs" } },
    { key = "tooltip", label = "Tooltip", kind = "apply", rects = { "tooltip" } },
    { key = "player", label = "Player and pet frames", kind = "apply", twin = "target", pair = "player", when = "noslim",
      rects = { "player", "pet" } },
    { key = "target", label = "Target frames", kind = "apply", twin = "player", pair = "player", when = "noslim",
      rects = { "target", "target of target", "target auras", "target cast bar" } },
    { key = "inner left diamond", when = "face", label = "Inner spell panel, left", kind = "live", twin = "inner right diamond",
      pair = "inner left diamond", rects = { "inner left diamond" } },
    { key = "inner right diamond", when = "face", label = "Inner spell panel, right", kind = "live", twin = "inner left diamond",
      pair = "inner left diamond", rects = { "inner right diamond" } },
    { key = "outer left diamond", when = "face", label = "Outer spell panel, left", kind = "live", twin = "outer right diamond",
      pair = "outer left diamond", rects = { "outer left diamond" } },
    { key = "outer right diamond", when = "face", label = "Outer spell panel, right", kind = "live", twin = "outer left diamond",
      pair = "outer left diamond", rects = { "outer right diamond" } },
    { key = "LB targeting picture", label = "LB targeting picture", kind = "live", twin = "RB targeting picture",
      pair = "LB targeting picture", rects = { "LB targeting picture" } },
    { key = "RB targeting picture", label = "RB targeting picture", kind = "live", twin = "LB targeting picture",
      pair = "LB targeting picture", rects = { "RB targeting picture" } },
    { key = "player bar", label = "Slim bars, you and pet", kind = "live", twin = "target bar", pair = "player bar", when = "slim",
      rects = { "player bar", "pet bar", "pet boxes room", "pet buffs", "pvp mark", "pet happiness", "druid mana",
        "count", "resting mark" } },
    { key = "target bar", label = "Slim bars, target", kind = "live", twin = "player bar", pair = "player bar", when = "slim",
      rects = { "target bar", "cast bar", "target of target bar", "target boxes room", "combo points", "quest boss mark",
        "raid marker", "target pvp mark", "target debuffs", "combo gems", "kind mark" } },
    -- Both sub-menu buttons, their prompts and where both wheels open hang on one frame of
    -- the game's (PageUnit.BottomCenteredAnchor: Blizzard_GamepadActionBars/MainActionBarFrame.xml:94-135,
    -- FlyoutRadial.lua:218-220), which the layout already places: so one piece, and up and
    -- down only (a sideways move would push both sides the same way). 0.20.0: always listed
    -- (until 0.19.0 behind a switch of its own, "Arrange: spell wheels"). With no offset saved
    -- the bottom anchor is placed exactly as the layout always placed it (BarSpots).
    { key = "spell wheels", label = "Spell wheels and their buttons", kind = "live", axis = "y",
      note = "Up and down only. Both sides move together.",
      rects = { "LB+LT button", "LB+LT prompt", "RB+RT button", "RB+RT prompt" } },
    -- 0.22.0 (row b22Timers): the game's own timers, listed only while they are placed
    -- ("timers": the row On and Slim bars On, Plan.TimersActive). Both icon rows are one piece.
    { key = "timer icons", label = "Timer icons", kind = "apply", when = "timers",
      rects = { "large timer icons", "large timer icons room", "small timer icons" } },
    { key = "tracked buff icons", label = "Tracked buff icons", kind = "apply", when = "timers", rects = { "tracked buff icons" } },
    { key = "buff timer bars", label = "Buff timer bars", kind = "apply", when = "timers", rects = { "buff timer bars" } },
    -- 0.22.0 (the cast bar and focus frame): the game's own cast bar and focus frame, listed only while they are
    -- in our layout (Plan.MoreActive; one the player moved in Edit Mode is left out).
    { key = "your cast bar", label = "Your cast bar", kind = "apply", when = "more", rects = { "your cast bar" } },
    { key = "focus frame", label = "Focus frame", kind = "apply", when = "more", rects = { "focus frame" } },
    -- 0.25.0 (row b25Party): the four teammate boxes, each its own piece, listed only while they
    -- show ("party": the row On and in a party, not a raid, Plan.TeamShown).
    { key = "teammate 1", label = "Teammate 1", kind = "live", when = "party", rects = { "teammate 1" } },
    { key = "teammate 2", label = "Teammate 2", kind = "live", when = "party", rects = { "teammate 2" } },
    { key = "teammate 3", label = "Teammate 3", kind = "live", when = "party", rects = { "teammate 3" } },
    { key = "teammate 4", label = "Teammate 4", kind = "live", when = "party", rects = { "teammate 4" } },
}
Plan.ARRANGE_BY = {}
for i = 1, #Plan.ARRANGE do Plan.ARRANGE_BY[Plan.ARRANGE[i].key] = Plan.ARRANGE[i] end
-- A saved offset further than this either way is not believed.
Plan.ARRANGE_LIMIT = 1500
-- The offsets of the session: set by the module, once, when the session began with
-- "Arrange it yourself" On ({ arrange = 1, offsets, charOffsets }); nil
-- otherwise, and then only the built-in amounts (Plan.BASE_2) are added.
Plan.session = nil

-- 0.20.0: the built-in arrangement, number 2 (spec 2026-11-25-0.20.0-after-first-sitting.md,
-- 2): what was arranged at the first device sitting of 0.18.0 (the saved file of
-- 2026-11-25, its "arrange: apply:" and "arrange: offset:" lines), as amounts { x, y } added
-- to the spots worked out in this file (arrangement 1, up to 0.19.0). They are added in one
-- place, Plan.Moved, where a saved offset is added too, so every reader of the plan sees
-- them and the twins stay exact mirrors (equal up, opposite across). The map is not here:
-- its saved "0, -2" would put it under the screen's edge, where the game does not let an
-- Edit Mode piece go (see MAP.square above).
--
-- Where every piece ends up on screen, who places it, and the areas kept free are written
-- down in docs/SCREEN-MAP.md (its numbers are what Plan.Rects returns). A change to a spot,
-- a size or the list of pieces in this file changes that page in the same commit.
Plan.BASE_2 = {
    ["inner left diamond"] = { 0, -16 }, ["inner right diamond"] = { 0, -16 },
    ["outer left diamond"] = { 0, -16 }, ["outer right diamond"] = { 0, -16 },
    ["LB targeting picture"] = { 94, -56 }, ["RB targeting picture"] = { -94, -56 },
    ["player bar"] = { -18, -16 }, ["target bar"] = { 18, -16 },
    ["buffs and debuffs"] = { 0, 4 },
}
-- The number saved offsets are counted from: saved as opts.arrangeBase (the Edit Mode
-- pieces') and ctrlArrange.base (each character's live pieces'); none saved means 1.
Plan.ARRANGEMENT = 2

-- A piece's built-in amount: x, y (0, 0 for a piece that has none).
function Plan.Base(key)
    local b = Plan.BASE_2[key]
    if b and Plan.ARRANGE_BY[key] then return b[1], b[2] end
    return 0, 0
end

-- A saved offset's two numbers, or nil when it is not a table of two finite numbers within
-- ARRANGE_LIMIT (such a value counts as no offset: never an error).
function Plan.Usable(e)
    if type(e) ~= "table" then return nil end
    local x, y = e.x, e.y
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y
        or math.abs(x) > Plan.ARRANGE_LIMIT or math.abs(y) > Plan.ARRANGE_LIMIT then
        return nil
    end
    return x, y
end

-- A piece's saved offset from its built-in spot: dx, dy in UI units (x right, y up); 0, 0
-- when there is none. v: an options table that has an `arrange` value decides for itself
-- (1: its offsets, v.offsets for the Edit Mode pieces and v.charOffsets for the live ones;
-- anything else: none); any other v (a Spell panel size, nil) means the session's
-- (Plan.session). A value that is not usable, or whose key names no piece, counts as none.
function Plan.Offset(v, key)
    local src = v
    if type(src) ~= "table" or src.arrange == nil then src = Plan.session end
    if type(src) ~= "table" or src.arrange ~= 1 then return 0, 0 end
    local def = Plan.ARRANGE_BY[key]
    if not def then return 0, 0 end
    local store = def.kind == "live" and src.charOffsets or src.offsets
    local x, y = Plan.Usable(type(store) == "table" and store[key] or nil)
    if not x then return 0, 0 end
    return x, y
end

-- 0.22.0 (large spell panels, built in at 0.26.0): how far the diamonds rise, before any saved
-- offset: the shortfall of their bottom under 1, found from the built-in numbers only (0 at 100%
-- and below). The two targeting pictures rise by the same amount.
-- v nil: the session's size (Plan.size), as the slim bars, the Arrange window and the targeting
-- pictures ask with no argument.
function Plan.PanelLift(v)
    if v == nil then v = Plan.size end
    local _, by = Plan.Base("inner left diamond")
    local face = Plan.Face(v)
    local bottom = Plan.FACE_Y + by - (face.dy + face.button / 2)
    return bottom < 1 and 1 - bottom or 0
end

-- 0.22.0 (spec item 6, the target menu): the target's menu, which the game opens with
-- menu:SetPoint("LEFT", self, "RIGHT") on its own target frame (Blizzard_UnitFrame/Mainline/
-- TargetFrame.lua:674-676), follows that frame's right edge. With Slim bars On the frame is
-- invisible, so our layout puts it higher and the menu opens above the tooltip corner and the
-- target of target bar. The target of target hangs on the frame (Plan.TOT_SPOT) and rises with it.
-- The tap guards (SlimBars.lua, PlaceGuards) read the game's frames' places, so they stand on the
-- lifted frames once the layout is loaded. 174: the tooltip (TOOLTIP.h) and the target of target
-- bar's room over the corner (spec item 6, mockup "Target menu").
Plan.MENU_LIFT = 174

-- Whether the target frame is written higher for v: v is an options table with Slim bars On
-- (a Spell panel size number, or nil, never lifts it).
function Plan.MenuActive(v)
    return type(v) == "table" and Fill(v).slim == 1
end

-- 0.22.0 (large spell panels): how far the slim bars group rises, one amount for every part and
-- both sides, before the saved offsets: exactly enough that the cast bar's bottom is
-- Plan.PANEL_CAST_CLEAR above the lifted diamonds' top (0 where it already is). Built-in numbers only, so a diamond or bar the player moved does not move the group.
Plan.PANEL_CAST_CLEAR = 2
function Plan.SlimLift(v)
    if v == nil then v = Plan.size end -- the session's size, as Plan.PanelLift
    local S = Plan.SlimSize() -- 0.25.0: the taller cast bar while Text at 16 is On
    local _, dby = Plan.Base("inner left diamond")
    local face = Plan.Face(v)
    local top = Plan.FACE_Y + dby + Plan.PanelLift(v) + face.dy + face.button / 2
    local _, tby = Plan.Base("target bar")
    local castBottom = S.y - S.cast.gap - S.cast.h + tby
    local need = top + Plan.PANEL_CAST_CLEAR - castBottom
    return need > 0 and need or 0
end

-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42.md, §3): the pieces beside the map make room for it
-- as the Map size grows. The map grows up and sideways from a fixed bottom; the two targeting
-- pictures slide outward and both wheel clusters rise, each by the least that keeps it
-- Plan.MAP_CLEAR clear of the map. Only a piece with no saved offset in use moves (Arrange Off, or
-- On and the piece never moved): a moved piece stays where the player put it (Plan.Moved).
--   CLEAN_MAXES   for each look, the highest Map size at which the built-in arrangement has no
--                 overlap (Plan.Overlaps, the round map as its circle), Spell panel sizes 80 to 120,
--                 the swing timers and your cast bar counted (Plan.CleanMax). Round 110: at 120 the
--                 swing timers over the map reach your cast bar. Square 100: at 110 its edge box
--                 (109.9 either side) reaches the inner spell panels (103), which this does not move.
--                 Above it nothing shifts further, and the Map size row says so.
--   MAP_CLEAR     the gap kept between the map and a piece that makes room for it
--   SHOULDER_STOP the slim bars' inner edge: a targeting picture never goes past it
Plan.CLEAN_MAXES = { round = 110, square = 100 }
Plan.MAP_CLEAR = 4
Plan.SHOULDER_STOP = 236

-- The clean ceiling for v's look (as Plan.MapLook takes it).
function Plan.CleanMax(v)
    return Plan.MapLook(v) == 1 and Plan.CLEAN_MAXES.square or Plan.CLEAN_MAXES.round
end

-- The Map size row's help line for v's look, shown only above its Plan.CleanMax.
Plan.RELOAD_HELP = "Applies after a reload."

function Plan.MapSizeHelp(v)
    return "Above " .. Plan.CleanMax(v) .. "%, the map covers nearby pieces. Tap Arrange the screen to move them."
end

-- Whether piece `key` has a saved offset in use for v (as Plan.Offset takes it).
function Plan.HasOffset(v, key)
    local x, y = Plan.Offset(v, key)
    return x ~= 0 or y ~= 0
end

-- The two wheel clusters' rectangles, with the bottom anchor wy above its built-in spot: each
-- sub-menu button, 38 across (CIRCULAR_BUTTON_EXPANDED_SIZE,
-- Blizzard_GamepadActionBars/ActionBarStyles.lua:20), and its prompt under it (PROMPT). A fresh table.
function Plan.WheelParts(wy)
    local out = {}
    for _, side in ipairs({ -1, 1 }) do
        local by, py = SPOTS.bottom.y - 50 + wy, PROMPT.y + wy
        out[side < 0 and "LB+LT button" or "RB+RT button"] = { side * 138 - 38 / 2, by - 38 / 2, side * 138 + 38 / 2, by + 38 / 2 }
        out[side < 0 and "LB+LT prompt" or "RB+RT prompt"] = { side * PROMPT.x - PROMPT.w / 2, py - PROMPT.h / 2,
            side * PROMPT.x + PROMPT.w / 2, py + PROMPT.h / 2 }
    end
    return out
end

-- The map's box at the size the pieces make room for: the Map size, but never above Plan.CleanMax.
function Plan.RoomBox(v)
    return Plan.MapBox({ mapLook = Plan.MapLook(v), mapSize = math.min(Plan.MapSize(v), Plan.CleanMax(v)) })
end

-- The targeting pictures' inner edge (the distance of the inner side from the centre line, the same
-- on both sides) for v, and as a second value the edge before the map's size counts (84; the
-- square's 104, Plan.MAP_SQUARE.shouldersOut). Round: max(84, 99k + 8), Plan.MAP_CLEAR past the
-- map's right edge (4 + 99k: the round map's centre is 4 right of the screen's, so the right side is
-- the nearer one and the left mirrors it). Square: max(104, 99k + 5), past its edge box (99k + 1).
-- Never so far out that the picture (SHOULDER.w) passes Plan.SHOULDER_STOP. key (optional): that
-- picture; with a saved offset in use its edge is the one before the map's size counts.
function Plan.ShoulderEdge(v, key)
    local look = Plan.MapLook(v)
    local built = -(Plan.SHOULDERS.left[2] + Plan.Base("LB targeting picture")) + (look == 1 and Plan.MAP_SQUARE.shouldersOut or 0)
    if key ~= nil and Plan.HasOffset(v, key) then return built, built end
    local want = math.min(Plan.RoomBox(v)[3] + Plan.MAP_CLEAR, Plan.SHOULDER_STOP - SHOULDER.w)
    return math.max(built, want), built
end

-- How far up both wheel clusters rise for v: 0 while no part of them reaches the map (the round
-- map's circle, the square's edge box); else the least whole number of units that puts every part
-- Plan.MAP_CLEAR clear of it. 0 with a saved offset in use for "spell wheels".
function Plan.WheelLift(v)
    if Plan.HasOffset(v, "spell wheels") then return 0 end
    local _, lift = Plan.SizeShift(v, "spell wheels")
    return lift
end

-- What the map's size adds to piece `key`'s spot when it has no saved offset in use: dx, dy
-- (0, 0 for every piece but the two targeting pictures and the spell wheels). Plan.Moved adds it;
-- Arrange.lua starts a first step from it, so a piece does not jump when it is first moved.
function Plan.SizeShift(v, key)
    if key == "LB targeting picture" or key == "RB targeting picture" then
        local edge, built = Plan.ShoulderEdge(v)
        local d = edge - built
        return key == "LB targeting picture" and -d or d, 0
    end
    if key ~= "spell wheels" then return 0, 0 end
    local box, clear = Plan.RoomBox(v), Plan.MAP_CLEAR
    local round = Plan.MapLook(v) ~= 1
    local cx, cy, radius = (box[1] + box[3]) / 2, (box[2] + box[4]) / 2, (box[3] - box[1]) / 2
    local touch, lift = false, 0
    for _, q in pairs(Plan.WheelParts(0)) do
        local dx = math.max(q[1] - cx, 0, cx - q[3])
        if round then
            local dy = math.max(q[2] - cy, 0, cy - q[4])
            if math.sqrt(dx * dx + dy * dy) < radius - 1e-9 then touch = true end
            if dx < radius + clear then
                lift = math.max(lift, cy + math.sqrt((radius + clear) ^ 2 - dx * dx) - q[2])
            end
        else
            if math.min(q[3], box[3]) - math.max(q[1], box[1]) > 1e-9 and math.min(q[4], box[4]) - math.max(q[2], box[2]) > 1e-9 then
                touch = true
            end
            if q[1] < box[3] + clear and q[3] > box[1] - clear then lift = math.max(lift, box[4] + clear - q[2]) end
        end
    end
    return 0, touch and math.ceil(lift - 1e-9) or 0
end

-- How far a piece is from the spot worked out in this file: its built-in amount (always)
-- plus its saved offset (v as Plan.Offset takes it). What the plan adds to a piece's spot.
-- 0.29.0: with no saved offset in use, plus what the map's size adds (Plan.SizeShift).
--
-- 0.22.0 (spec item 10, large spell panels): with the row On, a diamond whose bottom
-- would fall under 1 (the screen's bottom edge; the game keeps nothing lower) is raised by
-- exactly the shortfall, before the saved offset is added. Why it showed "with Arrange Off":
-- the built-in -16 (Plan.BASE_2) is added in every state, Arrange or not, so a diamond's
-- centre is 66 - 16 = 50 up at every size and its bottom is 50 minus half its height: 1 at
-- 100%, about -3.9 at 110% and -8.8 at 120%. Arrange On with nothing moved is the same.
-- Both rings and both twins have the same height and base, so they are raised alike.
Plan.Moved = function(v, key)
    local bx, by = Plan.Base(key)
    local x, y = Plan.Offset(v, key)
    if type(key) == "string" and key:find(" diamond$") then by = by + Plan.PanelLift(v) end
    if x == 0 and y == 0 then
        local sx, sy = Plan.SizeShift(v, key)
        bx, by = bx + sx, by + sy
    end
    return bx + x, by + y
end

-- 0.20.0: saved offsets carried over to the built-in arrangement they are counted from now.
-- store: a table of saved offsets, changed in place; mark: the arrangement they were saved
-- for (nil: 1). Below Plan.ARRANGEMENT, each piece's amount is subtracted from its offset, so
-- built-in plus offset is exactly what it was (an offset that ends at 0, 0 is removed).
-- kind: only the pieces of that kind ("apply", "live"; nil: all). everyPiece: also a piece
-- with no usable offset saved, which stood at the old built-in spot and so gets minus its
-- amount (for a store whose offsets were in use: the screen must not move). Returns what
-- changed: { { key =, fromX =, fromY =, x =, y = }, ... } in Plan.ARRANGE's order. Pure.
function Plan.MigrateBase(store, mark, kind, everyPiece)
    local changed = {}
    if type(store) ~= "table" or (type(mark) == "number" and mark >= Plan.ARRANGEMENT) then return changed end
    for _, def in ipairs(Plan.ARRANGE) do
        local bx, by = Plan.Base(def.key)
        if (bx ~= 0 or by ~= 0) and (kind == nil or def.kind == kind) then
            local e = store[def.key]
            local ox, oy = Plan.Usable(e)
            if ox or everyPiece then
                ox, oy = ox or 0, oy or 0
                local nx, ny = ox - bx, oy - by
                if nx == 0 and ny == 0 then
                    store[def.key] = nil
                else
                    if type(e) ~= "table" then
                        e = {}
                        store[def.key] = e
                    end
                    e.x, e.y = nx, ny
                end
                changed[#changed + 1] = { key = def.key, fromX = ox, fromY = oy, x = nx, y = ny }
            end
        end
    end
    return changed
end

-- 0.15.0 (spec 2026-11-24-controller-layout-0.15.0-panel-size.md): the Spell panel
-- size, saved as opts.panelSize (not opts.size: 0.11.x left an unused `size` in saved
-- files). Fill keeps only 0, 1 and 2, so this one is checked on its own.
-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, A4): the settings of the Screen layout tab in one
-- line for the debug log (Core.lua writes it after each session's header), from the saved options:
-- "layout settings: slim=1 map=square size=100 panels=100 team=on quests=off debuffs=auto timers=on aside=on"
function Plan.SettingsLine()
    local db = PE.db
    local o = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout
    if type(o) ~= "table" then o = {} end
    local function OnOff(key) return o[key] == 1 and "on" or "off" end
    local mode = o.debuffMode
    return "layout settings: slim=" .. (o.slim == 1 and 1 or 0)
        .. " map=" .. (Plan.MapLook(o) == 1 and "square" or "round")
        .. " size=" .. tostring(Plan.MapOf(o).size)
        .. " panels=" .. tostring(Plan.PanelSize(o))
        .. " team=" .. OnOff("b25Party")
        .. " quests=" .. OnOff("b25Quests")
        .. " debuffs=" .. (mode == 1 and "on" or mode == 2 and "off" or "auto")
        .. " timers=" .. OnOff("b22Timers")
        .. " aside=" .. OnOff("b24StepAside")
end

Plan.PANEL_SIZES = { 80, 90, 100, 110, 120 }
Plan.PANEL_SIZE_DEFAULT = 100

-- The Spell panel size in percent: one of the five, else 100. `v` is the options table,
-- a size, or nil.
function Plan.PanelSize(v)
    if type(v) == "table" then v = v.panelSize end
    for _, size in ipairs(Plan.PANEL_SIZES) do
        if v == size then return size end
    end
    return Plan.PANEL_SIZE_DEFAULT
end

-- Every number the Spell panel size changes, for size v (as Plan.PanelSize takes it), s
-- the size as a fraction:
--   face        the picture 42s and its steps 46s / 28s; w, h the diamond (134s by 98s)
--   inner, outer  the diamonds' centres' distance from the screen's centre: the inner
--               edge stays at 103, inner = 103 + 67s, outer = inner + 134s + 12
--   frameY      the player and target frames' bottom: 56 while the outer diamonds end
--               12 short of the frames (up to 100%); else just above the diamonds,
--               66 + 49s + 8 rounded up (128 at 110%, 133 at 120%), so the frames stay
--               at 395 across and the target's cast bar (123 to 273 right of the
--               frame) stays on the screen
--   barScale, barStep  the real bars at 60% times s, 21s above and under the diamonds'
--               centre
local function Geometry(v)
    local s = Plan.PanelSize(v) / 100
    local face = { button = FACE.button * s, dx = FACE.dx * s, dy = FACE.dy * s }
    local w, h = 2 * face.dx + face.button, 2 * face.dy + face.button
    local inner = INNER_EDGE + w / 2
    local outer = inner + w + RING_GAP
    local frameY = FRAME_Y
    if outer + w / 2 > FRAME_X - RING_GAP + 1e-9 then frameY = math.ceil(FACE_Y + h / 2 + 8 - 1e-9) end
    return { s = s, face = face, w = w, h = h, inner = inner, outer = outer, frameY = frameY,
        barScale = REAL_BAR_SCALE * s, barStep = REAL_BAR_STEP * s }
end

-- The player, pet and target frames' spots for size v.
-- 0.22.0 (the target menu): with Slim bars On the target frame, which is invisible then, is written
-- Plan.MENU_LIFT higher (Plan.MenuActive), on top of the rise at the larger Spell panel sizes.
local function Frames(v)
    local y = Geometry(v).frameY
    return {
        Player = { "BOTTOMRIGHT", UI, "BOTTOM", -FRAME_X, y },
        Pet = { "BOTTOMRIGHT", UI, "BOTTOM", -FRAME_X, y + UNIT.h + SMALL_GAP },
        Target = { "BOTTOMLEFT", UI, "BOTTOM", FRAME_X, Plan.MenuActive(v) and y + Plan.MENU_LIFT or y },
    }
end

-- The picture sizes for size v: { button, dx, dy }, a fresh table.
function Plan.Face(v)
    return Geometry(v).face
end

-- 0.23.0 (spell wheels, built in at 0.26.0): a spell's own wheel opens
-- centred on the real button it comes from (GamepadFlyoutMixin:AttachToButton,
-- Blizzard_GamepadActionBars/FlyoutRadial.lua:200-224, which never keeps it inside the screen),
-- its choices 60 out with 36-unit icons (FlyoutRadial.lua:25, 28): about 78 clear all round. The
-- lowest button sits 18 under its bar's centre (ActionBarStyles.lua:180-187) and 2 more while
-- pressed (ActionBarStyles.lua:11-12, 140-143), so a bar's centre needs about 98 up. The bars'
-- own spot: x either side of the centre, y up from the screen's bottom.
Plan.WHEELS = { x = 170, y = 100 }
-- Where each real bar group's centre goes, and its scale, for size v (nil: 100%). x and
-- y are UI units from the screen's bottom centre.
-- 0.18.0: the two bars of a side follow that side's inner spell panel when it is moved, and
-- the bottom anchor (the sub-menu buttons and the wheels) follows "spell wheels", up and down.
-- 0.23.0 (spec 2026-11-30-0.23.0-batch.md, item 2; built in at 0.26.0): the four bars have a spot
-- of their own, Plan.WHEELS (main and LT at its x to the left, RT and LT+RT at its x to the
-- right), whatever the Arrange moves of the panels. asOff: the spots of before the wheels (for the
-- log's "were").
local function BarSpots(v, asOff)
    local g = Geometry(v)
    local up, down = FACE_Y + g.barStep, FACE_Y - g.barStep
    local lx, ly = Plan.Moved(v, "inner left diamond")
    local rx, ry = Plan.Moved(v, "inner right diamond")
    local _, wy = Plan.Moved(v, "spell wheels")
    local bottom = DeepCopy(SPOTS.bottom)
    bottom.y = bottom.y + wy
    if not asOff then
        local w = Plan.WHEELS
        return {
            top = { x = -w.x, y = w.y, s = g.barScale },
            left = { x = -w.x, y = w.y, s = g.barScale },
            right = { x = w.x, y = w.y, s = g.barScale },
            both = { x = w.x, y = w.y, s = g.barScale },
            bottom = bottom,
        }
    end
    return {
        top = { x = -g.inner + lx, y = up + ly, s = g.barScale },     -- main bar (no trigger)
        left = { x = -g.inner + lx, y = down + ly, s = g.barScale },  -- LT bar
        right = { x = g.inner + rx, y = up + ry, s = g.barScale },    -- RT bar
        both = { x = g.inner + rx, y = down + ry, s = g.barScale },   -- LT + RT bar
        bottom = bottom,
    }
end
Plan.BarSpots = BarSpots

-- 0.24.0 (spec item 13, "A1", built in at 0.26.0): with our pictures off, the game's four
-- full-size bars go in a 2 by 2 block just above the map instead: main and RT up, LT and LT+RT
-- under them, 4 apart across (each bar is 208 wide), at full scale. Centres from the screen's
-- bottom centre. Every spell's wheel fits: a bar's centre needs about 98 up (see WHEELS).
-- The spec's x of -104 and 112 (8 apart) put the right bars 8 into the game's tooltip with Slim
-- bars Off at Spell panel sizes 110% and 120% (it reaches in to 207.7); the block is the width
-- between the chat's right edge (-215.7) and the tooltip's left (207.7), so it sits 1.7 in on each side (420 wide in a 423.4 gap).
Plan.FULL_HIGH = {
    top = { x = -110, y = 385, s = 1 },
    left = { x = -110, y = 290, s = 1 },
    right = { x = 102, y = 385, s = 1 },
    both = { x = 102, y = 290, s = 1 },
}
-- The same for when our pictures are off (see FULL_SPOTS).
function Plan.FullBarSpots()
    local spots = DeepCopy(Plan.FULL_HIGH)
    spots.bottom = DeepCopy(FULL_SPOTS.bottom)
    return spots
end

-- The four spots a diamond can be drawn at, for size v (nil: 100%; see Geometry):
-- { inner = { left, right }, outer = { left, right } }, each { x, y }, a fresh table.
local function FaceSpots(v)
    local g = Geometry(v)
    local spots = {
        inner = { left = { x = -g.inner, y = FACE_Y }, right = { x = g.inner, y = FACE_Y } },
        outer = { left = { x = -g.outer, y = FACE_Y }, right = { x = g.outer, y = FACE_Y } },
    }
    for ring, sides in pairs(spots) do -- 0.18.0: each where the player moved it
        for side, c in pairs(sides) do
            local dx, dy = Plan.Moved(v, ring .. " " .. side .. " diamond")
            c.x, c.y = c.x + dx, c.y + dy
        end
    end
    return spots
end
Plan.FaceSpots = FaceSpots

-- Which half of which bar is drawn where, per state (see FACE_STATES): { rest, lt, rt,
-- both }, each a list of { group = "main"|"lt"|"rt"|"both", half = "dpad"|"face",
-- spot = "innerLeft"|"outerLeft"|"innerRight"|"outerRight", quiet = true|nil }, a fresh copy.
function Plan.FaceStates()
    return DeepCopy(FACE_STATES)
end

-- A frame's rectangle from its anchor point (on UIParent's bottom) and its size.
local function RectAt(point, x, y, w, h)
    local left = (point:find("LEFT") and x) or (point:find("RIGHT") and x - w) or x - w / 2
    local bottom = (point:find("BOTTOM") and y) or (point:find("TOP") and y - h) or y - h / 2
    return { left, bottom, left + w, bottom + h }
end

-- 0.16.0: the chat box bottom left, BOTTOMLEFT 17 in, 450 by 170 (its Edit Mode width and
-- height, 250 to 800 and 120 to 800: Blizzard_EditMode/Shared/EditModeSettingDisplayInfo.lua:
-- 564-584, stored as hundreds and the rest: EditModeSystemTemplates.lua:2237-2290). Its bottom
-- 6 over the higher of the pet frame's top and the round button's top, rounded up, so it rises
-- with the frames (see Rising).
local CHAT = { x = 17, w = 450, h = 170, over = 6 }
-- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §3): the chat's edit box, where you
-- type: TOPLEFT on the chat's BOTTOMLEFT, -5 and -2, 32 tall, its right edge 8 past the scroll bar's
-- (Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.xml:555-559). The scroll bar stands just past
-- the chat's right edge (its TOPLEFT on the chat's TOPRIGHT, FloatingChatFrame.lua:111) and is 8
-- wide (Blizzard_SharedXML/Shared/Scroll/MinimalScrollBar.xml:16): the box ends 16 past the chat.
-- Plan.ChatEditBox gives that rectangle. Plan.Rects adds the box to the chat's rectangle while the
-- game's timers are placed (Plan.TimersActive), where only the free strip and the bars on the left
-- wall are under the chat: down to the box's bottom and 5 further left, but not the 16 past the
-- right edge, which would widen the chat over its whole height (layout_test.lua checks the box's
-- own rectangle against every piece). Elsewhere the chat stands 6 over the pet frame and the round
-- button (Rising), which the box has always hung over while you type; those layouts keep the chat's
-- own rectangle.
local CHAT_EDIT = { left = 5, gap = 2, h = 32, right = 16 }
-- 0.29.0 (spec 2026-12-16-0.29.0-after-test-42.md, §8): the game's Battle.net notification (a friend
-- comes online, and so on), BNToastFrame (Blizzard_BNet/BNet.xml:3), kept clear by the PE button's
-- default spot only (Plan.HubSpot); no other piece moves for it, and nothing of the game's is read
-- for it at run time. It hangs over the chat:
--   up      ChatAlertFrame's bottom left is 27 over the top left of the chat's button column
--           (ChatFrame1ButtonFrame; Blizzard_ChatFrameBase/Shared/ChatAlertFrameMixin.lua:7, which
--           sets 0, 27 over the XML's -1, 27 of Blizzard_ChatFrame/Mainline/FloatingChatFrameAlertFrame.xml:7)
--   column  that column's left from the chat's left: it is 29 wide (FloatingChatFrame.xml:503-504),
--           its top right 3 left of and 3 under the chat's background's top left
--           (FloatingChatFrame.lua:1563), which is 2 left of and 3 over the chat's own
--           (FloatingChatFrame.xml:6-8): 29 + 3 + 2 = 34 left, its top level with the chat's top.
--           The Gamepad UI hides the column (FloatingChatFrame.lua:166-168) but it keeps its place.
--   under   the alerts stack up from ChatAlertFrame, lowest number first, each on the top of the one
--           before (Blizzard_FrameXML/Mainline/AlertFrames.lua:417-427, 441-459, 57-73). Under the
--           notification (its number 1, Blizzard_BNet/Mainline/BNet.lua:32-35) stands the
--           text-to-speech frame (number 0, Blizzard_ChatFrame/Shared/TextToSpeech.lua:13-16), 26 tall
--           and shown (Shared/TextToSpeech.xml:3-4). The friends button (number 0 too, 32 tall) is
--           shown only with mouse and keyboard (Blizzard_QuickJoin/QuickJoinToast.lua:93-100), so
--           it is not counted.
--   w, h    the template's size, 250 by 50 (Blizzard_SocialToast/SocialToast.xml:45)
--   tallest a friend coming online shows three lines and is 63 tall (BNet.lua:216-236, 291-296)
--   clear   the gap kept between the PE button and the notification's top
--   spare   used only for the PE button's clearance, not for the rectangle: the friends button
--           (32 tall) stacked under the notification too, the highest place it can sit. On the
--           device the button covered most of it, more than the rectangle above gives
--           (docs/ARCHITECTURE.md)
--   gamepadChat  the game's Gamepad preset puts the chat at BOTTOMLEFT 55, 90, 120 tall
--           (Blizzard_EditMode/Mainline/EditModePresetLayouts.lua:1406-1416): the plain default
--           spot (Hub.lua, without the Screen layout) is checked against it.
Plan.TOAST = { up = 27, w = 250, h = 50, column = 34, under = 26, tallest = 63, clear = 6, spare = 32,
    gamepadChat = { x = 55, y = 90, h = 120 } }

-- The notification's rectangle over a chat whose left edge is chatLeft (from the screen's left
-- edge) and whose top is chatTop (up): { left, bottom, right, top } from the screen's bottom
-- centre, as Plan.Rects gives rectangles. The part left of the screen's edge is cut off.
function Plan.ToastRectAt(chatLeft, chatTop)
    local T = Plan.TOAST
    local left, bottom = chatLeft - T.column, chatTop + T.up + T.under
    return { -SCREEN_W / 2 + math.max(left, 0), bottom, -SCREEN_W / 2 + left + T.w, bottom + T.tallest }
end
-- The buffs and debuffs, as one area: the game's default rows of 11 buffs and 8
-- debuffs, each icon 30 by 40 (Blizzard_BuffFrame/BuffFrameTemplates.xml:5) with 10
-- between (IconPadding 5, EditModeSettingDisplayInfo.lua:496-503;
-- Mainline/EditModePresetLayouts.lua:434-458), the frame (icon + 10) a slot
-- (BuffFrame.lua:289-302), plus the 15 wide fold-out button (BuffFrame.xml:15), 455 wide.
-- 0.16.0: TOPRIGHT, 10 left of the quest tracker's left edge (x -275); the buff row's top 4
-- under the XP bars' bottom (36 down, so 40 down), the debuff row 38 under it (78 down) as
-- before; the area reaches the debuff row's bottom, 78 + 50 down.
local AURA_X = TRACKER.x - TRACKER.w - 10
local AURA_TOP = XP_TOP_Y - 2 * XP_H - 4
local AURA_DEBUFF_GAP = 38
local AURAS = { right = AURA_X, top = AURA_TOP, w = 11 * 40 + 15, bottom = AURA_TOP - AURA_DEBUFF_GAP - 50 }

-- 0.16.0: the tooltip, the Edit Mode system HudTooltip
-- (Blizzard_APIDocumentationGenerated/EditModeManagerConstantsDocumentation.lua:749), whose
-- frame is GameTooltipDefaultContainer (Blizzard_GameTooltip/Mainline/GameTooltip.xml:242-247,
-- 250 by 150, the game's spot BOTTOMRIGHT -9, 85). The tooltip is pinned by the container's
-- own corner (GameTooltip_SetDefaultAnchor, Blizzard_SharedXML/SharedTooltipTemplates.lua:87-113),
-- so BOTTOMRIGHT puts the tooltip's bottom right corner on the spot and it grows up and left.
-- The spot: 10 in from the right edge, 6 over the target of target's top. Taken at 200 by 100
-- for the overlap check. Where that would reach the quest tracker (at 110% and 120%, where the
-- frames rise), it moves left and lines up with the buffs' right edge, 10 clear of the tracker.
local TOOLTIP = { x = -10, over = 6, w = 200, h = 100 }

-- 0.17.0: the slim bars (spec 2026-11-24-0.17.0-slim-bars.md, "Where each bar is"). On a
-- table, not locals: this file is at Lua's limit of 200 locals. UI units; a pixel of the
-- design's 1280 by 720 screen is 768 / 720 units.
--   x, y, w, h  a main bar (player left, target right, mirrored): its inner edge 218 from the
--               centre, 4 outside the LB / RB targeting pictures (Plan.SHOULDERS, 178 to 214);
--               its bottom 141 up (the design's 132 px); 280 by 28 (264 by 26 px)
--   health, power  inside a main bar: 1 border, the power bar 6, 1 line, the health bar 19,
--               1 border
--   cast        the target's cast bar: 12 tall, 2 under the target bar (127 to 139 up
--               before the built-in -16; the diamonds, centred 50 up after their -16, end
--               118.6 up at 120%, so with the large spell panels on the group rises, Plan.SlimLift)
--   small       the pet bar and the target of target bar: 136 by 17 (128 by 16 px), 3 over
--               the main bars, lined up with their outer ends
--   boxes       the room kept for the buff and debuff boxes, which are not built yet: a row
--               21 tall (20 px); the pet's 3 over the pet bar, the target's over the target
--               bar and 4 short of the target of target bar
--   tooltip     the tooltip's corner while the slim bars are on: BOTTOMRIGHT -10, 10, where
--               the game's target frame was
-- The same at every Spell panel size: nothing here scales or moves.
Plan.SLIM = { x = 218, y = 141, w = 280, h = 28, health = 19, power = 6,
    cast = { h = 12, gap = 2 }, small = { w = 136, h = 17, gap = 3 },
    boxes = { h = 21, gap = 3, short = 4 }, tooltip = { x = -10, y = 10 } }

-- The slim bars' rectangles, { name = { left, bottom, right, top } } in UI units from the
-- screen's bottom centre, a fresh table: the five bars and the two rows kept for the boxes.
-- SlimBars.lua places from these, and Plan.Rects lists them while the switch is on.
-- 0.18.0: v as Plan.Moved takes it; each side's rectangles carry that side's offset (the
-- pieces "player bar" and "target bar" of Plan.ARRANGE).
-- 0.23.0 (spec 2026-11-30-0.23.0-batch.md item 3, built in at 0.26.0): the letters
-- "zzz" just past the player bar's inner end (the end toward the screen's middle, its right
-- end), level with the bar, while the player rests. gap: from the bar's right end; w, h: the
-- mark's room (14 point letters; h is the bar's height). SlimBars.lua draws the mark. It moves with the player bar (Plan.ARRANGE).
Plan.REST = { gap = 4, w = 26, h = 28 }

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, §2): the status icons' size, the option
-- statusSize (the row "Status icon size"), 100 to 250 in steps of 25: the zzz's letters
-- (Plan.SlimText().rest), the in-fight swords (20 square, SlimMarks.lua), the zzz's room (Plan.REST)
-- and both PvP marks (Plan.B25.pvp and targetPvp). 100 is the 0.30.7 look in every number. Saved
-- with the layout options, not in Plan.DEFAULTS (Fill keeps only 0, 1 and 2), and never part of
-- what the game's layout is written with (Snap.WroteNow). Where each one stands: Plan.StatusSpots.
-- A later round can add other groups of icons the same way: one saved number and one size each.
Plan.STATUS_SIZE = { min = 100, max = 250, step = 25, default = 150 }

-- The option statusSize for v (an options table; else, or when it has none, the saved options) when
-- it is one of the steps 100, 125, ..., 250; anything else is 150.
function Plan.StatusSize(v)
    local s = type(v) == "table" and v.statusSize or nil
    if s == nil then
        local db = PE.db
        local saved = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout
        s = type(saved) == "table" and saved.statusSize or nil
    end
    local B = Plan.STATUS_SIZE
    if type(s) == "number" and s == math.floor(s) and s >= B.min and s <= B.max and (s - B.min) % B.step == 0 then
        return s
    end
    return B.default
end

-- The same as a factor: 1 at 100%, 2.5 at 250%.
function Plan.StatusScale(v) return Plan.StatusSize(v) / 100 end

-- 0.24.0 (spec 2026-11-30-0.24.0-batch.md, items 2 to 12): the marks that went with the game's unit
-- frames, drawn by SlimMarks.lua on our slim bars, each behind its own row (Batch.lua), Off by
-- default. UI units; "past the inner end" is toward the screen's middle. On a table, not locals.
--   gap        between a bar's end and a mark past it
--   pvp        your PvP mark: past the player bar's inner end and the zzz's room (Plan.REST),
--              centred on the bar
--   targetPvp  the target's: past the target bar's outer end, level with the cast bar
--   happy      the pet's happiness: past the pet bar's inner end, level with it
--   combo      five points (size, step from one to the next): past the target bar's inner end,
--              centred on the bar
--   marker     past the target bar's outer end: the raid marker level with the target of target
--              bar, the quest-boss mark centred on the target bar
--   mana       a druid's mana in a form: under the player bar, as long as it
--   debuffs    your debuffs on the target: from the target boxes room's bottom left, a second row
--              above the first (one row while the game's buff timer bars stand on the Right, over
--              that room: Plan.TimerSpots)
--   totems     a shaman's totems, inside the pet row from the pet bar's left end
--   petPower   inside the pet bar, along its bottom
--   edge       the aggro and kind edges, drawn inside a bar (thick: a boss or a rare elite)
--   totemGuard the tap guard over the game's totem buttons (SlimMarks.lua)
-- Marks drawn inside a bar (totems, pet power, the edges, the cast bar's icon and shield) have no
-- rectangle of their own.
Plan.MARKS = {
    gap = 4,
    pvp = { w = 15, h = 15 },
    targetPvp = { w = 12, h = 12, gap = 5 },
    happy = { w = 17, h = 17 },
    combo = { n = 5, size = 8, step = 10, gap = 5 },
    marker = { size = 17, gap = 5 },
    mana = { h = 4, gap = 2 },
    debuffs = { size = 21, gap = 2, perRow = 6, rows = 2 },
    totems = { n = 4, size = 17, gap = 2 },
    petPower = { h = 3 },
    edge = { thin = 2, thick = 3 },
    totemGuard = { w = 160, h = 45 },
}

-- 0.25.0 (spec 2026-12-03-0.25.0-layout.md, items 1 to 8): every new size and spot, built in at 0.26.0. UI units at UI scale 1; x from the screen's bottom centre unless
-- named. On a table, not locals. Later rounds can add an adjuster for any of these numbers.
--   bars       the slim bars with Text at 16 (Text at 16): these replace Plan.SLIM's sizes; x, y,
--              the boxes and the tooltip stay Plan.SLIM's (Plan.SlimSize). The group grows upward
--              and the marks above it rise with it
--   text       the text sizes with Text at 16 (today 12, 11, 10, 14 and 10): the big bars, the
--              small bars, the cast bar, the zzz, the debuff stack count
--   combo      Marks at 16 (Marks at 16): the five gems, from the target bar's inner (left) end,
--              `gap` above the bar's top. Your debuffs (bigger debuffs) stand over this strip with
--              Marks at 16 Off too. `glow`: the circle behind each gem at 5 points (across)
--   count      0.33.0, the ammo and shard count (SlimCount.lua): one box `gap` under your bar's
--              left end, h high: the item's picture (a square inside the edge), a divider, the
--              number, `pad` each side of it and `digit` for each of its characters; never wider
--              than w (Plan.CountWidth)
--   kind       the elite dragon, past the target bar's inner end (its right edge `gap` from the
--              bar), centred on the bar
--   pvp        your PvP mark at 16; targetPvp the target's, `gap` right of the quest-boss mark,
--              centred on the bar
--   castIcon   the cast bar's icon; edge the aggro and kind edges inside the big and small bars
--   debuffs    your debuffs (bigger debuffs): one row, its bottom `up` above the combo strip's top;
--              numbers, the size of the game's countdown numbers on them (Text at 16 or not)
--   team       the teammate boxes (row b25Party), from the screen's left and bottom edges: each
--              w by h, gap apart; inside, the power strip `power` high at the bottom, the name's
--              row `name` high at the top, the name `pad` in from each side (TeamBoxes.lua)
--   raid       the game's raid frames (raid frames) from the screen's top left, at the game's
--              smallest frame size: five groups in 376 by 188. minW and minH are the least of the
--              game's Frame Width and Frame Height sliders, which store the steps from it
--              (EditModeSettingDisplayInfo.lua:16-22, 277-298); the hint box, when its setting puts it
--              there, stands `gap` under the corner
--   timers     the game's timers by side (timers by side): the small icons from the left and
--              bottom edges. essentialUp is unused since the shared-room ruling: the large icons
--              (Essential) stand at Plan.DebuffSpot, one debuff row higher while Plan.DebuffLift
--   map        the map size row (map size): the game's Minimap Size range and step, in percent;
--              squareOver, the swing timers' gap over the square map's edge box
--   questTimer our quest timer box (row b25Quests), at the quest list's old top right (TRACKER)
--   totems     a shaman's totems with Text at 16 (Plan.TotemSpec): each this many wide and high
--   tooltipDown  with Text at 16 the tooltip's corner (Plan.SLIM.tooltip) stands this much lower,
--              so the taller cast bar stays clear of it (Plan.TooltipSpot)
-- 0.31.0 (§2): the health fill is 24 high, not 25: border 1, power 7, line 1, health 24, border 1
-- make the bar's 34, so the top border is no longer covered.
Plan.B25 = {
    bars = { w = 280, h = 34, health = 24, power = 7, cast = { h = 18, gap = 2 },
        small = { w = 136, h = 22, gap = 3 } },
    text = { bar = 16, small = 16, cast = 16, rest = 16, count = 16 },
    combo = { n = 5, size = 16, step = 18, gap = 3, glow = 22 },
    count = { h = 22, gap = 2, w = 74, pad = 3, digit = 9 },
    kind = { w = 20, h = 16, gap = 3 },
    pvp = { w = 16, h = 16 },
    targetPvp = { w = 16, h = 16, gap = 3 },
    castIcon = 18,
    edge = { big = 3, small = 2 },
    debuffs = { size = 40, gap = 2, perRow = 6, up = 4, numbers = 16 },
    team = { w = 66, h = 62, gap = 4, left = 17, bottom = 37, power = 4, name = 20, pad = 4 },
    raid = { left = 7, top = 7, w = 376, h = 188, frameW = 72, frameH = 36, minW = 72, minH = 36, gap = 4 },
    timers = { utilityLeft = 17, utilityBottom = 8, essentialUp = 4 },
    map = { min = 50, max = 200, step = 10, squareOver = 4 },
    questTimer = { w = 150, h = 24 },
    tooltipDown = 6,
    totems = { size = 22 }, -- 0.31.0 (§2): the pet bar's height (24 stood 2 above its top)
}

-- 0.25.0 (row b25Quests): where our quest timer box hangs on UIParent, the quest list's old top
-- right (TRACKER): point, x, y. Its size is Plan.B25.questTimer (QuestTimer.lua).
function Plan.QuestTimerSpot()
    return "TOPRIGHT", TRACKER.x, TRACKER.y
end

-- 0.24.0's text sizes: the big bars, the small bars, the cast bar, the zzz, the debuff stack count.
Plan.TEXT = { bar = 12, small = 11, cast = 10, rest = 14, count = 10 }

-- Whether a 0.25.0 row of Batch.lua is On (false before Batch.lua is there).
function Plan.B25On(key)
    local batch = PE.Batch
    return type(batch) == "table" and type(batch.On) == "function" and batch.On(key) == true
end

-- The text sizes: Plan.B25.text (Text at 16, built in at 0.26.0).
function Plan.SlimText()
    return Plan.B25.text
end

-- The slim bars' sizes: Plan.B25.bars over Plan.SLIM (a fresh table). Only read.
function Plan.SlimSize()
    local out = {}
    for k, x in pairs(Plan.SLIM) do out[k] = x end
    for k, x in pairs(Plan.B25.bars) do out[k] = x end
    return out
end

-- The group the player is in for v: "party", "raid" or nil (alone, or not known). v.group is set
-- by whoever asks for the plan; the plan itself makes no game call.
function Plan.Group(v)
    local g = type(v) == "table" and v.group or nil
    return (g == "party" or g == "raid") and g or nil
end

-- A shaman's totems: Plan.MARKS.totems, each B25.totems.size (a fresh table).
function Plan.TotemSpec()
    local T = Plan.MARKS.totems
    return { n = T.n, size = Plan.B25.totems.size, gap = T.gap }
end

-- Whether the teammate boxes show for v: the row b25Party On, in a party (not a raid), and Slim
-- bars On in v (as Fill reads it): the boxes run on the bars, so without them no piece is listed.
function Plan.TeamShown(v)
    return Plan.B25On("b25Party") and Plan.Group(v) == "party" and Fill(type(v) == "table" and v or nil).slim == 1
end

-- 0.32.0 (§1): how wide one teammate box is for v (the options, or nil for this session's Spell
-- panel size): as wide as the room between the screen's left edge and the outer left spell panel
-- allows for four boxes, never wider than B25.team.w and never under Plan.TEAM_MIN (the smallest
-- comfortable tap). The room: B25.team.left, four boxes with a gap between them, and one more
-- gap before the panel's left edge on the real screen. At the least width the fourth box may
-- still reach the panel: Plan.Fit says so.
Plan.TEAM_MIN = 43
function Plan.TeamWidth(v)
    local T = Plan.B25.team
    if v == nil then v = Plan.sessionPanel end
    local g = Geometry(v)
    local dx = Plan.Base("outer left diamond")
    local panelLeft = SCREEN_W / 2 - g.outer + dx - g.w / 2 -- from the screen's left edge
    local w = math.floor((panelLeft - T.gap - T.left - 3 * T.gap) / 4 + 1e-9)
    return math.max(Plan.TEAM_MIN, math.min(T.w, w))
end

-- Whether our layout holds the game's party frames at the first teammate box (row b25Party): the
-- row On and Slim bars On in o (as Fill reads it), whatever the group; the boxes run on the bars.
function Plan.PartyActive(o)
    return Plan.B25On("b25Party") and Fill(type(o) == "table" and o or nil).slim == 1
end

-- Whether the raid frames stand in the top left corner for v: in a raid.
function Plan.RaidShown(v)
    return Plan.Group(v) == "raid"
end

-- Whether our layout holds the game's raid frames in the top left corner: always, whatever the
-- group (the game shows them only in a raid).
function Plan.RaidActive()
    return true
end

-- 0.28.0 (spec section 6, Q2): the loss-of-control box (the stun and fear alert) at 70% while the
-- switch "Smaller stun alert" (the module smallStun, Tweaks.lua) is On. The Size slider counts 50% to
-- 200% in steps of 10 (EditModeSettingDisplayInfo.lua:1502-1514), stored as the step from 50%, so
-- 70% is 2 (100% is 5, EditModePresetLayouts.lua:1028-1030). Read from the saved switch, so the
-- plan does not wait for the module to start.
Plan.STUN_SIZE = 2
function Plan.StunOn()
    return PE.db ~= nil and type(PE.db.enabled) == "table" and PE.db.enabled.smallStun == true
end

-- The hint box in a raid for v: 0 Off (hidden), 1 Under the raid frames (the option raidHints,
-- Plan.DEFAULTS). v.raidHints when v is an options table that has
-- it, otherwise the saved options.
function Plan.RaidHints(v)
    local m = type(v) == "table" and v.raidHints or nil
    if m == nil then
        local db = PE.db
        local saved = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout
        m = type(saved) == "table" and saved.raidHints or nil
    end
    return m == 1 and 1 or 0
end

-- How much lower than its own spot the game's hint box stands for v: in the top left corner's
-- raid with the setting Under, under the raid frames (the corner's height and B25.raid.gap); else 0.
function Plan.HintsDown(v)
    if not (Plan.RaidShown(v) and Plan.RaidHints(v) == 1) then return 0 end
    return Plan.B25.raid.h + Plan.B25.raid.gap
end

-- The tooltip's corner while Slim bars are On: x, y of its BOTTOMRIGHT from the screen's bottom
-- right, B25.tooltipDown lower (Text at 16).
function Plan.TooltipSpot()
    local tip = Plan.SLIM.tooltip
    return tip.x, tip.y - Plan.B25.tooltipDown
end

-- Your debuffs' spot with the 0.25.0 numbers (bigger debuffs), and the large timer icons' by side:
-- left, bottom, from the target bar's left and top and the target of target bar's top (S: the
-- slim sizes). Its bottom stands `up` over the combo strip's top, and a small bars' gap over the
-- target of target bar's top, which the six icons reach over.
function Plan.DebuffSpot(left, top, totTop, S)
    local D, C = Plan.B25.debuffs, Plan.B25.combo
    return left, math.max(top + C.gap + C.size + D.up, totTop + S.small.gap)
end

-- 0.25.0: the game's timers stand by side (Plan.TimerSpots), built in at 0.26.0.
function Plan.TimersBySide()
    return true
end

-- Whether the timers stand by side for v: the timers are placed.
function Plan.BySideActive(v)
    return Plan.TimersBySide() and Plan.TimersActive(v)
end

-- Whether the large icons, by side, stand one debuff row higher for v: with the debuff mode On.
function Plan.DebuffLift(v)
    return Plan.DebuffMode(v) == 1
end

-- Whether the game's large icons stand above the target for o (the options): the timers by side
-- (Plan.BySideActive), and the "timer icons" piece not moved apart from the target bar in Arrange
-- (the session's offsets, Plan.session, the same for both: the large icons are worked out from the
-- target bar before the offsets, Plan.TimerSpots). Returns false and the reason's text otherwise:
-- "not placed" or "moved". What Auto asks before ours step aside (SlimMarks.lua).
function Plan.LargeAboveTarget(o)
    if not Plan.BySideActive(o) then return false, "not placed" end
    local ex, ey = Plan.Offset(nil, "timer icons")
    local tx, ty = Plan.Offset(nil, "target bar")
    if ex ~= tx or ey ~= ty then return false, "moved" end
    return true
end

-- The rows of the 0.24.0 debuffs for v: one while the game's buff timer bars stand
-- on the Right, and one by side (0.25.0: at your debuffs' spot, sharing the large icons' room).
function Plan.DebuffRows(v)
    if Plan.BySideActive(v) then return 1 end
    return Plan.MARKS.debuffs.rows
end

-- Your debuffs' mode for v: 0 Auto, 1 On, 2 Off (the option debuffMode, Plan.DEFAULTS; 0 when not
-- saved yet). v.debuffMode when v is an options table that has
-- it, otherwise the saved options.
function Plan.DebuffMode(v)
    local m = type(v) == "table" and v.debuffMode or nil
    if m == nil then
        local db = PE.db
        local saved = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout
        m = type(saved) == "table" and saved.debuffMode or nil
    end
    return (m == 1 or m == 2) and m or 0
end

-- The rectangles of Plan.SlimRects that are there only while their row is On.
Plan.OPTIONAL_SLIM = {
    ["resting mark"] = true, ["pvp mark"] = true, ["target pvp mark"] = true, ["pet happiness"] = true,
    ["combo points"] = true, ["raid marker"] = true, ["quest boss mark"] = true, ["druid mana"] = true,
    ["target debuffs"] = true, ["combo gems"] = true, ["kind mark"] = true, ["count"] = true,
}

-- 0.33.0 (spec 2026-12-29-0.33.0-count-and-combo-max.md, §1): the ammo and shard count's box
-- (SlimCount.lua), on Plan.B25.count. Plan.CountOn(v): the option ammoCount is On (v.ammoCount
-- when v is an options table that has it, otherwise the saved options). Plan.CountWidth(chars):
-- the box's width for a number of that many characters, never over B25.count.w.
function Plan.CountOn(v)
    local on = type(v) == "table" and v.ammoCount or nil
    if on == nil then
        local db = PE.db
        local saved = type(db) == "table" and type(db.options) == "table" and db.options.ctrlLayout
        on = type(saved) == "table" and saved.ammoCount or nil
    end
    return on == 1
end

function Plan.CountWidth(chars)
    local C = Plan.B25.count
    if type(chars) ~= "number" or chars < 1 then chars = 1 end
    return math.min(C.w, C.h + 1 + 2 * C.pad + chars * C.digit)
end

-- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §3): the free strip from the pet
-- bar's top up to the chat's edit box (the "pet boxes room", kept free since 0.17.0 for pet boxes
-- that were never built). At its left the pet's buffs and debuffs ("Pet buffs", SlimMarks.lua):
-- four places of the boxes' size (Plan.SLIM.boxes: 21, 3 apart), kept whether the row is On or
-- Off, so the game's tracked buff icons right after them stay in one spot (Plan.TimerSpots).
-- Plan.Rects lists "pet buffs" in place of the room (the room stays here: Plan.TimerSpots reads it).
Plan.PET_BUFFS = { n = 4, size = 21, gap = 3 }

-- The four places' width: 4 x 21 + 3 x 3 = 93.
function Plan.PetBuffsWidth()
    local P = Plan.PET_BUFFS
    return P.n * P.size + (P.n - 1) * P.gap
end

-- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, §2; the controller's ruling of 2026-12-26):
-- where the zzz's room and the two PvP marks stand at the Status icon size, for v as Plan.SlimRects
-- takes it, in Plan.SlimRects' numbers before the lift and the bars' amounts (the same as its own
-- rectangles). Worked out from the built-in spots only: a piece the player moves in Arrange is
-- Arrange's to report. At 100% every number is 0.30.7's. A fresh table:
--   room    the zzz's and the swords' room, its left edge `gap` past the player bar's inner end:
--           26 times the step wide, but never wider than the column up to the game's LB+LT prompt
--           (58: from the bar's end + 4 to the prompt's left edge, PROMPT); as high as the swords
--           (20 times the step) but never lower than 0.30.7's 28 (review, fix round 1: a taller room
--           squeezed your PvP mark over it); grown evenly up and down from 0.30.7's room down to the
--           top of the game's real bars under the inner left diamond (Plan.RealBarRects), then
--           upward only
--   letters the zzz's letter size: 16 times the step, but no wider than the room (three letters,
--           each about half the letter size wide) and no taller than it
--   rise    how far above the player bar's middle the swords and the zzz are drawn: 0.30.7's spot
--           (the bar's middle, 3 over the room's) at 100%, else as near the room's middle plus 3
--           as keeps the swords square and the letters inside the room
--   mine    your PvP mark: at 100% 0.30.7's, beside the room on the bar's middle. Above 100% over
--           the room, on its left edge, Plan.MARKS.gap above it, 16 times the step where that fits
--           under the chat's edit box (Plan.ChatEditBox, at its lowest: Buff icon size Small) and
--           inside the column, else the largest square that does fit (Plan.StatusPvpSize)
--   theirs  the target's: 3 past the quest boss mark, centred on the bar, 16 times the step where
--           it stays over the tooltip's corner (Plan.TooltipSpot) and inside the screen, else the
--           largest that does
--   mineSize, theirsSize  the two marks' sides
function Plan.StatusSpots(v)
    local S = Plan.SlimSize()
    local l, r, b, t = S.x, S.x + S.w, S.y, S.y + S.h
    local mid = (b + t) / 2
    local R, M, B, k = Plan.REST, Plan.MARKS, Plan.B25, Plan.StatusScale(v)
    local lift = Plan.SlimLift(v)
    local px, py = Plan.Base("player bar")
    local tx, ty = Plan.Base("target bar")
    py, ty = py + lift, ty + lift
    local panels = Plan.PanelSize(v == nil and Plan.size or v)
    -- The zzz's room.
    local left = -l + R.gap
    local column = -(PROMPT.x + PROMPT.w / 2) - px - left
    local w, h = math.min(R.w * k, column), math.max(R.h, 20 * k)
    -- (Without Plan.RealBarRects, as a test may leave it out, the room grows upward only.)
    local real = type(Plan.RealBarRects) == "function" and Plan.RealBarRects({ arrange = 0, panelSize = panels }) or nil
    local floor = real and math.max(real.main[4], real.lt[4]) - py or b
    local bottom = math.min(b, math.max(b + (R.h - h) / 2, floor))
    local out = { room = { left, bottom, left + w, bottom + h } }
    out.letters = math.min(Plan.SlimText().rest * k, w / (3 * 0.5), h)
    local over = math.min((t - b) / 2 - R.h / 2, h / 2 - 10 * k, h / 2 - out.letters / 2)
    out.rise = (bottom + h / 2 + over) - (b + t) / 2
    -- Your PvP mark.
    local P = B.pvp
    if k == 1 then
        local x = left + R.w + M.gap
        out.mine, out.mineSize = { x, mid - P.h / 2, x + P.w, mid + P.h / 2 }, P.w
    else
        local base = bottom + h + M.gap
        -- The edit box where it stands lowest (Buff icon size Small): the same for the plan and
        -- the drawn mark, which reads no options but the Status icon size.
        local ceiling = Plan.ChatEditBox({ arrange = 0, panelSize = panels })[2] - py
        local size = math.min(P.w * k, column, ceiling - base)
        out.mine, out.mineSize = { left, base, left + size, base + size }, size
    end
    -- The target's PvP mark.
    local T = B.targetPvp
    local tl = r + M.marker.gap + M.marker.size + T.gap
    local _, tipY = Plan.TooltipSpot()
    local below = 2 * (mid - (tipY + TOOLTIP.h - ty))
    local size = math.min(T.w * k, below, SCREEN_W / 2 - tx - tl)
    out.theirs, out.theirsSize = { tl, mid - size / 2, tl + size, mid + size / 2 }, size
    return out
end

-- 0.30.8 (§2): the side of your PvP mark (which "player") or the target's ("target") for v, at the
-- Status icon size: 16 times the step, or less where that does not fit (Plan.StatusSpots).
function Plan.StatusPvpSize(v, which)
    local spots = Plan.StatusSpots(v)
    return which == "target" and spots.theirsSize or spots.mineSize
end

function Plan.SlimRects(v)
    local S = Plan.SlimSize() -- 0.25.0: the taller bars while Text at 16 is On
    local l, r, b, t = S.x, S.x + S.w, S.y, S.y + S.h
    local row = t + S.small.gap
    local petBoxes = row + S.small.h + S.boxes.gap
    local out = {
        ["player bar"] = { -r, b, -l, t },
        ["target bar"] = { l, b, r, t },
        ["cast bar"] = { l, b - S.cast.gap - S.cast.h, r, b - S.cast.gap },
        ["pet bar"] = { -r, row, -r + S.small.w, row + S.small.h },
        ["target of target bar"] = { r - S.small.w, row, r, row + S.small.h },
        ["pet boxes room"] = { -r, petBoxes, -l, petBoxes + S.boxes.h },
        -- 0.30.6 (§3): the pet's four places at the room's left, right above the pet bar (Plan.PET_BUFFS).
        ["pet buffs"] = { -r, petBoxes, -r + Plan.PetBuffsWidth(), petBoxes + Plan.PET_BUFFS.size },
        ["target boxes room"] = { l, row, r - S.small.w - S.boxes.short, row + S.boxes.h },
    }
    -- 0.24.0: the zzz's room is also the in-combat mark's. 0.30.8 (§2): the three at the Status icon
    -- size (Plan.StatusSpots).
    local spots = Plan.StatusSpots(v)
    out["resting mark"], out["pvp mark"], out["target pvp mark"] = spots.room, spots.mine, spots.theirs
    -- 0.24.0: the marks (Plan.MARKS).
    local M, mid, smallMid = Plan.MARKS, (b + t) / 2, row + S.small.h / 2
    local function centred(left, w, h, y) return { left, y - h / 2, left + w, y + h / 2 } end
    local B = Plan.B25
    out["pet happiness"] = centred(-r + S.small.w + M.gap, M.happy.w, M.happy.h, smallMid)
    out["druid mana"] = { -r, b - M.mana.gap - M.mana.h, -l, b - M.mana.gap }
    -- 0.33.0 (§1): the ammo and shard count, only while its row is On: from your bar's left end,
    -- 2 under it, at its widest (the drawn box is as wide as its number: Plan.CountWidth).
    if Plan.CountOn(v) then
        local C = B.count
        out["count"] = { -r, b - C.gap - C.h, -r + C.w, b - C.gap }
    end
    do
        -- 0.25.0: the gems in the strip above the target bar, from its inner end; the dragon past
        -- that end, centred on the bar.
        local C, K = B.combo, B.kind
        out["combo gems"] = { l, t + C.gap, l + (C.n - 1) * C.step + C.size, t + C.gap + C.size }
        out["kind mark"] = centred(l - K.gap - K.w, K.w, K.h, mid)
    end
    do
        local K = M.marker
        out["quest boss mark"] = centred(r + K.gap, K.size, K.size, mid)
        out["raid marker"] = centred(r + K.gap, K.size, K.size, smallMid)
    end
    do
        -- 0.25.0: one row of bigger icons, over the combo strip.
        local D = B.debuffs
        local left, bottom = Plan.DebuffSpot(l, t, row + S.small.h, S)
        out["target debuffs"] = { left, bottom, left + D.perRow * D.size + (D.perRow - 1) * D.gap, bottom + D.size }
    end
    local lift = Plan.SlimLift(v) -- 0.22.0: the whole group, before the saved offsets
    if lift ~= 0 then
        for _, q in pairs(out) do q[2], q[4] = q[2] + lift, q[4] + lift end
    end
    for _, key in ipairs({ "player bar", "target bar" }) do
        local dx, dy = Plan.Moved(v, key)
        if dx ~= 0 or dy ~= 0 then
            for _, name in ipairs(Plan.ARRANGE_BY[key].rects) do
                local q = out[name]
                if q then
                    q[1], q[2], q[3], q[4] = q[1] + dx, q[2] + dy, q[3] + dx, q[4] + dy
                elseif not Plan.OPTIONAL_SLIM[name] then -- only a mark may be absent (its row Off)
                    error("Plan.SlimRects: no rectangle " .. name)
                end
            end
        end
    end
    return out
end

-- 0.22.0 (spec item 8, row b22Timers, Off by default): the game's own timers, the Cooldown
-- Manager (Blizzard_CooldownViewer, loaded for camelot: Blizzard_CooldownViewer.toc:2). They are
-- four Edit Mode pieces of the system CooldownViewer (Blizzard_APIDocumentationGenerated/
-- EditModeManagerConstantsDocumentation.lua:758), indices Essential 1, Utility 2, BuffIcon 3 and
-- BuffBar 4 (same file, 399-409), with the settings of 377-396. Our layout gives them a spot and
-- settings the way it does for the swing timers; nothing of the game's is called, and whether
-- the game shows them at all stays the player's choice (the setting cooldownViewerEnabled,
-- Blizzard_CooldownViewer/CooldownViewer.lua:1628 and 1905, is never set). The numbers:
--   size     Icon Size 80%. Stored as (80 - 50) / 10 = 3: the setting runs 50 to 200 in steps of
--            10 (Blizzard_EditMode/Shared/EditModeSettingDisplayInfo.lua:926-936) and is saved
--            as steps from 50 (ConvertValueDefault, the same file, 8-14); read back as a percent
--            (EditModeSystemTemplates.lua:2992-2995), each icon and bar is scaled by it
--            (CooldownViewer.lua:2006-2008).
--   width    Bar Width 100%, the standard width. Stored as 100 - 50 = 50: 50 to 200 in steps of 1
--            with the same conversion (EditModeSettingDisplayInfo.lua:948-958), read back as a
--            percent (EditModeSystemTemplates.lua:3027-3028). The game's own preset stores 100
--            (Mainline/EditModePresetLayouts.lua:863), which is 150%: the 331 unit wide bar seen
--            on the device on 2026-11-27 (220 x 1.5).
--   icon     the sizes at 100%: Essential 50, Utility 30, a tracked buff 40, a buff bar 220 by 30
--            with its icon (CooldownViewer.xml:21, 90, 159, 210); at 80% 40, 24, 32, and 176 by 24
--   limit    icons in a row (IconLimit): six large ones, seven small ones (0.35.0: the small ones
--            as many as the room holds, Plan.UtilityLimit). The tracked buff icons
--            and the bars have no such setting: always one row and one column
--            (EditModeSystemTemplates.lua:2944-2956, CooldownViewer.lua:2299-2302, 2329-2332)
--   pad      IconPadding: 2 between the timer icons, 5 for the buffs (the game's preset numbers,
--            Mainline/EditModePresetLayouts.lua:787, 810, 833, 856)
--   right    the right edge of both icon rows, from the screen's left edge: 291, which is 8 left
--            of the outer left spell panel at 100% (rounded down). At 110% and 120% that panel
--            reaches further out, so the rows end 8 short of it there (264 and 238), and the large
--            row holds fewer icons where six no longer fit on the screen (five at 120%)
--   essentialY, utilityY  the two rows' bottoms: 35 and 8
--   above    (until 0.30.6) the tracked buff icons, and the bars on the right, started 4 over the room kept for
--            the buff boxes (Plan.SLIM.boxes), so they rise with the slim bars (Plan.SlimLift)
--   bars     three bars are kept room for (a fourth grows up toward the chat's lowest lines)
-- 0.23.0 (spec 2026-11-30-0.23.0-batch.md item 4, the same rows): the layout redone.
--   version  the spots' version, kept in the record of what the rows wrote (Snap.WroteNow), so a
--            layout written by 0.22.0 is brought to these spots once (Snap.InStep)
--   wallX, wallWidth  the bars on the left stand at the left wall, 9 in (8 px on the 720 px
--            screen), the lowest bar level with the player bar, growing up beside the pet bar and
--            the player bar. Bar Width 85%, stored as 85 - 50 = 35: 220 x 0.8 x 85 / 100 = 149.6
--            wide with the icon (BuffBarCooldownViewerMixin:GetBarWidth, baseBarWidth 220 times
--            the setting, CooldownViewer.lua:2312, 2356-2357, then scaled by Icon Size)
--            0.35.0 (3.1): 85% at the most; narrower where the screen leaves less room before
--            the player bar (barsGap, barsLeast: Plan.BuffBarWidth)
--   buffIconsW  (until 0.30.6, now buffIcons below) the tracked buff icons from the player bar's left end, a left point and growing
--            right. The game keeps a hidden place in the row for every tracked buff, running or
--            not (includeAsLayoutChildWhenHidden, Blizzard_CooldownViewer/CooldownViewer.xml:158-163,
--            read at Blizzard_SharedXML/LayoutFrame.lua:38; CooldownViewer.lua:288-317, 2033-2043),
--            and lays them from the frame's TOPLEFT growing right (LayoutFrame.lua:562-575), so a
--            left anchor keeps the row's start at the bar's left end whatever the number tracked.
--            Kept room: five places, 5 x 32 + 4 x 5 = 180 (on screen the pitch is
--            (40 + 5 - 4) x 0.8 = 32.8, CooldownViewer.lua:2008, 2015-2017: five are about 163).
--            The piece is written as moved: one "in default position" is placed by the game
--            itself (Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:350-363)
--   hub      the PE button under the game's input hints box, with either side: its left edge
--            17 in, its top 201 down. The box stands TOPLEFT 5, -5 and is at its tallest, 188
--            tall and 520 wide, while LB or RB is held (Blizzard_Gamepad/UI/PersistentInputLegend/
--            GamepadPersistentInputLegend.lua:312-320, 335-381; .xml:38-42): 5 + 188 + 8 = 201.
--            The button keeps that spot when the hints box is switched off (Plan.HINTS_TALLEST)
-- With either side the chat keeps its normal spot (0.22.0 raised it over the bars on the left).
-- How the rectangles allow for the game's own spacing: the game lays the icons 4 closer than
-- the padding says, and the bars 2 closer (CooldownViewerMixin:GetAdditionalPaddingOffset and
-- BuffBarCooldownViewerMixin:GetAdditionalPaddingOffset, CooldownViewer.lua:2015-2017 and
-- 2372-2374, added to the padding at 2061-2063, "to allow the icons to touch"). The rectangles
-- below are worked out with the padding as set, so each one is a little larger than what the
-- game draws, never smaller: six large icons are 6 x 40 + 5 x 2 = 250 wide here and about 230
-- on screen. The tracked buff icons are taken at 180 by 32 (0.23.0: five places, above); a sixth
-- one or more reaches further right, over the free space above the player bar.
-- A large row holds at most six: a seventh starts a second row. The game lays horizontal rows
-- from the top down (CooldownViewer.lua:2052-2056) and the piece is held by its bottom edge, so
-- the piece grows upward: the room for that second row, the same size directly above, is kept free.
-- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §3; the log of 12-22 said "tracked
-- buff icons planned at 166.7, 212" and "chat ends at 245"): the chat's edit box hangs 2 under the
-- chat, 32 tall (FloatingChatFrame.xml:555-559), so it covered y 211 to 243, right where the tracked
-- buff icons stood. They move down into the free strip above the pet bar (Plan.PET_BUFFS):
--   buffIcons  Icon Size 60% (stored (60 - 50) / 10 = 1), the step that fits the strip: 40 x 0.6
--            = 24, from the pet bar's top + 3 (187 at 100%) up to the edit box's bottom (211). From
--            5 past the pet's four places to the player bar's inner end: 182 wide, about seven
--            icons on screen ((40 + 5 - 4) x 0.6 = 24.6 apart). The same spot with Pet buffs On or Off
--   visible  the large timer row's Edit Mode setting VisibleSetting (EditModeManagerConstantsDocumentation.lua:390;
--            values Always 0, InCombat 1, Hidden 2, :148-157; read by the game at
--            EditModeSystemTemplates.lua:3007 and CooldownViewer.lua:1919-1924): the option
--            bigCooldowns, 0 Always (as before) or 1 In combat
--   version  31 (0.31.0, §1): the large icons by the target and the tracked buff icons are
--            written from the screen's middle; a layout written with older spots (30 at 0.30.6,
--            23 at 0.23.0) is written again once
--   release  the version named in the log line of that write
-- 0.30.7 (spec 2026-12-22-0.30.7-cleanup-round.md, §1): the option buffSize picks the tracked buff
-- icons' size:
--   buffSizes  Small 60% (buffIcons.size, as 0.30.6), Medium 80%, Large 100%: 24, 32 and 40 tall.
--            The icons keep their bottom and left edge, so a bigger size reaches 8 or 16 over the
--            edit box's bottom; the chat (and its edit box) rises by as much (Plan.BuffLift, Rising).
--            The strip keeps its width: about seven fit at Small, five at Medium ((40 + 5 - 4) x 0.8
--            = 32.8 apart), four at Large (41 apart). No version bump: the size is part of the record
--            of what the layout was written with (Snap.WroteNow, field buffSize), 0 for Small, so a
--            layout of 0.30.6 is in step at Small and written again once at the other two.
--            The game has no setting that closes up the places of buffs that are not up: Hide When
--            Inactive (setting 8, EditModeManagerConstantsDocumentation.lua:392) hides the icon only,
--            its place stays (CooldownViewer.lua:288-317 and the XML key above, never changed in Lua)
Plan.CDM = {
    size = 80, width = 100,
    icon = { Essential = 50, Utility = 30, BuffIcon = 40 }, bar = { w = 220, h = 30, count = 3 },
    limit = { Essential = 6, Utility = 7 }, pad = { icons = 2, buffs = 5 },
    right = 291, diamondGap = 8, essentialY = 35, utilityY = 8,
    version = 31, release = "0.31.0", wallX = 9, wallWidth = 35, barsGap = 2, barsLeast = 50, hub = { x = 17, top = 201 },
    buffIcons = { size = 60, gap = 5 }, buffSizes = { 60, 80, 100 },
    -- Orientation Horizontal 0, IconDirection Right 1 (EditModeManagerConstantsDocumentation.lua:131-144).
    horizontal = 0, rightward = 1,
    order = { "Essential", "Utility", "BuffIcon", "BuffBar" },
    names = { Essential = "large timer icons", Utility = "small timer icons", BuffIcon = "tracked buff icons",
        BuffBar = "buff timer bars" },
    keys = { Essential = "timer icons", Utility = "timer icons", BuffIcon = "tracked buff icons", BuffBar = "buff timer bars" },
}

-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 1.5): the small timer icons' row under the
-- teammate boxes is as long as the room allows, not seven whatever the room. Plan.UtilityLimit:
-- how many icons fit between the row's left edge (Plan.B25.timers.utilityLeft, 17) and 8 short of
-- the outer left spell panel (Plan.CDM.diamondGap), on a screen screenW wide (nil: the plan's
-- screen now) at Spell panel size v (the options, a size, or nil for this session's size, as
-- Plan.TeamWidth takes it). The sizes under 100% count as 100%: the record of what the layout was
-- written with counts them so (Snap.WroteNow, field size), so the timers stay the same there.
-- Each icon 30 x 0.8 = 24, 2 apart (the padding as set, so the row is never longer than worked
-- out here). At least 1, at most 20: the game's Icon Limit slider runs 1 to 20
-- (Blizzard_EditMode/Shared/EditModeSettingDisplayInfo.lua, the CooldownViewer IconLimit entry).
-- At 1365 by 768: 10 up to 100%, 9 at 110%, 8 at 120%; at UI scale 120% (1137.8 wide): 6.
Plan.UTILITY_MAX = 20
function Plan.UtilityLimit(screenW, v)
    local C = Plan.CDM
    if type(screenW) ~= "number" or screenW ~= screenW then screenW = SCREEN_W end
    if v == nil then v = Plan.sessionPanel end
    local g = Geometry(math.max(Plan.PanelSize(v), Plan.PANEL_SIZE_DEFAULT))
    local dx = Plan.Base("outer left diamond")
    local panelLeft = screenW / 2 - g.outer + dx - g.w / 2 -- from the screen's left edge
    local icon, pad = C.icon.Utility * C.size / 100, C.pad.icons
    local room = panelLeft - C.diamondGap - Plan.B25.timers.utilityLeft
    local n = math.floor((room + pad) / (icon + pad) + 1e-9)
    return math.max(1, math.min(Plan.UTILITY_MAX, n))
end

-- 0.35.0 (1.5): how much higher the teammate boxes stand for the small timer icons: 0, or one icon
-- row and its gap (24 + 2) for each row past the first while the game's Utility viewer holds more
-- icons than a row (one row higher for a second row, the usual case). The game lays the rows from
-- the top down and the piece is held by its bottom edge, so a second row grows up into the boxes
-- (the notes of Plan.CDM). Read from what TeamBoxes.lua last applied, out of a fight:
--   Plan.utilityCount   the icons the viewer holds (nil: not read, or not readable)
--   Plan.utilityStride  the viewer's own row length when it could be read (the game's iconLimit,
--                       Blizzard_CooldownViewer/CooldownViewer.lua:1651, 2002-2003); else
--                       Plan.UtilityLimit counts, the length our layout writes
-- 0 while the game's timers are not placed by us under the boxes (Plan.TimersOn, TimersBySide).
function Plan.TeamLift()
    local n = Plan.utilityCount
    if type(n) ~= "number" or n ~= n or n < 1 then return 0 end
    if not (Plan.TimersOn() and Plan.TimersBySide()) then return 0 end
    local stride = Plan.utilityStride
    if type(stride) ~= "number" or stride ~= stride or stride < 1 then stride = Plan.UtilityLimit() end
    local rows = math.ceil(n / stride - 1e-9)
    if rows <= 1 then return 0 end
    local C = Plan.CDM
    return (rows - 1) * (C.icon.Utility * C.size / 100 + C.pad.icons)
end

-- 0.35.0 (1.5, review): lifted over a second row of the small timer icons, a teammate box's top
-- (125 up) can reach the addon's own pieces under the player bar: a druid's mana strip and the
-- ammo and shard count (Plan.SlimRects). There is no free spot beside or above them (the buff
-- timer bars stand on the left wall from the player bar's bottom up, the spell panel on the
-- right), so such a box keeps its bottom and ends Plan.B25.team.gap under the lowest of those
-- pieces it would reach: a shorter box, the name row at its top, the power strip at its bottom.
-- Plan.TeamTop(box, others): the top for box ({ left, bottom, right, top }, lifted) clear of
-- every rectangle in others (as Plan.Rects lists them; the teammate boxes and the rooms kept for
-- later pieces left out). Never under Plan.TeamMinHeight() over the bottom: the name row, the
-- power strip, the borders and a health fill as tall as the power strip still fit (31). Returns
-- the top, and the name of a piece the box still reaches at that least height (nil: clear).
function Plan.TeamMinHeight()
    local T = Plan.B25.team
    return T.name + T.power + 3 + T.power -- two borders and the 1 gap over the power strip
end

function Plan.TeamTop(box, others)
    local T = Plan.B25.team
    local top = box[4]
    local names = {}
    for name in pairs(type(others) == "table" and others or {}) do names[#names + 1] = name end
    sort(names)
    local function meets(q, upTo)
        return math.min(box[3], q[3]) - math.max(box[1], q[1]) > 1e-9 and math.min(upTo, q[4]) - math.max(box[2], q[2]) > 1e-9
    end
    for _, name in ipairs(names) do
        local q = others[name]
        if type(q) == "table" and not name:find("^teammate ") and name:sub(-5) ~= " room" and meets(q, top) then
            top = math.min(top, q[2] - T.gap)
        end
    end
    local least = box[2] + Plan.TeamMinHeight()
    if top >= least - 1e-9 then return top, nil end
    for _, name in ipairs(names) do
        local q = others[name]
        if type(q) == "table" and not name:find("^teammate ") and name:sub(-5) ~= " room" and meets(q, least) then
            return least, name
        end
    end
    return least, nil
end

-- 0.30.6 (§3): the option bigCooldowns for v (an options table), 0 Always or 1 In combat (the
-- game's VisibleSetting values); anything else is 0.
function Plan.BigCooldowns(v)
    local b = type(v) == "table" and v.bigCooldowns or nil
    return b == 1 and 1 or 0
end

-- 0.30.7 (§1): the option buffSize for v (an options table), 0 Small, 1 Medium or 2 Large;
-- anything else is 0. Plan.BuffIconSize: its percentage (Plan.CDM.buffSizes).
function Plan.BuffSize(v)
    local b = type(v) == "table" and v.buffSize or nil
    return (b == 1 or b == 2) and b or 0
end
function Plan.BuffIconSize(v) return Plan.CDM.buffSizes[Plan.BuffSize(v) + 1] end

-- 0.30.7 (§1): how much higher the chat stands for the tracked buff icons' size: their extra height
-- over Small (0, 8 or 16), while the game's timers are placed (Plan.TimersActive); else 0.
function Plan.BuffLift(v)
    if not Plan.TimersActive(v) then return 0 end
    local C = Plan.CDM
    return C.icon.BuffIcon * (Plan.BuffIconSize(v) - C.buffIcons.size) / 100
end

-- 0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 3.1): the buff timer bars at the left wall
-- are as wide as the room between the wall (Plan.CDM.wallX, 9) and the player bar's left end, less
-- a gap of Plan.CDM.barsGap (2), on a screen screenW wide (nil or no number: the plan's screen now).
-- The player bar is counted from the screen's middle, so a smaller screen (a UI scale over 100%)
-- leaves less room. Returns the Edit Mode "Bar Width" percent, whole, 85 at most (the width of
-- 0.23.0, Plan.CDM.wallWidth + 50) and 50 at the least (the game's own least, barsLeast: the
-- slider runs from 50, EditModeSettingDisplayInfo.lua:948-958); the width in units (220 x 0.8
-- x percent / 100); and whether it fits (false when even 50% reaches nearer than the gap to the
-- player bar: the bars stay at 50% where they are, and Plan.Fit reports the overlap).
-- At 1365 by 768: 85, 149.6 (room for 88). At 1241 by 698 (110%): 53, 93.28, 2.3 clear of the
-- player bar. At 1137.8 by 640 (120%): 50, 88, not fitting.
function Plan.BuffBarWidth(screenW)
    local C = Plan.CDM
    if type(screenW) ~= "number" or screenW ~= screenW then screenW = SCREEN_W end
    local per = C.bar.w * C.size / 100 / 100 -- units for each percent: 1.76
    local playerLeft = screenW / 2 + Plan.SlimRects({ arrange = 0 })["player bar"][1]
    local room = playerLeft - C.barsGap - C.wallX
    local most = C.wallWidth + 50
    local pct = math.floor(room / per + 1e-9)
    local fits = pct >= C.barsLeast
    pct = math.max(C.barsLeast, math.min(most, pct))
    return pct, pct * per, fits
end

-- Whether the row b22Timers (Batch.lua) is On.
function Plan.TimersOn()
    local batch = PE.Batch
    return type(batch) == "table" and type(batch.On) == "function" and batch.On("b22Timers") == true
end

-- Whether the timers are placed for v: the row is On and v is an options table with Slim bars
-- On. The pieces stand on the slim bars' spots, so without them the row places nothing.
function Plan.TimersActive(v)
    return Plan.TimersOn() and type(v) == "table" and Fill(v).slim == 1
end

-- The four pieces' spots, settings and rectangles at their built-in places, for v (an options
-- table), or nil while they are not placed (Plan.TimersActive). A fresh table:
--   [index name] = { point, x, y (on UIParent's BOTTOMLEFT, or on the corner `rel` names:
--                    BOTTOM, the bottom edge's middle), settings, key (Plan.ARRANGE),
--                    rect = { left, bottom, right, top } from the screen's bottom centre,
--                    limit (icons in a row; the bars: nil) }
--   room     the rectangle kept for a second row of large icons
--   side     0 or 1
-- No saved offset is added (the three pieces of Plan.ARRANGE get theirs where they are used):
-- the slim bars and the spell panels are taken where the plan puts them before a player's move.
function Plan.TimerSpots(v)
    if not Plan.TimersActive(v) then return nil end
    local C, half = Plan.CDM, SCREEN_W / 2
    local s = C.size / 100
    local stored = (C.size - 50) / 10
    local slim = Plan.SlimRects({ arrange = 0, panelSize = Plan.PanelSize(v) })
    local g = Geometry(v)
    local dx = Plan.Base("outer left diamond")
    local panelLeft = half - g.outer + dx - g.w / 2 -- from the screen's left edge
    local right = math.min(C.right, math.floor(panelLeft - C.diamondGap + 1e-9))
    local out = {}
    for _, name in ipairs({ "Essential", "Utility" }) do
        local icon, pad = C.icon[name] * s, C.pad.icons
        local limit = math.min(C.limit[name], math.floor((right + pad) / (icon + pad) + 1e-9))
        local w = limit * icon + (limit - 1) * pad
        local y = name == "Essential" and C.essentialY or C.utilityY
        out[name] = { point = "BOTTOMRIGHT", x = right, y = y, limit = limit, key = C.keys[name],
            rect = { right - w - half, y, right - half, y + icon },
            settings = { IconSize = stored, IconLimit = limit, IconPadding = pad, Orientation = C.horizontal,
                IconDirection = C.rightward } }
    end
    if Plan.TimersBySide() then
        -- 0.25.0 (timers by side, party, bigger debuffs; spec item 3): the large icons above the target
        -- bar, at your debuffs' spot (one room for both while the debuff mode is Auto or Off; one
        -- row higher while it is On, or while the 0.24.0 debuffs show: Plan.DebuffLift), and the
        -- small icons under the teammate boxes (0.35.0: as long as the room, Plan.UtilityLimit). Both from a left
        -- point, growing right.
        local B, size = Plan.B25, Plan.SlimSize()
        local tb, tot = slim["target bar"], slim["target of target bar"]
        local dl, db = Plan.DebuffSpot(tb[1], tb[4], tot[4], size)
        if Plan.DebuffLift(v) then db = db + B.debuffs.size + B.debuffs.up end
        local T = B.timers
        for _, name in ipairs({ "Essential", "Utility" }) do
            local icon, pad = C.icon[name] * s, C.pad.icons
            local x, y, limit = half + dl, db, C.limit[name]
            if name == "Utility" then
                -- 0.35.0 (1.5): as many as the room before the outer left spell panel holds
                -- (Plan.UtilityLimit), no longer seven at most and never longer than the boxes.
                x, y = T.utilityLeft, T.utilityBottom
                limit = Plan.UtilityLimit(SCREEN_W, v)
            end
            local w = limit * icon + (limit - 1) * pad
            local e = out[name]
            e.point, e.x, e.y, e.limit = "BOTTOMLEFT", x, y, limit
            e.rect = { x - half, y, x - half + w, y + icon }
            -- 0.35.0 (1.5): a second row, while the game shows one, stands over the first; the
            -- teammate boxes stand that much higher (Plan.TeamLift, Plan.Rects).
            if name == "Utility" then e.rect[4] = e.rect[4] + Plan.TeamLift() end
            -- 0.31.0 (§1): the large icons stand at the target bar, which is counted from the
            -- screen's middle: written from the middle (rel BOTTOM) too, so their place does not
            -- depend on the screen's width. The small icons stay counted from the left edge, as
            -- the teammate boxes over them are.
            if name == "Essential" then e.rel, e.x = "BOTTOM", dl end
            e.settings.IconLimit = limit
        end
    end
    local e = out.Essential.rect
    out.room = { e[1], e[4], e[3], e[4] + (e[4] - e[2]) }
    local barH = C.bar.h * s
    local barsH = C.bar.count * barH + (C.bar.count - 1) * C.pad.buffs
    -- 0.30.6 (§3): the tracked buff icons in the strip above the pet bar, from just past the pet's
    -- four places to the player bar's inner end, at 60% (Plan.CDM.buffIcons). 0.30.7 (§1): or at the
    -- size the option buffSize picks, on the same bottom and left edge.
    local BI, pct = C.buffIcons, Plan.BuffIconSize(v)
    local pets = slim["pet buffs"]
    local iconY = pets[2]
    -- 0.31.0 (§1): counted from the screen's middle (rel BOTTOM), as the pet bar is.
    local iconX = pets[3] + BI.gap
    out.BuffIcon = { point = "BOTTOMLEFT", rel = "BOTTOM", x = iconX, y = iconY, key = C.keys.BuffIcon,
        rect = { iconX, iconY, slim["player bar"][3], iconY + C.icon.BuffIcon * pct / 100 },
        settings = { IconSize = (pct - 50) / 10, IconPadding = C.pad.buffs, Orientation = C.horizontal,
            IconDirection = C.rightward } }
    -- 0.30.6 (§3): the large row shown always or only in fights (the option bigCooldowns).
    out.Essential.settings.VisibleSetting = Plan.BigCooldowns(v)
    -- Left (0.23.0): at the wall, the lowest bar level with the player bar. 0.35.0 (3.1): as wide
    -- as the room before the player bar on this screen (Plan.BuffBarWidth), 85% at the most.
    local y = slim["player bar"][2]
    local pctW, barW = Plan.BuffBarWidth(SCREEN_W)
    out.BuffBar = { point = "BOTTOMLEFT", x = C.wallX, y = y, key = C.keys.BuffBar,
        rect = { C.wallX - half, y, C.wallX - half + barW, y + barsH },
        settings = { IconSize = stored, BarWidthScale = pctW - 50, IconPadding = C.pad.buffs } }
    return out
end

-- 0.22.0 (spec item 7, built in at 0.26.0): the game's own cast bar and focus frame join
-- our layout, so the Arrange window can list and move them. Their spots are the ones the game
-- gives them today: the Gamepad preset, which our layout is a copy of, in the file camelot loads
-- (Blizzard_EditMode.toc: [Family]\EditModePresetLayouts.lua, here Mainline/EditModePresetLayouts.lua):
--   CastBar (system CastBar)  BOTTOM on GamepadMainActionBarFrame's TOP, 0 and 20 (1289-1298)
--   Focus (UnitFrame, index Focus)  BOTTOMLEFT on UIParent's BOTTOM, 386 and 316 (1326-1335)
-- Written there, so nothing moves; an offset saved in Arrange is added to it. Sizes, for the
-- rectangles: the cast bar 208 by 11 (Blizzard_UIPanels_Game/Mainline/CastingBarFrame.xml:469); the
-- bar frame it hangs on, 202 high (Blizzard_GamepadActionBars/MainActionBarFrame.xml:4), stands at
-- BOTTOM on UIParent's BOTTOM, 0 and 110 (same preset, 1272-1288) and is not moved by our layout,
-- so its top is 312 up and the cast bar's bottom 332. The focus frame is 232 by 100
-- (Blizzard_UnitFrame/Mainline/TargetFrame.xml:53) at the small size the preset gives it
-- (UseLargerFrame 0), scaled by 0.75 (TargetFrame.lua:13, 1184): 174 by 75.
-- An Edit Mode screenshot taken on the device on 2026-11-27 (docs/SCREEN-MAP.md) agrees for the
-- cast bar. For the focus frame only its place agrees (within about 2 units across and 7 up):
-- its Edit Mode box there is about 139 by 67, smaller than the 174 by 75 worked out here, and
-- what makes the box smaller is not known. The rectangle keeps the frame's own size.
-- The cast bar is a bottom managed frame (PlayerCastingBarFrame inherits BottomManagedFrameTemplate)
-- that the game places itself while it is in its default position (EditModeSystemMixin:
-- ApplySystemAnchor, Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:350-365); writing the
-- spot marks it as the layout's own, which is what makes it movable.
-- A piece whose entry our layout holds somewhere else when it is first written was moved
-- by the player in Edit Mode: it is left alone (opts.b22MoreAlone, Snap.MoreJudge).
--
-- 0.26.0 (hardening): the focus frame no longer stays at the preset's spot. There its top 28 stood
-- over the game's quest list (shown for a new player: "Hide the game's quest list" starts Off), 142
-- across, and with Slim bars Off its bottom 20 over the tooltip's corner. The quest list is 400 tall
-- at least, so its quests reach the frame's spot with seven or more quests (screenshot of 12-14 on
-- the device: seven quests end about 14 above it); the device's own box for the frame (139 by 67)
-- overlaps the list by about 17 as well. It is written at 240, 416: 146 to the left and 100 up,
-- still right of the middle, just above the cast bar's height. That is the nearest spot clear of
-- the quest list (its left edge 417.7 right of the middle), of the tooltip at 110% and 120% with
-- Slim bars Off (up to 413 up) and of the large timer icons with Slim bars On, at every Spell
-- panel size. preset: the preset's spot, which Snap.MoreJudge still compares with. version: the
-- spots' version in the record of what our layout holds (Snap.WroteNow, field more), so a layout
-- written with the old spot (record 1) has the frame written once more at the next login
-- (Snap.InStep: out of a fight, Edit Mode closed, the one reload), and a focus frame the player
-- moved in Arrange keeps its place on screen (Snap.MoreCarry).
Plan.MORE = {
    version = 2,
    order = { "your cast bar", "focus frame" },
    ["your cast bar"] = { system = "CastBar", point = "BOTTOM", relativeTo = "GamepadMainActionBarFrame",
        relativePoint = "TOP", x = 0, y = 20, rect = { -104, 332, 104, 343 } },
    ["focus frame"] = { system = "UnitFrame", index = "Focus", point = "BOTTOMLEFT", relativeTo = UI,
        relativePoint = "BOTTOM", x = 240, y = 416, rect = { 240, 416, 414, 491 }, preset = { x = 386, y = 316 } },
}

-- Whether piece `key` of Plan.MORE is in our layout for v: v is an options table and the piece
-- is not one the player had moved in Edit Mode (v.b22MoreAlone).
function Plan.MoreActive(v, key)
    if not Plan.MORE[key] or type(v) ~= "table" then return false end
    local alone = v.b22MoreAlone
    return not (type(alone) == "table" and alone[key] == true)
end

-- The piece's anchor, as it is written with no offset: a fresh table.
function Plan.MoreAnchor(key)
    local m = Plan.MORE[key]
    return { point = m.point, relativeTo = m.relativeTo, relativePoint = m.relativePoint, x = m.x, y = m.y }
end

-- 0.18.0: the two targeting pictures' spots with their offsets: { left = { point, x, y },
-- right = { point, x, y } } on UIParent's bottom, a fresh table. Plan.SHOULDERS stays the
-- built-in numbers. 0.19.0: with the square map each is 20 further out before its offset is
-- added (Plan.MAP_SQUARE.shouldersOut). 0.29.0: a picture with no saved offset in use is further
-- out still as the map grows (Plan.Moved adds Plan.SizeShift; its edge is Plan.ShoulderEdge).
function Plan.Shoulders(v)
    local out = {}
    local further = Plan.MapLook(v) == 1 and Plan.MAP_SQUARE.shouldersOut or 0
    for side, key in pairs({ left = "LB targeting picture", right = "RB targeting picture" }) do
        local s = Plan.SHOULDERS[side]
        local dx, dy = Plan.Moved(v, key)
        out[side] = { s[1], s[2] + (side == "left" and -further or further) + dx, s[3] + dy + Plan.PanelLift(v) }
    end
    return out
end

-- 0.18.0: the overlap check (until 0.17.0 only the tests had it). rects: { name = { left,
-- bottom, right, top } }, as Plan.Rects gives them. Returns every pair that overlaps,
-- { { a =, b =, w =, h = }, ... }, a before b by name, the list in that order. Each sub-menu
-- button and the prompt under it are one piece of the game's (the prompt 1 unit into the
-- button, Blizzard_GamepadActionBars/MainActionBarFrame.xml:94-135) and are not a pair.
-- 0.29.0 (spec §3): a rectangle listed in Plan.ROUND (the round map, as Plan.Rects gives it) is the
-- circle inside it, so a piece in a corner of its box is no overlap; w and h stay the boxes'.
Plan.ROUND = setmetatable({}, { __mode = "k" })
function Plan.Overlaps(rects)
    local names, out = {}, {}
    for name in pairs(type(rects) == "table" and rects or {}) do names[#names + 1] = name end
    sort(names)
    for i = 1, #names do
        local a = rects[names[i]]
        for j = i + 1, #names do
            local b = rects[names[j]]
            -- 0.33.0: the ammo and shard count and a druid's mana strip have the same room and
            -- never the same character (a druid has no count).
            local one = (names[i] == "LB+LT button" and names[j] == "LB+LT prompt")
                or (names[i] == "RB+RT button" and names[j] == "RB+RT prompt")
                or (names[i] == "count" and names[j] == "druid mana")
            if not one then
                local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
                local h = math.min(a[4], b[4]) - math.max(a[2], b[2])
                local hit = w > 1e-9 and h > 1e-9
                local round = Plan.ROUND[a] and a or (Plan.ROUND[b] and b or nil)
                if hit and round then
                    local other = round == a and b or a
                    local cx, cy, radius = (round[1] + round[3]) / 2, (round[2] + round[4]) / 2, (round[3] - round[1]) / 2
                    local dx = math.max(other[1] - cx, 0, cx - other[3])
                    local dy = math.max(other[2] - cy, 0, cy - other[4])
                    hit = math.sqrt(dx * dx + dy * dy) < radius - 1e-9
                end
                if hit then out[#out + 1] = { a = names[i], b = names[j], w = w, h = h } end
            end
        end
    end
    return out
end

-- 0.18.0: the screen the plan is drawn for, in UI units.
Plan.SCREEN = { w = SCREEN_W, h = SCREEN_H }

-- 0.31.0 (§1): the size the plan was built for (UIParent at UI scale 100% on a 16:9 screen), and
-- the size it is drawn for now. Plan.SetScreen(w, h) takes UIParent's real size (Snap.Screen
-- reads it): from then on every piece counted from an edge is counted from the real edge, and
-- the pieces counted from the middle keep their place. nil, a value that is no number, or one
-- under 100 puts the built size back. Plan.SCREEN is changed in place (Arrange.lua reads it).
-- Returns the size now in use.
Plan.SCREEN_BUILT = { w = SCREEN_W, h = SCREEN_H }
function Plan.SetScreen(w, h)
    local built = Plan.SCREEN_BUILT
    local function usable(x) return type(x) == "number" and x >= 100 and x < math.huge end
    if not (usable(w) and usable(h)) then w, h = built.w, built.h end
    SCREEN_W, SCREEN_H = w, h
    Plan.SCREEN.w, Plan.SCREEN.h = w, h
    return w, h
end

-- 0.31.0 (§1): what does not fit on the screen the plan is drawn for, for v (as Plan.Rects takes
-- it): the pairs of pieces that overlap ("a + b", as Plan.Overlaps orders them; the rooms kept
-- for later pieces are left out, as the Arrange window leaves them out), then the pieces that
-- reach past an edge of the screen ("name off the screen"). Empty when everything fits. It only
-- reports: no piece is moved or made smaller because of it.
function Plan.Fit(v)
    local rects, out = Plan.Rects(v), {}
    local function room(name) return name:sub(-5) == " room" end
    for _, o in ipairs(Plan.Overlaps(rects)) do
        if not room(o.a) and not room(o.b) then out[#out + 1] = o.a .. " + " .. o.b end
    end
    local names = {}
    for name in pairs(rects) do if not room(name) then names[#names + 1] = name end end
    sort(names)
    local half, top, slack = SCREEN_W / 2, SCREEN_H, 1e-6
    for _, name in ipairs(names) do
        local r = rects[name]
        if r[1] < -half - slack or r[3] > half + slack or r[2] < -slack or r[4] > top + slack then
            out[#out + 1] = name .. " off the screen"
        end
    end
    return out
end

-- 0.31.0 (§1): what the screen's size adds to Plan.Fit(v): its lines that a screen of the built
-- size does not have (two pairs are there at the two largest Spell panel sizes on any screen).
-- Empty on a screen of the built size. The plan's screen is the same before and after.
function Plan.FitAdded(v)
    local w, h, built = SCREEN_W, SCREEN_H, Plan.SCREEN_BUILT
    if w == built.w and h == built.h then return {} end
    local now = Plan.Fit(v)
    Plan.SetScreen()
    -- 0.31.0 (review): in pcall, so the plan's screen is the real size again whatever happens in
    -- between; the trouble is then passed on to the caller (the self-check calls this in pcall).
    local ok, got = pcall(Plan.Fit, v)
    Plan.SetScreen(w, h)
    if not ok then error(got, 0) end
    local base = {}
    for _, line in ipairs(got) do base[line] = true end
    local out = {}
    for _, line in ipairs(now) do if not base[line] then out[#out + 1] = line end end
    return out
end

-- 0.18.0: the Edit Mode pieces whose distance from this file's spot (Plan.Moved, as opts
-- asks for it now: the built-in amount alone while opts.arrange is not 1) differs from the
-- one our Edit Mode layout holds (opts.offsetsWritten, kept by Plan.MarkWritten): their
-- keys, in Plan.ARRANGE's order. 0.20.0: the record holds the whole distance, built-in
-- amount and saved offset together, which is what was written into the layout. So carrying
-- the offsets over (Plan.MigrateBase) leaves the record as it is, and a layout written
-- before the built-in amounts existed shows up here as waiting for them.
function Plan.Pending(opts)
    local out = {}
    local written = type(opts) == "table" and type(opts.offsetsWritten) == "table" and opts.offsetsWritten or {}
    for _, def in ipairs(Plan.ARRANGE) do
        -- 0.22.0: the timer pieces only while they are placed (Plan.TimersActive), the cast bar
        -- and the focus frame only while they are in the layout (Plan.MoreActive).
        -- 0.25.0: a piece listed only in a party, only then (the teammate boxes are live pieces,
        -- so none of them waits for Apply today).
        if def.kind == "apply" and (def.when ~= "timers" or Plan.TimersActive(opts))
            and (def.when ~= "more" or Plan.MoreActive(opts, def.key))
            and (def.when ~= "party" or Plan.TeamShown(opts)) then
            local dx, dy = Plan.Moved(type(opts) == "table" and opts or { arrange = 0 }, def.key)
            local w = written[def.key]
            local wx = type(w) == "table" and type(w.x) == "number" and w.x or 0
            local wy = type(w) == "table" and type(w.y) == "number" and w.y or 0
            if dx ~= wx or dy ~= wy then out[#out + 1] = def.key end
        end
    end
    return out
end

-- 0.18.0: after a successful write of `pieces` (from Plan.Pieces) into our layout: notes in
-- opts.offsetsWritten how far from this file's spot each arranged piece was written (p.dx,
-- p.dy: Plan.Moved). all (optional): the
-- whole list the pieces were picked from; a piece of Plan.ARRANGE that is several Edit Mode
-- pieces (the three swing timers) is then only noted when every one of them was written.
function Plan.MarkWritten(opts, pieces, all)
    if type(opts) ~= "table" or type(pieces) ~= "table" then return end
    local have, need = {}, {}
    for _, p in ipairs(pieces) do if p.arrange then have[p.arrange] = (have[p.arrange] or 0) + 1 end end
    for _, p in ipairs(type(all) == "table" and all or {}) do if p.arrange then need[p.arrange] = (need[p.arrange] or 0) + 1 end end
    for _, p in ipairs(pieces) do
        if p.arrange and have[p.arrange] >= (need[p.arrange] or 0) then
            if p.dx == 0 and p.dy == 0 then
                if type(opts.offsetsWritten) == "table" then opts.offsetsWritten[p.arrange] = nil end
            else
                -- The table is only made once there is something to note: a player who never
                -- arranged anything keeps the saved options 0.17.0 wrote.
                if type(opts.offsetsWritten) ~= "table" then opts.offsetsWritten = {} end
                opts.offsetsWritten[p.arrange] = { x = p.dx, y = p.dy }
            end
        end
    end
end

-- 0.16.0: the spots that follow the frames' height at Spell panel size v (as Plan.PanelSize
-- takes it): the round button's bottom (hubY), the chat's bottom (chatY) and the tooltip's
-- corner (tipX, tipY).
local function Rising(v)
    local frameY = Geometry(v).frameY
    local hubY = frameY + UNIT.h + HUB.over
    local petTop = frameY + UNIT.h + SMALL_GAP + SMALL.h
    local chatY = math.ceil(math.max(petTop, hubY + HUB.size) + CHAT.over - 1e-9)
    local tipY = frameY + UNIT.h + Plan.TOT_SPOT.y + SMALL.h + TOOLTIP.over
    local tipX = TOOLTIP.x
    if tipY + TOOLTIP.h > SCREEN_H + TRACKER.y - TRACKER.h then tipX = AURA_X end
    -- 0.23.0 (spec item 4): the chat keeps this spot with the game's timers placed too (0.22.0
    -- raised it over the buff timer bars on the left; those now stand at the wall, under it).
    -- 0.30.7 (§1): higher by the tracked buff icons' extra height at Medium and Large (Plan.BuffLift).
    chatY = chatY + Plan.BuffLift(v)
    return { hubY = hubY, chatY = chatY, tipX = tipX, tipY = tipY }
end

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, §2): the chat's height, a whole number of its
-- text lines. The game stacks the chat's lines up from the window's bottom, each one line of its
-- font high, and cuts the top one off where the window ends (ScrollingMessageFrame.lua:590-601,
-- 683-692, 730-734), so at 170 high the top line was half a line at most text sizes.
--   Plan.chatLine      one line of the chat's font in UI units (Snap.ChatLine reads it), or nil
--   Plan.ChatHeight()  the most whole lines that fit in CHAT.h (170), as a whole number (Edit
--                      Mode keeps whole units); CHAT.h itself with no line read, a line that
--                      is no positive number, or one taller than CHAT.h. Never over CHAT.h and
--                      never under one line.
--   Plan.chatKept      0.31.0 (review): the height the layout was last written with, while no
--                      line could be read at this login (Snap.ChatLine sets it): the chat
--                      keeps that height, so a failed read changes nothing. nil otherwise.
function Plan.ChatHeight()
    local line, full = Plan.chatLine, CHAT.h
    if line == nil then
        local kept = Plan.chatKept
        if type(kept) == "number" and kept > 0 and kept < full then return kept end
        return full
    end
    if type(line) ~= "number" or not (line > 0) or line > full then return full end
    -- (A sliver over a whole number of lines, 170 / 8.5 as 19.999..., still counts as that many.)
    local height = math.floor(math.floor(full / line + 1e-6) * line + 0.5)
    if height < line then height = math.ceil(line) end
    if height > full then height = full end
    return height
end

-- 0.30.6 (§3): the chat's edit box at the chat's spot in our layout (CHAT_EDIT; a chat moved in
-- Arrange is not followed), for v as Plan.PanelSize takes it: { left, bottom, right, top }.
function Plan.ChatEditBox(v)
    local E, cl, y = CHAT_EDIT, -SCREEN_W / 2 + CHAT.x, Rising(v).chatY
    return { cl - E.left, y - E.gap - E.h, cl + CHAT.w + E.right, y - E.gap }
end

-- 0.29.0 (spec §8): the game's Battle.net notification over the chat at its spot in our layout
-- (Rising; a chat moved in Arrange is not followed, as the chat's-top rule of Plan.HubSpot does
-- not follow it either), for v as Plan.PanelSize takes it: Plan.ToastRectAt's rectangle.
function Plan.ToastRect(v)
    return Plan.ToastRectAt(CHAT.x, Rising(v).chatY + Plan.ChatHeight())
end

-- The PE button's default spot while the layout is placed: point, x, y on UIParent, in UI
-- units, for the options (or a Spell panel size, or nil). 0.22.0 (row b22Timers): while the
-- game's timers are placed, its own spot. 0.23.0 (spec item 4): under the game's input hints box
-- at its tallest (Plan.CDM.hub), 17 in, its top 201 down, for a button of `size` (nil: the
-- largest, HUB.size), with either side of the bars; but never lower than the chat's top, which
-- rises with the frames (Rising): at 120% the largest button would reach 1.8 into the chat, so
-- it stands on the chat's top, 1.8 higher and 6.2 under the hints box at its tallest.
-- 0.25.0 (raid frames, spec item 2): in a raid its top is never higher than the raid frames'
-- bottom, or the hint box's when its setting puts it under them. Where the hint box's bottom and
-- the chat's top leave no room for it (the game's timers placed: 56 at 100%, none at 120%), it
-- stands beside the hint box instead, B25.raid.gap right of it, under the raid frames.
-- 0.29.0 (spec §8): with the game's timers placed that spot is on the game's Battle.net
-- notification (Plan.ToastRect, over the chat), so the button rises until its bottom is
-- Plan.TOAST.clear over the highest place the notification can sit (its top plus
-- Plan.TOAST.spare): 569 up at Spell panels up to 100% (the medium button's bottom was 503). Where a rule that comes first leaves no room over the notification it
-- keeps its spot of before: the Controls reminder On (the hint box at its tallest stays over the
-- button, as 0.23.0 has it) and a raid (the raid frames' rule below). Without the timers placed
-- the button stands under the chat, well clear of the notification.
-- 0.31.0 (§1): the heights counted from the top (the hint box, the raid frames) are counted from
-- the real screen's top (Plan.SetScreen); HUB.size is the largest button at UI scale 100%.
function Plan.HubSpot(opts, size)
    if type(size) ~= "number" or size <= 0 then size = HUB.size end
    local rise = Rising(opts)
    local x, y = HUB.x, rise.hubY
    local clear -- the bottom 6 over the notification's highest place, while the button rises to it
    if Plan.TimersActive(opts) then
        local hub = Plan.CDM.hub
        x, y = hub.x, math.max(SCREEN_H - hub.top - size, rise.chatY + Plan.ChatHeight())
        clear = Plan.ToastRect(opts)[4] + Plan.TOAST.spare + Plan.TOAST.clear
        -- 0.31.0 (§1): nor where the screen is too low for it (the real screen at a UI scale over
        -- 100%: at 110% with Spell panels at 110%, the button would reach past the top edge).
        if y >= clear or Fill(opts).hints == 1 or clear + size > SCREEN_H then clear = nil end
    end
    local function UnderRaid(px, py)
        if not Plan.RaidShown(opts) then return px, py end
        local Q = Plan.B25.raid
        local under = SCREEN_H - Q.top - Q.h - size -- under the raid frames
        local down = Plan.HintsDown(opts)
        local hintsUnder = SCREEN_H + HINTS.y - down - HINTS.h - size -- under the hint box
        if down > 0 and py > hintsUnder and hintsUnder >= rise.chatY + Plan.ChatHeight() then
            return px, hintsUnder
        elseif down > 0 and py > hintsUnder then
            return HINTS.x + HINTS.w + Q.gap, math.min(py, under)
        end
        return px, math.min(py, under)
    end
    if clear then
        local rx, ry = UnderRaid(x, clear)
        if ry >= clear then return "BOTTOMLEFT", rx, ry end
    end
    x, y = UnderRaid(x, y)
    return "BOTTOMLEFT", x, y
end

-- The swing timers' spots: { x, y = { MainHand, OffHand, Ranged } }, each timer's bottom.
-- 0.19.0: worked out from the round map for both looks; with the square map (v as
-- Plan.MapLook takes it) each is then 14 higher (Plan.MAP_SQUARE.timersUp).
local function Timers(v)
    local s = MAP.size / 100
    local mapTop = MAP.y + MAP.frameUp + MAP.frame * s / 2 + MAP.round * s / 2
    local y, step = {}, math.floor(TIMER.h + 0.5) + TIMER.gap -- 12 + 2
    local bottom = math.ceil(mapTop + TIMER.over - 1e-9)
    if Plan.MapLook(v) == 1 then bottom = bottom + Plan.MAP_SQUARE.timersUp end
    -- 0.25.0 (map size): the timers follow the map's size, 6 over the round map's top or
    -- Plan.B25.map.squareOver over the square's edge box (both as above at the look's own size).
    local size = Plan.MapSize(v)
    if size then
        local over = Plan.MapLook(v) == 1 and Plan.B25.map.squareOver or TIMER.over
        local top
        if Plan.MapLook(v) == 1 then
            top = Plan.MapBox(v)[4]
        else
            local k = size / 100
            top = MAP.y + MAP.frameUp + MAP.frame * k / 2 + MAP.round * k / 2
        end
        bottom = math.ceil(top + over - 1e-9)
    end
    for i, name in ipairs(TIMER.order) do y[name] = bottom + (i - 1) * step end
    return { x = MAP.x + MAP.frameRight, y = y }
end

-- The rectangles the template puts on screen, for the overlap check:
-- { name = { left, bottom, right, top } } in UI units from the bottom centre,
-- worked out from the spots and sizes above. Each of the four diamond spots is
-- listed once (whichever bar is drawn there); the real bars under the inner ones
-- are not (Plan.RealBarRects). The quest tracker is taken at
-- its least height (400). The target's two aura rows are the part above the
-- frame; its cast bar is the spot it takes with the target of target shown.
-- v: the options (panelSize, hints, mapButtons), or a Spell panel size (as
-- Plan.PanelSize takes it); nil is the defaults. The hint box is listed only while
-- hints is 1; the title strip includes its two buttons while mapButtons is 1. While slim is 1
-- (0.17.0) the game's four unit frames are invisible, so their six rectangles are left out,
-- the slim bars' seven are listed and the tooltip is in its corner. While mapLook is 1
-- (0.19.0) "map" is the square's edge box and there is no title strip (MapLook.lua hides it).
function Plan.Rects(v)
    local o = Fill(type(v) == "table" and v or nil)
    local rise = Rising(v)
    local r = {}
    local function box(name, cx, cy, w, h) r[name] = { cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2 } end
    local g = Geometry(v)
    for ring, sides in pairs(FaceSpots(v)) do
        for side, c in pairs(sides) do box(ring .. " " .. side .. " diamond", c.x, c.y, g.w, g.h) end
    end
    local FRAMES = Frames(v)
    if Plan.MapLook(v) == 1 then
        r.map = Plan.MapBox(v)
    else
        local m = Plan.MapOf(v) -- 0.25.0: the size follows the Map size setting
        local roundCentre = m.y + MAP.frameUp + MAP.frame * m.size / 100 / 2
        local round = MAP.round * m.size / 100
        box("map", m.x + MAP.frameRight, roundCentre, round, round)
        Plan.ROUND[r.map] = true -- 0.29.0: checked as the circle it is (Plan.Overlaps)
        local out = o.mapButtons == 1 and STRIP_OUT or { left = 0, right = 0 }
        r["title strip"] = { MAP.x + STRIP.x - STRIP.w / 2 - out.left, MAP.y + STRIP.up,
            MAP.x + STRIP.x + STRIP.w / 2 + out.right, MAP.y + STRIP.up + STRIP.h }
    end
    local timers = Timers(v)
    for name, y in pairs(timers.y) do r[name .. " timer"] = { timers.x - TIMER.w / 2, y, timers.x + TIMER.w / 2, y + TIMER.h } end
    local function frame(spot, size) return RectAt(spot[1], spot[4], spot[5], size.w, size.h) end
    r.player = frame(FRAMES.Player, UNIT)
    r.pet = frame(FRAMES.Pet, SMALL)
    local target = frame(FRAMES.Target, UNIT)
    r.target = target
    local tot = Plan.TOT_SPOT -- on the target frame's corner named by relativePoint
    local cornerX = tot.relativePoint:find("LEFT") and target[1] or target[3]
    local cornerY = tot.relativePoint:find("TOP") and target[4] or target[2]
    r["target of target"] = RectAt(tot.point, cornerX + tot.x, cornerY + tot.y, SMALL.w, SMALL.h)
    local a = TARGET_AURAS
    local pictureLeft = (target[1] + target[3]) / 2 - a.picture.w / 2
    local pictureTop = (target[2] + target[4]) / 2 + a.picture.h / 2
    local aurasTop = pictureTop + a.startY + a.rows * a.size + (a.rows - 1) * a.spacing
    r["target auras"] = { pictureLeft + a.startX, target[4], pictureLeft + a.startX + a.rowWidth, aurasTop }
    local castTop = target[2] + TARGET_CAST.y
    r["target cast bar"] = { target[1] + TARGET_CAST.x, castTop - TARGET_CAST.h, target[1] + TARGET_CAST.x + TARGET_CAST.w, castTop }
    -- The sub-menu buttons and their prompts under them (Plan.WheelParts).
    local _, wheelY = Plan.Moved(v, "spell wheels") -- 0.18.0: both hang on the bottom anchor
    for name, q in pairs(Plan.WheelParts(wheelY)) do r[name] = q end
    local shoulders = Plan.Shoulders(v)
    local sl, sr = shoulders.left, shoulders.right
    r["LB targeting picture"] = RectAt(sl[1], sl[2], sl[3], SHOULDER.w, SHOULDER.h)
    r["RB targeting picture"] = RectAt(sr[1], sr[2], sr[3], SHOULDER.w, SHOULDER.h)
    local W, H = SCREEN_W, SCREEN_H
    local tr = W / 2 + TRACKER.x
    r["quest tracker"] = { tr - TRACKER.w, H + TRACKER.y - TRACKER.h, tr, H + TRACKER.y }
    local cl = -W / 2 + CHAT.x
    r.chat = { cl, rise.chatY, cl + CHAT.w, rise.chatY + Plan.ChatHeight() }
    if Plan.TimersActive(v) then -- 0.30.6 (§3): and its edit box (CHAT_EDIT)
        r.chat = { cl - CHAT_EDIT.left, Plan.ChatEditBox(v)[2], cl + CHAT.w, rise.chatY + Plan.ChatHeight() }
    end
    -- 0.29.0 (spec §8): the game's Battle.net notification over the chat, kept clear by the PE
    -- button's default only. A room: the Arrange window and the status line leave it out.
    r["Battle.net notification room"] = Plan.ToastRect(v)
    r["buffs and debuffs"] = { W / 2 + AURAS.right - AURAS.w, H + AURAS.bottom, W / 2 + AURAS.right, H + AURAS.top }
    r["XP bars"] = { -596 / 2, H + XP_TOP_Y - 2 * XP_H, 596 / 2, H + XP_TOP_Y }
    local tipRight = W / 2 + rise.tipX
    r.tooltip = { tipRight - TOOLTIP.w, rise.tipY, tipRight, rise.tipY + TOOLTIP.h }
    local _, hubX, hubY = Plan.HubSpot(v)
    r["round button"] = { -W / 2 + hubX, hubY, -W / 2 + hubX + HUB.size, hubY + HUB.size }
    if o.hints == 1 then
        local hl = -W / 2 + HINTS.x
        r["hint box"] = { hl, H + HINTS.y - HINTS.h, hl + HINTS.w, H + HINTS.y }
    end
    if o.slim == 1 then
        for _, name in ipairs({ "player", "pet", "target", "target of target", "target auras", "target cast bar" }) do r[name] = nil end
        for name, rect in pairs(Plan.SlimRects(v)) do r[name] = rect end
        -- 0.24.0: your debuffs fill the room kept for the target's boxes, so it is not listed
        -- twice. Plan.SlimRects keeps it (Plan.TimerSpots reads it).
        r["target boxes room"] = nil
        -- 0.30.6 (§3): the pet's room is the pet's four places ("pet buffs") and, with the game's
        -- timers placed, the tracked buff icons past them: not listed twice either.
        r["pet boxes room"] = nil
        local tipX, tipY = Plan.TooltipSpot() -- 0.25.0: lower (Text at 16)
        r.tooltip = { W / 2 + tipX - TOOLTIP.w, tipY, W / 2 + tipX, tipY + TOOLTIP.h }
    end
    -- 0.22.0 (row b22Timers): the game's four timer pieces and the room over the large icons.
    local cdm = Plan.TimerSpots(v)
    if cdm then
        for _, name in ipairs(Plan.CDM.order) do r[Plan.CDM.names[name]] = cdm[name].rect end
        r["large timer icons room"] = cdm.room
    end
    -- 0.25.0: the new pieces, each only while its row is On.
    local B = Plan.B25
    if Plan.TeamShown(v) then
        -- Row b25Party: the four teammate boxes from the left edge, each its own live piece (its
        -- offset added here, as for the other live pieces).
        local T = B.team
        local tw = Plan.TeamWidth(v) -- 0.32.0 (§1): as wide as the room before the outer left spell panel
        for i = 1, 4 do
            local name = "teammate " .. i
            local dx, dy = Plan.Moved(v, name)
            local tl = -W / 2 + T.left + (i - 1) * (tw + T.gap) + dx
            local up = Plan.TeamLift() -- 0.35.0 (1.5): one row higher over a second row of small timer icons
            local q = { tl, T.bottom + dy + up, tl + tw, T.bottom + T.h + dy + up }
            -- 0.35.0 (1.5, review): lifted, clear of the pieces listed so far (Plan.TeamTop).
            if up > 0 then q[4] = Plan.TeamTop(q, r) end
            r[name] = q
        end
    end
    if Plan.RaidShown(v) then
        -- The raid frames: the game's raid frames in the top left corner. The controls reminder hides
        -- in a raid (spec item 2), so its box is not listed.
        -- With its setting Under (Plan.RaidHints), the hint box stands under the corner (Plan.HintsDown).
        local Q = B.raid
        r["raid corner"] = { -W / 2 + Q.left, H - Q.top - Q.h, -W / 2 + Q.left + Q.w, H - Q.top }
        r["hint box"] = nil
        local down = Plan.HintsDown(v)
        if down > 0 then
            local hl = -W / 2 + HINTS.x
            r["hint box"] = { hl, H + HINTS.y - down - HINTS.h, hl + HINTS.w, H + HINTS.y - down }
        end
    end
    if Plan.B25On("b25Quests") then
        -- Row b25Quests: the game's quest list is off; our quest timer at its old top right.
        local Q = B.questTimer
        r["quest tracker"] = nil
        r["quest timer"] = { tr - Q.w, H + TRACKER.y - Q.h, tr, H + TRACKER.y }
    end
    -- 0.22.0 (the cast bar and focus frame): the cast bar and the focus frame, where the preset has them.
    for _, key in ipairs(Plan.MORE.order) do
        if Plan.MoreActive(v, key) then
            local q = Plan.MORE[key].rect
            r[key] = { q[1], q[2], q[3], q[4] }
        end
    end
    -- 0.18.0: the Edit Mode pieces where the player moved them (the live ones were worked
    -- out moved above: FaceSpots, Shoulders, SlimRects, the bottom anchor).
    for _, def in ipairs(Plan.ARRANGE) do
        if def.kind == "apply" then
            local dx, dy = Plan.Moved(v, def.key)
            if dx ~= 0 or dy ~= 0 then
                for _, name in ipairs(def.rects) do
                    local q = r[name]
                    if q then q[1], q[2], q[3], q[4] = q[1] + dx, q[2] + dy, q[3] + dx, q[4] + dy end
                end
            end
        end
    end
    -- 0.25.0: the large timer icons and the 0.25.0 debuffs share one room (the debuff mode Auto or
    -- Off, nothing moved apart in Arrange): your debuffs inside the large icons' rectangle (the same
    -- one) are listed once, as your debuffs, the size of that room. Never while the large icons are
    -- lifted (Plan.DebuffLift: the mode On, or the 0.24.0 debuffs, which never step aside and so
    -- are checked as a piece of their own).
    local e, d = r["large timer icons"], r["target debuffs"]
    if e and d and not Plan.DebuffLift(v) and d[1] >= e[1] - 1e-9 and d[2] >= e[2] - 1e-9
        and d[3] <= e[3] + 1e-9 and d[4] <= e[4] + 1e-9 then
        r["target debuffs"] = { e[1], e[2], e[3], e[4] }
        r["large timer icons"] = nil
    end
    return r
end

-- The game's four real bars, invisible under the inner diamonds: { main, lt, rt,
-- both } each { left, bottom, right, top }, at Spell panel size v. Not part of
-- Plan.Rects: they sit under the face by design.
function Plan.RealBarRects(v)
    local r = {}
    local spots = BarSpots(v)
    for spot, bar in pairs(SPOT_FACE) do
        local s = spots[spot]
        local w, h = BAR.w * s.s, BAR.h * s.s
        r[bar] = { s.x - w / 2, s.y - h / 2, s.x + w / 2, s.y + h / 2 }
    end
    return r
end

-- 0.23.0 (spell wheels): each bar's eight buttons, collapsed (the layout's ShouldExpand 0), as
-- { x, y } from the bar's centre: the d-pad group then the face group
-- (Blizzard_GamepadActionBars/ActionBarStyles.lua:180-187). A pressed button sits 2 lower
-- (ActionBarStyles.lua:11-12, 140-143). A wheel's choices reach 78 from its centre (60 out,
-- 36-unit icons: FlyoutRadial.lua:25, 28).
Plan.WHEEL_BUTTONS = {
    { -92, 0 }, { -58, 17 }, { -24, 0 }, { -58, -17 },
    { 25, 0 }, { 55, 18 }, { 85, 0 }, { 55, -18 },
}
Plan.WHEEL_REACH = 78
Plan.WHEEL_PRESSED = 2

-- For every button of every real bar at Spell panel size v, the rectangle { l, b, r, t } its
-- wheel's choices take (from the screen's bottom centre), with the button pressed or not; each
-- carries its name. offsetScale: how the button's offset counts (the bar's scale or 1; the
-- device has not shown which); nil: the bar's scale. spots: the bars' spots (nil: BarSpots(v)).
function Plan.WheelChoices(v, offsetScale, spots)
    local out = {}
    spots = spots or BarSpots(v) -- 0.24.0: or the spots given (Plan.FullBarSpots())
    local reach, pressed = Plan.WHEEL_REACH, Plan.WHEEL_PRESSED
    for _, spot in ipairs({ "top", "left", "right", "both" }) do
        local s = spots[spot]
        local k = offsetScale or s.s
        for i, b in ipairs(Plan.WHEEL_BUTTONS) do
            local x, y = s.x + b[1] * k, s.y + b[2] * k
            out[#out + 1] = { x - reach, y - pressed * k - reach, x + reach, y + reach, name = SPOT_FACE[spot] .. " button " .. i }
        end
    end
    return out
end

-- The two sub-menu wheels: centred on the sub-menu buttons, 175 across (the
-- mockup's ring; the game puts its eight buttons 60 out, FlyoutRadial.lua:28).
function Plan.Wheels(v)
    local _, wheelY = Plan.Moved(v, "spell wheels") -- 0.18.0
    local y = SPOTS.bottom.y - 50 + wheelY
    return { { x = -138, y = y, r = 87.5 }, { x = 138, y = y, r = 87.5 } }
end

local function Anchor(spot)
    return { point = spot[1], relativeTo = spot[2], relativePoint = spot[3], x = spot[4], y = spot[5] }
end

local function Spot(point, relativePoint, x, y)
    return { point = point, relativeTo = UI, relativePoint = relativePoint, x = x, y = y }
end

-- Every piece of the template, in the order of the spec's table. A piece with no
-- `anchor` keeps its place and only gets settings. `moved` is true where the game
-- must be told the piece is no longer in its default position.
function Plan.Pieces(opts)
    local o = Fill(opts)
    o.mapSize = type(opts) == "table" and opts.mapSize or nil -- 0.25.0: not a default, Plan.MapSize reads it
    local FRAMES = Frames(opts) -- they rise at the larger Spell panel sizes
    local rise = Rising(opts)   -- and the chat and the tooltip with them (0.16.0)
    local list = {}
    -- key (0.18.0): the piece of Plan.ARRANGE this one belongs to; its offset is added to the
    -- spot, and the piece carries the key and the offset (arrange, dx, dy) for Plan.MarkWritten.
    local function add(system, index, anchor, settings, key)
        local p = { system = system, index = index, anchor = anchor, settings = settings, moved = anchor and true or nil }
        if key and anchor then
            local dx, dy = Plan.Moved(opts, key)
            anchor.x, anchor.y = anchor.x + dx, anchor.y + dy
            p.arrange, p.dx, p.dy = key, dx, dy
        end
        list[#list + 1] = p
    end
    -- HeaderUnderneath 1 puts the map's title strip under the map (0.11.1 spec, 3); left
    -- out by Plan.Apply when the game has no such setting.
    -- 0.19.0: the size and the spot of the map look (Round: Size 2 at -6, 0; Square: Size 5 at -10, 0).
    local m = Plan.MapOf(o)
    add("Minimap", nil, Spot("BOTTOM", "BOTTOM", m.x, m.y), { Size = (m.size - 50) / 10, HeaderUnderneath = 1 }, "map")
    -- 0.16.0: the chat bottom left, over the PE button and the pet frame (see CHAT).
    add("ChatFrame", nil, Spot("BOTTOMLEFT", "BOTTOMLEFT", CHAT.x, rise.chatY),
        { WidthHundreds = math.floor(CHAT.w / 100), WidthTensAndOnes = CHAT.w % 100,
          HeightHundreds = math.floor(Plan.ChatHeight() / 100), HeightTensAndOnes = Plan.ChatHeight() % 100 }, "chat")
    -- 0.16.0: the buffs and debuffs under the XP bars, left of the quest tracker, which is
    -- top right (see AURAS and TRACKER).
    add("AuraFrame", "BuffFrame", Spot("TOPRIGHT", "TOPRIGHT", AURAS.right, AURAS.top), nil, "buffs and debuffs")
    add("AuraFrame", "DebuffFrame", Spot("TOPRIGHT", "TOPRIGHT", AURAS.right, AURAS.top - AURA_DEBUFF_GAP), nil, "buffs and debuffs")
    add("ObjectiveTracker", nil, Spot("TOPRIGHT", "TOPRIGHT", TRACKER.x, TRACKER.y), { Height = 0 }, "quest tracker")
    -- The XP bars along the top edge, centred, at 100% (0.11.1 spec, 1).
    add("StatusTrackingBar", "StatusTrackingBar1", Spot("TOP", "TOP", 0, XP_TOP_Y), { Size = 10 }, "XP bars")
    add("StatusTrackingBar", "StatusTrackingBar2", Spot("TOP", "TOP", 0, XP_TOP_Y - XP_H), { Size = 10 }, "XP bars")
    add("GamepadMainActionBar", nil, nil, { Compact = 0, ShowEmptyBars = 0, ShouldExpand = 0 })
    add("UnitFrame", "Player", Anchor(FRAMES.Player), nil, "player")
    add("UnitFrame", "Pet", Anchor(FRAMES.Pet), nil, "player")
    -- BuffsOnTop 1 (as the game's Gamepad preset has it): the target's auras grow up, so
    -- the cast bar keeps its spot under the frame. Left out by Plan.Apply when the game has
    -- no such setting.
    add("UnitFrame", "Target", Anchor(FRAMES.Target), { BuffsOnTop = 1 }, "target")
    -- 0.16.0: the tooltip above the target of target (see TOOLTIP). Left out by Plan.Apply
    -- when the game has no such system. 0.17.0: in the bottom right corner while the slim
    -- bars are on (Plan.SLIM.tooltip).
    if o.slim == 1 then
        local tipX, tipY = Plan.TooltipSpot() -- 0.25.0: lower with Text at 16
        add("HudTooltip", nil, Spot("BOTTOMRIGHT", "BOTTOMRIGHT", tipX, tipY), nil, "tooltip")
    else
        add("HudTooltip", nil, Spot("BOTTOMRIGHT", "BOTTOMRIGHT", rise.tipX, rise.tipY), nil, "tooltip")
    end
    local visibility = { Ranged = o.ranged, MainHand = o.mainHand, OffHand = o.offHand }
    local timers = Timers(o)
    for _, name in ipairs(TIMER.order) do
        add("SwingTimer", name, Spot("BOTTOM", "BOTTOM", timers.x, timers.y[name]),
            { Scale = 3, Width = 0, Height = 0, Visibility = visibility[name] }, "swing timers")
    end
    -- 0.22.0 (row b22Timers, with Slim bars On): the game's four timer pieces (Plan.TimerSpots).
    -- Left out by Plan.Apply on a client without them.
    local cdm = Plan.TimerSpots(opts)
    if cdm then
        for _, name in ipairs(Plan.CDM.order) do
            local t = cdm[name]
            add("CooldownViewer", name, Spot(t.point, t.rel or "BOTTOMLEFT", t.x, t.y), t.settings, t.key)
        end
    end
    -- 0.22.0 (the cast bar and focus frame): the cast bar and the focus frame at the preset's spots, with the
    -- settings the layout already holds (none written). Left out by Plan.Apply on a client
    -- without them.
    for _, key in ipairs(Plan.MORE.order) do
        if Plan.MoreActive(opts, key) then add(Plan.MORE[key].system, Plan.MORE[key].index, Plan.MoreAnchor(key), nil, key) end
    end
    -- 0.25.0 (row b25Party, with Slim bars On): the game's party frames from the first teammate box's
    -- bottom left corner (Plan.B25.team, before any Arrange move: they are invisible, SlimBars.lua),
    -- out of the top lines of the chat, and not raid style (EditModeManagerConstantsDocumentation.lua:794;
    -- the Gamepad UI uses the raid style whatever the setting, Blizzard_EditMode/Shared/EditModeManager.lua:468-471).
    -- Left out by Plan.Apply on a client without the piece.
    if Plan.PartyActive(o) then
        local T = Plan.B25.team
        add("UnitFrame", "Party", Spot("BOTTOMLEFT", "BOTTOMLEFT", T.left, T.bottom), { UseRaidStylePartyFrames = 0 })
    end
    -- 0.25.0 (raid frames): the game's raid frames from the screen's top left (Plan.B25.raid), at the
    -- least Frame Width and Frame Height (stored as the steps from the least, so 0 and 0:
    -- EditModeSettingDisplayInfo.lua:16-22, 277-298), separate groups side by side, one column each
    -- (EditModeSettingDisplayInfo.lua:303-311, read the same way in EditModeManager.lua:480-488).
    -- The group columns are named here and made the game's number by Plan.Apply (enums.value). Left
    -- out by Plan.Apply on a client without the piece or the settings.
    if Plan.RaidActive() then
        local Q = Plan.B25.raid
        add("UnitFrame", "Raid", Spot("TOPLEFT", "TOPLEFT", Q.left, -Q.top),
            { FrameWidth = Q.frameW - Q.minW, FrameHeight = Q.frameH - Q.minH, RaidGroupDisplayType = "SeparateGroupsVertical" })
    end
    -- 0.28.0 (spec section 6, Q2): the stun alert at 70% while its switch is On. No spot, only the
    -- size; left out by Plan.Apply on a client without the system or the setting.
    if Plan.StunOn() then
        add("LossOfControl", nil, nil, { Size = Plan.STUN_SIZE })
    end
    return list
end

-- The entry of a layout for a system (and index name), or nil.
local function FindEntry(layout, systemNumber, indexNumber)
    for _, entry in ipairs(layout.systems or {}) do
        if entry.system == systemNumber and (indexNumber == nil or entry.systemIndex == indexNumber) then
            return entry
        end
    end
    return nil
end

local function SetSetting(entry, settingNumber, value)
    entry.settings = entry.settings or {}
    for _, s in ipairs(entry.settings) do
        if s.setting == settingNumber then
            s.value = value
            return
        end
    end
    entry.settings[#entry.settings + 1] = { setting = settingNumber, value = value }
end

-- Writes the pieces into a layout, in place. A piece whose system or index is
-- missing from the layout, or from enums, is skipped. Returns how many pieces
-- changed an entry.
function Plan.Apply(layout, pieces, enums)
    if type(layout) ~= "table" or type(pieces) ~= "table" or type(enums) ~= "table" then return 0 end
    local changed = 0
    for _, p in ipairs(pieces) do
        local systemNumber = enums.system and enums.system[p.system]
        local indexNumber
        local known = systemNumber ~= nil
        if known and p.index ~= nil then
            indexNumber = enums.index and enums.index[p.system] and enums.index[p.system][p.index]
            known = indexNumber ~= nil
        end
        local entry = known and FindEntry(layout, systemNumber, indexNumber) or nil
        if entry then
            if p.anchor then
                entry.anchorInfo = {
                    point = p.anchor.point, relativeTo = p.anchor.relativeTo, relativePoint = p.anchor.relativePoint,
                    offsetX = p.anchor.x, offsetY = p.anchor.y,
                }
                entry.anchorInfo2 = nil -- a second anchor would keep the old spot
            end
            if p.moved then entry.isInDefaultPosition = false end
            if p.settings then
                local names = {}
                for name in pairs(p.settings) do names[#names + 1] = name end
                sort(names)
                local numbers = enums.setting and enums.setting[p.system] or {}
                for _, name in ipairs(names) do
                    -- 0.25.0: a value given by name is the game's number for it (enums.value), or left out.
                    local value = p.settings[name]
                    if type(value) == "string" then value = type(enums.value) == "table" and enums.value[name] and enums.value[name][value] or nil end
                    if numbers[name] ~= nil and value ~= nil then SetSetting(entry, numbers[name], value) end
                end
            end
            changed = changed + 1
        end
    end
    return changed
end

-- A new layout: a copy of `base` with our name, the account-wide type and the
-- Gamepad style, and every piece applied. 0.22.0 (a layout for each character): with `name`, a character's
-- own layout: that name and the type Character.
function Plan.Build(base, opts, enums, name)
    local layout = DeepCopy(base)
    layout.layoutName = name or Plan.NAME
    layout.layoutType = enums and enums.layoutType and (name and enums.layoutType.Character or enums.layoutType.Account)
    layout.interfaceStyle = enums and enums.style and enums.style.Gamepad
    Plan.Apply(layout, Plan.Pieces(opts), enums)
    return layout
end

---------------------------------------------------------------------------
-- The module
---------------------------------------------------------------------------

-- How the game's layouts are changed: data only, the way Blizzard's own
-- "new layout" does it (EditModeManagerFrameMixin:MakeNewLayout,
-- Blizzard_EditMode/Shared/EditModeManager.lua:1567-1589), without touching
-- the manager: C_EditMode.SaveLayouts with the whole list (presets first,
-- then the saved layouts), then C_EditMode.OnLayoutAdded, or
-- C_EditMode.SetActiveLayout for a layout that is already saved. The game
-- then places its own frames. Every change ends with a reload request, so the
-- layout is applied once more by Blizzard code alone.
--
-- Index arithmetic: C_EditMode.GetLayouts() returns only the saved layouts,
-- but its activeLayout counts the presets first (Modern 1, Classic 2,
-- Gamepad 3; a preset's index is its Enum.EditModePresetLayouts value + 1).
--
-- The game remembers the active layout per character, so the layout to go back
-- to is kept per character (0.11.1 spec, 2; 0.11.2): in the game's own
-- per-character saved file (PocketEssentialsCharDB, the TOC's
-- SavedVariablesPerCharacter line, as Blizzard's own addons do, e.g.
-- Blizzard_AuctionHouseUI/Blizzard_AuctionHouseUI.toc:4), at
-- PE.charDB.ctrlLayoutPrev = { name, layoutType, preset }, written when a
-- switch-on has really happened on that character. Core loads that table with
-- the account-wide one. No character name is needed: 0.11.1 keyed the entry by
-- UnitName("player") and GetRealmName(), and on the device the name never read
-- (the check waited for it forever). Two older entries are read once (Migrate):
-- opts.prev, the 0.11.0 file's single entry for the whole account, and
-- opts.prevs[<name>-<realm>], 0.11.1's, when this character's name can be read.
--
-- The name and realm are still read, for the debug log only (CharKey): which
-- part fails is logged once a session, so the cause can be found. Nothing waits
-- on them. UnitName (Blizzard_APIDocumentationGenerated/UnitDocumentation.lua:
-- 2489-2503, secret when the unit's identity is restricted), GetRealmName
-- (ConnectionDocumentation.lua:69-75), UNKNOWNOBJECT ("Unknown", compared the
-- same way in Blizzard_RaidUI/Mainline/Blizzard_RaidUI.lua:706).
--
-- At each login, and at each switch-on, Settle runs once the game has handed
-- Edit Mode its layouts (EditModeManagerFrameMixin:IsInitialized,
-- Blizzard_EditMode/Shared/EditModeManager.lua:216-218, true once
-- UpdateLayoutInfo, line 1012, ran on EDIT_MODE_LAYOUTS_UPDATED, line 193): a
-- layout list read before that may be incomplete, and saving it could lose the
-- player's own layouts. Until then it listens for the next
-- PLAYER_ENTERING_WORLD and EDIT_MODE_LAYOUTS_UPDATED through the core's own
-- event list (PE:RegisterCoreEvent), because a module that is off hears none
-- of its own events; both are dropped as soon as Settle has run. While off,
-- this happens only when a layout is remembered for this character (or an
-- older entry is still to be read), so a player who never used the feature has
-- nothing registered at all.
--
-- Settle, with the feature on: an entry for this character means it was
-- switched on here before: nothing changes, the bars are placed (or left, with
-- the "another layout" status line, when another layout is active). No entry:
-- the switch-on steps (remember this character's current layout, make ours
-- active, ask for the reload). With the feature off: an entry while ours is
-- active means it was switched off on another character: this character's own
-- layout comes back and the reload is asked for; an entry while another layout
-- is active is only forgotten.
--
-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, B1): "left, when another layout is active" holds
-- for a layout the player picked during a session. A login that finds another layout active after
-- a session that ended with ours active puts ours back (the game came up on its Gamepad preset by
-- itself on the device): the character's mark, Snap.SeenStart, Snap.Seen, Snap.NeedsSwitch, Snap.Back.

local tostring, pcall = tostring, pcall

local TEXT_OFF = "Switching it on or off applies after a reload. Off brings back your own layout."
local TEXT_USING = "The Pocket Essentials layout is in use. You can still move the map, chat or frames in Edit Mode."
-- 0.26.0 (B2): followed by the name of ours and where the button is (Snap.Another).
local TEXT_ANOTHER = "Another Edit Mode layout is active."
local TEXT_NEEDS_GAMEPAD = "Needs the game's Gamepad UI (Options, Controller, Enable Gamepad UI)."
local TEXT_NO_LAYOUTS = "This game version has no layouts an addon can change."
local TEXT_EDIT_MODE = "Close Edit Mode first."
local TEXT_NAME_REFUSED = "The game refused the layout name."
local RELOAD_REASON = "Reload to finish the layout change."
-- Said in chat when a login, not a tap, changed this character's layout: the reload
-- request itself only shows in the settings window, which is closed at login.
local CHAT_SWITCHED_ON = "This character now uses the Screen layout. Open the settings and tap Reload now to finish."
local CHAT_SWITCHED_OFF = "This character's own screen layout is back. Open the settings and tap Reload now to finish."
local CHAT_UPDATED = "The Screen layout was updated to the new arrangement (changes you made to it in Edit Mode are replaced). Open the settings and tap Reload now to finish."
-- Status lines while the login check waits (0.12.0 spec, "Getting it without taps"): no silent waiting.
local TEXT_WAIT_FIGHT = "Updating the layout after this fight."
local TEXT_WAIT_LAYOUTS = "Waiting for the game's layouts."
-- Under the "Using" line while our spell pictures are off for a reason (PE.FaceBars:Status()).
local TEXT_FACE_OFF = "Pocket Essentials' spell panels are off: "
local MAX_LAYOUTS = 5 -- per type (EditModeManagerConstantsDocumentation.lua, EditModeMaxLayoutsPerType)

local mod
local note             -- a refusal, shown in the status line until the next switch-on
local wanted = false   -- the switch is on (the queued work checks it when it runs)
local enumCache, presetCache

local function Say(text)
    note = text
    if PE.debugOn then PE:Debug("ctrlLayout", "answer: " .. tostring(text)) end
    if mod then
        mod:Print(text)
        mod:RefreshPanel()
    end
end

local function Api()
    local api = C_EditMode
    if type(api) == "table" and type(api.GetLayouts) == "function" and type(api.SetActiveLayout) == "function"
        and type(api.SaveLayouts) == "function" and type(api.OnLayoutAdded) == "function" then
        return api
    end
    return nil
end

-- The value fn reads, or nil if it raises (a group this client does not have).
local function Optional(fn)
    local ok, v = pcall(fn)
    if ok then return v end
    return nil
end

-- Raises if any table is missing; called through pcall only.
local function ReadEnums()
    local e = {
        system = {
            Minimap = Enum.EditModeSystem.Minimap,
            ChatFrame = Enum.EditModeSystem.ChatFrame,
            AuraFrame = Enum.EditModeSystem.AuraFrame,
            ObjectiveTracker = Enum.EditModeSystem.ObjectiveTracker,
            StatusTrackingBar = Enum.EditModeSystem.StatusTrackingBar,
            GamepadMainActionBar = Enum.EditModeSystem.GamepadMainActionBar,
            UnitFrame = Enum.EditModeSystem.UnitFrame,
            SwingTimer = Enum.EditModeSystem.SwingTimer,
            -- 0.16.0 (EditModeManagerConstantsDocumentation.lua:749): may be missing on another
            -- client: Plan.Apply then leaves the tooltip out.
            HudTooltip = Optional(function() return Enum.EditModeSystem.HudTooltip end),
            -- 0.22.0 (row b22Timers): the game's timers (EditModeManagerConstantsDocumentation.lua:758).
            -- Here and below each may be missing on another client: Plan.Apply then leaves the four out.
            CooldownViewer = Optional(function() return Enum.EditModeSystem.CooldownViewer end),
            -- 0.22.0 (the cast bar and focus frame): the cast bar (EditModeManagerConstantsDocumentation.lua:739).
            CastBar = Optional(function() return Enum.EditModeSystem.CastBar end),
            -- 0.28.0 (smallStun; EditModeManagerConstantsDocumentation.lua:766): may be missing.
            LossOfControl = Optional(function() return Enum.EditModeSystem.LossOfControl end),
        },
        setting = {
            -- HeaderUnderneath may be nil (an older client): Plan.Apply then leaves it out.
            Minimap = { Size = Enum.EditModeMinimapSetting.Size, HeaderUnderneath = Enum.EditModeMinimapSetting.HeaderUnderneath },
            ChatFrame = {
                WidthHundreds = Enum.EditModeChatFrameSetting.WidthHundreds,
                WidthTensAndOnes = Enum.EditModeChatFrameSetting.WidthTensAndOnes,
                HeightHundreds = Enum.EditModeChatFrameSetting.HeightHundreds,
                HeightTensAndOnes = Enum.EditModeChatFrameSetting.HeightTensAndOnes,
            },
            ObjectiveTracker = { Height = Enum.EditModeObjectiveTrackerSetting.Height },
            StatusTrackingBar = { Size = Enum.EditModeStatusTrackingBarSetting.Size },
            GamepadMainActionBar = {
                Compact = Enum.EditModeGamepadMainActionBarSetting.Compact,
                ShowEmptyBars = Enum.EditModeGamepadMainActionBarSetting.ShowEmptyBars,
                ShouldExpand = Enum.EditModeGamepadMainActionBarSetting.ShouldExpand,
            },
            SwingTimer = {
                Scale = Enum.EditModeSwingTimerSetting.Scale,
                Width = Enum.EditModeSwingTimerSetting.Width,
                Height = Enum.EditModeSwingTimerSetting.Height,
                Visibility = Enum.EditModeSwingTimerSetting.Visibility,
            },
            -- BuffsOnTop (EditModeManagerConstantsDocumentation.lua:792) may be missing, its
            -- whole group too: Plan.Apply then leaves it out.
            UnitFrame = {
                BuffsOnTop = Optional(function() return Enum.EditModeUnitFrameSetting.BuffsOnTop end),
                -- 0.25.0 (row b25Party; EditModeManagerConstantsDocumentation.lua:794). May be missing:
                -- Plan.Apply then leaves it out.
                UseRaidStylePartyFrames = Optional(function() return Enum.EditModeUnitFrameSetting.UseRaidStylePartyFrames end),
                -- 0.25.0 (raid frames; EditModeManagerConstantsDocumentation.lua:800-803). Each may be
                -- missing: Plan.Apply then leaves it out.
                FrameWidth = Optional(function() return Enum.EditModeUnitFrameSetting.FrameWidth end),
                FrameHeight = Optional(function() return Enum.EditModeUnitFrameSetting.FrameHeight end),
                RaidGroupDisplayType = Optional(function() return Enum.EditModeUnitFrameSetting.RaidGroupDisplayType end),
            },
            -- 0.28.0 (smallStun; EditModeManagerConstantsDocumentation.lua:525-532). May be missing.
            LossOfControl = Optional(function() return { Size = Enum.EditModeLossOfControlSetting.Size } end),
            -- 0.22.0 (EditModeManagerConstantsDocumentation.lua:377-396).
            CooldownViewer = Optional(function()
                return {
                    Orientation = Enum.EditModeCooldownViewerSetting.Orientation,
                    IconLimit = Enum.EditModeCooldownViewerSetting.IconLimit,
                    IconDirection = Enum.EditModeCooldownViewerSetting.IconDirection,
                    IconSize = Enum.EditModeCooldownViewerSetting.IconSize,
                    IconPadding = Enum.EditModeCooldownViewerSetting.IconPadding,
                    -- 0.30.6 (§3, the option bigCooldowns; EditModeManagerConstantsDocumentation.lua:390).
                    VisibleSetting = Enum.EditModeCooldownViewerSetting.VisibleSetting,
                    BarWidthScale = Enum.EditModeCooldownViewerSetting.BarWidthScale,
                }
            end),
        },
        index = {
            AuraFrame = {
                BuffFrame = Enum.EditModeAuraFrameSystemIndices.BuffFrame,
                DebuffFrame = Enum.EditModeAuraFrameSystemIndices.DebuffFrame,
            },
            UnitFrame = {
                Player = Enum.EditModeUnitFrameSystemIndices.Player,
                Target = Enum.EditModeUnitFrameSystemIndices.Target,
                Pet = Enum.EditModeUnitFrameSystemIndices.Pet,
                -- 0.22.0 (the cast bar and focus frame): the focus frame (EditModeManagerConstantsDocumentation.lua:825).
                Focus = Optional(function() return Enum.EditModeUnitFrameSystemIndices.Focus end),
                -- 0.25.0 (row b25Party): the party frames (EditModeManagerConstantsDocumentation.lua:826).
                Party = Optional(function() return Enum.EditModeUnitFrameSystemIndices.Party end),
                -- 0.25.0 (raid frames): the raid frames (EditModeManagerConstantsDocumentation.lua:827).
                Raid = Optional(function() return Enum.EditModeUnitFrameSystemIndices.Raid end),
            },
            SwingTimer = {
                MainHand = Enum.EditModeSwingTimerSystemIndices.MainHand,
                OffHand = Enum.EditModeSwingTimerSystemIndices.OffHand,
                Ranged = Enum.EditModeSwingTimerSystemIndices.Ranged,
            },
            StatusTrackingBar = {
                StatusTrackingBar1 = Enum.EditModeStatusTrackingBarSystemIndices.StatusTrackingBar1,
                StatusTrackingBar2 = Enum.EditModeStatusTrackingBarSystemIndices.StatusTrackingBar2,
            },
            -- 0.22.0 (EditModeManagerConstantsDocumentation.lua:399-409).
            CooldownViewer = Optional(function()
                return {
                    Essential = Enum.EditModeCooldownViewerSystemIndices.Essential,
                    Utility = Enum.EditModeCooldownViewerSystemIndices.Utility,
                    BuffIcon = Enum.EditModeCooldownViewerSystemIndices.BuffIcon,
                    BuffBar = Enum.EditModeCooldownViewerSystemIndices.BuffBar,
                }
            end),
        },
        layoutType = {
            Preset = Enum.EditModeLayoutType.Preset,
            Account = Enum.EditModeLayoutType.Account,
            -- 0.22.0 (a layout for each character; EditModeManagerConstantsDocumentation.lua:520). May be
            -- missing on another client: a character's own layout is then not made.
            Character = Optional(function() return Enum.EditModeLayoutType.Character end),
        },
        style = { Gamepad = Enum.InputDeviceInterfaceType.Gamepad },
        -- Modern (0.24.0, row b24StepAside): the keyboard-and-mouse preset, the game's default
        -- layout (EditModeManagerConstantsDocumentation.lua:632, 1052). May be missing on another
        -- client: a step aside then only puts back a remembered keyboard layout.
        preset = { Gamepad = Enum.EditModePresetLayouts.Gamepad,
                   Modern = Optional(function() return Enum.EditModePresetLayouts.Modern end) },
        numPresets = Enum.EditModePresetLayoutsMeta.NumValues,
        -- 0.25.0 (raid frames): setting values Plan.Pieces gives by name (Plan.Apply), here the raid
        -- frames' group columns (EditModeManagerConstantsDocumentation.lua:985-995). May be missing:
        -- Plan.Apply then leaves the setting out.
        value = { RaidGroupDisplayType = Optional(function()
            return { SeparateGroupsVertical = Enum.RaidGroupDisplayType.SeparateGroupsVertical }
        end) },
    }
    return e
end

-- Every value must be a number; one missing means this game version is not
-- the one this file was written for.
local function AllNumbers(t)
    for _, v in pairs(t) do
        if type(v) == "table" then
            if not AllNumbers(v) then return false end
        elseif type(v) ~= "number" then
            return false
        end
    end
    return true
end

-- The enums table PE.LayoutPlan wants (plus layoutType.Preset, preset.Gamepad
-- and numPresets), or nil.
local function Enums()
    if enumCache then return enumCache end
    local ok, e = pcall(ReadEnums)
    if not ok or type(e) ~= "table" or not AllNumbers(e) then return nil end
    enumCache = e
    return e
end

local function GamepadBar()
    local bar = GamepadMainActionBarFrame
    return type(bar) == "table" and bar or nil
end

local function EditModeOpen()
    local manager = EditModeManagerFrame
    if type(manager) ~= "table" then return false end
    if type(manager.IsShown) == "function" then
        local ok, shown = pcall(manager.IsShown, manager)
        if ok and shown then return true end
    end
    if type(manager.IsEditModeActive) == "function" then
        local ok, active = pcall(manager.IsEditModeActive, manager)
        if ok and active then return true end
    end
    return false
end

-- A fresh copy of the game's presets (a copy: it may be changed), or nil.
local function CopyOfPresets()
    local manager = EditModePresetLayoutManager
    if type(manager) ~= "table" or type(manager.GetCopyOfPresetLayouts) ~= "function" then return nil end
    local ok, list = pcall(manager.GetCopyOfPresetLayouts, manager)
    if ok and type(list) == "table" then return list end
    return nil
end

-- A short description of each preset, in the game's order, or nil if the
-- list cannot be trusted.
local function Presets()
    if presetCache then return presetCache end
    local e = Enums()
    local list = e and CopyOfPresets()
    if not list or #list ~= e.numPresets then return nil end
    local out = {}
    for i = 1, #list do
        local preset = list[i]
        if type(preset) ~= "table" or preset.layoutType ~= e.layoutType.Preset or preset.layoutIndex ~= i - 1 then
            return nil
        end
        out[i] = { name = preset.layoutName, id = preset.layoutIndex, style = preset.interfaceStyle }
    end
    presetCache = out
    return out
end

-- state = { api, info (the game's answer, a copy), presets, saved, numPresets,
--           active (index counting the presets), current (summary or nil) }
-- or nil and the reason.
local function ReadState()
    local api = Api()
    if not api then return nil, "C_EditMode is missing a function" end
    local presets = Presets()
    if not presets then return nil, "the game's preset layouts could not be read" end
    local ok, info = pcall(api.GetLayouts)
    if not ok then return nil, "C_EditMode.GetLayouts failed: " .. tostring(info) end
    if type(info) ~= "table" or type(info.layouts) ~= "table" or type(info.activeLayout) ~= "number" then
        return nil, "C_EditMode.GetLayouts gave no layout list"
    end
    local state = {
        api = api, info = info, presets = presets, saved = info.layouts,
        numPresets = #presets, active = info.activeLayout,
    }
    local active = state.active
    if active >= 1 and active <= #presets then
        local preset = presets[active]
        state.current = { name = preset.name, preset = preset.id, style = preset.style, isPreset = true }
    else
        local layout = info.layouts[active - #presets]
        if type(layout) == "table" then
            state.current = { name = layout.layoutName, layoutType = layout.layoutType, style = layout.interfaceStyle }
        end
    end
    return state
end

-- A saved layout by name (and type). Returns its index counting the presets,
-- and the layout.
local function FindSaved(state, name, layoutType)
    if type(name) ~= "string" then return nil end
    for i, layout in ipairs(state.saved) do
        if type(layout) == "table" and layout.layoutName == name
            and (layoutType == nil or layout.layoutType == layoutType) then
            return state.numPresets + i, layout
        end
    end
    return nil
end

local function FindPreset(state, id)
    if type(id) ~= "number" then return nil end
    local preset = state.presets[id + 1]
    if preset and preset.id == id then return id + 1, preset end
    return nil
end

-- The index of our saved layout, or nil. 0.22.0 (a layout for each character): in a session with the
-- character's own layout (Plan.own) that one, of type Character, and nil until its name is known.
local function OursIndex(state)
    local e = Enums()
    if not state or not e then return nil end
    local own = Plan.own
    if own then
        if not own.name or not e.layoutType.Character then return nil end
        return (FindSaved(state, own.name, e.layoutType.Character))
    end
    return (FindSaved(state, Plan.NAME, e.layoutType.Account))
end

local function IsOursActive()
    local state = ReadState()
    local index = state and OursIndex(state)
    return index ~= nil and state.active == index
end

local function GamepadPresetIndex(state)
    local e = Enums()
    return e and (FindPreset(state, e.preset.Gamepad)) or nil
end

---------------------------------------------------------------------------
-- Each character's own layout to go back to (see the notes above Say)
---------------------------------------------------------------------------

-- "<name>-<realm>" of the character playing, or nil and which part failed. For
-- the debug log and the one-time read of 0.11.1's entries only: nothing waits on it.
local function CharKey()
    if type(UnitName) ~= "function" or type(GetRealmName) ~= "function" then return nil, "no function" end
    local okName, name = pcall(UnitName, "player")
    local okRealm, realm = pcall(GetRealmName)
    if not okName or not okRealm then return nil, "error" end
    if issecretvalue and issecretvalue(name) then return nil, "name secret" end
    if issecretvalue and issecretvalue(realm) then return nil, "realm secret" end
    if type(name) ~= "string" or name == "" then return nil, "name empty" end
    if type(realm) ~= "string" or realm == "" then return nil, "realm empty" end
    if name == UNKNOWNOBJECT then return nil, "unknown name" end
    return name .. "-" .. realm
end

local nameLogged = false

-- Once a session, with the debug log on: whether the character's name can be
-- read, and if not, which part failed (0.11.1 never found it on the device).
local function LogNameOnce()
    if nameLogged or not PE.debugOn then return end
    nameLogged = true
    local key, why = CharKey()
    PE:Debug("ctrlLayout", key and "the character's name reads" or ("the character's name does not read: " .. tostring(why)))
end

-- This character's own saved table (Core: PE.charDB), or nil before it is loaded.
local function CharDB()
    local t = PE.charDB
    return type(t) == "table" and t or nil
end

-- This character's layout to go back to, or nil.
local function ThisPrev()
    local t = CharDB()
    local entry = t and t.ctrlLayoutPrev
    return type(entry) == "table" and entry or nil
end

-- Writes (or, with nil, removes) this character's entry.
local function SetThisPrev(entry)
    local t = CharDB()
    if t then t.ctrlLayoutPrev = entry end
end

local function HasLegacy()
    return type(mod.opts) == "table" and type(mod.opts.prev) == "table"
end

-- 0.11.1's entry for this character in the account-wide file (opts.prevs, by
-- name and realm) and its key, or nil (none, or the name cannot be read).
local function OldNamedPrev()
    local opts = mod.opts
    local prevs = type(opts) == "table" and opts.prevs
    if type(prevs) ~= "table" or next(prevs) == nil then return nil end
    local key = CharKey()
    local entry = key and prevs[key]
    if type(entry) == "table" then return entry, key end
    return nil
end

-- An older entry is still to be read for this character.
local function HasOldEntry()
    return HasLegacy() or OldNamedPrev() ~= nil
end

-- Reads the older entries once. 0.11.1's entry for this character becomes its
-- entry (and leaves the account-wide file). 0.11.0's single entry becomes it if
-- ours is active here; otherwise it is dropped.
local function Migrate()
    local named, key = OldNamedPrev()
    if named then
        mod.opts.prevs[key] = nil
        if not ThisPrev() then SetThisPrev(named) end
        if PE.debugOn then PE:Debug("ctrlLayout", "the 0.11.1 layout to go back to moved to this character's own file") end
    end
    if not HasLegacy() then return end
    local legacy = mod.opts.prev
    mod.opts.prev = false
    if ThisPrev() then return end
    local state = ReadState()
    local index = state and OursIndex(state)
    local kept = index ~= nil and state.active == index
    -- Ours here is either of ours: in a session with the character's own layout, the shared
    -- layout the 0.11.0 file made counts too (SwitchOn then makes the character's own).
    local e = Enums()
    if not kept and state and e and Plan.own then
        local shared = FindSaved(state, Plan.NAME, e.layoutType.Account)
        kept = shared ~= nil and state.active == shared
    end
    if kept then SetThisPrev(legacy) end
    if PE.debugOn then PE:Debug("ctrlLayout", "the 0.11.0 layout to go back to was " .. (kept and "kept for this character" or "dropped")) end
end

-- See the notes above Say.
local function EditModeReady()
    local manager = EditModeManagerFrame
    if type(manager) ~= "table" or type(manager.IsInitialized) ~= "function" then return true end -- cannot tell: go ahead, as 0.11.0
    local ok, ready = pcall(manager.IsInitialized, manager)
    if not ok then return true end
    return ready and true or false
end

local pending = false   -- Settle is still to run (a login check, or a switch-on)
local waiting = false   -- listening for the next PLAYER_ENTERING_WORLD or EDIT_MODE_LAYOUTS_UPDATED
local Settle            -- set below the option rows, which it may run
local onWaitEvent
local WAIT_EVENTS = { "PLAYER_ENTERING_WORLD", "EDIT_MODE_LAYOUTS_UPDATED" }
local WAIT_KEY = "ctrlLayout:wait"

local function StopWaiting()
    if not waiting then return end
    waiting = false
    for _, event in ipairs(WAIT_EVENTS) do PE:UnregisterCoreEvent(event, WAIT_KEY) end
end

local function StartWaiting()
    if waiting then return end
    waiting = true
    onWaitEvent = onWaitEvent or PE:Wrap("ctrlLayout", function()
        PE:RunOutOfCombat("ctrlLayout:settle", Settle)
    end)
    for _, event in ipairs(WAIT_EVENTS) do PE:RegisterCoreEvent(event, WAIT_KEY, onWaitEvent) end
end

local pendingTap = false -- the Settle still to run was asked for by a tap on the switch
local atLogin = true     -- the module is being switched on by the login, not by a tap
local autoSwitch = false -- SwitchOn is running from a login check, not from a tap

-- Asks for Settle: now if it can, else at the next of those events, out of combat.
-- byTap: a tap on the switch asked for it (a refusal then switches the feature
-- back off, and a switch-off always asks for the reload).
local function Begin(byTap)
    pending = true
    if byTap then pendingTap = true end
    StartWaiting()
    PE:RunOutOfCombat("ctrlLayout:settle", Settle)
end

local TEXT_AUTO_FAILED = "This character could not be switched to the Pocket layout. It tries again at the next login."

-- After a tap: switches the feature back off after a refusal, once OnEnable has
-- returned. From a login check (autoSwitch) the switch is account-wide and other
-- characters may use the layout, so it stays on: the reason goes to the status
-- line and the next login tries again.
local function Refuse(text)
    if autoSwitch then
        Say(text or TEXT_AUTO_FAILED)
        if PE.debugOn then PE:Debug("ctrlLayout", "automatic switch-on refused; the switch stays on") end
        return
    end
    if text then Say(text) end
    if PE.debugOn then PE:Debug("ctrlLayout", "switch-on refused") end
    mod:After(0, function() PE:SetModuleEnabled("ctrlLayout", false) end)
end

local function Fail(msg)
    PE:LogError("ctrlLayout", msg)
    Refuse(nil)
end

---------------------------------------------------------------------------
-- Bars: the game's four gamepad bar anchors and the both-triggers bar, moved
-- and scaled as whole frames (spec "Bars (placed by the addon)").
--
-- Blizzard_GamepadActionBars (build 1.60.1.70938, unchanged in 71091): ActionBarTemplates.xml
-- makes PageUnit's Top, Left, Right and Bottom CenteredAnchor (50 x 50,
-- CENTER on PageUnit at (0, 58), (-195, 0), (195, 0), (0, -58)), each with a
-- Bar anchored CENTER on it. The game sets no scale on them and re-anchors
-- only the Top, Left and Right anchors, in PageUnit:RefreshCompactLayout
-- (PageUnit.lua:292-315). The both-triggers bar is moved itself, because the
-- sub-menu buttons follow the bottom anchor (ClassActionFlyout.lua:24-25).
-- Since 0.14.0 the four bars are placed at 60% under the inner diamonds; FaceBars.lua
-- makes them invisible (their anchors' alpha) once its pictures show.
--
-- These frames hold protected spell buttons: nothing here runs in combat
-- (everything goes through PE:RunOutOfCombat), and nothing is ever written
-- into the game's tables; the points and scales found are kept here.
---------------------------------------------------------------------------

local REFRESH_METHOD = "RefreshCompactLayout"

-- Each frame by its path from GamepadMainActionBarFrame, and the BarSpots group it takes.
local BAR_FRAMES = {
    { spot = "top", path = { "PageUnit", "TopCenteredAnchor" } },
    { spot = "left", path = { "PageUnit", "LeftCenteredAnchor" } },
    { spot = "right", path = { "PageUnit", "RightCenteredAnchor" } },
    { spot = "bottom", path = { "PageUnit", "BottomCenteredAnchor" } },
    { spot = "both", path = { "PageUnit", "BottomCenteredAnchor", "Bar" } },
}

local found = {}        -- [frame] = { points = { { point, relativeTo, relativePoint, x, y }, ... }, scale }
local foundOrder = {}   -- the frames in `found`, in the order they were first read
local placed = false    -- the bars are where the addon put them
local refreshHooked = false
local missingLogged = false

local function Child(t, key)
    if type(t) ~= "table" then return nil end
    local v = t[key]
    return type(v) == "table" and v or nil
end

-- The five frames as { [spot] = frame }, or nil (logged once) if one is missing.
local function BarFrames()
    local out = {}
    for _, b in ipairs(BAR_FRAMES) do
        local f = GamepadBar()
        for _, key in ipairs(b.path) do f = Child(f, key) end
        if not f then
            if not missingLogged then
                missingLogged = true
                if PE.debugOn then
                    PE:Debug("ctrlLayout", "bars not placed: GamepadMainActionBarFrame." .. table.concat(b.path, ".") .. " is missing")
                end
            end
            return nil
        end
        out[b.spot] = f
    end
    return out
end

-- Reads a frame's points and scale, once a session. True if they are known.
local function Remember(f)
    if found[f] then return true end
    if type(f.GetNumPoints) ~= "function" or type(f.GetPoint) ~= "function" or type(f.GetScale) ~= "function" then
        return false
    end
    local ok, n = pcall(f.GetNumPoints, f)
    if not ok or type(n) ~= "number" then return false end
    local points = {}
    for i = 1, n do
        local okPoint, point, relativeTo, relativePoint, x, y = pcall(f.GetPoint, f, i)
        if not okPoint or type(point) ~= "string" then return false end
        points[i] = { point, relativeTo, relativePoint, x, y }
    end
    local okScale, scale = pcall(f.GetScale, f)
    if not okScale or type(scale) ~= "number" then return false end
    found[f] = { points = points, scale = scale }
    foundOrder[#foundOrder + 1] = f
    return true
end

local function Movable(f)
    return type(f.ClearAllPoints) == "function" and type(f.SetPoint) == "function" and type(f.SetScale) == "function"
end

-- One frame to CENTER on the screen's bottom centre at (x, y) UI units, scale s.
local function Put(f, x, y, s)
    local ok, err = pcall(f.ClearAllPoints, f)
    if ok then ok, err = pcall(f.SetScale, f, s) end
    if ok then ok, err = pcall(f.SetPoint, f, "CENTER", UIParent, "BOTTOM", x / s, y / s) end
    if not ok then PE:LogError("ctrlLayout", "A bar could not be placed: " .. tostring(err)) end
end

-- A frame's points as read before the first change, then its scale.
local function PutBackPoints(f, points)
    local ok, err = pcall(f.ClearAllPoints, f)
    for _, p in ipairs(points) do
        if ok then ok, err = pcall(f.SetPoint, f, p[1], p[2], p[3], p[4], p[5]) end
    end
    return ok, err
end

-- The points the game itself keeps for a re-anchored bar anchor with Compact
-- off (PageUnit.anchorPoints, filled by InitializeCompactLayout,
-- PageUnit.lua:271-290; read only), as { { point, relativeTo, relativePoint,
-- x, y }, ... }, or nil when that table is missing or empty.
local function GamePoints(pageUnit, anchor)
    local all = Child(pageUnit, "anchorPoints")
    local list = all and all[anchor]
    if type(list) ~= "table" or #list == 0 then return nil end
    local out = {}
    for i, p in ipairs(list) do
        if type(p) ~= "table" or type(p.point) ~= "string" then return nil end
        out[i] = { p.point, p.relativeTo, p.relativePoint, p.x or 0, p.y or 0 }
    end
    return out
end

---------------------------------------------------------------------------
-- Pieces placed with the bars (0.12.0): the two LB / RB targeting pictures and
-- the target of target. Out of a fight only, like the bars; their points are
-- read before the first change and put back when the bars are.
--
-- The targeting pictures are PageUnit's LeftShoulderBackground and
-- RightShoulderBackground textures (the friendly and hostile icons sit on them),
-- anchored to the main bar's anchor at -108 / +108, 42
-- (Blizzard_GamepadActionBars/MainActionBarFrame.xml:18-26). Moving the main bar to
-- its corner would take them along, so they are anchored on the screen's bottom instead:
-- until 0.13.0 where that anchor held them (the main bar centred, 42 up: -108, 84 and
-- 108, 84), in 0.14.0 and 0.15.0 beside the map (BOTTOMRIGHT at -76, 128 and BOTTOMLEFT
-- at 76, 128), since 0.16.0 beside the "LB + LT" / "RB + RT" prompts (Plan.SHOULDERS,
-- BOTTOMRIGHT at -178, 155 and BOTTOMLEFT at 178, 155).
-- No game code re-anchors them (MainActionBarFrame.lua:631-649 only sets their
-- pictures and the pressed highlight, which is anchored on them).
--
-- The target of target is TargetFrame.totFrame, a secure button made by
-- TargetFrameMixin:CreateTargetofTarget (Blizzard_UnitFrame/Mainline/TargetFrame.lua:732-737)
-- from TargetofTargetFrameTemplate (Mainline/TargetFrame.xml:397-405: 120 by 49,
-- under the target frame's bottom right). It is no Edit Mode system and the game
-- does not re-anchor it for the target frame (only the focus frame's, lines
-- 1175-1215), so it is placed here: above the target frame, its left edges lined up,
-- the mirror of the pet above the player.
---------------------------------------------------------------------------

local EXTRAS = {
    { name = "LB targeting picture", get = function() return Child(Child(GamepadBar(), "PageUnit"), "LeftShoulderBackground") end,
      point = function() local s = Plan.Shoulders().left return s[1], UIParent, "BOTTOM", s[2], s[3] end },
    { name = "RB targeting picture", get = function() return Child(Child(GamepadBar(), "PageUnit"), "RightShoulderBackground") end,
      point = function() local s = Plan.Shoulders().right return s[1], UIParent, "BOTTOM", s[2], s[3] end },
    { name = "target of target", get = function() return Child(type(TargetFrame) == "table" and TargetFrame or nil, "totFrame") end,
      point = function() local t = Plan.TOT_SPOT return t.point, TargetFrame, t.relativePoint, t.x, t.y end },
}

local extraFound = {}   -- [region] = { { point, relativeTo, relativePoint, x, y }, ... } read before the first change
local extraPlaced = {}  -- regions placed by the addon, in order

-- A region's points, or nil when they cannot be read.
local function ReadPoints(f)
    if type(f.GetNumPoints) ~= "function" or type(f.GetPoint) ~= "function" then return nil end
    local ok, n = pcall(f.GetNumPoints, f)
    if not ok or type(n) ~= "number" then return nil end
    local points = {}
    for i = 1, n do
        local okPoint, point, relativeTo, relativePoint, x, y = pcall(f.GetPoint, f, i)
        if not okPoint or type(point) ~= "string" then return nil end
        points[i] = { point, relativeTo, relativePoint, x, y }
    end
    return points
end

local function PlaceExtras()
    for _, x in ipairs(EXTRAS) do
        local ok, f = pcall(x.get)
        if not ok or type(f) ~= "table" or type(f.ClearAllPoints) ~= "function" or type(f.SetPoint) ~= "function" then
            if PE.debugOn then PE:Debug("ctrlLayout", x.name .. " not placed: not found") end
        else
            local points = extraFound[f] or ReadPoints(f)
            if not points then
                if PE.debugOn then PE:Debug("ctrlLayout", x.name .. " not placed: its points cannot be read") end
            else
                if not extraFound[f] then
                    extraFound[f] = points
                    extraPlaced[#extraPlaced + 1] = f
                end
                local okMove, err = pcall(f.ClearAllPoints, f)
                if okMove then okMove, err = pcall(f.SetPoint, f, x.point()) end
                if not okMove then PE:LogError("ctrlLayout", "The " .. x.name .. " could not be placed: " .. tostring(err)) end
            end
        end
    end
end

local function RestoreExtras()
    for _, f in ipairs(extraPlaced) do
        local ok, err = PutBackPoints(f, extraFound[f])
        if not ok then PE:LogError("ctrlLayout", "A targeting picture or the target of target could not be put back: " .. tostring(err)) end
    end
end

---------------------------------------------------------------------------
-- The game's controller hint box (0.13.0): the box top left that lists LB / RB
-- targeting, ping and auto-run. It is the game's own setting "Show persistent
-- controls information" (Blizzard_SettingsDefinitions_Shared/Gamepad.lua:140), the
-- console setting GamepadShowPersistentInputLegend; the box hides itself as soon as
-- it changes (Blizzard_Gamepad/UI/PersistentInputLegend/GamepadPersistentInputLegend.lua:
-- 201-203, 273, 297). Since 0.16.0 the "Controls reminder" row (opts.hints) picks it:
-- Off (0) writes "0" when the layout is placed, as since 0.13.0; On (1) writes "1". Either
-- way the player's value is saved once (opts.hintsWas) and written back when the layout is
-- put back or switched off. While a value is saved it is not set again unless the row was
-- tapped since (hintsTapped), so a player who changes the game's own option while the
-- layout is on keeps it. Out of a fight only (both callers run there).
---------------------------------------------------------------------------

local HINTS_SETTING = "GamepadShowPersistentInputLegend"

-- The setting's value as a string, or nil when it cannot be read.
local function ReadHints()
    if not (C_CVar and type(C_CVar.GetCVar) == "function") then return nil end
    local ok, v = pcall(C_CVar.GetCVar, HINTS_SETTING)
    if not ok or v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return tostring(v)
end

-- True if the game took the value.
local function WriteHints(value)
    if not (C_CVar and type(C_CVar.SetCVar) == "function") then return false end
    local ok, took = pcall(C_CVar.SetCVar, HINTS_SETTING, value)
    return ok and took ~= false
end

local hintsTapped = false -- the Controls reminder row was tapped since the value was last written

-- 0.25.0 (raid frames, spec item 2): in the top left corner's raid (Plan.RaidShown) the box hides,
-- or with the setting "Controls reminder in a raid" Under shows under the raid frames; the box
-- itself, a plain frame of the game's on UIParent (GamepadPersistentInputLegend.xml:38-42), is moved
-- there and back (its points read first, as for the extras above). A change of the raid state is
-- written even when the value is saved. The raid state the value was written for is saved with it
-- (opts.hintsRaid: 1 for a raid, nil otherwise; cleared with opts.hintsWas), as the game keeps the
-- setting between sessions: a login in a raid, out of one after a raid write, or with the row now
-- Off, writes the right value once. With the row Off and nothing written in a raid, opts.hintsRaid
-- is nil, the state never changes and all is as 0.24.0.
local PlaceHints, ShowHints
do
    local said           -- the last raid line said: "hidden", "under", or nil (not in a raid)
    local legendFound    -- the hint box's points before its first move, or nil
    local legendDown = 0 -- how much lower than its own spot it stands now

    local function Legend()
        local f = GamepadPersistentInputLegend -- GamepadPersistentInputLegend.xml:38
        if type(f) ~= "table" or type(f.ClearAllPoints) ~= "function" or type(f.SetPoint) ~= "function" then return nil end
        return f
    end

    -- The box `down` lower than its own spot (0: back at it).
    local function PlaceLegend(down)
        if down == legendDown then return end
        local f = Legend()
        if not f then
            if PE.debugOn then PE:Debug("ctrlLayout", "raid: the game's hint box is not there; not moved") end
            return
        end
        if down == 0 then
            local ok, err = PutBackPoints(f, legendFound or {})
            if not ok then
                PE:LogError("ctrlLayout", "The game's hint box could not be put back: " .. tostring(err))
                return
            end
            legendFound, legendDown = nil, 0
            return
        end
        local points = legendFound or ReadPoints(f)
        if not points then
            if PE.debugOn then PE:Debug("ctrlLayout", "raid: the game's hint box not moved: its points cannot be read") end
            return
        end
        legendFound = points
        local ok, err = pcall(f.ClearAllPoints, f)
        if ok then ok, err = pcall(f.SetPoint, f, "TOPLEFT", UIParent, "TOPLEFT", HINTS.x, HINTS.y - down) end
        if not ok then
            PE:LogError("ctrlLayout", "The game's hint box could not be placed under the raid frames: " .. tostring(err))
            return
        end
        legendDown = down
    end

    local function SayRaid(inRaid, under)
        if not PE.debugOn then
            said = inRaid and (under and "under" or "hidden") or nil
            return
        end
        if inRaid then
            local now = under and "under" or "hidden"
            if said ~= now then
                PE:Debug("ctrlLayout", "raid: frames in the top left corner, reminder "
                    .. (under and "under them (setting Under the raid frames)" or "hidden (setting Off)"))
            end
            said = now
        elseif said ~= nil then
            PE:Debug("ctrlLayout", "raid: out of the raid, the reminder as the Controls reminder row has it")
            said = nil
        end
    end

    PlaceHints = function()
        local opts = mod and mod.opts
        if type(opts) ~= "table" then return end
        -- The group, for Plan.RaidShown.
        local view = type(mod.View) == "function" and mod:View() or nil
        local inRaid = Plan.RaidShown(view)
        local down = Plan.HintsDown(view)
        PlaceLegend(down)
        SayRaid(inRaid, down > 0)
        local value = opts.hints == 1 and "1" or "0"
        if inRaid then value = down > 0 and "1" or "0" end
        local force = inRaid ~= (opts.hintsRaid == 1)
        if opts.hintsWas ~= nil then
            if not (hintsTapped or force) then return end
            if WriteHints(value) then
                hintsTapped = false
                opts.hintsRaid = inRaid and 1 or nil
                if PE.debugOn then PE:Debug("ctrlLayout", "the game's hint box set to " .. value .. (force and " (the raid)" or " (the row)")) end
            elseif PE.debugOn then
                PE:Debug("ctrlLayout", "the game's hint box setting could not be changed")
            end
            return
        end
        local was = ReadHints()
        if was == nil then return end
        if not WriteHints(value) then
            if PE.debugOn then PE:Debug("ctrlLayout", "the game's hint box setting could not be changed") end
            return
        end
        opts.hintsWas = was
        hintsTapped = false
        opts.hintsRaid = inRaid and 1 or nil
        if PE.debugOn then PE:Debug("ctrlLayout", "the game's hint box set to " .. value .. " (it was " .. was .. ")") end
    end

    ShowHints = function()
        local opts = mod and mod.opts
        hintsTapped = false -- nothing saved after this: the next placement writes the row's value anyway
        PlaceLegend(0) -- 0.25.0: the box back at its own spot
        said = nil
        if type(opts) ~= "table" or type(opts.hintsWas) ~= "string" then return end
        if not WriteHints(opts.hintsWas) then
            -- Kept: the next put-back tries again.
            if PE.debugOn then PE:Debug("ctrlLayout", "the game's hint box setting could not be put back") end
            return
        end
        opts.hintsWas = nil
        opts.hintsRaid = nil -- 0.25.0: the player's own value again, for no raid
        if PE.debugOn then PE:Debug("ctrlLayout", "the game's hint box setting put back") end
    end
end

---------------------------------------------------------------------------
-- 0.16.0: the pieces of the playing screen Edit Mode does not own (spec 2026-11-24
-- "0.16.0: the arrangement", "Left to the builder"): the chat without its dark box, the
-- map's black border in place of its gold ring, and the two map buttons (the "Map buttons"
-- row, opts.mapButtons). Placed with the layout, bars or not, and put back with it; each
-- piece keeps what it found before its first change. Out of a fight only: PlaceNow and
-- RestoreNow run through PE:RunOutOfCombat, and so do the two hooks below. A missing frame
-- or function skips that one piece (said once in the debug log); the rest still runs.
---------------------------------------------------------------------------

local PlaceScreen, RestoreScreen -- the block below; in a do block, as the file is near Lua's 200 locals
-- 0.16.4: everything of the snapshot (the block at the end of the file) hangs on this one
-- table, for the same reason (the file is AT the limit: a new top-level local does not
-- compile; put new ones in a do block or on a table). sources: functions other parts added
-- (mod:AddSnapshotSource).
local Snap = { sources = {} }

-- 0.17.0: the slim bars (SlimBars.lua, PE.SlimBars), reached the way the spell pictures are
-- (FaceCall below) and hung on the same table for want of a local.
--   Snap.slimOn    the "Slim bars" switch as this session found it at the first placement
--                  (nil before that). A change counts from the next reload, so this never
--                  changes afterwards.
--   Snap.SlimCall  calls PE.SlimBars[name] and returns its first two answers. Does nothing,
--                  and so SlimBars.lua does nothing, unless slimOn is true. Guarded: a
--                  missing or older SlimBars, or a call that raises, changes nothing here.
Snap.SlimCall = function(name, ...)
    if Snap.slimOn ~= true then return nil end
    local slim = PE.SlimBars
    local fn = type(slim) == "table" and slim[name] or nil
    if type(fn) ~= "function" then return nil end
    local ok, a, b = PE:Safe("ctrlLayout", fn, slim, ...)
    if ok then return a, b end
    return nil
end

-- 0.18.0: arrange it yourself (Arrange.lua, PE.Arrange), hung on the same table.
--   Snap.arrangeLogin  the "Arrange it yourself" switch as the login found it (OnLoad)
--   Snap.arrangeOn     that value once the session has asked for it (Snap.View, below
--                      PlaceNow); a change of the switch counts from the next reload
--   Snap.ArrangeCall   calls PE.Arrange[name], as SlimCall does; nothing unless arrangeOn
--   Snap.ArrangeFilter the Edit Mode pieces whose offset in our layout is not the one the
--                      options ask for now (for RewritePieces)
Snap.ArrangeCall = function(name, ...)
    if Snap.arrangeOn ~= true then return nil end
    local arrange = PE.Arrange
    local fn = type(arrange) == "table" and arrange[name] or nil
    if type(fn) ~= "function" then return nil end
    local ok, a, b = PE:Safe("ctrlLayout", fn, arrange, ...)
    if ok then return a, b end
    return nil
end
Snap.ArrangeFilter = function(p)
    if not p.arrange then return false end
    for _, key in ipairs(Plan.Pending(mod.opts)) do
        if key == p.arrange then return true end
    end
    return false
end

do
    local screenPlaced = false -- these pieces are placed (the hooks below do nothing otherwise)
    local missingSaid = {}

    local function SayMissing(what)
        if missingSaid[what] then return end
        missingSaid[what] = true
        if PE.debugOn then PE:Debug("ctrlLayout", what .. " not changed: not found on this client") end
    end

    -- A texture or frame that can be read, shown and hidden.
    local function Showable(t)
        return type(t) == "table" and type(t.IsShown) == "function" and type(t.Show) == "function"
            and type(t.Hide) == "function"
    end

    local function IsShownNow(t)
        local ok, shown = pcall(t.IsShown, t)
        return ok and shown and true or false
    end

    -- The chat's dark box. Each chat window's box is the textures listed in CHAT_FRAME_TEXTURES
    -- (Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.lua:43-63, named after the window).
    -- Each one that shows is hidden with its own Hide, and shown again at the end: nothing
    -- else. The game draws the box when the chat fades in, opened or pointed at
    -- (FCF_FadeInChatFrame, 1237-1246) and fades it out again (1276), but both skip a hidden
    -- texture and no chat code shows one again. A texture's see-through is never touched, so
    -- the player's own value is still on it when it is shown again.
    --
    -- 0.16.3: no FCF_ function is called. Until 0.16.2 this called FCF_SetWindowAlpha (1053-1063),
    -- which writes frame.oldAlpha on the chat window. Written from addon code, that field carries
    -- the addon's mark; the game's chat code reads it, the chat window is one of the windows that
    -- takes the controller (137-146), and from login on the game refused its own controller
    -- actions in the addon's name (SetPreferredGamepadInteractTarget, TargetUnit, ClearTarget,
    -- UseAction...). Found on the device on 2026-11-24 with 0.16.2's testing rows: every other
    -- part of the layout on, no refusal; this part on, refusals at once
    -- (docs/superpowers/plans/2026-11-24-blocked-action-0.16.1.md).
    local chatHidden = {}  -- box textures hidden by the addon, in order
    local chatHiddenSet = {}

    local function ChatWindows()
        local out = {}
        local n = tonumber(NUM_CHAT_WINDOWS) or 0
        for i = 1, n do
            local f = _G["ChatFrame" .. i]
            if type(f) == "table" then out[#out + 1] = { frame = f, name = "ChatFrame" .. i } end
        end
        return out
    end

    -- 0.28.0 (owner decision 5): while the Chat card's row "Chat background" is On, the box stays
    -- shown, at the darkness the game loaded (Chat.lua, Dark). Read only, through PE.Chat.
    local function ChatBoxWanted()
        local chat = PE.Chat
        if type(chat) ~= "table" or type(chat.BoxShown) ~= "function" then return false end
        local ok, shown = pcall(chat.BoxShown)
        return ok and shown == true
    end

    local RestoreChat -- below

    local function PlaceChat()
        if ChatBoxWanted() then
            if #chatHidden > 0 and PE.debugOn then PE:Debug("ctrlLayout", "chat's box shown: Chat background is on") end
            return RestoreChat()
        end
        if type(CHAT_FRAME_TEXTURES) ~= "table" then return SayMissing("the chat's box (CHAT_FRAME_TEXTURES)") end
        for _, w in ipairs(ChatWindows()) do
            for _, value in ipairs(CHAT_FRAME_TEXTURES) do
                local t = _G[w.name .. tostring(value)]
                if Showable(t) and IsShownNow(t) then
                    pcall(t.Hide, t)
                    if not chatHiddenSet[t] then
                        chatHiddenSet[t] = true
                        chatHidden[#chatHidden + 1] = t
                    end
                end
            end
        end
    end

    RestoreChat = function()
        for _, t in ipairs(chatHidden) do pcall(t.Show, t) end
        chatHidden, chatHiddenSet = {}, {}
    end

    -- Chat.lua calls this when its row "Chat background" goes On or Off: the box is shown or
    -- hidden again while these pieces are placed. Out of a fight, like the rest of these pieces.
    PE.LayoutChatBox = function()
        PE:RunOutOfCombat("ctrlLayout:chatBox", function()
            if screenPlaced then PE:Safe("ctrlLayout", PlaceChat) end
        end)
    end

    -- The map's gold ring: MinimapCompassTexture, and MinimapCompassTextureUnderlay under it
    -- (Blizzard_Minimap/Mainline/Minimap.xml:111-125, the file this client loads). The game
    -- redraws them in MinimapCluster:UpdateMinimapConfig (Camelot/Minimap.lua:31-58: a new
    -- picture for the compass, and the underlay shown only while the map rotates), so a hook
    -- on it, installed once, hides them again while placed. The underlay's wish is read again
    -- after each redraw, so the end shows it only if the game last wanted it.
    -- In its place a black disc of ours (the addon's circle picture, UI.lua's CreateDisc), 4
    -- wider than the round map (the Minimap frame, Mainline/Minimap.xml:56-62) and one frame
    -- level under it, on the map's parent so it moves and scales with the map.
    local RING_HOOK = "UpdateMinimapConfig"
    local RING = {
        { name = "MinimapCompassTexture", get = function() return MinimapCompassTexture end },
        { name = "MinimapCompassTextureUnderlay", get = function() return MinimapCompassTextureUnderlay end, redrawn = true },
    }
    local ringFound = {}  -- [texture] = shown before the addon hid it (the underlay: as the game last drew it)
    local ringOrder = {}
    local ringHooked = false
    local disc            -- { frame, art } made at the first placement
    local PlaceRing       -- below

    local function PlaceDisc()
        local map = Minimap
        if type(map) ~= "table" or type(map.GetParent) ~= "function" or type(map.GetWidth) ~= "function"
            or type(map.GetFrameLevel) ~= "function" or type(map.GetEffectiveScale) ~= "function" then
            return SayMissing("the map's black border (Minimap)")
        end
        local ok, parent = pcall(map.GetParent, map)
        if not ok or type(parent) ~= "table" then return SayMissing("the map's black border (the map's parent)") end
        if not disc then
            local UI = PE.UI
            if type(UI) ~= "table" or type(UI.CreateDisc) ~= "function" or type(CreateFrame) ~= "function" then
                return SayMissing("the map's black border (the disc)")
            end
            local frame = CreateFrame("Frame", nil, parent)
            local art = UI:CreateDisc(frame, "BACKGROUND")
            art:SetColor(0, 0, 0, 1)
            disc = { frame = frame, art = art }
        end
        local _, w = pcall(map.GetWidth, map)
        local _, level = pcall(map.GetFrameLevel, map)
        local _, mapScale = pcall(map.GetEffectiveScale, map)
        local okP, parentScale = pcall(parent.GetEffectiveScale, parent)
        local uiScale = UIParent and UIParent:GetEffectiveScale() or 1
        if type(w) ~= "number" or type(level) ~= "number" or type(mapScale) ~= "number" or not okP
            or type(parentScale) ~= "number" or parentScale <= 0 then
            return SayMissing("the map's black border (the map's size)")
        end
        -- In the parent's units: the map's own width, plus 4 screen units.
        local size = w * mapScale / parentScale + 4 * uiScale / parentScale
        local f = disc.frame
        f:SetFrameLevel(math.max(0, level - 1))
        f:SetSize(size, size)
        f:ClearAllPoints()
        f:SetPoint("CENTER", map, "CENTER", 0, 0)
        disc.art:Layout(f, size)
        f:Show()
    end

    local function HookRing()
        if ringHooked then return end
        local cluster = MinimapCluster
        if type(cluster) ~= "table" or type(cluster[RING_HOOK]) ~= "function" or type(hooksecurefunc) ~= "function" then
            return SayMissing("the hook on the map's redraw (MinimapCluster.UpdateMinimapConfig)")
        end
        local ok = pcall(hooksecurefunc, cluster, RING_HOOK, PE:Wrap("ctrlLayout", function()
            if not screenPlaced then return end
            PE:RunOutOfCombat("ctrlLayout:ring", function() if screenPlaced then PlaceRing(true) end end)
        end))
        ringHooked = ok and true or false
    end

    -- redraw: the game has just drawn the ring again (the hook).
    PlaceRing = function(redraw)
        for _, r in ipairs(RING) do
            local ok, t = pcall(r.get)
            if not ok or not Showable(t) then
                SayMissing(r.name)
            else
                local shown = IsShownNow(t)
                if ringFound[t] == nil then
                    ringFound[t] = shown
                    ringOrder[#ringOrder + 1] = t
                elseif redraw and r.redrawn then
                    ringFound[t] = shown
                end
                if shown then pcall(t.Hide, t) end
            end
        end
        -- 0.19.0: the map look (MapLook.lua). With Round it does nothing at all, unless a square
        -- map was placed earlier this session, which it then puts back. The black disc is the
        -- round map's border: it is drawn unless the square mask is on the map.
        local look, isSquare = PE.MapLook, false
        if type(look) == "table" and type(look.Place) == "function" and type(look.IsSquare) == "function" then
            PE:Safe("ctrlLayout", look.Place, look, mod and mod.opts, redraw)
            local ok, answer = pcall(look.IsSquare, look)
            isSquare = ok and answer == true
        end
        if isSquare then
            if disc then disc.frame:Hide() end
        else
            PlaceDisc()
        end
        HookRing()
    end

    -- The disc's frame for the snapshot, or nil before the first placement.
    Snap.disc = function() return disc and disc.frame or nil end

    local function RestoreRing()
        for _, t in ipairs(ringOrder) do
            if ringFound[t] then pcall(t.Show, t) end
        end
        ringFound, ringOrder = {}, {}
        if disc then disc.frame:Hide() end
        -- 0.19.0: and the square map, if one was placed (MapLook.lua): the game's mask, the strip.
        local look = PE.MapLook
        if type(look) == "table" and type(look.Restore) == "function" then PE:Safe("ctrlLayout", look.Restore, look) end
    end

    -- The two map buttons beside the place name: the tracking (magnifier) frame,
    -- MinimapCluster.Tracking (Mainline/Minimap.xml:25-44), and the calendar button,
    -- GameTimeFrame (Mainline/GameTime.xml:3, Camelot/GameTimeFrameTemplate.xml:3-11). The
    -- addon-count badge, AddonCompartmentFrame, is anchored under the calendar button
    -- (Camelot/AddonCompartment.xml:3-12, and Camelot/Minimap.lua:80-90), so it would float
    -- without it: hidden with them. The mail and other rim icons are anchored to the place name
    -- on this client (Camelot/MinimapIndicatorFrameTemplate.xml:8-10, Camelot/Minimap.lua:75-76)
    -- and stay. The game shows these again on its own (the tracking frame, Mainline/Minimap.lua:398,
    -- 852, 917; the badge, Mainline/AddonCompartment.lua:166-172), so each gets an OnShow hook,
    -- installed once, that hides it again while placed; a button the game shows meanwhile is
    -- shown at the end.
    local BUTTONS = {
        { name = "the tracking button (MinimapCluster.Tracking)",
          get = function() return Child(type(MinimapCluster) == "table" and MinimapCluster or nil, "Tracking") end },
        { name = "the calendar button (GameTimeFrame)", get = function() return GameTimeFrame end },
        { name = "the addon-count badge (AddonCompartmentFrame)", get = function() return AddonCompartmentFrame end },
    }
    local buttonsFound = {}  -- [frame] = shown before the addon hid it, or shown by the game since
    local buttonOrder = {}
    local buttonHooked = {}
    local PlaceButtons       -- below

    local function ButtonsWanted()
        local opts = mod and mod.opts
        -- 0.19.0: never with the square map, whose strip is hidden (the row says "Round map only").
        return type(opts) == "table" and opts.mapButtons == 1 and Plan.MapLook(opts) ~= 1
    end

    local function HookButton(f)
        if buttonHooked[f] or type(f.HookScript) ~= "function" then return end
        local ok = pcall(f.HookScript, f, "OnShow", PE:Wrap("ctrlLayout", function()
            if not screenPlaced or ButtonsWanted() then return end
            buttonsFound[f] = true -- the game wants it shown: it is, once the layout goes
            PE:RunOutOfCombat("ctrlLayout:mapButtons", function() if screenPlaced then PlaceButtons() end end)
        end))
        buttonHooked[f] = ok and true or false
    end

    local function RestoreButtons()
        for _, f in ipairs(buttonOrder) do
            if buttonsFound[f] then pcall(f.Show, f) end
        end
        buttonsFound, buttonOrder = {}, {}
    end

    PlaceButtons = function()
        if ButtonsWanted() then return RestoreButtons() end -- Shown: as the game draws them
        for _, b in ipairs(BUTTONS) do
            local ok, f = pcall(b.get)
            if not ok or not Showable(f) then
                SayMissing(b.name)
            else
                local shown = IsShownNow(f)
                if buttonsFound[f] == nil then buttonOrder[#buttonOrder + 1] = f end
                if shown or buttonsFound[f] == nil then buttonsFound[f] = shown end
                if shown then pcall(f.Hide, f) end
                HookButton(f)
            end
        end
    end

    -- Every piece of this block, each on its own: one that raises does not stop the others.
    PlaceScreen = function()
        screenPlaced = true
        PE:Safe("ctrlLayout", PlaceHints)
        PE:Safe("ctrlLayout", PlaceChat)
        PE:Safe("ctrlLayout", PlaceRing, false)
        PE:Safe("ctrlLayout", PlaceButtons)
        PE:Safe("ctrlLayout", Snap.RaidListen) -- 0.25.0: the group followed
        PE:Safe("ctrlLayout", Snap.StunRow) -- 0.28.0: the stun alert's size, if the switch changed while this was off
        PE:Safe("ctrlLayout", Snap.QuestCall, "Start") -- 0.25.0: the quest list off while the row b25Quests is On
    end

    -- 0.25.0 (raid frames): whether these pieces are placed (Snap.RaidCorner places the hint box again).
    Snap.ScreenPlaced = function() return screenPlaced end

    -- 0.25.0 (row b25Quests): QuestTimer.lua's Start or Stop (it loads after this file, so it is
    -- looked up at the call). It does nothing while its row is Off.
    Snap.QuestCall = function(name)
        local qt = PE.QuestTimer
        if type(qt) == "table" and type(qt[name]) == "function" then qt[name]() end
    end

    RestoreScreen = function()
        screenPlaced = false
        PE:Safe("ctrlLayout", Snap.RaidListen) -- 0.25.0: the group no longer followed
        PE:Safe("ctrlLayout", Snap.QuestCall, "Stop") -- 0.25.0: the quest list shown again (QuestTimer.lua)
        PE:Safe("ctrlLayout", ShowHints)
        PE:Safe("ctrlLayout", RestoreChat)
        PE:Safe("ctrlLayout", RestoreRing)
        PE:Safe("ctrlLayout", RestoreButtons)
    end
end

---------------------------------------------------------------------------
-- Our own spell pictures (FaceBars.lua, PE.FaceBars): started after the bars are
-- placed, stopped before they are put back and whenever the feature goes off.
-- PE.FaceBars:Start() builds the pictures and only then fades the real bars, so a
-- face that cannot work leaves the game's bars showing; Stop() works at any time,
-- also in a fight; Status() is the reason the game's own bars show, or nil.
-- Every call is guarded: an older or missing FaceBars changes nothing here.
---------------------------------------------------------------------------

-- PE.FaceBars and one of its functions by name, or nil.
local function FaceCall(name)
    local face = PE.FaceBars
    if type(face) ~= "table" then return nil end
    local fn = face[name]
    if type(fn) ~= "function" then return nil end
    return face, fn
end

local SyncBars   -- below
local onFaceOff  -- made once: FaceBars.lua's safety net turned the pictures off

-- The Spell panel size the bars and the pictures use this session: read at the first
-- placement, then kept (the pictures are built once). A change rewrites the frames and
-- asks for a reload, after which all of them are at the new size together.
local sessionButtons -- 0.30.2: the Button style of this session (0 Xbox, 1 Switch), kept the same way
local sessionSize
local function SessionSize()
    if not sessionSize then sessionSize = Plan.PanelSize(mod and mod.opts) end
    return sessionSize
end

local function StartFace()
    local face, start = FaceCall("Start")
    if not face then return end
    -- The bars go to full size once our pictures are off (PlaceNow), out of a fight.
    onFaceOff = onFaceOff or PE:Wrap("ctrlLayout", function() if wanted then SyncBars() end end)
    if sessionButtons == nil then sessionButtons = (mod and type(mod.opts) == "table" and mod.opts.buttonStyle == 1) and 1 or 0 end
    Plan.buttons = sessionButtons == 1 and 1 or nil
    local ok, started, why = PE:Safe("ctrlLayout", start, face, onFaceOff, SessionSize())
    if ok and not started and PE.debugOn then
        PE:Debug("ctrlLayout", "spell pictures not shown: " .. tostring(why))
    end
end

local function StopFace()
    local face, stop = FaceCall("Stop")
    if face then PE:Safe("ctrlLayout", stop, face) end
end

-- The reason the game's own bars are showing, or nil. Reads only.
local function FaceStatus()
    local face, status = FaceCall("Status")
    if not face then return nil end
    local ok, why = pcall(status, face)
    if ok and type(why) == "string" and why ~= "" then return why end
    return nil
end

-- The round button works out its own spot again (Hub.lua asks HubSpot, below).
local function RefreshHub()
    local hub = PE.Hub
    if type(hub) == "table" and type(hub.Refresh) == "function" then PE:Safe("ctrlLayout", hub.Refresh, hub) end
end

-- Puts the bars back. The bottom anchor and the both-triggers bar, which the
-- game never re-anchors, go back to the points read before the first change.
-- The Top, Left and Right anchors follow the game's current Compact setting
-- (PageUnit:RefreshCompactLayout, PageUnit.lua:292-315), because a layout
-- picked meanwhile may have changed it: Compact on, all points on the bottom
-- anchor; Compact off, the game's own points for each, or ours if the game
-- keeps none. Every scale comes from what was read. The spell pictures stop first
-- (the real bars show again) and the pieces Edit Mode does not own come back, placed or
-- not: a hint box value saved at an earlier session is put back too.
local function RestoreNow()
    StopFace()
    Snap.SlimCall("Stop") -- the game's unit frames show again (0.17.0)
    Snap.ArrangeCall("Close", "the layout was put back") -- 0.18.0: the Arrange screen, if open
    RestoreScreen()
    if not placed then return end
    placed = false
    RefreshHub() -- the round button goes back to its own default spot
    local frames = BarFrames()
    local reanchored = {}
    if frames then
        for _, spot in ipairs({ "top", "left", "right" }) do reanchored[frames[spot]] = true end
    end
    local root = GamepadBar()
    local pageUnit = Child(root, "PageUnit")
    local compact = root ~= nil and root.useCompactLayout == true
    local order = {}
    for _, f in ipairs(foundOrder) do if not reanchored[f] then order[#order + 1] = f end end
    for _, f in ipairs(foundOrder) do if reanchored[f] then order[#order + 1] = f end end
    for _, f in ipairs(order) do
        local was = found[f]
        if Movable(f) then
            local ok, err
            if not reanchored[f] then
                ok, err = PutBackPoints(f, was.points)
            elseif compact and type(f.SetAllPoints) == "function" then
                ok, err = pcall(f.ClearAllPoints, f)
                if ok then ok, err = pcall(f.SetAllPoints, f, frames.bottom) end
            else
                ok, err = PutBackPoints(f, GamePoints(pageUnit, f) or was.points)
            end
            if ok then ok, err = pcall(f.SetScale, f, was.scale) end
            if not ok then PE:LogError("ctrlLayout", "A bar could not be put back: " .. tostring(err)) end
        end
    end
    RestoreExtras()
    if PE.debugOn then PE:Debug("ctrlLayout", "bars put back" .. (compact and " (compact)" or "")) end
end

-- 0.20.0: saved data of an older version carried over, once. Called at login (OnLoad) and
-- again before the session's offsets are first used; what was done is marked in the saved
-- files, so a second call, and every later login, changes nothing. Two things: the old
-- switch for the spell wheels (here) and the built-in arrangement (in the function).
--
-- The row "Arrange: spell wheels" (opts.arrangeWheel) is gone: the piece is always listed.
-- An offset saved for it counted only while that switch was On, so one saved with the switch
-- Off (or never set) was never applied and must not suddenly apply: it is removed. The
-- switch was the account's and the offset is each character's, so the account's file keeps
-- what the switch was (opts.wheelWas: 1 On, 0 Off) for the characters that log in later, and
-- each character's file is marked once it is done (ctrlArrange.wheel = 1).
Snap.Carry = function()
    local opts = type(mod and mod.opts) == "table" and mod.opts or nil
    if not opts then return end
    if opts.arrangeWheel ~= nil then
        opts.wheelWas = opts.arrangeWheel == 1 and 1 or 0
        opts.arrangeWheel = nil
    end
    -- The built-in arrangement (Plan.BASE_2): saved offsets are counted from it from now on,
    -- so each piece's amount is taken off its saved offset, once, and the piece stays where
    -- it was. With "Arrange it yourself" On and at least one piece moved, the offsets were in
    -- use, so a piece with none saved (it stood at the old built-in spot) gets minus its
    -- amount too; with On and nothing moved the screen was never arranged and takes the new
    -- spots. With it Off they
    -- were not in use: the screen takes the new spots, and only an offset that is saved is
    -- changed, for the day the switch goes On again. The Edit Mode pieces' offsets are the
    -- account's (opts.offsets, marked opts.arrangeBase); the live pieces' are each
    -- character's (ctrlArrange.offsets, marked ctrlArrange.base) and are carried over at
    -- that character's own first login. What our Edit Mode layout holds is not touched and
    -- neither is its record (see Plan.Pending).
    local inUse = opts.arrange == 1
    local function said(list)
        if not PE.debugOn then return end
        for _, m in ipairs(list) do
            PE:Debug("ctrlLayout", "arrange: moved into the built-in spots: " .. m.key .. " " .. PE.Plain(m.fromX) .. ","
                .. PE.Plain(m.fromY) .. " -> " .. PE.Plain(m.x) .. "," .. PE.Plain(m.y))
        end
    end
    if not (type(opts.arrangeBase) == "number" and opts.arrangeBase >= Plan.ARRANGEMENT) then
        -- The Edit Mode pieces stay where the layout holds them while the switch is On,
        -- moved or not: a new spot for them would wait for an Apply nobody asked for.
        if inUse and type(opts.offsets) ~= "table" then opts.offsets = {} end
        local list = Plan.MigrateBase(opts.offsets, opts.arrangeBase, "apply", inUse)
        opts.arrangeBase = Plan.ARRANGEMENT -- marked before anything else can go wrong
        said(list)
    end
    local char = CharDB()
    local store = char and char.ctrlArrange
    if type(store) ~= "table" then return end -- nothing saved for this character
    if not (type(store.base) == "number" and store.base >= Plan.ARRANGEMENT) then
        -- The live pieces: a character with the switch On and nothing moved was never
        -- arranged, and takes the new spots.
        local arranged = inUse and type(store.offsets) == "table" and next(store.offsets) ~= nil
        local list = Plan.MigrateBase(store.offsets, store.base, "live", arranged)
        store.base = Plan.ARRANGEMENT
        said(list)
    end
    if store.wheel ~= 1 then
        store.wheel = 1
        local e = type(store.offsets) == "table" and store.offsets["spell wheels"] or nil
        if e ~= nil and opts.wheelWas ~= 1 then
            store.offsets["spell wheels"] = nil
            if PE.debugOn then
                PE:Debug("ctrlLayout", "arrange: spell wheels: an offset saved while their old switch was Off ("
                    .. (type(e) == "table" and (PE.Plain(e.x) .. "," .. PE.Plain(e.y)) or "not readable")
                    .. ") is removed: it was never applied")
            end
        end
    end
end

-- 0.25.0: "raid", "party" or nil (alone, or the game's answer cannot be used): IsInRaid and
-- IsInGroup, the game's own test for its party frames (GroupFrameVisibility.lua:5-7).
Snap.GroupNow = function()
    local function yes(fn)
        if type(fn) ~= "function" then return false end
        local ok, v = pcall(fn)
        return ok and not (issecretvalue and issecretvalue(v)) and v == true
    end
    return (yes(IsInRaid) and "raid") or (yes(IsInGroup) and "party") or nil
end

-- 0.31.0 (spec 2026-12-28-0.31.0-stabilise.md, §1): the plan is drawn for the real screen.
--   Snap.ScreenRead()  UIParent's size, or nil for the built size: a size that does not read,
--          is hidden, is no number or is under 100, and a size within half a unit of the built
--          one (UIParent at UI scale 100% is 1365.333 wide, the plan's 1365.33). It only reads.
--   Snap.Screen()  hands that size to the plan (Plan.SetScreen); returns the size the plan is
--          drawn for. Called before anything asks the plan (OnLoad, Snap.View). In a fight,
--          once the pieces are placed for a size, the plan keeps that size: what is on screen
--          and the plan stay the same until the fight is over (Snap.ScreenApply).
--   Snap.ScreenLogin()  once a session, at the first Snap.View: notes the size the pieces are
--          placed for (Snap.screenAt) and writes the debug lines.
--   Snap.FitLog()  the debug line of what does not fit (Plan.Fit), three to a line: the log
--          cuts a line at 200 characters.
--   Snap.ScreenEvent  UI_SCALE_CHANGED and DISPLAY_SIZE_CHANGED while the feature is on: one
--          0.2 s timer folds a burst of them, then Snap.ScreenApply runs out of a fight
--          (PE:RunOutOfCombat keeps one wish of a key, so after a fight it runs once).
--   Snap.ScreenApply()  when the size differs from Snap.screenAt by more than half a unit: one
--          debug line, the layout checked against its record again (Snap.InStep) and every
--          piece of ours placed again (SyncBars, the marks' sizes). Nothing in a fight.
Snap.ScreenRead = function()
    local w, h
    local parent = UIParent
    if type(parent) == "table" then
        local okW, gotW = pcall(parent.GetWidth, parent)
        local okH, gotH = pcall(parent.GetHeight, parent)
        if okW and okH then w, h = gotW, gotH end
    end
    local function plain(x)
        return not (issecretvalue and issecretvalue(x)) and type(x) == "number" and x >= 100 and x < math.huge
    end
    if not (plain(w) and plain(h)) then return nil end
    local built = Plan.SCREEN_BUILT
    if math.abs(w - built.w) <= 0.5 and math.abs(h - built.h) <= 0.5 then return nil end
    return w, h
end
Snap.Screen = function()
    if Snap.screenAt and PE:InCombat() then return Plan.SCREEN.w, Plan.SCREEN.h end
    return Plan.SetScreen(Snap.ScreenRead())
end
-- 0.31.0 (§2): one line of the chat's text, for Plan.ChatHeight. The main chat window's font
-- (GetFont, as Chat.lua reads the chat text size) is set on one hidden text of our own, made
-- once, and that text's line height is read (FontString:GetLineHeight,
-- SimpleFontStringAPIDocumentation.lua). The chat window's own line functions are the game's
-- Lua and are never called. Every step in pcall; an answer that is hidden, no number or not
-- above 0 means no line (Plan.chatLine nil: the chat stays 170 high).
--   When: out of a fight only, next to Snap.Screen, until the layout's record was compared at
--   this login (Snap.InStep, which reads it once more first). From then on the session keeps its
--   value, so the plan and the record stay the same: a chat text size changed in the session is
--   written once at the next login. A screen size change reads it again.
-- One debug line when the value is another than the last one said.
-- 0.31.0 (review): a read that fails says which step failed (the chat's font, our own text, the
-- font on our text, the line height), and the chat keeps the height the layout's record holds
-- (Plan.chatKept; 170 with no record): no line read means no change, so nothing is written and
-- no reload is asked for because of it.
Snap.ChatLine = function()
    if PE:InCombat() or (Snap.inStepDone and Snap.chatLineRead) then return Plan.chatLine end
    Snap.chatLineRead = true
    local function plain(x) return not (issecretvalue and issecretvalue(x)) end
    -- The line, or nil and why not.
    local function read()
        local frame = DEFAULT_CHAT_FRAME
        if type(frame) ~= "table" or type(frame.GetFont) ~= "function" then return nil, "the chat's font could not be read" end
        local ok, file, size, flags = pcall(frame.GetFont, frame)
        if not ok then return nil, "the chat's font could not be read" end
        if not (plain(file) and plain(size) and plain(flags)) then return nil, "the chat's font is hidden" end
        if type(file) ~= "string" or file == "" or type(size) ~= "number" or not (size > 0) then
            return nil, "the chat's font could not be read"
        end
        local text = Snap.chatLineText
        if text == nil then
            local okMade, made = pcall(function()
                local holder = CreateFrame("Frame", nil, UIParent)
                holder:Hide()
                return holder:CreateFontString(nil, "OVERLAY")
            end)
            text = (okMade and type(made) == "table") and made or false
            Snap.chatLineText = text
        end
        if not (text and type(text.SetFont) == "function" and type(text.GetLineHeight) == "function") then
            return nil, "our text could not be made"
        end
        if not pcall(text.SetFont, text, file, size, type(flags) == "string" and flags or "") then
            return nil, "the font was refused on our text"
        end
        local okLine, got = pcall(text.GetLineHeight, text)
        if not okLine then return nil, "the line height could not be read" end
        if not plain(got) then return nil, "the line height is hidden" end
        if got == nil then return nil, "the line height is nothing" end
        if type(got) ~= "number" then return nil, "the line height is no number" end
        if got == 0 then return nil, "the line height is zero" end
        if not (got > 0) then return nil, "the line height is not above zero" end
        if not (got < math.huge) then return nil, "the line height is endless" end
        return got
    end
    local line, why = read()
    Plan.chatLine = line
    Plan.chatKept = nil
    if not line then
        local o = mod and mod.opts
        -- Before the options are loaded (OnLoad, Snap.OwnStart) the record cannot be seen:
        -- nothing is said yet (the line is read again at every call until the record was compared).
        if type(o) ~= "table" or not Snap.ownStarted then return nil end
        local rec = type(o.b22Wrote) == "table" and o.b22Wrote.chatH or nil
        if type(rec) == "number" and rec > 0 and rec < CHAT.h then Plan.chatKept = rec end
    end
    local said = line or (tostring(why) .. "/" .. tostring(Plan.chatKept))
    if PE.debugOn and Snap.chatLineSaid ~= said then
        Snap.chatLineSaid = said
        local N = Snap.ScreenText
        if line then
            PE:Debug("ctrlLayout", "chat height: one line is " .. N(line) .. " high; planned " .. Plan.ChatHeight()
                .. " high (was 170)")
        elseif Plan.chatKept then
            PE:Debug("ctrlLayout", "chat height: no line height read: " .. tostring(why) .. "; planned " .. Plan.chatKept
                .. " high as recorded")
        else
            PE:Debug("ctrlLayout", "chat height: no line height read: " .. tostring(why) .. "; planned 170 high as before")
        end
    end
    return line
end
Snap.ScreenText = function(x)
    if type(x) ~= "number" or (issecretvalue and issecretvalue(x)) then return "?" end
    if x == math.floor(x) then return tostring(x) end
    return string.format("%.1f", x)
end
Snap.FitLog = function()
    if not PE.debugOn or type(Snap.view) ~= "table" then return end
    local list = Plan.Fit(Snap.view)
    if #list == 0 then
        PE:Debug("ctrlLayout", "screen: every piece fits")
        return
    end
    for i = 1, #list, 3 do
        PE:Debug("ctrlLayout", (i == 1 and ("screen: " .. #list .. " not fitting: ") or "screen: also not fitting: ")
            .. table.concat(list, "; ", i, math.min(i + 2, #list)))
    end
end
Snap.ScreenLogin = function()
    Snap.screenAt = { w = Plan.SCREEN.w, h = Plan.SCREEN.h }
    if not PE.debugOn then return end
    local N = Snap.ScreenText
    local w, h, scale
    local parent = UIParent
    if type(parent) == "table" then
        local okW, gotW = pcall(parent.GetWidth, parent)
        local okH, gotH = pcall(parent.GetHeight, parent)
        local okS, gotS = pcall(parent.GetEffectiveScale, parent)
        w, h, scale = okW and gotW or nil, okH and gotH or nil, okS and gotS or nil
    end
    if type(scale) == "number" and not (issecretvalue and issecretvalue(scale)) then
        scale = string.format("%.2f", scale)
    else
        scale = "?"
    end
    local built = Plan.SCREEN_BUILT
    PE:Debug("ctrlLayout", "screen: UIParent " .. N(w) .. " by " .. N(h) .. ", scale " .. scale .. "; plan drawn for "
        .. N(Plan.SCREEN.w) .. " by " .. N(Plan.SCREEN.h) .. " (built for " .. N(built.w) .. " by " .. N(built.h) .. ")")
    Snap.FitLog()
end
-- The screen's size now (the built size where it does not read), and whether it differs by more
-- than half a unit from the one the pieces were placed for (true before anything was placed).
-- It only reads: the plan is not changed.
Snap.ScreenDiffers = function()
    local w, h = Snap.ScreenRead()
    if not w then w, h = Plan.SCREEN_BUILT.w, Plan.SCREEN_BUILT.h end
    local at = Snap.screenAt
    return w, h, not at or math.abs(w - at.w) > 0.5 or math.abs(h - at.h) > 0.5
end
Snap.ScreenApply = function()
    Snap.screenHeld = nil
    if not wanted then return end
    local at = Snap.screenAt
    local _, _, differs = Snap.ScreenDiffers()
    if not at or not differs then return end -- nothing placed yet (the login does it), or the same size again
    local w, h = Snap.Screen() -- out of a fight: the plan takes the new size
    if PE.debugOn then
        local N = Snap.ScreenText
        PE:Debug("ctrlLayout", "screen: changed " .. N(at.w) .. " by " .. N(at.h) .. " -> " .. N(w) .. " by " .. N(h)
            .. " (" .. tostring(Snap.screenEvent or "?") .. "); placed again")
    end
    Snap.screenAt = { w = w, h = h }
    Snap.inStepDone = nil -- the layout's record is compared with the new size (Snap.InStep)
    SyncBars()
    -- 0.32.0 (§1): the teammate boxes are as wide as the new screen allows (our own frames; the
    -- placement above reaches them only with Arrange it yourself On).
    local team = PE.TeamBoxes
    if Snap.slimOn and type(team) == "table" and type(team["Place"]) == "function" then PE:Safe("ctrlLayout", team["Place"]) end
    -- The marks beside the slim bars count the target's PvP mark from the screen's middle to its edge.
    local marks = PE.SlimMarks
    if Snap.slimOn and type(marks) == "table" and type(marks["StatusSize"]) == "function" then marks["StatusSize"]() end
    Snap.FitLog()
    -- The self-check of the new size, now (Checks.lua; nothing while the Debug log is off).
    local checks = PE.Checks
    if type(checks) == "table" and type(checks.RunOne) == "function" then checks.RunOne("layout-screen-small", "screen") end
end
Snap.ScreenFold = function()
    Snap.screenTimer = nil
    if not wanted then return end
    local at = Snap.screenAt
    local w, h, differs = Snap.ScreenDiffers()
    if not at or not differs then return end
    if PE:InCombat() and not Snap.screenHeld then
        Snap.screenHeld = true
        if PE.debugOn then
            local N = Snap.ScreenText
            PE:Debug("ctrlLayout", "screen: changed " .. N(at.w) .. " by " .. N(at.h) .. " -> " .. N(w) .. " by " .. N(h)
                .. " (" .. tostring(Snap.screenEvent or "?") .. "); held for after the fight")
        end
    end
    PE:RunOutOfCombat("ctrlLayout:screen", Snap.ScreenApply)
end
Snap.ScreenEvent = function(self, event)
    Snap.screenEvent = event
    if Snap.screenTimer then return end -- one timer for a burst of events
    Snap.screenTimer = true
    self:After(0.2, Snap.ScreenFold)
end

-- 0.18.0: what this session is drawn with, as one options table for the plan: the Spell panel
-- size and Slim bars of the session, the rows that count at once, and, when the session
-- began with "Arrange it yourself" On, the saved offsets themselves (by reference: a step in
-- the Arrange screen is seen at once). The first call decides the session: On sets
-- Plan.session, so every function of the plan adds the offsets, and tells Arrange.lua once;
-- Off sets nothing. nil before the options are loaded.
Snap.View = function()
    Snap.Screen() -- 0.31.0 (§1): the real screen's size, before the plan is asked anything
    Snap.ChatLine() -- 0.31.0 (§2): one line of the chat's text (out of a fight, until the record was compared)
    local opts = type(mod and mod.opts) == "table" and mod.opts or nil
    if not opts then return nil end
    if Snap.arrangeOn == nil then
        Snap.Carry() -- 0.20.0: saved data of an older version, before it is used
        if PE.debugOn then PE:Debug("ctrlLayout", "arrange: built-in arrangement " .. Plan.ARRANGEMENT) end
        if Snap.arrangeLogin == nil then Snap.arrangeLogin = opts.arrange == 1 end
        Snap.arrangeOn = Snap.arrangeLogin
        if Snap.arrangeOn then
            if type(opts.offsets) ~= "table" then opts.offsets = {} end
            local char = CharDB() or {} -- not loaded (never seen): the moves last for the session
            -- A table made now holds nothing an older version saved: marked as carried over.
            if type(char.ctrlArrange) ~= "table" then char.ctrlArrange = { wheel = 1, base = Plan.ARRANGEMENT } end
            if type(char.ctrlArrange.offsets) ~= "table" then char.ctrlArrange.offsets = {} end
            if type(char.ctrlArrange.alone) ~= "table" then char.ctrlArrange.alone = {} end
            Snap.view = { arrange = 1, offsets = opts.offsets, charOffsets = char.ctrlArrange.offsets,
                alone = char.ctrlArrange.alone }
            Plan.session = Snap.view
        else
            Snap.view = { arrange = 0 }
        end
    end
    local view = Snap.view
    view.panelSize = SessionSize()
    Plan.sessionPanel = view.panelSize -- 0.32.0 (§1): for Plan.TeamWidth() asked without options (TeamBoxes.lua)
    Plan.size = view.panelSize -- 0.22.0: for the lifts asked with no options
    view.hints, view.mapButtons = opts.hints, opts.mapButtons
    -- 0.19.0: the map look counts at once (the size it asks of Edit Mode follows the reload).
    view.mapLook = Plan.MapLook(opts)
    Plan.look = view.mapLook == 1 and 1 or nil
    -- 0.29.0 (review): the Map size the session began with, kept until the reload (the map on screen;
    -- the row's later changes wait for the reload, as Edit Mode does). Plan.MapSize reads it.
    if Snap.mapSizeAt == nil then Snap.mapSizeAt = Plan.MapSize(opts) end
    view.mapSize = Snap.mapSizeAt
    Plan.mapSize = Snap.mapSizeAt
    view.slim = (Snap.slimOn == true or (Snap.slimOn == nil and opts.slim == 1)) and 1 or 0
    view.b22MoreAlone = opts.b22MoreAlone -- 0.22.0: the pieces of the cast bar and focus frame left alone
    view.debuffMode = opts.debuffMode -- 0.25.0: where the large timer icons stand (Plan.DebuffMode)
    -- 0.25.0: the group the player is in (Plan.Group), for the teammate boxes' pieces and the raid
    -- frames' corner (IsInRaid, IsInGroup: as TeamBoxes.lua reads them).
    view.group = Snap.GroupNow()
    view.raidHints = opts.raidHints -- 0.25.0: the hint box in a raid (Plan.RaidHints)
    -- Our spell pictures are off (FaceBars.lua says why): no panel is drawn.
    view.faceOff = FaceStatus() ~= nil and true or nil
    if not Snap.screenAt then Snap.ScreenLogin() end -- 0.31.0 (§1): once a session
    if Snap.arrangeOn and not Snap.arrangeStarted then
        Snap.arrangeStarted = true
        Snap.ArrangeCall("Started")
    end
    return view
end

-- 0.18.0: "Arrange it yourself" is Off, yet our Edit Mode layout still holds moved pieces: the
-- row was tapped in a fight and the game reloaded before it ended, or the write failed. Once
-- a session, when the layout is placed (out of a fight): the pieces are written back to their
-- built-in spots and the reload is asked for. 0.20.0: the same when the layout was written
-- before a built-in spot changed (buffs and debuffs, Plan.BASE_2): the piece is written at
-- its new built-in spot, once, and the chat line says that instead. Only while Off: a move not yet applied in an
-- On session is never written by itself. After the write nothing waits, so it cannot loop;
-- a write that fails is not tried again until the next login.
Snap.ArrangeBack = function()
    local o = mod and mod.opts
    if type(o) ~= "table" or o.arrange == 1 or Snap.arrangeBack or not Snap.RewritePieces or Snap.RewritesWaiting() > 0 then return end
    if #Plan.Pending(o) == 0 or EditModeOpen() then return end
    -- A layout built from an older template is rebuilt whole at the next login (UpdateTemplate),
    -- built-in spots and all: nothing is written into it before that.
    if (type(o.template) == "number" and o.template or 1) < Plan.TEMPLATE then return end
    Snap.arrangeBack = true
    -- Nothing noted as written for any of them: the layout holds the spots of an older version.
    local older = true
    for _, key in ipairs(Plan.Pending(o)) do
        if type(o.offsetsWritten) == "table" and o.offsetsWritten[key] ~= nil then older = false end
    end
    if PE.debugOn then
        PE:Debug("ctrlLayout", (older and "arrange: the layout holds the built-in spots of an older version ("
            or "arrange: the switch is Off but the layout still holds moved pieces (")
            .. table.concat(Plan.Pending(o), ", ") .. "): written " .. (older and "at" or "back to") .. " their built-in spots")
    end
    if Snap.RewritePieces(Snap.ArrangeFilter, nil) and Snap.lastWrite and Snap.lastWrite.ok then
        PE:Print(older and "The Screen layout has a new built-in arrangement. Open the settings and tap Reload now to finish."
            or "Arranging is off: the pieces you had moved go back. Open the settings and tap Reload now to finish.")
    end
end

-- 0.23.0 (spell wheels): one line at each placement while our pictures show:
-- where the real bars are, where they were before the wheels (BarSpots' asOff), and the two
-- frames over them that take a tap (FaceBars.lua, as it last put them).
Snap.WheelsLog = function(spots)
    if not PE.debugOn then return end
    local function N(x)
        if type(x) ~= "number" then return tostring(x) end
        if x == math.floor(x) then return tostring(x) end
        return string.format("%.1f", x)
    end
    local function RectText(r)
        if type(r) ~= "table" then return "not made" end
        return N(r[1]) .. ", " .. N(r[2]) .. ", " .. N(r[3]) .. ", " .. N(r[4])
    end
    local was = BarSpots(SessionSize(), true)
    local face = PE.FaceBars
    local rects = type(face) == "table" and type(face.backingRects) == "table" and face.backingRects or {}
    PE:Debug("ctrlLayout", "wheels: real bars at " .. N(spots.top.x) .. ", " .. N(spots.top.y) .. " and "
        .. N(spots.right.x) .. ", " .. N(spots.right.y) .. " (were " .. N(was.top.x) .. ", " .. N(was.top.y) .. " and "
        .. N(was.right.x) .. ", " .. N(was.right.y) .. "), guards " .. RectText(rects[3]) .. " and " .. RectText(rects[4]))
end

local function PlaceNow()
    Snap.View() -- 0.18.0: the session's offsets are known before anything is placed
    -- 0.22.0: once a session, where the game's timers are (while their row is On).
    if not Snap.timersLogged and Plan.TimersOn() then
        Snap.timersLogged = true
        Snap.TimersLog()
    end
    PlaceScreen() -- the hint box, the chat's box, the map's border and buttons go with our layout, bars or not
    -- 0.17.0: and so do the slim bars, when the session began with their switch on.
    if Snap.slimOn == nil then Snap.slimOn = type(mod and mod.opts) == "table" and mod.opts.slim == 1 end
    if Snap.slimOn then
        local started, why = Snap.SlimCall("Start")
        if started == false and PE.debugOn then PE:Debug("ctrlLayout", "slim bars not shown: " .. tostring(why)) end
    end
    local frames = BarFrames()
    if not frames then return end
    -- Every frame read before any is changed.
    for _, b in ipairs(BAR_FRAMES) do
        local f = frames[b.spot]
        if not Remember(f) or not Movable(f) then
            if PE.debugOn then PE:Debug("ctrlLayout", "bars not placed: a bar frame cannot be read or moved") end
            if PE.debugOn then
                PE:Debug("ctrlLayout", "bars high: not placed (a bar frame cannot be read or moved)")
            end
            return
        end
    end
    local spots = Plan.BarSpots(SessionSize())
    placed = true
    Snap.TimersHub() -- 0.22.0: the PE button's own move, cleared or given back for the game's timers
    RefreshHub() -- the round button takes the layout's spot
    for _, b in ipairs(BAR_FRAMES) do
        local spot = spots[b.spot]
        Put(frames[b.spot], spot.x, spot.y, spot.s)
    end
    PlaceExtras()
    if PE.debugOn then PE:Debug("ctrlLayout", "bars placed") end
    if PE.debugOn and not Snap.mapRoomLogged then
        -- 0.29.0 (spec §3): once a session, where the map's size put the pieces beside it.
        Snap.mapRoomLogged = true
        local view = Snap.View()
        PE:Debug("ctrlLayout", "map size: " .. tostring(Plan.MapSize(view)) .. "% (clean up to " .. Plan.CleanMax(view)
            .. "%): targeting pictures' inner edge " .. tostring((Plan.ShoulderEdge(view))) .. ", wheels up "
            .. tostring(Plan.WheelLift(view)) .. "; moved in Arrange: LB "
            .. tostring(Plan.HasOffset(view, "LB targeting picture")) .. ", RB "
            .. tostring(Plan.HasOffset(view, "RB targeting picture")) .. ", wheels " .. tostring(Plan.HasOffset(view, "spell wheels")))
    end
    StartFace()
    -- Our pictures are off (FaceStatus says why): the game's bars show, at full size.
    if FaceStatus() then
        local full = Plan.FullBarSpots()
        full.bottom = spots.bottom -- 0.18.0: the same anchor either way, so with the spell wheels' offset
        for _, b in ipairs(BAR_FRAMES) do
            local spot = full[b.spot]
            Put(frames[b.spot], spot.x, spot.y, spot.s)
        end
        if PE.debugOn then PE:Debug("ctrlLayout", "bars at full size: the spell pictures are off") end
        if PE.debugOn then PE:Debug("ctrlLayout", "bars high: placed at A1") end
    elseif PE.debugOn and not Snap.barsHighLogged then
        -- 0.24.0: once a session; our pictures show, so the bars keep BarSpots.
        Snap.barsHighLogged = true
        PE:Debug("ctrlLayout", "bars high: not placed (the spell pictures are on)")
    end
    Snap.ArrangeCall("Placed") -- 0.18.0: our own panels and bars follow a move made this session
    if not FaceStatus() then Snap.WheelsLog(spots) end -- 0.23.0: the bars are at the row's spot
    Snap.ArrangeBack()
    Snap.InStep() -- 0.22.0: once a login, the layout in step with the settings (defined below)
end

-- Places the bars while the feature is on and our layout is the active one,
-- else puts them back; out of combat. Safe to call in any state.
SyncBars = function()
    PE:RunOutOfCombat("ctrlLayout:bars", function()
        Snap.LogActive() -- 0.22.0: the layout active at login, once (Debug log on only)
        local ours = wanted and IsOursActive()
        Snap.Seen(ours) -- 0.26.0 (B1): the character's mark, once the login check has settled
        -- 0.30.6 (review): asked before PlaceNow, so none of its early returns can skip it.
        if ours then Snap.OpenAfterReload() PlaceNow() else RestoreNow() end
    end)
end

-- Puts the bars back, out of combat, unless the feature is on again by then.
local function RestoreBars()
    PE:RunOutOfCombat("ctrlLayout:restore", function()
        if not wanted then RestoreNow() end
    end)
end

-- After the game re-anchors the bars, place them again. Installed once and
-- never removed; does nothing while the feature is off.
local function HookRefresh()
    if refreshHooked then return end
    local pageUnit = Child(GamepadBar(), "PageUnit")
    if not pageUnit or type(hooksecurefunc) ~= "function" or type(pageUnit[REFRESH_METHOD]) ~= "function" then return end
    local ok = pcall(hooksecurefunc, pageUnit, REFRESH_METHOD, PE:Wrap("ctrlLayout", function()
        if wanted then SyncBars() end
    end))
    refreshHooked = ok and true or false
end

---------------------------------------------------------------------------
-- 0.22.0 (spec item 9, a layout for each character, counts from the next reload): a layout
-- for each character. With the row On at login, our layout is this character's own one, of the
-- game's type Character, named by Plan.LayoutName from the character's whole name (read as the
-- slim bars read it: PE.SlimBars.NameParts), and built fresh from the default setup: the Gamepad
-- preset with every piece of Plan.Pieces for this character's options (no other layout is
-- copied). The shared account-wide "Pocket Essentials" is then never written, and removed only by
-- the player's two taps on "Remove the old shared layout" (0.26.0, Snap.OldTap) or by the test
-- build's "Start as a new player" (mod:ForgetLayouts).
--
-- What belongs to our layout is saved with it (Snap.OWN_KEYS: the template it was built from, the
-- offsets written into it, the copies the 0.22.0 rows keep to put pieces back, the record of what
-- those rows last wrote into it (opts.b22Wrote, Snap.WroteSet), the Edit Mode pieces' arranged offsets and the arrangement they count from). Row Off, they are the account's
-- options, as before. Row On, they are this character's record, PE.charDB.ctrlOwn, which starts
-- empty: for the session mod.opts reads and writes those keys there and every other key in the
-- account's options (Snap.OwnStart), so every reader of the options (Plan.Pieces, Plan.Pending,
-- the rows of tasks 8 to 10, Arrange.lua) acts on this character's layout without a change of its
-- own. The account's options are left untouched for when the row is Off.
--
-- The record also keeps the layout's name once made (rec.name), so a later login whose name does
-- not read finds it, and a login with the row Off can tell it is ours: that login puts the shared
-- layout back (feature On) or the player's own one (feature Off). A character that never had the
-- row On has no record, and nothing here reads the game for it.
--
-- The name is read when Edit Mode's layouts are known (Settle), not at the first moment of the
-- login: "the character's name does not read: realm empty" in a saved file (LogNameOnce) comes
-- from GetRealmName, which answers "" on this client; the name itself read there. A name that
-- does not read (no answer, or the game's UNKNOWNOBJECT, "Unknown", early in a login) is never
-- turned into a layout name: the shared layout is used for the session, and the log says so.
--
-- Where the game takes no layout of ours (five of the type already, the name refused, the
-- layout gone again after saving, or the save raising), the shared layout is used for the
-- session exactly as with the row Off (Snap.Fallback), the tab and the log say so, and a layout
-- the game did not keep is not tried again until Start over is tapped (rec.notKept; 0.26.0: the
-- row that did it before is built in).
--
-- Order and index (Blizzard_EditMode/Shared/EditModeManager.lua): GetLayouts lists the saved
-- layouts after the presets (UpdateLayoutInfo, 1018-1020), the account ones before the character
-- ones, and a new layout goes into that list right after the last one of its type, or for the
-- first character layout right after the last account layout (MakeNewLayout, 1575-1584: the
-- position counts the presets and is what OnLayoutAdded takes). The dropdown sorts them its own
-- way (SortLayouts, 1160-1168) and changes nothing saved. Five of a type at most
-- (Constants.EditModeConsts.EditModeMaxLayoutsPerType, 1002-1003;
-- EditModeManagerConstantsDocumentation.lua:1044; MAX_LAYOUTS above).
---------------------------------------------------------------------------
Snap.OWN_KEYS = { template = true, offsetsWritten = true, offsets = true, arrangeBase = true,
    b22TimersBefore = true, b22MoreBefore = true, b22MoreAlone = true, b22Wrote = true, focusCarried = true }
Snap.OWN_TEXT = {
    note = "Pocket Essentials uses its own screen layout for this character. Your own layouts are not changed. "
        .. "Turning Screen layout off puts back the one you had.",
    old = "The older shared layout \"Pocket Essentials\" is no longer used. More settings has a row that removes it.",
    five = "This character already has five layouts of its own, so the shared layout \"Pocket Essentials\" stays in use.",
    notKept = "The game did not keep this character's own layout, so the shared layout \"Pocket Essentials\" stays in use. "
        .. "Rebuild the layout (Start over) tries again.",
    noName = "This character's name could not be read, so the shared layout \"Pocket Essentials\" stays in use.",
    noType = "This game version has no layouts for one character, so the shared layout \"Pocket Essentials\" stays in use.",
}

-- At login (OnLoad), before anything reads the options: with the row On, the session uses this
-- character's own layout (Plan.own) and mod.opts becomes a table that reads and writes
-- Snap.OWN_KEYS in the character's record and everything else in the account's options. A table
-- of no fields of its own: `pairs` sees nothing in it (the snapshot reads Snap.real).
Snap.OwnStart = function()
    local char = CharDB()
    if not char or type(mod.opts) ~= "table" then return end
    if type(char.ctrlOwn) ~= "table" then char.ctrlOwn = { arrangeBase = Plan.ARRANGEMENT } end
    local rec = char.ctrlOwn
    if rec.notKept ~= nil then
        Snap.ownNote = Snap.OWN_TEXT.notKept
        if PE.debugOn then
            PE:Debug("ctrlLayout", "layout: \"" .. tostring(rec.notKept) .. "\" was not kept by the game, the shared layout stays")
        end
        return
    end
    local real = mod.opts
    Snap.real = real
    -- The name the record keeps (once the layout was made) is known from the start, so the first
    -- look at the active layout in this login (SyncBars from OnEnable, before Settle) already finds
    -- ours: without it ours read as not active there, the screen was put back and placed again at
    -- every login, and Migrate dropped a 0.11.0 entry. A name still to be read waits for Settle
    -- (Snap.OwnResolve): early in a login the game may answer "Unknown".
    local known = type(rec.name) == "string" and rec.name ~= "" and rec.name or nil
    Plan.own = { rec = rec, name = known }
    mod.opts = setmetatable({}, {
        __index = function(_, k) if Snap.OWN_KEYS[k] then return rec[k] end return real[k] end,
        __newindex = function(_, k, v) if Snap.OWN_KEYS[k] then rec[k] = v else real[k] = v end end,
    })
end

-- The session goes back to the shared layout, exactly as with the row Off: mod.opts is the
-- account's options again (their saved data carried over as at a login, Snap.Carry), and the
-- Arrange window's offsets are the account's. line: the debug line; text: the tab's line.
Snap.Fallback = function(line, text)
    if PE.debugOn then PE:Debug("ctrlLayout", line) end
    Snap.ownNote = text
    Plan.own = nil
    local real = Snap.real
    if not real then return end
    Snap.real = nil
    mod.opts = real
    Snap.Carry()
    local view = Snap.view
    if type(view) == "table" and view.arrange == 1 then
        if type(real.offsets) ~= "table" then real.offsets = {} end
        view.offsets = real.offsets
    end
end

-- The character's first name and surname as the slim bars read them, or nil when the name does
-- not read. UnitName (Blizzard_APIDocumentationGenerated/UnitDocumentation.lua:2489-2503),
-- UNKNOWNOBJECT ("Unknown", compared the same way in Blizzard_RaidUI/Mainline/Blizzard_RaidUI.lua:706).
Snap.ReadName = function()
    local slim = PE.SlimBars
    if type(UnitName) ~= "function" or type(slim) ~= "table" or type(slim.NameParts) ~= "function" then return nil end
    local ok, name, second = pcall(UnitName, "player")
    if not ok then return nil end
    local first, last = slim.NameParts(name, second)
    if first == UNKNOWNOBJECT then return nil end
    return first, last
end

-- Once Edit Mode's layouts are known (Settle): the own layout's name, the one saved in the
-- record, else the one read now; or the shared layout for the session.
Snap.OwnResolve = function()
    local own = Plan.own
    if not own or own.resolved then return end
    local e = Enums()
    if not (e and e.layoutType.Character) then
        Snap.Fallback("layout: this game version has no character layouts, the shared layout stays", Snap.OWN_TEXT.noType)
        return
    end
    own.resolved = true
    if own.name then return end -- the record's name, known since OwnStart
    local name = own.rec.name
    if type(name) ~= "string" or name == "" then name = Plan.LayoutName(Snap.ReadName()) end
    if not name then
        Snap.Fallback("layout: the character's name does not read, the shared layout stays", Snap.OWN_TEXT.noName)
        return
    end
    own.name = name
end

-- The index of this character's own layout (this session's, else the one its record names), or nil.
Snap.OwnIndex = function(state)
    local e = Enums()
    local char = CharDB()
    local rec = char and char.ctrlOwn
    local name = Plan.own and Plan.own.name or (type(rec) == "table" and rec.name or nil)
    if type(name) ~= "string" or not state or not e or not e.layoutType.Character then return nil end
    return (FindSaved(state, name, e.layoutType.Character))
end

-- The active layout is ours but not the one this session uses: the shared one in a session with
-- the character's own, the character's own in a session with the shared one. Reads only.
Snap.OtherOursActive = function(state)
    if not state then return false end
    if Plan.own then
        local e = Enums()
        local shared = e and FindSaved(state, Plan.NAME, e.layoutType.Account)
        return shared ~= nil and state.active == shared
    end
    local index = Snap.OwnIndex(state)
    return index ~= nil and state.active == index
end

-- At a login whose character has its layout to go back to (Settle): true when the layout of this
-- session is to be made or made active, the other one of ours being active. No game call for a
-- character that never had the row On and whose mark (below) is not set.
--
-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, B1): also true when ours was the active layout when
-- last looked at (Snap.seenLogin, the character's mark PE.charDB.ctrlSeenOurs as OnLoad read it),
-- a layout of ours is saved, and another layout is active now: the game changed it between the sessions, not
-- the player (a pick in Edit Mode during a session turns the mark false, Snap.Seen). Snap.backFrom
-- then names the layout active now, and Settle switches back (Snap.Back). While that switch waits
-- for Edit Mode to close (Snap.backWait), a layout picked there in the meantime is the player's
-- choice: nothing is switched.
--
-- Two limits on that switch back (review of 0.26.0). It does not run while the game's Gamepad UI
-- is off: a player on mouse and keyboard keeps the layout the game came up with, and the mark
-- stays, so a later login with the Gamepad UI on switches back. And it runs at two logins in a
-- row at most (PE.charDB.ctrlBackRuns, raised by Snap.Back at a login, cleared here when a login
-- finds ours active, and by a tap on Use the Pocket layout or Start over): a game that comes up on
-- another layout a third time is left on it, the debug log says so, and the Use the Pocket layout row
-- puts ours back.
Snap.NeedsSwitch = function()
    Snap.backFrom = nil
    local char = CharDB()
    local rec = char and char.ctrlOwn
    local hasOwn = Plan.own ~= nil or (type(rec) == "table" and rec.name ~= nil)
    if not hasOwn and not Snap.seenLogin then return false end
    local state = ReadState()
    if not state then return false end
    local ours = OursIndex(state)
    if ours and state.active == ours then
        if char then char.ctrlBackRuns = nil end -- a login that did not have to switch
        return false
    end
    if hasOwn and Snap.OtherOursActive(state) then return true end
    -- "Ours is saved": this session's layout, or, in a session with the character's own layout
    -- that is not made yet, the shared one the character used until now (SwitchOn then makes
    -- its own, as it does when the shared one is found active).
    local e = Enums()
    ours = ours or (Plan.own ~= nil and e ~= nil and (FindSaved(state, Plan.NAME, e.layoutType.Account)) or nil)
    if not (Snap.seenLogin and ours) then
        if PE.debugOn and Snap.seenLogin == false and ours then
            PE:Debug("ctrlLayout", "layout: another layout was picked in an earlier session; it is left alone")
        end
        return false
    end
    local name = state.current and state.current.name or "another layout"
    if not PE:GamepadUI() then
        if PE.debugOn and Snap.backLeft ~= "ui" then
            PE:Debug("ctrlLayout", "layout: ours was active when last seen, \"" .. tostring(name)
                .. "\" is active now, and the Gamepad UI is off: left alone")
        end
        Snap.backLeft = "ui"
        return false
    end
    if char and type(char.ctrlBackRuns) == "number" and char.ctrlBackRuns >= 2 then
        if PE.debugOn and Snap.backLeft ~= "limit" then
            PE:Debug("ctrlLayout", "layout: switched back at the last two logins and \"" .. tostring(name)
                .. "\" is active again: left alone, Use the Pocket layout puts ours back")
        end
        Snap.backLeft = "limit"
        return false
    end
    if Snap.backWait ~= nil and Snap.backWait ~= name then
        Snap.backWait = nil
        if PE.debugOn then
            PE:Debug("ctrlLayout", "layout: \"" .. tostring(name) .. "\" was picked while Edit Mode was open; it is left alone")
        end
        return false
    end
    Snap.backFrom = name
    return true
end

-- 0.26.0 (B1): the character's mark, PE.charDB.ctrlSeenOurs: true while ours was the active
-- layout when last looked at. Read once at login (OnLoad), before anything can write it. A save
-- from before 0.26.0 has none: it then counts as true when the character has a layout record (its
-- own layout's name, or a layout to go back to), so such a character recovers at its first login.
Snap.SeenStart = function()
    local char = CharDB()
    if not char then return end
    local seen = char.ctrlSeenOurs
    if seen == nil then
        local rec = char.ctrlOwn
        seen = (type(rec) == "table" and type(rec.name) == "string") or type(char.ctrlLayoutPrev) == "table"
    end
    Snap.seenLogin = seen == true
end

-- Written by SyncBars (ours: our layout reads as the active one), with the feature on, once the
-- login check has settled (Snap.settled) and nothing waits (pending). A layout picked in Edit
-- Mode during the session turns the mark false and the next login leaves that layout alone: the
-- pick is the player's when Edit Mode is open at the look that finds it (the game's own pick,
-- EditModeManagerFrameMixin:SelectLayout, runs with Edit Mode open, and the event and the bars'
-- refresh that follow it come while it is still open), or when a switch back waited for Edit
-- Mode to close (Snap.editSeen, set by Snap.Back). Another layout found active with Edit Mode
-- closed is the game's doing (review of 0.26.0): the mark stays, said once a session, and the
-- next login switches back. Edit Mode's window is read only at a look that finds another layout
-- active, so a login on ours reads nothing of it. Another layout found with Edit Mode closed does
-- not turn it false either while Snap.keepSeen is set: after a switch to ours that the game may
-- report only after the reload (SwitchOn), and after a switch back that did not finish
-- (Snap.Back), so the next login tries again. A pick in Edit Mode turns it false all the same
-- (second review of 0.26.0: the switch waiting for its reload is then the player's to drop; a
-- switch-on and Start over refuse with Edit Mode open, so none of ours runs at that moment), and
-- the Use the Pocket layout row shows again.
Snap.Seen = function(ours)
    local char = CharDB()
    if not wanted or pending or not Snap.settled or not char or not ThisPrev() or not EditModeReady() then return end
    if ours then
        Snap.keepSeen = nil
        Snap.gameSaid = nil
        Snap.mineAsked = nil
        Snap.editSeen = nil
        if char.ctrlSeenOurs ~= true then
            char.ctrlSeenOurs = true
            if PE.debugOn then PE:Debug("ctrlLayout", "layout: ours is the active layout") end
        end
    elseif char.ctrlSeenOurs ~= false and ReadState() ~= nil then
        if Snap.editSeen or EditModeOpen() then
            Snap.editSeen = nil
            Snap.keepSeen = nil
            char.ctrlSeenOurs = false
            Snap.mineAsked = nil
            if PE.debugOn then
                PE:Debug("ctrlLayout", "layout: another layout was picked in Edit Mode; it is left alone at the next login")
            end
        elseif not Snap.keepSeen and not Snap.gameSaid then
            Snap.gameSaid = true
            if PE.debugOn then
                -- What the next login does (Snap.NeedsSwitch's two limits).
                local left = Snap.BackLeft()
                PE:Debug("ctrlLayout", "layout: another layout is active now and Edit Mode was not open: "
                    .. (left == "ui" and "the next login leaves it while the Gamepad UI is off; tap Use the Pocket layout"
                        or left == "limit" and "the next login leaves it (switched back at the last two logins); tap Use the Pocket layout"
                        or "the next login switches back, or tap Use the Pocket layout"))
            end
        end
    end
end

-- Second review of 0.26.0: why a login would leave another layout active although ours was active
-- when last seen (Snap.NeedsSwitch's two limits), for the debug line above and the self-checks
-- (Snap.CheckState): "ui" (the Gamepad UI is off), "limit" (switched back at the last two logins),
-- or nil. Reads only.
Snap.BackLeft = function()
    if not PE:GamepadUI() then return "ui" end
    local char = CharDB()
    if char and type(char.ctrlBackRuns) == "number" and char.ctrlBackRuns >= 2 then return "limit" end
    return nil
end

-- The debug line naming the layout that is active at login, once a session, as soon as Edit
-- Mode's layouts are known (with the Debug log on only).
Snap.LogActive = function()
    if not PE.debugOn or Snap.activeLogged or not Snap.loginRead or not EditModeReady() then return end
    Snap.activeLogged = true
    local state = ReadState()
    local cur = state and state.current
    if not cur then
        PE:Debug("ctrlLayout", "layout: active at login not readable")
        return
    end
    local e = Enums()
    local kind = (cur.isPreset and "preset") or (e and cur.layoutType == e.layoutType.Account and "account")
        or (e and e.layoutType.Character and cur.layoutType == e.layoutType.Character and "character") or "other"
    PE:Debug("ctrlLayout", "layout: active at login \"" .. tostring(cur.name) .. "\" (" .. kind .. ")")
end

-- The tab's lines while the feature is on: s (the status as it was) and the note.
Snap.OwnLines = function(s)
    if not mod:IsEnabled() then return s end
    local add = {}
    if Snap.ownNote then
        add[1] = Snap.ownNote
    elseif Plan.own then
        add[1] = Snap.OWN_TEXT.note
        local state, e = ReadState(), Enums()
        if state and e and FindSaved(state, Plan.NAME, e.layoutType.Account) then add[2] = Snap.OWN_TEXT.old end
    end
    if #add == 0 then return s end
    local lines = {}
    if type(s) == "table" then
        for _, l in ipairs(s) do lines[#lines + 1] = l end
    elseif s ~= nil then
        lines[1] = s
    end
    for _, l in ipairs(add) do lines[#lines + 1] = l end
    return lines
end

-- The base of a new layout: a copy of the active layout if it is a Gamepad
-- layout, else of the Gamepad preset. A copy, so it may be changed.
local function TemplateBase(state, e)
    local presetsCopy = CopyOfPresets()
    if not presetsCopy then return nil end
    local base
    local current = state.current
    if current and current.style == e.style.Gamepad then
        if current.isPreset then
            base = presetsCopy[state.active]
        else
            base = DeepCopy(state.saved[state.active - state.numPresets])
        end
    end
    if type(base) ~= "table" then
        base = presetsCopy[e.preset.Gamepad + 1]
        if type(base) ~= "table" or base.layoutIndex ~= e.preset.Gamepad then return nil end
    end
    base.layoutIndex = nil -- a preset's own field; a saved layout has none
    return base
end

-- Saves the whole list the way Blizzard does (MakeNewLayout,
-- EditModeManager.lua:1567-1589): a fresh copy of the presets first, then the
-- saved layouts in order; activeLayout is left as the game gave it. Every
-- save goes through here. Returns true, or false and the reason. state.info
-- is changed (its list replaced), so read the layouts again after a save.
local function SaveAll(state, savedLayouts)
    local all = CopyOfPresets()
    if not all or #all ~= state.numPresets then return false, "The game's preset layouts could not be copied" end
    for i, layout in ipairs(savedLayouts) do all[state.numPresets + i] = layout end
    local info = state.info -- the game's answer is a copy, so it may be changed
    info.layouts = all
    local ok, err = pcall(state.api.SaveLayouts, info)
    if not ok then return false, "C_EditMode.SaveLayouts failed: " .. tostring(err) end
    return true
end

-- Saves a new "Pocket Essentials" layout after the last account-wide one and
-- makes it active. Returns ok, wrote: ok is true if the game took it; wrote is
-- true once something was written (even if a later call failed). On failure it
-- says why or logs it, and switches the feature back off.
--
-- 0.22.0 (a layout for each character): in a session with the character's own layout (Plan.own), that one,
-- of type Character, after the last character layout (else after the last account one), built
-- from the Gamepad preset. Where the game takes none (see the notes above Snap.OWN_KEYS) nothing
-- is said or switched off here: a third answer, "five" or "notKept", tells SwitchOn to go on with
-- the shared layout.
local function AddOurs(state, e)
    local own = Plan.own and Plan.own.name
    local kind = own and e.layoutType.Character or e.layoutType.Account
    local count, lastAccount, lastKind = 0, nil, nil
    for i, layout in ipairs(state.saved) do
        if type(layout) ~= "table" then
            Fail("C_EditMode.GetLayouts gave a layout that is not a table")
            return false, false
        end
        if layout.layoutType == e.layoutType.Account then lastAccount = state.numPresets + i end
        if layout.layoutType == kind then
            count = count + 1
            lastKind = state.numPresets + i
        end
    end
    if count >= MAX_LAYOUTS then
        if own then return false, false, "five" end
        Refuse("You already have " .. MAX_LAYOUTS .. " account-wide layouts. Delete one in Edit Mode, then switch this on again.")
        return false, false
    end
    if type(state.api.IsValidLayoutName) == "function" then
        local ok, valid = pcall(state.api.IsValidLayoutName, own or Plan.NAME)
        if ok and not valid then
            if own then return false, false, "notKept" end
            Refuse(TEXT_NAME_REFUSED)
            return false, false
        end
    end
    local base
    if own then
        -- Fresh from the default setup: the Gamepad preset, never the active layout.
        local presets = CopyOfPresets()
        base = presets and presets[e.preset.Gamepad + 1]
        if type(base) == "table" and base.layoutIndex == e.preset.Gamepad then base.layoutIndex = nil else base = nil end
    else
        base = TemplateBase(state, e)
    end
    if not base then
        Fail("The game's preset layouts could not be copied")
        return false, false
    end
    local kept = Plan.TimersActive(mod.opts) and Snap.TimersKept(base, e) or nil -- 0.22.0, before the build
    mod.opts.b22MoreAlone = nil -- 0.22.0: a new layout holds the preset's spots, so nothing is left alone
    local moreKept = Snap.MoreKept(base, e)
    local partyKept = Plan.PartyActive(mod.opts) and Snap.PartyKept(base, e) or nil -- 0.25.0, before the build
    local raidKept = Snap.RaidKept(base, e) -- 0.25.0
    local stunKept = Plan.StunOn() and Snap.StunKept(base, e) or nil -- 0.28.0 (smallStun)
    local layout = Plan.Build(base, mod.opts, e, own or nil)
    local newIndex = (lastKind or lastAccount or state.numPresets) + 1
    local list = {}
    for i, l in ipairs(state.saved) do list[i] = l end
    table.insert(list, newIndex - state.numPresets, layout) -- no local for it: the file is at Lua's 200 locals
    local ok, err = SaveAll(state, list)
    if not ok then
        if own then
            PE:LogError("ctrlLayout", err)
            return false, false, "notKept"
        end
        Fail(err)
        return false, false
    end
    -- 0.22.0: the character's own layout is read back before it is made active: one the game did
    -- not keep is not ours, and its index would hold nothing (or another layout).
    if own then
        local again = ReadState()
        if not (again and FindSaved(again, own, e.layoutType.Character)) then return false, true, "notKept" end
    end
    -- (index, activate it, imported): as Blizzard's MakeNewLayout.
    ok, err = pcall(state.api.OnLayoutAdded, newIndex, true, false)
    if not ok then
        -- 0.22.0: for the character's own layout, the shared one instead (SwitchOn), as for a save
        -- that raises; the switch is not turned off.
        if own then
            PE:LogError("ctrlLayout", "C_EditMode.OnLayoutAdded failed: " .. tostring(err))
            return false, true, "notKept"
        end
        Fail("C_EditMode.OnLayoutAdded failed: " .. tostring(err))
        return false, true
    end
    mod.opts.template = Plan.TEMPLATE
    Plan.MarkWritten(mod.opts, Plan.Pieces(mod.opts)) -- 0.18.0: the offsets it was built with
    mod.opts.b22TimersBefore = kept -- 0.22.0: what the new layout held for the game's timers
    mod.opts.b22MoreBefore = moreKept -- 0.22.0: and for the cast bar and the focus frame
    mod.opts.b25PartyBefore = partyKept -- 0.25.0: and for the game's party frames
    mod.opts.b25RaidBefore = raidKept -- 0.25.0: and for the game's raid frames
    mod.opts.locBefore, mod.opts.locWrote = stunKept, Plan.StunOn() and 1 or nil -- 0.28.0: and the stun alert
    Snap.WroteWhole() -- built whole (Plan.Build): every part of the record is as the settings are now
    if PE.debugOn then PE:Debug("ctrlLayout", "saved the Pocket Essentials layout at index " .. newIndex) end
    if own then
        local rec = Plan.own.rec
        rec.name = own
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: made \"" .. own .. "\" for this character from the default setup") end
        if rec.told ~= 1 then
            rec.told = 1
            PE:Print(Snap.OWN_TEXT.note)
        end
    end
    if kept then Snap.TimersLog(layout, e) end
    return true, true
end

-- Our layout from a fresh read: state, its position in state.saved, and enums;
-- or nil (logged when the read itself failed).
local function ReadOurs()
    local e = Enums()
    local state, why = ReadState()
    if not e or not state then
        PE:LogError("ctrlLayout", "The layout list could not be read: " .. tostring(why or "the game's enums are missing"))
        return nil
    end
    local index = OursIndex(state)
    if not index then
        -- Deleted or never saved: nothing to rewrite; the status line says another layout is active.
        if PE.debugOn then PE:Debug("ctrlLayout", "the Pocket Essentials layout is not saved; nothing rewritten") end
        mod:RefreshPanel()
        return nil
    end
    return state, index - state.numPresets, e
end

-- Rebuilds our layout from the template, in place (only ours: every other layout
-- is saved back as it was read). True if the game took it; a failure is logged.
local function Rebuild()
    local state, pos, e = ReadOurs()
    if not state then return false end
    local presets = CopyOfPresets()
    local base = presets and presets[e.preset.Gamepad + 1]
    if type(base) ~= "table" or base.layoutIndex ~= e.preset.Gamepad then
        PE:LogError("ctrlLayout", "The game's Gamepad preset could not be copied")
        return false
    end
    base.layoutIndex = nil
    -- 0.26.0: a layout written with the old focus spot keeps an Arrange move of the frame in place.
    Snap.MoreCarry(mod.opts, type(mod.opts.b22Wrote) == "table" and mod.opts.b22Wrote.more or nil)
    local kept = Plan.TimersActive(mod.opts) and Snap.TimersKept(base, e) or nil -- 0.22.0, before the build
    mod.opts.b22MoreAlone = nil -- 0.22.0: the layout is the preset's again, so nothing is left alone
    local moreKept = Snap.MoreKept(base, e)
    local partyKept = Plan.PartyActive(mod.opts) and Snap.PartyKept(base, e) or nil -- 0.25.0
    local raidKept = Snap.RaidKept(base, e) -- 0.25.0
    local stunKept = Plan.StunOn() and Snap.StunKept(base, e) or nil -- 0.28.0 (smallStun)
    state.saved[pos] = Plan.Build(base, mod.opts, e, Plan.own and Plan.own.name or nil) -- 0.22.0: the character's own, by its name
    local ok, err = SaveAll(state, state.saved)
    if not ok then
        PE:LogError("ctrlLayout", err)
        return false
    end
    mod.opts.template = Plan.TEMPLATE
    Plan.MarkWritten(mod.opts, Plan.Pieces(mod.opts)) -- 0.18.0
    -- 0.22.0: the layout is the preset's again, so what was kept for the game's timers is its.
    mod.opts.b22TimersBefore = kept
    mod.opts.b22MoreBefore = moreKept
    mod.opts.b25PartyBefore = partyKept -- 0.25.0
    mod.opts.b25RaidBefore = raidKept -- 0.25.0
    mod.opts.locBefore, mod.opts.locWrote = stunKept, Plan.StunOn() and 1 or nil -- 0.28.0 (smallStun)
    Snap.WroteWhole() -- built whole (Plan.Build): every part of the record is as the settings are now
    if kept then Snap.TimersLog(state.saved[pos], e) end
    if PE.debugOn then PE:Debug("ctrlLayout", "the Pocket Essentials layout was rebuilt from the template") end
    return true
end

-- The saved template version (none saved: 0.11.x, version 1).
local function SavedTemplate()
    local v = mod.opts.template
    return type(v) == "number" and v or 1
end

-- given (0.22.0): the layout to go back to, when a switch-on to the character's own layout fell
-- back to the shared one (AddOurs' third answer), so the second try remembers what the first read.
-- 0.24.0: true when ours is (or is made) the active one; nil after a refusal or a failure.
-- While Snap.asideForce is set (the way back after a step aside, Snap.AsideBack), ours reading
-- as active already is not trusted: the game may report the step aside's layout change only
-- after a reload, so SetActiveLayout is called for ours all the same.
local function SwitchOn(given)
    if not wanted then return end -- switched off again before this ran
    if EditModeOpen() then
        Refuse(TEXT_EDIT_MODE)
        return
    end
    if not CharDB() then
        Fail("This character's saved settings are not loaded")
        return
    end
    local e = Enums()
    local state, why = ReadState()
    if not e or not state then
        Fail("The layout list could not be read: " .. tostring(why or "the game's enums are missing"))
        return
    end
    local oursIndex = OursIndex(state)
    if oursIndex and state.active == oursIndex and not Snap.asideForce then
        -- Already in use (picked in Edit Mode, or switched on for this character
        -- elsewhere): nothing to change. Off goes back to the Gamepad preset.
        if not ThisPrev() then SetThisPrev({ preset = e.preset.Gamepad }) end
        if Plan.own and Plan.own.name then Plan.own.rec.name = Plan.own.name end -- 0.22.0: recorded as ours
        SyncBars()
        mod:RefreshPanel()
        return true
    end
    local current = state.current
    local prev = current and { name = current.name, layoutType = current.layoutType, preset = current.preset }
        or { preset = e.preset.Gamepad }
    -- 0.22.0 (a layout for each character): the other one of ours is active (the shared one, or the
    -- character's own while the row is Off): the layout to go back to stays the one remembered
    -- before (the Gamepad preset when there is none), and a failure keeps it. Otherwise `keep`
    -- is nil and every step is as before.
    local keep = Snap.OtherOursActive(state) and (ThisPrev() or { preset = e.preset.Gamepad }) or nil
    if keep then prev = keep end
    if type(given) == "table" then prev = given end
    if oursIndex then
        SetThisPrev(prev)
        -- Built from an older template: rebuilt first, so this one reload brings the new
        -- arrangement (the next login would otherwise rebuild it and ask for a second
        -- reload). A failure is logged; the next login tries again.
        if SavedTemplate() < Plan.TEMPLATE then Rebuild() end
        local ok, err = pcall(state.api.SetActiveLayout, oursIndex)
        if not ok then
            SetThisPrev(keep)
            Fail("C_EditMode.SetActiveLayout failed: " .. tostring(err))
            return
        end
        -- 0.22.0: a character's own layout found saved under its name (made at a login whose
        -- OnLayoutAdded failed, or before its saved data was lost) is recorded as ours, so a
        -- login with the row Off knows it (Snap.NeedsSwitch).
        if Plan.own and Plan.own.name then Plan.own.rec.name = Plan.own.name end
    else
        SetThisPrev(prev) -- before the write: switching off must undo even a half-done change
        local called, ok, wrote, refused = pcall(AddOurs, state, e)
        if not called then
            -- Every game call in AddOurs is protected, so an error here came
            -- before anything was written.
            SetThisPrev(keep)
            Fail("Building the layout failed: " .. tostring(ok))
            return
        end
        if refused then
            -- 0.22.0: the game took no layout of this character's own: the shared one, as with
            -- the row Off, once (Plan.own is gone, so this runs no further).
            SetThisPrev(keep)
            local name = Plan.own and Plan.own.name
            if refused == "five" then
                Snap.Fallback("layout: five layouts already, nothing made", Snap.OWN_TEXT.five)
            else
                if Plan.own then Plan.own.rec.notKept = name end
                Snap.Fallback("layout: \"" .. tostring(name) .. "\" was not kept by the game, the shared layout stays",
                    Snap.OWN_TEXT.notKept)
            end
            return SwitchOn(prev)
        end
        if not ok then
            -- After a tap the switch-off that follows the refusal undoes a half-done
            -- change. From a login check the switch stays on: no entry, so the next
            -- login tries again.
            if not wrote or autoSwitch then SetThisPrev(keep) end
            return
        end
    end
    -- 0.26.0 (B1): ours was asked for, so the character's mark says so, also while the game does
    -- not report it yet (Snap.Seen).
    CharDB().ctrlSeenOurs, Snap.keepSeen = true, true
    Snap.mineAsked = true -- the Use the Pocket layout row does not offer it again while this waits for its reload
    mod:RequestReload(RELOAD_REASON)
    if autoSwitch and not Snap.tapBack then PE:Print(CHAT_SWITCHED_ON) end
    -- The game may report the change only after the reload, so a re-read that
    -- does not show ours as active yet is not a refusal: the feature stays on.
    if PE.debugOn and not IsOursActive() then
        PE:Debug("ctrlLayout", "the Pocket Essentials layout does not read as active yet; the reload finishes it")
    end
    SyncBars() -- best effort: placed only once ours reads as active
    mod:RefreshPanel()
    return true
end

-- 0.24.0 (row b24StepAside): the layout a step aside makes active, as an index counting the
-- presets: the remembered one (prev), unless it is a gamepad one (the Gamepad preset, a preset of
-- Gamepad style, or a saved layout whose interfaceStyle is Enum.InputDeviceInterfaceType.Gamepad,
-- EditModeManagerDocumentation.lua:178, InputConstantsDocumentation.lua:27-28) or is not found;
-- then the Modern preset (the keyboard-and-mouse one). nil when neither is found. Reads only.
Snap.AsideTarget = function(state, prev)
    local e = Enums()
    if not e or not state or type(prev) ~= "table" then return nil end
    local index, gamepad
    if prev.preset ~= nil then
        local preset
        index, preset = FindPreset(state, prev.preset)
        gamepad = prev.preset == e.preset.Gamepad or (preset ~= nil and preset.style == e.style.Gamepad)
    else
        local layout
        index, layout = FindSaved(state, prev.name, prev.layoutType)
        gamepad = layout ~= nil and layout.interfaceStyle == e.style.Gamepad
    end
    if index and not gamepad then return index end
    return e.preset.Modern ~= nil and (FindPreset(state, e.preset.Modern)) or nil
end

-- 0.26.0 (H2, spec 2026-12-15-0.26.0-hardening.md): a job that changes the active Edit Mode layout
-- or saves the layout list checks Edit Mode when it comes to run, not only when it was tapped (a
-- job held for after a fight may come to run while Edit Mode is open). Snap.EditWait(key, fn):
-- with Edit Mode closed it returns false and the job goes on as before; with Edit Mode open it
-- keeps fn under key (a later wish of the same key replaces it), writes one debug line, and
-- returns true. The jobs run once Edit Mode is closed: when the game says it closed (its
-- EventRegistry event "EditMode.Exit", Blizzard_EditMode/Shared/EditModeManager.lua:124, sent by
-- ExitEditMode), and as fallbacks at the next PLAYER_ENTERING_WORLD or EDIT_MODE_LAYOUTS_UPDATED
-- (the events the login check already waits on) or when the settings window opens; each runs
-- through PE:RunOutOfCombat under its own key. Nothing listens while no job waits. No chat line.
Snap.editJobs, Snap.editOrder = {}, {}
Snap.EDIT_KEY = "ctrlLayout:editWait"

Snap.EditWait = function(key, fn)
    if not EditModeOpen() then return false end
    if Snap.editJobs[key] == nil then
        Snap.editOrder[#Snap.editOrder + 1] = key
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: " .. key .. " waits for Edit Mode to close") end
    end
    Snap.editJobs[key] = fn
    if not Snap.editListening then
        Snap.editListening = true
        Snap.onEditEvent = Snap.onEditEvent or PE:Wrap("ctrlLayout", function() Snap.EditClosed() end)
        for _, event in ipairs(WAIT_EVENTS) do PE:RegisterCoreEvent(event, Snap.EDIT_KEY, Snap.onEditEvent) end
        -- Registered under the Snap table: the game does not take a number as the key to register under.
        if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
            -- The jobs run on the next frame, after the game's own exit steps have finished.
            Snap.onEditExit = Snap.onEditExit or PE:Wrap("ctrlLayout", function()
                if C_Timer and C_Timer.After then C_Timer.After(0, Snap.onEditEvent) else Snap.EditClosed() end
            end)
            Snap.exitHeard = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", Snap.onEditExit, Snap)
        end
    end
    return true
end

-- Runs the jobs that waited, once Edit Mode reads as closed. Does nothing while none waits.
Snap.EditClosed = function()
    if #Snap.editOrder == 0 or EditModeOpen() then return end
    Snap.editListening = nil
    for _, event in ipairs(WAIT_EVENTS) do PE:UnregisterCoreEvent(event, Snap.EDIT_KEY) end
    if Snap.exitHeard and type(EventRegistry) == "table" and type(EventRegistry.UnregisterCallback) == "function" then
        pcall(EventRegistry.UnregisterCallback, EventRegistry, "EditMode.Exit", Snap)
    end
    Snap.exitHeard = nil
    local order, jobs = Snap.editOrder, Snap.editJobs
    Snap.editOrder, Snap.editJobs = {}, {}
    if PE.debugOn then PE:Debug("ctrlLayout", "layout: Edit Mode is closed: running what waited (" .. table.concat(order, ", ") .. ")") end
    for _, key in ipairs(order) do PE:RunOutOfCombat(key, jobs[key]) end
end

-- Puts back this character's own layout, if ours is the active one, and forgets
-- the entry. atLogin: Settle's check with the feature off, which asks for the
-- reload only when it changed the layout (a tap on the switch always asks).
-- 0.24.0 (row b24StepAside): while stepped aside (PE:SteppedAside(), Core.lua) this is the aside
-- mode: the entry is kept (the layout comes back with the Gamepad UI), the layout set is
-- Snap.AsideTarget's, PE.charDB.ctrlAside marks that it was changed, the reload is asked only
-- when it was, and nothing is said in chat (Core says the one line). Only SetActiveLayout is
-- called: no layout is written. Edit Mode's layouts are waited for first (Settle runs this again).
local function SwitchOff(atLogin)
    if wanted then return end -- switched on again before this ran
    Migrate()
    local prev = ThisPrev()
    if not prev then return end
    -- 0.26.0 (H2): with Edit Mode open it waits, and runs again once Edit Mode is closed.
    if Snap.EditWait("ctrlLayout:off", function() SwitchOff(atLogin) end) then return end
    local aside = PE.SteppedAside ~= nil and PE:SteppedAside()
    if aside and not EditModeReady() then
        if PE.debugOn then PE:Debug("ctrlLayout", "step aside: waiting for Edit Mode's layouts") end
        Begin(false)
        return
    end
    local state, why = ReadState()
    if not state then
        -- Kept: the next switch-off tries again.
        PE:LogError("ctrlLayout", "The layout list could not be read: " .. tostring(why))
        return
    end
    local oursIndex = OursIndex(state)
    local changed = false
    -- 0.22.0 (a layout for each character): either of ours active (Snap.OtherOursActive: no game call for a
    -- character that never had the row On).
    local target, fellBack
    local oursActive = (oursIndex and state.active == oursIndex) or Snap.OtherOursActive(state)
    if oursActive then
        if aside then
            target = Snap.AsideTarget(state, prev)
        else
            if prev.preset ~= nil then
                target = FindPreset(state, prev.preset)
            else
                target = FindSaved(state, prev.name, prev.layoutType)
            end
            fellBack = target == nil
            target = target or GamepadPresetIndex(state)
        end
        if target then
            local ok, err = pcall(state.api.SetActiveLayout, target)
            if not ok then
                PE:LogError("ctrlLayout", "C_EditMode.SetActiveLayout failed: " .. tostring(err))
                return -- kept: the next switch-off tries again
            end
            changed = true
        end
    end
    if PE.debugOn and not aside then
        -- 0.24.0: what was remembered and what was set (read only; a nil field reads none).
        local setName
        if target then
            local l = target <= state.numPresets and state.presets[target] or state.saved[target - state.numPresets]
            setName = type(l) == "table" and (l.name or l.layoutName) or nil
        end
        PE:Debug("ctrlLayout", "layout off: remembered \"" .. tostring(prev.name or "none") .. "\" (type "
            .. tostring(prev.layoutType or "none") .. ", preset " .. tostring(prev.preset or "none") .. "), "
            .. (not oursActive and "ours was not active, nothing set"
                or fellBack and not target and "none found, no Gamepad preset, nothing set"
                or fellBack and "none found, Gamepad preset"
                or ("set \"" .. tostring(setName or "none") .. "\"")))
    end
    if aside then
        local char = CharDB()
        if changed and char then char.ctrlAside = true end
        if PE.debugOn then
            PE:Debug("ctrlLayout", "step aside: " .. (changed and ("layout " .. tostring(target) .. " made active, ours kept to come back")
                or "ours was not active, nothing changed"))
        end
        if changed then mod:RequestReload(RELOAD_REASON) end
        return
    end
    SetThisPrev(nil)
    local char = CharDB()
    if char then char.ctrlAside, char.ctrlSeenOurs, char.ctrlBackRuns = nil, nil, nil end -- 0.26.0: the mark goes with the entry
    if PE.debugOn then PE:Debug("ctrlLayout", "switched off for this character" .. (changed and ", its own layout put back" or "")) end
    if changed or not atLogin then mod:RequestReload(RELOAD_REASON) end
    if changed and atLogin then PE:Print(CHAT_SWITCHED_OFF) end
end

-- 0.24.0 (row b24StepAside): the way back after a step aside put our layout away
-- (PE.charDB.ctrlAside). Out of a fight (OnEnable, Settle, Core's first decision). Waits while
-- Core's first decision of the session is still to come (PE:StepAsideWaiting(): the Gamepad UI
-- may still be off, and coming back only to step aside again would ask for a reload after each
-- reload), and for Edit Mode's layouts (Settle calls this again). SwitchOn gets the remembered
-- layout as `given`, so it stays the one remembered; as at a login (autoSwitch), a refusal
-- leaves the switch on. The mark is cleared once SwitchOn has run. Does not depend on the row:
-- a row turned Off at a reload still brings our layout back.
Snap.AsideBack = function()
    local char = CharDB()
    if not (wanted and char and char.ctrlAside and ThisPrev()) then return end
    if PE.StepAsideWaiting ~= nil and PE:StepAsideWaiting() then
        if PE.debugOn then PE:Debug("ctrlLayout", "step aside: the way back waits for the first look at the Gamepad UI") end
        return
    end
    if not EditModeReady() then
        Begin(false)
        return
    end
    if PE.debugOn then PE:Debug("ctrlLayout", "step aside: the Pocket Essentials layout comes back") end
    local remembered = ThisPrev()
    autoSwitch, Snap.asideForce = true, true
    local ok, back = pcall(SwitchOn, remembered)
    autoSwitch, Snap.asideForce = false, nil
    if ok and back == true then
        char.ctrlAside = nil
        return
    end
    -- Refused or failed (Edit Mode open, a list that could not be read, a refused call): the
    -- remembered layout and the mark stay, so the next login (or step back) tries again.
    SetThisPrev(remembered)
    if PE.debugOn then PE:Debug("ctrlLayout", "step aside: the way back did not finish; it tries again at the next login") end
    if not ok then error(back, 0) end
end

---------------------------------------------------------------------------
-- Option rows (spec "Options on the card"). Rows marked (L) there rewrite
-- only their pieces in our layout and ask for a reload; rows marked (B)
-- place the bars again at once. Both run out of combat.
---------------------------------------------------------------------------

local TEXT_START_OVER = "Tap again to put every piece back. Changes you made in Edit Mode are lost."
local START_OVER_SECONDS = 20

local applied = {}         -- the option values last applied: what a refused change is put back to
local pendingRewrites = {} -- { keep = piece filter, key, old = value before } waiting for RunRewrites
                           -- (several changes in one fight add up; kept over off and on until written)
local rowNote              -- an option row's refusal, shown in the status line while on until the next accepted change
local startOverUntil = 0   -- GetTime() until which a second Start over tap confirms

local function Now() return (GetTime and GetTime()) or 0 end

local function RememberApplied(opts)
    local o = Fill(opts)
    for k in pairs(Plan.DEFAULTS) do applied[k] = o[k] end
    applied.panelSize = Plan.PanelSize(opts)
    applied.mapSize = type(opts) == "table" and opts.mapSize or nil -- 0.25.0
    -- 0.22.0: the timers row, which rewrites pieces too (put back on a refusal).
    if type(opts) == "table" then applied.b22Timers = opts.b22Timers end
    -- 0.25.0: and the teammate boxes row, which rewrites pieces with its own key (Snap.TimersRow,
    -- Snap.PartyRow), so a put-back in Edit Mode gives it its own value, never nil; the listener
    -- keeps it in step when a change writes nothing (Snap.AppliedRow).
    if type(opts) == "table" then applied.b25Party = opts.b25Party end
end

-- Which pieces of Plan.Pieces each row rewrites: its own swing timer only (one
-- setup since 0.12.0: the stack's spots no longer depend on what is shown); the Spell
-- panel size the three unit frames, and since 0.16.0 the chat and the tooltip, which
-- rise with them.
local function Timer(index) return function(p) return p.system == "SwingTimer" and p.index == index end end
local REWRITES = {
    ranged = Timer("Ranged"),
    mainHand = Timer("MainHand"),
    offHand = Timer("OffHand"),
    -- The Spell panel size: the player, pet and target frames (they rise at 110% and 120%),
    -- the chat over them and the tooltip over the target of target. The pictures and the
    -- real bars take the new size after the reload asked for.
    -- 0.22.0: and the game's timers, whose large icons end short of the larger spell panels and
    -- whose bars stand on the slim bars (only in the list while they are placed).
    panelSize = function(p) return p.system == "UnitFrame" or p.system == "ChatFrame" or p.system == "HudTooltip"
        or p.system == "CooldownViewer" end,
    -- 0.17.0, Slim bars: the tooltip's spot (the corner while they are on). 0.22.0: with the row
    -- b22Timers On also the game's timers, which need the slim bars, and the chat over them.
    -- 0.22.0: and the target frame, which is lifted only while they are on.
    -- 0.25.0 (row b25Party): and the game's party frames, which our layout holds only with them on
    -- (Plan.PartyActive). (The raid frames do not need them.)
    slim = function(p) return p.system == "HudTooltip"
        or (Plan.TimersOn() and (p.system == "CooldownViewer" or p.system == "ChatFrame"))
        or (p.system == "UnitFrame" and p.index == "Target")
        or Snap.IsParty(p) end,
    -- 0.22.0: the target frame (the target menu's lift).
    menuLift = function(p) return p.system == "UnitFrame" and p.index == "Target" end,
    -- 0.22.0 (row b22Timers): the game's four timer pieces and the chat, which ends higher while
    -- the bars are on the left.
    b22Timers = function(p) return p.system == "CooldownViewer" or p.system == "ChatFrame" end,
    -- 0.22.0: the cast bar and the focus frame.
    castFocus = function(p) return p.system == "CastBar" or (p.system == "UnitFrame" and p.index == "Focus") end,
    -- 0.19.0, Map look: the map (its size and spot) and the three swing timers (14 up with Square).
    mapLook = function(p) return p.system == "Minimap" or p.system == "SwingTimer" end,
    -- 0.25.0: the same two, for the map's size.
    mapSize = function(p) return p.system == "Minimap" or p.system == "SwingTimer" end,
    -- 0.25.0 (row b25Party): the game's timers and the game's party and raid frames.
    b25Party = function(p) return p.system == "CooldownViewer" or Snap.IsParty(p) or Snap.IsRaid(p) end,
    -- 0.25.0 (final review): the debuff mode lifts the large icons a row (Plan.DebuffLift), so it
    -- rewrites the game's timers, under its own key (put back on a refusal).
    debuffMode = function(p) return p.system == "CooldownViewer" end,
    -- 0.30.6 (§3): Big cooldowns, the large timer row's visibility.
    bigCooldowns = function(p) return p.system == "CooldownViewer" and p.index == "Essential" end,
    -- 0.30.7 (§1): Buff icon size, the tracked buff icons and the chat over them. The four timer
    -- pieces are written together, so the record of the timers (Snap.WroteSet) stays whole.
    buffSize = function(p) return p.system == "CooldownViewer" or p.system == "ChatFrame" end,
    -- 0.25.0: the raid frames, and the tooltip, lower, and the large icons, which stand over the
    -- taller bars (Text at 16).
    raidFrames = function(p) return Snap.IsRaid(p) end,
    tooltipText = function(p) return p.system == "HudTooltip" or p.system == "CooldownViewer" end,
}

-- 0.22.0 (rows b22Timers and the buff bars' side, spec item 8): the game's timers in our layout. On a
-- table, not locals (this file is at Lua's limit of 200).
--   Snap.TimersKept(layout, e)  copies of what the layout holds for the four pieces, or nil
--   Snap.TimersKeep(layout, e, pieces)  before the first write of the four (one of them in
--          pieces): those copies saved as opts.b22TimersBefore, so the row Off puts back exactly
--          what was there, the player's own Edit Mode changes too
--   Snap.TimersBack(layout)  while the timers are not placed and copies are saved: puts them
--          back into the layout, in place; true when it did (the copies are dropped after the save)
--   Snap.TimersLog(layout, e)  the debug lines (spec item 8, "Log"); layout: the layout just
--          written, to say which pieces it does not hold; nil at login, where the layout is not
--          read and the spots are said as "planned at" (Snap.InStep brings the layout in step)
--   Snap.TimersRow(key)  a change of either row: the pieces rewritten, out of a fight, and the
--          reload asked for; nothing while the timers are not placed and nothing is to be put back
--   Snap.TimersHub()  the first time the timers are placed while the layout is on and placed:
--          the PE button's own move (Move.lua, PE.db.ui.moved.hub) is cleared once, so it goes to
--          its new spot (opts.b22HubCleared), and kept (opts.b22HubWas) to come back once the
--          timers are no longer placed
Snap.TimersKept = function(layout, e)
    local sys = e and e.system and e.system.CooldownViewer
    local idx = e and e.index and e.index.CooldownViewer
    if not sys or type(idx) ~= "table" or type(layout) ~= "table" then return nil end
    local kept = {}
    for _, name in ipairs(Plan.CDM.order) do
        local entry = idx[name] and FindEntry(layout, sys, idx[name])
        if entry then kept[#kept + 1] = DeepCopy(entry) end
    end
    return kept
end
Snap.TimersKeep = function(layout, e, pieces)
    if type(mod.opts.b22TimersBefore) == "table" then return end
    for _, p in ipairs(pieces or {}) do
        if p.system == "CooldownViewer" then
            mod.opts.b22TimersBefore = Snap.TimersKept(layout, e)
            return
        end
    end
end
Snap.TimersBack = function(layout)
    local kept = mod.opts.b22TimersBefore
    if type(kept) ~= "table" or Plan.TimersActive(mod.opts) or type(layout) ~= "table" or type(layout.systems) ~= "table" then
        return false
    end
    for _, old in ipairs(kept) do
        for i, entry in ipairs(layout.systems) do
            if type(old) == "table" and type(entry) == "table" and entry.system == old.system and entry.systemIndex == old.systemIndex then
                layout.systems[i] = DeepCopy(old)
                break
            end
        end
    end
    return true
end
-- 0.25.0 (row b25Party): the game's party frames in our layout, kept and put back as the timers are.
--   Snap.IsParty(p)  whether a piece of Plan.Pieces is the party frames'
--   Snap.PartyKept(layout, e)  a copy of what the layout holds for them, or nil
--   Snap.PartyKeep(layout, e, pieces)  before their first write (the piece in pieces): that copy
--          saved as opts.b25PartyBefore, so the row Off puts back exactly what was there
--   Snap.PartyBack(layout)  while they are not in our layout (Plan.PartyActive) and a copy is
--          saved: it goes back into the layout, in place; true when it did
--   Snap.PartyRow(key)  the row changed and the timers' write did not take them: they are written
--          (or put back), out of a fight, and the reload asked for
Snap.IsParty = function(p) return p.system == "UnitFrame" and p.index == "Party" end
Snap.PartyKept = function(layout, e)
    local sys = e and e.system and e.system.UnitFrame
    local group = e and e.index and e.index.UnitFrame
    local idx = type(group) == "table" and group["Party"] or nil
    local entry = sys and idx and type(layout) == "table" and FindEntry(layout, sys, idx) or nil
    return entry and DeepCopy(entry) or nil
end
Snap.PartyKeep = function(layout, e, pieces)
    if type(mod.opts.b25PartyBefore) == "table" then return end
    for _, p in ipairs(pieces or {}) do
        if Snap.IsParty(p) then
            mod.opts.b25PartyBefore = Snap.PartyKept(layout, e)
            return
        end
    end
end
Snap.PartyBack = function(layout)
    local old = mod.opts.b25PartyBefore
    if type(old) ~= "table" or Plan.PartyActive(mod.opts) or type(layout) ~= "table" or type(layout.systems) ~= "table" then
        return false
    end
    for i, entry in ipairs(layout.systems) do
        if type(entry) == "table" and entry.system == old.system and entry.systemIndex == old.systemIndex then
            layout.systems[i] = DeepCopy(old)
            break
        end
    end
    return true
end
Snap.PartyRow = function(key)
    local o = mod and mod.opts
    if type(o) ~= "table" then return end
    -- 0.25.0: the raid frames with them, so "Turn all on" writes both in one go.
    if not Snap.RewritePieces(function(p) return Snap.IsParty(p) or Snap.IsRaid(p) end, key) then return end
    if PE.debugOn then
        PE:Debug("ctrlLayout", "party: the game's party frames " .. (Plan.PartyActive(o) and "written at the first teammate box"
            or "put back as they were") .. (wanted and "; they follow the next reload"
            or "; Controller layout is off, so the layout is written once it is on"))
    end
end
-- 0.25.0 (raid frames): the game's raid frames in our layout, kept and put back as the party frames
-- are: Snap.IsRaid, Snap.RaidKept, Snap.RaidKeep (opts.b25RaidBefore), Snap.RaidBack (while the
-- row is Off).
Snap.IsRaid = function(p) return p.system == "UnitFrame" and p.index == "Raid" end
Snap.RaidKept = function(layout, e)
    local sys = e and e.system and e.system.UnitFrame
    local group = e and e.index and e.index.UnitFrame
    local idx = type(group) == "table" and group["Raid"] or nil
    local entry = sys and idx and type(layout) == "table" and FindEntry(layout, sys, idx) or nil
    return entry and DeepCopy(entry) or nil
end
Snap.RaidKeep = function(layout, e, pieces)
    if type(mod.opts.b25RaidBefore) == "table" then return end
    for _, p in ipairs(pieces or {}) do
        if Snap.IsRaid(p) then
            mod.opts.b25RaidBefore = Snap.RaidKept(layout, e)
            return
        end
    end
end
Snap.RaidBack = function(layout)
    local old = mod.opts.b25RaidBefore
    if type(old) ~= "table" or Plan.RaidActive() or type(layout) ~= "table" or type(layout.systems) ~= "table" then
        return false
    end
    for i, entry in ipairs(layout.systems) do
        if type(entry) == "table" and entry.system == old.system and entry.systemIndex == old.systemIndex then
            layout.systems[i] = DeepCopy(old)
            break
        end
    end
    return true
end

-- 0.28.0 (smallStun, spec section 6, Q2): the stun alert's entry in our layout, kept and put back
-- as the raid frames are: Snap.IsStun, Snap.StunKept, Snap.StunKeep (opts.locBefore, the whole
-- entry before the first write), Snap.StunBack (while the switch is Off: only the Size goes back,
-- to what the layout held, 100% if nothing was kept; the spot is never touched), and Snap.StunRow (defined after RewritePieces). The record
-- opts.locWrote (1 while our layout holds the 70%) keeps a login from writing again.
Snap.IsStun = function(p) return p.system == "LossOfControl" end
Snap.StunKept = function(layout, e)
    local sys = e and e.system and e.system.LossOfControl
    local entry = sys and type(layout) == "table" and FindEntry(layout, sys, nil) or nil
    return entry and DeepCopy(entry) or nil
end
Snap.StunKeep = function(layout, e, pieces)
    if type(mod.opts.locBefore) == "table" then return end
    for _, p in ipairs(pieces or {}) do
        if Snap.IsStun(p) then
            mod.opts.locBefore = Snap.StunKept(layout, e)
            return
        end
    end
end
Snap.StunBack = function(layout, e)
    local old = mod.opts.locBefore
    if Plan.StunOn() or (type(old) ~= "table" and mod.opts.locWrote ~= 1) then return false end
    if type(layout) ~= "table" or type(layout.systems) ~= "table" then return false end
    local sys = e and e.system and e.system.LossOfControl
    local group = e and e.setting and e.setting["LossOfControl"]
    local number = group and group.Size
    if not sys or not number then return false end
    -- Only the Size goes back (what the layout held, 100% when nothing was kept): the box's spot,
    -- if the player moved it in Edit Mode meanwhile, stays.
    local was = 5
    for _, s2 in ipairs(type(old) == "table" and old.settings or {}) do
        if s2.setting == number and type(s2.value) == "number" then was = s2.value end
    end
    local entry = FindEntry(layout, sys, nil)
    if not entry then return false end
    SetSetting(entry, number, was)
    return true
end

-- The group followed while the row is On and the layout's screen pieces are placed: one plain frame
-- of ours holds GROUP_ROSTER_UPDATE (DOC/PartyInfoDocumentation.lua:680) and nothing else; a change
-- into or out of a raid places the hint box and the PE button again, out of a fight (in a fight
-- once, when it ends: PE:RunOutOfCombat keeps the last wish of a key). A roster change inside the
-- raid, or inside the party, changes nothing.
Snap.RaidListen = function()
    local want = wanted and Snap.ScreenPlaced and Snap.ScreenPlaced() == true
    if want and not Snap.raidHeld then
        if not Snap.raidFrame then
            Snap.raidFrame = CreateFrame("Frame")
            Snap.raidFrame:SetScript("OnEvent", PE:Wrap("ctrlLayout", function() Snap.RaidEvent() end))
        end
        Snap.raidFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        Snap.raidHeld = true
        Snap.raidSeen = Snap.GroupNow() == "raid"
    elseif not want and Snap.raidHeld then
        Snap.raidFrame:UnregisterEvent("GROUP_ROSTER_UPDATE")
        Snap.raidHeld = false
    end
end
Snap.RaidEvent = function()
    local now = Snap.GroupNow() == "raid"
    if now == Snap.raidSeen then return end
    Snap.raidSeen = now
    PE:RunOutOfCombat("raid:corner", Snap.RaidCorner)
end
-- The hint box (PlaceHints: hidden, or under the raid frames, or as the Controls reminder row has it)
-- and the PE button (Plan.HubSpot) again, while the layout's screen pieces are placed.
Snap.RaidCorner = function()
    if not (wanted and Snap.ScreenPlaced and Snap.ScreenPlaced()) then return end
    PE:Safe("ctrlLayout", PlaceHints)
    RefreshHub()
end

Snap.TimersLog = function(layout, e)
    if not PE.debugOn then return end
    local o = mod.opts
    local function D(text) PE:Debug("ctrlLayout", "timers: " .. text) end
    local function N(x)
        if type(x) ~= "number" then return tostring(x) end
        if x == math.floor(x) then return tostring(x) end
        return string.format("%.1f", x)
    end
    if not Plan.TimersActive(o) then
        D("nothing placed: needs Slim bars (Slim bars are Off)")
        return
    end
    for _, p in ipairs(Plan.Pieces(o)) do
        if p.system == "CooldownViewer" then
            local name = Plan.CDM.names[p.index]
            local sys = e and e.system and e.system.CooldownViewer
            local group = e and e.index and e.index.CooldownViewer
            local idx = type(group) == "table" and group[p.index] or nil
            if layout and not (sys and idx) then
                D(name .. " not written: this game version has no such piece")
            elseif layout and not FindEntry(layout, sys, idx) then
                D(name .. " not written: the Pocket Essentials layout holds no such piece")
            else
                local set = p.settings
                local last = p.index == "BuffBar" and ("width " .. N(set.BarWidthScale + 50) .. "%")
                    or (set.IconLimit and (N(set.IconLimit) .. " per row") or "all in one row")
                -- 0.31.0 (§1): a piece counted from the screen's middle says so.
                local across = N(p.anchor.x) .. (p.anchor.relativePoint == "BOTTOM" and " from the middle" or "")
                D(name .. (layout and " written at " or " planned at ") .. across .. ", " .. N(p.anchor.y) .. ", size " .. N(set.IconSize * 10 + 50)
                    .. "%, " .. last)
            end
        end
    end
    if Plan.TimersBySide() then D("by side (large by the target, small under the team)") end
    D("bars on the left")
    local rise = Rising(o)
    local lift = Plan.BuffLift(o) -- 0.30.7 (§1)
    D("chat ends at " .. N(rise.chatY) .. (lift > 0 and (", " .. N(lift) .. " higher for the bigger buff icons") or ", its normal spot"))
    local view = type(Snap.view) == "table" and Snap.view or o
    local size
    local ui = PE.UI
    if type(ui) == "table" and type(ui.Metrics) == "function" then
        local ok, m = pcall(ui.Metrics, ui)
        if ok and type(m) == "table" and type(m.hub) == "number" then size = m.hub end
    end
    local _, hx, hy = Plan.HubSpot(view, size)
    D("PE button at " .. N(hx) .. ", " .. N(hy) .. " (was " .. N(HUB.x) .. ", " .. N(Rising(view).hubY) .. ")")
    -- The game's own switch for its timers (Blizzard_CooldownViewer/CooldownViewer.lua:1628,
    -- read there at 1905), read for this line only and never set: so a test with them switched
    -- off is not taken for a fault. C_CVar.GetCVar: CVarDocumentation.lua.
    local state = "not readable"
    if type(C_CVar) == "table" and type(C_CVar.GetCVar) == "function" then
        local ok, value = pcall(function() return C_CVar.GetCVar("cooldownViewerEnabled") end) -- the audit reads the name
        if ok and value == "1" then state = "on" elseif ok and value == "0" then state = "off" end
    end
    D("the game's timers are switched " .. state)
end
Snap.TimersRow = function(key)
    local o = mod and mod.opts
    if type(o) ~= "table" then return end
    if not Plan.TimersActive(o) and type(o.b22TimersBefore) ~= "table" then
        -- Nothing to write: the layout holds none of the four pieces' spots (never written, or put
        -- back already by an earlier write, for example another row's in "Turn all off").
        if PE.debugOn then
            PE:Debug("ctrlLayout", Plan.TimersOn() and "timers: nothing placed: needs Slim bars (Slim bars are Off)"
                or "timers: the row is Off; the layout holds none of their spots, nothing more to put back")
        end
        Snap.TimersHub()
        if not Plan.TimersOn() then RefreshHub() end -- the PE button back at its spot, whatever happened before
        return
    end
    if not Snap.RewritePieces(REWRITES[key], key) then return end -- RewritePieces, defined below
    if PE.debugOn then
        PE:Debug("ctrlLayout", "timers: " .. key .. " is now " .. tostring(o[key]) .. (wanted and "; the game's timers follow the next reload"
            or "; Controller layout is off, so the layout is written once it is on"))
    end
    Snap.TimersHub()
    RefreshHub() -- the PE button takes its spot at once
end
-- The PE button's own move (Move.lua, PE.db.ui.moved.hub): cleared once, the first time the
-- timers are placed while the layout is on and placed (before that the button stays where the
-- player put it), and kept in opts.b22HubWas. Once the timers are no longer placed (their row Off,
-- or Slim bars Off) that move comes back, unless the player moved the button again meanwhile:
-- that new move is kept, and so is opts.b22HubCleared, so it is not cleared a second time.
Snap.TimersHub = function()
    local o = mod.opts
    local ui = PE.db and PE.db.ui
    local moved = type(ui) == "table" and type(ui.moved) == "table" and ui.moved or nil
    if not Plan.TimersActive(o) then
        local was = o.b22HubWas
        o.b22HubWas = nil
        if (moved and moved.hub ~= nil) or type(ui) ~= "table" then return end -- moved again by the player: kept
        if type(was) ~= "table" then
            o.b22HubCleared = nil -- it had no move of its own: cleared again the next time they are placed
            return
        end
        if not moved then
            ui.moved = {}
            moved = ui.moved
        end
        moved.hub = DeepCopy(was)
        o.b22HubCleared = nil
        if PE.debugOn then PE:Debug("ctrlLayout", "timers: the PE button's own move is back, the timers are no longer placed") end
        RefreshHub()
        return
    end
    if o.b22HubCleared == 1 or not (wanted and placed) then return end
    o.b22HubCleared = 1
    local had = moved ~= nil and moved.hub ~= nil
    local move = PE.Move
    if had and type(move) == "table" and type(move.ClearOffset) == "function" then
        o.b22HubWas = DeepCopy(moved.hub)
        PE:Safe("ctrlLayout", move.ClearOffset, move, "hub")
    end
    if PE.debugOn then
        PE:Debug("ctrlLayout", had and "timers: the PE button's own move was cleared, once: it goes to its new spot"
            or "timers: the PE button had no move of its own to clear")
    end
end

-- 0.22.0 (the cast bar and focus frame, spec item 7): the cast bar and the focus frame in our layout. On a table,
-- not locals (this file is at Lua's limit of 200).
--   Snap.MoreEntry(layout, e, key) and Snap.MoreAtPreset(entry, key)  the layout's entry for a
--          piece, and whether it is at the preset's spot
--   Snap.MoreKept(layout, e)  copies of what the layout holds for the two pieces, or nil
--   Snap.MoreJudge(layout, e)  the first write (nothing kept yet): each piece whose
--          entry is still at the preset's spot is written, the others are left alone
--          (opts.b22MoreAlone, logged); the entries it will write are kept as opts.b22MoreBefore,
--          so they can be put back exactly as they were. True when it judged now.
Snap.MoreEntry = function(layout, e, key)
    local m = Plan.MORE[key]
    local sys = e and e.system and e.system[m.system]
    local group = e and e.index and e.index[m.system]
    local idx = m.index == nil and nil or (type(group) == "table" and group[m.index] or nil)
    if not sys or (m.index ~= nil and not idx) or type(layout) ~= "table" then return nil end
    return FindEntry(layout, sys, idx)
end
-- Whether the entry is at the spot the preset gives the piece, or at the one we write (0.26.0:
-- they differ for the focus frame, Plan.MORE).
Snap.MoreAtPreset = function(entry, key)
    local a, m = entry.anchorInfo, Plan.MORE[key]
    if type(a) ~= "table" or entry.anchorInfo2 ~= nil then return false end
    if not (a.point == m.point and a.relativeTo == m.relativeTo and a.relativePoint == m.relativePoint) then return false end
    local function at(x, y) return math.abs((a.offsetX or 0) - x) < 1e-6 and math.abs((a.offsetY or 0) - y) < 1e-6 end
    return at(m.x, m.y) or (m.preset ~= nil and at(m.preset.x, m.preset.y))
end
-- 0.26.0: the focus frame's spot moved (Plan.MORE). A layout last written with the old spot
-- (record more = 1) has the frame written again once (Snap.InStep), or rebuilt whole (Rebuild);
-- before that, an Arrange move saved for the frame is counted from the new spot, so the frame stays
-- where the player put it. Only a saved, usable offset changes; a frame never moved takes the new
-- spot. Done once for the layout: opts.focusCarried (Snap.OWN_KEYS) remembers it, so a write that
-- waits or fails, and an Arrange move made after the carry, are never counted a second time.
-- Returns true when an offset changed.
Snap.MoreCarry = function(o, was)
    local m = Plan.MORE["focus frame"]
    if was ~= 1 or type(o) ~= "table" or not m.preset or o.focusCarried == Plan.MORE.version then return false end
    o.focusCarried = Plan.MORE.version
    local saved = type(o.offsets) == "table" and o.offsets["focus frame"] or nil
    local x, y = Plan.Usable(saved)
    if not x then return false end
    local nx, ny = x + m.preset.x - m.x, y + m.preset.y - m.y
    o.offsets["focus frame"] = { x = nx, y = ny }
    if PE.debugOn then
        PE:Debug("ctrlLayout", "arrange: focus frame's move counted from its new spot: " .. PE.Plain(x) .. "," .. PE.Plain(y)
            .. " -> " .. PE.Plain(nx) .. "," .. PE.Plain(ny))
    end
    return true
end
-- 0.26.0: at the login that brings the new focus spot (record more = 1, Snap.InStep): whether the
-- player moved the focus frame in Edit Mode since our last write. Our layout then holds it
-- somewhere else than the old preset spot plus the Arrange move last written (opts.offsetsWritten);
-- it is left alone as Snap.MoreJudge leaves a piece (opts.b22MoreAlone, logged) and true is
-- returned. Reads our layout only; false when it cannot be read or the frame is where we put it.
Snap.MoreMovedAlone = function(o)
    local m = Plan.MORE["focus frame"]
    local alone = type(o.b22MoreAlone) == "table" and o.b22MoreAlone or nil
    if alone and alone["focus frame"] then return true end
    local state, e = ReadState(), Enums()
    local index = state and OursIndex(state)
    local entry = index and Snap.MoreEntry(state.saved[index - state.numPresets], e, "focus frame")
    local a = entry and entry.anchorInfo
    if type(a) ~= "table" then return false end
    local wx, wy = Plan.Usable(type(o.offsetsWritten) == "table" and o.offsetsWritten["focus frame"] or nil)
    wx, wy = wx or 0, wy or 0
    local function at(x, y) return math.abs((a.offsetX or 0) - x - wx) < 1e-6 and math.abs((a.offsetY or 0) - y - wy) < 1e-6 end
    if entry.anchorInfo2 == nil and a.point == m.point and a.relativeTo == m.relativeTo and a.relativePoint == m.relativePoint
        and (at(m.preset.x, m.preset.y) or at(m.x, m.y)) then
        return false
    end
    alone = alone or {}
    alone["focus frame"] = true
    o.b22MoreAlone = alone
    if PE.debugOn then PE:Debug("ctrlLayout", "arrange: focus frame left alone: the player moved it in Edit Mode") end
    return true
end
Snap.MoreKept = function(layout, e)
    if type(layout) ~= "table" then return nil end
    local kept = {}
    for _, key in ipairs(Plan.MORE.order) do
        local entry = Snap.MoreEntry(layout, e, key)
        if entry then kept[#kept + 1] = DeepCopy(entry) end
    end
    return kept
end
Snap.MoreJudge = function(layout, e)
    local o = mod.opts
    if type(o.b22MoreBefore) == "table" then return false end
    local kept, alone = {}, nil
    for _, key in ipairs(Plan.MORE.order) do
        local entry = Snap.MoreEntry(layout, e, key)
        if not entry then
            if PE.debugOn then PE:Debug("ctrlLayout", "arrange: " .. key .. " not written: the layout holds no such piece") end
        elseif Snap.MoreAtPreset(entry, key) then
            kept[#kept + 1] = DeepCopy(entry)
        else
            alone = alone or {}
            alone[key] = true
            if PE.debugOn then PE:Debug("ctrlLayout", "arrange: " .. key .. " left alone: the player moved it in Edit Mode") end
        end
    end
    o.b22MoreBefore, o.b22MoreAlone = kept, alone
    return true
end
-- 0.22.0 (the target menu, spec item 6): Snap.MenuSpot reads the layout's target frame spot.
Snap.MenuSpot = function(layout, e)
    local sys = e and e.system and e.system.UnitFrame
    local group = e and e.index and e.index.UnitFrame
    local idx = type(group) == "table" and group["Target"] or nil
    local entry = sys and idx and type(layout) == "table" and FindEntry(layout, sys, idx) or nil
    local a = entry and entry.anchorInfo
    if type(a) ~= "table" then return nil end
    return a.offsetX or 0, a.offsetY or 0
end

-- 0.22.0: what the 0.22.0 rows last wrote into our layout, so a login can bring it in step with
-- them. The rows are the account's, but a layout is only written while it is the one in use:
-- rows changed while Controller layout is off, in a fight that a reload cut short, on another
-- character (each with a layout of its own), or while the other one of ours was in use, would
-- otherwise never reach it. One record per layout, opts.b22Wrote (Snap.OWN_KEYS: the character's
-- record for its own layout, the account's options for the shared one), saved after every write
-- that succeeds (RunRewrites, AddOurs, Rebuild), for the parts that write touched:
--   menuLift  1 when the target frame was written lifted (Plan.MenuActive: the row and Slim bars)
--   more    when the cast bar and the focus frame were written (the cast bar and focus frame): the version of
--           their spots (Plan.MORE.version; 1 before 0.26.0 moved the focus frame), so such a layout
--           is written again once
--   timers  1 when the game's timers were written (Plan.TimersActive: the row and Slim bars), and
--           with them their side, the Spell panel size (sizes up to 100% place them alike, so they
--           count as 100) and the large spell panels where it moves them (Plan.SlimLift above 0: 120%);
--           0.23.0: and the version of their spots (spots, Plan.CDM.version). A record of 0.22.0
--           has none, so its layout is written again once, with the 0.23.0 spots;
--           0.25.0: and 1 when they were written by side (bySide, Plan.TimersBySide), and 1 when the
--           large icons were written one debuff row higher (debuffUp, Plan.DebuffLift: the debuff
--           mode On, or the 0.24.0 debuffs);
--           0.35.0 (3.1): and the buff timer bars' Bar Width percent where the screen narrows it
--           (barWidth, Plan.BuffBarWidth; 0 at 85%), so a layout written before on a smaller
--           screen is written again once with the narrower bars;
--           0.35.0 (1.5): and the small timer icons' row length (utilityLimit, Plan.UtilityLimit;
--           0 for the 7 every layout before 0.35.0 holds), so a layout written with rows of 7 is
--           written again once with the row as long as the room
--   text    0.25.0: 1 when the tooltip's corner and the large icons were written for Text at 16 (the
--           row as it was at the login, with Slim bars On: Plan.TooltipSpot)
--   party   0.25.0: 1 when the game's party frames were written at the first teammate box (the row
--           b25Party with Slim bars On, Plan.PartyActive)
--   raid    0.25.0: 1 when the game's raid frames were written in the top left corner (the row
--           raid frames, Plan.RaidActive)
--   screen  0.31.0 (§1): the screen's size the layout was written for, in whole units (screenW,
--           screenH), or 0 and 0 for the built size (1365 by 768), so a layout on that size has
--           nothing new in its record. On another size the tooltip's corner and the game's
--           timers are written again once (Snap.InStep).
--           0.31.0 (§2): and the chat's height the layout was written with (chatH,
--           Plan.ChatHeight), or 0 for the built 170, so a chat that stays 170 high has nothing
--           new in its record either. With another height (another chat text size) the chat is
--           written again once, with this part
-- A missing field, or no record at all, is 0: a layout that 0.21.0 made holds none of it, so with
-- every row Off nothing is to be done and nothing is written. A record of all 0 is not kept.
--   Snap.WroteNow(o)  the record the rows ask for now
--   Snap.WroteSet(done)  after a write: the parts in `done` (menuLift, more, timers, text, party, raid) take the rows' values
--   Snap.InStep()  once a login, where Snap.ArrangeBack runs (the layout placed, out of a fight):
--          the parts whose record differs from the rows are rewritten (RewritePieces: out of a
--          fight, the reload asked for once); nothing when they match
Snap.WROTE_ORDER = { "menuLift", "more", "timers", "text", "party", "raid", "map", "screen" }
Snap.WROTE_FIELDS = { menuLift = { "menuLift" }, more = { "more" },
    timers = { "timers", "side", "size", "panels", "spots", "bySide", "debuffUp", "buffSize", "barWidth", "utilityLimit" }, text = { "text16" },
    party = { "party" }, raid = { "raid" }, map = { "mapSize" }, screen = { "screenW", "screenH", "chatH" } }
Snap.WROTE_NAMES = { menuLift = "target menu", more = "cast bar and focus frame", timers = "the game's timers",
    text = "the tooltip's corner", party = "the game's party frames", raid = "the game's raid frames",
    map = "the map's size", screen = "the screen's size" }
Snap.WroteNow = function(o)
    local timers = Plan.TimersActive(o)
    -- 0.31.0 (§1): the screen's size in whole units; 0 and 0 for the built size.
    local screenW, screenH = math.floor(Plan.SCREEN.w + 0.5), math.floor(Plan.SCREEN.h + 0.5)
    if screenW == math.floor(Plan.SCREEN_BUILT.w + 0.5) and screenH == math.floor(Plan.SCREEN_BUILT.h + 0.5) then
        screenW, screenH = 0, 0
    end
    -- 0.31.0 (§2): the chat's height; 0 for the built 170.
    local chatH = Plan.ChatHeight()
    if chatH == CHAT.h then chatH = 0 end
    return {
        screenW = screenW, screenH = screenH, chatH = chatH,
        menuLift = Plan.MenuActive(o) and 1 or 0,
        more = Plan.MORE.version, -- 0.26.0: the version of their spots (Plan.MORE)
        timers = timers and 1 or 0,
        side = 0,
        size = timers and math.max(Plan.PanelSize(o), Plan.PANEL_SIZE_DEFAULT) or 0,
        panels = (timers and Plan.SlimLift(o) > 0) and 1 or 0,
        spots = timers and Plan.CDM.version or 0,
        bySide = (timers and Plan.TimersBySide()) and 1 or 0, -- 0.25.0: by side (Plan.TimerSpots)
        -- 0.25.0: the large icons one debuff row higher (Plan.DebuffLift)
        debuffUp = (timers and Plan.DebuffLift(o)) and 1 or 0,
        -- 0.30.7 (§1): the tracked buff icons' size (Plan.BuffSize; 0 Small, as 0.30.6 wrote)
        buffSize = timers and Plan.BuffSize(o) or 0,
        -- 0.35.0 (3.1): the buff timer bars' width where the screen narrows it (Plan.BuffBarWidth);
        -- 0 for the 85% every layout before 0.35.0 holds, so only a narrowed layout is written again
        barWidth = (function()
            if not timers then return 0 end
            local pct = Plan.BuffBarWidth()
            return pct ~= Plan.CDM.wallWidth + 50 and pct or 0
        end)(),
        -- 0.35.0 (1.5): the small timer icons' row length under the teammate boxes (Plan.UtilityLimit);
        -- 0 for the 7 every layout before 0.35.0 holds, so such a layout is written again once
        utilityLimit = (function()
            if not (timers and Plan.TimersBySide()) then return 0 end
            local limit = Plan.UtilityLimit(SCREEN_W, o)
            return limit ~= Plan.CDM.limit.Utility and limit or 0
        end)(),
        text16 = (type(o) == "table" and Fill(o).slim == 1) and 1 or 0, -- 0.25.0: Text at 16
        party = (type(o) == "table" and Plan.PartyActive(o)) and 1 or 0, -- 0.25.0: the game's party frames (b25Party)
        raid = 1, -- 0.25.0: the game's raid frames
        -- 0.25.0: the map's size while it is not the look's own (the layout holds that anyway)
        mapSize = (function()
            local size = Plan.MapSize(o)
            return (size and size ~= (Plan.MapLook(o) == 1 and MAP.square or MAP).size) and size or 0
        end)(),
    }
end
Snap.WroteSet = function(done)
    local o = mod.opts
    local now, out, any = Snap.WroteNow(o), {}, false
    local was = type(o.b22Wrote) == "table" and o.b22Wrote or {}
    for _, part in ipairs(Snap.WROTE_ORDER) do
        for _, f in ipairs(Snap.WROTE_FIELDS[part]) do
            local v = done[part] and now[f] or was[f]
            if type(v) == "number" and v ~= 0 then
                out[f] = v
                any = true
            end
        end
    end
    o.b22Wrote = any and out or nil
end
-- After a layout built whole (AddOurs, Rebuild): Plan.Build places every piece of Plan.Pieces, so
-- every part of the record takes the settings' values, the tooltip's corner (text16) and the map's
-- size among them. A fresh layout is then in step (Snap.InStep writes nothing at the next login).
Snap.WroteWhole = function()
    local done = {}
    for _, part in ipairs(Snap.WROTE_ORDER) do done[part] = true end
    Snap.WroteSet(done)
end
Snap.InStep = function()
    local o = mod and mod.opts
    if type(o) ~= "table" or Snap.inStepDone or not Snap.RewritePieces then return end
    -- A layout built from an older template is rebuilt whole first (UpdateTemplate), record and all.
    if (type(o.template) == "number" and o.template or 1) < Plan.TEMPLATE then return end
    local was = type(o.b22Wrote) == "table" and o.b22Wrote or {}
    -- 0.31.0 (§2): the chat's line as it is now, before the record is compared. 0.31.0 (review):
    -- when it cannot be read, the record's height counts as the height now (Plan.chatKept).
    Snap.ChatLine()
    local now = Snap.WroteNow(o)
    -- 0.31.0 (§1): on a screen of the built size the timers' spots of 0.30.6 (30) and of 0.31.0
    -- (31) are the same places, so such a layout is in step: nothing is written and no reload is
    -- asked for. On another size both the spots and the screen differ, and it is written once.
    if was.spots == 30 and now.spots == 31 and now.screenW == 0 and now.screenH == 0
        and (type(was.screenW) == "number" and was.screenW or 0) == 0 then
        local same = {}
        for k, x in pairs(was) do same[k] = x end
        same.spots = now.spots
        was = same
    end
    local parts, names = {}, {}
    for _, part in ipairs(Snap.WROTE_ORDER) do
        for _, f in ipairs(Snap.WROTE_FIELDS[part]) do
            if (type(was[f]) == "number" and was[f] or 0) ~= now[f] and not parts[part] then
                parts[part] = true
                names[#names + 1] = Snap.WROTE_NAMES[part]
            end
        end
    end
    -- In step: done for this login, and nothing of the game is read (as 0.21.0).
    if #names == 0 then
        Snap.inStepDone = true
        return
    end
    if EditModeOpen() then return end -- tried again at the next placement
    Snap.inStepDone = true
    -- 0.26.0: only the focus frame's spot is newer (record more = 1): the cast bar is not written,
    -- and the focus frame only while it is where we last put it (Snap.MoreMovedAlone); a frame the
    -- player moved in Edit Mode is left alone, and the record takes the new version with no write.
    local bump = parts.more and was.more == 1 and now.more ~= 0
    if bump then
        if Snap.MoreMovedAlone(o) then
            parts.more = nil
            Snap.WroteSet({ more = true })
            for i = #names, 1, -1 do if names[i] == Snap.WROTE_NAMES.more then table.remove(names, i) end end
            if #names == 0 then return end
        else
            Snap.MoreCarry(o, was.more)
        end
    end
    if PE.debugOn then
        PE:Debug("ctrlLayout", "in step: the layout was last written with other settings (" .. table.concat(names, ", ")
            .. "): written again as the settings are now")
    end
    local filter = function(p)
        return (parts.menuLift and REWRITES.menuLift(p))
            or (parts.more and (bump and p.system == "UnitFrame" and p.index == "Focus" or not bump and REWRITES.castFocus(p)))
            or (parts.timers and REWRITES.b22Timers(p)) or (parts.text and REWRITES.tooltipText(p))
            or (parts.party and Snap.IsParty(p)) or (parts.raid and Snap.IsRaid(p))
            or (parts.map and REWRITES.mapSize(p))
            -- 0.31.0 (§1): the pieces whose written spot can depend on the screen's size.
            -- 0.31.0 (§2): and the chat, whose height follows its text size (chatH).
            or (parts.screen and (REWRITES.tooltipText(p) or p.system == "ChatFrame")) or false
    end
    -- 0.23.0: the timers placed and their spots of another version: RunRewrites says so once the
    -- write is done (spots is no part of the record's order, so Snap.WroteSet passes over it).
    if now.spots ~= 0 and (type(was.spots) == "number" and was.spots or 0) ~= now.spots then parts.spots = true end
    if Snap.RewritePieces(filter, nil, parts) and Snap.lastWrite and Snap.lastWrite.ok then
        PE:Print("The Screen layout was updated. Open the settings and tap Reload now to finish.")
    end
end

local function RunRewrites()
    if not wanted or #pendingRewrites == 0 then return end -- kept for the next switch-on
    -- 0.26.0 (H2): with Edit Mode open the changes stay listed and are written once it is closed.
    if Snap.EditWait("ctrlLayout:rewrite", RunRewrites) then return end
    local list = pendingRewrites
    pendingRewrites = {}
    -- 0.28.0: a stun alert request whose switch flipped back before it ran asks for nothing now.
    do
        local kept = {}
        for _, r in ipairs(list) do
            if not (r.stun and (mod.opts.locWrote == 1) == Plan.StunOn()) then kept[#kept + 1] = r end
        end
        list = kept
        if #list == 0 then return end
    end
    local state, pos, e = ReadOurs()
    if not state then
        -- 0.18.0: every way out says how it went (Snap.lastWrite, and Arrange.lua when its session is on).
        Snap.lastWrite = { ok = false, why = "the Pocket Essentials layout could not be read or is not saved" }
        Snap.ArrangeCall("Written", false, Snap.lastWrite.why)
        return
    end
    local judged = Snap.MoreJudge(state.saved[pos], e) -- 0.22.0: the cast bar and focus frame, before the list is made
    local all = Plan.Pieces(mod.opts)
    local picked, keys = {}, {}
    -- 0.22.0: the game's timers put back in this write (Snap.TimersBack, below) take the chat back
    -- down with them, whichever row's write it is.
    local chatBack = type(mod.opts.b22TimersBefore) == "table" and not Plan.TimersActive(mod.opts)
    for i, p in ipairs(all) do
        if chatBack and p.system == "ChatFrame" then
            picked[i] = true
            if p.arrange then keys[p.arrange] = true end
        end
        for _, r in ipairs(list) do
            if r.keep(p) then
                picked[i] = true
                if p.arrange then keys[p.arrange] = true end
                break
            end
        end
    end
    -- 0.18.0: a piece of Plan.ARRANGE that is several Edit Mode pieces (the three swing timers)
    -- is written whole, so its parts can never hold different offsets.
    local pieces = {}
    for i, p in ipairs(all) do
        if picked[i] or (p.arrange and keys[p.arrange]) then pieces[#pieces + 1] = p end
    end
    Snap.TimersKeep(state.saved[pos], e, pieces) -- 0.22.0: before the game's timers are first written
    Snap.PartyKeep(state.saved[pos], e, pieces) -- 0.25.0: and the game's party frames
    Snap.RaidKeep(state.saved[pos], e, pieces) -- 0.25.0: and the game's raid frames
    Snap.StunKeep(state.saved[pos], e, pieces) -- 0.28.0: and the stun alert
    Plan.Apply(state.saved[pos], pieces, e) -- our entry, in place (GetLayouts gave a copy)
    local timersBack = Snap.TimersBack(state.saved[pos]) -- 0.22.0: the row Off puts them back
    local partyBack = Snap.PartyBack(state.saved[pos]) -- 0.25.0: and the row b25Party
    local raidBack = Snap.RaidBack(state.saved[pos]) -- 0.25.0: and the raid frames
    local stunBack = Snap.StunBack(state.saved[pos], e) -- 0.28.0: and the switch smallStun
    local ok, err = SaveAll(state, state.saved)
    if not ok then
        PE:LogError("ctrlLayout", err)
        Snap.lastWrite = { ok = false, why = tostring(err) }
        -- 0.22.0: nothing was written, so the cast bar and the focus frame are judged again next time.
        if judged then mod.opts.b22MoreBefore, mod.opts.b22MoreAlone = nil, nil end
        -- Nothing was written: the options go back to what the layout has, and the bars with them.
        for i = #list, 1, -1 do
            local r = list[i]
            if r.key then
                mod.opts[r.key] = r.old
                applied[r.key] = r.old
            end
        end
        SyncBars()
        mod:RefreshPanel()
        Snap.ArrangeCall("Written", false, Snap.lastWrite.why)
        return
    end
    Snap.lastWrite = { ok = true }
    Plan.MarkWritten(mod.opts, pieces, all) -- 0.18.0: which offsets our layout holds now
    -- 0.22.0: the record of what the rows wrote (Snap.WroteSet): the parts this write touched, the
    -- ones it put back, and the ones a request named (a row's own change, or Snap.InStep).
    local hadBySide = type(mod.opts.b22Wrote) == "table" and mod.opts.b22Wrote.bySide == 1 -- before this write's record
    do
        local done = { timers = timersBack, party = partyBack, raid = raidBack }
        for _, p in ipairs(pieces) do
            if Snap.IsParty(p) then done.party = true end
            if Snap.IsRaid(p) then done.raid = true end
            if p.system == "UnitFrame" and p.index == "Target" then done.menuLift = true end
            if REWRITES.castFocus(p) then done.more = true end
            if p.system == "CooldownViewer" then done.timers = true end
            if p.system == "HudTooltip" then done.text = true end -- written with the latched Text at 16
            if p.system == "Minimap" then done.map = true end -- 0.25.0: and with the map's size
        end
        for _, r in ipairs(list) do
            if r.key == "b22Timers" or r.key == "b25Party" or r.key == "debuffMode" or r.key == "buffSize" then done.timers = true end
            if r.key == "b25Party" then done.party = true end
            if r.key == "b25Party" then done.raid = true end
            for part in pairs(type(r.parts) == "table" and r.parts or {}) do done[part] = true end
        end
        Snap.WroteSet(done)
    end
    if partyBack then mod.opts.b25PartyBefore = nil end -- 0.25.0: the party frames are the layout's own again
    if raidBack then mod.opts.b25RaidBefore = nil end -- 0.25.0: and the raid frames
    -- 0.28.0: the stun alert, written (70%) or put back; the record says which.
    for _, p in ipairs(pieces) do
        if Snap.IsStun(p) then mod.opts.locWrote = 1 end
    end
    if stunBack then mod.opts.locBefore = nil end
    if not Plan.StunOn() then mod.opts.locWrote = nil end
    -- 0.22.0: the game's timers, written or put back.
    if timersBack then
        mod.opts.b22TimersBefore = nil
        if PE.debugOn then PE:Debug("ctrlLayout", "timers: the four pieces put back in the layout as they were before") end
    end
    for _, p in ipairs(pieces) do
        if p.system == "CooldownViewer" then
            Snap.TimersLog(state.saved[pos], e)
            if hadBySide and not Plan.TimersBySide() and PE.debugOn then
                PE:Debug("ctrlLayout", "timers: not by side: the 0.23.0 spots")
            end
            break
        end
    end
    -- 0.23.0: a layout of 0.22.0's timers brought to the new spots (Snap.InStep).
    for _, r in ipairs(list) do
        if type(r.parts) == "table" and r.parts.spots and PE.debugOn then
            local names, chat = {}, false
            for _, p in ipairs(pieces) do
                if p.system == "CooldownViewer" then names[#names + 1] = Plan.CDM.names[p.index] end
                if p.system == "ChatFrame" then chat = true end
            end
            if chat then names[#names + 1] = "chat" end
            PE:Debug("ctrlLayout", "timers: brought to the " .. Plan.CDM.release .. " spots at login ("
                .. table.concat(names, ", ") .. ")")
            break
        end
    end
    if PE.debugOn then
        local keys, seen = {}, {}
        for _, p in ipairs(pieces) do
            if p.arrange and not seen[p.arrange] and (p.dx ~= 0 or p.dy ~= 0) then
                seen[p.arrange] = true
                keys[#keys + 1] = p.arrange .. " " .. p.dx .. "," .. p.dy
            end
        end
        for i = 1, #keys, 4 do -- four to a line: the log cuts a line at 200 characters
            PE:Debug("ctrlLayout", "arrange: written into the layout with their offsets: "
                .. table.concat(keys, "; ", i, math.min(i + 3, #keys)))
        end
    end
    mod:RequestReload(RELOAD_REASON)
    Snap.ArrangeCall("Written", true)
end

-- Rewrites our layout's pieces that `filter` picks, for the option `key`.
-- Refused while Edit Mode is open: the option is put back. Returns true if
-- the change goes ahead.
-- parts (0.22.0, Snap.InStep): the parts of the record (Snap.WroteSet) the request is for.
local function RewritePieces(filter, key, parts)
    if EditModeOpen() then
        if key then mod.opts[key] = applied[key] end
        rowNote = TEXT_EDIT_MODE -- the status line only, no chat line for a tap
        mod:RefreshPanel()
        return false
    end
    rowNote = nil
    local old = key and applied[key]
    if key then applied[key] = mod.opts[key] end
    pendingRewrites[#pendingRewrites + 1] = { keep = filter, key = key, old = old, parts = parts }
    PE:RunOutOfCombat("ctrlLayout:rewrite", RunRewrites)
    return true
end

-- 0.18.0: for Snap.ArrangeBack, which is defined above it.
Snap.RewritePieces = function(filter, key, parts) return RewritePieces(filter, key, parts) end
Snap.RewritesWaiting = function() return #pendingRewrites end
-- 0.25.0 (final review Minor 5): a row's change that wrote nothing is still the value a later
-- put-back in Edit Mode goes back to (RewritePieces).
Snap.AppliedRow = function(key) applied[key] = mod.opts[key] end

-- 0.28.0 (smallStun): the switch changed, or the layout was just placed. The stun alert's size is
-- written (70%) or put back, once: nothing when our layout already says what the switch says.
-- Not through RewritePieces: with Edit Mode open that refuses, and RunRewrites waits for it to
-- close (and for the end of a fight, PE:RunOutOfCombat) and then asks for the reload.
Snap.StunRow = function()
    local o = mod and mod.opts
    if type(o) ~= "table" or not wanted then return end
    if (o.locWrote == 1) == Plan.StunOn() then return end
    pendingRewrites[#pendingRewrites + 1] = { keep = Snap.IsStun, stun = true }
    if PE.debugOn then
        PE:Debug("smallStun", "size: " .. (Plan.StunOn() and ("70% (step " .. Plan.STUN_SIZE .. ") goes into the layout")
            or "put back as the layout held it") .. "; waits for the end of a fight and for Edit Mode to close")
    end
    PE:RunOutOfCombat("ctrlLayout:rewrite", RunRewrites)
end

-- OnChange of a row: rewrites its pieces in our layout.
local function NONE() return false end

local function LayoutRow(key)
    return function()
        local filter = REWRITES[key]
        -- A size change that leaves the frames at the same height (for example 80%
        -- to 100%) rewrites no frame, so moves made in Edit Mode stay; the reload
        -- is still asked for (the pictures and the real bars take the new size).
        if key == "panelSize"
            and Geometry({ panelSize = applied.panelSize }).frameY
                == Geometry({ panelSize = mod.opts.panelSize }).frameY then
            filter = NONE
        end
        RewritePieces(filter, key)
    end
end

---------------------------------------------------------------------------
-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, Part B): the way back to ours, and removing layouts.
--
-- Snap.Back: makes ours the active layout again, with the remembered layout to go back to handed
-- to SwitchOn so it stays the one remembered (as Snap.AsideBack does). byLogin: from the login
-- check (Settle, B1); else from a tap (the "Use the Pocket layout" row, or Start over, B2). As at a login
-- (autoSwitch) a refusal leaves the switch on and the usual chat line follows. With Edit Mode open
-- nothing is written: the login check then waits for the next PLAYER_ENTERING_WORLD or
-- EDIT_MODE_LAYOUTS_UPDATED (answer "wait"), a tap gets the "Close Edit Mode first." line.
--
-- Removing (B4, B5) goes the way the game's own Delete does
-- (Blizzard_EditMode/Shared/EditModeManager.lua:1591-1597, DeleteLayout): the whole list saved
-- without the layout, then C_EditMode.OnLayoutDeleted(index), the index counting the presets
-- (EditModeManagerDocumentation.lua:100-108); several are removed highest index first, from one
-- read of the list (DeleteAllLayouts, 1599-1604). The saved list holds the account layouts before
-- the character ones, so removing the shared layout moves the character's own one index down:
-- what the game then reports as active is not known (see docs/ARCHITECTURE.md, "Unverified API"),
-- so the layout that has to stay active is looked up by name afterwards and made active again if
-- the game reads otherwise (Snap.KeepActive). Only a layout with exactly the name and type given
-- is ever removed. OnLayoutDeleted is not one of the functions the feature needs (Api): where it
-- is missing nothing is removed and the row is not drawn.
---------------------------------------------------------------------------
Snap.TEXT = {
    oldAsk = "Tap again to delete the old shared layout \"Pocket Essentials\". No other layout is touched.",
    oldFailed = "The old shared layout could not be removed. The debug log says why.",
    oldHalf = "The old shared layout was removed from the saved list; reload to finish.",
    forgetFight = "Not in a fight.",
}

Snap.Back = function(byLogin)
    local from = Snap.backFrom
    Snap.backFrom = nil
    if not wanted then return end
    if EditModeOpen() then
        if not byLogin then
            rowNote = TEXT_EDIT_MODE
            mod:RefreshPanel()
            return
        end
        if PE.debugOn and Snap.backWait ~= from then
            PE:Debug("ctrlLayout", "layout: ours was active when last seen, \"" .. tostring(from)
                .. "\" is active now: waiting for Edit Mode to close")
        end
        Snap.backWait = from
        Snap.editSeen = true -- a layout picked before Edit Mode closes is the player's (Snap.Seen)
        pending = true
        StartWaiting()
        return "wait"
    end
    Snap.backWait = nil
    -- The switch back's limit (Snap.NeedsSwitch): counted at a login, forgotten at a tap.
    local char = CharDB()
    if char then char.ctrlBackRuns = byLogin and ((type(char.ctrlBackRuns) == "number" and char.ctrlBackRuns or 0) + 1) or nil end
    if PE.debugOn then
        PE:Debug("ctrlLayout", "layout: " .. (byLogin and "ours was active when last seen" or "the player asked for ours") .. ", \""
            .. tostring(from) .. "\" is active now: switching back")
    end
    local remembered = ThisPrev()
    -- A refusal is handled as at a login (autoSwitch) after a tap too; the login's chat line is
    -- said only at a login (second review of 0.26.0): after a tap the settings window shows the
    -- reload (Snap.tapBack, read by SwitchOn).
    autoSwitch, Snap.tapBack = true, not byLogin
    local ok, back = pcall(SwitchOn, remembered)
    autoSwitch, Snap.tapBack = false, nil
    if ok and back == true then return true end
    -- Refused or failed: the remembered layout stays, and so does the mark (Snap.Seen), so the
    -- next login tries again.
    Snap.keepSeen = true
    SetThisPrev(remembered)
    if PE.debugOn then PE:Debug("ctrlLayout", "layout: the switch back did not finish; it tries again at the next login") end
    if not ok then error(back, 0) end
end

-- The status line while another layout is active: ours by its real name, and where the button is.
-- While a switch to ours waits for its reload (Snap.mineAsked; the row is not drawn) it says so
-- (second review of 0.26.0).
Snap.Another = function()
    if Snap.mineAsked then return "The Pocket layout is switched on. " .. RELOAD_REASON end
    local name = Plan.own and Plan.own.name or Plan.NAME
    return TEXT_ANOTHER .. " Tap Use the Pocket layout to go back to \"" .. tostring(name) .. "\"."
end

-- The "Use the Pocket layout" row (B2): drawn while the layout is on, the login check has run and ours
-- does not read as the active layout. Not drawn while a switch to ours waits for its reload
-- (Snap.mineAsked, from SwitchOn until ours reads as active or another layout is picked in Edit
-- Mode): the game may report that switch only after the reload. Reads only.
Snap.MineShown = function()
    if not wanted or pending or Snap.mineAsked then return false end
    local state = ReadState()
    if not state then return false end
    local index = OursIndex(state)
    return not (index ~= nil and state.active == index)
end

-- A tap on it is the player's consent: out of a fight (the status line says so while it waits),
-- with Edit Mode closed.
Snap.UseMine = function()
    if not wanted then return end
    if EditModeOpen() then
        rowNote = TEXT_EDIT_MODE
        mod:RefreshPanel()
        return
    end
    rowNote = nil
    Snap.mineWaiting = true
    PE:RunOutOfCombat("ctrlLayout:useMine", function()
        Snap.mineWaiting = nil
        if wanted and not IsOursActive() then
            local state = ReadState()
            Snap.backFrom = state and state.current and state.current.name or "another layout"
            Snap.Back(false)
        end
        mod:RefreshPanel()
    end)
    mod:RefreshPanel()
end

-- Removes the saved layouts named in targets ({ { name =, layoutType = }, ... }). active: the
-- index (counting the presets) the list is saved with as the active layout, when the caller has
-- just set one the game may not report yet; nil saves what the game reports before each removal
-- (as Blizzard's own Delete does: the list is saved with the active index as it was, and the game
-- is left to correct it at OnLayoutDeleted; whether it does is not known, so the callers look the
-- layout that has to stay active up by name afterwards, Snap.KeepActive). Returns how many were
-- removed, how many could not be, and how many of the removed ones the game was not told of (the
-- list was saved without the layout and OnLayoutDeleted then failed: the layout is gone, and a
-- reload finishes it). Out of a fight, Edit Mode closed (the callers see to it).
Snap.RemoveSaved = function(targets, active)
    local state, why = ReadState()
    if not state then
        PE:LogError("ctrlLayout", "The layout list could not be read: " .. tostring(why))
        return 0, #targets, 0
    end
    local del = state.api.OnLayoutDeleted
    if type(del) ~= "function" then
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: this game version has no C_EditMode.OnLayoutDeleted; nothing removed") end
        return 0, #targets, 0
    end
    local hits = {}
    for _, t in ipairs(targets) do
        local index = FindSaved(state, t.name, t.layoutType)
        if index then
            hits[#hits + 1] = { index = index, name = t.name }
        elseif PE.debugOn then
            PE:Debug("ctrlLayout", "layout: remove: \"" .. tostring(t.name) .. "\" is not saved; nothing to remove")
        end
    end
    table.sort(hits, function(a, b) return a.index > b.index end)
    local list = {}
    for i, l in ipairs(state.saved) do list[i] = l end
    local removed, failed, untold = 0, 0, 0
    for n, hit in ipairs(hits) do
        if active then
            state.info.activeLayout = active
        elseif n > 1 then
            -- What the game reports as active after the removal before this one.
            local now = ReadState()
            if now and type(now.active) == "number" then state.info.activeLayout = now.active end
        end
        local at = hit.index - state.numPresets
        local layout = table.remove(list, at)
        local ok, err = SaveAll(state, list)
        if not ok then
            table.insert(list, at, layout) -- not saved: the list stays as the game has it
            failed = failed + 1
            PE:LogError("ctrlLayout", err)
            if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: \"" .. tostring(hit.name) .. "\" not removed: " .. tostring(err)) end
        else
            if PE.debugOn then
                PE:Debug("ctrlLayout", "layout: remove: the list saved without \"" .. tostring(hit.name) .. "\" (index " .. hit.index .. ")")
            end
            removed = removed + 1
            ok, err = pcall(del, hit.index)
            if ok then
                if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: \"" .. tostring(hit.name) .. "\" removed, the game told (index " .. hit.index .. ")") end
            else
                untold = untold + 1
                err = "C_EditMode.OnLayoutDeleted failed: " .. tostring(err)
                PE:LogError("ctrlLayout", err)
                if PE.debugOn then
                    PE:Debug("ctrlLayout", "layout: remove: \"" .. tostring(hit.name) .. "\" is gone from the saved list, but the game was not told: "
                        .. err .. "; a reload finishes it")
                end
            end
        end
    end
    return removed, failed, untold
end

-- After a removal: the layout that has to be the active one (a saved one by name and type, or a
-- preset by its id) is looked up in a fresh read and made active if the game reads another.
Snap.KeepActive = function(name, layoutType, preset)
    local state = ReadState()
    if not state then return end
    local index
    if preset ~= nil then index = FindPreset(state, preset) else index = FindSaved(state, name, layoutType) end
    local what = "\"" .. tostring(preset ~= nil and index and state.presets[index].name or name) .. "\""
    if not index then
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: " .. what .. " is not found, so it cannot be kept active") end
        return
    end
    if state.active == index then
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: " .. what .. " is still the active layout, at index " .. index) end
        return
    end
    local ok, err = pcall(state.api.SetActiveLayout, index)
    if not ok then
        PE:LogError("ctrlLayout", "C_EditMode.SetActiveLayout failed: " .. tostring(err))
    elseif PE.debugOn then
        PE:Debug("ctrlLayout", "layout: remove: the game read index " .. tostring(state.active) .. " as active; " .. what
            .. " made active again at index " .. index)
    end
end

-- The row "Remove the old shared layout" (B4): drawn while the character's own layout is the
-- active one, an Account-type layout named "Pocket Essentials" is saved, and the game has
-- OnLayoutDeleted. Reads only.
Snap.OldShown = function()
    if not wanted or pending or not (Plan.own and Plan.own.name) then return false end
    local state, e = ReadState(), Enums()
    if not state or not e or type(state.api.OnLayoutDeleted) ~= "function" then return false end
    local index = OursIndex(state)
    return index ~= nil and state.active == index and FindSaved(state, Plan.NAME, e.layoutType.Account) ~= nil
end

Snap.OldRun = function()
    if not Snap.OldShown() or EditModeOpen() then
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: the old shared layout is not there to remove any more; nothing done") end
        mod:RefreshPanel()
        return
    end
    local e = Enums()
    if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: removing the old shared layout \"" .. Plan.NAME .. "\"") end
    -- The game may report the layouts in the middle of this with an active index that names
    -- nothing: the mark is not turned off by such a look (Snap.Seen clears this once ours reads
    -- as active again).
    Snap.keepSeen = true
    local removed, _, untold = Snap.RemoveSaved({ { name = Plan.NAME, layoutType = e.layoutType.Account } })
    Snap.KeepActive(Plan.own.name, e.layoutType.Character)
    if removed > 0 then
        mod:RequestReload(RELOAD_REASON)
        if untold > 0 then rowNote = Snap.TEXT.oldHalf end -- gone from the list; the reload finishes it
    else
        rowNote = Snap.TEXT.oldFailed
    end
    SyncBars() -- a look in the middle may have put the pieces back
    mod:RefreshPanel()
end

-- Two taps within START_OVER_SECONDS, like Start over.
Snap.OldTap = function()
    local now = Now()
    if (Snap.oldUntil or 0) == 0 or now > Snap.oldUntil then
        Snap.oldUntil = now + START_OVER_SECONDS
        rowNote = nil
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: remove: first tap on Remove the old shared layout") end
        mod:RefreshPanel()
        Snap.ArmEnd() -- the button reads Remove again when the time is up
        return
    end
    Snap.oldUntil = 0
    if EditModeOpen() then
        rowNote = TEXT_EDIT_MODE
        mod:RefreshPanel()
        return
    end
    rowNote = nil
    PE:RunOutOfCombat("ctrlLayout:removeOld", Snap.OldRun)
end

-- B5, the layout half (mod:ForgetLayouts below). finish(ok, text): see there.
Snap.Forget = function(finish)
    if PE:InCombat() then return finish(false, Snap.TEXT.forgetFight) end
    if EditModeOpen() then return finish(false, TEXT_EDIT_MODE) end
    local e = Enums()
    local state, why = ReadState()
    if not e or not state then
        PE:LogError("ctrlLayout", "The layout list could not be read: " .. tostring(why or "the game's enums are missing"))
        return finish(true, "the layout list could not be read; no layout was removed")
    end
    Snap.keepSeen = true -- nothing saved is written here: the mark stays as it is
    local char = CharDB()
    local rec = char and char.ctrlOwn
    local ownName = Plan.own and Plan.own.name or (type(rec) == "table" and rec.name or nil)
    local own = Snap.OwnIndex(state)
    local shared = FindSaved(state, Plan.NAME, e.layoutType.Account)
    -- The layout that has to be the active one afterwards: the Gamepad preset when one of ours is
    -- active now (target), else the one active now (stay), looked up again after the removals,
    -- which move the saved layouts after ours down.
    -- A character stepped aside (PE.charDB.ctrlAside) counts as one on ours (second review of
    -- 0.26.0): a reset starts from the game's gamepad layout.
    local notes, target, stay = {}, nil, nil
    if (own ~= nil and state.active == own) or (shared ~= nil and state.active == shared) or (char and char.ctrlAside) then
        target = GamepadPresetIndex(state)
        local ok, err = false, "the game's Gamepad preset is not found"
        if target then ok, err = pcall(state.api.SetActiveLayout, target) end
        if ok then
            notes[#notes + 1] = "the Gamepad preset made active"
        else
            target = nil
            PE:LogError("ctrlLayout", "C_EditMode.SetActiveLayout failed: " .. tostring(err))
            notes[#notes + 1] = "the Gamepad preset could not be made active"
        end
    else
        notes[#notes + 1] = "ours was not the active layout"
        local cur = state.current
        if type(cur) == "table" then stay = { name = cur.name, layoutType = cur.layoutType, preset = cur.preset } end
    end
    if PE.debugOn then PE:Debug("ctrlLayout", "layout: forget: " .. notes[#notes]) end
    local targets = { { name = Plan.NAME, layoutType = e.layoutType.Account } }
    if type(ownName) == "string" and e.layoutType.Character then
        targets[2] = { name = ownName, layoutType = e.layoutType.Character }
    end
    local removed, failed, untold = Snap.RemoveSaved(targets, target)
    if target then
        Snap.KeepActive(nil, nil, e.preset.Gamepad)
    elseif stay and removed > 0 then
        Snap.KeepActive(stay.name, stay.layoutType, stay.preset)
    end
    notes[#notes + 1] = removed .. (removed == 1 and " layout removed" or " layouts removed")
    if untold > 0 then notes[#notes + 1] = "the game was not told of " .. untold end
    if failed > 0 then notes[#notes + 1] = failed .. " could not be removed" end
    RestoreNow() -- the bars and the screen parts placed for ours go back at once
    mod:RefreshPanel()
    return finish(true, table.concat(notes, ", "))
end

local function RunStartOver()
    if not wanted then return end
    -- 0.26.0 (H2): with Edit Mode open it waits, and runs once Edit Mode is closed.
    if Snap.EditWait("ctrlLayout:startOver", RunStartOver) then return end
    -- 0.26.0: a layout of the character's own that the game did not keep is tried once more at
    -- the next reload (Snap.OwnStart reads the mark at login), which is asked for below.
    local char = CharDB()
    if char then char.ctrlBackRuns = nil end -- the player's own tap: the switch back's limit starts again
    local rec = char and char.ctrlOwn
    local again = type(rec) == "table" and rec.notKept ~= nil
    if again then
        rec.notKept = nil
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: start over: the character's own layout is tried again at the next reload") end
    end
    local rebuilt = Rebuild()
    -- 0.26.0 (B2): with another layout active, ours is made active as well (and made, if it is
    -- not saved); SwitchOn asks for the reload.
    if not IsOursActive() then
        local state = ReadState()
        Snap.backFrom = state and state.current and state.current.name or "another layout"
        Snap.Back(false)
        if again then mod:RequestReload(RELOAD_REASON) end
    elseif rebuilt or again then
        mod:RequestReload(RELOAD_REASON)
    end
end
-- At a login with ours active and built from an older template: rebuilt once from
-- the template (Start over's steps), the reload asked for, and said in chat. A tap on
-- the switch that makes an older layout of ours active rebuilds it there (SwitchOn);
-- one that finds it active already keeps it as it is (until the next login). A failure
-- keeps the old version saved, so the next login tries again.
local function UpdateTemplate(byTap)
    if byTap or SavedTemplate() >= Plan.TEMPLATE or not IsOursActive() then return end
    -- 0.26.0 (H2): with Edit Mode open the rebuild waits until it is closed.
    if Snap.EditWait("ctrlLayout:template", function() if wanted then UpdateTemplate(false) end end) then return end
    if not Rebuild() then return end
    mod:RequestReload(RELOAD_REASON)
    PE:Print(CHAT_UPDATED)
end

-- 0.26.0: once the time for the second tap is up, the settings are drawn again so Start over (or
-- Remove) reads as before at once. One timer for each first tap, nothing that repeats; with the
-- settings closed the redraw does nothing.
Snap.ArmEnd = function()
    mod:After(START_OVER_SECONDS + 0.1, function() mod:RefreshPanel() end)
end

-- 0.30.6 (spec §6): the two taps of "Arrange the screen" and "Back to the built-in spots". A first
-- tap arms its button for Snap.ARM_SECONDS and says what the second does; a second tap in that
-- time does it and reloads (PE:ReloadNow, straight from the tap). In a fight neither arms nor
-- acts. Snap.armed: { which = "arrange" or "reset", untilT = GetTime() }, or nil.
Snap.ARM_SECONDS = 5
Snap.TEXT_ARM = {
    arrange = "Arranging needs one reload: tap again to reload and start.",
    reset = "Tap again to put every piece back.",
    fight = "In a fight: try again when it ends.",
}
Snap.Armed = function(which)
    local a = Snap.armed
    return type(a) == "table" and a.which == which and Now() <= a.untilT
end
-- The first tap: arms `which` and says so; true when this tap was the second one (and disarms).
Snap.SecondTap = function(which)
    if Snap.Armed(which) then
        Snap.armed = nil
        return true
    end
    Snap.armed = { which = which, untilT = Now() + Snap.ARM_SECONDS }
    PE:Print(Snap.TEXT_ARM[which])
    mod:RefreshPanel()
    -- One timer for each first tap, nothing that repeats: the button reads as before once the time is up.
    mod:After(Snap.ARM_SECONDS + 0.1, function() mod:RefreshPanel() end)
    return false
end
-- Both buttons refuse in a fight and with Edit Mode open (the pieces could not be written).
Snap.TapRefused = function()
    if PE:InCombat() then
        Snap.armed = nil
        PE:Print(Snap.TEXT_ARM.fight)
        mod:RefreshPanel()
        return true
    end
    if EditModeOpen() then
        Snap.armed = nil
        rowNote = TEXT_EDIT_MODE
        mod:RefreshPanel()
        return true
    end
    return false
end
-- 0.30.6 (review): `arrange` is each character's own (PE.charDB.ctrlArrangeOn, 0 or 1), so one
-- character's Arrange or Reset never turns arranging on or off for the others (their own moves
-- keep applying). Carried over once: the account's value as 0.30.5 left it is kept in
-- opts.arrangeWas (marked at the first login with this version, never changed after), and a
-- character with no value of its own takes that. For the session the character's value stands in
-- the options' `arrange` too, so every reader of the options (Snap.View, Snap.Carry, Plan.Pending,
-- Snap.ArrangeBack, RewritePieces) sees this character's value without a change of its own; the
-- next login of any character puts its own value there again. Not loaded (no PE.charDB): the
-- options' value stands for the session.
Snap.ArrangeStart = function()
    local opts = mod.opts
    if type(opts) ~= "table" then return end
    if opts.arrangeWas == nil then opts.arrangeWas = opts.arrange == 1 and 1 or 0 end
    local char = CharDB()
    if not char then return end
    if char.ctrlArrangeOn ~= 0 and char.ctrlArrangeOn ~= 1 then
        char.ctrlArrangeOn = opts.arrangeWas == 1 and 1 or 0
        if PE.debugOn then PE:Debug("ctrlLayout", "arrange: this character takes the account's value: " .. char.ctrlArrangeOn) end
    end
    opts.arrange = char.ctrlArrangeOn
    -- The window to open after Arrange's reload (Snap.OpenAfterReload): 1 the tap set it, 2 this
    -- login is its one chance. Still 2 at the next login: it could not open, so it is dropped.
    if char.ctrlArrangeOpen == 2 then
        char.ctrlArrangeOpen = nil
        if PE.debugOn then PE:Debug("ctrlLayout", "arrange: the window could not open after the reload; not tried again") end
    elseif char.ctrlArrangeOpen ~= nil then
        char.ctrlArrangeOpen = 2
    end
end
-- This character's value set: saved for this character and for the session's options.
Snap.SetArrange = function(v)
    mod.opts.arrange = v
    local char = CharDB()
    if char then char.ctrlArrangeOn = v end
end
Snap.TEXT_ARM.failed = "The Screen layout could not be written, so nothing changed. See Settings, Help tab."
-- The second tap of either: `arrange` becomes `value` and the Edit Mode pieces whose offset in our
-- layout is not what it asks for are written (RewritePieces: out of a fight, so now; nothing when
-- none differs). Only the options' `arrange` changes before the write (the plan reads it there;
-- the session's view, Snap.view, is never touched); a write that fails puts it back, changes
-- nothing saved and asks no reload. done(): what is saved once the write went through. Then the reload.
Snap.WriteAndReload = function(value, what, done)
    local old = mod.opts.arrange
    mod.opts.arrange = value
    if #Plan.Pending(mod.opts) > 0 then
        Snap.lastWrite = nil
        local asked = RewritePieces(Snap.ArrangeFilter, "arrange")
        if not (asked and Snap.lastWrite and Snap.lastWrite.ok) then
            mod.opts.arrange = old
            applied.arrange = old
            if PE.debugOn then
                PE:Debug("ctrlLayout", "arrange: " .. what .. ": not written ("
                    .. tostring(Snap.lastWrite and Snap.lastWrite.why or "refused") .. "); nothing changed, no reload")
            end
            if asked then PE:Print(Snap.TEXT_ARM.failed) end
            mod:RefreshPanel()
            return false
        end
    end
    Snap.SetArrange(value)
    if done then done() end
    if PE.debugOn then PE:Debug("ctrlLayout", "arrange: " .. what .. "; reloading") end
    PE:ReloadNow()
    return true
end
Snap.ArrangeTap = function()
    Snap.View()
    if Snap.arrangeOn == true and mod.opts.arrange == 1 then
        Snap.armed = nil
        if PE:InCombat() then PE:Print(Snap.TEXT_ARM.fight) return end
        Snap.ArrangeCall("Open")
        return
    end
    if Snap.TapRefused() or not Snap.SecondTap("arrange") then return end
    Snap.WriteAndReload(1, "switched on, the window opens after the reload", function()
        -- the window opens by itself after the reload (Snap.OpenAfterReload)
        local char = CharDB()
        if char then char.ctrlArrangeOpen = 1 end
    end)
end
-- This character's moves are cleared: its live pieces' (charOffsets) and the Edit Mode pieces' of
-- the layout this session uses (mod.opts.offsets: this character's own layout's, or the shared
-- layout's when this character uses that one, Snap.OwnStart). Other characters' own moves, and
-- their own `arrange`, are kept. Saved as new empty tables once the write went through: the
-- session's view keeps the tables it holds, so nothing on screen moves before the reload.
Snap.ResetTap = function()
    if Snap.TapRefused() or not Snap.SecondTap("reset") then return end
    local removed = 0
    local char = CharDB()
    local store = type(char) == "table" and type(char.ctrlArrange) == "table" and char.ctrlArrange or nil
    for _, t in ipairs({ mod.opts.offsets, store and store.offsets or false }) do
        if type(t) == "table" then for _ in pairs(t) do removed = removed + 1 end end
    end
    Snap.WriteAndReload(0, "back to the built-in spots, " .. removed .. " saved moves removed", function()
        if type(mod.opts.offsets) == "table" then mod.opts.offsets = {} end
        if store and type(store.offsets) == "table" then store.offsets = {} end
        if char then char.ctrlArrangeOpen = nil end
    end)
end
-- After the reload asked for by Arrange's second tap: the move window opens once, by itself.
-- Asked from SyncBars whenever our layout is the active one, before PlaceNow (none of its early
-- returns skips it); once a session. The mark (PE.charDB.ctrlArrangeOpen) is kept until the window
-- really opened: in a fight half a second after the reload it waits for the fight's end, once
-- (PE:RunOutOfCombat); not ready (the bars not placed), it stays and the next login drops it
-- (Snap.ArrangeStart). No chat line when it cannot open.
Snap.OpenAfterReload = function()
    local char = CharDB()
    if Snap.openAsked or not char or char.ctrlArrangeOpen == nil then return end
    Snap.View()
    if Snap.arrangeOn ~= true then
        char.ctrlArrangeOpen = nil -- the reload did not switch it on: nothing to open
        return
    end
    Snap.openAsked = true
    if PE.debugOn then PE:Debug("ctrlLayout", "arrange: the window opens after the reload") end
    local function Try()
        if not wanted or CharDB() ~= char or char.ctrlArrangeOpen == nil then return end
        if Snap.ArrangeCall("IsOpen") == true then char.ctrlArrangeOpen = nil return end
        local ready, why = mod:ArrangeReady()
        if not ready then
            if PE.debugOn then PE:Debug("ctrlLayout", "arrange: the window did not open after the reload: " .. tostring(why)) end
            return
        end
        if Snap.ArrangeCall("Open") == true then char.ctrlArrangeOpen = nil end
    end
    mod:After(0.5, function()
        if PE:InCombat() then
            if PE.debugOn then PE:Debug("ctrlLayout", "arrange: the window opens when the fight ends") end
            PE:RunOutOfCombat("ctrlLayout:arrangeOpen", Try)
        else
            Try()
        end
    end)
end

local function StartOver()
    local now = Now()
    if startOverUntil == 0 or now > startOverUntil then
        startOverUntil = now + START_OVER_SECONDS
        rowNote = nil
        mod:RefreshPanel()
        Snap.ArmEnd() -- the button reads Start over again when the time is up
        return
    end
    startOverUntil = 0
    if EditModeOpen() then
        rowNote = TEXT_EDIT_MODE
        mod:RefreshPanel()
        return
    end
    rowNote = nil
    PE:RunOutOfCombat("ctrlLayout:startOver", RunStartOver)
end

Plan.VISIBILITY = { { value = 0, label = "Always" }, { value = 1, label = "In combat" }, { value = 2, label = "Hidden" } }

-- One setup (0.12.0 spec, "One setup"): the rows that made other arrangements are
-- gone; values older versions saved for them stay in the file, unused.
-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, A3): the Screen layout tab. The batch rows are built
-- in (Batch.lua) and have no row here; four of them stay as settings under a new name, with the
-- same saved key. The rows after "More settings" are drawn only while that row is open
-- (Plan.moreOpen: not saved, closed each time the window opens, OnSettingsOpen below).
-- Gone with the batch: the four headings, the "Turn all" rows, "Buff timer bars" (the buff bars' side:
-- it has no effect while the timers are by side, which is always now; the saved value is left
-- alone), and "Mark a test section" and "Save a snapshot" (PE:MarkSection and mod:Snapshot stay).
local OPTIONS = {}
do
    local ON_OFF = { { value = 0, label = "Off" }, { value = 1, label = "On" } }
    local function More() return Plan.moreOpen == true end
    -- 0.17.0: the slim bars (SlimBars.lua). The tooltip's spot is a piece of
    -- our Edit Mode layout, so a change rewrites that piece (out of a fight) and asks for the
    -- reload; the bars themselves start or stop with that reload (Snap.slimOn).
    OPTIONS[#OPTIONS + 1] = { key = "slim", label = "Slim bars", choices = ON_OFF,
        help = "Thin bars of our own for you, your pet, your target and its target, in place of the game's. Applies after a reload.",
        OnChange = function()
        local ok = RewritePieces(REWRITES.slim, "slim")
        if ok and not Snap.slimTold then
            Snap.slimTold = true
            PE:Print("Slim bars count from the next reload.")
        end
        if ok then Snap.TimersHub() end -- 0.22.0: the game's timers placed for the first time
    end }
    -- 0.19.0: the map's look, Round by default. Square asks Edit Mode for another size and spot,
    -- so a change goes the way the Spell panel size does: the map and the timers are rewritten
    -- in our layout (out of a fight) and the reload is asked for. What MapLook.lua draws (the
    -- mask, the edge, the words) follows the row at once.
    OPTIONS[#OPTIONS + 1] = { key = "mapLook", label = "Map look",
        choices = { { value = 0, label = "Round" }, { value = 1, label = "Square, bigger" } },
        help = "The square map is bigger. The new size applies after a reload.", OnChange = function()
            if not RewritePieces(REWRITES.mapLook, "mapLook") then return end
            if PE.debugOn then
                PE:Debug("ctrlLayout", "map look: the row is now " .. (Plan.MapLook(mod.opts) == 1 and "the square map" or "the round map")
                    .. "; the map's size follows the next reload")
            end
            if wanted then SyncBars() end
        end }
    -- 0.25.0: the map's size. It starts at the look's own size (the default is worked out for the
    -- look at the time) and writes the map and the swing timers, once, when the written size
    -- differs from what the record says.
    OPTIONS[#OPTIONS + 1] = { key = "mapSize", label = "Map size",
        number = { min = Plan.B25.map.min, max = Plan.B25.map.max, step = Plan.B25.map.step, suffix = "%",
            unit = "of normal", default = function(m) return Plan.MapSize(m.opts) or Plan.MapOf(m.opts).size end },
        -- 0.29.0 (spec §3): the second sentence only above the clean range, where the pieces beside
        -- the map stop making room. The saved choice counts here, not the map on screen (that one
        -- follows the reload).
        help = function(m)
            if Plan.MapSize(m.opts) > Plan.CleanMax(m.opts) then return Plan.RELOAD_HELP .. " " .. Plan.MapSizeHelp(m.opts) end
            return Plan.RELOAD_HELP
        end,
        OnChange = function()
            local o = mod.opts
            if type(o) ~= "table" then return end
            local was = type(o.b22Wrote) == "table" and o.b22Wrote.mapSize or 0
            if Snap.WroteNow(o).mapSize ~= was then
                LayoutRow("mapSize")()
            else
                applied.mapSize = o.mapSize
            end
        end }
    OPTIONS[#OPTIONS + 1] = { key = "panelSize", label = "Spell panel size", OnChange = LayoutRow("panelSize"),
        help = "Applies after a reload.",
        number = { min = 80, max = 120, step = 10, default = Plan.PANEL_SIZE_DEFAULT, suffix = "%", unit = "of normal" } }
    -- 0.30.2 (spec 2026-12-20-0.30.2-button-style.md): where the four face buttons' pictures are
    -- drawn. The pictures are built once a session, so a change counts from the next reload.
    OPTIONS[#OPTIONS + 1] = { key = "buttonStyle", label = "Button style",
        choices = { { value = 0, label = "Xbox" }, { value = 1, label = "Switch" } },
        guide = false,
        help = "Switch: for a controller with A on the right and X on top. The spell pictures move to match. Applies after a reload.",
        OnChange = function()
            local now = (type(mod.opts) == "table" and mod.opts.buttonStyle == 1) and 1 or 0
            if PE.debugOn then
                PE:Debug("ctrlLayout", "button style: the row is now " .. (now == 1 and "Switch" or "Xbox")
                    .. (sessionButtons == nil and "; the pictures are not built yet" or "; the pictures follow the next reload"))
            end
            -- Pictures already built this session at the other style: only a reload redraws them.
            if sessionButtons ~= nil and now ~= sessionButtons then mod:RequestReload(RELOAD_REASON) end
        end }
    -- Two of the four rows kept from the batch (their listeners are below).
    OPTIONS[#OPTIONS + 1] = { key = "b25Party", label = "Teammate boxes", choices = ON_OFF,
        help = "Plain boxes for your party in the lower left, in place of the game's party frames. Needs Slim bars.",
        OnChange = function() PE.Batch.Changed("b25Party") end }
    -- 0.35.0: how a teammate's health shows in their box. No reload: the boxes change at once.
    OPTIONS[#OPTIONS + 1] = { key = "teamHealth", label = "Teammate health",
        help = "Top to bottom: a teammate's health empties from the top of the box. Sideways: it empties toward the left, as before.",
        choices = { { value = 0, label = "Top to bottom" }, { value = 1, label = "Sideways" } },
        OnChange = function()
            local team = PE.TeamBoxes
            if type(team) == "table" and type(team["Health"]) == "function" then team["Health"]() end
        end }
    OPTIONS[#OPTIONS + 1] = { key = "b25Quests", label = "Hide the game's quest list", choices = ON_OFF,
        help = "Hides the quest list in the top right. A timed quest still shows its timer there.",
        OnChange = function() PE.Batch.Changed("b25Quests") end }
    -- 0.25.0: which debuffs the target shows. Auto steps back when the game's large timer row is
    -- in use; On moves the large icons one row up, so the game's timers are written again (when
    -- that differs from what was last written).
    OPTIONS[#OPTIONS + 1] = { key = "debuffMode", label = "Your debuffs",
        help = "Debuffs you and your pet put on your target, above its bar. Auto: hidden while the game's Cooldown Manager icons sit there.",
        choices = { { value = 0, label = "Auto" }, { value = 1, label = "On" }, { value = 2, label = "Off" } },
        OnChange = function()
            local o = mod.opts
            if type(o) == "table" then
                local was = type(o.b22Wrote) == "table" and o.b22Wrote.debuffUp or 0
                -- Its own key (final review Minor 5): a refusal in Edit Mode puts the mode
                -- back, never the bigger debuffs.
                if Snap.WroteNow(o).debuffUp ~= was then
                    Snap.TimersRow("debuffMode")
                else
                    Snap.AppliedRow("debuffMode") -- nothing to write: still the value to put back to
                end
            end
            local marks = PE.SlimMarks
            if type(marks) == "table" and type(marks["DebuffMode"]) == "function" then marks["DebuffMode"]() end
        end }
    -- 0.22.0 (spec item 8): the game's timers stand on the slim bars' spots, so without Slim bars
    -- the row places nothing and says so in its name.
    OPTIONS[#OPTIONS + 1] = { key = "b22Timers", label = "Place the game's timers", choices = ON_OFF,
        help = "Moves the game's Cooldown Manager icons and buff timers next to your slim bars.",
        value = function(m) if type(m.opts) == "table" and m.opts.slim ~= 1 then return "Needs Slim bars" end end,
        OnChange = function() PE.Batch.Changed("b22Timers") end }
    -- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §6): the row "Arrange it yourself"
    -- is gone. Its saved key `arrange` stays (what the session began with still decides: Snap.View)
    -- and is set by the two buttons below, each two taps out of a fight; only the second tap
    -- reloads (Snap.ArrangeTap, Snap.ResetTap).
    -- (0.20.0: the row "Arrange: spell wheels" that stood here is gone; the piece is always
    -- in the Arrange window. See Snap.Carry.)
    OPTIONS[#OPTIONS + 1] = { label = "Arrange the screen",
        help = "Opens the window where you move the pieces. The first time it needs one reload: tap twice.",
        button = function() return Snap.Armed("arrange") and "Tap again" or "Arrange" end,
        action = function() Snap.ArrangeTap() end }
    OPTIONS[#OPTIONS + 1] = { label = "Back to the built-in spots",
        help = "Puts every piece you moved back in its own spot, for this character, and reloads. Tap twice.",
        button = function() return Snap.Armed("reset") and "Tap again" or "Reset" end,
        action = function() Snap.ResetTap() end }
    -- 0.26.0 (B2): drawn only while another Edit Mode layout than ours is active.
    OPTIONS[#OPTIONS + 1] = { label = "Use the Pocket layout", button = "Use it", shown = function() return Snap.MineShown() end,
        help = "Switches back to the Pocket Essentials layout while another Edit Mode layout is active.",
        action = function() Snap.UseMine() end }
    OPTIONS[#OPTIONS + 1] = { label = "Rebuild the layout",
        help = "Builds the Pocket Essentials layout again from the start. Changes you made to it in Edit Mode are lost. Tap twice.",
        button = function() return startOverUntil > 0 and Now() <= startOverUntil and "Tap again" or "Start over" end,
        action = function() StartOver() end }
    -- More settings: Show or Hide. `always`: one of its rows (Step aside) also counts while the
    -- layout is Off.
    OPTIONS[#OPTIONS + 1] = { label = "More settings", always = true,
        button = function() return More() and "Hide" or "Show" end,
        action = function() Plan.moreOpen = not More() end }
    -- 0.28.0 (final review finding 3): rows that run on the slim bars say so in their name while
    -- Slim bars is Off, the way "Place the game's timers" does.
    Snap.NeedsSlim = function(m) if type(m) == "table" and type(m.opts) == "table" and m.opts.slim ~= 1 then return "Needs Slim bars" end end
    -- 0.28.0 (spec §2, owner decision 1): your debuffs drawn by the game's aura box, which keeps
    -- them in fights. Off: our own icons as before. First in More settings, the nearest spot to the
    -- "Your debuffs" row above. No reload: the icons switch at once, or after a fight.
    OPTIONS[#OPTIONS + 1] = { key = "gameDebuffs", label = "Debuffs drawn by the game", shown = More,
        help = "On: the game draws your debuffs on the target in the same spot, so they stay in fights. Off: ours, hidden in fights.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsSlim,
        OnChange = function()
            local marks = PE.SlimMarks
            if type(marks) == "table" and type(marks["GameDebuffs"]) == "function" then marks["GameDebuffs"]() end
        end }
    -- 0.28.0 (spec §5, owner decision 4): the target bar's fill turns violet under a fixed 20%
    -- health, also in a fight. Changes no Edit Mode piece: the bar reads its health again at once.
    OPTIONS[#OPTIONS + 1] = { key = "lowTint", label = "Low-health colour", shown = More,
        help = "Your target's bar turns violet once its health is under 20%.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsSlim,
        OnChange = function() Snap.SlimCall("LowTint") end }
    -- 0.20.0: the names on the slim bars (SlimBars.lua). It changes no Edit Mode piece: the
    -- bars read their names again at once, in a session that began with Slim bars On.
    OPTIONS[#OPTIONS + 1] = { key = "slimNames", label = "Names on the bars", shown = More,
        choices = { { value = 1, label = "Whole name" }, { value = 0, label = "First name" } },
        OnChange = function() Snap.SlimCall("SetNames", mod.opts.slimNames) end }
    -- 0.28.0 (spec §5 and §8): a teammate's box is half see-through while they are out of range.
    -- Under "Names on the bars"; it needs the Teammate boxes (row b25Party), which run on Slim bars.
    OPTIONS[#OPTIONS + 1] = { key = "rangeFade", label = "Fade teammates out of range", shown = More,
        help = "A teammate's box dims while they are too far away for your spells.",
        choices = ON_OFF, experimental = true, guide = false,
        value = function(m)
            if not Plan.B25On("b25Party") then return "Needs Teammate boxes" end
            return Snap.NeedsSlim(m)
        end,
        OnChange = function()
            local team = PE.TeamBoxes
            if type(team) == "table" and type(team["RangeFade"]) == "function" then team["RangeFade"]() end
        end }
    -- 0.32.0 (spec 2026-12-28-0.32.0-healer-taps-and-dispel.md, §2): a tap on a teammate's box
    -- targets that player (TeamTaps.lua). No reload: the buttons are made out of a fight, at once or
    -- after it. Snap.NeedsTeam: what such a row says while the Teammate boxes or Slim bars are Off;
    -- Snap.TeamCall: the Sync of one of the files that sit on the boxes, looked up when called.
    Snap.NeedsTeam = function(m)
        if not Plan.B25On("b25Party") then return "Needs Teammate boxes" end
        return Snap.NeedsSlim(m)
    end
    Snap.TeamCall = function(name)
        local other = PE[name]
        if type(other) == "table" and type(other["Sync"]) == "function" then PE:Safe("ctrlLayout", other["Sync"]) end
    end
    OPTIONS[#OPTIONS + 1] = { key = "teamTaps", label = "Tap a teammate to target", shown = More,
        help = "Tap a teammate's box to target that player, also in a fight. Needs Teammate boxes. "
            .. "Switched during a fight, it changes when the fight ends.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsTeam,
        OnChange = function() Snap.TeamCall("TeamTaps") end }
    -- 0.32.0 (§3): what this character can dispel, on the teammate's box (TeamDispel.lua). No
    -- reload: the game's aura boxes are made out of a fight, at once or after it.
    OPTIONS[#OPTIONS + 1] = { key = "teamDispel", label = "Show what you can dispel", shown = More,
        help = "A teammate's box takes the colour of a harmful effect your character can remove "
            .. "(magic blue, curse purple, poison green, disease brown), with a small sign in its corner. Needs Teammate boxes.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsTeam,
        OnChange = function() Snap.TeamCall("TeamDispel") end }
    -- 0.30.0 (spec §8): the health fill of friendly players in their class colour, on our own bars and
    -- boxes only. Changes no Edit Mode piece: the bars read their colour again at once.
    OPTIONS[#OPTIONS + 1] = { key = "classColour", label = "Class colours", shown = More,
        help = "Colours friendly players' health by class on your bars and team boxes.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsSlim,
        OnChange = function() Snap.SlimCall("ClassColour") end }
    -- 0.33.0 (spec 2026-12-29-0.33.0-count-and-combo-max.md, §1): the equipped ammo's or the soul
    -- shards' count under your bar's left end (SlimCount.lua). No reload: a plain frame of ours,
    -- shown at once, in a fight too. A class with no count gets nothing.
    OPTIONS[#OPTIONS + 1] = { key = "ammoCount", label = "Ammo and shard count", shown = More,
        help = "A small box under the left end of your bar shows how much ammo you have, or a warlock's "
            .. "soul shards. It turns red when you run low. Other classes see nothing.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsSlim,
        OnChange = function() Snap.TeamCall("SlimCount") end }
    -- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §3): the pet's buffs and debuffs
    -- drawn by the game's aura box right above the pet bar (SlimMarks.lua). No reload: the box is
    -- made out of a fight, at once or after it.
    OPTIONS[#OPTIONS + 1] = { key = "petBuffs", label = "Pet buffs", shown = More,
        help = "On: up to four of your pet's buffs and debuffs, drawn by the game just above the pet's bar, also in fights.",
        choices = ON_OFF, experimental = true, guide = false, value = Snap.NeedsSlim,
        OnChange = function()
            local marks = PE.SlimMarks
            if type(marks) == "table" and type(marks["PetBuffs"]) == "function" then marks["PetBuffs"]() end
        end }
    -- 0.30.7 (spec 2026-12-22-0.30.7-cleanup-round.md, §1 and §4): the tracked buff icons' size. A
    -- change writes the game's timers and the chat when it differs from what the layout was last
    -- written with (Snap.WroteNow, buffSize), out of a fight, then the reload is asked for.
    OPTIONS[#OPTIONS + 1] = { key = "buffSize", label = "Buff icon size", shown = More,
        choices = { { value = 0, label = "Small" }, { value = 1, label = "Medium" }, { value = 2, label = "Large" } },
        help = "Your tracked buff icons above the pet's bar: Small fits about 7, Medium about 5, Large about 4. "
            .. "Bigger icons move the chat up. The game keeps a place for each buff on its list, so put the "
            .. "buffs you always have first in Cooldown Settings. Applies after a reload.",
        experimental = true, guide = false,
        value = function(m)
            local need = Snap.NeedsSlim(m)
            if need then return need end
            if not Plan.TimersOn() then return "Needs the game's timers" end
        end,
        OnChange = function()
            local o = mod.opts
            if type(o) ~= "table" then return end
            local was = type(o.b22Wrote) == "table" and o.b22Wrote.buffSize or 0
            if Snap.WroteNow(o).buffSize ~= was then
                Snap.TimersRow("buffSize")
            else
                Snap.AppliedRow("buffSize") -- nothing to write: still the value to put back to
            end
        end }
    -- 0.30.8 (spec 2026-12-26-0.30.8-holiday-feedback.md, §2): the status icons' size (Plan.StatusSize).
    -- Our own frames only: nothing of the game's layout is written and no reload is asked for; the
    -- zzz (SlimBars.lua) and the swords and PvP marks (SlimMarks.lua) take it at once, or once a
    -- fight is over.
    OPTIONS[#OPTIONS + 1] = { key = "statusSize", label = "Status icon size", shown = More,
        number = { min = Plan.STATUS_SIZE.min, max = Plan.STATUS_SIZE.max, step = Plan.STATUS_SIZE.step,
            default = Plan.STATUS_SIZE.default, suffix = "%", unit = "of normal" },
        help = "The resting zzz, the crossed swords in a fight and the PvP marks beside the bars. "
            .. "The PvP marks grow as far as there is room. Shows at once; in a fight, when it ends.",
        guide = false, value = Snap.NeedsSlim,
        OnChange = function()
            PE:RunOutOfCombat("ctrlLayout:statusSize", function()
                local slim, marks = PE.SlimBars, PE.SlimMarks
                if type(slim) == "table" and type(slim["Rest"]) == "function" then slim["Rest"]() end
                if type(marks) == "table" and type(marks["StatusSize"]) == "function" then marks["StatusSize"]() end
            end)
        end }
    OPTIONS[#OPTIONS + 1] = { key = "ranged", label = "Ranged timer", shown = More, choices = Plan.VISIBILITY,
        help = "The game's bar that times your next ranged shot. Applies after a reload.", OnChange = LayoutRow("ranged") }
    OPTIONS[#OPTIONS + 1] = { key = "mainHand", label = "Main hand timer", shown = More, choices = Plan.VISIBILITY,
        help = "The game's bar that times your main-hand swings. Applies after a reload.", OnChange = LayoutRow("mainHand") }
    OPTIONS[#OPTIONS + 1] = { key = "offHand", label = "Off hand timer", shown = More, choices = Plan.VISIBILITY,
        help = "The game's bar that times your off-hand swings. Applies after a reload.", OnChange = LayoutRow("offHand") }
    -- 0.30.6 (spec 2026-12-22-0.30.6-walking-npcs-and-buff-row.md, §3): the game's large timer row
    -- shown always or only in fights, through its own Edit Mode setting (Plan.BigCooldowns). Written
    -- like the swing timer rows: out of a fight, Edit Mode closed, then the reload asked for.
    OPTIONS[#OPTIONS + 1] = { key = "bigCooldowns", label = "Big cooldowns", shown = More,
        choices = { { value = 0, label = "Always" }, { value = 1, label = "In fights only" } },
        help = "The game's row of large cooldown icons: shown all the time, or only in fights. Applies after a reload.",
        value = function(m)
            local need = Snap.NeedsSlim(m)
            if need then return need end
            if not Plan.TimersOn() then return "Needs the game's timers" end
        end,
        OnChange = LayoutRow("bigCooldowns") }
    -- 0.16.0: these two change no Edit Mode piece, so no rewrite and no reload: the
    -- screen is placed again (out of a fight) while the layout is on.
    OPTIONS[#OPTIONS + 1] = { key = "hints", label = "Controls reminder", shown = More, choices = ON_OFF,
        help = "The game's box of controller button hints, in the top left corner.",
        OnChange = function()
            hintsTapped = true
            if wanted then SyncBars() end
        end }
    -- 0.25.0: the game's hint box in a raid. It changes no Edit Mode piece: the box and the PE
    -- button are placed again (out of a fight).
    OPTIONS[#OPTIONS + 1] = { key = "raidHints", label = "Controls reminder in a raid", shown = More,
        choices = { { value = 0, label = "Off" }, { value = 1, label = "Under the raid frames" } },
        help = "In a raid, the hint box is hidden (Off) or moves under the raid frames.",
        OnChange = function()
            if Plan.RaidShown(mod:View()) then hintsTapped = true end -- out of a raid nothing changes
            PE:RunOutOfCombat("raid:corner", Snap.RaidCorner)
        end }
    -- With the square map the strip these buttons sit beside is hidden: the row's name then
    -- reads "Map buttons: Round map only" and a tap is only remembered for the round map.
    OPTIONS[#OPTIONS + 1] = { key = "mapButtons", label = "Map buttons", shown = More,
        choices = { { value = 0, label = "Hidden" }, { value = 1, label = "Shown" } },
        help = "The tracking magnifier and the calendar beside the map's place name. Round map only.",
        value = function(m) if Plan.MapLook(m.opts) == 1 then return "Round map only" end end,
        OnChange = function() if wanted and Plan.MapLook(mod.opts) ~= 1 then SyncBars() end end }
    -- 0.24.0: step aside while the game's Gamepad UI is off (Core.lua). `always`: it counts for
    -- every screen part, with the layout Off too.
    OPTIONS[#OPTIONS + 1] = { key = "b24StepAside", label = "Pause without the Gamepad UI", shown = More, always = true,
        help = "While the game's Gamepad UI is off, these pause: Screen layout, Quick Menu, quest icons and arrow, "
            .. "Bigger bag, Bag sorting and Menu background.",
        choices = ON_OFF, OnChange = function() PE.Batch.Changed("b24StepAside") end }
    -- 0.26.0 (B4): drawn only while the character's own layout is active and the shared one is
    -- still saved; two taps.
    OPTIONS[#OPTIONS + 1] = { label = "Remove the old shared layout", shown = function() return More() and Snap.OldShown() end,
        button = function() return (Snap.oldUntil or 0) > 0 and Now() <= Snap.oldUntil and "Tap again" or "Remove" end,
        action = function() Snap.OldTap() end }
    -- The listeners of the kept rows (Batch.lua).
    local batchRows = PE.Batch
    batchRows.Listen("b22Timers", function() Snap.TimersRow("b22Timers") end)
    -- 0.25.0: the timers by side and the game's party frames follow the teammate boxes. A change is
    -- written when the by-side state differs from what our layout was last written with
    -- (opts.b22Wrote.bySide, Snap.WroteNow): a change that leaves the state as it is writes nothing.
    batchRows.Listen("b25Party", function()
        local o = mod.opts
        if type(o) ~= "table" then return end
        local was = type(o.b22Wrote) == "table" and o.b22Wrote or {}
        local now = Snap.WroteNow(o)
        local timersDue = now.bySide ~= (was.bySide or 0) or now.debuffUp ~= (was.debuffUp or 0)
        local wrote = timersDue and (Plan.TimersActive(o) or type(o.b22TimersBefore) == "table")
        if timersDue then
            Snap.TimersRow("b25Party")
        end
        -- 0.25.0 (row b25Party): the game's party frames, when the timers' write above (whose
        -- filter takes them too) did not run: one write either way.
        if now.party ~= (was.party or 0) and not wrote then
            Snap.PartyRow("b25Party")
            wrote = true
        end
        if not wrote then Snap.AppliedRow("b25Party") end
    end)
end

-- This character's check (see the notes above Say). Runs out of combat; waits
-- (and is called again by the next PLAYER_ENTERING_WORLD or
-- EDIT_MODE_LAYOUTS_UPDATED) while Edit Mode's layouts are not known yet.
Settle = function()
    if not pending then
        StopWaiting()
        return
    end
    if not EditModeReady() then
        if PE.debugOn then PE:Debug("ctrlLayout", "waiting for Edit Mode's layouts") end
        return
    end
    if not CharDB() then
        if PE.debugOn then PE:Debug("ctrlLayout", "waiting for this character's saved settings") end
        return
    end
    LogNameOnce()
    Snap.LogActive() -- 0.22.0: before anything is changed
    local byTap = pendingTap
    pending, pendingTap = false, false
    StopWaiting()
    Migrate()
    Snap.OwnResolve() -- 0.22.0 (a layout for each character): the own layout's name, or the shared layout
    if wanted then
        -- 0.22.0: a character with its layout to go back to and the other one of ours active is
        -- switched to this session's one (Snap.NeedsSwitch; false for one that never had the row On).
        -- 0.24.0 (row b24StepAside): a layout put away by a step aside comes back by its own way
        -- (Snap.AsideBack), which keeps the remembered layout (SwitchOn without it would remember
        -- the player's layout active now in place of it).
        Snap.settled = true -- 0.26.0 (B1): from here SyncBars keeps the character's mark (Snap.Seen)
        if ThisPrev() and CharDB().ctrlAside then
            Snap.AsideBack()
        elseif ThisPrev() and not Snap.NeedsSwitch() then
            SyncBars()
            mod:RefreshPanel()
        elseif ThisPrev() and Snap.backFrom then
            -- 0.26.0 (B1): ours was active when last seen and the game came up on another layout.
            if Snap.Back(true) == "wait" then return end -- Edit Mode is open: asked again at the next event
        else
            autoSwitch = not byTap
            local ok, err = pcall(SwitchOn)
            autoSwitch = false
            if not ok then error(err, 0) end
        end
        Snap.seenLogin = nil -- 0.26.0 (B1): the login's look at the mark is used up
        if wanted then UpdateTemplate(byTap) end -- a refused switch-on may have switched it off
        -- Option changes not yet written when the feature went off (after SwitchOn, so ours exists).
        if #pendingRewrites > 0 then PE:RunOutOfCombat("ctrlLayout:rewrite", RunRewrites) end
    elseif ThisPrev() then
        SwitchOff(not byTap)
    end
end

-- The switch is on, but at PLAYER_LOGIN the game did not report its Gamepad UI yet,
-- so Core found the feature blocked and did not start it (a character with no
-- layout remembered is blocked without the Gamepad UI). One more look at the next
-- PLAYER_ENTERING_WORLD, through the core's event list (an off module hears none
-- of its own), then never again this session.
local LATE_KEY = "ctrlLayout:gamepadUI"

local function WatchLateGamepadUI()
    PE:RegisterCoreEvent("PLAYER_ENTERING_WORLD", LATE_KEY, PE:Wrap("ctrlLayout", function()
        PE:UnregisterCoreEvent("PLAYER_ENTERING_WORLD", LATE_KEY)
        if mod:IsEnabled() or not PE:IsModuleSavedOn("ctrlLayout") then return end
        if not PE:GamepadUI() then
            if PE.debugOn then PE:Debug("ctrlLayout", "the Gamepad UI still reads off; not started") end
            return
        end
        if PE.debugOn then PE:Debug("ctrlLayout", "the Gamepad UI reads on now; starting") end
        atLogin = true -- a login, not a tap: a refused switch-on leaves the switch on
        PE:SetModuleEnabled("ctrlLayout", true)
        atLogin = false
    end))
end

local defaults = DeepCopy(Plan.DEFAULTS)
defaults.panelSize = Plan.PANEL_SIZE_DEFAULT
defaults.statusSize = Plan.STATUS_SIZE.default -- 0.30.8 (§2): the row "Status icon size"
defaults.buttonStyle = 0 -- 0.30.2: 0 Xbox, 1 Switch (the row "Button style")
defaults.prev = false -- the 0.11.0 file's single layout to go back to; read once, then false
-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, A1 and A2): of the four settings kept from the batch
-- "Hide the game's quest list" and "Pause without the Gamepad UI" start Off (On, the second
-- would set Quest icons and Bags aside for a touch-only player), the other two On. The other
-- switches are built in and have no saved value any more (Core.lua drops them).
defaults.b25Party, defaults.b25Quests, defaults.b22Timers, defaults.b24StepAside = 1, 0, 1, 0
-- (opts.prevs, 0.11.1's entries by character name, is only read: Migrate. Each
-- character's entry now lives in its own saved file, PE.charDB.ctrlLayoutPrev.)

mod = PE:RegisterModule({
    key = "ctrlLayout",
    label = "Screen layout",
    desc = "Rearranges the screen for a controller: map at the bottom middle, a spell panel each side (hold LT or RT to swap).",
    order = 60,
    statusWhenOff = true,
    defaults = defaults,
    options = OPTIONS,
    -- 0.26.0: More settings is closed each time the settings window opens (Settings.lua).
    OnSettingsOpen = function()
        Plan.moreOpen = false
        Snap.EditClosed() -- 0.26.0 (H2): a job that waited for Edit Mode, if it is closed by now
    end,

    blocked = function()
        -- Once a switch-on has changed this character's layout, never blocked: switching off
        -- must always be possible, and a login where the Gamepad style is not reported yet
        -- must not stop it. The same while an older entry for this character is still unread.
        if mod and type(mod.opts) == "table" and (ThisPrev() or HasOldEntry()) then return nil end
        if not PE:GamepadUI() then return TEXT_NEEDS_GAMEPAD end
        if not Api() or not Presets() or not GamepadBar() then return TEXT_NO_LAYOUTS end
        return nil
    end,

    -- Reads only.
    status = function(m)
        local waitText
        if pending then
            if PE:InCombat() then waitText = TEXT_WAIT_FIGHT elseif not EditModeReady() then waitText = TEXT_WAIT_LAYOUTS end
        elseif wanted and (#pendingRewrites > 0 or Snap.mineWaiting) and PE:InCombat() then
            waitText = TEXT_WAIT_FIGHT -- an option change (or Use the Pocket layout) waiting for the fight to end
        end
        if not m:IsEnabled() then
            local lines = {}
            if note then lines[#lines + 1] = note end
            if waitText then lines[#lines + 1] = waitText end
            lines[#lines + 1] = TEXT_OFF
            return #lines == 1 and TEXT_OFF or lines
        end
        if note then return note end
        if waitText then return waitText end
        if rowNote then return rowNote end
        if startOverUntil > 0 and Now() <= startOverUntil then return TEXT_START_OVER end
        if (Snap.oldUntil or 0) > 0 and Now() <= Snap.oldUntil then return Snap.TEXT.oldAsk end
        if type(m.opts) ~= "table" or not ThisPrev() then return nil end -- still to be done
        local state = ReadState()
        if not state then return nil end
        local index = OursIndex(state)
        if index and state.active == index then
            local lines = { TEXT_USING }
            local why = FaceStatus()
            if why then lines[2] = TEXT_FACE_OFF .. why .. (why:find("[.!]$") and "" or ".") end
            -- 0.17.0: and why the slim bars are off, when their switch is on and they are not.
            why = Snap.SlimCall("Status")
            if type(why) == "string" and why ~= "" then
                lines[#lines + 1] = "Pocket Essentials' slim bars are off: " .. why .. (why:find("[.!]$") and "" or ".")
            end
            -- 0.19.0: the game refused the square mask (MapLook.lua says so in plain words).
            local look = PE.MapLook
            if type(look) == "table" and type(look.Status) == "function" then
                local ok, text = pcall(look.Status, look)
                if ok and type(text) == "string" and text ~= "" then lines[#lines + 1] = text end
            end
            -- 0.19.0: pieces of this session's screen that overlap, with the square map. 0.20.0: with
            -- the round one too (the built-in arrangement does not fit the two largest Spell
            -- panel sizes); only said when the check really finds a pair.
            if type(Snap.view) == "table" then
                local n = 0
                for _, o in ipairs(Plan.Overlaps(Plan.Rects(Snap.view))) do
                    -- As the Arrange window counts them: the rooms kept for the buff boxes are not
                    -- pieces yet (nothing is drawn there).
                    if o.a:sub(-5) ~= " room" and o.b:sub(-5) ~= " room" then n = n + 1 end
                end
                if n > 0 then
                    local count = n .. (n == 1 and " pair of pieces overlaps" or " pairs of pieces overlap")
                    lines[#lines + 1] = (Snap.view.mapLook == 1 and "With the square map " or "") .. count
                        .. ". Arrange the screen shows which, and moves them."
                end
            end
            return #lines == 1 and TEXT_USING or lines
        end
        return Snap.Another()
    end,

    -- At login, on or off. While off this is the module's one piece of work: when a layout is
    -- remembered for this character (it was switched off on another one), Settle puts it back.
    -- With the feature on, OnEnable (right after) does the same check.
    OnLoad = function(self)
        Snap.Screen() -- 0.31.0 (§1): the plan is drawn for the real screen from the start
        Snap.ChatLine() -- 0.31.0 (§2): and for the chat's text size
        if type(self.opts) ~= "table" then return end
        Snap.loginRead = true -- 0.22.0: the first read of the layouts names the one active at login
        Snap.SeenStart() -- 0.26.0 (B1): the character's mark, before anything can write it
        Snap.OwnStart() -- 0.22.0 (a layout for each character): before anything reads the options
        Snap.ownStarted = true -- 0.31.0 (review): from here the layout's record can be read (Snap.ChatLine)
        Snap.ArrangeStart() -- 0.30.6 (review): this character's own `arrange`, before Carry reads it
        -- 0.20.0: values saved for rows that are gone (the "Part: ..." rows) are removed.
        for _, key in ipairs(Plan.GONE) do self.opts[key] = nil end
        Snap.Carry() -- offsets saved for the older built-in arrangement, and the old wheels switch
        -- A Spell panel size that is not one of the five shows and reads as 100%.
        self.opts.panelSize = Plan.PanelSize(self.opts)
        -- 0.30.8: a Status icon size that is not one of the steps shows and draws as 150%.
        self.opts.statusSize = Plan.StatusSize(self.opts)
        Snap.arrangeLogin = self.opts.arrange == 1 -- 0.18.0: the session's value (Snap.View)
        if PE:IsModuleSavedOn("ctrlLayout") then
            -- Blocked at this login only because the game does not report its Gamepad UI
            -- yet: one more try at the next PLAYER_ENTERING_WORLD.
            if not ThisPrev() and not HasOldEntry() and not PE:GamepadUI() then WatchLateGamepadUI() end
            return
        end
        if not ThisPrev() and not HasOldEntry() then return end -- nothing remembered for this character
        Begin()
    end,

    OnEnable = function(self)
        note = nil
        wanted = true
        startOverUntil = 0
        rowNote = nil
        if not atLogin then Snap.loginRead = false end -- 0.22.0: switched on by a tap, not a login
        RememberApplied(self.opts)
        HookRefresh()
        self:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED", SyncBars)
        self:RegisterEvent("PLAYER_ENTERING_WORLD", SyncBars)
        -- 0.31.0 (§1): the screen's size changed in the session (the UI scale, the window).
        Snap.screenTimer = nil
        self:RegisterEvent("UI_SCALE_CHANGED", Snap.ScreenEvent)
        self:RegisterEvent("DISPLAY_SIZE_CHANGED", Snap.ScreenEvent)
        -- Switched on again in the session: the size may have changed while nothing listened.
        if Snap.screenAt then
            Snap.screenEvent = "switched on"
            PE:RunOutOfCombat("ctrlLayout:screen", Snap.ScreenApply)
        end
        if ThisPrev() then
            -- Switched on before on this character (this is a login, or on again before the
            -- switch-off ran): the layouts are left as they are; only the bars are placed.
            SyncBars()
            -- Option changes not yet written when the feature went off.
            if #pendingRewrites > 0 then PE:RunOutOfCombat("ctrlLayout:rewrite", RunRewrites) end
            -- A login whose layout was built from an older template: Settle rebuilds it.
            -- 0.22.0 (a layout for each character): Settle also when this session's layout is the character's
            -- own, or one was made for it before (it may have to be made or made active).
            -- 0.26.0 (B1): and when ours was active when last seen (it may have to be put back).
            -- Without a check to wait for, the mark is kept from here on (Snap.Seen).
            local rec = CharDB() and CharDB().ctrlOwn
            if atLogin and (SavedTemplate() < Plan.TEMPLATE or Plan.own or (type(rec) == "table" and rec.name) or Snap.seenLogin) then
                Begin(false)
            else
                Snap.settled = true
            end
            -- 0.24.0 (row b24StepAside): a step aside put our layout away; it comes back.
            if CharDB() and CharDB().ctrlAside then PE:RunOutOfCombat("ctrlLayout:asideBack", Snap.AsideBack) end
        else
            -- This character's login check, or a switch-on: Settle, once the character's
            -- name and Edit Mode's layouts are known. 0.24.0: the step back (Core) starts the
            -- feature as a login does, so a refusal leaves the saved switch on.
            Begin(not atLogin and not (PE.SteppingBack ~= nil and PE:SteppingBack()))
        end
    end,

    OnDisable = function(self)
        wanted = false
        rowNote = nil
        self:UnregisterEvent("UI_SCALE_CHANGED") -- 0.31.0 (§1)
        self:UnregisterEvent("DISPLAY_SIZE_CHANGED")
        Snap.mineAsked = nil
        StopFace() -- at once, also in a fight: the game's bars show again
        RestoreBars() -- bars placed by any path are always put back
        if not ThisPrev() and not HasOldEntry() then return end -- nothing was changed for this character
        PE:RunOutOfCombat("ctrlLayout:off", function() SwitchOff(false) end)
    end,
})

-- 0.22.0 (a layout for each character): the tab's note under the status lines (Snap.OwnLines; with the row
-- Off the status is exactly what it was).
Snap.statusBase = mod.status
mod.status = function(m) return Snap.OwnLines(Snap.statusBase(m)) end

-- The PE button's default spot (Hub.lua): point, x, y on UIParent while the bars are
-- placed by us, else nil. "Placed" is what SyncBars decides: the switch is on and our layout
-- is the active one. Reads only.
-- size: the button's size in UI units (0.22.0: the spot centres it on its new place while the
-- game's timers are placed; nil means the largest). The session's view gives the plan the
-- session's Slim bars and the side of the timers' bars.
function mod:HubSpot(size)
    if not (wanted and placed) then return nil end
    return Plan.HubSpot(type(Snap.view) == "table" and Snap.view or SessionSize(), size)
end
PE.ControllerLayout = mod

-- 0.28.0 (smallStun, Tweaks.lua): the switch changed. Writes or puts back the stun alert's size
-- in our layout, once; nothing without the Screen layout.
function mod:StunChanged() PE:Safe("ctrlLayout", Snap.StunRow) end
-- Whether the Screen layout is switched on, so the size can be written into it.
function mod:StunUsable() return wanted == true end

-- 0.24.0 (row b24StepAside): called by Core (StepDecide) after a decision that did not step
-- aside: the way back that waited for it (Snap.AsideBack).
function mod:AsideBack()
    PE:RunOutOfCombat("ctrlLayout:asideBack", Snap.AsideBack)
end

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, C2), for the self-checks (Checks.lua). It only reads.
--   on          the feature is on
--   waiting     the login check or a switch-on has not settled yet
--   oursActive  true / false: our layout is the active Edit Mode layout; nil when the layouts
--               do not read
--   placed      the bars are where the addon put them
--   layoutName  the active layout's name (a string), or nil
--   expected    with another layout active (oursActive false) that is so on purpose (second review
--               of 0.26.0), why: "stepped aside", "picked in Edit Mode" (the character's mark is
--               off), "the Gamepad UI is off", "switched back at the last two logins"; else nil
function mod:CheckState()
    return Snap.CheckState()
end
-- 0.31.0 (§1), for the self-check "layout-screen-small" (Checks.lua). It only reads: the size
-- the plan is drawn for (w, h), the size it was built for (builtW, builtH) and what does not
-- fit because of the size (list: Plan.FitAdded for this session's view). nil before the
-- session's view is there.
function mod:ScreenFit()
    local view = Snap.view
    if type(view) ~= "table" then return nil end
    return { w = Plan.SCREEN.w, h = Plan.SCREEN.h, builtW = Plan.SCREEN_BUILT.w, builtH = Plan.SCREEN_BUILT.h,
        list = Plan.FitAdded(view) }
end
Snap.CheckState = function()
    local out = { on = wanted == true, waiting = pending == true or (wanted == true and Snap.settled ~= true), placed = placed == true }
    if not EditModeReady() then return out end
    local state = ReadState()
    if not state then return out end
    local index = OursIndex(state)
    out.oursActive = index ~= nil and state.active == index
    if not out.oursActive then
        local char = CharDB()
        local left = Snap.BackLeft()
        out.expected = (char and char.ctrlAside and "stepped aside") or (char and char.ctrlSeenOurs == false and "picked in Edit Mode")
            or (left == "ui" and "the Gamepad UI is off") or (left == "limit" and "switched back at the last two logins") or nil
    end
    local name = state.current and state.current.name
    if type(name) == "string" and not (issecretvalue ~= nil and issecretvalue(name) == true) then out.layoutName = name end
    return out
end

-- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, B5, the layout half of "Start as a new player"):
-- PE.ControllerLayout:ForgetLayouts(done). Out of a fight and with Edit Mode closed: if a layout
-- of ours is the active one, the game's Gamepad preset is made active (as a switch-off with
-- nothing remembered does); then this character's own "<name> -PE" layout and the shared
-- Account-type "Pocket Essentials" layout are removed, if saved, the way B4 removes one
-- (Snap.RemoveSaved). Every step goes to the debug log. No saved variable is written and nothing is
-- reloaded: the caller does both.
--
-- done(ok, text) is always called, once, before this returns:
--   ok == true   it went through; text says what was done ("the Gamepad preset made active,
--                2 layouts removed"). A layout that could not be removed is named in the log and
--                counted in text, and ok is still true: the caller carries on (a first switch-on
--                finds the layout and rebuilds it).
--   ok == false  refused, nothing was changed: in a fight or with Edit Mode open. text is the
--                line for the player ("Not in a fight.", "Close Edit Mode first.").
function mod:ForgetLayouts(done)
    local finished = false
    local function finish(ok, text)
        if finished then return end
        finished = true
        if PE.debugOn then PE:Debug("ctrlLayout", "layout: forget: " .. (ok and "done: " or "refused: ") .. tostring(text)) end
        if type(done) == "function" then PE:Safe("ctrlLayout", done, ok, text) end
    end
    local ran, err = pcall(Snap.Forget, finish)
    if not ran then
        PE:LogError("ctrlLayout", "Forgetting the layouts failed: " .. tostring(err))
        finish(true, "forgetting the layouts failed part way; see Settings, Help tab")
    end
end

---------------------------------------------------------------------------
-- 0.16.4: the snapshot (spec 2026-11-24-0.16.4-cleanup.md, 7). One tap writes to the debug
-- log, once, where every piece of the layout is: the game's frames it places or moves, our
-- own panels, and the PE button; then each pair of visible pieces that overlap. For a
-- device test: one file then says what a screenshot shows.
--
--   mod:Snapshot()             true when written. With the Debug log off, or in a fight, it
--                              says so in chat and returns false; in a fight it is written
--                              when the fight is over (PE:RunOutOfCombat), since the game
--                              may hide a frame's place in a fight.
--   mod:AddSnapshotSource(fn)  another part's pieces: fn(add) calls add(name, region) for
--                              each (region nil: written as "not found"), or
--                              add(name, region, { skip = true }) for one that is listed but
--                              not checked for overlaps.
--
-- It only reads: each region's own IsVisible, GetLeft, GetBottom, GetWidth, GetHeight,
-- GetEffectiveScale, GetAlpha and GetParent (engine methods:
-- Blizzard_APIDocumentationGenerated/SimpleScriptRegionAPIDocumentation.lua:178, 582,
-- SimpleRegionAPIDocumentation.lua:38). No frame is made, nothing is hooked, nothing ticks.
-- Numbers are UI units from the screen's bottom left (a region's own numbers times its
-- scale over UIParent's), the unit of Edit Mode and of Plan.Rects. A value the game hides
-- is written "<secret>" and that piece is left out of the overlap check.
--
-- The game's frames, by the names their XML gives them (paths under Interface/AddOns/):
-- MinimapCluster and its ZoneTextButton, Minimap (Blizzard_Minimap/Mainline/Minimap.xml:24, 56),
-- ChatFrame1, BuffFrame and DebuffFrame (Blizzard_BuffFrame/BuffFrame.xml:6, 87),
-- ObjectiveTrackerFrame (Blizzard_ObjectiveTracker/Blizzard_ObjectiveTracker.xml:3),
-- MainStatusTrackingBarContainer and SecondaryStatusTrackingBarContainer
-- (Blizzard_StatusTrackingBar/Mainline/StatusTrackingBar.xml:41, 49), PlayerFrame, PetFrame
-- (Blizzard_UnitFrame/Mainline/PetFrame.xml:11), TargetFrame and its totFrame,
-- GameTooltipDefaultContainer (Blizzard_GameTooltip/Mainline/GameTooltip.xml:242),
-- SwingTimerMainHandFrame, SwingTimerOffHandFrame, SwingTimerRangedFrame
-- (Blizzard_SwingTimer/Blizzard_SwingTimer.xml:56, 69, 82), GamepadPersistentInputLegend
-- (Blizzard_Gamepad/UI/PersistentInputLegend/GamepadPersistentInputLegend.xml:38), and on
-- GamepadMainActionBarFrame.PageUnit the four anchors with their bars, LeftClassAction,
-- RightClassAction, LeftInputPrompt, RightInputPrompt and the two shoulder pictures
-- (Blizzard_GamepadActionBars/MainActionBarFrame.xml:18-26, 94-135).
---------------------------------------------------------------------------

-- In a function of its own, not a do block: this far down the file every one of its (nearly
-- 200) top-level locals is in scope, and a block's locals count on top of them.
Snap.Build = function()
    local floor, format = math.floor, string.format
    local SECRET = "<secret>"
    local LINE_ROOM = 150 -- a snapshot line's own text; the log cuts a whole line at 200
    local taken = 0

    -- One of a region's own methods, called: its first answer, SECRET for a hidden one,
    -- nil when the method is missing or raises.
    local function Read(region, method)
        local fn = region[method]
        if type(fn) ~= "function" then return nil end
        local ok, v = pcall(fn, region)
        if not ok then return nil end
        if issecretvalue ~= nil and issecretvalue(v) == true then return SECRET end
        return v
    end

    local function Num(v)
        if v == SECRET then return SECRET end
        if type(v) ~= "number" then return "?" end
        return format("%.1f", v)
    end

    -- The pieces this file knows, in the order written.
    local function BuiltIn(add)
        local SKIP = { skip = true }
        local cluster = type(MinimapCluster) == "table" and MinimapCluster or nil
        add("map", cluster, SKIP) -- the map's whole box: the round map and the strip are listed themselves
        add("round map", Minimap, { with = "map's black disc" })
        add("map title strip", Child(cluster, "ZoneTextButton"))
        add("map's black disc", Snap.disc(), { with = "round map" })
        -- 0.19.0: with the square map, its edge, its words and what the game hangs on the map
        -- (MapLook.lua; nothing while Round).
        local look = Child(PE, "MapLook")
        if look and type(look.SnapshotPieces) == "function" then
            local ok, list = pcall(look.SnapshotPieces, look)
            for _, p in ipairs((ok and type(list) == "table") and list or {}) do add(p[1], p[2], p[3]) end
        end
        add("chat", ChatFrame1)
        -- 0.31.0 (§4): the typing line the game would use, while it is visible, and a chat window out
        -- of the chat's tab row (Chat.lua reads them; nothing when there is neither).
        local chat = Child(PE, "Chat")
        if chat and type(chat.SnapshotPieces) == "function" then
            local ok, list = pcall(chat.SnapshotPieces)
            for _, p in ipairs((ok and type(list) == "table") and list or {}) do add(p[1], p[2], p[3]) end
        end
        add("buffs", BuffFrame)
        add("debuffs", DebuffFrame)
        add("quest tracker", ObjectiveTrackerFrame)
        add("XP bar 1", MainStatusTrackingBarContainer)
        add("XP bar 2", SecondaryStatusTrackingBarContainer)
        add("player", PlayerFrame)
        add("pet", PetFrame)
        local target = type(TargetFrame) == "table" and TargetFrame or nil
        add("target", target)
        add("target of target", Child(target, "totFrame"))
        add("tooltip spot", GameTooltipDefaultContainer, SKIP) -- the box the tooltip is pinned in, not the tooltip
        add("main hand timer", SwingTimerMainHandFrame)
        add("off hand timer", SwingTimerOffHandFrame)
        add("ranged timer", SwingTimerRangedFrame)
        add("hint box", GamepadPersistentInputLegend)
        local pageUnit = Child(GamepadBar(), "PageUnit")
        for _, b in ipairs({ { "main", "TopCenteredAnchor" }, { "LT", "LeftCenteredAnchor" }, { "RT", "RightCenteredAnchor" },
            { "LT+RT", "BottomCenteredAnchor" } }) do
            local anchor = Child(pageUnit, b[2])
            add("bar anchor " .. (b[1] == "LT+RT" and "bottom" or b[1]), anchor, SKIP)
            add("game bar " .. b[1], Child(anchor, "Bar"))
        end
        -- The prompt sits 1 unit into its button by the game's own design (MainActionBarFrame.xml:94-135).
        add("LB+LT button", Child(pageUnit, "LeftClassAction"), { with = "LB+LT prompt" })
        add("LB+LT prompt", Child(pageUnit, "LeftInputPrompt"), { with = "LB+LT button" })
        add("RB+RT button", Child(pageUnit, "RightClassAction"), { with = "RB+RT prompt" })
        add("RB+RT prompt", Child(pageUnit, "RightInputPrompt"), { with = "RB+RT button" })
        add("LB targeting picture", Child(pageUnit, "LeftShoulderBackground"))
        add("RB targeting picture", Child(pageUnit, "RightShoulderBackground"))
        -- Ours: FaceBars.lua's eight panel halves and the two frames under them that take a tap.
        local face = Child(PE, "FaceBars")
        local view, backing = Child(face, "view"), Child(face, "backing")
        for gi, key in ipairs({ "main", "lt", "rt", "both" }) do
            local halves = Child(Child(view, gi), "halves")
            add(key .. " d-pad panel", Child(halves, 1))
            add(key .. " face panel", Child(halves, 2))
        end
        add("tap guard left", Child(backing, 1), SKIP)
        add("tap guard right", Child(backing, 2), SKIP)
        add("PE button", Child(Child(PE, "Hub"), "button"))
    end

    -- Where a region is: { line = text after the name, rect = { l, b, r, t } or nil when it
    -- is hidden, fully see-through, hidden by the game or has no place yet }.
    local function Measure(region, ui)
        local visible = Read(region, "IsVisible")
        local eff = Read(region, "GetEffectiveScale")
        local l, b = Read(region, "GetLeft"), Read(region, "GetBottom")
        local w, h = Read(region, "GetWidth"), Read(region, "GetHeight")
        local alpha, f = 1, region
        for _ = 1, 12 do
            if type(f) ~= "table" then break end
            local a = Read(f, "GetAlpha")
            if a == SECRET then alpha = SECRET break end
            if type(a) == "number" then alpha = alpha * a end
            f = Read(f, "GetParent")
        end
        local k = (type(eff) == "number" and ui > 0) and eff / ui or nil
        local function U(v) return (type(v) == "number" and k) and v * k or v end
        l, b, w, h = U(l), U(b), U(w), U(h)
        local state = (visible == SECRET and SECRET) or (visible == true and "shown") or "hidden"
        local text = state .. " | l=" .. Num(l) .. " b=" .. Num(b) .. " w=" .. Num(w) .. " h=" .. Num(h)
            .. " s=" .. (k and format("%.2f", k) or Num(eff))
        if alpha == SECRET then
            text = text .. " a=" .. SECRET
        elseif alpha < 0.995 then
            text = text .. format(" a=%.2f", alpha)
        end
        local rect
        if visible == true and k and type(l) == "number" and type(b) == "number" and type(w) == "number" and type(h) == "number"
            and w > 0 and h > 0 and type(alpha) == "number" and alpha > 0.005 then
            rect = { l, b, l + w, b + h }
        end
        return text, rect
    end

    -- "label: a b c" in as many lines as LINE_ROOM needs; the later ones say "(more)".
    local function WriteList(label, items)
        local line, first = "", true
        local function Out()
            PE:Debug("snapshot", label .. (first and ": " or " (more): ") .. line)
            line, first = "", false
        end
        for _, item in ipairs(items) do
            if line ~= "" and #line + #item + 1 > LINE_ROOM then Out() end
            line = line == "" and item or (line .. " " .. item)
        end
        if line ~= "" or first then Out() end
    end

    -- Every piece, measured: the list (see mod:SnapshotPieces) and how many were not found.
    -- say(text), when given, gets one "piece: ..." line for each.
    local function Collect(ui, say)
        local pieces, missing = {}, 0
        local function add(name, region, flags)
            name = tostring(name)
            if type(region) ~= "table" then
                missing = missing + 1
                if say then say("piece: " .. name .. " | not found") end
                return
            end
            local ok, text, rect = pcall(Measure, region, ui)
            if not ok then
                if say then say("piece: " .. name .. " | not readable") end
                return
            end
            if say then say("piece: " .. name .. " | " .. text) end
            flags = type(flags) == "table" and flags or nil
            pieces[#pieces + 1] = { name = name, rect = (not (flags and flags.skip)) and rect or nil, with = flags and flags.with }
        end
        BuiltIn(add)
        for i, source in ipairs(Snap.sources) do
            local ok, err = pcall(source, add)
            if not ok and say then say("source " .. i .. " failed: " .. tostring(err)) end
        end
        return pieces, missing
    end

    -- The pairs of pieces whose rects overlap: { { a =, b =, w =, h = }, ... }, a before b by
    -- name, in the list's order. Two pieces that belong together (`with`) are not a pair.
    Snap.PiecePairs = function(pieces)
        local out = {}
        for i = 1, #pieces do
            local a = pieces[i]
            for j = i + 1, #pieces do
                local b = pieces[j]
                if a.rect and b.rect and a.with ~= b.name and b.with ~= a.name then
                    local w = math.min(a.rect[3], b.rect[3]) - math.max(a.rect[1], b.rect[1])
                    local h = math.min(a.rect[4], b.rect[4]) - math.max(a.rect[2], b.rect[2])
                    if w > 0.05 and h > 0.05 then
                        local first, second = a.name, b.name
                        if second < first then first, second = second, first end
                        out[#out + 1] = { a = first, b = second, w = w, h = h }
                    end
                end
            end
        end
        return out
    end

    local function Write(quiet)
        taken = taken + 1
        local n = taken
        PE:Debug("snapshot", "==== snapshot " .. n .. " ==== section " .. PE:Section())
        local ui = UIParent:GetEffectiveScale()
        PE:Debug("snapshot", format("screen %dx%d, UI scale %.2f", floor(UIParent:GetWidth() + 0.5),
            floor(UIParent:GetHeight() + 0.5), ui))
        local state, why = ReadState()
        if state and state.current then
            local index = OursIndex(state)
            PE:Debug("snapshot", 'Edit Mode layout "' .. PE.Plain(state.current.name) .. '" (ours: '
                .. ((index ~= nil and state.active == index) and "yes" or "no") .. ")")
        else
            PE:Debug("snapshot", "Edit Mode layout: not readable (" .. tostring(why or "no active layout") .. ")")
        end
        local items = {}
        for _, m in ipairs(PE.moduleList) do items[#items + 1] = m.key .. "=" .. tostring(PE:GetModuleState(m.key)) end
        WriteList("features", items)
        items = {}
        -- 0.22.0: the account's options themselves (with a layout for each character, mod.opts has no
        -- fields of its own for `pairs` to list: Snap.OwnStart).
        local opts = (type(Snap.real) == "table" and Snap.real) or (type(mod.opts) == "table" and mod.opts) or {}
        local keys = {}
        for k, v in pairs(opts) do
            if type(k) == "string" and (type(v) == "number" or type(v) == "string" or type(v) == "boolean") then keys[#keys + 1] = k end
        end
        sort(keys)
        for _, k in ipairs(keys) do items[#items + 1] = k .. "=" .. PE.Plain(opts[k]) end
        WriteList("options", items)

        local pieces, missing = Collect(ui, function(text) PE:Debug("snapshot", text) end)
        local pairsFound = Snap.PiecePairs(pieces)
        for _, o in ipairs(pairsFound) do
            PE:Debug("snapshot", format("overlap: %s + %s | %.1f x %.1f units (%d x %d px)", o.a, o.b, o.w, o.h,
                floor(o.w * ui + 0.5), floor(o.h * ui + 0.5)))
        end
        local overlaps = #pairsFound
        PE:Debug("snapshot", "==== snapshot " .. n .. " end ==== " .. (#pieces + missing) .. " pieces, " .. missing
            .. " not found, " .. overlaps .. (overlaps == 1 and " overlap" or " overlaps"))
        if not quiet then PE:Print("Snapshot " .. n .. " saved to the debug log.") end
        return true
    end

    -- quiet (0.26.0, PE:Flag): without the "saved" chat line, the flag says its own.
    Snap.Take = function(quiet)
        if not PE.debugOn then
            PE:Print(PE.TEXT_DEBUG_FIRST)
            return false
        end
        if PE:InCombat() then
            PE:Print("In a fight: the snapshot is saved when the fight is over.")
            PE:RunOutOfCombat("ctrlLayout:snapshot", function()
                if PE.debugOn then PE:Safe("ctrlLayout", Write, quiet) end
            end)
            return false
        end
        return (PE:Safe("ctrlLayout", Write, quiet)) == true
    end

    function mod:Snapshot(quiet)
        return Snap.Take(quiet == true)
    end

    -- 0.26.0 (spec 2026-12-14-0.26.0-cleanup.md, C2), for the self-checks (Checks.lua): the
    -- snapshot's pieces as they are now, nothing written. { w =, h = (the screen, UI units),
    -- pieces = { { name =, rect = { l, b, r, t } or nil, with = }, ... } }: rect is nil for a
    -- piece that is hidden, see-through, hidden by the game or only listed (as in the snapshot).
    -- nil when the screen's size does not read. It only reads, as the snapshot does.
    function mod:SnapshotPieces()
        local ui, w, h = Read(UIParent, "GetEffectiveScale"), Read(UIParent, "GetWidth"), Read(UIParent, "GetHeight")
        if type(ui) ~= "number" or type(w) ~= "number" or type(h) ~= "number" or ui <= 0 then return nil end
        return { w = w, h = h, pieces = (Collect(ui, nil)) }
    end

    -- The same, as the pairs of visible pieces that overlap (Snap.PiecePairs).
    function mod:SnapshotOverlaps(list)
        return Snap.PiecePairs(type(list) == "table" and list or {})
    end

    function mod:AddSnapshotSource(fn)
        if type(fn) == "function" then Snap.sources[#Snap.sources + 1] = fn end
    end
end
Snap.Build()

---------------------------------------------------------------------------
-- 0.18.0: what Arrange.lua asks of this file (spec 2026-11-24-0.18.0-arrange.md). In a
-- function, for the same reason as the snapshot.
--   mod:View()           the session's options table for the plan (Snap.View)
--   mod:ArrangeReady()   true while the session began with the switch On, the layout is on
--                        and its bars are placed; else false and why
--   mod:ArrangePlace()   the live pieces placed again from the plan, with the calls every
--                        placement makes (PlaceNow); "placed", or "held" in a fight (they
--                        are placed when it ends)
--   mod:ArrangeApply()   the Edit Mode pieces whose offset is not in our layout yet, written
--                        once (RewritePieces, the option rows' path), then one reload asked
--                        for. Returns true and how many pieces were written (a third answer
--                        "held": in a fight, they are written when it ends), or false and
--                        why (Edit Mode is open, or the write itself failed).
---------------------------------------------------------------------------
Snap.ArrangeBuild = function()
    function mod:View()
        return Snap.View()
    end

    function mod:ArrangeReady()
        Snap.View()
        if Snap.arrangeOn ~= true then return false, "arranging was off when this session began" end
        if mod.opts.arrange ~= 1 then return false, "arranging is off from the next reload" end
        if not wanted then return false, "the Screen layout is off" end
        if not placed then return false, "the Screen layout is not placed (another Edit Mode layout is active?)" end
        return true
    end

    function mod:ArrangePlace()
        local held = PE:InCombat()
        SyncBars()
        return held and "held" or "placed"
    end

    function mod:ArrangeApply()
        local waiting = #Plan.Pending(mod.opts)
        if waiting == 0 then return true, 0 end
        Snap.lastWrite = nil
        if not RewritePieces(Snap.ArrangeFilter, nil) then return false, TEXT_EDIT_MODE end
        local result = Snap.lastWrite
        if result == nil then return true, waiting, "held" end -- in a fight: written when it ends
        if not result.ok then return false, result.why end
        return true, waiting
    end
end
Snap.ArrangeBuild()

-- From here on a switch-on is a tap, except the late one below.
PE:OnLogin(function() atLogin = false end)
