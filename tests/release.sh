#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/outputs" "$tmp/scripts" "$tmp/bin"
cp scripts/download.sh "$tmp/scripts/"
sed 's/split -b 1800m/split -b 128/' scripts/release.sh > "$tmp/scripts/release.sh"
cd "$tmp"
image=Refine-1.0-Offline.dmg
dd if=/dev/urandom of="outputs/$image" bs=512 count=1 2>/dev/null
bash scripts/release.sh
dir=$(cat outputs/release-path.txt)
export FIXTURE="$dir"
mkdir client
cd client
unzip -q "$dir/Download-Refine.zip"
cat > ../bin/curl <<'MOCK'
#!/bin/bash
while [ "$1" != '-o' ]; do shift; done
cp "$FIXTURE/${3##*/}" "$2"
MOCK
printf '#!/bin/bash\ntest -s "$2"\n' > ../bin/hdiutil
printf '#!/bin/bash\ntest -s "$1"\n' > ../bin/open
chmod +x ../bin/*
export PATH="$tmp/bin:$PATH"
./Download-Refine.command
cmp "$image" "../outputs/$image"
rm "$image"
echo corrupt > "$image.partab"
./Download-Refine.command
cmp "$image" "../outputs/$image"
echo corrupt > "$image"
if ./Download-Refine.command >/dev/null 2>&1; then echo "Accepted corrupted image"; exit 1; fi
echo "Release checks passed using synthetic data and mock download, mount and open commands."
