import Foundation
import CryptoKit
import CommonCrypto

/// Wire format for moving the E2EE primary key from a paired device to a new
/// device via a short 6-digit code the user types in.
///
/// The Mac generates a random 6-digit code, derives a wrapping key with
/// PBKDF2 (≥600k iterations of HMAC-SHA256), seals the primary key under
/// that wrapping key with AES-GCM, and uploads the resulting envelope to a
/// well-known record in the user's iCloud private database. The iPhone
/// fetches that record, derives the same wrapping key from the typed code,
/// and unwraps. On success the iPhone stores the primary key in its own
/// local Keychain and deletes the envelope.
///
/// Trust model: a 6-digit code is only ~20 bits. An attacker who (a) has the
/// user's iCloud credentials AND (b) snapshots the envelope CKRecord during
/// the ≤5-minute pairing window can attempt to brute-force the code offline.
/// At 600k iterations on a single thread, 10⁶ attempts is ~3.5 days CPU; on
/// a modern GPU it's ~17 hours. Acceptable for a clipboard manager — anyone
/// meeting condition (a) already has many easier paths to read clipboard
/// history than attacking this code (iCloud Web, etc.).
public struct PairingEnvelope {
    public let wrappedKey: Data
    public let salt: Data
    public let iterations: Int
    public let expiresAt: Date

    public init(wrappedKey: Data, salt: Data, iterations: Int, expiresAt: Date) {
        self.wrappedKey = wrappedKey
        self.salt = salt
        self.iterations = iterations
        self.expiresAt = expiresAt
    }

    /// Default PBKDF2 cost. Stored on the envelope itself so we can bump it
    /// in a later version without breaking compat with envelopes-in-flight.
    public static let defaultIterations: Int = 600_000

    /// Default envelope TTL. The Mac deletes the envelope on user cancel or
    /// when this elapses; the iPhone refuses to unwrap once `expiresAt` is
    /// in the past.
    public static let defaultTTL: TimeInterval = 5 * 60

    // MARK: - Construction

    /// Wraps `primaryKey` under a key derived from `code`. Generates a fresh
    /// 16-byte salt for this envelope.
    public static func make(
        primaryKey: SymmetricKey,
        code: String,
        ttl: TimeInterval = defaultTTL,
        iterations: Int = defaultIterations
    ) throws -> PairingEnvelope {
        let salt = Self.randomBytes(count: 16)
        let wrappingKey = try deriveWrappingKey(
            code: code,
            salt: salt,
            iterations: iterations
        )
        let primaryKeyBytes = primaryKey.withUnsafeBytes { Data($0) }
        let wrappedKey = try CryptoVault.seal(primaryKeyBytes, with: wrappingKey)
        return PairingEnvelope(
            wrappedKey: wrappedKey,
            salt: salt,
            iterations: iterations,
            expiresAt: Date().addingTimeInterval(ttl)
        )
    }

    /// Attempts to recover the wrapped primary key using `code`. Throws
    /// `.expired` if `Date() > expiresAt`; throws `.wrongCode` on AES-GCM
    /// authentication failure (which is what a wrong code looks like).
    public func unwrap(code: String) throws -> SymmetricKey {
        if Date() > expiresAt {
            throw PairingEnvelopeError.expired
        }
        let wrappingKey = try Self.deriveWrappingKey(
            code: code,
            salt: salt,
            iterations: iterations
        )
        do {
            let primaryKeyData = try CryptoVault.open(wrappedKey, with: wrappingKey)
            return SymmetricKey(data: primaryKeyData)
        } catch {
            // CryptoKit reports auth-tag failures as
            // CryptoKitError.authenticationFailure. We collapse anything from
            // open(_:with:) into .wrongCode for the UI — a real corruption is
            // indistinguishable from a wrong code from the user's perspective.
            throw PairingEnvelopeError.wrongCode
        }
    }

    // MARK: - Code generation

    /// Six decimal digits, zero-padded. `100000…999999`-style codes (no
    /// leading-zero ambiguity) feel more natural to read on a Mac and type
    /// on an iPhone.
    public static func generate6DigitCode() -> String {
        let value = UInt32.random(in: 100_000...999_999)
        return String(value)
    }

    // MARK: - KDF

    /// PBKDF2-HMAC-SHA256 over UTF-8 bytes of `code`. Uses CommonCrypto
    /// directly — CryptoKit's HKDF is an expansion KDF, not a stretching
    /// KDF, and is not appropriate for low-entropy passwords.
    public static func deriveWrappingKey(
        code: String,
        salt: Data,
        iterations: Int
    ) throws -> SymmetricKey {
        guard let passwordData = code.data(using: .utf8) else {
            throw PairingEnvelopeError.codeEncoding
        }
        var derived = Data(count: 32)
        let status = derived.withUnsafeMutableBytes { derivedBuffer -> Int32 in
            passwordData.withUnsafeBytes { passwordBuffer -> Int32 in
                salt.withUnsafeBytes { saltBuffer -> Int32 in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBuffer.baseAddress?.assumingMemoryBound(to: Int8.self),
                        passwordData.count,
                        saltBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw PairingEnvelopeError.kdfFailed(Int(status))
        }
        return SymmetricKey(data: derived)
    }

    // MARK: - Internals

    private static func randomBytes(count: Int) -> Data {
        var bytes = Data(count: count)
        _ = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, count, buffer.baseAddress!)
        }
        return bytes
    }
}

public enum PairingEnvelopeError: Error, CustomStringConvertible {
    case expired
    case wrongCode
    case codeEncoding
    case kdfFailed(Int)

    public var description: String {
        switch self {
        case .expired: return "Pairing code expired"
        case .wrongCode: return "Wrong code"
        case .codeEncoding: return "Code couldn't be encoded as UTF-8"
        case .kdfFailed(let status): return "PBKDF2 failed (\(status))"
        }
    }
}
