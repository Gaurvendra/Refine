#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:---install}
downloads="$HOME/Downloads"
if [[ "$mode" == --package ]]; then downloads="$PWD/outputs"; fi
apps="$HOME/Applications"
mkdir -p "$downloads" "$apps"
app="$PWD/work/Refine.app"
stage=$(mktemp -d "$PWD/work/stage.XXXXXX")
scratch=$(mktemp -d "$downloads/.refine-build.XXXXXX")
mountpoint=$(mktemp -d "$PWD/work/verify.XXXXXX")
mounted=0
install=""
cleanup() {
    if [[ "$mounted" = 1 ]]; then hdiutil detach "$mountpoint" || true; fi
    if [[ -n "$install" ]]; then rm -rf "$install"; fi
    rm -rf "$stage" "$scratch"
    rmdir "$mountpoint" 2>/dev/null || true
}
trap cleanup EXIT
echo "Building the offline disk image…"
mv "$app" "$stage/Refine.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Refine Offline" -fs HFS+ -srcfolder "$stage" -format UDZO "$scratch/Refine.dmg"
hdiutil verify "$scratch/Refine.dmg"
name=Refine-1.1-Offline
dmg="$downloads/$name.dmg"
i=1
if [[ "$mode" == --package && -e "$dmg" ]]; then
    echo "Move the previous outputs/$name.dmg aside before packaging again."; exit 1
fi
while [[ -e "$dmg" || -L "$dmg" ]]; do
    i=$((i+1))
    dmg="$downloads/$name ($i).dmg"
done
mv -n "$scratch/Refine.dmg" "$dmg"
[[ ! -e "$scratch/Refine.dmg" ]]
echo "Saved $dmg"
shasum -a 256 "$dmg"
hdiutil attach -readonly -nobrowse -mountpoint "$mountpoint" "$dmg"
mounted=1
imageApp="$mountpoint/Refine.app"
codesign --verify --deep --strict "$imageApp"
manifest="$PWD/models.sha256"
(cd "$imageApp/Contents/Resources" && shasum -a 256 -c "$manifest")
if [[ "$mode" == --package ]]; then
    ./tests/installed.sh "$imageApp"
    ./scripts/make-update.sh "$stage/Refine.app"
    exit 0
fi
if [[ -e "$apps/Refine.app" || -L "$apps/Refine.app" || -e /Applications/Refine.app ]]; then
    echo 'Existing Refine preserved. Open the new DMG to review it before replacing your copy.'
    open -R "$dmg"
    exit 0
fi
echo "Installing from the verified disk image…"
install=$(mktemp -d "$apps/.refine-install.XXXXXX")
ditto "$imageApp" "$install/Refine.app"
hdiutil detach "$mountpoint"
mounted=0
/bin/bash ./tests/installed.sh "$install/Refine.app"
[[ ! -e "$apps/Refine.app" && ! -L "$apps/Refine.app" ]]
mv -n "$install/Refine.app" "$apps/Refine.app"
[[ ! -d "$install/Refine.app" ]]
echo "Installed $apps/Refine.app"
open -R "$dmg"
open "$apps/Refine.app"
