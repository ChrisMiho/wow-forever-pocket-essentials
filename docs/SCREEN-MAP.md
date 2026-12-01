# Screen map: where every piece sits

One page for where things are on the playing screen, who draws each one, and which areas are
kept free. Read it before moving or adding a piece. **A change that moves, adds or removes a
piece updates this page in the same change** (the note beside `Plan.BASE_2` in
`addons/PocketEssentials/ControllerLayout.lua` says the same).

- Written 2026-11-27 for addon 0.22.0, updated 2026-11-30 for 0.23.0 and 0.24.0, built-in
  arrangement 2 (`Plan.ARRANGEMENT`). With every 0.22.0, 0.23.0 and 0.24.0 row Off the tables are
  0.21.0's. A piece or spot marked "while its 0.22.0 row is On" (or 0.23.0, 0.24.0) exists only
  then; every row is Off until the player turns it on (Controller tab, the "0.22.0", "0.23.0" and
  "0.24.0" headings) and none is device-tested yet.
- The numbers in "Pieces the plan places" are not typed by hand: they are what
  `PE.LayoutPlan.Rects(options)` returns under the offline harness (`tests/lib/fakeclient.lua`)
  with the owner's switches (Slim bars, Map look Square, Map buttons, hints, Spell panel size 100%,
  Arrange it yourself On), once with the 0.22.0 rows Off and once with them On. The 0.23.0 rows'
  numbers (the timers' new spots, the PE button, the real bars at 100 up and the zzz) come from
  the same function with every 0.22.0 and 0.23.0 row On, and the bars' tap guards from
  `FaceBars.lua` (`BackingRects`) under the same harness. If this page and that function disagree,
  the function is right and this page is out of date.
- Rows marked "measured" were read off a device screenshot and are good to a few units only.

## The mockup page

There is one mockup page for the playing screen, and new screens are added to it, never to a
new page: https://claude.ai/artifact/B6emNUJNYkzyeQPghzaMAH (a private Design canvas on the
owner's account; its source files are not in this repo). Each screen is 1280 by 720, so a
number on this page times 0.9375 is a pixel there. The owner decides layout changes on that
page before any spec is written.

| Screen on the page | What it shows | State |
|---|---|---|
| Option 1: map stays bottom middle | The playing screen as first designed (2026-11-24) | Built, 0.16.0 to 0.21.0 (0.19.0 to 0.21.0 reported working) |
| Option 2: map in the top corner | The same with the map top right | Wanted later |
| Timers: icons bottom left, bars on the right | The Cooldown Manager placed, bars by the target (`#artboard-Timers`) | Approved 2026-11-27; built in 0.22.0 as the row "Buff timer bars: Right, by the target", not yet tested |
| Timers: bars on the left, by your name | The same with the bars above your slim bars and the chat ending higher (`#artboard-TimersLeft`) | Built in 0.22.0 (row "Place the game's timers", the default side), redone in 0.23.0 (the next screens), not yet tested. Drawn at the game's real sizes: icons and bars at Icon Size 80%, bar width 100%, one row of six large icons and seven small ones, the tracked buff icons beside the bars, room kept above for a second row of large ones |
| Direction marks on the spell pictures | Today's mark and two options, at true size and three times larger (`#artboard-Marks`) | Option A picked 2026-11-27; built in 0.22.0 (row "Bigger direction marks") and taken out in 0.23.0, where the same row is now "Round and square pictures" (next two screens). It was built with squares: five touching squares in a cross for the D-pad, four separate square dots for the face buttons, the pressed part gold, 24 units |
| Target menu: opens above the tooltip corner | The bottom right quarter of the screen: where the target's menu opens today (over the tooltip) and where it is proposed (the same right edge, one menu height higher) (`#artboard-TargetMenu`) | Approved 2026-11-27; built in 0.22.0 (row "Target menu above the tooltip", needs Slim bars On), not yet tested. The lift of 174 comes from this mockup |
| 0.23.0 proposal: buff icons above your bars, timer bars on the right, zzz | After the owner's 0.22.0 test: the tracked buff icons as a row right above the player's slim bars, the buff timer bars on the right by default, the chat at its normal height, a "zzz" resting mark past the player bar's inner end (`#artboard-Timers23`) | Built in 0.23.0 (the timers redone, the resting zzz), not yet tested |
| 0.23.0: direction marks over spell art | After the owner's 0.22.0 test ("completely covering up the icon of the spell"): today's 0.22.0 mark (24 units, dark square at 85%) beside A (the same shapes at 15 units, dark square at 60%), B (15 units, no dark square, each part on a black edge one unit wide) and C (one gold piece on the picture's own side: a strip for the D-pad, a dot for a face button), over painted multi-coloured pictures, at true size and three times larger (`#artboard-Marks23`) | B liked best 2026-11-30 ("the black outline really helps distinguish the shape"), but its gold part was hard to see; see the next screen |
| 0.23.0: option B, ways to make your button's part stand out | B as drawn beside B1 (the lit part white, the rest dark grey #6b6b66), B2 (the lit part bright blue #3fe6ff, the rest dark grey) and B3 (as B1, the lit part also bigger: the d-pad arm 6 by 7 not 5 by 5, the face dot 6 not 4, the other face dots 3; 19 units with the edges) (`#artboard-Marks23B`) | Set aside 2026-11-30: the owner chose the game's own shapes instead (next screen) |
| 0.23.0: the game's own shapes | Every picture square with the small mark (before 0.22.0, and with the row Off) beside the proposal: D-pad pictures square, face button pictures round, no mark on any picture, the cooldown sweep and glow taking the round shape (`#artboard-Shapes23`). From the game's "left square, right circle" style (`Blizzard_GamepadActionBars/ActionBarStyles.lua:10, 220, 233`; the round mask atlas "CircleMask" at `ActionBarButton.xml:18`; `SetShapeToCircle` at `ActionBarButton.lua:235-255`; the folder loads for camelot) | Drawn 2026-11-30 after the owner: "lets scrap the overlay button icon for now ... the buttons circles or squares to differentiate between the sides ... lets steal that". Approved 2026-11-30 ("this looks soooo much better"); built in 0.23.0 (row "Round and square pictures"), not yet tested |
| 0.23.0: the shapes while a trigger is held | The four states of the spell panels (nothing held, LT, RT, LT and RT) with each picture's shape, from `FaceBars.lua:136-155`: the shape follows the buttons, so holding LT gives the left side a square panel (LT d-pad, outer left) and a round one (LT face buttons, inner left), and holding RT gives the right side a square one (RT d-pad, inner right) and a round one (RT face buttons, outer right) (`#artboard-ShapesStates23`) | Drawn 2026-11-30 after the owner: "when the triggers are clicked, the left or right side should morph into both, requiring both sets of buttons"; in the 0.23.0 spec, item 6. Approved 2026-11-30 ("this mock up is perfect"); built in 0.23.0, not yet tested |
| 0.24.0: what the slim bars lost | The marks the game's own unit frames show and the slim bars hid, drawn on the slim bars: combo points past the target bar's inner end, pet happiness past the pet bar's, the aggro and kind edges, the PvP circles, the raid marker and quest-boss mark past the target bar's outer end, the cast bar's icon and shield, the pet's power strip, a shaman's totems in the pet's row, the in-combat swords on the zzz's spot, the druid mana strip and your debuffs above the target bar (`Ornaments24`) | "All of these mock ups look great" (2026-11-30); built in 0.24.0 (rows "Combo points" to "Your debuffs on the target"), not yet tested. Where the build differs (the edges inside the bars, a thicker edge in place of the wings, the target's PvP circle level with the cast bar), the 0.24.0 table below and the spec's "As built" say so |

Since 2026-11-30 every playing-screen mockup (Option 1, Option 2, both Timers screens and both 0.23.0 proposals) draws the face button pictures round and the D-pad pictures square, as the approved shapes have them. Those screens show the state with nothing held; the trigger states are on `#artboard-ShapesStates23`; the spots and sizes on those screens did not change.

To add or change a screen: read the page's `project/canvas.json` and the screen's file with the
Artifact tool, edit the copies, and publish back to the same link.

## Units

- UI units on a 1365.3 by 768 screen (the size the handheld reports, UI scale 1).
- **Left** and **top** are counted from the screen's top left corner, so a piece at left 10,
  top 20 starts 10 from the left edge and 20 down.
- A 1920 by 1080 screenshot has 1.406 pixels per unit. The 1280 by 720 mockups have 0.9375.
- The code counts differently (x from the screen's centre, y up from the bottom edge). To
  convert: x = left - 682.7, up = 768 - top - height.

## The setup this describes

The owner's, from the saved file of 2026-11-27: Controller layout on, Slim bars on, Map look
Square, Map buttons Shown, Controls reminder On, Spell panel size 100%, Arrange it yourself on,
all three swing timers "In combat". Other switch settings move things (the round map, the
game's unit frames instead of slim bars, larger spell panels); `Plan.Rects` gives those.

## Pieces the plan places

"Layout" means the game places it from our Edit Mode layout "Pocket Essentials" (moved by
rewriting the layout, then a reload). "Addon" means the addon draws or places it itself.

| Piece | Left | Top | Width | Height | Placed by | In Arrange |
|---|---|---|---|---|---|---|
| XP bars | 384.7 | 2 | 596 | 34 | Layout | Yes |
| Controls reminder (the game's input hints box) | 5 | 5 | 200 | 100 | The game; not moved | No |
| Buffs and debuffs (the area; it fills from the right) | 635.3 | 36 | 455 | 88 | Layout | Yes |
| Quest list (taken at its least height) | 1100.3 | 5 | 260 | 400 | Layout | Yes |
| Chat | 17 | 353 | 450 | 170 | Layout | Yes |
| Swing timer, Ranged | 601.5 | 520 | 170.4 | 12 | Layout | Yes, as one piece |
| Swing timer, Off Hand | 601.5 | 534 | 170.4 | 12 | Layout | with the above |
| Swing timer, Main Hand | 601.5 | 548 | 170.4 | 12 | Layout | with the above |
| Map (square, with its edge) | 582.7 | 564 | 200 | 200 | Layout, MapLook.lua | Yes |
| LB+LT and RB+RT buttons | 525.7 and 801.7 | 561 | 38 | 38 | Layout (the game's bars) | Yes, "Spell wheels", up and down only |
| LB+LT and RB+RT prompts | 508.7 and 784.7 | 598 | 72 | 24 | with the buttons | with the buttons |
| LB and RB targeting pictures | 542.7 and 786.7 | 637 | 36 | 32 | Addon | Yes, mirrored pair |
| Slim bar, you | 166.7 | 615 | 280 | 28 | Addon (SlimBars.lua) | Yes, with the pet bar |
| Slim bar, pet | 166.7 | 595 | 136 | 17 | Addon | with the above |
| Slim bar, target | 918.7 | 615 | 280 | 28 | Addon | Yes, with the three below |
| Slim bar, target of target | 1062.7 | 595 | 136 | 17 | Addon | with the above |
| Cast bar (the target's) | 918.7 | 645 | 280 | 12 | Addon | with the above |
| Spell panel, outer left | 299.7 | 669 | 134 | 98 | Addon (FaceBars.lua) | Yes, mirrored pair |
| Spell panel, inner left | 445.7 | 669 | 134 | 98 | Addon | Yes, mirrored pair |
| Spell panel, inner right | 785.7 | 669 | 134 | 98 | Addon | with inner left |
| Spell panel, outer right | 931.7 | 669 | 134 | 98 | Addon | with outer left |
| Tooltip (taken at 200 by 100; it grows up and left from its bottom right corner) | 1155.3 | 658 | 200 | 100 | Layout | Yes |
| PE button (round), default spot | 10 | 529.2 | 76.8 | 76.8 | Addon (Hub.lua) | No; it is in the "Move" window |

Pieces and spots that exist or change only **while their 0.22.0 row is On** (the same numbers,
from `Plan.Rects` with the owner's switches and that row On; none tested on a device). The
timers' spots are 0.23.0's (spec item 4); with the timers placed the chat keeps its spot in the
main table on both sides (0.22.0 raised it 43 for the bars on the left):

| Piece | Left | Top | Width | Height | Placed by | In Arrange |
|---|---|---|---|---|---|---|
| Timer icons, large (the game's Cooldown Manager, "Place the game's timers", needs Slim bars) | 41 | 693 | 250 | 40 | Layout; icons 80%, six to a row | Yes, while the row is On |
| Room kept above the large icons (a seventh and more start a second row there) | 41 | 653 | 250 | 40 | Kept free | No |
| Timer icons, small | 111 | 736 | 180 | 24 | Layout | Yes, while the row is On |
| Timer bars, bars on the left ("Buff timer bars: Left, at the wall", the default side; 0.23.0) | 9 | 561 | 149.6 | 82 | Layout; at the left wall, 9 in, the lowest bar level with the player bar, growing up beside the pet bar and the player bar; width 85% (stored as 35) | Yes, while the row is On |
| Timer bars, bars on the right ("Buff timer bars: Right, by the target"); the large and small icons stay where they are | 918.7 | 505 | 176 | 82 | Layout; width 100% (stored as 50) | Yes, while the row is On |
| Tracked buff icons, with either side (0.23.0) | 166.7 | 535 | 180 | 32 | Layout; a row right above the player's slim bars, from the player bar's left end, growing right (room kept for five; the game keeps a place for every tracked buff, so the order in its Cooldown Manager decides where each shows) | Yes, while the row is On |
| PE button, with the timers placed, with either side (0.23.0; the player's own moved spot is cleared once, while Controller layout is on and placed, and comes back when the timers are no longer placed) | 17 | 201 | 76.8 | 76.8 | Addon (Hub.lua); under the game's input hints box at its tallest (520 by 188 at 5, 5, while LB or RB is held), 8 under it. At Spell panel size 120% the largest button stands on the chat's top instead, 199.2 down | No |
| Your cast bar (the game's own; row "Arrange: cast bar and focus frame" On) | 578.7 | 425 | 208 | 11 | Layout, at the Gamepad preset's spot | Yes, while the row is On |
| Focus frame (the game's own, small size; the same row) | 1068.7 | 377 | 174 | 75 | Layout, at the Gamepad preset's spot | Yes, while the row is On; it overlaps the lower quest list as before; with "Target menu above the tooltip" On too, the lifted target frame and its tap guard cover its lowest 14 |
| The game's target frame, invisible with Slim bars On, 174 higher so its menu opens above the tooltip ("Target menu above the tooltip"; not in `Plan.Rects`, numbers at 100% from its spot, x 395 and y 230, and its 232 by 100) | 1077.7 | 438 | 232 | 100 | Layout (piece written from BOTTOMLEFT y 56 to 230); its tap guard moves with it | No |

With "Large spell panels, whole" On, Spell panel size 110% and 120% change as follows (still at
100%: nothing moves). The four diamonds rise by what they were short of the screen's bottom edge
(4.9 at 110%, 9.8 at 120%), so the lowest button ends 1 above the edge; the LB and RB pictures rise
by the same amount; at 120% the slim bars, the cast bar and the boxes rooms rise 9.6 so the cast
bar stays at least 2 above the diamonds' tops, and the game's timers that stand on them (with
"Place the game's timers" On) rise with them. The timer icon rows end further left at 110% and
120% so they stay clear of the outer spell panels (right edge 264 and 238, not 291).

Pieces that exist only **while a 0.23.0 row is On** (none tested on a device):

| Piece | Left | Top | Width | Height | Placed by | In Arrange |
|---|---|---|---|---|---|---|
| Resting zzz (row "Resting zzz"; needs Slim bars): just past the player bar's inner end, level with the bar, in the resting yellow; shown only while resting. It is inside the screen and clear of every piece after modest Arrange moves; a large move of the player bar can put it on the LB+LT prompt, and Arrange warns | past the player bar's inner end | level with the bar | one line of text | one line | Addon | Moves with the player bar |
| The four real action bars, invisible, with "Spell wheels inside the screen" On: main and LT at x -170, RT and LT+RT at x +170, all four 100 up, at the same scale, whatever Arrange does (`Plan.RealBarRects` with the row Off follows the spell pictures: 71 and 29 up) | -170 and +170 from the screen's middle | 100 up | the bars' own | the bars' own | Addon (PageUnit's anchors) | No |
| Their tap guards, one for each side, covering the bars' rectangles grown by 4 on every side (a pressed face button reaches 1 at bar scale past the bar; the left one also 4 times the scale wider on the left, for the d-pad's left button); the panel guard no longer stretches to take the bars in. At 100%: -238.8 to -103.6 and 101.2 to 236.4 across, 75.6 to 124.4 up | the bars' rectangles, 4 more each way | | | | Addon (`FaceBars.lua`) | No |

The game's page marker (`PageTracker`) is visible and follows the main bar, so with the wheels row
On it stands about 29 higher, near the LB+LT prompt. Unverified: with the zzz and Slim bars On too
it lies on about 13 by 18 of the zzz while LB or RB is held (marker about 100 by 40, 135 to 175
up; zzz 125 to 153 up, at 100%; `ActionBarTemplates.xml:639-642`). It is not in the plan's
rectangles; TESTING 38 step 6 asks. The PE button can also cover the chat's General tab at Spell
panel size 110% and 120% (the chat tabs, about 24 to 32 tall over the chat, are not in the plan's
rectangles; TESTING 38 step 7 asks). With "Round and square pictures" On no piece
moves; the face button pictures are round, the D-pad pictures square and no mark shows. The
timers' spots (above) were rewritten in 0.23.0 and the PE button now stands under the hints box.

Pieces that exist only **while a 0.24.0 row is On** (spec `2026-11-30-0.24.0-batch.md`, items 2
to 12; none tested on a device). All are drawn by the addon on the slim bars (`SlimMarks.lua`), so
they need Slim bars; each spot is `Plan.MARKS` and `Plan.SlimRects`, and each moves with its slim
bar in Arrange ("Slim bars, you and pet" or "Slim bars, target"). The numbers are at 100% with
every 0.24.0 row On; with "Large spell panels, whole" On they rise 9.6 at 120% with the bars.

| Piece | Left | Top | Width | Height | Row |
|---|---|---|---|---|---|
| The zzz's room, now also the in-combat mark's (in a fight the swords show, the zzz hides) | 450.7 | 615 | 26 | 28 | "Resting zzz" or "In combat and other states" |
| Your PvP mark, past the zzz's room, centred on your bar | 480.7 | 621.5 | 15 | 15 | "PvP flag" |
| Pet happiness, past the pet bar's inner end, level with it | 306.7 | 595 | 17 | 17 | "Pet happiness" |
| Druid mana in cat or bear form, 2 under your bar, as long as it | 166.7 | 645 | 280 | 4 | "In combat and other states" |
| Combo points (five, 8 each, 10 apart), 5 past the target bar's inner end, centred on it | 865.7 | 625 | 48 | 8 | "Combo points" |
| Quest-boss mark, 5 past the target bar's outer end, centred on it | 1203.7 | 620.5 | 17 | 17 | "Raid marker, quest boss, Dead" |
| Raid marker, above it, level with the target of target bar | 1203.7 | 595 | 17 | 17 | the same |
| The target's PvP mark, below them, level with the cast bar | 1203.7 | 645 | 12 | 12 | "PvP flag" |
| Your debuffs on the target, from the target boxes room's bottom left: six of 21 a row, 2 apart, a second row above (one row while the game's buff timer bars stand on the Right, top 591, height 21) | 918.7 | 568 | 136 | 44 | "Your debuffs on the target"; `Plan.Rects` then lists them in place of the target boxes room |

Drawn inside a bar, with no rectangle of their own: the aggro and kind edges (2 wide, 3 for a boss
or a rare elite), the pet's power strip (3 along the pet bar's bottom), a shaman's four totems (17
each, 2 apart, in the pet row from the pet bar's left end) and the cast bar's spell icon and
shield. With every 0.22.0, 0.23.0 and 0.24.0 row On, at every Spell panel size, both map looks and
both sides of the buff timer bars, no mark overlaps any piece (`layout_test.lua`, "marks 0.24").
Small Arrange moves can put a mark on another piece, and Arrange warns each time
(`layout_test.lua` "marks 0.24: the marks move with their bar in Arrange" lists every case):
- the player bar moved in toward the middle by more than 13 (14 is enough, at every Spell panel
  size, alone or with its twin): the PvP mark on the LB+LT prompt;
- the target bar moved in by more than 9, at 120% with "Large spell panels, whole" On (the bars
  lifted 9.6): the combo points on the RB+RT prompt;
- with the buff timer bars on the Right, the target bar moved up by more than 4: your debuffs under
  the bars (the same move reached the target boxes room in 0.23.0, which is not warned about).
A move of 20 outward, or 10 up with the buff timer bars on the Left, puts no mark on anything.

The game's four real action bars sit invisible under the inner spell panels (`Plan.RealBarRects`).

**A1, the game's bars above the map** (0.24.0, row "The game's bars above the map", counts from the next
reload; `Plan.FULL_HIGH`, used only while our spell pictures are off). Each bar is 208 wide and 68
high at full scale; centres from the bottom centre, as rectangles (centre-origin x, up from the bottom):

| Bar | Centre | Left | Bottom | Right | Top |
|---|---|---|---|---|---|
| Main | (-110, 385) | -214 | 351 | -6 | 419 |
| LT | (-110, 290) | -214 | 256 | -6 | 324 |
| RT | (102, 385) | -2 | 351 | 206 | 419 |
| LT+RT | (102, 290) | -2 | 256 | 206 | 324 |

The spec said -104 and 112; at Spell panel sizes 110% and 120% with Slim bars off the game's tooltip
reaches in to 207.7, so the block (edges -214 and 206) sits 1.7 in on each side, 420 wide in a 423.4 gap. It fits between the chat's right edge (-215.7)
and the tooltip. Every spell's wheel fits (a centre at least 98 up); clear of every piece at sizes
80% to 120%, both map looks, Slim bars on and off, the timers left and right (`layout_test.lua`, "bars high").

## The addon's pieces outside the plan

| Piece | Where | Moved with |
|---|---|---|
| PE button on the owner's handheld | measured: about left 178, top 683, 60 across (they moved it in session 30 of the 11-27 file) | "Move" window |
| Quest arrow | default "top": centred, 43 down, up to 427 wide; four other presets (`QuestArrow.lua:101-107`) | "Move" window, and its own Position row |
| "Press A to type" prompt | centred, 117 above the screen's middle, at least 256 wide; shown for 12 seconds | "Move" window |
| PE windows (settings, chat picker, Arrange, Move) | open in the middle on demand | not placed |

## Areas kept on purpose

| Area | Left | Top | Width | Height | Why |
|---|---|---|---|---|---|
| Target boxes room | 918.7 | 591 | 140 | 21 | One row for the target's buff and debuff boxes, not built yet (`Plan.SLIM.boxes`). It is left of the target of target bar, above the target bar. |
| Pet boxes room | 166.7 | 571 | 280 | 21 | The same for your side, above the pet bar. The tracked buff icons stand above it (from the player bar's left end) while "Place the game's timers" is On; the timer bars (bars on the left) are at the wall beside it. |
| Bottom right corner | about 1155 | about 560 | to the edge | to the edge | The tooltip grows up from here, and the game's target menu (Interact With Target, Target Marker Icon, Set Focus, Edit Mode) appears here. Put nothing new in it. The menu is the target's ordinary unit menu, pinned to the game's target frame (`TargetFrame.lua:674-676`); while "Target menu above the tooltip" is On the game's target frame is written 174 higher (its bottom from 56 to 230 up at 100%), so the menu opens that much higher, above the tooltip, and the invisible frame's tap guard sits there too. |

## Free space today

| Area | Left | Top | Width | Height | Note |
|---|---|---|---|---|---|
| Bottom left corner | 0 | 643 | 300 | 125 | Under your slim bar, left of the outer left spell panel. The owner's PE button sits in it today. While "Place the game's timers" is On the large and small timer icons fill it (left 41 to 291, down to 760). |
| Left edge, under the chat | 0 | 523 | 167 | 245 | Left of the pet and your slim bars; joins the corner above. |
| Right side, between the quest list and the target bars | about 919 | about 405 | to the edge | about 185 | Only while the quest list is short: the list is 400 tall at least and grows down with more quests. |
| Left side, between the hints box and the chat | 0 | 105 | about 470 | 248 | Nothing of ours is there. |

## The game's pieces, placed only while their 0.22.0 row is On

These show on the handheld whether or not our layout holds a spot for them. With every 0.22.0
row Off the game puts them at its own default spots, as below (measured from the screenshots of
2026-11-27). With the row named in the last column On, they get a spot in our layout and move
up into the second pieces table.

| Piece | Where it lands with its row Off | Trouble | Row that places it |
|---|---|---|---|
| Cooldown Manager, two icon rows (`EssentialCooldownViewer`, `UtilityCooldownViewer`) | about left 587 to 779, top 601 to 686 | Straight on top of the map | "Place the game's timers" (needs Slim bars On) |
| Cooldown Manager, tracked buff bars (`BuffBarCooldownViewer`) | about left 871 to 1202, top 316 to 338 per bar; held by its bottom edge 430 up, 420 right of centre (`Blizzard_EditMode/Mainline/EditModePresetLayouts.lua:850-870`) | Across the quest list | the same row; side chosen by "Buff timer bars" |
| Cooldown Manager, tracked buff icons (`BuffIconCooldownViewer`) | a box just above the map | Near the swing timers | the same row |
| The game's own cast bar (yours) | about left 576 to 786, top 425 to 448 (Edit Mode's box, 12 taller than the bar under it) | None seen | "Arrange: cast bar and focus frame" |
| A unit frame box in Edit Mode (the focus frame; the preset puts it at left 1068.7, top 377, 174 by 75) | about left 1084 to 1223, top 388 to 455 (the box Edit Mode draws is smaller than the 174 by 75 the source gives) | Over the lower quest list when it shows | the same row |
| The game's target menu | bottom right, over the tooltip | See "Areas kept on purpose" | "Target menu above the tooltip" |

With the rows Off, Arrange offers none of these. With "Arrange: cast bar and focus frame" On it
lists the cast bar and the focus frame, and with the timers row On it lists the four timer
pieces.

Two things in the map are still not placed or identified: a small "?" on the square map's left
edge (probably the game's controller button holder, which the source shows as an empty frame; it
is left alone and the log says so), and the target's and the pet's buff and debuff boxes (their
rooms stay reserved).

## Decided, not built yet

What is left of the owner's decisions of 2026-11-27 (handoff item 7 and the open question):

- **Starting arrangements:** rows that choose the default positions before the player adjusts in
  Arrange (for example the map in a top corner, "Option 2" on the mockup page). Not in 0.22.0.
- **Open:** whether the target's buff and debuff boxes need more than the one 21-tall row the
  plan keeps today. If they get two rows, the buff bar column starts that much higher.
- **Open:** the game has no limit on how many bars can be tracked in the source read so far; how
  many a class can keep running is not known, and a fourth timer bar grows up over the chat's
  lowest lines.
- **Open:** a handheld-only profile (handoff item 9) and anything that asks which device this is.

Built in 0.22.0 and redone in 0.23.0 (see the second pieces table, not yet tested): the PE
button under the game's hints box (17 in, 201 down), the Cooldown Manager icon rows in the bottom
left corner, the tracked buff icons above the bars, the buff bars at the left wall (or above the
target bar on the right, chosen by a row), the chat at its normal height, and the cast bar and
the focus frame as Arrange pieces.
