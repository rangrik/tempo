import AppKit
import ServiceManagement
import SwiftUI
import TempoChats
import TempoCore
import TempoUI

/// Takes a new person from opening Tempo to having it ready, in a window of its own.
final class Setup {
    private let model = SetupModel()
    private let tracker: Tracker
    private let place: Place
    private let closed: () -> Void
    private var window: NSWindow?
    private var watch: Task<Void, Never>?
    /// macOS shows its own question about Accessibility once. After that, only its Settings help.
    private var hasAskedForChats = false

    init(tracker: Tracker, place: Place, closed: @escaping () -> Void) {
        self.tracker = tracker
        self.place = place
        self.closed = closed
        model.act = { [weak self] in self?.carryOut($0) }
    }

    /// On a Mac that hasn't been asked yet. False when there is nothing to ask.
    func openIfNew() async -> Bool {
        guard tracker.setupLeft == nil, let plan = try? await tracker.plan() else { return false }
        if plan.isConnected {
            // Set up before Tempo asked about any of this.
            model.steps = canOpenAtLogin && !Login.isOn ? [.login] : []
            if place.isSettled, model.steps.isEmpty {
                tracker.setupLeft = []
                return false
            }
        }
        await open()
        return true
    }

    func open() async {
        if window == nil {
            guard let plan = try? await tracker.plan() else { return }
            model.plan = plan
            model.chatApps = plan.isConnected || tracker.offersChats ? tracker.chatApps : ""
            model.canOpenAtLogin = canOpenAtLogin
            model.opensAtLogin = canOpenAtLogin
            model.problem = nil
            if plan.isConnected, let left = tracker.setupLeft { model.steps = left }
            model.page = place.isSettled ? firstPage : .move
            show()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Its window may be behind others. False when setup isn't open.
    func comeBack() -> Bool {
        window?.makeKeyAndOrderFront(nil)
        if window != nil { NSApp.activate() }
        return window != nil
    }

    var isInPlace: Bool { place.isSettled }
    var isUnfinished: Bool { tracker.setupLeft?.isEmpty == false }
    private var canOpenAtLogin: Bool { Bundle.main.bundleIdentifier != nil && place.isSettled }
    private var firstPage: SetupModel.Page { model.plan.isConnected ? .finish : .turnOn }

    private func carryOut(_ action: SetupModel.Action) {
        model.problem = nil
        switch action {
        case .move: work { [place] in try await place.settle() }
        case .stay: model.page = firstPage
            // Someone who is set up already had only this to answer.
            if model.plan.isConnected, model.left.isEmpty { close() }
        case .turnOn: work { [weak self] in try await self?.turnOn() }
        case .start(let step): start(step)
        case .settle(let step):
            // Skipped is not done, so it leaves the list without a tick.
            if step.isSeen { model.steps.removeAll { $0 == step } } else { model.done.insert(step) }
            if step == .chats { tracker.carryOut(.skipChats) }
            keep()
        case .close: close()
        }
    }

    private func work(_ job: @escaping () async throws -> Void) {
        guard !model.isBusy else { return }
        model.isBusy = true
        Task {
            do { try await job() } catch {
                model.problem = "That didn't work: \(error.localizedDescription)"
                // The button must never stand under lines that are out of date.
                if let plan = try? await tracker.plan() { model.plan = plan }
            }
            model.isBusy = false
        }
    }

    private func turnOn() async throws {
        let plan = model.plan, followsChats = !model.chatApps.isEmpty
        try await tracker.turnOn(plan, followsChats: followsChats)
        if model.opensAtLogin, model.canOpenAtLogin { try? Login.set(true) }
        let changed = Set(plan.files.filter { !$0.added.isEmpty }.map(\.tool))
        model.steps = SetupModel.Step.allCases.filter {
            switch $0 {
            case .alerts: true
            case .login: model.opensAtLogin && model.canOpenAtLogin
            case .chats: followsChats
            case .codex: changed.contains(.codex)
            case .claude: changed.contains(.claudeChat)
            }
        }
        model.done = []
        await look()
        model.page = .finish
        keep()
    }

    private func start(_ step: SetupModel.Step) {
        switch step {
        case .alerts:
            Task {
                // macOS asks only once. After a no, the answer can change only in Settings.
                if await tracker.alerts.wasRefused { openSettings("com.apple.Notifications-Settings.extension") } else { _ = await tracker.alerts.askPermission() }
            }
        case .login:
            do { try Login.set(true) } catch { model.problem = "That didn't work: \(error.localizedDescription)" }
            if Login.needsYes { SMAppService.openSystemSettingsLoginItems() }
        case .chats:
            if hasAskedForChats { openSettings("com.apple.preference.security?Privacy_Accessibility") } else { ChatApp.askPermission() }
            hasAskedForChats = true
        case .claude:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(ClaudeText.instruction, forType: .string)
        case .codex: break
        }
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }

    /// Ticks what the person has done elsewhere.
    private func look() async {
        var done = model.done
        if await tracker.alerts.isAllowed { done.insert(.alerts) }
        if Login.isOn { done.insert(.login) }
        if ChatApp.isAllowed { done.insert(.chats) }
        if tracker.hasHeard(.codex) { done.insert(.codex) }
        guard done != model.done else { return }
        let isNews = !done.intersection(model.steps).subtracting(model.done).isEmpty
        model.done = done
        guard model.page == .finish, isNews else { return }
        keep()
        // The person is still in System Settings, in front of this window.
        window?.orderFrontRegardless()
    }

    private func keep() { if model.plan.isConnected || model.page == .finish { tracker.setupLeft = model.left } }

    // MARK: Window

    private func show() {
        let window = SetupWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.title = "Set up Tempo"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.contentView = NSHostingView(rootView: SetupView(model: model).fixedSize().onGeometryChange(for: CGSize.self, of: \.size) { [weak window] size in
            guard let window, let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
            // Its top edge stays where it is while the steps under it change.
            let top = window.isPlaced ? CGPoint(x: window.frame.minX, y: window.frame.maxY) : CGPoint(x: area.midX - size.width / 2, y: area.maxY - area.height * 0.18)
            window.isPlaced = true
            window.setFrame(CGRect(x: top.x, y: max(top.y - size.height, area.minY), width: size.width, height: size.height), display: true)
        })
        self.window = window
        watch = Task { [weak self] in
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func close() {
        // Asked once. The rail and the menu still offer it.
        tracker.setupLeft = model.page == .finish ? model.left : tracker.setupLeft ?? []
        watch?.cancel()
        window?.close()
        window = nil
        closed()
    }
}

private final class SetupWindow: NSWindow {
    var isPlaced = false
    // Borderless windows refuse the keyboard unless told otherwise.
    override var canBecomeKey: Bool { true }
}

/// Whether macOS opens Tempo when the person logs in.
enum Login {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    /// macOS wants the person to allow it in System Settings first.
    static var needsYes: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
