#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
src="$1"
temp=$(mktemp -d "$PWD/work/update.XXXXXX")
trap 'rm -rf "$temp"' EXIT
out="$PWD/outputs/Update-Refine-1.1.zip"
mkdir -p "$temp/files/Refine-1.1.bundle" "$temp/home/Applications"
rsync -a --exclude='*.gguf' "$src/" "$temp/files/Refine-1.1.bundle/"
cp models.sha256 "$temp/files/"
cp scripts/update.sh "$temp/files/Update Refine.command"
# Validate the actual compressed payload against a temporary 1.0 model layout.
(cd "$temp/files" && zip -qry "$out" .)
ditto -x -k "$out" "$temp/extracted"
old="$temp/home/Applications/Refine.app/Contents"
mkdir -p "$old/Resources"
cp Info.plist "$old/"
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.0' "$old/Info.plist"
while read -r hash file; do
    cp -c "$src/Contents/Resources/$file" "$old/Resources/$file" || cp "$src/Contents/Resources/$file" "$old/Resources/$file"
done < models.sha256
HOME="$temp/home" "$temp/extracted/Update Refine.command" --verify-only
