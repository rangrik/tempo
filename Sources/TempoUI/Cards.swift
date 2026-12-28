import SwiftUI
import TempoCore

/// A mark and two lines: a small one that says where, with a time or a chevron at its end, then what.
/// For an ask, a result, a fold and a silent Mac. An agent with neither is a `RowFace`, with its title first.
struct TwoLines: View {
    /// Nil under a heading of the stack's card, which has the mark.
    var mark: Rail.Mark?
    /// The agent's app, whose icon leads the small line.
    var app: String?
    let top: String
    var time = ""
    /// Set on a fold, which shows a chevron where the time would be.
    var isDown: Bool?
    let main: String
    /// The colour of the small line above an ask or a result, whose main line is bold. Nil for anything else.
    var label: Color?
    /// What came back may take three lines.
    var lines = 1
    /// The check button is where the time was.
    var hidesTime = false

    /// Where the words start when the mark is in the heading above.
    static let indent: CGFloat = 46
    static let edge = 12 + Theme.line

    var body: some View {
        HStack(spacing: 10) {
            if let mark { MarkView(mark: mark, size: 20, moves: true) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        AppIcon(app: app)
                        Text(top)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let isDown { Chevron(isDown: isDown) } else { Text(time).fixedSize().opacity(hidesTime ? 0 : 1) }
                }
                .font(Theme.tiny)
                .foregroundStyle(label ?? Theme.soft)
                .lineLimit(1)
                // Longer words keep clear of the time, so the check button can take its place without moving one.
                Text(main).font(label == nil ? Theme.title : Theme.button).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, lines > 1 ? 24 : 0)
            }
            // One line stops short of the check button.
            .padding(.trailing, hidesTime && lines == 1 ? 30 : 0)
        }
        .padding(.leading, mark == nil ? Self.indent : 10)
        .padding(.trailing, Self.edge)
        .padding(.vertical, 4)
        .frame(minHeight: Theme.target)
    }
}

extension TwoLines {
    /// An ask: the chat it comes from, then what it asks.
    init(ask row: Rail.Row, hasMark: Bool = true, hidesTime: Bool = false) {
        self.init(mark: hasMark ? row.mark : nil, app: row.app, top: row.place, time: row.time, main: row.title, label: Theme.cardLabel, hidesTime: hidesTime)
    }

    /// Finished work: the chat it comes from, then what it came back with.
    init(result row: Rail.Row, hasMark: Bool = true, hidesTime: Bool = false) {
        self.init(mark: hasMark ? row.mark : nil, app: row.app, top: row.place, time: row.time, main: row.result ?? row.title, label: Theme.resultLabel, lines: 3, hidesTime: hidesTime)
    }
}

extension Rail.SilentMac {
    /// "Silent, with 3 agents"
    var news: String { "Silent, with \(agents) \(agents == 1 ? "agent" : "agents")" }
}

extension Binding<Set<Rail.Mark>> {
    /// Whether one state's fold is open.
    func has(_ mark: Rail.Mark) -> Binding<Bool> {
        Binding<Bool> { wrappedValue.contains(mark) } set: { if $0 { wrappedValue.insert(mark) } else { wrappedValue.remove(mark) } }
    }
}

/// The asks after the first, which has the buttons. Two show, and the rest wait behind "+3 more".
struct OtherAsks<Ask: View>: View {
    let asks: [Rail.Row]
    @Binding var showsAll: Bool
    let indent: CGFloat
    @ViewBuilder let ask: (Rail.Row) -> Ask

    var body: some View {
        let others = asks.dropFirst()
        ForEach(showsAll ? Array(others) : Array(others.prefix(2)), content: ask)
        if others.count > 2 {
            Press(corner: Theme.rowCorner) { showsAll.toggle() } label: {
                HStack(spacing: 4) {
                    Text(showsAll ? "Fewer" : "+\(others.count - 2) more")
                    Chevron(isDown: showsAll)
                    Spacer(minLength: 0)
                }
                .font(Theme.tiny)
                .foregroundStyle(Theme.cardLabel)
                .padding(.leading, indent)
                .frame(minHeight: Theme.target)
            }
            .accessibilityValue(showsAll ? "unfolded" : "folded")
        }
    }
}

/// Headline's card under its first ask. One list: the other asks, what came back and what went quiet.
struct HeadlineList: View {
    let rail: Rail
    @Binding var unfolded: Set<Rail.Mark>
    let act: (RailAction) -> Void

