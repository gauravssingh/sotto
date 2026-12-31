#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$ROOT_DIR/src"
TINYASR_DIR="${TINYASR_DIR:-$(cd "$ROOT_DIR/.." && pwd)/tinyasr}"
LIB_PATH="$TINYASR_DIR/target/release/libtinyasr.a"
INCLUDE_DIR="$TINYASR_DIR/include"
OUT_DIR="$ROOT_DIR/build"
APP_DIR="$OUT_DIR/Sotto.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

if [[ ! -f "$LIB_PATH" ]]; then
  echo "Error: $LIB_PATH not found. Run ./scripts/setup.sh first (or set TINYASR_DIR)." >&2
  exit 1
fi

rm -rf "$OUT_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "Compiling Sotto.app..."
swiftc \
  -O \
  -parse-as-library \
  -swift-version 5 \
  -I "$INCLUDE_DIR" \
  -Xcc "-I$INCLUDE_DIR" \
  -import-objc-header "$SRC_DIR/BridgingHeader.h" \
  "$SRC_DIR/DesignTokens.swift" \
  "$SRC_DIR/TinyASREngine.swift" \
  "$SRC_DIR/TextPostProcessor.swift" \
  "$SRC_DIR/HistoryStore.swift" \
  "$SRC_DIR/AudioCapture.swift" \
  "$SRC_DIR/HotkeyManager.swift" \
  "$SRC_DIR/DictationHUD.swift" \
  "$SRC_DIR/AppState.swift" \
  "$SRC_DIR/HistorySidebarView.swift" \
  "$SRC_DIR/SettingsView.swift" \
  "$SRC_DIR/ContentView.swift" \
  "$SRC_DIR/main.swift" \
  "$LIB_PATH" \
  -framework AppKit \
  -framework SwiftUI \
  -framework AVFoundation \
  -framework CoreAudio \
  -framework ServiceManagement \
  -framework UniformTypeIdentifiers \
  -framework Accelerate \
  -framework Carbon \
  -framework ApplicationServices \
  -o "$MACOS_DIR/Sotto"

cp "$SRC_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -f "$SRC_DIR/AppIcon.icns" ]]; then
  cp "$SRC_DIR/AppIcon.icns" "$RES_DIR/AppIcon.icns"
fi

SIGN_ID="${SOTTO_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
  if security find-identity -p codesigning 2>/dev/null | grep -q '"Sotto Local Dev"'; then
    SIGN_ID="Sotto Local Dev"
  else
    SIGN_ID="-"
  fi
fi

if [[ "$SIGN_ID" == "-" ]]; then
  echo "Ad-hoc signing Sotto.app (run ./scripts/setup_signing.sh for a stable local identity)..."
  codesign --force --deep --sign - "$APP_DIR"
else
  echo "Signing Sotto.app with identity '$SIGN_ID'..."
  codesign --force --deep --sign "$SIGN_ID" "$APP_DIR"
fi

echo "Compiling sotto-cli..."
swiftc \
  -O \
  -parse-as-library \
  -swift-version 5 \
  -I "$INCLUDE_DIR" \
  -Xcc "-I$INCLUDE_DIR" \
  -import-objc-header "$SRC_DIR/BridgingHeader.h" \
  "$SRC_DIR/TinyASREngine.swift" \
  "$SRC_DIR/AudioCapture.swift" \
  "$SRC_DIR/cli-main.swift" \
  "$LIB_PATH" \
  -framework AVFoundation \
  -framework CoreAudio \
  -framework Accelerate \
  -o "$OUT_DIR/sotto-cli"

echo "Done!"
echo "  App: $APP_DIR"
echo "  CLI: $OUT_DIR/sotto-cli"
