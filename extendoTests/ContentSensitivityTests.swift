import XCTest
@testable import extendo

final class ContentSensitivityTests: XCTestCase {

    // MARK: - Positive matches

    func testDetectsCreditCardNumber() {
        XCTAssertTrue(ContentSensitivity.categories(in: "4111 1111 1111 1111").contains(.creditCard))
        XCTAssertTrue(ContentSensitivity.categories(in: "4111-1111-1111-1111").contains(.creditCard))
        XCTAssertTrue(ContentSensitivity.categories(in: "Card: 4111111111111111").contains(.creditCard))
    }

    func testDetectsSSN() {
        XCTAssertTrue(ContentSensitivity.categories(in: "123-45-6789").contains(.ssn))
        XCTAssertTrue(ContentSensitivity.categories(in: "SSN is 987-65-4321").contains(.ssn))
    }

    func testDetectsJWT() {
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.signaturepartlongenough"
        XCTAssertTrue(ContentSensitivity.categories(in: jwt).contains(.jwt))
    }

    func testDetectsAWSAccessKey() {
        XCTAssertTrue(ContentSensitivity.categories(in: "AKIAIOSFODNN7EXAMPLE").contains(.awsAccessKey))
        XCTAssertTrue(ContentSensitivity.categories(in: "ASIAIOSFODNN7EXAMPLE").contains(.awsAccessKey))
    }

    func testDetectsGitHubToken() {
        let token = "ghp_" + String(repeating: "a", count: 36)
        XCTAssertTrue(ContentSensitivity.categories(in: token).contains(.githubToken))
    }

    func testDetectsAnthropicKey() {
        let key = "sk-ant-" + String(repeating: "a", count: 25)
        XCTAssertTrue(ContentSensitivity.categories(in: key).contains(.anthropicKey))
    }

    func testDetectsStripeKey() {
        let key = "sk_live_" + String(repeating: "a", count: 30)
        XCTAssertTrue(ContentSensitivity.categories(in: key).contains(.stripeKey))
    }

    func testDetectsSlackToken() {
        XCTAssertTrue(ContentSensitivity.categories(in: "xoxb-1234567890-abcdef").contains(.slackToken))
    }

    func testDetectsPrivateKeyHeader() {
        let pem = """
        -----BEGIN RSA PRIVATE KEY-----
        MIIEowIBAAKCAQEA...
        """
        XCTAssertTrue(ContentSensitivity.categories(in: pem).contains(.privateKey))
    }

    func testDetectsTOTPOnItsOwn() {
        XCTAssertTrue(ContentSensitivity.categories(in: "123456").contains(.totp))
        XCTAssertTrue(ContentSensitivity.categories(in: "  87654321 \n").contains(.totp))
    }

    func testDetectsGenericApiKeyAssignment() {
        let line = "API_KEY = 'abcdefghijklmnopqrstuvwxyz1234'"
        XCTAssertTrue(ContentSensitivity.categories(in: line).contains(.genericApiKey))
    }

    // MARK: - Negative cases

    func testDoesNotMatchOrdinaryText() {
        XCTAssertTrue(ContentSensitivity.categories(in: "hello world").isEmpty)
        XCTAssertTrue(ContentSensitivity.categories(in: "https://example.com/page").isEmpty)
        XCTAssertTrue(ContentSensitivity.categories(in: "import Foundation").isEmpty)
    }

    func testTOTPRequiresStandaloneCode() {
        // Inside a larger string, "123456" is not flagged as TOTP — that would
        // false-positive on every error code or PR number.
        let categories = ContentSensitivity.categories(in: "see issue 123456 for details")
        XCTAssertFalse(categories.contains(.totp))
    }

    func testEmptyAndOversizedInputReturnEmpty() {
        XCTAssertTrue(ContentSensitivity.categories(in: "").isEmpty)
        XCTAssertTrue(ContentSensitivity.categories(in: "   \n  ").isEmpty)
        let huge = String(repeating: "x", count: 128 * 1024)
        XCTAssertTrue(ContentSensitivity.categories(in: huge).isEmpty)
    }

    func testIsSensitiveConvenienceMatchesCategoriesEmptiness() {
        XCTAssertTrue(ContentSensitivity.isSensitive("4111 1111 1111 1111"))
        XCTAssertFalse(ContentSensitivity.isSensitive("not actually a secret"))
    }
}
