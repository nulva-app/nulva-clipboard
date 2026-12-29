# Building Nulva Clipboard from Source

Nulva Clipboard is a pure Swift (AppKit + SwiftUI) macOS application with zero external packages. You can compile, sign, and test it directly from the terminal using Apple's Command Line Tools.

## Requirements

- **macOS:** 14.0 Sonoma or newer (Apple Silicon or Intel)
- **Toolchain:** Xcode Command Line Tools (`swiftc`, `plutil`, `codesign`)
  ```zsh
  xcode-select --install
  ```

## Quick Build & Test

Run the bundled build script from the repository root:

```zsh
./scripts/build.sh
```

What `scripts/build.sh` does:
1. Lints `Resources/Info.plist` and `Resources/{en,ru}.lproj/InfoPlist.strings` via `plutil`.
2. Generates `Resources/AppIcon.icns` via `scripts/make_icon.swift`.
3. Compiles all Swift sources under `Sources/` with `-O -swift-version 5` into `Nulva Clipboard.app` (`CFBundleIdentifier = com.getnulva.clipboard`) for the macOS version in `LSMinimumSystemVersion`, and checks that the program really asks for that version (`scripts/check_min_macos.sh`).
4. Signs the binary and bundle with `--options runtime` (Hardened Runtime).
5. Compiles and runs `Tests/RunTests.swift` inside an isolated temporary directory in `/tmp` (never touching your live system clipboard).

## Local Code Signing Without Apple Developer ID (Keeping Permissions Across Rebuilds)

If you sign with ad-hoc signing (`codesign --sign -`), every rebuild gets a different CDHash, causing macOS to **reset Accessibility and Paste from Other Apps permissions** after each build.

To avoid permission resets during local development or private builds, create a one-time persistent self-signed certificate in your local Keychain:

1. Open **Keychain Access**.
2. Choose **Keychain Access → Certificate Assistant → Create a Certificate…**
3. Set:
   - **Name:** `Nulva Clipboard Local Sign`
   - **Identity Type:** `Self Signed Root`
   - **Certificate Type:** `Code Signing`
4. Create the certificate in your `login` keychain.

`scripts/build.sh` automatically detects any code-signing identity matching `Nulva Clipboard`, `ClipHistory Local Sign`, or `Apple Development` and uses it instead of ad-hoc `-`.

> Never export or commit private signing certificates or `.p12` files into git.

## Compiling & Running Tests Only (Without Modifying the `.app` Bundle)

To verify compilation and tests in an isolated `/tmp` directory without touching any app bundle in the workspace. Keep `-target`: without it `swiftc` builds for its own default system, and the app may not open on your macOS.

```zsh
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Verify full app compilation
swiftc -target "$(uname -m)-apple-macosx14.0" -O -swift-version 5 -module-cache-path "$TMP_DIR/cache" \
  -framework AppKit -framework SwiftUI -framework Carbon \
  -framework ApplicationServices -framework ServiceManagement \
  -framework Security -framework ImageIO -framework UniformTypeIdentifiers \
  -framework Vision \
  Sources/Localization.swift Sources/SecurityCrypto.swift Sources/PrivacyFilter.swift \
  Sources/TextSearch.swift Sources/URLSanitizer.swift Sources/TextTransformer.swift \
  Sources/PasteQueue.swift Sources/LocalOCRService.swift Sources/Models.swift \
  Sources/ClipboardStore.swift Sources/HotKeyManager.swift Sources/PasteService.swift \
  Sources/PopupPanel.swift Sources/PopupView.swift Sources/OnboardingWindow.swift \
  Sources/AppDelegate.swift \
  -o "$TMP_DIR/NulvaClipboard"

# 2. Build and run isolated regression tests
swiftc -target "$(uname -m)-apple-macosx14.0" -O -swift-version 5 -module-cache-path "$TMP_DIR/cache" \
  -framework AppKit -framework SwiftUI -framework Carbon \
  -framework ApplicationServices -framework ServiceManagement \
  -framework Security -framework ImageIO -framework UniformTypeIdentifiers \
  -framework Vision \
  Sources/Localization.swift Sources/SecurityCrypto.swift Sources/PrivacyFilter.swift \
  Sources/TextSearch.swift Sources/URLSanitizer.swift Sources/TextTransformer.swift \
  Sources/PasteQueue.swift Sources/LocalOCRService.swift Sources/Models.swift \
  Sources/ClipboardStore.swift Sources/PasteService.swift Sources/PopupPanel.swift \
  Tests/RunTests.swift \
  -o "$TMP_DIR/nulva_clipboard_tests"

"$TMP_DIR/nulva_clipboard_tests"
```

## One-Time Keychain Key Migration (Legacy Private Builds Only)

If you are upgrading an existing private pre-beta installation whose encryption key was stored under a custom legacy Keychain service name, launch the new `Nulva Clipboard.app` **once** with `NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE` set:

```zsh
NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE="<old-service-id>" \
  open --env NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE "/Applications/Nulva Clipboard.app"
```

On first launch:
1. Nulva Clipboard reads the existing 256-bit key from `<old-service-id>` (`account = master-key-v1`).
2. It saves the key under `com.getnulva.clipboard.encryption` (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
3. Only after saving succeeds (`errSecSuccess` or `errSecDuplicateItem`), it removes the legacy Keychain entry. If saving fails, the legacy entry is left untouched so encrypted history under `~/Library/Application Support/ClipHistory/` is never lost.
4. All subsequent launches work normally without the environment variable.
