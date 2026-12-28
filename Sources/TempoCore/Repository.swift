import Foundation

/// What a folder's git files say about it. Read, never run: a hook must not start git.
public struct Repository {
    /// The repository's folder name, also from inside one of its worktrees.
    public var name: String
    /// The branch, unless it is the main one. Agents on one branch work on one task.
    public var task: String?

    public init(_ folder: String) {
        name = (folder as NSString).lastPathComponent
        var place = URL(filePath: folder, directoryHint: .isDirectory).standardizedFileURL
        while place.path != "/" {
            var git = place.appending(path: ".git")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path, isDirectory: &isFolder) {
                name = place.lastPathComponent
                // In a worktree `.git` is a file that says where its own folder is.
                if !isFolder.boolValue, let link = try? String(contentsOf: git, encoding: .utf8), let own = link.firstMatch(of: /gitdir: (.+)/) {
                    git = URL(filePath: String(own.1), relativeTo: place)
                    if let main = link.firstMatch(of: /gitdir: (.+)\/\.git\/worktrees\//) { name = (String(main.1) as NSString).lastPathComponent }
                }
                let head = (try? String(contentsOf: git.appending(path: "HEAD"), encoding: .utf8)) ?? ""
                let branch = head.firstMatch(of: /ref: refs\/heads\/(.+)/).map { String($0.1) }
                task = branch.flatMap { ["main", "master", "trunk", "develop"].contains($0) ? nil : CleanText.line($0, limit: 60) }
                return
            }
            place.deleteLastPathComponent()
        }
    }
}
