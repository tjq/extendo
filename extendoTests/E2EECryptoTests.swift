#if os(macOS)
import XCTest
import CryptoKit
@testable import extendo

/// Round-trip tests for the AES-GCM seal/open path and the PBKDF2-wrapped
/// pairing envelope. Pure crypto — no Keychain side effects, so these are
/// safe to run on a developer machine without polluting the login keychain.
final class E2EECryptoTests: XCTestCase {

    // MARK: - CryptoVault primitives

    func testSealOpenRoundTrip() throws {
        let key = SymmetricKey(size: .bits256)
        let plaintext = Data("hello clipboard".utf8)
        let cipher = try CryptoVault.seal(plaintext, with: key)
        XCTAssertNotEqual(cipher, plaintext, "Cipher should not equal plaintext")
        let recovered = try CryptoVault.open(cipher, with: key)
        XCTAssertEqual(recovered, plaintext)
    }

    func testOpenWithWrongKeyThrows() throws {
        let key = SymmetricKey(size: .bits256)
        let other = SymmetricKey(size: .bits256)
        let cipher = try CryptoVault.seal(Data("secret".utf8), with: key)
        XCTAssertThrowsError(try CryptoVault.open(cipher, with: other)) { error in
            // CryptoKit surfaces this as CryptoKitError.authenticationFailure;
            // we only care that *some* error is thrown rather than silent
            // garbage being returned.
            _ = error
        }
    }

    func testFingerprintIsStable() {
        let bytes = Data(repeating: 0x42, count: 32)
        let key = SymmetricKey(data: bytes)
        let f1 = CryptoVault.fingerprint(of: key)
        let f2 = CryptoVault.fingerprint(of: key)
        XCTAssertEqual(f1, f2)
        // SHA-256 of 32 0x42 bytes, first 8 bytes hex-encoded with `-`:
        // verifies we're actually hashing rather than echoing the key.
        XCTAssertFalse(f1.contains("42-42-42"), "Fingerprint must derive from a hash, not the key bytes")
    }

    func testFingerprintDiffersBetweenKeys() {
        let a = SymmetricKey(size: .bits256)
        let b = SymmetricKey(size: .bits256)
        XCTAssertNotEqual(
            CryptoVault.fingerprint(of: a),
            CryptoVault.fingerprint(of: b)
        )
    }

    // MARK: - PairingEnvelope

    /// PBKDF2 cost low enough that unit tests finish quickly. Production
    /// uses `PairingEnvelope.defaultIterations` (600k).
    private static let testIterations = 1_000

    func testEnvelopeUnwrapWithCorrectCodeReturnsOriginalKey() throws {
        let primary = SymmetricKey(size: .bits256)
        let code = "424242"
        let envelope = try PairingEnvelope.make(
            primaryKey: primary,
            code: code,
            iterations: Self.testIterations
        )
        let recovered = try envelope.unwrap(code: code)
        XCTAssertEqual(
            CryptoVault.fingerprint(of: primary),
            CryptoVault.fingerprint(of: recovered),
            "Unwrapped key must match the original by fingerprint"
        )
    }

    func testEnvelopeUnwrapWithWrongCodeThrowsWrongCode() throws {
        let primary = SymmetricKey(size: .bits256)
        let envelope = try PairingEnvelope.make(
            primaryKey: primary,
            code: "123456",
            iterations: Self.testIterations
        )
        XCTAssertThrowsError(try envelope.unwrap(code: "999999")) { error in
            guard let pairingError = error as? PairingEnvelopeError else {
                XCTFail("Expected PairingEnvelopeError, got \(error)")
                return
            }
            switch pairingError {
            case .wrongCode: break
            default: XCTFail("Expected .wrongCode, got \(pairingError)")
            }
        }
    }

    func testEnvelopeUnwrapAfterExpiryThrows() throws {
        let primary = SymmetricKey(size: .bits256)
        let envelope = try PairingEnvelope.make(
            primaryKey: primary,
            code: "555555",
            ttl: -1, // already expired
            iterations: Self.testIterations
        )
        XCTAssertThrowsError(try envelope.unwrap(code: "555555")) { error in
            guard let pairingError = error as? PairingEnvelopeError else {
                XCTFail("Expected PairingEnvelopeError, got \(error)")
                return
            }
            switch pairingError {
            case .expired: break
            default: XCTFail("Expected .expired, got \(pairingError)")
            }
        }
    }

    func testEnvelopeUsesFreshSaltEachCall() throws {
        let primary = SymmetricKey(size: .bits256)
        let a = try PairingEnvelope.make(
            primaryKey: primary,
            code: "111111",
            iterations: Self.testIterations
        )
        let b = try PairingEnvelope.make(
            primaryKey: primary,
            code: "111111",
            iterations: Self.testIterations
        )
        // Even with the same primary key + same code, two envelopes should
        // have different salts and therefore different wrappedKey bytes.
        XCTAssertNotEqual(a.salt, b.salt)
        XCTAssertNotEqual(a.wrappedKey, b.wrappedKey)
    }

    func testGenerate6DigitCodeShape() {
        for _ in 0..<200 {
            let code = PairingEnvelope.generate6DigitCode()
            XCTAssertEqual(code.count, 6, "Expected exactly 6 digits, got \(code)")
            XCTAssertTrue(code.allSatisfy(\.isNumber), "Expected all digits, got \(code)")
            let first = code.first.flatMap { Int(String($0)) } ?? -1
            XCTAssertGreaterThanOrEqual(first, 1, "Leading digit must not be zero (got \(code))")
        }
    }
}
#endif
