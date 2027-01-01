#!/bin/bash
# Downloads QuestieDB from its official GitHub release into vendor/ (not committed),
# checks its SHA-256, and prints the zip's path on stdout. Everything else goes to
# stderr, so callers can do:  zip=$(scripts/fetch-questiedb.sh)
#
# Exit codes: 0 ok; 2 the download failed (offline); 3 checksum mismatch (the bad
# file is removed).
#
# This file holds the only copy of the pinned version and checksum.
#
# We use the "-Forever" zip. Since 1.1.7 QuestieDB ships only QuestieDB_Forever.toc
# (older releases also shipped a byte-identical _Camelot TOC).
set -euo pipefail

# shasum is on macOS; Git Bash on Windows may only have sha256sum on its PATH.
sha_check() {
    if command -v shasum >/dev/null 2>&1; then shasum -a 256 -c -; else sha256sum -c -; fi
}

QUESTIEDB_VERSION="1.1.20"
QUESTIEDB_SHA256="15d69c0aef1ce843097877adbce349ad6cdcd91543ce39e9495a065a02c368e1"

cd "$(dirname "$0")/.."

# PE_QUESTIEDB_ZIP=<zip>: use this copy of the pinned release (already downloaded elsewhere)
# and leave vendor/ alone. It must match the pinned checksum; it is never removed.
if [ -n "${PE_QUESTIEDB_ZIP:-}" ]; then
    if ! echo "$QUESTIEDB_SHA256  $PE_QUESTIEDB_ZIP" | sha_check >/dev/null; then
        echo "error: PE_QUESTIEDB_ZIP=$PE_QUESTIEDB_ZIP is not QuestieDB $QUESTIEDB_VERSION (checksum mismatch)" >&2
        exit 3
    fi
    echo "$PE_QUESTIEDB_ZIP"
    exit 0
fi

qdb_zip="vendor/QuestieDB-$QUESTIEDB_VERSION-Forever.zip"
if [ ! -f "$qdb_zip" ]; then
    mkdir -p vendor
    echo "Downloading QuestieDB $QUESTIEDB_VERSION..." >&2
    curl -fL --progress-bar -o "$qdb_zip.part" \
        "https://github.com/Questie/QuestieDB/releases/download/v$QUESTIEDB_VERSION/QuestieDB-$QUESTIEDB_VERSION-Forever.zip" >&2 \
        || { rm -f "$qdb_zip.part"; echo "error: could not download QuestieDB" >&2; exit 2; }
    mv "$qdb_zip.part" "$qdb_zip"
fi
if ! echo "$QUESTIEDB_SHA256  $qdb_zip" | sha_check >/dev/null; then
    rm -f "$qdb_zip"
    echo "error: $qdb_zip does not match the expected checksum; it was removed, so the next run downloads it again" >&2
    exit 3
fi

echo "$PWD/$qdb_zip"
