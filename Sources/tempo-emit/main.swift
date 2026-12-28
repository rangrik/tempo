import Foundation
import TempoCore

// Run by an agent's hook, with the hook's JSON on standard input: `tempo-emit claude_code`.
// It must never slow, fail or steer an agent, so it prints nothing and always ends with 0.
let environment = ProcessInfo.processInfo.environment
// Agents don't pass on TEMPO_HOME, so an installed copy finds its home by where it is.
let home = environment["TEMPO_HOME"] != nil ? Home.current : Home(folder: Bundle.main.executableURL!.deletingLastPathComponent())

// `tempo-emit mcp claude_chat` stays open for as long as the chat app does.
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "mcp", let source = Source(rawValue: CommandLine.arguments[2]) {
    Asking(source: source, home: home).run()
    exit(0)
}

signal(SIGALRM) { _ in _exit(0) }
alarm(2)

let input = FileHandle.standardInput.readDataToEndOfFile()
if CommandLine.arguments.count > 1, let source = Source(rawValue: CommandLine.arguments[1]),
   let hook = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
   let report = Report(hook, from: source, environment: environment) {
    if let event = Waiting(home: home, session: report.event.session, agent: report.agent).settle(report) {
        try? Log.append(event, to: home)
    }
}
exit(0)
