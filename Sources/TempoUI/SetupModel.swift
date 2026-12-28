import SwiftUI
import TempoCore

/// What the setup window shows a new person. The app sets it; the view reads it and calls `act`.
@MainActor @Observable
public final class SetupModel {
    public enum Page { case move, turnOn, finish }

    /// What only the person can do, in the order they are asked.
    public enum Step: String, Codable, CaseIterable, Sendable {
        case alerts, login, chats, codex, claude
        /// macOS tells Tempo when it is done, so the person doesn't have to.
        public var isSeen: Bool { self != .codex && self != .claude }
    }

    public enum Action: Equatable, Sendable {
        case move, stay, turnOn, close
        /// Take the person to where the step is done.
        case start(Step)
        /// The person says it is done, or doesn't want it.
        case settle(Step)
    }

    public var page = Page.turnOn
    /// The exact lines the button writes, shown above it.
    public var plan = ConnectPlan(files: [], isConnected: false)
    /// "ChatGPT and Claude". Empty when neither is on this Mac, or turning on leaves them out.
    public var chatApps = ""
    /// Only an app in its final place can.
    public var canOpenAtLogin = true
    public var opensAtLogin = true
    /// The steps this Mac needs, done or not.
    public var steps: [Step] = []
    public var done: Set<Step> = []
    /// Moving or turning on is under way.
    public var isBusy = false
    public var problem: String?
    @ObservationIgnored public var act: (Action) -> Void = { _ in }

    public init() {}

    public var left: [Step] { steps.filter { !done.contains($0) } }
}
