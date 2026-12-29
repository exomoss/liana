import AppKit

@MainActor
final class BarPanel: NSPanel {
    static let background = NSColor(srgbRed: 0.03, green: 0.04, blue: 0.06, alpha: 1)

    let bar = BarView()
    private let backdrop = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // careful: at or below the status item level (25) the system menu bar draws on top of the tabs.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        // careful: with canJoinAllSpaces the bar also covers the top of other apps' native full screen Spaces.
        collectionBehavior = [.stationary, .ignoresCycle]
        isOpaque = true
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
        contentView = bar

        backdrop.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        backdrop.collectionBehavior = collectionBehavior
        backdrop.backgroundColor = Self.background
        backdrop.ignoresMouseEvents = true
        backdrop.hasShadow = false
        backdrop.animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Transparent instead of ordered out, so the bar keeps its place on the editors' Space.
    var isRevealingMenuBar = false {
        didSet {
            alphaValue = isRevealingMenuBar ? 0 : 1
            ignoresMouseEvents = isRevealingMenuBar
        }
    }

    var showsBackdrop = true {
        didSet { backdrop.alphaValue = showsBackdrop ? 1 : 0 }
    }

    /// AppKit also reports windows that were never shown as being on the active Space.
    var isOnCurrentSpace: Bool { isVisible && isOnActiveSpace }

    func moveToActiveSpace() {
        hide()
        backdrop.orderFrontRegardless()
        orderFrontRegardless()
    }

    func hide() {
        backdrop.orderOut(nil)
        orderOut(nil)
    }

    func place(on screen: NSScreen, height: CGFloat) {
        let frame = screen.frame
        backdrop.setFrame(frame, display: true)
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, left.maxX < right.minX {
            bar.notch = (left.maxX - frame.minX)...(right.minX - frame.minX)
        } else {
            bar.notch = nil
        }
    }
}
