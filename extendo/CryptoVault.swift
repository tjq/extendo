import Foundation
import CryptoKit
import Security

/// App-managed end-to-end encryption for extendo's CloudKit-synced clipboard
/// history. The "primary key" is a 256-bit symmetric key that lives in each
/// device's *local* Keychain (`kSecAttrSynchronizable = false`) and never
/// leaves except via the explicit pairing ceremony in `PairingEnvelope`.
///
/// This deliberately does NOT use iCloud Keychain: the v1.1.0 attempt at E2EE
/// via `CKRecord.encryptedValues` silently dropped records on devices where
/// iCloud Keychain wasn't enabled (managed devices, third-party password
/// managers, simulators, devices not yet approved into the keychain trust
/// circle). Local Keychain + an explicit pairing step makes the failure mode
/// visible and the trust model honest: lose every paired device and the
/// history is unrecoverable.
public enum CryptoVault {
    /// Identifies the row in the system Keychain. The service ties it to the
    /// app; the account name leaves room for future key rotation (a "v2"
    /// primary key would land at `"primary-v2"`).
    private static let service = "com.tjq.extendo.e2ee"
    private static let primaryAccount = "primary"

    // MARK: - Primary-key lifecycle

    /// Returns the device's current primary key, or `nil` if pairing hasn't
    /// happened on this device yet.
    public static func loadPrimaryKey() throws -> SymmetricKey? {
        var query = baseQuery(account: primaryAccount)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw CryptoVaultError.keychainMalformed
            }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            return nil
        default:
            throw CryptoVaultError.keychainStatus(status)
        }
    }

    /// Generates a fresh 256-bit key, persists it to the local Keychain, and
    /// returns it. If a key already exists this overwrites it — callers in
    /// the UI must confirm with the user before triggering a regeneration.
    @discardableResult
    public static func generateAndStorePrimaryKey() throws -> SymmetricKey {
        let key = SymmetricKey(size: .bits256)
        try store(key: key, account: primaryAccount)
        return key
    }

    /// Persists a key obtained from a successful pairing unwrap. Same storage
    /// path as `generateAndStorePrimaryKey()`, but the value comes from the
    /// Mac via the pairing envelope rather than from local entropy.
    public static func importPrimaryKey(_ key: SymmetricKey) throws {
        try store(key: key, account: primaryAccount)
    }

    /// Removes the primary key from this device's Keychain. After this call,
    /// `loadPrimaryKey()` returns `nil` and any records encrypted with the
    /// removed key become undecryptable on this device.
    public static func deletePrimaryKey() throws {
        let query = baseQuery(account: primaryAccount)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CryptoVaultError.keychainStatus(status)
        }
    }

    // MARK: - Encryption primitives

    /// Eight-byte SHA-256 prefix of a key, hex-encoded with `-` separators.
    /// Used as a `keyFingerprint` field on CloudKit records and surfaced in
    /// settings UI so the user can visually confirm Mac and iPhone share the
    /// same key after pairing.
    public static func fingerprint(of key: SymmetricKey) -> String {
        let digest = SHA256.hash(data: key.withUnsafeBytes { Data($0) })
        let bytes = Array(digest.prefix(8))
        return bytes.map { String(format: "%02X", $0) }.joined(separator: "-")
    }

    /// AES-256-GCM seal. Caller is responsible for keeping `key` alive only
    /// as long as needed; CryptoKit handles per-call nonce generation.
    public static func seal(_ data: Data, with key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.seal(data, using: key)
        guard let combined = box.combined else {
            // `combined` is non-nil only when the nonce is the default
            // 12-byte size; AES.GCM.seal(_:using:) always uses that, so this
            // branch is unreachable in practice.
            throw CryptoVaultError.sealEncoding
        }
        return combined
    }

    /// AES-256-GCM open. A wrong key surfaces as `AES.GCM.Error.authenticationFailure`
    /// from CryptoKit; we let that propagate so callers can show
    /// "wrong code" vs. "corrupted record" appropriately.
    public static func open(_ data: Data, with key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: data)
        return try AES.GCM.open(box, using: key)
    }

    // MARK: - Internals

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
    }

    private static func store(key: SymmetricKey, account: String) throws {
        let keyData = key.withUnsafeBytes { Data($0) }
        let query = baseQuery(account: account)

        var attributes = query
        attributes[kSecValueData as String] = keyData
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        switch addStatus {
        case errSecSuccess:
            return
        case errSecDuplicateItem:
            // Existing entry: overwrite the value only. Re-asserting the
            // accessibility class on update is harmless.
            let update: [String: Any] = [
                kSecValueData as String: keyData,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw CryptoVaultError.keychainStatus(updateStatus)
            }
        default:
            throw CryptoVaultError.keychainStatus(addStatus)
        }
    }
}

public enum CryptoVaultError: Error, CustomStringConvertible {
    case keychainStatus(OSStatus)
    case keychainMalformed
    case sealEncoding

    public var description: String {
        switch self {
        case .keychainStatus(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown"
            return "Keychain error \(status) (\(message))"
        case .keychainMalformed:
            return "Keychain returned an item without data"
        case .sealEncoding:
            return "AES-GCM sealed box did not produce a combined representation"
        }
    }
}
