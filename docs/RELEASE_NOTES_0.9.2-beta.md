# Nulva Clipboard `v0.9.2-beta` (Open Beta)

> **Open Beta Notice:** This pre-release DMG is built for **Apple silicon (M-series / arm64) Macs only** on **macOS 14 Sonoma or newer** (Intel Macs are not supported in the beta binary; you can still compile from source on Intel). The beta DMG is **ad-hoc signed** (not Apple Developer ID notarized), so macOS Gatekeeper asks for a one-time manual approval on first launch. Version **`1.0.0`** is reserved for the Apple-signed and notarized release.

Nulva Clipboard is a lightweight native macOS menu bar clipboard manager (Swift, AppKit + SwiftUI) built for strict local-only privacy, automatic secret filtering, and fast keyboard workflows.

- **System requirements:** Apple silicon (M-series / arm64) only. Built for macOS 14 Sonoma or newer, opened and checked on macOS 27.
- **Network activity:** **0 network code & 0 background requests** — the app contains no `URLSession`, `NWConnection`, `CFNetwork`, or socket calls (zero telemetry, zero analytics, zero ads, zero cloud sync). The only outbound handoff is opening a copied URL in your default browser if you explicitly click **Open Link** in a card's context menu (plus local `x-apple.systempreferences` deep links during permissions setup).
- **Interface languages:** English and Russian (`en`, `ru`).
- **Bundle ID:** `com.getnulva.clipboard` · **App version:** `0.9.2` (build `3`).

---

## What's New in `v0.9.2-beta`

- **The app opens.** The `0.9.1` file was built for macOS 28 by mistake and did not open on any released macOS. The `0.9.0` file needed macOS 26, although we wrote macOS 14. This build is made for macOS 14 or newer. We opened it on macOS 27. If it does not open on your version, please [open an issue](https://github.com/nulva-app/nulva-clipboard/issues).

New since `v0.9.0-beta` (first made for `0.9.1`):

- **Hide contents.** The eye button in the header replaces the text, links, pictures, and file names of every row with dots. All rows are closed when the window opens, after a search, and after a change of tab. A row opens only while you point at it with a moved pointer, or after you reach it with the arrow keys. The mode is off by default and stays on until you turn it off. `Space` still opens the full preview.
- **An honest label for screen sharing.** The setting used to say “Hide during screen sharing (Zoom / Meet)”. Current macOS versions can still show the window, so it now says “Ask macOS to hide this window (may not work)”. Close the window or hide the contents before you share your screen.
- **VoiceOver** says “Hidden content” for a closed row instead of reading the dots.

Everything else works as in [`v0.9.0-beta`](https://github.com/nulva-app/nulva-clipboard/releases/tag/v0.9.0-beta).

---

## Installing & First Launch (Unsigned / Ad-Hoc Beta)

Because this Open Beta build is ad-hoc signed rather than notarized with a paid Apple Developer ID certificate, macOS Gatekeeper blocks the first launch by default:

1. Download `Nulva-Clipboard-0.9.2-beta.dmg` and verify its SHA-256 checksum below.
2. Open the DMG and drag **Nulva Clipboard.app** into the **Applications** folder (do not launch directly from the mounted disk image).
3. Double-click **Nulva Clipboard** in **Applications** — macOS will display a warning that Apple could not verify the app. Click **Done** (do **not** click *Move to Trash*).
4. Open **System Settings → Privacy & Security**, scroll to the **Security** section, and click **Open Anyway** next to the Nulva Clipboard notice, then confirm **Open Anyway** again with Touch ID or your Mac password.
5. In the app's **Permissions & Setup** dialog, grant **Accessibility** (for 1-click paste via `⌘V`) and set **Paste from Other Apps** to **Always Allow** (macOS 15.4+ / 26).

> **Updating from `0.9.0 beta`:** quit the app, then replace it in **Applications**. Your history and pinned items stay. Because beta builds have no persistent Developer ID signing identity, macOS treats the new build as a new app: approve it once in **Privacy & Security**, turn **Accessibility** on again, and if macOS asks for access to the key `com.getnulva.clipboard.encryption`, choose **Always Allow**. Without that key the app cannot open your saved history.

Prefer compiling locally? You can build from source in under a minute with Xcode Command Line Tools — see [docs/BUILD.md](https://github.com/nulva-app/nulva-clipboard/blob/main/docs/BUILD.md).

---

## Checksum Verification (SHA-256)

```text
6c740841fa7b291cae3f3295358bc6f89e7a2a5dd92699f8cf8605196168462e  Nulva-Clipboard-0.9.2-beta.dmg
```

Verify in Terminal after downloading:

```zsh
shasum -a 256 Nulva-Clipboard-0.9.2-beta.dmg
```

Confirm the output hash matches `6c740841fa7b291cae3f3295358bc6f89e7a2a5dd92699f8cf8605196168462e` exactly.

---

## Links

- **Product page:** [https://getnulva.com/mac-clipboard](https://getnulva.com/mac-clipboard)
- **Privacy Policy:** [PRIVACY.md](https://github.com/nulva-app/nulva-clipboard/blob/main/PRIVACY.md)
- **Build from Source:** [docs/BUILD.md](https://github.com/nulva-app/nulva-clipboard/blob/main/docs/BUILD.md)
- **License:** MIT © Plainkit Studio
