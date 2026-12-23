#!/bin/bash
# Usage: ./build.sh install | test | record [2] | micbench | uninstall
set -euo pipefail
cd "$(dirname "$0")"
IDENTITY="${IDENTITY:-Developer ID Application}"
DEST="$HOME/Library/Input Methods/YappSpike.app"
EXE="$DEST/Contents/MacOS/YappSpike"
mkdir -p build
swiftc ctl.swift -o build/ctl

case "${1:-}" in
install)
  APP=build/YappSpike.app
  rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
  mkdir -p "$APP/Contents/Resources"
  cp IME-Info.plist "$APP/Contents/Info.plist"
  sips -s format tiff -z 32 32 /System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericApplicationIcon.icns --out "$APP/Contents/Resources/icon.tiff" >/dev/null
  swift build -c release
  cp .build/release/YappSpike "$APP/Contents/MacOS/"
  mkdir "$APP/Contents/Frameworks"
  cp -R .build/release/CTranscribe.framework "$APP/Contents/Frameworks/"
  install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/YappSpike"
  codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/Frameworks/CTranscribe.framework"
  codesign --force --options runtime --entitlements IME.entitlements --sign "$IDENTITY" "$APP"
  pkill -f "$EXE" || true
  rm -rf "$DEST"; mkdir -p "$(dirname "$DEST")"; cp -R "$APP" "$DEST"
  build/ctl install "$DEST"
  open "$DEST" --args --enable # macOS may ask the user to approve
  sleep 3
  build/ctl on
  ;;
test)
  APP=build/YappSpikeClient.app
  rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
  swiftc -swift-version 5 -parse-as-library TestClient.swift -o "$APP/Contents/MacOS/YappSpikeClient"
  plutil -create xml1 "$APP/Contents/Info.plist"
  plutil -insert CFBundleIdentifier -string com.chaninlaw.YappSpikeClient "$APP/Contents/Info.plist"
  plutil -insert CFBundleExecutable -string YappSpikeClient "$APP/Contents/Info.plist"
  plutil -insert CFBundlePackageType -string APPL "$APP/Contents/Info.plist"
  codesign --force --sign - "$APP"
  rm -f build/test.out
  open -W -n --stdout "$PWD/build/test.out" --stderr "$PWD/build/test.out" "$APP" || true
  cat build/test.out
  ;;
record)
  APP=build/YappRecorder.app
  rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  swiftc -swift-version 5 -parse-as-library Recorder.swift -o "$APP/Contents/MacOS/YappRecorder"
  SUFFIX="${2:+-$2}" # "record 2" uses sentences-2.txt and saves to <microphone>-2
  cp "sentences$SUFFIX.txt" "$APP/Contents/Resources/sentences.txt"
  P="$APP/Contents/Info.plist"
  plutil -create xml1 "$P"
  plutil -insert CFBundleIdentifier -string com.chaninlaw.YappRecorder "$P"
  plutil -insert YappRecordingSuffix -string "$SUFFIX" "$P"
  plutil -insert CFBundleExecutable -string YappRecorder "$P"
  plutil -insert CFBundleName -string "Yapp Recorder" "$P"
  plutil -insert CFBundlePackageType -string APPL "$P"
  plutil -insert LSMinimumSystemVersion -string 26.0 "$P"
  plutil -insert NSMicrophoneUsageDescription -string "Records the test sentences. Files stay on this Mac." "$P"
  codesign --force --options runtime --entitlements IME.entitlements --sign "$IDENTITY" "$APP"
  open "$APP"
  ;;
micbench)
  APP=build/MicBench.app
  rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
  swiftc -swift-version 5 -parse-as-library MicBench.swift Microphone.swift -o "$APP/Contents/MacOS/MicBench"
  P="$APP/Contents/Info.plist"
  plutil -create xml1 "$P"
  plutil -insert CFBundleIdentifier -string com.chaninlaw.YappRecorder "$P"
  plutil -insert CFBundleExecutable -string MicBench "$P"
  plutil -insert CFBundlePackageType -string APPL "$P"
  plutil -insert LSUIElement -bool true "$P"
  plutil -insert NSMicrophoneUsageDescription -string "Times how fast the microphone opens. Audio is discarded." "$P"
  codesign --force --options runtime --entitlements IME.entitlements --sign "$IDENTITY" "$APP"
  rm -f build/micbench.out
  open -g -n --stdout "$PWD/build/micbench.out" --stderr "$PWD/build/micbench.out" "$APP"
  ;;
uninstall)
  build/ctl off
  pkill -f "$EXE" || true
  rm -rf "$DEST"
  ;;
*) sed -n 2p "$0"; exit 2 ;;
esac
