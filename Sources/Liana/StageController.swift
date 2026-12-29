import AppKit
import ApplicationServices
import ServiceManagement

@MainActor
private final class ManagedWindow {
    let id: WindowID
    let element: AXUIElement
    let app: TrackedApp
    var workspace: WorkspaceTitle
    var originalFrame: CGRect?
    var hasEnteredFullScreen = false

    init(id: WindowID, element: AXUIElement, app: TrackedApp, workspace: WorkspaceTitle) {
        self.id = id
        self.element = element
        self.app = app
        self.workspace = workspace
    }
}

/// Keeps tabs, real windows and the bar in step.
@MainActor
final class StageController {
    private var stage = Stage()
    private var windows: [WindowID: ManagedWindow] = [:]
    private var apps: [pid_t: TrackedApp] = [:]
    private var nextWindowID = 1

    private let onActiveIndexChange: (Int) -> Void
    private var activeIndex = 0 {
        didSet { if activeIndex != oldValue { onActiveIndexChange(activeIndex) } }
    }

    private let panel = BarPanel()
    private lazy var hotKeys = HotKeys { [weak self] in self?.perform($0) }
    private var screenID: CGDirectDisplayID?
    private var isTabBarShown = true
    private var isShowingMenuBar = false
    private var hiding: Task<Void, Never>?
    private var pendingFocus: (window: WindowID, deadline: Date)?
    private var layoutTask: Task<Void, Never>?
    private var barTask: Task<Void, Never>?

    init(onActiveIndexChange: @escaping (Int) -> Void) {
        self.onActiveIndexChange = onActiveIndexChange
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        panel.bar.delegate = self
        observeWorkspace()
        NSWorkspace.shared.runningApplications.forEach(trackIfEditor)
    }

    /// Hides the bar and gives every window its own size and place back.
    func hideTabBar() async {
        if hiding == nil, isTabBarShown || windows.values.contains(where: { $0.originalFrame != nil }) {
            hiding = Task {
                await putWindowsBack()
                hiding = nil
            }
        }
        await hiding?.value
    }

    private func putWindowsBack() async {
        isTabBarShown = false
        layoutTask?.cancel()
        refreshBar()
        let front = NSWorkspace.shared.frontmostApplication
        let active = stage.active
        let responding = respondingWindows
        let covering = responding.filter(isInEditorFullScreen)
        for window in covering { await leaveEditorFullScreen(window) }
        for window in responding where window.element.isResizable == true {
            guard let frame = window.originalFrame.map(onScreen) else { continue }
            window.element.frame = frame
            if window.element.frame?.isClose(to: frame) == true { window.originalFrame = nil }
        }
        guard !covering.isEmpty else { return }
        if let active { select(active) }
        front?.activate()
    }

    /// Leaves out editors that hang, because every question to one blocks Liana until it times out.
    private var respondingWindows: [ManagedWindow] {
        let hanging = apps.values.filter { !$0.element.isResponding }
        return windows.values.filter { window in !hanging.contains { $0 === window.app } }
    }

    private func isInEditorFullScreen(_ window: ManagedWindow) -> Bool {
        window.app.editor.usesSimpleFullScreen && window.element.isResizable == false && !window.element.isMinimized
    }

