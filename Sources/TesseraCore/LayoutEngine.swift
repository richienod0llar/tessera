import CoreGraphics

public enum Layout: String, CaseIterable, Codable, Sendable {
    case grid, columns, rows, side

    public var title: String {
        switch self {
        case .grid: return "Grid"
        case .columns: return "Columns"
        case .rows: return "Rows"
        case .side: return "Side"
        }
    }
}

/// Pure geometry: turns a screen rect and a window count into tile frames.
/// Coordinates are top-left origin (y grows downwards), as the Accessibility API uses.
public enum LayoutEngine {
    public static let maxTiles = 6
    public static let ratioRange: ClosedRange<CGFloat> = 0.25...0.75

    /// Frames for `count` tiles, in order: index 0 is the primary tile.
    /// `ratio` is the share of the screen the primary tile takes along the main axis.
    public static func frames(layout: Layout, count: Int, in rect: CGRect,
                              ratio: CGFloat = 0.5, gap: CGFloat = 8) -> [CGRect] {
        let n = min(count, maxTiles)
        guard n > 0, rect.width > 0, rect.height > 0 else { return [] }
        let r = min(max(ratio, ratioRange.lowerBound), ratioRange.upperBound)
        let outer = rect.insetBy(dx: gap / 2, dy: gap / 2)

        // On a portrait screen the primary goes on top instead of on the left:
        // compute the landscape layout and transpose it. Rows already stacks vertically.
        let transpose = isPortrait(rect) && layout != .rows

        return unitFrames(layout: layout, count: n, ratio: r).map { u in
            let u = transpose ? CGRect(x: u.minY, y: u.minX, width: u.height, height: u.width) : u
            let x0 = (outer.minX + u.minX * outer.width + gap / 2).rounded()
            let y0 = (outer.minY + u.minY * outer.height + gap / 2).rounded()
            let x1 = (outer.minX + u.maxX * outer.width - gap / 2).rounded()
            let y1 = (outer.minY + u.maxY * outer.height - gap / 2).rounded()
            return CGRect(x: x0, y: y0, width: max(x1 - x0, 1), height: max(y1 - y0, 1))
        }
    }

    public static func isPortrait(_ rect: CGRect) -> Bool { rect.height > rect.width }

    /// True when the primary/secondary split runs left-to-right for this layout on this screen.
    public static func splitIsHorizontal(layout: Layout, in rect: CGRect) -> Bool {
        layout != .rows && !isPortrait(rect)
    }

    /// True when tile `slot` sits on the primary side of the split, so growing it grows the ratio.
    public static func isPrimarySide(layout: Layout, tiles: Int, slot: Int) -> Bool {
        slot == 0 || (layout == .grid && (tiles == 4 || tiles == 6) && slot == tiles - 1)
    }

    /// Layout in the unit square, landscape orientation.
    static func unitFrames(layout: Layout, count n: Int, ratio r: CGFloat) -> [CGRect] {
        if n == 1 { return [CGRect(x: 0, y: 0, width: 1, height: 1)] }
        let rest = CGFloat(n - 1)

        switch layout {
        case .columns:
            let w = (1 - r) / rest
            return [CGRect(x: 0, y: 0, width: r, height: 1)]
                + (0..<n - 1).map { CGRect(x: r + CGFloat($0) * w, y: 0, width: w, height: 1) }

        case .rows:
            let h = (1 - r) / rest
            return [CGRect(x: 0, y: 0, width: 1, height: r)]
                + (0..<n - 1).map { CGRect(x: 0, y: r + CGFloat($0) * h, width: 1, height: h) }

        case .side:
            let h = 1 / rest
            return [CGRect(x: 0, y: 0, width: r, height: 1)]
                + (0..<n - 1).map { CGRect(x: r, y: CGFloat($0) * h, width: 1 - r, height: h) }

        case .grid:
            // Each new window takes half of the newest space; four make a 2x2. Five and six add a
            // third column: the primary column keeps width r, the other two split the rest.
            let m = r + (1 - r) / 2
            switch n {
            case 2:
                return [CGRect(x: 0, y: 0, width: r, height: 1),
                        CGRect(x: r, y: 0, width: 1 - r, height: 1)]
            case 3:
                return [CGRect(x: 0, y: 0, width: r, height: 1),
                        CGRect(x: r, y: 0, width: 1 - r, height: 0.5),
                        CGRect(x: r, y: 0.5, width: 1 - r, height: 0.5)]
            case 4:
                return [CGRect(x: 0, y: 0, width: r, height: 0.5),
                        CGRect(x: r, y: 0, width: 1 - r, height: 0.5),
                        CGRect(x: r, y: 0.5, width: 1 - r, height: 0.5),
                        CGRect(x: 0, y: 0.5, width: r, height: 0.5)]
            case 5:
                return [CGRect(x: 0, y: 0, width: r, height: 1),
                        CGRect(x: r, y: 0, width: m - r, height: 0.5),
                        CGRect(x: m, y: 0, width: 1 - m, height: 0.5),
                        CGRect(x: m, y: 0.5, width: 1 - m, height: 0.5),
                        CGRect(x: r, y: 0.5, width: m - r, height: 0.5)]
            default:
                return [CGRect(x: 0, y: 0, width: r, height: 0.5),
                        CGRect(x: r, y: 0, width: m - r, height: 0.5),
                        CGRect(x: m, y: 0, width: 1 - m, height: 0.5),
                        CGRect(x: m, y: 0.5, width: 1 - m, height: 0.5),
                        CGRect(x: r, y: 0.5, width: m - r, height: 0.5),
                        CGRect(x: 0, y: 0.5, width: r, height: 0.5)]
            }
        }
    }
}
