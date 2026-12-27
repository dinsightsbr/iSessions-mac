#!/usr/bin/env bash
# Generates Resources/AppIcon.icns from a 1024 px PNG of the iSessions mark.
# Usage: scripts/make-icon.sh <1024 px PNG>
set -euo pipefail

PNG="${1:-}"
[[ -n "$PNG" ]] || { echo "uso: scripts/make-icon.sh <PNG de 1024 px>" >&2; exit 64; }
[[ -f "$PNG" ]] || { echo "PNG não encontrado: $PNG" >&2; exit 1; }
# Made absolute before the cd below, so a relative path works from any folder.
PNG="$(cd "$(dirname "$PNG")" && pwd)/$(basename "$PNG")"
cd "$(dirname "$0")/.."

SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$PNG" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z "$((s * 2))" "$((s * 2))" "$PNG" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
rm -rf "$(dirname "$SET")"
echo "✔ Resources/AppIcon.icns"
