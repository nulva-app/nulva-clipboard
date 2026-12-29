# Release Checklist — Nulva Clipboard

Maintainer checklist for publishing **Nulva Clipboard** releases under `nulva-app/nulva-clipboard` (**Plainkit Studio**).

> **Zero secrets policy:** Certificates, Apple Developer API keys, notarization credentials, and future Sparkle EdDSA private keys live **only** in the maintainer's local macOS Keychain or GitHub Actions encrypted secrets — never in git, docs, or build scripts.

---

## 1. Pre-Release Verification

1. Confirm all planned regression tests pass locally in an isolated `/tmp` run (`Tests/RunTests.swift`).
2. Verify clean metadata and zero leaks across the entire repository:
   - No personal names, no local absolute home-directory paths, no personal email addresses, no private key materials, no `.app`/`.dmg` tracked in git.
   - Verify git commit author identity:
     ```zsh
     git log --format='%an %ae' | sort -u
     ```
     Expected: `Plainkit Studio hello@plainkitstudio.com`.
3. Update `CHANGELOG.md` with the target release version (`0.9.0 beta`, `0.9.1 beta`, or `1.0.0` once Apple-signed) and release date.
4. Confirm version fields in `Resources/Info.plist` follow Apple's `Info.plist` rules and project policy (`DEC-022` §8: `1.0.0` is reserved strictly for Apple-signed builds):
   - `CFBundleShortVersionString` MUST contain **numbers only** and stay `< 1.0.0` for beta (e.g. `0.9.0`) — never include `-beta` or non-numeric suffixes here, and never use `1.0.0` before Apple Developer ID notarization.
   - Put the numeric build number in `CFBundleVersion` (e.g. `1`, `2`, `3`…), and put `0.9.0 beta` / `-beta` in the Git tag (`v0.9.0-beta.1`), DMG filename (`Nulva-Clipboard-0.9.0-beta.dmg`), README, and CHANGELOG.

---

## 1a. Открытие публичного репозитория (обязательный сброс истории после Этапа 2)

> **Обязательный гейт перед первым `git push` в публичный репозиторий `nulva-app/nulva-clipboard`:** публиковать существующую приватную историю git **ЗАПРЕЩЕНО**. В приватной истории 9 раз встречается старый личный `bundle id` (`com.<legacy-personal-id>.cliphistory`), который останется в старых коммитах даже после переименования файлов.

Публичный репозиторий `nulva-app/nulva-clipboard` открывается **строго с новой однокоммитной orphan-истории** после полного завершения Этапа 2:

