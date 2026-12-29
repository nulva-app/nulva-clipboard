#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
REPO_ROOT="${SCRIPT_DIR:h}"
cd "$REPO_ROOT"

APP_NAME="Nulva Clipboard.app"
APP_PATH=""
VOLUME_NAME="Nulva Clipboard"
EXPECTED_BUNDLE_ID="com.getnulva.clipboard"
PLIST_PATH="Resources/Info.plist"
BG_TIFF="Resources/dmg-background.tiff"
VOL_ICON="Resources/AppIcon.icns"

VERSION_ARG=""
OUT_DIR="dist"
REBUILD=0
SKIP_FINDER_LAYOUT=0
LAYOUT_FROM=""

usage() {
  cat <<'EOF'
Usage: ./scripts/build_dmg.sh [options]

Options:
  --version <ver>       Release version (default: CFBundleShortVersionString from Resources/Info.plist).
                        Versions < 1.0.0 receive a "-beta" filename suffix automatically unless a suffix is already present.
  --app-path <path>     Path to built "Nulva Clipboard.app" (default: ./Nulva Clipboard.app, built first if it is missing).
  --out-dir <dir>       Output directory for .dmg and .sha256 (default: dist).
  --rebuild             Force running ./scripts/build.sh to build a fresh Nulva Clipboard.app.
  --no-finder-layout    Skip Finder AppleScript styling (headless/CI fallback).
  --layout-from <dmg>   Take the window layout from an earlier release image instead of asking Finder.
  -h, --help            Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      [[ $# -ge 2 ]] || { echo "Error: --version requires a value" >&2; exit 2; }
      VERSION_ARG="$2"
      shift 2
      ;;
    --version=*)
      VERSION_ARG="${1#--version=}"
      shift
      ;;
    --app-path)
      [[ $# -ge 2 ]] || { echo "Error: --app-path requires a value" >&2; exit 2; }
      APP_PATH="$2"
      shift 2
      ;;
    --app-path=*)
      APP_PATH="${1#--app-path=}"
      shift
      ;;
    --out-dir)
      [[ $# -ge 2 ]] || { echo "Error: --out-dir requires a value" >&2; exit 2; }
      OUT_DIR="$2"
      shift 2
      ;;
    --out-dir=*)
      OUT_DIR="${1#--out-dir=}"
      shift
      ;;
    --rebuild)
      REBUILD=1
      shift
      ;;
    --no-finder-layout)
      SKIP_FINDER_LAYOUT=1
      shift
      ;;
    --layout-from)
      [[ $# -ge 2 && -f "$2" ]] || { echo "Error: --layout-from requires an existing .dmg" >&2; exit 2; }
      LAYOUT_FROM="${2:A}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

[[ -f "$PLIST_PATH" ]] || { echo "Error: $PLIST_PATH not found" >&2; exit 1; }

PLIST_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST_PATH")"
if [[ -z "$VERSION_ARG" ]]; then
  RAW_VERSION="$PLIST_SHORT_VERSION"
else
  RAW_VERSION="$VERSION_ARG"
fi

if [[ ! "$RAW_VERSION" =~ '^[0-9]+(\.[0-9]+){1,2}(-[0-9A-Za-z.-]+)?$' ]]; then
  echo "Error: invalid version format '$RAW_VERSION' (expected e.g. 0.9.0 or 0.9.0-beta)" >&2
  exit 1
fi

BASE_VERSION="${RAW_VERSION%%-*}"
MAJOR_VERSION="${BASE_VERSION%%.*}"

if [[ "$RAW_VERSION" == *-* ]]; then
  DMG_VERSION="$RAW_VERSION"
elif (( MAJOR_VERSION < 1 )); then
  DMG_VERSION="${RAW_VERSION}-beta"
else
  DMG_VERSION="$RAW_VERSION"
fi

OUT_DIR="${OUT_DIR%/}"
[[ -n "$OUT_DIR" ]] || OUT_DIR="dist"

DMG_FILENAME="Nulva-Clipboard-${DMG_VERSION}.dmg"
DMG_PATH="${OUT_DIR}/${DMG_FILENAME}"
SHA_FILENAME="${DMG_FILENAME}.sha256"
SHA_PATH="${OUT_DIR}/${SHA_FILENAME}"

echo "1/6 Подготовка $APP_NAME..."
if [[ "$REBUILD" -eq 1 ]]; then
  ./scripts/build.sh
  APP_PATH="$REPO_ROOT/$APP_NAME"
elif [[ -n "$APP_PATH" ]]; then
  echo "    Используется указанный пакет: $APP_PATH"
elif [[ -d "$REPO_ROOT/$APP_NAME" ]]; then
  APP_PATH="$REPO_ROOT/$APP_NAME"
  echo "    Используется локальная сборка: $APP_PATH"
else
  ./scripts/build.sh
  APP_PATH="$REPO_ROOT/$APP_NAME"
fi

[[ -d "$APP_PATH" ]] || { echo "Error: $APP_PATH not found" >&2; exit 1; }
APP_PLIST="$APP_PATH/Contents/Info.plist"
[[ -f "$APP_PLIST" ]] || { echo "Error: $APP_PLIST not found" >&2; exit 1; }

echo "2/6 Проверка подписи и метаданных $APP_NAME..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

ACTUAL_BUNDLE_ID="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP_PLIST")"
ACTUAL_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PLIST")"

if [[ "$ACTUAL_BUNDLE_ID" != "$EXPECTED_BUNDLE_ID" ]]; then
  echo "Error: CFBundleIdentifier mismatch: expected '$EXPECTED_BUNDLE_ID', got '$ACTUAL_BUNDLE_ID'" >&2
  exit 1
fi

if [[ ! "$ACTUAL_SHORT_VERSION" =~ '^[0-9]+(\.[0-9]+){1,2}$' ]]; then
  echo "Error: CFBundleShortVersionString must be strictly numeric, got '$ACTUAL_SHORT_VERSION'" >&2
  exit 1
fi

if [[ "$ACTUAL_SHORT_VERSION" != "$BASE_VERSION" ]]; then
  echo "Error: CFBundleShortVersionString mismatch: expected '$BASE_VERSION', got '$ACTUAL_SHORT_VERSION'" >&2
  exit 1
fi

echo "    CFBundleIdentifier = $ACTUAL_BUNDLE_ID"
echo "    CFBundleShortVersionString = $ACTUAL_SHORT_VERSION"
"$SCRIPT_DIR/check_min_macos.sh" "$APP_PATH"

WORK_DIR="$(mktemp -d /tmp/nulva-clipboard-dmg.XXXXXX)"
MOUNT_POINT=""
cleanup() {
  if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
    hdiutil detach "$MOUNT_POINT" -quiet 2>/dev/null || hdiutil detach "$MOUNT_POINT" -force -quiet 2>/dev/null || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

if [[ ! -f "$BG_TIFF" ]]; then
  echo "    Генерация Retina-фона DMG..."
  swift "$SCRIPT_DIR/generate_dmg_bg.swift" "$WORK_DIR/bg1x.png" "$WORK_DIR/bg2x.png"
  sips -s dpiWidth 72 -s dpiHeight 72 "$WORK_DIR/bg1x.png" >/dev/null
  sips -s dpiWidth 144 -s dpiHeight 144 "$WORK_DIR/bg2x.png" >/dev/null
  tiffutil -cathidpicheck "$WORK_DIR/bg1x.png" "$WORK_DIR/bg2x.png" -out "$BG_TIFF"
fi

echo "3/6 Подготовка чистой staging-папки и Retina-оформления..."
STAGING_DIR="$WORK_DIR/staging"
mkdir -p "$STAGING_DIR/.background"
ditto "$APP_PATH" "$STAGING_DIR/$APP_NAME"
ln -s /Applications "$STAGING_DIR/Applications"
cp "$BG_TIFF" "$STAGING_DIR/.background/background.tiff"

RW_DMG="$WORK_DIR/rw.dmg"
echo "4/6 Создание временного UDRW-образа и настройка окна Finder (660x400 Retina)..."
if [[ -n "$LAYOUT_FROM" ]]; then
  # The same volume keeps the saved window: its background picture is found by file number, not only by name.
  hdiutil convert "$LAYOUT_FROM" -format UDRW -o "$RW_DMG" >/dev/null
  APP_MB="$(du -sm "$APP_PATH" | awk '{print $1}')"
  hdiutil resize -size "$(( APP_MB * 2 + 12 ))m" "$RW_DMG"
else
  hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGING_DIR" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -ov \
    "$RW_DMG" >/dev/null
fi

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_POINT="$(printf '%s\n' "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"
[[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]] || { echo "Error: failed to mount UDRW image" >&2; exit 1; }

if [[ -n "$LAYOUT_FROM" ]]; then
  ditto "$APP_PATH" "$MOUNT_POINT/$APP_NAME"
  # A file left over from the earlier version would break the signature, so this check is enough.
  codesign --verify --deep --strict "$MOUNT_POINT/$APP_NAME"
  cmp "$BG_TIFF" "$MOUNT_POINT/.background/background.tiff"
  echo "    Оформление окна взято из $(basename "$LAYOUT_FROM")."
elif [[ "$SKIP_FINDER_LAYOUT" -eq 0 ]]; then
  BG_FILE_POSIX="$MOUNT_POINT/.background/background.tiff"
  if osascript <<EOF
tell application "Finder"
  tell folder (POSIX file "$MOUNT_POINT" as alias)
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {180, 140, 840, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set background picture of viewOptions to (POSIX file "$BG_FILE_POSIX" as alias)
    set position of item "$APP_NAME" of container window to {175, 198}
    set position of item "Applications" of container window to {485, 198}
    update without registering applications
    delay 2
    close
    delay 1
  end tell
end tell
EOF
  then
    sleep 2
    echo "    Оформление окна Finder (.DS_Store) применено успешно."
  else
    echo "    [WARN] Не удалось применить AppleScript-оформление Finder (headless-сессия); продолжаем с базовым layout." >&2
  fi
fi

# NOTE: Copy .VolumeIcon.icns AFTER Finder closes the window — macOS Finder can purge
# a pre-existing .VolumeIcon.icns during `update without registering applications`.
if [[ -f "$VOL_ICON" ]]; then
  cp "$VOL_ICON" "$MOUNT_POINT/.VolumeIcon.icns"
  [[ -f "$MOUNT_POINT/.VolumeIcon.icns" ]] || { echo "Error: failed to copy .VolumeIcon.icns onto mounted volume" >&2; exit 1; }
  chflags hidden "$MOUNT_POINT/.VolumeIcon.icns" 2>/dev/null || true
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$MOUNT_POINT" 2>/dev/null || true
  fi
fi

chflags hidden "$MOUNT_POINT/.background" "$MOUNT_POINT/.background/background.tiff" 2>/dev/null || true

# Clean Spotlight/fsevents noise from writable volume before compressing
rm -rf "$MOUNT_POINT/.fseventsd" "$MOUNT_POINT/.Trashes" 2>/dev/null || true
sync
hdiutil detach "$MOUNT_POINT" -quiet
MOUNT_POINT=""

mkdir -p "$OUT_DIR"
rm -f "$DMG_PATH" "$SHA_PATH"

echo "5/6 Конвертация в сжатый UDZO DMG: $DMG_PATH..."
hdiutil convert "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  -o "$DMG_PATH" >/dev/null

echo "6/6 Расчёт и проверка SHA-256 и целостности DMG..."
(
  cd "$OUT_DIR"
  shasum -a 256 "$DMG_FILENAME" > "$SHA_FILENAME"
  shasum -a 256 -c "$SHA_FILENAME"
)

hdiutil verify "$DMG_PATH"

if [[ -f "$VOL_ICON" ]]; then
  VERIFY_ATTACH="$(hdiutil attach -readonly -nobrowse -noverify "$DMG_PATH")"
  VERIFY_MP="$(printf '%s\n' "$VERIFY_ATTACH" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"
  if [[ -z "$VERIFY_MP" || ! -f "$VERIFY_MP/.VolumeIcon.icns" ]]; then
    [[ -n "$VERIFY_MP" ]] && hdiutil detach "$VERIFY_MP" -quiet 2>/dev/null || true
    echo "Error: final DMG is missing .VolumeIcon.icns" >&2
    exit 1
  fi
  if [[ "$SKIP_FINDER_LAYOUT" -eq 0 && ! -f "$VERIFY_MP/.DS_Store" ]]; then
    hdiutil detach "$VERIFY_MP" -quiet 2>/dev/null || true
    echo "Error: final DMG is missing .DS_Store Finder layout" >&2
    exit 1
  fi
  if ! "$SCRIPT_DIR/check_min_macos.sh" "$VERIFY_MP/$APP_NAME" \
    || ! codesign --verify --deep --strict "$VERIFY_MP/$APP_NAME"; then
    hdiutil detach "$VERIFY_MP" -quiet 2>/dev/null || true
    echo "Error: the app inside the final DMG did not pass the checks" >&2
    exit 1
  fi
  hdiutil detach "$VERIFY_MP" -quiet
  echo "    .VolumeIcon.icns и .DS_Store подтверждены в готовом DMG."
fi

DMG_SIZE="$(du -h "$DMG_PATH" | awk '{print $1}')"
DMG_SHA256="$(awk '{print $1}' "$SHA_PATH")"

echo "DMG:    $DMG_PATH ($DMG_SIZE)"
echo "SHA256: $DMG_SHA256"
echo "SUM:    $SHA_PATH"
echo "DMG_BUILD_OK"
