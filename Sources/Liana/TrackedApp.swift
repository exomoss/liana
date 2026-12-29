import AppKit
import ApplicationServices

@MainActor
protocol TrackedAppDelegate: AnyObject {
    func app(_ app: TrackedApp, didReceive notification: String, from element: AXUIElement)
}

/// Observes the windows of one running app through Accessibility.
@MainActor
final class TrackedApp {
    let running: NSRunningApplication
    let editor: Editor
    let element: AXUIElement
    private weak var delegate: TrackedAppDelegate?
    private var observer: AXObserver?

    private static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXTitleChangedNotification,
        kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowDeminiaturizedNotification,
    ]

    init(running: NSRunningApplication, editor: Editor, delegate: TrackedAppDelegate) {
        self.running = running
        self.editor = editor
        self.delegate = delegate
        element = AXUIElementCreateApplication(running.processIdentifier)
        observer = makeObserver()
        Task { await observeApp() }
    }

    var focusedWindow: AXUIElement? { element.element(kAXFocusedWindowAttribute) }

    /// Standard windows on the current Space, plus the focused and main window wherever they are.
    var windows: [AXUIElement] {
        let listed: [AXUIElement] = element.value(kAXWindowsAttribute) ?? []
        let extra = [focusedWindow, element.element(kAXMainWindowAttribute)].compactMap { $0 }
        return (listed + extra).reduce(into: []) { result, window in
            if !result.contains(where: { CFEqual($0, window) }), window.isStandardWindow {
                result.append(window)
            }
        }
    }

    /// Runs the menu item behind Control-Command-F, which acts on the app's focused window.
    func toggleFullScreen() {
        guard let menuBar = element.element(kAXMenuBarAttribute),
              let item = fullScreenItem(in: menuBar, depth: 0) else { return }
        AXUIElementPerformAction(item, kAXPressAction as CFString)
    }

    private func fullScreenItem(in parent: AXUIElement, depth: Int) -> AXUIElement? {
        let children: [AXUIElement] = parent.value(kAXChildrenAttribute) ?? []
        for child in children {
            let controlOnly = 4
            if child.value(kAXMenuItemCmdCharAttribute) == "F",
               child.value(kAXMenuItemCmdModifiersAttribute) == controlOnly { return child }
            if depth < 5, let found = fullScreenItem(in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    func watch(_ window: AXUIElement) {
        guard let observer else { return }
        for name in Self.windowNotifications {
            AXObserverAddNotification(observer, window, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
    }

    func stop() {
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = nil
    }

    private func makeObserver() -> AXObserver? {
        var created: AXObserver?
        AXObserverCreate(running.processIdentifier, { _, element, name, context in
            guard let context else { return }
            nonisolated(unsafe) let element = element
            let name = name as String
            MainActor.assumeIsolated {
                let app = Unmanaged<TrackedApp>.fromOpaque(context).takeUnretainedValue()
                app.delegate?.app(app, didReceive: name, from: element)
            }
        }, &created)
        guard let created else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        return created
    }

    private func observeApp() async {
        guard let observer else { return }
        var missing = Self.appNotifications
        for _ in 0..<40 where !missing.isEmpty && !running.isTerminated {
            missing = missing.filter {
                let result = AXObserverAddNotification(
                    observer, element, $0 as CFString, Unmanaged.passUnretained(self).toOpaque())
                return result != .success && result != .notificationAlreadyRegistered
            }
            if !missing.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        }
        delegate?.app(self, didReceive: kAXWindowCreatedNotification, from: element)
    }
}
