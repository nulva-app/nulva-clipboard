# Changelog

All notable changes to **Nulva Clipboard** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.9.2 beta] - 2026-12-30

### Fixed
- **The app opens.** The 0.9.1 file was built for macOS 28 by mistake, so it did not open on any released macOS. The 0.9.0 file needed macOS 26, although our pages said macOS 14. The app is now built for macOS 14 or newer, as promised.
- The build scripts pass the oldest supported macOS to the compiler and stop if the finished program asks for another version. The disk image is never made from the copy in **Applications**.

## [0.9.1 beta] - 2026-12-30

Withdrawn: this file does not open on any released macOS. Use 0.9.2.

### Added
- **Hide contents:** the eye button in the header (also in the settings menu) replaces the text, links, pictures and file names of every row with dots. All rows are closed when the window opens, after a search and after a change of tab. A row opens only while you point at it with a moved pointer, or after you reach it with the arrow keys. Off by default.
- VoiceOver says “Hidden content” for a closed row instead of reading the dots.

### Changed
- The setting for screen sharing now says what it does: “Ask macOS to hide this window (may not work)”. Current macOS versions can still show the window in Zoom, Google Meet and screen recordings.

## [0.9.0 beta] - 2026-12-12

First public Open Beta release from Plainkit Studio (prebuilt Apple silicon `arm64` DMG is ad-hoc signed with Hardened Runtime; `scripts/build.sh` also supports a persistent local self-signed certificate; Apple Developer ID notarization is reserved for final `1.0.0`).

