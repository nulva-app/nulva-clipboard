import CryptoKit
import Foundation
import Security

enum SafeFileName {
    static func validatedUUIDFilename(_ name: String?, ext: String) -> String? {
        guard let name, !name.isEmpty else { return nil }
        guard !name.contains("/"), !name.contains("\\"), !name.contains("..") else { return nil }
        let suffix = ".\(ext)"
        guard name.hasSuffix(suffix) else { return nil }
        let stem = String(name.dropLast(suffix.count))
        guard UUID(uuidString: stem) != nil else { return nil }
        return name
    }

    static func validatedUUIDFilename(_ name: String?, allowedExtensions: [String]) -> String? {
        for ext in allowedExtensions {
            if let valid = validatedUUIDFilename(name, ext: ext) {
                return valid
            }
        }
        return nil
    }

    static func makeUUIDFilename(id: UUID = UUID(), ext: String) -> String {
        "\(id.uuidString).\(ext)"
    }
}

enum KeychainLoadResult {
    case success(SymmetricKey)
    case accessDenied(OSStatus)
    case unavailable(OSStatus)
}

protocol KeychainKeyProviding {
    func readKey(service: String, account: String) -> (status: OSStatus, data: Data?)
    func saveKey(_ data: Data, service: String, account: String) -> OSStatus
    func deleteKey(service: String, account: String) -> OSStatus
}

struct SystemKeychainProvider: KeychainKeyProviding {
    func readKey(service: String, account: String) -> (status: OSStatus, data: Data?) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }

    func saveKey(_ data: Data, service: String, account: String) -> OSStatus {
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    func deleteKey(service: String, account: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        return SecItemDelete(query as CFDictionary)
    }
}

final class CryptoStorage {
    private static let magicHeader = Data("CLPH01".utf8)
    static let keychainService = "com.getnulva.clipboard.encryption"
    static let keychainAccount = "master-key-v1"
    static let legacyKeychainServiceEnvKey = "NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE"

