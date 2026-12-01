#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
DIRECTORY="$PWD/.build/sparkle-2.10.1"
ARCHIVE="$DIRECTORY/Sparkle-2.10.1.tar.xz"
mkdir -p "$DIRECTORY"
if [[ ! -f "$ARCHIVE" ]]; then
    curl --fail --location --retry 3 --silent --show-error \
        'https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz' \
        -o "$ARCHIVE.download"
    mv "$ARCHIVE.download" "$ARCHIVE"
fi
EXPECTED='1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27'
ACTUAL=$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')
[[ "$ACTUAL" == "$EXPECTED" ]] || { echo 'Sparkle tools checksum mismatch.' >&2; exit 1; }
tar -xf "$ARCHIVE" -C "$DIRECTORY"
