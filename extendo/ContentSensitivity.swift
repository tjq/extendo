import Foundation

/// Pattern-based detection for clipboard contents that are likely sensitive.
///
/// These heuristics complement the explicit pasteboard-type / bundle-ID
/// denylists in `ClipboardItem`: they fire on the *content* of plain-text
/// items copied from apps that don't bother to mark their pasteboards as
/// transient (Terminal, browsers, Slack, etc.).
///
/// The classifier is intentionally conservative: it does not block capture
/// of these items into local history (a user copying their own credit card
/// to paste it into a checkout flow is normal). Instead, callers use the
/// result to decide whether to *sync* an item off-device.
public enum ContentSensitivity {
    public enum Category: String, Codable, CaseIterable {
        case creditCard
        case ssn
        case jwt
        case awsAccessKey
        case githubToken
        case privateKey
        case totp
        case anthropicKey
        case openaiKey
        case stripeKey
        case slackToken
        case genericApiKey
    }

    private struct Pattern {
        let category: Category
        let regex: NSRegularExpression
        /// If true, the match must consume the entire trimmed text (used for
        /// short standalone codes like TOTP where the whole clipboard is the
        /// secret).
        let mustBeWhole: Bool
    }

    private static let patterns: [Pattern] = {
        func compile(_ source: String) -> NSRegularExpression {
            // swiftlint:disable:next force_try
            try! NSRegularExpression(pattern: source, options: [.anchorsMatchLines])
        }

        return [
            // Credit cards: 13–19 digits, optionally grouped by spaces/hyphens.
            // We don't apply Luhn here — pattern matches what people actually
            // copy (formatted) without burning regex time on validation.
            Pattern(
                category: .creditCard,
                regex: compile(#"\b(?:\d[ -]?){12,18}\d\b"#),
                mustBeWhole: false
            ),
            // US SSN
            Pattern(
                category: .ssn,
                regex: compile(#"\b\d{3}-\d{2}-\d{4}\b"#),
                mustBeWhole: false
            ),
            // JWTs (three base64url segments)
            Pattern(
                category: .jwt,
                regex: compile(#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#),
                mustBeWhole: false
            ),
            // AWS access key IDs
            Pattern(
                category: .awsAccessKey,
                regex: compile(#"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
                mustBeWhole: false
            ),
            // GitHub personal access tokens / fine-grained tokens
            Pattern(
                category: .githubToken,
                regex: compile(#"\b(?:ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{82}|gho_[A-Za-z0-9]{36}|ghu_[A-Za-z0-9]{36}|ghs_[A-Za-z0-9]{36}|ghr_[A-Za-z0-9]{36})\b"#),
                mustBeWhole: false
            ),
            // Anthropic API keys
            Pattern(
                category: .anthropicKey,
                regex: compile(#"\bsk-ant-[A-Za-z0-9_-]{20,}\b"#),
                mustBeWhole: false
            ),
            // OpenAI API keys (legacy + project-scoped)
            Pattern(
                category: .openaiKey,
                regex: compile(#"\bsk-(?:proj-)?[A-Za-z0-9_-]{20,}\b"#),
                mustBeWhole: false
            ),
            // Stripe live/test keys
            Pattern(
                category: .stripeKey,
                regex: compile(#"\b(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{24,}\b"#),
                mustBeWhole: false
            ),
            // Slack tokens
            Pattern(
                category: .slackToken,
                regex: compile(#"\bxox[abprs]-[A-Za-z0-9-]{10,}\b"#),
                mustBeWhole: false
            ),
            // PEM-style private key blocks
            Pattern(
                category: .privateKey,
                regex: compile(#"-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY(?: BLOCK)?-----"#),
                mustBeWhole: false
            ),
            // 6–8 digit TOTP shown on its own (entire clipboard contents are
            // just the code).
            Pattern(
                category: .totp,
                regex: compile(#"^\d{6,8}$"#),
                mustBeWhole: true
            ),
            // Generic "looks like an API key" — capitalized prefix + long
            // entropy-looking tail. Deliberately last so the specific patterns
            // above win category labeling.
            Pattern(
                category: .genericApiKey,
                regex: compile(#"(?i)\b(?:api[_-]?key|secret|token|password)\s*[:=]\s*['""]?[A-Za-z0-9_\-]{20,}['""]?"#),
                mustBeWhole: false
            ),
        ]
    }()

    /// Returns every category that matched the given text. Empty if nothing
    /// matched. Callers that only need a yes/no can ask `isSensitive(_:)`.
    public static func categories(in text: String) -> Set<Category> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        // Skip absurdly large inputs — the regex engine can churn on these
        // and we'd rather miss a needle in a haystack than freeze the UI.
        guard trimmed.count <= 64 * 1024 else { return [] }

        let target = trimmed as NSString
        let range = NSRange(location: 0, length: target.length)

        var hits: Set<Category> = []
        for pattern in patterns {
            let match = pattern.regex.firstMatch(in: trimmed, options: [], range: range)
            guard let match = match else { continue }
            if pattern.mustBeWhole {
                if match.range == range {
                    hits.insert(pattern.category)
                }
            } else {
                hits.insert(pattern.category)
            }
        }
        return hits
    }

    public static func isSensitive(_ text: String) -> Bool {
        !categories(in: text).isEmpty
    }
}
