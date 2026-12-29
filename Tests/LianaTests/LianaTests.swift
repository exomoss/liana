import CoreGraphics
import Testing
@testable import Liana

private func stage(_ windows: WindowID...) -> Stage {
    var stage = Stage()
    windows.forEach { stage.add($0) }
    return stage
}

@Suite struct StageTests {
    @Test func addingTheSameWindowTwiceKeepsOneTab() {
        #expect(stage(1, 1).tabs == [1])
    }

    @Test func closingTheActiveTabActivatesTheOneThatTakesItsPlace() {
        var stage = stage(1, 2, 3)
        stage.select(2)
        stage.remove(2)
        #expect(stage.active == 3)
        stage.remove(3)
        #expect(stage.active == 1)
        stage.remove(1)
        #expect(stage.active == nil)
    }

    @Test func closingABackgroundTabKeepsTheActiveOne() {
        var stage = stage(1, 2, 3)
        stage.select(3)
        stage.remove(1)
        #expect(stage.active == 3)
    }

    @Test func selectingAnUnknownWindowKeepsTheActiveOne() {
        var stage = stage(1, 2)
        stage.select(9)
        #expect(stage.active == 1)
    }

    @Test func movingClampsToTheEnds() {
        var stage = stage(1, 2, 3)
        stage.move(1, to: 99)
        #expect(stage.tabs == [2, 3, 1])
    }
}

@Suite struct TabStripTests {
    private let areas = [CGRect(x: 40, y: 0, width: 870, height: 39), CGRect(x: 1140, y: 0, width: 700, height: 39)]

    @Test func fewTabsStayLeftOfTheNotch() {
        let frames = TabStrip.frames(count: 3, areas: areas)
        #expect(frames.map(\.minX) == [40, 280, 520])
    }

    @Test(arguments: 1...60) func everyTabStaysInsideAnArea(count: Int) {
        let frames = TabStrip.frames(count: count, areas: areas)
        #expect(frames.count == count)
        #expect(frames.allSatisfy { frame in areas.contains { $0.insetBy(dx: -0.01, dy: 0).contains(frame) } })
    }
}

@Suite struct WorkspaceTitleTests {
    private let worktrees = ["/Users/a/one/website", "/Users/a/two/website", "/Users/a/one/docs"]

    private func resolve(_ title: String, document: String? = nil, paths: [String]? = nil) -> WorkspaceTitle {
        .resolve(title: title, document: document, openPaths: paths ?? worktrees, productName: "VSCodium")
    }

    @Test func matchesTheOpenFolder() {
        #expect(resolve("● index.html — docs") == WorkspaceTitle(name: "docs", path: "/Users/a/one/docs"))
    }

    @Test func theOpenDocumentTellsWorktreesWithTheSameNameApart() {
        let title = resolve("index.html — website", document: "/Users/a/two/website/index.html")
        #expect(title.path == "/Users/a/two/website")
    }

    @Test func anAmbiguousFolderHasNoPath() {
        #expect(resolve("website") == WorkspaceTitle(name: "website", path: nil))
    }

    @Test func aFolderNameMayContainTheTitleSeparator() {
        let folder = WorkspaceTitle(name: "Client - Website", path: "/Users/a/Client - Website")
        #expect(resolve("index.html — Client - Website", paths: ["/Users/a/Client - Website"]) == folder)
        #expect(resolve("Client - Website", paths: ["/Users/a/Client - Website"]) == folder)
        #expect(resolve("index.html — Client - Website").name == "Client - Website")
    }

    @Test func readsWorkspaceFiles() {
        let title = resolve("a.ts — shop (Workspace)", paths: ["/Users/a/shop.code-workspace"])
        #expect(title == WorkspaceTitle(name: "shop", path: "/Users/a/shop.code-workspace"))
    }

    @Test func anUnknownFolderIsNamedInEitherTitleOrder() {
        let document = "/Users/a/new/README.md"
        #expect(resolve("README.md — new", document: document).name == "new")
        #expect(resolve("new — README.md", document: document).name == "new")
        #expect(resolve("new — README.md").name == "new")
        #expect(resolve("README.md — site.com", document: document).name == "site.com")
        #expect(resolve("README.md", document: document).name == "README.md")
    }

    @Test func fallsBackToTheProductName() {
        #expect(resolve("VSCodium").name == "VSCodium")
        #expect(resolve("").name == "VSCodium")
    }

    @Test func shortensTheHomeFolderOnly() {
        #expect(WorkspaceTitle(name: "x", path: "/Users/a/p/x").location(home: "/Users/a") == "~/p")
        #expect(WorkspaceTitle(name: "x", path: "/Users/ab/x").location(home: "/Users/a") == "/Users/ab")
    }
}
