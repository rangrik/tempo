import Foundation

/// Cuts text to what the design allows, after taking out anything that looks like a secret.
public enum CleanText {
    /// The start, on one line.
    public static func line(_ text: String, limit: Int) -> String? {
        // Secrets go first: half of one would no longer be recognised.
        let clean = hideSecrets(String(text.prefix(4000))).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if clean.isEmpty { return nil }
        return clean.count <= limit ? clean : clean.prefix(limit - 1) + "…"
    }

    /// The end, with its line breaks.
    public static func ending(_ text: String, limit: Int) -> String? {
        let clean = hideSecrets(String(text.suffix(4000))).trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return nil }
        return clean.count <= limit ? clean : "…" + clean.suffix(limit - 1)
    }

    /// The prompt without the blocks that programs put in front of it, such as a subagent's report or the open file.
    public static func typed(_ prompt: String) -> String {
        var text = replace(#"</?pasted_content[^>]*>"#, in: String(prompt.prefix(20000)), with: "")
        while let block = text.range(of: #"^\s*<([A-Za-z][\w-]*)[^>]*>[\s\S]*?</\1>"#, options: .regularExpression) {
            text.removeSubrange(block)
        }
        // A block cut off above has no end.
        return text.range(of: #"^\s*<[A-Za-z][\w-]*[^>]*>"#, options: .regularExpression) == nil ? text : ""
    }

    private static let secrets = [
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"#,
        // Keys with a known start.
        #"\b(sk|pk|rk|whsec)[-_](?=[\w-]{0,200}\d)[\w-]{12,}|\b(gh[a-z]_|github_pat_|npm_|hf_|dop_v1_|glpat-|tskey-|xox[a-z]-|xapp-|ya29\.|SG\.)[\w.-]{12,}|\b(AKIA|ASIA)[0-9A-Z]{12,}|\bAIza[\w-]{20,}|\beyJ[\w-]{8,}\.[\w.-]+"#,
        #"(?i:\bauthorization["']?\s*[:=]\s*["']?(\w+\s+)?[^\s"']+|\b(bearer|basic)\s+(?=\S*\d)[\w.~+/=-]{8,})"#,
        #"(?<=://)[^\s/:@]*:[^\s/@]+(?=@)"#,
        // password=…, "api_key": "…", --token …, password is …
        #"(?i:[\w-]{0,40}(password|passwd|passphrase|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|credential)s?["']?\s*[=:]\s*("[^"]*"|'[^']*'|[^\s"']+))"#,
        #"(?i:--?[\w-]{0,40}(password|passwd|passphrase|secret|token|api-?key)\s+("[^"]*"|'[^']*'|[^\s"']+))"#,
        #"(?i:\b(password|passphrase|passcode) is \S+)"#,
        // Long and random: mixed letters and digits, or hex.
        #"\b(?=[\w+=-]{0,200}[a-z])(?=[\w+=-]{0,200}[A-Z])(?=[\w+=-]{0,200}\d)[\w+=-]{32,}|\b[0-9a-fA-F]{32,}\b"#,
    ].joined(separator: "|")

    private static func hideSecrets(_ text: String) -> String { replace(secrets, in: text, with: "[hidden]") }

    private static func replace(_ pattern: String, in text: String, with new: String) -> String {
        text.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
    }
}
