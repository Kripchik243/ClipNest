#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
APP="$PWD/dist/ClipNest.app"
for tool in ffmpeg ffprobe yt-dlp deno whisper-cli llama-completion; do
    if [[ ! -x "Resources/tools/$tool" ]]; then
        print -u2 "Missing Resources/tools/$tool — see DEPENDENCIES.md"; exit 1
    fi
done
for model in ggml-base.bin Qwen3-4B-Q4_K_M.gguf; do
    if [[ ! -f "Resources/models/$model" ]]; then
        print -u2 "Missing Resources/models/$model — see DEPENDENCIES.md"; exit 1
    fi
done
CACHE_DIR="${CLIPNEST_SWIFT_CACHE:-${TMPDIR:-/tmp}/clipnest-swift-cache}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$CACHE_DIR"
swiftc -swift-version 5 -O -module-cache-path "$CACHE_DIR" -target arm64-apple-macosx14.0 Sources/*.swift -o "$APP/Contents/MacOS/ClipNest" -framework SwiftUI -framework AppKit -framework AVKit -framework AVFoundation
cp -R Resources/. "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/ClipNest" "$APP/Contents/Resources/tools/"*
# This is a local development signature, not Apple notarization.
for helper in "$APP/Contents/Resources/tools/"*; do codesign --force --sign - "$helper"; done
codesign --force --deep --sign - "$APP"
print "Built: $APP"
