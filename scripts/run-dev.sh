#!/usr/bin/env bash
# Runs the app straight from SwiftPM (debug). Notifications and "abrir ao iniciar sessão"
# only work from the .app bundle (scripts/build-app.sh); everything else works here.
set -euo pipefail
cd "$(dirname "$0")/.."
swift run iSessions
