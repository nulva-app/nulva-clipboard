#!/bin/zsh
# Usage: ./scripts/check_min_macos.sh "<path>/Nulva Clipboard.app"
#
# Compares the macOS version written into the program with LSMinimumSystemVersion in Info.plist.
# Without -target, swiftc builds for its own default system. That can be newer than any released
# macOS, and then the app does not open although Info.plist promises macOS 14.
set -euo pipefail

[[ $# -eq 1 && -d "$1" ]] || { echo "Usage: $0 <path to .app>" >&2; exit 2; }
APP="$1"
PLIST="$APP/Contents/Info.plist"
WANT="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
PROGRAM="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")"

for ARCH in $(lipo -archs "$PROGRAM"); do
  GOT="$(vtool -arch "$ARCH" -show-build "$PROGRAM" | awk '$1 == "minos" { print $2; exit }')"
  if [[ -z "$GOT" || "$GOT" != "$WANT" ]]; then
    echo "Error: the $ARCH program needs macOS '${GOT:-unknown}', but Info.plist promises macOS '$WANT'." >&2
    exit 1
  fi
  echo "    $ARCH: macOS $GOT or newer, same as Info.plist"
done
