#!/bin/bash
# Build PadKeyboard and install it to /Applications, signed with the stable
# identity from tools/setup-signing.sh — the same identity CI uses, so a locally
# installed build and a downloaded release are the same application to macOS and
# the Accessibility grant carries over between them.
#
# Falls back to ad-hoc if the identity is missing, and says so, because a silent
# fallback is how you discover months later that the grant keeps resetting.
set -euo pipefail
cd "$(dirname "$0")/.."

KC="$HOME/Library/Keychains/padkeyboard.keychain-db"
NAME="PadKeyboard Self-Signed"
IDENTITY="-"
EXTRA=()

if security find-identity "$KC" 2>/dev/null | grep -qF "$NAME"; then
  security unlock-keychain -p padkeyboard "$KC"
  IDENTITY="$NAME"
  EXTRA=("OTHER_CODE_SIGN_FLAGS=--keychain $KC")
  echo "Signing as: $NAME"
else
  echo "WARNING: no stable identity — signing ad-hoc, the Accessibility grant will reset."
  echo "         run tools/setup-signing.sh once to fix that."
fi

rm -rf build
xcodebuild -project PadKeyboard/PadKeyboard.xcodeproj \
           -scheme PadKeyboard -configuration Release \
           -derivedDataPath build \
           CODE_SIGN_IDENTITY="$IDENTITY" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
           ${EXTRA[@]+"${EXTRA[@]}"} build | tail -3

APP=build/Build/Products/Release/PadKeyboard.app
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E 'Authority|Signature|Identifier=' || true

osascript -e 'tell application "PadKeyboard" to quit' 2>/dev/null || true
pkill -x PadKeyboard 2>/dev/null || true
sleep 1
rm -rf /Applications/PadKeyboard.app
cp -R "$APP" /Applications/PadKeyboard.app
open /Applications/PadKeyboard.app
echo "Installed and launched /Applications/PadKeyboard.app"
