import SwiftUI
import TempoCore

/// How the pill and the card are drawn. The person picks one in the menu.
public enum RailStyle: String, Codable, CaseIterable, Sendable {
    case headline = "Headline", stack = "Stack"
}

/// The agents in one state, as the stack and both cards list them.
struct StateRows: Identifiable {
    /// `needsYou` stands for the stopped ones too, as the counts do.
    let mark: Rail.Mark
    let rows: [Rail.Row]
    var id: Rail.Mark { mark }

    /// "ledger · atlas-web", each project once.
    var projects: String {
        rows.reduce(into: [String]()) { if !$0.contains($1.project) { $0.append($1.project) } }.joined(separator: " · ")
    }

    var word: String { mark == .needsYou && rows.count > 1 ? "need you" : mark.name }
    /// "3 need you"
    var tally: String { "\(rows.count) \(word)" }
}

extension Rail.Row {
    /// "ledger · Codex", or the agent alone for a chat in no project.
    var whereAndWho: String { [place, line].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// The small line. Beside the agent's icon the place is enough, and a chat in no project keeps its agent's name.
    @MainActor var small: String { AppIcon.image(app) == nil ? whereAndWho : place.isEmpty ? line : place }
}

extension Rail {
    /// Each state that has agents: what needs the person, then gone quiet, done and working.
    var states: [StateRows] {
        [Mark.needsYou, .goneQuiet, .done, .working].compactMap { mark in
            let rows = rows.filter { $0.mark == mark || mark == .needsYou && $0.mark == .stopped }
            return rows.isEmpty ? nil : StateRows(mark: mark, rows: rows)
        }
    }

    /// In the stack's card, working agents are one line until asked for. So are many quiet ones on a busy day, in both cards.
    /// The asks and what came back never fold.
    func folds(_ state: StateRows) -> Bool {
        switch state.mark {
        case .working: state.rows.count > 1
        case .goneQuiet: isBusy && state.rows.count > 2
        default: false
        }
    }

    /// The states that Headline lists. Work that finished comes before work that went quiet, which can stay so for days.
    /// Agents that only work are no news: they wait in a line at the bottom.
    var byNews: [StateRows] {
        let states = states
        return [Mark.needsYou, .done, .goneQuiet].compactMap { mark in states.first { $0.mark == mark } }
    }

    var working: [Row] { rows.filter { $0.mark == .working } }

    /// The one state the badge shows: the news, or else that work goes on.
    var headline: StateRows? { byNews.first ?? states.last }

    /// "2 need you · 1 done", for the card's header: what is news, or else the first state listed.
    var news: String {
        let states = byNews, new = states.filter { $0.mark == .needsYou || $0.mark == .done }
        return states.isEmpty ? unsure ?? "Nothing needs you" : (new.isEmpty ? Array(states.prefix(1)) : new).map(\.tally).joined(separator: " · ")
    }

    /// The project to mute from the question card's menu. Nil for a chat in no project.
    func project(of card: Card) -> String? { rows.first { $0.id == card.id && $0.canMute }?.project }
}

/// The end of the pill that stays on screen: one mark, grown. Only "needs you" carries a number.
struct Badge: View {
    /// Nil when nothing runs.
    let state: StateRows?
    private static let size: CGFloat = 30

    var body: some View {
        ZStack {
            switch state?.mark {
            case nil:
                Circle().strokeBorder(Theme.off, lineWidth: Theme.line)
                Circle().fill(Theme.off).frame(width: 7, height: 7)
            case .needsYou:
                Box(corner: Self.size / 2, fill: Theme.needsYou)
                Text(state?.rows.count ?? 0, format: .number).font(Theme.question)
            case let mark?:
                if mark == .goneQuiet {
                    Circle().strokeBorder(mark.ink, style: StrokeStyle(lineWidth: Theme.markLine, dash: [4, 4.6]))
                } else {
                    Box(corner: Self.size / 2, fill: mark.fill)
                }
                // The mark's own sign, from its 16-point square to this circle.
                let grow = Self.size / 13.2
                mark.sign.applying(CGAffineTransform(translationX: -1.4, y: -1.4).concatenating(CGAffineTransform(scaleX: grow, y: grow)))
                    .stroke(mark.ink, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityHidden(true)
    }
}

/// The pill that says the one thing to know, in two lines. Tucked, only its badge shows.
struct HeadlinePill: View {
    let rail: Rail
    /// In a left corner the badge is at the right end, which is the end that shows.
    let isOnLeft: Bool
    let press: () -> Void

    var body: some View {
        let state = rail.headline, isAsk = state?.mark == .needsYou
        let news = news(state)
        Press(corner: Theme.pillCorner, action: press) {
            HStack(spacing: 10) {
                if !isOnLeft { Badge(state: state) }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            AppIcon(app: news.app, size: 14)
                            Text(news.top)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(news.time).fixedSize()
                    }
                    .font(Theme.tiny)
                    .foregroundStyle(isAsk ? Theme.cardLabel : Theme.soft)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(news.what).font(state?.mark == .working ? Theme.title : Theme.button)
                            .foregroundStyle(state == nil ? Theme.soft : Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                        if news.more > 0 { Text("+\(news.more)").font(Theme.tiny).foregroundStyle(isAsk ? Theme.cardLabel : Theme.soft).fixedSize() }
                    }
                }
                .lineLimit(1)
                if isOnLeft { Badge(state: state) }
            }
            .padding(isOnLeft ? .trailing : .leading, 9)
            .padding(isOnLeft ? .leading : .trailing, 16)
            .frame(width: Theme.railWidth, height: Theme.pillHeight)
        }
        .outlined(corner: Theme.pillCorner, fill: isAsk ? Theme.card : Theme.panel)
        .spokenLabel("Open Tempo", state?.tally ?? "", news.top, news.what, news.time)
    }

    /// Where, how long and what, for the first agent in the state that the badge shows, and how many more it has.
    private func news(_ state: StateRows?) -> (app: String?, top: String, time: String, what: String, more: Int) {
        guard let state, let first = state.rows.first else {
            return (nil, rail.earlier.isEmpty ? "Tempo" : "\(rail.earlier.count) finished earlier", "", rail.unsure ?? "Nothing running", 0)
        }
        // A silent Mac is one thing to know, however many agents it has.
        if state.mark == .goneQuiet, let mac = rail.silentMacs.first {
            return (nil, mac.name, mac.silentFor, "Silent, with \(mac.agents) \(mac.agents == 1 ? "agent" : "agents")", 0)
        }
        // Work that goes on is no news, so the pill says the one thing to know about it.
        if state.mark == .working { return (nil, state.tally, "", rail.unsure ?? "Nothing needs you", 0) }
        return (first.app, state.mark == .needsYou || first.result != nil ? first.place : first.small, first.time, first.result ?? first.title, state.rows.count - 1)
    }
}

/// Every count down the screen's edge. Slid out, each row says where its agents are.
struct StackPill: View {
    let rail: Rail
    let isOnLeft: Bool
    let press: () -> Void
    private static let corner: CGFloat = 19

