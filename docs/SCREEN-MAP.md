# Screen map: where every piece sits

One page for where things are on the playing screen, who draws each one, and which areas are
kept free. Read it before moving or adding a piece. **A change that moves, adds or removes a
piece updates this page in the same change** (the note beside `Plan.BASE_2` in
`addons/PocketEssentials/ControllerLayout.lua` says the same).

- Written 2026-11-27 for addon 0.22.0, updated 2026-11-30 for 0.23.0 and 0.24.0 and 2026-12-03 for 0.25.0, built-in
  arrangement 2 (`Plan.ARRANGEMENT`). With every 0.22.0, 0.23.0, 0.24.0 and 0.25.0 row Off the tables are
  0.21.0's. A piece or spot marked "while its 0.22.0 row is On" (or 0.23.0, 0.24.0, 0.25.0) exists only
  then; every row is Off until the player turns it on (Controller tab, the "0.22.0", "0.23.0", "0.24.0" and
  "0.25.0" headings) and none is device-tested yet.
- The numbers in "Pieces the plan places" are not typed by hand: they are what
  `PE.LayoutPlan.Rects(options)` returns under the offline harness (`tests/lib/fakeclient.lua`)
  with the owner's switches (Slim bars, Map look Square, Map buttons, hints, Spell panel size 100%,
  Arrange it yourself On), once with the 0.22.0 rows Off and once with them On. The 0.23.0 rows'
  numbers (the timers' new spots, the PE button, the real bars at 100 up and the zzz) come from
  the same function with every 0.22.0 and 0.23.0 row On, and the bars' tap guards from
  `FaceBars.lua` (`BackingRects`) under the same harness. If this page and that function disagree,
  the function is right and this page is out of date.
- Rows marked "measured" were read off a device screenshot and are good to a few units only.
- **Updated 2026-12-28 for 0.31.0: the layout reads the real screen size.** Every number on this
  page is a distance from the real edges of the screen, on a screen of 1365.3 by 768 units, the
  size the layout was built for (UI scale 100%). On a smaller screen (a bigger UI scale) the
  pieces counted from an edge keep that distance from the real edge and the pieces counted from
  the middle keep their place; "Units" and "Smaller screens" below say what that does. The
  tables from 0.22.0 to 0.25.0 below were not redrawn for this: where "Pieces added since
  0.26.0" gives a newer spot for a piece, that one is right (`Plan.Rects` is right in any case).
- **Another guide addon's two windows** (its step list and its list of targets) now take the
  right side of the owner's screen, where this page has the game's quest list and the target's
  status marks. They are not ours and not in the plan. Their home is being decided on the mockup
  page; until then no piece of ours is moved for them.

## The mockup page

There is one mockup page for the playing screen, and new screens are added to it, never to a
new page: https://claude.ai/artifact/B6emNUJNYkzyeQPghzaMAH (a private Design canvas on the
owner's account). It has two pages, "Today" and "Still open". A screen 1280 wide is the whole
screen, so a number on this page times 0.9375 is a pixel there (a 1920 by 1080 screenshot
times 0.667). The owner decides layout changes on that page before any spec is written.

Cleaned up 2026-12-03: the ten screens of rounds already built (both Timers screens and both
0.23.0 timer proposals, the three direction-mark screens, both shape screens, the target menu,
the first ornaments proposal) and the first "Option 1" screen were taken off the page. Their
sources, and the deleted map page ("the map, three looks", square chosen and built in 0.19.0),
are in `docs/ui-review/mockup-archive-2026-12-03/`. The 0.8.1 page is in git at `ca84a19^`.
What each removed screen decided is in this page's tables and in `docs/TESTING.md`.

| Screen on the page | What it shows | State |
|---|---|---|
| Today: what's really on screen (`#artboard-Main`) | The owner's screenshot of 2026-12-01 (0.23.0, in a group) with every piece outlined and numbered by who draws it: ours, the game's at our layout's spot, the game's own spot, other addons (a levelling guide), the handheld's overlay. Rough share of the screen for each | Drawn 2026-12-03 for the "losing screen space" talk |
| Today: every spot our layout uses (`#artboard-OursOnly`) | The same screen with only the spots from this page's tables (0.24.0, every row On): solid when always shown, dashed when only shown with something to show | Drawn 2026-12-03, same talk |
| Today: idea, more room (`#artboard-IdeaRoom`) | The owner's ideas of 2026-12-03 on the "every spot" screen (the party part moved to the party screen): the quest list off (another addon's guide in its spot) with the quest timer shown only while one runs (the game parents `QuestTimerFrame` to `ObjectiveTrackerFrame`, `Blizzard_QuestTimer/Mainline/Blizzard_QuestTimer.xml:4`), the map at 90% (80% dotted; Edit Mode's minimap Size is 50 to 200 in steps of 10) | Drawn 2026-12-03, not decided |
| Today: proposal, who's where (`#artboard-PartySlim`) | The owner's four teammates (not the owner) as four boxes of our own in the lower left corner, in a row from the chat's left edge (left 17) to just short of the outer left spell panel, tops level with the spell panels (top 669), each about 66 by 62 with a 4 gap; name, health, power strip, grey when dead; each its own Arrange piece. In a raid or battleground the boxes hide and the game's raid frames take the top left corner (one column per group, 5 to 375 across, 5 to 185 down: five groups fit above the PE button) and the controls reminder hides there (a settings row brings it back; the owner's is already Off). Timers, the game's own four by side (from the owner's warlock screenshots of 11-27 and 11-30): A the large icons (Essential, the owner's damage spells, counting down on the target) beside the target above its bars (about left 918.7, top 522, 250 by 40); B the small icons (Utility) in a row under the teammate boxes (about left 17, top 736, 180 by 24); C the tracked buff icons above the player's bars, as now; D the tracked bars (Edit Mode "Tracked Bars", Demon Armor) at the left wall, as now. Which spell shows where is set in the game's Cooldown Manager settings. Open: 0.24.0's "Your debuffs on the target" shows the same damage as small icons | Drawn 2026-12-03, not decided |
| Still open: map in the top corner (`#artboard-MapCorner`) | Option 2 of 2026-11-24 | Wanted later |
| Still open: every slim-bar mark (`#artboard-Ornaments24`) | The 0.24.0 marks at true size and twice the size | Built in 0.24.0, waits on TESTING 39 |
| Still open: combo points, bigger gems (`#artboard-Combo25`) | Today's combo points beside option A | Drawn 2026-12-01, not decided |

To add or change a screen: read the page's `project/canvas.json` and the screen's file with the
Artifact tool, edit the copies, and publish back to the same link.

## Units

- UI units. The numbers are for a screen of **1365.3 by 768 units**: the size the layout was
  built for, which is what the handheld reports at UI scale 100%. Since 0.31.0 the plan reads the
  real size (`UIParent`'s width and height, `Snap.Screen` and `Plan.SetScreen` in
  `ControllerLayout.lua`), so on any screen a number here is a distance from the **real** edge.
- A bigger UI scale means fewer units on the same screen: **1241.2 by 698.2 at 110%** (the
  owner's setting since 2026-12-26), 1137.8 by 640 at 120%.
- **Left** and **top** are counted from the screen's top left corner, so a piece at left 10,
  top 20 starts 10 from the left edge and 20 down.
- Pixels per unit: a 1920 by 1080 screenshot has **1.406 at 100%** and **1.547 at 110%** (1.688
  at 120%). The 1280 by 720 mockups have 0.9375 at 100% and 1.031 at 110%.
- The code counts differently (x from the screen's centre, y up from the bottom edge). To
  convert on a screen W wide and H high: x = left - W / 2, up = H - top - height (at the built
  size: x = left - 682.7, up = 768 - top - height).

## Smaller screens

What happens to this page's numbers on a screen with fewer units than 1365.3 by 768 (a UI scale
over 100%). Not device-tested; from `Plan.Rects` and `Plan.Fit` under the offline harness
(`tests/features/screensize_test.lua`).

- **Counted from an edge, same distance from the real edge:** the chat (left 17), the buff
  timer bars (left 9), the small timer icons (left 17), the teammate boxes (left 17, 37 up), the
  hint box (5, 5), the raid corner (7, 7), the PE button (left 17), the XP bars (2 down), buffs
  and debuffs (275 from the right, 36 down), the quest list and our quest timer (5 from the
  right, 5 down), the tooltip (10 from the right, 4 up).
- **Counted from the bottom middle, same place whatever the size:** your bars and the target's, the
  cast bars, the spell panels, the map with its swing timers and wheel buttons, the targeting
  pictures, the focus frame, the pet buffs, your debuffs on the target, and since 0.31.0 the
  **large timer icons** (their left is the target bar's left) and the **tracked buff icons**
  (their left is 5 past the pet buffs). Until 0.31.0 those two were written from the left edge
  with the built width, which put them 62 units too far right at 110%.
- So on a narrower screen the edge pieces and the middle pieces come closer together, and on a
  lower screen the pieces hung from the top come closer to the ones standing on the bottom.
  **Nothing is moved or made smaller for it in 0.31.0; what no longer fits is only reported**
  (the log's `screen: N not fitting: ...` lines and the self-check `layout-screen-small`).
  0.35.0 (spec 2027-01-01-0.35.0-tim-session-fixes.md, 3.1) makes one exception: the buff timer
  bars at the left wall are as wide as the room before your bar, 2 short of it (`Plan.BuffBarWidth`):
  Bar Width 85% up to a screen 1365 wide, 53% at 110% (93.3 wide, 2.3 clear of your bar), 50% (the
  game's least, 88 wide) at 120%, where they still reach your bar, the pet bar and the pet buffs
  and that is reported. The narrower width is written into the layout out of a fight, once.

Where each overlap first appears as a 16:9 screen gets narrower, and what is reported at the
owner's 110% and at 120%:

| Pair that overlaps | First at (width) | At 110% (1241 wide) | At 120% (1138 wide) | When |
|---|---|---|---|---|
| XP bars + raid corner | 1361 | Yes | Yes | In a raid |
| Focus frame + the game's quest list | 1357 | Yes | Yes | Only while the game's quest list shows (not with "Hide the game's quest list" On) |
| Outer left spell panel + teammate 4 | 1167 (0.32.0: the boxes get narrower with the screen, down to 43 wide; 1351 before) | No | Yes | In a party |
| Buff timer bars + your bar (also the pet bar and the pet buffs) | 1225 (0.35.0: the bars get narrower with the screen, down to 50%; 1349 at a fixed 85%) | No | Yes | Always, with the game's timers placed |
| Chat + PE button | 1220 | No | Yes | In a raid |
| Outer right spell panel + tooltip | 1185 | No | Yes | Always |
| Outer left spell panel + small timer icons | 1159 | No | Yes | Always |
| Chat + your cast bar | 1141 | No | Yes | Always |

The widths are for Spell panel size 100% and those of the raid corner, the focus frame, teammate 4
and the buff timer bars are pinned in the tests. Since 0.32.0 teammate 3 no longer meets the
spell panel at any of these sizes. With Spell
panel size 120% the two outer spell panel pairs (tooltip, small timer icons) are there at 110%
already, and the two targeting pictures meet the inner panels on any screen (an older overlap,
not the screen's).

A few spots at the three sizes (left, top; Slim bars On, Spell panel size 100%, the other rows
as a new install has them):

| Piece | 100% (1365.3 by 768) | 110% (1241.2 by 698.2) | 120% (1137.8 by 640) |
|---|---|---|---|
| Your bar (280 by 34) | 166.7, 609 | 104.6, 539.2 | 52.9, 481 |
| Target bar | 918.7, 609 | 856.6, 539.2 | 804.9, 481 |
| Buff timer bars (82 high; 0.35.0: Bar Width 85%, 53% and 50%, so 149.6, 93.3 and 88 wide) | 9, 561 | 9, 491.2 | 9, 433 |
| Chat with its typing line (455 by 204) | 12, 353 | 12, 283.2 | 12, 225 |
| Tracked buff icons (182 by 24) | 264.7, 557 | 202.6, 487.2 | 150.9, 429 |
| Large timer icons' room (250 by 40) | 918.7, 501 | 856.6, 431.2 | 804.9, 373 |
| Focus frame (174 by 75) | 922.7, 277 | 860.6, 207.2 | 808.9, 149 |
| The game's quest list (260 by 400 at least) | 1100.3, 5 | 976.2, 5 | 872.8, 5 |
| Tooltip (200 by 100) | 1155.3, 664 | 1031.2, 594.2 | 927.8, 536 |
| PE button (76.8), timers placed, Controls reminder Off | 17, 122.2 | 17, 52.4 | 17, 148.2 (on the chat's top) |

The PE button's raised spot (its bottom 6 over the Battle.net notification's highest place) is
used only where the button then still fits under the screen's top edge. At 110% with Spell panel
size 100% it fits (top 52.4); where it does not (120%, or 110% with larger spell panels) the
button stands on the chat's top.

A size change in the session (`UI_SCALE_CHANGED`, `DISPLAY_SIZE_CHANGED`) places our own pieces
again at once, after the fight when it comes in one. Whenever the screen's size or the chat's
whole-line height differs from the layout's record (first login on 0.31.0, or any later change
of UI scale or chat text size, in the session too), the tooltip's corner, the game's timers and
the chat are written again once, with the usual one reload.

## Pieces added since 0.26.0

Not in the tables below, which stop at 0.25.0. Numbers from `Plan.Rects` at the built size
(Slim bars On, Spell panel size 100%, the other rows as a new install has them: Text at 16, the
game's timers placed by side).

| Piece | Left | Top | Width | Height | Placed by | Note |
|---|---|---|---|---|---|---|
| Chat typing line (the game's edit box of the main chat) | 12 | 525 | to the chat's right edge and past its scroll bar | 32 | The game; it hangs on the chat, 5 further left and 2 under it | In `Plan.Rects` as part of "chat" since 0.30.6 (chat 17, 353, 450 by 170; with the line 12, 353, 455 by 204). 0.31.0: the chat's height becomes a whole number of text lines, never more than 170, so the line may sit a few units higher. Checked by the self-check `chat-box-astray` (its top within 4 of the main chat's bottom) |
| Tracked buff icons (the strip above your pet's bar; 0.30.6 moved them here from above your bar) | 264.7 | 557 | 182 | 24 | Layout; since 0.31.0 written from the bottom middle (BOTTOMLEFT on UIParent BOTTOM, -418, 187) | Buff icon size Small (about seven fit); Medium 32 and Large 40 tall, and the chat rises 8 or 16 |
| Pet buffs (row "Pet buffs", Experimental, Off): four places, drawn by the game's own aura box | 166.7 | 560 | 93 | 21 | Addon (`SlimMarks.lua`) | From the pet bar's left end; the tracked buff icons start 5 past it, with the row On or Off |
| Ammo and shard count (row "Ammo and shard count", Experimental, Off; 0.33.0): one box with the item's picture, a divider and the number | 166.7 | 645 | up to 74 (38 with one digit, 47 with two, 56 with three, 65 with four, 74 with five or more; 0.35.0, was up to 62) | 22 | Addon (`SlimCount.lua`, `Plan.B25.count`) | From your bar's left end, 2 under it. In `Plan.Rects` ("count") only while the row is On; moves with "Slim bars, you and pet". A druid's mana strip (4 high) has the same room, and a druid never has a count, so the two are not an overlap. Clear of every other piece at UI scale 100%, 110% and 120% and Spell panel sizes 80% to 120% (pinned in `tests/features/slimcount_test.lua`) |
| Combo gems at five points (0.33.0): a gold fill on each gem, and the glow behind them gold | as the combo gems | | | | Addon (`SlimMarks.lua`) | No new room: each gold fill lies on its gem, 16 across |
| Large timer icons by side (the game's Essential row) | 918.7 | 541 (its room for a second row 501) | 250 | 40 | Layout; since 0.31.0 written from the bottom middle (BOTTOMLEFT on UIParent BOTTOM, 236, 187) | Their left is the target bar's left |
| Status icons at **Status icon size** 150% (the default; 100% to 250%): the resting zzz and the fight swords | 450.7 | 614 | 39 | 30 | Addon (`SlimMarks.lua`, `Plan.StatusSpots`) | The room past your bar's inner end; at 100% it is 26 by 28 as in the 0.24.0 table |
| Your PvP mark at 150% | 450.7 | 586 | 24 | 24 | Addon | Above the zzz's room |
| The target's PvP mark at 150% | 1223.7 | 614 | 24 | 24 | Addon | Kept on the real screen at every size (3.9 from the right edge at 120%) |
| The game's quest list, kept away (row "Hide the game's quest list" On) | its own spot | | | | The game; `QuestTimer.lua` makes it see-through and shrinks it to almost nothing, in a fight too, and hides it out of a fight | It takes no room and no taps; proven on the device over 192 fights (0.30.8, the saved file of 2026-12-28). Our quest timer box stands at 1210.3, 5 (150 by 24). Row Off, or Edit Mode open: the list is back in its own spot |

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
| Timer bars, bars on the left ("Buff timer bars: Left, at the wall", the default side; 0.23.0) | 9 | 561 | 149.6 | 82 | Layout; at the left wall, 9 in, the lowest bar level with the player bar, growing up beside the pet bar and the player bar; width 85% (stored as 35; 0.35.0: narrower where the screen leaves less room before your bar, down to 50%, `Plan.BuffBarWidth`) | Yes, while the row is On |
| Timer bars, bars on the right ("Buff timer bars: Right, by the target"); the large and small icons stay where they are | 918.7 | 505 | 176 | 82 | Layout; width 100% (stored as 50) | Yes, while the row is On |
| Tracked buff icons, with either side (0.23.0) | 166.7 | 535 | 180 | 32 | Layout; a row right above the player's slim bars, from the player bar's left end, growing right (room kept for five; the game keeps a place for every tracked buff, so the order in its Cooldown Manager decides where each shows) | Yes, while the row is On |
| PE button, with the timers placed, with either side (0.23.0; the player's own moved spot is cleared once, while Controller layout is on and placed, and comes back when the timers are no longer placed) | 17 | 201 | 76.8 | 76.8 | Addon (Hub.lua); under the game's input hints box at its tallest (520 by 188 at 5, 5, while LB or RB is held), 8 under it. At Spell panel size 120% the largest button stands on the chat's top instead, 199.2 down. This is the spot with the Controls reminder On; it lies on the game's Battle.net notification (below) | No |
| PE button, with the timers placed and the Controls reminder Off (0.29.0, spec §8; the owner's switches of 12-16) | 17 | 122.2 (medium button 135; 50.2 at 110%, 45.2 at 120%) | 76.8 | 76.8 | Addon (Hub.lua, `Plan.HubSpot`); its bottom 6 over the highest place the game's Battle.net notification can sit: its top (below) plus 32, room for the game's friends button stacked under it too (`Plan.TOAST.spare`). 569 up at Spell panels up to 100% (the medium button's bottom was 503), 641 at 110%, 646 at 120%. At 110% and 120% its top is above the free band on the left (Free space today). In a raid the raid frames' rule still puts it under them, on the notification | No |
| Your cast bar (the game's own; row "Arrange: cast bar and focus frame" On) | 578.7 | 425 | 208 | 11 | Layout, at the Gamepad preset's spot | Yes, while the row is On |
| Focus frame (the game's own, small size; the same row; 0.26.0: moved from the Gamepad preset's spot, left 1068.7 top 377) | 922.7 | 277 | 174 | 75 | Layout, BOTTOMLEFT 240, 416 on UIParent BOTTOM (`ControllerLayout.lua` `Plan.MORE`, version 2; a layout written with the old spot is rewritten once, one reload, and a focus frame moved in Arrange keeps its place on screen) | Yes, while the row is On; clear of the quest list (its right edge 1096.7, the list starts at 1100.3) and above the lifted target frame (top 438), so the overlaps of before 0.26.0 are gone |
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

### 0.25.0 rows

Pieces that exist only **while a 0.25.0 row is On** (spec `2026-12-03-0.25.0-layout.md`, items 1 to
8; none tested on a device). Every size is a number of `Plan.B25`; the slim-bar ones are in
`Plan.SlimRects` (they need Slim bars and move with the target bar in Arrange), the others in
`Plan.Rects`. The numbers are at 100% with every 0.24.0 and 0.25.0 row On, first with "Text at 16"
Off, then (in brackets) On.

| Piece | Left | Top | Width | Height | Row |
|---|---|---|---|---|---|
| The slim bars with "Text at 16": you and the target 34 high, the pet and target of target 22, the target's cast bar 18; the group grows up from the same bottom, and every mark above rises with it | 166.7 and 918.7 | [609; small bars 584; cast bar 645] | 280, 136 | [34, 22, 18] | "Text at 16" (reload) |
| Combo gems (five of 16, 18 apart), 3 over the target bar's top, from its inner end; in place of the 0.24.0 combo points | 918.7 | 596 [590] | 88 | 16 | "Marks at 16" (reload) |
| The kind mark (the elite dragon), its right edge 3 short of the target bar's inner end, centred on the bar | 895.7 | 621 [618] | 20 | 16 | "Marks at 16" |
| Your PvP mark at 16, where the 15 was | 480.7 | 621 [618] | 16 | 16 | "Marks at 16" with "PvP flag" |
| The target's PvP mark, 3 past the quest-boss mark's outer side, centred on the bar | 1223.7 | 621 [618] | 16 | 16 | "Marks at 16" with "PvP flag" |
| Your debuffs, bigger: six of 40 in one row, 2 apart, 4 over the combo strip's top, and at least 3 over the target of target bar's top | 918.7 | 552 [541] | 250 | 40 | "Your debuffs: bigger, with numbers" |
| Teammate boxes 1 to 4, 4 apart, from 17 in, 37 up from the bottom edge; only in a party, not a raid; each its own Arrange piece ("Teammate 1" to "Teammate 4") | 17, 87, 157, 227 | 669 | 66 | 62 | "Teammate boxes" |
| The game's raid frames in the top left corner, only in a raid; the controls reminder is not listed there | 7 | 7 | 376 | 188 | "Raid frames in the top corner" |
| Our quest timer, at the quest list's old top right; the quest list itself is not listed | 1210.3 | 5 | 150 | 24 | "Quest list off, quest timer" |
| The tooltip with "Text at 16": its corner 6 lower, clear of the taller cast bar | 1155.3 | [664] | 200 | 100 | "Text at 16" |
| The game's large timer icons by side, at your debuffs' spot (one room for both while the debuff mode is Auto or Off; with it On a row higher, top 508 [497]) | 918.7 | 552 [541] | 250 | 40 | any of "Timers by side", "Teammate boxes", "Your debuffs: bigger, with numbers", with "Place the game's timers" |
| The game's small timer icons by side, under the teammate boxes, never longer than the four boxes | 17 | 736 | 180 | 24 | the same |
| The 0.24.0 debuffs by side (bigger debuffs Off): one row of 21 at your debuffs' spot, inside the large icons' room, which `Plan.Rects` lists once as your debuffs | 918.7 | 571 [560] | 136 | 21 | "Your debuffs on the target" with a by-side row |
| The game's buff timer bars by side: at the left wall, as with "Left, at the wall", whatever the "Buff timer bars" row says | 9 | as on the Left | 149.6 | 82 | the same |

In a raid with "Controls reminder in a raid" set to "Under the raid frames" the reminder (the hint box) is
shown under the raid frames, whatever the global "Controls reminder" row says, and the PE button stands
beside it (x 209) while the game's timers are placed. "Map size, in percent" (50 to 200, steps of 10)
resizes the map from its look's own size (round 70%, square 100%); the map's swing timers follow it, and the
round look's title strip stays at its fixed spot. With "Marks at 16" the shaman's totems are 24 and stand 2 above
the pet row (no rectangle of their own).

**The pieces beside the map follow its size** (0.29.0, spec §3; counts from the reload the Map size row
asks for: until then the pieces stay with the map that is on screen, the size the session began with).
The map grows up and sideways from a fixed bottom. Up to its look's clean ceiling (`Plan.CleanMax`:
**round 110%, square 100%**) the pieces beside it make room, 4 units clear of it (`Plan.MAP_CLEAR`). At
every size from 50% to that ceiling, Spell panel sizes 80% to 120%, nothing overlaps the map, the
targeting pictures, the wheel clusters, the swing timers or your cast bar, and no overlap is added
anywhere (the older ones at Spell panel sizes 110% and 120%, such as the targeting pictures on the
larger inner panels, are unchanged). Numbers from the screen's middle and up from the bottom; k is the
size over 100.

- **Targeting pictures** (`Plan.ShoulderEdge`): their inner edge is max(84, 99k + 8) for the round map
  (4 past its right side, the nearer one: its centre is 4 right of the middle; the left side mirrors it)
  and max(104, 99k + 5) for the square (4 past its edge box). Still 99 to 131 up, 36 by 32, and never past
  the slim bars' inner edge (236).
- **Wheel clusters** (`Plan.WheelLift`: both sub-menu buttons and their prompts, on the game's one bottom
  anchor): they stay at 169 to 207 (buttons) and 146 to 170 up (prompts) until the map would touch one,
  then rise together by the least whole number of units that keeps every part 4 clear of the round map's
  circle or the square's edge box.

| Map size | Round: picture edge | Round: wheels rise | Square: picture edge | Square: wheels rise |
|---|---|---|---|---|
| 50%, 60%, 70% | 84 | 0 | 104 | 0 |
| 80% | 87.2 | 0 | 104 | 0 |
| 90% | 97.1 | 0 | 104 | 0 |
| 100% | 107 | 43 (buttons 212 to 250 up, prompts 189 to 213) | 104 | 0 |
| 110% | 116.9 | 80 (buttons 249 to 287 up, prompts 226 to 250) | as at 100% | as at 100% |
| above 110% | as at 110% | as at 110% | as at 100% | as at 100% |

Why the ceilings differ: at 120% the round map's swing timers reach your cast bar (332 up); at 110% the
square's edge box (109.9 either side) reaches the inner spell panels (103). Neither is moved by this.
Above its look's ceiling nothing moves further, and the Map size row shows "Above 110%, the map covers
nearby pieces. Switch on Arrange it yourself to move them." (100% for the square). The line follows the
row's value at once; the pieces follow the reload. A piece moved in
Arrange (a saved offset in use) stays exactly where the player put it at every size; a piece never moved
follows the map, and its first step in Arrange starts from where it stands. With Arrange it yourself Off,
saved offsets count for nothing, as always, and the pieces follow the map. The overlap check
(`Plan.Overlaps`, also Arrange's warning) takes the round map as the circle it is, so a piece in a corner
of its box is no overlap.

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
| The game's Battle.net notification (a friend comes online, and so on; `BNToastFrame`), shown now and then over the chat (0.29.0, spec §8; `Plan.ToastRect`, listed in `Plan.Rects` as "Battle.net notification room") | 0 (it starts 17 left of the screen's edge, 34 left of the chat) | 237 (165 at 110%, 160 at 120%) | 233 | 63 | The game's, not ours: placed by the chat, 53 over its top (27 for the alert frame plus the 26 tall text-to-speech frame under it), 250 by 63 for a friend coming online. Worked out from the game's source, not yet seen on the device (TESTING 43). Only the PE button's default keeps clear of it (6 over its top plus 32, the highest place it can sit, with the game's timers placed and the Controls reminder Off); no other piece moves for it. With the Controls reminder On or in a raid the button stays on it (the hint box at its tallest and the raid frames come first), and in a raid the hint box under the raid frames, and at 110% and 120% the raid corner, reach into it. The Arrange window and the status line do not count it. Without the Screen layout, with the chat at the game's Gamepad preset spot, it is 263 to 326 up and the PE button at the left edge (bottom 345.6 up at its largest) is clear of it |
| Bottom right corner | about 1155 | about 560 | to the edge | to the edge | The tooltip grows up from here, and the game's target menu (Interact With Target, Target Marker Icon, Set Focus, Edit Mode) appears here. Put nothing new in it. The menu is the target's ordinary unit menu, pinned to the game's target frame (`TargetFrame.lua:674-676`); while "Target menu above the tooltip" is On the game's target frame is written 174 higher (its bottom from 56 to 230 up at 100%), so the menu opens that much higher, above the tooltip, and the invisible frame's tap guard sits there too. |

## Free space today

| Area | Left | Top | Width | Height | Note |
|---|---|---|---|---|---|
| Bottom left corner | 0 | 643 | 300 | 125 | Under your slim bar, left of the outer left spell panel. The owner's PE button sits in it today. While "Place the game's timers" is On the large and small timer icons fill it (left 41 to 291, down to 760). |
| Left edge, under the chat | 0 | 523 | 167 | 245 | Left of the pet and your slim bars; joins the corner above. |
| Right side, between the quest list and the target bars | about 919 | about 405 | to the edge | about 185 | Only while the quest list is short: the list is 400 tall at least and grows down with more quests. |
| Left side, between the hints box and the chat | 0 | 105 | about 470 | 248 | Nothing of ours is there, but the PE button with the game's timers placed (see above). The game's Battle.net notification shows in its lower part now and then (Areas kept on purpose). |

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
| A unit frame box in Edit Mode (the focus frame; the preset puts it at left 1068.7, top 377, 174 by 75) | about left 1084 to 1223, top 388 to 455 (the box Edit Mode draws is smaller than the 174 by 75 the source gives) | Over the lower quest list when it shows; with the row On, 0.26.0 places it at left 922.7, top 277 instead, clear of the quest list | the same row |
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