1. Завершите Этап 2 в приватной копии:
   - убедитесь, что `CFBundleIdentifier` = `com.getnulva.clipboard`, `CryptoStorage.keychainService` = `com.getnulva.clipboard.encryption`, внутренний маркер = `com.getnulva.clipboard.internal`, а ссылки лендинга ведут на `https://getnulva.com/mac-clipboard`;
   - удалите внутренний файл `ИНСТРУКЦИЯ.md` (а `АУДИТ_ОТЧЕТ.md` / `АУДИТ_ОТЧЕТ_V2.md` должны оставаться в `.gitignore` и не попадать в индекс) и проверьте отсутствие личных имён, локальных путей и секретов во всех отслеживаемых файлах;
   - убедитесь, что в `Resources/Info.plist` поле `CFBundleShortVersionString` = `0.9.0` (строго числа; `1.0.0` — только для сборки с подписью Apple по `DEC-022` п. 8), числовой номер сборки указан в `CFBundleVersion` (`1`, `2`, …), а пометка `0.9.0 beta` — в теге релиза, имени DMG, README и CHANGELOG.
   - *(Однократная миграция локальной копии сопровождающего)*: чтобы перенести существующий ключ шифрования со старого имени службы Keychain без потери локальной истории, запустите новую сборку **один раз** с переменной окружения `NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE="<old-service-id>"` (подробности — в [docs/BUILD.md](BUILD.md#one-time-keychain-key-migration-legacy-private-builds-only)).
2. Создайте чистую однокоммитную orphan-ветку (с автором `Plainkit Studio <hello@plainkitstudio.com>`):
   ```zsh
   git checkout --orphan main-public
   git add -A
   git commit -m "Initial public release: Nulva Clipboard 0.9.0 beta"
   ```
3. Перед отправкой в `nulva-app/nulva-clipboard` выполните обязательные проверки (обе должны быть чистыми):
   ```zsh
   # Поиск старого личного идентификатора по всей истории новой ветки — ОБЯЗАТЕЛЬНО пустой вывод:
   git log -S "<legacy-personal-id>" --oneline
   # Проверка автора коммита — строго Plainkit Studio:
   git log --format='%an %ae' | sort -u
   ```
4. Отправляйте в публичный remote **только** проверенную orphan-ветку `main-public` (как `main`), никогда не пушьте старые локальные ветки.

---

## 2. Build & Code Signing

### Open Beta (`0.9.x beta` — Persistent Self-Signed Certificate)
1. Ensure the persistent beta code-signing certificate (e.g. `Nulva Clipboard Beta`) is unlocked in the maintainer's local Keychain.
2. Run `./scripts/build.sh` and confirm `BUILD_AND_TESTS_OK`.
3. Verify strict signature and hardened runtime:
   ```zsh
   codesign --verify --deep --strict --verbose=2 "Nulva Clipboard.app"
   ```
4. **Upgrade continuity check:** Install two consecutive beta builds signed with the same persistent certificate and verify Accessibility permission is preserved without reset.

### Final Release (`1.0.0+` — Apple Developer ID & Notarization)
1. Sign with `Developer ID Application` certificate (`--options runtime --timestamp`).
2. Package into a clean DMG.
3. Submit for Apple notarization and staple:
   ```zsh
   xcrun notarytool submit Nulva-Clipboard-1.0.0.dmg --keychain-profile "<notary-profile>" --wait
   xcrun stapler staple Nulva-Clipboard-1.0.0.dmg
   ```
4. Verify Gatekeeper acceptance:
   ```zsh
   spctl -a -vv "Nulva Clipboard.app"
   ```
   Expected: `accepted` (`source=Notarized Developer ID`).
5. *One-time beta → 1.0.0 transition note:* Changing from the self-signed beta certificate to Developer ID changes the code-signing identity, so beta users will need to re-grant Accessibility once. Include a prominent note in the `v1.0.0` release notes.

---

## 3. DMG Packaging & SHA-256

1. Create the release DMG containing the signed app bundle and an `/Applications` symlink.
2. Generate the checksum:
   ```zsh
   shasum -a 256 Nulva-Clipboard-<version>.dmg
   ```
3. **Open the app from the finished DMG before you publish it.** Copy it to **Applications**, follow the exact instructions in `README.md` and `https://getnulva.com/mac-clipboard`, and write down the macOS version. Passing tests do not prove that the app opens: macOS checks the required version only for app bundles.
   - `scripts/build_dmg.sh` stops when the version inside the program differs from `LSMinimumSystemVersion`.
   - In the README and the release notes, name only the macOS versions on which this build was opened.
4. Verify zero unexpected network connections using a local network monitor.

---

## 4. Publish GitHub Release

1. Tag the verified commit (`v0.9.0-beta.1`, etc.) and push the tag.
2. Create a GitHub Release on `nulva-app/nulva-clipboard`:
   - Mark `0.9.x beta` as **Pre-release**.
   - Attach the `.dmg` artifact.
   - Include: changelog highlights, the exact `SHA-256` checksum, macOS 15/26 first-run Gatekeeper instructions (for beta), and a link to `PRIVACY.md`.
3. *(Future `1.0.0+` with Sparkle 2)*: Sign the release archive with the EdDSA private key stored outside git and publish the updated static `appcast.xml` over HTTPS on `https://getnulva.com`.
