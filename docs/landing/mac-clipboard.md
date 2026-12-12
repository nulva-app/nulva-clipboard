---
# Draft copy for https://getnulva.com/mac-clipboard
# Integration notes for the Nulva frontend team:
# - Route: /mac-clipboard (EN canonical; future locales follow getnulva.com routing)
# - Policy NR-23: ZERO ADS on this page (`AdSlot` MUST NOT be rendered on /mac-clipboard — product & trust page)
# - Update the SHA-256 placeholder only if the DMG artifact is rebuilt before public release
title: "Nulva Clipboard for Mac — Encrypted, Zero-Network Clipboard History (Open Beta)"
description: "Free, open-source (MIT) macOS clipboard manager with AES-256-GCM local encryption, automatic secret filtering, paste queue, URL tracking sanitizer, text transforms, and on-device OCR. Zero network calls, zero telemetry, zero ads."
---

# Nulva Clipboard for Mac

**Private, encrypted clipboard history and local text tools for macOS — with zero network code.**

`Open Beta v0.9.0` · `MIT License` · `Apple silicon (M1–M4)` · `macOS 14 Sonoma, 15 Sequoia & 26 Tahoe` · `Zero Ads`

- **[Download DMG on GitHub (`v0.9.0-beta`)](https://github.com/nulva-app/nulva-clipboard/releases/tag/v0.9.0-beta)**
- **[View Source Code (MIT)](https://github.com/nulva-app/nulva-clipboard)**
- **[Privacy Policy](https://github.com/nulva-app/nulva-clipboard/blob/main/PRIVACY.md)**

---

## What It Does

Nulva Clipboard sits quietly in your macOS menu bar and brings a fast, keyboard-first clipboard popup (`⌃V`) right next to your text cursor — built in pure native Swift (`AppKit` + `SwiftUI`) with zero external dependencies.

- **Instant Cursor-Anchored History (`⌃V`):** Navigate with arrow keys, paste formatted text with `↵`, paste clean plain text with `⇧↵`, or jump straight to the first nine items with `⌘1`…`⌘9`.
- **Pin Important Snippets Forever:** Unpinned items expire automatically after 3 days (capped at 300 items / 500 MB). Pinned items stay protected from bulk clearing and accidental deletion.
- **Sequential Paste Queue (`FIFO` / `LIFO`):** Press `⌃⌥C` to record multiple copies into a queue, then press `⌃⌥V` to paste them one by one in order — ideal for filling forms, tables, and tickets without switching windows.
- **Local Tracking URL Sanitizer (Opt-In):** Strip `utm_*`, `fbclid`, `gclid`, `msclkid`, `ttclid`, `yclid`, and YouTube/Spotify `si` tracking parameters offline while keeping functional query parameters (`v`, `t`, `q`, `page`, `id`, `#fragment`). Disabled by default; cleaned links show a `Cleaned (−N)` badge with 1-click **Restore**, or you can clean any link manually from its context menu.
- **9 One-Click Text Transformations:** Transform copied text (Latin and Cyrillic) into `UPPERCASE`, `lowercase`, `Title Case`, `camelCase`, `snake_case`, `kebab-case`, **Unwrap PDF Line Breaks** (joins broken lines and hyphenated words while keeping paragraphs and lists), **Markdown List**, or **Markdown Quote**.
- **On-Device Image OCR (Apple Vision):** Extract text locally from any copied image or `⌃⇧⌘4` screenshot in one click — powered by `VNRecognizeTextRequest` with zero Screen Recording permission.
- **Quick Look Preview (`Space` / `⌘Y`):** Inspect long texts and high-resolution 8K images smoothly without UI stalls.
- **Screen-Sharing Cloak & Terminal Safety:** Hidden from Zoom, Google Meet, and screen recordings by default (`NSWindow.SharingType.none`), plus automatic newline/CR sanitization when pasting into Terminal, iTerm2, Warp, Ghostty, Kitty, or Alacritty to prevent accidental command execution.

---

## What It Does NOT Do

Your clipboard sees almost everything you work on. Nulva Clipboard is engineered so none of it ever leaves your Mac — or gets stored when it shouldn't.

- **Zero Network Calls:** The binary imports **no** `URLSession`, `NWConnection`, `CFNetwork`, `WKWebView`, or socket APIs. There is no cloud sync, no account, no crash reporter, and no background requests.
- **Zero Analytics & Zero Ads:** No telemetry, no usage tracking, no third-party SDKs, and no advertisements — neither inside the app nor on this page.
- **Never Stores Your Passwords or Secrets:**
  - Automatically ignores **13 password managers** (24 bundle IDs across direct and Mac App Store builds: Apple Passwords, Keychain Access, 1Password, Bitwarden, KeePassXC, KeePassium, Strongbox, Secrets, Proton Pass, Enpass, Dashlane, LastPass, NordPass), standard concealed/transient pasteboard markers, and a **1.5-second grace window** after leaving a password manager.
  - Skips Luhn-valid payment card numbers, PEM/OpenSSH/PGP private keys, API and bot tokens (`sk-ant-`, `sk-proj-`, `ghp_`, `github_pat_`, `AKIA…`, Slack/GitLab/Google/Telegram), and `.env` secret assignments.
  - Auto-deletes 4–8 digit 2FA / OTP verification codes after **60 seconds** (purging rollback metadata as well).
- **Never Leaves Plaintext History on Disk:** Every stored item, text blob, and image is encrypted at rest with **AES-256-GCM** (`CryptoKit`) using a 256-bit key stored strictly in your local macOS Keychain (`com.getnulva.clipboard.encryption`, `ThisDeviceOnly` — never synced to iCloud). Storage folders enforce `0700`/`0600` POSIX permissions and are excluded from Spotlight and Time Machine.
- **No Unnecessary macOS Permissions:** No Input Monitoring, no Screen Recording, no Full Disk Access, and no Network entitlement.

---

## System Requirements

| Requirement | Details |
| --- | --- |
| **Processor** | **Apple silicon** (`arm64` — M1, M2, M3, M4 series) for the prebuilt DMG. Intel (`x86_64`) Macs can compile from source in under a minute. |
| **Operating System** | **macOS 14.0 Sonoma** or newer (tested on macOS 15 Sequoia and macOS 26 Tahoe). |
| **Languages** | English and Russian (`en`, `ru`). |
| **Disk & Memory** | ~2 MB download; zero background daemons outside the menu bar app. |

---

## First Launch on macOS 15 & macOS 26 (Open Beta)

Because the `0.9.0 beta` DMG is **not yet signed with a paid Apple Developer ID certificate** (version `1.0.0` is reserved for the Apple-notarized release), macOS Gatekeeper requires a one-time approval in System Settings. On macOS 15 Sequoia and macOS 26 Tahoe, Finder's old *Right-click → Open* shortcut no longer bypasses this check:

1. Download `Nulva-Clipboard-0.9.0-beta.dmg`, open it, and drag **Nulva Clipboard.app** into **Applications**.
2. Double-click **Nulva Clipboard** in **Applications**. When macOS displays *"Apple could not verify…"*, click **Done** (do **not** click *Move to Trash*).
3. Open **System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to **Nulva Clipboard**.
4. Confirm **Open Anyway** and authenticate with Touch ID or your Mac password.
5. In the app's **Permissions & Setup** window:
   - Enable **Accessibility** (allows 1-click auto-paste into the active cursor; without it, clicking an item still copies it to the clipboard for manual `⌘V`).
   - Set **Paste from Other Apps** to **Always Allow** (prevents repeated macOS paste prompts on macOS 15.4+ and macOS 26).

Prefer compiling the binary yourself? Clone the repository and run `./scripts/build.sh` with Xcode Command Line Tools — see [Building from Source](https://github.com/nulva-app/nulva-clipboard/blob/main/docs/BUILD.md).

---

## Verify Your Download (SHA-256)

Every release on [GitHub Releases](https://github.com/nulva-app/nulva-clipboard/releases/tag/v0.9.0-beta) includes a `.sha256` checksum file. After downloading, verify in Terminal:

```zsh
shasum -a 256 -c Nulva-Clipboard-0.9.0-beta.dmg.sha256
```

---

## Open Source & License

Nulva Clipboard is free and open-source software released under the **[MIT License](https://github.com/nulva-app/nulva-clipboard/blob/main/LICENSE)** by **Plainkit Studio** (makers of [Nulva](https://getnulva.com)).

- **GitHub Repository:** [github.com/nulva-app/nulva-clipboard](https://github.com/nulva-app/nulva-clipboard)
- **Latest Beta Release:** [github.com/nulva-app/nulva-clipboard/releases/tag/v0.9.0-beta](https://github.com/nulva-app/nulva-clipboard/releases/tag/v0.9.0-beta)
- **Security & Contact:** `hello@plainkitstudio.com`