    private func leaveEditorFullScreen(_ window: ManagedWindow) async {
        select(window.id)
        guard await waitUntil({ self.frontWindow === window }) else { return }
        window.app.toggleFullScreen()
        _ = await waitUntil { window.element.isResizable == true }
        window.hasEnteredFullScreen = false
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = Date.now + 1.5
        while !condition() {
            guard Date.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }
}

extension StageController: TrackedAppDelegate {
    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ handler: @escaping @MainActor (NSRunningApplication?) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { handler(app) }
            }
        }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] in $0.map { self?.trackIfEditor($0) } }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] in $0.map { self?.untrack($0) } }
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] _ in
            self?.isShowingMenuBar = false
            self?.refreshBar()
            self?.adoptFromFrontApp()
            self?.followSystemFocus()
        }
        on(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            self?.adoptFromFrontApp()
            self?.followSystemFocus()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleLayout() }
        }
    }

    private func trackIfEditor(_ running: NSRunningApplication) {
        guard apps[running.processIdentifier] == nil, running.activationPolicy == .regular,
              let url = running.bundleURL, let editor = Editor(appURL: url) else { return }
        apps[running.processIdentifier] = TrackedApp(running: running, editor: editor, delegate: self)
    }

    private func untrack(_ running: NSRunningApplication) {
        guard let app = apps.removeValue(forKey: running.processIdentifier) else { return }
        app.stop()
        windows.values.filter { $0.app === app }.forEach { remove($0.id, focusNext: false) }
        followSystemFocus()
    }

    func app(_ app: TrackedApp, didReceive notification: String, from element: AXUIElement) {
        switch notification {
        case kAXWindowCreatedNotification:
            Task {
                for delay in [0, 150, 500, 1500] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    adoptWindows(of: app)
                }
            }
        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            adoptWindows(of: app)
            followSystemFocus()
        case kAXUIElementDestroyedNotification:
            if let window = managed(element) { remove(window.id, focusNext: isTabBarShown && app.running.isActive) }
        case kAXTitleChangedNotification:
            if let window = managed(element) {
                let workspace = workspaceTitle(of: element, in: app)
                if workspace.path != nil || workspace.name != window.workspace.name { window.workspace = workspace }
                refreshBar()
            }
        case kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowDeminiaturizedNotification:
            if isTabBarShown, managed(element) != nil { scheduleLayout(after: .milliseconds(150)) }
        default:
            break
        }
    }

    private func adoptFromFrontApp() {
        guard let front = NSWorkspace.shared.frontmostApplication, let app = apps[front.processIdentifier] else { return }
        adoptWindows(of: app)
    }

    private func adoptWindows(of app: TrackedApp) {
        guard apps[app.running.processIdentifier] === app else { return }
        for element in app.windows where managed(element) == nil {
            adopt(element, in: app)
        }
    }

    private func adopt(_ element: AXUIElement, in app: TrackedApp) {
        let window = ManagedWindow(
            id: nextWindowID, element: element, app: app, workspace: workspaceTitle(of: element, in: app))
        nextWindowID += 1
        windows[window.id] = window
        app.watch(element)
        stage.add(window.id)
        if screenID == nil { screenID = screen(containing: element.frame)?.displayID }
        scheduleLayout()
        followSystemFocus()
    }

    private func remove(_ id: WindowID, focusNext: Bool) {
        guard windows.removeValue(forKey: id) != nil else { return }
        let wasActive = stage.active == id
        stage.remove(id)
        if windows.isEmpty { screenID = nil }
        scheduleLayout()
        if wasActive, focusNext { focusActiveTab() } else { refreshBar() }
    }

    private func managed(_ element: AXUIElement) -> ManagedWindow? {
        windows.values.first { CFEqual($0.element, element) }
    }

    private func workspaceTitle(of element: AXUIElement, in app: TrackedApp) -> WorkspaceTitle {
        let title: String = element.value(kAXTitleAttribute) ?? ""
        let document: String? = element.value(kAXDocumentAttribute)
        return .resolve(
            title: title,
            document: document.flatMap { URL(string: $0)?.path(percentEncoded: false) },
            openPaths: app.editor.openPaths(),
            productName: app.editor.name)
    }
}

extension StageController {
    private var screen: NSScreen? {
        NSScreen.screens.first { $0.displayID == screenID } ?? NSScreen.main
    }

    private func screen(containing frame: CGRect?) -> NSScreen? {
        guard let frame, let primary = NSScreen.screens.first else { return nil }
        let center = NSPoint(x: frame.midX, y: primary.frame.maxY - frame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
    }

    private func barHeight(on screen: NSScreen) -> CGFloat {
        max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top, 36)
    }

