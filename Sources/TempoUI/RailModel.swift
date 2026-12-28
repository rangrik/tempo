import SwiftUI
import TempoCore

/// What is on screen. The app sets it; the views read it and call `act`.
@MainActor @Observable
public final class RailModel {
    public var rail: Rail
    public var isOpen: Bool
    public var style = RailStyle.headline
    /// The rail sits in a left corner, so the pill's other end is the one that shows.
    public var isOnLeft = false
    /// One line about trouble, or the answer to a press.
    public var notice: String?
    /// "Marked as handled". Shown with an Undo button.
    public var undoLabel: String?
    /// Set while there is a new version of Tempo.
    public var update: Update?
    /// Set while the person looks for an agent.
    public var found: Found?
    /// Set while the person looks at the connect panel.
    public var connectPlan: ConnectPlan?
    /// The rail says so and offers the connect panel.
    public var isConnected: Bool
    /// The apps on this Mac whose chats Tempo can follow: "ChatGPT and Claude".
    public var chatApps = ""
    /// The rail offers to follow them.
    public var offersChats = false
    public var followsChats = false
    /// The person wants it, but macOS hasn't been told yet.
    public var chatsNeedPermission = false
    /// The screen's room. A longer list scrolls inside the rail, and the question card stays in view.
    public var maxHeight: CGFloat = 900
    @ObservationIgnored public var act: (RailAction) -> Void

    public init(rail: Rail = Rail(), isOpen: Bool = true, isConnected: Bool = true, act: @escaping (RailAction) -> Void = { _ in }) {
        self.rail = rail
        self.isOpen = isOpen
        self.isConnected = isConnected
        self.act = act
    }
}
