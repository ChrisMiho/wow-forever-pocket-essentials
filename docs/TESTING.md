# Testing

This file holds the offline tests and the device test plan, steps 0 to 9. Goals live in PRD.md.

## Offline tests

These run on a computer, with no game. Their job is to catch plain mistakes
(a typo, a game function that does not exist, a rule that stopped holding)
before you spend time carrying a build to the handheld. They cannot tell you
how anything looks or feels, and they do not replace the device test below.

Nothing under `tests/`, `scripts/` or `probe/` goes into the addon. `scripts/build.sh`
copies only `addons/PocketEssentials` and QuestieDB into the zips players get, and
stops if it finds a probe file in either.

### How to run them

- `scripts/check.sh`: syntax check of every addon file. About 0.1 s.
- `scripts/test.sh`: everything below except the full audit. A few seconds.
- `scripts/audit-api.sh`: the full audit of game names. About 45 s.

`check.sh` and `test.sh` need `luajit` (`brew install luajit`). Without it they
print a notice and are skipped, so nobody is locked out. `audit-api.sh` needs
luajit too, and on the first run it downloads Blizzard's interface source
(about a minute, once). `test.sh` also downloads the pinned QuestieDB release
into `vendor/` on the first run. If that download fails (for example, you are
offline), the parts that need QuestieDB are skipped and it says so; a checksum
mismatch is a real failure. With `PE_TEST_STRICT=1` set (the GitHub job sets
it) a missing luajit or a failed QuestieDB download is a failure instead of a skip.

The same three scripts run on GitHub for every push to main and release-prep and every pull request
(`.github/workflows/test.yml`). That job only reads the repository: it
publishes nothing and uses no secrets.

### What each layer catches

1. **Fast API check** (`tests/api/`, part of `test.sh`). The game has no
   "does this function exist?" test you can run from a computer, so we asked
   the other way round: every game name the addon uses (functions, events,
   frame methods, settings) was looked up in Blizzard's own interface source
   for this client build (1.60.1, 70938). The results are saved in
   `tests/api/verified.txt` and `tests/api/unverified.txt`. The fast check
   reads the addon, and fails if it now uses a name that is in neither file.
   This catches a typo in a game function name, or a new call nobody has
   looked up yet.
   **Calls into Blizzard's Lua** (`tests/taint/`, part of `test.sh`). A
   function the game's makers wrote in Lua can leave the addon's mark on the
   game's own data when the addon calls it; the game then refuses its own
   controller actions (0.16.0 to 0.16.2). Every such call is listed in
   `tests/taint/calls.txt` with what it writes. The check fails on a call that
   is not listed, and on one listed as `writes`.
2. **Full audit** (`scripts/audit-api.sh`). Redoes the lookup against
   Blizzard's source and rewrites the two files. Run it after adding or
   changing a game call, then commit the new files. Its limits: methods on
   frames are checked by name, not per kind of frame; template names, font
   names and script-type strings are not checked at all.
3. **QuestieDB harness** (`tests/questiedb/`). Puts every quest in the pinned
   QuestieDB release through our `QuestData.lua` for an Alliance and a Horde
   player, as "in the log" and as "complete", and checks that none raises an
   error and that a handful of known quests get pins in the expected places.
   `tests/questiedb/baseline.txt` records how many quests get pins. Update it
   only on purpose: when pin-building behaviour intentionally changes, or
   when the QuestieDB pin in `scripts/fetch-questiedb.sh` is bumped. Never
   update it just to make a failing run pass.
4. **Rule tests** (`tests/features/`). One file per feature (sell junk,
   repair, chat, core, bags, quest arrow, quest icons, menu background, Move
   things, the setup guide, the shared window code). Each states
   the feature's rules in plain terms ("never sells a non-grey item", "does
   nothing in combat", "off means nothing ticks") and checks them in a
   stand-in game client. `lighter_test.lua` (0.33.1) holds the rules of the
   performance round: it counts the calls into the game and the runs inside
   the error catcher, to show that work is done only when something changed,
   and compares what is on screen with what the same events gave before.
5. **Smoke test** (`tests/smoke/`). Loads every file in the addon's TOC in the
   stand-in client, the way the game would, presses every option on and off,
   checks the arrow, and fails on any error raised along the way.
6. **Debug log reader tests** (`tests/readlog/`). Checks that
   `scripts/read-log.sh` prints a wrapped log oldest line first (a full
   120,000 line one too), one block per session, folds runs of the same line,
   says in `--report` how full the log is, and that the saved file it reads
   cannot reach files or the system.
7. **Probe reader tests** (`tests/readprobe/`). The same for
   `scripts/read-probe.sh`: the order of the columns, the tables, what differs
   between two files, and that the saved file cannot reach files or the system.
8. **Probe tests** (`tests/probe/`). Runs the restriction probe (see
   "Restriction probe" below) in the stand-in client.

The stand-in client (`tests/lib/fakeclient.lua`) is our own imitation of the
game. It only knows what we believed about the game, and its frame methods and
`C_` functions are limited to names the audit found in Blizzard's source. If
it guesses wrong about how the real game behaves, a test can pass here and
still fail on the device.

### What a known failure is

Each test file has a `KNOWN_FAILURES` table at the top. A test listed there
fails because the addon is wrong; it is kept visible until the addon is fixed. When it fails, the run prints
"known failure" and still passes. When a listed test passes, the run fails,
as a reminder to delete the entry. Known failures, if any, are listed at the
top of each test file.

### Reading the result

On a pass each suite prints one summary line and `test.sh` exits 0. On a
failure it prints `FAIL:` with the first failing item and exits 1.

### What only the device test proves

A pass here means the logic holds offline. It says nothing about:

- how anything looks (sizes, colours, whether text fits, whether a button is
  easy to tap);
- whether the game allows an action: selling, repairing, opening chat, using
  items, switching layouts;
