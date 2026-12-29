import AppKit

/// An installed app from the VS Code family: VS Code, VSCodium, Cursor, Antigravity and other forks.
struct Editor {
    let url: URL
    let name: String
    let dataFolder: String
    let command: URL

    private struct Product: Decodable {
        let nameLong: String
        let nameShort: String
        let applicationName: String
    }

    init?(appURL: URL) {
        let resources = appURL.appending(path: "Contents/Resources/app")
        guard let data = try? Data(contentsOf: resources.appending(path: "product.json")),
              let product = try? JSONDecoder().decode(Product.self, from: data) else { return nil }
        url = appURL
        name = product.nameLong
        dataFolder = product.nameShort
        command = resources.appending(path: "bin/\(product.applicationName)")
    }

    static func installed() -> [Editor] {
        let folders = [URL(filePath: "/Applications"), URL.homeDirectory.appending(path: "Applications")]
        return folders
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "app" }
            .compactMap(Editor.init)
            .sorted { $0.name < $1.name }
    }

    @MainActor
    func openWindow(at folder: URL? = nil) {
        let process = Process()
        process.executableURL = command
        process.arguments = ["--new-window"] + (folder.map { [$0.path(percentEncoded: false)] } ?? [])
        do {
            try process.run()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Whether full screen keeps the window on its Space, which also removes the window buttons.
    var usesSimpleFullScreen: Bool {
        let file = URL.applicationSupportDirectory.appending(path: "\(dataFolder)/User/settings.json")
        guard let settings = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return settings.contains(/(?m)^[^\/\n]*"window\.nativeFullScreen"\s*:\s*false/)
    }

    /// Folders and workspace files the editor currently has open.
    func openPaths() -> [String] {
        struct Storage: Decodable {
            struct Backups: Decodable {
                struct Folder: Decodable { let folderUri: String }
                struct Workspace: Decodable { let configURIPath: String }
                let folders: [Folder]?
                let workspaces: [Workspace]?
            }
            let backupWorkspaces: Backups?
        }
        let file = URL.applicationSupportDirectory.appending(path: "\(dataFolder)/User/globalStorage/storage.json")
        guard let data = try? Data(contentsOf: file),
              let backups = try? JSONDecoder().decode(Storage.self, from: data).backupWorkspaces else { return [] }
        let uris = (backups.folders ?? []).map(\.folderUri) + (backups.workspaces ?? []).map(\.configURIPath)
        return uris.compactMap { URL(string: $0)?.path(percentEncoded: false) }
    }
}
