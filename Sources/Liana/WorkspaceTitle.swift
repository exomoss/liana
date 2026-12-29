import Foundation

struct WorkspaceTitle: Equatable {
    let name: String
    let path: String?

    /// Finds the workspace behind an editor window title such as `index.html — website`.
    static func resolve(
        title: String, document: String?, openPaths: [String], productName: String
    ) -> WorkspaceTitle {
        let title = title
            .replacingOccurrences(of: "● ", with: "")
            .replacingOccurrences(of: " (Workspace)", with: "")
        let parts = title
            .components(separatedBy: title.contains(" — ") ? " — " : " - ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != productName }

        for part in [title] + parts.reversed() {
            let matches = openPaths.filter { displayName(of: $0) == part }
            if matches.count == 1 {
                return WorkspaceTitle(name: part, path: matches[0])
            }
            if matches.count > 1 {
                let owner = document.flatMap { file in
                    matches.filter { file.hasPrefix($0 + "/") }.max { $0.count < $1.count }
                }
                return WorkspaceTitle(name: part, path: owner)
            }
        }
        let fileName = document.map { ($0 as NSString).lastPathComponent }
        let folders = parts.filter { $0 != fileName && ($0 as NSString).pathExtension.isEmpty }
        let name = folders.last ?? parts.last { $0 != fileName } ?? parts.last ?? productName
        return WorkspaceTitle(name: name, path: nil)
    }

    /// The parent folder with the home directory shortened to `~`.
    func location(home: String) -> String? {
        guard let path else { return nil }
        let parent = (path as NSString).deletingLastPathComponent
        return parent == home || parent.hasPrefix(home + "/") ? "~" + parent.dropFirst(home.count) : parent
    }

    private static func displayName(of path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.hasSuffix(".code-workspace") ? (last as NSString).deletingPathExtension : last
    }
}
