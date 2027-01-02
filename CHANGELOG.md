# Changelog

All notable changes to this project are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [0.35.0] - 2027-01-01

Sixty-ninth test build: the fixes from the session with Tim (build 1 of 3). **Not yet tested on a
device.** Spec `docs/superpowers/specs/2027-01-01-0.35.0-tim-session-fixes.md`, approved by the
owner on 2027-01-01, who lifted the stabilise phase's "no new features" rule for the session's
list; its section "As built" says where the build differs from the spec. What overlaps, what is
cut off, what is hard to read, two small defaults, a lighter minimap tick, and the probe
questions builds 2 and 3 depend on. This is a test build: the Debug log switches itself on.
PocketProbe 0.12.0 rides along. Device test: `docs/TESTING.md` 50.

**Once, at the first login on 0.35.0:** a layout placed by an earlier version is written once
more (the small timer icons' longer row, and on a smaller screen the narrower buff timer bars),
when Screen layout and its timers row are On. Then one line comes in the chat: "The Screen
layout was updated. Open the settings and tap Reload now to finish." No box pops up: open the
settings and tap Reload. If you log in during a fight, this happens after that fight. After
that it is not written again.

### Added

- **Teammate health** (Screen layout, right under Teammate boxes): **Top to bottom** (the new
  default) or **Sideways** (as before). With Top to bottom a teammate's health fill stands upright,
  as tall as the box above the mana strip, and lost health empties from the top. The name is drawn
  over the fill. It changes at once, no reload.
- **A gold outline on the teammate you target.** A steady gold edge, 2 wide, round that
  teammate's box, in and out of fights. Nothing blinks. It is part of Teammate boxes (no new row)
  and listens for target changes only while the boxes run and you are in a party. If the game
  refuses it in a fight, the outline stays hidden for that fight and the log says so once.
- **One log line about the flashing** Tim sees when he targets a teammate (Debug log on): after a
  target change onto a teammate, "target onto a teammate: range fade changed N, dispel sign
  changed N" counts what changed in the next half second. The line is written only out of a
  fight: in a fight the game hides who your target is, so a target change onto a teammate cannot
  be told apart.
- **Self-check "timer icons + teammate boxes"**: with the Debug log on, it reports when the game's
  small timer icons lie on the teammate boxes outside a fight (and asks for a screenshot once), or
  when a lifted box has no free room left (log only). Thirteen self-checks now.
- **PocketProbe 0.12.0: twelve handheld questions** for builds 2 and 3: the controller's picture
  style (read, and as a Risky trial set to the Nintendo style and back), make and remove a macro,
  the shaman totem sets, save, wear and remove a test gear set, the teammates' roles, the tank on
  the left-bumper D-pad buttons (Risky, in a party), a controller key that targets a teammate, an
  invite of a friend, minimap zoom one step in and back, a weapon coating, and one of your own
  buffs. They never run in an automatic pass, in Run all safe or in Check everything: only from
  the new row **New in 0.12.0: handheld questions** on the Graphics tab (Run, Key, Invite) or
  from `/probe new`, `/probe key <key>`, `/probe invite <name>`. **Invite asks first**: the first
  tap names the friend ("Invite <name>? Tap Invite again within 5 seconds."), only a second tap
  within 5 seconds sends, and an offline friend is skipped. The name is never saved. The D-pad
  swap is put back after 30 seconds, or at the end of a fight that began during it (the row's
  text warns that such a fight is fought with the two buttons swapped). Run stops if a fight
  starts partway.

### Changed

- **Teammate names are the first name, cut cleanly.** "Badass Bull" shows "Badass"; a first name
  too long for the box is cut at a whole letter with no dots. In a fight, where the game may hide
  a name, the box keeps the last cut it made for that teammate; a teammate never seen out of a
  fight gets the game's own cut. A changed box width cuts the name again.
- **The small timer icons' row is as long as the room** up to the left spell panel, not seven
  icons: ten at Spell panel size 100% (and under), nine at 110%, eight at 120%; six on a screen at
  UI scale 120%. If the game still makes a second row, the teammate boxes stand one row higher
  while it is there. This happens only outside a fight; a second row that comes in a fight lies
  on the boxes until the fight ends, and the log says so. The tap buttons and the dispel signs
  follow the boxes. Lifted boxes 3 and 4 are shorter rather than lying on the ammo count or a
  druid's mana strip: 34 units tall instead of 62 at Spell panel 100% with the ammo count On, 52
  with it Off.
- **Letters whole on the pet bar.** The pet's name stands 2 units higher, so the tails of y and g
  clear the pet's power strip at both text sizes. The pet bar keeps its size.
- **The ammo count has room for numbers over 999**: the box grows up to 74 wide (65 for four
  digits, 74 for five or more), and the number never lies on the picture.
- **The buff timer bars fit on a smaller screen.** They are as wide as the room between the left
  wall and your bar, 2 units short of it: 85% as before at 1365 wide (UI scale 100%), 53% at 1241
  (the owner's handheld at 110%). Never under the game's least, 50%: below that (UI scale 120%)
  they overlap your bar, and the self-check reports it.
- **The PE button stands clear of the game's raid panel** in any group, a party included: under
  the panel (or beside it when under would leave the screen), open or collapsed, and back to its
  spot when the panel closes or the group ends. A button you moved with Move on screen is kept
  clear the same way and returns to your spot; nothing you saved changes. The game's panel is
  only read, never changed. If the game loads its raid frames after us, the watch is set then.
- **Quick Menu: with Dungeon reset On the last line is three equal buttons**: the mount (its
  picture and "Mount", "Dismount" while mounted), "Reset dungeons" (on two lines if it does not fit
  on one) and "Flag this". With Dungeon reset Off the line is as before.
- **The quest arrow starts at 90%** (was 100%). A saved 100 becomes 90 once, at the first login
  on 0.35.0 (an old "normal" counts as 100 first); any other size is kept. After that, a 100 you
  set stays.
- **Bag sort starts on the right stick** for a new player. A bad saved value also falls back to
  the right stick. The left stick keeps its auto-run.

### Lighter

Nothing you see changes.

- **The minimap quest icons** keep the "rotate minimap" setting and indoors or not, and ask the
  game again only after it says one of them changed. Standing still each tick asks 2 questions
  fewer (the setting, indoors: 1 to 0 each), about 20 fewer a second. The spot, the zoom, the
  facing (only while the map turns) and the map's width are still read each tick. The zoom stays
  in that list because the game's zoom buttons may change it without telling addons.
- **Energy ticks** no longer go through the combo gems' crash protection, the safety net that
  catches an error before it reaches you (1 to 0 times per energy tick).
- **When the game reports something happened**, the addon now tells only the features that asked
  about that kind of news, in the same order as before, instead of every feature every time.

### Not done

- **The range fade is not switched off for your target** (spec 1.4: "a box that is your target is
  never faded"). Off the device we cannot tell whether the range fade is the flashing; the log
  line above is meant to tell. Until then a faded box also has a faded gold outline.
- **The buff timer bars never move above the pet buffs** (spec 3.1, for a screen with less room
  than 50%): that spot is inside the chat. At UI scale 120% they stay at 50% by the wall, and the
  overlap is reported.
- **The pet bar does not grow** (spec 2.1's fallback): lifting the name cleared the strip in the
  offline test, so the strip keeps its place. If the letters still touch it on the device, the
  fallback (a band of its own under the fill) is the next step.
- The authenticator message in the bags: neither saved file holds it. A screenshot is needed the
  next time it shows.

### Known

- On the handheld, at 1241 wide, the self-check still names "focus frame + quest tracker" while
  the game's quest list shows; that is outside this build.
- The offline tests prove the numbers, not the look: whether 53% buff timer bars are readable,
  whether 2 units clear the pet's letters at the real font, and whether a two-line "Reset
  dungeons" fits are for the device.
- Where the game hides the range answer, the flash line counts each look as a change, so its
  count can be higher than what you saw.
- The new game names and what could not be confirmed in Blizzard's source are in
  `docs/ARCHITECTURE.md`, "Unverified API" (rows marked 0.35.0).

## [0.34.1] - 2026-12-31

Sixty-eighth test build: the bundled quest data brought up to date. **Not yet tested on a device.**
No spec: a data update, no code change. The newest-release check was not run before 0.34.0; it is
run now. This is a test build: the Debug log switches itself on. PocketProbe 0.11.3 rides along
unchanged.

### Changed

- **QuestieDB 1.1.20** in the GitHub zip (was 1.1.16): 35 more quests known, 17 more with spots on
  the map, and the data's own corrections. The offline tests pass against it.

## [0.34.0] - 2026-12-31

Sixty-seventh test build: Shortcuts, asked for by the owner for a long herbing session the same
day. **Not yet tested on a device.** Spec: `docs/superpowers/specs/2026-12-31-0.34.0-shortcuts.md`
(written with the build, not approved first; an exception to the stabilise phase). This is a test
build: the Debug log switches itself on. PocketProbe 0.11.3 rides along unchanged.

### Added

- **Shortcuts**, a new experimental card on the Quick Menu tab, Off by default:
  - **Mount square on screen**: the Quick Menu's mount square, drawn under the PE button. One tap
    gets on the mount, the next gets off. Move it with Move on screen ("Mount square").
  - **Mount with a stick click**: the left or right stick pressed in does the same. The stick's
    usual job (left: auto-run, right: ping) is gone while the row holds it.
  - **PE menu with a stick click**: a stick pressed in opens and closes the PE button's window,
    for playing with a controller alone.
  - With the bag open and its Sort on the same stick, the stick still sorts.

## [0.33.4] - 2026-12-30

Sixty-sixth test build: the Quick Menu's last line after its first use on a device. **Not yet
tested on a device.** No spec: two changes to one line of the window. Written from the owner's
report (a refused action after a tap on Reset dungeons or the mount square, on a character with
no mount); the saved log of that tap was not read. This is a test build: the Debug log switches
itself on. PocketProbe 0.11.3 rides along unchanged.

### Changed

- **Reset dungeons no longer opens the game's own box.** Opening that box from an addon is the
  likely cause of the refused action. The first tap turns the button amber and it reads
  **Tap again to reset**; the second tap resets and closes the window. Closing the window
  forgets the first tap. The rules are the same: outside a dungeon, not in a fight, and in a
  group only for the leader.
- **No mount square on a character that owns no mount**, while another piece of the Quick Menu
  is On. It comes by itself once the character has a mount. With the mount square as the only
  piece On it still reads "No mount yet", so the window is never empty.

## [0.33.3] - 2026-12-30

Sixty-fifth test build: two fixes from the first evening on 0.33.2. **Not yet tested on a
device.** No spec: one heading and one rule of the probe. This is a test build: the Debug log
switches itself on. PocketProbe 0.11.3 rides along.

### Fixed

- **Quick Menu: the shared line has one heading, "Mount and dungeons".** On the device the two
  headings of 0.33.2 ran together as "MountDungeons". When the reset is not possible the
  heading says why, as before ("Dungeons: leader only").
- **PocketProbe 0.11.3: the Auto switch never runs the chat box tests or the bag toggle.**
  With Auto and Risky both On, every login ran them three seconds in; the game then refused its
  own controller buttons in the probe's name until a reload, and the reload ran them again.
  They now run only from a tap (their own rows, or Check everything).
- **PocketProbe 0.11.3: the line of text under the Probe button goes away when nothing runs.**
  It shows while tests run, while a guided test waits for an answer, and with the "controls
  may misbehave" warning. The rest of the time the text is only in the probe's window, so it
  no longer sits over the game's windows while you play or record.

## [0.33.2] - 2026-12-29

Sixty-fourth test build: a shorter Quick Menu. **Not yet tested on a device.** Asked for by the
owner right after 0.33.1: the window scrolled, so the mount took extra presses and Reset
dungeons was below the fold. No spec: a layout change of one line of the window. This is a test
build: the Debug log switches itself on.

### Changed

- **Quick Menu: the mount square, Reset dungeons and "Flag this" share one line** while the
  Dungeon reset piece is On. The square is one button high and shows only the mount's picture
  (no name beside it); Reset dungeons is beside it, "Flag this" is the third button of the line.
  The window is about two and a half buttons shorter, so with the usual pieces on it no longer
  scrolls on a 720p screen. A tap on the greyed square in a fight says why in chat.
- With Dungeon reset Off nothing changes: the mount square keeps its size and the mount's name.

## [0.33.1] - 2026-12-29

Sixty-third test build: lighter. **Not yet tested on a device.** Performance only: nothing you
see changes; the addon does its work only when something changed. Written after about 5% CPU
was seen standing still on 0.33.0 (against about 0.5% on a second device with few quests) and
stutter while the probe was enabled. Nothing was measured off the device: `docs/TESTING.md` 49
asks for the number before and after. Spec `docs/superpowers/specs/2026-12-29-0.33.1-lighter.md`.
This is a test build: the Debug log switches itself on. PocketProbe 0.11.2 rides along.

### Changed

- **The three things that run every frame** (minimap quest icons, the quest arrow, the clock
  and coordinates inside the square map) now only add up the time on most frames. The error
  catcher is entered when their interval is due (ten times a second for the first two, every
  half second and every 20 seconds for the third), as often as before.
- **Where you stand is read once per frame**, however many features ask (icons, arrow, log).
  A position the game does not give is never kept.
- **A minimap quest icon is placed again only when its spot moved half a pixel or more.** When
  you stop, every icon is put on its exact spot once, so standing still the map is as before.
- **The quest log read** uses one table for every quest's parts instead of a new one per quest.
- **Nameplates** (Quest mob marks, Spot your target): a plate that appears is looked up once
  when both rows are On, not once per row; a quest event with no plate on screen asks the game
  nothing; a new plate is compared with your target's plate alone (a change of target still
  settles every plate); our frame on a plate is made when the plate needs a sword or an arrow,
  not for every enemy; the quest question for a new plate is asked once, not twice, with the
  Debug log on.
- **Spell pictures**: a picture whose half is not on screen (the other trigger's bar) no longer
  copies its colour, range dot, count and glow at every change; it does so once, when its half
  shows, in the same update that shows it. Another spell in the slot is still copied at once.
  The hooks on the game's buttons test whether there is anything to do before entering the
  error catcher. The empty-slot art is looked for only when the picture changed.
- **The target's bar**: for one health event of the target its state (dead, ghost, unconscious,
  offline) is read once and shared by the bar and its marks, instead of once each.
- **Teammate boxes**: with Class colours On, a health event asks the game once, not twice,
  whether the teammate is connected and alive.
- **Show what you can dispel**: the log line of a read is built once, not at every read.
- **The Debug log**: the time text of a line is kept for the second it belongs to.
- **PocketProbe 0.11.2: the performance recording no longer starts by itself.** It starts only
  from **Start recording** in the probe's window, and the window says so. Until then the probe
  does not switch on Pocket Essentials' measuring, so having the probe enabled costs what it
  did before the recorder existed. A recording that is running still carries on over a reload;
  a logout ends it and the next login does not start one.

### Not done

Left as they were, because they could not be made without changing what shows:

- **The spell pictures' cooldown read.** The spec asks to read the darkening only for pictures
  on screen and to skip a second cooldown event in one frame. The game says the answer behind
  the darkening can only be trusted inside the cooldown event, so a picture read later (when
  its half shows) could be dark for the length of the global cooldown, and a skipped second
  event could miss a cooldown that started with it.
- **A teammate's class kept between health events.** In a fight the game can hide who a
  teammate is; today the box turns green then, and a class kept from before would stay
  coloured. The class is still asked every time.
- **The log's quest question for a new nameplate** is asked once instead of twice. It cannot be
  left out altogether: its answer is what decides whether a line is written.
- **A hidden spell picture's new texture** is still copied at once, not when its half shows:
  the cooldown and the darkening go by which spell is in the slot.

### Known

- The sharing of the target's state counts on the bar hearing a health event before its marks
  do (the order the game registered them in). With the other order each asks for itself, as
  before: nothing breaks, nothing is saved.
- While you walk, a minimap icon can sit up to half a pixel from its exact spot until the next
  update that moves it or until you stop.

## [0.33.0] - 2026-12-29

Sixty-second test build: two small pieces by the bars. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-29-0.33.0-count-and-combo-max.md`. This is a test build: the
Debug log switches itself on. PocketProbe 0.11.1 rides along unchanged.

### Added

- **Ammo and shard count** (Screen layout, More settings; experimental, Off). One small box
  under the left end of your bar: the item's own picture, a divider, the number. A class the
  game says uses ammo sees the ammo it has equipped; a warlock sees soul shards; every other
  class sees nothing, and nothing is made for it. The edge, the divider and the number turn red
  when you run low: ammo under 200, or no shard left (the shard's picture also dims then). With
  nothing in the ammo slot the box shows no picture and a red 0. It moves with "Slim bars, you
  and pet" in Arrange, takes no taps and has no tooltip. It listens for three of the game's
  events only while the switch is On and your class has a count; no timer. A number the game
  hides shows as a white `?`. Needs Slim bars. New file `SlimCount.lua`.
- **Combo points turn gold at five.** No switch: part of the combo gems. Each gem has a second,
  gold fill over the red one that the game itself fills only at five points, so the whole row
  turns gold when it is time for a finisher. The glow behind the gems is gold too. Under five
  nothing gold shows.

### Changed

- `docs/TESTING.md` 48, `docs/SCREEN-MAP.md` (the count's spot) and `docs/ARCHITECTURE.md`
  (three unverified rows: the soul shard's item number, what the game answers for ammo, and
  the gold fill's layer).

### Not done

- The spec also asks for a gold bar over "the small combo points (one wide bar)". That bar no
  longer exists: since 0.26.0 the combo points are always drawn as the five gems, so there was
  nothing to lay it over.

## [0.32.1] - 2026-12-28

Sixty-first test build: 0.32.0 with four fixes from its review, made before any device saw it.
**Not yet tested on a device.** This is a test build: the Debug log switches itself on.
PocketProbe 0.11.1 rides along unchanged.

### Fixed

- **Show what you can dispel: a sign that stayed after the party changed.** When a teammate
  with a sign left and the next one moved up into his box, the box kept the sign until one of
  the new teammate's own effects changed. At every change of the group each box is now asked
  to draw its teammate again, in a fight too.
- **Show what you can dispel: no reads that cannot matter.** Our own read (for the log, and the
  fallback) is skipped in a raid, where the boxes are hidden, and for a place nobody stands in.
  The log no longer has `read none` lines for empty places.

### Changed

- **Log lines that prove more.** Out of a fight a tap's line now ends `target changed` or
  `target not changed` (whether the target was that teammate right after the tap; in a fight
  nothing is compared and the line ends `in a fight` as before). Once a session the log says
  whether the sign takes taps (`dispel: the sign takes no taps`).
- `docs/TESTING.md` 47: what happens in a raid is said correctly, one more step (a window of
  the game's over the boxes must get the tap) and two things to know about taps.

## [0.32.0] - 2026-12-28

Sixtieth test build: two things for a healer, each behind a switch that starts Off, and
teammate boxes that fit the screen. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md`. This is a test build: the
Debug log switches itself on. PocketProbe 0.11.1 rides along unchanged.

### Added

- **Tap a teammate to target** (Screen layout, More settings; experimental, Off). A tap on a
  teammate's box targets that player, also in a fight. Over each box lies a button of the
  game's own kind for unit buttons, so the game itself does the targeting. Needs Teammate
  boxes. Switched during a fight, it changes when the fight ends: the game lets nothing about
  such a button be changed in a fight, so everything except the tap itself waits for the
  fight's end. A teammate who joins or leaves in a fight is handled by the game.
- **Show what you can dispel** (Screen layout, More settings; experimental, Off). A teammate's
  box takes the colour of a harmful effect your character can remove (magic blue, curse
  purple, poison green, disease brown): an edge, a light wash and a small sign in the top right
  corner, gone when the effect is. It is drawn by the game's own aura box, so it holds in
  fights. A character with nothing to dispel with sees no sign, by design. Needs Teammate
  boxes.
- Two self-checks for the saved file: `taps-not-made` (the switch is On, the boxes run, no
  button was made) and `dispel-refused` (the game refused its aura box; the sign is then drawn
  by us and is missing in fights).

### Changed

- **Teammate boxes are as wide as the room they have.** Four boxes now end before the outer
  left spell panel on the screen you really have: 66 wide at UI scale 100% as before, 51 at
  110%, never under 43 (the smallest comfortable tap). Larger Spell panel sizes make them
  narrower too (59 and 53 at 110% and 120% panels on a full-size screen). A change of the UI
  scale is followed without a reload. Under 60 wide the name stands 2 in from the edge, not 4.
- The **Teammate boxes** help text no longer says that tapping a box does not target.

### Known

- Nothing in this build has run on a device yet. The device steps are `docs/TESTING.md` 47:
  two players in one party, the healer's saved file decides.
- Whether the game shows and hides the tap buttons in a fight, whether a tap reaches the
  game's target action on this client, and how the game colours the edge, the wash and the
  sign are the device's to answer. The log says what happened (`taps:` and `dispel:` lines).
- The sign shows the first effect you can remove; a second one on the same teammate shows
  when the first is gone.
- At UI scale 110% teammate 4 no longer meets the outer left spell panel. At 120% the boxes are
  at their least width and the fourth still reaches it; that is reported, not fixed. The other
  overlaps of 0.31.0 at 110% are unchanged.
- A sign above a friendly player's head is not in this round.

## [0.31.0] - 2026-12-28

Fifty-ninth test build, the first of the "stabilise" rounds: no new features, only open items
mended, proven or removed (`docs/superpowers/plans/2026-12-28-game-plan.md`). **Not yet tested
on a device.** Spec `docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md`. This is a test
build: the Debug log switches itself on. Comes with PocketProbe 0.11.0.

### Changed

- **The layout fits the screen you really have.** Until now every spot was worked out for a
  screen of 1365 by 768 units, the size at UI scale 100%. At a bigger UI scale the screen has
  fewer units (1241 by 698 at 110%), and the layout did not know. It now reads the real size
  at login and whenever the UI scale or the display changes; a change in a fight is applied
  when the fight ends.
  - The **large timer icons** by the target and the **tracked buff icons** above your pet's bar
    were 62 units too far right at 110%. They are now counted from the bottom middle of the
    screen, like your bars, so they stand where they belong at any size.
  - On a screen of another size than 1365 by 768 the first login asks once for a reload ("The
    Screen layout was updated ... tap Reload now"). On a screen of that size the only thing
    that can ask is the chat's new height: if the chat no longer stays 170 high at your chat
    text size, the first login asks once for the same reload; if it stays 170, nothing is
    written and nothing is asked.
  - The **PE button**'s raised spot over the game's Battle.net notification is used only where
    it fits on the screen; where it does not, the button stands on the chat's top.
  - **Arrange**'s edge of the screen is the real edge. Moves you saved are kept as they are.
- **Chat height is a whole number of lines**, so the top line is no longer cut in half. The
  chat is never taller than before. The height is the most whole lines of your chat text size
  that fit in 170; changing the chat text size asks for one reload at the next login. A login
  where the line's height cannot be read changes nothing: the chat keeps the height it has.
- **The target's name gets the room that was empty** beside the level and the health number,
  so long names are cut later or not at all. The room is worked out from the real widths of
  the level and the health number, never less than before.
- **Proven rows leave the Experimental section**, with nothing else about them changed: No
  tooltips in fights, Free slots number, Status icon size, Quiet red errors, Smaller stun alert
  and Chat background. The quest list kept away in fights is recorded as
  proven too (192 fights on 0.30.8). Auto turn-in keeps its Experimental mark for now.
- **Quest mob marks** and **Spot your target** (enemy nameplates) were mended: since 0.28.0
  they never drew anything, because every nameplate on this game is "protected" and the addon
  skipped such plates. A protected plate is now used like any other; only a forbidden one is
  skipped. Our marks hang on the plate's health bar, or on the plate itself when the game
  refuses that. Both rows stay Experimental and Off until the device shows a sword on a quest
  mob and an arrow on your target.
- **A totem's time** (shaman): when the game does not hand over its timer, out of a fight the
  time is now set from the totem's start time and length; in a fight it is set right after the
  fight. The Debug log note names the step that failed.
- **Chat trace is slimmer.** With the row On: one line per pick, one when chat opens, one per
  Send and one when it closes (how long it was open and how many Sends).
- **A much lighter Debug log.** Lines that repeat without news (spell pictures drawn, empty
  slots, aggro, target bar shown or hidden, target plate, marks) are written the first time
  and then only when something changes. The "fight ended" line carries the counts instead
  ("fight ended: aggro changes 4, target changes 2"). On the owner's 18 sessions of 0.30.8
  these lines drop from about 11,450 to about 1,180.
- **Lighter in play:** the nameplate rows write their `plate added` and `quest pass` lines
  only on news; another addon's refused action writes one debug line per addon and action in a
  session (every refusal is still counted and saved); the spell pictures no longer build their
  `follows` line at every trigger press; and when the last quest helper is switched off,
  QuestieDB is asked to drop the rows it had read for us.
- From the last review of this build: the nameplate note for a refused anchor and the chat
  height note for a line that could not be read each name their reason in the Debug log, and
  the screen-size self-check always puts the layout's own size back.
- Three few-pixel misfits with Text at 16 are fixed: the health fill no longer covers the
  bar's top border, the totem slots fit inside the pet bar's row, and the fight swords and
  the zzz sit in the middle of their room.

### Added

- **A note when a chat window is out of place.** If one of the game's chat windows (the Combat
  Log, for example) was pulled out of the chat's tab row or minimized, typing from the Quick
  Menu can open in the wrong place. The first pick of a session, out of a fight, now says so
  in one chat line and names the way back: the game's Options, Social, **Reset Chat
  Positions**. The addon moves no chat window itself.
- Debug log, for chat reports: at every Quick Menu pick a `typing line:` line, and a
  `typing line at:` line whenever the places changed, say which chat window the typing line
  belongs to and where it is; every
  Send writes `sent (type X, N letters)`, a count only, never the words.
- Three more self-checks (ten in all): **layout-screen-small** lists what does not fit because
  of the screen's size, one finding per pair, with no chat line; **chat-window-loose** and
  **chat-box-astray** find a chat window out of the tab row and a typing line in the wrong
  place.
- `scripts/read-log.sh --report` has a "chat typing" line: opens, opens with a Send, Sends
  with 0 letters, and empty closes after more than 10 seconds.

### Removed

- **Fade other nameplates.** On this game an addon cannot fade the game's nameplates: the
  probe's try had no effect, and the game's own setting for it is not in this client. The row
  is gone and its saved switch is dropped.
- **The chat stuck check and its "Fix chat (reload)" button**, the once-a-second looks of the
  Chat trace, both "STUCK SIGN" lines and the watch for refused steps. None of them ever fired
  rightly on either device, and the keyboard fault they hunted belongs to the handheld's
  controller app. Chat trace, Late text note and the "In a fight" note on a pick stay.

### Probe 0.11.1 (testing only, its own zip: `PocketProbe-0.11.1.zip`)

- **Probe 0.11.1:** the probe no longer reloads without a tap, because the game refuses a
  reload that no tap asked for (on the device the reload after Check everything was blocked,
  with the game's "blocked from an action only available to the Blizzard UI" box). After Check
  everything the button reads **Save** and your tap reloads; the **fight check then starts by
  itself** a moment after your next fight starts (again in the fight after, if that one was
  too short), with one chat line when it starts and one when it ends; after it the button reads
  **Save results**. **Run all safe** and **Fight tests** now work while a recording runs (it
  pauses for them), a dim button says why when tapped, and the few words beside the Check
  button fit their place (the whole status is on the wide line under the rows). Pocket
  Essentials 0.31.0 itself is unchanged.

### Probe 0.11.0 (testing only, its own zip)

- **Two taps answer everything the probe can ask by itself:** Check everything out of a fight,
  the round Fight button in a fight, then Save results.
- New in those two taps: a survey of what the game lets an addon read (health, buffs,
  cooldowns, casts, threat, totems, nameplates, quests, bags, chat windows), recorded as
  plain / hidden / nothing / raised, never by value where a value could be personal; and trials
  for this round's open questions (a frame of ours on a protected nameplate, a button of ours
  shown and moved in a fight, a bar filled from a hidden value, a text's line height).
- Checks that need a situation (a vendor, a quest window, an invite and so on) wait for it and
  run by themselves the first time it comes up, only where they change nothing. The panel's
  status line says what is still left.
- The nine "May an addon call ...?" trials really act, so they stay behind their own buttons.
- The plate fade trial was dropped (probe 0.10.4, folded into this release).
- From the last review of this build: the quest window's check waits for a real quest window
  (a talk with an innkeeper or a flight master no longer uses it up); a button of the probe's
  whose mouse does not read as switched off stays hidden; and whatever a fight kept the probe
  from putting back is put back once, when the fight is over.

### Known

- Nothing in this build has run on a device yet. The device steps are `docs/TESTING.md` 46.
- **At UI scale 110% (1241 wide) four overlaps are reported, not fixed.** They wait for the
  mockup round: the buff timer bars lie over your bar, the pet bar and the pet buffs; the focus
  frame meets the game's quest list (only while that list shows); in a party the outer left
  spell panel meets teammate 4; in a raid the XP bars meet the raid frames' corner. At 120%
  there are more (`docs/SCREEN-MAP.md`, "Smaller screens").
- Whether the sword and the arrow really show on nameplates, in a fight and out of one, is the
  device's to answer. The log says which anchor was used (`marks anchored to the health bar`
  or `marks anchored to the plate`).
- The chat window note rests on one photo of the second player's screen; his saved file will
  say whether a loose chat window was the cause.
- Setting a totem's time from numbers is new to the addon and has not run on a shaman.

## [0.30.8] - 2026-12-26

Fifty-eighth test build. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-26-0.30.8-holiday-feedback.md`. This is a test build: the Debug log
switches itself on.

### Added

- **Status icon size** (Screen layout, More settings): 100% to 250% in steps of 25%, 150% by
  default, for the resting zzz, the swords in a fight and the PvP marks. A change shows at once,
  in a fight when it ends. At 250% the zzz's letters and your own PvP mark are held a little below
  full size so they fit (your mark 36.6 instead of 40 at the default panel size).
- **Refused actions of other addons** are saved while Catch all errors is On: a refusal that
  names another addon is kept under Other errors with the addon's name and the action.
  `scripts/read-log.sh` lists them.
- **Chat lines about the debug log filling up**: at 50%, 75%, 90% full and when full, and a
  reminder at login from 75%. `scripts/read-log.sh` folds repeated lines and says how full the
  log is.

### Changed

- **Quest list**: while its row is On the game's quest list is fully see-through and shrunk at
  once, in a fight too (it used to come back in every fight); out of a fight it is also hidden as
  before.
- **Debug log** holds 120,000 lines (about 10 MB) instead of 6,000. Nothing is tidied on the
  device; the oldest line is replaced when the log is full.

## [0.30.7] - 2026-12-22

Fifty-seventh test build. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-22-0.30.7-cleanup-round.md`. This is a test build: the Debug log
switches itself on. Comes with PocketProbe 0.10.3.

### Added

- **Buff icon size** (Screen layout, More settings; Experimental, Small by default): your tracked
  buff icons above the pet's bar at Small (about 7 fit, the 0.30.6 look), Medium (about 5) or
  Large (about 4). Bigger icons move the chat up by 8 or 16. The help says to put the buffs you
  always have first in Cooldown Settings: the game keeps a place for every buff on its list.
  Applies after a reload.
- **Late text note** (Quick Menu tab; Experimental, Off): if your handheld keyboard hands over
  part of a message after Send, one line in your chat window says so ("press Send again"). It
  never sends or types anything.
- Chat trace (Help tab, still Off by default): "text arrived: N letters" and "text arrived after
  Send: N letters" lines, a count only, never the words.
- PocketProbe 0.10.3: "Cooldown Settings layout" in Check everything reads the size and a
  checksum of the game's Cooldown Settings layout data (never its contents, never writes), so two
  characters' files tell whether those layouts are kept per character or per account.

### Changed

- The gold block of the settings scroll bar can be held and dragged; a tap on it no longer pages.

## [0.30.6] - 2026-12-22

Fifty-sixth test build. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-22-0.30.6-walking-npcs-and-buff-row.md`. This is a test build:
the Debug log switches itself on.

### Added

- **Walking NPCs on the map.** A quest target that walks a route (Rexxar, and about 170 Horde
  and 130 Alliance quests: hand-ins, people to talk to, patrolling mobs to kill or loot) now shows
  its route: a line on the world map with one icon to tap, a trail of dots on the minimap. The
  arrow points at the nearest part of the route. Routes are not merged or cut by "Merge icons
  closer than" or "Spots per objective".
- **Reset dungeons** in the Quick Menu (its own switch, Experimental, Off): opens the game's own
  "Reset all instances?" box; A answers it. Dimmed, with the reason, inside a dungeon, in a group
  you do not lead, or in a fight.
- **Pet buffs** (Screen layout, More settings; Experimental, Off): your pet's buffs and debuffs,
  four at most, right above its bar, drawn by the game's own aura box so they can stay in a fight.
- **Big cooldowns: Always / In fights only** (Screen layout): the game's large cooldown icons on
  the target's side can show only in fights, freeing that spot out of combat.
- **Back to the built-in spots** (Screen layout tab): two taps put every piece back, clear this
  character's moves and reload.
- Debug log: "quest <id> is not in the quest data" for a quest in your log that the quest data
  does not know, so saved files list the Forever quests still missing.

### Changed

- **The arrow names the dungeon:** while it points at a dungeon's entrance it says "Inside
  <dungeon>". A quest you just took no longer says "no known location" for a moment.
- **Your buff icons moved off the chat's typing line:** into the free strip just above your pet's
  bar, a little smaller, after the pet's four places. The chat, the buff bars and your bars stay.
- **Arrange without the switch:** the row "Arrange it yourself" is gone. Tap Arrange; if arranging
  is not active yet, a second tap reloads and the move window opens by itself.
- **Quest data QuestieDB 1.1.16** (was 1.1.7): 63 more quests, 89 more with map spots.

## [0.30.5] - 2026-12-21

Fifty-fifth test build: 0.30.4 with three test switches for the minimap outline, and probe
0.10.2. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-21-0.30.5-minimap-outline-tests.md`. This is a test build: the
Debug log switches itself on.

### Added

- **Outline test** switches on the Quests tab, under Blue quest areas (Experimental, Off; seen
  only with Show experimental features On): **set again** (the minimap's quest areas are hidden
  again 5 and 15 seconds later), **tiny values** (almost invisible instead of fully invisible),
  **blank pictures** (the quest area pictures swapped for the game's own blank one). They are
  there to find which one removes the pale outline the minimap keeps around quest areas with
  Blue quest areas at Hide. Off needs a reload.

### Probe 0.10.2

- Check everything leaves out the two trials that raise a test error on purpose, so it no
  longer pops the game's error box. They still run from their own rows.

## [0.30.4] - 2026-12-21

Fifty-fourth test build: 0.30.3 with a tidier settings window and a simpler rule for chat in a
fight. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-21-0.30.4-experimental-switch-and-fight-picks.md`. Same download
as probe 0.10.0. This is a test build: the Debug log switches itself on.

### Added

- **Show experimental features** (General tab), Off to start. While Off, the features not yet
  proven on the handheld are hidden on every tab, so only the proven ones are offered. A
  feature you already switched on always stays visible, so nothing runs without a row to turn it
  off. On shows everything as before. This row switches nothing on or off by itself.

### Changed

- **Mount square** and its **Mount** row are proven (used on the device) and no longer marked
  Experimental.
- **Chat in a fight** (Gamepad UI on): a tap on a channel or a whisper name during a fight now
  does nothing but say so ("In a fight / Try again when it ends", and one chat line). Opened in
  a fight, the Quick Menu dims those buttons. Nothing waits for the fight's end any more, so no
  button is lent to chat after a fight you may have forgotten about.

### Removed

- The row **Chat fight notice** (its saved value is ignored).

### Probe 0.10.1 (same release, PocketProbe.zip replaced)

- Fixed: the probe window showed only the Errors tab and nothing else. A name clash in 0.10.0
  (the Check everything button's labels took the name of the tabs' colour) made drawing the
  second tab fail on the device. The offline stand-in for `SetColorTexture` now refuses what the
  game refuses, so the tests catch this.

## [0.30.3] - 2026-12-21

Fifty-third test build: 0.30.2 with three chat changes. **Not yet tested on a device.** Specs
`docs/superpowers/specs/2026-12-21-0.30.3-chat-picks-set-the-channel.md`,
`docs/superpowers/specs/2026-12-21-battle-net-whispers.md` and
`docs/superpowers/specs/2026-12-21-chat-deep-trace.md`. This is a test build: the Debug log
switches itself on.

### Added

- **Battle.net whispers in the Quick Menu.** A Battle.net friend who whispers you (or whom you
  whisper) is listed with the other whisperers, with a blue **BN** after the name, the same
  mark and the same badge. A tap sets a Battle.net whisper to that friend; press A and type.
  The friend is remembered by BattleTag in this character's own saved file, so they are still
  there after a reload or a new login. A friend no longer on your Battle.net friends list, or
  while Battle.net is not connected, is drawn greyed and a tap only says so.
- **Probe 0.10.0** (testing addon only, `PocketProbe.zip`): **Check everything**. The probe
  window opens on one button in its title bar. Out of a fight, one tap runs every safe trial,
  then the risky ones (the chat box trials last), and saves by itself (the game reloads once).
  Then, in any fight, the round Fight button runs the fight trials, chat box included; after the
  fight the Probe button reads **Save results**. New trials: two snapshots (the chat box and the
  game's controller around it; the setup) and an **Experimental** area that checks the game calls
  behind the features still marked Experimental (free bag slots, mount list, chat background,
  low-health colour, range fade, class colours, nameplates, quiet red errors, no tooltips in
  fights, reading text, queue alert, graphics settings, stun alert). Results from 0.9.0 are
  cleared once, as for every new probe version.
- **Chat trace writes much more** (Help tab, Report a problem; Debug log on). One frame after each
  chat box step it writes what the chat box and the game's controller code look like (channel
  kind, focus, which window the controller has focused, what A and X do, whether the Send footer
  is up, whether anything is typed), once a second while chat is in use (only when something
  changed), and a `STUCK SIGN` line when the controller keeps the chat window after it lost the
  focus. Never the text or names. Nothing of it runs while Chat trace is Off.

### Fixed

- **The Say button sent to a Battle.net friend.** The Help tab's test switch **Chat: A only**
  (from 0.28.0) stopped a tap in the Quick Menu from setting the channel, so the message went to
  the last channel used, such as a Battle.net whisper you had just replied to. Its prompt also
  said X picks the channel, but the chat box's X opens the Chat Channels window, which cannot
  switch to Say. The switch is gone: Say, Party, Guild, Yell and the whisper names always set
  their channel, even if the switch was saved On.

## [0.30.2] - 2026-12-20

Fifty-second test build: 0.30.1 with one new setting for controllers in Switch style. **Not yet
tested on a device.** Spec `docs/superpowers/specs/2026-12-20-0.30.2-button-style.md`. This is
a test build: the Debug log switches itself on.

### Added

- **Button style** (Screen layout tab, under Spell panel size): **Xbox** or **Switch**. A
  controller in Switch style has A on the right, B at the bottom, X on top and Y on the left,
  and the game still reads A as the bottom button, so each spell picture sat one place away
  from the button that casts it. With **Switch** the four face-button pictures of every spell
  panel are drawn where the hand presses. The d-pad pictures do not move. Xbox is the default
  and draws everything as before. Applies after a reload.
- Only the pictures move. Which button casts which spell is the game's doing and is not
  changed, and nothing is written to the game's layout or key bindings.

## [0.30.1] - 2026-12-19

Fifty-first test build: 0.30.0 with its settings regrouped and reworded, nothing else. **Not yet
tested on a device.** Spec `docs/superpowers/specs/2026-12-19-0.30.1-experimental-sections.md`;
device test `docs/TESTING.md` 44. This is a test build: the Debug log switches itself on.

### Settings

- **An Experimental section on every tab.** The helpers that have passed a test on the
  handheld come first. Below them, under the title **Experimental**, come the ones that
  have not yet, with the line "New, and not yet proven on the handheld. Off until you
  switch them on." The Social and Combat tabs start with it, since all their switches are
  new. A tab with nothing new has no such section.
- **Experimental rows last inside a card.** In a proven card, rows still marked
  Experimental (for example the four new rows under Screen layout's More settings, or
  Mount square on the Quick Menu card) now sit at the bottom of the card under a small
  **Experimental** heading.
- Nothing is hidden, nothing switches on or off, and no saved setting changes. The orange
  "Experimental" word stays on each new card and row. The General and Help tabs and the
  setup guide keep their layout.
- **Explanations across the settings.** Most rows now have a short grey line under their
  name that says what they do, what they need (for example "Needs Slim bars") and when a
  change counts. A row whose change needs a reload says "Applies after a reload.", and
  "Reload the interface" on the General tab says what a reload is. Several card lines were
  made plainer and shorter, and the Help tab's test rows (Chat trace, Chat: A only and,
  in a test build, Start as a new player) sit under a small **For testing** heading. The
  Quick Menu's **Mount** row now sits right under Mount square, which it belongs to.
- **Four rows renamed** (only the names; your settings stay): "Step aside without the
  Gamepad UI" is now **Pause without the Gamepad UI** (its status line starts "Paused:"),
  "Frame cap" is now **Frame rate limit**, "Blizzard blue quest haze" is now **Blue quest
  areas**, and "Use my layout" is now **Use the Pocket layout**.
- Debug log: once per tab per session, a line such as
  `settings: quests experimental 1 cards 3 tweak rows`.

## [0.30.0] - 2026-12-17

Fiftieth test build: the 0.30.0 round, built on top of 0.29.0, so one download
carries both. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md`; device test
`docs/TESTING.md` 44. This is a test build: the Debug log switches itself on.
Every new switch starts Off, is marked Experimental and is not offered by the
setup guide. There is no pause, no "hold a button to skip" and no new key
binding anywhere: a switch is On or Off.

### Rules for things that act on their own

- Nine rules now bind everything that acts without a button press (PRD.md, "Automation
  rules"): never in a fight; one try; never choosing for you; looking again right before
  acting; one short line on screen; On or Off only; everything it runs goes through the addon's
  error catcher, and every game call is checked against the game's own source or listed
  as unverified; its own switch, Off and marked Experimental, with no player names in the
  log; and never closing or clicking the game's own boxes. If the game refuses a call, the switch stops
  acting, its row reads "The game does not allow this here." and the game's own message
  shows once. The saved switch is left as you set it, and the note is forgotten when the
  addon's version changes. The new shared guard is `Auto.lua`.
- **Probe 0.9.0** (testing addon only) can ask the game first whether an addon may make
  each of these calls (see "The probe" below).

### Quests

- **Auto turn-in** (new, Off): when you talk to a quest giver, finished quests are handed
  in, up to five per visit, with one line "Handed in: <quest>". It leaves the page to you
  when the quest offers any choice of reward (even a single one), takes gold or currency,
  needs an item that is not a quest item, or when your bags have no room for the reward
  ("Bags full: hand this one in yourself.") or cannot be read ("Could not check your bags:
  hand this one in yourself."). It does nothing in a fight, and it never touches the game's
  quest window.
- **Auto accept quests** (new, Off): takes every quest the NPC offers, timed and escort
  quests included. Nothing is filtered out: grey, repeatable, shared and item-started
  quests are all taken, and full bags do not stop it. One line "Accepted: <quest>", and
  after five in one visit "...and left the rest." It leaves a page open only where it cannot
  or must not press Accept: the game already took it, the game would ask you to confirm
  (a PvP-flagged quest), the quest log is full, or something could not be read.
- **Reading text size** (new): Normal, Large, Larger or Largest for quest, mail and book
  text. Not yet known: whether mail, books and the greeting at an NPC follow, whether the
  game puts its own sizes back at a reload, and whether Largest is too big for the quest
  window.

### Social (a new, eleventh tab)

- **Decline duels:** declines a duel only from a stranger (not in your group, not a friend,
  guild member or Battle.net friend), only while the game's ordinary duel box is up, and
  never a duel to the death.
- **Accept invites from friends and guild:** after "Joining the group in 3 s." Not in a
  fight, not when you are already grouped and not if it would drop you from a queue.
- **Accept summons:** only from a friend or guildmate who is in your group; "Summon to
  <area> in 3 s." Not in a fight, on a flight or in a dungeon.
- **Accept resurrections:** only from someone in your group and never with resurrection
  sickness. It waits 3 seconds, or 8 for the kind of box whose Decline button the game
  locks for 5 seconds ("Accepting the resurrection in 8 s."). It cannot see who is waiting
  where you get up.
- **Decline invites from strangers:** the other player sees a decline. It lets the invite
  through when you are on the group board, have a group-finder application or invitation
  out, whispered with that player in the last 10 minutes, are already in a group, or
  anything could not be read. With the Queue and invite alert on, its countdown ends as
  soon as the invite is declined.
- Names are compared whole: names on Forever have a first and a last name. The addon never
  closes the game's own boxes, so a box may stay on screen after it accepts; the test asks
  you to say so if you see that.

### Vendors and bags

- **Auto repair** waits for a fight to end and repairs only if you are still at the same
  vendor. It says "Repaired for X." only once the cost has really fallen, otherwise "The
  repair did not go through."
- **Bag sorting** does nothing in a fight. **Sell junk** also stops when a bank, mail or
  guild bank window is showing.
- **Free slots number** (Bags tab, new, Off): a number next to the Sort button on our bag
  window. It shows only while Bag sorting is on.

### Chat

- **Keep chat over a reload** (new, Off): saves the last 100 lines of each chat window
  (other players' messages included; never the combat log) in your character's saved file,
  and puts them back behind the new lines after an "-- earlier --" line. It pauses in a
  fight. The game's windows hold 128 lines and that is not raised.

### On the screen

- **Class colours** (Screen layout, More settings, new, Off): friendly players' health on
  our slim bars and team boxes is drawn in their class colour. Enemies, NPCs and pets are
  unchanged, and the dead, offline and low-health colours still win.

### Game fixes

- **Graphics steps** (new card, Off): eight rows (Ground clutter, View distance, Shadows,
  Particles, Spell effects, Ambient shading, Water, Frame cap), each shown only if this
  device has the setting and lets an addon change it. **Lighter on the handheld** sets
  several of them lower at once; **Back to the game's settings** puts back only what is
  still ours and never overwrites a later change by you or the game. Render scale and
  anti-aliasing are never touched. The card says to press Back before you remove the addon.
  No claim is made about battery.

### The probe (PocketProbe 0.9.0, testing only)

- **List the graphics settings**; nine "May an addon call ...?" buttons (DeclineGroup,
  AcceptGroup, CancelDuel, AcceptResurrect, ConfirmSummon, CompleteQuest, GetQuestReward,
  AcceptQuest, RepairAllItems), each pressed by hand with nothing pending; **Does ChatFrame1
  have BackFillMessage?**; **Read the quest auto-accept and PvP answers**; **Look at the
  shapes of names** (lengths only, never a name). The panel has twelve tabs. A call the
  game silently ignores reads "allowed".

### Not built

- What was left out, and why, is in
  `docs/superpowers/ideas/2026-12-17-backlog-after-0.30.0.md`.

## [0.29.0] - 2026-12-16

Forty-ninth test build: the 0.29.0 round after test 42. **Not yet tested on a
device.** Spec `docs/superpowers/specs/2026-12-16-0.29.0-after-test-42.md`; device
test `docs/TESTING.md` 43. This is a test build: the Debug log switches itself on.

### Chat

- **Chat background** is now Off, Light, Medium or Dark (25, 40 or 60 percent) and
  starts at Light. It no longer adds 10 to your value, which had made one chat 85
  percent dark. A saved value above 60 becomes Light with one reload; a colour you
  set with the game's own colour picker is left alone and shown as "Custom (NN%)".
  The Chat tab's dot follows the row, and it works with the Quick Menu off. Still
  Experimental.
- The **Chat tab** now holds Chat text size and Chat background. **Chat stuck check**
  has no row any more (it is always on with a chat-opening piece). **Chat trace** and
  **Chat: A only** moved to Help, under "Report a problem".

### Quick Menu

- **Quick Menu** is a new tab with four separate switches, in the order of the
  window: Talk in, Quick messages, Whispers and Mount square (Mount square is still
  Experimental). The PE button opens the window when any is on and shows only those
  pieces; with none on it opens the settings. Quick messages go to your group as in
  0.28.0 (instance group, raid, party, otherwise Say), whether Talk in is on or off.
- Your old choice is carried over once: Chat picker On switches on Talk in and
  Whispers; Chat picker Off switches all four off. The setup guide's "PE button and
  chat: Yes" switches on Talk in, Whispers and Quick messages. Ten tabs fit; Vendors
  stays its own tab.

### On the screen

- **Menu background** is measured from the menu's items, not from the gold glow
  around the picked item, and shows on every menu. The Debug log says whether the
  panel is healthy, collapsed (with its size) or unread, and where it attached.
  Still Experimental.
- **Map size**: the target buttons slide outward and the LB and RB wheel pieces lift as
  the map grows. Nothing needs moving by hand up to 110% on the round map and 100%
  on the square map. Above that a line under the row says: "Above N%, the map
  covers nearby pieces. Switch on Arrange it yourself to move them." The pieces move at
  the reload, together with the map; pieces you moved yourself stay put.
- **PE button**: with the Screen layout, Slim bars and Place the game's timers all
  on, its default spot is higher, so the game's Battle.net notification (a friend
  comes online, and so on) no longer covers it. Everywhere else it stays where it
  was: without those three, if you moved the button, use another position, or have
  Controls reminder On or are in a raid.

### Promotions

- **Screen layout** and **Quest XP preview** lose the Experimental tag. Quest XP
  preview switches itself On once for anyone who never touched it. Quick messages is
  a normal Quick Menu piece.

### Nameplates

- Only Debug log lines, no change in behaviour: the game's nameplate settings, why a
  plate could not be used (once per plate, with its side, also for plates already up
  when a switch goes on), the first plate the game sends and the first one the addon
  takes on, and "enemy plates are on in the game; none tracked yet". This is to find
  out why the three nameplate features show nothing.

### Clean-up

- About 2,200 lines of the old batch switches are gone, and 34 old saved switches
  (33 that were forced on and one unused) are dropped from the saved file. The Combat tab lists each row once. The chat trace
  folds the burst of focus lines at login into one, and the quest list's "nothing
  changed" line comes at most once a minute.

## [0.28.0] - 2026-12-15

Forty-eighth test build: the 0.28.0 quality-of-life round. **Not yet tested on a
device.** Spec `docs/superpowers/specs/2026-12-15-0.28.0-qol.md`; device test
`docs/TESTING.md` 42. This is a test build: the Debug log switches itself on.
Every new feature starts Off and is marked Experimental.

### Chat

- **Why typing stops working.** Four rows on the Chat card to find out why chat
  stops taking keys after a few messages:
  - **Chat trace** writes each step of the game's chat box to the Debug log (shown,
    focus, sent, hidden; the chat type only, never your text or a name), and every
    "Interface action failed" from a pick until 10 seconds after the box closes.
  - **Chat fight notice**: a pick in a fight shows "In a fight / A will open chat
    when it ends". When the fight ends, A is lent only if the pick is at most 30
    seconds old and the chat box is still closed.
  - **Chat stuck check** looks once, a second after the chat box closes. If the game
    still holds the chat window, the log says so, one chat line tells you, and the
    Chat picker shows a **Fix chat (reload)** button. It never reloads by itself.
  - **Chat: A only** is a test switch: a tap lends A but sets no channel; you pick
    it with X in the game's own chat box. If chat stays healthy with this On, the
    channel the addon sets is the cause.
- **Quick messages** (Chat card): the picker's window gets three chips under "Talk
  in", Hello ("Hi everyone!"), Bye ("Thanks, take care. Bye!") and Handheld ("I'm
  playing on a handheld, so my replies may be slow."). One tap sends the line, no
  keyboard. It goes to your instance group, raid or party, else Say, and the heading
  shows where. It refuses in a fight and where the game blocks addon chat; the same
  line cannot go again for 10 seconds (any two lines need 3 seconds between them).
- **Chat background** (Chat card): sets how dark the chat windows' own background
  is, the same saved value as the game's "Background opacity". The first time you
  switch it On it starts at your current value plus 10. Each change asks for one
  reload (tap **Reload now**); the game then loads the darkness itself and keeps it.
  With the Screen layout on, the game's chat box now shows behind the chat while
  this row is On (the layout no longer hides it). Off puts back this character's
  own value (also after a reload) and the layout hides the box again. It waits for
  a fight to end.

### On the screen

- **Menu background**: the dark panel now sits behind the quest menu's items (Share
  Quest, Share in Chat, Abandon Quest) with the Gamepad UI on, instead of a small
  pill at the menu's corner. No new switch: it is part of Menu background (Game fixes
  tab), which must be On. It still only reads the game's menu.
- **Debuffs drawn by the game** (Screen layout, More settings): the game's own aura
  box draws your and your pet's debuffs in the same spot, six 40-pixel icons with the
  game's countdown numbers, so they no longer vanish when a fight starts. Tapping or
  hovering them does nothing. "Your debuffs" (Auto, On, Off) still decides whether
  they show. If the game refuses its box (the log says so), the old icons are back.
- **Low-health colour** (Screen layout, More settings): your target's bar turns
  violet once its health is under 20%, also in fights.
- **Fade teammates out of range** (Screen layout, More settings): a teammate's box
  turns half see-through while they are too far away for your spells. Nothing ticks;
  it waits for the game's range message.
- **Quest XP preview** (Quests tab, Small tweaks): a lighter band on your XP bar, as
  long as the XP of the quests you have finished but not handed in. It hides when the
  game shows another bar or gives no XP number.

### Fights

- **Combat tab** (new, after Screen layout) for the fight helpers.
- **Spot your target** (Combat, Small tweaks): a bright arrow above your target's
  health bar. The marks and the arrow follow the game's reused nameplate parts.
- **Fade other nameplates** (Combat, Small tweaks): its own switch, apart from Spot
  your target's arrow. While you have a target, the other enemy bars are at half
  strength. Friendly bars are left alone. A faded bar always goes back to full when
  it leaves the screen or the switch goes Off.
- **No tooltips in fights** (Combat, Small tweaks): the tooltip boxes the controller
  cursor keeps opening close at once in a fight; out of a fight they work as usual.
- **Quest mob marks** (Quests tab, Small tweaks): a small yellow sword on the health
  bar of an enemy you need for a quest, also in a fight. Open world only, and only
  while the game's enemy health bars (nameplates) are on.

### Game fixes

- **Quiet red errors** (Small tweaks): hides the red fight messages in the middle of
  the screen (not enough energy or rage, out of range, ability not ready, no valid
  target) and their voice lines. Inventory full, quest log full and You are dead still
  show. Off puts the game's own settings back exactly. Three message kinds (wrong
  facing, wrong position, no target) have names we could not confirm for this game; if
  it does not know them, those messages still show.
- **Smaller stun alert** (Small tweaks): the box for stuns and fears shrinks to 70%,
  using the game's own size slider in your Screen layout, so it needs the Screen
  layout and one reload, and waits for the end of a fight and for Edit Mode to close.
  Without the Screen layout the row says where the game's slider is. Off puts the
  size back as your layout had it.
- **Queue and invite alert** (Small tweaks): a big countdown at the top of the screen
  and a chime when a party invite (60 seconds) or a battleground is ready, and the
  chime again with 10 seconds left. It goes away when you answer and never accepts for
  you. Forever seems to have no dungeon-finder pop, so the party invite is the one you
  will most likely see.

### Your own art, no borrowed parts

- **New quest objective icons**: the kill (sword), loot (sack) and use (cog) icons on
  the map, the minimap and the quest mob marks are now pictures of our own: a bright
  coloured coin with a bold dark symbol and a dark rim, easy to read on any ground.
- **Loot sparkles** was rewritten from the game's own files. It works as before.
- The credits now name QuestieDB only: everything else in the addon is our own.

### Settings

- A **Small tweaks** card at the bottom of a tab: each small On/Off tweak is one line
  instead of a full card.
- A row marked Experimental starts its grey help line with the orange word, like the
  cards. Nothing is switched on by this.

### Tests

- The online test run no longer fails on the log reader's exit-code check (the
  GitHub job's fix).

## [0.27.0] - 2026-12-15

Forty-seventh test build: 0.26.0 made safer before its device test. It holds
everything in 0.26.0 below (which never went to the device on its own), plus
a safety round found by eight reviewers reading the whole addon. **Not yet
tested on a device.** Spec `docs/superpowers/specs/2026-12-15-0.26.0-hardening.md`.
Nothing you see in play changes, apart from the focus frame and the wording
below. This is a test build: the Debug log switches itself on.

### Safer

- **Layout changes wait for Edit Mode to close.** Switching Screen layout off,
  Rebuild the layout and the addon's own layout updates no longer write while
  Edit Mode is open: they wait until you close it (and the fight ends), then
  run.
- **No put-back at every login.** The addon now knows your layout from the
  first moment of a login, so it no longer puts the game's screen back and
  places everything again each time you log in.
- **The focus frame moved** a little left and up, clear of the quest list. A
  layout made before this is updated once, with one reload. If you moved the
  focus frame yourself in Arrange, it stays where you put it.
- **Debug log off when you move to a release.** A release build switches off
  the Debug log a test build switched on, once. Its lines stay; if you switch
  it on again, it stays on.
- **Bigger bag switches off more safely.** Each step of putting the game's bag
  back runs on its own, so one problem no longer skips the rest, and the bag's
  size is forgotten only after it was put back.
- **The A button is given back safely** when the chat prompt closes.
- **Less work in fights.** Your debuffs on the target are redrawn at most once
  a frame, combo points only when they change, and spell pictures you cannot
  see right now catch up when they show. Nothing looks different.

### Wording

- One name each: **Screen layout** (the switch, its tab, the setup guide page
  and chat lines) and **PE button** (was "round button").
- **Rebuild the layout**: the button reads **Tap again** while it waits for
  the second tap, like Remove and Reset.
- Short grey help lines under Your debuffs, Place the game's timers, Arrange
  it yourself, Arrange the screen and Step aside without the Gamepad UI.
- The Help tab's **Testing** card is now **Report a problem**. Tabs are always
  named "Settings, Help tab" and so on.
- When the game blocks an action, chat says so once a session and names no
  code (the Help tab keeps the details). `/qd blizz` is gone.

### Also

- The licence (`LICENSE`) and the credits (`CREDITS.txt`) are now in the addon folder.
- The offline tests all follow today's settings; tests of paths players can
  no longer reach are gone.

## [0.26.0] - 2026-12-14

Forty-sixth test build: the clean-up. The settings are short again, the addon
puts your layout back by itself, and it collects its own evidence while you
play. **Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-12-14-0.26.0-cleanup.md`. It sits on top of
0.25.0. This is a test build: the Debug log switches itself on.

### Changed

- **The 37 test rows of 0.22.0 to 0.25.0 are gone from the settings.** What 33
  of them did is now simply part of the addon. Four stay as ordinary settings:
  **Teammate boxes**, **Hide the game's quest list**, **Place the game's
  timers** and **Step aside without the Gamepad UI**. The first login after
  0.25.0 may ask for one reload.
- **The Controller tab is "Screen layout"** and holds about eleven rows: Slim
  bars, Map look, Map size, Spell panel size, Teammate boxes, Hide the game's
  quest list, Your debuffs, Place the game's timers, Arrange it yourself,
  Arrange the screen, Use my layout (only while another layout is active),
  Rebuild the layout, and **More settings** (Show / Hide). More settings
  holds Names on the bars, Ranged timer, Main hand timer, Off hand timer,
  Controls reminder, Controls reminder in a raid, Map buttons, Step aside
  without the Gamepad UI and Remove the old shared layout. "Buff timer bars"
  is removed; it had no effect any more.
- **Eight tabs, not ten.** Quest icons and Quest arrow are one tab,
  **Quests**. Errors and Debug log are one tab, **Help**.
- **A layout for each character, always.** Each character has its own Edit
  Mode layout, named after it.
- New installs start with Slim bars On and Step aside Off.
- The login lines in the Debug log that listed every row are one line,
  `layout settings: ...`.

### Added

- **Your layout comes back by itself.** A login that finds the game's own
  layout active, where yours was active before, switches back and asks for
  one reload. A layout you picked yourself in Edit Mode during play is left
  alone; one the game makes while Edit Mode is closed is switched back at
  the next login. The switch back is skipped while the Gamepad UI is off, and
  stops after two logins in a row that had to switch back (the third leaves
  the game's layout and says so in the log). **Use my layout** on the Screen
  layout tab does the same on a tap, and works whenever it is shown: while
  the layout is on, another layout than yours is active and no switch of
  ours is waiting for its reload. A tap waits out a fight and asks you to
  close Edit Mode first if it is open. **Rebuild the layout** switches back
  too.
- **Remove the old shared layout** (under More settings): removes the
  "Pocket Essentials" layout from Edit Mode once your character has its own.
- **Flag this.** A button at the end of the PE button's window (while
  **Chat picker** and the Debug log are on), and on the Help tab (the **Flag
  this** row, button **Flag**). Both close
  their window first, so a screenshot shows the screen. One tap marks the moment in the Debug log and records where every
  piece is. It replaces "Mark a test section" and "Save a snapshot".
- **The addon checks itself** while the Debug log is on: the layout not
  active or not placed, a piece off the screen, pieces that newly overlap,
  your own bar missing, a refused action, a new error. What it finds goes in
  the log; for something you could see, one chat line asks for a screenshot.
- **Start as a new player** (Help tab, test builds only, two taps, out of a
  fight and with Edit Mode closed): first makes the game's Gamepad layout
  active if ours was, and removes this character's "<name> -PE" layout and
  the shared "Pocket Essentials" layout; then switches every feature off so
  the game's own settings come back; then clears the addon's saved settings
  (the Debug log stays) and reloads into the setup guide. Other characters
  keep their own layout.
- **Coin on junk** (Bags tab, Bigger bag card, On by default): a small gold
  coin on every item in the bag that Auto sell junk would sell.
- `scripts/read-log.sh --report <file or folder>`: a one-screen summary of a
  saved file (sessions, flags, what the checks found, errors, what came up in
  play and what never did).

### Removed

- `scripts/rows-off-diff.sh` and `tests/sidebyside/`: with the rows folded in
  there is no "every row Off" build to compare with.

### Known

- Removing a layout and the switch back at login have not run on the device
  (`docs/ARCHITECTURE.md`, "Unverified API").
- The code a folded-in row no longer reaches is still in the files; removing
  it is a later change that alters nothing in the game.
- The bag's short first row of slots is unchanged.

## [0.25.0] - 2026-12-03

Forty-fifth test build: room on the screen, your teammates, raids, timers by
side, and marks you can read. Nine new rows. **Every new row starts Off, so
installing this changes nothing on screen until you turn a row On. Not yet
tested on a device.** Spec `docs/superpowers/specs/2026-12-03-0.25.0-layout.md`
(with "As built"). It sits on top of 0.24.0.

### Added

- **A "0.25.0" heading under the 0.24.0 rows** on the Controller tab, with its
  own **Turn all on** and **Turn all off**, and a fourth line in the Debug log
  at every login: `batch: 0.25.0 rows: b25Party=off b25Raid=off ...` (every
  row).
- **Teammate boxes.** In a party, four boxes in the lower left corner, one for
  each teammate (never you): the name, health with its percent, a thin power
  strip in the power's colour, and grey with "Dead" or "Offline". They only
  show information; a tap on them does nothing yet. The game's own party
  frames become see-through.
- **Raid frames in the top corner.** In a raid or a battleground the boxes
  hide and the game's raid frames stand in the top left corner, one column
  for each group, at the game's smallest size. A new setting, **Controls
  reminder in a raid** (Off, or Under the raid frames), brings the reminder
  back under them. The PE button moves clear of the raid frames.
- **Timers by side.** The game's own timers go where they belong: the large
  icons above the target's bars, the small icons in a row under your
  teammate boxes, the buff icons above your bars, the timer bars at the left
  wall. It needs the 0.22.0 row **Place the game's timers** On (and Slim
  bars). With the 0.24.0 row **Your debuffs on the target** On and **Your
  debuffs: bigger** Off, the large icons stand one row higher, over those
  debuffs.
- **Your debuffs: bigger, with numbers**, and a setting **Your debuffs:
  Auto, On or Off**. Icons 40 wide, six in a row, above the target's bars,
  with the time left in numbers at 16. Auto steps aside while the game's
  Cooldown Manager shows its own large icons above the target (the game's
  timers placed by side); otherwise ours show. On always shows ours; Off
  never.
- **Quest list off, quest timer.** Hides the game's quest list (the spot is
  free for another guide) and shows a small "Quest timer 12:34" box there
  while a timed quest runs.
- **Map size.** A minus and plus row for the map, from 50% to 200% in steps
  of 10%. It starts at each map look's size (round 70%, square 100%).
- **Text at 16** (reload). All text on the bars and on buttons and icons is at
  least 16, and the bars are taller (yours and the target's 34, the pet's 22,
  the target's cast bar 18). The game's own "LB + LT" and "RB + RT" prompts
  keep the game's size; our LT, RT and LT+RT tags are 16.
- **Marks at 16** (reload). Every mark is at least 16: five round combo
  points that light up, a bigger PvP flag, a bigger cast bar picture, thicker
  edges, and a **dragon** on the target bar's inner end for every elite (gold
  for an elite or a boss, silver for a rare elite; a plain rare has none).
- **Chat in a fight.** Picking a chat channel in a fight now says in chat
  "In a fight: A types once the fight ends", and when the fight ends with the
  chat box still closed, A is lent to the keyboard then.

### Notes

- With every 0.25.0 row Off, the game calls and the screen are 0.24.0's. The
  login line above, written only while the Debug log is on, is the only
  difference.
- The teammate boxes, the raid frames and the timers rewrite the layout the
  game keeps (Edit Mode); switching the row Off puts back what the layout had.
- "Text at 16" lowers the game's tooltip by 6 so the taller cast bar clears
  it.
- Mode On of your debuffs, at Spell panel sizes 110% and 120%, lets the large
  icons' room reach the focus frame; Arrange does not warn about rooms.
- A 40-player battleground may not fit the corner; the game decides.
- For the technically minded: the "every row Off is 0.24.0" check
  (`scripts/rows-off-diff.sh`) plays the same 28 situations as for 0.24.0; every
  place the build differs from the spec is in its "As built" section.

## [0.24.0] - 2026-11-30

Forty-fourth test build: what the slim bars lost, QuestieDB 1.1.7, and the
leftovers. Fourteen new rows. **Every new row starts Off, so installing this
changes nothing on screen until you turn a row On. Not yet tested on a
device.** Spec `docs/superpowers/specs/2026-11-30-0.24.0-batch.md` (with "As
built"). It sits on top of 0.23.0.

### Added

- **A "0.24.0" heading under the 0.23.0 rows** on the Controller tab, with its
  own **Turn all on** and **Turn all off**, and a third line in the Debug log
  at every login: `batch: 0.24.0 rows: b24Questie=off b24Combo=off ...` (every
  row).
- **QuestieDB warning.** When QuestieDB is missing or switched off (or too old
  or too new for us), one chat line at login says that Quest icons and the
  Quest arrow need it and where to get it, and the settings say where too.
- **Combo points.** Five small red points just past the target bar's inner
  end, for a rogue, or a druid in cat form. Nobody else gets them.
- **Pet happiness.** A hunter's pet face just past the pet bar's inner end,
  with its tooltip (happiness, loyalty, diet). Hunters only.
- **Aggro edge.** Your bar and your pet's bar get the game's yellow, orange or
  red edge while monsters are on you or your pet.
- **Elite, rare and level colour.** A gold edge on the target bar for an
  elite, silver for a rare, and a thicker one for a boss or a rare elite; the
  target's level in the game's difficulty colour; a neutral monster's bar
  yellow instead of red.
- **PvP flag.** Your faction's small circle past your bar while you are
  flagged (the free-for-all mark in a free-for-all zone), and the same for a
  flagged player target, by the target bar's outer end.
- **Raid marker, quest boss, Dead.** The target's raid marker and the quest
  boss mark past the target bar's outer end, and "Dead" in place of the
  health number.
- **Cast bar icon and shield.** The target's cast bar starts with the spell's
  picture; a cast that cannot be interrupted turns the bar grey with a small
  shield at its end.
- **Pet power and attacking.** A thin focus or mana strip along the pet bar's
  bottom, and a red edge that pulses while the pet attacks. Hunters and
  warlocks.
- **Totems.** A shaman's four totems in the pet's row, each with its picture
  and the time left; an empty slot is faint. The game's hidden totem buttons
  under your bar get a tap guard, so a tap there can no longer destroy a
  totem. Shamans only.
- **In combat and other states.** Crossed swords where the zzz goes while you
  are in a fight (the zzz hides); "Unconscious", "Ghost" or "Dead" in place of
  the number, with the game's tint for a player; an offline friendly player
  grey; a druid's mana as a thin strip under your bar in cat or bear form.
- **Your debuffs on the target.** Your own debuffs above the target bar, each
  with its dark time sweep and stack count: one row of six, a second row
  above for more (one row while the game's buff timer bars stand on the
  right).
- **The game's bars above the map (reload).** If our spell pictures are ever
  off, the game's four bars stand in a block of four just above the map, so
  every spell's wheel fits on the screen. Nothing changes while our pictures
  show.
- **Step aside without the Gamepad UI.** With the game's own Gamepad UI box
  off, Pocket Essentials puts its controller screen away (your own layout
  back, no slim bars, no spell pictures, the map and chat as the game has
  them) and says so in chat once; with the box on again it all comes back.
  Your switches stay as you saved them.
- **Two Debug log lines for open faults.** When you pick a chat channel:
  `chat: picked <channel>, box already open yes/no, A lent yes/no`. When
  Controller layout is switched off: `layout off: remembered "<name>" ...`,
  naming the layout it goes back to.

### Changed

- **QuestieDB 1.1.7** is the quest data in the GitHub zip (was 1.1.1): 6,087
  quests, 5,950 with spots on the map. It ships one data file instead of two
  identical ones, so the zip is about 18 MB smaller. Quest icons may show
  fewer spots for some monsters (QuestieDB thinned them out).
- **Menu arrows, always** (0.22.0 row): the chat window keeps room for the
  arrows only when its list scrolls, not on a short list.

### Notes

- With every 0.24.0 row Off, the game calls and the screen are 0.23.0's. The
  QuestieDB data (1.1.7) and the two log lines above, written only while the
  Debug log is on, are the only differences.
- The marks only show with Slim bars On; with Slim bars off the game's own
  frames show all of this, and the log says so once for each row.
- The kind edge is drawn inside the target bar, as a thicker edge for a boss,
  because there is no room for the game's wings outside it.
- The game's bars above the map stand a little further left and closer
  together (4 apart, not 8) than the spec said, so they clear the game's
  tooltip at Spell panel sizes 110% and 120%.
- Small Arrange moves can put a mark on another piece (the PvP mark on the
  LB+LT prompt, the combo points on the RB+RT prompt at 120%, your debuffs
  under the buff timer bars); Arrange warns.
- For the technically minded: every new game call not proven on the device
  is listed in `docs/ARCHITECTURE.md` with its worst case.
- For the technically minded: the "every row Off is 0.23.0" check
  (`scripts/rows-off-diff.sh`) now plays 28 situations with the Debug log on
  and off, as a touch and a controller player, with and without QuestieDB,
  and compares every game read and what every frame shows; it found and we
  fixed one extra read at login.

## [0.23.0] - 2026-11-30

Forty-third test build, from your test of 0.22.0. Three new rows and fixes to
four 0.22.0 rows. **Every new row starts Off, so installing this changes
nothing on screen until you turn a row On. Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-11-30-0.23.0-batch.md` (with "As built"). It
sits on top of 0.22.0.

### Added

- **A "0.23.0" heading under the 0.22.0 rows** on the Controller tab, with its
  own **Turn all on** and **Turn all off**, and a second line in the Debug log
  at every login: `batch: 0.23.0 rows: b23Options=off b23Wheels=off b23Rest=off`.
- **Entry in the game's options (reload).** The game's options get an
  **AddOns** tab with a page **Pocket Essentials** and a button **Open Pocket
  Essentials**, so you can get in with the controller alone: Right to AddOns,
  Down, Right, A on the button. Press it, then close the options with B and
  the Esc menu with B: our window opens. Pressed in a fight, chat says so and
  nothing opens. Leaving the Esc menu through one of its own buttons (Edit
  Mode, Macros, Log Out) opens nothing. The game's shop is not detected.
- **Spell wheels inside the screen (reload).** The wheel a spell opens (the
  demon wheel, a pet's) is no longer cut by the screen's edge: the four real
  bars sit about 100 up whatever you do in Arrange, with a tap guard of their
  own. Nothing you can see moves. The game's small page marker shows near the
  LB+LT prompt, about 29 higher.
- **Resting zzz.** The letters zzz in the resting yellow, past the inner end
  of your slim player bar, while you rest (an inn or a city). They follow the
  bar in Arrange. Needs Slim bars On.

### Changed

- **Bigger direction marks is now Round and square pictures** (0.22.0 row,
  same switch). The face button pictures are round, the D-pad pictures square,
  and no picture has a mark any more. The glow, dimming and cooldown sweep
  take the round shape, and the count and range dot sit inside the circle. The
  shape follows the buttons, so with LT or RT held the side that holds both
  sets shows one round and one square panel. The old bigger mark is gone.
- **Menu arrows, always now works for a controller player** (0.22.0 row). The
  settings window and the chat window both ask for the arrows, the chat keeps
  room for them so they do not cover the third column of chips, and on a long
  page the D-pad reaches them after the end of the list.
- **Place the game's timers, redone** (0.22.0 row). The tracked buff icons are
  a row above your bars, from the player bar's left end. The buff timer bars
  stand at the left wall, 9 in, or above the target bar on the right, and
  the chat keeps its normal height on both sides. The PE button sits at 17
  from the left and 201 down, under the game's hints box (199.2 at Spell panel
  size 120%, where the largest button would otherwise cover the chat). If the
  row was On in 0.22.0, the first login moves everything to the new spots,
  once, out of a fight.
- **The two sides of Buff timer bars** are now called **Left, at the wall**
  and **Right, by the target**, and Left is the default.

### Notes

- With every 0.23.0 row Off, and the 0.22.0 rows as you had them, the game
  calls and the screen are 0.22.0's. A saved file of 0.22.0 with the timers
  row On is the one exception: it is moved once, as said above.
- A large Arrange move of the player bar can put the zzz on the LB+LT prompt;
  Arrange warns.
- With the wheels row and the zzz both On, the game's small page marker can
  lie on part of the zzz while LB or RB is held.
- The PE button can cover the chat's General tab at Spell panel size 110% or
  120%.
- The options page: the game has no small-text line, so its two lines are
  headers and may be cut at 720p. The button still works.
- The wheel's offset at the bar's scale and the real shape of the sweep after
  the row goes Off are for the device. For the technically minded: every new
  game call is listed in `docs/ARCHITECTURE.md` with its worst case.

## [0.22.0] - 2026-11-27

Forty-second test build: all the parked fixes and ideas in one go, each behind
its own switch. **Every switch starts Off, so installing this changes nothing
on screen until you turn a row On. Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-11-27-0.22.0-parked-batch.md` (with "As built").
It sits on top of 0.21.0.

### Added

- **A "0.22.0" heading at the bottom of the Controller tab** with one row for
  each item below, all Off, and a line **Everything in 0.22.0** with **Turn
  all on** and **Turn all off**. Rows that count from the next reload say
  "(reload)" in their name. If something misbehaves, turn rows Off one at a
  time and reload until it stops: the row that stopped it names the cause.
- **A line in the Debug log at every login**, and when the Debug log is
  switched on, that lists every row and whether it is on, for example
  `batch: 0.22.0 rows: b22Empty=off b22Arrows=on ...`. Each row writes its
  own lines too, only while the Debug log is On.
- **Turning a row Off always undoes it.** Each of our layouts remembers what
  these rows last wrote into it. If a layout is out of step with the rows
  (they were changed on another character, in a fight just before a reload,
  or while Controller layout was Off), it is put right at the next login:
  chat says so and one more reload finishes it. A layout made by 0.21.0 is
  left alone while every row is Off.
- **Empty slots, clean.** An empty spell slot shows only a thin faint
  outline, with no leftover shade, glow, count or range dot. The Debug log
  says why each empty picture is empty, to find what the old smear was.
- **Menu arrows, always.** The scroll arrows at the side of a long menu show
  for controller players too, not only for touch.
- **D-pad moves by direction.** In our windows a D-pad press goes to the
  nearest button in that direction, and stays put when there is none. A
  window that already has its own cross rule keeps it.
- **Map name strip, tidy.** On the square map the whole place name shows
  (cut with "..." only when wider than the map), the day and night mark moves
  to the map's top right corner, and the game's controller button holder
  under the strip is hidden. Needs Map look: Square.
- **Bigger direction marks.** The mark on a spell picture is 24 units, not
  11: a cross of five squares for the D-pad and four separate dots for the
  face buttons, the pressed part gold, on a dark square.
- **Target menu above the tooltip (reload).** The game's target menu
  (Interact With Target, Set Focus, Edit Mode) opens 174 higher, above the
  tooltip and the target of target bar. Needs Slim bars On.
- **Arrange: cast bar and focus frame (reload).** Your own cast bar and the
  focus frame become pieces of our layout at the spots the game gives them
  today, and the Arrange window lists them.
- **Place the game's timers (reload).** The game's own timers (the Cooldown
  Manager) get a place: large icons bottom left under your slim bar, small
  ones under them, the buff timer bars above your slim bars, and the tracked
  buff icons beside the bars, all at 80% size. The chat ends higher to make
  room, and the PE button moves to the left of your slim bars once (only
  while Controller layout is on); turning the row Off gives back the spot you
  had moved it to. Needs Slim bars On. The new row **Buff timer bars** chooses left, by your name,
  or right, by the target.
- **A layout for each character (reload).** Each character gets its own Edit
  Mode layout, named "First Last -PE", built fresh from the built-in
  arrangement. Your own layouts are never changed. If the game does not keep
  it, or the character already has five, the shared layout stays. Turning
  it On takes two reloads (the first makes the layout), and so does turning
  it Off (the first goes back to the shared layout and puts it right). The
  layout stays in Edit Mode's list after the row is Off.
- **Large spell panels, whole (reload).** At Spell panel size 110% and 120%
  the lowest button is no longer cut by the screen's edge. The panels rise
  just enough, the LB and RB pictures with them, and at 120% the slim bars
  and the game's timers on them, so the plan's overlap check finds nothing
  new.
- **Mount square, live.** The mount square in the PE window redraws while the
  window stays open: mounted, in a fight, cannot mount here, ready.

### Notes

- Spec item 11 ("Map buttons says when it does nothing") was found to be
  built already in 0.19.0, so there are eleven rows, plus the choice row.
- The cause of the empty slot smear is not proven. Turn **Empty slots, clean**
  On and read the Debug log's "empty slots" lines.
- The direction marks are squares, not round: no round picture that loads on
  this client could be found. Both marks share a square backing.
- The "?" at the map's left edge is not identified and was left alone; the
  log says so.
- The timers row needs **Slim bars** On. At Spell panel size 110% and 120%
  the timer icon rows shift left, and with **Large spell panels, whole** On
  the slim bars rise. **Large spell panels, whole** counts from the next
  reload: switched while playing, only the spell pictures move at once.
- The game's own default for the buff timer bars is 150% wide; the row writes
  100%.
- The cast bar is normally placed by the game itself, so watch it when the
  cast bar row is turned On: it should not jump.
- For the technically minded: the new game calls are checked against
  Blizzard's source and the ones that could not be are listed in
  `docs/ARCHITECTURE.md` with their worst case. The row that would take a
  layout saved by an addon as a character layout is the least certain.

### Also recorded

- 0.19.0 and 0.20.0 were reported working on the device on 2026-11-25 ("looked
  so nice"; whole names work) and 0.21.0 on 2026-11-26 ("this version is
  working great, including the mount button"), so a tap from our button may
  summon your mount. The numbered steps of TESTING 34 to 36 were not run. The
  saved file of 2026-11-27 shows no refused action after 2026-11-24.

## [0.21.0] - 2026-11-25

Forty-first test build: a way to get on your mount without a spell slot.
**Not yet tested on a device, and nothing here can run the game: whether the
game lets an addon's tap call the mount at all is the first thing to find
out.** Spec `docs/superpowers/specs/2026-11-25-0.21.0-mount-slot.md`. It sits
on top of 0.20.0 and 0.19.0.

### Added

- **Quick slots, first slot: the mount.** A new row in the Chat tab,
  **Quick slots** (Off by default). With it On, the window the round PE
  button opens ends with a "Quick slots" line holding one square with your
  mount's picture. Tap PE, tap the square: you get on and the window closes.
  The same two taps get you off (the square has a gold edge and reads "Get
  off" while you are mounted). Nothing is put on your spell bars.
- **Which mount: the row "Mount".** It steps through the mounts this
  character owns with - and +. Until you pick one it reads **First
  favourite**: a mount you starred in the Collections menu if there is one,
  else the first mount you can use; the small line under it names the mount
  that means right now. The choice is saved for each character.
- **In a fight** the square is greyed, and a tap summons nothing:
  the line reads "Not in a fight" and the window stays open.
- **Where you cannot mount** (indoors, swimming) the picture is greyed, and
  a tap still asks the game, which says why in its own red text.
- **With no mount** the square shows "?" and reads "No mount yet".
- The square is one more stop for the d-pad in that window, after the chat
  buttons and before Settings and Close.

### Notes

- Quick slots needs **Chat picker** On: the square lives in its window. With
  Chat picker Off the row reads "Quick slots: Needs Chat picker" and nothing
  is built.
- The two new rows are in the settings only, not in the setup guide.
- Nothing listens or ticks for this, On or Off. The game is asked about your
  mounts only when the window is drawn, when the square is tapped, and when
  the settings show the Mount row with Quick slots On (Off, your mounts are
  never read). So a square drawn before a fight started
  is not greyed until you tap it or open the window again; the tap is still
  stopped.
- The game's "random favourite" call is not used: the game's own button for
  it is switched off on this client.
- For the technically minded: four new game calls, all found in Blizzard's
  source for this build (`C_MountJournal.GetMountIDs`, `GetMountInfoByID`,
  `SummonByID`, `Dismiss`) plus `IsMounted`. Not known until the device:
  whether a tap from an addon may summon. If the game refuses it, the Errors
  page will show a blocked `SummonByID`; switch the row Off and tell me.

## [0.20.0] - 2026-11-25

Fortieth test build: the rest of what you asked for after the first sitting
of 0.18.0. **Made while you were at work: tell me what to change. Not yet
tested on a device.** Spec
`docs/superpowers/specs/2026-11-25-0.20.0-after-first-sitting.md`. It sits on
top of 0.19.0 (the square map), so this one build has both.

### Added

- **Whole names on the slim bars.** "Forgot Shards" now reads "Forgot
  Shards", not "Forgot". A new row on the Controller tab, under Slim bars:
  **Names on the bars**, with **Whole name** (the default) and **First
  name**. It changes the bars at once, no reload. A name too long for its bar
  is cut with "..."; the small pet and target of target bars cut sooner. The
  level and the health number stay where they are.

### Changed

- **Your arrangement is the built-in one.** The pieces now start where you
  put them on 2026-11-25: the four spell panels 16 lower, the LB and RB
  targeting pictures in beside the map, the slim bars a little further out
  and lower, the buffs and debuffs 4 higher. "Reset" and "Reset all" in the
  Arrange window go back to this arrangement, and every piece you had moved
  now reads "At its built-in spot".
- **Nothing on your screen should move.** Your saved moves are counted from
  the new spots, once, at the first login. With **Arrange it yourself On**
  every piece stays exactly where it was and no reload is asked for. Your
  other characters are done the same way at their own first login.
- **With Arrange it yourself Off the screen does take the new spots:** the
  spell panels, targeting pictures and slim bars at once, and the buffs and
  debuffs after one reload (chat says "The controller layout has a new
  built-in arrangement" and the card asks for the reload). If you had moved
  the buffs yourself in Edit Mode, that move is replaced.
- **The spell wheel buttons can be moved without a second switch.** They are
  the two round buttons over "LB + LT" and "RB + RT" (the ones that open your
  pet's and other spells). With Arrange it yourself On, the piece **Spell
  wheels and their buttons** is always in the Arrange window. It moves up and
  down only, both sides together, and the window says so.
- **The square map's warning is gone.** 0.19.0 said "With the square map 3
  pairs of pieces overlap" with Slim bars On and nothing moved. With your
  arrangement built in nothing overlaps there, so the card says nothing.

### Removed

- **The seven "Part: ..." rows.** They were for finding the refused actions
  of 0.16.0 to 0.16.2. Every part of the layout is always on now; an Off you
  had left on one of them is forgotten, so the split spell panels are back
  without you doing anything. The seventh, "Part: follow the triggers with a
  hook", was never tried on a device and is gone with its code.
- **The row "Arrange: spell wheels"** (see above). If you had moved the
  wheels while it was On, they stay moved. A move saved while it was Off was
  never used and is dropped.

### Good to know

- **Names:** the bar joins the second name the way the game's own frames
  do on this client. If the game hides a name in a fight, the bar shows the
  first name, or keeps the whole name it already had.
- **Spell panel size 110% and 120%:** your arrangement was made at 100%. At
  the two larger sizes the panels reach a little under the screen's bottom
  edge and up into the LB and RB pictures, and the card says "2 pairs of
  pieces overlap. Arrange the screen shows which, and moves them." 80%, 90%
  and 100% fit.
- **The map's "2 down"** from your arrangement is not built in: the game
  does not let the map go under the screen's edge, so it did nothing. Your
  saved move is kept as it is.
- **The Debug log knows all of it:** `slim bars: names: whole` or `first`,
  and once `a surname was joined for the player bar`; `arrange: built-in
  arrangement 2`, and one line per piece counted from the new spots
  (`arrange: moved into the built-in spots: player bar -18,-16 -> 0,0`).
- Buff and debuff boxes on the bars are still to come (they wait for the
  probe's "Buffs in a fight" run).

## [0.19.0] - 2026-11-25

Thirty-ninth test build: the square map. **Made while you were at work, from
the look you picked ("C for sure, i like the bigger map"): tell me what to
change. Not yet tested on a device.** Spec
`docs/superpowers/specs/2026-11-25-0.19.0-square-map.md`.

### Added

- **Map look** (Controller tab, a new row under Slim bars): **Round** (the
  map as it is today, and the default) or **Square, bigger**. Square gives a
  square map 200 across (the round one is 139), at the bottom middle between
  the two inner spell panels, with a thin black edge like the slim bars.
  Changing the row asks for one reload, because the game sets the map's size
  itself; the square shape, the edge and the words appear at once.
- **Inside the square map:** the place name at the top middle, in the
  game's own colour for the kind of zone; the clock at the bottom right, the
  same time the game's own clock shows (local or realm, 12 or 24 hours, as
  you have it set); your coordinates at the bottom left. A place name too
  long for the map is cut with "...".
- **No strip under the map** with Square: the place name and the clock are
  in the map now.
- **Quest icons use the corners.** On the square map an icon shows anywhere
  inside the square, and a hand-in spot that is further away sits on the
  square's edge in its direction, as it sits on the round map's rim today.
- **The Debug log knows all of it:** lines starting `map look:` say when the
  square was put on, where its edge is, which coordinates text is used and
  where each small piece on the map sits. **Save a snapshot** lists them too.

### Changed (only with Square)

- The three swing timers sit 14 higher, just over the bigger map.
- The LB and RB targeting pictures start 20 further out. With the moves you
  saved on 2026-11-25 they end up right beside the square map, as on the
  picture you chose; nothing else you moved changes place.

### Good to know

- **Round is exactly 0.18.0.** With the row on Round nothing of this runs
  and every piece is where it was.
- **Two taps are gone with Square.** A tap on the place name used to open
  the world map, and a tap on the clock the game's clock window (stopwatch
  and alarm). With the strip hidden neither is there; the world map still
  opens the usual way.
- **Map buttons** (the magnifier and the calendar) belong to the strip, so
  with Square that row reads "Map buttons: Round map only". Your choice is
  kept for the round map.
- **The small pieces on the map are not moved yet:** the day and night mark,
  the mail mark, the zoom buttons. They were placed for a round map. Look
  where they sit on the square one and say what you want done with them.
- **The coordinates:** if the game's own "coordinates on the minimap" option
  is on, the game's own text is moved into the corner; otherwise the addon
  draws its own. Either way they sit bottom left.
- **If the game will not take the square shape,** the map stays round (at
  the bigger size, with its black border) and the Controller card says "The
  square map is not possible on this game version: the map stays round."
- **Slim bars On, Square, and nothing moved with Arrange it yourself:** the
  LB and RB targeting pictures then reach a little into the inner ends of
  the slim bars, and the card says "With the square map 3 pairs of pieces
  overlap." Arrange it yourself moves them. With your saved arrangement
  nothing overlaps.
- **The map cannot be pushed under the screen's bottom edge with Arrange it
  yourself.** The game holds the map's box on the screen, so a move further
  down than the edge does nothing (your saved "2 down" on the map is such a
  move). The square map's own low spot is done another way and is not
  affected.
- Nothing is changed in a fight: a change of the row waits for its end.

## [0.18.0] - 2026-11-24

Thirty-eighth test build: arrange it yourself. **A first version, made
without you: tell me what to change.** Spec
`docs/superpowers/specs/2026-11-24-0.18.0-arrange.md`. **First device
sitting, 2026-11-25** (a warlock with a Voidwalker, free play, not the
numbered steps): pieces moved and applied, "working great"; the saved file
shows every Apply with 0 overlaps and exact mirrors, and no refused action.
Asked for: a better built-in arrangement (theirs), and the spell wheel
buttons could not be moved (their switch was Off).

### Added

- **Arrange it yourself** (Controller tab, a new row, Off by default). On,
  and after a reload, the row **Arrange the screen** opens a small window
  where you pick a piece of the layout and move it with four arrow buttons.
  Touch and the controller both work (the d-pad walks to a button, A presses
  it, B closes), as in Move on screen.
- **What you can move.** At once, as you press: the spell panels (inner and
  outer, each side), the LB and RB targeting pictures, the slim bars. After
  **Apply** and one reload, because the game places them itself: the map,
  the swing timers, the XP bars, the chat, the quest list, the buffs and
  debuffs, the tooltip, and the game's player and target frames. The window
  says which kind the picked piece is.
- **Symmetry is looked after for you.**
  - A piece with a twin on the other side (a spell panel, a targeting
    picture, a slim bar, a frame) moves its twin with it, as an exact
    mirror. One button, **Twins**, lets a pair move freely if you want
    that; switching it back makes them a mirror again.
  - Steps are whole: **small (2)** or **big (10)**.
  - A piece in the middle (the map, the timers, the XP bars) that comes
    within 6 of the screen's centre line lands exactly on it, and the window
    says "On the centre line".
  - The window tells you when a pair is **not** an exact mirror, and counts
    any other pair that is not.
- **Overlap warning.** A piece that overlaps another is named in the window
  and the other one is outlined in red. It only warns: you may leave it so.
- **Reset** puts the picked piece back; **Reset all** (two taps) puts
  everything back.
- **Arrange: spell wheels** (a second row, Off by default). On, the two
  LB+LT / RB+RT wheels, their round buttons and the prompts under them are
  one more piece you can move **up and down**, so the wheels can open clear
  of the swing timers and the map.
- **The Debug log knows all of it:** every step, every refused step and why,
  every reset, and on **Apply** the place of every piece, every overlap and
  the mirror check, so an arrangement you like can become the built-in one.
  **Save a snapshot** lists your moves too.

### Good to know

- **Off means off.** While the row is Off nothing of this runs and every
  piece is exactly where 0.17.0 puts it, even if you have moves saved. They
  are kept for when you switch it On again.
- **The switch counts from the next reload,** and asks for it.
- **Your moves sit on top of the built-in layout.** A later version that
  moves a built-in spot moves your piece along with it.
- **Where moves are saved.** The pieces that move at once: per character.
  The pieces that need Apply: for all your characters, because the game
  keeps one "Pocket Essentials" Edit Mode layout for the whole account.
- **Nothing is moved in a fight.** A fight closes the window; your moves are
  kept and any piece still waiting for Apply goes on waiting.
- **The yellow outline is the planned spot,** not a measurement: for a piece
  that needs Apply it shows where it will be after the reload, and the quest
  list and the tooltip are drawn at a standard size.
- **The spell wheels only move as a pair, up and down.** The game hangs both
  on one anchor; moving one alone, or the two apart, is not possible
  without a call the addon must not make.
- One tap is one step; holding a button does not repeat (use the big step).
- The PE button is still moved with Move on screen.
- **Apply tells the truth.** If the game does not take the write, the window
  stays open and says "NOT written"; your moves are kept and you can tap
  Apply again.
- **Changing a swing timer's row** (Ranged, Main hand, Off hand) writes all
  three timers with the move you gave them, so they always stay stacked.
- **Switched Off but not yet reloaded,** the Arrange button says so and does
  not open. And if the game was reloaded before an Off could be written
  (tapped in a fight), the next login puts the moved pieces back and asks
  for one more reload.
- With the spell pictures off (their Part row, or after an error) the four
  spell panels are not in the list; the spell wheels still move.

## [0.17.0] - 2026-11-24

Thirty-seventh test build: the slim bars, the second half of the new playing
screen. Spec `docs/superpowers/specs/2026-11-24-0.17.0-slim-bars.md`. **First device
sitting, 2026-11-25** (free play, not the numbered steps): no errors; the
bars followed one fight (14:25, 56 seconds) with no stopped bar and no
refused action; taps where the game's frames were do nothing. Asked for:
the whole name on a bar ("Forgot Shards" shows as "Forgot"). Buff and
debuff boxes still wait for the probe run.

### Added

- **Slim bars** (Controller tab, a new row, Off by default). On, the game's
  player, pet, target and target-of-target frames go invisible and five flat
  bars of the addon's take their place, a little out from the map on each
  side, above the spell panels:
  - **You:** health with your level and name on the left and the health
    number on the right, and a thin power bar under it.
  - **Your target:** the same on the right side. Red for something you can
    attack, grey when someone else's group tagged it, green otherwise.
  - **Your pet:** a small bar with its name, above the left end of yours.
  - **Your target's target:** a small bar above the right end of the
    target's.
  - **Your target's cast:** a thin yellow bar under the target bar while it
    casts or channels, with the spell's name.
- **The tooltip moves to the bottom right corner** while Slim bars is On,
  where the game's target frame used to be.
- **Debug log and Save a snapshot know the bars:** a line when they start and
  stop with where each one is, a line each time a bar appears or goes and
  why, and the snapshot lists them.

### Not in yet

- **The buff and debuff boxes are not built.** They wait for the probe's
  "buffs in a fight" test. Their room is kept free. Until they are in,
  **with Slim bars On you do not see your target's buffs and debuffs
  anywhere**: the game draws them on its target frame, which is invisible.
  Your own buffs along the top are not touched.
- Also not shown while Slim bars is On, because the game draws them on the
  frames that are now invisible: portraits, the target's level badge and
  elite border, raid marks, the resting and fighting marks on your own frame,
  your pet's mood, and whatever your class adds to your frame. **That
  includes combo points:** a rogue or a cat-form druid does not see them
  while Slim bars is On. Drawing them is a later piece.

### Good to know

- **The switch counts from the next reload,** and asks for it: the tooltip's
  spot is part of the Edit Mode layout, which only changes with a reload.
- **The game's frames are still there, only invisible,** and are put back
  exactly as they were when you switch Slim bars or the Controller layout
  off. Nothing of the game's is changed during a fight: if the layout goes
  off in a fight, the bars stay until the fight is over.
- **A tap where the game's frames used to be does nothing.** Without that, a
  tap on what looks like empty ground would target yourself or open a menu.
  The cost: the right-click menus of those frames cannot be reached while
  Slim bars is On.
- The bars are the same size and in the same place at every Spell panel
  size.
- The target-of-target bar's health may be a moment behind when your
  target is attacking someone other than you or your pet: the game sends no
  signal for it. A channelled spell fills up like a normal cast.
- If the bars hit an error three times they turn themselves off for the
  session, bring the game's frames back and say so in chat.
- A bar that turns **grey with a "?"** for its number has stopped getting
  values from the game (it would otherwise stand still and look fine). It
  goes back to normal by itself when values arrive again.

## [0.16.4] - 2026-11-24

Thirty-sixth test build: clean-up after the refused controller actions, and
the tools for one long device test of everything that follows. Spec
`docs/superpowers/specs/2026-11-24-0.16.4-cleanup.md`. **On the device
2026-11-25** as part of 0.18.0: no refused action in any 0.18.0 sitting;
marks and snapshots write to the log. The Part rows kept the Off values of
the day before and hid the split panels until set back to On: they are to be
removed. The hook row was not tried.

### Added

- **Mark a test section** (Debug log tab and Controller tab): writes a
  numbered line to the debug log and says "Section N marked" in chat, so a
  long test can be read back section by section. The number goes on after a
  reload and starts again when the log is emptied.
- **Save a snapshot** (same two places): writes to the debug log where every
  piece of the Controller layout is (the game's frames, the spell panels, the
  PE button), how big, and which ones overlap, with the screen size, the
  active layout and every switch. In a fight it waits for the fight to end.
- **Debug log, spell pictures:** one line each time the panels change, saying
  which bar the game has active and what is drawn where.
- **A check for the mistake behind 0.16.0's refused actions** (for whoever
  builds the addon, not seen in game): every game function the addon calls is
  now listed with whether it leaves the addon's mark on the game's own data,
  and a new one fails the tests until it has been read.

### Changed

- **Debug log holds 6,000 lines (was 3,000) and keeps each session's start.**
  When it is full the middle is dropped, not the beginning: the first lines of
  each session, the section marks, the snapshots and the newest 3,000 lines
  stay, and a line says how many were dropped.
- **The six "Test:" rows on the Controller tab are now "Part:" rows.** They
  are the switches for the parts of the layout. Still On by default, and a
  change still counts from the next reload.
- **A seventh Part row, "Part: follow the triggers with a hook", Off by
  default.** Off, the spell pictures follow LT and RT the way they did up to
  0.16.3, which worked on the device. On tries a second way that writes
  nothing of the addon's into the game's own data; it has never run on a
  device, so it has its own test step. Counts from the next reload.

### Fixed

- **The Inspect button (top of the right pad) drew as a black square.** It
  and the other special buttons now sit on a grey button face with a light
  rim.
- **Targeting bars (LB or RB held): portraits.** The buttons that show a
  face (yourself, your pet, your target's target, a party member) are now
  drawn the way the game draws them, not copied.

### Looked at, not changed

- **Enemy targeting, the empty B square:** the game itself shows nothing
  there while your target has no target of its own (or its target is you).
  The hint list names "Assist Target" all the time.
- **Friendly targeting showing the RT panels:** that is what holding LB and
  RT together gives. The new debug line records which buttons the game saw,
  so the device test can settle it.
- **Game build 71091:** three of the game's files the addon reads changed;
  none of the changes reaches the addon.

## [0.16.3] - 2026-11-24

Thirty-fifth test build: the fix for the refused controller actions. Found
on the device with 0.16.2's testing rows: every part of the Controller layout
was clean except the chat's dark box. Device test, 2026-11-24: no refused
action with the whole layout on; layout off puts everything back; some minor
overlap remains.

### Fixed

- **The game refused its own controller actions while the Controller layout
  was on** (targeting yourself or your pet, the B button, jump, spell presses;
  "Interface action failed because of an AddOn"). The layout removed the
  chat's dark box with a game function that leaves the addon's mark on the
  chat window. It now only hides the box's pictures and shows them again when
  the layout goes off.

### Kept for now

- The six testing rows on the Controller tab stay until this is confirmed on
  the device.

## [0.16.2] - 2026-11-24

Thirty-fourth test build: a finder build, not a fix. With the Controller
layout on, the game still refuses its controller actions. Plan
`docs/superpowers/plans/2026-11-24-blocked-action-0.16.1.md`. Not yet tested
on a device.

### Added

- **Six testing rows** at the bottom of the Controller tab, each On or Off,
  default On: Test: hint box, chat box, map ring and buttons, move the game's
  bars, targeting pictures, spell pictures. Off leaves that part of the layout
  out from the next reload, to find the part that makes the game refuse its
  controller actions. They go away once it is found.

## [0.16.1] - 2026-11-24

Thirty-third test build: a diagnostic build, not a fix. On 0.16.0 with the
Controller layout on, the game refused its own controller actions in Pocket
Essentials' name (127 times in two minutes, among them the B button, jump and
one spell press), and the Errors page did not show where from. Plan
`docs/superpowers/plans/2026-11-24-blocked-action-0.16.1.md`. Not yet tested
on a device. **The refusals are still there while the Controller layout is
on:** this build is for finding them.

### Changed

- **Errors page, a refused action:** shows the game's own steps behind it (up
  to eight), without the addon's own recording lines that filled the list
  before. A repeat shows its newest steps.
- **Debug log:** the steps behind a refused action are written for the first
  three refusals of each action in a session, not for every one, so repeats
  no longer push everything else out of the log.

## [0.16.0] - 2026-11-24

Thirty-second test build: the playing screen's arrangement (the first half;
the slim bars follow in 0.17.0). Spec
`docs/superpowers/specs/2026-11-24-playing-screen-layout-design.md`. Not yet
tested on a device. Pocket Probe goes to 0.8.0 (bundled in the pre-release;
it is for testing only).

### Changed

- **Controller layout, a new arrangement** (at your first login after
  updating, the addon rebuilds the layout by itself and asks for one reload;
  tap Rebuild the layout only if it does not): the chat sits at the left edge with its tabs in a row above the
  text and no dark box behind it; the quest list sits at the right edge from
  the top; your buffs and debuffs run along the top, left of the quest list;
  the map sits at the bottom middle with a plain black border instead of the
  gold ring; the place name and clock sit right under it; the three swing
  timers stack above the map; the green and red targeting pictures (LB and RB)
  moved off the "LB + LT" and "RB + RT" prompts; the tooltip sits at the right
  edge above your target's frame. Nothing overlaps at any Spell panel size:
  checked offline, waiting for the device test.
- **The PE button's first spot** follows the layout: bottom left corner while
  the layout is on, where it was when it is off. A spot you chose with Move on
  screen stays as you set it, and moving it from the bottom left corner starts
  from where it sits.

### Added

- **Controls reminder** (Controller tab): On or Off, default Off. On shows
  the game's own box of button hints while the layout is on.
- **Map buttons** (Controller tab): Shown or Hidden, default Hidden. They are
  the magnifier and the calendar beside the place name. Switching the layout
  off puts everything back: the chat box, the map's ring, both buttons, the
  reminder.
- **Pocket Probe 0.8.0:** "Buffs in a fight" trials (what a fight leaves
  readable of the target's and your pet's buffs, and whether the game's own
  buff box for addons fills for your target), run from the Fight button and
  Run all. One more, out of a fight with Risky and Auto on: whether the
  target frame's buff icons can stay visible while the rest of the frame
  fades (it puts the frame back at once). While the layout is on, Stop and
  Fight sit on the left edge above the chat.

### Not yet

- The player, pet, target and target of target frames are still the game's;
  the slim bars replace them in 0.17.0, built on the probe's results.
- A pop-up whisper window may still show its dark box.

## [0.15.0] - 2026-11-24

Thirty-first test build: polish before the first public post. Every file was
read by a reviewer, and the confirmed bugs and rough edges are fixed. Spec
`docs/superpowers/specs/2026-11-24-0.15.0-polish.md`. Not yet tested on a
device. Your saved choices carry over (see the whisper list below). Pocket
Probe is unchanged (0.7.0).

### Added

- **Spell panel size** (Controller tab): 80% to 120%. The pictures and the
  game's hidden bars follow; at 110% and 120% your frame and your target's
  rise above the panels (between 80% and 100% the frames stay where they
  are, including where you moved them in Edit Mode). A change needs a reload (the card
  shows Reload now); in a fight it waits for the fight to end.

### Changed

- **Your whisper list belongs to each character.** It no longer sits in the
  shared file you send with a bug report, and an alt no longer shows your
  main's whisperers. Each character starts with an empty list once.
- **The sell line counts what was sold:** "Sold 20 junk items for 1s 4c"
  counts items (not stacks) and their price, so buying food or a buyback in
  the same visit no longer changes the figure, and closing the vendor at once
  no longer reports too little.
- **Quest icons keep the spots in every zone.** A quest with hundreds of
  spots across several zones could lose every icon in a small zone (often
  the one where the drop actually is). Each zone now keeps its own share.
  Heavy quests also make far less garbage when they update.
- **Clearer words** in the settings, the guide and the chat lines: one name,
  "Move on screen", for the move panel; the same labels in the guide and the
  settings ("Size of all buttons", "Round button colour", "I play with");
  shorter labels that no longer wrap at 720p; "Go to: <name>" for explore
  spots; the Controller card describes the panels; the "Template" row is
  "Rebuild the layout"; "Main hand timer", "Off hand timer"; the guide is
  titled "Setup guide".
- **Tidier windows:** the scroll tabs show arrows instead of "^" and "v";
  the Quest icon key page has its title; the Debug log switch lines up with
  the other switches; the Errors page has the same spacing as the other tabs;
  on the guide's first screen Skip sits at the left edge; "Your screen" says
  where each piece is now; "All set" lists the features in the guide's order.
- **Move on screen** opened from the settings brings the settings back when
  you close it.
- **The Sort tab hides while the bank is open** (it sat over the bank's bag
  slots). The stick sort still works there.
- **Debug log** holds 3,000 lines (was 10,000), so it loads and saves faster.
  A longer saved log keeps its newest lines. Its rebuild line now shows the
  real work time, not the waiting between steps.
- **Quest arrow:** "Hidden inside dungeons, raids and battlegrounds."

### Fixed

- **Controller layout:** switching it on needed two reloads when your old
  saved layout was from an earlier version; now one. A spell stayed dark
  after its cooldown ended until you cast something; it now brightens when
  the cooldown ends, and also after a slot gets a different spell. If the
  spell pictures cannot be made, the game's own bars come back at full size
  (they stayed small). The status line no longer contradicts itself.
- **Minimap quest icons** come back after leaving a dungeon (they could stay
  off until the next zone change).
- **Quest arrow** switches to the turn-in when a quest completes at the same
  NPC as its objective.
- **Chat picker:** a channel that went away while the picker was open (you
  left a city or a group) now says "That channel is gone." instead of
  sending to the wrong channel.
- **Loot sparkles:** switched off in a fight and reloaded before the fight
  ended, the sparkles stayed on for good; they are now put back at the next
  login. The "restart the game" line shows only when a restart is needed.
- **Errors page with the d-pad:** Right from Previous moves to Next, and
  Clear all can be reached from any error.
- **Catch all errors:** clear wording when another, unnamed addon takes the
  errors, and for errors from a macro or an unknown source.
- A job held for the end of a fight could run twice.

### Known

- A wheel or the "new spell" picture opened from a spell button shows where
  the game's hidden button is, not always at that spell's picture.
- The game's page number sits just above the left panel while you hold the
  page button.
- Pet and possess bar pictures show no cooldown.

## [0.14.0] - 2026-11-24

Thirtieth test build. Controller layout shows one bigger panel each side of
the map, and holding a trigger swaps what it shows. Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.14.0-console.md`.
Not yet tested on a device. Your saved choices carry over. Pocket Probe is
unchanged (0.7.0).

### Changed

- **Only two diamonds at rest:** your main bar's d-pad spells left of the
  map, its face-button spells right of it. The other bars are hidden until
  you hold their trigger.
- **The triggers swap the panel:** hold LT and the left side opens into two
  diamonds (LT d-pad on the outside, LT face buttons next to the map); the
  main face buttons on the right stay, dimmed. Hold RT and the right side
  does the same (RT d-pad next to the map, RT face buttons outside); the
  main d-pad on the left stays, dimmed. Hold both and the two diamonds next
  to the map show the LT+RT bar. Let go and the main bar is back. The d-pad
  diamond is always left of its face diamond, the way you hold the
  controller. The swap is instant and works in a fight.
- **Bigger pictures:** each spell picture is half as big again (42 instead
  of 28), and the button picture, range dot and stack count grew with it.
- **Frames further out:** your frame and your target's moved out past the
  outer diamonds; the target's cast bar and buffs moved with it and stay on
  screen. The LB / RB targeting pictures sit beside the map.
- The game's bars, still invisible and still doing the casting, sit smaller
  (60%) under the two diamonds next to the map.
- Your next login rebuilds the layout once (as 0.13.0 did); tap Reload now.

### Known

- A wheel or the "new spell" picture opened from a spell button shows where
  the game's hidden button is (under a diamond next to the map), which is
  not always where that spell's picture is drawn.
- The game's page number can show near the left pictures while you hold the
  page button.

## [0.13.0] - 2026-11-23

Twenty-ninth test build. Controller layout draws its own spell pictures,
split the way you hold the controller, in one low band at the bottom of the
screen. Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.13.0-face-bars.md`.
Not yet tested on a device. Your saved choices carry over. Pocket Probe is
unchanged (0.7.0).

### Added

- **Spell pictures of our own ("face bars"):** with Controller layout on,
  Pocket Essentials draws all four of your bars itself. Left of the map are
  the d-pad halves, right of it the face-button halves, like the controller
  in your hands. Each side is a small grid: the main bar nearest the map at
  the bottom, LT above it, RT on the outside, LT + RT outside and up ("up is
  LT, out is RT"). Each picture shows the spell, a small picture of which
  button presses it, greying when it can't be used, blue when you lack mana,
  darkening and the game's sweep while on cooldown, a range dot, stack
  counts, a gold edge while active and a glow when the game highlights it.
- **The bar in use stands out:** holding LT, RT or both brings that bar to
  full strength and the others drop to half. Nothing moves.
- **The game's own bars still do the casting.** They stay whole, invisible,
  under our pictures; you press the same buttons as before. Stance, form,
  possess and LB / RB targeting bars show in our pictures too.
- **A safety net:** if the pictures cannot be built, or hit three errors, the
  game's own bars come back by themselves and the Controller card says why.

### Changed

- **Everything moved down and in:** your frame sits beside the left
  pictures with your pet above it, the target beside the right pictures with
  the target of target above it; the target's cast bar sits in the bottom
  right corner. The middle of the screen is free.
- **The game's hint box (top left) is hidden** while the layout is on (the
  game's own "show input legend" setting, put back when you switch the
  layout off). The quest tracker moved into that corner.
- Your next login rebuilds the layout once (as 0.12.0 did); tap Reload now.

### Known

- Tapping a spell picture does nothing; cast with the controller.
- The cooldown sweep may not draw on this client; the darkening still shows.
- Numbers for cooldowns are not shown (the game keeps them secret in a fight).
- A wheel or the "new spell" picture opened from a spell button shows where
  the game's hidden button is, not at its picture.
- The game's page number can show over the left pictures while you hold the
  page button.

## [0.12.0] - 2026-11-23

Twenty-eighth test build. Controller layout now arranges the screen the way
the "Face bars (one setup)" mockup draws it. Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.12.0-mockup-setup.md`.
Not yet tested on a device. Your saved choices carry over.

### Changed

- **Controller layout, the mockup's setup:** the map sits at the bottom
  middle at 70%, with its zone and clock strip under it and the swing timers
  under that. The game's four spell bars stay whole and sit in the bottom
  corners: the LT bar over the main bar on the left, the RT bar over the LT +
  RT bar on the right, all at full size. Your frame sits above the left
  bars with your pet above it; the target frame sits above the right bars
  with the target of target above it, and the target's buffs show above the
  target frame so they and its cast bar stay clear of the spell bars. The two sub-menu buttons and the LB / RB
  targeting pictures stay beside the map where you know them. XP bar, chat,
  buffs and debuffs as in 0.11.1; the quest tracker moved to the screen's
  right edge.
- **One setup:** the rows for the main bar, the map size, the frames, the
  swing timers' spot, the spell button size and the three bar sizes are gone.
  The three timer rows (Always / In combat / Hidden) and Start over stay.
- **No taps needed:** if you are already on the Pocket Essentials layout, your
  next login rebuilds it in the new arrangement once and says so in chat;
  open the settings and tap Reload now to finish. While it waits for a fight
  to end or for the game's layouts, the Controller card says so.

### Known

- The game's quest tracker is wider than the mockup drew it: when it holds a
  long list, its lower left corner reaches over the right end of the target
  frame, the target's cast bar and the corner of the RT bar.
- The rebuild replaces any changes you made to the Pocket Essentials layout in
  Edit Mode; the chat line says so.

## [0.11.2] - 2026-11-23

Twenty-seventh test build. A fix for 0.11.1 from the owner's debug log. Not
yet tested on a device. Your saved choices carry over.

### Fixed

- **Controller layout, each character:** the layout never switched on,
  because the character's name could not be read on the device (the debug
  log said "waiting for the character's name" at every login). Each
  character's old layout is now kept in the game's own per-character saved
  file instead, so no name is needed. With the debug log on, one line says
  which part of the name could not be read, to find the cause.

## [0.11.1] - 2026-11-23

Twenty-sixth test build. The clear bugs from the owner's level 40 main
(`docs/11-23-ui-debug/FINDINGS.md`). Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.11.1.md`. Released
together with Pocket Probe 0.7.0 in one GitHub pre-release. Not yet tested on
a device. Your saved choices carry over.

### Fixed

- **Controller layout, XP bar at the top:** the XP bar now sits at the very
  top of the screen, centred, at 100% width, clear of the controller hints
  and the chat. It stayed at the bottom in 0.11.0 (a miss in the spec).
- **Controller layout, each character:** with the switch On, a character
  that is still on its own layout switches to ours at login (out of a
  fight, once the game has loaded its layouts) and remembers its own.
  Switching off on that character brings its own back; another character
  gets its own back at its next login. Before, it needed off, reload, on,
  reload. A chat line says when a login changed the layout and a reload
  finishes it. If the switch at login fails, the switch stays on and the
  next login tries again.
- **Controller layout, map title under the map:** the zone name and clock
  strip now sits under the map instead of on top of it (the game's own
  "header underneath" setting).
- **Controller layout, buffs clear of the chat:** the buffs, debuffs and the
  quest tracker sit 30 lower, so they no longer cover the chat's last lines.
  The chat keeps its size.
- These template changes reach a layout that already exists only through
  **Start over** on the Controller tab (which also undoes your own Edit
  Mode changes to it).

### Added

- **Pocket Probe 0.7.0** (testing tool, in the same GitHub pre-release as
  its own `PocketProbe.zip`; never in the player zips). Spec
  `docs/superpowers/specs/2026-11-23-pocket-probe-0.7.0.md`. It answers the
  questions for the "face bars" (our own pictures of the spells, over the
  game's invisible real bars) with almost nothing to do in a fight.
  - **Fight button:** a round amber button beside Stop, shown only in a
    fight and only while the watchers are armed or a recording runs. One tap
    runs Fight tests. A recording pauses for the pass and carries on by
    itself.
  - **Watch my next fights:** one tap out of a fight, then nothing to do
    until a reload. It counts which bar is active as you hold the triggers,
    your presses, and how often the bar events fire, in and out of fights;
    the first time a main-bar spell goes on cooldown in a fight it tries the
    cooldown sweep on a square of ours and takes a screenshot. Counts only.
  - **Fade for next fight:** start it before a fight; the main bar vanishes
    when the fight starts and comes back when it ends, then one question:
    did your spells cast?
  - **Wheels on a faded bar:** out of a fight, all four bars fade; open the
    pet wheel and a spell wheel, then say whether they showed.
  - **Clear saved results:** two taps empty the probe's results, watcher
    counts and recordings. Its switches and Pocket Essentials are untouched.
  - **Recorder report:** a memory reading of 0 counts as missing, reloads
    are marked and the 30 seconds after each are left out of "In plain
    words", and a run under 10 minutes says "too short to judge".
  - The Probe button sits a little lower, out of the XP bar's way.

## [0.11.0] - 2026-11-22

Twenty-fifth test build. From the owner, for the controller UI round:
"minimap in center middle, we could build out the buttons around the map and
then stick the chat up where the map used to be". First built while the owner
was away, before the probe round; the probe has since run on the device
(`docs/11-22-playsession/EVIDENCE.md`) and its measurements are now in.
Specs `docs/superpowers/specs/2026-11-21-controller-layout.md` and
`2026-11-22-controller-layout-measured-sizes.md`. Released together with
Pocket Probe 0.6.0 in one GitHub pre-release. Not yet tested on a device:
the map's size is measured and the bar's size is Blizzard's own, but every
spot and gap is still a first guess. Your saved choices carry over.

### Added

- **Controller layout** (new switch on a new **Controller** tab, off to
  start with, marked experimental): one switch gives a new screen
  arrangement for controller play. It needs the game's Gamepad UI.
  - It creates a new Edit Mode layout named "Pocket Essentials", switches
    to it and asks for a reload. Your own layouts are never changed.
    Switching off goes back to the layout you had, with a reload.
  - The map sits bottom middle; the chat is bigger, top right, with the
    buffs and the quest tracker under it; the XP bar is wider.
  - The left-trigger bar sits left of the map and the right-trigger bar
    right of it. The main bar is above the map, or under it. The
    both-triggers bar is smaller, above them.
  - **Map size**: 60%, 70% or 80% (starts at 80%). The probe measured the
    map at 273 by 283, a third bigger than the mockup assumed, so the bars
    now sit around the real map and the map can be made smaller.
  - Choices: where the main bar goes; where the player, pet and target
    frames go (corners, stacked, or side by side); one size for all spell
    buttons (starts at 100%) with three fine-tunes; where the swing timers go; and for each
    swing timer Always, In combat or Hidden.
  - It is a starting point: what you then move in Edit Mode is kept.
    "Start over" rebuilds the layout from the template.
- **Setup guide:** a Controller screen with the same switch.
- **A sleeping measuring hook** in the addon's core, for testing only.
  Nothing in Pocket Essentials switches it on and there is no setting for
  it; only Pocket Probe's recorder does. Asleep, it costs one yes-or-no
  check each time a feature's code runs. Awake, it times each run and adds
  it up per feature. Nothing is saved; a reload puts it back to sleep.
  Spec `docs/superpowers/specs/2026-11-21-perf-recorder.md`.
- **Pocket Probe 0.6.0** (testing tool, in the same GitHub pre-release as
  this build, as its own `PocketProbe.zip`; never in the player zips). Specs
  `docs/superpowers/specs/2026-11-22-pocket-probe-0.5.0.md` (0.5.0 was not
  released by itself) and `2026-11-21-perf-recorder.md`.
  - **Performance recorder**: with Pocket Essentials loaded it records
    while you play. A red dot shows bottom right and a round Stop button
    sits beside the PE button; the Probe window's title bar has Stop and
    Start recording. Every 15 seconds it notes time per frame, memory for
    Pocket Essentials, QuestieDB and the probe, the frame rate, the cost of
    each feature, and what you were doing (fighting, in a dungeon, at a
    vendor, map open, bags open, moving). Two hours at most; the last three
    recordings are kept. `scripts/read-probe.sh <file> --perf` prints the
    report, `--perf --diff <other file>` compares two. Tests and recording
    never run together: "Recording: tap Stop first."
  - **Fight tests** button: one tap in a fight runs what is worth running
    there and leaves out what is known to be refused. It ends with "Fight
    tests done: N run, A allowed or readable, B refused".
  - **Park the main bar** is clearer: big letters on screen say what to do,
    the probe records which bars were shown and where just before and just
    after, and takes a screenshot at both moments.
  - **Fade the main bar to nothing, then press a spell** (new, guided, also
    in a fight): does an invisible bar still cast?
  - **Fade the left bar to nothing and back** (new): a real see-through
    change in a fight, not only "the value it already has".
  - **Cooldown sweep** (three new trials): whether a square of our own can
    show the game's cooldown sweep in a fight, from the game's duration
    object or from the start and duration numbers. Two small squares show
    for 8 seconds so the answer can be seen.
  - Sizes: the map's inner container and the three other bars are measured
    too.
  - "Open and close the bags" moved to the Bags and vendor tab to make room.
  - Device steps: `docs/TESTING.md` sections 23 and 24.
- **Pocket Probe 0.4.0** (testing tool, released on its own as the GitHub
  pre-release `probe-v0.4.0` before this build): ten new trials. They
  measure the real sizes of the map, frames, buff rows, quest tracker, XP
  bar, sub-menu buttons, pet wheel, bars and one spell button; test the moves
  this build relies on; and answer what a flat strip of spells under the map
  would need: whether the main bar's spells can be read in a fight, whether a
  bar can be faded in a fight, whether a controller press still casts with
  the main bar parked off screen (a guided trial), and which pictures the
  game uses for the controller buttons. Device steps: `docs/TESTING.md`
  section 22.

### Known gaps

- Spell button size starts at 100%. Below that, a spell that opens its own
  wheel from a bar may open the wheel beside its button (unconfirmed).
- Switching off during a fight and reloading before the fight ends leaves
  the Pocket Essentials layout active. Switch on and off again to fix it.
- Turning the game's Gamepad UI off makes the game pick its own Modern
  layout. Switch the feature off first.

### Not as drawn in the mockup

- The main bar is whole, not split around the map. The game puts every
  spell button back beside its bar's centre at each button press, in combat
  too, and an addon may not move a spell button in combat.
- The both-triggers bar has one spot. "Swap" waits for the probe's fade
  result.
- The two sub-menu buttons sit either side of the map at a fixed distance,
  and their wheels are the game's own. The game does not let them be
  placed freely or resized safely.
- The target's target stays attached to the target frame.

## [0.10.0] - 2026-11-20

Twenty-fourth test build. From the owner, after a Blizzard error popped up on
the handheld: "we need another feature to make managing bugs easier ...
almost working like [another error addon] works". Built while the owner was away ("keep
working and release when done"). Spec
`docs/superpowers/specs/2026-11-20-error-catcher-and-probe-panel.md` (Part 2).
Not yet tested on a device. Your saved choices carry over.

### Added

- **Catch all errors** (new switch on the Errors tab, off to start with):
  every Lua error, from the game and from other addons, goes into one list,
  not only Pocket Essentials' own.
  - **One error per page**: who caused it, how often and when,
    the message, then the stack. **< Previous** and **Next >** (or d-pad
    Left/Right), "3 of 12", and **Clear all**. A filter row picks All, Pocket
    Essentials, Blizzard or Other addons.
  - **Error popup: Show / Hide.** Hide keeps the game's small error box from
    popping up and taking the controller; hidden errors still show in this
    list. Switching the feature off puts the popup back as it was.
  - **Stands aside for another error-catching addon**: the switch is
    dimmed and the card says why and how to choose this one instead (turn
    the other addon off in the AddOns list). It never switches another addon off.
  - Pocket Essentials still lists its own errors with the switch off.

### Changed

- **Debug log has its own tab**, under Errors.
- **Choices that do not fit grow wider** into the empty space beside their
  name, so no choice is cut off.

## [0.9.1] - 2026-11-20

Twenty-third test build. From the owner, after installing 0.9.0: "this latest
build looks great, but i have some minor tweaks". Specs
`docs/superpowers/specs/2026-11-20-0.9.0-ui-redesign.md` (0.9.1 changes) and
`docs/superpowers/specs/2026-11-20-loot-sparkles.md`. Not yet tested on a
device. Your saved choices carry over.

### Added

- **Loot sparkles** (new switch, off to start with): brings back the sparkle
  on things you can loot or use, even on the lowest graphics. It turns the
  game's own sparkle setting back on and keeps it on after graphics changes.
  Switching it off puts the old setting back; the sparkles go after a full
  game restart.

### Changed

- **Game fixes** is the new name of the Menu background tab; it holds Menu
  background and Loot sparkles. In the setup guide the screen is "Vendors and
  game fixes".
- **Setup guide, Welcome:** the controller pictures show which face button
  (bottom, right) does what, so they fit any controller.
- **Setup guide, d-pad:** the highlight starts on the screen's first control
  (usually the switch), not on Close. Down from the last control goes to
  Next; Left from Next goes to Skip, then Back.
- **Setup guide, less text:** one sentence for Menu background, and the round
  button and chat screen says once what a tap does.

## [0.9.0] - 2026-11-20

Twenty-second test build. A new look for every window, built from the mockups
the owner reviewed in four rounds ("i am so happy with this setup, this looks
incredible"). Spec `docs/superpowers/specs/2026-11-20-0.9.0-ui-redesign.md`;
mockups `docs/ui-review/mockup-0.8.1.html`. Not yet tested on a device. Your
saved choices carry over (the old arrow size becomes a percentage once).

### Changed

- **Settings have tabs.** Down the left: Quest icons, Quest arrow, Bags,
  Vendors, Chat, Menu background, General, Errors. One page at a time on the
  right. A green dot on a tab means a helper there is on.
- **Every row looks the same:** the name on the left, one control of one width
  on the right. There are four controls: an On/Off switch, a row of joined
  choices (the chosen one is gold), a − number + box, and a single button.
  The fold buttons, the bottom row of buttons and the "press and hold" tip are
  gone. The scroll bar shows only when a page is too long.
- **New names:** Bigger bag (was Bag window), Bag sorting (was Bag sorter),
  Auto sell junk, Auto repair, Chat picker (was Chat from round button). Each
  has one short line under its name.
- **Quest arrow:** one size control, 50% to 150% in steps of 10, for the
  arrow and its text together. It no longer follows Button size, and it can
  also be set in Move on screen while you watch the arrow. The quest line is
  smaller and starts with "Quest:" (or "Turn in:"). "Here" is green. "Turn
  around" shows no arrow. "No known location" now reads "No map data for this
  quest". New: "No quest focused" can hide itself in cities and inns (on by
  default).
- **Chat picker window:** only as big as its buttons, in 3 columns under
  "Talk in" and "Whispers", with its own size control (70% to 150%). The
  "Three-finger tap" hint is gone. Unanswered whispers get a round red dot.
- **Bigger bag** always puts the bag pictures in one row at the top (the
  "Bag icons" choice is gone). Off, the game shows its own bag.
- **Sort tab:** the same size, but rounded on the outside and joined to the
  bag, with the sort picture and "Sort" in the middle.
- **General tab:** Button size, Round button colour, "I play with: Touch
  controls / Controller", Move things on screen, Setup guide, Reload.
- **Move on screen** always lists all three pieces; one whose helper is off
  says "(off)". The chat prompt is now listed as "Press A to type".
- **Setup guide:** 9 shorter screens with dots for progress, the same cards
  as the settings, every choice included, controller-button pictures on the
  first screen, a Round button screen, a "Your screen" picture of where each
  piece starts with a "Move things now" button, and tip tiles at the end.

## [0.8.1] - 2026-11-19

Twenty-first test build. From the owner, after installing 0.8.0: "im really
happy so far", with four points about the settings. Spec
`docs/superpowers/specs/2026-11-19-0.8.1-clearer-labels.md`. Not yet tested
on a device. Your saved choices carry over as they are.

### Changed

- **Hide Blue Quest Haze** (was "Hide blue haze") and **Quest Icon Key**
  (was "Icon key") sit side by side on one line in the Quest icons options,
  in the settings and in the setup guide. The key page is now called
  "Pocket Essentials - Quest Icon Key". With the d-pad, press Right from
  the toggle to reach Quest Icon Key (Down now goes to the next line).
- **Chat from round button** is the new name of "Big chat buttons". The
  line under it says what it does: "Tap the round button to choose who to
  talk to: Say, Party, Guild or someone who whispered you." Chat text size
  stays under it.
- **The round button moves off the map.** While the map is open at its
  normal size, the round PE button sits on the map's book icon in the
  top-left corner; it goes back to its spot when the map closes or goes full
  screen. Tap and hold work as before. Always on, no setting.
- **Buttons are one size.** In the settings and the setup guide, every
  button in a row is the same width (3 button heights), so they line up in
  columns; a longer label takes two or more widths. A toggle such as
  **Touch screen: Yes/No** is wide enough for both sides, so it no longer
  changes size when you tap it.

### Not changed yet

- **Menu background** did not put a panel behind the quest log's quest menu
  on the device. This build does not change it: a debug log from the device
  (steps in `docs/TESTING.md` section 17) will show where it goes wrong.

## [0.8.0] - 2026-11-18

Twentieth test build. From the owner, after trying 0.7.0: "do the next 3, and
call the release 0.8.0", plus fixes for Merge nearby icons, the setup guide's
first page and the ugly Up and Down buttons. Spec
`docs/superpowers/specs/2026-11-18-0.8.0-design.md`. Not yet tested on a
device. Your saved choices carry over as they are.

### Changed

- **Move the arrow** (in Quest arrow) and **Move the round button** (in the
  main settings) replace the position buttons. Each opens **Move on screen**
  with that piece picked. **Reset** puts the piece back to the starting
  spot. Nothing you already placed moves.
- **"Move things" is now "Move on screen".**
- **Bags is now two features.**
  - **Bag window:** **Bag size** and **Bag icons**.
  - **Bag sorter:** **Sort button** (On / Off) and **Sort stick** (Left /
    Right).
  - **D-pad to Sort** is now automatic whenever the Sort button shows.
  - **Button only** is gone: a saved one now sorts with the left stick too.
  - The first time 0.8.0 loads, **Bag window** is switched on if you used
    **Bag sorter**, with your size and icons as they were.
- **Button colour:** Gold, Horde or Alliance for the round button.
- **Merge icons closer than N%** (for example 2%, of the map) replaces the old number, with
  "of map" under it.
- **Setup guide, first page:** the highlight starts on **Start**. A new
  question asks whether you use the touch screen. **No** turns off the Sort
  button and the scroll bar.
- **A slim scroll bar** replaces the big Up and Down buttons: an arrow at
  each end and a marker showing where you are in the list. Tap the track to
  page. A new **Touch screen: Yes / No** setting turns it on or off.

## [0.7.0] - 2026-11-18

Nineteenth test build. From the owner, after trying 0.6.0: fine-tune the
Quest icons rows, a smaller arrow, a nicer chat text size row. Spec
`docs/superpowers/specs/2026-11-18-number-control-design.md`. Not yet tested
on a device. Your saved choices carry over as they are.

### Changed

- **A new number control: - value +.** One joined, gold-edged box with the
  number large in the middle and a small word under it. An end that can go
  no further is dimmed. The d-pad stops on - and +.
  - **Spots per objective:** any number from 1 to 20, then **All**.
  - **Merge nearby icons:** **Off**, then 1 to 10 (higher merges icons that
    are further apart). The old "Normal" is 2 and "More" is 5.
  - **Chat text size:** the same box replaces Smaller and Bigger.
- **Icon size: Extra small**, a little smaller than Small.
- **Arrow size: Small**, about three quarters of Normal.
- **Hide blue haze** moved to the bottom of Quest icons, just before Icon key.
- `/qd spots` takes any number from 1 to 20; `/qd cluster` goes up to 10;
  `/qd size xsmall`.

## [0.6.0] - 2026-11-18

Eighteenth test build. From the owner: fewer buttons and less clutter in the
settings. Spec `docs/superpowers/specs/2026-11-18-tidier-settings.md`. Not yet
tested on a device. Your saved choices carry over as they are.

### Changed

- **One-tap toggles.** A choice with only two sides is now one button that
  says what it is set to, and a tap flips it: **Hide blue haze: On**,
  **D-pad to Sort: Off**, **Bag icons: In the grid**. Green means on.
  Toggles next to each other share a line, with no heading above them.
- **Quest icons: "Icons on"** replaces the separate "Map icons" and "Minimap
  icons" rows: **Map and minimap** / **Map only** / **Minimap only**.
  (`/qd map` and `/qd mini` still work.)
- **Bag sorter: "How to sort"** replaces "Sort key" and "Sort button":
  **Button + left stick** / **Button + right stick** / **Button only** /
  **Left stick only** / **Right stick only**. You can no longer end up with
  no way to sort (before, "Button only" with the button hidden did that; such
  a saved setting gets the button back).
- **Headings beside their buttons.** A row's name now sits on the same line
  as its buttons, to their left, when they fit, so each row takes about half
  the height. A row with too many buttons for one line keeps its name above,
  as before. The same goes for "Button size" and "Round button position".
- The setup guide shows all of this the same way (it draws options with the
  same code).

### Fixed

- Nothing shipped was affected, but the offline tests found and fixed two
  slips in the new code before release: a saved `false` read as "nothing
  chosen", and a toggle whose other side is `false` would not flip.

## [0.5.0] - 2026-11-18

Seventeenth test build. From the owner's first look at the setup guide: it
only had the ON / OFF switches, and the choices of each feature were left to
the settings. Now you set each feature up in the guide itself. Not yet tested
on a device.

### Changed

- **Setup guide: each feature's options are in the guide**, under its switch,
  exactly as the settings window shows them: the same labels, the same
  buttons, the same saved values. Switch a feature on and its choices appear
  under it at once (for example Quest icons: which quests, map and minimap
  icons, icon size; Bag sorter: bag size, sort key, "D-pad to Sort", "Bag
  icons"). **Chat text size** (Smaller, the number, Bigger) is on the Chat
  screen whether "Big chat buttons" is on or off. A choice made in the guide
  shows in the settings, and the other way round. There are no "Hide
  options" buttons in the guide: the options are simply there.
- **Setup guide: one screen per feature**, nine screens where there were
  seven: Welcome, Quest icons, Quest arrow, Menu background, Bags, Vendors
  (Sell junk and Repair, which have no options, share one), Chat, "The round
  button and moving things", and All set. The texts are shorter where the
  buttons now speak for themselves.
- A screen that becomes too long when a feature is switched on gets the
  **Up** and **Down** buttons on the right, as in 0.4.1; a screen that fits
  still has none. The d-pad reaches every button and scrolls to it.
- If a choice needs a reload, the last screen offers it, as it already did
  for a switch.
- **Icon key** (under Quest icons) opens the settings' Icon key page from the
  guide too, which closes the guide. Open the guide again from the settings.

### Internal

- The settings window and the setup guide draw options with one piece of
  code (the "list drawer" in `Settings.lua`), not two copies. The settings
  window looks and behaves as before.

## [0.4.1] - 2026-11-18

Sixteenth test build. From the owner's first look at 0.4.0 on the device: the
setup guide and the rest showed no problems, but the guide had Up and Down
buttons down its right side that did nothing.

### Changed

- Setup guide: the **Up** and **Down** buttons are gone from every screen
  that fits in the window, and the text uses the whole width. They only
  appear on a screen that is too long to show at once (which can happen at
  the larger button sizes), because there they are the only way to read the
  rest by touch.

## [0.4.0] - 2026-11-17

Fifteenth test build: a setup guide that explains each feature and lets you
switch on what you want, a background for the game's pop-up menus, two new
choices for the bag (the d-pad can reach the Sort tab; the bag pictures in one
row at the top), and chat text size as one small stepper. Every feature and
every new choice starts off. Not yet tested on a device.

### Added

- **Setup guide**, a window of seven screens that explains each feature in a
  few lines and has the feature's ON / OFF switch right there: Welcome,
  Quests (Quest icons, Quest arrow, Menu background), Bags, Vendors, Chat,
  "The round button and moving things", and "All set", which lists what is
  switched on and what is still off. Every feature still starts off; the
  guide is how you find out what there is and turn on what you want.
  - It opens by itself a moment after the first loading screen, once, on an
    account that has never pressed **Finish** or **Skip** in it. If you
    already use the addon you will see it once after this update, with your
    switches exactly as you left them.
  - A switch in the guide is the same switch as in the settings: it acts at
    once and is saved at once. Nothing waits for Finish.
  - **Back**, **Skip** and **Next** sit in the bottom row. With the
    controller, the d-pad moves the blue highlight, A presses and B closes;
    the highlight stays on Next, so pressing A again and again walks through
    the guide.
  - Only Finish and Skip are remembered (for every character on the
    account). Close, B, Escape, or the game closing its windows only hide
    the guide; it comes back at the next login, and a chat line says so the
    first time.
  - It never opens during a fight. If a fight starts while it is open it
    hides at once and comes back at the same screen when the fight ends.
  - When the game hides its whole interface (a cinematic, a full-screen
    view) the guide goes and comes back with it. That is not a closing: no
    chat line, nothing remembered.
  - **Reload now** on the last screen counts as Finish, so the reload does
    not bring the guide back.
  - Open it again at any time with the new **Setup guide** button in the
    bottom row of the settings (after "Move things"), or with `/pe setup`.
  - Nothing of it exists until it is first opened, and nothing of it runs
    while it is closed.
- **Menu background**, a new switch, off by default. With it on, a plain
  dark panel with a thin grey edge sits behind the game's pop-up menus while
  they are open, so the text is easy to read. The menu it is meant for is
  the one on a quest in the quest log (Track / Focus / Share / Abandon),
  which on this client is drawn with no background. The panel is only a
  picture behind the menu: the menu's entries are not touched, it never
  takes a tap, and it goes away when the menu closes. No reload is needed
  to turn it on or off. With the debug log on, the log also says whether
  the game's own menu background picture is missing on this client.
- **D-pad to Sort**, a new choice inside "Bag sorter", Off by default. With
  it On, the Gamepad UI on and the bag open, pressing **Left** from any slot
  in the bag's first (leftmost) column moves the controller cursor onto the
  Sort tab. On the tab **A** sorts the bags, **Right** goes back into the
  bag and **B** closes the bag as usual. Left from the first column used to
  wrap round to the last column; with this On it goes to the tab first.
  A is only taken while the cursor is on the tab and is handed back when
  the cursor leaves, the bag closes, a fight starts or the choice is
  switched Off. In a fight the game does not let an addon set this up: a bag
  first opened in a fight gets the route when the fight ends, and on a tab
  reached during a fight A does nothing (the stick click still sorts).
  One limit: if you close and reopen the bag, or fold one of your bags,
  during a fight, the game may deal its item buttons out to other slots and
  the addon cannot follow until the fight ends. Until then Left may jump to
  Sort from an odd slot, or not from the first column at all. Using items is
  not affected, and it is put right the moment the fight ends.
  Touch and the stick click work exactly as before. Using, equipping,
  selling and picking up items is not changed. Not yet tested on a device:
  whether A on the tab really sorts can only be seen there.
- **Bag icons**, a new choice inside "Bag sorter": "In the grid" (as the
  game draws it, and the default) or "One row at the top". With the Gamepad
  UI on, the game draws a picture of each equipped bag inside the bag
  window, in among the item slots, where they look like loose bags lying in
  your inventory. With "One row at the top" those pictures sit side by side
  in the top row, starting at the left, and every slot follows below in the
  same order as before with nothing in between. The window keeps its size.
  Items are not moved or packed, and the bag pictures still do their jobs
  (X folds a bag away, Y opens its menu, LB and RB jump between them). When
  the slots do not fill whole rows, the short row is the first one under the
  pictures. Switching back to "In the grid", or switching "Bag sorter" off,
  puts every button back where the game had it, at once. It does nothing
  in the mouse and keyboard style, where the game does not draw those
  pictures in the bag. With "D-pad to Sort" also On, Left goes to the Sort
  tab from the slots of the leftmost column, not from the backpack picture
  above them. Not yet tested on a device: that using, moving and selling
  items still works with it on, in and out of a fight, can only be seen
  there.

### Changed

- **Chat text size** is now one small stepper: **Smaller**, the size as a
  number, **Bigger**. One press moves one step through the game's own sizes
  (12, 14, 16, 18, 20, 24, 27) and then on to 30 and 34. The number is the
  size the game is using right now, so it also follows a change made from
  the game's own chat tab menu. The buttons stop at the ends: at the
  smallest size Smaller is drawn dim, at the biggest size Bigger is, and a
  press on a dim button does nothing.
- The **Chat text size** row is now shown whether "Big chat buttons" is ON
  or OFF; it never needed that feature. Because of this the "Big chat
  buttons" block has a "Hide options" button even while it is off.
- As before, every chat window gets the same size, and a press during a
  fight is held and applied when the fight ends (the row then says, for
  example, "Chat text size: 20 (after the fight)").
- **All features stay off by default**, also after they have passed a device
  test. The earlier plan was to turn each one on for everybody once it was
  proven; the setup guide replaces that: it shows what there is and you
  switch on what you want.
- Opening the chat window now also closes the setup guide, so only one
  Pocket Essentials window is ever open.

## [0.3.1] - 2026-11-17

Fourteenth test build: the arrow's "Quest in another zone" choice from 0.3.0
is taken out again. Not yet tested on a device.

### Removed

- Quest arrow: the **"Quest in another zone"** choice ("Point the way", the
  light blue arrow). A straight line across zones does not know where the
  zones connect, so it can point at a mountain wall; doing it properly needs
  a list of crossings, which is more than this addon should carry for now.
  The owner chose to postpone it. For a quest in another zone the arrow says
  "Outside this zone / Head to <zone>", as it did before 0.3.0. If you had
  chosen "Point the way", nothing happens: the choice is simply gone.

The Layout helper stays removed.

## [0.3.0] - 2026-11-17

Thirteenth test build: the arrow can now point at a quest in another zone,
and the Layout helper is gone. Not yet tested on a device.

### Added

- Quest arrow: a new choice, **"Quest in another zone"**.
  - **Name the zone** (the default) is what you have today: "Outside this
    zone / Head to Duskwood".
  - **Point the way** shows a **light blue** arrow pointing straight at the
    quest's nearest spot in the other zone, with the distance, and
    "Duskwood - Morbent Fel" under it. When you enter the zone the arrow
    turns gold and works as before.
  - It is a straight line, not a route: it knows nothing about roads, boats
    or mountains. The colour and the zone name are there to say so.
  - It only points within the same continent. For another continent, or a
    zone the game cannot place, the text stays as it is today.
  - Changing the choice takes effect at once.

### Removed

- **Layout helper.** It was written before the first device test and never
  tried in the game, and the game already switches to its Gamepad layout by
  itself. Placing things without dragging is what "Move things" does. If you
  had it switched on, nothing happens: the row is simply gone, and your
  game's layout is left as it is.

## [0.2.1] - 2026-11-17

Twelfth test build, from the debug log of the 0.1.0 play test (two sessions,
57 fights, no error and nothing blocked). Nothing changes in how the game
plays. Not yet tested on a device.

### Debug log

- Bag sorter no longer writes "stick click given back to the game" at every
  fight when no stick was taken. A line is written only when a stick is
  really taken or handed back, and "no stick taken: button only" once per
  bag opening.

## [0.2.0] - 2026-11-17

Eleventh test build, asked for during the play test of 0.1.0: a way to put
the arrow and the other on-screen pieces exactly where you want them. Not
yet tested on a device. (0.1.0's changes are still being tested too.)

### Added

- **Move things.** A new button at the bottom of the settings opens a small
  panel that moves the addon's on-screen pieces: the quest arrow, the "Press
  A to type" text, and the round button.
  - Pick a piece from the list; a gold outline shows where it sits, even if
    the piece itself is not showing at the moment.
  - Up, Down, Left and Right move it. One press is a small nudge. Hold the
    button and it keeps moving, faster after a moment.
  - With the controller: d-pad to a button, A to press or hold it, B to
    close. Touch works on the same buttons.
  - Reset puts the piece back on its preset spot. A piece cannot be pushed
    off the screen.
  - Positions are saved as you go and remembered between sessions.
  - The panel moves to the other bottom corner if it is in the way.
  - It cannot be opened during a fight, and closes if one starts.
- The preset choices ("Arrow position", "Round button position") are still
  there as starting points. Choosing a preset puts the piece exactly on it
  again.
- This does not use the game's Edit Mode and does not touch any of the
  game's own frames.

## [0.1.0] - 2026-11-17

Tenth test build, from the first long play test of 0.0.9 (five sessions and
about twenty fights with no error and nothing blocked). Six requests from
that test, built together. Not yet tested on a device.

### Added

- Big chat buttons: after you tap a chat button, "Press A to type" now shows
  in big letters in the middle of the screen, with where the chat is going
  under it ("Chat is set to Guild"). It goes when the chat box opens, after 12
  seconds, or when a fight starts. The chat line is still printed too.
- Chat text size: under "Big chat buttons" in the settings there is a "Chat
  text size" row with Smaller and Bigger buttons. Each tap changes the game's
  chat window text one step (12 up to 34), in every chat tab, using the game's
  own setting, so it is remembered. If you tap during a fight it is applied
  when the fight ends.
- Bag sorter: a "Sort key" choice: Left stick click (as before), Right stick
  click, or Button only (no stick is taken). The stick is still only used
  while the bag is open.
- Settings: a feature that is on and has options gets a "Hide options"
  button next to its switch. Tap it to fold the options away so the list is
  shorter; "Show options" brings them back. The feature stays on either way,
  and what you folded is remembered. It works with the d-pad and A as well.

### Changed

- "One big bag" is now called "Bag sorter" (the game's controller mode
  already shows one combined bag; what this feature adds is the sorting).
  If you had it switched on, it is still on.
- Quest arrow:
  - It keeps pointing at the same spot when the quest's progress changes
    (before, every kill made it start again).
  - It only swaps to another spot when that one is clearly nearer (at least
    a fifth nearer and 15 yards nearer), so it no longer flips between two
    spots at a similar distance.
  - After it has said "Here" and you walk away, that spot is left alone for
    three minutes and the arrow leads you to the nearest spot you have not
    been to, instead of pointing back at the place you just left. When you
    have been to them all it starts again.
  - When one part of a quest is finished, the arrow moves straight to a spot
    for a part that is not.
- The "Icon key" button has moved from the bottom of the settings into the
  "Quest icons" block, next to the other quest settings.

### Debug log

- The time on each line now comes from one clock, so lines within the same
  second are in order.
- The arrow's line says which spot it points at (the objective's number and
  the place on the map) and a new line is written each time the spot changes,
  with the reason.
- The "driver started / stopped" pair is no longer written on every quest-log
  change while no quest is focused.
- The long legend on the fight lines is written once per session.

## [0.0.9] - 2026-11-17

Ninth test build, from the first Pocket Probe file sent from the device.
Not yet tested on a device.

The probe showed that, with the Gamepad UI on, an addon opening the chat box
is blocked inside the game's controller code, and that afterwards the game
refuses its own controller actions (interact, cancel, clear target) in the
addon's name until a reload. This is the likely cause of the "blocked from
an action only available to the Blizzard UI" pop-up from the fourth device
test.

### Changed

- Big chat buttons, Gamepad UI on: a tap no longer opens the chat box. It
  sets where your chat goes (Say, Party, a channel, a whisper) and a chat line
  says "Chat is set to Say. Press A to type." For the next 12 seconds the
  controller's A button opens the chat box through the game's own key
  binding, which the game allows; the button is given back when chat opens,
  when the time is up or when a fight starts. During a fight the tap still
  sets the chat, but the button cannot be lent, so the line says to open chat
  yourself. With the Gamepad UI off, a tap opens the chat box as before.
- Pocket Probe 0.2.0: the trials that upset the controller run last and only
  when "Risky trials" is switched on; what the game refuses afterwards is
  counted in the table; the one-per-reload trials watch for after-effects.

## [0.0.8] - 2026-11-17

Eighth test build, from the first debug log sent from the device (0.0.7).
Not yet tested on a device.

The log showed one block: "The game stopped a protected step of Blizzard's
own interface", from the line where Big chat buttons opens the chat box, with
the Gamepad UI on, in town and out of combat (confirmed by the owner). The
message was still sent. This build does not fix that block; it makes the next
log name the exact step.

### Added

- Pocket Probe, a separate test addon (`probe/PocketProbe/`, its own
  `PocketProbe.zip` on each GitHub release, never in the player zips and never
  on CurseForge). It tries a list of addon actions by itself in each
  situation (Gamepad UI, in and out of a fight, dungeons, vendors, straight
  from a press) and saves whether the game allowed, blocked or forbade each
  one, and which values it hides. `scripts/read-probe.sh` prints the saved
  file as a table. Not for play.

### Changed

- Big chat buttons: the "not during a fight" rule now also asks the game's
  own combat restriction, which is what Blizzard's controller code checks and
  which can be on when the usual combat flag is not. This covers blocks during
  a fight only; the block in the log happened out of combat.
- Blocked-action report: with the debug log on, the game's own lines of the
  call stack are written to the log, so the next file names the exact step
  that refused. The report also says when the combat restriction was active.
- Debug log: records each change of the game's addon restrictions.

## [0.0.7] - 2026-11-17

Seventh test build, from the fourth device test. Not yet tested on a device.

### Added

- When the game blocks something Pocket Essentials tried to do, it now says
  what: one chat line per blocked action ("The game blocked Pocket Essentials
  from using …", with the file and line), and an entry on Settings > Errors
  listing which features were on. This is to find the cause of the
  "Interface action failed" message and the "blocked from an action" pop-up.
- A debug log that can be sent as a file. Settings > Errors has a "Debug log"
  switch (off by default; `/pe debug on` and `/pe debug off` do the same).
  While it is on, the addon keeps a timestamped line for each thing it does
  or decides, up to 10,000 lines, with no player names and no chat text.
  "Save log now" reloads the interface so the game writes the file
  (`WTF/Account/<account>/SavedVariables/PocketEssentials.lua`); "Clear log"
  empties it. `scripts/read-log.sh` prints the file as plain text.
- One big bag: a "Sort button" choice (Show / Hide). Hidden, the left stick
  click still sorts.

### Changed

- One big bag: the Sort button is now a tall gold tab against the bag's left
  edge, below the round bag picture, with the game's sort icon and "Sort"
  written down it. It follows the bag size.
- Sell junk: if the game refuses a sale, selling stops for that visit with a
  chat line, instead of trying every item (which brought the pop-up back
  again and again).
- Sell junk: the first sale of a visit is checked a second later; if the item
  is still in the bag, selling stops for that visit. This covers the game
  refusing without telling the addon.
- Sell junk: nothing is sold while the vendor's Buyback tab is showing.
- Big chat buttons: a tap during a fight no longer opens the chat box; a chat
  line says to try again afterwards. With the Gamepad UI on, the game refuses
  that step to addons in combat and printed "Interface action failed".

### Fixed

Found by a code review against Blizzard's interface source, not on a device.

- Repair: "Repairing for …" is now said only after the game accepted the
  repair; a refused repair gets its own line and is not counted as money spent.
- Big chat buttons: when the chat box cannot be opened the expected way, the
  addon no longer falls back to having the game read a typed command, which
  could make a later typed `/cast` or `/target` fail.
- The blocked-action report now recognises the game's call-stack format
  ("[File.lua]:123") and no longer drops a report when it cannot read the line.
- An error repeating many times a second (for example in the arrow's update)
  now only counts up, instead of reading the call stack every time.
- Quest icons on the minimap come back after a loading screen even when the
  game is a moment late with the player's position.
- Quest icons: helper spots that QuestieDB ties to an item now get icons.

## [0.0.6] - 2026-11-15

Sixth test build. Not yet tested on a device. It also carries 0.0.5, which has
not been tested yet either.

### Added

- Quest icons: a new choice, "Spots per objective" (All, 10, 5 or 3, set to 5
  at first). Each objective now shows at most that many icons in a zone,
  spread across the area its spots cover, instead of one icon on every spot.
  An objective with fewer spots than the limit looks the same as before.
  "Merge nearby icons" works as before. It applies to the world map and the
  minimap. `/qd spots all`, `10`, `5` or `3` does the same by typing.
- The quest arrow still points at the nearest spot, and that spot always keeps
  its icon, even when it is beyond the limit.
- Settings: an "Icon key" button at the bottom opens a page that shows each
  quest icon in its real colour and what it means (Kill, Loot, Use, Explore,
  Turn in).
- Settings: a "Reload UI" button at the bottom, so you never need to type a
  reload.

## [0.0.5] - 2026-11-15

Fifth test build. Not yet tested on a device.

### Changed

- The text under the quest arrow is wider, so short messages fit on one line.
- Messages shown without an arrow ("No quest focused", "Outside this zone")
  now sit where the arrow normally is, instead of lower down.

## [0.0.4] - 2026-11-15

Fourth test build. Tested on the device: both fixes work.

### Fixed

- Green minimap with "Hide blue haze" on: we no longer swap the minimap's
  quest area textures (the blank texture is gone).
- Arrow text cut off with "...": the quest name under the arrow now wraps to
  two lines, and only names longer than two lines are cut.

## [0.0.3] - 2026-11-15

Third test build. Not yet tested on a device.

### Changed

- Quest arrow with no focused quest: instead of pointing somewhere, it says
  "No quest focused" and "Focus one in your quest log".
- Focused quest in another zone: the arrow says "Outside this zone" and
  "Head to <zone>".
- When the objective is behind you, the arrow is replaced by "Turn around".
- Quest icons: "Show icons for" now defaults to Tracked quests (your tracked
  quests plus the focused one). If 0.0.2 had you on Focused quest, you are
  moved to Tracked quests once; All quests is kept.

## [0.0.2] - 2026-11-15

Second test build, with fixes from the first device test of the quest
features. Not yet tested on a device.

### Changed

- Quest arrow follows the quest you **focus** in the quest log, instead of a
  quest picked by tapping an icon. With no quest focused, it points at your
  tracked quests. For a focused quest in another zone it names that zone.
- Quest icons: new "Show icons for" choice. Focused quest (default; with none
  focused, your tracked quests), Tracked quests, or All quests. The map is
  readable again.
- Tapping a quest icon only shows its text; it no longer changes the quest.
- Quest arrow is now a proper pointed arrow.
- The round "PE" button and the whisper badge are smooth instead of stepped.

### Fixed

- The blue haze stayed on the minimap. It is now hidden again after every
  loading screen and zone change (untested on device).

## [0.0.1] - 2026-11-15

Nothing in this version has run on a device yet.

### Added (untested on device)

- Settings window with one big on/off switch per feature, an Errors page, and
  the round "PE" button (also `/pe` and the minimap addon-list button).
- Quest icons on the map and minimap, with Blizzard's blue haze hidden.
- Quest arrow to the nearest objective in your zone, with distance.
- One big bag: Blizzard's combined bag with a big Sort button (L3 sorts while
  it is open) and three sizes.
- Sell junk automatically at vendors.
- Repair automatically from your own money.
- Big chat buttons: one per channel and per recent whisperer, with a badge for
  unanswered whispers.
- Layout helper (experimental): one-tap switch to Blizzard's Gamepad layout
  and back.

### Dependencies

- QuestieDB (the GitHub bundle pins 1.1.1; CurseForge installs the latest), for the two quest features.
