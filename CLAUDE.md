# Commands
- `scripts/check.sh`: LuaJIT syntax check of every file in the TOC, plus a wording check on comments. About 0.1 s.
- `scripts/test.sh`: offline tests: API fast check, calls into Blizzard's Lua (`tests/taint/`), log reader, probe reader, QuestieDB harness, feature rule tests, the restriction probe's own tests, whole-addon smoke test (`tests/`, `docs/TESTING.md`).
- `scripts/check-questiedb-latest.sh`: asks GitHub for the newest QuestieDB release, prints "pinned X, newest Y", and if newer runs the offline tests against it (`PE_QUESTIEDB_ZIP=<zip> scripts/test.sh` does the same by hand). Changes no files. Run it before a test build.
- `scripts/audit-api.sh`: full API audit against Blizzard's source (clones it once); about 45 s; rewrites `tests/api/*.txt`. Run it after adding a game call.
- `scripts/build.sh`: builds the release zips (GitHub bundle and CurseForge) into `dist/`, plus `dist/PocketProbe-<version>.zip` (the restriction probe, testing only, never in the player zips). Every zip name carries its version; a release asset is never replaced, a fix gets a new version. Its last line says whether `PE.TEST_BUILD` in `Core.lua` made it a test build or a release.
- `scripts/read-log.sh <saved PocketEssentials.lua>`: prints the debug log and the saved errors (Help tab) from a device's saved file (`--grep`, `--errors`; `--report <file or folder>` for a short report of the newest sessions).
- `scripts/read-probe.sh <saved PocketProbe.lua>`: prints the restriction probe's results as tables (`--markdown`, `--details`, `--log`, `--diff <other file>`, `--perf` for the performance recording).
- `python3 scripts/make_art.py`: regenerates the CurseForge art.
- Both check and test exit 0 with a notice when luajit is missing (`brew install luajit`).

# Workflow
- Read PRD.md first, including its working rules.
- Spec-driven (PRD.md rule 7): brainstorm, then a spec at `docs/superpowers/specs/<date>-<feature>.md` that the owner approves,
  then a plan in `docs/superpowers/plans/`, then a subagent-driven build reviewed against the spec, then the owner's device test.
- One roadmap item at a time. Stop after each for the owner's device test.
- Never upload to CurseForge and never push without the owner.
- A Stop hook (`.claude/settings.json`) runs check and test and blocks the turn from ending if either fails.

# Conventions
- Interface 16001 and the modern API. Classic Era 1.x addons do not load.
- No libraries in the addon.
- Event handlers and callbacks go through `PE:Safe` or `PE:Wrap`.
- Nothing ticks while its feature is off.
- The handheld comes first (PRD.md rule 8): work only when something changed; no per-frame or timer work without a reason written in the spec; every spec states its cost at 40 fps; measure on the device before and after.
- Features default off until device-tested.
- Semantic versioning. Bump the TOC `## Version` and add a CHANGELOG entry together.
- Verify every new API in `github.com/Gethe/wow-ui-source`, branch `forever`, and log unverified ones in `docs/ARCHITECTURE.md`.

# Skills
- Reusable procedures (API checks, offline harness, device-test handoff, CurseForge release) come from the `wow-addon-skills` plugin: https://github.com/ChrisMiho/wow-addon-skills

# Gotchas
- The game is World of Warcraft: Forever, its own client (internal name "Camelot"), not retail Midnight and not Classic Era. Its UI shares code with Midnight, but art, options and behaviour can differ. Web guides, addon pages and screenshots for Midnight or Classic are hints only; check facts in the `forever` branch of wow-ui-source or on the device.
- The QuestieDB folder name must stay exactly `QuestieDB`.
- There is no game client off the device, so tests prove logic, not behaviour.
- The owner is a player, not an addon developer. Explain in plain language.
