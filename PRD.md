# WoW Forever Pocket Essentials — Product Requirements

Read this whole file before doing anything in this repo. It is the product spec
and the source of truth for what is being built and why. Detail lives in
`docs/`. If something here turns out to be wrong, fix this file in the same
change.

## How to work in this repo

These rules come from the owner (the maintainer) and override your defaults.

1. **Go slowly, one item at a time.** Pick the single next item from
   the current "Roadmap" phase, agree on it with the owner, and finish it before starting
   another. Do not build ahead.
2. **Nothing counts as working until it has run on the device.** The owner is
   the only one who can test in game. After each change that affects the game,
   stop, hand over a zip, say exactly what to look for, and wait for the result.
3. **Use existing addons first.** Write new addon code only when no existing
   addon fits or loads on this client, and say so before writing it.
4. **Ask before adding scope.** Do not add features, addons, settings or
   scripts the owner did not ask for. Propose them instead.
5. **Explain in plain language.** The owner is a player, not an addon
   developer. Lead with what changes for them in game.
6. **Keep this file current.** Update "Status" and the "Facts" in
   `docs/ARCHITECTURE.md` whenever something is tested, decided or disproved.
7. **Spec-driven:** new features start as a spec in `docs/superpowers/specs/`,
   approved by the owner, before any plan or code. Then a plan in
   `docs/superpowers/plans/`, a subagent-driven build reviewed against the
   spec, and the owner's device test.
8. **The handheld comes first.** The device runs the game at about 40 frames a
   second with little to spare; the addon must leave it to the game. Every
   spec answers "what does this cost on a handheld at 40 fps?": what runs when
   nothing changed (it should be nothing), what runs per frame or on a timer,
   and what it listens to in a fight. A feature that costs too much is cut,
   slimmed or kept Off, however nice it is. Costs are measured on the device
   with the probe's recording, before and after, not guessed from the code.

### Automation rules

Every feature that acts without a button press is held to these. "Stop" means: do nothing more for
this visit, window or request, and leave the game's own screen to the player.

1. Never acts in a fight (`PE:InCombat()` or `PE:CombatRestricted()`). It waits only where waiting is
   harmless (vendor work); otherwise it simply does not act.
2. Tries once. If the expected result does not happen it stops for this visit. If the game refuses the
   call (`PE.blockedSerial` changed: a blocked or forbidden action, which shows the game's own popup
   once), that automation remembers it in the saved settings ("the game does not allow this on this
   client", cleared when the addon's version changes), so the popup can appear at most once per
   function, ever. "Switches itself off" means it stops acting and its row reads "The game does not
   allow this here."; the saved switch itself is left as the player set it. The probe finds this out
   first, on the testing addon, so the player's addon need not.
3. Never chooses between options for the player and never spends or gives up anything the player has
   not plainly agreed to.
4. Re-reads what it is about to touch right before acting. Unreadable ("secret"), nil or changed means stop.
5. Puts at most one short line on screen per action.
6. On or Off, nothing in between: no pause, no "hold a button to skip", no extra key bindings. Where an
   automation would accept something on the player's behalf (rule 3) it waits 3 seconds first with one
   line on screen; the game's own popup is still up for those 3 seconds, so the player can decline
   there, and the addon acts only if the request is still pending.
7. Every handler goes through `PE:Safe` / `PE:Wrap` / `mod:After`; every game call is verified in
   wow-ui-source `forever` or listed in `docs/ARCHITECTURE.md` as unverified with its worst case.
8. Own On/Off switch, Off by default, tagged Experimental, never offered by the setup guide, with debug
   lines that say why it did or did not act. No player names in the log.
9. Never hides, clicks or writes to a game popup or frame. The game closes its own popups.

Sell junk and Auto repair (`Vendor.lua`) are held to these rules already. The shared guard is `Auto.lua`
(`PE.Auto`).

## Vision

Make WoW Forever comfortable to play on any handheld, with touch and a
controller together. Keep it light on performance, and never ask for precise
taps or typed commands. Performance and user experience come before new
features.

## Who it's for

Anyone playing WoW Forever on a handheld, on any device that runs the client.

Dev note: the reference test device is a Retroid Pocket 6 (12 GB, Droid Deck,
720p).

## Reference setup

| | |
|---|---|
| Device | Retroid Pocket 6, 12 GB RAM, Android |
| How the game runs | Through Droid Deck (the Windows arm64 client on Android), 720p today, may move to 1080p |
| Game client | WoW Forever 1.60.1 (70938), arm64. Addon interface `16001`. English client |
| Input | Blizzard's built-in gamepad support, working out of the box. Touch screen for everything else. The on-screen keyboard is opened with a three-finger tap or a bound controller button; an addon cannot open it |
| Install method | Download the zip on the device, pull it into the AddOns folder through Droid Deck |

WoW Forever runs Classic-era content on the modern (retail-style) addon API.
Addons written for Classic Era 1.x generally do not load; target interface
`16001` and the modern API (`C_QuestLog`, `C_Map`, `C_AddOns` and so on).
The client's internal game name is "Camelot".

## Goals, in priority order

### 1. Questing
- Icons on the world map and minimap showing where each quest objective is
  (kill, loot, interact, turn in). Blizzard's blue "haze" areas are not direct
  enough and should be hidden.
- An arrow that points toward the current objective.

### 2. Bags
- One combined bag window instead of separate bags.
- A way to sort it.
- Not needed: bank view, other characters' bags.

### 3. Vendor chores
- Automatically sell junk (grey items) when visiting a vendor.
- Optional automatic repair.
- Not needed: other automation (camera and so on).

### 4. Chat
Chatting is hard on a handheld because targets are too small to tap.
- A large icon that sits permanently on screen.
- Tapping it opens a panel of big buttons: one per channel the character can
  currently talk in (Say, Party, Guild, General, Trade and so on), plus
  private messages.
- Private messages show as a short list of big name buttons, most recent
  whisperer first.
- Tapping a channel or name opens the chat box already set to that target.
- The icon indicates when there is an unanswered whisper.

### 5. UI layout
- Some way to arrange the interface that does not depend on fiddly touch
  dragging.

### 6. Settings panel
- One touch-friendly place in game where each feature of the bundle can be
  turned on or off, with big targets and no typed commands.

## Non-goals

- Matching the desktop addon setup feature for feature.
- Combat addons (damage meters, boss timers). The client does not support
  combat-log addons anyway.
- An entry on Forever's radial wheel (dropped 2026-11-15: the game gives
  addons no safe way to add one; see `docs/DECISIONS.md`).
- Icons for quests not yet picked up (dropped 2026-11-15: the addon stays
  focused on quests you have accepted).

## What would make this a failure

- A noticeable drop in frame rate or longer load times compared with no addons.
- Anything that needs precise tapping, small targets or typed slash commands
  for everyday use.
- A bundle that needs manual steps beyond "extract the zip into AddOns".

## Deliverable

- One zip, with each addon's folder at the zip root: `PocketEssentials` and
  `QuestieDB`.
- Built by `scripts/build.sh` so it is repeatable.
- Versioning: semantic versioning (MAJOR.MINOR.PATCH), starting at 0.0.1.
  The version lives in `PocketEssentials.toc` and `CHANGELOG.md` and must match.
- CurseForge: PocketEssentials alone, QuestieDB as a required dependency
  (project 1696795). GitHub zip: both folders, QuestieDB pinned at 1.1.20. From the first CurseForge release on, the GitHub zip stops bundling QuestieDB (a step of the CurseForge launch: `build.sh` stops bundling it, the README install steps say to download both, and this line changes).

## Status

**The stabilise rule lifted for one list (2027-01-01).** After a session with Tim (a healer in
dungeons on a handheld) and the owner's first evening on a desktop screen, the owner lifted the
"no new features" rule for the session's list only (`docs/01-01-tim-session/NOTES.md`). The list
is split into three builds, each tested by itself: **build 1** (0.35.0, below) the fixes; **build
2** the settings re-organised (Vendors becomes Automations), an easy setup with one button, a
simpler quest icon card with a drawer for the quest helpers, the arrow on gather quests, and the
Quick Menu setup wording; **build 3** the tank key, invites (from a whisper or the group finder),
minimap zoom buttons, rogue and warlock reminders, a Shoot button for wands, the shaman totem sets
and gear sets, which waits for the probe's answers from build 1. Builds 2 and 3 each need their
own spec, approved by the owner first. The rest of the stabilise phase stands.

**0.35.0, the fixes from the session with Tim (build 1 of 3), built 2027-01-01, not yet tested
on a device** (branch `round-0.35.0`, with probe 0.12.0). Teammate boxes: health empties from the
top (new row Teammate health, Top to bottom or Sideways), the first name cut at a whole letter
with no dots, a steady gold outline on the teammate you target, one log line to find the
flashing Tim sees; the small timer icons make rows as long as the room and the boxes step one
row higher over a second row (outside a fight; lifted boxes 3 and 4 shorter). The pet's name
clears its strip, the ammo count fits numbers over 999, the buff timer bars narrow to fit at
110% (53%), the PE button stands clear of the game's raid panel. The Quick Menu's last line is
three equal buttons; the quest arrow starts at 90% and bag sort on the right stick. The minimap
quest icons ask the game two things fewer each tick standing still (the zoom is still read each
tick). Probe 0.12.0: twelve
handheld questions for builds 2 and 3, never in an automatic pass. Not built: the range fade's
exemption for your target (waits for the saved file), and moving the buff timer bars above the
pet buffs (that spot is inside the chat). An existing layout is written once more at the first
login, and a chat line asks for one reload from the settings. Spec `docs/superpowers/specs/2027-01-01-0.35.0-tim-session-fixes.md`
(with "As built"); waiting for the device test: `docs/TESTING.md` 50. The "120%" was the owner's and means
the game's UI scale (answered 2027-01-02): a layout that fits at UI scale 120% is a build 2 item.