    var body: some View {
        ForEach(rail.byNews) { state in
            if state.mark == .needsYou {
                OtherAsks(asks: state.rows, showsAll: $unfolded.has(.needsYou), indent: 40) { row in
                    RowView(row: row, corner: Theme.cardCorner, act: act) { TwoLines(ask: row, hidesTime: $0).padding(.vertical, 3) }
                        .background(Box(corner: Theme.cardCorner, fill: Theme.card))
                }
            } else {
                if state.mark == .goneQuiet {
                    ForEach(rail.silentMacs) { mac in
                        TwoLines(mark: .goneQuiet, top: mac.name, time: mac.silentFor, main: mac.news)
                            .accessibilityElement(children: .ignore).spokenLabel(mac.name, mac.news, mac.silentFor)
                    }
                }
                let isOpen = $unfolded.has(state.mark), folds = rail.folds(state)
                if folds {
                    Press(corner: Theme.rowCorner) { isOpen.wrappedValue.toggle() } label: {
                        TwoLines(mark: state.mark, top: state.tally, isDown: isOpen.wrappedValue, main: state.projects)
                    }
                    .accessibilityLabel("\(state.tally), \(state.projects)")
                    .accessibilityValue(isOpen.wrappedValue ? "unfolded" : "folded")
                }
                if !folds || isOpen.wrappedValue {
                    ForEach(state.rows) { AgentRow(row: $0, hasBox: true, act: act) }
                }
            }
        }
    }
}

/// The stack's card: each row of the stack is a heading, with its agents under it.
struct StackList: View {
    let rail: Rail
    @Binding var unfolded: Set<Rail.Mark>
    let act: (RailAction) -> Void

    var body: some View {
        ForEach(rail.states) { state in
            let isAsks = state.mark == .needsYou, folds = rail.folds(state)
            let isOpen = $unfolded.has(state.mark)
            VStack(alignment: .leading, spacing: 0) {
                if folds {
                    // On a busy day a state is its heading and its projects, as on the stack.
                    Press(corner: Theme.rowCorner) { isOpen.wrappedValue.toggle() } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            heading(state, isDown: isOpen.wrappedValue)
                            if !isOpen.wrappedValue {
                                Text(state.projects).font(Theme.small).foregroundStyle(Theme.soft).lineLimit(1)
                                    .padding(.leading, TwoLines.indent).padding(.trailing, TwoLines.edge).padding(.bottom, 8)
                            }
                        }
                    }
                    .accessibilityLabel("\(state.tally), \(state.projects)")
                    .accessibilityValue(isOpen.wrappedValue ? "unfolded" : "folded")
                } else {
                    heading(state, isDown: nil)
                }
                if isAsks {
                    if let card = rail.card {
                        QuestionCard(card: card, hasBox: false, project: rail.project(of: card), act: act).id(card.id)
                            .padding(.leading, TwoLines.indent).padding(.trailing, TwoLines.edge).padding(.bottom, 8)
                    }
                    OtherAsks(asks: state.rows, showsAll: isOpen, indent: TwoLines.indent) { row in
                        Theme.cardLabel.opacity(0.22).frame(height: Theme.line).padding(.leading, TwoLines.indent).padding(.trailing, TwoLines.edge)
                        RowView(row: row, act: act) { TwoLines(ask: row, hasMark: false, hidesTime: $0) }
                    }
                } else if !folds || isOpen.wrappedValue {
                    ForEach(state.rows) { AgentRow(row: $0, hasMark: false, act: act) }
                }
            }
            .padding(.vertical, isAsks ? 3 : 0)
            .background { if isAsks { Box(corner: Theme.cardCorner, fill: Theme.card) } }
        }
    }

    private func heading(_ state: StateRows, isDown: Bool?) -> some View {
        // A silent Mac is why its agents went quiet, so the heading names it: as the word when they are all its own.
        let mac = state.mark == .goneQuiet ? rail.silentMacs.first : nil
        let isAllIts = mac?.agents == state.rows.count
        let word = mac.map { isAllIts ? "\($0.name) silent" : state.word } ?? state.word
        return HStack(spacing: 8) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    MarkView(mark: state.mark, size: 18)
                    Text(state.rows.count, format: .number).font(Theme.button).foregroundStyle(Theme.ink)
                }
                .frame(width: 37, alignment: .leading)
                Text(word).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let mac { Text(isAllIts ? mac.silentFor : "\(mac.name) silent \(mac.silentFor)").font(Theme.tiny).fixedSize() }
            if let isDown { Chevron(isDown: isDown) }
        }
        .font(Theme.label)
        .foregroundStyle(state.mark == .needsYou ? Theme.cardLabel : Theme.soft)
        .padding(.leading, 9)
        .padding(.trailing, TwoLines.edge)
        .frame(height: 34)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .spokenLabel("\(state.rows.count) \(word)", mac.map { isAllIts ? $0.silentFor : "\($0.name) silent, \($0.silentFor)" } ?? "")
        .accessibilityAddTraits(.isHeader)
    }
}
