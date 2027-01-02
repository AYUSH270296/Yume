#!/usr/bin/env bash
# Builds the Japanese engine for computers: TinyASR (Rust) and llama.cpp in one small program, see desktop/japanese/main.cpp.
# Usage: japanese-pc.sh windows|arm64|x86_64 output-file. Needs Rust (rustup) and cmake; for Windows also python3 with ziglang.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); source "$ROOT/scripts/versions.sh"; FOR=$1; OUT=$2; W=${WORK:-$ROOT/work}/japanese-$FOR; mkdir -p "$W/zig"; cd "$W"
[ -d llama.cpp ] || git clone -q --depth 1 -b "$LLAMA" https://github.com/ggml-org/llama.cpp
if [ ! -d tinyasr ]; then
  git clone -q --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git
  (cd tinyasr && git sparse-checkout set src include && git checkout -q "$TINYASR" && git apply "$ROOT/scripts/tinyasr.patch")
fi
MODERN="-DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_BMI2=ON"
case $FOR in
  windows) RUST=x86_64-pc-windows-gnu
    for t in cc c++ ar ranlib; do printf '#!/bin/sh\nexec python3 -m ziglang %s "$@"\n' $t > "zig/zig$t"; done; chmod +x zig/*
    CXX="$W/zig/zigc++ -target x86_64-windows-gnu -s"; LIBS="-static -lws2_32 -luserenv -lntdll -lapi-ms-win-core-synch-l1-2-0 -lbcrypt -ladvapi32 -lkernel32"
    OPT="$MODERN -DCMAKE_SYSTEM_NAME=Windows -DCMAKE_SYSTEM_PROCESSOR=x86_64 -DCMAKE_C_COMPILER=$W/zig/zigcc -DCMAKE_CXX_COMPILER=$W/zig/zigc++ -DCMAKE_AR=$W/zig/zigar -DCMAKE_RANLIB=$W/zig/zigranlib -DCMAKE_C_COMPILER_TARGET=x86_64-windows-gnu -DCMAKE_CXX_COMPILER_TARGET=x86_64-windows-gnu -DCMAKE_C_FLAGS=-D_WIN32_WINNT=0x0A00 -DCMAKE_CXX_FLAGS=-D_WIN32_WINNT=0x0A00";;
  *) RUST=${FOR/arm64/aarch64}-apple-darwin; CXX="clang++ -arch $FOR -mmacosx-version-min=14.0"; LIBS="-framework Accelerate"
    OPT="-DCMAKE_OSX_ARCHITECTURES=$FOR -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DGGML_METAL=OFF"; [ "$FOR" = x86_64 ] && OPT="$OPT $MODERN"; export MACOSX_DEPLOYMENT_TARGET=14.0;;
esac
rustup target add $RUST >/dev/null 2>&1 || true
(cd tinyasr && cargo build -q --release --features c-api --target $RUST)
cmake -S llama.cpp -B llama -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DLLAMA_BUILD_COMMON=OFF \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_SERVER=OFF $OPT >/dev/null
cmake --build llama -j4 --target llama
lib() { find "$W/llama" \( -name "lib$1.a" -o -name "$1.a" -o -name "$1.lib" \) | head -1; }
BLAS=$(lib ggml-blas)
$CXX -O2 -std=c++17 -Illama.cpp/include -Illama.cpp/ggml/include -Itinyasr/include "$ROOT/desktop/japanese/main.cpp" tinyasr/target/$RUST/release/libtinyasr.a \
  "$(lib llama)" "$(lib ggml)" "$(lib ggml-cpu)" $BLAS "$(lib ggml-base)" $LIBS -o "$OUT"
ls -la "$OUT"