**The stabilise phase (since 2026-12-28).** The builds outran the testing: thirteen builds
followed 0.27.0 before one of them had a recorded result from a real fight. So until the open
items are closed there are **no new features**. Every open item ends in one of four boxes:
**works** (proven on a device), **fixed** (then proven), **retired** (row and code removed) or
**parked** (written down with a reason). One build per round, one download, play as normal, one
saved file back. The list of open items, the rounds and what waits for a mockup are in
`docs/superpowers/plans/2026-12-28-game-plan.md`.

**0.33.1, lighter (performance only), built 2026-12-29, not yet tested on a device** (on top
of `round-0.33.0`, with probe 0.11.2). After the owner saw about 5% CPU standing still on 0.33.0
and stutter while the probe was enabled. Nothing the player sees changes: work is done only
when something changed. The three scripts that run every frame (minimap quest icons, quest
arrow, the square map's words) only add up the time outside the error catcher; the player's
position is read once per frame; a minimap icon is placed again only when it moved half a pixel;
a nameplate that appears is tracked once; a spell picture that is not on screen waits for its
half to show before it copies its colour, range dot, count and glow; the target's state is read
once per health event; the log's clock text is kept for its second. Probe 0.11.2: the
performance recording no longer starts by itself. Four parts of the spec were left as they
were, or done only in part, because they could not be done without changing what shows (the
cooldown read of the spell pictures, a class colour kept between health events, the log
question for a new nameplate, a hidden spell picture's new texture): see the changelog,
"Not done". Nothing was measured off the device: `docs/TESTING.md` 49 asks for the number
before and after. Spec `docs/superpowers/specs/2026-12-29-0.33.1-lighter.md`.

**0.33.0, the ammo and shard count and combo points gold at five, built 2026-12-29, not yet
tested on a device** (branch `round-0.33.0`, probe 0.11.1 unchanged). Two small pieces by the
bars, decided on the mockup boards "Ornaments" and "By class". One switch, experimental and
Off: Ammo and shard count (one box under the left end of your bar with the item's picture and
the number, red when low; only for a class that uses ammo and for a warlock; `SlimCount.lua`).
Without a switch: the combo gems turn gold at five points (a second fill on each gem that the
game fills only at five). Spec `docs/superpowers/specs/2026-12-29-0.33.0-count-and-combo-max.md`;
waiting for the device test: `docs/TESTING.md` 48. Whether the soul shard is still item 6265 on
this client is not known until a warlock logs in.

**0.32.1, four fixes from the review of 0.32.0, built 2026-12-28, not yet tested on a device**
(branch `round-0.32.0`, probe 0.11.1 unchanged). The dispel sign no longer stays on a box after
the party changes (each of the game's aura boxes is asked to draw again at a group change); our
own read is skipped in a raid and for an empty place; a tap's log line says out of a fight
whether the target changed, and the log says once whether the sign takes taps; `docs/TESTING.md`
47 corrected (raid, one more step, two things to know). This is the build for device test 47.

**0.32.0, tap a teammate and the dispel sign, built 2026-12-28, not yet tested on a device**
(branch `round-0.32.0`, probe 0.11.1 unchanged). Approved from the mockup page (board "In a
party"). Two switches for a healer, both experimental and Off: Tap a teammate to target (the
game's own unit buttons on UIParent over the teammate boxes, the addon's first secure frames;
shown and hidden by the game, everything else out of a fight only) and Show what you can dispel
(the game's own aura box on each teammate box draws an edge, a wash and a corner sign in the
kind's colour for a harmful effect the character can remove; our own read is for the log and
the fallback). Without a switch: the teammate boxes are as wide as the room before the outer
left spell panel on the real screen (66 at UI scale 100%, 51 at 110%, never under 43), so
teammate 4 no longer meets the panel at 110%. Two new self-checks. Spec
`docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md`; waiting for the device
test with two players in one party: `docs/TESTING.md` 47. The sign above a friendly player's
head waits for the nameplate marks to be seen on a device.

**0.31.0, the first stabilise round, built 2026-12-28, not yet tested on a device** (branch
`round-0.31.0`, with probe 0.11.0). No new features. The layout reads the real screen size
(the owner plays at UI scale 110% since 12-26: 1241 by 698 units, not the 1365 by 768 the layout
was built for): the large timer icons and the tracked buff icons are written from the bottom
middle, a size change is followed (after a fight when it comes in one), and what does not fit at
a smaller size is reported, not moved. The two nameplate rows that never drew anything (Quest mob
marks, Spot your target) are mended and Fade other nameplates is removed. Chat: a note when a
chat window is out of the tab row (the best-supported cause of the second player's misplaced
typing line), typing line lines in the log, a slimmer Chat trace, and the stuck check with its
"Fix chat (reload)" button removed. A totem's time is set from its start time and length when
the game's timer cannot be used. The Debug log no longer repeats lines that carry no news. Six
proven rows leave the Experimental section (No tooltips in fights, Free slots number, Status
icon size, Quiet red errors, Smaller stun alert, Chat background); the target's
name gets more room; the chat is a whole number of lines high; the three known test failures are
fixed. The probe answers everything it can ask by itself in two taps. Spec
`docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md`; waiting for the device test:
`docs/TESTING.md` 46. Known and only reported at 110%: the buff timer bars over the player bar,
pet bar and pet buffs, the focus frame against the game's quest list, teammate 4 against the
outer left spell panel in a party, the XP bars against the raid corner in a raid
(`docs/SCREEN-MAP.md`, "Smaller screens"); they wait for the mockup round.

**0.30.8, the holiday feedback round, built 2026-12-26, played on the device** (branch
`round-0.30.8`): the game's quest list kept see-through and shrunk in fights too, **Status icon
size** (100% to 250%), other addons' refused actions saved with Catch all errors On, and a Debug
log of 120,000 lines. Spec `docs/superpowers/specs/2026-12-26-0.30.8-holiday-feedback.md`.
**Device evidence, the owner's saved file of 2026-12-28:** 18 sessions and 192 fights on 0.30.8
with 0 errors of ours and 0 self-check failures; the game's quest list stayed away in the
fights; Status icon size ran at 150%; the log reached 20% full with no trouble reported. The same
file holds 78 refused actions of another guide addon in 8 bursts, 7 of them starting at a quest
hand-in with a reward choice (none ours; whether our Auto turn-in plays a part is test 46's
question). Steps 5 to 7 of `docs/TESTING.md` 45 were not reported. The file also carries the
0.30.x builds before it in daily play; their own steps (tests 43 and 44) were not walked.

**0.30.7, the clean-up round, built 2026-12-22, its own steps not run** (with probe 0.10.3):
**Buff icon size** (Small, Medium, Large) for the tracked buff icons, the **Late text note**
(one chat line when the handheld's keyboard hands over part of a message after Send), two more
Chat trace lines, and a settings scroll bar whose gold block can be dragged. Spec
`docs/superpowers/specs/2026-12-22-0.30.7-cleanup-round.md`.

**0.30.6, walking NPCs, dungeon wording, buff row, QuestieDB 1.1.16, Reset dungeons, Arrange without
the switch, built 2026-12-22, not yet tested on a device** (branch `round-0.30.6`). Spec
`docs/superpowers/specs/2026-12-22-0.30.6-walking-npcs-and-buff-row.md`.

**0.30.5, minimap outline test switches, built 2026-12-21, not yet tested on a device** (branch
`round-0.30.3`, with probe 0.10.2): three experimental switches under Blue quest areas to find what
removes the outline the minimap keeps. Spec `docs/superpowers/specs/2026-12-21-0.30.5-minimap-outline-tests.md`.

**0.30.4, Show experimental features and chat picks refused in a fight, built 2026-12-21, not yet
tested on a device** (branch `round-0.30.3`, with probe 0.10.0 "Check everything"): a General tab
switch hides the unproven features (one already on stays visible), Mount square is proven, and a
Quick Menu pick in a fight is refused with a note instead of lending A after it. Spec
`docs/superpowers/specs/2026-12-21-0.30.4-experimental-switch-and-fight-picks.md`.

**0.30.3, chat picks always set the channel and Battle.net whispers, built 2026-12-21, not yet tested on a device**
(branch `round-0.30.3`, on top of 0.30.2, which carries 0.30.1's settings regrouping and the
Switch-style Button style): the test switch **Chat: A only** is gone. The second player's 12-20
saved file showed it On, so Say picks went to a Battle.net friend. Spec
`docs/superpowers/specs/2026-12-21-0.30.3-chat-picks-set-the-channel.md`. Same build: Battle.net
whispers in the Quick Menu, saved by BattleTag (`docs/superpowers/specs/2026-12-21-battle-net-whispers.md`). And a
deep chat trace inside the Chat trace row, to map the stuck chat (`docs/superpowers/specs/2026-12-21-chat-deep-trace.md`).
Device steps in `docs/TESTING.md` under 44 ("0.30.3").

**0.30.0, automation with guard rules, built 2026-12-17, not yet tested on a device** (branch
`round-0.30.0`, on top of 0.29.0, so one download carries both): nine automation rules (above) and
a shared guard (`Auto.lua`); **Auto turn-in** and **Auto accept quests** (the first never picks a
reward, takes gold or items); a new **Social** tab with five switches (decline duels from
strangers, accept invites from friends and guild, accept summons, accept resurrections, decline
invites from strangers); guards on Sell junk, Auto repair and bag sort; a free bag slots number;
**Keep chat over a reload**; **Reading text size**; **Class colours** on our bars; a **Graphics
steps** card with a lighter preset and the way back. Everything new is Off, Experimental and not
offered by the setup guide. Probe 0.9.0 can ask the game first whether an addon may make the calls.
Spec `docs/superpowers/specs/2026-12-17-0.30.0-automation-and-backlog.md`; waiting for the device
test: `docs/TESTING.md` 44. Not built, with the reasons: `docs/superpowers/ideas/2026-12-17-backlog-after-0.30.0.md`.

**0.29.0, the round after test 42, built 2026-12-16, not yet tested on a device** (branch
`round-0.29.0`, on top of 0.28.0): Chat background in three fixed strengths (Light, Medium, Dark),
a new **Quick Menu** tab with four separate pieces in the PE button's window (Talk in, Quick
messages, Whispers, Mount square), a menu background measured from the menu's items, Map size that
moves the target buttons and the wheels with the map (clean up to 110% round, 100% square), the PE
button's default spot clear of the game's Battle.net notification, log lines on why nameplates were
not usable, and the old batch switch code removed. Screen layout and Quest XP preview lose the
Experimental tag, and Quest XP preview switches itself On once for a player who never touched it.
Spec `docs/superpowers/specs/2026-12-16-0.29.0-after-test-42.md`; waiting for the device test:
`docs/TESTING.md` 43.

**0.28.0, the quality-of-life round, built 2026-12-15 and 12-16, device-tested 2026-12-16**
(branch `feature-0.28.0`, on top of 0.27.0; test 42 passed that day, with no fight in it, so the
fight rows had no result; its feedback started 0.29.0): a new **Combat** tab after Screen layout, and a
**Small tweaks** card at the bottom of a tab (one On/Off line per small tweak). Chat gets rows to
find out why typing stops after a few messages (Chat trace, Chat fight notice, Chat stuck check,
Chat: A only), three quick messages and a Chat background darkness. Your debuffs on the target can
be drawn by the game's own aura box, so they stay in fights. Also new: low-health colour, fade
teammates out of range, quest mob marks, spot your target, fade other nameplates, no tooltips in
fights, quiet red errors, smaller stun alert, queue and invite alert, quest XP preview. Everything
new is Off by default and marked Experimental. The three quest objective icons are our own art now,
Loot sparkles was rewritten from the game's own source, and the credits name QuestieDB only. Spec
`docs/superpowers/specs/2026-12-15-0.28.0-qol.md`; device steps: `docs/TESTING.md` 42.

**0.27.0 (2026-12-15, device-tested):** 0.26.0 made safer (layout changes wait for Edit Mode to
close, no put-back at every login, the focus frame moved, wording). Spec
`docs/superpowers/specs/2026-12-15-0.26.0-hardening.md`. The device test (`docs/TESTING.md` 41)
passed on 2026-12-15: six sessions, no errors; its feedback started 0.28.0.

**0.26.0, the clean-up build, built 2026-12-14, tested as 0.27.0 (above)** (branch
`cleanup-0.26.0`, on top of 0.25.0): the 37 batch rows of 0.22.0 to 0.25.0 are folded in (33 built
in, four kept as ordinary settings), the Controller tab is "Screen layout" with about eleven rows
and a "More settings" row, ten tabs are eight (Errors and Debug log are "Help", Quest icons and
Quest arrow are "Quests"). A login that finds the game's own layout active switches back to the
character's layout by itself (not while the Gamepad UI is off, and not after two such logins in
a row); "Use my layout" and "Remove the old shared layout" are new rows. A test build switches the
Debug log on and has a "Start as a new player" reset (with Edit Mode closed and out of a fight: the Gamepad layout
made active if ours was and our two layouts removed, then every feature off, then everything
forgotten, then a reload). While the Debug log is on the addon checks itself (layout not active, pieces off the
screen, new overlaps, a missing bar, refused actions, errors), and "Flag this" marks a moment. The
log reader has `--report`. Grey items Auto sell junk would sell carry a gold coin in the bag
("Coin on junk", Bigger bag card). The code paths a folded-in row no longer reaches are still in the
files; removing them is a later change. Device test: `docs/TESTING.md` 41 (passed 2026-12-15, as 0.27.0).
Unproven off the device: `docs/ARCHITECTURE.md` ("Unverified API": `OnLayoutDeleted`, the switch
back at login, the coin overlay). Spec `2026-12-14-0.26.0-cleanup.md`. Next, on mockups first: the
look of the bars, map, empty slots and PE button.

**0.25.0, room on the screen, teammates, raids, timers by side and marks you can read, built
2026-12-03, not yet tested on a device** (branch `batch-0.25.0`, on top of 0.24.0): nine new rows
under a "0.25.0" heading on the Controller tab, all Off by default, with their own "Turn all on"
and "Turn all off" and a fourth login line in the Debug log. The rows: four teammate boxes in the
lower left corner, the game's raid frames in the top left corner (with a setting for the controls
reminder), the game's four timers by side, your debuffs bigger and with numbers (Auto, On or Off),
a switch for the game's quest list with a quest timer box, a map size row (50% to 200%), text at
16 with taller bars, marks at 16 with an elite dragon, and the chat picker in a fight. Installing
it changes nothing until a row is turned On. Waiting for the device test: `docs/TESTING.md` 40.
Unproven off the device: `docs/ARCHITECTURE.md` ("Unverified API") and the spec's "As built"
(`2026-12-03-0.25.0-layout.md`).

**0.24.0, what the slim bars lost, QuestieDB 1.1.7 and the leftovers, built 2026-11-30, not yet
tested on a device** (branch `batch-0.24.0`, on top of 0.23.0): fourteen new rows under a "0.24.0"
heading on the Controller tab, all Off by default, with their own "Turn all on" and "Turn all off"
and a third login line in the Debug log. Eleven rows bring back on the slim bars what the game's
own unit frames show (combo points, pet happiness, the aggro edge, elite / rare / level colour,
the PvP flag, the raid marker / quest boss / "Dead", the cast bar's icon and shield, pet power and
attacking, a shaman's totems with a tap guard over the game's hidden totem buttons, the in-combat
and other states with the druid mana strip, and your debuffs on the target). The others: a
QuestieDB warning when it is missing, the game's bars above the map while our spell pictures are
off, and stepping aside while the game's Gamepad UI is off. Without a row: the QuestieDB 1.1.7
data and two Debug log lines for the open faults (a chat channel pick, Controller layout off).
Installing it changes nothing until a row is turned On. Waiting for the device test:
`docs/TESTING.md` 39. Unproven off the device: `docs/ARCHITECTURE.md` ("Unverified API") and the
spec's "As built" (`2026-11-30-0.24.0-batch.md`).

**0.23.0, from the owner's test of 0.22.0, built 2026-11-30, not yet tested on a device**
(branch `batch-0.23.0`, on top of 0.22.0): three new rows under a "0.23.0" heading on the
Controller tab, all Off by default, with their own "Turn all on" and "Turn all off" and a second
login line in the Debug log: an entry in the game's options (a page with a button that opens our
window once the options and the Esc menu are closed), spell wheels inside the screen (the real
bars fixed at about 100 up) and a resting zzz by the slim player bar. Four 0.22.0 rows are fixed:
"Round and square pictures" (the old "Bigger direction marks": face buttons round, D-pad
square, no marks), "Menu arrows, always" for a controller player, "Place the game's timers"
redone (buff icons above the bars, timer bars at the left wall or by the target, the chat at its
normal height, the PE button under the hints box) and its side choice labels. Installing it
changes nothing until a row is turned On. Waiting for the device test: `docs/TESTING.md` 38.
Unproven off the device: `docs/ARCHITECTURE.md` ("Unverified API") and the spec's "As built"
(`2026-11-30-0.23.0-batch.md`).

