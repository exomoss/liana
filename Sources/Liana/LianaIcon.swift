import AppKit

/// Three tabs above a window, with the active tab wide and bright.
enum LianaIcon {
    static let side: CGFloat = 18

    static func image(activeIndex: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            draw(activeIndex: activeIndex)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Liana"
        return image
    }

    private static func draw(activeIndex: Int) {
        let frame = NSBezierPath(
            roundedRect: NSRect(x: 1.75, y: 2.75, width: 14.5, height: 8.5), xRadius: 2.2, yRadius: 2.2)
        frame.lineWidth = 1.5
        NSColor.black.setStroke()
        frame.stroke()

        var x: CGFloat = 1.2
        for index in 0..<3 {
            let isActive = index == min(max(activeIndex, 0), 2)
            let tab = NSRect(x: x, y: 13.2, width: isActive ? 6.6 : 3.5, height: 2.8)
            NSColor.black.withAlphaComponent(isActive ? 1 : 0.5).setFill()
            NSBezierPath(roundedRect: tab, xRadius: 1.4, yRadius: 1.4).fill()
            x = tab.maxX + 1
        }
    }
}
