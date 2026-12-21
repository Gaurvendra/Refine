#!/bin/bash
cd "$(dirname "$0")" || exit 1
if /bin/bash build.sh --package; then
    open -R "$PWD/outputs/Refine-2.0.1-Offline.dmg"
else
    read -r -p "Packaging stopped. Read the message above. Press Return to close. "
    exit 1
fi