**0.22.0, the parked batch, built 2026-11-27, not yet tested on a device**
(branch `batch-0.22.0`, on top of 0.21.0): eleven rows and one choice row
under a "0.22.0" heading on the Controller tab, all Off by default, with
"Turn all on" and "Turn all off" and a login line in the Debug log that lists
every row: empty spell slots drawn cleanly, menu arrows always, the D-pad by
direction, the square map's name strip, bigger direction marks, the target
menu above the tooltip, the cast bar and focus frame in Arrange, the game's
timers placed (with a left or right choice for the buff bars), a layout for
each character, large spell panels whole at 110% and 120%, and the mount
square redrawn live. Installing it changes nothing until a row is turned
On. Waiting for the device test: `docs/TESTING.md` 37. Unproven off the
device: `docs/ARCHITECTURE.md` ("Unverified API", the 0.22.0 rows) and the
spec's "As built" (`2026-11-27-0.22.0-parked-batch.md`).

**0.19.0 to 0.21.0, reported working by the owner, formal steps not run**
(0.19.0 and 0.20.0 on 2026-11-25: the square map "looked so nice", whole
names work; 0.21.0 on 2026-11-26: "this version is working great, including
the mount button", so an addon's tap may summon the mount). The saved file of
2026-11-27 shows no refused action dated after 2026-11-24, a second
character (a new mage) taking the built-in arrangement with no layout write,
49 fights, and the mount called on the warlock. `docs/TESTING.md` 34 to 36
were not run step by step.

**0.21.0, Quick slots (the mount square), built 2026-11-25** (reported
working, see above) (branch `playing-screen-0.17.0`, on top of 0.20.0): a row
"Quick slots" in the Chat picker's settings, Off by default; with it On the
window the round button opens ends with a "Quick slots" line holding one
square, the mount. A tap gets on the chosen mount or gets off
(`C_MountJournal.SummonByID` / `Dismiss`, as the game's own Mount button
does) and closes the window; in a fight a tap asks nothing of the game. A
row "Mount" steps through the character's mounts ("First favourite" until
one is picked; saved per character). Nothing listens or ticks, and nothing
is put on a spell bar. Whether an addon's tap may summon was the open
question; the owner's report of 2026-11-26 says it does. Spec
`docs/superpowers/specs/2026-11-25-0.21.0-mount-slot.md` (with "As built").

