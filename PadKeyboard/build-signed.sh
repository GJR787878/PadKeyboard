#!/bin/bash
# Build PadKeyboard via Xcode and re-sign with a stable self-signed identity so
# the Accessibility grant PERSISTS across rebuilds. Run on macOS (works over SSH).
#
#   ./PadKeyboard/build-signed.sh && open build/Build/Products/Debug/PadKeyboard.app
#
# One-time signing setup lives in setup-signing.sh (creates the identity).
set -euo pipefail
cd "$(dirname "$0")"   # PadKeyboard/ (dir with the .xcodeproj)

IDENTITY="PadKeyboard Self-Signed"
KC="$HOME/Library/Keychains/padkeyboard.keychain-db"
DD="$PWD/build"

echo "[1/3] xcodebuild..."
xcodebuild -scheme PadKeyboard -configuration Debug -derivedDataPath "$DD" build >/dev/null

APP="$DD/Build/Products/Debug/PadKeyboard.app"

echo "[2/3] code signing..."
if [ -f "$KC" ] && security find-identity "$KC" 2>/dev/null | grep -q "$IDENTITY"; then
    security unlock-keychain -p padkeyboard "$KC" 2>/dev/null || true
    codesign --force --deep --sign "$IDENTITY" --keychain "$KC" "$APP"
    echo "  signed with stable identity: $IDENTITY"
else
    codesign --force --deep --sign - "$APP"
    echo "  stable identity not found -> ad-hoc (grant resets each build)."
    echo "  run ./PadKeyboard/setup-signing.sh once to make the grant persist."
fi

echo "[3/3] done: $APP"
