import AppKit
import ServiceManagement
import TempoUI

/// The menu bar item: a quiet icon, and "2 need you" beside it when something does.
final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: RailModel
    private let panel: RailPanel
    private let pairing: Pairing?
    private let styled: (RailStyle) -> Void
    private let setup: Setup?
    private var needs = 0

    init(model: RailModel, panel: RailPanel, pairing: Pairing?, setup: Setup?, styled: @escaping (RailStyle) -> Void) {
        self.styled = styled
        self.pairing = pairing
        self.setup = setup
        self.model = model
        self.panel = panel
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: model.rail.summary, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        // The same keys open it from any app.
        let find = add(to: menu, "Find…", #selector(find))
        (find.keyEquivalent, find.keyEquivalentModifierMask) = ("t", [.control, .option, .command])
        add(to: menu, panel.isVisible && model.isOpen ? "Collapse to a Pill" : "Show the Rail", #selector(toggleRail))
        if panel.isVisible { add(to: menu, "Hide", #selector(hide)) }
        let corners = NSMenu()
        for corner in Corner.allCases {
            let item = add(to: corners, corner.rawValue, #selector(move))
            item.representedObject = corner.rawValue
            item.state = corner.spot.isLeft == panel.spot.isLeft && corner.spot.height == panel.spot.height ? .on : .off
        }
        menu.addItem(withTitle: "Move To", action: nil, keyEquivalent: "").submenu = corners
        let styles = NSMenu()
        for style in RailStyle.allCases {
            let item = add(to: styles, style.rawValue, #selector(restyle))
            item.representedObject = style.rawValue
            item.state = style == model.style ? .on : .off
        }
        menu.addItem(withTitle: "Style", action: nil, keyEquivalent: "").submenu = styles
        let trials = NSMenu()
        for trial in Trial.allCases {
            let item = add(to: trials, trial.rawValue, #selector(toggleTrial))
            item.representedObject = trial.rawValue
            item.state = trial.isOn ? .on : .off
        }
        menu.addItem(withTitle: "Keep Out of the Way", action: nil, keyEquivalent: "").submenu = trials
        menu.addItem(.separator())
        if model.isConnected { add(to: menu, "This Mac's Connection…", #selector(connect)) }
        if let setup, !model.isConnected || setup.isUnfinished { add(to: menu, model.isConnected ? "Finish Setting Up…" : "Set Up Tempo…", #selector(setUp)) }
        if !model.chatApps.isEmpty { add(to: menu, "Follow \(model.chatApps) Chats", #selector(toggleChats)).state = model.followsChats ? .on : .off }
        if let pairing { menu.addItem(withTitle: "Other Mac", action: nil, keyEquivalent: "").submenu = pairing.menu }
        // Only an app in its final place can open at login.
        if Bundle.main.bundleIdentifier != nil {
            add(to: menu, "Open at Login", #selector(toggleLogin)).state = Login.isOn ? .on : .off
        }
        menu.addItem(.separator())
        if case .ready = model.update { add(to: menu, "Update Tempo and Reopen", #selector(update)) }
        menu.addItem(withTitle: "Quit Tempo", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleRail() {
        model.act(panel.isVisible && model.isOpen ? .collapse : .expand)
        panel.orderFrontRegardless()
    }

    @objc private func find() { model.act(.showFind) }

    @objc private func update() { model.act(.update) }

    @objc private func hide() { panel.orderOut(nil) }

    @objc private func move(_ item: NSMenuItem) {
        guard let corner = (item.representedObject as? String).flatMap(Corner.init) else { return }
        var spot = corner.spot
        spot.screen = panel.spot.screen
        panel.orderFrontRegardless()
        panel.move(to: spot)
    }

    @objc private func restyle(_ item: NSMenuItem) {
        guard let style = (item.representedObject as? String).flatMap(RailStyle.init) else { return }
        model.style = style
        panel.orderFrontRegardless()
        styled(style)
    }

    @objc private func toggleTrial(_ item: NSMenuItem) {
        guard let trial = (item.representedObject as? String).flatMap(Trial.init) else { return }
        trial.isOn.toggle()
        panel.settle()
    }

    @objc private func connect() {
        panel.orderFrontRegardless()
        model.act(.showConnect)
    }

    @objc private func setUp() { Task { await setup?.open() } }

    @objc private func toggleChats() {
        panel.orderFrontRegardless()
        model.act(model.followsChats ? .skipChats : .followChats)
    }

    @objc private func toggleLogin() {
        // From a temporary copy it wouldn't last, so setup offers the move first.
        if let setup, !setup.isInPlace { return setUp() }
        do {
            try Login.set(!Login.isOn)
            if Login.needsYes { SMAppService.openSystemSettingsLoginItems() }
        } catch { model.notice = "Opening at login didn't change: \(error.localizedDescription)" }
    }

    private func refresh() {
        let counts = withObservationTracking { model.rail.counts } onChange: { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        if counts.needsYou > needs { panel.nudge() } else { panel.settle() }
        needs = counts.needsYou
        let label = counts.needsYouLabel
        item.button?.image = NSImage(systemSymbolName: label == nil ? "metronome" : "exclamationmark.circle.fill", accessibilityDescription: "Tempo")
        item.button?.imagePosition = .imageLeading
        item.button?.title = label ?? ""
    }
}
