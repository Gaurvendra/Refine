#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
trap 's=$?; if [[ "$s" != 0 ]]; then echo "Update stopped. Your full installer remains available on GitHub."; read -r -p "Press Return to close." || true; fi' EXIT
die() { echo "$1" >&2; exit 1; }
[[ $(uname -m) == arm64 ]] || die 'Requires Apple silicon.'
if pgrep -x Refine >/dev/null; then die "Quit Refine from the pencil menu before updating."; fi
app="$HOME/Applications/Refine.app"
if [[ -d /Applications/Refine.app && -d "$app" ]]; then die "Two copies found. Keep only one before updating."; fi
if [[ ! -d "$app" ]]; then app=/Applications/Refine.app; fi
[[ -d "$app" && ! -L "$app" ]] || die 'Cannot find Refine in Applications. Use the full installer.'
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist") == local.refine.editor ]] || die 'Unexpected application ID.'
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist") == 1.0 ]] || die 'This update is for Refine 1.0 only.'
parent=$(dirname "$app")
[[ -w "$parent" ]] || die 'This Applications folder is read-only. Use the full installer.'
temp=$(mktemp -d "$parent/.refine-update.XXXXXX")
backup="$app.backup-1.0"
[[ ! -e "$backup" && ! -L "$backup" ]] || die "Move the previous backup aside first."
manifest="$PWD/models.sha256"
echo 'Verifying the three installed models…'
(cd "$app/Contents/Resources" && shasum -a 256 -c "$manifest")
next="$temp/Refine.app"
ditto Refine-1.1.bundle "$next"
while read -r hash file; do
    src="$app/Contents/Resources/$file"
    [[ ! -L "$src" && -f "$src" ]] || die 'Expected a regular model file.'
    cp -c "$src" "$next/Contents/Resources/$file" 2>/dev/null || cp "$src" "$next/Contents/Resources/$file"
done < "$manifest"
codesign --verify --strict --deep "$next"
"$next/Contents/MacOS/Refine" --self-test
if [[ "${1:-}" == "--verify-only" ]]; then
    rm -rf "$temp"; exit 0
fi
if pgrep -x Refine >/dev/null; then die "Quit Refine before updating."; fi
mv -n "$app" "$backup"
[[ ! -e "$app" ]] || die 'Could not back up the previous copy.'
if ! mv -n "$next" "$app" || [[ -d "$next" ]]; then
    mv -n "$backup" "$app"
    die "Could not install the updated app."
fi
rmdir "$temp"
echo "Installed Refine 1.1. Previous copy saved as $backup"
open "$app"
