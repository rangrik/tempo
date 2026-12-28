# Working on Tempo

Swift 6, SwiftUI and AppKit, no other packages. `swift build` is the whole build; there is no Xcode project to conflict over.

The look is "soft cartoon": every colour, size and font has a name in `Sources/TempoUI/Theme.swift`. The rail and its pill come in two styles, Headline and Stack, drawn in `Cards.swift` and `Pills.swift`. To see them with made-up agents, run the app with `--sample typical` (the README lists the others), and add `--stack` for Stack.

## How it fits together

An agent's hook runs `tempo-emit`, which adds a line to `~/.tempo/activity.jsonl`. The app reads new lines, turns them into items, swaps reports with the other Mac, and draws a `Rail`.

A regular chat can't run a hook. Its app starts `tempo-emit mcp`, which gives the chat one tool to say what it needs from the person or that results are ready, and with it its project and task, and adds a line to `~/.tempo/asks.jsonl`. `TempoChats` pins that line on the one chat that was busy, or drops it.

A chat is an `Item`. Its project is a name, and the same name from another tool or Mac is the same project. Its task is its git branch, when it has one; a regular chat says its project and task itself, and the project its app shows comes first. The rail shows what is live; Find (⌃⌥⌘T) lists every item in the reports, past ones too. Both Macs follow the same chats in the ChatGPT and Claude apps, and each sees only part of what happens in one. Such a chat is shown once and the same on both: the Mac that saw newer work is believed, and within one turn a question beats seen, which beats finished. Only the Mac in use speaks a notification.

| Folder in `Sources` | What it does | Must not |
| --- | --- | --- |
| `TempoCore` | The types that cross between the parts, and the log's format | Hold rules or UI |
| `TempoEngine` | Events to items, reports to `Rail`, when to alert | Read a clock, file or network |
| `TempoHooks`, `tempo-emit` | Settings files, the hook program, the chats' tool, finding sessions no hook told of, reading the log, sleep | Decide a status |
| `TempoChats` | The sidebars of the ChatGPT and Claude apps to events, through Accessibility | Keep a message, or read any other app |
| `TempoSync` | Reports to and from the other Mac | Look inside a report |
| `TempoUpdate` | Finds a newer release on GitHub, checks who signed it, puts it in the app's place | Install without a click, or skip a check |
| `TempoUI` | Draws a `RailModel`, sends `RailAction` | Compute a status or a time |
| `TempoApp` | Window, menu bar, alerts, and wiring the rest together | Hold rules |

On a new Mac a setup window comes before the rail: `Setup` decides which steps that Mac needs, `SetupView` draws them, and `Place` moves the app into Applications. It opens by itself only until the person has answered it once.

A change to `TempoCore` touches every part, so keep it small and put it in a commit by itself.

## Rules

- Settings in `~/.claude` and `~/.codex` change only when the person clicks a button with the exact change shown or one press away. Copy each file first.
- Never point a build or a test at the real settings. Set `TEMPO_HOME` and `TEMPO_USER_FOLDER` to temporary folders when you run the app (it then moves itself to `Applications` in there), and pass `HookSettings` one in tests.
- Opening at login and macOS's permissions go by the app's id. Give a trial copy its own `CFBundleIdentifier`, or it changes them for the real Tempo.
- Two running copies of the app both hear Find's keys. Stop a trial copy before you test the keys in another.
- A key press sent by a script leaves its modifier keys marked as held, and letters typed next arrive as shortcuts. Send a flags-changed event with no flags after it.
- `.tempo/bin/tempo-emit` in a settings file belongs to an earlier web version of Tempo. Show its removal in the plan; take it out only on the person's click.
- To try an update, name a feed in `TEMPO_RELEASES`: a file like GitHub's answer for the latest release. Both versions need the same signing certificate, and an identifier of their own, so that nothing meant for them reaches the real Tempo.
- A release is tag `v0.2` with `Tempo-0.2.zip`, and the app inside says 0.2. If the three differ, Tempo won't install it.
- A hook must never slow, fail or steer an agent: print nothing, end with 0.
- Keep only the short lines the README lists, and drop anything that looks like a secret before it is written.
- Small commits. A change is ready when it builds, its tests pass and you have looked at it running.
