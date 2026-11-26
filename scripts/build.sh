#!/bin/bash
# Builds build/Tessera.app.  Usage: scripts/build.sh [run]
# Set SIGN_ID to a code-signing identity to keep the Accessibility grant across
# rebuilds; the default ad-hoc signature changes with every build.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/Tessera.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Tessera "$APP/Contents/MacOS/Tessera"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign "${SIGN_ID:--}" "$APP"
echo "Built $APP"

if [[ "${1:-}" == "run" ]]; then
    pkill -x Tessera 2>/dev/null || true
    open "$APP"
fi
