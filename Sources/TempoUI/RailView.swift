import SwiftUI
import TempoCore

/// The rail, or the pill it collapses to. Sized to its content; the window follows.
public struct RailView: View {
    private let model: RailModel
    // Kept here so that collapsing to the pill doesn't fold everything again.
    @State private var unfolded: Set<Rail.Mark> = []
    @State private var footer: Footer.Kind?

    public init(model: RailModel) {
        self.model = model
    }

    public var body: some View {
        content
            .foregroundStyle(Theme.ink)
            .monospacedDigit()
            .padding(.bottom, Theme.shadow)
            // The look has one set of colours, for light and dark alike.
            .environment(\.colorScheme, .light)
            .onChange(of: model.undoLabel) { announce(model.undoLabel) }
            .onChange(of: model.notice) { announce(model.notice) }
    }

    @ViewBuilder private var content: some View {
        if !model.isOpen {
            switch model.style {
            case .headline: HeadlinePill(rail: model.rail, isOnLeft: model.isOnLeft) { model.act(.expand) }
            case .stack: StackPill(rail: model.rail, isOnLeft: model.isOnLeft) { model.act(.expand) }
            }
        } else if let plan = model.connectPlan {
            panel(width: Theme.connectWidth) { ConnectPanel(plan: plan, act: model.act) }
        } else if let found = model.found {
            panel(width: Theme.railWidth) {
                VStack(alignment: .leading, spacing: 4) {
                    FindView(found: found, act: model.act)
                    said
                }
                .padding(.bottom, 6)
            }
        } else {
            panel(width: Theme.railWidth) { rail }
        }
    }

    private func panel(width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(Theme.panelPadding + Theme.line)
            .frame(width: width)
            .frame(maxHeight: model.maxHeight - Theme.shadow)
            .outlined(corner: Theme.panelCorner)
    }

    private var rail: some View {
        let rail = model.rail, isHeadline = model.style == .headline
        // Headline's first ask stays in view above the list. The stack's is the top of its list.
        let card = isHeadline ? rail.card : nil
        // Headline's header says the news. The stack's headings say it, so its header only counts.
        let total = rail.rows.isEmpty ? rail.summary : isHeadline ? rail.news : rail.rows.count == 1 ? "1 agent" : "\(rail.rows.count) agents"
        return VStack(alignment: .leading, spacing: 4) {
            PanelHeader(badge: isHeadline ? Badge(state: rail.headline) : nil, summary: total, symbol: "minus", label: "Collapse to a pill", find: { model.act(.showFind) }) { model.act(.collapse) }
            if let card { QuestionCard(card: card, project: rail.project(of: card), act: model.act).id(card.id) }
            if !model.isConnected {
                Aside {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tempo can't hear the agents on this Mac yet.")
                        Press("Set up Tempo", kind: .primary) { model.act(.showConnect) }
                    }
                }
            }
            if model.offersChats && model.isConnected || model.chatsNeedPermission { chats }
            if rail.rows.count > (card == nil ? 0 : 1) || !rail.earlier.isEmpty || !rail.later.isEmpty || !rail.projects.isEmpty { list }
            said
            if let update = model.update { UpdateRow(update: update) { model.act(.update) } }
        }
        .padding(.bottom, 6)
    }

    /// The answer to a press, under the rail and under Find alike.
    @ViewBuilder private var said: some View {
        if let notice = model.notice {
            Text(notice).font(Theme.small).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.vertical, 6)
        }
        if let label = model.undoLabel { undo(label) }
    }

    private var chats: some View {
        Aside {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.offersChats
                    ? "Tempo can follow your chats in \(model.chatApps) too. It reads their titles and whether they are working, never the messages. macOS allows this under Accessibility, which covers every app, but Tempo looks only at \(model.chatApps)."
                    : "To follow your chats in \(model.chatApps), turn on Tempo in System Settings, under Privacy & Security, Accessibility.")
                HStack(spacing: 8) {
                    Press(model.offersChats ? "Follow chats" : "Ask again") { model.act(.followChats) }
                    Press("No thanks") { model.act(.skipChats) }
                }
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                switch model.style {
                case .headline: HeadlineList(rail: model.rail, unfolded: $unfolded, act: model.act)
                case .stack: StackList(rail: model.rail, unfolded: $unfolded, act: model.act)
                }
                Footer(rail: model.rail, hasWorking: model.style == .headline, open: $footer, act: model.act)
            }
        }
        .fadesWhenCut()
    }

    private func undo(_ label: String) -> some View {
        HStack(spacing: 8) {
            Text(label).font(Theme.small).lineLimit(2)
            Spacer(minLength: 0)
            Press("Undo") { model.act(.undo) }
                .keyboardShortcut("z")
        }
        .padding(.leading, 10)
        .padding(.top, 4)
    }

    private func announce(_ text: String?) {
        if let text { AccessibilityNotification.Announcement(text).post() }
    }
}

struct PanelHeader: View {
    /// Headline's card is headed by its pill's badge.
    var badge: Badge?
    let summary: String
    let symbol: String
    let label: String
    /// Only the rail can be searched.
    var find: (() -> Void)?
    let press: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            badge
            Text("Tempo").font(Theme.wordmark).accessibilityAddTraits(.isHeader)
            Text(summary).font(Theme.small).foregroundStyle(Theme.soft).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                if let find { RoundButton(symbol: "magnifyingglass", fill: Theme.done, label: "Find a task or an agent", press: find) }
                RoundButton(symbol: symbol, fill: symbol == "minus" ? Theme.collapse : Theme.stopped, label: label, press: press).keyboardShortcut(.cancelAction)
            }
        }
        .padding(.leading, badge == nil ? 10 : 4)
        .padding(.trailing, 8)
    }
}

/// Like the window buttons of macOS, in our own line and colours.
struct RoundButton: View {
    let symbol: String
    let fill: Color
    let label: String
    let press: () -> Void

    var body: some View {
        Press(action: press) {
            Image(systemName: symbol).font(.system(size: 9, weight: .black)).frame(width: 20, height: 20)
                .background(Box(corner: 10, fill: fill))
                .frame(width: 28, height: Theme.target)
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A dashed box for something to know rather than to do.
private struct Aside<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(Theme.small)
            .foregroundStyle(Theme.soft)
            .lineSpacing(2.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.box(Theme.cardCorner).strokeBorder(Theme.soft, style: StrokeStyle(lineWidth: 2, dash: [4, 3])))
    }
}
