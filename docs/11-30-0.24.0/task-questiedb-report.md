# Task report: QuestieDB 1.1.7 and the newest-release check

Spec items 1, 2, 3, 4, 6 built. Item 5 (warning), TOC version, CHANGELOG and TESTING.md left to later tasks.

- scripts/fetch-questiedb.sh: pinned 1.1.7 and the SHA-256 (verified on download); comment on the TOCs updated.
- scripts/build.sh: QUESTIEDB_TOC switch, its comment and the TOC removal step removed; the every-folder-has-a-TOC check stays.
- scripts/test.sh: PE_QUESTIEDB_ZIP environment variable gives another QuestieDB zip.
- scripts/check-questiedb-latest.sh (new, executable): prints "pinned X, newest Y"; if different, downloads the newest Forever zip to a temp folder and runs test.sh on it. Exits 0 same/pass, 1 fail, 2 offline. Ran: "pinned 1.1.7, newest 1.1.7". The different-version branch was not exercised (nothing newer exists).
- tests/questiedb/baseline.txt: updated on purpose for 1.1.7 (quests 5914 -> 6087, with_pins 5673 -> 5950, inlog_with_pins 4917 -> 5156, complete_with_pins 5644 -> 5931, inlog_pins 132071 -> 132573, complete_pins 6496 -> 6824; horde: 6087 / 5950 / 5156 / 5931 / 132589 / 6823). The harness reports 0 errors. Without this the suite fails on the count change.
- Docs: PRD (pin, component row, scripts list, the later step of dropping the bundle), ARCHITECTURE (1.1.7 facts and counts, removed the two-data-file unknowns), README and CLAUDE.md (new command), curseforge/FIELDS.md (Required Dependency still there; note on the later step).
- vendor/ had no cached older zips in this worktree; nothing to delete. vendor/ and dist/ are git-ignored.

Checks: check.sh and test.sh exit 0 (Features 1348, Probe 145, QuestieDB 1.1.7: 6087 quests, 5950 with pins, 0 errors, Smoke 5 scenarios). build.sh built the zips: the GitHub zip holds PocketEssentials and QuestieDB (only QuestieDB_Forever.toc); the CurseForge zip holds PocketEssentials only.
