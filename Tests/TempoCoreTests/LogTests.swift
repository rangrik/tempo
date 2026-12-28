import Foundation
import Testing
import TempoCore

// Seam: tempo-emit writes the log and the app reads it, as two programs.
// Catches a format change on one side, and one bad line losing the rest.
@Test func logSurvivesARoundTripAndSkipsBadLines() throws {
    let event = Event(
        time: Date(timeIntervalSince1970: 1_797_973_200.25), source: .codex, session: "abc", kind: .needsPermission,
        reason: .permission, text: "Bash: git push\n\"now\" 🚀", folder: "/tmp/a b")
    let line = try Log.line(for: event)
    let log = Data("{\"time\":\"2026-1".utf8) + Data("\n{\"kind\":\"from_the_future\"}\n".utf8) + line
    #expect(line.count(where: { $0 == UInt8(ascii: "\n") }) == 1)
    #expect(Log.events(in: log) == [event])
}
