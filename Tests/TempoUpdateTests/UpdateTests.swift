import Foundation
import Testing
@testable import TempoUpdate

@Test func takesTheVersionedZipOfANewerRelease() throws {
    let answer = #"{"tag_name": "v0.10", "assets": [{"name": "Tempo.zip", "browser_download_url": "https://a/1"}, {"name": "Tempo-0.10.zip", "browser_download_url": "https://a/2"}]}"#
    let release = try #require(try Release(Data(answer.utf8)))
    #expect(release.zip.absoluteString == "https://a/2")
    #expect(release.isNewer(than: "0.9") && !release.isNewer(than: "0.10"))
}

/// What passes here takes Tempo's place and runs.
@Test func refusesAnAppThatIsAlteredOrFromAnotherMaker() throws {
    let app = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).app"), contents = app.appending(path: "Contents")
    defer { try? FileManager.default.removeItem(at: app) }
    try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: contents.appending(path: "MacOS/T"))
    #expect(NSDictionary(dictionary: ["CFBundleExecutable": "T", "CFBundleIdentifier": "t"]).write(to: contents.appending(path: "Info.plist"), atomically: true))
    try Process.run(URL(filePath: "/usr/bin/codesign"), arguments: ["--force", "--sign", "-", app.path]).waitUntilExit()

    try Updater.check(app, meets: #"identifier "t""#)
    #expect(throws: Updater.Problem.self) { try Updater.check(app, meets: #"identifier "t" and anchor apple generic"#) }
    try Data("more".utf8).write(to: contents.appending(path: "Resources.txt"))
    #expect(throws: Updater.Problem.self) { try Updater.check(app, meets: #"identifier "t""#) }
}
