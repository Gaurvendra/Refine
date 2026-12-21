#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
image=Refine-1.1-Offline.dmg
[[ -f outputs/$image ]]
out=$(mktemp -d "$PWD/outputs/release.XXXXXX")
cp scripts/download.sh "$out/Download-Refine.command"
chmod +x "$out/Download-Refine.command"
cd "$out"
shasum -a 256 "../$image" | sed 's|  ../|  |' > DMG.sha256
split -b 1800m "../$image" "$image.part"
shasum -a 256 "$image".part?? > PARTS.sha256
[[ $(cat "$image".part?? | shasum -a 256 | awk '{print $1}') == $(awk '{print $1}' DMG.sha256) ]]
zip -q Download-Refine.zip Download-Refine.command PARTS.sha256 DMG.sha256
echo "$out" > ../release-path.txt
