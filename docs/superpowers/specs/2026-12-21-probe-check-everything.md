# Probe 0.10.0: Check everything (one tap out of a fight, one tap in a fight)

Status: asked for and approved by the owner on 2026-12-21 ("this is exactly what im talking
about, lets get this built, if it can test any of our experiemental features that havent been
tested yet, that would be great too"). Rides in the same v0.30.3 download (Pocket Essentials is
unchanged by it). Not yet tested on a device.

## Why

The owner found the probe hard to start: seven footer buttons (Run all safe, Fight tests, Clean
run, Risky, Vendor, Auto, Save), and the chat box trials only run with Risky On and their own
Run buttons. The owner wants one tap out of a fight and one tap in a fight that record everything
we need, including the chat box and the features still marked Experimental in Pocket Essentials.

## The flow

1. **The Check everything button sits in the title bar**, beside a shorter title, and the
   panel opens with the d-pad on it (A starts it). The status line beside it (two lines at most)
   says the next step: "Out of a fight: tap Check everything. Then in a fight: the round Fight
   button.", "pass 12/80 ...", "Step 1 saved. Start a fight and tap the round Fight button.",
   "Fight check done: 40 run. Tap Save results after the fight.", "All done: send
   PocketProbe.lua." The button reads Check everything, Check again (after step 1), Save
   results (after the fight check) or Start over (when all is done). (Built in the title bar,
   not as a card under it: a card took a row from every tab and the areas no longer fitted the
   twelve tabs.)
2. **Check everything** (out of a fight only; in a fight it says "Out of a fight first"):
   - runs the Run all safe list, then the new snapshot and experimental trials, then the
     risky trials (chat box and the others marked risky) last, whatever the Risky switch says;
   - sets `db.check.stage = "out"` and the time, then reloads once by itself (the save), with a
     one-line notice 3 s before ("Saving: the game reloads").
3. **The round Fight button** shows in every fight while `db.check.stage == "out"` (as it does
   while Watch is armed). A tap runs the fight list: what Fight tests runs today, the risky
   trials marked fight, the chat trials and the snapshot, the experimental trials marked fight.
   When the pass is over (or the fight ends) the stage becomes "fight" and the Probe button
   turns into **Save results** (amber) until tapped; the tap reloads. It never reloads by itself
   after a fight.
4. After that save the status says "All done. Send PocketProbe.lua." and offers **Start over**
   (stage back to nothing; results are kept).

The old footer and tabs stay as they are.

## New trials

- `snap.chat` (value, fight): the chat snapshot of Pocket Essentials' deep trace (chat style
  CVar, Gamepad UI, chat type and sticky type, focus, shown, active and last active box,
  controller list and focused frame, isUIFocused, footer up, A and X bindings, chat menu and
  Chat Channels window open, typed yes or no). Read only.
- `snap.setup` (value): Pocket Essentials loaded and its version, its Button style, Gamepad UI,
  screen size and UI scale, the game build. Read only.
- The chat trials `chat.open`, `chat.focus`, `chat.type`, `chat.close` and `snap.chat` are
  added at the end of step 2's list (not marked `fight`, so the ordinary Fight tests are
  unchanged).
- Experimental feature trials: see the next section.

## Experimental features the probe can check

Read from the source on 2026-12-21. Each trial copies the game call the feature relies on (the
probe uses no Pocket Essentials code), on frames of the probe's own unless the line says
otherwise. Area "Experimental"; every one has no row in the panel (`noRow`), so the twelve tabs
still hold every other trial; their results are in the saved file. "fight" = also in the fight list.

