import SwiftUI
import TempoCore

extension Rail.Mark {
    var name: String {
        switch self {
        case .needsYou: "needs you"
        case .stopped: "stopped"
        case .goneQuiet: "gone quiet"
        case .done: "done"
        case .working: "working"
        case .past: "nothing waiting"
        }
    }

    var fill: Color {
        switch self {
        case .needsYou: Theme.needsYou
        case .stopped: Theme.stopped
        case .goneQuiet, .past: .clear
        case .done: Theme.done
        case .working: Theme.working
        }
    }

    var ink: Color { self == .goneQuiet || self == .past ? Theme.quietLine : Theme.ink }

    /// The sign inside the circle, on a 16-point square.
    var sign: Path {
        Path { path in
            func line(_ points: (CGFloat, CGFloat)...) { path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) }
            switch self {
            case .needsYou: line((8, 4.9), (8, 8.3)); line((8, 11), (8, 11.2))
            case .stopped: line((6, 6), (10, 10)); line((10, 6), (6, 10))
            case .goneQuiet: line((6.2, 8), (9.8, 8))
            // The tick of work that is done, without its colour.
            case .done, .past: line((5.3, 8.2), (7.2, 10.1), (10.8, 6))
            case .working: line((8, 4.9), (8, 8), (10.2, 9.5))
            }
        }
    }
}

/// One agent's state as a small round mark. Only a working one moves, and only where `moves` is set.
struct MarkView: View {
    let mark: Rail.Mark
    let size: CGFloat
    var moves = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let turns = moves && mark == .working && !reduceMotion
        Canvas { context, _ in
            context.scaleBy(x: size / 16, y: size / 16)
            let circle = Path(ellipseIn: CGRect(x: 2.5, y: 2.5, width: 11, height: 11))
            context.fill(circle, with: .color(mark.fill))
            context.stroke(circle, with: .color(mark.ink), style: StrokeStyle(lineWidth: Theme.markLine, dash: mark == .goneQuiet ? [2, 2.3] : []))
            if !turns {
                context.stroke(mark.sign, with: .color(mark.ink), style: StrokeStyle(lineWidth: Theme.markLine, lineCap: .round, lineJoin: .round))
            }
        }
        .overlay { if turns { TurningHands() } }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The clock's hands. Core Animation turns them outside this process, so an always-open rail costs no CPU.
private struct TurningHands: NSViewRepresentable {
    func makeNSView(context: Context) -> Hands { Hands() }
    func updateNSView(_ view: Hands, context: Context) {}

    final class Hands: NSView {
        private let hands = CAShapeLayer()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            hands.path = Rail.Mark.working.sign.cgPath
            hands.strokeColor = NSColor(Theme.ink).cgColor
            hands.fillColor = nil
            hands.lineWidth = Theme.markLine
            hands.lineCap = .round
            hands.lineJoin = .round
            hands.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
            layer?.addSublayer(hands)
        }

        required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hands.position = CGPoint(x: bounds.midX, y: bounds.midY)
            hands.setAffineTransform(CGAffineTransform(scaleX: bounds.width / 16, y: bounds.height / 16))
            CATransaction.commit()
        }

        // Leaving a window drops the animation.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            hands.contentsScale = window?.backingScaleFactor ?? 2
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.byValue = 2 * Double.pi
            turn.duration = 2.4
            turn.repeatCount = .infinity
            turn.isRemovedOnCompletion = false
            hands.add(turn, forKey: "turn")
        }
    }
}