**0.20.0, after the first sitting, built 2026-11-25** (reported working) (branch `playing-screen-0.17.0`, on top of 0.19.0): whole names on
the slim bars (row "Names on the bars", Whole name by default); the
arrangement saved on the device on 2026-11-25 is the built-in one, and saved
offsets are counted from it once, so with Arrange it yourself On nothing
moves; the seven "Part: ..." rows and the untried trigger hook are removed;
the spell wheel buttons are a piece of the Arrange window without a second
switch. `docs/TESTING.md` 35 (with 34 for the
square map) was not run step by step. What the offline tests cannot show: `docs/ARCHITECTURE.md`
("Unverified API": the surname read, the wheels after a move) and the spec's
"As built" (`2026-11-25-0.20.0-after-first-sitting.md`).

**0.19.0, the square map, built 2026-11-25** (reported working)
(branch `playing-screen-0.17.0`): a row "Map look" on the Controller tab,
Round by default; "Square, bigger" gives a 200-across square map at the
bottom middle with the place name, clock and coordinates inside it. Round is
0.18.0 unchanged. `docs/TESTING.md` 34 was not run step by step. What
the offline tests cannot show is listed in `docs/ARCHITECTURE.md`
("Unverified API", the square map's rows) and in the spec's "As built".

**Playing screen, first device sitting of 0.18.0, 2026-11-25** (pre-release
v0.18.0 on branch `playing-screen-0.17.0`; `main` is 0.15.0): Slim bars and
Arrange it yourself both work, no errors and no refused action, "the overall
experience was incredible". Asked for next: a better-looking map (bigger,
with a clean square frame), the owner's arrangement as the built-in one, whole names on the
bars, the Part rows removed, the spell wheel buttons movable. Buff and debuff
boxes wait for the probe's "Buffs in a fight" run. Details: CHANGELOG 0.16.4
to 0.18.0 and `docs/TESTING.md` 31-33.

Offline test suite (2026-11-15): the API audit found all 236 game names the addon uses in Blizzard's source for this build (169 documented, 67 seen only in Blizzard's own code, whose restrictions are unknown), and the rule tests and smoke test pass offline; no addon bug has been found by them so far. None of this proves behaviour in the game; see `docs/TESTING.md`.

In progress: device testing. Version 0.0.3 (test build) carries the fixes from
the first device test of 0.0.1 (in 0.0.2) and the maintainer's follow-up on
the arrow and icon defaults (spec `docs/superpowers/specs/2026-11-15-arrow-messages.md`).
Version 0.0.4 (test build) carries fixes 3 and 6 from the second device test
(spec `docs/superpowers/specs/2026-11-15-green-minimap-and-arrow-text.md`).
**Third device test, 2026-11-15 (0.0.4):** no green minimap, no haze, and the
arrow text wraps. Asked for: a wider text line (only one short word wrapped)
and text-only messages shown higher, where the arrow normally is. Both are in
0.0.5.
Version 0.0.6 (test build) carries three items: at most N icons per quest
objective ("Spots per objective", default 5; the arrow's spot always keeps
its icon), an "Icon key" page in the settings, and a "Reload UI" button in
the settings (spec
`docs/superpowers/specs/2026-11-15-fewer-spots-icon-key-reload.md`). It ships
with 0.0.5's two changes. All of it is awaiting device test.

**First device test, 2026-11-15 (0.0.1, Retroid Pocket 6), quest icons and
arrow:** no errors, the settings menu is easy to use. Found: the round button
looked pixelated; the arrow had no real point; the arrow could not be made to
point at the wanted quest (tapping icons to pick was awkward); far too many
icons on the world map, and the minimap was busy; the blue haze stayed on the
minimap. All five are addressed in 0.0.2 (spec:
`docs/superpowers/specs/2026-11-15-quest-focus-and-polish.md`), not yet
tested in game.

**Second device test, 2026-11-15 (0.0.3), quest icons and arrow:** the new
arrow, the round button art and the settings menu all good; focusing a quest
in the quest log works; untracking quests thins the world map. Found:
1. Blue icons on the minimap only (not the world map); hovering shows text
   about mobs and quests. Probably Blizzard's, not ours (our icons have no
   hover text). Unconfirmed.
2. One quest with many pick-up spots floods the world map, even with the
   clutter settings turned up.
3. The minimap turns green when a quest is focused. Confirmed by the owner:
   it happens only with "Hide blue haze" on; switched off plus a reload, the
   minimap stays normal. The cause was our blank texture swap on the minimap's
   quest areas. Fixed in 0.0.4 (swap removed), confirmed on the device.
