import AppKit

struct TabItem: Equatable {
    let id: Int
    let title: String
    let detail: String?
    let icon: NSImage?
}

@MainActor
protocol BarViewDelegate: AnyObject {
    func barDidSelect(tab: Int)
    func barDidClose(tab: Int)
    func barDidMove(tab: Int, to index: Int)
    func barMenu(forTab tab: Int) -> NSMenu
    func barMainMenu() -> NSMenu
    func barAddMenu() -> NSMenu
    func barDidPressMenuBar()
}

/// A dark strip in place of the menu bar, with tabs on both sides of the notch.
@MainActor
final class BarView: NSView {
    weak var delegate: BarViewDelegate?
    var notch: ClosedRange<CGFloat>? { didSet { needsLayout = true } }

    private var items: [TabItem] = []
    private var activeID: Int?
    private var tabViews: [Int: TabView] = [:]
    private var pills: [NSView] = []
    private let mainButton = IconButton(image: LianaIcon.image(activeIndex: 0), help: "Liana")
    private let menuBarButton = IconButton(symbol: "eye", help: "Show the macOS menu bar")
    private let addButton = IconButton(symbol: "plus", help: "Add a window")
    private var dragged: (id: Int, x: CGFloat)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = BarPanel.background.cgColor
        appearance = NSAppearance(named: .darkAqua)

        mainButton.action = { [weak self] in self?.delegate?.barMainMenu().popUp(below: $0) }
        menuBarButton.action = { [weak self] _ in self?.delegate?.barDidPressMenuBar() }
        addButton.action = { [weak self] in self?.delegate?.barAddMenu().popUp(below: $0) }
        [mainButton, menuBarButton, addButton].forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func update(items: [TabItem], activeID: Int?) {
        guard items != self.items || activeID != self.activeID else { return }
        self.items = items
        self.activeID = activeID
        mainButton.image = LianaIcon.image(activeIndex: items.firstIndex { $0.id == activeID } ?? 0)
        for (id, view) in tabViews where !items.contains(where: { $0.id == id }) {
            view.removeFromSuperview()
            tabViews[id] = nil
        }
        for item in items {
            let view = tabViews[item.id] ?? makeTabView(item.id)
            view.item = item
            view.isActive = item.id == activeID
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let side: CGFloat = 28
        let y = (bounds.height - side) / 2
        mainButton.frame = NSRect(x: 12, y: y, width: side, height: side)
        addButton.frame = NSRect(x: bounds.maxX - 16 - side, y: y, width: side, height: side)
        menuBarButton.frame = NSRect(x: addButton.frame.minX - 4 - side, y: y, width: side, height: side)

        let frames = tabFrames
        pills.forEach { $0.removeFromSuperview() }
        pills = tabAreas.compactMap { area in
            let inside = frames.filter { area.insetBy(dx: -1, dy: 0).contains($0) }
            guard let first = inside.first, let last = inside.last else { return nil }
            let pill = NSView(frame: first.union(last).insetBy(dx: -2, dy: -2))
            pill.wantsLayer = true
            pill.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.09).cgColor
            pill.layer?.cornerRadius = pill.frame.height / 2
            addSubview(pill, positioned: .below, relativeTo: subviews.first)
            return pill
        }
        for (item, frame) in zip(items, frames) {
            guard let view = tabViews[item.id] else { continue }
            if let dragged, dragged.id == item.id {
                view.frame = NSRect(x: dragged.x, y: frame.minY, width: frame.width, height: frame.height)
            } else {
                view.frame = frame
            }
        }
    }

    private var tabAreas: [CGRect] {
        let height = min(bounds.height - 10, 28)
        let y = (bounds.height - height) / 2
        let start = mainButton.frame.maxX + 10
        let end = menuBarButton.frame.minX - 12
        guard let notch else { return [CGRect(x: start, y: y, width: end - start, height: height)] }
        return [
            CGRect(x: start, y: y, width: notch.lowerBound - 12 - start, height: height),
            CGRect(x: notch.upperBound + 12, y: y, width: end - notch.upperBound - 12, height: height),
        ]
    }

    private var tabFrames: [CGRect] { TabStrip.frames(count: items.count, areas: tabAreas) }

    private func makeTabView(_ id: Int) -> TabView {
        let view = TabView()
        view.onSelect = { [weak self] in self?.delegate?.barDidSelect(tab: id) }
        view.onClose = { [weak self] in self?.delegate?.barDidClose(tab: id) }
        view.menuProvider = { [weak self] in self?.delegate?.barMenu(forTab: id) }
        view.onDrag = { [weak self] x in self?.drag(id, to: x) }
        view.onDrop = { [weak self] in
            self?.dragged = nil
            self?.needsLayout = true
        }
        tabViews[id] = view
        addSubview(view)
        return view
    }

