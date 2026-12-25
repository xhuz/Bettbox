#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ! -f "$1" ]]; then
  echo "Expected exactly one ARM64 DMG" >&2
  exit 1
fi

mount_dir=$(mktemp -d)
trap 'hdiutil detach "$mount_dir" -quiet || true; rmdir "$mount_dir"' EXIT
hdiutil attach "$1" -readonly -nobrowse -mountpoint "$mount_dir" -quiet
contents="$mount_dir/Bettbox.app/Contents"

# Require the app and core even if the packaging layout changes.
for binary in "$contents/MacOS/Bettbox" "$contents/MacOS/BettboxCore" \
              "$contents/Frameworks/App.framework/App"; do
  lipo "$binary" -verify_arch arm64
done

# Check embedded plugins and Flutter as well. Universal binaries are valid.
find "$contents/Frameworks" -type f -print0 |
  while IFS= read -r -d '' binary; do
    if [[ $(file -b "$binary") == *Mach-O* ]]; then
      lipo "$binary" -verify_arch arm64 || {
        echo "Missing ARM64 slice in $binary" >&2
        exit 1
      }
    fi
  done
