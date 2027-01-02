#!/usr/bin/env bash
# Builds an unsigned Yume.ipa on a Mac. AltStore, SideStore or Sideloadly sign it with your own Apple ID.
# Needs: Xcode, xcodegen (brew install xcodegen)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); OUT=${OUT:-$ROOT/dist}; W=${WORK:-$ROOT/work}/ios; mkdir -p "$OUT" "$W"
"$ROOT/scripts/japanese.sh"; cd "$ROOT/ios"; xcodegen --quiet
xcodebuild -project Yume.xcodeproj -scheme Yume -configuration Release -destination generic/platform=iOS -derivedDataPath "$W" \
  -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
rm -rf "$W/ipa"; mkdir -p "$W/ipa/Payload"; cp -R "$W/Build/Products/Release-iphoneos/Yume.app" "$W/ipa/Payload/"
rm -f "$OUT/Yume.ipa"; (cd "$W/ipa" && zip -qry "$OUT/Yume.ipa" Payload); ls -la "$OUT/Yume.ipa"