    private func drag(_ id: Int, to x: CGFloat) {
        dragged = (id, x)
        tabViews[id].map { addSubview($0) }
        let frames = tabFrames
        guard let current = items.firstIndex(where: { $0.id == id }) else { return }
        let center = x + frames[current].width / 2
        let target = frames.indices.min { abs(frames[$0].midX - center) < abs(frames[$1].midX - center) } ?? current
        if target != current { delegate?.barDidMove(tab: id, to: target) }
        needsLayout = true
    }
}

@MainActor
final class IconButton: NSView {
    var action: ((NSView) -> Void)?
    private let imageView = NSImageView()

    var image: NSImage? {
        get { imageView.image }
        set { imageView.image = newValue }
    }

    convenience init(symbol: String, help: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        self.init(image: image, help: help)
    }

    init(image: NSImage?, help: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        imageView.image = image
        imageView.contentTintColor = .secondaryLabelColor
        addSubview(imageView)
        toolTip = help
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(help)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func layout() { super.layout(); imageView.frame = bounds }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = NSColor.white.withAlphaComponent(0.1).cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
    override func mouseDown(with event: NSEvent) { action?(self) }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func accessibilityPerformPress() -> Bool { action?(self); return true }
}

@MainActor
final class TabView: NSView {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onDrag: ((CGFloat) -> Void)?
    var onDrop: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?

    var item: TabItem? { didSet { if item != oldValue { refresh() } } }
    var isActive = false { didSet { if isActive != oldValue { refresh() } } }

    private let label = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let closeButton = IconButton(symbol: "xmark", help: "Close window")
    private let iconView = NSImageView()
    private var isHovered = false { didSet { refresh() } }
    private var grabOffset: CGFloat = 0
    private var isDragging = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.borderWidth = 0.5
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        detailLabel.font = .systemFont(ofSize: 13)
        detailLabel.textColor = .white.withAlphaComponent(0.4)
        detailLabel.lineBreakMode = .byTruncatingHead
        addSubview(iconView)
        addSubview(label)
        addSubview(detailLabel)
        closeButton.action = { [weak self] _ in self?.onClose?() }
        addSubview(closeButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func refresh() {
        guard let item else { return }
        iconView.image = item.icon
        label.stringValue = item.title
        label.textColor = .white.withAlphaComponent(isActive ? 1 : 0.75)
        detailLabel.stringValue = item.detail ?? ""
        toolTip = [item.title, item.detail].compactMap { $0 }.joined(separator: "  ")
        setAccessibilityLabel(item.title)
        setAccessibilityValue(isActive ? 1 : 0)
        layer?.backgroundColor = NSColor.white.withAlphaComponent(isActive ? 0.14 : isHovered ? 0.06 : 0).cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(isActive ? 0.18 : 0).cgColor
        needsLayout = true
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        let iconSide: CGFloat = 18
        let iconX = min(12, max(4, (bounds.width - iconSide) / 2))
        iconView.frame = NSRect(x: iconX, y: (bounds.height - iconSide) / 2, width: iconSide, height: iconSide)
        let x = iconX + iconSide + 7
        let closeSide: CGFloat = 20
        closeButton.isHidden = !isHovered || bounds.width < 90
        closeButton.frame = NSRect(
            x: bounds.maxX - closeSide - 5, y: (bounds.height - closeSide) / 2, width: closeSide, height: closeSide)
        let end = closeButton.isHidden ? bounds.maxX - 10 : closeButton.frame.minX - 4
        label.sizeToFit()
        let size = label.frame.size
        let y = (bounds.height - size.height) / 2
        label.isHidden = end - x < 16
        label.frame = NSRect(x: x, y: y, width: max(0, min(size.width, end - x)), height: size.height)
        let space = end - label.frame.maxX
        detailLabel.isHidden = space < 24
        detailLabel.frame = NSRect(x: label.frame.maxX, y: y, width: max(0, space), height: size.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        let local = convert(point, from: superview)
        return !closeButton.isHidden && closeButton.frame.contains(local) ? closeButton : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        grabOffset = convert(event.locationInWindow, from: nil).x
        isDragging = false
        onSelect?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview else { return }
        let x = superview.convert(event.locationInWindow, from: nil).x - grabOffset
        if isDragging || abs(x - frame.minX) > 5 {
            isDragging = true
            onDrag?(x)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging { onDrop?() }
        isDragging = false
    }

    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { onClose?() } }
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }
    override func accessibilityPerformPress() -> Bool { onSelect?(); return true }
}
