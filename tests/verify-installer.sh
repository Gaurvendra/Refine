#!/bin/bash
# Portable harness for installation checks. No actual model or signature is simulated as evidence of Mac support.
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
app="$t/Refine.app"
mkdir -p "$t/tests" "$t/bin" "$app/Contents/MacOS" "$app/Contents/Resources"
cp tests/installed.sh "$t/tests/"
printf '#!/bin/bash\nexit "${SIGN_STATUS:-0}"\n' > "$t/bin/codesign"
cat > "$app/Contents/MacOS/Refine" <<'MOCK'
#!/bin/bash
echo "$1" >> "$TRACE"
case "$1" in
  --self-test) exit "${MODEL_STATUS:-0}" ;;
  --ui-test) exit "${UI_STATUS:-0}" ;;
  *) exit 10 ;;
esac
MOCK
chmod +x "$t/bin/codesign" "$app/Contents/MacOS/Refine"
export TRACE="$t/trace"
export PATH="$t/bin:$PATH"
(cd "$app/Contents/Resources"; for n in 1 2 3; do echo "$n" > "$n.gguf"; done; shasum -a 256 *.gguf > "$t/models.sha256")
verify() { "$t/tests/installed.sh" "$app" >/dev/null 2>&1; }
verify
[[ $(cat "$TRACE") == "$(printf '%s\n' --self-test --ui-test)" ]]
if SIGN_STATUS=1 verify; then exit 1; fi
if MODEL_STATUS=6 verify; then exit 1; fi
if UI_STATUS=3 verify; then exit 1; fi
echo corrupt >> "$app/Contents/Resources/2.gguf"
if verify; then exit 1; fi
echo 'Installer harness passed (synthetic app).'