4. Inside the quest log, the menu that opens on a quest is hard to read. The
   owner sent a screenshot (2026-11-15): the menu (Track Quest, Focus, Share
   Quest, Share in Chat, Abandon Quest) works but is drawn with no background,
   so its text sits on top of the quest list. It is Blizzard's own pop-up menu
   in its controller style (the "A Select / B Close" bar is Blizzard's).
   Nothing in this addon draws, hooks or changes the quest log or that menu
   (our only world-map hooks redraw our own icons), so it is probably a gap in
   the default UI. To confirm: switch Pocket Essentials off in the addon list,
   reload, open the menu again.
   **Confirmed 2026-11-15:** still broken with every addon switched off, so
   it is the default UI's problem, not ours. 0.4.0 adds "Menu background", a
   switch that puts our own dark panel behind the menu (untested).
5. Untracking quests was found by guessing.
6. The arrow's "Focus one in your quest log" line is cut off with "...": the
   line under the arrow is a single line of fixed width (`QuestArrow.lua`
   `Layout`, 13 times the font size), and the text is longer than that.
   Fixed in 0.0.4 (the line now wraps to two lines), confirmed on the device.
Follow-up: with "Hide blue haze" switched off and a reload, focusing a quest
left the minimap normal; switched back on, focusing a different quest turned
it green again (so the green was ours, finding 3).
Requests: an icon key (built in 0.0.6); opening the settings from Forever's
radial wheel so the round button is not needed (dropped 2026-11-15, findings
in `docs/DECISIONS.md`).

**Fourth device test, 2026-11-15 (0.0.6), bags, chat, sell junk, repair:**
screenshots in `docs/screenshots/`.
1. One big bag: Sort works and the bag looked good. The game's controller
   style already shows one combined bag, so this feature only adds the Sort
   button, the left-stick sort and the size choice. Request: the combined
   bag scatters items and empty slots by the bag they sit in; the owner wants
   one plain box with every item packed at the top. Not built; Blizzard's
   window lays out its own slots, so this would need a bag window of our own
   (a new roadmap item, spec first).
2. Big chat buttons: the window opens and works but is a little too big.
   After tapping buttons in it, the chat showed "Interface action failed
   because of an AddOn" (the game blocked something). Which action is not
   yet known.
3. Sell junk and repair: at the innkeeper the game showed "PocketEssentials
   has been blocked from an action only available to the Blizzard UI"
   (Disable / Ignore), and the owner could not clear it. Likely cause, not
   confirmed: the game forbids addon selling (`C_Container.UseContainerItem`)
   and the sell loop retries every 0.2 seconds, bringing the warning back
   each time. The blocked action's name is passed only to addons
   (`ADDON_ACTION_FORBIDDEN` / `ADDON_ACTION_BLOCKED`), so the next step is
   to print it in chat and retest each feature on its own.

**Apart from the quest tests, nothing in this repo has run in the game.**
Version 0.0.1 was written on a Mac with no game client. Every line was checked against Blizzard's published
interface code for this exact build, syntax-checked, exercised against a
home-made stand-in for the game, and read by a second independent reviewer.
None of that proves it works on the device. Treat every feature as unproven
until its step in the test plan passes.

| Piece | What exists | Status |
|---|---|---|
| Pocket Essentials addon (`addons/PocketEssentials`) | One addon holding everything below. Every feature is **off** on first install | Untested in game |
| Settings window | Own window with one row per feature and a big on/off switch each; big buttons for each feature's choices; an Errors page; a "Reload UI" button at the bottom; the "Quest Icon Key" page (named "Icon key" until 0.8.1), opened from the "Quest icons" block since 0.1.0; each feature's options fold away with "Hide options" (0.1.0, remembered); works by touch and (if the game allows it) by d-pad / A / B. Opens from the round button, the game's addon list button on the minimap, or `/pe` | Works on the device; folding and the moved Icon key button (0.1.0) untested |
| Round "PE" button | Always on screen, left edge by default, position set with Move on screen (Move the round button, Reset to the starting spot), colour chosen as Button colour: Gold, Horde or Alliance. While the map is open at normal size it sits on the map's book icon (0.8.1). Opens settings; opens the chat picker instead when the chat feature is on. Holding it for half a second always opens settings. Smooth round art since 0.0.2 | Works (0.0.1); new art untested |
| Quest icons | Objective icons on map and minimap from QuestieDB data, blue haze hidden ("Hide Blue Quest Haze", beside the "Quest Icon Key" button since 0.8.1). "Show icons for": Tracked quests (default; the quest tracker's quests plus the focused one), Focused quest, All quests. "Spots per objective" (All / 10 / 5 / 3, default 5; 0.0.6) limits icons per objective. Tapping an icon shows its text only | 0.0.1 ran without errors; too many icons and minimap haze fixed in 0.0.2; the spots limit is new in 0.0.6; all untested |
| Quest arrow | On-screen arrow to the focused quest's nearest objective in the current zone, with distance and quest name. "Outside this zone / Head to <zone>" when elsewhere, "No quest focused" with none, "Turn around" when the objective is behind you. Pointed arrow art since 0.0.2. Since 0.0.6 the spot it points at always keeps its icon, even beyond the spots limit. Since 0.1.0 it keeps its spot across quest-log changes, needs a clearly nearer spot before it swaps, and leaves a spot it has reached alone for three minutes | Worked on the device with and without a focused quest (0.0.9); the 0.1.0 changes worked in the 0.1.0 log. |
| Bag window and Bag sorter (two features since 0.8.0; once "One big bag") | Bag window: Blizzard's own combined bag made bigger ("Bag size": three sizes) and "Bag icons" ("In the grid" / "One row at the top": the pictures of the equipped bags in one row above the slots). Bag sorter: a big Sort button on the bag ("Sort button" On / Off) and a stick click that sorts while the bag is open ("Sort stick" Left / Right); with the Sort button showing, Left from the bag's first column reaches it and A sorts (automatic since 0.8.0, changed from the "D-pad to Sort" choice) | Sort tab and left-stick sort worked on the device (0.0.9); D-pad to Sort worked (0.6.0); the 0.8.0 split untested |
| Sell junk automatically | Sells every grey item at vendors | Worked on the device (0.0.9) |
| Repair automatically | Repairs from your own money at vendors that can | Worked on the device (0.0.9) |
| Chat from round button (named "Big chat buttons" until 0.8.1) | Picker with one big button per channel plus the last six whisperers; badge on the round button for unanswered whispers. With the Gamepad UI on (0.0.9) a tap sets where the chat goes and the player opens chat with the game's own button; with it off the tap opens the chat box | Say and Guild through "Press A to type" worked on the device (0.0.9); a whisper is untried. 0.1.0 adds the on-screen "Press A to type" prompt and "Chat text size" (the game's own setting); the size changed on all chat windows in the 0.1.0 log, the prompt is untested. Since 0.4.0 "Chat text size" is one stepper (Smaller, the size, Bigger; 12 to 34) shown whether the feature is on or off: untested |
| Menu background (0.4.0) | Its own switch. A plain dark panel of ours behind the game's pop-up menus while they are open; made for the menu on a quest in the quest log, which the game draws with no background. The menu itself is not touched | Did not show on the quest menu on the device (0.8.0); waiting on a debug log |
| Setup guide (0.4.0, options in it since 0.5.0) | A window of screens (Welcome, Quest icons, Quest arrow, Menu background, Bags, Vendors, Chat, the round button and Move on screen, All set) that explains each feature and carries its switch and, under the switch, its options, both the same as in the settings and drawn by the same code. Opens by itself once per account, a moment after the first loading screen, until Finish or Skip is pressed; never in a fight. Reopened from the settings' bottom row ("Setup guide") or `/pe setup`. Touch and d-pad / A / B | Untested |
| QuestieDB | The Questie team's official quest data addon, Forever build 1.1.20 (pinned in `scripts/fetch-questiedb.sh`; `scripts/check-questiedb-latest.sh` says when a newer one exists and whether the offline tests pass on it), shipped unmodified. Only the two quest features need it | Untested |
| Move on screen (0.2.0 as "Move things"; renamed 0.8.0) | A small panel, opened from the settings' bottom row, from "Move the arrow" in Quest arrow or from "Move the round button", that nudges the quest arrow, the "Press A to type" text and the round button with Up / Down / Left / Right buttons (press = 2 pixels, hold = repeat and speed up), by touch or d-pad / A / B. Saved as an offset from each piece's starting spot; Reset puts the picked piece back to the starting spot. The old position buttons are gone (0.8.0). Does not use the game's Edit Mode | Untested |
| `scripts/build.sh` | Downloads QuestieDB (pinned checksum), checks the addon's file list, writes `dist/wow-forever-pocket-essentials.zip` (GitHub bundle) and `dist/PocketEssentials-<version>.zip` (CurseForge, addon only) | Runs on the Mac |

### Goal coverage

Each goal bullet above, matched to the code that implements it. "Built" means
the code exists, not that it works: nothing has run in the game yet. Bullets
that say "Not needed" are skipped.

| Goal bullet | Where | Built |
|---|---|---|
| 1. Icons on the world map and minimap for kill, loot, interact and turn-in objectives | `QuestIcons.lua` `RefreshWorldMap`, `UpdateMinimap`, `RebuildFilter`; `QuestData.lua` `KIND_LABEL` | Yes: kill, loot, interact and turn-in each get their own icon on both the map and the minimap; "Explore" objectives get a fifth kind. Shown for the tracked quests by default. Since 0.0.6 each objective shows at most "Spots per objective" icons (5 by default) per zone, spread over its area; the rest are hidden, not deleted (untested) |
| 1. Hide Blizzard's blue "haze" areas | `QuestIcons.lua` `SetWorldMapHaze`, `ZeroMinimapBlobs`, `ReapplyMinimapHaze` | Yes: hidden on the world map and the minimap (minimap re-hidden after loading screens and zone changes since 0.0.2); switching it off restores the map at once, but the minimap needs a reload |
| 1. An arrow that points toward the current objective | `QuestArrow.lua` `Select`, `DrawArrow`, `Update`; `QuestData.lua` `GetTrackedQuest` | Partial: follows the quest you focus in the quest log; points only at objectives in the zone you are standing in; for a quest elsewhere it says "Outside this zone" and names the zone (see `docs/DECISIONS.md`) |
| 2. One combined bag window instead of separate bags | `Bags.lua` `WantCombined`, `Setup` | Yes: uses Blizzard's own combined bag; with the Gamepad UI off, switching it on needs a reload |
| 2. A way to sort it | `Bags.lua` `DoSort`, `CreateButtons` | Yes: a big Sort button, plus a stick click while the bag is open ("Sort stick": left or right). The d-pad reaches the button whenever it shows (since 0.8.0 automatic; tested working in 0.6.0: `RefreshSortJump`, `SyncConfirm`) |
| 3. Automatically sell junk (grey items) at a vendor | `Vendor.lua` `ScanJunk`, `SellStep` | Yes: sells every grey item worth money, except in bags you marked to ignore; no cap per visit |
| 3. Optional automatic repair | `Vendor.lua` `RepairOnShow` | Yes: its own on/off switch, pays from your own money |
| 4. A large icon that sits permanently on screen | `Hub.lua` `Create` | Yes: the round "PE" button, always shown; it is the same button that opens settings when chat is off |
| 4. Tapping it opens a panel of big buttons, one per channel you can talk in | `Chat.lua` `OpenPanel`, `GatherTargets`, `DoRefresh` | Yes, except Instance and Officer chat (left out on purpose, see `docs/DECISIONS.md`). Shows Say, Party (when grouped), Raid (when in a raid), Guild, General, Trade and so on |
| 4. Private messages as a short list of big name buttons, most recent first | `Chat.lua` `Touch`, `GatherTargets`, `DoRefresh` | Yes: the last six whisperers, newest first. Battle.net whispers are not listed |
| 4. Tapping a channel or name opens the chat box set to that target | `Chat.lua` `TargetClicked`, `OpenChatTo` | Yes |
| 4. The icon shows when there is an unanswered whisper | `Chat.lua` `UpdateBadge`, `OnWhisper`; `Hub.lua` `SetBadge` | Yes: a badge on the round button, plus a "Clear marks" button |
| 5. A way to arrange the interface that does not depend on fiddly touch dragging | `Move.lua` `Open`, `Register`, `GetOffset`; each piece's layout | Yes (0.2.0, untested): the "Move on screen" panel moves the quest arrow, the chat prompt and the round button with big buttons or the d-pad, no dragging |
| 6. One touch-friendly place to turn each feature on or off, no typed commands | `Settings.lua` `PE:OpenSettings`, `BuildModuleRow`; `Hub.lua` `OnClick` | Yes: one row and big switch per feature, opened from the round button. Since 0.4.0 (untested) the setup guide (`Setup.lua` `Setup:Open`, `SCREENS`) walks a new player through the same switches with a few lines about each |

Defaults: **every feature is off and stays off by default**, also after it
has passed its device test (owner's ruling, 2026-11-17; it replaces the earlier
plan to flip each default to on once tested). Nothing is switched on for the
player. The setup guide (0.4.0) is how a player learns what exists and turns
on what they want; the settings window has the same switches.

The device test plan is in `docs/TESTING.md`.

## Roadmap

Rules 1 and 2 apply: one phase at a time, one item at a time.

**Now: the stabilise phase** (2026-12-28, see the top of "Status"). No new features until every
open item is works, fixed, retired or parked. The rounds and their order are in
`docs/superpowers/plans/2026-12-28-game-plan.md`; 0.31.0 is the first build of it. The numbered
phases below are the plan from before and resume when this phase is done. Lifted for one list on
2027-01-01 (three builds, see "Status"); 0.35.0 is its first.

1. **Device testing.** Test 0.0.6 first: the spots limit, the arrow's spot,
   the icon key, the Reload UI button, and 0.0.5's two arrow-text changes
   (`docs/TESTING.md` steps 1 to 3). Then the features that have never run in
   the game, one step at a time: bags (step 4), sell junk (5), repair (6),
   chat (7), and the wrap-up (9). (Step 8, the layout helper, was removed in
   0.3.0.)
2. **Performance and user-experience polish.** Fix what the tests show.
   Features stay off by default; the setup guide is how players turn on what
   they want (see "Defaults" above).
3. **First CurseForge upload.** Use `curseforge/FIELDS.md`.
4. **Left to build.** One at a time, spec first; see "Parked ideas".

0.0.7 (2026-11-17, untested) answers this with a report of what the game
blocked, a debug log that is sent as a file (Settings > Errors, spec
`docs/superpowers/specs/2026-11-17-debug-log.md`), and the fixes from a code
review against Blizzard's source (CHANGELOG 0.0.7, "Fixed"). The review could
not prove the cause of the pop-up; the next device test, with the debug log
on, should name it.

**Fifth device test, 2026-11-17 (0.0.7), first debug log file**
(`docs/errorLogs/PocketEssentials.lua`, read with `scripts/read-log.sh`):
the log file route works on the device. One block recorded: "The game
stopped a protected step of Blizzard's own interface" from `Chat.lua:219`
(the call to `ChatFrameUtil.OpenChat`), Gamepad UI on, no fight by
`InCombatLockdown`; the chat box still opened and the message was sent. The
same tap after a reload was not blocked. The owner confirmed it happened in
town, out of combat. Likely cause, not confirmed: with the Gamepad UI on,
opening the chat box moves the controller's focus through
`Blizzard_GamepadSmartNavigation/SmartNavigation.lua`, where about thirty
functions (`SelectButton`, `SetActiveFrame`, `ActivateBinding`, ...) print
this message whenever addon code is anywhere behind the call, fight or no
fight (`EnsureIsSecure`). 0.0.8 (untested) does not fix it; it writes the
game's own stack lines to the log so the next file names the function, and
also asks the game's combat restriction before opening the chat box. The
fix that cannot be blocked is to stop opening the chat box from the addon:
the tap would only set who the chat goes to, and the player opens chat with
the game's own button (owner's decision, not built). Quest data rebuilt 11
quests into 345 icons in about 0.1 to 0.2 seconds at login. Sell junk and
repair were not exercised in this log.