- taint, shown as "interface action blocked" or "blocked by an addon";
- real-game quirks the stand-in does not copy (event order, timing, the
  quest log's real contents, frame rate, login time).

So far the audit found all 236 game names the addon uses in Blizzard's
source for this build (169 are in Blizzard's generated documentation; 67 are
seen only in Blizzard's own code, so their restrictions are unknown), and the
offline tests pass. That is still not evidence that anything works in the game.
The audit does not cover fields of tables the game returns, template names,
font names or script-type names, and it checks methods by name, not per
widget type.

For other addon authors: the trials are general (chat box, vendor, bags,
layout, hidden values), so the table describes the device and game build, not
Pocket Essentials. The probe only counts blocks that name `PocketProbe`; to
test another addon's own actions, add trials to `probe/PocketProbe/Trials.lua`.

## Debug log

A device test can come back as one file instead of screenshots. The addon
keeps a timestamped line for each thing it does or decides, and the game
writes those lines to disk with the saved settings.

All of it is on the **Help** tab of the settings, in the **Report a problem** card:
the **Debug log** switch with its line count, then **Flag this**, **Save the
log (reloads)**, **Empty the log**, and in a test build **Start as a new
player**. A test build switches the Debug log on by itself, once per version;
if you switch it off, it stays off. A release starts with it off.

On the device:

1. Settings, **Help** tab, **Report a problem** card. Turn **Debug log** on if it is
   off (it stays as you left it across logins). `/pe debug on` and `/pe debug
   off` do the same if the settings window is the thing that is broken.
2. Play. When something looks wrong, tap **Flag** on the **Flag this** row.
   It writes `==== flag N ====`, records where every piece of the screen layout is and
   which pieces overlap (in a fight it waits for the end), runs the addon's
   checks on itself, and says "Flag N saved. A screenshot now would help." in
   chat. A **Flag this** button is also at the end of the round button's
   window while a **Quick Menu** piece and the Debug log are on. Both close their
   window first, so a screenshot shows the screen.
3. When you stop, tap **Save** on the **Save the log (reloads)** row. This
   reloads the interface, which is when the game writes the file. Logging out writes it too.
4. Send this file:
   `World of Warcraft/_forever_/WTF/Account/<account>/SavedVariables/PocketEssentials.lua`

The line under the switch ("N of 120,000 lines") shows how much is held: days
of play (about 10 MB in the saved file when full). The addon does no tidying of
its own: when the log is full, each new line takes the place of the oldest one.
A chat line says when it is 50%, 75% and 90% full and when it is full ("Save a
copy of it, then clear it on the Help tab."), once each, and at login once more
while it is 75% full or more; in a fight the line waits for the end. Switching
the log off keeps the lines; **Empty** on the **Empty the log** row removes them
(and starts the counts and the chat lines again). A full log makes logging out,
reloading and logging in a little slower, as the game writes and reads the
whole file then. The log never holds player names or chat text. A log saved by
0.30.7 or older can hold "N lines dropped here" lines from when a full log lost
its middle; they stay as they are.

Reading the file on a computer:

```bash
scripts/read-log.sh path/to/PocketEssentials.lua                  # the log, one block per session, then the saved errors
scripts/read-log.sh path/to/PocketEssentials.lua --grep sellJunk  # only lines matching a Lua pattern
scripts/read-log.sh path/to/PocketEssentials.lua --errors         # the saved errors only
scripts/read-log.sh --report path/to/PocketEssentials.lua         # a short report of the newest 10 sessions (a folder: its newest .lua)
```

The plain print and `--grep` fold a run of the same line in a row (the same
text after the time stamp) into one line ending "(x N the same, until
HH:MM:SS)". Error, refused action, flag, self-check, mark, snapshot and reset
lines, and any line about a refusal, are always printed one by one.

`--report` starts with how full the log is ("log 12% full") and, once the log
has wrapped, "the log has wrapped: the oldest line kept is from HH:MM:SS". It
gives one line per session (date, times, addon version, build, game
build, layout settings), with its flags and their snapshots, self-check
findings, error and refused-action counts under it. After the sessions it
lists what came up (fights, combo points, teammate boxes and so on, with a
closing "never came up" line), then the saved errors (the list on the Help
tab).

Each line is `HH:MM:SS.mmm feature: what happened`. A session starts with a
header line giving the addon version, game build, features on, Gamepad UI and
screen size. The reader needs `luajit`; it only reads the file, with no access
to files or the system from inside it.

## Restriction probe

**What it is.** The game refuses some actions when an addon asks for them, and
which ones it refuses changes with the situation: Gamepad UI on or off, in a
fight or not, in the open world or in a dungeon, and whether the action came
straight from a tap. Until now we only knew this from reading Blizzard's
source, and two device tests found blocks we had not predicted. The probe
replaces guessing with a table: it tries each action on the device and writes
down whether the game allowed it.

**It is a separate addon, `PocketProbe`, and players never get it.** It lives
in `probe/PocketProbe/`, not in Pocket Essentials. It is not in the bundle zip
and never goes to CurseForge; the build stops if a probe file turns up in
either of those zips. It only reports what the game does. It never tries to
get round a block.

**What it costs.** Almost nothing. The only trials that spend anything are
the vendor ones: it sells your grey junk and repairs your gear. The
**Vendor: On / Off** switch at the bottom of its window turns those off.

### Installing it

1. On the computer, run `scripts/build.sh`. Next to the usual zips it writes
   `dist/PocketProbe.zip`.
2. Extract it into the game's AddOns folder, so `PocketProbe` sits next to
   `PocketEssentials` and `QuestieDB`.
3. **Switch Pocket Essentials' features off while probing** (round button,
   every row OFF), or untick Pocket Essentials on the character-select AddOns
   screen. That way each result belongs to the probe alone.
4. Leave "Enable Gamepad UI" on in the game's settings, as you normally play.

When you are done probing, delete the `PocketProbe` folder or untick it, and
switch your features back on.

### On the device (probe 0.3.0 and later)

**Nothing runs by itself any more.** Logging in does nothing but put a small
**Probe** button at the top centre of the screen, with a line of text under it
saying what the probe is doing. Tap **Probe** (or type `/probe`) to open the
probe's window. It is the same size as Pocket Essentials' settings window and
looks the same.

**The window:**

- **Left: one tab per area.** Errors, Graphics, Our own windows, Blizzard
  windows, Chat box, Bags and vendor, Controller and layout, Values (and
  "Afterwards" once the game has refused one of its own actions in the probe's
  name). Each tab says how many of its trials have run, for example
  "5 / 7 run". There is no scroll bar: an area with more trials than fit on
  the screen is split into two tabs, such as "Values 1" and "Values 2".
- **Right: one row per trial.** Its name, then a coloured box with the
  result, then **Run**:
  - green **Allowed**: it worked;
  - amber **Blocked** (or Forbidden, Error): the game refused it;
  - grey **Not run**: not tried yet;
  - blue: what it read, for example "function" or "sparkle 0 · outline 2".
  - grey-blue **Can't tell**: nothing refused it, but the probe could not
    see whether it worked (for example the error box was already off).
  - **Run** tries that one trial at once, straight from your tap.
  - Trials marked "(risky)" are dimmed, and their Run does nothing, while
    **Risky** is Off.
- **Details:** tap a row (not its Run) and the line under the list shows
  what happened: the game function, its message and the first lines of the
  game's stack.
- **Bottom:** **Run all safe** (every trial that is not risky, one after the
  other) · **Clean run (reloads)** · **Risky: On / Off** · **Vendor: On / Off**
  · **Auto: On / Off** · **Save (reloads)**.
- **Auto** brings back the automatic runs of probe 0.2.0 (at login, at the
  start and end of each fight, at a vendor). It starts Off.
- **Controller:** the d-pad moves (Up / Down along the tabs or the rows, Right
  from a tab to its rows and on to Run, Down past the last row to the bottom
  buttons), **A** presses, **B** closes. In a fight the d-pad is given back to
  the game; touch still works.

**Risky trials** (opening the chat box and the bags, switching the layout,
setting our own error handler) can leave the controller's interact and cancel
buttons refusing to work until a reload. If the line under the Probe button,
or the top of the window, says "controls may misbehave until a reload", tap
**Save**.

**The two new areas:**

- **Errors** (for the coming error catcher in Pocket Essentials): whether the
  game's error handler and error box are there, whether the probe can listen
  to the box, how many errors other addons and the game had this session and
  from where, whether turning the box off works (it is turned back on
  straight away), and a risky trial with a handler of our own. Two of them
  raise one harmless test error of the probe's own, so the game's error box
  pops up for a moment; the probe closes it again. Run all safe does those
  two last. It never saves another addon's error text, only where it came
  from.
- **Graphics** (why the loot sparkles do not show on the handheld): reads the
  outline, sparkle and interact-icon settings, writes the sparkle one (and
  puts it back), lists the setting names the game knows, and two **guided**
  trials. A guided trial has **Start** instead of Run. It changes a setting,
  tells you what to do (in the Details line and at the top of the window),
  and then shows two answer buttons. Your answer is saved and the old
  settings are put back.
  - While a guided trial waits, its row has **Cancel** in place of Start, and
    the line at the top says so (for example "Outlines off is waiting: answer
    or Cancel"). **Cancel**, **Stop** and `/probe stop` put the old settings
    back without an answer. If the game refuses to put a setting back, the
    row says "Not put back": tap **Cancel** to try again.
  - **Outlines off, then restart:** after Start, close the game app
    completely and open it again. A reload is not enough, and neither is
    logging out to character select. Then kill something, open the window
    again, go to Graphics and tap **Sparkles seen** or **No sparkles**.
  - **Interact icons on loot:** after Start, look at a lootable corpse, then
    tap **Icon seen** or **No icon**. If the interact or object icon setting
    was off, the probe turns it on for this trial too. Logging out or
    reloading before you answer puts the settings back (start again
    afterwards).

**Steps (one run of 0.3.0):**

Leave Risky off for steps 1 to 5.

1. With Pocket Essentials off and PocketProbe loaded, log in in a town. Check
   that nothing runs by itself. Tap **Probe**.
2. Tap **Run all safe** and wait for "pass done" at the top of the window.
3. Open **Errors**, tap a few rows to read their Details. Open **Graphics**
   and do **Interact icons on loot**, then **Outlines off, then restart**
   (this one needs the game app closed completely and opened again).
4. Pick a fight with something weak and tap **Run all safe** during the
   fight (by touch).
5. Open a vendor with grey items and damaged gear, open the window, switch
   to **Bags and vendor** and tap **Run** on each row.
6. Tap **Clean run (reloads)**, then **Next (reload)** under the Probe button
   each time it appears, until it says done (13 trials). Each tap reloads the
   interface and runs one trial as the first thing after the reload, then
   watches for a few seconds for after-effects.
7. Optional, last: switch **Risky** on and tap **Run** on the risky rows (in
   town, then in a fight). Expect the controls to misbehave afterwards.
8. Tap **Save (reloads)** (the game writes the file when it reloads) and send
   this file:
   `World of Warcraft/_forever_/WTF/Account/<account>/SavedVariables/PocketProbe.lua`

What you will see while it runs, all expected:

- The chat box opening and closing by itself (risky trials only).
- The game's red error box, after the Errors trials' test error.
- "Interface action failed because of an AddOn" in chat, at most once a
  session.
- A "blocked from an action" pop-up when a trial is forbidden. Tap **Ignore**
  on the touchscreen; the controller cannot reach it.

For the values it reads, the file holds only the kind of answer ("readable",
"secret"), never the value itself, so it holds no names. The exceptions are
the Graphics settings (numbers like "2"), the names of the addons that had
errors, and (probe 0.4.0) the frame sizes and the names of the game's
controller-button pictures, none of which is personal.

**Probe 0.4.0** adds ten trials for the controller UI round, on existing tabs
(still ten tabs at 720p). The steps for the handheld, and what each answer
decides, are in section 22 of the device test plan. Two of them work
differently from the rest:

- **Park the main bar off screen** (Blizzard windows 2, risky) is a guided
  trial: Start moves the game's main spell bar far above the top of the
  screen, you press a spell button and answer **Spell cast** or **Nothing
  happened**, and the bar comes back. It only starts outside a fight. If a
  fight starts before you answer, the bar stays up there until the fight ends,
  then comes back by itself. **Cancel**, **Stop** and a reload also bring it
  back.
- **Read the main bar's 8 spells** (Controller and layout) and **Set the left
  bar's see-through** (Blizzard windows 2, risky) are meant to be run again
  during a fight: the answer in a fight is the one that matters.

**Probe 0.9.0** finds out, before the 0.30.0 automations are switched on,
whether the game lets an addon make the calls they need. If the game refuses a
call it shows its own "blocked action" box, so the probe asks once, by hand,
and each question is its own button: **Run all safe**, the fight tests and
**Clean run** never press them. The panel has twelve tabs now (two new ones,
**Game calls 1** and **Game calls 2**), shown on one line each. Run them in
this order, in town, out of a fight, with Pocket Essentials switched off:

1. **Graphics: List the graphics settings** (read only). For each setting the
   graphics steps would touch (the seven graphics settings, their raid twins,
   the frame rate cap, and six engine names that may not exist) it writes the
   value, the default, whether it is stored per account or per character, and
   whether it is secure, read-only or locked, or "not on this client". Read
   the full list with `scripts/read-probe.sh` (Readings and answers).
2. **Game calls: "May an addon call this?"**, nine buttons. Each first checks
   that there is nothing for the function to act on, and refuses to run if
   there is (the cell says `not run:` and why). Then it calls the function
   once. The cell reads `allowed` (no refusal seen; a silent refusal would
   look the same), `blocked` or `forbidden` (the game
   refused: its box may appear, tap Ignore), `error: ...` or `missing` (the
   function is not on this client).
   - **May an addon call DeclineGroup?** and **AcceptGroup?** need no group
     invite box on screen and no invite that arrived in the last 70 seconds
     (the probe notes it while it is loaded; a cancel or joining clears it);
     AcceptGroup also needs you out of a group.
   - **May an addon call CancelDuel?** needs no duel box of any kind on screen
     (a plain duel, or one of the three duel-to-the-death boxes) and no duel
     requested since the last one finished (noted while the probe is loaded).
   - **May an addon call AcceptResurrect?** needs you alive, no resurrect box
     and nobody offering a resurrection (`ResurrectGetOfferer()` empty).
   - **May an addon call ConfirmSummon?** needs no summon waiting, no summon
     box and no summon that arrived and was not cancelled.
   - **May an addon call CompleteQuest?**, **GetQuestReward?** (asked with 0)
     and **AcceptQuest?** need neither a quest window nor a gossip window open.
   - **May an addon call RepairAllItems?** needs no vendor window open (it is
     asked to pay from your own money) and `CanMerchantRepair()` not saying
     yes. With no vendor there is nothing to repair, which is the point: only
     the game's answer is wanted.
3. **Game calls, read only:** **Does ChatFrame1 have BackFillMessage?**
   (looked for, never called), **Read the quest auto-accept and PvP answers**
   (with no quest window open; `nil`, `true` or `false`), and **Look at the
   shapes of names**: for you, one group member, the first friend and the
   first guild member, only the length, where the spaces and dashes are and
   whether a realm came back separately. The name itself is never saved.

Run each call trial in the situation where it has nothing to act on, then
again with a window or box open to see it say `not run:` (nothing is called).
With `scripts/read-probe.sh`, a refusal is listed under "Not allowed" with the
game's function name; what was read, and why a call was not run, are under
"Readings and answers".

### Reading the file on a computer

```bash
scripts/read-probe.sh path/to/PocketProbe.lua                   # the tables, then everything that was not allowed
scripts/read-probe.sh path/to/PocketProbe.lua --markdown        # the tables, ready to paste into docs/ARCHITECTURE.md
scripts/read-probe.sh path/to/PocketProbe.lua --details         # only what was not allowed, with function names and stack lines
scripts/read-probe.sh path/to/PocketProbe.lua --log             # the probe's own activity log
scripts/read-probe.sh path/to/PocketProbe.lua --diff newer.lua  # only what changed between two files (for example, after a game patch)
```

The output starts with a list of the situations the probe ran in, each given
a short name (S1, S2, ...) and spelled out, for example "Gamepad UI on, no
fight, open world, automatic". Then comes one table per area (chat box, bags,
controller and so on): a row per trial, a column per situation.

What a cell means:

| Cell | Meaning |
|---|---|
| `allowed` | It ran and the expected thing happened. |
| `no effect` | The game did not complain, but nothing happened. |
| `blocked` | The game refused it with the "Interface action failed because of an AddOn" chat line. |
| `forbidden` | The game refused it with the "blocked from an action" pop-up. |
| `error` | It failed with an error message. |
| `missing` | This game version does not have the function. |
| `can't tell` | It ran and nothing refused it, but the probe could not see whether it worked. Never counted as allowed. |
| `readable`, `secret`, `nil` | For values the probe only reads: the addon can see it, the game hides it, or there was nothing to read. |
| `allowed / blocked` | Two passes in the same situation got different answers. Both are kept, so the difference shows. |
| `-` | Not tried in that situation. |

For the Errors and Graphics trials a cell can also hold what was read (such
as `function`, `3 (Blizzard 2, SomeAddon 1)` or `sparkle 0 · outline 2`), and
a guided trial's cell holds the answer (`sparkles seen`, `no icon`).

Under the tables come, when there are any: "Guided trials not answered yet"
(with the settings each will put back once answered), "Readings and answers"
(everything the Errors and Graphics trials read, and each guided answer), and
"Not allowed", which lists every refusal with the game function's name, the
game's message, whether it ran straight from a tap, and the game's own stack
lines. Like the debug log reader, this needs `luajit` and only reads the file,
with no access to files or the system from inside it.

## Device test plan

Rules 1 and 2 in PRD.md apply: **one step at a time, report back, then the next
step.** For every step, "report back" means: did it do what is described,
anything odd, and what the Errors page shows (round button → Errors).

Install first: delete any old `QuestDots` folder from AddOns, then extract
`dist/wow-forever-pocket-essentials.zip` into AddOns so `PocketEssentials`
and `QuestieDB` sit side by side.

### 0. Baseline — every feature off (do nothing in the settings yet)
- Log in. **Does any error box appear?**
- From 0.4.0 on, the setup guide opens by itself a moment after the loading
  screen, until you have pressed Finish or Skip in it once. For a baseline
  with every feature off, press **Close** (it comes back at the next login)
  or **Skip** (it stays away) without touching a switch. Its own steps are
  in 13e.
- **Is login noticeably slower than with no addons?** (QuestieDB carries
  18 MB of data; this is the main thing that could slow login.) If it feels
  slower, try once with the `QuestieDB` folder removed and compare.
- **Is there a round gold-ringed "PE" button at the left edge, mid-height?
  Is it big enough to tap comfortably?**
- Play for a few minutes. Does the frame rate feel the same as before?
- Report: errors yes/no, login slower yes/no, button visible and tappable
  yes/no, whether both addons are listed on the character-select AddOns
  screen.

### 1. Settings window — touch, then controller
- Tap the round button. A large window titled Pocket Essentials should open
  with one row per feature, all showing OFF.
- By touch: page the list with the big Up/Down buttons; change "Button size"
  to Large and back; move the round button with "Hub button position"; open
  the Errors page and come back; close with the big Close button.
- Also try: the addon list button on the minimap (if this client shows one)
  → "Pocket Essentials"; and typing `/pe` once.
- By controller, with the window open: d-pad up/down should move a bright
  blue outline; the bottom face button (A) presses the outlined button; the
  right face button (B) closes the window. After closing, check the d-pad
  and A/B do their normal jobs again.
- 0.0.6: in the **Quest icons** options (switch it on first), tap **Icon key**: a page opens with
  five rows (Kill, Loot, Use, Explore, Turn in), each with its icon in its
  real colour and what it means. The icons should look like the ones on the
  map. Tap Back to return.
- 0.0.6: tap **Reload UI**: the interface reloads and you land back in the
  game.
- Report: which of the three ways to open worked; is everything big enough;
  does text fit; does the d-pad move the outline at all (if not, touch-only
  is the fallback and we note it); do the buttons return to normal after
  closing.

### 2. Quest icons
- Switch on **Quest icons** only. Have a few quests in the log.
- **Round button:** it should now look smooth, not stepped.
- Open the world map: icons (red kill, yellow loot, blue use, purple
  explore, "?" turn in) sit where objectives are, and the blue haze is gone.
- By default ("Show icons for: Tracked quests") the map shows the quests in
  Blizzard's quest tracker plus the focused one. Track or untrack a quest:
  its icons appear or go.
- Under the row, try **Focused quest** (only the focused quest; with none
  focused, the tracker's quests) and **All quests** (every quest, like 0.0.1).
- Zoom the map in and out: icons stay on their spots and the same size.
- Minimap: **no blue haze** right after login, after a loading screen, and
  after walking into another zone. Icons move toward the centre as you
  approach. "Spots per objective" applies to the minimap too, so the minimap
  is often empty until you are near one of the shown spots (or the arrow is on
  and pointing at a spot); this is expected.
- Tap an icon on the map: a text box names the quest and objective. The tap
  does not change the focus.
- Finish an objective: its icons disappear within a second or two.
- 0.0.6, **Spots per objective:** track a quest with many spots. On the
  world map each objective should show at most five icons, spread over the
  area. Change the choice to 3, 10 and All: the map follows at once. A quest
  with only one or two spots should look as before.
- 0.0.6: play about ten minutes, opening and closing the map. Any stutter, or
  anything on the Errors page?
- Report: is the map readable now; does the minimap haze stay gone in all
  three cases; do icons follow the focus; any "action blocked" message;
  frame rate with the map open.

### 3. Quest arrow
- Leave Quest icons on and switch on **Quest arrow**.
- Focus a quest with an objective in your zone. An arrow (gold, with a
  clear point) with a distance and quest name appears at the top.
- **Direction check:** face north (use the minimap) with the objective to
  your north: the arrow should point up. Turn right: the arrow should swing
  left. If it swings the same way you turn, tell us; it is a one-line fix.
- Walk to the objective: the distance counts down and the arrow turns green
  with "Here".
- Turn your back to the objective: the arrow is replaced by "Turn around";
  turn back and the arrow returns.
- Focus a different quest: the arrow switches to it. Focus a quest in
  another zone: the text says "Outside this zone" and "Head to <zone>".
- Remove the focus: the text says "No quest focused" and "Focus one in your
  quest log".
- Enter a dungeon: the arrow hides while you are inside.
- Then switch Quest icons off and confirm the arrow still works alone.
- 0.0.6: focus a quest with many spots and walk toward the arrow. The spot
  it points at should have an icon on the minimap, even when it is not one of
  the five on the map.
- Report: direction right/mirrored; does it follow the focus; distance
  sensible; any stutter while moving.

### 4. Bags
- Switch on **Bag sorter**. If a "Reload now" bar appears, tap it.
- Open your bags: one combined window, with a tall gold **Sort** tab
  against its left edge, below the round bag picture (the sort icon at the
  top, "Sort" written down the tab). Tap it: items should tidy up. Check it at
  each Bag size.
- Set **Sort button** to Hide: the tab disappears, L3 still sorts. Set it back
  to Show.
- With the bag open, press L3 (click the left stick): it should sort. Close
  the bag: L3 should do its normal job again (auto-run).
- Set **Sort key** to Right stick click: with the bag open R3 sorts and L3 does
  not. Set it to Button only: neither stick sorts, the tab still does.
- Try Bag size Large and Extra large.
- **Use, move and equip a few items, in and out of combat.** Watch for any
  "interface action blocked" message; this is the main risk here.
- Switch the feature off: the bag should return to how it was (after a
  reload if asked).
- Report: combined yes/no; Sort button position and size; L3 works and is
  released; any blocked message; whether bag size changes anything.

### 5. Sell junk
- Carry a few grey items (and one grey you would not mind losing as a test).
  Switch on **Sell junk automatically** and open a vendor.
- Greys should sell one at a time over a second or two, then one chat line:
  "Sold N junk items for …". Check the buyback tab holds them (it only
  holds the last 12).
- With more than 12 greys: all of them sell in one visit, and the count in
  the chat line matches.
- Report: sold yes/no; anything non-grey sold (should be impossible; tell us
  immediately); any "blocked by an addon" popup; the chat line's numbers.
- 0.0.7: test this with only Sell junk on. If the game refuses, selling
  stops with "The game would not let Pocket Essentials sell items here",
  plus a line "The game blocked Pocket Essentials from using …". Screenshot
  both, and Settings > Errors.

### 6. Repair
- With damaged gear, switch on **Repair automatically** and open a vendor
  that repairs. Expect "Repairing for …" and yellow/red gear fixed.
- Report: repaired yes/no; cost line matches money spent; any popup.
- 0.0.7: test with only Repair on; screenshot any "The game blocked Pocket
  Essentials from using …" line and Settings > Errors.

### 7. Chat
- Switch on **Big chat buttons**. Tap the round button: a picker opens with
  Say, Yell, Guild/Party if they apply, each numbered channel, a Whispers
  section, a Settings button and Close.
- Tap Say: the picker closes and the chat box opens showing "Say:". Do a
  three-finger tap for the keyboard, type, send.
- Try a numbered channel, and Party when grouped.
- Have someone whisper you: a red badge appears on the round button; their
  name is in the picker marked NEW. Tap it, reply; the badge clears.
- After using the picker, type one `/target` or `/cast` command by hand and
  check it is not refused.
- Hold the round button for half a second: settings should open instead.
- Report: header shows the right target each time; keyboard appears with the
  three-finger tap; badge behaves; any refused command; d-pad in the picker.
- 0.0.7: test with only Big chat buttons on. After each tap, look for "The
  game blocked Pocket Essentials from using …" in chat and note what you had
  just tapped. Screenshot it and Settings > Errors.

### 8. Layout (removed)
The Layout helper was removed in 0.3.0 (never tested, and "Move things" does
the placing). Nothing to test; the number is kept so later steps keep theirs.

### 9. After all of the above
- Flip the default to on for each feature that passed.
- (Done in 0.24.0.) QuestieDB's two identical data files: QuestieDB 1.1.7
  ships only `QuestieDB_Forever.toc`, so `scripts/build.sh` has no switch
  for it any more and the zip holds one data file.

### 10. Version 0.1.0 (six changes from the 0.0.9 play test)

Before starting: Settings > Errors, switch the **debug log** on. When
finished: Settings > Errors > **Save log now** (it reloads), then send
`WTF/Account/<account>/SavedVariables/PocketEssentials.lua`.

1. Log in. Nothing should look different until you open the settings; no
   error pop-up.
2. Settings: every feature that is on and has options has a **Hide options**
   button beside its ON switch. Tap one: its options fold away, the switch
   still says ON, and the feature still works. Do the same with the d-pad and
   A. Also press A on an ON / OFF switch twice: the highlight should stay on
   that switch and the same feature should go off and back on. Reload: what you folded is still folded. **Show options** brings them
   back.
3. Settings, **Quest icons** block: **Icon key** is the last button there (it
   is gone from the bottom row). Tap it, then Back.
4. Settings, **Big chat buttons** block: **Chat text size** shows a number
   with **Smaller** and **Bigger**. Tap Bigger a few times and look at the
   chat window; tap Smaller. Leave it at a size you can read, reload, and
   check the size stayed (especially if you chose 30 or 34).
5. Chat: tap the round button, tap **Say**. "Press A to type" should appear
   in big letters in the middle of the screen with "Chat is set to Say" under
   it. Press A: the chat box opens and the big text goes. Do it again and
   wait: the text goes by itself after 12 seconds. Do it again and pull a
   creature: the text goes when the fight starts.
6. Chat, whisper: have someone whisper you (or whisper yourself from another
   character), tap their name in the picker: the big text should read "Chat
   is set to your whisper" (no name). Press A, type, send. Watch for any
   "blocked" message.
7. Bags: the feature is now called **Bag sorter**. With **Sort key** on Left
   stick click, open the bag and click the left stick: it sorts. Choose Right
   stick click: the right stick sorts and the left stick does its normal job.
   Choose Button only: neither stick sorts, the Sort tab still does. Close the
   bag each time and check both sticks do their normal jobs.
8. Quest arrow: focus a quest with several places to go (a "kill 10 of
   these" quest with more than one camp is ideal). Walk to where the arrow
   points until it says "Here", fight there, then walk away. The arrow should
   now lead you on to another spot, not back to the one you just left. Stand
   between two spots: it should not flip back and forth. Finish one part of
   the quest: the arrow should move to a place for a part that is not
   finished.
9. Report each step yes / no with notes, anything odd, and the saved file.

### 11. Version 0.2.0: Move things

Debug log on first; save and send the file afterwards, as in step 10.

1. Log in. Everything should sit exactly where it did in 0.1.0.
2. Settings, bottom row: tap **Move things**. The settings close and a small
   "Move things" panel opens in the bottom right corner, listing Quest arrow
   and Chat prompt (if those features are on), then Round button. The first
   one is selected, and a gold outline shows where it is.
3. Pick **Quest arrow**. Tap **Left** once: the arrow and its outline move a
   tiny step. Hold **Left**: after a moment it keeps moving, then faster. Let
   go: it stops at once.
4. The same with the controller: d-pad to **Up**, tap A (one small step),
   then hold A (keeps moving), let go (stops). If it does not stop when you
   let go, tell me; it should stop by itself after 8 seconds at most.
5. Hold a direction until the piece reaches the screen edge: it should stop
   there, not leave the screen.
6. Move a piece down toward the panel: the panel should hop to the bottom
   left corner.
7. Pick **Chat prompt** and move it; then close with B, tap a chat button and
   check "Press A to type" appears where you put it.
8. Pick **Round button**, move it, tap **Reset**: it returns to its preset
   spot.
9. Close with B. Reload: the pieces are still where you put them.
10. Settings: choose a different **Arrow position**: the arrow goes exactly
    to that preset (your nudge is cleared).
11. Start a fight with the panel open: it closes. During a fight, **Move
    things** says it cannot open.
12. Report each step yes / no with notes, anything odd, and the saved file.

### 12. Version 0.3.1: Layout helper gone; the arrow as before

The arrow's "Quest in another zone" choice of 0.3.0 was taken out in 0.3.1,
so there is nothing new to try on the arrow.

1. Log in. The settings no longer have a **Layout helper** row, and nothing
   complains in chat about it.
2. Settings > Quest arrow: there is no **Quest in another zone** choice.
3. Focus a quest whose places are all in another zone: the arrow's place
   reads "Outside this zone / Head to <zone>", as before.
4. Report each step yes / no with notes, and send the saved file.

### 13. Version 0.4.0

Five parts, in the order they are best tried. Each can be done on its own
day; report after each one.

- **13e. Setup guide** comes first in practice, because it opens by itself
  at the first login on a fresh install. Its steps were rewritten for 0.5.0
  (the guide now carries each feature's choices).
- **13a. Chat text size**: the stepper in the settings.
- **13b. Menu background**: the dark panel behind the quest log's menu.
- **13c. D-pad to Sort**: reaching the Sort tab with the d-pad.
- **13d. Bag icons**: the bag pictures in one row at the top.

In 13c and 13d the answer that matters most is that using, moving and
selling items still works.

#### 13a. Chat text size

Install the 0.4.0 zip, turn the debug log on (settings, Errors page), and
note the chat size before starting.

1. Open the settings (hold the round "PE" button). With **Big chat buttons**
   OFF, find its block. Under it you should see **Chat text size** and, on
   the next line, **Smaller**, a number, **Bigger**. The number is the chat's
   size right now (18 unless you changed it).
2. Tap **Bigger** once. The chat text on screen should grow at once and the
   number should go up one step (18 becomes 20).
3. Tap **Smaller** twice. The number should go 18, then 16, and the chat
   should shrink each time.
4. Move to **Bigger** with the d-pad and press A. Same result as a tap. The
   highlight should stay on the button after the press.
5. Tap **Bigger** until it stops. The numbers should run 20, 24, 27, 30, 34
   and then stay at 34. Tap **Smaller** until it stops: it should end at 12.
6. Set it to 20 and close the settings. Open the game's own menu on the chat
   tab, go to Font Size: the ticked entry should be 20.
7. In that game menu pick 14. Open our settings again: the number should
   say 14.
8. If you have a second chat tab (Combat Log counts): look at it after a
   press; it should be the same size as the main chat.
9. Set it to 16, then use **Reload UI**. The chat should still be 16 and the
   number should say 16. Log out fully and back in: still 16. Do the same
   once with 30 (this one may not survive; tell me either way).
10. Start a fight, open the settings and tap **Bigger**. The line should say
    "Chat text size: <the next size> (after the fight)" and the chat should
    not change yet (the number between the buttons stays as it was). When
    the fight ends the chat should change by itself and the note should go.
11. Tap **Hide options** in the "Big chat buttons" block: the stepper should
    fold away; **Show options** brings it back. Switch **Big chat buttons**
    ON: the row should still be there and work, and fold the same way.
12. Check the other blocks still look right with the d-pad: each ON / OFF
    switch can be reached, and features that are off (other than Big chat
    buttons) have no "Hide options" button.
13. Set the size you actually want. Say whether the three pieces fit on one
    line and are easy to hit at the Small, Medium and Large button sizes.
    Send the saved `PocketEssentials.lua` file, and say whether any
    "Interface action failed" or "action blocked" message appeared.

#### 13b. Menu background

Install the 0.4.0 zip, log in, open the Pocket Essentials settings and turn
the debug log on (Errors page).

1. Open the quest log and open the menu on a quest (the Y button). Confirm
   it still looks broken (text with no background). This shows the switch
   really starts off.
2. In the settings, switch on **Menu background**. No reload should be
   asked for.
3. Open the quest log and open the menu on a quest again. Is there now a
   dark panel behind Track / Focus / Share / Abandon? Is all the text on the
   panel, with nothing sticking out? Is the "A Select / B Close" bar still
   there? Take a screenshot here.
4. Move up and down the menu. Does the highlight still follow?
5. Choose **Track Quest** (or Untrack). Did it work, and did the panel
   vanish together with the menu?
6. Open the menu again and choose **Focus**. Does the quest arrow pick up
   the quest? Panel gone?
7. Open the menu again and choose **Share in Chat**. Does the quest link
   land in the chat box as before?
8. Open the menu again and press **B**. Menu and panel both gone?
9. Open the menu and, while it is open, close the whole map. Is any dark box
   left on the screen? (If one is, say whether it goes away the next time
   you open any menu.)
10. On a quest you do not need: open the menu, choose **Abandon Quest**, and
    confirm. Did the usual "abandon?" question appear and work?
11. Open the menu on a zone heading in the quest log (the "track all" menu).
    Does it have the panel too?
12. Open a menu that has a side menu (an entry with an arrow) and open the
    side menu. Where the two menus meet, is the first menu's text still
    readable, or does the side menu's dark panel cover part of it?
13. If you can, with touch or a mouse: right click your own portrait or a
    chat tab. Does that menu have a panel? Does any menu look worse than
    before (a dark box around a menu that already had a background)?
14. Start a fight with something easy, and during the fight open the quest
    log and the quest menu. Panel there? Does the chat say "Interface action
    failed because of an AddOn" at any point in this whole test?
15. Switch **Menu background** off. Open the quest menu once more. It should
    look as it did in step 1.
16. Log out, and send the saved `PocketEssentials.lua` file plus the
    screenshot from step 3.

Report for each step: yes / no / what you saw. The saved file's `menuBg`
lines say which way the addon heard about the menu and whether the game's
own background picture is missing on this client.

#### 13c. D-pad to Sort

What this is: a new choice in "Bag sorter" that lets you reach the Sort tab
with the d-pad (Left from the bag's first column) and press it with A.

Two answers matter more than all the others:

- **Using items must still work** (steps 2, 6, 7, 10, 12, 13 and 16). This is the
  first time the addon asks the game to store something on the bag's own item
  buttons. If any item will not use, equip, sell, pick up or split, or the
  chat says "Interface action failed", stop there.
- **A must really press Sort** (step 4). Reaching the tab is the easy half.
  The game also holds A while the bag is open, and only the device can show
  whether our hold or the game's wins.

Before starting: install the 0.4.0 zip, turn the debug log on (settings,
Errors page), Gamepad UI on, out of a fight, in a safe place. Have in your
bags: something you can use (food or a potion), something you can equip,
and a stack of 2 or more.

A known limit, so it does not surprise you: in a fight the game does not let
the addon change where Left goes. Each time the bag is opened, or one of your
bags is folded, the game may deal its item buttons out to other slots. Out of
a fight the addon follows at once. In a fight it cannot, so until the fight
ends Left may jump to Sort from a slot that is not in the first column, or
not jump from the first column at all. It is put right the moment the fight
ends. Using items must work the whole time (step 16).

1. Settings, "Bag sorter": set **D-pad to Sort** to **On**. Make sure
   **Sort button** is on Show. The text under the feature should now say
   "D-pad: press Left from the first column to reach Sort, then A."
2. **(Matters most.)** Open the bag. Use an item with the usual button. It
   must work as always.
3. Move the cursor to any slot in the leftmost column. Press **Left**. The
   cursor should jump onto the Sort tab. Say where the cursor's pointer is
   drawn (beside the tab, on it, off the screen).
4. **(Matters most.)** Press **A**. The bags should sort (you hear the sort
   sound and the tab flashes). Wait a second and press **A** again: they
   should sort again.
5. Press **Right**. The cursor should go back into the bag's first column.
6. **(Matters most.)** Press **A** on an item: it should pick the item up as
   usual. Press B to put it down.
7. **(Matters most.)** Use an item, equip an item, and split a stack (the
   "more actions" button). All must work, with no red error and no
   "Interface action failed" line in chat.
8. Go to the tab again (Left), then press **B**. The bag should close. Open
   it again: the cursor should be in the bag as usual, and A should behave
   normally on items.
9. Go to the tab, then press **Up**, **Down** and **Left** in turn (going
   back to the tab between them). Say where the cursor goes each time. It
   must never get stuck.
10. **(Matters most.)** Start a fight with the bag closed. Open the bag in
    the fight. Use a potion or food from it: it must work. Left from the
    first column may do the old thing (wrap round to the last column); that
    is expected.
11. After the fight, with the bag still open, press Left from the first
    column: it should reach the tab again and A should sort.
12. **(Matters most.)** Open the bag out of a fight, move onto the tab, then
    get into a fight without closing it. Press A on the tab (nothing should
    happen), click the stick (should sort), then move Right and use an item
    (must work).
13. **(Matters most.)** Go to a vendor with the bag open and sell one item
    from the bag with the usual button. It must work.
14. Tap the Sort tab with a finger and click the stick once more: both
    should still sort, as before this version.
15. Settings: set **D-pad to Sort** to **Off**. Open the bag: Left from the
    first column wraps round to the last column, as it did before.
16. **(Matters most.)** Set **D-pad to Sort** back to **On**. Open the bag
    out of a fight, start a fight, then close the bag and open it again
    during the fight. Move around the bag with the d-pad and press Left in a
    few places. Left may land on Sort from an odd slot, or not at all from
    the first column, until the fight ends: that is the known limit above,
    say what you saw. Use a potion or food from the bag during the fight: it
    **must** work. After the fight, Left from the first column (and only from
    there) should reach the tab again.
17. Send the saved `PocketEssentials.lua` file and say for each step:
    worked / did not / what you saw. If at any point the game says
    "Interface action failed" or an item will not use, stop, note the step,
    use Reload UI, and send the file.

What the answers decide:

- Step 3 fails: the route cannot be used, and the choice is dropped.
- Step 3 works but step 4 fails: the game's hold on A beats ours. The log
  line "A taken for Sort (A is now: ...)" says who holds it. The choice then
  stays Off and the idea is dropped (the stick click and the game's own
  "Clean Up Bags" entry in the bag menu already sort).
- Any failure in steps 2, 6, 7, 10, 12, 13 or 16 (an item that will not
  use; Left landing oddly in step 16 is not a failure): switch the choice Off. It
  stays off, and the log names the cause.

#### 13d. Bag icons

What this is: a new choice in "Bag sorter". In the controller style the game
draws a picture of each of your equipped bags inside the bag window, in
among the item slots, so they look like loose bags lying in your inventory.
With "Bag icons" on "One row at the top", those pictures sit side by side in
the top row and the slots follow below with nothing in between.

One answer matters more than all the others:

- **Using, dragging and selling items must still work, in and out of a
  fight** (steps 4, 5, 9 and 10). This is the first time the addon moves the
  bag's own item buttons. Reading the game's code says that moving a button
  cannot block what the button does, but only the device can show it. If any
  item will not use, equip, move, split or sell, or the chat says "Interface
  action failed", stop there, use Reload UI, and send the file.

Before starting: install the 0.4.0 zip, turn the debug log on (settings,
Errors page), Gamepad UI on, out of a fight, in a safe place. Have in your
bags: something you can use (food or a potion), something you can equip, a
stack of 2 or more, and something a vendor will buy.

1. Settings, "Bag sorter" on. Leave **Bag icons** on **In the grid**. Open
   the bag: it should look exactly as before (the bag pictures in a diagonal
   among the slots).
2. Set **Bag icons** to **One row at the top**. The text under the feature
   should now say "Bag icons are in one row at the top of the bag." Open the
   bag. The bag pictures (backpack first, the key last) should be side by
   side in the top row, starting at the left. Below them there should be
   only item slots. Take a screenshot.
3. Move with the d-pad: along the row of bag pictures, down into the slots,
   across a row, and back up. Say if the cursor ever jumps somewhere odd,
   and from where to where. (Up from the first slot under the backpack
   picture may go to the round picture in the window's corner; that is the
   game's own rule.)
4. **(Matters most.)** Use a food or potion from the bag. Equip an item.
   Nothing may show "Interface action failed because of an AddOn".
5. **(Matters most.)** Pick an item up and put it in another slot (drag it
   with a finger, and also with A on the controller). Split a stack. Both
   must work as always.
6. Put the cursor on a bag picture. Press **X**: that bag's slots should
   fold away and the rest should close up tidily under the row. Press **X**
   again: they come back. Press **Y**: the bag's menu should open. Press
   **LB** and **RB**: the cursor should jump from one bag picture to the
   next.
7. Do the same X on the key picture (last in the row): the key slots should
   appear among the slots and go away again.
8. Click the stick (or tap the Sort tab). Items should sort as before.
9. **(Matters most.)** At a vendor, sell one item from the bag with the
   usual button, and drag another onto the vendor window.
10. **(Matters most.)** Start a fight with the bag closed. Open the bag in
    the fight: the bag pictures should be in the top row at once. Use a
    potion or food from it, and move one item to another slot. Both must
    work.
11. Try each **Bag size** (Normal, Large, Extra large) with the bag open.
    The row should stay tidy and the Sort tab should stay in its place.
12. If you use **D-pad to Sort** (13c): set it On. Left from any slot in the
    leftmost column should go to the Sort tab. Left from the backpack
    picture (top left) is left to the game and should not go to the tab.
13. Equip or take off a bag, if you can spare one. Open the bag: the row and
    the slots should still be tidy.
14. Set **Bag icons** back to **In the grid** with the bag open: it should
    return to the old look at once. Then switch "Bag sorter" off and on
    again and open the bag: still the old look.
15. Send the saved `PocketEssentials.lua` file and the screenshot, and say
    for each step: worked / did not / what you saw.
    (`scripts/read-log.sh <file> --grep "bag icons"` shows this choice's
    lines.)

What the answers decide:

- Any failure in steps 4, 5, 9 or 10: set the choice back to "In the grid".
  It stays off and is withdrawn.
- Step 3 feels wrong (the cursor slips a row beside a bag picture that has
  an empty space under it): the row of pictures can be put at the bottom,
  next to the money, where the d-pad lines up exactly. Say so.
- Step 2 shows nothing changed: the log line "bag icons: left alone, ..."
  says why.

#### 13e. Setup guide

Rewritten for 0.5.0. The guide now has nine screens, one per feature that has
choices, and each feature's choices are in the guide under its switch: the
same ones as in the settings. It has no **Up** / **Down** buttons on a screen
that fits; when a screen gets too long (a feature with many choices switched
on, or the Large button size) they appear on the right.

It opens by itself once after a fresh install. If you already pressed Finish
or Skip in 0.4.x it will not: open it from the settings (hold the round
button, scroll to the bottom, **Setup guide**) and start at step 2.

Install the 0.5.0 zip and log in. Keep the debug log on (settings, Errors
page).

1. Fresh install only: wait a couple of seconds after the loading screen. A
   window "Pocket Essentials - Setup guide (1 of 9)" should open by itself.
2. Read the Welcome screen. Without touching the screen, press the d-pad
   down: a blue outline should appear on a button. Move to **Start** and
   press A.
3. Screen 2, "Quest icons". With the switch OFF there should be nothing under
   it but the text. Tap the switch: it should read ON and, at once, the
   choices should appear under it: "Show icons for", "Map icons", "Minimap
   icons", "Hide blue haze", "Icon size", "Merge nearby icons", "Spots per
   objective" and an **Icon key** button. The screen is now too long, so
   **Up** and **Down** should appear on the right.
4. Still on that screen, use only the d-pad: move down through the choices.
   The list should scroll by itself so the blue outline is always in view.
   Press A on **Focused quest**: it should turn gold, and the outline should
   stay on it.
5. Tap **Down** and **Up** with your finger: the list should page.
6. Press **Next**. Screen 3, "Quest arrow": switch it on. "Arrow position"
   (five buttons) and "Arrow size" should appear. Pick **Left**; if you have
   a focused quest, the arrow on screen should move at once.
7. Screen 4, "Menu background": one switch, nothing under it.
8. Screen 5, "Bags": switch **Bag sorter** on. Five rows should appear: "Bag
   size", "Sort key", "Sort button", "D-pad to Sort", "Bag icons". Pick
   **Extra large** and **One row at the top**, then open your bag behind the
   guide (or after it): it should already be that way.
9. Screen 6, "Vendors": two switches (Sell junk, Repair), nothing under
   them.
10. Screen 7, "Chat": with **Big chat buttons** OFF you should still see
    **Chat text size** with **Smaller**, a number and **Bigger**. Tap
    **Bigger**: the chat text should grow and the number go up one step.
11. Screen 8, "The round button and moving things": text only, no switches
    and no choices (button size and the round button's position are still
    only in the settings).
12. Screen 9, "All set": the "Switched on:" and "Still off:" lines should
    match what you did. Press **Finish** (green). The window closes.
13. **Same value in the settings.** Open the settings (hold the round
    button). Under **Quest icons**, "Show icons for" should have **Focused
    quest** in gold; under **Bag sorter**, **Extra large** and **One row at
    the top**; the chat text size number should be the one you left.
14. **Same value in the guide.** In the settings, change two of them: under
    **Bag sorter** pick **Normal**, and under **Quest arrow** pick **Top**.
    Then tap **Setup guide** at the bottom of the settings and walk to the
    Bags and Quest arrow screens: **Normal** and **Top** should be the gold
    ones there.
15. In the settings, tap **Hide options** on Bag sorter, then open the guide
    again: the Bags screen should still show all five rows (the guide has no
    hiding).
16. On the Bags screen switch **Bag sorter** off: the five rows should go at
    once and, if **Up** / **Down** were showing, they should go too. Switch
    it on again with the d-pad and A: the rows come back and the blue outline
    stays on the switch.
17. On the Quest icons screen tap **Icon key**. The guide should close and
    the settings' Icon key page open. Tap **Back** there, then **Setup
    guide** to return.
18. Press **Back** and **Next** a few times with A: the outline should stay
    on the same bottom button. Back should not be on the first screen; Skip
    should not be on the last.
19. Open the guide, go to screen 5, and pull a monster. The guide should
    disappear at once and come back at screen 5 when the fight ends, with the
    choices as you left them.
20. Try each button size once (Settings > Button size) and walk the guide
    with every feature on. Tell us on which screens, at which size, **Up** / **Down**
    show, and whether any text or button is cut off or overlapping.
21. Optional, on a second account or after deleting
    `WTF/Account/<account>/SavedVariables/PocketEssentials.lua` with the
    game closed: log in. Everything should be off, the guide should open by
    itself, and pressing B should close it with a chat line saying it will
    show again next time. Press Skip: next login it stays away.
22. Tell us: were the choices where you expected them, was any screen too
    long to be comfortable, did the d-pad ever stop moving the blue outline,
    and did the guide ever close by itself. Send the saved
    `PocketEssentials.lua` file. (`scripts/read-log.sh <file> --grep "setup"`
    shows the guide's lines.)

Without QuestieDB the two quest screens show a dimmed OFF switch with the
amber reason and no choices, as the settings do.

What the answers decide:

- The d-pad does nothing in the guide right after login, but works when the
  guide is opened from the settings: the game took the controller keys back
  after the guide opened. The wait before it opens gets longer, or the guide
  takes the keys a second time.
- A screen is too long to read comfortably: its text gets shorter.
- A value differs between the guide and the settings: that is a bug in the
  shared drawing code; say which choice and in which order you pressed.
- The guide closed by itself outside a fight: say what you were doing (a
  loading screen, dying and losing control of the character all close every
  window of this kind; that is the game's rule, and the guide comes back at
  the next login).

### 14. Version 0.6.0: tidier settings

Fewer buttons in the settings and the setup guide. Install the 0.6.0 zip and
log in; your choices from before should all still be as you left them. Keep
the debug log on (settings, Errors page).

1. Open the settings (hold the round button) with **Quest icons** and **Bag
   sorter** on. Each row's name should now be on the same line as its
   buttons, to their left (for example "Icon size  Small  Medium  Large").
   A row with many buttons ("Arrow position", "How to sort", "Round button
   position") may keep its name above, as before. Nothing should overlap or
   be cut off.
2. Under **Quest icons**: "Map icons" and "Minimap icons" are gone; there is
   one row **Icons on** with **Map and minimap**, **Map only** and
   **Minimap only**. The one you had before should be gold.
3. Tap **Map only**: the quest icons should leave the minimap and stay on the
   world map. Tap **Minimap only**: the other way round. Tap **Map and
   minimap** to finish.
4. **Hide blue haze** is now one button that reads **Hide blue haze: On**
   (green). Tap it: it should read **Off** (grey), and the settings should
   ask for a reload, as before. Tap it again: **On**, and the reload request
   goes away.
5. Under **Bag sorter**: "Sort key" and "Sort button" are gone; there is one
   row **How to sort**. The one matching your old setting should be gold
   (out of the box: **Button + left stick**).
6. Open your bag. Tap **Right stick only**: the Sort tab beside the bag
   should go, and clicking the right stick should sort. Tap **Button only**:
   the tab comes back and no stick sorts. Tap **Button + left stick** to
   finish.
7. **D-pad to Sort** and **Bag icons** are now one button each, side by
   side: **D-pad to Sort: Off** and **Bag icons: In the grid**. Tap each:
   they should change to **On** (green) and **One row at the top** (green),
   and the bag should change as it did before. Tap again to go back.
8. Reload (the **Reload UI** button). Everything you changed should still
   be the way you left it.
9. Use only the d-pad in the settings: the blue outline should reach every
   button, including the toggles, in reading order (left to right, then
   down).
10. Try each button size (**Button size**) and tell us whether any row
    looks crowded or wrong at Small, Medium or Large.
11. Open the **Setup guide** (bottom of the settings) and walk to the Quest
    icons and Bags screens: they should look the same as the settings.
12. Tell us: is it easier to read than 0.5.0, and is any toggle unclear
    about what it does? Send the saved `PocketEssentials.lua` file.

### 15. Version 0.7.0: number control, finer Quest icons, smaller arrow

Install the 0.7.0 zip (only the `PocketEssentials` folder; the probe is not
needed) and log in. Your choices from before should all still be as you left
them. Keep the debug log on (settings, Errors page).

1. Open the settings with **Quest icons**, **Quest arrow** and **Big chat
   buttons** on. **Merge nearby icons**, **Spots per objective** and **Chat
   text size** each show one gold-edged box: **-**, a gold number with a
   small word under it, **+**. Say whether it looks right and nothing is cut
   off.
2. **Spots per objective** shows the number you had (out of the box 5).
   Tap **+** until it reads **20**, then once more: it should read **All**,
   and **+** goes dim. Tap **-**: back to 20. Open the map after a few taps:
   the number of icons per objective should follow.
3. Tap **-** down to **1**: **-** goes dim, and another tap does nothing.
4. **Merge nearby icons** shows **5** if you had "More" (or 2 for "Normal").
   Step it to **Off** and to **10** and look at a crowded spot on the map
   (a camp of mobs): more merging means fewer icons.
5. **Chat text size**: **-** and **+** change the chat text as Smaller and
   Bigger did. At the biggest size **+** is dim.
6. **Icon size** has **Extra small** first. Pick it: the icons on the map and
   minimap get a little smaller than Small.
7. **Arrow size** has **Small** first. Pick it: the arrow gets smaller than
   Normal.
8. **Hide blue haze** is now near the bottom of Quest icons, just above
   **Icon key**.
9. Use only the d-pad: the blue outline stops on **-** and **+** of each box
   (never on the number), and A presses them.
10. Try **Button size** Small and Large: the boxes should stay whole on one
    line.
11. Open the **Setup guide** and walk to the Quest icons and Chat screens:
    the same boxes, and a change in one window shows in the other.
12. Reload. Everything you changed should still be the way you left it.
    Send the saved `PocketEssentials.lua` file.

### 16. Version 0.8.0: Move on screen, Bags in two, button colours, touch question

Older sections describe older builds: where they mention "How to sort",
"D-pad to Sort", "Move things" or the position buttons, follow the steps
below instead.

Install the 0.8.0 zip (only the `PocketEssentials` folder) and log in. Keep
the debug log on (settings, Errors page).

1. Open the settings. If you used **Bag sorter** before, **Bag window** is on
   now, with the size and icons you had.
2. In **Quest arrow**, tap **Move the arrow**. **Move on screen** opens with
   the arrow picked. Nudge it, close, reload: it stays where you put it.
   Tap **Reset**: the arrow goes to the top-centre starting spot.
3. In the main settings, tap **Move the round button**. Same checks: it
   opens with the round button picked, a moved button stays after a reload,
   and **Reset** sends it to the left starting spot.
4. Say whether the name **Move on screen** reads right in the window title,
   the settings' bottom row and the setup guide.
5. Open your bag. With **Bag window** on, try **Bag size** and **Bag icons**.
   Turn **Bag sorter** off: the bag keeps its size and icons. Turn
   **Bag window** off and **Bag sorter** on: the Sort button still works.
6. In **Bag sorter**, **Sort button** On shows the big Sort button, Off
   hides it. **Sort stick** Left or Right sorts with that stick's click
   while the bag is open.
7. With the Sort button showing, press Left on the d-pad from the bag's
   first column: the highlight reaches the Sort button, and A sorts. With
   the Sort button Off, it should not.
8. **Button colour** (in the main settings): tap Gold, Horde and Alliance.
   The round button changes colour at once each time.
9. **Merge icons closer than N%** (for example 2%) shows "of map" under the number. Step it
   and look at a crowded spot on the map: a bigger number means fewer
   icons.
10. Open the **Setup guide** (settings bottom row). The d-pad highlight
    starts on **Start**, not Close or Skip.
11. The first page asks whether you use the touch screen. Answer **No**: the
    scroll bar and the Sort button go away. Open the bag (no Sort button)
    and a long settings page (no scroll bar). Go back in the same guide and
    answer **Yes**: the scroll bar and the Sort button come back.
12. Open a long settings page. The slim scroll bar shows an arrow at each
    end and a marker. Tap the arrows to move, tap the track to page, and say
    whether the marker follows where you are. **Touch screen: Yes / No** in
    the settings does the same as the guide's question.
13. With **Touch screen: No**, open the **Errors** page from the settings
    (or any long page) and press d-pad Down repeatedly: the page should
    scroll all the way to the bottom, and Up should bring it back.
14. Reload. Everything you changed should still be as you left it. Send the
    saved `PocketEssentials.lua` file.

### 17. Version 0.8.1: clearer labels, the round button on the map, and a log for Menu background

Install the 0.8.1 zip (only the `PocketEssentials` folder) and log in.

1. Open the settings with **Quest icons** on. **Hide Blue Quest Haze: On**
   and **Quest Icon Key** are on one line, side by side. Tap the toggle: it
   flips to Off and back. Tap **Quest Icon Key**: the key page opens and its
   title says "Quest Icon Key". **Back** returns.
2. With the d-pad, move to the toggle, then press Right: the highlight
   goes to **Quest Icon Key** next. Down goes to the next line, and Left
   comes back from the key to the toggle.
3. Open the **Setup guide** and go to the Quest icons screen: the same two
   buttons are side by side there too.
4. Find the chat switch: it reads **Chat from round button**, with the line
   "Tap the round button to choose who to talk to: Say, Party, Guild or
   someone who whispered you." under it. Say whether the name reads clearly
   now. With the switch off, **Chat text size** is still there.
5. Open the map (normal size, with the quest log beside it). The round PE
   button sits on the map's book icon in the top-left corner, not over the
   map. Tap it: the chat window opens (with Chat from round button on). Hold
   it: the settings open. If you have an unanswered whisper, the red number
   shows on top of the button.
6. If the map can be made full screen, do it: the button goes back to its
   usual spot. Back to normal size: it is on the book again.
7. Close the map: the button is back at its usual spot (or where you moved
   it with Move on screen). Open the map once in a fight too: same.
8. Menu background: settings, **Errors** page, turn **Debug log** on. Turn
   **Menu background** on. Open the quest log, tap a quest so its menu
   (Track, Focus, Share, Abandon) opens, look at it, then close it. Back on
   the **Errors** page, tap **Save log now**. Send the saved
   `PocketEssentials.lua` file (in `WTF/Account/<your account>/SavedVariables/`).
9. Look through the settings pages: buttons in a row (Small, Medium,
   Large; Gold, Horde, Alliance) are all the same width and line up.
   Longer ones like **Move the round button** are two widths. Tap
   **Touch screen: Yes**: it reads No and stays the same size. Hide Blue
   Quest Haze and Quest Icon Key are still on one line.

### 18. Version 0.9.0: the new look from the mockups

Install the 0.9.0 zip (delete the old `PocketEssentials` folder first, keep
`QuestieDB`) and log in. Compare each window with the "Proposed" mockups
(720p, your button size; the mockup page was removed on 2026-11-24, see DECISIONS). Report anything
that looks different from the mockup, cut-off text, or controls that do not
respond, plus the Errors tab.

1. **Settings tabs.** Tap the round button (hold it if Chat picker is on).
   Tabs down the left; tap each. Each page has the same row shape: name
   left, control right. Green dots show which tabs have a helper on.
2. **Controls.** Flip a switch On and Off. Tap each part of a row of joined
   choices: the chosen one turns gold. Use − and + on "Spots per objective".
   With the d-pad: Up/Down move in a column, Right goes from a tab into its
   page, Left from the first control goes back to the tab, A presses.
   With General → I play with: Controller, do the same; Up/Down on the tabs
   must move between tabs, not scroll the page.
3. **Quest arrow.** Quest arrow tab → "Size of the arrow and its text":
   step it down (for example to 70%) and up. The arrow and its text change
   together; Button size no longer changes them. Check the messages: walk
   past an objective (Here is green), turn away (Turn around, no arrow),
   unfocus your quest in the open world (No quest focused) and then in a city
   or inn (it disappears; set the row to Show and it comes back).
4. **Move on screen** (General → Move things on screen). All three pieces are
   listed; turn Chat picker off and "Press A to type (off)" is dimmed. Pick
   the quest arrow: a Size row sits under the arrows.
5. **Chat picker window.** With Chat picker on, tap PE: a small window with
   "Talk in" and "Whispers" in 3 columns, no keyboard hint. Chat tab → "Size
   of the chat picker window": change it and reopen the window.
6. **Bags.** Bigger bag on: bag pictures in one row at the top. Bag sorting
   on: the rounded Sort tab beside the bag, with the picture and "Sort". Tap
   it, and click your chosen stick in: both sort. Set the Sort button to Hide.
7. **Setup guide** (General → Setup guide). Walk all screens with Next: dots
   at the bottom, nothing overlapping Skip. On "Your screen", tap "Move things
   now": the guide hides, Move on screen opens; close it and the guide is back
   on the same screen. Finish.
8. **Button size Large** (General): reopen settings and the guide. Look for
   any cut-off words.
9. **Menu background** (still open from 0.8.1): Errors tab → Debug log On,
   Menu background on, open a quest's menu in the quest log, close it, then
   Errors tab → Save the log, and send the saved `PocketEssentials.lua`.

### 19. Version 0.9.1: setup guide tweaks and Loot sparkles

Install the 0.9.1 zip (delete the old `PocketEssentials` folder first, keep
`QuestieDB`) and fully restart the game.

1. **Setup guide** (General → Setup guide → Open). On Welcome, the button
   pictures show the bottom and right face buttons lit, no letters.
2. With the d-pad: the first press lands on the screen's first control (the
   "How do you play?" choice, or a switch), not Close. Down from the last
   control goes to Next; Left goes to Skip, then Back. Press A on Next a few
   times: each new screen starts on its first control.
3. "Vendors and game fixes" has four cards, one sentence each. "Round button
   and chat" says once what a tap does.
4. **Loot sparkles.** Set the game's graphics to the lowest. Settings → Game
   fixes → Loot sparkles On. Kill a mob and look at the corpse, items on the
   ground, quest givers and objects: they sparkle. Change the graphics preset
   and back: the sparkles stay. Does the frame rate feel the same?
5. Turn Loot sparkles Off: its card says to fully restart the game. Restart:
   the sparkles are gone.
6. Errors tab: anything listed?

### 20. Version 0.10.0: Catch all errors, Debug log tab

Install the 0.10.0 zip (delete the old `PocketEssentials` folder first, keep
`QuestieDB`) and fully restart the game. Running the probe (Restriction probe
section) in the same session tells us whether the game lets us see its
errors; this build relies on that.

1. Settings: **Errors** and **Debug log** are two tabs. Debug log holds the
   switch and Save the log / Empty the log, as before.
2. Errors tab: turn **Catch all errors** On. Set **Error popup** to Hide.
3. Make the game show an error. The easiest: the map error from before
   (open the map, open Options, press buttons), or run the probe's
   **Hook sees a test error**. The game's popup should not appear; the error
   shows in the Errors tab: who caused it (for example Blizzard), the
   message, the stack.
4. Use **< Previous** / **Next >** and the d-pad Left/Right; try each filter
   (All, Pocket Essentials, Blizzard, Other addons); **Clear all**.
5. Set Error popup to Show, cause an error: the game's popup shows again.
   Turn Catch all errors Off: the filter row goes, and a grey line says only
   Pocket Essentials' own errors are listed.
6. Look at **General → Button size** at Large: all rows still look right, no
   cut-off choices.
7. Tell me anything listed, and whether it was easier to read than the popup.

### 21. Version 0.11.0: Controller layout (experimental)

Do section 23 (Pocket Probe 0.6.0, part 1) first. Both zips are
in the one pre-release **v0.11.0**. This build now has the map's measured
size in it; the spots and gaps between pieces are still my first guesses,
so expect to tell me what overlaps.

Nothing more to install: both zips went in at section 23. The probe may
stay on and recording (section 24) while you do this.

1. to 3. **Done in section 23.** Send the probe file before going on.
4. **Switch it on.** Settings, **Controller** tab, turn **Controller layout**
   On. It should say a reload is needed; tap **Reload now**. Always reload
   before you fight after switching it on or off.
5. After the reload, look at the whole screen and take a screenshot:
   - the map bottom middle, the chat top right, buffs and the quest tracker
     under the chat, a wider XP bar;
   - the LT bar left of the map, the RT bar right of it, the main bar above
     the map;
   - your frame bottom left, the target bottom right.
   Tell me what overlaps, what is off centre and what is too big or small.
6. Open Edit Mode. The layout list should show **Pocket Essentials** as the
   active one, and your old layouts untouched.
7. Hold LT, RT and both. The matching bar should light where it sits.
   Open a pet or class wheel (shoulder + trigger): it should open around its
   small button beside the map.
8. **Fight for a few minutes**, pressing every bar. Watch for "Interface
   action blocked" and for any bar jumping.
9. Set **Map size** to 60% and reload when asked. The bars should close in
   around the smaller map. Take a screenshot. Try 70% the same way. Tell me
   which of 60, 70 and 80% you want as the starting size.
   Then set **Spell button size** to 85%. If any spell on your bars opens its
   own wheel, press it: does the wheel open around its button or beside it?
   Then try the other choices one at a time: Main bar under the map; frames Stacked
   and Side by side; Swing timers above the
   bars and under the LT and RT bars; a timer on Hidden. The ones that ask
   for a reload should say so.
10. Move the map a little in Edit Mode and save. Reload: it should stay
    where you put it.
11. Open Edit Mode, then change **Player and target frames** in the
    settings: it should refuse with "Close Edit Mode first."
12. **Switch it off** and reload. Your old layout and the game's own bar
    spots should be back exactly. Edit Mode should still list Pocket
    Essentials, not active.
13. Switch it on again and reload: it should return to the same Pocket
    Essentials layout, with the map where you moved it in step 10.
14. Send me `SavedVariables/PocketEssentials.lua` (the Errors page and the
    debug log) with the screenshots.

### 22. Pocket Probe 0.4.0 (testing tool): measurements for the controller UI

**What this is for.** The new controller screen (map bottom middle, spell bars
around it, and maybe a flat strip of your main spells under the map) was
designed from Blizzard's code, not on the handheld. This round measures on the
RP6 what the design guessed. Nothing of the new screen is in this release:
only the probe changes. Download: the GitHub pre-release **probe-v0.4.0**,
file `PocketProbe.zip`.

**Before you start**

1. In the game's `AddOns` folder, delete the old `PocketProbe` folder. Extract
   the new `PocketProbe.zip` there, so `PocketProbe` sits next to
   `PocketEssentials` and `QuestieDB`.
2. Turn Pocket Essentials' features off for this session (round button, every
   switch Off), or untick Pocket Essentials on the character-select AddOns
   screen. Keep the game's Gamepad UI on, as you normally play.
3. Close the game app completely and open it again (a new addon is only
   picked up after a full restart). Log in somewhere quiet in a town.

**Plain pass (nothing risky)**

4. Tap **Probe** at the top of the screen. At the bottom, **Risky** should say
   **Off**.
5. Tap **Run all safe** and wait until the top of the window says
   "pass done". The game's red error box may pop up for a moment near the end;
   that is the probe's own test and it closes again.
6. Have a quick look, no need to write anything down (tap a row to read its
   Details line):
   - **Controller and layout**: "Read the main bar's 8 spells" shows a blue
     box (readable or secret).
   - **Our own windows**: "Show the game's controller-button pictures" shows
     something like "8 of 8 copied · Xbox".
   - **Values 1**: "Read the size and scale of the screen's frames" is
     readable.

**In a fight (still nothing risky)**

7. Cast a spell that has a cooldown, then pick a fight with something weak.
   During the fight, open the probe **by touch** (the d-pad goes back to the
   game in a fight), go to **Controller and layout** and tap **Run** on
   "Read the main bar's 8 spells". If you can, do it while that spell is
   still cooling down.

**Risky pass (out of a fight)**

8. Tap **Risky** so it says **On**. Run only the rows below, one at a time,
   with their **Run** button. Leave the chat box and bag rows alone; we
   already know they upset the controller.
   - **Blizzard windows 2**: "Set the left bar to the place it already has",
     "Set the left bar's size to the size it already has", and "Set the left
     bar's see-through to what it has". Each should turn green (Allowed).
     Nothing on screen should change.
   - **Controller and layout**: "Save the layouts exactly as they are".
9. **Park the main bar.** On **Blizzard windows 2**, tap **Start** on "Park
   the main bar off screen, then press a spell button". Your main spell bar
   (the one with no trigger held) disappears off the top of the screen and
   the probe window closes by itself (while it is open it uses the d-pad and
   A). Press a d-pad or face button that holds a spell you can use right now;
   a buff on yourself is easiest. Did the spell go off? Tap **Probe** and, on
   the same row, tap **Spell cast** or **Nothing happened**. The bar
   comes back straight away. If anything looks wrong, **Cancel** brings it
   back, and so does a reload.

**Risky, in a fight**

10. Pick another fight. During it, by touch: **Blizzard windows 2**, **Run** on
    "Set the left bar's see-through to what it has". The two "Set the left bar
    to the place / size" rows will say "not tried, in combat"; that is
    expected, the probe never moves a bar in a fight.
11. Keep fighting for about a minute, using all your bars. Watch the chat for
    "Interface action failed because of an AddOn" and for a "blocked from an
    action" pop-up (tap **Ignore** on the touchscreen). Tell me whether you
    saw either.

**Send it back**

12. Tap **Save (reloads)**. The game writes the file when it reloads. Send me
    this file:
    `World of Warcraft/_forever_/WTF/Account/<account>/SavedVariables/PocketProbe.lua`
13. Afterwards: tap **Risky** back to Off, and switch your Pocket Essentials
    features back on (or delete the `PocketProbe` folder).

**What each answer decides for the new controller screen**

| What the probe measures | If it works | If it does not |
|---|---|---|
| The main bar's spells, read in a fight (step 7) | A flat strip of our own under the map can show your spells live: icon, cooldown and count | If cooldowns or counts come back "secret" in a fight, the strip can only show icons (still useful as a "which button is which" guide); if nothing can be read, the strip is dropped |
| Parked main bar still casts (step 9) | The strip can take the main bar's place on screen while the game's real bar sits out of sight and still takes your presses | The game's main bar has to stay on screen; the strip idea only works if the bar can be faded instead (next row) |
| See-through, out of a fight and in one (steps 8 and 10) | The game's bars can be faded: "Swap" (the both-triggers spells taking the main pads' place while both triggers are held) becomes possible, and the real main bar could be faded under the strip | No fading in a fight: "Swap" is dropped and the both-triggers bar keeps its own spot |
| The controller-button pictures (step 6) | The strip shows the same button pictures as your controller (Xbox, PlayStation and so on) in each spell's corner | We draw simple pictures of our own |
| Sizes of the map, frames, buff rows, quest tracker, XP bar, the two sub-menu buttons, the pet wheel and one spell button (step 5) | They replace my guessed sizes in the layout, so pieces stop overlapping or sitting off centre | (Always measured) |
| Moving, resizing and saving layouts (step 8) and no "Interface action failed" afterwards (step 11) | Controller layout 0.11.0 can place the bars and make its own Edit Mode layout as built | The layout is redesigned around what the game allows; whatever was blamed is left out |

### 23. Pocket Probe 0.6.0 (testing tool), part 1: does a hidden bar still cast?

**What this is for.** Three answers decide how compact the controller screen
can get: does your main bar still cast when it is moved off screen or made
invisible, can a bar really be faded during a fight, and can a button of our
own show a cooldown sweep. About ten minutes. Download: the GitHub
pre-release **v0.11.0**, which holds both zips: `PocketProbe.zip` and
`wow-forever-pocket-essentials.zip`. Install both now; that is the only
install for sections 23, 24 and 21.

**Before you start**

1. In `AddOns`, delete the old `PocketProbe` and `PocketEssentials`
   folders (keep `QuestieDB`). Unzip both new zips there.
2. Close the game completely and open it again. Log in somewhere quiet.
   Turn every Pocket Essentials feature Off for this part, as last time
   (round button, every switch Off).
3. A small red dot shows bottom right and a round **Stop** button sits
   beside the PE button: the probe has started recording by itself. Tap
   **Stop**. (The tests below are refused while it records.)

**Park the main bar (out of a fight)**

4. Without holding a trigger, **count the spell bars** you can see. Remember
   the number.
5. Tap **Probe**. On the bottom row tap **Risky** so it says **On**.
6. Tap the tab **Blizzard windows 2**. On the row "Park the main bar off
   screen, then press a spell button" tap **Start**. The window closes by
   itself.
7. Wait about two seconds for big letters: "Main bar parked. Press a spell,
   then tap Probe."
8. **Count the bars again.** Tell me both numbers.
9. Press a d-pad or face button that holds a spell you can use right now (a
   buff on yourself is easiest). Watch whether it casts.
10. Tap **Probe**. On the same row tap **Spell cast** or **Nothing
    happened**. The bar comes back.

**Fade the main bar (out of a fight)**

11. Same tab, the row "Fade the main bar to nothing, then press a spell
    button": tap **Start**. Wait for the big letters: "Main bar is
    invisible. Press a spell, then tap Probe."
12. Is the main bar gone from view? Press a spell on it as in step 9.
13. Tap **Probe**. On the same row tap **Spell cast** or **Nothing
    happened**.

If anything looks wrong at any point, **Cancel** on the row puts it back,
and so does a reload.

**In a fight**

14. Pick a fight that will last half a minute. If you have a spell with a
    cooldown of a few seconds, cast it first.
15. During the fight, **by touch** (the d-pad belongs to the game in a
    fight): tap **Probe**, then **Fight tests** (bottom row, second button).
16. Look at the top of the screen, just right of the Probe button. Two
    small squares marked **1** and **2** show for 8 seconds. Does a dark
    sweep turn on square 1, square 2, both or neither? Your left bar blinks
    once; that is the fade test.
17. Keep fighting until the top line says "Fight tests done". Tell me the
    numbers it shows.
18. Start one more fight. During it, by touch, do steps 11 to 13 again (the
    fade test, this time in a fight).
19. Keep fighting for a minute with all your bars. Tell me if you saw
    "Interface action failed because of an AddOn" or a "blocked" pop-up.

**Send it back**

20. Tap **Risky** back to Off. Tap **Save (reloads)**.
21. Send me `WTF/Account/<account>/SavedVariables/PocketProbe.lua`. The
    probe also took a few screenshots (before and after parking and fading,
    and of the two squares); send those too if you can find the game's
    `Screenshots` folder.
22. Go on to section 24 and just play. I work through this file meanwhile.

**What each answer decides**

| Question | If yes | If no |
|---|---|---|
| A parked or invisible main bar still casts (steps 9 and 12) | A flat strip of our own can take the main bar's place on screen while the game's real bar does the casting out of sight | The game's main bar stays visible; we only shrink and arrange it |
| A real fade in a fight (step 16, the blink) | Quiet bars can fade the LT, RT and both-triggers bars until their trigger is held, in a fight too | Bars fade only out of a fight |
| A cooldown sweep on our own square (step 16) | The strip can show the game's own cooldown sweep | The strip dims an icon while it is on cooldown instead (already proven readable) |

### 24. Pocket Probe 0.6.0, part 2: play as normal with the recorder on

**What this is for.** Real numbers from the handheld for how heavy Pocket
Essentials is: time per frame, memory, frame rate, and the cost of each
feature, split by what you were doing. Nothing to type and nothing to watch.

1. Switch your Pocket Essentials features back on, the way you normally
   play. Optional, and what I would do: also switch **Controller layout**
   On now (Settings, **Controller** tab) and tap **Reload now**. Then this play
   session is also the layout's test: section 21 from step 5, whenever you
   feel like it.
2. Tap **Probe**. At the top of the window tap **Start recording**. It
   should read "Recording 0 min" in red. Close the window. The red dot and
   the round **Stop** button are back.
3. Play as you normally would for at least 15 minutes: a town, some
   quests, a vendor, a few fights. Longer is better. It stops by itself
   after 2 hours.
4. A reload keeps the same recording going. A full restart of the game
   starts a new one (the last three are kept).
5. When you are done: tap the round **Stop**, then **Probe**, then
   **Save (reloads)**.
6. Send me `SavedVariables/PocketProbe.lua` again (it still holds part 1's
   answers too) and `SavedVariables/PocketEssentials.lua`.
7. If the dot or the Stop button is ever in the way, or anything feels
   slower with the recorder on, tell me. Stopping the recording puts
   everything back; unticking Pocket Probe on the character-select AddOns
   screen removes it altogether.

On a computer: `scripts/read-probe.sh <PocketProbe.lua> --perf` prints the
report, and `--perf --diff <older file>` compares two recordings.

### 25. Version 0.11.2 and Pocket Probe 0.7.0: the lunch test

**What this is for.** Check the four layout fixes, and let the probe answer
the face-bar questions while you play. Out of a fight first (about five
minutes), then just play. The only thing to do in a fight is one tap on the
round **Fight** button, once. Download: the GitHub pre-release **v0.11.2**,
which holds both zips.

**Install**

1. In `AddOns`, delete the old `PocketProbe` and `PocketEssentials` folders
   (keep `QuestieDB`). Unzip both new zips there.
2. Close the game completely and open it again. **Log into your level 40
   main first** (the first character in after the update takes over the
   old "layout to go back to", which was your main's).
3. The red dot and the round **Stop** show: the recorder started by itself.
   Tap **Stop** for now (the two tests below cannot run while it records).

**The layout fixes (on the main)**

4. Open Pocket Essentials' settings, tab **Controller**. If **Controller
   layout** is Off, switch it On and tap **Reload now**.
5. On the row **Template** tap **Start over**, then tap it again to confirm.
   Tap **Reload now**. (This rebuilds our layout from the new template; any
   changes you made to it in Edit Mode are undone.)
6. Look and tell me: is the XP bar at the very top, in the middle, clear of
   the hints box and the chat? Is the zone name and clock under the map? Do
   the buffs sit below the chat's last lines? Take a screenshot.

**Probe set-up (out of a fight)**

7. Tap **Probe**. On the bottom row tap **Risky** so it says **On**.
8. Tab **Blizzard windows 2**, row **Watch my next fights**: tap **Arm**. It
   reads "Watching, 0 min".

**Wheels on a faded bar (out of a fight, on a character with a pet)**

If your main has no pet, skip to step 13 and do steps 9 to 12 on your
warlock later.

9. Same tab, row "Fade the four bars, then open the pet wheel and a spell
   wheel": tap **Start**. The window closes and big letters say what to do.
10. Open the pet wheel (LB + LT). Is it on screen? Close it.
11. Open a spell wheel (a spell button that opens a wheel). Is it on screen?
    Close it.
12. Tap **Probe**. On the same row tap **Wheel visible** or **Wheel hidden**.
    The bars come back.

**Fade for next fight**

13. Same tab, row "Fade the main bar for your next fight, with nothing to do
    in it": tap **Start**. Big letters: "Main bar will vanish in your next
    fight. Just play."
14. Fight one mob with your main bar as normal. The bar vanishes when the
    fight starts and comes back when it ends.
15. Big letters ask "Did your spells cast while the bar was invisible?" Tap
    **Probe**, then on that row **Yes, they cast** or **No**.

**Just play**

16. Tap **Probe**. At the top of the window tap **Start recording**. Close
    the window.
17. Play as you normally would, as long as you like (15 minutes or more is
    best): quests, a vendor, fights with LT and RT spells and a cooldown or
    two. The watchers count by themselves.
18. **Once, in a fight:** by touch, tap the round amber **Fight** button
    beside Stop. A tick shows when the tests are done. That is all.
19. If you see "Interface action failed because of an AddOn" or a "blocked"
    pop-up at any time, note when.

**Another character (last, it reloads)**

20. Log out and into another character that used its own layout. A chat
    line should say "This character now uses the controller layout. Open the
    settings and tap Reload now to finish." Do that. Does the screen then
    look like your main's?

**Send it back**

21. Open Pocket Essentials' settings, tab **Errors**. Take a screenshot of
    it, even if it is empty.
22. Tap **Stop**, then **Probe**, then **Save (reloads)**.
23. Send me `SavedVariables/PocketProbe.lua`, `SavedVariables/PocketEssentials.lua`
    and the screenshots from the game's `Screenshots` folder (the probe takes
    one for the cooldown sweep and one for the wheels).

To start again from empty later: Probe, tab **Controller and layout**, row
**Clear saved results**, tap **Clear** twice.

On a computer: `scripts/read-probe.sh <PocketProbe.lua> --details --perf`.

### 26. Version 0.12.0: the mockup's setup in game

**What this is for.** The Controller layout now matches the mockup's "Face
bars (one setup)" screen, using the game's own bars. Pocket Probe is not
needed (untick it on the AddOns screen if you like). Download: the GitHub
pre-release **v0.12.0**.

1. In `AddOns`, delete the old `PocketEssentials` folder (keep `QuestieDB`)
   and unzip the new zip. Fully restart the game and log into your main.
2. A chat line says the controller layout was updated (or, on a character
   not on our layout yet, that it now uses it). Open the settings and tap
   **Reload now**. If you started clean (old Pocket Essentials saved file
   deleted) and switch the layout On by hand, you will still see the old
   arrangement after that reload: on the Controller tab tap **Start over**,
   tap it again, then **Reload now**.
3. Look at the screen and take a screenshot. You should see: the map bottom
   middle with its name and the swing timers under it; on the left the LT
   bar with the main bar under it; on the right the RT bar with the LT+RT
   bar under it; your frame with the pet above it on the left, the target on
   the right; the XP bar at the top. Tell me what is in the way.
4. Hold LT, then RT, then both: does the right bar light up each time?
5. Open the pet wheel (LB + LT) and the pet spells wheel (RB + RT). Does
   either land on a bar or a frame?
6. Target something with LB and RB. Do the two targeting pictures sit next
   to the main bar's corner, and does targeting work as before?
7. Fight a few mobs with all four bars. Do your spells cast, and does
   anything say "Interface action blocked" or "failed because of an AddOn"?
8. Settings, tab **Errors**: screenshot it. Send me
   `SavedVariables/PocketEssentials.lua` and the screenshots.

To go back to your own layout: Controller tab, switch Off, **Reload now**.

### 27. Version 0.13.0: our own spell pictures, split like the controller

**What this is for.** The Controller layout now draws your spells itself:
d-pad spells left of the map, face-button spells right of it, in one low
band at the bottom. The game's bars are still there, invisible, and do the
casting. Picture of the plan: the mockup page's "Face bars
(one setup)", Show "0.13.0: split face" (removed on 2026-11-24, see DECISIONS). Download: the GitHub pre-release
**v0.13.0** (both zips; Pocket Probe is unchanged, you don't need it).

1. In `AddOns`, delete the old `PocketEssentials` folder (keep `QuestieDB`)
   and unzip the new one. Fully restart the game and log into your main.
2. A chat line says the controller layout was updated. Open the settings,
   tap **Reload now**.
3. Take a screenshot. You should see: no hint box top left (the quest
   tracker is there now); at the bottom, left of the map, four small
   diamonds of spell pictures with a plus in their corners (your d-pad);
   right of the map, four with four dots (your face buttons); your frame
   beside the left pictures, your target's beside the right ones. Tell me
   what is in the way and what is too small to read.
4. Hold LT, then RT, then both. Does the matching pair of diamonds (one each
   side, tagged LT, RT, LT+RT) go bright while the rest dims?
5. Out of a fight, press a few spells from each bar. Do the right spells
   cast? (Same buttons as before.)
6. Fight a few mobs using all four bars. Do spells cast? Do the pictures
   darken while on cooldown, and grey out when you can't use them? Does
   anything say "Interface action blocked" or "failed because of an AddOn"?
7. Open the pet wheel (LB + LT) and the pet spells wheel (RB + RT). Is the
   wheel drawn on top of the pictures?
8. Tap a spell picture with your finger. Nothing should happen.
9. If the pictures ever vanish and the game's bars come back, the Controller
   card says why: screenshot it.
10. Settings, tab **Errors**: screenshot it. Send me
   `SavedVariables/PocketEssentials.lua` and the screenshots.

Things to watch for (found in review, not fixed yet):
- A wheel or the "new spell" picture opened from a spell button appears
  where the game's hidden button is, which may be on the other grid cell.
- The game's page number shows above the left pictures while you hold the
  page button.
- A warrior's or druid's stance bar set to replace the LT+RT bar sits
  invisible over the top of the map (the pictures still show it right).

To go back to your own layout: Controller tab, switch Off, **Reload now**
(the hint box comes back too).

### 28. Version 0.14.0: one panel a side, the triggers swap it

**What this is for.** In 0.13.0 eight small diamonds were on screen at once
and it was hard to see which ones a trigger lit. Now only two bigger
diamonds sit beside the map, and holding a trigger swaps what they show.
Spec `docs/superpowers/specs/2026-11-23-controller-layout-0.14.0-console.md`.
Download: the GitHub pre-release **v0.14.0** (both zips; Pocket Probe is
unchanged, you don't need it).

1. In `AddOns`, delete the old `PocketEssentials` folder (keep `QuestieDB`)
   and unzip the new one. Fully restart the game and log into your main.
   A chat line says the controller layout was updated: open the settings and
   tap **Reload now**.
2. With Controller layout on, take a screenshot. You should see only two
   diamonds beside the map, bigger than before: your main bar's d-pad
   spells on the left, its face-button spells on the right. Your frame and
   your target's sit further out, past where the outer diamonds will open.
3. Hold LT: the left side opens into two diamonds (LT d-pad on the outside,
   LT face buttons next to the map); the right side dims. Screenshot.
4. Hold RT: the right side opens into two (RT d-pad next to the map, RT face
   buttons on the outside); the left side dims. Screenshot.
5. Hold both: the two diamonds next to the map show the LT+RT bar. Let go:
   back to the main bar.
6. Out of a fight, cast from each state (nothing, LT, RT, both). Does the
   spell that casts match the picture lit at that spot?
7. Fight a few mobs and do the same. Any "Interface action blocked" or
   "failed because of an AddOn"? Do your frame, your target's frame, its
   cast bar or its buffs ever sit on top of the pictures?
8. Settings, tab **Errors**: screenshot it. Send me
   `SavedVariables/PocketEssentials.lua` and the screenshots.

Things to watch for (known, not fixed yet):
- A wheel or the "new spell" picture opened from a spell button appears
  where the game's hidden button is: under the diamond next to the map,
  which is not always where that spell's picture is drawn (LT's d-pad and
  RT's face buttons are drawn on the outside).
- The game's page number shows near the left pictures while you hold the
  page button.

To go back to your own layout: Controller tab, switch Off, **Reload now**.

### 29. Version 0.15.0: polish before the first public post

**What this is for.** A reviewer read every file and the confirmed bugs and
rough edges are fixed, and the Controller tab gets "Spell panel size". Spec
`docs/superpowers/specs/2026-11-24-0.15.0-polish.md`. Download: the GitHub
pre-release **v0.15.0** (both zips; Pocket Probe is unchanged, you don't
need it). Turn the **Debug log** on before you start.

1. In `AddOns`, delete the old `PocketEssentials` folder (keep `QuestieDB`)
   and unzip the new one. Fully restart the game and log in.
2. **Settings, look around:** the scroll tabs show arrows, not "^" and "v";
   General says "Size of all buttons", "Round button colour", "I play with",
   "Move on screen". Open Move on screen and close it: the settings come
   back. Quest icons > Icon key: the page has its title. Screenshot anything
   that wraps onto two lines or looks out of line.
3. **Setup guide** (General > Setup guide > Open): the window says "Setup
   guide"; on the first screen Skip sits at the bottom left; the controls row
   reads "Press it"; the last screen lists the features in the guide's order.
4. **Controller tab:** set **Spell panel size** to 80%, tap Reload now,
   screenshot. Then 120%, Reload now, screenshot: your frame and your
   target's sit just above the panels. Is anything overlapping? Do LT, RT and
   both still swap the panels? Put it back to the size you like.
5. **Cooldowns on the pictures:** use a spell with a long cooldown, walk
   around without casting until it is ready: its picture brightens by itself.
6. **Vendor:** with greys in your bags, buy one food item and let the greys
   sell. The line counts items (a stack of 5 is 5) and only their price.
7. **Chat picker:** check the whisper list on an alt does not show your
   main's names. Whisper yourself from another character if you can.
8. **Bank:** open the bank with Bag sorting on: the Sort tab is gone while it
   is open and comes back after.
9. **Quests:** a quest whose items drop in more than one zone: the icons show
   in the zone you are in. Leave a dungeon: the minimap icons come back.
10. Settings, tab **Errors**: screenshot it. Send me
    `SavedVariables/PocketEssentials.lua` and the screenshots.

Things to watch for (known, not fixed):
- A wheel or the "new spell" picture opened from a spell button appears
  where the game's hidden button is.
- The game's page number sits just above the left panel.
- Pet and possess bar pictures show no cooldown.

### 30. Version 0.16.0: the playing screen's arrangement; Pocket Probe 0.8.0

**What this is for.** The first half of the new playing screen: with the
Controller layout on, the chat, quest list, buffs, map, timers, targeting
pictures, tooltip and PE button move to new spots and nothing should overlap.
The slim bars come in 0.17.0, built on what the probe finds here. Spec
`docs/superpowers/specs/2026-11-24-playing-screen-layout-design.md`. Download:
the GitHub pre-release **v0.16.0** (both zips: Pocket Essentials and
PocketProbe). Turn the **Debug log** on before you start.

1. In `AddOns`, delete the old `PocketEssentials` folder (keep `QuestieDB`)
   and unzip the new one; put the new `PocketProbe` folder in as well. Fully
   restart the game and log in. At this first login the addon should update
   the layout by itself: a chat line says so and it asks for one reload. Tell
   me whether it asked by itself, then reload. Only if it did not ask:
   Controller tab, **Rebuild the layout**, then reload once when it asks.
2. **The arrangement, screenshot it.** Chat at the left edge, tabs in a row
   above the text, no dark box; quest list at the top right; buffs along the
   top; map at the bottom middle with a plain black ring; place name and clock
   under it; three swing timers above it; the PE button in the bottom left
   corner. Screenshot at rest and while holding LT, RT (the left and right
   triggers) and both.
3. **The five collisions** from your 2026-11-24 screenshots: is any piece
   still on top of another? Name each one that is.
4. **Chat:** open the chat and type. Does the dark box stay gone? Do all five
   tabs still switch? Does a long message wrap inside the chat? A pop-up
   whisper window may still show its dark box: that is expected for now.
5. **Controls reminder:** On, then Off. On shows the game's hint box in the
   top left; Off hides it. Does it overlap anything?
6. **Map buttons:** Hidden (the default) shows only the place name and clock;
   Shown adds the magnifier and the calendar. Switch Hidden then Shown: does
   the map jump? Do the buttons work when Shown?
7. **Spell panel size** 100%, then 120% (Reload now each time): do the chat,
   the PE button, the tooltip and your frames stay clear of the panels?
8. **Tooltip:** point at a target and at an item. Is the tooltip above your
   target's frame, and does a tall one reach the quest list?
9. **PE button:** move it with "Move on screen": the first press of an
   arrow should move it one small step from the bottom left corner, not jump.
   Then switch the layout off and on again. Tell me where the button ends up.
10. **Layout off puts everything back.** Switch the layout off. Before you
    reload, look at the chat box, the map's gold ring, the two map buttons and
    the controls reminder: are they back as before? Then reload and look again.
11. **The probe, Fight tests.** Have your pet out and a debuff on your target.
    The Fight button is on the left edge above the chat (not beside the PE
    button) while the layout is on. Tap it once and wait until the word Fight
    on it turns into a tick mark (or the word Done). This also tries the
    game's own buff box for addons on your target; nothing to switch on for
    it, and you see nothing of it. It waits half a second for the game, so the
    tick comes about half a second later than before. Then open the probe's
    window and take a **performance recording** in town, and another in a
    fight.
12. **The probe, the target frame's buffs (last, out of a fight).** Target
    something with a buff, and stay out of a fight until Risky and Auto are
    both off again. In the probe's window tap the Risky button so it reads
    **Risky: On**, then the Auto button so it reads **Auto: On**. Wait until
    the status line says "pass done" (about a minute). This pass also opens
    and closes the chat and the bags and moves or fades the bars for a moment:
    that is expected. It tries once whether the target frame's buff icons can
    stay visible while the rest of the frame fades, and puts it back at once.
    Then tap them back to **Risky: Off** and **Auto: Off**, and tap
    **Save (reloads)**: the risky trials can leave the controller refusing
    some actions until that reload.
13. Settings, tab **Errors**: screenshot it. Send me
    `SavedVariables/PocketEssentials.lua`, `SavedVariables/PocketProbe.lua`
    and the screenshots.

Things to watch for (known, not fixed):
- A pop-up whisper window may still show its dark box.
- A wheel or the "new spell" picture opened from a spell button appears where
  the game's hidden button is.
- With Map buttons Shown, the magnifier's left edge may not take a tap.
- A full row of eleven buffs may reach the quest arrow's top spot.

### 31. Version 0.16.4: clean-up, and the tools for the long test

**First device sitting, 2026-11-25 (0.18.0, a warlock with a Voidwalker):**
free play rather than these numbered steps (one mark, one snapshot). No refused action in any 0.18.0 sitting; Mark and Snapshot wrote to
the log (snapshot 1: 53 pieces, 11 not found, 6 overlaps, before any
arranging). The Part rows still held Off values from 2026-11-24 and hid the
split panels until set to On; the rows are to be removed.
The steps below have not been walked through one by one.

This section is the first part of
one long sitting; later sections (0.17.0, 0.18.0) carry on in the same log.
Wherever a step says **Mark**, tap "Mark a test section" (Settings, Debug log
tab, or the bottom of the Controller tab) and check that chat says the number
given. Wherever it says **Snapshot**, tap "Save a snapshot" in the same place
and wait for "Snapshot N saved to the debug log." Stand still, out of a
fight, with no window open except the settings.

Before you start:

1. Install 0.16.4 only (no probe folder). Settings, Debug log tab: tap
   **Empty**, then switch the Debug log **On**. The line should read
   "1 of 6,000 lines". Switch Catch all errors on. Controller layout on.
   Tap **Save** (it reloads).

Section 1, at rest:

2. **Mark** (chat: "Section 1 marked"). Close the settings and look at the
   right pad's top button (Inspect), with no target: is it a grey button with
   a magnifier, like the other three buttons, and no longer a black square?
   Screenshot. Target something: does the magnifier change?
3. **Snapshot** (chat: "Snapshot 1 saved").

Section 2, the triggers:

4. **Mark** (2). Hold LT alone, let go; hold RT alone, let go; hold both, let
   go. Do the panels swap as before (LT opens two on the left, RT two on the
   right, both show one each side)? They are followed the same way as in
   0.16.3 here.

Section 3, friendly targeting (LB):

5. **Mark** (3). Make sure neither trigger is held. Hold **LB only** and
   screenshot. Expected: the left panel shows the d-pad (four empty squares
   when you are not in a group), the right panel shows X your pet's face (if
   you have a pet out), Y a raid mark, B your target's target (empty if there
   is none), A your own face. Let go.
6. Now hold **LB and RT together** and screenshot. Expected: the two RT
   panels on the right, and four dim squares on the left. This is what the
   earlier screenshot showed.

Section 4, enemy targeting (RB):

7. **Mark** (4). Send your pet at an enemy and target that enemy while it
   fights the pet (its target must be someone other than you; a training
   dummy will not do). Hold **RB only** and screenshot: is your pet's face on
   the B square now?
8. Target your own pet, hold RB: the B square should be empty (the game shows
   nothing there either). Screenshot.

Section 5, the parts:

9. **Mark** (5). Settings, Controller tab: the six rows at the bottom should
   read "Part: ...", all On, and a seventh, "Part: follow the triggers with a
   hook", Off (leave that one for step 12). Switch **Part: map ring and
   buttons** Off; chat
   should say "Part switches count from the next reload." Tap Save (reload).
   Is the map's gold ring back while everything else is as before?
   **Snapshot**. Switch it On again and reload.

Section 6, layout off:

10. **Mark** (6). Switch the Controller layout off (do not reload yet).
    **Snapshot**. Then reload, and **Snapshot** again. Is everything back
    where the game has it?
11. Switch the layout on again and reload.

Section 7, the hook (a second way to follow the triggers, never tried on
the device):

12. **Mark** (7). Settings, Controller tab: switch **Part: follow the
    triggers with a hook** On. Tap Save (reload). Hold LT alone, RT alone,
    then both, a few times each. Do the panels swap exactly as in step 4? Does
    "Interface action failed because of an AddOn" or "The game blocked Pocket
    Essentials" appear? Change target and press B once or twice as well.
    **Snapshot**.
13. Switch the row **Off** again and tap Save (reload), whatever the result,
    so the rest of the test runs the proven way. Say which it was: swapped
    and clean, swapped with a blocked line, or did not swap.

Section 8, a fight:

14. **Mark** (8). Fight two or three enemies, using LT and RT spells and the
    targeting bars. In the fight, tap **Snapshot** once: chat should say it
    is saved when the fight is over, and then say "Snapshot N saved" after
    the fight.
15. Any "Interface action failed because of an AddOn" or "The game blocked
    Pocket Essentials"? Screenshot it at once and say what you did just
    before.

To finish this part:

16. Settings, Debug log tab: note the line count. Tab Errors: screenshot it.
    Tap **Save** (reload). If you are going on to the next section's steps,
    keep playing; the file is sent once, at the very end:
    `SavedVariables/PocketEssentials.lua`, with the screenshots.

Things to watch for (known, not fixed):
- The grey button face is a first guess at the look; say if it reads badly.
- If the log line says the count went down by itself, that is the log making
  room: the start of each session, the marks and the snapshots are kept.

### 32. Version 0.17.0: the slim bars

**First device sitting, 2026-11-25 (0.18.0, a warlock with a Voidwalker):**
free play rather than these numbered steps (one mark, one snapshot). Slim bars On: no errors, the bars followed a 56 second fight (target and
target of target came and went), no stopped bar, no refused action, and
taps where the game's frames were do nothing. Only the first word of a name
shows. Step 18 (the probe's Buffs in a fight) was not done.
The steps below have not been walked through one by one.

This carries on from section 31 in
the same sitting and the same log: Debug log On, Catch all errors on,
Controller layout on, no probe folder (it is only needed for the very last
step). **Mark** and **Snapshot** mean the same two buttons as in section 31.
The marks go on counting; straight after section 31 the first one here is 9.
If your numbers differ, just say which numbers you saw.

**What this is.** A new row at the bottom of the Controller tab, **Slim
bars**, Off until you switch it on. On, the game's own player, pet, target and
target-of-target frames go invisible and five flat bars take their place: you
on the left, your target on the right, your pet and your target's target as
small bars above them, and your target's cast as a thin bar under the target.

**What is not in yet.** The buff and debuff boxes. With Slim bars On you will
not see your target's buffs and debuffs anywhere. Portraits, raid marks and
the elite border are gone too, and so are **combo points** and anything else
your class shows on the game's player or target frame. That is expected.

Section 9, before:

1. **Mark** (9). Controller tab: the row **Slim bars** should be there and
   read Off. Target something and screenshot the screen as it is now (the
   game's own frames). **Snapshot**.

Section 10, switching on:

2. **Mark** (10). Switch **Slim bars** On. Chat should say "Slim bars count
   from the next reload." and the card should ask for a reload. Nothing else
   should change yet. Tap Save (it reloads).
3. After the reload, with no target and no pet: screenshot. Expected: the
   game's player frame at the bottom left is gone. A flat dark bar sits on
   the left, above where the outer spell panel opens: your level and name on
   its left, your health as a number on its right, a thin power bar under the
   health. Nothing on the right side. **Snapshot**.
4. Tap the spot where the game's player frame used to be (bottom left,
   below and left of the new bar). Expected: nothing happens. Tell me if it
   targets you or opens a menu.
5. Point at a character and at an item in your bag. Is the tooltip in the
   bottom right corner now? Does it cover any part of a bar?

Section 11, the pet:

6. **Mark** (11). Call your pet. A small bar with its name should appear
   above the left end of your bar. Screenshot. Dismiss the pet: the small bar
   should go. Call it again.

Section 12, the target and its target:

7. **Mark** (12). Target a friendly character: a bar on the right, the mirror
   of yours, green, with its level, name and health number. Screenshot.
   Target an enemy: red. Screenshot. Clear your target: the bar goes.
8. Send your pet at an enemy and target that enemy. A small bar above the
   right end of the target bar should show who the enemy is attacking (your
   pet's name). With all four bars showing: screenshot at rest, then holding
   LT, RT and both, and **Snapshot**. Does a spell panel or anything else
   touch a bar?

Section 13, a cast:

9. **Mark** (13). The easy way first: target **yourself** and use your
   hearthstone (or any spell with a cast time). A thin yellow bar should
   appear under the target bar, fill from left to right with the spell's name
   on it, and go when the cast is done. Screenshot it half way. Start again
   and step forward to cancel: the bar should go at once.
10. Then find an enemy that casts spells, target it and fight it. Does the
    bar show its casts? If you can interrupt one, does the bar go at that
    moment? Screenshot one cast.

Section 14, a fight:

11. **Mark** (14). Fight two or three enemies with your pet. While fighting,
    look at each bar: does your health move, and its number? Your power? The
    target's health and name? The pet's bar? Does the small bar on the right
    switch between you and your pet as the enemy changes its mind? Screenshot
    in the middle of a fight. Tap **Snapshot** once in a fight (it is saved
    when the fight ends).
12. Tell me about any bar that was empty, stuck or blank **during** the fight
    but right again afterwards: that is the thing only your device can show.
13. Did one of the game's own frames come back into view at any time, in or
    after a fight? Screenshot it.
14. Any "Interface action failed because of an AddOn" or "The game blocked
    Pocket Essentials", or a button or targeting that stopped answering?
    Screenshot it at once and say what you did just before.

Section 15, the panel size:

15. **Mark** (15). Spell panel size 120%, Save (reload). Screenshot at rest
    and holding LT and RT. The bars should be exactly where they were, and
    the bigger panels should stop just under them. **Snapshot**. Put the size
    back to yours and reload.

Section 16, layout off:

16. **Mark** (16). Out of a fight, switch the Controller layout off (do not
    reload yet). The game's four frames should be back at once and the five
    bars gone. **Snapshot**. Reload, **Snapshot** again. Switch the layout on
    again and reload: are the bars back?

Section 17, switching off again:

17. **Mark** (17). Switch **Slim bars** Off and Save (reload). Expected:
    everything as it was in step 1: the game's frames, and the tooltip above
    the target of target again. Tap the game's player frame: it should target
    you again. **Snapshot**.

Last, for the boxes that are still to come:

18. With Slim bars still Off, do steps 11 and 12 of section 30 (the probe's
    Fight tests with your pet out and a debuff on your target, then the Risky
    pass). That needs the `PocketProbe` folder and a full restart of the
    game, so keep it for the very end of the sitting.
19. Settings, Debug log tab: note the line count. Tab Errors: screenshot it.
    Tap **Save** (reload). Send `SavedVariables/PocketEssentials.lua` (and
    `PocketProbe.lua` after step 18) with the screenshots.

Things to watch for (known, not fixed):
- No buff or debuff boxes yet, so nothing shows your target's debuffs while
  Slim bars is On.
- The small bar on the right may be a moment behind when the enemy attacks
  someone who is neither you nor your pet.
- A channelled spell fills the cast bar up; the game's own empties it.
- An open spell wheel covers the inner end of a bar while it is open, and a
  very tall tooltip reaches the right end of the target bar.
- The right-click menus of the game's player, pet and target frames cannot be
  reached while Slim bars is On.
- In Edit Mode the game's four frames are invisible too while Slim bars is
  On.
- The bars' black outline is a very thin line; say if it looks uneven.

Things to look at and tell me about (nobody could check these off the
device):
- **A grey bar with a "?"** where the health number should be means that bar
  stopped getting values from the game. Say which bar and when (in a fight?).
- **Your own cast bar.** Cast something yourself with Slim bars On. If your
  cast bar does not appear at all, the game has it attached to your player
  frame (Edit Mode, cast bar, "Lock to player frame"), which is invisible
  now. Say whether you saw it.
- **A tap just above the target bar** (with a target that has buffs or
  debuffs): does a tooltip pop up from nowhere? The game's invisible buff
  icons sit there, outside the patch that swallows taps.
- **Do your health and power bars move as smoothly as the game's own did,**
  or in visible jumps?
- **Does the cast bar fill smoothly** or in steps?
- **The tap guards:** in the snapshots from steps 3 and 8, the lines "tap
  guard, player frame" and the other three give their place. Tap around the
  edges of where the game's frames used to be: is there a spot that still
  targets you or opens a menu?

### 33. Version 0.18.0: arrange it yourself

**First device sitting, 2026-11-25 (0.18.0, a warlock with a Voidwalker):**
free play rather than these numbered steps (one mark, one snapshot). Arrange it yourself On: "working great". Live pieces and Edit Mode pieces
(map, buffs) moved; every Apply logged 0 overlaps and exact mirrors, and the
offsets were back after each reload. Arrange: spell wheels stayed Off, so
the two wheel buttons could not be moved.
The steps below have not been walked through one by one.

This is a first version made
without you: say what you would change. It carries on from section 32 in the
same sitting and the same log: Debug log On, Catch all errors on, Controller
layout on. **Mark** and **Snapshot** are the same two buttons as before. The
marks go on counting; straight after section 32 the first one here is 18. If
your numbers differ, just say which numbers you saw.

**What this is.** Three new rows at the bottom of the Controller tab:
**Arrange it yourself** (Off), **Arrange: spell wheels** (Off) and **Arrange
the screen** with a button **Arrange**. The button opens a small window: pick
a piece with **Previous piece** / **Next piece**, move it with **Up, Down,
Left, Right**. Some pieces move as you press. Others (the game places them
itself) only move after **Apply** and a reload; the window says which.

Do sections 18 to 21 with **Slim bars Off**, so the game's own frames show.

Section 18, before, and switching on:

1. **Mark** (18). **Snapshot**. Tap **Arrange** while the row above it still
   reads Off: chat should say "Switch on Arrange it yourself first, then
   reload." and no window opens.
2. Switch **Arrange it yourself** On. Chat should say "Arrange it yourself
   counts from the next reload." and the card should ask for a reload.
   Nothing on the screen should move. Tap Save (it reloads).
3. After the reload: is everything exactly where it was? **Snapshot**.

Section 19, a piece that moves at once, and a mirrored pair:

4. **Mark** (19). Out of a fight, tap **Arrange**. The settings go away and a
   small window appears, top left, titled "Arrange: Map", with a yellow
   outline around the map. Screenshot. Can you read it? Is it too big?
5. Tap **Next piece** until the title reads "Arrange: Inner spell panel,
   left". The window should say "Moves as you press." and "Twins are an exact
   mirror.", with a yellow outline on the left panel and a thinner one on the
   right panel.
6. Tap **Up** three times, then **Left** three times. Expected: the left
   panel moves up and out a little each tap, and the **right panel moves up
   and out the same amount, as its mirror**. The window reads "Moved 6 left,
   6 up." Screenshot. Does the pair look perfectly even to you?
7. Tap **Step: small (2)** (it becomes "Step: big (10)") and **Up** once: a
   bigger jump. Hold LT, then RT: do the panels that open sit right against
   the moved ones? Screenshot each.
8. Tap **Twins: mirrored** (it becomes "Twins: free") and **Down** twice: now
   only the left panel moves, and the window says "NOT a mirror of its
   twin." Screenshot. Tap **Twins: free** again: the right panel should jump
   to the mirror of the left one, and the warning goes.
9. Now with the controller: d-pad to **Right** and press A a few times, then
   d-pad to **Reset** and press A. Both panels should be back where they
   started. Did the d-pad reach every button? Press B: the window closes and
   the settings come back. **Snapshot**.
10. Cast a spell from a moved panel before and after step 9, and tap a
    picture: does it still behave as before (a tap does nothing)?

Section 20, the centre line and an Edit Mode piece:

11. **Mark** (20). **Arrange**, pick **Map** (step small). Tap **Left**
    once. Expected: the window says "Moved 4 left. On the centre line." (the
    map sits a little right of the middle by default, and the first step
    toward the middle lands it exactly there), and "Waiting for Apply: Map."
    The yellow outline moved; **the map itself did not**. That is right: the
    game places the map.
12. Pick **Chat**, step big, tap **Down** four times. Expected: the window
    names what the chat would now cover ("Overlaps: ...") and those pieces
    get a red outline. Screenshot. It only warns.
13. Tap **Up** twice, so the chat is 20 lower than it was. Tap **Apply**.
    Expected: the window closes, chat says "Arrangement written...", and the
    settings ask for a reload once. Tap Save (it reloads).
14. After the reload: is the map in the exact middle now, and the chat a
    little lower? Screenshot and **Snapshot**. Did the map's black border and
    its place-name strip come along?

Section 21, the game's frames as a pair:

15. **Mark** (21). **Arrange**, pick **Player and pet frames**. Tap **Up**
    twice (step big). The outlines of both sides should rise together. Tap
    **Apply**, Save. After the reload: did your frame and the target's frame
    both move up by the same amount? Target something. Screenshot,
    **Snapshot**.

Section 22, the spell wheels:

16. **Mark** (22). First open both wheels (LB+LT, RB+RT) and screenshot where
    they open now. Then switch **Arrange: spell wheels** On (no reload).
    **Arrange**, pick **Spell wheels and their buttons** (the last piece).
    Tap **Left**: the window should say it only moves up and down. Step big,
    tap **Up** three times: the two round buttons and the prompts under them
    should rise at once.
17. Close the window. Open both wheels again: do they open higher, on their
    buttons, clear of the swing timers and the map? Screenshot each.
    **Snapshot**. Any "Interface action failed" or a wheel that will not
    open? Screenshot at once and say what you did just before.

Section 23, with the slim bars:

18. **Mark** (23). Switch **Slim bars** On, Save. **Arrange**: the list should
    now have "Slim bars, you and pet" and "Slim bars, target", and no longer
    the game's frames. Pick one, tap **Up** and **Left** a few times: both
    sides should move as mirrors, the pet bar and cast bar with them.
    Screenshot with a target and your pet out. **Snapshot**.

Section 24, a fight:

19. **Mark** (24). Open **Arrange**, pick any spell panel, tap **Up** once,
    and pull an enemy with the window open. Expected: the window closes at
    once, chat says "Arrange closed for the fight. Your moves are kept." In
    the fight, try **Arrange**: it should refuse. After the fight open it
    again: the piece is where you left it. Any blocked action? Screenshot.

Section 25, the resets and Off:

20. **Mark** (25). **Arrange**, pick a spell panel, tap **Reset**: it and
    its twin go back at once. Then tap **Reset all**: the button should read
    "Tap again"; tap it. Every piece that moves at once is back; the window
    says which pieces wait for Apply. Tap **Apply**, Save. After the reload:
    is everything back where 0.17.0 had it? **Snapshot**.
21. Move one spell panel up again and Apply the map 10 to the left (so there
    is something saved), reload. Then switch **Arrange it yourself** Off and
    Save. After the reload: everything should be exactly at its built-in
    spot again, the map too. **Snapshot**. Switch it On and Save again: your
    two moves should be back. **Snapshot**. Leave it however you like.
22. Settings, Debug log tab: note the line count. Tab Errors: screenshot it.
    Tap **Save** (reload). Send `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots.

What I most want to hear:
- Are the pieces the right ones, or do you want them split (the pet bar on
  its own) or more of them?
- Are steps of 2 and 10 right? Is the pull to the centre line (6) helpful or
  in the way?
- Is moving the outline first and the piece after a reload bearable for the
  map and chat?
- Is the window in the way?

Things to look at while you are there:
- **The map and the swing timers start 4 to the right of the centre line**
  (that is the built-in layout). So the very first tap **Left** on either
  jumps 4, not 2, and lands on the centre. That is the pull to the centre,
  not a fault. With **Map buttons** set to Shown, the centred map's
  place-name strip then reaches about 4 into the inner left spell panel and
  the overlap warning shows: say whether you would rather have the map
  centred or the strip clear.
- **The stance bar and the possess bar** (a warrior's or druid's stances, a
  mind-controlled creature) sit on the same anchor as the main bar, so they
  move with **Inner spell panel, left**, not with the spell wheels. If you
  have a character with stances, look where its stance pictures are after
  moving that panel.
- **A wheel that is open while you move the spell wheels piece stays where
  it opened** until you close it and open it again.
- If **Apply** ever says "NOT written", the window stays open and nothing
  changed in the game: screenshot it and the Errors tab.
- With **Part: spell pictures** Off the four spell panels are not in the
  list (nothing is drawn there); the window says so.

Things to watch for (known, not fixed):
- The yellow outline is the planned spot, not a measurement: the quest list
  and tooltip are drawn at a standard size.
- One tap is one step; holding does not repeat.
- The pieces that need Apply are shared by all your characters; the ones
  that move at once are per character.
- The spell wheels move only as a pair, and only up and down.

### 34. Version 0.19.0: the square map

Reported working by the owner on 2026-11-25 ("looked so nice"; the map is
square and sits low). The numbered steps below were not run. Made while you
were away, from the look you
picked on the mockup (the square, bigger map): say what you would change.
Same setup as before: Debug log On, Catch all errors on, Controller layout
on, and your own arrangement and Slim bars as you left them. **Mark** and
**Snapshot** are the same two buttons at the bottom of the Controller tab.
The marks go on counting from wherever you are; the numbers below assume the
first one here is 26. If yours differ, just say which numbers you saw.

**What this is.** One new row on the Controller tab, under Slim bars: **Map
look**, with **Round** (today's map) and **Square, bigger**. Square makes the
map square and bigger, with the place name, the clock and your coordinates
inside it, and no strip underneath.

Section 26, Round: nothing changed.

1. Install the build and log in. **Mark** (26). **Snapshot**. The row **Map
   look** should read **Round**. Is the screen exactly as 0.18.0 left it: the
   round map, the strip with the place name and clock under it, your pieces
   where you put them? Screenshot.

Section 27, Square.

2. **Mark** (27). Tap **Square, bigger**. Expected at once: the map turns
   square (still small), the strip under it goes, and the card asks for a
   reload. Screenshot this in-between look. Tap Save (it reloads).
3. After the reload: the map should be a square about as wide as two spell
   panels are tall, sitting at the bottom middle between the two inner spell
   panels, with a thin black edge and a small gap to the screen's bottom.
   **Snapshot**, and a screenshot standing outdoors. Look for:
   - Is the map really square, or round with a square edge around it?
   - Are the corners filled with ground, or empty?
   - Place name at the top middle, clock bottom right, coordinates bottom
     left: can you read all three? Is any of them cut off or missing?
   - Do the two inner spell panels, the LB and RB pictures and the "LB + LT"
     / "RB + RT" prompts sit clear of the map? Does anything touch it?
   - The swing timers (make one show, or set a timer row to Always): are
     they just over the map?
4. Look at the small pieces on the map: the sun or moon mark, the mail mark
   if you have mail, anything else. Where do they sit now? Screenshot. They
   were not moved in this version; say what you want done with each.
5. Track a quest with spots nearby (Quest icons on). Screenshot. Do icons
   show in the map's corners? Does a far hand-in spot sit on the square's
   edge, not on a circle inside it?
6. Walk into an inn or a building. Screenshot. Does the place name change
   to the building's? Is the map still square indoors?
7. Walk across a zone border and wait a minute. Do the place name, its
   colour and the clock keep up? Do the coordinates change as you walk?
8. A fight: pull something. Does the map stay square through the fight and
   after it? Any "Interface action failed" or a controller button that does
   nothing? Screenshot at once and say what you did just before.
9. Open both spell wheels (LB+LT, RB+RT) with the square map. Screenshot
   each. Do they open over the map or the timers? (They did over the round
   map too; say whether it is worse.)
10. Open the world map and close it again; open and close Edit Mode once
    (Escape, Edit Mode, then leave it without changing anything). Is the map
    still square, at the same low spot, the strip still gone? If the map
    jumps up for a moment and comes back, say so. **Snapshot**.
11. The row **Map buttons** should read "Map buttons: Round map only". Tap
    it: nothing should appear on the screen.

Section 28, back to Round.

12. **Mark** (28). Tap **Round**. Expected at once: the map is round again
    (still big, and sitting higher, until the reload), the strip is back, the
    words inside the map are gone. Screenshot. Tap Save (it reloads).
13. After the reload: is everything exactly as in step 1? **Snapshot**.
    Leave the row however you like.
14. Settings, Errors tab: screenshot it. Tap **Save** (reload). Send
    `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots.

What I most want to hear:
- Is the size right, and the spot?
- Are the three texts the right ones, in the right corners, big enough?
- Which of the small pieces on the map should stay, move or go?
- Do you miss tapping the place name to open the world map?

Things to look at while you are there:
- **If the map stays round** after step 3 (bigger, with a black round
  border), the game did not take the square shape. The card then says "The
  square map is not possible on this game version". Screenshot it; that is
  the answer I need.
- **If the map sits about 50 higher than the bottom edge,** with an empty
  gap under it, the game did not let the addon lower it. Screenshot and
  **Snapshot**: the snapshot's lines "map's edge" and "round map" say by how
  much.
- **The coordinates:** with the game's own "coordinates on the minimap"
  option on, the text bottom left is the game's (plain, no outline); with it
  off, the addon's (outlined). If you see none at all, say which way your
  option is set.
- **The card says "With the square map ... pairs of pieces overlap"** only
  when pieces really overlap in the plan. With your saved arrangement it
  should not say it.

Things to watch for (known, not fixed):
- The day and night mark and the mail mark sit where the game puts them for
  a round map; the day and night mark may poke a little over the square's
  top right corner.
- The zoom buttons, if they show when you touch the map, sit inside the
  bottom right corner, near the clock.
- A tap on the place name (world map) and on the clock (the game's clock
  window) is not there with the square map.
- The spell wheels still open over the map and the timers.

### 35. Version 0.20.0: whole names, your arrangement built in, fewer rows

Reported working by the owner on 2026-11-25 (whole names work; the saved
file shows no new refused action). The numbered steps below were not run, so
there is no before and after pair for "nothing moved at the first login".
Made while you were away, from what you asked
for after the first sitting of 0.18.0. This build also has 0.19.0's square
map, so section 34 can be done in the same sitting, before or after this
one. Same setup as before: Debug log On, Catch all errors on, Controller
layout on. **Before you install it, do not change any row:** the first login
is the test. The marks go on counting; the numbers below assume the first
one here is 29.

**What should happen at the first login, by how your switches are set.**
Yours are Slim bars On and Arrange it yourself On, so the first line is the
one for you.

- **Arrange it yourself On (you):** nothing moves. Every piece is exactly
  where it was in 0.18.0 and 0.19.0. No reload is asked for and chat says
  nothing about the layout. In the Arrange window every piece you had moved
  reads "At its built-in spot", except the map ("Moved 2 down", as you left
  it).
- **Arrange it yourself Off:** the pieces go to your arrangement of
  2026-11-25. The spell panels, the LB and RB pictures and the slim bars at
  once; the buffs and debuffs 4 higher after one reload, which the card asks
  for (chat: "The controller layout has a new built-in arrangement").
- **Another character of yours, Arrange it yourself On:** its pieces stay
  where that character had them, if it moved at least one of them. A
  character that never moved anything gets your arrangement at once.
- **Either way:** the split spell panels are there even if a "Part" row was
  left Off, and the spell wheels are where they were.

Section 29, the first login: does anything move?

1. Before installing, take a screenshot of the screen as it is now, standing
   still with a target picked.
2. Install the build and log in on the same character. **Mark** (29).
   **Snapshot**. Take the same screenshot. Did anything move, even a little?
   The spell panels, the LB and RB pictures, the two slim bars, the buffs
   top right? Did the card ask for a reload, or chat say anything about the
   layout? (It should not.)
3. Settings, Controller tab. Screenshot the rows. Gone: the seven "Part:
   ..." rows and "Arrange: spell wheels". New: **Names on the bars** under
   Slim bars.

Section 30, names.

4. **Mark** (30). Look at your own bar: does it read your whole name
   ("Forgot Shards")? Screenshot.
5. Target another player, then a creature, then a player with a long name if
   you can find one. Screenshot each. Whole names for players? Plain names
   for creatures? Is a long name cut with "..." before it reaches the health
   number? With a pet out, look at the pet bar and, with a target that
   targets you, the small bar over the target bar.
6. Tap **First name** on the row. The bars should change at once, no reload.
   Tap **Whole name** again. Screenshot both.
7. A fight: pull something. Do the names stay as they were through it? Any
   "Interface action failed" or a controller button that does nothing?
   Screenshot at once and say what you did just before.

Section 31, the Arrange window.

8. **Mark** (31). Open **Arrange the screen**. Step through the pieces with
   Next piece. Does each piece you had moved read "At its built-in spot"?
   (The map: "Moved 2 down".) Do all pairs read "Twins are an exact mirror"?
9. Find **Spell wheels and their buttons** in the list (the last piece). It
   should read "Up and down only. Both sides move together." Tap Up a few
   times: do both round buttons and both "LB + LT" / "RB + RT" prompts rise
   together, at once? Left and Right should do nothing.
10. Close the window. Open the left wheel (LB+LT) and the right one (RB+RT).
    Screenshot each. Do the wheels open around the buttons where they are
    now, or where the buttons were before? This is the part that has never
    been tried on a device.
11. Back in the Arrange window, pick the wheels and tap **Reset**. They
    should go back at once. Then pick the LB targeting picture, tap Up once,
    then **Reset**: it should return to where you had it, not to the old spot
    out by the prompts.
12. **Snapshot**.

Section 32, the square map with your arrangement (if you use it).

13. **Mark** (32). Set **Map look** to **Square, bigger** and reload when
    asked (or leave it if it already is). The card should **not** say "With
    the square map ... pairs of pieces overlap" any more. Do the LB and RB
    pictures sit just beside the square map, not on it? Screenshot.

Section 33, optional: the other way round.

14. Only if you are curious, and you can skip it. **Mark** (33). Switch
    **Arrange it yourself** Off and reload. The screen should look the same
    as with it On (your arrangement is the built-in one now), except the
    map, which goes back up by the 2 you had moved it, if that ever showed.
    Switch it On again and reload.
15. Settings, Errors tab: screenshot it. Tap **Save** (reload). Send
    `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots.

What I most want to hear:
- Did anything move at the first login? If so, which piece and about how
  far.
- Are the names right: whole for you and other players, cut cleanly when
  long?
- Do the spell wheels open where their buttons are after you move them?

Things to look at while you are there:
- **If your bar still reads only "Forgot",** the game gave the addon no
  second name: send the saved file and say so.
- **Target a creature, a pet and another player.** Each bar should read
  what the game's own frame would. If a name has something odd after it (a
  server's name, a stray word), screenshot it.
- **A second character:** log in on one. Nothing of the layout should move
  there either, and no reload should be asked for.

Things to watch for (known, not fixed):
- At Spell panel size 110% and 120% your arrangement does not fit: the
  panels reach a little under the bottom edge and into the LB and RB
  pictures, and the card says "2 pairs of pieces overlap". 100% and smaller
  fit.
- If the spell pictures are ever off (the card says why), the game's own
  bars show at full size and the upper one on each side touches the LB or RB
  picture.
- Buffs and debuffs on the target are still not shown with Slim bars On.

### 36. Version 0.21.0: Quick slots, the mount square

Reported working by the owner on 2026-11-26 ("this version is working great,
including the mount button"), so a tap from an addon may summon the mount on
this client. The numbered steps below were not run. The saved file of
2026-11-27 (a second character, a new mage, and 49 fights, with the mount
called on the warlock) shows no refused action dated after 2026-11-24, and
the new mage took the built-in arrangement with no layout write. This is the build for getting on your mount
without a spell slot: one square in the window the round PE button opens.
It also has 0.19.0 and 0.20.0 in it, so sections 34 and 35 can be done in
the same sitting. Same setup as before: Debug log On, Catch all errors on.
**Chat picker must be On** (the square lives in its window). The marks go on
counting; the numbers below assume the first one here is 34.

**The one thing nobody knows yet:** whether the game lets an addon's tap
call your mount at all. Step 3 answers it. If nothing happens there, or the
game says "Interface action failed" or shows a "blocked" pop-up, stop,
screenshot it, switch **Quick slots** Off, and send the files (step 13).
Nothing else is affected by that.

Section 34, switching it on.

1. Settings, Chat tab. Screenshot the rows. New: **Quick slots** (Off) and
   **Mount** (while Quick slots is Off it reads "Turn Quick slots on").
2. **Mark** (34). Tap **On** on Quick slots. The Mount row should now read
   "First favourite", with the name of one of your mounts in small letters
   under it (with no mount it reads "No mount yet"). Screenshot. Close the settings and tap the
   round PE button. Under the chat buttons and the whisper names there
   should be a line "Quick slots" with one square showing your mount's
   picture and its name beside it. Screenshot. Is the square easy to hit
   with a thumb?

Section 35, getting on and off.

3. **Mark** (35). Stand outdoors, out of a fight. Tap PE, tap the square. You should get on
   your mount and the window should close. Did it work? Was there any
   message in chat or in red on the screen?
4. Tap PE again. The square should have a gold edge and read "Get off".
   Screenshot. Tap it: you should get off and the window should close.
5. Do steps 3 and 4 once more with the controller only: open the window,
   move with the d-pad down past the chat buttons to the square (it gets the
   blue outline), press A. Can you reach it? Does A get you on and off?
6. After getting on and off, cast a spell or two and use a controller
   button or two. Does everything still work as before? (This is the check
   for "anything that stops spells casting".)

Section 36, a fight and indoors.

7. **Mark** (36). Pull something. During the fight tap PE: the square
   should be greyed. Tap it: nothing should happen except the line beside
   it reading "Not in a fight", and the window should stay open.
   Screenshot.
8. Open the window before a fight, leave it open, and get into the fight.
   The square will still look normal (nothing redraws it until it is
   tapped). Tap it: it should grey and read "Not in a fight", and you should
   not get on.
9. Go indoors (an inn or a cave). Tap PE: is the picture greyed? (It should
   be if the game tells the addon the mount cannot be used there; that is
   not known yet.) Screenshot. Tap it anyway: the window closes and the game
   should say why you cannot mount, in its own red text. Screenshot what it
   says.

Section 37, picking the mount (skip if you own only one).

10. **Mark** (37). Settings, Chat tab, row **Mount**. Tap + a few times: it
    should step through the mounts this character owns, one by one, with "2
    of 5" and the like under the name, and come back round to "First
    favourite". Tap - to go the other way. Screenshot one of them.
11. Leave it on a mount that is not your favourite. Tap PE: the square
    should show that mount's picture and name. Tap it: do you get on that
    one?
12. If you have another character with mounts: log in on it. Its Mount row
    should read "First favourite" again (each character has its own choice).

13. Settings, Errors tab: screenshot it. Tap **Save** (reload). Send
    `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots.

What I most want to hear:
- Did the tap get you on the mount, and off again? This has never been
  tried on a device.
- Any "Interface action failed", a "blocked" pop-up, or a controller button
  that does nothing afterwards?
- Is two taps (PE, then the square) quick enough, or do you want it one
  press away? A controller button for it and a square on the playing screen
  were both left out of this build on purpose.

Things to look at while you are there:
- **Which mount "First favourite" picks.** Star a mount in the Collections
  menu and open the window again: does the square show that one?
- **A mount you cannot use** (too low a riding skill, the wrong zone): is
  its picture greyed?
- **Switching the row Off**, then tapping PE: the line
  and the square should be gone and the window as it was in 0.20.0.
- **Chat picker Off:** the row should read "Quick slots: Needs Chat picker",
  and a tap on PE opens the settings as before.

Things to watch for (known, not fixed):
- The square is not redrawn while the window stays open, so it does not
  grey by itself when a fight starts or brighten when you get on some other
  way. It is right again the next time the window opens.
- With "Chat picker size" small, a long mount name beside the square may be
  cut at the window's edge.
- The setup guide does not show the two new rows; they are in the settings.

### 37. Version 0.22.0: the parked batch, every row Off until you turn it on

Not yet tested on a device. This is one build with eleven new rows and one
choice row, all Off. Installing it should change nothing you can see. Then
you turn rows on and check them one at a time. If something misbehaves, you
can find which row did it by turning rows Off again. It has 0.19.0 to 0.21.0
in it too. Same setup as before: Controller layout On, **Slim bars On**,
**Arrange it yourself On**, **Map look: Square, bigger**, Chat picker On with
**Quick slots On** (the mount square). The marks go on counting; the numbers
below assume the first one here is 38, and one number is used for each
section below. The game's own timers (the Cooldown
Manager) must be switched on in the game's settings for the timers check; the
addon never switches them on or off.

**What this is.** At the bottom of the Controller tab there is a new heading
**0.22.0**. Under it: a line **Everything in 0.22.0** with **Turn all on** and
**Turn all off**, then one row for each item, in this order:

1. Empty slots, clean
2. Menu arrows, always
3. D-pad moves by direction
4. Map name strip, tidy
5. Bigger direction marks (0.23.0: now "Round and square pictures")
6. Target menu above the tooltip (reload)
7. Arrange: cast bar and focus frame (reload)
8. Place the game's timers (reload), and under it **Buff timer bars**
9. A layout for each character (reload)
10. Large spell panels, whole (reload)
11. Mount square, live

"(reload)" means it counts from the next reload; the others work at once.

Section 38, every row Off: nothing should change.

1. Before installing, take a screenshot of the playing screen standing still
   with a target picked, and another with the PE window open.
2. Install the build and log in. **Mark** (38). Take the same screenshots.
   Did anything move or look different, even a little? (It should not.)
3. Settings, Controller tab, scroll to the bottom. Screenshot the heading
   **0.22.0** and its rows. Every row should read **Off**. The timers row
   may read "needs Slim bars" if Slim bars is Off. Does the heading look
   right (a small gold title, with a little space above it)?

Section 39, set up the log, then turn everything on.

4. Settings, Debug log tab: switch **Debug log** On, and **Catch all errors**
   On. Back on the Controller tab, tap **Snapshot**. Right after the line
   that says the Debug log was switched on, the log has one that starts
   `batch: 0.22.0 rows:` with every row `off`.
5. **Mark** (39). Tap **Turn all on**. Every row should read **On** at once.
   Several rows ask for a reload; tap Save (it reloads).
6. After that reload the game makes this character's own layout (row 9),
   chat says so once, and it asks for **one more reload**: open the settings
   and tap **Reload now**. This second reload is expected. After it: **Mark**
   (40). Screenshot the whole playing screen. The line at login in the log
   should now say every row `on`. Do not worry yet if something looks
   different; the checks below say what to look for.

Section 40, one check for each row, in the order of the rows. Take a
screenshot for each. If a check is wrong, say its number and what you saw.

7. **Empty slots, clean.** Look at the spell panels: any slot with no spell
   (the top button of the right group, or most of a new character's panels).
   It should show only a thin faint outline, the same at rest, with a
   trigger held (LT and RT) and with a targeting bar showing. Wrong: a grey
   box, a striped smear, a glow, a number or a dark shade on an empty slot.
   (We do not yet know what the old smear was. The log says why each empty
   slot is empty, under "empty slots".)
8. **Menu arrows, always.** Open a long list: Settings, Controller tab.
   Without touching the screen, do you see the small scroll arrows at the
   side of the list? Wrong: no arrows on a long list; arrows on a list that
   fits in its window.
9. **D-pad moves by direction.** Open **Arrange the screen** and press the
   D-pad Left, Right, Up and Down. The highlight should go to the nearest
   button in that direction, and stay where it is when there is none. Wrong:
   it walks round all the buttons in order ("circling"), or jumps across the
   window. Try the settings window too: its tabs keep their own way. Then
   open the Chat picker and try to page through its text with the D-pad:
   with this row On, the parts that hold only text may no longer page. Say
   if they do not.
10. **Map name strip, tidy.** Go where the place name is long (the one that was cut as "Powderfuse
    Po", for instance). The whole name should show, cut with "..."
    only when it is wider than the map. The sun or moon mark should sit in
    the map's top right corner, not over the name. Look at the map's left
    edge: is the small "?" still there? We could not find what it is, so it
    was left alone; say whether you see it.
11. **Bigger direction marks.** (0.23.0 replaces this with round and
    square pictures: see TESTING 38.) Look at a D-pad panel and a face button panel.
    Can you tell the two apart at a glance? The D-pad mark should be a cross
    of squares; the face buttons four separate dots; the part you are
    holding should be gold. Both sit on a dark square. They are squares, not
    round, because no round picture was found for this client. Is the mark
    big enough, and does it hide the spell picture too much?
12. **Target menu above the tooltip.** Needs Slim bars On. Pick a creature,
    then a player. Press Inspect (the game's target menu: Interact With
    Target, Set Focus, Edit Mode). It should open on the right, above the
    tooltip and the little target of target bar, not over them. Wrong: it
    still covers the tooltip, or the target bar moved. Tap the world in the
    right side of the screen about where the tooltip used to be: the lift
    moves a tap guard up with it, so a spot there may take a tap and do
    nothing. Say if that gets in your way. A player's menu is longer: does
    it still fit?
13. **Arrange: cast bar and focus frame.** Cast a spell with a cast time: the
    bar must not have jumped from where it was before (compare with your
    screenshot from step 2). Open **Arrange the screen** and step through the
    pieces: **Your cast bar** and **Focus frame** should be there. Set a focus
    (Set Focus in the target menu). Does the focus frame's box look right?
    (Its size comes from the game's files and may be bigger than the box
    Edit Mode shows.) With row 6 On too, the invisible target frame is lifted
    over the bottom edge of the focus frame (a strip about 14 high): try
    tapping the focus frame's lowest part, and say if a tap there does
    nothing.
14. **Place the game's timers.** Needs Slim bars On and the game's own timers
    switched on. Expected, with **Buff timer bars: Left, by your name**:
    - Large timer icons in the bottom left corner, under your slim bar, up
      to six in a row, the small ones below them.
    - The timer bars above your slim bars on the left, growing upward, at
      the standard width (the game's own default is wider, which is what the
      old screenshot showed); three fit, and the chat ends higher.
      (0.23.0 changes this: the chat keeps its normal height and the spots
      are new; see TESTING 38.)
    - The tracked buff icons in a row beside the bars.
    - The round PE button to the left of your slim bars, not hugging the
      screen's edge. If you had moved it, it is put at the new spot once,
      and you can move it again. When this row goes Off again, the spot you
      had moved it to comes back (unless you moved it again meanwhile).
    Wrong: any of them over the map, over the spell panels or over each
    other. Then tap **Buff timer bars: Right, by the target**, reload, and
    check the bars now stand above the target bar. Put it back to Left.
    At Spell panel size 110% or 120% the timer icon rows shift left, which
    is expected. Screenshot all of it.
15. **A layout for each character.** After the first reload of step 5 chat
    should say once that Pocket Essentials uses its own screen layout for
    this character, and the Controller tab should say it too (this row needs
    two reloads to settle, see step 6). Open Edit Mode (Escape, Edit
    Mode): the layout list should hold one named like "Forgot Shards -PE".
    Your own layouts must not have changed. Leave Edit Mode without
    changing anything. Everything on screen should look the same as before
    (it is built from the built-in arrangement). Then log out to the
    character list and in again: is the layout still there and still the
    active one? If the Controller tab says the game did not keep it, the
    shared layout stays and nothing is lost: say so. If you can, log in on
    a second character too: it should get its own layout (again two
    reloads). If you change rows on the second character and go back to the
    first, the first one's login may ask for a reload and chat says the
    layout was brought in line with the rows ("The controller layout was brought in line with
    the rows. Open the settings and tap Reload now to finish."): that is expected.
16. **Large spell panels, whole.** Set **Spell panel size** to 110%, reload,
    then to 120%, reload. Look at the bottom edge: is any spell button cut
    off by the screen's edge? The panels rise a little, and the LB and RB
    pictures with them; at 120% the slim bars (and the game's timers on
    them) rise a little too. Wrong: a cut button, or something newly
    overlapping. This row counts from the next reload: switched while
    playing, the spell pictures move at once and the rest at the next
    placement or after the reload.
    Set the size back to 100% and reload.
17. **Mount square, live.** With Quick slots On, open the PE window and leave
    it open. Mount up some other way (the game's own button): the square
    should change to "Get off" without closing the window. Start a fight with
    the window open: the square should grey. Dismount: it should show
    ready again. Wrong: a square that stays as it was until you reopen the
    window.

Section 41, if something misbehaves.

18. Do not guess which row it is. Turn the rows **Off one at a time**, in
    any order, **Reload** after each (the rows marked "(reload)" count from
    the next reload anyway), and look again. The row that makes it stop is
    the cause. Say which. Turning row 9 (a layout for each character) Off
    takes two reloads, the same as turning it On.
    At the end tap **Turn all off** and reload. If row 9 was still On, the
    first login goes back to the shared layout, puts back in it what the rows
    had written there, and asks for one more reload (chat may say "The controller layout was
    brought in line with the rows. Open the settings and tap Reload now to finish."): tap **Reload now**. After that second reload the
    screen should be exactly what you had in 0.21.0. The layout named after
    the character stays in Edit Mode's list, unused; you may delete it there
    or leave it.

Section 42, send it.

19. **Mark** (42). Tap **Snapshot**. Settings, Errors tab: screenshot it.
    Tap **Save** (reload). Send `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots. The Debug log inside holds a line for every row and why it
    did what it did.

What I most want to hear:
- Did anything change at step 2, with every row Off? (It should not.)
- Which rows worked, which looked wrong, and which row was the cause of
  anything that did.
- Any "Interface action failed", a "blocked" pop-up, or a controller button
  that does nothing afterwards.
- The timers: are the sizes and places right, or what should move?

Things to look at while you are there:
- **The cast bar** must not jump when row 7 is turned On (check 13).
- **The timers row** does nothing without Slim bars On, and says so in its
  name.
- **A character that already has five layouts** gets no layout of its own:
  the Controller tab says so, and the shared one stays.
- **Switching rows Off** puts things back: the timers, the cast bar and the
  target menu go back to where they were at the next reload, and the PE
  button to the spot you had moved it to.
- **A login that asks for a reload by itself**, with chat saying the
  controller layout was brought in line with the rows (the line reads "The controller layout
  was brought in line with the rows. Open the settings and tap Reload now to finish."): the layout in
  use was last written with other rows (changed on another character, in a
  fight just before a reload, or while Controller layout was Off). One
  reload settles it; the next login should not ask again. Say if it does.

Things to watch for (known, not fixed):
- The cause of the empty slot smear was not proven; the log line settles it.
- The "?" at the map's left edge was not identified and is left alone.
- The direction marks are squares, not round.
- The timers row needs Slim bars On. At Spell panel size 110% and 120% the
  timer icon rows shift left, and with **Large spell panels, whole** On the
  slim bars rise.
- The buff timer bars' width is stored as 50, which the game reads as 100%
  (it stores the percent minus 50); its own default is 150%.
- The focus frame's size is taken from the game's files and differs from the
  box in Edit Mode.
- It is not verified that the game keeps a character layout saved by an
  addon. If it does not, the shared layout stays.
- The target menu's lift of 174 comes from the mockup, not from a
  measurement on the device.
- With the timers placed, switching Controller layout off (the timers row
  still On) leaves the PE button at its default spot, not at your own moved
  spot, until the timers row is turned Off.

### 38. Version 0.23.0: from your test of 0.22.0, three new rows and four fixes

Not yet tested on a device. This is one build on top of 0.22.0. The three new
rows are all Off, and the four 0.22.0 rows it fixes keep the switch you
already have. Installing it should change nothing you can see, except that
if your timers row was On in 0.22.0, the first login moves the timers to
their new spots (once, out of a fight). Same setup as before: Controller
layout On, **Slim bars On**, **Arrange it yourself On**, **Map look: Square,
bigger**, Chat picker On. The game's own timers (the Cooldown Manager) must
be switched on in the game's settings for the timers check. The marks go on
counting; the numbers below assume the first one here is 43.

**What this is.** At the bottom of the Controller tab, under the 0.22.0 rows,
there is a new heading **0.23.0** with **Turn all on** and **Turn all off**,
then three rows:

1. Entry in the game's options (reload)
2. Spell wheels inside the screen (reload)
3. Resting zzz

The four fixed 0.22.0 rows are **Round and square pictures** (it was "Bigger
direction marks"), **Menu arrows, always**, **Place the game's timers
(reload)** and, under it, **Buff timer bars** (now "Left, at the wall" and
"Right, by the target").

Section 43, every 0.23.0 row Off: nothing should change.

1. Take a screenshot of the playing screen standing still with a target
   picked. Install the build and log in; **Mark** (43). Take the same
   screenshot. Then the case that is yours:
   - **A: your 0.22.0 rows are Off** (or at least **Place the game's
     timers** is Off). Did anything move or look different, even a little?
     (It should not.)
   - **B: your timers row (Place the game's timers) was On in 0.22.0.** Only
     the timers, the chat height and the PE button change, to the new spots,
     and chat asks for a reload once. If you can, try this once logging in
     while in a fight (for example, reload next to a training dummy you are
     hitting): nothing should move until the fight ends, then everything
     moves once.
2. Settings, Controller tab, scroll to the bottom. Screenshot the heading
   **0.23.0**. The three rows should read **Off**.

Section 44, set up the log, then turn everything on.

3. Settings, Debug log tab: switch **Debug log** On and **Catch all errors**
   On. Back on the Controller tab tap **Snapshot**. The log has a line
   starting `batch: 0.23.0 rows:` with every row `off`.
4. **Mark** (44). Tap **Turn all on** under 0.23.0, and turn on the 0.22.0
   rows you use (**Round and square pictures**, **Menu arrows, always**,
   **Place the game's timers**, **Large spell panels, whole**). Tap Save (it
   reloads). The login line should now say every 0.23.0 row `on`.
   Screenshot the whole playing screen.

Section 45, one check for each item. Take a screenshot for each. If a check is
wrong, say its number and what you saw.

5. **Spell wheels inside the screen.** Open a spell's own wheel (a demon
   or pet wheel) from the main bar, with LT held, with RT held, and with
   LT and RT held. The wheel opens from the spell button that holds it (for
   a Warlock, the demon summons; press that spell's face button or D-pad
   direction). Each time the whole wheel should show, none of its choices
   cut by the screen's edge. Wrong: a wheel cut at any edge; a tap on the
   world casting a spell; any spell picture moved. Look at the game's small
   page marker (it shows while LB or RB is held): it now stands about 29
   higher, near the LB+LT prompt. Say if it covers the prompt.
   - **Panel sizes.** Set **Spell panel size** to 80%, reload, and tap the
     empty world all around the spell panels and just above them: a tap
     must cast nothing. Open a wheel again. Do the same at 120%. At 120%
     also hold LB or RB: the PE button must stay clear of the hints box,
     and clear of the chat itself (the chat's tabs: see step 7). Put the size back to what you use, move an inner
     spell panel a little in **Arrange the screen**, and tap around it
     again: still nothing cast.
6. **Resting zzz.** Go into an inn or a city so the game shows you as
   resting. A yellow **zzz** should show just past the inner end of your
   slim player bar, level with it. Leave: it goes. Wrong: no zzz while
   resting, a zzz outside, or a zzz over another piece. Open **Arrange the
   screen** and move the player bar a little: the zzz follows it. (A large
   move, such as 40 across and 30 up at Spell panel size 80%, can put it on
   the LB+LT prompt; Arrange warns.)
   - With **Spell wheels inside the screen** On as well, hold LB or RB while
     resting: the game's small page marker may lie on a corner of the zzz.
     Say if it does and whether it bothers you.
7. **The timers, redone.** Needs Slim bars On and the game's timers on.
   With **Buff timer bars: Left, at the wall** you should see:
   - the tracked buff icons in a row right above your slim bars, starting at
     the player bar's left end (a buff that is not running may keep its
     place, so one buff may show further right: that would be the game's
     own order; if so, say so);
   - the buff timer bars at the left wall, 9 from the edge, growing up
     beside the pet and player bars, readable at that width;
   - the large timer icons bottom left as before, the chat at its normal
     height (not raised);
   - the PE button under the game's hints box (17 from the left, 201 down):
     hold LB or RB and look that the box, at its tallest, does not cover it.
     At Spell panel size 120% it stands at 199.2 down.
   - At Spell panel size 120% (and 110% if you use it), look at the chat's
     tabs (General and the others, just above the chat): the PE button may
     cover the General tab. Say if it does.
   Wrong: any piece over the map, the spell panels or another piece; the
   chat raised. Then tap **Right, by the target**, reload, and check the
   timer bars stand above the target bar. Put it back to Left.
   If your 0.22.0 file had this row On, did the first login move everything
   to these spots by itself, with a chat line? Did a second login leave it?
8. **Round and square pictures.** Look at the spell panels with nothing
   held, then LT, RT, and LT with RT. The face button pictures should be
   round and the D-pad pictures square, in every state (with LT held the
   left side shows both: one square, one round; with RT held the right side
   does). No mark on any picture. Wrong: a square corner on a round picture
   (the glow, the dimming, the cooldown sweep: cast something and look); the
   count or the range dot cut by the circle; a spell picture hidden. The
   four main-bar face buttons keep their thin grey rim. Turn the row Off:
   squares with the small mark come back (if a round shape stays, say so;
   a reload puts it right).
9. **Menu arrows, always.** With the controller only, open Settings and the
   Controller tab (a long page): the small scroll arrows should show at the
   side, and the D-pad should reach them after the end of the list. Then open
   the Chat picker with a long list: the arrows show and do not cover the
   third column of chips. Wrong: no arrows; chips covered; arrows on a page
   that fits.
10. **Entry in the game's options.** With the controller only: open the
    game's options (Esc menu, Options). An **AddOns** tab should show beside
    the Game tab. Right to AddOns, Down, Right, A on **Open Pocket
    Essentials**. Nothing should happen yet. Press B (the options close and
    the Esc menu shows), press B again: our settings window opens. Wrong: it
    opens at once, or never, or a "blocked" pop-up. Say if the two lines on
    the page are cut off or run into the button.
    - Press the button in a fight: chat says "not during a fight", and
      nothing opens, even after the fight and the menus close.
    - Press the button, then leave the Esc menu through one of its own
      buttons (Edit Mode, Macros, Log Out): our window must not open over it.
    - The game's shop is not detected: our window may open over it. Say if
      that happens.
    - Press the button, then wait two minutes without touching anything,
      with the options still open. Then close the options and the Esc menu
      with B twice: check our window stays closed (the press is forgotten
      after two minutes).

Section 46, if something misbehaves.

11. Do not guess which row it is. Turn the 0.23.0 rows **Off one at a time**,
    **Reload** after each (the three rows marked "(reload)", **Entry in the
    game's options**, **Spell wheels inside the screen** and the 0.22.0 row
    **Place the game's timers**, count from the next reload), and look
    again. The row that makes it stop is the cause. Say
    which. At the end tap **Turn all off** under 0.23.0 and reload: the
    screen should be what 0.22.0 gave with its rows as you had them.

Section 47, send it.

12. **Mark** (47). Tap **Snapshot**. Settings, Errors tab: screenshot it. Tap
    **Save** (reload). Send `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots. The Debug log inside has lines for every row: `options
    entry:`, `wheels:`, `rest:`, `shapes:` and `timers:`.

What I most want to hear:
- Did anything change at step 1, with every 0.23.0 row Off? (It should not.)
- Which rows worked, which looked wrong, and which was the cause.
- Any "Interface action failed", a "blocked" pop-up, or a controller button
  that does nothing afterwards, especially after using the options page.
- The wheels: is any wheel still cut? The timers: are the places right?

Things to watch for (known, not fixed):
- A large Arrange move of the player bar (40 across and 30 up at Spell
  panel size 80%) can put the zzz on the LB+LT prompt; Arrange warns.
- With the wheels row and the zzz both On, the game's page marker can lie
  on a corner of the zzz while LB or RB is held.
- The PE button can cover the chat's General tab at Spell panel size 110%
  or 120% (the tabs are not counted, so the button is not pushed under the
  hints box).
- With touch (not the controller), the Chat picker on a narrow screen or at
  a large size can be a little too wide for the screen when its list
  scrolls: the scroll bar's room is not counted when it is made to fit. This
  has been so since 0.21.0 and is kept as 0.22.0 made it.
- The options page cannot tell that the game's shop is open.
- The page's two lines are large headers (the game has no small-text line).
- Whether the round shapes need a reload to go back to squares is not known.
- With Slim bars the game's own pet happiness and combo points, threat,
  elite or rare mark and the PvP mark are not shown (found in the audit of
  2026-11-30; not changed in this build).

### 39. Version 0.24.0: what the slim bars lost, QuestieDB 1.1.7, and the leftovers

Not yet tested on a device. This is one build on top of 0.23.0 with fourteen
new rows, all Off. Installing it should change nothing you can see. Same
setup as before: Controller layout On, **Slim bars On**, **Arrange it
yourself On**, **Map look: Square, bigger**, Chat picker On, Quest icons On.
Most of the new rows draw on the slim bars, so they need Slim bars On. Some
checks need a class: a hunter, a rogue (or a druid in cat form), a shaman, a
warlock and a druid; do the ones you have and say which you skipped. The
marks go on counting; the numbers below assume the first one here is 48.

**What this is.** At the bottom of the Controller tab, under the 0.23.0 rows,
there is a new heading **0.24.0** with **Turn all on** and **Turn all off**,
then fourteen rows:

1. QuestieDB warning
2. Combo points
3. Pet happiness
4. Aggro edge
5. Elite, rare and level colour
6. PvP flag
7. Raid marker, quest boss, Dead
8. Cast bar icon and shield
9. Pet power and attacking
10. Totems
11. In combat and other states
12. Your debuffs on the target
13. The game's bars above the map (reload)
14. Step aside without the Gamepad UI

The quest data inside the build is new too (QuestieDB 1.1.7), with no switch.

Section 48, every 0.24.0 row Off: nothing should change.

1. Before installing, take a screenshot of the playing screen standing still
   with a target picked. Install the build (both folders, PocketEssentials
   and QuestieDB, in place of the old ones) and log in. **Mark** (48). Take
   the same screenshot. Did anything move or look different, even a little?
   (It should not.) Any error pop-up? (There should be none.)
2. Settings, Controller tab, scroll to the bottom. Screenshot the heading
   **0.24.0**. All fourteen rows should read **Off**.
3. Quest icons: look at the map for a quest you have. The icons should show
   as before (a monster may have fewer spots: the new quest data has fewer).
   The Errors tab should stay empty.

Section 49, set up the log, then turn everything on.

4. Settings, Debug log tab: switch **Debug log** On and **Catch all errors**
   On. Back on the Controller tab tap **Snapshot**. The Debug log has a line
   listing the 0.24.0 rows, every one off.
5. **Mark** (49). Tap **Turn all on** under 0.24.0. Leave the 0.22.0 and
   0.23.0 rows as you use them. Tap **Save** (it reloads).
6. **Step aside, first look (the Gamepad UI is on).** Right after that
   reload, read the chat. There must **not** be a line saying "the game's
   Gamepad UI is off, so the controller screen is put away", and your
   controller screen must be there as before. If that line comes, say so
   first and stop here: turn **Step aside without the Gamepad UI** Off and
   reload.
7. Screenshot the whole playing screen. Do not worry yet if something looks
   different; the checks below say what to look for.

Section 50, one check for each row. Tap **Mark** (50) first. Take a
screenshot for each check. If a check is wrong, say its number and what you
saw.

Your class's marks (steps 8 to 12): do the ones for the characters you have,
and say which you skipped.

8. **Hunter with a pet.** A small face just past the pet bar's inner end
   (toward the map): happy, content or angry, as the pet is. Touch it: a
   tooltip with the pet's happiness, loyalty and diet. Along the pet bar's
   bottom, a thin focus strip that moves as the pet uses focus. Send the pet
   to attack: a red edge pulses round the pet bar while it attacks and stops
   when it stops. Wrong: a tooltip that stays after you let go; a pulse that
   keeps going after the fight.
9. **Warlock with a demon.** The thin strip along the pet bar's bottom is
   mana, and there is **no** face.
10. **Rogue, or a druid in cat form.** Pick a monster and build combo points:
    five small red points just past the target bar's inner end, one lit for
    each point. A druid in bear or caster form, and every other class, gets
    none.
11. **Shaman.** Drop totems. Four small squares in the pet's row, each with
    the totem's picture and its time running down; a slot with no totem is
    faint. Then tap, and touch and hold, where the game's own totem buttons
    would be: under the outer (left) half of your slim player bar, a little
    lower. At Spell panel size 80%, 90% or 100% that is about a bar and a half
    below the bar; at 110% and 120% it reaches up onto the bar's outer part.
    No totem may go. Wrong: a totem destroyed by a tap; no time on a totem.
12. **Druid.** In cat or bear form a thin blue mana strip shows just under
    your bar; in caster form it goes (your bar shows mana then).
13. **Aggro edge.** Pull a monster. Your bar gets a yellow, orange or red
    edge while it is on you, and the pet bar too while it is on your pet. The
    edge goes when the fight ends. Is the pet's name still readable with the
    edge round it?

The target bar (steps 14 to 19): do each when you meet such a target.

14. **Elite, rare, boss.** Pick an elite (a gold edge inside the target bar),
    a rare (silver), a boss or a rare elite (a thicker edge). The game's
    winged frame is not drawn: there is no room for it. Can you tell the thin
    and the thick edge apart?
15. **The edge and the power strip.** With an elite picked, look at the thin
    power strip along the bottom of the target bar. Where the strip is not
    full, the gold edge shows through its empty part. Tell me if that looks
    wrong.
16. **Level colour.** Pick monsters of different levels: the level number
    takes the game's colour (grey, green, yellow, orange, red). Pick a
    friendly player or creature: its level is gold.
17. **Neutral monster.** Pick a monster that does not attack first: its bar
    is yellow, not red.
18. **Raid marker, quest boss.** Put a raid marker on a monster (if the game
    lets you, from its target menu): the marker shows just past the target
    bar's outer end. A quest boss gets the quest mark under it.
19. **Dead.** Kill a monster and keep it targeted: "Dead" in place of its
    number.
20. **Cast bar icon and shield.** Fight a monster that casts. The target's
    cast bar starts with the spell's small picture, and the spell's name
    starts after it and stops before the bar's end. A cast you cannot
    interrupt turns the bar grey, with a small shield at its right end.
    Wrong: the name running under the shield or past the bar.
21. **Your debuffs on the target.** Put your own debuffs on a monster (a
    damage over time spell, a curse, a sunder). Each shows as a small picture
    above the target bar, with a dark sweep for the time left and a number
    for stacks. Six fit in a row; more go in a second row above. Other
    players' debuffs do not show. Wrong: a debuff that is not yours; a sweep
    that does not move. In a dungeon or a hard fight the game may hide them:
    then none show, and the log says so.
22. **In combat and other states.** Start a fight: crossed swords show just
    past your bar's inner end while you fight, and go when it ends. With
    **Resting zzz** (0.23.0) On they take the zzz's spot: start a fight right
    outside an inn or a city while it shows, and the zzz hides in the fight
    and comes back after. If you meet them: a dead or ghost player target
    reads "Dead" or "Ghost"; an offline friend in your party is grey.
23. **PvP flag.** Flag yourself for PvP (type `/pvp` in chat, or attack a
    flagged player): your faction's small circle shows just past the zzz's
    spot. A flagged player target gets a smaller one past the target bar's
    outer end, level with the cast bar. Wrong: a circle while you are not
    flagged.
24. **The look, together** (one screenshot with a target, at 720p if you
    can): are the edges, the combo points, the raid marker, the pet face and
    the totems big enough to see, and not too big? Is the grey cast bar
    plainly grey, and the cast's picture clear? Do the debuffs' sweep and
    count read? Say which look wrong.

Section 51, the three rows that change the whole screen.

25. **The game's bars above the map.** You cannot switch our spell pictures
    off yourself, so you will most likely see no change here: our pictures
    show, and the Debug log says the bars were not placed because our spell
    pictures are on. Only if the Controller tab ever says "Pocket
    Essentials' spell pictures are off": the game's four bars should stand in
    a block of four just above the map, and every spell's wheel opened from
    them should show whole. Say if you saw it.
26. **Step aside, the box off.** **Mark** (51). Open the game's options, the
    **Gamepad** page, and switch the **Gamepad UI** box off (use touch). You
    should see:
    - in chat, once: "Pocket Essentials: the game's Gamepad UI is off, so the
      controller screen is put away. Turn the Gamepad UI on to bring it
      back."
    - the game's own screen for keyboard and mouse: your own layout, the
      game's unit frames and action bars, the map and the chat where the game
      puts them, no slim bars, no spell pictures.
    - if the game reloads by itself, say so. If our settings ask for a
      reload, take it.
    - Settings, Controller tab: the switches read as you saved them, with the
      line "Stepped aside: the game's Gamepad UI is off."
    Screenshot the screen and the Controller tab.
27. **Step aside, the box on again.** Switch the **Gamepad UI** box back on.
    Our controller screen should come back. Chat may ask for a reload ("This
    character now uses the controller layout ... tap Reload now"): take it.
    After it, the screen and every switch should be as at step 7. Open Edit
    Mode and look at your own layouts: none changed, none gone. Screenshot.
28. **QuestieDB warning** (needs Quest icons or the Quest arrow On). Log out
    to the character list. Open the AddOns list there and switch
    **QuestieDB** off (or move the `QuestieDB` folder out of the game's
    `Interface/AddOns` folder, where you put both folders when installing).
    Log in. Chat should say once that Quest icons and the Quest arrow need
    the QuestieDB addon, and where to get it. Settings, the Quest icons row:
    the line under it says where to get it too. Screenshot both. Then log
    out, switch QuestieDB back on (or put the folder back) and log in: no
    such line, and the quest icons work.

Section 52, the two open faults (each now has a log line).

29. **Controller layout off.** The fault from your 0.23.0 test (the chat or
    the map stayed in our spots, the action bars missing or odd). **Mark**
    (52). With the Debug log still on and Controller layout On, tap **Save**
    (it reloads). Then switch **Controller layout** Off. Chat says your own
    layout is back; open the settings and tap **Reload now**. Look at the
    chat, the map and the action bars: are they where the game had them
    before you ever used Pocket Essentials? Screenshot. Tap **Snapshot**.
    Then switch Controller layout back On and reload.
30. **Chat channel pick.** Open the Chat picker, pick **Say**, type a short
    line and send it. If the keyboard ever does not come up, or A does not
    send, tap **Mark** at once and say so: the log now says what state the
    chat box was in.

Section 53, if something misbehaves.

31. Do not guess which row it is. Turn the 0.24.0 rows **Off one at a
    time**, **Reload** after each (**The game's bars above the map** counts
    from the next reload), and look again. The row that makes it stop is the
    cause. Say which. At the end tap **Turn all off** under 0.24.0 and
    reload: the screen should be what 0.23.0 gave.

Section 54, send it.

32. **Mark** (54). Tap **Snapshot**. Settings, Errors tab: screenshot it. Tap
    **Save** (reload). Send `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots. The Debug log inside has a line for each row you turned on,
    and for the two open faults (the chat pick and Controller layout off).

What I most want to hear:
- Did anything change at step 1, with every 0.24.0 row Off? (It should not.)
- Step 6: no step-aside line while the Gamepad UI is on.
- Which rows worked, which looked wrong, and which was the cause.
- Any "Interface action failed", a "blocked" pop-up, a spell that would not
  cast, or a totem destroyed by a tap.
- Step 29: what stayed wrong after Controller layout Off and the reload.

Things to watch for (known, not fixed):
- The marks show only with Slim bars On. With Slim bars off the game's own
  frames show all of this already.
- Small Arrange moves can put a mark on another piece, and Arrange warns:
  your bar moved in toward the middle by more than 13 puts the PvP circle on
  the LB+LT prompt; at Spell panel size 120% with **Large spell panels,
  whole**, the target bar moved in by more than 9 puts the combo points on
  the RB+RT prompt; with the buff timer bars on the right, the target bar
  moved up by more than 4 puts your debuffs under them.
- A rare gets the thin silver edge (the game gives a rare its winged frame);
  a world boss the game does not call a boss gets the thick gold one.
- For a shaman with **Totems** On and the game's large timer icons shown, the
  totems' tap guard may cover part of those icons, so a tap there may do
  nothing. At Spell panel size 110% or 120% with the buff timer bars on the
  Left, it covers part of those bars too.
- While stepped aside, Loot sparkles, Auto sell junk, Auto repair and Catch
  all errors keep running (Loot sparkles needs a game restart to change). If
  the way back is refused (for example with Edit Mode open), nothing tries
  again until the next login or the next switch of the box.
- In a dungeon or a hard fight the game may hide threat, debuffs, PvP flags
  and casts from addons: then that mark shows nothing, and the log says so.
- With QuestieDB there but its data broken, the warning says "not
  installed".

### 40. Version 0.25.0: room on the screen, teammates, raids, timers by side, and marks you can read

Not yet tested on a device. This is one build on top of 0.24.0 (do not wait
for the 0.24.0 test, the owner chose to stack them) with nine new rows, all
Off. Installing it should change nothing you can see. Same setup as before:
Controller layout On, **Slim bars On**, **Arrange it yourself On**, **Map
look: Square, bigger**, Chat picker On. Play at 720p on the handheld with the
DroidDeck overlay when a step says so. Some checks need a party, a raid or a
battleground, a timed quest and a class that has the Cooldown Manager's
timers; do the ones you can and say which you skipped. The marks go on
counting; the numbers below assume the first one here is 55.

**What this is.** At the bottom of the Controller tab, under the 0.24.0 rows,
there is a new heading **0.25.0** with **Turn all on** and **Turn all off**,
then nine rows:

1. Teammate boxes
2. Raid frames in the top corner (it has a setting under it, **Controls
   reminder in a raid**)
3. Timers by side
4. Your debuffs: bigger, with numbers (it has a setting under it, **Your
   debuffs: Auto, On or Off**)
5. Quest list off, quest timer
6. Map size (it has a row under it, **Map size, in percent**)
7. Text at 16 (reload)
8. Marks at 16 (reload)
9. Chat in a fight

Section 55, every 0.25.0 row Off: nothing should change.

1. Before installing, take a screenshot of the playing screen standing still
   with a target picked. Install the build (both folders, PocketEssentials and
   QuestieDB, in place of the old ones) and log in. **Mark** (55). Take the
   same screenshot. Did anything move or look different, even a little? (It
   should not.) Any error pop-up? (There should be none.)
2. Settings, Controller tab, scroll to the bottom. Screenshot the heading
   **0.25.0**. All nine rows should read **Off**.

Section 56, set up the log, then turn the rows on one group at a time.

3. Settings, Debug log tab: switch **Debug log** On and **Catch all errors**
   On. Back on the Controller tab tap **Snapshot**. The Debug log has a
   fourth line listing the 0.25.0 rows, every one off.
4. **Mark** (56). Tap **Turn all on** under 0.25.0. Tap **Save** (it
   reloads). The two reload rows (Text at 16 and Marks at 16) count from this
   reload. After it, chat says "The controller layout was brought in line
   with the rows. Open the settings and tap Reload now to finish." (Text at
   16 moves the game's tooltip and large timer icons, which needs one more
   reload.) Open the settings and tap **Reload now** before any check below;
   until then the tooltip and the large icons sit at their old spots.
   Screenshot the whole playing screen standing still, with a
   target picked. Do not worry yet if something looks different; the checks
   below say what to look for. If a pop-up says "action blocked", tap **Mark**
   at once and say so.

Section 57, one check for each row. Tap **Mark** (57) first. Take a
screenshot for each check. If a check is wrong, say its number and what you
saw.

5. **Teammate boxes (in a party).** Join a party with one to four
   teammates. In the lower left corner there is one box for each teammate (not
   you), 66 wide, in a row from the left edge: the name, the health with its
   percent, a thin strip under it in the power's colour (blue for mana, red
   for rage, yellow for energy). The game's own party frames should be
   gone. A teammate who is dead or offline shows grey with "Dead" or
   "Offline". The boxes only show information: a tap on one does nothing.
   Wrong: a name or number cut off or too small to read; the game's own party
   frames still showing; a box for you; the boxes covering the chat.
6. **Teammate boxes in a fight.** Fight with the party. The health and the
   percent keep moving. Say if the percent stops while the fill still moves.
7. **Raid frames in the top corner (in a raid).** Join a raid (or a
   battleground). The four boxes hide and the game's raid frames stand in the
   top left corner, one column for each group. Wrong: the boxes still
   showing; the raid frames in the game's old spot. **If you can, join a
   40-player raid or battleground:** the frames may be wider than the corner;
   report what you see, with a screenshot, and say whether the DroidDeck
   overlay sits on them.
8. **The controls reminder in a raid.** With **Controls reminder in a raid**
   Off, the reminder is hidden in the raid. Set it to **Under the raid
   frames**: the reminder should show under the raid frames, even if the
   plain Controls reminder row is Off. The PE button stands beside the
   reminder. (The reminder has no Arrange piece: it follows the raid frames
   by itself.) Change the setting while in the raid, and join or leave the
   raid once in a fight if you can: there must be **no** "action blocked"
   message, and after the fight the reminder is where the setting says.
   Wrong: any such message; the reminder over the raid frames.
9. **The reminder at 110% and 120%.** Set the Spell panel size to 110% and
   then 120% (Settings, Controller tab) and look at the reminder under the
   raid frames. It may reach the chat; and while you hold **LB** or **RB** it
   may cover the PE button. These are known risks: please say whether each
   one is a problem for you (a screenshot with LB held helps).
10. **Leaving the raid.** Leave the raid and join a party again: the raid
    frames go, the boxes come back, the reminder goes back to as it was.
    Then log out inside a raid and log in outside it: nothing should stay
    changed.
11. **Timers by side.** This needs the 0.22.0 row **Place the game's
    timers** On (and Slim bars On); without it the game's timers stay where
    the game puts them. With the game's Cooldown Manager on and some spells
    chosen in each of its four kinds: the large icons stand above the target's
    bars, by the target's name; the small icons in a row under your teammate
    boxes; the buff icons above your bars; the timer bars at the left wall.
    Wrong: any kind in the old spot; one on top of another; the small icons
    under the boxes cut off.
12. **Your debuffs: bigger, with numbers.** Put your own debuffs on a monster
    (and your pet's, if you have one). Each is a bigger picture, six in a
    row, above the target's bars, with the time left as a number the game
    draws. Other players' debuffs do not show. Wrong: numbers too small to
    read; a debuff that is not yours.
13. **The setting Your debuffs: Auto, On or Off.** Like step 11, this needs
    **Place the game's timers** (0.22.0) On. On Auto, with the game's large
    timer icons showing spells, the large icons stand there and ours step
    back; with the large row empty (or the Cooldown Manager off), ours show.
    With **Place the game's timers** Off, Auto always shows ours (the large
    icons are not above the target then; the log says "the game's timers are
    not placed by the target, ours show"). On **On** ours always show (the
    large icons stand one row higher). On **Off** none show. Tap **Snapshot**
    after each: the Debug log says what Auto chose. At Spell panel 110% and
    120% with **On**, say whether the large icons reach the focus frame.
14. **Quest list off, quest timer.** The game's quest list should be gone from
    its corner (your guide can use the spot). With a timed quest running
    (accept one that has a timer), a small box "Quest timer 12:34" stands
    where the list was and counts down, and goes when the quest ends or is
    abandoned. Wrong: the quest list showing; the box not counting. Open the
    Debug log tab: it should say "quests: list hidden" (not "list not
    hidden"). Switch the row Off: the list comes back.
15. **Map size.** Under **Map size, in percent**, tap minus and plus. Try 50%,
    70%, 100% and 200%. The map, its title and icons and the swing timers move
    with it. Smaller frees room; at 200% the map reaches into the bars and
    spell panels, and Arrange's warning says which piece it touches. With
    **Map look: Round**, look at the map's title strip at 200%: does it sit
    where it should, or is it cut off or drifting? Say what you see.
16. **Text at 16 and taller bars.** Your bar and the target's are taller, the
    names and numbers on them, on the pet bar and on the target's cast bar
    read at 16. The marks above the bars have moved up with them. The game's
    tooltip (the box at the bottom) is a little lower than before and still
    fully on the screen. Look at the LT, RT and **LT+RT** tags on the spell
    panels: does "LT+RT" fit its space? The game's own "LB + LT" and "RB +
    RT" pills keep the game's size on purpose. Wrong: any text under 16; a
    cut-off number; the tooltip off the bottom of the screen.
17. **Marks at 16.** Pick a rogue (or a druid in cat form) and build combo
    points: five round points, 16 wide, that light up one by one and glow
    when all five are on; they hide at zero. Look at the PvP circles (yours
    and the target's, now 16) and the cast bar's picture (it fills the start
    of the cast bar; a cast you cannot interrupt turns the bar grey with the
    shield). The edges inside the bars are thicker.
18. **The dragon.** Pick an elite or a boss: a gold dragon at the target
    bar's inner end. Pick a rare elite: a silver dragon. Pick a plain rare:
    **no** dragon, only the silver edge. Pick a normal monster: none. Is the
    dragon clear at this size? (A screenshot, close up.)
19. **Chat in a fight.** Start a fight (or stay in one). Open the Chat
    picker and pick a channel (**Say**, for example). Chat should say "In a
    fight: A types once the fight ends." When the fight ends, if you have
    not opened the chat box, A should open chat to that channel: press A
    within **12 seconds** of the fight's end (after that A goes back to its
    own action), and type. This only happens with the game's Gamepad UI on. If the chat box
    is open when the fight ends, A is not lent (the Debug log says "chat:
    fight over, box open, A not lent"). Tap **Snapshot** after: the log
    should say "chat: in a fight, A waits" and then "chat: fight over, A
    lent". Wrong: A not working after the fight with the box closed; the
    line missing.
20. **Everything together at 720p.** With every row On, on the handheld at
    720p with the DroidDeck overlay, take a screenshot standing still, one in
    a party, one in a raid, one in a fight. Does anything overlap, run off
    the screen, or sit under the overlay? Open **Arrange**: does it warn
    about anything? Say which pieces.

Section 58, if something misbehaves.

21. Do not guess which row it is. Turn the 0.25.0 rows **Off one at a
    time**, **Reload** after each, and look again. The row that makes it
    stop is the cause. Say which. At the end tap **Turn all off** under
    0.25.0 and reload: the screen should be what 0.24.0 gave.

Section 59, send it.

22. **Mark** (59). Tap **Snapshot**. Settings, Errors tab: screenshot it. Tap
    **Save** (reload). Send `SavedVariables/PocketEssentials.lua` and
    `SavedVariables/<your character>/PocketEssentials.lua` with the
    screenshots. The Debug log inside has a line for each row you turned on.

What I most want to hear:
- Did anything change at step 1, with every 0.25.0 row Off? (It should not.)
- Any "Interface action blocked" pop-up, in a fight or out, and which row was
  on.
- Which rows worked, which looked wrong, and which was the cause.
- Steps 7 and 9: the 40-player corner, and the reminder at 110% and 120%.
- Step 15: the round map's title strip at 200%. Step 16: "LT+RT" at 16.

Things to watch for (known, not fixed):
- The teammate boxes show information only; tapping a box to target a
  teammate comes in a later round.
- A tap on the game's invisible party frames outside the boxes may still
  target a teammate.
- The game's own "LB + LT" and "RB + RT" prompts stay at the game's size.
- With Debuffs on **On** at Spell panel size 110% or 120%, the large timer
  icons' room may reach the focus frame, and Arrange does not warn about
  that. The same goes for the 0.24.0 row **Your debuffs on the target** On
  with **Your debuffs: bigger** Off while the timers stand by side: those
  debuffs never step back, so the large icons stand one row higher there too.
- With the quest list hidden, the Arrange piece "Quest list" is still listed
  and moves nothing. In a fight the game may show the list for a moment while
  our timer shows too.
- A 40-player battleground may be wider than the top left corner.
- The target of target bar has no aggro edge (the pet's bar has one).
- In a dungeon or a hard fight the game may hide threat, debuffs, health
  numbers and casts from addons: then that mark shows nothing, and the log
  says so.

### 41. Version 0.27.0: the clean-up build (0.26.0) made safer

**Result, 2026-12-15: passed.** Six sessions on the handheld, no errors. The feedback from
it (chat typing that stops after a few messages, debuffs that vanish in fights, a corner taken
by another guide addon's window, quick messages, a tidier map) started 0.28.0.

One build on top of 0.25.0. This test is different
from the ones before it: there is no checklist to walk. You set up once, then
play for as long as you like, and one file comes back.

**What changed, in short.** The 37 test rows are gone from the settings: 33
are now simply part of the addon, and 4 stay as normal settings. The
Controller tab is called **Screen layout** and is about a screen and a half
long. Ten tabs are eight (Quests, Bags, Vendors, Chat, Screen layout, Game fixes, General, Help). The
Debug log is on by itself in this test build. A safer second round went in
on 12-15: the switch is now called **Screen layout**, the round button is the
**PE button**, and the focus frame moved clear of the quest list.

**Part 1, install over 0.25.0 (two minutes).**

1. Install the build (both folders, PocketEssentials and QuestieDB, in place
   of the old ones) and log in on a character that had the layout. The addon
   may ask for one reload, sometimes two: a chat line says so. Open the
   settings and tap **Reload now** at the top. (On a game that reports layout
   changes late, the login after that reload may ask for one more. The focus
   frame's new spot can also ask for one reload, once.)
2. Does the screen look as it did before the game dropped your layout: slim
   bars, your spell pictures, the map in the middle? If the game's own
   Gamepad layout was showing at login, chat should say "This character now
   uses the Screen layout. Open the settings and tap Reload now to
   finish." Tap **Reload now**, once.
3. Tap the PE button (if the chat window opens, tap **Settings** in it),
   then the **Screen layout** tab. Under the **Screen layout** switch it
   should be short: about eleven rows and a **More settings** row (**Show**)
   at the end.

**Part 2, start as a new player (ten minutes).**

4. If the **Help** tab shows any errors, save the log first (step 11's
   **Save**): starting as a new player also clears the errors saved on the
   Help tab. Then, out of a fight and with Edit Mode closed: Settings,
   **Help** tab, the **Report a problem** card, the row **Start as a new player**, tap
   **Reset**. A line
   appears under the row: "Tap again to forget every setting and this
   character's layouts, then reload." Tap **Tap again** within 20 seconds.
   (With Edit Mode open, chat says "Close Edit Mode first." and nothing
   changes; in a fight it says "Not in a fight.") In this order: if our layout
   was the active one, the game's own Gamepad layout is made active; this
   character's "<your character> -PE" layout and the shared "Pocket
   Essentials" layout are removed from Edit Mode; every feature is switched
   off, so the game's own settings come back; every setting on the account is
   forgotten (the Debug log keeps its lines and stays on); and the game
   reloads.
5. The setup guide should open, as on a first install. Go through it the way
   a stranger would, switching on what you want. Take a screenshot of anything
   that confuses you. Every feature now starts off, so for the rest of this
   test switch on at least **Screen layout** (for steps 6 and 7) and
   **Chat picker** (for the **Flag this** button in step 10). **Bigger bag**
   (step 9) can be switched on here or later on the **Bags** tab.
6. When you finish the guide: is the screen the one you want to play with? If
   you switched the Screen layout on, the map is round again (that is the
   starting look); with it off, the map is the game's own. What is missing or
   different from your old screen? Screenshots help most here.
7. If you switched the Screen layout on in the guide, open Edit Mode once
   and look at the layout list. There should be one layout of ours,
   "<your character> -PE", and no "Pocket Essentials". Your own layouts
   (Shards, rp6, shardspr6, Bank) should be untouched.
8. Your other characters keep their own "<name> -PE" layout in Edit Mode.
   The on/off switches are account-wide, so what you chose in step 5 counts
   for them too. If you left the Screen layout off in step 5, at the next
   login of one of them chat should say "This character's own screen layout
   is back. Open the settings and tap Reload now to finish." Tap **Reload
   now**, once. If you switched it on, that character's own layout simply
   stays, and nothing is said.

**Part 3, play.**

9. Play as long as you like. Open your bags once near junk. The coins show
   only while **Bigger bag** is on (**Bags** tab); **Coin on junk**, in its
   card, is On by itself. Grey items that **Auto sell junk** would sell
   should carry a small gold coin (Auto sell junk itself may stay off).
10. When something looks wrong, tap **Flag this**. It is at the end of the
    PE button's window while **Chat picker** and the Debug log are on;
    otherwise it is in Settings, **Help**, the **Flag this** row, button
    **Flag**. Both close their window first, so a screenshot shows the
    screen. That is all: it marks the moment and records where every piece
    is. A screenshot right then helps, and so does one whenever a chat line
    from Pocket Essentials asks for it.

    While you play, notice: the focus frame no longer sits over the quest
    list. And if you switch Screen layout off with Edit Mode open, nothing
    happens until you close Edit Mode; then it switches off.
11. When you stop: Settings, **Help**, the **Save the log (reloads)** row,
    button **Save**. Then send `SavedVariables/PocketEssentials.lua` and the
    screenshots, in one folder.

**Reading it afterwards** (on the computer):
`scripts/read-log.sh --report <the folder>`.

**Known limits.**

- Removing a layout (step 4, and **Remove the old shared layout** under More
  settings, tap **Remove** then **Tap again**) has never run on the device. If
  it fails, the log says so and the layout simply stays in the Edit Mode list;
  delete it there by hand. If the game took the removal only halfway, a
  status line on the Screen layout tab says "The old shared layout was
  removed from the saved list; reload to finish." Tap **Reload now**.
- The switch back to your layout at login has never run on the device either.
  It is skipped while the game's Gamepad UI is off, and it stops after two
  logins in a row that had to switch back: the third leaves the game's layout
  and writes that in the log. A layout you pick in Edit Mode yourself is left
  alone. **Use my layout** on Screen layout (button **Use it**) works
  whenever it is shown: while the Screen layout is on, another layout
  than ours is active, and no switch of ours is waiting for its reload. In a
  fight a tap waits for the fight to end; with Edit Mode open it says to
  close Edit Mode first.
- The bag's short first row of slots is unchanged in this build.
- The checks the addon runs on itself only run while the Debug log is on.

### 42. Version 0.28.0: chat typing, debuffs in fights, quick messages, and small quality-of-life tweaks

**Result, 2026-12-16: passed, with no fight in it.** Its
feedback started 0.29.0. Because nobody fought, the rows that only matter in a fight (debuffs
drawn by the game, low-health colour, no tooltips in fights, the nameplate rows) got no result
from this test; they were carried into tests 43 and later.

One build on top of 0.27.0. Like test 41 there is
no checklist to walk: you set up once, then play for as long as you like, and
one file comes back. Everything new starts Off, so nothing changes until you
switch a row on.

**What changed, in short.** A new **Combat** tab (after Screen layout) holds
the fight helpers. Each small On/Off tweak is one line in a **Small tweaks**
card at the bottom of its tab. Chat has rows to find out why typing stops
working after a few messages, three quick messages, and a darker background.
Your debuffs on the target can be drawn by the game, so they stay in fights.
The three quest objective icons (kill, loot, use) are new pictures of our own,
and **Loot sparkles** was rewritten from the game's own files. The Debug log is
on by itself in this test build.

**Part 1, install over 0.27.0 (two minutes).**

1. Install the build (both folders, PocketEssentials and QuestieDB, in place
   of the old ones) and log in. Open the settings and look at the tabs: there
   should be a **Combat** tab after Screen layout. If chat asks for a reload,
   tap **Reload now**.
2. Open a quest's menu in the quest log (Share Quest, Share in Chat, Abandon
   Quest). The dark panel should sit behind all three items. There is no new
   switch: it is part of **Menu background** (Game fixes tab), which must be
   On.
3. Look at the new quest icons: switch **Quest icons** On (Quests tab) if it
   is not, open the map and the minimap near a quest, and check that the kill
   (sword), loot (sack) and use (cog) coins are clear and easy to tell apart,
   on dark ground too.
   The Quest icon key page shows all of them.
4. If you use **Loot sparkles** (Game fixes tab): it was rewritten. With it
   On and the graphics turned all the way down, things you can loot or use
   should still sparkle, as before.

**Part 2, switch on what you want to try (five minutes).** Every row is Off
until you switch it. Use the exact names below.

- **Chat tab, Chat picker card** (the Chat picker must be On; the rows show
  only then): **Chat trace**, **Chat fight notice**, **Chat stuck check**,
  **Quick messages**, **Chat background**. Leave **Chat: A only** Off at
  first; it is a test switch for later (step 8).
- **Chat background** needs one reload after each change: switch it On (or
  move the number), then tap **Reload now** at the top of the settings. With
  the Screen layout on, the chat window's own dark box now shows at the
  darkness you picked.
- **Screen layout tab, More settings** (tap **Show**; the Screen layout must
  be On, the rows show only then): **Debuffs drawn by the game**,
  **Low-health colour**, **Fade teammates out of range**. Debuffs and the
  colour show on the slim target bar, so **Slim bars** must be On too; the
  fade works on **Teammate boxes**, which must be On.
- **Quests tab, Small tweaks card:** **Quest mob marks**, **Quest XP
  preview**.
- **Game fixes tab, Small tweaks card:** **Quiet red errors**, **Smaller stun
  alert**, **Queue and invite alert**.
- **Combat tab, Small tweaks card:** **Spot your target**, **Fade other
  nameplates**, **No tooltips in fights**. Spot your target (the arrow) and
  Fade other nameplates (the other enemy bars at half) are separate rows now;
  try each on its own as well as both together.

**Smaller stun alert** needs the Screen layout and one reload, and waits for
the end of a fight and for Edit Mode to close. **Quest mob marks**,
**Spot your target** and **Fade other nameplates** need the game's enemy
health bars (nameplates) switched on in the game's own settings.

**Part 3, play.**

5. Play as long as you like: quest, fight, group up if you can. For the chat
   hunt: send about ten messages out of a fight, then pick a channel and
   send during fights until chat stops working.
6. When something looks wrong, tap **Flag this** (the end of the PE button's
   window while **Chat picker** and the Debug log are on; otherwise Settings,
   **Help**, the **Flag this** row, button **Flag**). It marks the moment and
   records where every piece is. A screenshot right then helps.
7. When you stop: Settings, **Help**, the **Save the log (reloads)** row,
   button **Save**. Then send `SavedVariables/PocketEssentials.lua` and the
   screenshots, in one folder.
8. Optional, after a session where chat broke: switch **Chat: A only** On,
   reload, and play the same way. A tap then lends A but sets no channel;
   you pick it with X in the game's own chat box. If chat stays healthy, the
   channel the addon sets is the cause. Flag this and save again.

**Things to notice while you play.**

- Chat: after each chat box close, a stuck chat shows one chat line and a
  **Fix chat (reload)** button in the Chat picker (it never reloads by
  itself). A pick in a fight shows "In a fight / A will open chat when it
  ends"; when the fight ends, A should open chat. `read-log.sh --grep
  "chat:"` shows the step where it sticks.
- Quick messages: under "Talk in" three chips, Hello, Bye, Handheld. Solo,
  Hello goes out as Say; in a party the heading says "to Party" and the line
  arrives there. The window closes after a send: open the PE button again
  and tap Bye within 10 seconds, and you get "Wait a moment before sending
  that again." the second time. In a fight you get "Not during a fight." and no error popup. Normal
  chat typing with A still works afterwards.
- Chat background: after the reload the chat window is a little darker (your
  old value plus 10 the first time). Each change of the number shows after
  one more reload. With the Screen layout on, the game's chat box is now
  visible behind the chat at that darkness. Off (and a reload) puts your old
  value back and the layout hides the box again.
- Debuffs drawn by the game: with your DoTs and your pet's attacks on a mob,
  the icons and the countdown numbers stay for the whole fight, and swap
  with the target. Other players' debuffs do not show. Tapping them does
  nothing. Edit Mode shows no fake icons. Off brings the old icons back.
- Low-health colour: your target's bar turns violet under 20% health, in the
  fight, with the number readable. Fade teammates: in a party, walk away from
  a teammate; their box dims and comes back near. Both Off: nothing changes.
- Quest mob marks: a small yellow sword on the health bar of mobs you need
  for a quest, also in a fight; no sword on other mobs; the swords go when
  you hand the quest in. Spot your target: a bright arrow on your target.
  Fade other nameplates: the other enemy bars at half strength while you
  have a target, and they stay faded through a fight. Off puts everything
  back with no reload.
- Quiet red errors: run out of energy or pull from out of range and no red
  text and no voice shows. "Inventory is full" still shows.
- Smaller stun alert: after the reload, get stunned or feared and the box is
  smaller (70%).
- No tooltips in fights: hover with the controller cursor in a fight and no
  tooltip stays; after the fight they are back.
- Queue and invite alert: a friend's party invite shows a countdown from 60
  and a chime (again at 10 seconds); it goes when you answer. If you can
  queue for a battleground, note whether a time shows.
- Quest XP preview: finish a quest without handing it in; a lighter band
  appears on your XP bar and shrinks to nothing after the hand-in.
- Throughout: no "blocked action" or "Interface action failed" line in chat
  that you did not see in 0.27.0, and no error popup.

**Reading it afterwards** (on the computer):
`scripts/read-log.sh --report <the folder>`; for chat,
`scripts/read-log.sh <file> --grep "chat:"`.

**Known limits.**

- Everything in this build is new and unproven on the device. The unverified
  game calls are listed with their worst case in `docs/ARCHITECTURE.md`
  ("Unverified API", rows marked "New in 0.28.0").
- The cause of chat breaking is not proven. The trace and the A only switch
  exist to find it; they may show it is not our fault.
- Debuffs drawn by the game is the first use of the game's own aura box by
  this addon. If the game refuses it, the Debug log says so and the old icons
  stay. The log can no longer count the icons; only your eyes can.
- Three kinds of red message (wrong facing, wrong position, no target) have
  names we could not confirm for this game; if the game does not know them,
  those messages still show.
- Forever may have no dungeon-finder pop and no battlegrounds, so only the
  party invite can be tried; a battleground with no time to read shows
  "Battleground ready" with no number.
- Quest XP preview shows nothing when the game gives no XP number for a quest,
  and may sit over the game's blue rested band.
- Quest mob marks may keep a sword until the quest is handed in, and a
  faded enemy bar may pop back to full until the next target change; the
  Debug log says "alpha reset seen".
- Chat background: every change needs one reload to show, and a chat window
  opened later gets the darkness at the next change and reload. If the
  darkness does not change after the reload, the game did not take the saved
  value (the Debug log has a `chat: background` line).
- Quick messages are refused in a fight and where the game blocks addon chat;
  the same line cannot go again for 10 seconds.

### 43. Version 0.29.0: chat background strengths, Quick Menu tab, map size, and the fight rows again

Not yet tested on a device. One build on top of 0.28.0. Like tests 41 and 42 there
is no checklist to walk: you set up once, then play for as long as you like, and one
file comes back. The Debug log is on by itself in this test build.

**What changed, in short.** Chat background is Off, Light, Medium or Dark and
starts at Light. A new **Quick Menu** tab has four separate switches (Talk in,
Quick messages, Whispers, Mount square) for the PE button's window. The menu
background is measured from the menu's items. **Map size** now moves the target
buttons and the LB/RB wheel pieces with the map. The PE button's default spot
sits higher, clear of the game's Battle.net notification. Screen layout
and Quest XP preview are full features now (Quest XP preview switches itself On
once). The nameplate features write log lines that say why a plate was not used.
Behind the scenes about 2,200 lines of old test switches are gone.

**Set up once (five minutes).**

1. Install the build (both folders, PocketEssentials and QuestieDB, in place of
   the old ones) and log in. Reload once with **Reload now** if the settings ask
   for it. The Quick Menu tab should be there; your old Chat picker choice is
   carried over (picker On: Talk in and Whispers On; picker Off: all off).
2. Switch these experimental rows On (they are Off until you do; the fight
   rows from 0.28.0 are still untested in fights): **Chat fight notice**,
   **Debuffs drawn by the game**, **Low-health colour**, **No tooltips in
   fights**, **Quiet red errors**, **Smaller stun alert**, **Quest mob marks**,
   **Spot your target**, **Fade other nameplates**, **Fade teammates out of
   range**, **Queue and invite alert**, **Mount square** (Quick Menu tab), and
   **Chat background** (Chat tab). Enemy nameplates must be switched on in the
   game's options for the three nameplate rows. Reload once more if a row asks.
3. Play as you like, including at least one fight, and a group if you can
   manage one.
4. Open a quest's menu in the quest log once, and open the chat tab's **Font
   Size** menu once. Neither has been opened on the device yet; the log says
   how the menu background fared.
5. Open Map size, set it to **110**, tap **Reload now** and look at the target
   buttons, the LB/RB wheel pieces and the swing timers next to the map. Then
   set **120**, reload, and look again. A line under the row says the map covers
   nearby pieces above 110 on the round map and above 100 on the square map (so
   with the square map you see it already at 110); that is expected, and it says
   to switch on **Arrange it yourself**.
6. When a game Battle.net notification shows (a friend coming online), take
   **one screenshot** with it showing, so we can see the PE button next to it.
7. When you stop: Settings, **Help**, the **Save the log (reloads)** row, button
   **Save**. Send `SavedVariables/PocketEssentials.lua` and the screenshots in
   one folder. Tap **Flag this** (Help) if something looks wrong, and take a
   screenshot right then.

**Things to notice while you play.**

- Chat background: the row shows Off, Light, Medium or Dark; Light is 25%,
  Medium 40%, Dark 60%. If an earlier test left it too dark, it is Light now.
  Each change needs one reload. A colour you set in the game's own colour picker
  shows as "Custom (NN%)" and is left alone.
- Chat background showing "Custom (NN%)": that is a fifth button on a row sized
  for four at your screen size. Look at the row and say if it is cut off.
- Quick Menu: the PE button opens the window with the pieces you switched on;
  with none on it opens the settings. Quick messages still go to your group,
  else Say.
- Map size 100 and 110: the target buttons slide outward and the wheel pieces
  lift, with nothing overlapping the map up to 110 on the round map and up to
  100 on the square map. Above that (110 on the square map) the line under the
  row shows and the map can touch nearby pieces. Look closely at the wheel icons; they
  are the one thing checked only on the screen. With Spell panels at 110 or
  120 the target buttons already sat a little over the inner diamonds' top
  edge before; sliding outward makes it a little wider.
- PE button: with the Screen layout on, Slim bars and Place the game's timers on,
  Controls reminder Off and the button unmoved, it sits clear of the Battle.net
  notification, higher than in 0.28.0, with room to spare in case the
  notification sits higher than worked out.
- Everything from test 42 that was not yet seen in a fight: the fight notice,
  game-drawn debuffs, low-health colour, no tooltips, quiet red errors, smaller
  stun alert, quest mob marks, spot your target, fade other nameplates, fade
  teammates, queue and invite alert.
- Throughout: no "blocked action" or "Interface action failed" line in chat
  that you did not see in 0.27.0, and no error popup.

**Reading it afterwards** (on the computer):
`scripts/read-log.sh --report <the folder>`; for the menu background,
`--grep "menu"`; for plates, `--grep "nameplate"`.

**Known limits.**

- Everything in this build is new and unproven on the device. The unverified
  game calls are listed with their worst case in `docs/ARCHITECTURE.md`
  ("Unverified API", rows marked "New in 0.29.0").
- The Battle.net notification's place is worked out from the game's source,
  not seen; the screenshot settles it.
- A second character with no record of our last chat background write gets the
  account's choice at its first login.

### 44. Version 0.30.0: quests that hand themselves in, the Social tab, chat kept over a reload, and a graphics card

**0.30.1 (2026-12-19).** Test 44 is run with 0.30.1, which is 0.30.0 with the settings
regrouped and nothing else: on each tab the proven helpers first, then a section titled
**Experimental** with the ones not yet proven on the handheld (Social and Combat start
with it), and inside a proven card its experimental rows last, under a small
**Experimental** heading. Nothing switches on or off and no saved setting changes. While
you play, glance at each tab once: every card and row from 0.30.0 should still be there,
only in a new place. 0.30.1 also adds a short grey line under most rows saying what it
does, and renames four rows: **Pause without the Gamepad UI** (was Step aside without the
Gamepad UI), **Frame rate limit** (was Frame cap), **Blue quest areas** (was Blizzard blue
quest haze) and **Use the Pocket layout** (was Use my layout). Say if any line is unclear.

**0.30.2 (2026-12-20).** For a controller in Switch style (A on the right, X on top): on the
Screen layout tab set **Button style** to **Switch** and reload. Then press each face button
once, with nothing held, with LT held and with RT held: the spell picture that answers should
be the one in the same place as the button pressed. At **Xbox** (the default) nothing differs
from 0.30.1. Spec `docs/superpowers/specs/2026-12-20-0.30.2-button-style.md`.

**0.30.3 (2026-12-21).** The Help tab's test switch **Chat: A only** is gone, so a tap on Say,
Party, Guild or Yell in the Quick Menu always sets that channel. In the Quick Menu, Talk in:
tap **Guild**, press A, type, send. Tap **Say** and send. Reply to a Battle.net friend's whisper
with the game's own Reply, then tap **Say** again and send: that message must go out in Say
("says:"), not to the friend. Send two or three in a row each time and say if a later one
does not go. `read-log.sh <file> --grep "chat:"` shows `picked Say` with no "A only" line.
Spec `docs/superpowers/specs/2026-12-21-0.30.3-chat-picks-set-the-channel.md`.
Battle.net whispers (same build): have a Battle.net friend whisper you. The Quick Menu lists
them at the top of the whispers with a blue BN, the mark and the badge. Tap them, press A, type,
send: the friend gets it ("To <name>:"). Then tap **Say** and send: it goes to Say. Reload: the
friend is still listed and a tap still reaches them. Say if the button shows a code like
`|Kq12|k` instead of the name. Spec `docs/superpowers/specs/2026-12-21-battle-net-whispers.md`.
Chat deep trace (same build): switch **Chat trace** On (Help tab, Report a problem) and play as
usual. When chat stops sending: tap the PE button, then **Flag this**, then reload, and send the
saved file the same day. `read-log.sh <file> --grep "chat:"`; the `STUCK SIGN` and `after` lines
around the Flag line show where it sticks. Spec `docs/superpowers/specs/2026-12-21-chat-deep-trace.md`.
Probe 0.10.0 (same download, `PocketProbe.zip`): open the probe (the Probe button under the XP
bar, or `/probe`), press A or tap **Check everything** out of a fight and wait: the game reloads
by itself when step 1 is done. Then pull a mob and tap the round amber **Fight** button. After
the fight tap **Save results** (the Probe button). Send `PocketProbe.lua`;
`scripts/read-probe.sh <file>` shows the results. Spec
`docs/superpowers/specs/2026-12-21-probe-check-everything.md`.

**0.30.4 (2026-12-21, same download).** General tab: **Show experimental features** is Off; the
Experimental sections are gone except for what you have switched on. Switch it On: everything is
back. Mount square is no longer marked Experimental. Pull a mob and open the Quick Menu: the
channel and whisper buttons are dimmed and the headings say "after the fight"; tap Say: a note
says to try again when the fight ends, and chat does not open. After the fight open the Quick
Menu again, tap Say, press A: chat opens. Spec
`docs/superpowers/specs/2026-12-21-0.30.4-experimental-switch-and-fight-picks.md`.

**0.30.5 (2026-12-21).** Settings → General → Show experimental features On. Quests tab, under
Blue quest areas (at Hide): turn on one **Outline test** at a time, reload, look at a quest area
on the minimap, and say which one makes the pale outline go (or none). Turn the others Off
between tries (Off needs a reload). Spec `docs/superpowers/specs/2026-12-21-0.30.5-minimap-outline-tests.md`.

**0.30.6 (2026-12-22).** Focus a walking turn-in (Horde: Rexxar, quest 6601 "Ascension..."; or
any quest in the scan list `docs/superpowers/ideas/2026-12-22-quest-scan-walkers.md`): the world
map shows the route as a line with one icon, the minimap a trail of dots, the arrow points at the
nearest part. Focus a dungeon step (e.g. 6602): the arrow says "Inside Blackrock Spire" while it
points at Blackrock Mountain. With seven or more buffs, none sits on the chat's typing line (they
sit in the strip above your pet's bar). Screen layout → More settings: Pet buffs On and Debuffs
drawn by the game On; pull a mob with your DoTs on it and your pet fighting: do the pet's icons and
your debuffs on the target stay once the fight starts? (A screenshot mid-fight; the probe's round
Fight button while your DoTs are up.) Big cooldowns: In fights only hides the four icons on the
target's side out of combat.
Screen layout: tap Arrange twice (reload) and the move window opens by itself; "Back to the
built-in spots" twice puts everything back. Quick Menu (Show experimental features On, Dungeon
reset On): outside a dungeon tap Reset dungeons, answer the game's box with A. Spec
`docs/superpowers/specs/2026-12-22-0.30.6-walking-npcs-and-buff-row.md`.

Not yet tested on a device. One build on top of 0.29.0, so it also carries test 43's
steps that are still open. Like tests 41 to 43 there is no checklist to walk: you set up
once, then play for as long as you like, and the files come back. The Debug log is on by
itself in this test build. Every new switch is Off until you turn it on.

**What changed, in short.** Things that act without a button press now follow nine
written rules (PRD.md): never in a fight, one try, never choosing for you, and so on.
**Auto turn-in** and **Auto accept quests** (Quests tab) hand in and take quests; turn-in
never picks a reward for you. A new **Social** tab has five switches (decline duels from
strangers, accept invites from friends and guild, accept summons, accept resurrections,
decline invites from strangers). Auto repair and bag sorting wait out a fight. The bag
window can show a **Free slots number**. **Keep chat over a reload** (Chat tab) brings
back the last 100 chat lines. **Reading text size** (Quests tab) makes quest, mail and
book text bigger. **Class colours** (Screen layout, More settings) colour friendly
players' health on our bars. A **Graphics steps** card (Game fixes tab) has a "Lighter on
the handheld" button and a way back. The restriction probe is 0.9.0.

**Set up once, then play.**

1. Update **both** addons, PocketEssentials and PocketProbe, and restart the game
   completely. (QuestieDB stays as it is.)
2. **Probe first.** In town, out of a fight, with no invite, duel, quest window or vendor
   open, open the probe (Game calls 1 and Game calls 2, and the Graphics tab). Press the
   new buttons one at a time, in this order: **List the graphics settings**, then **May an
   addon call** DeclineGroup, AcceptGroup, CancelDuel, AcceptResurrect, ConfirmSummon,
   CompleteQuest, GetQuestReward, AcceptQuest and RepairAllItems, then **Does ChatFrame1
   have BackFillMessage?**, **Read the quest auto-accept and PvP answers** and **Look at
   the shapes of names**. Each "May an addon call" button may show the game's "blocked
   action" box once. **That is expected: it is what the button is for.** Tap Ignore and
   go on. Write down which ones showed the box. The "May an addon call" buttons refuse in
   a fight: if one reads "not run: in a fight", press it again once the fight is over.
3. Switch on the rows you want to try, by tab: **Quests:** Auto turn-in, Auto accept
   quests, Reading text size (a size above Normal). **Bags:** Free slots number (needs Bag
   sorting On). **Chat:** Keep chat over a reload. **Social:** any of the five. **Screen
   layout, More settings:** Class colours (needs the slim bars). **Game fixes:** Graphics
   steps. Also the test 43 rows from your list if they are still Off. Reload if a row asks.
4. Play. Along the way:
   - Hand in one quest that offers a **choice of reward**: it must stop and leave the page
     to you. Hand in one that has **no choice**: it should be handed in by itself.
   - Talk to an NPC who offers several quests with Auto accept on.
   - Visit a vendor with Sell junk and Auto repair on.
   - Reload once with Keep chat over a reload On and look at the chat afterwards.
   - Press **Lighter on the handheld**, look around, then press **Back to the game's
     settings**.
   - If a friend is around: have them invite you with the Social switch on. Say whether
     the game's own box **stayed on screen** after the addon accepted, for each kind of
     box you see (invite, summon, resurrection, duel).
   - After the addon joins a group for you, **stay in that group for more than 65
     seconds**: a log line at 65 seconds checks that you were not dropped from it.
5. Test 43's leftovers, if you have not done them: a fight with the held-back 0.28.0 rows
   on, the quest log's menu and the chat tab's Font Size menu opened once, Map size at 110
   and then 120 (after a reload each), one screenshot with a Battle.net notification
   showing, and enemy nameplates switched on in the game's options.
6. When you stop: Settings, **Help**, **Save the log (reloads)**, **Save**. Send both
   saved files, `SavedVariables/PocketEssentials.lua` and `SavedVariables/PocketProbe.lua`,
   and any screenshots in one folder. Tap **Flag this** (Help) if something looks wrong,
   and take a screenshot right then.

**Things to notice while you play.**

- Auto turn-in: one line "Handed in: <quest>" per quest. A quest with a reward choice,
  gold or currency to pay, or a bag with no room stays open for you, with a line saying
  why only when the bags are the reason. The game's quest window is never closed for you.
- Auto accept: one line "Accepted: <quest>" per quest; after five, "...and left the rest."
- Social: each acceptance shows a line with a 3-second wait first ("Joining the group in
  3 s.", "Summon to <area> in 3 s.", "Accepting the resurrection in 3 s." or 8 s). You can
  still decline on the game's own box in that time. The two declining switches act at once,
  with one line each: "Declined a duel from a stranger." and "Declined a group invite from
  a stranger."
- **A game box that stays on screen.** The game hides the resurrection and duel boxes by
  itself. The one that will very likely stay up is the **invite box**, after the addon
  accepted or declined an invite for you: up to 60 seconds, and its Decline button still
  works. Leave it (it goes by itself), or press B to close it. Either way, tell us what
  happened: whether it stayed, for how long, and what pressing B did if you pressed it.
- A row that reads "Stopped: the game refused it. It tries again after the next Pocket
  Essentials update." means the game refused that call once; the game's own message showed
  once and the switch stopped acting.
- Free slots number: next to the Sort button on the bag window, only with Bag sorting On.
- Chat after a reload: older lines appear behind an "-- earlier --" line. Check that you
  can still type in chat afterwards.
- Reading text size: look at a quest, a mail and a book (Normal, then Largest). Say which
  follow and whether Largest is too big for the quest window.
- Graphics steps: only the rows this device allows are shown; "Back to the game's
  settings" puts back only what the addon changed.
- Throughout: no error popup, and no new "blocked action" line you did not expect.

**Reading it afterwards** (on the computer):
`scripts/read-log.sh --report <the folder>`; for details
`scripts/read-log.sh <PocketEssentials.lua> --grep <tag>` with the tag:
`questTurnIn`, `questAccept`, `duelDecline`, `inviteAccept`, `summonAccept`, `resAccept`,
`inviteDecline` (the "2s" and "65s" lines say whether the game's box was still up after
2 and 65 seconds), `repair`, `sellJunk`, `bags`, `chat` (the `chatKeep:` lines), `readText`
and `graphics`. Every quest automation line carries the text `questAuto:`; with both quest
switches on, the lines about the NPC's list are filed under the last one the game spoke to
(usually Auto accept), so `--grep questAuto:` finds all of them whichever switch wrote them.
The probe's answers: `scripts/read-probe.sh <PocketProbe.lua>`; a refusal is listed under
"Not allowed", the rest under "Readings and answers".

**The social "lists" line.** The first time a declining switch (Decline duels, Decline
invites from strangers) looks at a request in a session, the log has one line
`social: lists friends=... guild=... bnet=...` (`--grep "lists friends"`). It says whether
the addon can tell a stranger on this client:

- `friends=loaded` / `not yet`: whether the friends list had answered. "not yet" at the
  first request only means it was early; the switches let requests through until it answers.
- `guild=loaded` / `not yet` / `not in a guild` / `function missing`: "function missing"
  means this client lacks a guild call the addon needs, so while you are in a guild the
  declining switches can never act (they cannot rule out a guildmate).
- `bnet=connected` / `not connected` / `unreadable`: anything but "connected" means the
  declining switches never act while it stays that way (they cannot rule out a Battle.net
  friend). If it says this every session, that is what this client does.

The "let through: cannot tell ..." lines name which list or check could not answer for that
request. The probe's **Look at the shapes of names** answer also says whether the friends
and guild functions are there and what Battle.net reports (`BNConnected: true` / `false` /
`missing` / `unreadable`).

**Known limits.**

- Everything new is unproven on the device. Unverified game calls and their worst cases
  are in `docs/ARCHITECTURE.md` ("Unverified API", rows marked 0.30.0).
- The probe reads "allowed" for a call the game ignores silently (no event, no box).
- The probe's panel has twelve tabs, each shown on one line; look at whether they are easy
  to tap.
- The addon never closes the game's own boxes, so the invite box can be left on screen
  after an automatic accept or decline (see "A game box that stays on screen" above);
  closing them safely is the first idea in
  `docs/superpowers/ideas/2026-12-17-backlog-after-0.30.0.md`.

### 45. Version 0.30.8: the quest list kept away in fights, status icon size, other guides' refusals saved, a much bigger debug log

Spec `docs/superpowers/specs/2026-12-26-0.30.8-holiday-feedback.md`. This is a test build: the
Debug log switches itself on. Play as normal and send the saved file afterwards.

**Result, from the owner's saved file of 2026-12-28** (18 sessions and 192 fights on 0.30.8, no
errors of ours, no self-check failure):

- Step 1, the quest list in a fight: **worked**, over all 192 fights. The d-pad question was
  not answered.
- Step 2, Status icon size: ran at 150% the whole time; 100% and 250% were not reported.
- Step 3, another addon's refused actions: **saved as meant.** 78 of them, all named for
  another guide addon by the game, none ours, in 8 bursts; 7 of the 8 bursts began at a quest
  hand-in with a reward choice. Test 46 asks whether our Auto turn-in plays a part.
- Step 4, the bigger log: reached 20% full, no trouble reported.
- Steps 5 to 7 (the quest list back in its own spot, Edit Mode, the settings with a large
  log): not reported.

1. **The game's quest list in a fight.** With the Quest list row On, take a quest with progress
   (kill or collect something) and go into a fight. The game's own quest list must never show,
   in the fight or when it ends. In the fight, tap the top right corner: the other guide's
   window should open, and again out of a fight. Then, in a fight, press d-pad up on the
   shortcuts bar and say what happens (it may jump to the list you do not see, as it could
   reach the seen one before).
2. **Status icon size.** Screen layout, More settings, **Status icon size**. Try 100%, 150%
   (the default) and 250%. Look at the resting zzz, the swords in a fight and the PvP marks
   (yours and your target's). Are they easy to read? Does anything overlap? From 150% the
   swords and the zzz may sit a little below the middle of the bar; say if that bothers you.
   At 250% your own PvP mark and the zzz's letters are a little smaller than full size on
   purpose, so they fit. A change shows at once; in a fight it shows when the fight ends.
3. **The game's "ignore or disable" window for another addon.** If it shows, there is nothing to
   do: with Catch all errors On it is now saved with the addon's name and what it tried. Keep
   playing and send the saved file (`scripts/read-log.sh <file> --errors` lists them).
4. **The bigger debug log.** It now holds 120,000 lines (about 10 MB) and replaces its oldest
   line when full. Play as normal with the Debug log On. Note any chat line saying the log is
   50%, 75% or 90% full, or full, and when it came. At the next login after 75% there is one
   reminder. Also say whether logging out, reloading and logging in feel slower once the log is
   large. `scripts/read-log.sh <file> --report` says how full the log is.
5. **The quest list comes back in its own spot.** After changing any Screen layout row, or
   moving a piece in Arrange, switch the Quest list row Off. The game's quest list must be back
   in its own spot, not pushed into a far corner of the screen.
6. **Edit Mode with the Quest list row On.** Open the game's Edit Mode. Is the quest list
   visible and in its place? Close Edit Mode: is it gone again?
7. **Your settings with the bigger log.** Before the first long session with this build, keep a
   copy of the saved settings file (`PocketEssentials.lua` in the game's saved variables). Once
   the log is large, reload and check that your settings are all still there. A saved file too
   large for the game to read would reset them; 120,000 lines is well inside the known limit,
   and this confirms it.

### 46. Version 0.31.0: the real screen size, nameplate marks mended, a chat window note, a lighter log, probe 0.11.0

Not yet tested on a device. Spec `docs/superpowers/specs/2026-12-28-0.31.0-stabilise.md`. This
is the first "stabilise" build: nothing new to learn, only things mended, proven or removed.
Like the tests before it there is no checklist to walk: set up once, play as long as you like,
send one saved file. The Debug log is on by itself in this test build.

**What changed, in short.** The layout now reads the size your screen really has, so at UI
scale 110% the large timer icons and the tracked buff icons stand where they belong (they were
62 units too far right). The two nameplate rows that never drew anything are mended. Chat says
so when one of the game's chat windows is out of place. The Debug log stopped repeating itself.
Fade other nameplates and the chat stuck check are gone. Six rows you use every day left the
Experimental section.

**Set up once (about five minutes).**

1. Update **both** addons, PocketEssentials and PocketProbe (QuestieDB stays), and log in. The
   addon asks **once** for a reload, at UI scale 110% always, and at 100% when the chat's new
   whole-line height is not 170 at your chat text size (most text sizes): a chat line says "The
   Screen layout was updated". Open the settings and tap **Reload now**. It must not ask again
   at later logins. (It asks once more after you change the UI scale or the chat text size.)
2. **Three looks, standing still:**
   - the **large timer icons** by your target and the **tracked buff icons** above your pet's
     bar: do they line up with the target bar and with the end of your bar now?
   - the **chat's top line**: is it whole, not cut in half?
   - a target with a **long name**: is more of the name shown than before?
3. **Nameplates.** In the game's options switch enemy nameplates on. In our settings: General,
   **Show experimental features** On; Quests tab, **Quest mob marks** On; Combat tab, **Spot
   your target** On.
4. Quests tab: **Auto turn-in** Off for now. Screen layout, More settings: **Debuffs drawn by
   the game** On.
5. Help tab, Report a problem: switch **Chat trace** On (it may be On already). Without it the
   log has no `sent (type ...)` lines and the report cannot count Sends with 0 letters. Tim
   does the same.

**Then play. Along the way:**

6. **Nameplates:** is there a small yellow **sword** on mobs you need for a quest, and a bright
   **arrow** over the mob you have targeted? Look once out of a fight and once in one. A
   screenshot of each is the best answer.
7. **Hand in a few quests that offer a choice of reward**, with Auto turn-in still Off. Does the
   game's "Interface action failed because of an AddOn" message, or its "ignore or disable"
   window for the other guide addon, still come? Nothing else to do: it is saved either way.
8. **One fight with your DoTs on the target:** do your debuff icons stay on the target through
   the whole fight (Debuffs drawn by the game)?
9. **Outline tests** (Quests tab, under Blue quest areas at Hide): switch one on, reload, look
   at a quest area on the minimap, switch it off, reload. Once for each of the three. Say which
   one, if any, removes the pale outline.
10. **The probe (0.11.1).** Stand near a creature with it targeted and enemy nameplates on.
    Open the probe, tap **Check everything**, wait for the status to say it is done, tap
    **Save** (the game reloads). Then get into one fight of 20 seconds or more: the fight check
    starts by itself (one yellow "Interface action failed because of an AddOn" line is
    expected). After the fight tap **Save results**.
    The chat window says "Pocket Probe: fight check running, about 20 seconds." when it starts
    and "fight check done" when it ends; if the fight was too short it says so and runs again
    in your next fight. The panel's status says what is still waiting (a vendor, a quest window
    and so on); those run by themselves the first time you meet one, so just keep playing.

    A pet, a party member, a debuff on you and a friendly player in view (friendly nameplates
    on) fill more rows if they are there at the first tap. The probe never reloads by itself
    any more (the game refuses that): only your tap on Save or Save results does. In the fight,
    keep the mob targeted. Still unanswered
    after that, each behind its own button because it really acts or needs your answer:
    the nine "May an addon call ...?" trials (Game calls tab), the three vendor trials that sell
    or repair, the four guided bar trials, the two guided picture trials and the whisper trial.
    `scripts/read-probe.sh <PocketProbe.lua>` prints "What the game lets an addon do" (244 rows,
    out of a fight and in one), the "Open questions" table (our own piece on a nameplate, a cast
    button and a tap-to-target button moved in a fight, a bar filled from a hidden value, debuffs
    to dispel on you and a teammate, quick slots) and "Still unanswered".
11. **If you have a shaman:** log in with a totem up, out of a fight, and look whether the
    totem's slot counts down.
12. **If you have 15 minutes:** open the probe's panel and tap **Start recording** in its title
    bar (when the title bar already says "Recording", it started by itself at login), then
    play as usual: five fights of half a minute or more using both triggers (one against three
    or more enemies), a walk through a town with enemy and friendly nameplates on, two quests
    taken and one handed in, the world map opened and closed, the bags opened, one reload in
    the middle; then open the panel again, tap **Stop**, and log out. Read with
    `scripts/read-probe.sh <PocketProbe.lua> --perf`.
13. When you stop: Settings, **Help**, **Save the log (reloads)**, **Save**. Send
    `SavedVariables/PocketEssentials.lua` and `SavedVariables/PocketProbe.lua`, and any
    screenshots. Tap **Flag this** (the PE button's window, or Help) whenever something looks
    wrong, and take a screenshot right then.

**For Tim.**

1. Update both addons, switch **Chat trace** On (Help tab, Report a problem; it may be On
   already) and play as usual. (You will most likely get the one reload prompt of step 1 above
   too, also at UI scale 100%: the chat's new height asks for it.)
2. The first time you pick a channel in the Quick Menu, a chat line may tell you that one of
   your chat windows is out of the chat's tab row. That is the note working.
3. **If the typing line shows in the wrong place again:** first tap the PE button and **Flag
   this**, and take a photo or screenshot. Then put it right in the game's own menu: **Options,
   Social, Reset Chat Positions**.
4. Send your saved file (`SavedVariables/PocketEssentials.lua`) after that session.

**Things to notice while you play.**

- No error popup, and no "blocked action" line that names Pocket Essentials.
- At 110% a few pieces are known to lie on each other and are only reported in this build: the
  **buff timer bars** over your bar and your pet's bar and buffs; the **focus frame** and the
  game's quest list (only while that list shows); in a party, **teammate 4** and the outer left
  spell panel; in a raid, the **XP bars** and the raid frames. The log lists them. Say which of these bothers you most: they are the first items of the mockup round.
- The rows No tooltips in fights, Free slots number, Status icon size, Quiet red errors, Smaller
  stun alert and Chat background now sit among the proven rows of their tabs. Nothing about them
  changed.
- The row Fade other nameplates is gone, and the Quick Menu no longer has a "Fix chat (reload)"
  button.

**Reading it afterwards** (on the computer): `scripts/read-log.sh --report <the file or folder>`
first: sessions, errors, self-checks, and the new "chat typing" line (opens, opens with a Send,
Sends with 0 letters, empty closes over 10 seconds). Then
`scripts/read-log.sh <PocketEssentials.lua> --grep "<tag>"` with this round's tags:

- `screen:` the size the layout was drawn for (`screen: UIParent 1241.2 by 698.2, scale ...;
  plan drawn for ...`), what does not fit (`screen: 4 not fitting: ...` or `screen: every piece
  fits`), and any change in the session (`screen: changed ... placed again` or `held for after
  the fight`).
- `typing line` which chat window the typing line belonged to at each pick, and where it was.
- `sent (type` every Send with its number of letters; a Send with 0 letters is the keyboard
  fault of the handheld's controller app showing again.
- `totems:` a totem's time: which step failed and what was done instead.
- `marks anchored` whether the nameplate marks hang on the health bar or on the plate.
- `check: FOUND` every self-check finding: `layout-screen-small`, `chat-window-loose`,
  `chat-box-astray` are this round's.
- `chat height:` the chat's line as it was read at login and the height planned for it; when
  it could not be read, why, and that the chat keeps the height it has.

A `screen: changed` line right after a login you did not cause, or two different
`chat height: one line is` values on two logins: stop and send the file.

`scripts/read-log.sh <file> --errors` lists the other guide addon's refused actions, if any
came. The probe's answers: `scripts/read-probe.sh <PocketProbe.lua>`.

**Known limits.**

- Everything in this build is unproven on the device. The unverified game calls and their worst
  cases are in `docs/ARCHITECTURE.md` ("Unverified API", rows marked 0.31.0).
- The overlaps at 110% are reported, not fixed (`docs/SCREEN-MAP.md`, "Smaller screens").
- The chat window note rests on one photo; Tim's saved file decides whether that was the cause.

### 47. Version 0.32.0: tap a teammate to target, a sign for what you can dispel, teammate boxes that fit

Not yet tested on a device. Spec `docs/superpowers/specs/2026-12-28-0.32.0-healer-taps-and-dispel.md`.
Two players in one party, the healer's device decides. Set up once, then play; no checklist to
walk. The Debug log is on by itself in this test build. The probe is unchanged (0.11.1).
The build to test is **0.32.1**: 0.32.0 with four fixes from its review, before any device saw
it (a sign that stayed on a box after the party changed, reads nobody needed, two log lines that
prove more, and this section corrected).

**What is new, in short.** Two switches for the healer, both Off until you turn them on:
**Tap a teammate to target** (a tap on a teammate's box targets that player, also in a fight)
and **Show what you can dispel** (the box takes the colour of a harmful effect your character
can remove, with a small sign in its corner). And one thing without a switch: the teammate
boxes are now as wide as the room in front of the left spell panel, so at UI scale 110% the
fourth box no longer lies on the panel.

**Set up once (two minutes).**

1. Both players update PocketEssentials to 0.32.1 and log in. Join one party.
2. On the **healer's** device: Settings, General, **Show experimental features** On. Then
   Screen layout, **More settings**: **Tap a teammate to target** On and **Show what you can
   dispel** On. (Both need Teammate boxes, which is On unless you switched it off.)
3. The other player needs no switch. He may turn them on too; it changes nothing for the test.

**Then play together. Along the way, on the healer's device:**

4. **Tap a box out of a fight.** Does the game target that teammate? Then **tap a box in a
   fight**. Same question. A screenshot of each with the target showing is the best answer.
5. **A teammate leaves the party and joins again during a fight.** Does his box come back, and
   does a tap on it target him?
6. **Switch Tap a teammate to target Off during a fight.** Taps still target until the fight
   ends; after it they do not. That is how it is meant: the game lets nothing about these
   buttons change in a fight. Switch it On again afterwards.
7. **With taps On, in a party, open a window of the game's that lies over the teammate boxes**
   (the bags, or the character window) and tap it where the boxes are: the window must get the
   tap, not a teammate.
8. **A teammate with a magic, curse, poison or disease effect** that your character can remove,
   once out of a fight and once in one. Does his box get an edge and a light wash in the kind's
   colour (magic blue, curse purple, poison green, disease brown) and a small sign in the top
   right corner? Is all of it gone the moment you dispel it? A screenshot of each kind you meet.
9. **At UI scale 110%** (the owner's size): do the four boxes end before the left spell panel?
   A screenshot with four teammates, or with as many as you have.
10. When you stop: Settings, **Help**, **Save the log (reloads)**, **Save**. **Both** players
    send `SavedVariables/PocketEssentials.lua`, and the screenshots. Tap **Flag this** (the PE
    button's window, or Help) whenever something looks wrong, and take a screenshot right then.

**Things to know.**

- A character with nothing to dispel with (no cleansing spell learned) sees **no sign at all**.
  That is by design: the game only reports effects your character can remove. A healer who can
  remove magic but not curses sees the sign for magic and none for a curse.
- No error popup and no "blocked action" line that names Pocket Essentials should come, least
  of all in a fight. If one does, Flag it: that is the most important finding of this round.
- Switched On for the first time in a fight, both switches start when the fight ends.
- In a raid the teammate boxes hide, and the signs with them. The tap buttons hide with them
  out of a fight. When a raid forms **during** a fight, the four tap buttons stay where they
  were, unseen, until the fight ends: a tap on that spot still targets until then.
- A tap follows the game's own rules. With a spell waiting for a target, the tap casts it on
  that teammate.
- With an item on the cursor, the tap drops it on that teammate.
- After a teammate leaves, the one who moves up into his box must not keep his sign (fixed in
  0.32.1). If a box shows a sign for an effect its teammate does not have, Flag it.
- The boxes are narrower on a smaller screen: 66 wide at UI scale 100%, 51 at 110%, 43 at 120%.

**Reading it afterwards** (on the computer): `scripts/read-log.sh --report <the file or folder>`
first: sessions, errors, and the self-checks, with two new ones: `taps-not-made` (the switch is
On, the boxes run, and no button was made) and `dispel-refused` (the game refused its own aura
box, so the sign is drawn by us and is missing in fights). Then:

- `scripts/read-log.sh <PocketEssentials.lua> --grep "taps:"`: `4 buttons made`; `on: a tap on
  a box targets that teammate`; every tap with its count and `in a fight`, or out of a fight `out of one, target
  changed` or `out of one, target not changed` (0.32.1: whether the target was that teammate
  right after the tap; `target not known` when the game gave no usable answer);
  `party3 shown by the game (in a fight)` when a teammate joined in a fight; `waits for the
  fight to end (...)` when something had to wait; `<call> refused: <error>` when the game
  refused a call.
- `scripts/read-log.sh <PocketEssentials.lua> --grep "dispel:"`: `drawn by the game`, or `the
  game's box refused: ..., drawn by us`; for each teammate what our own read got, `party1 read
  plain / hidden / refused / none`, `in a fight` or `out of one` (the answer to what the game
  lets an addon read in a fight; 0.32.1: only in a party and only for a teammate who is there,
  so an empty place has no line); `the sign takes no taps`, or `the sign may take taps: ...`
  (what the sign's button answered about the mouse, once a session); `signs this session: magic 2, curse 0, poison 1, disease 0`
  when the boxes stop.
- `--grep "boxes "`: `boxes 51 wide`, the width the teammate boxes were placed at.

What decides the round: taps that target in a fight with no refused action in the log; a sign
that shows and goes in a fight; and what the `read` lines say in a fight.

**Known limits.**

- Everything in this build is unproven on the device. The unverified game calls and their worst
  cases are in `docs/ARCHITECTURE.md` ("Unverified API", rows marked 0.32.0 and 0.32.1).
- The sign shows the first effect you can remove; a second one on the same teammate shows when
  the first is gone.
- A sign above a friendly player's head is not in this round.

### 48. Version 0.33.0: an ammo and shard count, and combo points that turn gold at five

Not yet tested on a device. Spec `docs/superpowers/specs/2026-12-29-0.33.0-count-and-combo-max.md`.
Set up once, then play; no checklist to walk. The Debug log is on by itself in this test build.
The probe is unchanged (0.11.1). A hunter, a warlock and a rogue (or a druid in cat form) each
show one part; test with whichever of them you have.

**What is new, in short.** One switch, Off until you turn it on: **Ammo and shard count**, a
small box under the left end of your bar with the picture of your arrows, bullets or soul
shards and how many you have, red when you run low. And one thing without a switch: the combo
gems above your target's bar turn **gold at five points**.

**Set up once (one minute).**

1. Update PocketEssentials to 0.33.0 and log in.
2. Settings, General, **Show experimental features** On. Then Screen layout, **More
   settings**: **Ammo and shard count** On. (It needs Slim bars, which is On unless you
   switched it off.)

**Then play. Along the way:**

3. **On a hunter with ammo equipped:** is there a small box under the left end of your bar,
   with the ammo's picture, a thin line, and the number? Does the number go down as you shoot?
   A screenshot.
4. **Under 200:** shoot (or move ammo to the bank) until you have fewer than 200. Do the box's
   edge, the line and the number turn red? Buy more: do they go back to black and white?
5. **Nothing equipped:** take the ammo out of its slot. The box should show no picture and a
   red 0. Put it back.
6. **On a warlock:** is there a box with the soul shard's picture and how many you carry? Use
   them up or destroy them: at none, a red 0 with the picture dimmed. **If the warlock gets no
   box at all, that is a finding, not a mistake of yours:** it means this game keeps shards
   another way, and the log will say so.
7. **On any other class** (a warrior, a mage): no box, and nothing else changes.
8. **On a rogue or a druid in cat form:** build up to five combo points on a target. Do all
   five gems turn gold at the fifth point, and go back to red after the finisher? A screenshot
   at four and one at five, in a fight.
9. **Switch Ammo and shard count Off** (also once during a fight): the box goes at once. On
   again: it is back at once.
10. **At UI scale 110%** (the owner's size): does the box sit clear of everything around it? A
    screenshot. If you use Arrange: move "Slim bars, you and pet" and see that the box moves
    with your bar.
11. When you stop: Settings, **Help**, **Save the log (reloads)**, **Save**. Send
    `SavedVariables/PocketEssentials.lua` and the screenshots. Tap **Flag this** (the PE
    button's window, or Help) whenever something looks wrong, and take a screenshot right then.

**Things to know.**

- The box is to look at only: a tap goes through it, and it has no tooltip.
- A white `?` in place of the number means the game hid the number from addons at that moment.
  If you see it, note whether you were in a fight.
- No error popup and no "blocked action" line that names Pocket Essentials should come. If one
  does, Flag it.
- Whether your class has a count is read once when you log in (or when you first switch the
  row On). A class that gets a ranged weapon later needs a reload for the box to appear.
- A druid has a thin mana strip in the same place while in a form. A druid never has a count,
  so the two never meet.

**Reading it afterwards** (on the computer): `scripts/read-log.sh --report <the file or folder>`
first: sessions and errors. Then:

- `scripts/read-log.sh <PocketEssentials.lua> --grep "count:"`: `shown for ammo` or `shown for
  shards`; `low` each time the count turned low; `not for this class`; `no soul shard item
  found` (a warlock on a client without the classic shard item); `the number is hidden`; `the
  ammo slot could not be read`; `<call> failed: <error>` or `<call> is missing on this client`
  when the game refused or lacks a call; `off: switched Off`.
- `--grep "combo:"`: as before (`shown for rogue`, `hidden (no target)`); `the points could not
  be shown` if the game refused the count for a gem, its glow or its gold fill.

What decides the round: a count that follows your ammo or shards with no error, red at the
right moment; and five gold gems in a fight.

**Known limits.**

- Everything in this build is unproven on the device. The unverified game calls and their worst
  cases are in `docs/ARCHITECTURE.md` ("Unverified API", rows marked 0.33.0).
- The soul shard is looked up by the classic game's item number. If this game changed it, the
  warlock's box stays hidden until the number is corrected.
- The spec's gold bar over "the small combo points" is not built: that bar has not existed
  since 0.26.0, the points are always the five gems.

### 49. Version 0.33.1: lighter (same look, less work), probe 0.11.2

Not yet tested on a device. Spec `docs/superpowers/specs/2026-12-29-0.33.1-lighter.md`.
Nothing new to look at in this build: everything should look and behave exactly as in 0.33.0.
What changed is how much work the addon does while nothing happens. This test is one number,
read twice: once on 0.33.0 and once on 0.33.1.

**What is new, in short.** The addon now does its work only when something changed (your
position, a quest, a plate, a spell picture that is actually on screen). And the test tool
(PocketProbe 0.11.2) no longer records performance by itself: it records only after you tap
**Start recording** in its window.

**The number (ten minutes, the same way both times).** Use the same meter you used when you
saw about 5%, the same character, the same zone, the same settings switched On.

1. **Still on 0.33.0:** log in and go to a zone where you have several quests with icons on the
   minimap. Leave the probe as you had it. Stand still for one minute, nothing open, no
   target. Read the CPU number and write it down ("0.33.0, standing still: ...").
2. Still on 0.33.0: fight two or three monsters, and read the number during the fights
   ("0.33.0, fight: ..."). Then walk into a town or a busy place with many players and name
   bars, stand still for a minute, and read it again ("0.33.0, town: ...").
3. **Update PocketEssentials to 0.33.1 and PocketProbe to 0.11.2** and log in. Change no
   setting.
4. The same three readings in the same places: standing still in the quest zone, a fight, the
   town. Write them down the same way ("0.33.1, standing still: ...").
5. If the game stuttered with the probe enabled on 0.33.0: does it still? Play a few minutes
   with the probe enabled and **without** tapping Start recording.

**While you play, look for anything that is different from 0.33.0.** Nothing should be. The
places that were touched:

6. **Minimap quest icons and the quest arrow:** do the icons slide smoothly as you walk and sit
   on the right spots when you stop? Does the arrow turn and count down as before?
7. **Spell pictures:** hold the left trigger, then the right, then both. Are the pictures that
   come up right at once: the right spells, greyed when you cannot cast, the red range dot,
   the numbers (charges, reagents), the glow of a spell that is ready, the cooldown sweep and
   the darkening? Do this in a fight too, right after casting something.
8. **Enemy name bars** (if Quest mob marks or Spot your target is On): the sword on quest
   monsters and the arrow on your target, as before, also when new monsters come into view.
9. **Your target's bar:** kill something. Does it read **Dead** at once? Target a dead or
   ghost player if you meet one: the word and the grey or blue tint as before.
10. **In a group** (if you play in one): the teammate boxes' colours (class colour, grey when
    dead or offline) and the dispel signs as before.
11. When you stop: Settings, **Help**, **Save the log (reloads)**, **Save**. Send
    `SavedVariables/PocketEssentials.lua` and your six numbers. Tap **Flag this** whenever
    something looks different from 0.33.0, and take a screenshot right then.

**The probe (only if you want a recording).** Open the probe's window. Top right it reads
"Not recording: starts only with this button". Tap **Start recording** to record, **Stop** to
end. A recording goes on over a reload; logging out ends it, and it does not start again by
itself. Send `SavedVariables/PocketProbe.lua` as well if you recorded.

**Things to know.**

- A lower number standing still is the goal. The fight and town numbers may change less.
- If a number is higher on 0.33.1 than on 0.33.0, that is a finding: send it as it is.
- No error popup and no "blocked action" line that names Pocket Essentials should come. If one
  does, Flag it.
- If a spell picture shows the wrong thing for a moment right after you press a trigger, say
  which trigger and what was wrong (colour, dot, number, glow): those four are now copied when
  the picture comes up, not before.

**Reading it afterwards** (on the computer): `scripts/read-log.sh --report <the file or folder>`
first: sessions and errors. The log lines are the same as in 0.33.0. If a recording was made:
`scripts/read-probe.sh <PocketProbe.lua> --perf`.

What decides the round: the standing-still number on 0.33.1 against 0.33.0, with nothing
looking different.

**Known limits.**

- Nothing in this build was measured off the device; how much it saves is what this test finds
  out.
- Four parts of the plan were left as they were, or done only in part, because they would have
  changed what shows (the changelog lists them under "Not done").
- While you walk, a minimap icon can be up to half a pixel off until it next moves or you stop.

### 50. Version 0.35.0: the fixes from the session with Tim, probe 0.12.0

Not yet tested on a device. Spec `docs/superpowers/specs/2027-01-01-0.35.0-tim-session-fixes.md`
(its "As built" section says what differs from the plan). Three short sessions: Tim in a dungeon
as healer, the owner solo with a pet on the handheld, and one login on the desktop. Then the
probe, once, out of a fight. The Debug log is on by itself in this test build.

**What is new, in short.** The teammate boxes: health empties from the top, names are the first
name cut cleanly, and a steady gold outline marks the teammate you target. The small timer icons
make longer rows, and the boxes step up over a second row. The pet's name clears its strip, the
ammo count fits numbers over 999, the buff timer bars fit at 110%, and the PE button stands clear
of the game's raid panel. The Quick Menu's last line is three equal buttons. The quest arrow starts
at 90% and bag sort on the right stick. The minimap quest icons do less work standing still. The
probe (PocketProbe 0.12.0) has twelve new questions for the next two builds.

**First login (both players, every device).**

1. Update PocketEssentials to 0.35.0 and PocketProbe to 0.12.0, and log in out of a fight. With
   **Screen layout** and its **timers** row On, the layout is written once more (the longer row
   of small timer icons, and on the handheld at 110% the narrower buff timer bars), and one line
   comes in the chat: "The Screen layout was updated. Open the settings and tap Reload now to
   finish." No box pops up by itself. Do what the line says: open the settings and tap
   **Reload**. If you log in during a fight, the line comes after that fight. Log out and in
   again: the line should **not** come a second time. If it does, say so.
2. Settings, Help: make sure the **Debug log** is On (it is in a test build), so the saved file
   holds what happened.

**Tim's dungeon (as healer, in a party).**

3. **Target a teammate** (tap a box, or the left bumper). Does that teammate's box get a **gold
   outline**, steady, with nothing blinking? Target another: the outline moves. Target an enemy:
   it goes. Try it in a fight too.
4. **The flashing.** Does a box still flash when you target a teammate? If yes: when, in or out
   of a fight, and which box. Tap **Flag this** right then. The log writes a line for each target
   change onto a teammate out of a fight; that line is how we find the cause, so the saved file
   matters most this round.
5. **Health.** Does a teammate's health empty **from the top** of the box? Is the percent number
   readable, and the name in front of the fill? Settings, Screen layout, **Teammate health**:
   Sideways brings back the old look at once, Top to bottom the new one. Keep the one you like
   and say which.
6. **Names.** Is each box the teammate's first name? A long one should be cut at a whole letter,
   with **no dots** ("Badas", not "Bada..."). A name that reads as a different name is a finding:
   write it down.
7. **UI scale 120% (the owner, optional look).** This build is made for the game's UI scale at
   100% and 110%. At 120% a row holds six small timer icons and the buff timer bars still meet
   your bar; the addon reports it. A clean fit at 120% is planned for build 2.

**The owner's pet session (handheld, UI scale 110%, a pet class).**

8. **The pet's name** at **Text 16** (Screen layout): do the tails of y, g, p and q sit clear
   of the thin power strip under the pet bar? Try a pet with such a letter in its name.
9. **The buff timer bars** (the game's bars for your buffs, at the left wall): they are narrower
   now (53%). Are the names and times still readable, and is there a gap between them and your
   bar, the pet bar and the pet buffs?
10. **Ammo count over 999** (a hunter, Ammo and shard count On): carry more than 999 arrows.
    Does the whole number show, clear of the picture and the dividing line?
11. **More small timer icons than fit in one row** (the game's Cooldown settings: track more spells than
    fit in one row): outside a fight, do the teammate boxes move **one row higher** over the
    second row, with nothing lying on them? In a party with the ammo count On, boxes 3 and 4 are
    **shorter** (their top stays clear of the count). Tap a lifted box: does it target that
    teammate? Take the extra spells away again: the boxes go back and are full height. If the
    second row appears during a fight, the boxes wait for the fight's end.
12. **The quest arrow** should be a little smaller (90%). If you had set it to another size, it
    should be the size you chose.
13. **Bags:** open the bag and press the **right stick** in. It sorts.

**In a group (either player).**

14. **The PE button and the game's raid panel** (the panel at the left edge with the group type,
    the markers and "Restrict pings to"). With the panel **open**, the PE button should stand
    under it (or beside it), not on it. **Collapse** the panel to its small tab: the button goes
    back, clear of the tab. Leave the group: the button is at its usual spot. If you moved the
    button yourself in Move on screen, it comes back to your spot.

**Quick Menu (either player, Dungeon reset On).**

15. Open the Quick Menu. Is the last line **three equal buttons**: the mount (picture and
    "Mount"), **Reset dungeons** and **Flag this**? Mount up: it reads **Dismount**. Does
    "Reset dungeons" fit (on two lines is fine), and after one tap does **Tap again to reset**
    fit too?

**Minimap (either player, Minimap quest icons On).**

16. Walk **into a building or a cave** and out again: the quest icons keep their right spots.
    In the game's options flip **Rotate minimap** on and off: the icons stay right. (These two
    are now read only when the game says they changed, so they are the ones to watch. The zoom
    is still read all the time, as before.)

**Desktop (the owner, one login).**

17. Log in once on the desktop. Join a party if you can (step 14), look at the teammate boxes and
    the small timer icons (step 11). Then save the file (step 20): its `screen:` lines say what
    the layout saw.

**The probe (PocketProbe 0.12.0, once, out of a fight).**

18. Open the probe (the Probe button under the XP bar, or `/probe`) and tap **Check everything**
    out of a fight. Follow the few words beside the button until they say it is done (it may
    reload the game by itself, and it may ask for one fight).
19. On the **Graphics** tab, the row **New in 0.12.0: handheld questions**. Read its text first:
    - **Run** asks the new questions one after the other, out of a fight, and puts back what it
      changed. The two **Risky** ones run only with **Risky** On: one sets the controller's
      button pictures to **Reverse** (the Nintendo layout) and back; the other, in a party, **swaps two of the
      left-bumper party buttons for 30 seconds** (if a fight starts during those 30 seconds, it
      is fought with them swapped and they are put back when it ends). Do this one with a party
      that knows, not before a pull. If a fight starts, Run stops; run it again after.
    - **Key** (in a party): for 30 seconds a press of the **right stick** targets your first
      teammate. Press it once out of a fight and once in a fight.
    - **Invite**: tell a friend first. The first tap shows which online friend it would invite
      ("Invite <name>? Tap Invite again within 5 seconds."); only a second tap sends it. Nothing
      is sent if no friend is online.
20. When you stop: Settings, **Help**, **Save the log (reloads)**, **Save**.

**Which files to send.** From **both** players: `SavedVariables/PocketEssentials.lua` and
`SavedVariables/PocketProbe.lua`. From the desktop: its `PocketEssentials.lua`. If the bags show
the "authenticator" message, a **screenshot** of it: it is not in the saved files.

**Things to know.**

- One chat line asking you to reload at the first login is expected; a second one is not.
- The gold outline fades with the box when the teammate is out of range: the fade itself is not
  changed in this build.
- The flash line is written only out of a fight (in a fight the game hides who your target is).
  If the flashing happens only in fights, say so: the file will not show it.
- While the boxes are lifted, boxes 3 and 4 are shorter on purpose, so they do not cover the ammo
  count or a druid's mana.
- Nothing moves in a fight: a second row of small timer icons that comes in a fight lies on the
  boxes until the fight ends.
- No error popup and no "blocked action" line that names Pocket Essentials should come. If one
  does, Flag it.

**Reading it afterwards** (on the computer): `scripts/read-log.sh --report <the file or folder>`
first: sessions and errors. Then `read-log.sh <file> --grep "target onto a teammate"` (the
flashing), `--grep "timer icons"` and `--grep "boxes one row higher"` (the lift), `--grep
"target edge"` (an outline the game refused), `--grep "screen:"` (the screen size and what does
not fit). The probe: `scripts/read-probe.sh <PocketProbe.lua>`; the new questions are the area
"Handheld questions".

What decides the round: no flashing, or a flash line that names its cause; names that read
right; nothing of ours lying on anything else on either handheld; one chat line asking for a reload, once.

**Known limits.**

- Everything in this build is unproven on the device. The unverified game calls and their worst
  cases are in `docs/ARCHITECTURE.md` ("Unverified API", rows marked 0.35.0).
- At UI scale 120% the buff timer bars still overlap your bar (they cannot be narrower than 50%);
  the self-check reports it.
- The spec's "never fade your target" fix is not built: it waits for this round's saved file.
