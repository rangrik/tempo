import Foundation

/// Where Tempo keeps its files. `TEMPO_HOME` moves all of it, so tests and trial runs never touch the real one.
public struct Home: Sendable, Equatable {
    public var folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    public static var current: Home {
        if let path = ProcessInfo.processInfo.environment["TEMPO_HOME"], !path.isEmpty {
            return Home(folder: URL(filePath: path, directoryHint: .isDirectory))
        }
        return Home(folder: .homeDirectory.appending(path: ".tempo", directoryHint: .isDirectory))
    }

    // Not `events.jsonl` or `bin/tempo-emit`: a Mac may still have the web version's hooks writing there.
    public var log: URL { folder.appending(path: "activity.jsonl") }
    public var emitter: URL { folder.appending(path: "tempo-emit") }
    /// What chats said they need, until the app finds which chat each came from.
    public var asks: URL { folder.appending(path: "asks.jsonl") }
}
