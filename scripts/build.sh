#!/bin/bash
# Builds dist/wow-forever-pocket-essentials-<version>.zip with every addon folder at the zip root,
# ready to extract straight into the game's Interface/AddOns folder. It also builds
# dist/PocketEssentials-<version>.zip (the addon alone) for CurseForge.
#
# The zip holds exactly two folders:
#   PocketEssentials  (from addons/, our own addon)
#   QuestieDB         (downloaded unmodified from its official GitHub release,
#                      cached in vendor/, not committed)
#
# When probe/PocketProbe is there it also builds dist/PocketProbe-<probe version>.zip: the
# restriction probe, a separate addon for testing (docs/TESTING.md). It holds
# the PocketProbe folder alone and is never part of the two zips above.
set -euo pipefail

cd "$(dirname "$0")/.."

# --- Check the addon's Lua before packaging anything ---------------------------
scripts/check.sh

# --- Fetch QuestieDB (cached, checksum-verified; pin lives in fetch-questiedb.sh) ---
qdb_zip="$(scripts/fetch-questiedb.sh)"

# --- Stage everything -----------------------------------------------------------
stage="$(mktemp -d "${TMPDIR:-/tmp}/pe-build.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

if [ ! -f addons/PocketEssentials/PocketEssentials.toc ]; then
    echo "error: addons/PocketEssentials/PocketEssentials.toc is missing" >&2
    exit 1
fi
# Every file the TOC lists must exist, or the game reports an error at login.
while IFS= read -r line; do
    line="${line%$'\r'}"
    case "$line" in ''|'#'*) continue ;; esac
    if [ ! -f "addons/PocketEssentials/$line" ]; then
        echo "error: PocketEssentials.toc lists $line, which does not exist" >&2
        exit 1
    fi
done < addons/PocketEssentials/PocketEssentials.toc

# The version names the CurseForge zip. Strip CRs and surrounding spaces.
version="$(sed -n 's/^## Version: //p' addons/PocketEssentials/PocketEssentials.toc \
    | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
if [ -z "$version" ]; then
    echo "error: PocketEssentials.toc has no '## Version:' line" >&2
    exit 1
fi

# A test build or a release: Core.lua says which (the one line "PE.TEST_BUILD = true" or
# "= false"; 0.26.0). A test build switches the Debug log on by itself and has the Help tab's
# "Start as a new player" row; a release has neither. Said again in the last line printed.
test_build="$(sed -n 's/^PE\.TEST_BUILD = \([a-z]*\).*$/\1/p' addons/PocketEssentials/Core.lua | head -n 1)"
case "$test_build" in
    true) build_kind="a TEST BUILD (PE.TEST_BUILD = true in Core.lua): not for CurseForge; set it false for a release" ;;
    false) build_kind="a RELEASE (PE.TEST_BUILD = false in Core.lua)" ;;
    *)
        echo "error: Core.lua has no line 'PE.TEST_BUILD = true' or 'PE.TEST_BUILD = false'" >&2
        exit 1
        ;;
esac

# CHANGELOG.md must have a heading for this version, or the two have drifted apart.
if ! grep -q -F "## [$version]" CHANGELOG.md; then
    echo "error: CHANGELOG.md has no '## [$version]' heading (the TOC version); add one" >&2
    exit 1
fi

cp -R addons/PocketEssentials "$stage/"
# Hidden files and folders (editor or tool leftovers such as .DS_Store or .claude) never ship.
find "$stage/PocketEssentials" -name '.*' -prune -exec rm -rf {} +
unzip -q "$qdb_zip" -d "$stage"

# The old standalone QuestDots addon was folded into PocketEssentials. It must
# never ship alongside it, or the two copies would both draw icons.
if [ -e "$stage/QuestDots" ]; then
    echo "error: a QuestDots folder ended up in the bundle" >&2
    exit 1
fi

