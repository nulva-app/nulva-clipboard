# Contributing to Nulva Clipboard

Thank you for your interest in contributing to **Nulva Clipboard** (published by **Plainkit Studio**, MIT licensed).

## Development Requirements

- macOS 14 Sonoma or newer
- Xcode Command Line Tools (`xcode-select --install`) — no Xcode project or third-party package manager required

See [docs/BUILD.md](docs/BUILD.md) for local build and signing instructions.

## Running Tests Safely

Always run the isolated test suite before opening a pull request:

```zsh
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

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

### Critical Test Rules

1. **Every bug fix must include a regression test** in `Tests/RunTests.swift`.
2. **Never read or mutate real `NSPasteboard.general` in tests.** Use `MockPasteboard`, `FakeSystemPasteboard`, or `disableSystemPasteboardAccess: true`, and write temporary files strictly under `/tmp` with `defer` cleanup.
3. **Never weaken or skip tests** to make a check pass.

## Code & Privacy Guidelines

- **Zero external dependencies by default:** Standard Apple frameworks only (`AppKit`, `SwiftUI`, `Carbon`, `ApplicationServices`, `ServiceManagement`, `Security`, `CryptoKit`, `ImageIO`, `UniformTypeIdentifiers`, `Vision`). Any proposed external dependency requires maintainer review (MIT-compatible license, security/CVE audit, maintenance check).
- **Zero network requests / telemetry:** Do not add analytics, crash reporters, remote assets, or background HTTP calls.
- **No secrets or personal paths:** Never commit certificates, private keys, `.env` files, or local machine paths.
- **Swift style:** Match the existing codebase (Swift 5, 4-space indentation, explicit access control, value-type safety, main-thread UI / background queues for heavy I/O and decoding).

## Contributing Translations

Interface strings live in `Sources/Localization.swift` and `Resources/*.lproj/InfoPlist.strings`.
Currently supported languages are **English (`en`)** and **Russian (`ru`)**.

To propose fixes to EN/RU copy or contribute a new language after `1.0.0`:
1. Open an issue or pull request describing the language and scope.
2. Keep strings concise so they fit the compact `428 × 546` popup layout without truncation.
3. Avoid machine-translated jargon; match native macOS terminology (e.g. *Accessibility*, *System Settings*).

## Pull Request Checklist

- [ ] Built cleanly with `./scripts/build.sh` (it sets `-target` and checks the macOS version inside the program).
- [ ] All checks in `Tests/RunTests.swift` pass with zero failures.
- [ ] New regression test added for any bug fix or privacy filter change.
- [ ] No new dependencies, no network calls, and no secrets or personal paths introduced.
- [ ] `CHANGELOG.md` entry suggested if user-facing behavior changed.
