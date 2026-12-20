#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$HOME/Applications/Refine.app"
if [[ ! -d "$app" ]]; then app="/Applications/Refine.app"; fi
echo 'Quit Refine before testing it. No microphone or Accessibility permission is needed for these tests.'
if [[ ! -d "$app" ]]; then
    echo 'Run Install-Refine.command first.'
    exit 1
fi
./tests/installed.sh "$app" 2>&1 | tee Refine-test.log
