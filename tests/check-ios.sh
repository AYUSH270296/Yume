#!/usr/bin/env bash
# Runs Yume in the iPhone simulator with a spoken test clip, and keeps pictures and the log.
# This shows that the app starts, plays and writes subtitles. It says nothing about speed or heat on a real iPhone.
# PART=files or PART=tv does one half of it. PART=look only takes pictures of the start screen, which is quick.
set -euo pipefail
PART=${PART:-all}
MODEL=small; if [ $PART = tv ] || [ "$(uname -m)" = x86_64 ]; then MODEL=japanese; fi # both engines get tested; Whisper is no good in the simulator of an Intel Mac
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=${WORK:-$ROOT/work}/ios-check; OUT=$ROOT/dist/check; mkdir -p "$W" "$OUT"
"$ROOT/scripts/japanese.sh"; cd "$ROOT/ios"; xcodegen --quiet
xcodebuild -project Yume.xcodeproj -scheme Yume -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' ARCHS=$(uname -m) ONLY_ACTIVE_ARCH=NO \
  -derivedDataPath "$W" -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO build
say -o "$W/en.aiff" "Good evening, and welcome to our little theatre. Tonight we will watch a film about a long journey. [[slnc 1500]] The road was cold, but the travellers were never alone. [[slnc 1500]] Please take a seat, and enjoy the show."
say -v Kyoko -o "$W/ja.aiff" "こんばんは。今日はとても寒いですね。[[slnc 1500]] お茶を飲みませんか。[[slnc 1500]] 明日は友達と一緒に京都へ行きます。" || { echo "No Japanese voice here."; cp "$W/en.aiff" "$W/ja.aiff"; }
say -v Kyoko -r 330 -o "$W/fast.aiff" "ちょっと待ってください。どこへ行くんですか。もう時間がありませんよ。早くしないと電車が出てしまいます。財布は持ちましたか。鍵はどこですか。昨日テーブルの上に置いたはずです。ああ、ありました。よかった。じゃあ行きましょう。走らないと間に合いません。先生はもう駅に着いたそうです。みんな待っています。お弁当は誰が持っていますか。私が持っています。心配しないでください。雨が降りそうですね。傘を忘れました。大丈夫です。二本あります。"
for f in en ja fast; do echo "voice $f:"; ffmpeg -hide_banner -i "$W/$f.aiff" -af volumedetect -f null - 2>&1 | grep -E "Duration|_volume"; done
BAD=0
clip() { ffmpeg -loglevel error -y -loop 1 -i "$ROOT/desktop/pictures/stage.jpg" -stream_loop -1 -i "$W/$1.aiff" -vf "$2,fps=24" -t 45 -c:v libx264 -pix_fmt yuv420p -c:a aac "$W/$3"; }
clip ja "crop=1080:810:20:10,scale=960:720" old.mp4; clip en "scale=1280:720" wide.mp4; clip en "crop=1080:810:20:10,scale=960:720,eq=brightness=0.1,pad=1280:720:160:0" bars.mp4
ID=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for k,v in sorted(json.load(sys.stdin)["devices"].items(),reverse=True) if "iOS" in k for d in v if d["name"].startswith("iPhone")))')
xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b
xcrun simctl install "$ID" "$W/Build/Products/Release-iphonesimulator/Yume.app"
touch "$W/began"; APP=io.github.yume.player; DOCS=$(xcrun simctl get_app_container "$ID" $APP data)/Documents; mkdir -p "$DOCS"; cp "$W"/*.mp4 "$DOCS/"
shot() { # also a small preview in the build log, for people who cannot download the pictures
  xcrun simctl io "$ID" screenshot "$OUT/$1.png"
  sips -s format jpeg -s formatOptions 55 -Z 700 "$OUT/$1.png" --out "$W/$1.jpg" >/dev/null; echo "PREVIEW $1 $(base64 -i "$W/$1.jpg" | tr -d '\n')"
}
if [ $PART = look ]; then # upright and sideways, until the boards must be there
  xcrun simctl launch "$ID" $APP -landscape; for i in $(seq 1 60); do grep -q "Yume" "$DOCS/log.txt" 2>/dev/null && break; sleep 3; done; sleep 25; shot sideways # the very first start is slow
  xcrun simctl launch --terminate-running-process "$ID" $APP; for i in 1 2 3 4 5 6; do sleep 1; shot "upright$i"; done; sleep 25; shot upright-end
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo old.mp4; sleep 30; shot room-upright
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo old.mp4 -landscape; sleep 30; shot room-sideways
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo bars.mp4 -landscape; sleep 40; shot bars-sideways
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo old.mp4 -landscape -tv; sleep 35; shot tv-sideways
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo old.mp4 -landscape -remote; sleep 35; shot remote-sideways
  # A television attached to the simulator: does the app give it a picture of its own?
  open -a Simulator; sleep 20
  osascript <<'AS' || true
tell application "Simulator" to activate
tell application "System Events" to tell process "Simulator"
  set m to menu 1 of menu item "External Displays" of menu 1 of menu bar item "I/O" of menu bar 1
  log (name of menu items of m) as list
  repeat with i in menu items of m
    if name of i contains "1080" then
      click i
      exit repeat
    end if
  end repeat
end tell
AS
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo old.mp4; sleep 45; shot television-phone
  xcrun simctl io "$ID" screenshot --display=external "$OUT/television-screen.png" || true
  cat "$DOCS/log.txt" || true; exit 0
fi
xcrun simctl launch "$ID" $APP -$MODEL; sleep 8; shot start
for i in $(seq 1 120); do grep -qE "works on|Japanese engine" "$DOCS/log.txt" && break; sleep 5; done; cat "$DOCS/log.txt"
alive() { case "$(xcrun simctl spawn "$ID" launchctl list)" in *"$APP"*) return 0;; *) return 1;; esac; } # no pipe into grep -q, that gives false alarms
crash() { # why the app closed by itself
  for f in $(find ~/Library/Logs/DiagnosticReports -name "Yume*.ips" -newer "$W/began" 2>/dev/null | head -2); do echo "CRASH $f"; python3 - "$f" <<'PY'
import json, sys
t = open(sys.argv[1]).read().split("\n", 1)[1]; d = json.loads(t); print("CRASH", d.get("exception"), d.get("termination"), d.get("asi"))
n = d.get("faultingThread", 0); im = d["usedImages"]
for f in d["threads"][n]["frames"][:25]: print("CRASH  ", im[f["imageIndex"]].get("name"), f.get("symbol"), f.get("sourceFile"), f.get("sourceLine"))
PY
  done
}
stuck() { # the app is there but does nothing: show what its main thread waits for
  P=$(pgrep -x Yume | head -1 || true); [ -n "$P" ] || { crash; return 0; }
  echo "STUCK"; sample "$P" 2 -mayDie 2>/dev/null | awk '/Thread_/{n++} n>=1 && n<=30' | grep -vE "^ *[0-9]+ start_wqthread" | cut -c1-170 | head -260 | sed 's/^/STUCK /' || true
}
play() { # clip name, more options
  xcrun simctl launch --terminate-running-process "$ID" $APP -demo "$@"
  for i in $(seq 1 90); do sleep 3; grep -q "piece .* lines" "$DOCS/log.txt" && break; [ $i -gt 15 ] && ! alive && break; done
  grep -q "piece .* lines" "$DOCS/log.txt" || stuck
  for i in 1 2 3; do sleep 2; shot "$1$i"; done
  cat "$DOCS/log.txt" | tee "$OUT/$1.txt"
  alive || { echo "The app closed by itself with $1."; crash; BAD=1; }
  grep -qE "piece .*[1-9][0-9]* lines" "$OUT/$1.txt" || { echo "No subtitles were made for $1."; BAD=1; }
}
if [ $PART != tv ]; then
cp "$DOCS/wide.mp4" "$DOCS/wide"; cp "$DOCS/old.mp4" "$DOCS/old"; cp "$DOCS/wide.mp4" "$DOCS/Samurai night"; cp "$DOCS/wide.mp4" "$DOCS/Late nsfw show"; for f in "Samurai night" "Late nsfw show"; do cp "$DOCS/$f" "$DOCS/$f.mp4"; done
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape; sleep 5; shot startwide
clip fast "scale=1280:720" fast.mp4; cp "$W/fast.mp4" "$DOCS/fast"
if [ "$(uname -m)" = arm64 ]; then play wide; play old -landscape; play fast
else # without an ending mpv would play them, and the graphics of an Intel Mac's simulator crash with mpv
  E=.mp4; play wide.mp4; play old.mp4 -landscape; cp "$W/fast.mp4" "$DOCS/fast.mp4"; play fast.mp4; fi
# The buttons at the sides: to the next file of the folder and back.
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -demo bars.mp4 -steps; sleep 9; shot steps; sleep 50; grep -E "^.*(step|now) " "$DOCS/log.txt" | head -12
[ "$(grep -c "step -*1" "$DOCS/log.txt")" = 3 ] && alive || { echo "The side buttons do not work."; BAD=1; }
echo "fast talk: $(grep -c '^[^ ]*   [^r]' "$OUT/fast${E:-}.txt") lines of about 20 sentences"
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -demo "Samurai night${E:-}"; sleep 3; shot theatre
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -demo "Late nsfw show${E:-}"; for i in 1 2 3 4; do sleep 1.5; shot "cheeky$i"; done
# Open and close the player many times: does it ever get stuck?
for n in 1 2 3 4 $([ "$(uname -m)" = arm64 ] && echo 5 6 7 8); do
  xcrun simctl launch --terminate-running-process "$ID" $APP $([ $((n % 2)) = 0 ] && echo -landscape) -demo "old${E:-}"
  for i in $(seq 1 30); do sleep 3; grep -qE "works on|Japanese engine" "$DOCS/log.txt" && break; done # these machines can be very slow
  grep -qE "works on|Japanese engine" "$DOCS/log.txt" && echo "start $n ok" || { echo "start $n STUCK"; stuck; BAD=1; }
done
fi
if [ $PART != files ]; then
# Television: a live stream with somebody talking over music.
mkdir -p "$W/tv"; ffmpeg -loglevel error -y -i "$W/ja.aiff" -f lavfi -i "aevalsrc='0.10*(sin(2*PI*220*t)+sin(2*PI*277*t)+sin(2*PI*330*t))*(0.4+0.6*exp(-5*mod(t,0.5)))':d=20" -filter_complex "[0]apad=whole_dur=20[a];[a][1]amix=2:normalize=0" -ac 2 "$W/show.wav"
(cd "$W/tv" && python3 -m http.server 8123 >/dev/null 2>&1) & WEB=$!
(cd "$W/tv" && exec ffmpeg -loglevel error -re -stream_loop -1 -i ../show.wav -re -loop 1 -framerate 24 -i "$ROOT/desktop/pictures/stage.jpg" -vf scale=1280:720 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 48 -c:a aac -f hls -hls_time 6 -hls_list_size 6 -hls_flags delete_segments live.m3u8) & TV=$!
cat > "$W/ts.py" <<'PY'
import http.server, subprocess, sys
class H(http.server.BaseHTTPRequestHandler): # a raw TS channel, like many IPTV providers have
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.end_headers()
        f = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-re", "-stream_loop", "-1", "-i", sys.argv[1], "-c", "copy", "-f", "mpegts", "-"], stdout=subprocess.PIPE)
        try:
            while d := f.stdout.read(18800): self.wfile.write(d)
        except OSError: pass
        f.kill()
http.server.ThreadingHTTPServer(("127.0.0.1", 8124), H).serve_forever()
PY
ffmpeg -loglevel error -y -loop 1 -framerate 24 -i "$ROOT/desktop/pictures/stage.jpg" -i "$W/show.wav" -vf scale=1280:720 -t 20 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -g 48 -c:a aac "$W/show.mp4"
python3 "$W/ts.py" "$W/show.mp4" & TS=$!
sleep 40
watch() { # name, player, address
  xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player "$2" -link "$3"; sleep "$4"; for i in 1 2 3; do shot "$1-$i"; sleep 3; done; echo "== $1"; cat "$DOCS/log.txt" | tee "$OUT/$1.txt"
  [ "$2" = fast ] || grep -qE "piece .*[1-9][0-9]* lines" "$OUT/$1.txt" || { echo "No subtitles were made for $1."; BAD=1; }
}
watch live-hls auto http://127.0.0.1:8123/live.m3u8 110
watch live-ts auto http://127.0.0.1:8124/live.ts 110
watch live-mpv mpv http://127.0.0.1:8123/live.m3u8 80
watch live-fast fast http://127.0.0.1:8124/live.ts 25
grep -q "open with Apple's player: live" "$OUT/live-hls.txt" && ! grep -q "using mpv" "$OUT/live-hls.txt" || { echo "HLS did not play with Apple's player."; BAD=1; }
grep -q "open with Apple's player: live" "$OUT/live-ts.txt" && ! grep -q "using mpv" "$OUT/live-ts.txt" || { echo "TS did not play with Apple's player."; BAD=1; }
kill $TV $WEB $TS || true
# Channels in a picture format that Apple's player plays as sound only. mpv has to show them, and after a change of channel, too.
(cd "$W"; rm -rf tv2; mkdir tv2; cd tv2; source "$ROOT/tests/channels.sh"); python3 "$ROOT/tests/channels.py" "$W/tv2/tv" 8126 & CH=$!
for c in hevc/live.m3u8 hevc.ts mpeg2.ts interlaced.ts; do
  N=channel-$(echo $c | tr '/.' '--')
  xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player auto -link "http://127.0.0.1:8126/$c"; sleep 45; shot "$N"; echo "== $N"; cat "$DOCS/log.txt"
  V=$(ffmpeg -hide_banner -i "$OUT/$N.png" -vf "crop=iw/3:ih/3,signalstats,metadata=print" -f null - 2>&1 | sed -n 's/.*YAVG=//p' | head -1); echo "light of $N: $V"
  [ "${V%%.*}" -gt 30 ] || { echo "No picture from $N."; BAD=1; }
done
kill $CH || true
fi
if [ $PART != tv ]; then
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player auto -demo wide.mp4; sleep 40; shot apple-file; cat "$DOCS/log.txt"
# YouTube often refuses build machines, so this one is only for information.
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player auto -link 'https://www.youtube.com/watch?v=jNQXAC9IVRw'; sleep 45; shot youtube; echo "== youtube"; cat "$DOCS/log.txt"
# Picture and sound as two files, the way YouTube sends them, in the shape of an old programme.
ffmpeg -loglevel error -y -i "$W/old.mp4" -an -c:v libx264 -g 120 -pix_fmt yuv420p -vf scale=480:360 -movflags +dash+global_sidx+frag_keyframe "$W/pic.mp4"
ffmpeg -loglevel error -y -stream_loop 3 -i "$W/ja.aiff" -t 45 -vn -c:a aac -movflags +dash+global_sidx -frag_duration 10000000 "$W/snd.mp4"
(cd "$W"; source "$ROOT/tests/tube.sh")
python3 "$ROOT/tests/ranges.py" "$W" & RANGES=$!
for how in auto mpv; do
  xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player $how -pair http://127.0.0.1:8125/pic.mp4 http://127.0.0.1:8125/snd.mp4; sleep 70; for i in 1 2; do shot "pair-$how-$i"; sleep 3; done; echo "== pair-$how"; cat "$DOCS/log.txt" | tee "$OUT/pair-$how.txt"
  grep -qE "piece .*[1-9][0-9]* lines" "$OUT/pair-$how.txt" || { echo "No subtitles were made for pair-$how."; BAD=1; }
done
for how in auto mpv; do
  xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player $how -tube http://127.0.0.1:8125/tube.m3u8; sleep 70; for i in 1 2; do shot "tube-$how-$i"; sleep 3; done; echo "== tube-$how"; cat "$DOCS/log.txt" | tee "$OUT/tube-$how.txt"
  grep -qE "piece .*[1-9][0-9]* lines" "$OUT/tube-$how.txt" || { echo "No subtitles were made for tube-$how."; BAD=1; }
done
# Apple's player gives up in the middle of a video: mpv must take over with sound and picture.
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player auto -break-apple -pair http://127.0.0.1:8125/pic.mp4 http://127.0.0.1:8125/snd.mp4; sleep 32; shot change; echo "== change"; cat "$DOCS/log.txt"
L=$(ffmpeg -hide_banner -i "$OUT/change.png" -vf "crop=iw/3:ih/3,signalstats,metadata=print" -f null - 2>&1 | sed -n 's/.*YAVG=//p' | head -1); echo "light after the change: $L"
[ "${L%%.*}" -gt 30 ] || { echo "The screen stays black when mpv takes over."; BAD=1; }
kill $RANGES || true
grep -q "picture 480x360 arrives" "$OUT/tube-auto.txt" && ! grep -q "using mpv" "$OUT/tube-auto.txt" || { echo "The stream for Apple devices did not play with Apple's player."; BAD=1; }
grep -q "picture 480x360 arrives" "$OUT/pair-auto.txt" && ! grep -q "using mpv" "$OUT/pair-auto.txt" || { echo "Separate picture and sound did not play with Apple's player."; BAD=1; }
python3 - "$OUT" <<'PY' || BAD=1
import glob, re, sys
bad = [(f, l) for f in glob.glob(sys.argv[1] + "/*.txt") for l in open(f) for m in [re.search(r"\[([\d.]+)-([\d.]+)\] \S", l)] if m and "raw:" not in l and float(m[2]) - float(m[1]) > 12.5]
for b in bad: print("A line stays too long:", *b)
sys.exit(bool(bad))
PY
crashes() { # what went wrong, if the app closed by itself
  sleep 6; for f in $(ls -t ~/Library/Logs/DiagnosticReports/Yume*.ips 2>/dev/null | head -1); do python3 - "$f" <<'PY'
import json, sys
t = open(sys.argv[1]).read(); d = json.loads(t[t.index("\n"):])
print("CRASH", d.get("exception"), d.get("termination", {}).get("indicator"), d.get("asi"))
h = d["threads"][d.get("faultingThread", 0)]; print("CRASH in", h.get("queue"))
for f in h["frames"][:16]: print("CRASH  ", d["usedImages"][f["imageIndex"]].get("name"), f.get("symbol"), f.get("sourceFile"), f.get("sourceLine"))
PY
  mv "$f" "$OUT/"; done
}
# An old programme inside a widescreen video belongs in the television.
cp "$DOCS/bars.mp4" "$DOCS/bars"
xcrun simctl launch --terminate-running-process "$ID" $APP -landscape -player auto -demo bars.mp4; sleep 45; shot bars-apple; cat "$DOCS/log.txt"; grep -q "black bars: 12" "$DOCS/log.txt" || { echo "The black bars were not found."; BAD=1; }
alive || { echo "The app closed by itself with bars.mp4."; BAD=1; }
fi
exit $BAD
