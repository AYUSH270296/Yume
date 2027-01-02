#!/usr/bin/env bash
# Opens the finished Mac app, plays films of three shapes and takes pictures of the window.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); ARCH=${1:-$(uname -m)}; OUT=$ROOT/dist/check; mkdir -p "$OUT"; cd "$OUT"
APP=$ROOT/work/mac-$ARCH/stage/Yume.app/Contents/MacOS
python3 -m venv venv && venv/bin/pip install -q imageio-ffmpeg
F=$(venv/bin/python -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')
printf '1\n00:00:00,300 --> 00:00:20,000\nThe lantern is still lit.\n' > s.srt
film() { "$F" -y -loglevel error -loop 1 -i "$ROOT/desktop/pictures/stage.jpg" -i s.srt -f lavfi -i sine=220:r=48000 -t 20 -vf "scale=1600:-2,crop=$2:$3,fps=30" -c:v libx264 -pix_fmt yuv420p -c:a aac -c:s srt -map 0:v -map 2:a -map 1 -metadata:s:s:0 language=eng "$1"; }
film wide.mkv 1280 720; film old.mkv 960 720; film cinema.mkv 1280 544
echo "== the part without a window"
"$APP/yume-player" --vid=no --sid=no --ao=pcm --ao-pcm-file="$OUT/a.wav" --untimed --audio-format=s16 --audio-samplerate=16000 --audio-channels=mono -- wide.mkv
[ "$(stat -f %z a.wav)" -gt 600000 ] || { echo "The sound was not read"; exit 1; }
run() { # name, when, then what to open
  local name=$1 when=$2; shift 2
  echo "== $name"
  YUME_DATA="$OUT/data" YUME_LOG=1 YUME_PACE=1 YUME_SHOTS="$(for t in $when; do printf '%s=%s/%s-%s.png,' "$t" "$OUT" "$name" "$t"; done | sed 's/,$//')" YUME_SHOTS_END=1 perl -e 'alarm 150; exec @ARGV' "$APP/Yume" "$@" > "$name.txt" 2>&1 || { echo "stopped with $?"; tail -20 "$name.txt"; BAD=1; }
  cp "$OUT/data/player.log" "$name-player.log" 2>/dev/null || true
}
BAD=0
run start "2 4 9"
run wide "5 9" wide.mkv
run old "5 9" old.mkv
run cinema "5 9" cinema.mkv
# a Mac without a graphics card leaves out the room and the glow; here they are wanted for the pictures, however slow
export YUME_RICH=1; run old-rich "9" old.mkv; run cinema-rich "9" cinema.mkv
grep -h "GL_RENDERER\|Using hardware\|Using software" ./*-player.log | cut -d] -f4- | sort | uniq -c || true
grep -H "ms each" ./*.txt || true
rm -rf venv ./*.mkv a.wav; ls -la
exit $BAD
