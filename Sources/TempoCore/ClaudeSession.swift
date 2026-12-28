import Foundation

/// What Claude Code notes about a running session, in a file for each. A hook isn't told these.
public struct ClaudeSession: Decodable, Sendable {
    public var sessionId: String
    public var pid: Int32?
    public var cwd: String?
    /// The title the person sees in the app.
    public var name: String?
    /// "busy" while it works.
    public var status: String?
    public var statusUpdatedAt: Double?
    /// "claude-desktop" in the Claude app.
    public var entrypoint: String?
    /// Its id in the Claude app on this Mac.
    public var hostSessionId: String?
    /// Its id on claude.ai, when it can be answered from anywhere.
    public var bridgeSessionId: String?
    public var updatedAt: Double?

    public static func all(in claudeFolder: URL) -> [ClaudeSession] {
        let files = (try? FileManager.default.contentsOfDirectory(at: claudeFolder.appending(path: "sessions"), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { try? JSONDecoder().decode(Self.self, from: Data(contentsOf: $0)) }
    }

    /// The notes are beside `projects`, which holds a folder of transcripts for each project.
    public static func noted(_ session: String, transcript: String) -> ClaudeSession? {
        let folder = URL(filePath: transcript).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        // One that crashed may have left an older note.
        return all(in: folder).filter { $0.sessionId == session }.max { $0.updatedAt ?? 0 < $1.updatedAt ?? 0 }
    }

    public var link: String? { Self.link(remote: bridgeSessionId, local: hostSessionId) }

    public static func link(remote: String?, local: String?) -> String? {
        remote.map { "https://claude.ai/code/\($0)" } ?? local.map { "claude://claude.ai/epitaxy/\($0)" }
    }
}