    var body: some View {
        let states = rail.states
        Press(corner: Self.corner, action: press) {
            VStack(spacing: 2) {
                ForEach(states) { state in
                    row(isAsk: state.mark == .needsYou) {
                        MarkView(mark: state.mark, size: 18)
                        Text(state.rows.count, format: .number)
                    } names: {
                        names(state)
                    }
                }
                if states.isEmpty {
                    row(isAsk: false) {
                        Circle().strokeBorder(Theme.off, lineWidth: Theme.line).frame(width: 14, height: 14).padding(2)
                    } names: {
                        Text(rail.unsure ?? "Nothing running").foregroundStyle(Theme.soft)
                    }
                }
            }
            .padding(6)
            .frame(width: Theme.stackWidth)
        }
        .outlined(corner: Self.corner)
        .spokenLabel((["Open Tempo"] + states.map(\.tally)).joined(separator: ", "))
    }

    /// The mark and its count sit at the end that shows.
    private func row(isAsk: Bool, @ViewBuilder cell: () -> some View, @ViewBuilder names: () -> some View) -> some View {
        let cell = HStack(spacing: 4) { cell() }.font(Theme.button).frame(width: 37, alignment: .leading)
        return HStack(spacing: 0) {
            if !isOnLeft { cell }
            names().font(Theme.small).lineLimit(1).frame(maxWidth: .infinity, alignment: isOnLeft ? .trailing : .leading)
            if isOnLeft { cell.padding(.leading, 8) }
        }
        .padding(isOnLeft ? .trailing : .leading, 5)
        .padding(isOnLeft ? .leading : .trailing, 10)
        .frame(height: 30)
        .background { if isAsk { Box(corner: 13, fill: Theme.card) } }
    }

    /// "atlas-web 9m · ledger 2m · +1" where time matters, and the projects alone where it doesn't.
    private func names(_ state: StateRows) -> Text {
        let soft = state.mark == .needsYou ? Theme.cardLabel : Theme.soft
        func time(_ text: String) -> Text { Text(" \(text)").font(Theme.tiny).foregroundStyle(soft) }
        if state.mark == .goneQuiet, let mac = rail.silentMacs.first { return Text("\(mac.name) silent\(time(mac.silentFor))") }
        if state.mark == .goneQuiet || state.mark == .working { return Text(state.projects) }
        let dot = Text(" · ").foregroundStyle(Theme.soft)
        // Each project once, with its longest wait, so two agents in one project don't read as a repeat.
        let firsts = state.rows.reduce(into: [Rail.Row]()) { firsts, row in
            if !firsts.contains(where: { $0.project == row.project }) { firsts.append(row) }
        }.prefix(2)
        var names = firsts.map { Text("\($0.project)\(time($0.time))") }
        if state.rows.count > firsts.count { names.append(Text("+\(state.rows.count - firsts.count)").font(Theme.tiny).foregroundStyle(soft)) }
        return names.dropFirst().reduce(names[0]) { Text("\($0)\(dot)\($1)") }
    }
}

extension View {
    /// A fill, a thin dark line, and a hard edge below.
    func outlined(corner: CGFloat, fill: Color = Theme.panel) -> some View {
        background(Box(corner: corner, fill: fill)).background(Theme.box(corner).fill(Theme.ink).offset(y: Theme.shadow))
    }
}
