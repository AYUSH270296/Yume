#!/usr/bin/env bash
# Builds Yume.dmg on a Mac, for the kind of processor given: arm64 (Apple silicon) or x86_64 (Intel).
# Needs: Xcode command line tools, go, cmake, rust (rustup)
set -euo pipefail
ARCH=${1:-$(uname -m)}
ROOT=$(cd "$(dirname "$0")/.." && pwd); source "$ROOT/scripts/versions.sh"
W=${WORK:-$ROOT/work}/mac-$ARCH; OUT=${OUT:-$ROOT/dist}; mkdir -p "$W" "$OUT"; cd "$W"
if [ "$ARCH" = arm64 ]; then MPV_ZIP=$MPV_MAC_ARM; GOARCH=arm64; NAME=Apple-Silicon; OPT="-DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON"
else MPV_ZIP=$MPV_MAC_INTEL; GOARCH=amd64; NAME=Intel; OPT="-DGGML_METAL=OFF -DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_BMI2=ON"; fi

[ -d whisper.cpp ] || { git clone -q --depth 1 -b "$WHISPER" https://github.com/ggml-org/whisper.cpp; git -C whisper.cpp apply "$ROOT/scripts/whisper-vad.patch"; }
cmake -S whisper.cpp -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_ACCELERATE=ON \
  -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON -DWHISPER_SDL2=OFF -DCMAKE_OSX_ARCHITECTURES="$ARCH" -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 $OPT
cmake --build build -j"$(sysctl -n hw.ncpu)" --target whisper-server

WORK="$W" "$ROOT/scripts/japanese-pc.sh" "$ARCH" "$W/japanese"

rm -rf stage; C=stage/Yume.app/Contents; mkdir -p "$C/MacOS" "$C/Resources" unpacked
[ -f "$MPV_ZIP" ] || curl -fsSLO "https://github.com/mpv-player/mpv/releases/download/$MPV/$MPV_ZIP"
unzip -qo "$MPV_ZIP" -d unpacked; for t in unpacked/*.tar.gz; do tar xzf "$t" -C unpacked; done
cp -R unpacked/mpv.app "$C/Resources/"
# The menu bar and the Dock take their name and picture from the player inside.
M="$C/Resources/mpv.app/Contents"; cp "$ROOT/desktop/packaging/Yume.icns" "$M/Resources/icon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Yume" -c "Set :CFBundleIdentifier io.github.yume.window" -c "Delete :CFBundleIconName" "$M/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Yume" "$M/Info.plist" || /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Yume" "$M/Info.plist"
cp build/bin/whisper-server japanese "$ROOT/desktop/packaging/Yume.icns" "$C/Resources/"; cp "$ROOT/desktop/packaging/Info.plist" "$C/"
(cd "$ROOT/desktop" && CGO_ENABLED=0 GOOS=darwin GOARCH=$GOARCH go build -trimpath -ldflags "-s -w" -o "$W/$C/MacOS/Yume" .)
chmod -R u+w stage/Yume.app # mpv comes with a write-protected file, from which nobody could take the quarantine mark
# Not a paid Apple certificate: this only makes the app run on Apple silicon at all.
codesign --force --sign - "$C/Resources/whisper-server" "$C/Resources/japanese"; codesign --force --deep --sign - stage/Yume.app
ln -s /Applications stage/Applications; cp -R "$ROOT/desktop/licenses" stage/; cp "$ROOT/desktop/README.txt" "stage/READ ME FIRST.txt"
hdiutil create -volname Yume -srcfolder stage -ov -format UDZO "$OUT/Yume-Mac-$NAME.dmg"
