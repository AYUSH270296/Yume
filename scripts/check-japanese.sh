#!/usr/bin/env bash
# Tries the Japanese engine of the iPhone app on this Mac, without a phone or a simulator.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=${WORK:-$ROOT/work}/japanese-check; mkdir -p "$W/src"
"$ROOT/scripts/japanese.sh" mac; cd "$W"
T="こんばんは。今日はとても寒いですね。[[slnc 900]] お茶を飲みませんか。[[slnc 900]] 明日は友達と一緒に京都へ行きます。"
say -v Kyoko -o a.aiff "$T" || { echo "No Japanese voice here."; exit 1; }
say -v Kyoko -r 330 -o b.aiff "ちょっと待ってください。どこへ行くんですか。もう時間がありませんよ。早くしないと電車が出てしまいます。明日は京都へ行きますよ。"
BAND="aevalsrc='0.25*(sin(2*PI*220*t)+sin(2*PI*277*t)+sin(2*PI*330*t))*(0.4+0.6*exp(-5*mod(t,0.5)))':s=16000:d=16"
w() { ffmpeg -loglevel error -y "$@"; }
w -i a.aiff -ar 16000 -ac 1 -map_metadata -1 -fflags +bitexact speech.wav
w -i b.aiff -ar 16000 -ac 1 -map_metadata -1 -fflags +bitexact speech-fast.wav
w -i a.aiff -f lavfi -i "$BAND" -filter_complex "[0]aresample=16000[a];[a][1]amix=2:duration=first:normalize=0" -ac 1 -map_metadata -1 -fflags +bitexact speech-band.wav
w -f lavfi -i "$BAND" -ac 1 -map_metadata -1 -fflags +bitexact music.wav
if [ -n "${SEND:-}" ]; then for f in speech speech-fast speech-band; do ffmpeg -loglevel error -y -i $f.wav -c:a libopus -b:a 32k $f.ogg; echo "SOUND $f $(base64 -i $f.ogg | tr -d '\n')"; done; fi # to look at a clip elsewhere
A=$(uname -m); S() { find "$ROOT/ios/Libraries/$1.xcframework" -maxdepth 1 -name "macos*" | head -1; }
cp "$ROOT/scripts/check-japanese.swift" src/main.swift; cp "$ROOT"/ios/Yume/{Japanese,Track}.swift src/
swiftc -O -target "$A-apple-macos15.0" -I "$(S TinyASR)/Headers" -F "$(S llama)" -framework llama -L "$(S TinyASR)" -ltinyasr -Xlinker -rpath -Xlinker "$(S llama)" src/*.swift -o japanese
./japanese speech.wav speech-fast.wav speech-band.wav music.wav
