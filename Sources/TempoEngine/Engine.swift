import Foundation
import TempoCore

/// The rules of Tempo. Pure: the caller passes the clock and everything else in, so a log can be replayed in a test.
public enum Engine {
    static let minute: TimeInterval = 60
    static let day: TimeInterval = 24 * 3600

    public struct Surroundings: Sendable {
        public var now: Date
        public var machine: Machine
        /// Session to when its transcript last changed.
        public var transcriptChanged: [String: Date]
        /// Time asleep is not silence.
        public var sleeps: [DateInterval]
        /// Folders whose titles and text must not leave this Mac or show.
        public var privateFolders: [String]

        public init(now: Date, machine: Machine, transcriptChanged: [String: Date] = [:], sleeps: [DateInterval] = [], privateFolders: [String] = []) {
            self.now = now
            self.machine = machine
            self.transcriptChanged = transcriptChanged
            self.sleeps = sleeps
            self.privateFolders = privateFolders
        }
    }

    /// This Mac's log to one item for each conversation.
    public static func items(from events: [Event], in surroundings: Surroundings) -> [Item] {
        var conversations: [Item.ID: Conversation] = [:]
        // Hooks run side by side, so lines can land out of order.
        for event in events.sorted(by: { $0.time < $1.time }) {
            let id = "\(event.source.rawValue):\(event.session)"
            conversations[id, default: Conversation(id: id, first: event)].add(event)
        }
        return conversations.values.map { $0.item(in: surroundings) }.sorted { $0.id < $1.id }
    }

    /// Where a project's marks are kept, so that "tempo" the folder and "Tempo" on the other Mac are muted as one.
    public static func muteKey(_ project: String) -> String { "project:" + Words.plain(project) }

    /// A project's marks after it is muted or brought back.
    public static func marks(muting isMuted: Bool, old: Marks?, now: Date) -> Marks {
        Marks(changed: max(now, (old?.changed ?? now) + 1), muted: isMuted ? now : nil)
    }

    /// The person's press to the marks to keep. `old` is what the item had.
    public static func marks(after action: RailAction, on item: Item, old: Marks?, now: Date) -> Marks? {
        var marks = old ?? Marks(changed: now)
        // The newest press must win even if the other Mac's clock is ahead.
        marks.changed = max(now, marks.changed + 1)
        switch action {
        case .open: marks.opened = now
        case .notNow: marks.snoozedUntil = now + snooze
        case .handled: marks.handled = now
        case .keep: marks.kept = now
        case .notAQuestion:
            guard item.reason == .question, item.confidence == .inferred else { return nil }
            marks.notAQuestion = now
        case .bringBack:
            guard marks.snoozedUntil != nil else { return nil }
            marks.snoozedUntil = nil
        case .mute, .unmute, .undo, .collapse, .expand, .showConnect, .showDisconnect, .connect, .disconnect, .closePanel, .followChats, .skipChats, .showFind, .find, .closeFind, .update: return nil
        }
        return marks
    }
}
