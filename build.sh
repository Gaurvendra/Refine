#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "Refine: $*" >&2; exit 1; }
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail "Use an Apple silicon Mac in native mode."
[[ $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || fail "Requires macOS 14 or later."
if ! xcode-select -p >/dev/null 2>&1; then
    xcode-select --install || true
    fail "Finish installing Apple's developer tools, then reopen this installer."
fi
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0
sdk=$(xcrun --sdk macosx --show-sdk-path)
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
[[ ${sdk_version%%.*} -ge 14 ]] || fail "Update Apple Command Line Tools to a version with the macOS 14 SDK or newer."
mode=${1:---install}
case "$mode" in --install|--package|--check) ;; *) fail "Use --install, --check or --package." ;; esac
mkdir -p work outputs
weights="$HOME/Library/Caches/local.refine.setup/weights-v1"
mkdir -p "$weights"

app="$PWD/work/Refine.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res"
echo "1/4  Building the native editor"
cp Info.plist "$app/Contents/"
cp Refine.icns Qwen-LICENSE.txt NOTICE.md "$res/"
xcrun --sdk macosx swiftc -sdk "$sdk" -swift-version 5 -O -target arm64-apple-macos14.0 main.swift Engine.swift Settings.swift -framework Carbon -framework ApplicationServices -framework AppKit -framework SwiftUI -o "$bin/Refine"
fetch() { curl --fail --location --retry 4 --proto '=https' --proto-redir '=https' --show-error -o "$2" "$1"; }
check() { printf '%s  %s\n' "$1" "$2" | shasum -a 256 -c -; }
echo "2/4  Preparing the offline inference engine"
if ! command -v cmake >/dev/null; then
    archive=cmake-3.31.6-macos-universal.tar.gz
    base=https://github.com/Kitware/CMake/releases/download/v3.31.6
    if [[ ! -x work/cmake/CMake.app/Contents/bin/cmake ]]; then
        fetch "$base/cmake-3.31.6-SHA-256.txt" work/cmake.sha256
        fetch "$base/$archive" "work/$archive"
        hash=$(awk -v file="$archive" '$2==file {print $1}' work/cmake.sha256)
        [[ -n "$hash" ]] && check "$hash" "work/$archive" || fail "CMake verification failed."
        mkdir -p work/cmake
        tar -xzf "work/$archive" -C work/cmake --strip-components=1
    fi
    export PATH="$PWD/work/cmake/CMake.app/Contents/bin:$PATH"
fi
if [[ ! -d work/llama/.git ]]; then
    git clone --depth 1 --branch b6500 https://github.com/ggml-org/llama.cpp.git work/llama
fi
[[ $(git -C work/llama rev-parse HEAD) == a7a98e0fffed794396b3fbad4dcdbbc184963645 ]] || fail "Wrong llama.cpp revision."
cmake -S . -B work/build -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DBUILD_SHARED_LIBS=OFF
cmake --build work/build --target refine-worker --parallel 4
cp work/build/out/refine-worker "$bin/"
cp work/llama/LICENSE "$res/llama-LICENSE.txt"
deps=$(xcrun otool -L "$bin/refine-worker")
if printf '%s\n' "$deps" | tail -n +2 | grep -Ev '^[[:space:]]+/(System/Library|usr/lib)/'; then
    fail "Worker has dependencies outside macOS."
fi
echo "3/4  Verifying Qwen3 models (about 6.75 GB on first setup)"
while read -r hash file; do
    path="$weights/$file"
    if [[ ! -f "$path" ]] || ! check "$hash" "$path"; then
        repo="$(basename "$file" -Q8_0.gguf)-GGUF"
        url="https://huggingface.co/Qwen/$repo/resolve/main/$file"
        echo "Downloading $file"
        if [[ -s "$path.partial" ]]; then
            if ! check "$hash" "$path.partial"; then
                curl --fail --location --retry 4 --proto '=https' --proto-redir '=https' --continue-at - -o "$path.partial" "$url" || true
            fi
        fi
        if [[ ! -f "$path.partial" ]] || ! check "$hash" "$path.partial"; then
            fetch "$url" "$path.partial"
        fi
        check "$hash" "$path.partial" || fail "Invalid weight file. Reopen installer to retry."
        mv "$path.partial" "$path"
    fi
    cp -c "$path" "$res/$file" 2>/dev/null || cp "$path" "$res/$file"
done < models.sha256
echo "4/4  Signing and verifying the app"
sign_args=(--force --sign -)
if [[ -n "${REFINE_APP_IDENTITY:-}" ]]; then
    sign_args=(--force --sign "$REFINE_APP_IDENTITY" --options runtime --timestamp)
fi
codesign "${sign_args[@]}" "$bin/refine-worker"
codesign "${sign_args[@]}" "$app"
codesign --verify --deep --strict "$app"
if [[ "$mode" == --check ]]; then
    ./tests/installed.sh "$app"
else
    /bin/bash ./finish.sh "$mode"
fi
while read -r hash file; do
    if [[ -f "$weights/$file" ]] && check "$hash" "$weights/$file"; then rm -f "$weights/$file"; fi
done < models.sha256
