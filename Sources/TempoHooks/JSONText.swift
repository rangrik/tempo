import Foundation

/// JSON that keeps the text of every part it doesn't change, so an edit to a settings file touches only its own lines.
struct JSONText {
    indirect enum Node {
        /// Exactly as it is in the file.
        case text(String, Node)
        case object([(key: String, value: Node)])
        case array([Node])
        case scalar(String)
    }

    var root: Node
    private var before = ""
    private var after = "\n"
    private var indent = "  "

    init(_ root: Node) { self.root = root }

    init(parsing text: String) throws {
        var parser = Parser(bytes: Array(text.utf8))
        parser.skipSpace()
        let start = parser.at
        root = try parser.node()
        let end = parser.at
        parser.skipSpace()
        guard parser.at == parser.bytes.count else { throw NotJSON() }
        before = parser.string(0..<start)
        after = parser.string(end..<parser.bytes.count)
        if let found = text.firstMatch(of: /\n([ \t]+)"/) { indent = String(found.1) }
    }

    var text: String { before + write(root, depth: 0) + after }

    private func write(_ node: Node, depth: Int) -> String {
        func lines(_ open: String, _ parts: [String], _ close: String) -> String {
            if parts.isEmpty { return open + close }
            let margin = "\n" + String(repeating: indent, count: depth)
            return open + parts.map { margin + indent + $0 }.joined(separator: ",") + margin + close
        }
        switch node {
        case .text(let text, _), .scalar(let text): return text
        case .object(let members): return lines("{", members.map { "\(Node.string($0.key)): \(write($0.value, depth: depth + 1))" }, "}")
        case .array(let items): return lines("[", items.map { write($0, depth: depth + 1) }, "]")
        }
    }

    struct NotJSON: Error {}

    private struct Parser {
        let bytes: [UInt8]
        var at = 0

        func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

        mutating func skipSpace() {
            while at < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[at]) { at += 1 }
        }

        mutating func take(_ character: Character) -> Bool {
            skipSpace()
            guard at < bytes.count, bytes[at] == character.asciiValue else { return false }
            at += 1
            return true
        }

        mutating func node() throws -> Node {
            skipSpace()
            let start = at
            let found: Node
            if take("{") {
                var members: [(key: String, value: Node)] = []
                if !take("}") {
                    repeat {
                        skipSpace()
                        guard let key = try scalar().string, take(":") else { throw NotJSON() }
                        members.append((key, try node()))
                    } while take(",")
                    guard take("}") else { throw NotJSON() }
                }
                found = .object(members)
            } else if take("[") {
                var items: [Node] = []
                if !take("]") {
                    repeat { items.append(try node()) } while take(",")
                    guard take("]") else { throw NotJSON() }
                }
                found = .array(items)
            } else {
                return try scalar()
            }
            return .text(string(start..<at), found)
        }

        private mutating func scalar() throws -> Node {
            let start = at
            if at < bytes.count, bytes[at] == UInt8(ascii: "\"") {
                at += 1
                while at < bytes.count, bytes[at] != UInt8(ascii: "\"") { at += bytes[at] == UInt8(ascii: "\\") ? 2 : 1 }
                at += 1
            } else {
                while at < bytes.count, !" \t\n\r,]}:".utf8.contains(bytes[at]) { at += 1 }
            }
            guard at <= bytes.count, at > start else { throw NotJSON() }
            let text = string(start..<at)
            // Leaves the fine rules of numbers, words and escapes to Foundation.
            _ = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)
            return .scalar(text)
        }
    }
}

extension JSONText.Node {
    static func string(_ value: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }

    private var plain: Self { if case .text(_, let node) = self { node } else { self } }

    var string: String? {
        guard case .scalar(let text) = self else { return nil }
        return try? JSONDecoder().decode(String.self, from: Data(text.utf8))
    }

    var members: [(key: String, value: Self)]? { if case .object(let members) = plain { members } else { nil } }
    var items: [Self]? { if case .array(let items) = plain { items } else { nil } }

    /// Setting nil takes the key out.
    subscript(key: String) -> Self? {
        get { members?.last { $0.key == key }?.value }
        set {
            var all = members ?? []
            let place = all.lastIndex { $0.key == key }
            if let newValue {
                if let place { all[place].value = newValue } else { all.append((key, newValue)) }
            } else {
                all.removeAll { $0.key == key }
            }
            self = .object(all)
        }
    }

    /// The same content, whatever the order of keys and the spacing.
    func means(_ other: Self) -> Bool {
        func value(_ node: Self) -> NSObject? {
            try? JSONSerialization.jsonObject(with: Data(JSONText(node).text.utf8), options: .fragmentsAllowed) as? NSObject
        }
        return value(self) == value(other)
    }
}
