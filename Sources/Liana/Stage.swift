typealias WindowID = Int

/// The ordered tabs, one window each, and which of them is active.
struct Stage {
    private(set) var tabs: [WindowID] = []
    private(set) var active: WindowID?

    mutating func add(_ window: WindowID) {
        guard !tabs.contains(window) else { return }
        tabs.append(window)
        active = active ?? window
    }

    mutating func remove(_ window: WindowID) {
        guard let index = tabs.firstIndex(of: window) else { return }
        tabs.remove(at: index)
        if active == window {
            active = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)]
        }
    }

    mutating func select(_ window: WindowID) {
        if tabs.contains(window) { active = window }
    }

    mutating func move(_ window: WindowID, to index: Int) {
        guard let from = tabs.firstIndex(of: window) else { return }
        tabs.remove(at: from)
        tabs.insert(window, at: min(max(index, 0), tabs.count))
    }
}
