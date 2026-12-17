# Architecture

This file holds how Pocket Essentials is built, the game functions we could not
verify, and the facts we have checked. Goals live in PRD.md.

## Structure

One addon folder, one Lua file per part, no libraries.

```
addons/PocketEssentials/
  PocketEssentials.toc   interface 16001, PocketEssentialsDB (account-wide) and PocketEssentialsCharDB (per character: each one's old layout, the whisper list since 0.15.0), QuestieDB as optional dependency
  Core.lua        feature registry, saved settings, error catching and log, debug log, combat queue, /pe
  UI.lua          sizes for touch, big buttons, windows, controller navigation
  Move.lua        "Move on screen" (was "Move things" until 0.8.0): saved offsets for our on-screen pieces, the small panel that nudges them
  Hub.lua         the round button and the minimap addon-list entry
  Settings.lua    the settings window and its ten tabs (Quests, Bags, Vendors, Chat, Quick Menu, Screen layout, Combat, Game fixes, General, Help; since 0.28.0 a tab can end with a "Small tweaks" card, one On/Off line for each module marked `tweak = true`; the Help tab holds Catch all errors, the Report a problem card with the Debug log, Flag this, Save the log, Empty the log and, in a test build, Start as a new player, and the error list); the list drawer both windows draw options with
  GameOptions.lua the entry in the game's options (0.23.0, row b23Options; built in since 0.26.0): a page with a button that opens the settings window once the game's options and Esc menu are closed
  Setup.lua       the setup guide: screens that explain each feature with its switch and options (no switch of its own)
  QuestData.lua   reads QuestieDB + the quest log into objective locations (shared, no switch of its own)
  QuestIcons.lua  feature: quest icons        (also keeps /qd working)
  QuestArrow.lua  feature: quest arrow
  Bags.lua        feature: bag sorter (key `bags`; called "One big bag" before 0.1.0)
  Vendor.lua      features: sell junk, repair (two switches)
  QuickSlots.lua  part of the Quick Menu, piece "Mount square" (row "Quick slots" until 0.29.0; Off by default; 0.21.0): the rules of the mount square in the PE button's window (PE.QuickSlots: which mount, what the square says, the tap). No frame, no event, no timer; Chat.lua draws the square
  Chat.lua        feature: Quick Menu (key `chat`; "Big chat buttons" until 0.8.1, "Chat picker" until 0.29.0): four pieces, each its own switch (Talk in, Whispers, Quick messages, Mount square), on while one is; and the Chat card (key `chatLook`, no switch): Chat text size, Chat background
  MenuBackground.lua  feature: menu background (key `menuBg`): a dark panel of ours behind the game's pop-up menus
  LootSparkles.lua    feature: loot sparkles (key `sparkles`): keeps the engine setting `outlineModeShowLootEffectWhenDisabled` at 1 (rewritten in 0.28.0 from the game's own source)
  ControllerLayout.lua  feature: Controller layout (key `ctrlLayout`): the plan's numbers (PE.LayoutPlan), the Edit Mode layout, the game's bars, the rows of the Screen layout tab, the snapshot Flag this takes
  Batch.lua           the test rows of 0.22.0 to 0.25.0 (PE.Batch), folded in since 0.26.0: the lists of the rows and their saved values (inside the Controller layout's own options), `BUILT_IN` (the 33 rows that are now simply part of the addon) and `KEPT` (the four that stay as ordinary settings on the Screen layout tab), `Force` (saves every built-in row as 1 at each load, called by Core.lua), `On` and `Listen`. No rows of its own in the settings window and no login lines (Core.lua writes one `layout settings:` line). Draws nothing, listens for no event, makes no game call. Loaded right after Core.lua
  FaceBars.lua        part of Controller layout: our spell pictures over the game's invisible bars (PE.FaceBars; no switch of its own)
  SlimBars.lua        part of Controller layout, row "Slim bars" (On for a new install since 0.26.0; since 0.20.0 the row "Names on the bars": whole names or first names): flat bars for player, pet, target, target of target and the target's cast over the game's invisible unit frames (PE.SlimBars; never called in a session that began with the row Off)
  TeamBoxes.lua       part of Controller layout, row "Teammate boxes" (b25Party, On for a new install since 0.26.0): four plain boxes for party1 to party4 in the lower left corner while in a party, not a raid (PE.TeamBoxes; started and stopped by SlimBars.lua, which makes the game's party frames invisible and guarded while the row is On)
  QuestTimer.lua      part of Controller layout, row "Hide the game's quest list" (b25Quests, Off by default): the game's quest list (ObjectiveTrackerFrame) hidden out of a fight, kept hidden by a hook on its Show, and our own "Quest timer 12:34" box at its old top right while a timed quest runs (PE.QuestTimer; started and stopped with the layout's placed pieces, ControllerLayout.lua PlaceScreen and RestoreScreen)
  SlimMarks.lua       part of Controller layout: the marks on the slim bars (combo points, raid marker, totems, pet power, PvP mark, your debuffs on the target; since 0.28.0 also "Debuffs drawn by the game", the game's own aura box in the same spot) (PE.SlimMarks)
  Nameplates.lua      three Small tweaks on enemy nameplates (0.28.0, all Off by default, Experimental): "Quest mob marks" (key `questMarks`, Quests tab), "Spot your target" (key `spotTarget`, Combat tab) and "Fade other nameplates" (key `fadePlates`, Combat tab). They share one list of plates; nothing is registered while all three are Off
  Tweaks.lua          three Small tweaks (0.28.0, all Off by default, Experimental): "Quiet red errors" (key `quietErrors`) and "Smaller stun alert" (key `smallStun`) on the Game fixes tab, "No tooltips in fights" (key `noFightTips`) on the Combat tab
  Alerts.lua          "Queue and invite alert" (key `queueAlert`, Game fixes tab; a Small tweak since 0.28.0, Off by default, Experimental) and "Quest XP preview" (key `xpPreview`, Quests tab; since 0.29.0 a full feature, not Experimental, switched On once for anyone who never touched it, Core.lua `DefaultOnOnce`; an Off by the player stays Off). The Combat tab holds only Small tweaks rows (its own list of helper cards is empty since 0.29.0), so each row is listed once
  Arrange.lua         part of Controller layout, row "Arrange it yourself" (Off by default): the Arrange window and its rules (steps, mirrored twins, the centre snap, the overlap warning, Apply); the offsets are added inside PE.LayoutPlan (Plan.Moved: a piece's built-in amount, Plan.BASE_2, since 0.20.0 the arrangement of the first device sitting, plus its saved offset, Plan.Offset; offsets saved by 0.18.0 and 0.19.0 are carried over once, Plan.MigrateBase) (PE.Arrange; never called in a session that began with the row Off)
  MapLook.lua         part of Controller layout, row "Map look" (Round by default): the square map: the square mask on the Minimap widget, the map's frame lowered inside its Edit Mode piece, the black edge, the place name, clock and coordinates inside the map, the game's strip hidden; the numbers are in PE.LayoutPlan (Plan.MAP_SQUARE, Plan.MapBox) (PE.MapLook; with Round and nothing placed every call returns at once)
  Checks.lua          the self-checks (PE.Checks, 0.26.0): while the Debug log is on, the addon looks at itself after the login check, after a fight (at most once a minute) and at every Flag this, writes `check: FOUND <id> | <text>` for what is wrong (layout not active or not placed, a piece off the screen, new overlaps, a missing bar, a refused action, a new error), and for something the player can see asks for a screenshot in chat once. Reads only; no ticker, no event of its own
  ErrorCatcher.lua    feature: Catch all errors (key `errors`): other addons' and the game's errors in PocketEssentialsDB.otherErrors (at most 50), the Help tab's error list reads them; stands aside when another error-catching addon is loaded
  Icons/          our own pictures, all drawn by scripts/make_art.py: the arrow, circle and round tab
                  (--icons), the three quest objective icons (--quest; our own since 0.28.0) and the
                  elite dragons (--dragon)

probe/PocketProbe/       the restriction probe: a separate addon for testing only. It tries each action
                         on the device and records whether the game allowed it. Built into
                         dist/PocketProbe.zip; never in the zips players get (docs/TESTING.md)
```

How the pieces protect each other:
- Each feature registers itself with the core and is switched on and off by
  it. Loading, switching on, and every reaction to a game event run inside a
  safety net, so one feature failing cannot stop another or the settings
  window. Caught failures go to the error list on the Help tab (kept between sessions, at
  most 30).
- Nothing runs every frame while its feature is off. Only two things ever
  tick: the minimap icons and the arrow (10 times a second, only while it has
  something to point at). The minimap icons' OnUpdate runs every frame while
  the map the player is on has icons that "Show icons for" lets through; it
  only adds up the time, and every 0.1 s it reads the position, facing, zoom
  and minimap size. The icons are placed again only when one of those
  changed, so standing still costs those reads and nothing more.
- The arrow chooses its spot once a second at most, never per frame. It
  knows a spot by its place on the map, its objective number (`pin.obj`) and, since 0.15.0, its kind,
  not by its table, because every quest-log change rebuilds the tables. A
  spot it has reached ("Here", then left) is set aside for 180 seconds in a
  small table that is only read in that once-a-second choice (0.1.0).
- Quest spots beyond "Spots per objective" are marked (`extra`) when quest
  data is rebuilt, never per frame. They are not removed: the icon code skips
  them (except the spot the arrow points at), while the arrow reads them all.
  The two ticks are unchanged.
