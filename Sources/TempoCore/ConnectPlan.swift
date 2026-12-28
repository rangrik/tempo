import Foundation

/// The exact change to each settings file. The person sees this first, and nothing is written without their click.
public struct ConnectPlan: Sendable, Equatable {
    public enum Purpose: Sendable { case connect, disconnect }

    /// Disconnecting is shown first too, so each has its own plan.
    public var purpose: Purpose
    public var files: [File]
    public var isConnected: Bool

    public init(purpose: Purpose = .connect, files: [File], isConnected: Bool) {
        self.purpose = purpose
        self.files = files
        self.isConnected = isConnected
    }

    public struct File: Sendable, Equatable, Identifiable {
        public var path: String
        public var tool: Source
        /// The file's text when the plan was made. Nil if there is no file. If it has changed by then, connecting stops.
        public var before: String?
        public var after: String
        /// The entries that go in, as the person sees them.
        public var added: String
        /// Entries that come out, such as those of the earlier web version.
        public var removed: String?
        /// Why this file is left alone.
        public var problem: String?
        /// Something the person has to do or know, such as trusting the hooks in Codex.
        public var note: String?
        public var id: String { path }

        public init(path: String, tool: Source, before: String?, after: String, added: String, removed: String? = nil, problem: String? = nil, note: String? = nil) {
            self.path = path
            self.tool = tool
            self.before = before
            self.after = after
            self.added = added
            self.removed = removed
            self.problem = problem
            self.note = note
        }
    }
}
