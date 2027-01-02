#!/usr/bin/env bash
# Runs the web server of the iPhone app on this Mac, with picture and sound as two files, the way YouTube sends them.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); W=${WORK:-$ROOT/work}/server-check; mkdir -p "$W"; cd "$W"
ffmpeg -loglevel error -y -f lavfi -i testsrc2=s=480x360:r=25 -t 40 -c:v libx264 -g 125 -pix_fmt yuv420p -an -movflags +dash+global_sidx+frag_keyframe pic.mp4
ffmpeg -loglevel error -y -f lavfi -i sine=440 -t 40 -c:a aac -vn -movflags +dash+global_sidx -frag_duration 10000000 snd.mp4
source "$ROOT/scripts/tube.sh"
python3 "$ROOT/scripts/ranges.py" . &
source "$ROOT/scripts/channels.sh"
python3 "$ROOT/scripts/channels.py" tv 8126 &
trap 'kill %1 %2' EXIT; sleep 2
mkdir -p src; cp "$ROOT/scripts/check-server.swift" src/main.swift; cp "$ROOT"/ios/Yume/{LocalServer,Dash,Manifest,Track,Relay}.swift src/
swiftc -O -target "$(uname -m)-apple-macos15.0" src/*.swift -o server
./server http://127.0.0.1:8125/pic.mp4 http://127.0.0.1:8125/snd.mp4 http://127.0.0.1:8125/tube.m3u8