**Sixth device test, 2026-11-17, Pocket Probe 0.1.0**
(`docs/errorLogs/PocketProbe.lua`; table in `docs/ARCHITECTURE.md` "What the
device allows"): Gamepad UI on, in town, no fight. Opening, focusing or
closing the chat box, and opening or closing the bags, from addon code is
blocked or forbidden, and afterwards the game forbids its own controller
actions (`InteractUnit`, `SetPreferredGamepadInteractTarget`, `ClearTarget`,
`SpellStopCasting`) in the addon's name until a reload. Everything else tried
was allowed and every value was readable. This is the likely cause of the
pop-up at the innkeeper in the fourth test (chat buttons were on), not yet
confirmed for Pocket Essentials itself. 0.0.9 (untested): chat buttons no
longer open the chat box with the Gamepad UI on. Still not probed: a fight,
the vendor trials, the clean trials.

**Seventh device test, 2026-11-17, Pocket Probe 0.2.0**
(`docs/errorLogs/PocketProbe-1.lua`; table in `docs/ARCHITECTURE.md`): safe
passes in town and in a fight (automatic and from a press), a vendor, and the
thirteen clean trials. Findings: (1) the chat box is the only thing that does
lasting harm: after an addon opens or closes it the game refuses its own
controller actions until a reload; every other clean trial was clean. (2)
Selling a grey item and repairing from addon code, with no button press, were
both allowed, so sell junk and repair were not the cause of the pop-up in the
fourth test. (3) In a fight everything tried was allowed except taking
controller buttons and marking buttons for navigation. (4) Every value was
readable, in and out of a fight. The owner had to type a chat message twice
during the clean trials: after a reload the keyboard was already up (the
probe had opened the chat box and its close was refused), the typed message
was accepted, the box closed and reopened, and it had to be typed again.
Normal chat on the device, with no addons (owner, same day): click the chat
box, the game's small chat line appears empty, the keyboard comes up, type,
send, and the message goes out in one go. The double typing is therefore
put down to the probe's forced-open chat box, not confirmed. Next: device test of Pocket Essentials 0.0.9 (chat "Press A to type",
sell junk, repair) with the debug log on.