    private func contentBounds(on screen: NSScreen) -> CGRect {
        let top = barHeight(on: screen)
        let dockHides = UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "autohide") ?? false
        let area = dockHides ? screen.frame : screen.visibleFrame
        let primaryHeight = NSScreen.screens[0].frame.maxY
        return CGRect(
            x: area.minX, y: primaryHeight - screen.frame.maxY + top,
            width: area.width, height: screen.frame.maxY - top - area.minY)
    }

    /// Moves a frame from a display that is gone to the current one.
    private func onScreen(_ frame: CGRect) -> CGRect {
        guard screen(containing: frame) == nil, let screen else { return frame }
        let bounds = contentBounds(on: screen)
        return CGRect(
            x: bounds.minX, y: bounds.minY, width: min(frame.width, bounds.width), height: min(frame.height, bounds.height))
    }

    private func scheduleLayout(after delay: Duration = .zero) {
        layoutTask?.cancel()
        layoutTask = Task {
            try? await Task.sleep(for: delay)
            for _ in 0..<8 {
                while NSEvent.pressedMouseButtons & 1 != 0, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                if Task.isCancelled || layoutWindows() { return }
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
            }
        }
    }

    private func layoutWindows() -> Bool {
        refreshBar()
        guard isTabBarShown, let screen else { return true }
        let responding = respondingWindows
        var isSettled = responding.count == windows.count
        for window in responding {
            isSettled = place(window, on: screen) && isSettled
        }
        return isSettled
    }

    private func place(_ window: ManagedWindow, on screen: NSScreen) -> Bool {
        let element = window.element
        let frame = contentBounds(on: screen)
        guard let current = element.frame else {
            guard element.isGone else { return false }
            remove(window.id, focusNext: false)
            return true
        }
        if element.isMinimized { return true }
        if element.isFullScreen {
            element.set("AXFullScreen", kCFBooleanFalse)
            return false
        }
        if current.height > frame.height, element.isResizable == false {
            return coverTitleBar(of: element, at: current, on: screen)
        }
        window.originalFrame = window.originalFrame ?? current
        if current.isClose(to: frame) { return true }
        element.frame = frame
        return element.frame?.isClose(to: frame) ?? true
    }

    /// Editors in non-native full screen keep the display's size, so the bar goes over their title bar.
    private func coverTitleBar(of element: AXUIElement, at current: CGRect, on screen: NSScreen) -> Bool {
        let bottom = NSScreen.screens[0].frame.maxY - screen.frame.minY
        let target = CGRect(origin: CGPoint(x: screen.frame.minX, y: bottom - current.height), size: current.size)
        if current.isClose(to: target) { return true }
        element.frame = target
        return element.frame?.isClose(to: target) ?? true
    }

    private func focusActiveTab() {
        refreshBar()
        guard let window = stage.active.flatMap({ windows[$0] }) else { return }
        pendingFocus = (window.id, .now + 0.6)
        if window.element.isMinimized { window.element.set(kAXMinimizedAttribute, kCFBooleanFalse) }
        window.element.set(kAXMainAttribute, kCFBooleanTrue)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        if !window.app.running.isActive { window.app.running.bringToFront() }
    }

    private func followSystemFocus() {
        defer { refreshBar() }
        guard let window = frontWindow else { return }
        removeWindowButtons(of: window)
        if let pending = pendingFocus, pending.deadline > .now {
            if pending.window == window.id { pendingFocus = nil }
            return
        }
        stage.select(window.id)
    }

    private func removeWindowButtons(of window: ManagedWindow) {
        guard isTabBarShown, !window.hasEnteredFullScreen, window.app.editor.usesSimpleFullScreen else { return }
        window.hasEnteredFullScreen = true
        Task {
            // careful: a new window may still be entering full screen by itself, and toggling it then takes it back out.
            try? await Task.sleep(for: .seconds(1))
            guard window.element.isResizable == true, !window.element.isFullScreen else { return }
            guard isTabBarShown, frontWindow === window else {
                window.hasEnteredFullScreen = false
                return
            }
            window.app.toggleFullScreen()
            scheduleLayout(after: .milliseconds(300))
        }
    }

    private var frontWindow: ManagedWindow? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        return apps[front.processIdentifier]?.focusedWindow.flatMap(managed)
    }

    private var isTabbedWindowInFront: Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if front == .current { return hotKeys.isEnabled }
        guard let app = apps[front.processIdentifier], windows.values.contains(where: { $0.app === app }) else {
            return false
        }
        guard let focused = app.focusedWindow else { return true }
        return managed(focused) != nil || !focused.isStandardWindow
    }

    private func refreshBar() {
        let isInFront = isTabbedWindowInFront
        hotKeys.isEnabled = isInFront
        activeIndex = stage.active.flatMap(stage.tabs.firstIndex(of:)) ?? 0
        panel.bar.update(items: stage.tabs.compactMap(tabItem), activeID: stage.active)
        guard isTabBarShown, !stage.tabs.isEmpty, let screen else {
            panel.hide()
            return
        }
        panel.place(on: screen, height: barHeight(on: screen))
        panel.isRevealingMenuBar = isShowingMenuBar || !isInFront
        if panel.isOnCurrentSpace {
            panel.showsBackdrop = isInFront
        } else if isInFront {
            bringBarToEditors()
        }
    }

    private func bringBarToEditors() {
        guard barTask == nil else { return }
        barTask = Task {
            defer { barTask = nil }
            for _ in 0..<30 {
                guard isTabBarShown, isTabbedWindowInFront else { return }
                if isFrontWindowSettled {
                    if !panel.isOnCurrentSpace { panel.moveToActiveSpace() }
                    panel.showsBackdrop = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// False while macOS is still sliding to the Space of the front window.
    private var isFrontWindowSettled: Bool {
        guard let window = frontWindow, let frame = window.element.frame,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let top = list.first(where: { $0[kCGWindowLayer as String] as? Int == 0 }),
              top[kCGWindowOwnerPID as String] as? pid_t == window.app.running.processIdentifier,
              let bounds = top[kCGWindowBounds as String] as? [String: Double], let x = bounds["X"] else { return false }
        return abs(x - frame.minX) <= 2
    }

    private func tabItem(_ id: WindowID) -> TabItem? {
        guard let window = windows[id] else { return nil }
        return TabItem(
            id: id, title: window.workspace.name,
            detail: window.workspace.location(home: NSHomeDirectory()), icon: window.app.running.icon)
    }
}

extension StageController {
    private func perform(_ command: Command) {
        switch command {
        case .toggle: toggleTabBar()
        case .select(let index): if stage.tabs.indices.contains(index) { select(stage.tabs[index]) }
        }
    }

    private func select(_ tab: WindowID) {
        stage.select(tab)
        focusActiveTab()
    }

    private func toggleTabBar() {
        guard hiding == nil else { return }
        if isTabBarShown {
            Task { await hideTabBar() }
        } else {
            showTabBar()
        }
    }

    private func showTabBar() {
        isTabBarShown = true
        scheduleLayout()
        focusActiveTab()
        followSystemFocus()
    }

    /// Editors only take the size of another display when they enter full screen there.
    private func move(to screen: NSScreen) {
        guard isTabBarShown else { return screenID = screen.displayID }
        Task {
            await hideTabBar()
            screenID = screen.displayID
            showTabBar()
        }
    }

    private func close(_ tab: WindowID) {
        guard let window = windows[tab] else { return }
        let previous = stage.active
        Task {
            if isInEditorFullScreen(window) { await leaveEditorFullScreen(window) }
            guard let button = window.element.element(kAXCloseButtonAttribute) else { return }
            AXUIElementPerformAction(button, kAXPressAction as CFString)
            guard let previous, previous != tab, stage.active == tab,
                  await waitUntil({ self.windows[tab] == nil }) else { return }
            select(previous)
        }
    }

    private func chooseFolder(for editor: Editor) {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.allowsMultipleSelection = true
        dialog.message = "Open in \(editor.name)"
        NSApp.activate()
        if dialog.runModal() == .OK {
            dialog.urls.forEach { editor.openWindow(at: $0) }
        } else {
            focusActiveTab()
        }
    }

    private func showMenuBar() {
        isShowingMenuBar = true
        refreshBar()
        Task {
            var hasReachedMenuBar = false
            var tick = 0
            while isShowingMenuBar {
                try? await Task.sleep(for: .milliseconds(200))
                let isInside = panel.frame.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation)
                hasReachedMenuBar = hasReachedMenuBar || isInside
                if !isInside, hasReachedMenuBar || tick > 15, !isMenuOpen { break }
                tick += 1
            }
            isShowingMenuBar = false
            refreshBar()
        }
    }

    private var isMenuOpen: Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowLayer as String] as? Int == NSWindow.Level.popUpMenu.rawValue }
    }
}

