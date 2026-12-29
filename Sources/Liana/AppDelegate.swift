import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var controller: StageController?
    private let terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = LianaIcon.image(activeIndex: 0)
        item.menu = NSMenu()
        item.menu?.delegate = self
        statusItem = item
        signal(SIGTERM, SIG_IGN)
        terminationSignal.setEventHandler { MainActor.assumeIsolated { NSApp.quit() } }
        terminationSignal.resume()
        Task {
            if !Accessibility.isTrusted { Accessibility.requestTrust() }
            while !Accessibility.isTrusted { try? await Task.sleep(for: .seconds(1)) }
            controller = StageController { index in
                item.button?.image = LianaIcon.image(activeIndex: index)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let controller else { return .terminateNow }
        Task {
            await controller.hideTabBar()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.autoenablesItems = false
        menu.items = controller?.mainMenuItems() ?? [
            ActionItem("Allow Accessibility access…") {
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            },
            .separator(),
            ActionItem("Quit Liana") { NSApp.quit() },
        ]
    }
}

extension NSApplication {
    func quit() {
        // careful: calling terminate directly hangs inside a main queue block, because hideTabBar needs that queue.
        perform(#selector(terminate), with: nil, afterDelay: 0)
    }
}
