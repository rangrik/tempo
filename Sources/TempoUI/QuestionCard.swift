import SwiftUI
import TempoCore

/// The oldest thing that needs the person.
struct QuestionCard: View {
    let card: Rail.Card
    /// False in the stack's card, where every ask shares one yellow box.
    var hasBox = true
    /// Its project, if it is in one, for the menu that mutes it.
    var project: String?
    let act: (RailAction) -> Void
    @State private var isHovered = false

    var body: some View {
        let isGuess = card.style == .guessed && hasBox
        let soft = isGuess ? Theme.soft : Theme.cardSoft
        let shape = Theme.box(Theme.cardCorner)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(spacing: 4) {
                    AppIcon(app: card.app)
                    Text(card.label).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(card.waited).fixedSize()
            }
            .font(Theme.tiny)
            .foregroundStyle(Theme.cardLabel)
            // The card's own label says this.
            .accessibilityHidden(true)
            Text(card.ask).font(Theme.question).lineLimit(6).fixedSize(horizontal: false, vertical: true).help(card.ask)
            // The icon says which agent, so only what else there is to know is left.
            let detail = AppIcon.image(card.app) == nil ? card.detail : card.note
            if !detail.isEmpty { Text(detail).font(Theme.small).foregroundStyle(soft).lineLimit(1) }
            buttons.padding(.top, 4)
        }
        .padding(hasBox ? EdgeInsets(top: 12 + Theme.line, leading: 12 + Theme.line, bottom: 14 + Theme.line, trailing: 12 + Theme.line) : EdgeInsets())
        .background {
            if isGuess {
                shape.strokeBorder(Theme.ink, style: StrokeStyle(lineWidth: Theme.line, dash: [3, 2.5]))
            } else if hasBox {
                Box(corner: Theme.cardCorner, fill: Theme.card)
            }
        }
        .contentShape(shape)
        .onHoverAnywhere { isHovered = $0 }
        .contextMenu { ItemMenu(id: card.id, canOpen: card.canOpen, isWaiting: true, project: project, act: act) }
        .onDeleteCommand { act(.handled(card.id)) }
        .accessibilityElement(children: .contain)
        .spokenLabel(card.label, card.waited)
    }

    @ViewBuilder private var buttons: some View {
        switch card.style {
        case .reported:
            HStack(spacing: 8) {
                open(padding: 18)
                button("Not now", .notNow(card.id), padding: 14)
                Spacer(minLength: 0)
                if isHovered { CheckButton(label: "Mark as handled") { act(.handled(card.id)) } }
            }
        case .guessed:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    open(padding: 16)
                    button("Not now", .notNow(card.id), padding: 12)
                }
                button("Not a question", .notAQuestion(card.id), padding: 12)
            }
        case .stillNeeded:
            HStack(spacing: 8) {
                open(padding: 14)
                button("Handled", .handled(card.id), padding: 12)
                button("Keep", .keep(card.id), padding: 12)
            }
        }
    }

    @ViewBuilder private func open(padding: CGFloat) -> some View {
        if card.canOpen {
            Press("Open", kind: .primary, padding: padding) { act(.open(card.id)) }
        }
    }

    private func button(_ title: String, _ action: RailAction, padding: CGFloat) -> some View {
        Press(title, padding: padding) { act(action) }
    }
}

/// Appears under the pointer. Delete, the menu and VoiceOver's actions do the same.
struct CheckButton: View {
    let label: String
    let press: () -> Void

    var body: some View {
        Press(action: press) {
            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).frame(width: Theme.target, height: Theme.target)
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Right-click, the same on the card and on a row.
struct ItemMenu: View {
    let id: Item.ID
    let canOpen: Bool
    let isWaiting: Bool
    var project: String?
    let act: (RailAction) -> Void

    var body: some View {
        if canOpen { Button("Open") { act(.open(id)) } }
        if isWaiting {
            Button("Not Now") { act(.notNow(id)) }
            Button("Mark as Handled") { act(.handled(id)) }
        }
        if let project {
            Divider()
            Button("Mute \(project)") { act(.mute(project)) }
        }
    }
}
