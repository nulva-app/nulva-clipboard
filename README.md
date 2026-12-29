# Nulva Clipboard — Private Clipboard History for Mac

> **Status: Open Beta (`0.9.2 beta`)**
> Prebuilt DMG for **Apple silicon (`arm64`)** Macs, signed with Hardened Runtime (ad-hoc, not yet Apple Developer ID notarized; version `1.0.0` is reserved for the Apple-notarized release). Ideal for macOS users who want a transparent, strictly offline clipboard manager and are comfortable approving a one-time Gatekeeper prompt or compiling from source.

[Русская версия (README.ru.md)](README.ru.md) · [Privacy Policy](PRIVACY.md) · [Build from Source](docs/BUILD.md) · [Architecture](docs/ARCHITECTURE.md)

Nulva Clipboard is a lightweight native macOS menu bar clipboard manager (Swift, AppKit + SwiftUI) inspired by `Win + V`, built around strict local encryption and automatic secret filtering.

- **Interface languages:** English and Russian (`en`, `ru`).
- **System requirements:** built for macOS 14 Sonoma or newer, opened and checked on macOS 27 (if it does not open on your version, please [open an issue](https://github.com/nulva-app/nulva-clipboard/issues)) — prebuilt DMG supports **Apple silicon (M-series / `arm64`)**; Intel Macs can compile from source via `./scripts/build.sh`.
- **Network footprint (Open Beta):** **Zero network requests**, zero telemetry, zero analytics, zero ads, zero cloud sync.

---

## How It Differs from macOS 26 Built-In Clipboard History

macOS Tahoe 26 added basic clipboard history inside Spotlight (`⌘Space → ⌘4`). Nulva Clipboard focuses on daily speed and local privacy controls beyond basic built-in Spotlight history:

| Capability | Nulva Clipboard (`0.9.2 beta`) | macOS 26 Spotlight History |
| --- | --- | --- |
| Instant trigger near cursor | `⌃V` (customizable: `⌃⇧V`, `⌘⇧V`) | `⌘Space` then `⌘4` inside Spotlight |
| Pin items forever | Yes (protected from Clear & delete confirm) | Not documented separately |
| Encrypted local storage | AES-256-GCM with macOS Keychain key (`0700`/`0600`) | Managed by macOS Spotlight |
| Password manager exclusions | 13 password managers + standard concealed types + 1.5s grace window | Basic / not documented separately |
| Sensitive text filter | Payment cards, private key blocks, API tokens, `.env` secrets | Not documented / varies |
| One-time 2FA code auto-clear | Automatic deletion after 60 seconds | Not documented / varies |
| Screen sharing | The window can be visible in Zoom, Google Meet, and screen recordings: close it before you share | Not documented / varies |
| Hide contents | One click replaces every row with dots; a row opens only when you point at it or reach it with the arrow keys | Not documented / varies |
| Plain-text paste (`⇧↵`) | Yes, plus terminal pastejacking newline guard | Basic |
| Sequential Paste Queue (`FIFO` / `LIFO`) | Yes (`⌃⌥C` record, `⌃⌥V` paste next, zero extra permissions) | Not documented separately |
| Tracking URL sanitizer | Optional (`utm_*`, `fbclid`, `gclid`, YouTube/Spotify `si`) + 1-click restore | Not documented separately |
| 1-click text transforms | 9 local Unicode transforms (cases, PDF unwrap, Markdown list/quote) | Not documented separately |
| On-device OCR on history images | Apple Vision (`Extract Text (OCR)`), zero Screen Recording permission | Live Text only in Preview/Quick Look |
| Quick Look preview | `Space` / `⌘Y` (async downsampled images & capped huge text) | Limited |
| Open source & local-only | MIT license, buildable from source | Closed |

---

## Installation (Open Beta)

### Option 1: GitHub Releases (DMG)

1. Download the latest `0.9.2 beta` DMG from [GitHub Releases](https://github.com/nulva-app/nulva-clipboard/releases).
2. Verify the SHA-256 checksum listed in the release notes:
   ```zsh
   shasum -a 256 Nulva-Clipboard-0.9.2-beta.dmg
   ```
3. Open the DMG and drag the app into `/Applications`.

### Option 2: Build from Source

If you prefer not to run a prebuilt beta binary, you can compile and sign locally with Xcode Command Line Tools in under a minute. See [docs/BUILD.md](docs/BUILD.md).

---

## First Launch on macOS 15 & macOS 26 (Without Apple Notarization)

On macOS 15 Sequoia and macOS 26 Tahoe, Finder's old *Right-click → Open* shortcut no longer bypasses Gatekeeper for unnotarized apps. Use the standard System Settings approval once:

1. Drag **Nulva Clipboard.app** from the DMG into **Applications** (do not launch directly from the disk image).
2. Double-click **Nulva Clipboard** in **Applications** — macOS shows *"Apple could not verify…"*. Click **Done** (do **not** click *Move to Trash*).
3. Open **System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to the Nulva Clipboard notice.
4. Click **Open Anyway** again in the confirmation sheet and authenticate with Touch ID or your Mac password.

> **Updating beta builds:** Prebuilt ad-hoc beta DMGs may require re-toggling **Accessibility** after replacing the app. To preserve permissions across local rebuilds, create a local self-signed code-signing certificate as described in [docs/BUILD.md](docs/BUILD.md).

---

## Permissions & First-Launch Setup

On first launch, Nulva Clipboard opens a **Permissions & Setup** window (also available anytime via the `⚙` settings menu or right-clicking the menu bar icon):

1. **Accessibility** (`System Settings → Privacy & Security → Accessibility`)
   - **Why:** Used strictly to paste the selected item into the active app (`⌘V`) and position the popup near your text cursor.
   - **Optional:** Without Accessibility, clicking an item still copies it to the system clipboard so you can press `⌘V` manually.
2. **Paste from Other Apps** (`System Settings → Privacy & Security → Paste from Other Apps`, macOS 15.4+ / 26)
   - **Why:** Set to **Always Allow** so macOS does not interrupt you with a confirmation dialog every time you copy something with `⌘C`.

---

## Privacy & Excluded Password Managers

Full technical details live in [PRIVACY.md](PRIVACY.md). Highlights:

- **Encrypted at rest:** History metadata (`metadata.enc`), large text blobs, and images are encrypted with **AES-256-GCM** using a 256-bit key stored in macOS Keychain (`com.getnulva.clipboard.encryption`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
- **Hardened local storage:** Directory permissions `0700`, file permissions `0600`, excluded from both Spotlight (`.metadata_never_index`) and Time Machine.
- **Excluded password managers (13 apps, 24 bundle IDs):**
  - Apple Passwords, Keychain Access
  - 1Password (direct, Mac App Store, v7), Bitwarden (direct & Mac App Store)
  - KeePassXC, KeePassium, Strongbox, Secrets
  - Proton Pass (direct & Mac App Store), Enpass (direct & Mac App Store)
  - Dashlane, LastPass, NordPass
- **Standard pasteboard privacy markers:** Automatically ignores `org.nspasteboard.ConcealedType`, `org.nspasteboard.TransientType`, `org.nspasteboard.AutoGeneratedType`, plus a **1.5-second grace window** right after closing a password manager.
- **Automatic secret detection:** Skips Luhn-validated payment cards (Visa, Mastercard, Amex, Mir, Discover, UnionPay, Maestro, JCB, Diners, Uzcard, Humo — including non-breaking spaces), PEM/OpenSSH/PGP private key blocks, API keys (`sk-ant-`, `sk-proj-`, `ghp_`, `github_pat_`, `AKIA...`, Slack/GitLab/Google/Telegram bot tokens), and `.env` secret assignments (while ignoring `$VAR` placeholders).
- **2FA / OTP auto-expiry:** 4–8 digit verification codes (excluding ordinary calendar years `1900–2099`) are automatically deleted after **60 seconds** and purged from backup metadata as well.
- **Terminal pastejacking protection:** Strips trailing newlines and normalizes raw carriage returns (`\r`) when pasting into Terminal, iTerm2, Warp, Kitty, Alacritty, Ghostty, Hyper, or Tabby.
- **Screen sharing:** The app asks macOS to leave its window out of screen captures (`NSWindow.SharingType.none`), but current macOS versions can ignore this. Close the window before you share your screen in Zoom or Google Meet or record it.
- **Pause capture:** Pause recording for 15 minutes from `⚙` or the menu bar right-click menu.

---

## Built-In Productivity Tools (100% Local, Zero Extra Permissions)

All four productivity workflows run strictly on-device with zero network requests and zero new macOS permissions:

- **Sequential Paste Queue (`FIFO` / `LIFO`):** Press `⌃⌥C` (or click the queue button in the popup header / menu bar menu) to record copies into a queue, then press `⌃⌥V` to paste them one by one in order (`FIFO` by default, switchable to `LIFO`). Uses existing Accessibility permission only — never intercepts `⌘V` and never asks for Input Monitoring. Secrets blocked by `PrivacyFilter` never enter the queue, and deleted items are purged from the queue automatically.
- **Local Tracking URL Sanitizer (off by default):** Strips known tracking parameters (`utm_*`, `fbclid`, `gclid`, `gbraid`, `wbraid`, `msclkid`, `ttclid`, `yclid`, `igshid`, `mc_cid`/`mc_eid`, `_hsenc`/`_hsmi`, `mkt_tok`, `spm`, plus YouTube/Spotify `si` and YouTube `feature`) while preserving functional parameters (`v`, `t`, `list`, `index`, `q`, `page`, `id`, `lang`, `#fragment`). Auto-clean is **disabled by default** in `⚙`; any cleaned card shows a `Cleaned (−N)` badge with a 1-click **Restore** action, and dirty links can also be cleaned manually in 1 click from the context menu. No URL shorteners, no network calls.
- **1-Click Text Transformations (Unicode / Cyrillic + Latin):** Open the **Transform…** submenu on any text card or inside Quick Look for `UPPERCASE`, `lowercase`, `Title Case`, `camelCase`, `snake_case`, `kebab-case`, **Unwrap PDF Line Breaks** (joins broken lines and hyphenated words while preserving paragraphs, lists, and headings), **Markdown List** (`- …`), and **Markdown Quote** (`> …`).
- **On-Device Image OCR (Apple Vision):** Click **OCR** on any copied image card (or **Extract Text (OCR)** in Quick Look / context menu) to extract text locally via Apple Vision (`VNRecognizeTextRequest`). Works on screenshots already copied with `⌃⇧⌘4` — requires zero Screen Recording permission. Extracted secrets are never saved to history.

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌃V` | Toggle clipboard history window (configurable: `⌃⇧V`, `⌘⇧V`) |
| `⌃⌥C` | Start / stop Paste Queue recording |
| `⌃⌥V` | Paste next item from Paste Queue (`FIFO` / `LIFO`) |
| `↑` / `↓` | Move selection through items |
| `↵` (Enter) | Paste selected item (preserves RTF/HTML formatting when available) |
| `⇧↵` (Shift+Enter) | Paste as plain text |
| `⌘1` … `⌘9` | Instant paste for the first 9 items (NumPad & Caps Lock safe) |
| `Space` (empty search) / `⌘Y` | Quick Look preview (text, downsampled images, file list) |
| Type anywhere | Instant search (case/diacritic tolerant, URL-decoded, deep search beyond 8 KB) |
| `⌘⌫` (empty search) | Delete selected item (pinned items require confirmation) |
| `⌘Z` (empty search) | Undo last deletion (within 6 seconds) |
| `Esc` | Cancel confirmation → clear search → close window |

---

## Website & License

- **Web page:** [https://getnulva.com/mac-clipboard](https://getnulva.com/mac-clipboard) (part of [Nulva](https://getnulva.com), maintained by **Plainkit Studio**).
- **Bundle ID:** `com.getnulva.clipboard`
- **License:** [MIT](LICENSE) — `Copyright (c) 2026 Plainkit Studio`.
- **Contact & security reports:** `hello@plainkitstudio.com` (see [SECURITY.md](SECURITY.md)).
