import SwiftUI

/// Everything to press looks and behaves like one of these. Tab reaches it whatever the system's keyboard setting says.
struct Press<Label: View>: View {
    enum Kind { case primary, secondary, plain }
    var kind = Kind.plain
    var corner = Theme.buttonCorner
    var padding: CGFloat = 0
    let action: () -> Void
    @ViewBuilder let label: Label
    @FocusState private var isFocused: Bool
    /// A click moves the focus too, but only the keyboard needs to see where it is.
    @State private var showsFocus = false

    var body: some View {
        let gap: CGFloat = kind == .plain ? 0 : 4
        Button(action: action) { label }
            .buttonStyle(Face(kind: kind, corner: corner, padding: padding))
            .focusable(interactions: .edit)
            .focused($isFocused)
            .onKeyPress(keys: [.return, .space], phases: .down) { _ in action(); return .handled }
            .onChange(of: isFocused) { showsFocus = isFocused && NSApp.currentEvent?.type == .keyDown }
            .focusEffectDisabled()
            // The system's own ring is hard to see on the yellow card.
            .overlay {
                if showsFocus {
                    Theme.box(corner + gap).strokeBorder(Theme.focus, lineWidth: 2.5).padding(-gap).allowsHitTesting(false)
                }
            }
    }

    private struct Face: ButtonStyle {
        let kind: Kind
        let corner: CGFloat
        let padding: CGFloat
        @State private var isHovered = false

        func makeBody(configuration: Configuration) -> some View {
            let shape = Theme.box(corner)
            configuration.label
                .font(kind == .plain ? nil : Theme.button)
                .foregroundStyle(kind == .primary ? Theme.panel : Theme.ink)
                .padding(.horizontal, padding + (kind == .secondary ? Theme.line : 0))
                .frame(minHeight: kind == .plain ? nil : Theme.target)
                .background {
                    shape.fill(kind == .primary ? Theme.ink : .clear)
                    shape.fill(kind == .primary ? Theme.panel : Theme.ink).opacity(configuration.isPressed ? 0.16 : isHovered ? 0.07 : 0)
                    if kind == .secondary { shape.strokeBorder(Theme.ink, lineWidth: Theme.line) }
                }
                .contentShape(shape)
                .onHoverAnywhere { isHovered = $0 }
        }
    }
}

extension Press where Label == Text {
    init(_ title: String, kind: Kind = .secondary, padding: CGFloat = 14, action: @escaping () -> Void) {
        self.init(kind: kind, padding: padding, action: action) { Text(title) }
    }
}

/// A filled box with the thin dark line. Two fills, because a stroke leaves a hairline between itself and the shadow.
struct Box: View {
    let corner: CGFloat
    let fill: Color

    var body: some View {
        Theme.box(corner).fill(Theme.ink)
        Theme.box(corner - Theme.line).fill(fill).padding(Theme.line)
    }
}

private struct FadeWhenCut: ViewModifier {
    @State private var isCut = false

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY < $0.contentSize.height - 1 } action: { isCut = $1 }
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(isCut ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 28)
                }
            }
    }
}

extension View {
    /// Shows that a scrolling list goes on below.
    func fadesWhenCut() -> some View { modifier(FadeWhenCut()) }

    /// `onHover` sleeps while another app is in front, which for Tempo is nearly always.
    func onHoverAnywhere(_ change: @escaping (Bool) -> Void) -> some View {
        background(HoverSensor(change: change))
    }

    /// "11m" is read out as minutes, not metres.
    func spokenLabel(_ parts: String...) -> some View {
        accessibilityLabel(spoken(parts.filter { !$0.isEmpty }.joined(separator: ", ")))
    }
}

func spoken(_ text: String) -> String {
    text.replacing(/\b(\d+)([mhd])\b/) { match in
        let unit = ["m": "minute", "h": "hour", "d": "day"][match.2]!
        return "\(match.1) \(unit)\(match.1 == "1" ? "" : "s")"
    }
}

private struct HoverSensor: NSViewRepresentable {
    let change: (Bool) -> Void

    func makeNSView(context: Context) -> Sensor { Sensor() }
    func updateNSView(_ view: Sensor, context: Context) { view.change = change }

    final class Sensor: NSView {
        var change: (Bool) -> Void = { _ in }

        init() {
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { change(true) }
        override func mouseExited(with event: NSEvent) { change(false) }
    }
}
