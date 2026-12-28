import AppKit
import TempoChats
import TempoCore
import TempoEngine
import TempoHooks
import TempoSync
import TempoUI

/// Joins the parts: log to items, items to the rail, presses to marks, and reports to the other Mac.
final class Tracker {
    private static let keepFor: TimeInterval = 14 * 24 * 3600

    private let home: Home
    private let model: RailModel
    private let settings: HookSettings
    private let activity: Activity
    private let openSessions: OpenSessions
    private let exchange: any ReportExchange
    let alerts = Alerts()
    private let followers = ChatApp.allCases.map(ChatFollower.init)
    private let machine: Machine
    private let updates: Updates?

    private var state: SavedState
    private var saved: SavedState
    private var events: [Event] = []
    private var transcripts: [String: Date] = [:]
    private var items: [Item] = []
    private var reports: [MachineReport] = []
    private var checkedAt = Date.distantPast
    private var transcriptsAt = Date.distantPast
    private var openAt = Date.distantPast
    private var chatsAt = Date.distantPast
    private var sentAt = Date.distantPast
    private var projectsSeen: Date?
    /// When the person last touched this Mac, as the other one was told.
    private var used = Date.distantPast
    private var undo: (id: Item.ID, marks: Marks?)?
    /// What the person has typed into Find. Nil while it is closed.
    private var finding: String?
    private var tasks: [Task<Void, Never>] = []

    init(home: Home, userFolder: URL, model: RailModel, exchange: any ReportExchange) {
        self.home = home
        self.model = model
        self.exchange = exchange
        settings = HookSettings(userFolder: userFolder, home: home)
        activity = Activity(home: home)
        openSessions = OpenSessions(userFolder: userFolder)
        machine = activity.thisMac()
        updates = Updates(model: model)
        state = .load(from: home)
        saved = state
        model.isOpen = state.isOpen
        model.style = state.style ?? model.style
        alerts.act = { [weak self] in self?.carryOut($0) }
    }

    var spot: Spot {
        get { state.spot ?? state.corner?.spot ?? Spot() }
        set { state.spot = newValue; save() }
    }

    var setupLeft: [SetupModel.Step]? {
        get { state.setupLeft }
        set { state.setupLeft = newValue; save() }
    }

    func keep(_ style: RailStyle) {
        state.style = style
        save()
    }

