#!/usr/bin/env bash
# Builds the SwiftPM executable and wraps it in build/iSessions.app (menu-bar app, no Dock icon).
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/iSessions.app"

echo "▶ swift build -c $CONFIG"
swift build -c "$CONFIG"

BIN=".build/$CONFIG/iSessions"
if [[ ! -x "$BIN" ]]; then
  echo "binário não encontrado em $BIN" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/iSessions"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# The icon Finder and the notifications show (scripts/make-icon.sh generates it).
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signature over the whole bundle. Its identity changes with every build, so macOS may treat
# a new one as a different app and forget the notifications and "Abrir ao iniciar sessão" choices.
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "aviso: codesign ad-hoc falhou (segue sem assinatura)"
fi

echo
echo "✔ $APP pronto"
echo "  abrir:     open \"$APP\""
echo "  instalar:  rm -rf /Applications/iSessions.app && cp -R \"$APP\" /Applications/"
