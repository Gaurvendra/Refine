#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
bash -n build.sh
bash -n Install-Refine.command
bash -n Test-Refine.command
./tests/verify-installer.sh
test -x Install-Refine.command
tmp=$(mktemp -d)
trap 'rm -f "$tmp/test"; rmdir "$tmp"' EXIT
c++ -std=c++17 -Wall -Wextra tests/prompt.cpp -o "$tmp/test"
"$tmp/test"
python3 - <<'PY'
import re,plistlib,pathlib
def load(s): return pathlib.Path(s).read_text()
info=plistlib.loads(pathlib.Path('Info.plist').read_bytes())
assert info['CFBundleIdentifier']=='local.refine.editor'
assert 'NSMicrophoneUsageDescription' not in info
assert pathlib.Path(info['CFBundleIconFile']).read_bytes().startswith(b'icns')
rows=load('models.sha256').splitlines()
assert len(rows)==5
for row in rows:
 h,f=row.split()
 assert re.fullmatch('[0-9a-f]{64}',h)
assert any('gector-int8.onnx' in row for row in rows)
assert any('Qwen3-1.7B' in row for row in rows)
src=''.join(load(f) for f in ['Grammar.swift','Gector.cpp','main.swift','Settings.swift','Engine.swift','prompt.hpp','worker.cpp'])
assert not any(p in src for p in ['URLSession','https://','http://','AVAudio','NSEvent.addGlobalMonitor'])
assert 'local.murmur.dictation' not in load('build.sh')
print('Bundle, manifest, and static runtime checks passed')
PY
if [ "$(uname -s)" = Darwin ]; then
 xcrun swiftc -swift-version 5 -typecheck main.swift Engine.swift Settings.swift Grammar.swift -import-objc-header Gector.h
fi
