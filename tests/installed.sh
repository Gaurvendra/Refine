#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:-"$HOME/Applications/Refine.app"}
[[ -x "$app/Contents/MacOS/Refine" ]] || { echo "Missing Refine at $app"; exit 1; }
echo "Verifying installed app signature and all three model files."
codesign --verify --deep --strict "$app"
manifest="$PWD/models.sha256"
(cd "$app/Contents/Resources" && shasum -a 256 -c "$manifest")
"$app/Contents/MacOS/Refine" --self-test
"$app/Contents/MacOS/Refine" --ui-test
echo "Installed app launched. Check the grammar results above."
