#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
image=Refine-1.1-Offline.dmg
base=https://github.com/Gaurvendra/Refine/releases/download/v1.1.0
parts=()
while read -r hash name; do
    [[ "$name" == "$image.part"[a-z][a-z] ]] || exit 1
    if [[ ! -f "$name" ]] || ! printf '%s  %s\n' "$hash" "$name" | shasum -a 256 -c -; then
        echo "Downloading $name"
        curl -fL --proto '=https' --proto-redir '=https' --retry 5 -o "$name.partial" "$base/$name"
        printf '%s  %s\n' "$hash" "$name.partial" | shasum -a 256 -c -
        mv "$name.partial" "$name"
    fi
    parts+=("$name")
done < PARTS.sha256
[[ ${#parts[@]} -gt 0 ]]
if [[ ! -f "$image" ]]; then
    cat "${parts[@]}" > "$image.partial"
    printf '%s  %s\n' "$(awk 'NR==1{print $1}' DMG.sha256)" "$image.partial" | shasum -a 256 -c -
    mv "$image.partial" "$image"
fi
shasum -a 256 -c DMG.sha256
hdiutil verify "$image"
open "$image"
