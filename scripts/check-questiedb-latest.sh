#!/bin/bash
# Asks GitHub for the newest QuestieDB release and compares it with the pinned one
# (scripts/fetch-questiedb.sh). Prints "pinned X, newest Y". If they differ, it
# downloads the newest Forever zip into a temporary folder and runs scripts/test.sh
# against it (PE_QUESTIEDB_ZIP), then prints PASS or FAIL. It changes no files in the
# repo and never ships what it downloads (no checksum: it is a look ahead only).
# Run it by hand, for example before each test build.
#
# Exit codes: 0 same version, or newer one and the tests pass; 1 newer one and the
# tests fail; 2 could not reach GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."

pinned="$(sed -n 's/^QUESTIEDB_VERSION="\(.*\)"/\1/p' scripts/fetch-questiedb.sh)"
[ -n "$pinned" ] || { echo "error: no pinned version in scripts/fetch-questiedb.sh" >&2; exit 2; }

json="$(curl -fsSL "https://api.github.com/repos/Questie/QuestieDB/releases/latest")" \
    || { echo "error: could not ask GitHub for the newest QuestieDB release" >&2; exit 2; }
tag="$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)"
newest="${tag#v}"
if ! printf '%s' "$newest" | grep -Eq '^[0-9]+(\.[0-9]+)*$'; then
    echo "error: unexpected release tag from GitHub: '$tag'" >&2
    exit 2
fi

echo "pinned $pinned, newest $newest"
if [ "$newest" = "$pinned" ]; then
    exit 0
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/pe-qdb-latest.XXXXXX")"
trap 'rm -rf "$work"' EXIT
zip="$work/QuestieDB-$newest-Forever.zip"
echo "Downloading QuestieDB $newest to test against..." >&2
curl -fL --progress-bar -o "$zip" \
    "https://github.com/Questie/QuestieDB/releases/download/v$newest/QuestieDB-$newest-Forever.zip" >&2 \
    || { echo "error: could not download QuestieDB $newest" >&2; exit 2; }

if PE_QUESTIEDB_ZIP="$zip" scripts/test.sh; then
    echo "QuestieDB $newest: offline tests PASS (to adopt it, update the version and checksum in scripts/fetch-questiedb.sh)"
else
    echo "QuestieDB $newest: offline tests FAIL"
    echo "A counts-only difference is expected for a data update: the harness compares against tests/questiedb/baseline.txt, pinned to $pinned. Read the mismatch list above."
    exit 1
fi