### Added
- **Sequential Paste Queue (`PasteQueue.swift`):** `FIFO` (default) and `LIFO` sequential paste queue with recording mode (`⌃⌥C`, popup header button, or menu bar menu), manual add/remove per item, global **Paste Next** hotkey (`⌃⌥V` via Carbon `RegisterEventHotKey` + existing Accessibility — zero Input Monitoring permission), automatic cleanup on item delete / `clearUnpinned()` / `clearAll()`, and strict `PrivacyFilter` exclusion so secrets never enter the queue.
- **Local Tracking URL Sanitizer (`URLSanitizer.swift`):** Deterministic, strictly offline removal of tracking parameters (`utm_*`, `fbclid`, `gclid`, `gbraid`, `wbraid`, `dclid`, `msclkid`, `ttclid`, `yclid`, `igshid`, `mc_cid`, `mc_eid`, `_hsenc`, `_hsmi`, `mkt_tok`, `vero_id`, `oly_enc_id`, `oly_anon_id`, `ref_src`, `ref_url`, `spm`, `s_cid`, `wickedid`, plus YouTube/Spotify `si` and YouTube `feature`) while preserving functional query parameters (`v`, `t`, `list`, `index`, `q`, `page`, `id`, `s`, `sort`, `lang`, `hl`, `#fragment`). Disabled by default (`autoCleanTrackingURLs = false`); stores encrypted `originalURL` + `cleanedTrackingCount`, displays a `Cleaned (−N)` badge with 1-click **Restore**, and supports 1-click manual cleaning from the context menu.
- **1-Click Text Transformations (`TextTransformer.swift`):** 9 Unicode-aware transformations (Cyrillic + Latin) in card context menu and Quick Look: `UPPERCASE`, `lowercase`, `Title Case`, `camelCase`, `snake_case`, `kebab-case`, **Unwrap PDF Line Breaks** (preserves paragraphs, list markers, and headings while joining wrapped/hyphenated words), **Markdown List**, and **Markdown Quote**.
- **On-Device Image OCR (`LocalOCRService.swift`):** Local text extraction from copied images using Apple `Vision` (`VNRecognizeTextRequest`, background execution, safe header validation and downscaling, zero network calls, zero Screen Recording permission) from image cards, context menu, and Quick Look. Respects `PrivacyFilter` so recognized secrets are never persisted to history.
- **First-Launch & Permissions Setup Wizard (`OnboardingWindow.swift`):** Guided setup for Accessibility (one-click auto-paste) and Paste from Other Apps (macOS 15.4+ / 26) with live `AXIsProcessTrusted()` and pasteboard access checks, direct System Settings buttons, Launch at Login toggle, and inline EN/RU switching.
- **Open-Source Documentation Package:** `README.md`, `README.ru.md`, `LICENSE` (MIT), `PRIVACY.md`, `SECURITY.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `docs/BUILD.md`, `docs/ARCHITECTURE.md`, `docs/RELEASE.md`, `docs/RELEASE_NOTES_0.9.0-beta.md`, `docs/landing/mac-clipboard.md`, and GitHub issue templates.
- **Encrypted Local Clipboard History:** AES-256-GCM storage with macOS Keychain master key (`ThisDeviceOnly`), `0700`/`0600` file permissions, Spotlight and Time Machine exclusion, 3-day unpinned retention (300 items / 500 MB media cap), and permanent pinning.
- **Automatic Privacy & Secret Protection:** Ignores 13 password managers (24 bundle IDs across direct & Mac App Store builds), standard concealed/transient pasteboard markers, a 1.5-second post-password-manager grace window, Luhn-valid payment cards (including Maestro, JCB, Uzcard, Humo, and Unicode spaces), PEM/OpenSSH/PGP private key blocks, API/bot tokens, `.env` secret assignments (including passwords containing `$` while allowing `$VAR` placeholders), and 60-second auto-expiry for 2FA/OTP codes.
- **Terminal Safety:** Trailing-newline and raw-CR sanitization when pasting into terminal emulators.

### Changed
- **Stage 2 Neutral Public Identity (`com.getnulva.clipboard`):** Updated `CFBundleIdentifier` to `com.getnulva.clipboard`, `CFBundleName`/`CFBundleDisplayName` and `InfoPlist.strings` to `Nulva Clipboard` (keeping short `Clipboard` / `Буфер обмена` inside the popup window), strictly numeric `CFBundleShortVersionString` (`0.9.0` for beta; `1.0.0` reserved strictly for the Apple-signed release) with numeric build number in `CFBundleVersion` (`1`), Keychain service to `com.getnulva.clipboard.encryption`, `NSError` domain to `NulvaClipboardCrypto`, queue labels to `com.getnulva.clipboard.{worker,storage,search}`, internal pasteboard marker to `com.getnulva.clipboard.internal`, bundle output to `Nulva Clipboard.app`, and documentation links to `https://getnulva.com/mac-clipboard`.
- **Safe One-Time Keychain Migration Hook:** `CryptoStorage` and `ClipboardStore` default `legacyKeychainService` to `ProcessInfo.processInfo.environment["NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE"]` (zero personal identifiers in code), migrating an existing key to `com.getnulva.clipboard.encryption` and deleting the legacy entry only after saving succeeds (`errSecSuccess || errSecDuplicateItem`), while preserving `Application Support/ClipHistory` storage compatibility.

### Fixed
- Eliminated UI freezes on "Clear" with large clipboard payloads (single-pass pasteboard check + background offloading for `> 256 KB` texts).
- Eliminated Quick Look stalls and memory spikes via async capped text previews (50,000 chars) and ImageIO downsampling (`<= 1200 px`) for 8K images, plus stale async callback protection when switching preview cards.
- Guarded PDF rendering against malformed/oversized MediaBox payloads (`SIGTRAP` crash protection).
- Hardened Keychain denial handling and `metadata.prev.enc` backup rotation so pinned history is never silently overwritten or lost, while explicit deletes and expired 2FA codes leave zero residue in backup metadata.
- Prevented deleting older history items from wiping an uncaptured live secret on the system pasteboard.
- Fixed EXIF orientation baking, Retina 2x TIFF DPI preservation, Apple Notes inline images (`flat-rtfd` + `U+FFFC`), and browser `blob:`/`data:image/` captures.