    static func environmentLegacyKeychainService(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        guard let raw = environment[legacyKeychainServiceEnvKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private let key: SymmetricKey?
    let isKeychainBacked: Bool
    /// True when Keychain denied access / is locked or key is missing for existing encrypted history.
    /// In this state, the store MUST NOT overwrite metadata.enc or delete any encrypted blobs/images.
    let isKeyAccessBlocked: Bool
    let lastKeychainStatus: OSStatus

    init(
        baseDirectory: URL,
        overrideKey: SymmetricKey? = nil,
        simulateKeychainDenied: Bool = false,
        keychainProvider: KeychainKeyProviding = SystemKeychainProvider(),
        keychainService: String = CryptoStorage.keychainService,
        legacyKeychainService: String? = CryptoStorage.environmentLegacyKeychainService()
    ) {
        let fm = FileManager.default
        let hasExistingEncryptedData =
            fm.fileExists(atPath: baseDirectory.appendingPathComponent("metadata.enc").path) ||
            fm.fileExists(atPath: baseDirectory.appendingPathComponent("metadata.prev.enc").path)

        if simulateKeychainDenied {
            self.key = nil
            self.isKeychainBacked = false
            self.isKeyAccessBlocked = true
            self.lastKeychainStatus = errSecAuthFailed
            return
        }

        if let overrideKey {
            self.key = overrideKey
            self.isKeychainBacked = false
            self.isKeyAccessBlocked = false
            self.lastKeychainStatus = errSecSuccess
            return
        }

        switch Self.loadOrCreateKeychainKey(
            provider: keychainProvider,
            primaryService: keychainService,
            legacyService: legacyKeychainService,
            allowCreateIfMissing: !hasExistingEncryptedData
        ) {
        case .success(let kcKey):
            self.key = kcKey
            self.isKeychainBacked = true
            self.isKeyAccessBlocked = false
            self.lastKeychainStatus = errSecSuccess
        case .accessDenied(let status):
            // Never silently generate a new .local_key that would wipe existing pinned history.
            self.key = nil
            self.isKeychainBacked = false
            self.isKeyAccessBlocked = true
            self.lastKeychainStatus = status
        case .unavailable(let status):
            if hasExistingEncryptedData {
                // If an existing database was created with Keychain (no .local_key present), refuse to invent a new key.
                let localKeyURL = baseDirectory.appendingPathComponent(".local_key")
                if let existing = try? Data(contentsOf: localKeyURL), existing.count == 32 {
                    self.key = SymmetricKey(data: existing)
                    self.isKeychainBacked = false
                    self.isKeyAccessBlocked = false
                    self.lastKeychainStatus = status
                } else {
                    self.key = nil
                    self.isKeychainBacked = false
                    self.isKeyAccessBlocked = true
                    self.lastKeychainStatus = status
                }
            } else {
                // Clean headless/sandbox install without Keychain daemon: allow restricted 0600 fallback.
                self.key = Self.loadOrCreateFallbackLocalKey(in: baseDirectory)
                self.isKeychainBacked = false
                self.isKeyAccessBlocked = false
                self.lastKeychainStatus = status
            }
        }
    }

    func encrypt(_ plaintext: Data) throws -> Data {
        guard let key else {
            throw NSError(domain: "NulvaClipboardCrypto", code: 3)
        }
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw NSError(domain: "NulvaClipboardCrypto", code: 1)
        }
        var out = Data(capacity: Self.magicHeader.count + combined.count)
        out.append(Self.magicHeader)
        out.append(combined)
        return out
    }

    func decrypt(_ blob: Data) throws -> Data {
        guard let key else {
            throw NSError(domain: "NulvaClipboardCrypto", code: 3)
        }
        guard blob.count > Self.magicHeader.count,
              blob.prefix(Self.magicHeader.count) == Self.magicHeader else {
            throw NSError(domain: "NulvaClipboardCrypto", code: 2)
        }
        let payload = blob.dropFirst(Self.magicHeader.count)
        let box = try AES.GCM.SealedBox(combined: payload)
        return try AES.GCM.open(box, using: key)
    }

    func isEncryptedFormat(_ data: Data) -> Bool {
        data.count > Self.magicHeader.count && data.prefix(Self.magicHeader.count) == Self.magicHeader
    }

    func writeEncrypted(_ plaintext: Data, to destinationURL: URL) throws {
        let ciphertext = try encrypt(plaintext)
        try Self.writeAtomicRestricted(ciphertext, to: destinationURL)
    }

    func readDecrypted(from url: URL) throws -> Data {
        let data = try Data(contentsOf: url)
        return try decrypt(data)
    }

    static func hardenDirectory(_ dirURL: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o700))], ofItemAtPath: dirURL.path)

        var mutableURL = dirURL.resolvingSymlinksInPath()
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)

        if let plistData = try? PropertyListSerialization.data(
            fromPropertyList: "com.apple.backupd",
            format: .binary,
            options: 0
        ) {
            plistData.withUnsafeBytes { rawBuf in
                if let ptr = rawBuf.baseAddress {
                    _ = setxattr(mutableURL.path, "com.apple.metadata:com_apple_backup_excludeItem", ptr, rawBuf.count, 0, 0)
                }
            }
        }

        let noIndex = dirURL.appendingPathComponent(".metadata_never_index")
        if !fm.fileExists(atPath: noIndex.path) {
            try? writeAtomicRestricted(Data(), to: noIndex)
        }
    }

    static func hardenSubdirectory(_ dirURL: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: NSNumber(value: Int16(0o700))], ofItemAtPath: dirURL.path)
    }

    static func writeAtomicRestricted(_ data: Data, to destinationURL: URL) throws {
        let dir = destinationURL.deletingLastPathComponent()
        let tmpName = ".tmp-\(UUID().uuidString)"
        let tmpURL = dir.appendingPathComponent(tmpName)

        let fd = open(tmpURL.path, O_CREAT | O_WRONLY | O_TRUNC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        var writeError: Error?
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var remaining = rawBuf.count
            var offset = 0
            while remaining > 0 {
                let written = write(fd, base.advanced(by: offset), remaining)
                if written < 0 {
                    if errno == EINTR { continue }
                    writeError = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    break
                }
                offset += written
                remaining -= written
            }
        }
        _ = fchmod(fd, S_IRUSR | S_IWUSR)
        close(fd)

        if let writeError {
            unlink(tmpURL.path)
            throw writeError
        }

        if rename(tmpURL.path, destinationURL.path) != 0 {
            let err = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            unlink(tmpURL.path)
            throw err
        }
    }

    private static func isAccessDeniedStatus(_ status: OSStatus) -> Bool {
        status == errSecAuthFailed ||
        status == errSecUserCanceled ||
        status == errSecInteractionNotAllowed
    }

    private static func loadOrCreateKeychainKey(
        provider: KeychainKeyProviding,
        primaryService: String,
        legacyService: String?,
        allowCreateIfMissing: Bool
    ) -> KeychainLoadResult {
        let primaryRead = provider.readKey(service: primaryService, account: keychainAccount)
        if primaryRead.status == errSecSuccess, let keyData = primaryRead.data, keyData.count == 32 {
            return .success(SymmetricKey(data: keyData))
        }

        if isAccessDeniedStatus(primaryRead.status) {
            return .accessDenied(primaryRead.status)
        }

        if primaryRead.status == errSecItemNotFound {
            // Stage 2 migration hook: if a legacy service name is provided, migrate the existing key cleanly.
            if let legacyService, !legacyService.isEmpty, legacyService != primaryService {
                let legacyRead = provider.readKey(service: legacyService, account: keychainAccount)
                if legacyRead.status == errSecSuccess, let legacyData = legacyRead.data, legacyData.count == 32 {
                    let migrateStatus = provider.saveKey(legacyData, service: primaryService, account: keychainAccount)
                    if migrateStatus == errSecSuccess || migrateStatus == errSecDuplicateItem {
                        _ = provider.deleteKey(service: legacyService, account: keychainAccount)
                        return .success(SymmetricKey(data: legacyData))
                    }
                    if isAccessDeniedStatus(migrateStatus) {
                        return .accessDenied(migrateStatus)
                    }
                    // Keep working with the legacy key without deleting it so existing history remains accessible.
                    return .success(SymmetricKey(data: legacyData))
                }
                if isAccessDeniedStatus(legacyRead.status) {
                    return .accessDenied(legacyRead.status)
                }
            }

            guard allowCreateIfMissing else {
                return .accessDenied(primaryRead.status)
            }
            let newKey = SymmetricKey(size: .bits256)
            let keyData = newKey.withUnsafeBytes { Data($0) }
            let addStatus = provider.saveKey(keyData, service: primaryService, account: keychainAccount)
            if addStatus == errSecSuccess {
                return .success(newKey)
            }
            if isAccessDeniedStatus(addStatus) {
                return .accessDenied(addStatus)
            }
            return .unavailable(addStatus)
        }
        return .unavailable(primaryRead.status)
    }

    private static func loadOrCreateFallbackLocalKey(in baseDirectory: URL) -> SymmetricKey {
        hardenDirectory(baseDirectory)
        let keyFile = baseDirectory.appendingPathComponent(".local_key")
        if let existing = try? Data(contentsOf: keyFile), existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        try? writeAtomicRestricted(keyData, to: keyFile)
        return newKey
    }
}
