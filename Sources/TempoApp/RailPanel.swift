import AppKit
import SwiftUI
import TempoUI

/// The corners the menu offers, for whoever can't drag.
enum Corner: String, Codable, CaseIterable {
    case topLeft = "Top Left", topRight = "Top Right", bottomLeft = "Bottom Left", bottomRight = "Bottom Right"

    var spot: Spot { Spot(isLeft: self == .topLeft || self == .bottomLeft, height: self == .topLeft || self == .topRight ? 1 : 0) }
}

/// Where the rail rests: a side of a screen, and how far up it.
struct Spot: Codable, Equatable {
    var isLeft = false
    /// 0 is the bottom and 1 the top, so the pill and the taller card share a spot and both stay on screen.
    var height: CGFloat = 1
    /// Nil is the screen with the menu bar.
    var screen: String?
}

/// Floats over every Space without taking the keyboard from the app in front.
/// It is exactly as big as what it shows, so nothing unseen blocks a click.
final class RailPanel: NSPanel {
    private static let margin: CGFloat = 16
    private static let header: CGFloat = 52
    private let roomChanged: (CGFloat) -> Void
    private let isPill: () -> Bool
    private var isHovered = false
    private var isNudging = false
    private var isDragged = false
    /// Where the pointer and the panel were when a press began that may turn into a drag.
    private var grip: (pointer: CGPoint, origin: CGPoint)?
    /// How much of the tucked pill shows.
    private let showing: () -> CGFloat
    private let moved: (Spot) -> Void
    private(set) var spot: Spot
    /// The open card's top edge. It holds while lists open and close below, so what was pressed stays under the pointer.
    private var top: CGFloat?

    init(_ content: some View, at spot: Spot, isPill: @escaping () -> Bool, showing: @escaping () -> CGFloat, moved: @escaping (Spot) -> Void, roomChanged: @escaping (CGFloat) -> Void) {
        self.spot = spot
        self.isPill = isPill
        self.showing = showing
        self.moved = moved
        self.roomChanged = roomChanged
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Tempo"
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Giving the keyboard back orders the panel out and in. With the system's fade it blinks away for a quarter second.
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: content.fixedSize().onGeometryChange(for: CGSize.self, of: \.size) { [weak self] in self?.fit($0) })
        contentView?.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        screensChanged()
    }

    // Borderless windows refuse the keyboard unless told otherwise.
    override var canBecomeKey: Bool { true }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    /// Typing takes the keyboard, which the panel otherwise leaves to the app in front. Afterwards that app gets it back.
    func holdKeyboard(_ holds: Bool) {
        if holds {
            makeKeyAndOrderFront(nil)
        } else if isKeyWindow {
            orderOut(nil)
            orderFrontRegardless()
        }
    }

    private func hover(_ isOver: Bool) {
        isHovered = isOver
        Task {
            // A pointer on its way past, to a scroll bar say, doesn't bring the pill out.
            if isOver { try? await Task.sleep(for: .milliseconds(150)) }
            if isHovered == isOver { await slide() }
        }
    }

    /// The pill can be dragged by any part, and the card by its header. A press that doesn't move is still a click.
    override func sendEvent(_ event: NSEvent) {
        let at = event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            grip = isPill() || event.locationInWindow.y > frame.height - Self.header ? (at, frame.origin) : nil
        case .leftMouseDragged:
            guard let grip else { break }
            isDragged = isDragged || hypot(at.x - grip.pointer.x, at.y - grip.pointer.y) > 4
            if isDragged { setFrameOrigin(CGPoint(x: grip.origin.x + at.x - grip.pointer.x, y: grip.origin.y + at.y - grip.pointer.y)) }
            return
        case .leftMouseUp where isDragged:
            // The button under the pointer hears that it was let go far away, which is no click.
            if let away = NSEvent.mouseEvent(with: .leftMouseUp, location: CGPoint(x: -9999, y: -9999), modifierFlags: [], timestamp: event.timestamp, windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: 0) { super.sendEvent(away) }
            return drop(at: at)
        default: break
        }
        super.sendEvent(event)
    }

    /// Let go, it glides to the nearer side of the screen under the pointer, at the height it was left.
    private func drop(at pointer: CGPoint) {
        isDragged = false
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? screen else { return }
        let area = screen.visibleFrame, room = area.height - 2 * Self.margin - frame.height
        let height = room > 0 ? (frame.minY - area.minY - Self.margin) / room : 1
        move(to: Spot(isLeft: pointer.x < area.midX, height: min(max(height, 0), 1), screen: screen.localizedName))
    }

    func move(to spot: Spot) {
        self.spot = spot
        top = nil
        moved(spot)
        holdTop()
        if let place = place(frame.size, isOut: true) { isHovered = place.contains(NSEvent.mouseLocation) }
        settle()
    }

    /// Glides to where it belongs now.
    func settle() { Task { await slide() } }

    /// Something new wants the person: the tucked pill comes out, shakes, and stays long enough to be read.
    func nudge() {
        guard isPill(), !isNudging else { return }
        isNudging = true
        Task {
            await slide()
            for dx: CGFloat in [-8, 8, -6, 6, -3, 0] {
                if let out = place(frame.size) { setFrame(out.offsetBy(dx: dx, dy: 0), display: true) }
                try? await Task.sleep(for: .milliseconds(60))
            }
            try? await Task.sleep(for: .seconds(3))
            isNudging = false
            await slide()
        }
    }

    private func slide() async {
        guard !isDragged, let place = place(frame.size) else { return }
        await NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().setFrame(place, display: true) }
    }

    private func fit(_ size: CGSize) {
        // What was under the pointer has just changed shape.
        if let place = place(size, isOut: true) { isHovered = place.contains(NSEvent.mouseLocation) }
        if let place = place(size) { setFrame(place, display: true) }
        if !isDragged { holdTop() }
    }

    private func holdTop() { top = isPill() ? nil : top ?? place(frame.size)?.maxY }

    /// Its spot stays where it is; the rest follows the content.
    private func place(_ size: CGSize, isOut: Bool? = nil) -> CGRect? {
        // In the hand it stays there, even when its content changes.
        if isDragged { return CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height) }
        guard let area = area else { return nil }
        let isLeft = spot.isLeft
        var x = isLeft ? area.minX + Self.margin : area.maxX - Self.margin - size.width
        // The pill keeps out of the way: only its end shows until the pointer comes, then all of it, against the edge.
        if isPill() {
            let hidden = isOut ?? (isHovered || isNudging) ? 0 : size.width - showing()
            x = isLeft ? area.minX - hidden : area.maxX - size.width + hidden
        }
        var y = area.minY + Self.margin + (area.height - 2 * Self.margin - size.height) * spot.height
        if !isPill(), let top { y = max(area.minY + Self.margin, top - size.height) }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// The spot's screen, or the one with the menu bar while that is unplugged, less the menu bar and the Dock.
    private var area: CGRect? { (NSScreen.screens.first { $0.localizedName == spot.screen } ?? NSScreen.screens.first)?.visibleFrame }

    @objc private func screensChanged() {
        top = nil
        if let area { roomChanged(area.height - 2 * Self.margin) }
        fit(frame.size)
    }
}