- Our own on-screen pieces (quest arrow, chat prompt, round button) can be
  moved with the "Move on screen" panel (0.2.0 as "Move things"; renamed in 0.8.0; the position presets were replaced in 0.8.0 by "Move the arrow" and "Move the round button", which open it). `Move.lua` keeps one offset per
  piece in `PocketEssentialsDB.ui.moved[key] = { x, y }` (720p pixels from the
  piece's preset) and a list of pieces; each piece adds its offset in its own
  layout and registers `{ key, label, order, available, apply, outline }`
  with `PE.Move:Register`. Nothing exists or runs until the panel is opened,
  and the only tick is the hold-to-repeat driver, live only while an arrow
  button is held (it stops itself after 8 seconds). The game's Edit Mode is
  never used.
- The setup guide (`Setup.lua`, 0.4.0) is a window like the settings, built
  from one table of screens (`SCREENS`: id, title, text, and rows of
  `{ key, title, text }`). A row is shown only when its feature is registered,
  and a screen whose rows are all missing is left out. Its switches read
  `PE:GetModuleSwitch(key)` and write through `PE:SetModuleEnabled`, the same
  two calls the settings window uses, so the two cannot disagree; it never
  writes the saved on/off table itself. Since 0.5.0 a feature's options are
  drawn under its switch by the list drawer of `Settings.lua`
  (`PE:NewListDrawer({ child, navList })`: pools of reused widgets, `Card`,
  `Row`, `ChoiceRow`, `ActionRow`, `FeatureCard`, `Options`, `Text`,
  `Button`, `Switch`, `Segmented`, `Number`, `Divider`, `Status`). The
  settings window makes one drawer and the guide makes another, so there is
  one implementation of option rows and both windows save through the same
  closures. The only thing it saves is
  `PocketEssentialsDB.setup`: `"finished"`, `"skipped"`, or nothing (never
  answered; any other value reads as nothing). It opens by itself from one
  1.5-second timer after the first `PLAYER_ENTERING_WORLD` of a login, and
  only when that field is empty and the saved settings really loaded. Nothing
  is built before the first opening and it has no per-frame code. While open
  it listens for `PLAYER_REGEN_DISABLED` (a fight hides it); while closed it
  listens for nothing, except one `PLAYER_REGEN_ENABLED` wait after a fight
  hid it or kept it from opening at login. It redraws with the settings
  window: it wraps `PE:RefreshSettings`, which is why it loads after
  `Settings.lua`.
- The 0.22.0 rows that write into our Edit Mode layout (target menu, cast bar
  and focus frame, the game's timers, and the panels row through the timers)
  are the account's, but a layout is written only while it is the one in use.
  So each of our layouts keeps a record of what those rows last wrote into it
  (`opts.b22Wrote`, among the per-layout keys `Snap.OWN_KEYS`: the
  character's record for its own layout, the account's options for the shared
  one), saved after every write that succeeds (`RunRewrites`, `AddOurs`,
  `Rebuild`). Once a login, where the layout is placed (`Snap.InStep`, right
  after `Snap.ArrangeBack`), the parts whose record differs from the rows are
  written again through `RewritePieces`: out of a fight, with Edit Mode
  closed, one reload asked for. A missing record means none of it, which is
  what every layout made by 0.21.0 holds, so with every row Off nothing is
  written and no game call is made.
- Sizes are defined as pixels on a 720p screen and converted, so buttons stay
  the same physical size at 1080p. "Button size: Small / Medium / Large" in
  settings re-tunes everything without typing.
- If QuestieDB is missing or did not load, only the two quest features stay
  off and their rows say why.
- The old standalone `QuestDots` addon was folded in and its folder deleted.
  If an old `QuestDots` folder is still in AddOns on the device, the settings
  window says so and quest icons stay off until it is deleted.

## Adding a feature

1. Create `addons/PocketEssentials/MyFeature.lua`. It starts with
   `local ADDON_NAME, PE = ...` and ends by calling `PE:RegisterModule(def)`.
   `Vendor.lua` is a small example.
2. List the file in `PocketEssentials.toc`, after `Core.lua`. `scripts/check.sh`
   fails if a listed file is missing or does not compile.
3. The `def` table supports these fields (all read in `Core.lua` and
   `Settings.lua`):
   - `key` (required, unique text), `label` and `desc` (shown in settings),
     `order` (number that sorts the settings list; default 1000).
   - `requiresQuestieDB = true` keeps the feature off, and the row says why,
     when QuestieDB did not load.
   - `defaults`: a table of saved options, merged into `mod.opts` (stored in
     `PocketEssentialsDB.options[key]`). `options`: a list of rows for the
     settings window, each either `{key, label, choices = {{value, label}}}`
     or `{label, action = function}`, with an optional `OnChange`; or a row
     of buttons with a value text, `{label, value = function(mod) -> text,
     buttons = {{label, action = function(mod)}, ...}}` (0.1.0, used by "Chat
     text size"; `buttons` may also be a function returning the list). An
     entry `{text = ...}` in that list is drawn as a short text at that place
     instead of a button (0.4.0: the number between "Smaller" and "Bigger"; since 0.7.0 the number sits between "-" and "+").
     Any row may carry `always = true`: it is then also drawn while the
     feature is not on, so it must not need the feature (0.4.0, "Chat text
     size").
   - A feature that is on shows all its `options` rows under its switch.
     There are no fold buttons since 0.9.0. A feature that is not on shows
     only rows marked `always` (0.4.0).
   - Lifecycle: `OnLoad(mod)` once at login, before anything is enabled;
     `OnEnable(mod)` when switched on, and at login if saved on;
     `OnDisable(mod)` when switched off. An error in `OnEnable` marks the
     feature failed, calls `OnDisable`, and shows the error in the Help tab's error list.
4. A feature is off until the player switches it on (only a saved `true`
   enables it). That does not change after a device test: every feature stays
   off by default (the maintainer's ruling of 2026-11-17, `docs/DECISIONS.md`).
5. The feature's switch row appears in the settings window by itself; no UI
   code is needed unless it has `options`. For the setup guide, add one row
   `{ key = "myFeature", text = "..." }` to the fitting screen in `SCREENS`
   at the top of `Setup.lua`: a few plain sentences about what the player
   will see. A feature with `options` gets a screen of its own, because the
   options are drawn under its switch by themselves (nothing to add for
   them); a sentence in the text is only for a choice that needs explaining.
6. Inside a feature use the module methods: `mod:RegisterEvent(event, fn)`
   (dropped automatically on switch-off), `mod:After(seconds, fn)` (cancelled
   on switch-off), `mod:Safe(fn, ...)`, `mod:Wrap(fn)`, `mod:RequestReload`.
   Use `PE:RunOutOfCombat(key, fn)` for anything the game blocks in combat,
   `PE:OnLogin(fn)` for code that must run after all features are loaded, and
   `PE:LogError(key, msg)` to record a problem in the Help tab's error list. Any other
   callback (hooks, frame scripts) goes through `PE:Wrap(key, fn)` or
   `PE:Safe(key, fn, ...)`.
   Debug log: one line per decision, never per frame, written as
   `if PE.debugOn then PE:Debug(key, text) end` so the text is not built while
   the log is off. Never a player's name or chat text; a value from the game
   goes through `PE.Plain(v)`, which writes a hidden one as `<secret>`.
7. Tick budget: nothing runs every frame or on a timer while the feature is
   off. If it needs a tick (an `OnUpdate`), run it only while it has work, stop
   it in `OnDisable`, and keep it to about 10 per second like the two existing
   ticks.
8. Run `scripts/check.sh` and `scripts/test.sh`, then stop for the maintainer's
   device test. Log any game function you could not verify under "Unverified
   API".

## Measuring hook

`Core.lua` ("Measuring") has a timing hook for the performance recorder in
Pocket Probe (`docs/superpowers/specs/2026-11-21-perf-recorder.md`). It is
asleep for players: nothing in Pocket Essentials calls it, and there is no
setting, slash command, event, ticker or frame for it. While it is off, each
run through `PE:Safe`, `PE:Wrap`, `mod:Safe`, `mod:After` and the event
dispatcher tests one local boolean and then runs the same code as before.

- `PE:StartMeasure()` switches it on and returns the counters. A second call
  returns the same table and keeps its numbers. It returns nil, and changes
  nothing, on a client without `debugprofilestop`.
- `PE:StopMeasure()` switches it off. The counters are kept.
- `PE:MeasureCounters()` returns the counters, or nil if measuring was never
  started this session.
- `counters[key] = { ms, calls, max, events = { [event] = { ms, calls } } }`
  for each feature key (the same key the error log uses; `events` only for
  keys the event dispatcher has timed), and `counters["*"] = { ms, calls, max }`
  for outermost runs only. A run inside another run is counted under both
  keys, so the per-key rows overlap; `"*"` is the total with nothing counted
  twice.
- Nothing is saved. After a reload measuring is off and the counters start
  from zero.
- An error goes through the same handler as with measuring off, and the time
  up to the error is counted.
- Not timed: a feature's `OnEnable`, `OnDisable` and `OnLoad`, `PE:OnLogin`
  functions and `PE:RunOutOfCombat` functions when they are not inside a timed
  run, and the `/pe` command.

## Calls into Blizzard's Lua

Rule (0.16.4, from the refused controller actions of 0.16.0 to 0.16.2):
**before calling a function Blizzard wrote in Lua, read it. If it writes a
field on a frame or table of the game's, or a global, do the same thing with
the frame's own engine methods instead.** A value written by Lua that the
addon called carries the addon's mark; when the game's own protected code
reads it later, the game refuses its own actions in the addon's name until a
reload. `hooksecurefunc` and `HookScript` are fine (a hook is not a call);
`SetScript` on a game frame and assigning a field on a game frame or table
are not.

- **A refusal's call stack does not name the cause.** The game refuses its
  own action when its protected code reads the marked value, long after the
  call that marked it, so the stack names the game's function and not the
  addon's line. What found the chat's box in 0.16.2 was a row for each part of
  the layout (hint box, chat box, map ring and buttons, the game's bars,
  targeting pictures, spell pictures), each On or Off from the next reload,
  tried on the device one at a time (plan
  `2026-11-24-blocked-action-0.16.1.md`). 0.20.0 removed those rows; if
  refused actions come back, add such rows again for the hunt.
- The check: `tests/taint/audit.lua`, run by `scripts/test.sh`. It lists every
  name the addon and the probe call (or name in a string) that Blizzard
  defines as a Lua function, and each needs a line in `tests/taint/calls.txt`:
  `clean`, `ours`, `engine`, `writes-known` (kept, with the reason) or
  `writes` (fails). A new call fails until it is read and listed.
  `luajit tests/taint/audit.lua . --list` shows the call sites.
- Its limits: it matches by name. It does not see a function reached through
  a variable or a dotted string (`ChatFrameUtil.GetActiveWindow` in `Chat.lua`,
  the probe's `Find("...")`), nor the game's own script handlers that run when
  an engine method shows, hides or focuses a game frame.
- **Edit Mode's frames are a trap.** On every Edit Mode system frame
  (`MinimapCluster`, `GamepadMainActionBarFrame`, `GameTooltipDefaultContainer`,
  the unit frames and others) the game replaces `SetScale`, `SetPoint`,
  `ClearAllPoints`, `SetShown` and `Hide` with Lua of its own
  (`Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:11-36`). No current
  code calls one of those five on such a frame (the frames moved are the bar
  anchors, the bag, `totFrame` and textures). The slim bars (0.17.0) call
  `SetAlpha` and `GetAlpha` on the three unit frames and `totFrame`: those two
  are not among the five and no mixin of the frames defines them, so they are
  the engine's (the stand-in client fails a test that calls one of the five
  on a unit frame). A future `MinimapCluster:SetScale`
  would be a Lua call that the check passes as `engine` unless the line is read
  again.
- **Arrange it yourself (0.18.0) adds no call into Blizzard's Lua.** A piece
  the game places from its Edit Mode layout is moved only by rewriting our
  layout's numbers and a reload (the option rows' path); a live piece by the
  placement calls `PlaceNow` already makes. `Arrange.lua` calls no game
  frame at all. Moving one spell wheel alone would need a field written on
  the game's button (`anchorInfo`), so it is not offered.
- **The square map (0.19.0, `MapLook.lua`) adds no call into Blizzard's Lua.**
  It calls engine methods only, each through `pcall`, out of a fight:
  `Minimap:SetMaskTexture` (the map widget's own; the Lua function of that
  name is the world map canvas's); `ClearAllPoints` and `SetPoint` on
  `MinimapCluster.MinimapContainer` (a plain frame, the one the game itself
  re-anchors in `SetHeaderUnderneath`) and on its `PlayerCoords`;
  `SetFrameLevel` on `PlayerCoords`; `Hide` and `Show` on
  `MinimapCluster.ZoneTextButton`, `TimeManagerClockButton` and
  `PlayerCoords` (no Lua `Hide` or `Show` on them and no `OnShow` / `OnHide`
  script). `MinimapCluster` itself, the Edit Mode system, is only read.
  `MinimapCluster.SetHeaderUnderneath` is hooked (`hooksecurefunc`), never
  called. The time, the place name and its colour come from the calls the
  game's own strip makes (`GetGameTime`, `GetMinimapZoneText`,
  `C_PvP.GetZonePVPInfo`), not from `GameTime_GetTime` or `Minimap_Update`.
  One trap found on the way: **`GetCVarBool` is Lua on this client**
  (`Blizzard_SharedXMLBase/CvarUtil.lua:33`; it only returns
  `C_CVar.GetCVarBool`), so `C_CVar.GetCVar` is asked instead. No field is
  written on a game frame. Each call has its line in `calls.txt`.
- **0.21.0 adds no call into Blizzard's Lua.** The mount square's five new
  game calls are the engine's: `C_MountJournal.GetMountIDs`,
  `GetMountInfoByID`, `SummonByID`, `Dismiss`
  (`MountJournalDocumentation.lua:264, 273, 614, 49`) and `IsMounted`
  (`PlayerScriptDocumentation.lua:1399`). The game's own Lua for the same
  job (`MountJournalMountButton_UseMount`,
  `Blizzard_Collections/Classic/Blizzard_MountCollection.lua:498-511`) is
  read, not called, and the Collections window is never opened or touched.
  The square is a button of ours with a texture of ours; `SetDesaturated`
  on it is the engine's texture method (its line in `calls.txt` says why
  the name matches a Blizzard function). `QS.Next` is our own.
- **0.20.0 adds no call into Blizzard's Lua.** Whole names on the slim bars
  come from two engine functions, each through `pcall`: `UnitName` (already
  used, now with its second answer); the separator is read from the
  engine's `Constants` table. The game's own Lua helpers for the same job
  (`GetUnitName`, `NameUtil.FormatUnitNameForDisplay`,
  `NameUtil.GetUnitFirstName`) are read, not called. Only our own font
  strings are written. The built-in arrangement and the carrying over of
  saved offsets are sums on our own saved tables; the pieces are placed by the
  calls `PlaceNow` already made, at other numbers. The spell wheels' piece
  moves `PageUnit.BottomCenteredAnchor` with the same three engine calls as
  since 0.12.0 (`ClearAllPoints`, `SetScale`, `SetPoint`). The one hook that
  went: `hooksecurefunc` on `PageUnit.SetActiveActionBar`.
- Calls that write and are kept (2026-11-24; the reason for each is in
  `calls.txt`). None is part of the Controller layout, and a session with all
  of them and no layout showed no refusal (plan
  `2026-11-24-blocked-action-0.16.1.md`, session 3):
  - `Core.lua`: `DEFAULT_CHAT_FRAME:AddMessage` (every chat line; the chat
    window is Lua on this client and keeps the line in its own list) and
    `print` as its fallback. No engine-only way to put a line in chat.
  - `Chat.lua`: `FCF_SetChatWindowFontSize` (font fields on the chat window)
    and `ChatFrameUtil.OpenChat` (the game's globals for the active chat box;
    already a rule above: never with the Gamepad UI on).
  - `MenuBackground.lua`: `EventRegistry:RegisterCallback` /
    `UnregisterCallback` (our function in the game's callback table, which the
    game calls behind its own barrier).
  - `Bags.lua`: `SmartNavigation_AddJumpNavigationOverride` and
    `SmartNavigation_ClearJumpNavigationOverridesInDirection` (a field on the
    bag's buttons, written by the game's own secure helper, not in the addon's
    name: `Blizzard_GamepadSmartNavigation/SecureHelper.lua:46-74`).
  - The probe (a test tool): its deliberate trials, and its fight watch's
    `RegisterActiveActionBarUpdatedCallback`.
- The one kept call that is part of the Controller layout: `FaceBars.lua`
  registers a callback with `PageUnit:RegisterActiveActionBarUpdatedCallback`
  (our function written into the game's callback table). It stays the default:
  it ran on the device on 2026-11-24 (0.16.2 and 0.16.3, spell pictures on, no
  refused action), and the game keeps and runs such callbacks behind its own
  barrier (`SecureInsertEvent`, `secureexecuterange`, `securecallfunction`,
  `Blizzard_SharedXMLBase/CallbackRegistry.lua`). 0.16.4 had an engine-only
  way behind a row, a `hooksecurefunc` on `PageUnit.SetActiveActionBar`; it
  was never run on a device and 0.20.0 removed it with the seven "Part: ..."
  rows (the six that left a part of the layout out were for the hunt above;
  the method is in "A refusal's call stack..." above).

## Unverified API

Everything the code calls was looked up in Blizzard's interface source for
build 1.60.1.70938 (`github.com/Gethe/wow-ui-source`, branch `forever`), and
checked again against build 1.60.1.71091 (commit `c01a87b`, the build the API
audit is pinned to): of the files the addon relies on, three changed, and none
of the changes reaches the addon (spec `2026-11-24-0.16.4-cleanup.md`, 9).
These are the things that could **not** be confirmed there. Each is guarded
so that being wrong cannot raise an error; the worst case is listed.

**First device sitting of 0.16.4 to 0.18.0, 2026-11-25** (free play on a
warlock with a pet, one 56 second fight; the numbered steps of TESTING 31-33
were not walked through): Slim bars and Arrange it yourself were On, the saved
file holds no refused action and no stopped bar, the bars followed the fight,
the game's four unit frames stayed invisible, the tap guards took the taps,
live moves and Apply with a reload put the pieces (the map and the buffs
among the Edit Mode ones) where the plan said, and the Arrange window was
usable with the controller. The rows below for those points held in that
sitting; they stay listed until a longer test (other classes, a vehicle, a
group, the spell wheels moved) has been done.

**Proven on the device since the last version of this table:** a tap on a
plain button of ours may call `C_MountJournal.SummonByID` (and `Dismiss`)
out of a fight. The owner reported on 2026-11-26 that 0.21.0 "is working
great, including the mount button", so that row left the table. The rows
below that name `GetMountIDs`, `GetMountInfoByID` and `IsMounted` stay
listed: the mount button working shows they answered well enough to pick a
mount, not what they answer indoors or on a flight path.

| What | Used by | If it is wrong |
|---|---|---|
| That the game takes a layout of type Character (`Enum.EditModeLayoutType.Character`, `EditModeManagerConstantsDocumentation.lua:520`) saved by an addon with `C_EditMode.SaveLayouts` and `OnLayoutAdded`, placed after the last character layout (else the last account one), the way Blizzard's own "new layout" places it (`Blizzard_EditMode/Shared/EditModeManager.lua:1567-1589`), and keeps it for that character only; and that a name of up to 30 bytes is taken (the game's own name box takes 30 letters, `EditModeDialogs.xml:12`). Not known either: whether a character layout follows the character to another machine. New in 0.22.0 behind the row `b22OwnLayout`; built in since 0.26.0 (always on) | A layout for each character (`ControllerLayout.lua` `AddOurs`, `Snap.OwnStart`) | The save raises, or the layout is not there when the list is read back: the character keeps the shared "Pocket Essentials" layout, the Screen layout tab (`Snap.OWN_TEXT.notKept`: "The game did not keep this character's own layout, so the shared layout "Pocket Essentials" stays in use. Rebuild the layout (Start over) tries again.") and the log say so (`layout: "<name>" was not kept by the game, the shared layout stays`), and it is not tried again until Rebuild the layout (Start over) is tapped, which lets the next reload try once more (0.26.0: the row that did it before is built in). Worst case not caught by that check: the game takes the list but drops or mixes up another character layout of the player's at the next login. There is no switch to turn the character's own layout off any more: the way out is to pick another layout in Edit Mode (left alone during play), or to switch Controller layout off, which puts back the layout the character had before; the character's "<name> -PE" layout can then be deleted in Edit Mode by hand |
| What the game does after `C_EditMode.OnLayoutDeleted(index)` (`EditModeManagerDocumentation.lua:100-108`), called the way Blizzard's own Delete calls it: the whole list saved without the layout, then the call with the index the layout had, counting the presets (`Blizzard_EditMode/Shared/EditModeManager.lua:1591-1597`, `DeleteLayout`; several highest index first, `DeleteAllLayouts`, `:1599-1604`). Not in the source: whether an addon may call it, whether the game then moves the active index down when a layout before the active one is removed (Blizzard's Lua never corrects `activeLayout` itself), and what `GetLayouts` reads before the reload. New in 0.26.0, called only after two taps (or by the test build's "Start as a new player"), out of a fight, with Edit Mode closed; where the function is missing the row is not drawn | Remove the old shared layout (Screen layout tab, More settings; `ControllerLayout.lua` `Snap.RemoveSaved`, `Snap.KeepActive`, `Snap.OldTap`), and `PE.ControllerLayout:ForgetLayouts` | The layout list is not as expected until a reload: the removed layout still shows in Edit Mode's list, or another layout than the character's own reads as active. The addon looks its layout up by name after the removal and makes it active again when the game reads another (`layout: remove: the game read index N as active`), and asks for the reload. If that fails too, the Screen layout tab says "Another Edit Mode layout is active" and the Use my layout row puts it back. Only a layout of type Account named exactly "Pocket Essentials" (and, for "Start as a new player", the character's own "<name> -PE") is ever taken out of the list; every other layout is saved back as it was read |
| That a login which finds another Edit Mode layout active than ours, after a session that ended with ours active, means the game changed it (seen on the device on 2026-12-14: the game came up on its Gamepad preset) and not the player. The addon cannot tell the two apart for a change made between sessions (another machine, a game preset chosen at the character screen, a layout picked with the addon switched off in the addon list): it keeps a mark per character (`PE.charDB.ctrlSeenOurs`), true while ours was the active layout when last looked at, turned false by a layout picked during a session: a layout change made while Edit Mode is open counts as the player's pick and is left alone, one the game makes with Edit Mode closed is switched back at the next login. A save from before 0.26.0 has no mark and counts as true when the character has a layout record. The switch back does not run while the Gamepad UI is off, and after two logins in a row that had to switch back the third leaves the game's layout and says so in the log; Use my layout, Rebuild the layout (Start over), or a login that finds ours active start that count again. New in 0.26.0 | The switch back at login (`ControllerLayout.lua` `Snap.SeenStart`, `Snap.Seen`, `Snap.NeedsSwitch`, `Snap.Back`) | A player who chose a game preset or another layout between sessions on purpose is switched back to ours once, with the usual chat line and one reload asked for (`layout: ours was active when last seen, "<name>" is active now: switching back`). Picking the layout again in Edit Mode during a session is respected from then on; turning the layout Off is the way out for good. The other way round, a mark that reads false when the game did change the layout: nothing is switched, the tab says "Another Edit Mode layout is active" and the Use my layout row puts ours back with one tap |
| That closing Edit Mode tells the addon so. A login switch back that finds Edit Mode open writes nothing and waits for `EDIT_MODE_LAYOUTS_UPDATED` or the next loading screen (`PLAYER_ENTERING_WORLD`) before it looks again (`Snap.Back`, answer "wait"). Not in the source: whether the game fires `EDIT_MODE_LAYOUTS_UPDATED` when Edit Mode is closed without a change. New in 0.26.0 | The switch back at login (`ControllerLayout.lua` `Snap.Back`, `Settle`) | Worst case: closing Edit Mode without a change fires nothing, and until the next loading screen the pieces stay unplaced (the game's own layout shows) and the Use my layout row stays hidden (the login check still counts as waiting). The way out is a reload |
| That `EventRegistry` fires `"EditMode.Exit"` when the player closes Edit Mode, and that an addon may listen with `EventRegistry:RegisterCallback` (registered under `pcall`; `EDIT_MODE_LAYOUTS_UPDATED` and the next loading screen are heard as well). New in 0.26.0 | Layout jobs that wait while Edit Mode is open: switching Screen layout off, the rewrites, Rebuild the layout (Start over) and the template update (`ControllerLayout.lua` `Snap.EditWait`, `Snap.EditClosed`) | The callback never comes: the waiting jobs run at the next loading screen or the next time the settings open (debug line `layout: Edit Mode is closed: running what waited (...)`). Nothing is written while Edit Mode is open either way |
| Whether the game fires `EDIT_MODE_LAYOUTS_UPDATED` after an addon's own `C_EditMode.SaveLayouts`. Blizzard's `EditModeManagerFrame` keeps its own copy of the layouts and writes that copy whole when it saves (`Blizzard_EditMode/Shared/EditModeManager.lua`) | Every layout write of ours (`ControllerLayout.lua`) | Worst case: the player changes something in Edit Mode after our write and before reloading, and the game's save writes its older copy over ours, undoing our write. The addon asks for a reload right after each write, and since 0.26.0 writes nothing while Edit Mode is open |
| The empty slot art is told by a name: a texture path or atlas containing "empty" counts as the game's empty art. The game's own empty-slot art is on a separate `SlotArt` texture of the real button (`Blizzard_GamepadActionBars/ActionBarButton.lua:483-492`, `ActionBarTemplates.xml:19`), so the name test may never fire, and a real icon with "empty" in its name would be blanked. New in 0.22.0, only with the row On | Empty slots, clean (row `b22Empty`, `FaceBars.lua` `IsEmptyArt`) | A real spell picture is shown as an empty slot, or an empty slot still shows the smear. The cause of the smear was not proven offline: the log lines `empty slots: <panel> <spot>: empty because <reason>` settle it. Switch the row Off |
| `SetPoint` on the game's day and night mark (`MinimapCluster.DielFrame`, a plain frame made in Lua, `Camelot/Diel.lua:18-29`) and `Hide` on the controller buttons holder (`Minimap.xml:304-309`), neither an Edit Mode piece. What the "?" at the map's left edge is, was not found: the holder is an empty frame in the source. New in 0.22.0, only with the row On and Map look Square | Map name strip, tidy (row `b22Strip`, `MapLook.lua`) | The mark is put back by the game at a redraw (it is moved again at the next placement) or the "?" stays. The log says "left alone because ..." when a part cannot be read or moved. Switch the row Off: everything is given back |
| The values written for the game's timers (`CooldownViewer` pieces: Essential, Utility, BuffIcon, BuffBar) take effect as written: icon size stored as (percent - 50) / 10 (80% is 3), bar width stored as percent - 50 (100% is 50; the game's own preset stores 100, which is 150%) (`EditModeSettingDisplayInfo.lua:8-14, 948-958`, `Mainline/EditModePresetLayouts.lua:863`), padding as set though the game adds -4 for icons and -2 for bars (`CooldownViewer.lua:2015-2017`). The sizes in the plan are worked out from those, so the real pieces may be a little smaller than their rectangles. The cooldown viewer's `cooldownViewerEnabled` setting is read only for the log line and never set. New in 0.22.0, only with the row On and Slim bars On | Place the game's timers (rows `b22Timers`, `b22BarsSide`, `ControllerLayout.lua`) | A timer piece lands somewhere else or at another size, or over another piece. The log line `timers: <piece> written at ...` gives what was written (at login, where the layout is not read, the line says `planned at`); the numbers are one table (`Plan.CDM`). The row put back the copies of the layout's own four entries when turned Off (`b22TimersBefore`) |
| That the game lets the target menu follow its target frame (`menu:SetPoint("LEFT", self, "RIGHT")`, `Blizzard_UnitFrame/Mainline/TargetFrame.lua:674-676`) when our layout puts the invisible target frame 174 higher, and that the menu fits there. The 174 comes from the mockup page, not from a measurement on the device. A player target has a longer menu | Target menu above the tooltip (row `b22Menu`, `ControllerLayout.lua`) | The menu still opens low, or runs into the quest list, or the tap guard of the lifted frame swallows taps in the right side of the play area. Switch the row Off and reload |
| `PLAYER_REGEN_DISABLED` arrives before `InCombatLockdown()` is true (the redraw in a fight is told so, but this order has never been seen on the device); `MOUNT_JOURNAL_USABILITY_CHANGED` and `PLAYER_MOUNT_DISPLAY_CHANGED` fire when the player mounts or when indoors changes (`UnitDocumentation.lua:3861, 3887, 3893`, `MountJournalDocumentation.lua:650`) | Mount square, live (row `b22Mount`, `Chat.lua`) | The square is redrawn a moment late or not at all after a change; it is right again the next time the window opens. The events are registered only while the window is open with the row On |
| That `GetLeft`, `GetBottom`, `GetRight` and `GetTop` answer plainly on our own buttons (read under `pcall`) | D-pad moves by direction (row `b22Dpad`, `UI.lua` `NearestInDirection`) | The highlight does not move, or stays put; nothing is raised. Switch the row Off: the D-pad walks the list in order again |
| Where the game puts its cast bar today. By the source it is a bottom managed frame, placed by the game while in its default position (`Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:350-365`), and the Gamepad preset's spot for it (`Mainline/EditModePresetLayouts.lua:1289-1298`: bottom on the action bar frame's top, 20 up) is the one row 0.22.0 "Arrange: cast bar and focus frame" writes. The Edit Mode screenshot of 2026-11-27 agrees with that spot to the unit, but whether the game's own placement and the preset's anchor are the same number at every size of the action bar is not confirmed | Arrange: cast bar and focus frame (row `b22More`) | The cast bar jumps a few units when the row is turned On and the layout reloads (Off puts the copy of the entry back, so it returns to where it was) |
| The focus frame's own size. By the source it is 232 by 100 at the small size scaled 0.75, so 174 by 75 (`Blizzard_UnitFrame/Mainline/TargetFrame.lua:13, 1184`, `TargetFrame.xml:53`), but its box in Edit Mode on the owner's screenshot of 2026-11-27 is about 139 by 67; the plan and the overlap warnings use 174 by 75 | Arrange: cast bar and focus frame (row `b22More`) | The Arrange window's red overlap outline is a little larger than the box the game shows. Nothing moves because of it |
| What `C_MountJournal.GetMountIDs()` and `GetMountInfoByID(id)` answer on this client: that the ids cover the mounts in the Collections menu, that `isCollected` is true for the ones the character owns, `isFavorite` for the starred ones, `isUsable` false indoors or while swimming, `isActive` true for the mount being ridden, and that none of them is a hidden ("secret") value (`MountJournalDocumentation.lua:264`, `:273`; `GetMountInfoByID` "may return nothing") | Quick slots: which mount the square stands for, its grey-out, "Get off", the "Mount" row | No mount is found though the character has one (the square reads "No mount yet" and a tap does nothing); or "First favourite" picks another mount than expected; or the picture is not greyed indoors (a tap then still asks the game, which says why). A hidden or missing answer counts as "no" and is never compared or joined; each call is in a `pcall` |
| `IsMounted()` is true on any mount and false on a flight path (documented, `PlayerScriptDocumentation.lua:1399`); it is asked next to the picked mount's own `isActive` | Quick slots: "Get off" and the bright edge | Mounted on a mount other than the picked one, the square offers to get on instead of off (the tap then asks the game to summon); or on a flight path it reads "Get off" and the tap asks the game to dismiss |
| How many ids `GetMountIDs()` returns on this client. Every id is asked once each time the window is drawn with the row On, on a tap, and when the settings draw the "Mount" row; nothing is kept between | Quick slots | With a very long list (other clients have over a thousand) opening the window could hitch for a moment. Nothing ticks, so it cannot cost frames while playing |
| `Minimap:SetMaskTexture("Interface\\Buttons\\WHITE8X8")` from addon code gives a square map, and that file exists on this client. The method is the engine's (`MinimapFrameAPIDocumentation.lua:141`); the game's only call gives `ui-hud-minimap-frame-generic-mask` (`Blizzard_Minimap/Camelot/Minimap.lua:11, 42`). New in 0.19.0, only with "Map look" on Square | Square map (`MapLook.lua`) | The map stays round at 100% with a square edge round it, and the words in the corners sit outside the circle. If the call raises, the fallback draws the round map's disc and the card says so; a call that is silently ignored cannot be told apart from one that worked |
| Nothing but `MinimapClusterMixin:UpdateMinimapConfig` gives the round mask back (the only `SetMaskTexture` call on the map in the source, `Camelot/Minimap.lua:42`; hooked since 0.16.0) | Square map | The map turns round until the next placement; the debug log shows no "given again after a redraw" line at that moment |
| The game's quest areas, the player arrow and the group dots draw into the corners of a square mask | Square map | Corners are empty, or the game's own icons are cut at the old circle (our quest icons are placed by us and are not) |
| An Edit Mode piece is held wholly on the screen (`clampedToScreen` on `EditModeSystemTemplate`, `Blizzard_EditMode/Shared/EditModeSystemTemplates.xml:4`, its room the selection box that covers it, `.lua:174-185`), so `MinimapCluster` cannot be written lower than the screen's bottom edge; and an engine `SetPoint` on `MinimapCluster.MinimapContainer` (BOTTOM on the cluster's BOTTOM, the game's own anchor with the strip underneath, `Camelot/Minimap.lua:72-73`, with a lower y) holds until the game anchors it again in `SetHeaderUnderneath` (hooked: lowered again, out of a fight) | Square map: the map's bottom 5 up instead of 57.5 | The map sits 52.5 higher than planned, over the swing timers, with an empty gap under it; the snapshot's "round map" and "map's edge" lines show it. If the first half is wrong (no holding on the screen), nothing is lost: the lowering still gives the same spot |
| The map's frame at Edit Mode Size 100% is the 253 frame measured at 70% with the 198 map at its centre. `MapLook.lua` reads the frame's height, the map's height and the scale on the spot, so another size only moves the edge by what the reading says | Square map | The edge box is a few units off the plan's -100..100 by 4..204; the debug line "the edge's box" and the snapshot show by how much |
| `Hide` on `MinimapCluster.ZoneTextButton` and `TimeManagerClockButton` (no Lua `Hide`, no `OnHide` script; nothing in the game's Lua shows either again), and what `MinimapCluster`, a resizing layout frame, does when its strip is hidden (it works out its size from its shown children the next time Edit Mode lays it out, `EditModeSystemTemplates.lua:1794-1797`) | Square map: the strip hidden | The strip or the clock shows again under or over the map until the next placement; or the map's Edit Mode box changes size, which could shift the map by a few units. The snapshot's "map" line shows the box |
| An engine `SetPoint` and `SetFrameLevel` on `MinimapCluster.MinimapContainer.PlayerCoords` hold, and its text then draws over the map (it is a sibling of the map widget, moved from 18 under the map into its bottom left corner and raised 10 levels over it). Only tried while the game's own `minimapShowPlayerCoords` setting is on; the next placement reads the point back | Square map: the coordinates | The game's text is under the map or back under it: at the next placement the addon hides it and draws its own (debug line "coordinates: our own text ... (the game moved its own text back)"). A text hidden under the map cannot be noticed by the addon: with the game's option on and no coordinates showing, that is the cause |
| Font strings on a frame of ours that is a child of the map widget draw over the map, at frame level map + 10, and the frame takes no taps from the map (`EnableMouse(false)`). Our quest icons are children of the map widget too (device-proven) | Square map: the words | A word is missing or under the quest icons; or a tap on the map (a ping) is swallowed |
| A live move places the whole layout again at every tap (`mod:ArrangePlace` is `SyncBars`, so `PlaceNow` in `ControllerLayout.lua`), out of a fight. Per tap, on the game's regions: `C_EditMode.GetLayouts` (read); `Put` on `PageUnit.TopCenteredAnchor`, `LeftCenteredAnchor`, `RightCenteredAnchor`, `BottomCenteredAnchor` and `BottomCenteredAnchor.Bar` (`ClearAllPoints`, `SetScale`, `SetPoint`; a second time at full size while the spell pictures are off); `PlaceExtras` on the two shoulder textures and `TargetFrame.totFrame` (`ClearAllPoints`, `SetPoint`); `PlaceChat` (`Hide` on every chat box texture that shows); `PlaceRing` (`Hide` on the compass texture and its underlay if shown, and size reads on `Minimap`); `PlaceButtons` (`Hide` on the map's tracking, calendar and addon-count buttons if shown and the row hides them); `PlaceHints` (the hint box setting, only if its row was tapped since); with Slim bars On, `GetAlpha` on the four unit frames and `SetAlpha(0)` only on one that is not already 0, and position reads on them for the tap guards. Then our own frames: the map's disc, the PE button, the spell panels and their tap guards, the slim bars. Every one of these calls has run on the device at each login and layout event (0.12.0 to 0.16.x; the slim bars' never yet), but never many times in a minute. New in 0.18.0, only with "Arrange it yourself" On and the window in use | Arrange it yourself (`Arrange.lua`, `mod:ArrangePlace`) | "Interface action blocked", or the game refusing its own actions until a reload. Do not use the window; or switch "Arrange it yourself" Off and reload: `Arrange.lua` is then never called and nothing is placed more often than in 0.17.0 |
| The game puts each Edit Mode piece at its built-in spot plus the saved offset after Apply and a reload. The path is the option rows' (`RewritePieces`, `C_EditMode.SaveLayouts`, then a reload), device-proven for the unit frames, the chat and the tooltip by the Spell panel size row; new is that the map, the swing timers, the XP bars, the buffs and the quest list are rewritten after the layout was first built, and that the offsets are the player's (`EditModeSystemTemplates.lua:373-375` places from `anchorInfo.offsetX / offsetY`) | Arrange it yourself: Apply | A piece does not move, or lands somewhere else. "Start over" rebuilds the layout; "Reset all" and Apply puts every piece back; the switch Off and a reload is the built-in arrangement |
| The spell wheels open where the sub-menu buttons are after `PageUnit.BottomCenteredAnchor` is moved up or down (the game pins a wheel on its button's centre each time it opens, `Blizzard_GamepadActionBars/FlyoutRadial.lua:218-220`; the buttons and prompts are anchored to that frame, `MainActionBarFrame.xml:94-135`, and re-anchored to it from the spot read at load, `ClassActionFlyout.lua:24-25, 50-54`). The anchor has been placed at 0, 238 on the device since 0.12.0, never anywhere else | Arrange it yourself, the piece "Spell wheels and their buttons" (0.20.0: always in the Arrange window; until 0.19.0 behind the row "Arrange: spell wheels"). Still unproven on a device | The buttons, prompts or wheels do not follow, or follow apart from each other. Reset that piece in the Arrange window: the anchor is back at 0, 238 at once, where it is placed whenever the piece has no offset (the calls are then 0.19.0's, a test compares them) |
| The Arrange window on the device: its size on the 720p screen, that the d-pad reaches every button (`UI:AttachNav`, as every window of the addon), and that the outlines (frames of ours on the FULLSCREEN strata that take no tap) show over the pieces | Arrange it yourself | A button cannot be reached with the controller (touch still works), or the window covers the piece being moved. Nothing of the game's is involved |
| Our own spell panels and slim bars placed again after a live move (`FaceBars.lua` "Place": `ClearAllPoints`, `SetPoint`, `SetSize` on its own halves and tap guards; `Arrange.lua` on the slim bars' own frames), out of a fight | Arrange it yourself | A panel or bar stays at its old spot until the next reload, where everything is built at the moved spots anyway |
| `SetAlpha(0)` on `PlayerFrame`, `PetFrame`, `TargetFrame` and `TargetFrame.totFrame`, out of a fight, read first with `GetAlpha` and put back when the bars stop. The engine's own method by the source (Edit Mode replaces only `SetScale`, `SetPoint`, `ClearAllPoints`, `SetShown`, `Hide`: `Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:11-18, 33-36`; no Lua `SetAlpha` on these frames), not protected in the documentation (`SimpleFrameAPIDocumentation.lua:1134`). Device-proven only on the gamepad bar anchors, never on unit frames. New in 0.17.0, only with "Slim bars" On | Slim bars (`SlimBars.lua`) | The game refuses its own actions in the addon's name until a reload, as 0.16.0's chat box did; or "Interface action blocked" once. Switch "Slim bars" Off and reload: the file is then never called |
| That the unit frames stay invisible once set: no game code sets their see-through (Edit Mode's Opacity is applied only to the party, raid and arena frames, `EditModeSystemTemplates.lua:1586-1591, 1654`; `Blizzard_EditMode/Mainline/EditModePresetLayouts.lua:303, 328, 365`), but a fight, a vehicle or a zone change has not been watched on a device | Slim bars | A game frame shows again under or beside our bar. It is set to 0 again at the next world load or placement (debug line "made invisible again"); the snapshot shows each frame's see-through |
| `StatusBar:SetMinMaxValues`, `StatusBar:SetValue` and `FontString:SetText` take a hidden ("secret") number or text from addon code in a real fight (documented `SecretArguments = "AllowedWhenTainted"`, `SimpleStatusBarAPIDocumentation.lua:229, 355`, `SimpleFontStringAPIDocumentation.lua:664`; `SetText` with a hidden number rather than text is the least certain) | Slim bars: health, power, the health number, names, the cast's times | That bar or text stops changing, or stays empty, during fights; the debug log names the refused call once. No error reaches the player |
| `UnitExists`, `UnitLevel`, `UnitCanAttack`, `UnitIsTapDenied` and `UnitPowerType` answer plainly in a fight (not marked as hidden in `UnitDocumentation.lua:763, 1192, 2365, 2474, 2859`) | Slim bars: which bars show, the colours, the level | A bar keeps the state or colour it had; the debug log says once which answer was hidden |
| `UnitCastingInfo` / `UnitChannelInfo`: the sixth answer, `isTradeskill`, is there exactly while the unit casts and is never hidden (`UnitDocumentation.lua:845, 887`); the two times count on the same clock as `GetTime() * 1000` (the game's own bar subtracts them, `Blizzard_UIPanels_Game/Shared/CastingBarFrame.lua:396-401`); a status bar whose two ends are hidden numbers still fills from a plain value | Slim bars: the target's cast bar | The cast bar never shows, shows full or empty at once, or (if the info outlives the cast) stays up to half a second too long |
| `RegisterUnitEvent` on an addon's frame delivers `UNIT_HEALTH`, `UNIT_POWER_UPDATE`, `UNIT_TARGET`, the `UNIT_SPELLCAST_*` events and the rest for "player", "pet" and "target", also in a fight (`SimpleFrameAPIDocumentation.lua:1064`; the game's own frames register the same way, `Blizzard_UnitFrame/Mainline/UnitFrame.lua:90-125, 856`) | Slim bars | A bar only catches up at the next target change or world load |
| The target of target's health: the game sends no event for it and reads it every frame (`Blizzard_UnitFrame/Mainline/TargetFrame.lua:887-890, 907`); ours is read with the player's, the pet's and the target's health events | Slim bars: target of target bar | Its health lags when the target attacks someone other than the player or the pet. A slow tick while that bar shows would fix it |
| A plain frame of ours that takes the mouse, layer MEDIUM, over an invisible unit frame (LOW, `toplevel`, `PlayerFrame.xml:14`, `TargetFrame.xml:52`) takes the tap before it. Device-proven over the game's bars, not over unit frames; the guard is placed from `GetLeft`, `GetBottom`, `GetWidth`, `GetHeight`, `GetEffectiveScale` read out of a fight | Slim bars: the four tap guards | A tap where a game frame used to be targets that unit or opens its menu though nothing is seen there; or (place not readable) that guard is left out and the log says so |
| The bar texture `Interface\TargetingFrame\UI-StatusBar` (the game's own mana bar uses it, `UnitFrame.lua:425`) with `SetStatusBarColor`, and a 1-unit black line as the border at 720p | Slim bars | A bar draws white or not at all; a border line is missing or soft |
| `UnitName(unit)` gives a second answer that is the character's surname, for every kind of unit (after the review the bars join any second answer, as the game's own frames do, and no longer ask `RegionalUniqueNamesEnabled()`). By the source: this client's own name helper joins whatever second answer there is with the surname separator (`Blizzard_FrameXMLUtil/Camelot/NameUtil.lua:4-12`, loaded by `Blizzard_FrameXMLUtil.toc:58-59`; the unit frames show it, `Blizzard_UnitFrame/Mainline/UnitFrame.lua:145-163`, `1094-1096`), and the code shared with other clients tells a surname from a realm's name by `RegionalUniqueNamesEnabled()` (`Blizzard_UnitPopup/Mainline/UnitPopupUtils.lua:126-131`; documented, `UnitDocumentation.lua:536`, not marked as hidden). There is no call that returns a surname alone; `UnitName`'s second answer is documented only as "unitServer" (`UnitDocumentation.lua:2489-2503`). What the device gives was seen for the first answer only ("Forgot" for "Forgot Shards") | Slim bars, row "Names on the bars" (0.20.0) | The bars go on showing the first name alone (`RegionalUniqueNamesEnabled` not `true`, or no second answer): the debug log says "a second name was not joined: the game says it is a realm's name here", once. A realm's name is never shown. If the second answer is hidden in a fight nothing is joined: the bar keeps a whole name it already shows for that unit, else shows the first name |
| `Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR` exists and is a space. The constant is the engine's and its value is not in Blizzard's Lua; a comment there says "a surname separator (a space)" (`Blizzard_ChatFrameBase/Shared/SlashCommands.lua:1163`) | Slim bars: joining the two names | The table is read through `pcall`; missing or not a text, one space is used. Another separator than a space would show as the game writes it |
| A name's width is read from our own font string with `GetUnboundedStringWidth` (documented, `SimpleFontStringAPIDocumentation.lua`; used for the square map's place name since 0.19.0, not yet seen on a device) and the text is shortened with "..." until it fits its room (170 on a main bar, 126 on a small one). A hidden name is not measured: it goes into the font string as it came, which is one line wide and cuts it itself | Slim bars: long names | A long name is cut a little early or late, or (the width not readable) left to the font string to cut. Never an error: the call is in a `pcall` |
| That the pieces the game hangs on the invisible frames go with them, as the source says: the combo point frame makes itself a child of the target frame at load (`Blizzard_UnitFrame/Camelot/ComboFrame.lua:16`), the rogue's and druid's point bars and other class bars are children of the player frame (`Camelot/RogueComboPointBar.xml:4`, `Mainline/ClassPowerBar.xml:4`), as are totems (`Mainline/TotemFrame.xml:56`); the player's own cast bar is attached to the player frame when Edit Mode's "Lock to player frame" is on | Slim bars | By the source: combo points, class bars and totems are **not seen** while "Slim bars" is On (the addon draws none yet), and a locked cast bar is not seen either. If the source is read wrong, one of them floats where the game's frame was |
| `SetPortraitTexture(ourTexture, unit)` from addon code, in and out of a fight (documented, `UnitDocumentation.lua:572`; restrictions unknown), and `GetAttribute("type")` / `GetAttribute("unit")` readable on the game's targeting-bar buttons | Spell pictures, the targeting bars' face buttons | The portrait is not drawn; the picture falls back to a copy of the game's icon (see next row) |
| What `GetTexture` returns for a texture a portrait was drawn on, and whether another texture given that value shows the portrait (not in the source) | Spell pictures, only as the fallback of the row above | A blank or wrong picture on the pet, self and assist buttons of a targeting bar |
| `GetLeft`, `GetBottom`, `GetWidth`, `GetHeight`, `GetEffectiveScale` on the game's frames give plain numbers to an addon out of a fight | Save a snapshot | The line for that piece reads `<secret>` or `?` and it is left out of the overlap check |
| An addon may call `C_EditMode.SaveLayouts` and `OnLayoutAdded` out of combat, and Edit Mode stays usable after the reload that is always asked for. The old Layout helper did the same and was never device-tested | Controller layout | "Interface action blocked" until the reload |
| `GetLayouts` shows a saved layout and the new active index straight after the save. Not relied on: if it does not, the feature stays on and asks for the reload | Controller layout | After the reload the status line says another layout is active |
| `SetPoint` and `SetScale` on the four gamepad bar anchors and on the both-triggers bar are allowed out of combat and are not blamed later in combat | Controller layout | A blocked-action message; switching off and reloading removes every trace |
| Sizes still guessed: the map cluster below 100% (taken as the measured 273 by 283 times the Map size percentage; only a part inside it is scaled, so the real one may be a few units larger), a swing timer 170 by 12 at 80%, and every spot and gap. No longer guesses: the map at 100%, a unit frame 232 by 100 and the pet frame 120 by 49 are measured (probe `layout.sizes`); a bar 208 by 68 is Blizzard's size for a bar that does not grow (`Blizzard_GamepadActionBars/ActionBarStyles.lua:172`) | Controller layout | Pieces overlap or sit off centre until the probe measures the map at 60, 70 and 80% and the timers under the template's settings |
| A spell on a scaled bar that opens its own wheel: the wheel is placed in the button's scaled units, so it may open beside the button. Spell button size starts at 100% for this reason | Controller layout | Below 100% such a wheel opens off its button; the spell still works |
| Whether the game picks its own Gamepad preset when the Gamepad UI is turned off and on again | Controller layout | The status line says another layout is active and the bars stay as the game has them, for that session; the Use my layout row (button Use it) puts ours back at any time. The next login switches back too (0.26.0, the switch back at login, above), but not while the Gamepad UI is off, and not a third time after two logins in a row that had to switch back: that login leaves the game's layout and writes it in the log. A change made while Edit Mode is open is the player's pick and stays |
| Whether the game keeps its controller hint box setting (`GamepadShowPersistentInputLegend`, `Blizzard_Gamepad/UI/PersistentInputLegend/GamepadPersistentInputLegend.lua:273`) for the whole account or per character; the source does not say. The value to put back is kept account-wide (`opts.hintsWas`) and only saved when none is saved yet | Controller layout 0.13.0 | Per character: a second character on the layout keeps its hint box, and a character that first places the layout after another may later get "off" put back; the game's own option (Options, Controller) turns it on again |
| Whether the main bar's spells can be read in a fight. `C_ActionBar.GetActionCooldown` and `GetActionDisplayCount` are documented "SecretWhenCooldownsRestricted", so they may come back secret then | Restriction probe 0.4.0 `bars.spells`; the planned flat strip | The strip could show icons but not cooldowns or counts in a fight |
| `SetAlpha` on a gamepad bar anchor in a fight. Not a protected function in the documentation (`SetPoint` is), but the anchors hold protected spell buttons | Restriction probe 0.4.0 `bars.alpha` (risky); a "Swap" by fading | "Interface action blocked"; fading in a fight would be ruled out |
| A controller press still casts while the main bar's top anchor is far off screen (no screen clamp on the gamepad bars in the source) | Restriction probe 0.4.0 `bars.park` (risky, guided); the planned flat strip | Nothing casts while the bar is off screen; the strip idea would need the bar on screen, faded |
| `InputDeviceIconSetManager:GetActiveInputDeviceIconSet` and `InputIconTextureSetUtility.GetNormalActiveInputIconButtonTexture` (found only in Blizzard's own code, `InputDeviceIconSetManager.lua:57`, `InputIconTexture.lua:565`); a spell button's `ButtonIcon.NormalTexture` holds its picture as an atlas (`InputIconTexture.lua:607-613`) | Restriction probe 0.4.0 `bars.prompts` | The trial says "no pictures read" or "missing"; the strip would need pictures of its own |
| Which of two "priority" key overrides wins (ours on the panel vs Blizzard's gamepad ones) | Controller navigation in our windows; L3 sort | D-pad / A / B do nothing in our windows, or L3 keeps its normal job. Touch still works |
| Custom click names passed through override bindings | Controller navigation | Same as above |
| `GetPlayerFacing` direction convention (0 = north, counter-clockwise) | Quest arrow, rotating minimap | Arrow turns the wrong way. One marked line in `QuestArrow.lua` flips it |
| Minimap yards-per-zoom table (taken from a common map library's values) and six zoom levels | Minimap icons | Icons drift toward or away from the centre as you walk |
| `IsIndoors()` as the indoor/outdoor minimap switch | Minimap icons | Same drift, indoors only |
| Default values of the minimap's quest-area ("haze") transparency (set inside the game engine) | Quest icons | Bringing the minimap haze back needs a reload; the panel asks for one |
| Whether the engine resets the minimap haze values when the world loads, and whether setting them again (alphas 0, ring scalars 0) on login, loading screens and zone changes hides it (0.0.1 did not hide it on the device) | Quest icons | The blue haze still shows on the minimap; no error |
| Whether our own TGA art (`Icons/arrow`, `circle`) loads and faces the right way on this client | Round button, whisper badge, quest arrow | A green square instead of the round button or arrow; text still works |
| Hiding the world-map haze by making its frame transparent | Quest icons | Haze stays visible on the world map. An alternative is noted in the file |
| `C_EncodingUtil` decode functions behave as QuestieDB expects | QuestieDB itself | QuestieDB fails to load; quest features stay off and say why |
| `CanMerchantRepair`, `GetRepairAllCost`, `RepairAllItems`, `InRepairMode`, `SpellIsTargeting` (used by Blizzard's own vendor code but absent from the generated documentation, so their restrictions are unknown) | Repair, sell junk | Repair row shows "PROBLEM", or the game shows its own "blocked" message once |
| `debugstack(start, count1, count2)` taking line counts (only `debugstack()` / `debugstack(level)` appear in Blizzard's source) | Blocked-action report | The report names the blocked function but not our file and line |
| Whether `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` reach addon frames and carry the addon's name first (documented, untested here) | Blocked-action report | Nothing is reported; the game's own message and pop-up still appear |
| `C_Texture.GetAtlasInfo` and the `bags-button-autosort-up` atlas on this client | Bag Sort tab | The tab shows the letters without the icon |
| Whether a setting written at logout sticks (`combinedBags`) | Bags, only when the Gamepad UI is off | Bag does not combine; the row says to use the game's own bag menu |
| `GetChannelList`, `IsInGroup`, `IsInRaid` (source use only) | Chat | A channel button missing from the picker |
| Whether values set on the chat box by an addon stay "clean" for the game's secure commands. By the source, attributes (`SetChatType`, `SetTellTarget`, `SetChannelTarget`) carry no taint, but `ChatFrameUtil.OpenChat` called by an addon writes `ACTIVE_CHAT_EDIT_BOX` / `LAST_ACTIVE_CHAT_EDIT_BOX` tainted, and with the Gamepad UI on the chat frame's controller prompts are then set up by tainted code (`FloatingChatFrame.lua` `FocusGamepad`) | Chat | A typed `/cast` or `/target` right after using the picker is refused, or a controller focus change in combat is blocked and blamed on us, until a reload. If the device shows this: stop calling `OpenChat`, only set the box's target and let the player open chat |
| Blizzard's controller navigation hooks `CreateFrame` (`Blizzard_GamepadSmartNavigation/SmartNavigation.lua:260`); a frame of ours created in combat under a Blizzard panel that has controller focus makes it print "Interface action failed" | Quest icons (map icons are created as needed under the world map) | The chat message once, in combat with the map open; the blocked-action report names our line |
| `SetChatWindowSize` (called inside the game's `FCF_SetChatWindowFontSize`, no source to read): whether sizes above the game's own list (30, 34) are kept across a reload, and whether a chat window that is not in use accepts a size | Chat text size | The size falls back after a reload, or one window keeps its old size (each window's call is guarded on its own) |
| Whether calling `FCF_SetChatWindowFontSize` from addon code with the Gamepad UI on has an after-effect. By the source it only sets fonts and saves the size: no protected call, no edit box. Applied only out of a fight | Chat text size | A block report in the next debug log names it |
| `NUM_CHAT_WINDOWS` (defined in `Blizzard_DeprecatedChatInfo`, which this client may not load) | Chat text size | None: falls back to 10 windows |
| `CHAT_FONT_HEIGHTS` (FloatingChatFrame.lua:33, found by the audit; read only, copied each time the row is drawn or tapped): whether this client fills it | Chat text size | None: falls back to our own copy 12, 14, 16, 18, 20, 24, 27, and the debug log says so on a tap |
| `PADRSTICK` taken as an override binding while the bag is open (the key name is in `GamepadConstants.lua`; only `PADLSTICK` has run on the device) | Bag sorter, "Right stick click" | The right stick keeps its normal job; the Sort tab still works |
| `date("%H:%M:%S", time)` with a time argument (Blizzard's source only shows `date("*t", time)`; it is standard Lua) | Debug log time stamps | The stamp falls back to the old form (seconds and milliseconds from two clocks); guarded so a log line can never raise an error |
| Whether the controller's A release always reaches our navigation button during a long hold, whether A repeats while held, and whether a finger sliding off a button still sends its release | Move things, hold to repeat | A hold keeps moving until the 8-second stop or the screen edge (if the game also repeats A while it is held, until the button is let go or the edge); a single press still nudges |
| `GetLeft` / `GetRight` / `GetTop` / `GetBottom` read straight after `SetPoint` giving the new rectangle | Move things, the screen-edge rule and the panel's corner hop | A piece can be nudged partly off the screen, or the panel does not hop; Reset recovers |
| Whether a moved piece near a screen edge is covered by one of the game's own frames | Move things | The piece is hard to see there; move it or Reset |
| The `EventRegistry` events `MenuProxy.OnShow`, `MenuProxy.OnHide`, `MenuProxy.OnClose` fire on this client with the menu frame as their argument (seen in `Blizzard_Menu/Menu.lua:1755`, `:1848`, `:1852`; event names are plain strings, so the audit cannot check them) | Menu background | No panel on most menus; the quest menu still gets one through the fallback; the debug log says which |
| `Menu.GetManager():GetOpenMenu()` returns the open menu's frame (`Menu.lua:2667`, `:2712`; found by the audit, behaviour untested) | Menu background, fallback only | The fallback finds nothing; one debug line; no panel |
| `QuestMapLogTitleButton_CreateContextMenu` is the function that opens the quest menu and is called by its global name (`QuestMapFrame.lua:2367`, `:2501`; `Blizzard_WorldMap.lua:921`) | Menu background, fallback only | The fallback never runs; the main path is not affected |
| A frame of ours with no parent, in the menu's layer and one level lower, is drawn directly behind the menu (the menu template flattens its layers and has controller glow frames at fixed levels) | Menu background | The panel is invisible or over the text; the feature is switched off again |
| Whether our parentless frame is in the same window as the menu (menus call `SetWindow`; ours stays in the default one and never calls it) | Menu background | Logged as shown but not visible |
| The engine setting `outlineModeShowLootEffectWhenDisabled` exists on this client and brings the sparkle back on low graphics (engine-only, not in Blizzard's interface source; found by testing on PC, where it works). `C_CVar.GetCVar` / `SetCVar` and `CVAR_UPDATE` (with the setting's name first) are documented. Written inside pcall, never in a fight | Loot sparkles | The write does nothing: no sparkle, no error. Switching off may need a full restart to show |
| `WorldMapFrame.BorderFrame:GetPortrait()` returns the book icon (`PortraitFrame.lua:34`; set in `Blizzard_WorldMap.lua:18`), shown at the normal size and hidden in full screen (`Blizzard_WorldMap.lua:40-73`); `WorldMapFrame:Maximize` / `Minimize` are what switch full screen, so a post-hook sees the final state (read, not run; the audit finds the names, not that these are the map's own) | Round button on the map | The button stays at its spot with the map open, or stays on the book's spot after full screen until the map is reopened; tap and hold still work |
| A frame of ours in the HIGH layer, one level above the highest of the map border's pieces (book container +400, ring art +500, title and close button +510: `SharedUIPanelTemplates.xml:381`, `:574`, `PortraitFrame.lua:110-115`), is drawn over the book icon. Not settled by the source: the map has `frameBuffer="true"` (`Blizzard_WorldMap.xml:67`), and how that orders an outside frame is engine behaviour; Forever's `WorldMapFrameStrata` game rule (`Blizzard_WorldMap.lua:376`) could also put the map above HIGH | Round button on the map | The button sits behind the map's border; the book shows over it (taps may still reach it) |
| The atlas `common-dropdown-bg` is missing from this client (the suspected cause of menus with no background) | Explanation only; one debug line reports it | None for the feature |
| `debugstack` argument form; whether `C_UI.Reload` needs a real press (it is only ever called from one; see "Verified" for what the source shows) | Core | Shorter error details |
| Which of two "priority" overrides on the A button wins: ours (held by a hidden button of ours while the controller cursor is on the Sort tab) or the bag footer's own (held by `UIParent`, set again on every footer refresh: `ContainerFrame.lua:2895-2902`, `InputBindingStack/InputFunctionBinding.lua:46-50`). Engine behaviour, not in the Lua source. Ours is set one frame after the cursor arrives and again after each `BAG_UPDATE_DELAYED` | Bag sorter, "D-pad to Sort" | A does nothing on the Sort tab: the tab can be reached with the d-pad but not pressed. Touch and the stick click still sort. The debug log's "A is now: ..." line says who holds A. If so the choice stays Off and the idea is dropped |
| `geterrorhandler` and `seterrorhandler` (Lua built-ins of the game, not in the generated documentation; Blizzard calls `seterrorhandler(HandleLuaError)` once at `Blizzard_ScriptErrors.lua:101` and `geterrorhandler()` in `ErrorUtil.lua:3`). Looked up before use; the chained handler is only set by the risky trial `err.chain` and the old one is put back after a second | Restriction probe 0.3.0, area Errors (testing only, never in the player zips) | The trial says "missing", or the game's error box misses the one test error raised during that second |
| A post-hook on `ScriptErrorsFrame:DisplayMessageInternal` (a mixin method, `Blizzard_ScriptErrorsFrame.lua:88`) sees every error and warning the box takes, without replacing Blizzard's handler; the message and stack may be secret for errors from tainted code | Restriction probe 0.3.0, area Errors; Catch all errors (`ErrorCatcher.lua`, off by default) | The probe's hook trial says "no effect"; Catch all errors lists only Pocket Essentials' own errors, as before. Nothing else changes |
| `seterrorhandler` as Catch all errors' fallback: only when `ScriptErrorsFrame` or its `DisplayMessageInternal` is missing, a handler is chained in front of the current one (it passes every error on) and put back when the feature is switched off, if it is still the one in place | Catch all errors (`ErrorCatcher.lua`, off by default) | Errors are not listed, or the game's error popup stops showing until a reload |
| `geterrorhandler()` read at file load and again at login, compared to tell that another addon replaced the handler (the feature then stands aside as for a known error addon) | Catch all errors | The feature stands aside when it need not, or catches nothing beside an unknown error addon |
| Writing the setting `scriptErrors` (read by Blizzard at `Blizzard_ScriptErrorsFrame.lua:130`) from addon code, out of a fight; the old value is kept in `PocketEssentialsDB.options.errors.oldScriptErrors` and put back | Catch all errors, "Error popup: Hide" | The popup keeps showing; or, if the addon is removed while Hide is chosen, the popup stays off until the setting is turned on again |
| The engine settings `OutlineEngineMode` and `outlineModeShowLootEffectWhenDisabled` exist on this client (engine-only, not in Blizzard's interface source) | Restriction probe 0.3.0, area Graphics | The trial says "not on this client" for that setting |
| `C_CVar.GetCVarInfo` returning seven values for an engine-only setting the same way as for a documented one | Restriction probe 0.3.0, area Graphics | The probe falls back to `GetCVar` / `GetCVarDefault` |
| That a value stored on Blizzard's item buttons through `SmartNavigation_AddJumpNavigationOverride` leaves no taint. Taken from Blizzard's own comment (`Blizzard_GamepadSmartNavigation/Utility.lua:14`) and the code path (`SecureHelper.lua:144`); the probe only tried the setter on a button of ours. The addon cannot check its own write (`issecurevariable` is not in this client). Only a frame is ever passed, only out of a fight | Bag sorter, "D-pad to Sort" | Using an item is blocked after the cursor has been in the bag's first column, until a reload. The choice is Off by default; device steps 13c 2, 6, 7, 10, 12, 13 and 16 look for it |
| Whether Blizzard's cursor really jumps to a button of ours that is outside the focused window and calls `OnSmartNavSelect` / `OnSmartNavDeselect` on it (`SmartNavigation.lua:1503-1530`, `:680`, `:710`; read, not run), and where Up, Down and Left take it from there | Bag sorter, "D-pad to Sort" | Left from the first column wraps round as before, or the tab is reached but A is never taken. Nothing else changes |
| Whether the bag ever gives its item buttons to other slots without a layout pass (`UpdateContainerFrameAnchors`) following (the buttons come from a pool: `ContainerFrame.lua:1046-1056`). The Left jumps are put on the first column again at each layout pass and each time the bag opens | Bag sorter, "D-pad to Sort" | Until the bag is next laid out or opened, Left from a slot that is no longer in the first column still goes to the Sort tab, or a new first-column slot does not |
| `GetBindingAction(key, true)` naming the override that holds a key (used in Blizzard's own code, not in the generated documentation). Read only, for one debug-log line | Bag sorter, "D-pad to Sort" | The log line says "unknown" or something unhelpful; nothing else |
| That moving Blizzard's own item buttons and bag buttons with `ClearAllPoints` / `SetPoint` (nothing else) leaves item use untouched, in and out of a fight. By the source the buttons are not protected frames and a button's place is not a Lua value the item code reads (`ContainerFrame.xml`, `ItemButtonTemplate.xml`, Camelot `MainMenuBarBagButtons.xml`: no `protected`); the probe only tried resizing the bag window, never an item button | Bag sorter, "Bag icons" | Using, moving or selling an item is blocked, or the game refuses the move in a fight. If a button says it is protected in a fight the move waits for the fight to end. The choice is "In the grid" by default; device steps 13d 4, 5, 9 and 10 look for it |
| `GamepadBagBar.BagButtonArray` and `ContainerFrameCombinedBags.Items` are readable by an addon, hold the buttons that are in the grid, and each of those has exactly one anchor point on the same frame (`MainMenuBarBagButtons.xml:99-138`, `ContainerFrame.lua:1047-1106`, `:3033-3035`, `AnchorUtil.lua:122-147`; fields are not seen by the audit) | Bag sorter, "Bag icons" | The choice does nothing and writes one debug line ("bag icons: left alone, ...") |
| That a collapsed bag's slot buttons have no anchor point (they come back from the pool cleared, `Pools.lua` `Pool_HideAndClearAnchors`, and the layout skips them: `ContainerFrame.lua:1082-1086`) | Bag sorter, "Bag icons" | A stale button is counted as in the grid; two buttons then share a place, the choice does nothing while a bag is collapsed and the debug line says "two buttons in one place" |
| That Blizzard's controller navigation finds the moved buttons where they now are (its grid is built from the buttons' places on screen, `SmartNavigation.lua` `UpdateGrid`; rebuilt one frame after the bag opens, `ContainerFrame.lua:2866-2873`) and how it treats a bag picture with an empty space under it | Bag sorter, "Bag icons" | The d-pad skips a row or a button near the top of the bag. Touch is not affected. The fallback is the row of pictures at the bottom, where every column is full |
| The junk coins (0.26.0): the atlas `bags-junkcoin` answers `C_Texture.GetAtlasInfo` and draws from addon code (it is only named in `ContainerFrame.xml:139`, the item buttons' own `JunkIcon`; its size is not in the source, so the coin is drawn at the atlas's own size); every item button in `ContainerFrameCombinedBags.Items` has the plain field `bagID` (set by Blizzard's `OnAttributeChanged`, `ContainerFrame.lua:1824-1843`) and its slot as `GetID()` (`:1857-1864`), readable by an addon and not secret; a texture of ours on a frame of ours (child of `UIParent`, strata HIGH, scaled to the bag) anchored to an item button leaves item use untouched and sits above the item's picture; `BAG_UPDATE_DELAYED` follows every change that makes an item junk or not (a lock or item data that arrives late has no refresh of its own) | Bigger bag, "Coin on junk" (`Bags.lua`, `Coin`); the list is `PE.JunkList` (`Vendor.lua`) | No coins at all (the debug log says "junk coins: this game has no picture ..." or "junk coins: 0 shown"), a coin of the wrong size or a little off the slot's corner, a coin drawn over another window that lies on top of the bag, or a coin that stays on a slot until the next bag update or layout. If anchoring to an item button turned out to block item use, the row is switched Off: the coins then let go of the buttons (`ClearAllPoints`) and are not anchored again |
| `SetAlpha(0)` on the four gamepad bar anchors (`Top/Left/Right/BottomCenteredAnchor`), set and put back in a fight too, and the bars still casting while their anchors are invisible. Proven on the device for `.Bar` (fade, cast after a fight); not yet for the anchors, nor a cast answered inside a fight. No game code sets an anchor's alpha (SOURCE-BRIEF 4); a post-hook on each anchor's `SetAlpha` answers any other value with 0 while the pictures are on | Controller layout 0.13.0 face pictures (`FaceBars.lua`) | "Interface action blocked" when the alpha is set in a fight, or a press that does nothing; switching the layout off puts alpha 1 back |
| Post-hooks on Blizzard's button regions (`icon` `SetTexture` / `SetVertexColor` / `SetDesaturated` / `Show` / `Hide`, `Count` `SetText`, `RangeIndicator`, `SpecialActionIcon`) and on `UpdateAction` / `UpdateState` catch every change the game shows. The buttons are also handed to native code (`C_ActionBar.RegisterActionUIButton`, `ActionButton.lua:550`), which may change them with no Lua call; cooldowns and checked are read by event for that reason | Face pictures | A picture shows an old colour, count or range dot until the next change or event; no error |
| `icon:GetVertexColor()`, `button:GetChecked()`, `ActionButtonSpellAlertManager:HasAlert()` readable in a fight (Blizzard writes plain constants; not documented as secret). A secret answer is treated as white / not checked / no glow | Face pictures | Usable and no-mana colours, the gold edge or the glow missing in fights |
| `C_ActionBar.GetActionCooldownDuration` + `SetCooldownFromDurationObject` on our own Cooldown frame actually draws the sweep (both proven allowed in a fight; the sweep was never seen, nothing was on cooldown), and whether the object covers charges and loss of control | Face pictures | No sweep; the icon is still darkened from `GetActionCooldown(slot).isActive` |
| `GetActionCooldown(slot).isOnGCD` (NeverSecret; documented "do not trust this field unless responding to a `SPELL_UPDATE_COOLDOWN` event"): read on the frame after that event, to keep the global cooldown from darkening every icon | Face pictures | Every icon darkens briefly on each cast, or a real cooldown starting with a cast shows undarkened until the next cooldown event |
| The `OnCooldownDone` script on our own Cooldown frame (in Blizzard's source: `Blizzard_SharedXML/UI.xsd`, set by `Blizzard_CooldownViewer/CooldownViewer.lua:718`) fires when a cooldown given with `SetCooldownFromDurationObject` runs out, in a fight too. It only marks the picture; the darkening is then read on the next frame, outside `SPELL_UPDATE_COOLDOWN` | Face pictures (0.15.0) | A spell stays darkened after its cooldown ends until the next cooldown event, as in 0.14.0; no error |
| `CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")` on this client (the template is in `Blizzard_FrameXMLUtil/Mainline/Cooldown.xml:3`, loaded through `[Family]`; the probe makes the same frame). Without the template a plain Cooldown frame is used; without either the pictures are not built | Face pictures | The game's bars stay, the status line says "this game version cannot draw cooldowns on our pictures" |
| `PageUnit:RegisterActiveActionBarUpdatedCallback` (an addon function inside Blizzard's callback registry, called through `securecallfunction`, `CallbackRegistry.lua:207-211`), `PageUnit:GetActiveBar`, `GetActionButtonByIndex`, the `SetCurrentPage` post-hook and `HookScript` on the stance, possess and targeting bars and on `GamepadMainActionBarFrame`: found only in Blizzard's own code, so their restrictions are unknown. The probe registered the same callback on the device; whether it follows the trigger in a fight is not yet answered | Face pictures | The bar in use does not stand out (every bar at full strength), a swapped-in stance or targeting bar is drawn late, or a blocked message names the hook; the callback cannot be taken off before a reload but does nothing while the pictures are off |
| The tooltip's size (200 by 100) and the controls reminder's size (200 by 100, its background's size in `GamepadPersistentInputLegend.xml`) in the overlap check. The game sizes the tooltip to its text and the reminder to what it lists, so the real sizes are only known on the device | Controller layout 0.16.0, the overlap check and the tooltip's spot | A tall tooltip reaches the quest list or the target's pieces, or the reminder (when On) reaches a piece it was checked clear of; cosmetic, nothing is clicked there |
| Hiding the chat's box textures named in `CHAT_FRAME_TEXTURES` with each texture's own `Hide` (0.16.3). Until 0.16.2 the addon also called `FCF_SetWindowAlpha(frame, 0, true)`, which writes `ChatFrameN.oldAlpha` from addon code: **on the device (2026-11-24, the testing rows of 0.16.2) that one call made the game refuse its own controller actions in the addon's name from login on** (`SetPreferredGamepadInteractTarget`, `TargetUnit`, `ClearTarget`, `SpellStopCasting`, `UseAction`). Rule: never call a function Blizzard wrote in Lua that writes a field on one of the game's frames; use the frame's own engine methods | Controller layout, "the chat without its box" | Confirmed on the device with 0.16.3 (2026-11-24): no refusal with every part of the layout on, the box stays gone, and switching the layout off brings it back. A pop-up whisper window keeps its box |
| The black disc behind the map: its size (the round map is taken to fill the 198-unit Minimap frame, 4 screen units added) and its frame level (one under `Minimap`, on its parent) | Controller layout 0.16.0, the map's black border | The black rim is uneven, too thick or too thin; or, if the game raises the cluster or changes levels later, the disc draws over the map until the next placement or ring redraw. Cosmetic |
| The gamepad radial's "tracking" action (`GamepadRadial.lua:788`) opening `MinimapCluster.Tracking.Button`'s menu while that button is hidden (Map buttons Hidden) | Controller layout 0.16.0, "Map buttons" | The menu opens anchored to the hidden button, in an odd spot; set Map buttons to Shown to use it |
| Whether hiding the two map buttons (and the addon badge under the calendar button) changes what `MinimapCluster` measures as its own size, and so moves the map | Controller layout 0.16.0, "Map buttons" | The map jumps a few units when Map buttons is switched; the layout is placed again on the next sync and the overlap check was run with both states, so it is cosmetic |
| Reading `MinimapCluster.Tracking` and `ChatFrameN.oldAlpha` (fields of Blizzard's frames, a blind spot of the audit's extractor; cited in the code's comments) | Controller layout 0.16.0 | If either is missing on this client that piece is skipped and said once in the debug log |
| The probe's Buffs in a fight trials: the aura table's field names (`icon`, `applications`, `duration`, `expirationTime`, read from `C_UnitAuras.GetAuraDataByAuraInstanceID`), the target frame's aura container path (`TargetFrame.TargetFrameContent.TargetFrameContentContextual.Auras`, Mainline's; Camelot's source shows none) and `Cooldown:SetCooldownFromExpirationTime`, which Blizzard's documentation marks protected | Pocket Probe 0.8.0 (`aura.count`, `aura.fields`, `aura.show`, `aura.blizzard`), testing only | Each is guarded and read with `pcall`; a wrong name gives "missing", a refused call "refused", no container "no aura container under TargetFrame". Those answers are what 0.17.0 needs; no effect on the player's game |
| The probe's `aura.ignore`: `SetIgnoreParentAlpha(true)` called from addon code on the target frame's aura container (made from the game's own templates, `TargetFrameAuraContainer.xml`, so it may be refused), its earlier value put back at once | Pocket Probe 0.8.0 (`aura.ignore`), testing only; risky, out of a fight, only with Risky and Auto on | The call is refused (recorded as an error), or the container keeps our mark until a reload: the game may refuse some controller actions in our name until then, as the other risky trials can. The device step ends with a reload |
| The probe's `aura.custom`: `CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")` and its methods `AddAuraGroup`, `SetUnit`, `GetAuraGroupFrameCount`, `GetAuraGroupFrame` (Blizzard_AuraContainer's Lua, not the documentation folder), and `C_XMLUtil.GetTemplateInfo` to tell a missing template | Pocket Probe 0.8.0 (`aura.custom`), testing only | Each call is guarded: a missing template gives "missing", a refused call "refused". The container and its ten icons are made at load and hidden; in a fight only its methods are called |
| `SetAtlas("CircleMask", false, nil, nil, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")` on a `MaskTexture` made by `CreateMaskTexture`. The game sets the wrap modes in XML (`Blizzard_GamepadActionBars/ActionBarButton.xml:18`) and calls `SetAtlas("CircleMask")` from Lua without them (`ActionBarButton.lua:277`); the documented arguments allow the two wrap strings (`SimpleTextureBaseAPIDocumentation.lua:368-380`) but the source shows no Lua call that passes them. New in 0.23.0 | Round and square pictures (row `b22Marks`, `FaceBars.lua`) | The wrap modes are ignored or refused: the mask edge may show a thin line or the circle may bleed to the picture's corners. The call is made directly, so a refusal would stop the spell pictures through the error guard and the game's bars would come back; the row stays Off by default |
| The sweep's darkness after `SetSwipeTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")` and after `SetSwipeTexture("")` on Off. The game passes the texture alone (`ActionBarButton.lua:253`); our code then sets `SetSwipeColor(0, 0, 0, 0.64)` (the template's own colour). Whether an empty string puts the default sweep back, and whether the colour is kept, is not shown by the source. New in 0.23.0 | Round and square pictures (`FaceBars.lua`) | The sweep may be paler or darker than before, or keep the round shape after the row goes Off; a reload puts it right. Nothing is lost |
| That a mask taken off with `RemoveMaskTexture`, or hidden with its picture, stops masking (`SimpleTextureAPIDocumentation.lua:51-58`), and that a mask added after a colour was set still masks it (`ApplyShape` sets the glow, checked fill, face and dimming colours again after `AddMaskTexture` or `RemoveMaskTexture`, and the redraw that follows sets the backing's, as `MainActionBarFrame.lua:415-419` orders them). New in 0.23.0 | Round and square pictures (`FaceBars.lua`) | A picture stays round after the row goes Off, or a backing stays square with the row On; a reload puts it right |
| How a long section header looks on the device: the game has no plain small-text line for a page, so each of the two lines of the Pocket Essentials page is one large header (`CreateSettingsListSectionHeaderInitializer`, `Blizzard_SettingControls.lua:131-134`), which may be cut off or wrap at 720p | Entry in the game's options (0.23.0, row b23Options) | A line is cut short or runs into the button; the button still works |
| That `Settings` and its functions, `SettingsPanel` and `GameMenuFrame` exist at `PLAYER_LOGIN` (Blizzard_Settings_Shared loads for both screens, `Blizzard_Settings_Shared.toc:7`; the page is added from `PE:OnLogin`) | Entry in the game's options | Nothing is added and the debug log says `options entry: not added: the game has no <name>`; the AddOns tab does not show |
| What B does with our window and the Esc menu: closing the options runs `HideUIPanel` and then `ToggleGameMenu` (`Blizzard_SettingsPanel.lua:295-302`), so the options' `OnHide` comes before the Esc menu shows; the wish reads both menus on the next frame. Whether the game ever shows the Esc menu later than that frame, or closes our window after it opened, is only known on the device | Entry in the game's options | The settings window opens and is closed again at once by the Esc menu, or opens while the Esc menu is up; press Open again or type /pe |
| Telling that an Esc menu button opened another game window (each button hides the Esc menu, then runs its action: `Blizzard_GameMenu/Shared/GameMenuFrame.lua:166-171`): read on the next frame through `EditModeManagerFrame:IsShown()`, `GetUIPanel` for the panel manager's five places (`UIParentPanelManager.lua:946-948`) and `StaticPopup_Visible("CAMP" / "QUIT")` (`StaticPopup.lua:179-181`). Whether the log-out pop-up is already shown on that frame (it follows the game's camping event), and the shop, which is not read, are only known on the device | Entry in the game's options (0.23.0 review fix) | Our settings window opens on top of the shop or the log-out countdown; it can be closed with B as usual |
| Where the game's page marker (`PageTracker`, 20 above the main bar while a modifier is held: `ActionBarTemplates.xml:639-642`) stands once the real bars are 100 up, and whether a wheel takes its button's offset at the bar's scale (0.6) or at full scale (100 up is enough either way). The marker is a visible frame of the game's that follows the main bar, so it moves about 29 up, near the LB+LT prompt; with the zzz (`b23Rest`) and Slim bars On it lies on about 13 by 18 of the zzz while LB or RB is held (worked out from the XML, not seen). New in 0.23.0 | Spell wheels inside the screen (row `b23Wheels`, `ControllerLayout.lua`) | The marker overlaps the LB+LT prompt or part of the zzz, or a wheel is still cut at one edge; turn the row Off and reload. Nothing is lost |
| That `PET_ATTACK_START` and `PET_ATTACK_STOP` reach an addon's own frame on camelot (`PetInfoDocumentation.lua:172, 178`; the game's pet frame registers them, `Blizzard_UnitFrame/Mainline/PetFrame.lua:120-124`). New in 0.24.0 | Pet power and attacking (row `b24PetPower`, `SlimMarks.lua`) | No red pulse on the pet bar while the pet attacks, and no `pet attack:` line in the debug log; the power strip still works |
| The game's totem box's rectangle while it holds no totem: `TotemFrame` is then hidden and has no place, and `PlayerBottomManagedFrameContainer` is 1 tall (`minimumHeight`, `PlayerFrameTemplates.xml:12-17`), so the guard is placed from the box's top left with room for four buttons (160 by 45, `Plan.MARKS.totemGuard`) and keeps that place in a fight. Worked out from the layout code (`LayoutFrame.lua`, `ManagedFrameSystem.lua:46-50`), not seen. The buttons stand 2 above `TotemFrame`'s top (`TotemFrame.xml:61`, topPadding -2), inside the player frame, whose own tap guard is there. The offline test covers one to four totems, dropped before and in a fight. New in 0.24.0 | Totems (row `b24Totems`, `SlimMarks.lua`) | A guard too small or in the wrong place: a tap could reach an invisible totem button, and a right tap destroys that totem. The row's debug line `totems: guard placed: ...` gives the rectangle to compare with a snapshot |
| That `GetTotemDuration(slot)` (`TotemDocumentation.lua:44-57`, a `LuaDurationObject`; no Blizzard Lua calls it) gives an object that `SetCooldownFromDurationObject` (`FrameAPICooldownDocumentation.lua:308`) draws as the totem's time left on our own Cooldown frame, in a fight too. The call is the one the face pictures use, device-proven allowed in a fight on our frame (for the action bar's duration objects, not a totem's); `Cooldown:SetCooldown` (`:281`) is never called. Both are marked protected in the documentation (`IsProtectedFunction`); the difference is that only `SetCooldownFromDurationObject` has been seen to work on the device. The object is passed as it came, a hidden one too; a plain nil is not passed. New in 0.24.0 | Totems (row `b24Totems`, `SlimMarks.lua`) | No time left on a totem (the slot still shows the totem's picture), and `totems: a totem's time could not be shown` in the debug log when the call raised or gave nothing |
| How the happiness faces `UI-PetMad`, `UI-PetNeutral` and `UI-PetHappiness` (`Blizzard_FrameXML/PetHappiness.lua:1-24`) look at 17 by 17; the game draws them 24 by 23 (`PetHappiness.xml:4`). New in 0.24.0 | Pet happiness (row `b24Happy`) | The face is hard to read or squashed; the tooltip still says the level |
| That `COMBO_TARGET_CHANGED` (`UnitDocumentation.lua:3571`) and `UNIT_POWER_POINT_CHARGE` (`:4543`) reach an addon's own frame on camelot. The combo points are read as the game's camelot combo frames read them, `GetComboPoints("player", "target")` (`:91-106`; `Blizzard_UnitFrame/Camelot/ComboFrame.lua:101`, `TargetBoundComboPointBar.lua:24`), on their events (`ComboFrame.lua:26-31`, `TargetBoundComboPointBar.lua:6-8`); a hidden count goes to the bar as it came. New in 0.24.0 | Combo points (row `b24Combo`, `SlimMarks.lua`) | When points move to a new target with the same count, the bar waits for the next power event to show them |
| That a target with no raid marker gives a plain nil from `GetRaidTargetIndex("target")` (`RaidMarkersDocumentation.lua:55-68`: SecretReturns, Nilable). If the game gives a hidden "nothing" instead, it goes to `SetSpriteSheetCell` as it came (no comparison is made on it) and the texture is asked to draw cell nil. New in 0.24.0 | Raid marker (row `b24Marks`, `SlimMarks.lua`) | The call refuses: the mark stays hidden and the debug log says `marks: the raid marker could not be drawn: ...` once; or the engine draws an empty cell. A marked target then still shows its marker |
| That a druid's power kind being `ENERGY` (`UnitPowerType("player")`, `UnitDocumentation.lua:2859`, read again on `UNIT_DISPLAYPOWER`) stands for cat form. `GetShapeshiftFormID` is not in the generated documentation. New in 0.24.0 | Combo points (row `b24Combo`, `SlimMarks.lua`) | The points show in another form that uses energy, or not at all in cat form; the `combo:` line in the debug log says which form was seen |
| How the target's kind looks as an edge inside the target bar: gold (0.89, 0.73, 0.23) for an elite, silver (0.79, 0.80, 0.82) for a rare, 3 units for a boss or a rare elite and 2 otherwise (`Plan.MARKS.edge`); the game draws winged art outside its frame (`Blizzard_UnitFrame/Camelot/TargetFrameUtils.lua:9-19`) that the plan has no room for. New in 0.24.0 | Kind and level (row `b24Elite`, `SlimMarks.lua`) | The edge is hard to see or the two widths look alike; the log line `elite: <kind>, ...` names the kind |
| That `SetAlphaFromBoolean` (`SimpleRegionAPIDocumentation.lua:134-145`, SecretArguments "AllowedWhenTainted") takes the hidden answer of `UnitIsPVP` (`UnitDocumentation.lua:2225`, hidden while the unit's identity is restricted) from an addon on its own texture, with the two alphas left to their defaults. No Blizzard Lua calls it; `UnitFrameUtil.lua:487` says tainted callers must use it for a hidden flag. New in 0.24.0 | PvP mark (row `b24PvP`, `SlimMarks.lua`) | A refusal: the mark stays at its last alpha (flagged or not as it was), and the debug log says `pvp: the mark could not take the flag (it stays as it was): ...` once |
| That `PLAYER_PVP_FLAG_CHANGED` (`PvpInfoDocumentation.lua:1386`) reaches an addon's own frame on camelot; the game's player frame registers it (`Blizzard_UnitFrame/Mainline/PlayerFrame.lua:73`). `UNIT_FACTION` for the player is held too. New in 0.24.0 | PvP mark (row `b24PvP`, `SlimMarks.lua`) | Your mark follows the flag only at the next `UNIT_FACTION` or target change, so it can lag a flag change; the `pvp: player ...` line shows when it was read |
| That `SetVertexColorFromBoolean` (`SimpleRegionAPIDocumentation.lua:205-216`, SecretArguments "AllowedWhenTainted") works on a status bar's own fill texture (`GetStatusBarTexture`, `SimpleStatusBarAPIDocumentation.lua:136-147`) with plain `{ r, g, b, a }` colour tables, and that the fill keeps the grey until `SetStatusBarColor` runs again. The game's own cast bar may colour its fill differently, and no Blizzard Lua calls it. New in 0.24.0 | Cast bar icon and shield (row `b24Cast`, `SlimMarks.lua`) | The cast bar stays gold for a cast that cannot be interrupted (the shield still shows); the debug log says `cast: the bar's grey was refused: ...` once |
| What `UnitThreatSituation` (`UnitDocumentation.lua:3279`, SecretWhenUnitThreatStateRestricted) gives on camelot while threat is restricted (in an instance or a fight). A hidden answer gets no edge and no `GetThreatStatusColor` call (that call does not take a hidden value from an addon); a plain 1 to 3 gets the edge. New in 0.24.0 | Aggro edge (row `b24Aggro`, `SlimMarks.lua`) | No aggro edge where threat is restricted; the debug log says `aggro: hidden by the game` once a session |
| How the in-combat swords `UI-HUD-UnitFrame-Player-CombatIcon` (`Blizzard_UnitFrame/Mainline/PlayerFrame.xml:360`, drawn at its atlas size there) look drawn 20 by 20 in the middle of the zzz's room (26 by 28, `Plan.REST`). New in 0.24.0 | In-combat swords (row `b24States`, `SlimMarks.lua`) | The swords look squashed or too small; the `states: combat on` line says when they show |
| That a druid's power kind other than `MANA` (`UnitPowerType("player")`, `UnitDocumentation.lua:2859`; `ENERGY` in cat form, `RAGE` in bear form) stands for the forms that hide the mana, and that `UnitPower("player", Enum.PowerType.Mana)` gives the mana then (`:2732-2747`). New in 0.24.0 | Druid mana (row `b24States`, `SlimMarks.lua`) | The strip shows in another form or not in cat or bear form; the `states: druid mana shown` / `hidden` line says when |
| What `C_UnitAuras.GetAuraDataByIndex("target", i, "HARMFUL\|PLAYER")` (`UnitAuraDocumentation.lua:208-224`, SecretWhenUnitAuraRestricted) gives on camelot while auras are restricted: an AuraData table with hidden fields, one hidden value for the whole aura, nothing, or a refusal. The fields used are `icon` and `auraInstanceID` (the AuraData structure is not in the forever branch's generated documentation; the names are those the game's own aura button reads, `TargetFrameAuraButton.lua:80`). A hidden icon goes to `SetTexture` as it came; a hidden whole aura or a refusal shows no debuff from there on. `GetAuraDuration` and `GetAuraApplicationDisplayCount` (`:286`, `:128`, SecretArguments "AllowedWhenUntainted") are refused for a hidden `auraInstanceID`; then the picture shows with no sweep and no count. New in 0.24.0 | Your debuffs on the target (row `b24Debuffs`, `SlimMarks.lua`) | In a restricted fight no debuff shows, or only the pictures; the debug log says `debuffs: hidden by the game` once a fight |
| That `SetCooldownFromDurationObject` (`FrameAPICooldownDocumentation.lua:308`, IsProtectedFunction, SecretArguments "AllowedWhenUntainted") takes the duration object of `C_UnitAuras.GetAuraDuration` on our own Cooldown frame, also a hidden one, and draws the sweep. Device-proven only for the action bar's duration objects (FaceBars.lua); `Cooldown:SetCooldown` (`:281`) is never called. With a hidden duration the engine may refuse it (no sweep) or draw it. New in 0.24.0 | Your debuffs on the target (row `b24Debuffs`, `SlimMarks.lua`) | No sweep on a debuff (its picture and count still show); the debug log says `debuffs: the time was refused: ...` once |
| That `CVAR_UPDATE` (`ConsoleDocumentation.lua:174-183`) fires for `InputDeviceInterfaceStyle` when the game's Gamepad UI box changes it (the box calls `SetCVar("InputDeviceInterfaceStyle", ...)`, `Blizzard_SettingsDefinitions_Shared/Gamepad.lua:276-286`; the game has no event of its own for the style, `InputInterfaceStyleDocumentation.lua`), and that `C_InputInterfaceStyle.GetCurrentStyle` gives the new style one frame later (the step aside reads it then). The name is compared in lower case. New in 0.24.0 | Step aside without the Gamepad UI (row `b24StepAside`, `Core.lua`) | Switching the box while playing does nothing: no step aside (or back) until the next login or reload, which decides at its first `PLAYER_ENTERING_WORLD`; no `step aside:` line in the debug log at the switch |
| Whether the game reloads the interface when the Gamepad UI box changes. Built to work either way: without a reload the step aside runs a frame after the change; with one, the next login decides at its first `PLAYER_ENTERING_WORLD`, and `PE.charDB.ctrlAside` carries "our layout was put away" across it (a login with the Gamepad UI on brings our layout back; with it still off nothing changes, so a reload asks for no reload). New in 0.24.0 | Step aside without the Gamepad UI (row `b24StepAside`, `Core.lua`, `ControllerLayout.lua`) | With a reload in between, our screen shows for a moment at the login before the step aside (the features start at login as before; the decision comes at `PLAYER_ENTERING_WORLD`) |
| That the large timer row is what `C_CooldownViewer.GetCooldownViewerCategorySet(Enum.CooldownViewerCategory.Essential)` counts (`CooldownViewerDocumentation.lua:11`, a list of cooldown IDs), with the game's switch `C_CVar.GetCVar("cooldownViewerEnabled")` ("1" is on) and `C_CooldownViewer.IsCooldownViewerAvailable()` (`:76`). The set is the spells chosen for that category, not what the game draws this second (a spell that is not learned, or hidden while inactive, may be in it or not). Also that `Cooldown:SetCountdownFont(fontName)` (`FrameAPICooldownDocumentation.lua:359`) takes the name of a font object of ours (made with `CreateFont`) and that the game keeps drawing its countdown numbers in it | Your debuffs: bigger, with numbers (row `b25Debuffs`, `SlimMarks.lua`): Auto hides ours when the game's timers stand by side above the target (`Plan.LargeAboveTarget`), the switch is on, the manager is available and the large row set is not empty | Auto steps back when the large row would show nothing, or shows ours over the game's large row, and the game's numbers stay at its size. Nothing is raised: every read is under `pcall`, and a hidden or failed answer counts as "not in use", so ours show. Set the row "Your debuffs: Auto, On or Off" to On or Off. |
| That the Modern preset (`Enum.EditModePresetLayouts.Modern`, the game's default layout, `EditModeManagerConstantsDocumentation.lua:632, 1052`) is the keyboard-and-mouse layout on camelot. A step aside sets it when the remembered layout is a gamepad one (the Gamepad preset, or a saved layout of Gamepad style, `EditModeManagerDocumentation.lua:178`). New in 0.24.0 | Step aside without the Gamepad UI (row `b24StepAside`, `ControllerLayout.lua`, `Snap.AsideTarget`) | The screen after a step aside is laid out for a controller, not for keyboard and mouse; the player picks another layout in Edit Mode (none of the player's layouts is changed) |
| `SetAlpha(0)` on `PartyFrame` (`Blizzard_UnitFrame/Shared/PartyFrame.xml:3`), out of a fight, as for the other four unit frames. Its party member frames are its children (`PartyFrame.lua:21`), and so are the raid-style ones the Gamepad UI always uses (`CompactPartyFrame.lua:5`; `Blizzard_EditMode/Shared/EditModeManager.lua:468-471`), so one see-through should hide both. Edit Mode's Opacity setting reaches the party frames only while the layout's `UseRaidStylePartyFrames` is on (`ShouldShowSetting`, `EditModeSystemTemplates.lua:1405-1407`; `UpdateSystemSettingOpacity` sets the see-through only then, `:1586-1591`). The Party piece we write has `UseRaidStylePartyFrames` 0, so Edit Mode does not set their see-through; a layout of the player's own that has it on and Opacity under 100 would set it when that setting changes. Its tap guard covers only the teammate boxes that show (their union), not the frame's own rectangle, which grows with its members (five raid-style frames upright reach the chat): a tap on the rest of the invisible frames may target a teammate. New in 0.25.0, only with the row On | Teammate boxes (row `b25Party`, `SlimBars.lua`, `TeamBoxes.lua`) | The game's party frames show again until the next placement check (a reload, or the next time the layout is placed), or a tap beside the boxes targets a teammate. The debug lines `slim bars: the game's party frames made invisible` and `slim bars: tap guard over the game's party frames: over the teammate boxes, ... (the game's party frames: ...)` give the see-through, the guard's rectangle and the game frame's own. Switch the row Off: the see-through comes back (out of a fight) |
| That `UnitHealthPercent(unit, true, CurveConstants.ScaleTo100)` (`UnitDocumentation.lua:1506-1522`, SecretWhenCurveSecret; `Blizzard_SharedXMLBase/CurveConstants.lua:9-12`) gives a teammate's health from 0 to 100 to an addon in a fight, as a hidden value that `FontString:SetFormattedText("%.0f%%", ...)` (`SimpleFontStringAPIDocumentation.lua:539-548`, "AllowedWhenTainted") takes. The curve is the game's own object, passed as it is; no Blizzard Lua calls `UnitHealthPercent`. Used only while the health is hidden. New in 0.25.0, only with the row On | Teammate boxes (row `b25Party`, `TeamBoxes.lua`) | No percent in a restricted fight: the box keeps its last text (its fill still follows the health), and the debug log says `party: UnitHealthPercent failed: ...` or `party: FontString:SetFormattedText (a percent) failed: ...` once |
| That writing the party frames' Edit Mode piece (`UnitFrame` index `Party`, `EditModeManagerConstantsDocumentation.lua:826`) BOTTOMLEFT on UIParent at the first teammate box, with `UseRaidStylePartyFrames` 0 (`:794`), moves them there. The piece is `alwaysUseTopLeftAnchor` (`PartyFrame.xml:10`), which Edit Mode applies only when the player saves in Edit Mode (`EditModeSystemTemplates.lua:112-114`), and the Gamepad UI uses the raid style whatever the setting says. New in 0.25.0, only with the row On and Slim bars On | Teammate boxes (row `b25Party`, `ControllerLayout.lua` `Plan.Pieces`, `Snap.PartyRow`) | The game's (invisible) party frames stay at the preset's spot under the top left corner, where their guard then is. The row Off puts back the copy of the layout's own entry (`b25PartyBefore`) |
| That `ObjectiveTrackerFrame:Hide()` and `:Show()` from our code, out of a fight and only while the list is out of its default spot (`EditModeSystemMixin:IsInDefaultPosition`, `Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:882-884`), leave nothing behind that the game needs later in a fight. Read in the source, not proven: the list has no protected part (no secure template or protected flag in `Blizzard_ObjectiveTracker`), its Hide is `HideOverride` (`:158-164`, no write), and its OnHide and OnShow scripts take it out of and into the game's managed column only in its default spot (`Blizzard_ManagedFrameSystem/Shared/ManagedFrameSystem.lua:62-64, 94-96`), the column that also holds the boss frames. Also that a hook on its Show (`hooksecurefunc`) sees each time the game shows it again (its Update, `Blizzard_ObjectiveTracker/Blizzard_ObjectiveTrackerContainer.lua:117-127`), and that `C_QuestLog.GetQuestTimers()` (`QuestLogDocumentation.lua:540-547`) answers the seconds left of each timed quest as a plain number, counting down (the game's own box reads it again every frame, `Blizzard_QuestTimer.lua:117-121`). New in 0.25.0, only with the row On | Quest list off, quest timer (row `b25Quests`, `QuestTimer.lua`) | An "Interface action blocked" naming Pocket Essentials later in a fight, or the list showing again until the game next shows it (the debug lines `quests: list hidden` and `core: held for after the fight: quests:hide` say when it was hidden); or no quest timer, or one that does not count down. Switch the row Off: the list comes back (out of a fight) |
| `issecurevariable(name)` (an engine global, not used in the Forever source) read under `pcall` for `ACTIVE_CHAT_EDIT_BOX`, `LAST_ACTIVE_CHAT_EDIT_BOX` and `SELECTED_CHAT_FRAME`. The audit lists these three as events; they are global names passed as strings. New in 0.28.0 | Chat trace (row `c28Trace`) | The trace prints "taint ?" for them |
| That a frame attribute written by addon code (`tellTarget`, `channelTarget`, `chatType` on the chat box, `ChatFrameEditBox.lua:14-49`) taints what the game reads from it later. This is engine behaviour the source cannot show, and it is the first suspect for chat that stops working after a few messages. New in 0.28.0 | Chat: A only (row `c28AOnly`), the test that rules it in or out | The suspect is wrong: with A only On chat still breaks, and the cause is elsewhere (the trace shows where) |
| The internal fields `GamepadMode.FrameControlsManager.shownFrames` and `chatFrame.footer.isShown` (`FrameControlsManager.lua:153, 405-492`, `PromptedBindingFooter.lua:366-388`) read from addon code, and `isGamepadMenuOpen` on the chat frame (`FloatingChatFrame.lua:130, 258-263`). Read only, under `pcall`. New in 0.28.0 | Chat stuck check, Chat trace | A later client renames them: the answer reads "?" and no stuck chat is found |
| `EventRegistry` callbacks `ChatFrame.OnEditBoxShow`, `OnEditBoxHide`, `OnEditBoxFocusGained`, `OnEditBoxFocusLost` and `OnEditBoxPreSendText` (`ChatFrameEditBox.lua:389, 394, 407, 415, 558`) run inside the chat box's own call chain and do not taint it (they are dispatched by `secureexecuterange`). Ours only read and log. New in 0.28.0 | Chat trace, Chat stuck check | A callback taints the box: the same fault the rows look for, caused by looking; switch the rows Off |
| That `C_ChatInfo.SendChatMessage` (documented with restrictions) is allowed from a tap of ours in an ordinary fight, and that instance groups (`LE_PARTY_CATEGORY_INSTANCE`, a client global, and the `INSTANCE_CHAT` type) exist on Forever at all. We refuse in fights and where the game blocks addon chat, so only the second can matter. New in 0.28.0 | Quick messages | A line is not sent and a blocked-action notice shows; without instance groups the instance branch is never taken and raid, party and Say still work |
| `GetChatWindowInfo(id)` (sixth answer, the background alpha) and `SetChatWindowAlpha(id, alpha)`, client globals used by `FloatingChatFrame.lua:461, 1053-1063` and not in the generated documentation. A change writes only the game's saved value and asks for one reload; the game loads that value at login and keeps it through its own fades. No texture alpha is set and `frame.oldAlpha` is never written. While the row is On, the Screen layout leaves the chat window's own dark box shown (`PE.Chat.BoxShown`, read by `PlaceChat` in `ControllerLayout.lua`; owner decision 5), so the game's box shows at the chosen darkness; Off, the layout hides it as before. New in 0.28.0 | Chat background (row `chatDark`) | The saved value does not change after the reload, so the darkness stays as it was; Off still puts this character's own value back |
| `AuraButton:EnableMouse(false)` from the container's `initializeFrame` (not in `AuraButton.xml`'s forbidden list, `:17-25`; another addon guards it with `InCombatLockdown`, which hints that a fight may refuse it). Called out of a fight only, under `pcall`. New in 0.28.0 | Debuffs drawn by the game | The call is refused: the icons take a tap or show a tooltip until a reload |
| `SetSize`, `CreateTexture` and `CreateFrame` children from `initializeFrame` on a `CustomAuraContainerTemplate` button (the source validates handed-in regions as descendants, so making them there is expected); nothing in Blizzard's own code uses this template, so this is its first device run. New in 0.28.0 | Debuffs drawn by the game | An error in the wrapped function goes to the error log and that icon is only partly styled; the log says the game refused its box and the old icons come back |
| Whether `DenyTaintedAccessWhenAurasAreSecret` (`SimpleFrameScriptObjectConstantsDocumentation.lua:41`, applied at `Blizzard_AuraContainerFrameProviders.lua:82-86`) also locks our buttons out of a fight, and that the container clears its icons when "target" has no unit (ours is a child of the target bar, which hides then). New in 0.28.0 | Debuffs drawn by the game | A size change waits for a reload; an old icon lingers with no target (it should not show) |
| That anchoring an addon texture to a status bar's fill texture follows the fill while the value is hidden (the game does it untainted, `CompactUnitFrame.lua:1268, 1348-1349`), that `UnitHealthPercent` on "target" answers an addon in PvP (`UnitTokenPvPRestrictedForAddOns`, `UnitDocumentation.lua:1515`), and that a plain `SetAlpha(1)` clears a hidden Alpha aspect (`SecretAspectConstantsDocumentation.lua:26`). New in 0.28.0 | Low-health colour, Fade teammates out of range | The violet covers the whole bar or none of it (a second bar with the same values is the fallback and the log says so once); no violet in PvP; the layout snapshot reads "secret" for an alpha |
| `GetNamePlateForUnit` and the fields `plate.UnitFrame` and `UnitFrame.HealthBarsContainer` (XML names, read only), `IsProtected` on the enemy plate's `UnitFrame`, and `UnitIsRelatedToActiveQuest` / `UnitCanAttack` answering plainly on plates in fights. Whether `CompactUnitFrame_UpdateCenterStatusIcon` (`CompactUnitFrame.lua:1518`) sets a plate's alpha back to 1, and whether `UnitIsRelatedToActiveQuest` turns false once an objective is done. A hidden `UnitCanAttack` answer counts as "not known to be an enemy": no sword and no fade on that plate (logged once as "enemy check hidden"). New in 0.28.0 | Quest mob marks, Spot your target, Fade other nameplates | No sword, or a sword that stays until the quest is handed in; a faded plate pops back to full until the next target change (the log says "alpha reset seen"); no fade on a protected plate, and no blocked action |
| `LE_GAME_ERR_BADATTACKFACING`, `LE_GAME_ERR_BADATTACKPOS` and `LE_GAME_ERR_GENERIC_NO_TARGET` exist (none is named in the Forever source; each is looked up in `_G` and skipped if nil), and that `SetMessageTypeEnabled` writing the game's black-list table taints `UIErrorsFrame`'s event run (it calls nothing protected; the blocked-action hook would show it). New in 0.28.0 | Quiet red errors | Wrong-facing and no-target messages still show; at worst one blocked-action line |
| That the LossOfControl piece is editable in Edit Mode with the Gamepad UI on Forever (`EditModeManager.xml:406`, `EditModeManager.lua:2952-2968`, shared code), so `Enum.EditModeSystem.LossOfControl` and its Size setting (written as a layout row, 5 = 100%) take effect after a reload. New in 0.28.0 | Smaller stun alert | The size write is ignored and the box keeps its size |
| That `GameTooltip:Hide()` from our `OnShow` hook runs the game's `GameTooltip_OnHide` from addon code without a blocked action. The hook cannot be removed, so after the first switch-on it stays and does nothing while Off. New in 0.28.0 | No tooltips in fights | A blocked-action line after a hover in a fight; switch the row Off |
| `GetBattlefieldStatus` and `GetMaxBattlefieldID` (only in Blizzard code, `PVPHelper.lua:342`, `EventImplementation.lua:355-356`, undocumented), `GetBattlefieldPortExpiration` (only in the Cata flavour's `Blizzard_UIPanels_Game/Cata/PVPFrame.lua:1032`, which compares it with `<= 10` and shows it as whole seconds; that file probably does not load on camelot, so it stays unverified there), and Forever having a battleground queue or a dungeon-finder pop at all (`GetLFGProposal` and the LFG frames do not load on camelot and are not used). The party invite (60 s) is the pop most likely seen. New in 0.28.0 | Queue and invite alert | No battleground countdown: the alert says "Battleground ready" with no number, or never fires |
| `GetQuestLogRewardXP(questID)` (undocumented; the game calls it at `QuestUtils.lua:771`) and the fields `StatusTrackingBarInfo.BarsEnum.Experience`, `container.shownBarIndex`, `GetShownBar` and `.StatusBar` on the XP bar's container. Where the band sits against the game's rested band is not known. New in 0.28.0 | Quest XP preview | A nil or 0 answer shows no band; a moved field hides the band; it may draw over the rested band |
| `GetChildren` on the quest menu may answer hidden values under restricted mode (`SecretReturnsForAspect` Hierarchy), and the real item rectangles when the menu frame is small are not known. Read only, under `pcall` and `issecretvalue`. New in 0.28.0 | Menu background | The panel falls back to the menu's corners; the log lines with the rectangles show what was read |
| Where the game's Battle.net notification (`BNToastFrame`) shows on the handheld: worked out from source only (the owner had no screenshot), as 53 over the chat's top (27 for `ChatAlertFrame`, `Blizzard_ChatFrameBase/Shared/ChatAlertFrameMixin.lua:7`, plus 26 for the text-to-speech frame stacked under it, `Blizzard_ChatFrame/Shared/TextToSpeech.xml:3-4`, taken as shown with the Gamepad UI on) and from 34 left of the chat's left, 250 wide, 63 tall for a friend coming online (`Blizzard_BNet/Mainline/BNet.lua:291-296`). The friends button (32 more) is taken as hidden with the Gamepad UI (`Blizzard_QuickJoin/QuickJoinToast.lua:93-100`), so the rectangle in the plan does not count it. The owner saw the old button cover most of the notification, more than that rectangle gives (44% of its height), so the PE button's default clears the highest place it can sit: 32 higher, as if the friends button showed under it too (`Plan.TOAST.spare`, used for the button only). Plan constants only (`Plan.TOAST`); nothing is read at run time. New in 0.29.0 | The PE button's default spot with the game's timers placed (`ControllerLayout.lua` `Plan.ToastRect`, `Plan.HubSpot`) | If the friends button does not show, the button sits 32 higher than it needs to (38 over the notification instead of 6); if the text-to-speech frame is hidden too, 58 higher. If the notification can sit higher still, its top reaches into the button. The Battle.net notification room itself stays the derived rectangle, so the overlap sweeps check the pieces against it, not against the highest place. TESTING 43 asks for one screenshot with a notification showing |
| `CompleteQuest`, `GetQuestReward`, `SelectActiveQuest(i)` (the greeting list) and the readers `GetQuestID`, `GetTitleText`, `GetNumQuestChoices`, `GetQuestMoneyToGet`, `IsQuestCompletable`, `GetNumQuestCurrencies`, `GetNumQuestItems`, `GetQuestItemLink`, `GetNumQuestRewards`, `GetNumActiveQuests`, `GetActiveTitle`, `GetActiveQuestID` (0.30.0; all called by Blizzard's own quest window, `Blizzard_UIPanels_Game/Mainline/QuestFrame.lua` and `QuestInfo.lua:646-647`, but absent from the generated documentation, so whether an addon may call the three that act is unknown) | Auto turn-in (`QuestAuto.lua`) | A reader that is missing, raises or answers a hidden value is a stop: the page stays open for the player, one debug line. An acting call the game refuses shows the game's own message once; `PE.Auto.Call` then switches Auto turn-in off and remembers it in the saved settings until the addon's version changes (keys `questTurnIn:select`, `questTurnIn:complete`, `questTurnIn:reward`), and its row reads "The game does not allow this here." The probe (0.9.0) is to try them first |
| `C_GossipInfo.SelectActiveQuest` takes the quest ID: the generated docs name its argument `optionID`, but the game's own gossip button passes its ID, which is set to the quest ID (`Shared/GossipFrameShared.lua:55-63`) | Auto turn-in | Nothing opens: the hand-in is not confirmed, Auto turn-in stops for the visit (one debug line), the list stays for the player |
| `UnitGUID("npc")` (then `"questnpc"`) naming the NPC on the quest window's pages, as on the gossip window | Auto turn-in | No NPC read on a page: nothing is done there (debug line "no NPC"); the player hands in as before |
| The order of the game's events after a hand-in (`QUEST_TURNED_IN`, `QUEST_FINISHED`, then `GOSSIP_SHOW` again) and that `QUEST_TURNED_IN` comes within a second | Auto turn-in | Late: no "Handed in" line and the visit stops (one debug line); the next talk goes on with the other quests |
| `AcceptQuest`, `SelectAvailableQuest(i)` (the greeting list) and the readers `QuestGetAutoAccept`, `QuestFlagsPVP`, `GetNumAvailableQuests`, `GetAvailableQuestInfo` (its 5th answer, the quest ID) (0.30.0; all called by Blizzard's own quest window, `Blizzard_UIPanels_Game/Mainline/QuestFrame.lua:337`, `:393`, `:476`, `:570`, `:639-647`, but absent from the generated documentation, so whether an addon may call the two that act is unknown) | Auto accept quests (`QuestAuto.lua`) | A reader that is missing, raises or answers a hidden value leaves the quest's page open for the player and ends auto accept for the visit (one debug line). The two flags are read as the game's own Accept button reads them (true is yes, nil or false is no); any other type leaves the page open. Full bags are not checked: an accept the game turns down for them is not in the quest log a second later, so that quest is remembered and auto accept ends for the visit (one debug line, no chat line). An acting call the game refuses shows the game's own message once; `PE.Auto.Call` then stops Auto accept and remembers it until the addon's version changes (keys `questAccept:select`, `questAccept:accept`), and its row reads "The game does not allow this here." The probe (0.9.0) is to try them first |
| `C_GossipInfo.SelectAvailableQuest` takes the quest ID: the generated docs name its argument `optionID`, but the game's own gossip button passes its ID, which is set to the quest ID (`Shared/GossipFrameShared.lua:45-52`) | Auto accept quests | Nothing opens; the list stays for the player |
| The order of the game's events after an accept (`QUEST_ACCEPTED`, `QUEST_FINISHED`, then `GOSSIP_SHOW` or `QUEST_GREETING` again) and that `QUEST_ACCEPTED` comes within a second | Auto accept quests | No list again: one quest per talk. Late: no "Accepted" line, auto accept ends for the visit (one debug line); a quest that is in the log by then counts as taken |
| `UnitGUID("npc")` / `"questnpc"` on a quest shared by another player (taken as that player's GUID) and on a quest from an item opened from the tracker (taken as nil: no NPC) | Auto accept quests | Either way the quest is taken; only which visit it counts towards changes. A hidden GUID leaves the page alone (debug line) |
| `AcceptGroup`, `DeclineGroup`, `CancelDuel` (0.30.0; called only by Blizzard's own boxes, `Blizzard_StaticPopup_Game/GameDialogDefs.lua:1309-1332`, `:2031-2045`, and not in the generated documentation), and `AcceptResurrect`, `C_SummonInfo.ConfirmSummon` (documented, `PlayerScriptDocumentation.lua`, `SummonInfoDocumentation.lua`, with no restriction marked): whether an addon may call them is unknown | The social switches (`Social.lua`) | A refused call shows the game's own message once; `PE.Auto.Call` then stops that switch and remembers it until the addon's version changes (keys `social:acceptGroup`, `social:declineGroup`, `social:cancelDuel`, `social:acceptResurrect`, `social:confirmSummon`), and its row reads "The game does not allow this here." A missing function: nothing is done, one debug line. The probe (0.9.0) is to try them first |
| `IsGuildMember`, `BNConnected`, `BNGetNumFriends`, `GetNumGuildMembers` (0.30.0; used by Blizzard's Lua, `Shared/SocialQueue.lua:204`, `FriendsFrame.lua`, `MailFrame.lua:107`, not documented) and `WillAcceptInviteRemoveQueues` (Blizzard's Lua, `Blizzard_LFGUtil/Mainline/LFGUtil.lua:56`, which itself calls the unverified `GetMaxBattlefieldID` / `GetBattlefieldStatus`) | The social switches | Missing, raising or a hidden answer reads as "cannot tell": nobody is accepted or declined on that answer (one debug line). If `WillAcceptInviteRemoveQueues` raises on this client, "Accept invites from friends and guild" never joins a group |
| `C_LFGList.GetApplications`, `C_LFGList.GetApplicationInfo` (0.30.0, Task 5 review; used by Blizzard's Lua, `Blizzard_GroupFinder/Mainline/LFGList.lua` and `Blizzard_LFGUtil/Mainline/LFGUtil.lua:68-74`, not in the generated documentation; the second answer of `GetApplicationInfo` is the status, "applied" or "invited" while one is out) | Decline invites from strangers | Missing, raising or a hidden answer reads as "cannot tell", and the invite is let through, so a player who asked for a group through the finder is never declined on that account. If they are missing on this client, no stranger's invite is ever declined |
| `GetGuildRosterInfo(i)` (0.30.0): not found anywhere in the `forever` source; its first answer is taken as the member's name | Decline duels (guild names) | Missing: for a player in a guild, the guild's names cannot be read, so no duel is declined (they all go through to the game's box) |
| `GetDuelerInfo()` (0.30.0): seen only in the death duel's box (`GameDialogDefs.lua:3603`); whether it answers for a plain duel is unknown | Decline duels | Its GUID is only used to let a duel through (a known GUID, or one that cannot be read); a stale GUID of a stranger changes nothing, as the name must say "stranger" too |
| The shape of the names the game gives: `PARTY_INVITE_REQUEST`, `DUEL_REQUESTED`, `RESURRECT_REQUEST`, `C_SummonInfo.GetSummonConfirmSummoner`, the friends list, the guild roster and Battle.net characters may give "First Last", "First Last-Realm" or only "First"; `UnitName`'s second answer is the surname on this client | The social switches | Names are compared whole; a realm is split off only at the last "-". No match means a summon or resurrection is not accepted (a missed accept is harmless). For duels a first name alone against a whole name, or the same name on another realm, counts as known, so a duel is let through rather than declined. The probe records the shapes |
| After an addon accepts (`AcceptGroup`, `ConfirmSummon`, `AcceptResurrect`) the game's box may stay up (it does not know); the invite box's own timeout then calls `DeclineGroup()` with nothing pending, which should do nothing | Accept invites, summons, resurrections | The box is never hidden by the addon (rule 9). The debug log says, 2 s after each accept, whether the box is still up, and 65 s after an invite accept whether the player is still in the group. If a box is left behind or the player is dropped from the group, that is the next round's first item |
| `C_FriendList.ShowFriends()` and `C_GuildInfo.GuildRoster()` (documented, no restriction marked) are called once when a social switch is switched on, so the lists answer this session (`FRIENDLIST_UPDATE`, `GUILD_ROSTER_UPDATE`) | The social switches | No answer: the lists never count as loaded, and nobody is called a certain stranger or a known player, so nothing is accepted or declined |

Checks that run offline (see `docs/TESTING.md`): `scripts/check.sh` compiles
every Lua file in the TOC under LuaJIT, which parses Lua 5.1 like the game.
`scripts/audit-api.sh` looks up every game name the addon uses in Blizzard's
interface source for this build and saves the result in `tests/api/`; the fast
check in `scripts/test.sh` fails on any name not in those files. The audit
checks methods by name, not per kind of frame, and does not check template
names, font names or script-type strings. The addon also runs against our own
stand-in game client (`tests/lib/fakeclient.lua`) in the rule tests and the
smoke test; the stand-in only knows what its authors believed about the game,
so a pass there is no proof of behaviour in the game. Nothing in this section
removes a row from the table above: those are still unconfirmed.

## Facts

### Verified (from source files or official releases, not in game)
- "Focus" in the quest log is Blizzard's super-tracked quest:
  `C_SuperTrack.GetSuperTrackedQuestID` / `SetSuperTrackedQuestID`, event
  `SUPER_TRACKING_CHANGED` (`QuestMapFrame.lua` quest menu). The quest
  tracker list is `C_QuestLog.GetNumQuestWatches` /
  `GetQuestIDForQuestWatchIndex`, event `QUEST_WATCH_LIST_CHANGED`.
- `Texture:SetRotation(radians)` turns counter-clockwise for positive values:
  Blizzard turns its map vehicle arrows with `SetRotation(facing)`
  (`VehicleDataProvider.lua`), and facing grows counter-clockwise.
- Addon interface number is `16001`. TOC suffixes `_Forever` / `_Camelot`
  exist.
- The client has its own gamepad interface (`Blizzard_Gamepad`,
  `Blizzard_GamepadSmartNavigation`, an "Enable Gamepad UI" setting, a
  radial menu, and a built-in "Gamepad" Edit Mode preset, third after Modern
  and Classic). Its window navigation binds the d-pad and face buttons
  itself whenever a Blizzard window has focus. It has no controller nudging
  inside Edit Mode.
- Gamepad key names: `PADDUP/DOWN/LEFT/RIGHT`, `PAD1` (bottom face button),
  `PAD2` (right face button), `PADLSTICK` (L3, auto-run by default).
- The Addon Compartment (addon list button) exists on this client.
- Bags: `ContainerFrameCombinedBags`, CVar `combinedBags`,
  `C_Container.SortBags` exist. With the Gamepad UI on, the game forces the
  combined bag, hides its sort button and puts "Clean Up Bags" in the
  backpack menu. `UpdateContainerFrameAnchors` resets bag scale on every
  layout pass. Neither the bag frame nor its item buttons are protected.
- Vendor: `MerchantSellAllJunkButton` exists, shown only when
  `C_MerchantFrame.IsSellAllJunkEnabled()` is true. No built-in auto-repair.
  Guild-bank repair exists; we never use it.
- Chat: whisper events are hidden from addons during "chat messaging
  lockdown" (dungeons, raids, PvP matches); `C_ChatInfo.InChatMessagingLockdown()`
  reports it.
- Edit Mode: `C_EditMode.GetLayouts`, `SaveLayouts`, `SetActiveLayout`,
  `OnLayoutAdded`, `ConvertStringToLayoutInfo` exist with no protected flag.
  Layouts carry an `interfaceStyle`; a layout of the other style cannot be
  chosen. Five saved layouts per type at most.
  The addon has not used Edit Mode since 0.3.0 (the Layout helper was
  removed); only the restriction probe still tries a layout switch.
- QuestieDB has an official Forever build:
  <https://github.com/Questie/QuestieDB/releases>. Version 1.1.7 (released
  2026-11-28) is the version we ship (Forever zip SHA-256
  `516ae36419d5ac7c9876b8775233babd11a7039e984b711d3afacaddad04e171`), pinned
  in `scripts/fetch-questiedb.sh` with a checksum. It is data only (no icons), includes
  nine translations chosen by client language, and stores its data inside
  its `.toc` files, so its folder must be named exactly `QuestieDB`.
- QuestieDB 1.1.7 ships only `QuestieDB_Forever.toc`. The byte-identical
  `QuestieDB_Camelot.toc` of 1.1.1 is gone (about 18 MB less), so `build.sh` no
  longer chooses between the two.
- QuestieDB 1.1.7 provides interface ("contract") version 5 and accepts addons
  written for versions 1 to 5; our code asks for 4, so it needed no change. New in
  it: pet food data (format 5, additive; we do not read it), and "greatly reduce
  spawn location density for many NPCs", so quest icons may show fewer spots.
  It holds 6,087 quests. The offline harness (`scripts/test.sh`, not the
  device) runs all of them through our quest-data code without an error;
  5,950 get at least one pin and 137 get none (no location data). Counts on
  1.1.1 were 5,914 quests and 5,673 with pins; the baseline is
  `tests/questiedb/baseline.txt`.
- `scripts/check-questiedb-latest.sh` compares the pin with GitHub's newest
  release and, if they differ, runs `scripts/test.sh` against the newest zip
  (`PE_QUESTIEDB_ZIP`), without checksum and without changing files.
- QuestieDB's licence: the Questie team permits copying under GPL-3.0 terms
  but cannot speak for all past contributors. This repo ships their release
  unmodified with licence files intact. Re-read `LICENSE.md` inside the
  release before distributing a modified (trimmed) copy.
- Every picture in `addons/PocketEssentials/Icons/` is our own art, drawn by
  `scripts/make_art.py`. Since 0.28.0 that includes the three quest objective
  icons (`loot_mono`, `object_mono`, `slay_mono`, written by `--quest`); the
  borrowed ones and their licence notice are gone. `CREDITS.txt` names
  QuestieDB only.
- `C_UI.Reload` is in the generated documentation
  (`Blizzard_APIDocumentationGenerated/UIManagerDocumentation.lua`) with no
  restriction listed, and Blizzard calls `ReloadUI` from its own button clicks
  (`Blizzard_ScriptErrorsFrame/Blizzard_ScriptErrorsFrame.xml`). We only ever
  call it straight from a tap (the "Reload now" bars and the "Reload UI"
  button).
- 0.0.3 on the device: swapping the minimap's quest blob textures for our
  `Icons/blank.tga` turned the minimap solid green when a focused quest had a
  quest area. Removed in 0.0.4.

### Unverified (do not rely on these without testing)
- Everything under "Unverified API" above.
- Whether any of version 0.0.2 works on the device (0.0.1's first quest test:
  see PRD.md "Status").
- Whether quests under a collapsed header in the quest log are still seen
  (if not, their icons vanish while collapsed).
- How long QuestieDB takes to load on the handheld.

### What the device allows (from the probe)

From the restriction probe (`probe/PocketProbe/`, `docs/TESTING.md`
"Restriction probe"). Produce the full table from a saved file with
`scripts/read-probe.sh <file> --markdown`.

Second file, 2026-11-17: probe 0.2.0, game 1.60.1 (70959), Gamepad UI on,
open world. Covered: no fight (automatic and from a press), in a fight
(automatic and from a press), a vendor, and the thirteen clean trials (each
the first thing after a reload). Not covered: a dungeon, the Gamepad UI off,
the game's sell-all-junk call (nothing was left to sell), a whisper arriving.

| Action by an addon | No fight | In a fight |
|---|---|---|
| Set the chat type on the closed chat box | allowed, no after-effects | allowed |
| Open the chat box (`ChatFrameUtil.OpenChat`, with or without a chat frame); give the edit box focus | goes through, but see below | not tried |
| Close the chat box (`ChatFrameUtil.DeactivateChat`) | blocked | not tried |
| Open and close the bags, alone after a reload | allowed, no after-effects | not tried |
| Set the active Edit Mode layout to the one already active, alone after a reload | allowed, no after-effects | not tried |
| Show, hide and create our own windows; a window registered for Escape | allowed | allowed |
| Create a button under the world map, the bag, the chat frame; re-attach it | allowed | allowed (re-attach) |
| Resize the bag | allowed | allowed |
| Take a controller button (override binding); mark a button for controller navigation | allowed | blocked |
| Sort the bags | allowed | allowed |
| Write the combined-bags setting | allowed | allowed |
| Sell a grey item with `C_Container.UseContainerItem`, no press | allowed | not tried |
| Repair with `RepairAllItems(false)`, no press | allowed | not tried |
| Read position, facing, map, quest log and objectives, bag items, money, repair cost, Edit Mode layouts, unit names | readable | readable |

The chat box is the one thing that does lasting harm. In the clean trials,
opening it from addon code looked allowed, but in the seconds after
`chat.open`, `chat.openframe` and `chat.close` the game began refusing its
own controller actions in the probe's name (`SetPreferredGamepadInteractTarget`,
`ClearTarget`, `SpellStopCasting`, `SpellStopTargeting`, and its "Interface
action failed" line), and kept doing so until the next reload. No other
clean trial had any after-effect. In the first file (probe 0.1.0) the bag and
focus trials were refused only because the chat trials had already run in the
same session.

Rules for the addon, from this:

- With the Gamepad UI on, never open, focus or close the chat box from addon
  code. Set the chat type and let the player open it (0.0.9 lends the A
  button to the game's own OPENCHAT binding).
- Controller buttons can only be taken or given back out of a fight.
- Selling and repairing from addon code need no button press.

Eighth device test, 2026-11-17 (Pocket Essentials 0.0.9, probe off, five
sessions, about twenty fights): no error and no blocked action. Lending the A
button to the game's OPENCHAT binding works for Say and Guild (a whisper is
untried). After a message is sent the chat box stays selected until B is
pressed; that is the game's behaviour and addon code must not try to change
it. 0.1.0 keeps all of this: its prompt is the addon's own frame under
`UIParent`, and "Chat text size" never touches an edit box.