# The restriction probe is for testing only. It must never reach players.
if [ -e "$stage/PocketProbe" ] || [ -n "$(find "$stage" -iname '*PocketProbe*' -print -quit)" ]; then
    echo "error: restriction probe files ended up in the bundle" >&2
    exit 1
fi

# Every addon folder needs a .toc named after the folder (optionally with a
# _Flavor suffix), or the game ignores it.
for dir in "$stage"/*/; do
    name="$(basename "$dir")"
    if [ -z "$(find "$dir" -maxdepth 1 \( -name "$name.toc" -o -name "${name}_*.toc" \) -print -quit)" ]; then
        echo "error: $name has no $name.toc" >&2
        exit 1
    fi
done

# --- Zip ------------------------------------------------------------------------
# The version is in every zip's name (owner, 2026-12-21): a release never holds two files of
# the same name for different builds. The old unversioned names are removed so they cannot be
# picked up by mistake.
rm -f "$PWD/dist/wow-forever-pocket-essentials.zip" "$PWD/dist/PocketProbe.zip"
out="$PWD/dist/wow-forever-pocket-essentials-$version.zip"
mkdir -p dist
rm -f "$out"
(cd "$stage" && zip -qr -X "$out" . -x '*.DS_Store')

echo "Built dist/wow-forever-pocket-essentials-$version.zip ($(du -h "$out" | cut -f1)) with:"
for dir in "$stage"/*/; do
    echo "  $(basename "$dir")  $(du -sh "$dir" | cut -f1)"
done

# CurseForge takes PocketEssentials alone: QuestieDB is linked there as its own
# project, so it must not be bundled into this zip.
cf_out="$PWD/dist/PocketEssentials-$version.zip"
rm -f "$cf_out"
(cd "$stage" && zip -qr -X "$cf_out" PocketEssentials -x '*.DS_Store' '__MACOSX/*')

echo "Built dist/PocketEssentials-$version.zip ($(du -h "$cf_out" | cut -f1)) for CurseForge"

# Last look at the two zips players get: nothing of the restriction probe in either.
for player_zip in "$out" "$cf_out"; do
    if unzip -Z1 "$player_zip" | grep -i -q 'PocketProbe'; then
        echo "error: $(basename "$player_zip") contains restriction probe files" >&2
        exit 1
    fi
done

# --- The restriction probe (testing only, its own zip) ----------------------------
probe_dir=probe/PocketProbe
if [ -f "$probe_dir/PocketProbe.toc" ]; then
    probe_version="$(sed -n 's/^## Version:[[:space:]]*//p' "$probe_dir/PocketProbe.toc" | tr -d '\r' | sed 's/[[:space:]]*$//')"
    if [ -z "$probe_version" ]; then
        echo "error: PocketProbe.toc has no ## Version line" >&2
        exit 1
    fi
    probe_out="$PWD/dist/PocketProbe-$probe_version.zip"
    rm -f "$probe_out"
    probe_stage="$(mktemp -d "${TMPDIR:-/tmp}/pe-probe.XXXXXX")"
    trap 'rm -rf "$stage" "$probe_stage"' EXIT
    mkdir "$probe_stage/PocketProbe"
    cp "$probe_dir/PocketProbe.toc" "$probe_stage/PocketProbe/"
    # Only the files the TOC lists go in, and each must exist.
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in ''|'#'*) continue ;; esac
        line="${line//\\//}"
        if [ ! -f "$probe_dir/$line" ]; then
            echo "error: PocketProbe.toc lists $line, which does not exist" >&2
            exit 1
        fi
        mkdir -p "$probe_stage/PocketProbe/$(dirname "$line")"
        cp "$probe_dir/$line" "$probe_stage/PocketProbe/$line"
    done < "$probe_dir/PocketProbe.toc"
    (cd "$probe_stage" && zip -qr -X "$probe_out" PocketProbe -x '*.DS_Store' '__MACOSX/*')

    echo "Built dist/PocketProbe-$probe_version.zip ($(du -h "$probe_out" | cut -f1)), the restriction probe: for testing, not for players"
fi

echo "Build kind: $build_kind"
