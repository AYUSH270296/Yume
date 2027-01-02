#!/usr/bin/env bash
# Builds Yume-Setup.exe on Linux (Ubuntu 24.04), including the speech engines.
# Needs: go, rust (rustup), cmake, glslc, nsis, python3 with ziglang and pillow, git, curl, unzip
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); source "$ROOT/scripts/versions.sh"
W=${WORK:-$ROOT/work}; OUT=${OUT:-$ROOT/dist}; mkdir -p "$W/zig" "$OUT"; cd "$W"
JOBS=$(nproc)

[ -d whisper.cpp ] || { git clone -q --depth 1 -b "$WHISPER" https://github.com/ggml-org/whisper.cpp; git -C whisper.cpp apply "$ROOT/scripts/whisper-vad.patch"; }
[ -d Vulkan-Headers ] || git clone -q --depth 1 https://github.com/KhronosGroup/Vulkan-Headers
[ -d SPIRV-Headers ] || git clone -q --depth 1 https://github.com/KhronosGroup/SPIRV-Headers
cmake -S SPIRV-Headers -B spirv-build -DCMAKE_INSTALL_PREFIX="$W/spirv" >/dev/null; cmake --install spirv-build >/dev/null

for t in cc c++ ar ranlib; do printf '#!/bin/sh\nexec python3 -m ziglang %s "$@"\n' $t > "zig/zig$t"; done; chmod +x zig/*
# Import library for the Vulkan loader, which comes with the graphics driver on Windows.
{ echo 'LIBRARY vulkan-1.dll'; echo EXPORTS; grep -ohE 'VKAPI_CALL vk[A-Za-z0-9]+' Vulkan-Headers/include/vulkan/vulkan_core.h | awk '{print $2}' | grep -vE '(KHR|EXT|NV|AMD|INTEL|ARM|QCOM|HUAWEI|GOOGLE|NVX|VALVE|FUCHSIA|MESA|SEC|QNX|AMDX|OHOS|IMG|MSFT|LUNARG|NN|GGP|MVK)$' | sort -u; } > vulkan.def
python3 -m ziglang dlltool -m i386:x86-64 -d vulkan.def -l libvulkan-1.a -D vulkan-1.dll
printf 'set(CMAKE_C_COMPILER gcc)\nset(CMAKE_CXX_COMPILER g++)\n' > host.cmake

engine() { # name, then extra cmake options
  local name=$1; shift
  cmake -S whisper.cpp -B "build-$name" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON -DWHISPER_SDL2=OFF -DCMAKE_SYSTEM_NAME=Windows -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
    -DCMAKE_C_COMPILER="$W/zig/zigcc" -DCMAKE_CXX_COMPILER="$W/zig/zigc++" -DCMAKE_AR="$W/zig/zigar" -DCMAKE_RANLIB="$W/zig/zigranlib" \
    -DCMAKE_C_COMPILER_TARGET=x86_64-windows-gnu -DCMAKE_CXX_COMPILER_TARGET=x86_64-windows-gnu \
    -DCMAKE_C_FLAGS=-D_WIN32_WINNT=0x0A00 -DCMAKE_CXX_FLAGS="-D_WIN32_WINNT=0x0A00 -I$W/spirv/include" "$@" >/dev/null
  cmake --build "build-$name" -j"$JOBS" --target whisper-server
  cp "build-$name/bin/whisper-server.exe" "app/Yume/engine/$name.exe"
}
MODERN="-DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_BMI2=ON"
rm -rf app; mkdir -p app/Yume/engine
engine whisper-server $MODERN
engine whisper-basic -DGGML_SSE42=ON -DGGML_AVX=OFF -DGGML_AVX2=OFF -DGGML_FMA=OFF -DGGML_F16C=OFF -DGGML_BMI2=OFF
engine whisper-gpu $MODERN -DGGML_VULKAN=ON -DVulkan_INCLUDE_DIR="$W/Vulkan-Headers/include" -DVulkan_LIBRARY="$W/libvulkan-1.a" \
  -DVulkan_GLSLC_EXECUTABLE="$(command -v glslc)" -DSPIRV-Headers_DIR="$W/spirv/share/cmake/SPIRV-Headers" -DGGML_VULKAN_SHADERS_GEN_TOOLCHAIN="$W/host.cmake"

WORK="$W" "$ROOT/scripts/japanese-pc.sh" windows "$W/app/Yume/engine/japanese.exe"

[ -f "$MPV_WIN" ] || curl -fsSLO "https://github.com/mpv-player/mpv/releases/download/$MPV/$MPV_WIN"
unzip -qo "$MPV_WIN" mpv.exe -d app/Yume/engine
mv app/Yume/engine/mpv.exe app/Yume/engine/yume-player.exe # Windows remembers icons by file name, and would go on showing mpv's
python3 "$ROOT/scripts/icon.py" app/Yume/engine/yume-player.exe "$ROOT/desktop/packaging/Yume.ico" # the taskbar takes the icon of the program
(cd "$ROOT/desktop/packaging" && python3 -m ziglang rc /:output-format coff /:target x64 /fo ../yume_windows_amd64.syso yume.rc)
(cd "$ROOT/desktop" && CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags "-s -w -H windowsgui" -o "$W/app/Yume/Yume.exe" .)
rm -f "$ROOT/desktop/yume_windows_amd64.syso"
cp -r "$ROOT/desktop/README.txt" "$ROOT/desktop/licenses" app/Yume/
(cd "$ROOT/desktop/packaging" && makensis -V2 -DSRC="$W/app/Yume" -DOUT="$OUT/Yume-Setup.exe" installer.nsi)
ls -la "$OUT"
