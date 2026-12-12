# Security Policy

**Maintainer:** Plainkit Studio
**Website:** [https://getnulva.com/mac-clipboard](https://getnulva.com/mac-clipboard)
**Bundle ID:** `com.getnulva.clipboard`
**Security contact:** `hello@plainkitstudio.com`

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.9.x beta` | Yes |

## Reporting a Vulnerability

If you discover a security or privacy issue (such as a secret-filter bypass, Keychain/encryption flaw, pastejacking bypass, or crash from malformed clipboard payloads), please **do not open a public GitHub issue**.

Instead, email **`hello@plainkitstudio.com`** with:
- A clear description of the issue and its impact.
- macOS version and Nulva Clipboard version.
- Minimal reproduction steps or a synthetic test case (never include real credentials or personal secrets).

### What to Expect

- **Acknowledgment:** Within **3 business days**.
- **Triage & fix:** Confirmed security and privacy issues are prioritized ahead of feature work, with a regression test added to `Tests/RunTests.swift`.
- **Coordinated disclosure:** Please allow us reasonable time to publish a fix and release notes before public disclosure.

## Security Model Summary

- Local-only storage encrypted with AES-256-GCM; master key stored in macOS Keychain under `com.getnulva.clipboard.encryption` (`ThisDeviceOnly`).
- Hardened Runtime enabled on release builds; `0700`/`0600` POSIX permissions; atomic writes with `O_NOFOLLOW`.
- Zero network requests in `0.9.0 beta`, zero telemetry, zero third-party SDKs.
- Strict input guards against decompression bombs (PNG/JPEG dimension & pixel caps, PDF MediaBox bounds guards) and terminal pastejacking.
