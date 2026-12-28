import AppKit
import Carbon.HIToolbox
import SwiftUI
import TempoCore
import TempoSync
import TempoUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = RailModel()
    private var tracker: Tracker?
    private var panel: RailPanel?
    private var menuBar: MenuBar?
    private var pairing: Pairing?
    private var findKey: HotKey?
    private var setup: Setup?
    private var isFinding = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Theme.loadFonts()
        let arguments = CommandLine.arguments
        func value(of flag: String) -> String? { arguments.firstIndex(of: flag).flatMap { arguments.dropFirst($0 + 1).first } }
        // `--sample busy` shows made-up agents, for looking at the design. It reads and saves nothing.
        // `--replay <folder>` shows a copy of a real Tempo folder instead, as it stood at `--at <time>`: made-up agents are tidier than real ones.
        if arguments.contains("--sample") || arguments.contains("--replay") {
            let sample = value(of: "--sample").flatMap(Sample.init) ?? .typical
            var replay = value(of: "--replay").map { Replay(folder: URL(filePath: $0), at: value(of: "--at")) }
            let found = { [replay] typed in replay?.found(matching: typed) ?? Sample.found(matching: typed) }
            model.rail = replay?.rail ?? sample.rail
            if arguments.contains("--stack") { model.style = .stack }
            model.isOpen = sample != .collapsed
            if sample == .find { model.found = found("") }
            model.act = { [model] action in
                switch action {
                case .collapse, .expand: (model.isOpen, model.found) = (action == .expand, nil)
                case .showFind: (model.isOpen, model.found) = (true, found(""))
                case .find(let typed): model.found = found(typed)
                case .closeFind: (model.isOpen, model.found) = (sample != .collapsed, nil)
                default:
                    replay?.press(action)
                    if let replay { model.rail = replay.rail }
                }
            }
        } else {
            let trialFolder = ProcessInfo.processInfo.environment["TEMPO_USER_FOLDER"].map { URL(filePath: $0) }
            let userFolder = trialFolder ?? .homeDirectory
            let exchange = TailnetExchange(home: .current)
            let pairing = Pairing(exchange: exchange)
            self.pairing = pairing
            let tracker = Tracker(home: .current, userFolder: userFolder, model: model, exchange: exchange)
            // A trial run must not put itself in the real Applications folder.
            let place = Place(applications: trialFolder?.appending(path: "Applications") ?? .applicationDirectory)
            let setup = Setup(tracker: tracker, place: place) { [weak self] in
                self?.model.isOpen = true
                self?.panel?.orderFrontRegardless()
            }
            self.setup = setup
            model.act = { [model] in
                if $0 == .showConnect, !model.isConnected { Task { await setup.open() } } else { tracker.carryOut($0) }
            }
            pairing.stopped = { tracker.forgetOtherMacs() }
            tracker.start()
            self.tracker = tracker
        }
        let spot = tracker?.spot ?? Spot()
        model.isOnLeft = spot.isLeft
        let panel = RailPanel(
            RailView(model: model), at: spot, isPill: { [model] in !model.isOpen },
            showing: { [model] in
                let counts = model.rail.counts, hasNews = counts.needsYou > 0 || model.rail.unsure != nil || counts.done > 0 && !Trial.hidesDone.isOn
                return Trial.shrinks.isOn && !hasNews ? 10 : Theme.pillHeight
            },
            moved: { [model, tracker] in
                model.isOnLeft = $0.isLeft
                tracker?.spot = $0
            },
            roomChanged: { [model] in model.maxHeight = $0 }
        )
        // A press in another app means the person has gone back to work. Setting up sends them to other apps, so it stays open then.
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [model] _ in
            MainActor.assumeIsolated {
                if Trial.folds.isOn, model.isOpen, model.connectPlan == nil { model.act(.collapse) }
            }
        }
        self.panel = panel
        // A new person sees setup first, and the rail after it.
        Task { if await setup?.openIfNew() != true { panel.orderFrontRegardless() } }
        menuBar = MenuBar(model: model, panel: panel, pairing: pairing, setup: setup, styled: { [weak self] in self?.tracker?.keep($0) })
        // Control-Option-Command-T, from any app. Pressed again, it closes Find.
        findKey = HotKey(key: kVK_ANSI_T, modifiers: controlKey | optionKey | cmdKey) { [model] in model.act(model.found == nil ? .showFind : .closeFind) }
        followFind()
    }

    private func followFind() {
        let finds = withObservationTracking { model.found != nil } onChange: { [weak self] in
            Task { @MainActor in self?.followFind() }
        }
        if finds != isFinding { panel?.holdKeyboard(finds) }
        isFinding = finds
    }

    // Opening Tempo again, from Finder or Spotlight, brings a hidden rail back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if setup?.comeBack() != true { panel?.orderFrontRegardless() }
        return false
    }
}
