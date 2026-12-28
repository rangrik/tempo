import Foundation
import TempoCore

enum Words {
    /// One line, cut between words.
    static func short(_ text: String, _ limit: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > limit else { return line }
        let cut = line.prefix(limit - 1)
        let end = cut.lastIndex(of: " ").flatMap { cut.distance(from: cut.startIndex, to: $0) > limit / 2 ? $0 : nil } ?? cut.endIndex
        return cut[..<end] + "…"
    }

    /// How a closing message starts: its first sentence, and the next one too while that is only a word or two.
    static func lead(_ message: String) -> String? {
        // Markdown's marks say nothing on a plain line.
        let line = short(message.filter { !"*`#".contains($0) }, .max)
        let end = line.indices.dropFirst(30).first { ".?!".contains(line[$0]) && line[line.index(after: $0)...].first ?? " " == " " }
        let lead = short(String(end.map { line[...$0] } ?? line[...]), 140)
        return lead.isEmpty ? nil : lead
    }

    /// Without capitals, accents or spare spaces, so that "resume" finds "Résumé" and "tempo" is the project "Tempo".
    static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "6m", "19h", "3d"
    static func time(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int(seconds / 60))
        return minutes < 60 ? "\(minutes)m" : minutes < 24 * 60 ? "\(minutes / 60)h" : "\(minutes / 60 / 24)d"
    }

    /// The one line that asks something of the person.
    static func ask(_ item: Item) -> String {
        switch item.reason {
        case .permission:
            guard let action = item.ask else { return "Approve an action?" }
            return action.hasSuffix("?") ? action : "Approve \(action)?"
        case .error: return item.ask ?? "It stopped on an error."
        case .review: return item.ask ?? "Ready for your review."
        case .question, nil: return item.ask ?? "It asked you something."
        }
    }

    /// What an ask with no words of its own wants, for the small line over its chat's title.
    static func want(_ reason: Reason?) -> String {
        switch reason {
        case .permission: "wants your OK"
        case .error: "stopped on an error"
        case .review: "ready for you to look"
        case .question, nil: "has a question"
        }
    }

    /// "ledger, atlas-web and Tempo"
    static func list(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}
