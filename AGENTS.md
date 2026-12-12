# AGENTS.md — Repository Rules for Nulva Clipboard

These rules apply to every AI agent and contributor working inside the `nulva-app/nulva-clipboard` repository.

## 1. Identity & Communication

- **Publisher:** Plainkit Studio (`hello@plainkitstudio.com`, independent publisher).
- **Owner communication language:** Russian — concise, plain, and factual.
- **No personal identifiers:** Never place personal names, local absolute home-directory paths, personal emails, or internal audit logs into source files, docs, or git history.
- **Account sovereignty:** GitHub, Apple Developer, and publisher email accounts are created and managed exclusively by the Owner. Agents never request or store credentials, certificates, or private keys.

## 2. Role Separation

- **Author ≠ QA ≠ Security Auditor:** Feature implementation, independent QA verification, and security auditing must be performed separately.
- Never weaken, bypass, or delete tests to pass a check.

## 3. Engineering & Privacy Invariants

- **Every fix requires a regression test** in `Tests/RunTests.swift`.
- **Never touch `NSPasteboard.general` in tests:** Always inject `MockPasteboard`, `FakeSystemPasteboard`, or `disableSystemPasteboardAccess: true` so the user's live clipboard is never read or wiped.
- **Zero new dependencies without OSS review:** Audit license compatibility (MIT-compatible), CVE/GHSA/OSV history, maintenance health, and sandboxing impact before adding any package.
- **Zero secrets in git:** Never commit `.p12`, `.cer`, `.key`, `.pem`, `.env`, signing certificates, or API tokens.
- **Network boundary:** Zero analytics, zero telemetry, zero advertising, zero cloud sync. In `0.9.0 beta`, the app makes **zero** network requests. Once optional auto-updates are added later, the only permitted network request is checking the signed release feed.
- **Feature scope discipline:** Keep Open Beta focused on stability, permissions, and privacy; new feature ideas follow the approved release roadmap.