    func start() {
        try? settings.updateProgram()
        noteSleep()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteSleep() }
        }
        tasks.append(Task { [weak self, exchange] in
            for await report in exchange.received { self?.receive(report) }
        })
        checkChats()
        tasks.append(Task { [weak self] in
            await self?.checkConnection()
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(200))
            }
        })
    }

    // MARK: Keeping up

    private func tick() async {
        let now = Date.now
        do {
            let latest = try await activity.events()
            try await readChats(past: latest, at: now)
            let isNew = latest != events
            events = latest
            // Times on screen move on without new events. The other Mac's reports redraw too, but must not put this off.
            guard isNew || now.timeIntervalSince(checkedAt) >= 5 else { return }
            checkedAt = now
            if now.timeIntervalSince(transcriptsAt) >= 30 {
                transcriptsAt = now
                var heard = await activity.transcriptChanges(for: Set(events.map(\.session)))
                for chats in followers { heard.merge(await chats.heard) { $1 } }
                transcripts = heard
            }
            // Often, because the Claude app drops its note as soon as the next turn begins.
            if model.isConnected, now.timeIntervalSince(openAt) >= 5 {
                openAt = now
                for event in await openSessions.news(past: events, now: now) { try Log.append(event, to: home) }
            }
            var unseen: String?
            for chats in followers where unseen == nil { unseen = await chats.unseen }
            if let time = Engine.unseenProjects(in: reports, now: now) {
                unseen = unseen ?? "Tempo hasn't seen Claude's projects for \(time). Open Claude's window with its sidebar to see what waits there."
            }
            projectsSeen = await followers.first { $0.app == .claude }?.projectsSeenAt
            say(trouble: state.followsChatApps == true ? unseen : nil)
        } catch {
            say(trouble: "Can't read this Mac's status just now. Still trying.")
        }
        refresh()
    }

    private func readChats(past: [Event], at now: Date) async throws {
        guard state.followsChatApps == true, now.timeIntervalSince(chatsAt) >= 3 else { return }
        chatsAt = now
        checkChats()
        for chats in followers {
            for event in await chats.news(past: past, home: home) { try Log.append(event, to: home) }
        }
    }

    /// The person can turn Accessibility on or off in System Settings at any time.
    private func checkChats() {
        let follows = state.followsChatApps == true
        model.chatApps = ChatApp.installed.map(\.name).formatted(.list(type: .and))
        model.offersChats = state.followsChatApps == nil && !model.chatApps.isEmpty
        model.followsChats = follows
        model.chatsNeedPermission = follows && !ChatApp.isAllowed
    }

    private func refresh() {
        let now = Date.now
        let before = items
        items = Engine.items(from: events, in: .init(now: now, machine: machine, transcriptChanged: transcripts, sleeps: state.sleeps, privateFolders: privateFolders()))
        state.forget(before: now - Self.keepFor, keeping: Set((items + state.others.values.flatMap(\.items)).map(\.id)))

        // The hardware's own events: an agent can move the pointer too.
        let touched = now - CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        let there = state.others.values.compactMap(\.used).max() ?? .distantPast
        // The other Mac must hear at once that the person is back at this one.
        let cameBack = touched.timeIntervalSince(used) > 60 || used <= there && touched > there
        let isNews = items != before || state.marks != saved.marks || cameBack || now.timeIntervalSince(sentAt) >= 60
        // Both Macs judge by the times they told each other, or both would think they are the one in use.
        if isNews { used = touched }
        let mine = MachineReport(machine: machine, sent: now, items: items, marks: state.marks, used: used, projectsSeen: state.followsChatApps == true ? projectsSeen : nil)
        reports = [mine] + state.others.values
        let rail = Engine.rail(from: reports, on: machine.id, now: now)
        if rail != model.rail { model.rail = rail }
        showFound()

        let due = Engine.alerts(from: reports, on: machine.id, memory: state.alertMemory, now: now)
        state.alertMemory = due.memory
        due.alerts.forEach(alerts.show)

        if isNews {
            sentAt = now
            Task { [exchange] in await exchange.send(mine) }
        }
        save()
    }

    private func showFound() {
        let found = finding.map { Engine.found(from: reports, on: machine.id, matching: $0, now: .now) }
        if found != model.found { model.found = found }
    }

    private func receive(_ report: MachineReport) {
        guard report.machine.id != machine.id, report.sent > state.others[report.machine.id]?.sent ?? .distantPast else { return }
        // One pairing, so one other Mac. Whatever was paired before is gone.
        state.others = [report.machine.id: report]
        state.merge(report.marks)
        refresh()
    }

    func forgetOtherMacs() {
        state.others = [:]
        refresh()
    }

    private func noteSleep() {
        guard let sleep = activity.lastSleep(), !state.sleeps.contains(where: { $0.intersects(sleep) }) else { return }
        state.sleeps.append(sleep)
    }

    /// One folder on each line of `~/.tempo/private`.
    private func privateFolders() -> [String] {
        let text = (try? String(contentsOf: home.folder.appending(path: "private"), encoding: .utf8)) ?? ""
        return text.split(whereSeparator: \.isNewline)
            .map { ($0.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath }
            .filter { $0.hasPrefix("/") }
    }

    private func save() {
        guard state != saved else { return }
        do {
            try state.save(to: home)
            saved = state
        } catch {
            say(trouble: "Tempo can't save what you do here. Is the disk full?")
        }
    }

    // MARK: What the person does

    func carryOut(_ action: RailAction) {
        switch action {
        case .collapse, .expand:
            finding = nil
            model.found = nil
            model.isOpen = action == .expand
            state.isOpen = model.isOpen
            save()
        case .find(let typed):
            if finding != nil { finding = typed }
            showFound()
        case .showFind, .closeFind:
            finding = action == .showFind ? "" : nil
            // Find opens from the pill too, and goes back to it.
            model.isOpen = finding != nil || state.isOpen
            if finding != nil { model.connectPlan = nil }
            showFound()
        case .open(let id):
            guard let (item, isHere) = Engine.opening(id, in: reports, on: machine.id) else { return }
            Task {
                if let problem = await Opener.open(item, onThisMac: isHere, macName: Engine.macTags(in: reports)[item.machine]) {
                    say(problem)
                    return
                }
                // The Code side of the Claude app gives no link to a project, so its row there is pressed.
                if item.source == .claudeThread, item.link == nil, await !showProject(item.project) {
                    say("Claude is open, but Tempo can't go to \(item.project). Pick it in the sidebar.")
                    return
                }
                if let chats = followers.first(where: { $0.app.source == item.source }), await !chats.show(String(id.trimmingPrefix("\(item.source.rawValue):"))) {
                    // It wasn't shown, so it isn't seen either.
                    say("\(chats.app.name) is open, but Tempo can't go to this chat. Pick it in the sidebar.")
                    return
                }
                if isDone(id) {
                    // Seeing it is all it waited for. A question still waits for its answer.
                    mark(item, action, "Marked as seen")
                } else if item.state == .working {
                    // The question that it had, then, was looked at from here.
                    mark(item, action, nil)
                }
                if finding != nil { carryOut(.closeFind) }
            }
        case .notNow(let id): if let item = item(id) { mark(item, action, "Put off for now") }
        case .handled(let id): if let item = item(id) { mark(item, action, isDone(id) ? "Marked as seen" : "Marked as handled") }
        case .notAQuestion(let id): if let item = item(id) { mark(item, action, "Moved to finished") }
        case .keep(let id): if let item = item(id) { mark(item, action, nil) }
        case .bringBack(let id): if let item = item(id) { mark(item, action, "Brought back") }
        case .mute(let project), .unmute(let project):
            let key = Engine.muteKey(project), old = state.marks[key], isMuted = action == .mute(project)
            state.marks[key] = Engine.marks(muting: isMuted, old: old, now: .now)
            offerUndo(key, old, isMuted ? "Muted \(project)" : "Brought back \(project)")
            refresh()
        case .undo: undoLast()
        case .showConnect: Task { await showPlan(to: .connect) }
        case .showDisconnect: Task { await showPlan(to: .disconnect) }
        case .connect, .disconnect: Task { await makeChange() }
        case .closePanel: model.connectPlan = nil
        case .followChats, .skipChats:
            state.followsChatApps = action == .followChats
            save()
            if action == .followChats, !ChatApp.isAllowed { ChatApp.askPermission() }
            if action == .skipChats { Task { [followers] in for chats in followers { await chats.stop() } } }
            checkChats()
        case .update: updates?.install()
        }
    }

    private func showProject(_ name: String) async -> Bool {
        guard let claude = followers.first(where: { $0.app == .claude }) else { return false }
        // A window that was minimized takes a moment to show its sidebar.
        for _ in 0..<6 {
            if await claude.showProject(name) { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return false
    }

    private func item(_ id: Item.ID) -> Item? {
        (items + state.others.values.flatMap(\.items)).first { $0.id == id }
    }

    /// As shown: a dismissed question is done, though its item still says it needs the person.
    private func isDone(_ id: Item.ID) -> Bool {
        (model.rail.rows + model.rail.later).contains { $0.id == id && $0.mark == .done }
    }

    private func mark(_ item: Item, _ action: RailAction, _ label: String?) {
        let old = state.marks[item.id]
        guard let new = Engine.marks(after: action, on: item, old: old, now: .now) else { return }
        state.marks[item.id] = new
        if let label { offerUndo(item.id, old, undoLabel(for: new, else: label)) }
        refresh()
    }

    private func undoLabel(for marks: Marks, else label: String) -> String {
        guard let until = marks.snoozedUntil, until > .now else { return label }
        let time = until.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(until) ? "Put off until \(time) today" : "Put off until \(time) tomorrow"
    }

    private func offerUndo(_ id: Item.ID, _ old: Marks?, _ label: String) {
        undo = (id, old)
        model.undoLabel = label
        fade(after: 30) { [weak self] in
            guard self?.model.undoLabel == label else { return }
            self?.model.undoLabel = nil
            self?.undo = nil
        }
    }

    private func undoLast() {
        guard let (id, old) = undo else { return }
        // Newer than the press, so that the other Mac takes the undo too.
        let pressed = state.marks[id]?.changed ?? .distantPast
        var marks = old ?? Marks(changed: .now)
        marks.changed = max(.now, pressed + 1)
        state.marks[id] = marks
        undo = nil
        model.undoLabel = nil
        refresh()
    }

    // MARK: Connecting

    var chatApps: String { model.chatApps }
    var offersChats: Bool { model.offersChats }
    func hasHeard(_ source: Source) -> Bool { events.contains { $0.source == source } }
    func plan() async throws -> ConnectPlan { try await settings.plan() }

    /// Setup asks macOS about Accessibility itself, when its step comes up.
    func turnOn(_ plan: ConnectPlan, followsChats: Bool) async throws {
        _ = try await settings.apply(plan)
        if followsChats { state.followsChatApps = true }
        save()
        checkChats()
        await checkConnection()
    }

    private func checkConnection() async {
        guard let plan = try? await settings.plan() else { return }
        model.isConnected = plan.isConnected
    }

    private func showPlan(to purpose: ConnectPlan.Purpose) async {
        do {
            model.connectPlan = try await settings.plan(to: purpose)
            model.isOpen = true
        } catch { say("Can't read this Mac's settings files: \(error.localizedDescription)") }
    }

    private func makeChange() async {
        guard let plan = model.connectPlan else { return }
        // Closed either way: the panel would cover the message, and a failed plan is out of date.
        model.connectPlan = nil
        do {
            _ = try await settings.apply(plan)
            let changed = Set(plan.files.filter { !$0.added.isEmpty }.map(\.tool))
            let next = (changed.contains(.claudeChat) ? " Quit and reopen the Claude app." : "")
                + (changed.contains(.codex) ? " The next time you start Codex, it asks about new hooks. Trust Tempo's there." : "")
            say(plan.purpose == .connect ? "Tempo is on." + next : "This Mac is disconnected. Your other hooks are as they were.")
        } catch { say("That didn't work: \(error.localizedDescription)") }
        await checkConnection()
    }

    private var trouble: String?

    private func say(trouble new: String?) {
        guard new != trouble else { return }
        if model.notice == nil || model.notice == trouble { model.notice = new }
        trouble = new
    }

    private func say(_ text: String) {
        model.notice = text
        fade(after: 8) { [weak self] in
            if self?.model.notice == text { self?.model.notice = self?.trouble }
        }
    }

    private func fade(after seconds: Double, _ work: @escaping () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            work()
        }
    }
}
