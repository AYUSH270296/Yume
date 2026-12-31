#!/usr/bin/env bash
# Runs Yume in the iPhone simulator with a spoken test clip, and keeps pictures and the log.
# This shows that the app starts, plays and writes subtitles. It says nothing about speed or heat on a real iPhone.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=${WORK:-$ROOT/work}/ios-check; OUT=$ROOT/dist/check; mkdir -p "$W" "$OUT"
cd "$ROOT/ios"; xcodegen --quiet
xcodebuild -project Yume.xcodeproj -scheme Yume -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  -derivedDataPath "$W" -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO build
say -o "$W/speech.aiff" "Good evening, and welcome to our little theatre. Tonight we will watch a film about a long journey. [[slnc 1500]] The road was cold, but the travellers were never alone. [[slnc 1500]] Please take a seat, and enjoy the show."
clip() { ffmpeg -loglevel error -y -loop 1 -i "$ROOT/desktop/assets/scene.jpg" -i "$W/speech.aiff" -vf "$1,fps=24" -af apad -t 45 -c:v libx264 -pix_fmt yuv420p -c:a aac "$W/$2"; }
clip "crop=1080:810:20:10,scale=960:720" old.mp4; clip "scale=1280:720" wide.mp4
ID=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if d["name"].startswith("iPhone")))')
xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b
xcrun simctl install "$ID" "$W/Build/Products/Release-iphonesimulator/Yume.app"
APP=io.github.yume.player; DOCS=$(xcrun simctl get_app_container "$ID" $APP data)/Documents; mkdir -p "$DOCS"; cp "$W"/*.mp4 "$DOCS/"
shot() { xcrun simctl io "$ID" screenshot "$OUT/$1.png"; }
xcrun simctl launch "$ID" $APP; sleep 12; shot start
xcrun simctl launch --terminate-running-process "$ID" $APP -demo wide.mp4 -light
for i in $(seq 1 60); do sleep 10; grep -q "^.*piece .*lines" "$DOCS/log.txt" && break; done
for i in 1 2 3 4 5; do sleep 2; shot "wide$i"; done
cp "$DOCS/log.txt" "$OUT/log.txt"; cat "$OUT/log.txt"
xcrun simctl launch --terminate-running-process "$ID" $APP -demo old.mp4; sleep 25; shot old
cat "$DOCS/log.txt"
grep -qE "piece .*: [1-9][0-9]* lines" "$OUT/log.txt" || { echo "No subtitles were made."; exit 1; }
