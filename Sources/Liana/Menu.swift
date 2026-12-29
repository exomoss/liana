import AppKit

final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, image: NSImage? = nil, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        self.image = image
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }

    func shortcut(_ key: String) -> ActionItem {
        keyEquivalent = key
        keyEquivalentModifierMask = [.control, .command]
        return self
    }
}

extension NSMenu {
    convenience init(_ items: [NSMenuItem]) {
        self.init()
        autoenablesItems = false
        self.items = items
    }

    // careful: closer than 6 points to the menu bar area, macOS clips the menu and hides its first item.
    @MainActor
    func popUp(below view: NSView) {
        let barBottom = view.convert(NSPoint.zero, from: nil).y
        popUp(positioning: nil, at: NSPoint(x: 0, y: barBottom + 6), in: view)
    }

    static func submenu(_ title: String, items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = NSMenu(items)
        return item
    }
}

extension NSImage {
    func sized(_ side: CGFloat) -> NSImage {
        let copy = self.copy() as! NSImage
        copy.size = NSSize(width: side, height: side)
        return copy
    }
}
