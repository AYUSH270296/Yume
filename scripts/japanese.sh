#!/usr/bin/env bash
# Prepares the two libraries of the Japanese engine for Xcode: TinyASR (Rust, Apache 2.0) and llama.cpp (MIT, ready-made).
# Usage: japanese.sh [mac]. Needs Rust (rustup). The results are ios/Libraries/TinyASR.xcframework and llama.xcframework.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); source "$ROOT/scripts/versions.sh"; W=${WORK:-$ROOT/work}/japanese; LIB=$ROOT/ios/Libraries; mkdir -p "$W" "$LIB"
[ "$(cat "$LIB/done" 2>/dev/null)" = "$TINYASR $LLAMA ${1:-ios}" ] && exit 0
rm -rf "$LIB"; mkdir -p "$LIB"
if [ ! -d "$W/tinyasr" ]; then
  git clone -q --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$W/tinyasr"
  (cd "$W/tinyasr" && git sparse-checkout set src include && git checkout -q "$TINYASR" && git apply "$ROOT/scripts/tinyasr.patch")
fi
mkdir -p "$W/headers"; cp "$W"/tinyasr/include/tiny{asr,lid}.h "$W/headers/"
printf 'module TinyASR {\n  header "tinyasr.h"\n  header "tinylid.h"\n  export *\n}\n' > "$W/headers/module.modulemap"
ARGS=()
if [ "${1:-}" = mac ]; then TARGETS="$(uname -m | sed 's/arm64/aarch64/')-apple-darwin"; elif [ "$(uname -m)" = x86_64 ]; then TARGETS="aarch64-apple-ios x86_64-apple-ios" # the second one is the simulator of an Intel Mac
else TARGETS="aarch64-apple-ios aarch64-apple-ios-sim"; fi
for t in $TARGETS; do
  rustup target add "$t" >/dev/null 2>&1 || true
  (cd "$W/tinyasr" && IPHONEOS_DEPLOYMENT_TARGET=18.0 cargo build -q --release --features c-api --target "$t")
  ARGS+=(-library "$W/tinyasr/target/$t/release/libtinyasr.a" -headers "$W/headers")
done
xcodebuild -create-xcframework "${ARGS[@]}" -output "$LIB/TinyASR.xcframework" >/dev/null
curl -sfL --retry 4 -o "$W/llama.zip" "https://github.com/ggml-org/llama.cpp/releases/download/$LLAMA/llama-$LLAMA-xcframework.zip"
rm -rf "$W/llama"; unzip -qo "$W/llama.zip" -d "$W/llama"; cp -R "$(find "$W/llama" -name llama.xcframework -type d | head -1)" "$LIB/llama.xcframework"
echo "$TINYASR $LLAMA ${1:-ios}" > "$LIB/done"; ls "$LIB"
