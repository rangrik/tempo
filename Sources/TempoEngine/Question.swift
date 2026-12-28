import Foundation

/// Finds the question an agent's closing message ends on.
enum Question {
    private static let phrases = ["let me know", "should i", "shall i", "want me to", "would you like", "please confirm"]
    private static let closers: Set<Character> = ["\"", "'", "”", "’", ")", "*", "_", "`"]

    // By hand, not with Regex: every finished conversation is read again on each redraw.
    static func find(in message: String) -> String? {
        let prose = message.components(separatedBy: "```").enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element).joined(separator: "\n")
        let lines = prose.split(whereSeparator: \.isNewline).map { $0.drop(while: \.isWhitespace) }.filter { !$0.isEmpty }
        // "Which one?" is often followed by a list of choices, which must not push it out of the last two sentences.
        return asked(in: lines) ?? asked(in: lines.filter { withoutBullet($0) == nil })
    }

    private static func asked(in lines: [Substring]) -> String? {
        let ending = lines.suffix(2).flatMap { sentences(in: withoutBullet($0) ?? $0) }.suffix(2)
        let found = ending.last { trimmed($0).last == "?" } ?? ending.last { sentence in
            let words = " " + sentence.lowercased().map { $0.isLetter ? String($0) : " " }.joined() + " "
            return phrases.contains { words.contains(" \($0) ") }
        }
        return found.map { $0.filter { $0 != "*" && $0 != "`" }.trimmingCharacters(in: .whitespaces) }
    }

    private static func sentences(in line: Substring) -> [Substring] {
        var found: [Substring] = []
        var start = line.startIndex
        for space in line.indices where line[space].isWhitespace {
            if let end = trimmed(line[start..<space]).last, ".?!".contains(end) {
                found.append(line[start..<space])
                start = line.index(after: space)
            }
        }
        return (found + [line[start...]]).filter { $0.contains { $0.isLetter } }
    }

    /// Without the marks that may close a sentence after its full stop.
    private static func trimmed(_ text: Substring) -> Substring {
        var text = text
        while let last = text.last, closers.contains(last) || last.isWhitespace { text.removeLast() }
        return text
    }

    /// The text after "- " or "2. ". Nil when it is not in a list.
    private static func withoutBullet(_ line: Substring) -> Substring? {
        guard let space = line.firstIndex(of: " ") else { return nil }
        let bullet = line[..<space]
        let isNumber = bullet.count > 1 && ".)".contains(bullet.last!) && bullet.dropLast().allSatisfy(\.isNumber)
        return isNumber || ["-", "*", "+", "•"].contains(bullet) ? line[line.index(after: space)...] : nil
    }
}
