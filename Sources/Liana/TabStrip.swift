import CoreGraphics

/// Places equally wide tabs in the free areas of the bar, left of the notch first.
enum TabStrip {
    static let idealWidth: CGFloat = 240
    static let comfortableWidth: CGFloat = 130

    static func frames(count: Int, areas: [CGRect]) -> [CGRect] {
        guard count > 0, let first = areas.first else { return [] }
        if areas.count == 1 || first.width / CGFloat(count) >= comfortableWidth {
            return fill(first, count: count, width: min(idealWidth, first.width / CGFloat(count)))
        }
        let total = areas.reduce(0) { $0 + $1.width }
        var width = min(idealWidth, total / CGFloat(count))
        while areas.reduce(0, { $0 + Int($1.width / width) }) < count {
            width -= 1
        }
        var remaining = count
        return areas.flatMap { area in
            let fitting = min(remaining, Int(area.width / width))
            remaining -= fitting
            return fill(area, count: fitting, width: width)
        }
    }

    private static func fill(_ area: CGRect, count: Int, width: CGFloat) -> [CGRect] {
        (0..<count).map {
            CGRect(x: area.minX + CGFloat($0) * width, y: area.minY, width: width, height: area.height)
        }
    }
}