**Eighth device test, 2026-11-17 (0.0.9), probe off, all features:** "very
successful" (owner). Working with no errors or pop-ups: chat buttons in Say
and Guild (tap, press A, type, send), sell junk, repair, the Sort tab and
stick sort, quest icons with the filter, the arrow with and without a focused
quest. The log has no error or block from 0.0.9 across five sessions and
about twenty fights: nine grey items sold for 2s 64c, a repair for 26c, Sort
from the tab and the stick, Say and Guild through "Press A to type". A whisper has not been tried yet. Oddities: (1) after switching more
features on and reloading, the chat box and keyboard were open when the
interface came back. The debug log (`docs/realtest1/`) shows the A button
was not lent at that reload and no chat tap in the minute before it, so the
addon did not open it; the owner also sees the character pane open after
every reload, and both probe files show it focused at login with Pocket
Essentials off. Cause not known; to be checked with no addons loaded. (2)
After sending a message the chat box stays selected until B is pressed.
Requests from this test, all built in 0.1.0 (2026-11-17, one batch at the
owner's request, spec `docs/superpowers/specs/2026-11-17-post-0.0.9-batch.md`),
**none tested on the device yet**:
- Arrow: follow the quest as its parts are completed, and when a quest has
  several areas move on as the player runs around, not stay on the first.
  Looking into it showed the arrow did re-pick the nearest spot and did drop
  finished parts; what it lacked was any memory of spots already reached, so
  in a camp it kept pointing at the spot underfoot. 0.1.0: a reached spot is
  left alone for three minutes, the target is kept across quest-log changes,
  another spot must be clearly nearer to take over, and the debug log names
  the spot so the next log can show what it did.
- Bags: "One big bag" renamed "Bag sorter"; "Sort key": left stick click
  (L3), right stick click (R3), or the on-screen button only.
- Chat: "Chat text size" (Smaller / Bigger) in the settings, using the game's
  own chat font size setting.
- Chat: "Press A to type" shown in big letters on screen while the A button
  is lent.
- Settings: each feature's options fold away ("Hide options" / "Show
  options"), remembered between sessions.
- Settings: the "Icon key" button moved into the "Quest icons" block.

Next: device test of 0.1.0 with the debug log on (all six items, plus a
whisper through the chat buttons).

**Ninth device test, 2026-11-17 (0.1.0), under way.** First impressions from
the owner: so far so good, the folding settings are "great". Requests so far:
- Move the arrow (and the other on-screen text) exactly where the player
  wants, with the d-pad as well as touch; some presets are good but everyone
  will want to tweak. **Built in 0.2.0** at the owner's instruction while the
  test was still running (spec `docs/superpowers/specs/2026-11-17-move-things.md`):
  a "Move things" panel of our own with arrow buttons (press to nudge, hold to
  keep moving), d-pad / A / B, for the quest arrow, the "Press A to type"
  text and the round button. The game's Edit Mode is not used. Untested.
- Chat options should be more configurable than two buttons (a small
  refinement; the owner will say what once they have played more). 0.4.0
  makes "Chat text size" one stepper that shows the size and works with the
  feature off; nothing else has been asked for yet.

Log from that test (`docs/real2/`, 0.1.0 only, two sessions, about an hour,
57 fights): no error and no blocked action. Seen working in the log: folding
four feature blocks; chat text size 18 to 16 and back, on all ten chat
windows; Sort key set to the right stick, taken while the bag was open and
sorting from it; the arrow keeping its spot through quest-log changes,
setting a reached spot aside and leading on to the next one (quests 748 and
761), swapping only to a clearly nearer spot, and going straight to the
turn-in when the last part was finished; time stamps in order. Not exercised
in this log: any tap on a chat button (so the on-screen "Press A to type" and
a whisper are still untested), the Icon key button, and all of 0.2.0. One
piece of log noise found: "stick click given back to the game" is written at
the start of every fight even when no stick was taken (fixed in 0.2.1, which
changes the log only).

**0.3.0 (2026-11-17, untested), built while the owner was away** at their
instruction (spec `docs/superpowers/specs/2026-11-17-arrow-other-zones-and-layout-removal.md`):
- The Layout helper is removed (the owner asked for it to go if it was out of
  scope; it was never tested and "Move things" replaced its purpose).
- The quest arrow can point into another zone: "Quest in another zone" >
  "Point the way", off by default. A light blue arrow, a straight line, same
  continent only. **Taken out again in 0.3.1** (see below).

**0.3.1 (2026-11-17, untested):** the owner chose to postpone the arrow into
other zones and roll it back: a straight line does not lead to where zones
connect, and a list of crossings is more than the addon should carry for now
(`docs/DECISIONS.md`, "Rollback of 2026-11-17"). The Layout helper stays
removed.

**0.6.0 (2026-11-18, untested):** the owner on the settings: "we've got some individual buttons that drive the answer to certain settings, could those be consolidated into a more slique experience that removes visual clutter and streamlines settings?"
Approved four of five proposals: two-sided choices become one-tap toggles
(Hide blue haze, D-pad to Sort, Bag icons); "Map icons" and "Minimap icons"
become one "Icons on" choice; "Sort key" and "Sort button" become one "How
to sort" choice that always leaves a way to sort; headings sit beside their
buttons where they fit. Not taken: merging "Merge nearby icons" and "Spots
per objective". The owner has more Quest icons ideas to bring after testing.
Spec `docs/superpowers/specs/2026-11-18-tidier-settings.md`; device steps
`docs/TESTING.md` 14.

**0.16.0 (2026-11-24, untested):** the playing screen's arrangement, the
first half of the redesign (the slim bars are 0.17.0). Controller layout gets
a new arrangement (chat without its box at the left edge, quest list top
right, buffs along the top, map at the bottom middle with a black border,
swing timers above it, the PE button in the bottom left corner), two rows
(Controls reminder, Map buttons) and an overlap check in every state. Pocket
Probe 0.8.0 adds "Buffs in a fight" trials. Spec
`docs/superpowers/specs/2026-11-24-playing-screen-layout-design.md` (with
"As built"); device steps `docs/TESTING.md` 30; pre-release `v0.16.0` with
both zips.

**0.15.0 (2026-11-24, untested):** polish before the first public post (the
owner: "without asking questions, apply polish to this addon suite, ironing
out bugs and refining the existing features ... I want to make a Reddit post
today"). Five reviewers read every file; the confirmed bugs and rough edges
are fixed, and Controller layout gets "Spell panel size" (80% to 120%, the
owner's request). Main changes: the whisper list per character (out of the
shared file), the sell line counts what was sold, quest spots kept in every
zone and less garbage on heavy quests, one reload to switch the layout on,
spell pictures brighten when a cooldown ends, the debug log at 3,000 lines,
and many label, spacing and wording fixes. The README is rewritten for
players arriving from Reddit; a post draft is in `docs/reddit-post-draft.md`.
Spec `docs/superpowers/specs/2026-11-24-0.15.0-polish.md`; device steps
`docs/TESTING.md` 29; pre-release `v0.15.0` with both zips.

**0.14.0 (2026-11-24, untested):** the console. Controller layout shows
one panel a side: at rest the main bar's d-pad diamond inner-left of the map
and its face diamond inner-right; holding LT or RT opens that bar into two
diamonds on its side and dims the main diamond across; both triggers show
the LT+RT bar in the two inner spots. Pictures 42 (were 28); the real bars at
60% under the inner diamonds; frames out past the outer diamonds (395); the
targeting pictures beside the map. The swap is plain frame calls, fine in a
fight. Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.14.0-console.md`;
device steps `docs/TESTING.md` 28; pre-release `v0.14.0` with both zips.

**0.13.0 (2026-11-23, seen on the device):** face bars. Device screenshots
`docs/progress2/` (23:29): the split worked; eight diamonds at once were
hard to follow and the pictures too small to read (led to 0.14.0).
Controller layout draws its own spell pictures (display only) for all four bars, split like the
controller (d-pad halves left of the map, face-button halves right), the
bar in use bright and the others at half; the game's real bars stay whole and
invisible (the four bar anchors at alpha 0) and still cast; frames beside the
pictures in one low band; the game's hint box hidden; the quest tracker top
left. Falls back to the game's bars by itself. Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.13.0-face-bars.md`;
device steps `docs/TESTING.md` 27; pre-release `v0.13.0` with both zips.

**0.12.0 (2026-11-23, worked on the device):** the mockup's one setup with
the game's real bars. Device check `docs/weMadeProgress/` (17:48 to 17:51,
0 errors): applied as designed; dead space between the bars and the map,
frames high up the sides, the quest tracker into the right bars.

**0.11.1 (2026-11-23, untested):** the clear Controller layout bugs from the
owner's main (`docs/11-23-ui-debug/FINDINGS.md`): XP bar top middle at 100%,
each character switches to our layout at login and remembers its own, the
map's title under the map, buffs clear of the chat. Spec
`docs/superpowers/specs/2026-11-23-controller-layout-0.11.1.md`. With it,
Pocket Probe 0.7.0 (spec `2026-11-23-pocket-probe-0.7.0.md`): a floating
Fight button, watchers armed by one tap, "Fade for next fight", "Wheels on a
faded bar", "Clear saved results" and recorder report fixes, to answer the
"face bars" questions (`docs/11-23-face-bars/EVIDENCE.md`). One pre-release
`v0.11.1` with both zips; device steps `docs/TESTING.md` 25. Decided on
2026-11-23: the face bars start as one setup (all four bars drawn around the
map; mockup `docs/ui-review/mockup-0.8.1.html`, "Face bars (one setup)"), and
every setting per character comes next after this test.

**0.11.0 (2026-11-21, sizes updated 2026-11-22, untested):** Controller layout, piece 3 of
the controller UI round, on a new Controller tab (experimental, off). One
switch creates a "Pocket Essentials" Edit Mode layout and places the game's
gamepad bars around the map; switching off returns to the old layout. Built
while the owner was away ("can we start getting things made and then when I
return we can run the probe and adjust from there"), so before the probe
round. The mockup's split main bar turned out not to be possible safely; the
main bar is whole, and the spec's "Rulings" lists every call made without
the owner. Pocket Probe 0.4.0 adds the trials that measure what this build
guessed. Spec `docs/superpowers/specs/2026-11-21-controller-layout.md`,
device steps `docs/TESTING.md` 21.
Pocket Probe 0.4.0 (2026-11-22) also measures what the "flat strip" idea
needs (spells read in a fight, fading a bar in a fight, a press with the main
bar parked off screen, the controller-button pictures) and more sizes. It is
released alone as the pre-release `probe-v0.4.0`; 0.11.0 waits for its
results. Device steps `docs/TESTING.md` 22.
**2026-11-22, after the probe ran on the device**
(`docs/11-22-playsession/EVIDENCE.md`): moving, sizing and fading bars and
saving layouts are allowed; a bar cannot be split; cooldown times are secret
in a fight; the park test gave no answer. 0.11.0 now carries the measured map
size and a Map size choice (spec
`docs/superpowers/specs/2026-11-22-controller-layout-measured-sizes.md`), and
Pocket Probe 0.6.0 (Fight tests button, clearer park test, fade tests,
cooldown sweep; spec `2026-11-22-pocket-probe-0.5.0.md`) asks what is still
open. It also carries the performance recorder (spec
`2026-11-21-perf-recorder.md`), with a sleeping measuring hook in Pocket
Essentials' core that only the probe wakes, so the pre-1.0.0 audit gets
numbers from the device. Both zips are in the one pre-release `v0.11.0`,
built while the owner was away; device steps `docs/TESTING.md` 23 (the UI
tests), 24 (play with the recorder on) and 21 (the layout). The plan from here to
1.0.0 is `docs/ui-review/2026-11-22-compact-ui-gameplan.md`.

**0.10.0 (2026-11-20, untested):** "Catch all errors" (the owner: "we need
another feature to make managing bugs easier ... almost working like [another error addon] works"; stands aside for other
error-catching addons, with no override; "Error popup:
Show / Hide" in the owner's wording), Debug log as its own tab, choices that
grow to fit. Built while the owner was away ("keep working and release when
done"), before the probe run that confirms the game lets us see its errors.
Also shipped the same day: Pocket Probe 0.3.0 (`probe-v0.3.0`), the probe's
own window with Errors and Graphics tests (why loot sparkles do not show:
likely because the game reports outlines unsupported on the handheld). Spec
`docs/superpowers/specs/2026-11-20-error-catcher-and-probe-panel.md`; device
steps `docs/TESTING.md` section 20.

**0.9.1 (2026-11-20, untested):** the owner after installing 0.9.0: "this
latest build looks great". Built: setup guide face-button pictures, d-pad
path (first control first, Down to Next), less repeated text; new **Loot
sparkles** switch (the owner: "i would love to have a lightweight version of
that added to the suite as sometimes the graphics being so low hides the
sparkles"), one setting of our own (0.28.0 rewrote it from the game's own
source), under a
renamed **Game fixes** tab. Specs `docs/superpowers/specs/2026-11-20-0.9.0-ui-redesign.md`
(0.9.1 changes) and `docs/superpowers/specs/2026-11-20-loot-sparkles.md`;
device steps `docs/TESTING.md` section 19.

**0.9.0 (2026-11-20, untested):** the UI redesign from mockups. The owner
asked to plan the look on mockups before any more code ("mockups can then be
our north star of what it should visually look like, the prd would drive the
functionality ... keep things simple and lightweight for the mobile
platform"), reviewed four rounds of them (`docs/ui-review/`), then: "i am so
happy with this setup, this looks incredible, can you orchestrate agents to
implement these enhancements". Built: tabbed settings with one row shape and
four controls; new feature names; quest arrow size by percentage, clearer
messages, hidden in cities and inns when nothing is focused; chat picker
window sized to its buttons with its own size; Bigger bag always uses the top
row; rounded Sort tab; Move on screen lists all pieces; a 9-screen setup
guide. 0.8.1 was not tested on the device before this; its Menu background
log step is carried into 0.9.0. Spec
`docs/superpowers/specs/2026-11-20-0.9.0-ui-redesign.md`; device steps
`docs/TESTING.md` section 18.

**0.8.1 (2026-11-19, untested):** the owner after installing 0.8.0: "im
really happy so far ... everything else seems pretty smooth so far". Built:
"Hide Blue Quest Haze" and "Quest Icon Key" side by side (toggles and action
buttons that follow each other share a line); "Big chat buttons" renamed
"Chat from round button" with a clearer line under it; the round button sits
on the map's book icon while the map is open (the owner, 2026-11-20: "a
better plan would be to move it over the little book icon of the map",
always on: "for now, lets just auto move it for the players"; spec
`docs/superpowers/specs/2026-11-20-round-button-on-map-design.md`). Menu background did
not fix the quest log's quest menu: waiting on a debug log, no change yet.
Also in 0.8.1 (UI clean-up from another session, merged and tested together):
buttons in a row are one slot (3 button heights) wide or whole slots, and a
toggle is wide enough for both its labels so a tap does not resize it.
Spec `docs/superpowers/specs/2026-11-19-0.8.1-clearer-labels.md`; device
steps `docs/TESTING.md` section 17.

**0.8.0 (2026-11-18, installed by the owner 2026-11-19: "everything else seems pretty smooth so far"; Menu background did not work):** the owner after testing 0.7.0: "do the
next 3, and call the release 0.8.0" (the three later builds of the 0.7.0
spec), plus Merge nearby icons made clearer, the guide's first page and the
ugly Up and Down buttons. Built: "Move the arrow" and "Move the round button"
replace the position buttons ("Move things" is now "Move on screen"; Reset
means the starting spot); Bags in two (Bag window: Bag size, Bag icons; Bag
sorter: Sort button, Sort stick; D-pad to Sort automatic with the Sort
button, tested working by the owner in 0.6.0); Button colour Gold, Horde,
Alliance; "Merge icons closer than N% of map"; the guide's first page starts
on Start and asks about the touch screen; a slim scroll bar with arrows and a
marker, and a "Touch screen" setting. Spec
`docs/superpowers/specs/2026-11-18-0.8.0-design.md`; device steps
`docs/TESTING.md` section 16.

**0.7.0 (2026-11-18, untested):** the owner after trying 0.6.0: Spots per
objective and Merge nearby icons should let them pick the exact amount, with
a control that "looks nice too"; a smaller icon size and a smaller arrow;
Chat text size "a little ugly"; Hide blue haze "awkward" in the middle. Built:
a joined "- value +" number control (mockup A, chosen by the owner) for
Spots (1 to 20, then All), Merge (Off, 1 to 10) and Chat text size; Extra
small icons; Small arrow; Hide blue haze at the bottom. The next builds,
agreed in chat and listed in the spec: Move replaces the position buttons,
Bags split in two (D-pad to Sort tested working by the owner), button
colours. Spec `docs/superpowers/specs/2026-11-18-number-control-design.md`;
device steps `docs/TESTING.md` section 15.

**0.5.0 (2026-11-18, untested):** the owner on the setup guide: "the other thing i was expecting is that the setup screens didnt expose the same options i see in the settings menu, can we enhance the flow to expose those, so people are setting things up and configuring, not just turning things on?"
The guide now shows each feature's options under its switch, drawn by the
same code as the settings (one "list drawer", two windows), so labels,
buttons and saved values are the same in both. The screens went from seven
to nine, one per feature that has options. Button size and Round button
position are not in the guide: they belong to no feature and stay on the
list of ideas below until the owner says yes. Device steps:
`docs/TESTING.md` 13e, rewritten.

**0.4.1 (2026-11-18):** the owner's first look at 0.4.0 on the device: "initial
testing went well, ui and everything had no issues, the setup screen was
nice". One fix asked for: the guide's Up and Down buttons on the right are
now shown only on a screen too long to fit. The numbered steps of
`docs/TESTING.md` section 13 are still to be reported.

**0.4.0 (2026-11-17, untested), built while the owner was away** at their
instruction (spec `docs/superpowers/specs/2026-11-17-0.4.0-handheld-batch.md`,
rulings in `docs/DECISIONS.md`, "Batch of 2026-11-17 (0.4.0)"). Five things,
every one off or on the game's own behaviour until the player changes it:
- Setup guide: seven screens that explain each feature and carry its switch.
  It opens by itself once per account until Finish or Skip is pressed, and
  again from the settings or `/pe setup`. The owner's words: "all settings
  remain off by default, i want to introduce a tutorial/setup flow with a few
  screens that educate and enable users to turn on what they want, that way
  they understand whats turned on and how it works."
- Menu background: its own switch; a dark panel behind the game's pop-up
  menus (second device test, finding 4).
- Bags, "D-pad to Sort": a choice in Bag sorter; Left from the bag's first
  column goes to the Sort tab and A sorts. Whether A can be won from the
  bag's own footer can only be seen on the device; if not, the idea is
  dropped.
- Bags, "Bag icons": a choice in Bag sorter; the pictures of the equipped
  bags in one row at the top of the game's bag window. No
  bag window of our own. This is the first time the addon moves the bag's
  own buttons, so the device test of item use (press, drag, sell, split, in
  and out of a fight) decides whether it stays.
- Chat text size: one stepper (- number +, since 0.7.0; first Smaller, the size, Bigger), shown whether or
  not Big chat buttons is on. This is the "more configurable chat options"
  asked for in the ninth test, as far as the owner has said so far.

Next: device test of 0.2.0 (Move things), 0.3.1 and 0.4.0 (`docs/TESTING.md`
steps 11, 12 and 13a to 13e) with the debug log on.

Upcoming from the fourth device test (2026-11-16), one at a time:
- Bags: reach the Sort tab with the d-pad: built in 0.4.0 ("D-pad to Sort"),
  untested.
- Bags: clearer settings wording and a choice of sort key: built in 0.1.0
  ("Bag sorter", "Sort key"); the Sort key choice worked in the 0.1.0 log.
- Bags: "one plain box with items packed at the top" became, after the
  owner's ruling of 2026-11-17, the bag icons row: built in 0.4.0 ("Bag
  icons"), untested. The game's one big bag box stays; packing the items
  with no gaps is parked (see "Parked ideas").

Open questions from the device tests (not yet known to be ours):
- Blue icons on the minimap only (second device test, finding 1).


## Parked ideas

Everything still to be built, in rough order of how much it is wanted.

- The quest arrow pointing into another zone. Postponed by the owner on
  2026-11-17: built in 0.3.0 as a straight line, taken out in 0.3.1 because
  it does not lead to where zones connect. Needs a list of crossings (written
  by hand or learned from where the player changes zone). Routes by boat or
  flight path and other continents are not planned at all.
- Bags: items packed together with no gaps between the bags' slots. The
  game's bag window lays out its own slots by the bag they sit in; 0.4.0 only
  moves the bag pictures out of the grid ("Bag icons"). Packing needs either
  a bag window of our own, which the owner ruled out on 2026-11-17, or moving
  every slot button; wait for the device test of "Bag icons" first.
- The setup guide could also offer the button size and the round button's
  position, a picture per feature, and come back when a later version adds a
  feature. Proposed in the 0.4.0 spec, not asked for. (Since 0.5.0 the first
  is a few lines: the settings' two rows are drawn by the shared list
  drawer, `CoreChoices`.)
- Owner has more ideas; add them here as one line each, then spec before
  building.

Built since they were parked here: a background for the quest log's pop-up
menu ("Menu background", 0.4.0), the d-pad reaching the Sort tab ("D-pad to
Sort", 0.4.0) and the chat text size stepper (0.4.0). All untested.
- A flashing border for low health and low mana. Floated by the owner on
  2026-11-21 while designing the Controller layout, and parked the same day:
  the layout's "Side by side" frames put health back in the middle of the
  screen. It would be the first feature that watches a fight, so it needs its
  own spec. The game's files include a low-health screen flash of their own
  (`Blizzard_FrameXML/Shared/LowHealthFrame.lua`); check on the device
  whether it shows on Forever before building anything.

Dropped on 2026-11-15 (see "Non-goals"): the radial wheel entry, and icons for
quests not yet picked up.

## Repo layout

- `PRD.md` — this file: rules, goals, status, roadmap
- `README.md` — player and developer overview
- `CLAUDE.md`, `AGENTS.md` — instructions for AI coding agents
- `.claude/settings.json` — shared agent settings
- `CHANGELOG.md` — release history
- `LICENSE` — GPL-3.0
- `addons/PocketEssentials/` — the addon, exactly as it should land in AddOns
- `probe/PocketProbe/` — the restriction probe: a separate test-only addon that records what the game allows; built into `dist/PocketProbe.zip`, never in the player zips; read its saved file with `scripts/read-probe.sh` (`docs/TESTING.md`)
- `scripts/build.sh` — builds the zip
- `scripts/check.sh` — LuaJIT syntax check plus a comment-wording check
- `scripts/test.sh` — runs the offline tests in `tests/`
- `scripts/audit-api.sh` — full check of the game names the addon uses against Blizzard's source; rewrites `tests/api/*.txt`
- `scripts/check-questiedb-latest.sh` — asks GitHub for the newest QuestieDB release and, if it is newer than the pin, runs the offline tests against it (changes no files)
- `scripts/fetch-questiedb.sh` — downloads the pinned QuestieDB release
- `scripts/make_art.py` — generates the artwork
- `tests/` — off-device tests; none of it is packaged into the addon zips
  - `tests/api/` — game-name audit and its saved results
  - `tests/questiedb/` — QuestieDB harness
  - `tests/features/` — rule tests, one file per feature
  - `tests/smoke/` — whole-addon smoke test
  - `tests/lib/` — stand-in game client and helpers
- `.github/workflows/test.yml` — runs check, tests and audit on GitHub for every push
- `curseforge/` — CurseForge upload text and fields (`FIELDS.md`)
- `docs/ARCHITECTURE.md` — structure, safety net, unverified API, facts
- `docs/DECISIONS.md` — decisions made without the maintainer, and what was left out
- `docs/TESTING.md` — device test plan
- `docs/superpowers/specs/` — approved feature specs, `<date>-<feature>.md`
- `docs/superpowers/plans/` — build plans made from the specs
- `vendor/` — downloaded third-party releases (not committed)
- `dist/` — build output (not committed)

New features: brainstorm, write a spec in `docs/superpowers/specs/`, make a
plan in `docs/superpowers/plans/`, build it subagent-driven with review
against the spec, then test on a device.
