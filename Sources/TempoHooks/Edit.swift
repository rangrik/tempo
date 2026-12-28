import Foundation

/// A settings file with Tempo's entries put in or taken out.
struct Edit {
    var after: String
    /// The entries that go in and come out, as JSON. Empty and nil when there are none.
    var added = ""
    var removed: String?
    /// Hooks of others get another place in their list. Codex trusts a hook by its place.
    var movesOthers = false
    var isTurnedOff = false

    /// Nil if the file isn't one that can hold hooks.
    init?(_ before: String?, adding entries: [(event: String, group: JSONText.Node)], takingOut isTempo: (String) -> Bool) {
        func goes(_ hook: JSONText.Node) -> Bool { hook["command"]?.string.map(isTempo) ?? false }
        let isBlank = before?.allSatisfy(\.isWhitespace) ?? true
        guard var file = isBlank ? JSONText(.object([])) : try? JSONText(parsing: before!), file.root.members != nil else { return nil }
        if case .scalar("true")? = file.root["disableAllHooks"] { isTurnedOff = true }

        let hooks = file.root["hooks"] ?? .object([])
        guard let events = hooks.members, events.allSatisfy({ $0.value.items != nil }) else { return nil }
        var new = hooks
        var goesIn: [(key: String, value: JSONText.Node)] = []
        var comesOut: [(key: String, value: JSONText.Node)] = []

        for event in events.map(\.key) + entries.map(\.event).filter({ hooks[$0] == nil }) {
            let wanted = entries.first { $0.event == event }?.group
            let groups = hooks[event]?.items ?? []
            var isIn = wanted == nil
            var out: [JSONText.Node] = []
            var kept: [JSONText.Node] = []
            for group in groups {
                let all = group["hooks"]?.items ?? []
                let others = all.filter { !goes($0) }
                if others.count == all.count {
                    kept.append(group)
                } else if !isIn, let wanted, group.means(wanted) {
                    kept.append(group)
                    isIn = true
                } else {
                    var gone = group
                    if !others.isEmpty { gone["hooks"] = .array(all.filter(goes)) }
                    out.append(gone)
                    if !others.isEmpty {
                        var rest = group
                        rest["hooks"] = .array(others)
                        kept.append(rest)
                    } else if !isIn, let wanted {
                        // An older entry of ours is replaced where it stands, so that nothing after it moves.
                        kept.append(wanted)
                        goesIn.append((event, .array([wanted])))
                        isIn = true
                    }
                }
            }
            if !isIn, let wanted {
                kept.append(wanted)
                goesIn.append((event, .array([wanted])))
                isIn = true
            }
            if !out.isEmpty { comesOut.append((event, .array(out))) }
            if out.isEmpty, kept.count == groups.count { continue }
            new[event] = kept.isEmpty ? nil : .array(kept)
        }

        guard !goesIn.isEmpty || !comesOut.isEmpty else {
            after = before ?? ""
            return
        }
        file.root["hooks"] = new.members!.isEmpty ? nil : new
        after = file.text
        if !goesIn.isEmpty { added = JSONText(.object(goesIn)).text.trimmingCharacters(in: .newlines) }
        if !comesOut.isEmpty { removed = JSONText(.object(comesOut)).text.trimmingCharacters(in: .newlines) }
        movesOthers = places(in: hooks) != places(in: new)

        func places(in hooks: JSONText.Node) -> Set<[String]> {
            var places: Set<[String]> = []
            for event in hooks.members ?? [] {
                for (g, group) in (event.value.items ?? []).enumerated() {
                    for (h, hook) in (group["hooks"]?.items ?? []).enumerated() where !goes(hook) {
                        places.insert([event.key, "\(g)", "\(h)"])
                    }
                }
            }
            return places
        }
    }
}
