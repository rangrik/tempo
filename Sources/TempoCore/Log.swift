import Foundation

/// The log's format: one JSON object on each line.
public enum Log {
    public static func line(for event: Event) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var box = encoder.singleValueContainer()
            try box.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return try encoder.encode(event) + Data("\n".utf8)
    }

    public static func append(_ event: Event, to home: Home) throws { try append(event, to: home.log) }

    public static func append(_ event: Event, to log: URL) throws {
        let line = try line(for: event)
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = open(log.path(percentEncoded: false), O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard file >= 0 else { return }
        defer { close(file) }
        // Waits while the app takes out old lines.
        flock(file, LOCK_EX)
        _ = line.withUnsafeBytes { write(file, $0.baseAddress, $0.count) }
    }

    /// Torn lines and lines from a newer Tempo are skipped.
    public static func events(in data: Data) -> [Event] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            return try Date(text, strategy: .iso8601)
        }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Event.self, from: $0) }
    }
}
