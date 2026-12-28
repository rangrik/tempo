import Foundation
import TempoCore
import TempoEngine
import TempoUI

/// What Tempo remembers between runs, in one file in its own folder.
struct SavedState: Codable, Equatable {
    var isOpen = true
    var marks: [Item.ID: Marks] = [:]
    /// The other Macs' last reports, so a restart still shows when they were last heard.
    var others: [Machine.ID: MachineReport] = [:]
    var sleeps: [DateInterval] = []
    var alertMemory: Engine.AlertMemory?
    /// Whether to follow the ChatGPT and Claude apps. Nil until the person answers the offer, which names them both.
    var followsChatApps: Bool?
    /// Where an earlier Tempo kept the rail.
    var corner: Corner?
    /// Nil until the person moves the rail.
    var spot: Spot?
    /// Nil until the person picks one in the menu.
    var style: RailStyle?
    /// What setup still wants from the person. Nil until they have been asked.
    var setupLeft: [SetupModel.Step]?

    private static func file(in home: Home) -> URL { home.folder.appending(path: "state.json") }

    static func load(from home: Home) -> SavedState {
        guard let data = try? Data(contentsOf: file(in: home)) else { return SavedState() }
        return (try? JSONDecoder().decode(SavedState.self, from: data)) ?? SavedState()
    }

    func save(to home: Home) throws {
        try FileManager.default.createDirectory(at: home.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = Self.file(in: home)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        // It holds short lines from prompts.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// The newest press wins, on whichever Mac it was made.
    mutating func merge(_ theirs: [Item.ID: Marks]) {
        marks.merge(theirs) { mine, new in new.changed > mine.changed ? new : mine }
    }

    mutating func forget(before limit: Date, keeping ids: Set<Item.ID>) {
        // A mute lasts until the person lifts it.
        marks = marks.filter { ids.contains($0.key) || $0.value.changed > limit || $0.value.muted != nil }
        others = others.filter { $0.value.sent > limit }
        sleeps.removeAll { $0.end < limit }
    }
}