extension StageController: BarViewDelegate {
    func barDidSelect(tab: Int) { select(tab) }
    func barDidClose(tab: Int) { close(tab) }

    func barDidMove(tab: Int, to index: Int) {
        stage.move(tab, to: index)
        refreshBar()
    }

    func barDidPressMenuBar() { showMenuBar() }
    func barMainMenu() -> NSMenu { NSMenu(mainMenuItems()) }

    func barMenu(forTab tab: Int) -> NSMenu {
        NSMenu([ActionItem("Close Window") { [weak self] in self?.close(tab) }])
    }

    func mainMenuItems() -> [NSMenuItem] {
        let opensAtLogin = SMAppService.mainApp.status == .enabled
        return [
            ActionItem(isTabBarShown ? "Hide Tab Bar" : "Show Tab Bar") { [weak self] in
                self?.toggleTabBar()
            }.shortcut("f"),
            .separator(),
            NSMenu.submenu("Display", items: NSScreen.screens.map { screen in
                ActionItem(screen.localizedName, checked: screen == self.screen) { [weak self] in
                    self?.move(to: screen)
                }
            }),
            ActionItem("Open at Login", checked: opensAtLogin) {
                do {
                    try opensAtLogin ? SMAppService.mainApp.unregister() : SMAppService.mainApp.register()
                } catch {
                    NSAlert(error: error).runModal()
                }
            },
            .separator(),
            ActionItem("Quit Liana") { NSApp.quit() },
        ]
    }

    func barAddMenu() -> NSMenu {
        NSMenu(Editor.installed().flatMap { editor in
            let icon = NSWorkspace.shared.icon(forFile: editor.url.path(percentEncoded: false)).sized(16)
            return [
                ActionItem("Open Folder in \(editor.name)…", image: icon) { [weak self] in
                    self?.chooseFolder(for: editor)
                },
                ActionItem("New \(editor.name) Window", image: icon) { editor.openWindow() },
            ]
        })
    }
}

extension NSRunningApplication {
    func bringToFront() {
        activate()
        AXUIElementCreateApplication(processIdentifier).set(kAXFrontmostAttribute, kCFBooleanTrue)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
