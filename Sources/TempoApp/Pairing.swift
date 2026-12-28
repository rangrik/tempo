import AppKit
import TempoSync

/// The "Other Mac" part of the menu: whether the two Macs are connected, and the one-time pairing.
final class Pairing: NSObject {
    var stopped: () -> Void = {}
    private let exchange: TailnetExchange
    private var state = TailnetExchange.State.notPaired
    private var codeWindow: NSAlert?

    init(exchange: TailnetExchange) {
        self.exchange = exchange
        super.init()
        // Never seen, but Command-V does nothing in the code field without it.
        let edit = NSMenu()
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        NSApp.mainMenu = NSMenu()
        NSApp.mainMenu?.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        Task { [weak self, exchange] in
            for await state in exchange.states { self?.changed(to: state) }
        }
    }

    var menu: NSMenu {
        let menu = NSMenu()
        switch state {
        case .notPaired: menu.addItem(withTitle: "Not sharing yet", action: nil, keyEquivalent: "")
        case .looking: menu.addItem(withTitle: "Looking for your other Mac…", action: nil, keyEquivalent: "")
        case .connected(let name): menu.addItem(withTitle: "Sharing with \(name)", action: nil, keyEquivalent: "")
        case .trouble(let text): menu.addItem(withTitle: text, action: nil, keyEquivalent: "")
        case .showingCode: menu.addItem(withTitle: "Waiting for your other Mac", action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        add(to: menu, "Show a Pairing Code…", #selector(showCode))
        add(to: menu, "Enter the Other Mac's Code…", #selector(enterCode))
        if state != .notPaired { add(to: menu, "Stop Sharing", #selector(stopSharing)) }
        return menu
    }

    private func add(to menu: NSMenu, _ title: String, _ action: Selector) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }

    private func changed(to new: TailnetExchange.State) {
        state = new
        if case .showingCode(let code, _) = new { return show(code) }
        // Typed on the other Mac, or out of time.
        if codeWindow != nil { NSApp.abortModal() }
        if case .trouble(let text) = new, wantsCode { Task { await tell("No code to show", text) } }
        wantsCode = false
    }

    private var wantsCode = false

    @objc private func showCode() {
        wantsCode = true
        Task { await exchange.showCode() }
    }

    private func show(_ code: String) {
        wantsCode = false
        // Not inside the loop that reads `states`, which has to hear when the other Mac answers.
        Task {
            let alert = alert("Enter this on your other Mac", "\(code)\n\nIn Tempo's menu there, choose Other Mac, then Enter the Other Mac's Code. It works once, for 10 minutes.")
            let copy = alert.addButton(withTitle: "Copy Code")
            // Its own action, so that the code stays up after a press.
            copy.target = self
            copy.action = #selector(copyCode)
            alert.addButton(withTitle: "Cancel")
            codeWindow = alert
            let answer = await run(alert)
            codeWindow = nil
            alert.window.orderOut(nil)
            if answer == .alertSecondButtonReturn { await exchange.stopShowingCode() }
        }
    }

    @objc private func copyCode(_ button: NSButton) {
        guard case .showingCode(let code, _) = state else { return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(code, forType: .string) { button.title = "Copied" }
    }

    @objc private func enterCode() {
        let alert = alert("Enter the code from your other Mac", "In Tempo's menu there, choose Other Mac, then Show a Pairing Code.")
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "16 letters and numbers"
        alert.accessoryView = field
        alert.addButton(withTitle: "Pair")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        Task {
            guard await run(alert) == .alertFirstButtonReturn else { return }
            do { try await exchange.pair(with: field.stringValue) } catch { await tell("Not paired", error.localizedDescription) }
        }
    }

    @objc private func stopSharing() {
        Task {
            do {
                try await exchange.unpair()
                stopped()
            } catch { await tell("Still sharing", error.localizedDescription) }
        }
    }

    private func alert(_ title: String, _ text: String) -> NSAlert {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        return alert
    }

    // Started from the run loop, because a dialog opened inside a task stops every other task until it closes.
    private func run(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { done in
            RunLoop.main.perform { MainActor.assumeIsolated { done.resume(returning: alert.runModal()) } }
        }
    }

    private func tell(_ title: String, _ text: String) async {
        _ = await run(alert(title, text))
    }
}