| Trial | Feature | What it does | Kind | fight | risky |
|---|---|---|---|---|---|
| `exp.bagfree` | Free slots number | `C_Container.CalculateTotalNumberOfFreeBagSlots()` read, readable or secret (Bags.lua:546) | value | yes | no |
| `exp.mount` | Mount square | `C_MountJournal.GetMountIDs()` count, the first `GetMountInfoByID` answers' classes, `IsMounted()`. Never summons (QuickSlots.lua:182, 220) | value | yes | no |
| `exp.chatalpha` | Chat background | `GetChatWindowInfo(1)` 6th answer read, `SetChatWindowAlpha(1, same)` written back (Chat.lua:2522, 2530) | action | no | no |
| `exp.hp` | Low-health colour | `UnitHealthPercent("player", true, CurveConstants.ScaleTo100)` (and target if any) classes; the answer put through `SetAlpha` on a texture of ours (SlimBars.lua:555, 574) | action | yes | no |
| `exp.range` | Fade teammates out of range | `UnitInRange("player")` classes; `SetAlphaFromBoolean` on a frame of ours with it (TeamBoxes.lua:397, 413) | action | yes | no |
| `exp.class` | Class colours | `UnitClassBase`, `UnitIsPlayer`, `UnitIsConnected` on player and target, classes; `RAID_CLASS_COLORS` there (SlimBars.lua:762) | value | yes | no |
| `exp.plates` | Quest mob marks, Spot your target, Fade other nameplates | `C_NamePlate.GetNamePlates()` count, the target's plate (`GetNamePlateForUnit("target")`), its `IsProtected`, `UnitIsRelatedToActiveQuest` and `UnitCanAttack` classes (Nameplates.lua:75, 91, 311, 418) | value | yes | no |
| `exp.platealpha` | Fade other nameplates | the target plate's `UnitFrame:SetAlpha(0.5)` then back to what it read (Nameplates.lua:213); not tried without an enemy target | action | yes | yes |
| `exp.errors` | Quiet red errors | which `LE_GAME_ERR_*` the feature names exist; `UIErrorsFrame:SetMessageTypeEnabled` one of them off and straight back on (Tweaks.lua:34, 68) | action | no | yes |
| `exp.tooltip` | No tooltips in fights | `GameTooltip:SetOwner` on a frame of ours, `SetText`, `Show`, then `Hide` (Tweaks.lua:189-197) | action | yes | no |
| `exp.font` | Reading text | `GetFont` on QuestFont, QuestFontNormalSmall, MailTextFontNormal, `SetFont` with the same values back (Tweaks.lua:215, 287-325) | action | no | yes |
| `exp.queue` | Queue and invite alert | `GetMaxBattlefieldID`, `GetBattlefieldStatus(i)`, `GetBattlefieldPortExpiration(i)` classes (Alerts.lua:156-160); no sound | value | yes | no |
| `exp.graphics` | Graphics steps | `C_CVar.GetCVarInfo` for the eight rows' settings and their raid twins (Graphics.lua:48-62): which exist and their values. Read only, nothing written | value | no | no |
| `exp.stun` | Smaller stun alert | `Enum.EditModeSystem.LossOfControl` there, and whether the active layout holds that piece. Read only; the size itself needs a reload, so it is not tried | value | no | no |

Not covered: Chat fight notice (our own frame only), Debuffs drawn by the game (the existing
`aura.*` trials already cover the container; nothing added), the quest and social automations.

## Not in this build

- Anything that needs an NPC, a vendor, a group or another player (Auto turn-in, Auto accept,
  the Social switches, the vendor trials).
- Typing: the probe cannot type on the handheld's keyboard. The chat typing itself is mapped by
  Pocket Essentials' Chat trace.

## Negative cases

- Check everything in a fight: says so, runs nothing.
- A fight starting during step 1: the pass stops as passes do today; the status says "Step 1 was
  cut by a fight: tap Check everything again", stage unchanged, no reload.
- The round Fight button tapped while a pass runs: nothing (as today).
- No reload ever happens in a fight; Save results in a fight waits for its end.
- Every new trial is read only, or writes back the value it read, or undoes its change at once;
  a refusal is recorded, never retried in a loop.
- Recording (Pocket Essentials' performance recording, which starts by itself while Pocket
  Essentials is loaded) running: Check everything pauses it for its pass and resumes it after,
  as the round Fight button already does; it does not refuse.

## Device check

Probe button → Check everything, wait (the game reloads by itself). Pull a mob, tap the round
Fight button, finish the fight, tap Save results. Send `PocketProbe.lua`.
`scripts/read-probe.sh <file>` shows the results; the status lines must match what happened.

## Review fixes (2026-12-21)

- Step 2 starts with the chat snapshot, so a short fight still records it. A fight that ends
  before the fight check is done leaves step 2 open: the round Fight button shows again in the
  next fight.
- During step 1's 3 s countdown the button is greyed and Stop calls the save off. A fight
  starting in the countdown cancels the reload (nothing is lost: the stage is kept and the game
  saves at logout), and the fight check can run in that fight. A reload after a fight only ever
  follows a Save results tap.
- The Errors area's risky trial (err.chain, it pops the error box) runs after the chat trials.
