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
if [[ -d "$app" ]]; then mv "$app" "$(mktemp -d "$PWD/work/previous.XXXXXX")/"; fi
mkdir -p "$bin" "$res"
echo "1/4  Building the native editor"
cp Info.plist "$app/Contents/"
cp Refine.icns Qwen-LICENSE.txt NOTICE.md "$res/"
fetch() { curl --fail --location --retry 4 --proto '=https' --proto-redir '=https' --show-error -o "$2" "$1"; }
check() { printf '%s  %s\n' "$1" "$2" | shasum -a 256 -c -; }
frameworks="$app/Contents/Frameworks"
mkdir -p "$frameworks"
ort=work/onnxruntime-osx-arm64-1.24.4
fetch https://github.com/microsoft/onnxruntime/releases/download/v1.24.4/onnxruntime-osx-arm64-1.24.4.tgz work/ort.tgz
check 93787795f47e1eee369182e43ed51b9e5da0878ab0346aecf4258979b8bba989 work/ort.tgz
tar xzf work/ort.tgz -C work
lib=libonnxruntime.1.24.4.dylib
cp "$ort/lib/$lib" "$frameworks/"
cp "$ort/LICENSE" "$res/ONNXRuntime-LICENSE.txt"
cp "$ort/ThirdPartyNotices.txt" "$res/ONNXRuntime-ThirdPartyNotices.txt"
xcrun clang++ -std=c++17 -O3 -I"$ort/include" -c Gector.cpp -o work/Gector.o
xcrun --sdk macosx swiftc -sdk "$sdk" -swift-version 5 -O -target arm64-apple-macos14.0 main.swift Engine.swift Settings.swift Grammar.swift -import-objc-header Gector.h work/Gector.o -L"$ort/lib" -lonnxruntime -lc++ -Xlinker -rpath -Xlinker @executable_path/../Frameworks -framework Carbon -framework ApplicationServices -framework AppKit -framework SwiftUI -o "$bin/Refine"
echo "2/4  Verifying GECToR"
get_models() {
while read -r hash file; do
    if [[ "$file" == *.gguf && $1 == grammar ]] || [[ "$file" != *.gguf && $1 == rewrite ]]; then continue; fi
    path="$weights/$file"
    if [[ ! -f "$path" ]] || ! check "$hash" "$path"; then
        if [[ "$file" == *.gguf ]]; then
            url="https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/main/$file"
        else
            url="https://huggingface.co/Zaid-Hossain/gector-roberta-onnx/resolve/090bbffce6ebae66186313105b70242e3ee9252a/$file"
        fi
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
}
get_models grammar
python3 scripts/tokenizer.py "$res/tokenizer.json" > "$res/bpe.txt"
codesign --force --sign - "$frameworks/$lib"
"$bin/Refine" --self-test
echo "3/4  Preparing the offline inference engine"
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
get_models rewrite
echo "4/4  Signing and verifying the app"
sign_args=(--force --sign -)
if [[ -n "${REFINE_APP_IDENTITY:-}" ]]; then
    sign_args=(--force --sign "$REFINE_APP_IDENTITY" --options runtime --timestamp)
fi
codesign "${sign_args[@]}" "$frameworks/$lib"
codesign "${sign_args[@]}" "$bin/refine-worker"
codesign "${sign_args[@]}" "$app"
codesign --verify --deep --strict "$app"
./tests/installed.sh "$app"
if [[ "$mode" == --package ]]; then "$bin/Refine" --self-test --rewrite; fi
if [[ "$mode" != --check ]]; then
    /bin/bash ./finish.sh "$mode"
fi
while read -r hash file; do
    if [[ -f "$weights/$file" ]] && check "$hash" "$weights/$file"; then rm -f "$weights/$file"; fi
done < models.sha256
