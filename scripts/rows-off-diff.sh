#!/bin/bash
# The side-by-side check: with every batch row Off, this copy of the addon does what an older one
# did (spec docs/superpowers/specs/2026-11-30-0.24.0-batch.md, "How it is built and tested", 2).
# Unpacks the addon of an older commit and plays the same scenarios on both copies in the stand-in
# client (tests/sidebyside/run.lua): the game calls, the frames made, the events held, the chat
# lines, the debug lines and the layout's rectangles must match.
#
#     scripts/rows-off-diff.sh [commit] [QuestieDB dir]   # commit: default 30d487f (0.23.0)
#
# Prints "Rows Off: same as <commit> in 5 scenarios" and exits 0, or the first differences and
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

args=("$PWD" "--old=$work/addons/PocketEssentials" "--new=$PWD/addons/PocketEssentials" "--label=$sha")
if [ -n "$qdb" ]; then args+=("$qdb"); fi
luajit tests/sidebyside/run.lua "${args[@]}"
