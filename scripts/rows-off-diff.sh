#!/bin/bash
# The side-by-side check: with every batch row Off, this copy of the addon does what an older one
# did (spec docs/superpowers/specs/2026-11-30-0.24.0-batch.md, "How it is built and tested", 2).
# Unpacks the addon of an older commit and plays the same scenarios on both copies in the stand-in
# client (tests/sidebyside/run.lua and extra.lua), each with the Debug log on and off, as a touch
# player and as a controller player: the game calls and reads, the frames made and what they
# show, the events held, the chat lines, the debug lines, the saved files and the layout's
# rectangles must match. All of it runs twice: without QuestieDB, then with the pinned QuestieDB
# (scripts/fetch-questiedb.sh, or the QuestieDB dir given).
#
#     scripts/rows-off-diff.sh [commit] [QuestieDB dir]   # commit: default 30d487f (0.23.0)
#
# Prints "Rows Off: same as <commit> ..." for each run and exits 0, or the first differences and
# exits 1. Needs git and luajit. Not run by scripts/test.sh (it needs git).
set -euo pipefail
cd "$(dirname "$0")/.."

sha="${1:-30d487f}"
qdb="${2:-}"

if ! command -v luajit >/dev/null 2>&1; then
    echo "error: luajit not installed (brew install luajit)" >&2
    exit 1
fi

work="${TMPDIR:-/tmp}/pe-rows-off"
rm -rf "$work"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT
git archive "$sha" addons/PocketEssentials | tar -x -C "$work"

if [ -z "$qdb" ]; then
    fetch_status=0
    qdb_zip="$(scripts/fetch-questiedb.sh)" || fetch_status=$?
    if [ "$fetch_status" -eq 0 ]; then
        unzip -q "$qdb_zip" -d "$work/qdb"
        qdb="$work/qdb/QuestieDB"
    else
        echo "QuestieDB could not be fetched (exit $fetch_status): the run with QuestieDB is skipped" >&2
    fi
fi

args=("$PWD" "--old=$work/addons/PocketEssentials" "--new=$PWD/addons/PocketEssentials" "--label=$sha")
echo "Without QuestieDB:"
luajit tests/sidebyside/run.lua "${args[@]}"
if [ -n "$qdb" ]; then
    echo "With QuestieDB:"
    luajit tests/sidebyside/run.lua "${args[@]}" "$qdb"
fi
