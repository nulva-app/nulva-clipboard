#!/bin/zsh
set -euo pipefail

APP_BUNDLE="Nulva Clipboard.app"
EXECUTABLE_NAME="NulvaClipboard"
TMP_BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_BUILD_DIR"' EXIT

BUILD_CACHE="$TMP_BUILD_DIR/module-cache"
mkdir -p "$BUILD_CACHE"
mkdir -p Resources

# The oldest macOS the app is built for is written once, in Info.plist.
MIN_MACOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
TARGET="$(uname -m)-apple-macosx${MIN_MACOS}"

echo "1/5 Проверка манифеста и локализаций..."
plutil -lint Resources/Info.plist
plutil -lint Resources/ru.lproj/InfoPlist.strings
plutil -lint Resources/en.lproj/InfoPlist.strings

echo "2/5 Генерация иконки..."
swiftc -target "$TARGET" -swift-version 5 -module-cache-path "$BUILD_CACHE" \
  scripts/make_icon.swift -o "$TMP_BUILD_DIR/make_clip_icon"
"$TMP_BUILD_DIR/make_clip_icon" Resources/AppIcon.icns

echo "3/5 Сборка $APP_BUNDLE (CFBundleIdentifier: com.getnulva.clipboard)..."
rm -rf "$APP_BUNDLE" "ClipHistory.app" "Буфер обмена.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources/ru.lproj"
mkdir -p "$APP_BUNDLE/Contents/Resources/en.lproj"

cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp Resources/ru.lproj/InfoPlist.strings "$APP_BUNDLE/Contents/Resources/ru.lproj/InfoPlist.strings"
cp Resources/en.lproj/InfoPlist.strings "$APP_BUNDLE/Contents/Resources/en.lproj/InfoPlist.strings"

swiftc -target "$TARGET" -O -swift-version 5 -module-cache-path "$BUILD_CACHE" \
  -framework AppKit \
  -framework SwiftUI \
  -framework Carbon \
  -framework ApplicationServices \
  -framework ServiceManagement \
  -framework Security \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -framework Vision \
  Sources/Localization.swift \
  Sources/SecurityCrypto.swift \
  Sources/PrivacyFilter.swift \
  Sources/TextSearch.swift \
  Sources/URLSanitizer.swift \
  Sources/TextTransformer.swift \
  Sources/PasteQueue.swift \
  Sources/LocalOCRService.swift \
  Sources/Models.swift \
  Sources/ClipboardStore.swift \
  Sources/HotKeyManager.swift \
  Sources/PasteService.swift \
  Sources/PopupPanel.swift \
  Sources/PopupView.swift \
  Sources/OnboardingWindow.swift \
  Sources/AppDelegate.swift \
  -o "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
./scripts/check_min_macos.sh "$APP_BUNDLE"

echo "4/5 Подпись приложения (Hardened Runtime)..."
SIGN_ID="-"
if command -v security >/dev/null 2>&1; then
  FOUND_CERT="$(security find-identity -v -p codesigning 2>/dev/null | grep -E 'Nulva Clipboard|ClipHistory Local Sign|Apple Development' | head -n 1 | sed -E 's/.*"([^"]+)".*/\1/' || true)"
  if [[ -n "$FOUND_CERT" ]]; then
    SIGN_ID="$FOUND_CERT"
  fi
fi

codesign --force --options runtime --sign "$SIGN_ID" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
codesign --force --options runtime --sign "$SIGN_ID" "$APP_BUNDLE"
codesign --verify --strict --verbose=2 "$APP_BUNDLE"

echo "5/5 Запуск расширенных и стресс-тестов (изолированно в /tmp)..."
swiftc -target "$TARGET" -O -swift-version 5 -module-cache-path "$BUILD_CACHE" \
  -framework AppKit \
  -framework SwiftUI \
  -framework Carbon \
  -framework ApplicationServices \
  -framework ServiceManagement \
  -framework Security \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -framework Vision \
  Sources/Localization.swift \
  Sources/SecurityCrypto.swift \
  Sources/PrivacyFilter.swift \
  Sources/TextSearch.swift \
  Sources/URLSanitizer.swift \
  Sources/TextTransformer.swift \
  Sources/PasteQueue.swift \
  Sources/LocalOCRService.swift \
  Sources/Models.swift \
  Sources/ClipboardStore.swift \
  Sources/PasteService.swift \
  Sources/PopupPanel.swift \
  Tests/RunTests.swift \
  -o "$TMP_BUILD_DIR/nulva_clipboard_tests"

"$TMP_BUILD_DIR/nulva_clipboard_tests"

echo "BUILD_AND_TESTS_OK"
