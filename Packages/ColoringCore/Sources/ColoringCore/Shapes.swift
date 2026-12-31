import CoreGraphics

/// What is needed to draw a drawing and to find what was tapped. Never changes, so it may be used from anywhere.
public final class Shapes: @unchecked Sendable {
    public struct Label: Hashable, Sendable { public let x, y, room: Double }
    public struct Area {
        /// Index in the palette.
        public let colour: Int
        public let path: CGPath
        public let box: CGRect
        public let labels: [Label]
    }

    public let size: CGSize
    public let palette: [Colour]
    public let areas: [Area]
    /// All outlines.
    public let lines: CGPath
    /// The black of a line drawing, which has no other outlines; nil for others.
    public let ink: CGPath?

    public init(_ drawing: Drawing) {
        size = CGSize(width: drawing.width, height: drawing.height)
        palette = drawing.palette
        let points = drawing.lines.map(Self.unfolded), backwards = points.map { Array($0.reversed()) }
        let lines = CGMutablePath()
        for line in points { lines.move(to: line[0]); Self.trace(line, in: lines) }
        self.lines = lines
        ink = drawing.ink.map { closed in
            let path = CGMutablePath()
            for line in closed.map(Self.unfolded) { path.move(to: line[0]); Self.trace(line, in: path); path.closeSubpath() }
            return path
        }
        areas = drawing.areas.map { area in
            let path = CGMutablePath()
            for ring in area.rings {
                for (i, n) in ring.enumerated() {
                    let line = n < 0 ? backwards[~n] : points[n]
                    if i == 0 { path.move(to: line[0]) }
                    Self.trace(line, in: path)
                }
                path.closeSubpath()
            }
            let labels = stride(from: 0, to: area.labels.count, by: 3).map {
                Label(x: Double(area.labels[$0]), y: Double(area.labels[$0 + 1]), room: Double(area.labels[$0 + 2]))
            }
            return Area(colour: area.colour, path: path, box: path.boundingBox, labels: labels)
        }
    }

    private static func unfolded(_ line: [Int]) -> [CGPoint] {
        var x = 0, y = 0
        return stride(from: 0, to: line.count, by: 2).map {
            x += line[$0]
            y += line[$0 + 1]
            return CGPoint(x: x, y: y)
        }
    }

    /// Curves through the middles between the points. Backwards the same points give the same curve, so neighbours fit exactly.
    private static func trace(_ p: [CGPoint], in path: CGMutablePath) {
        guard p.count > 2 else { path.addLine(to: p[1]); return }
        for i in 1..<max(1, p.count - 2) {
            path.addQuadCurve(to: CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2), control: p[i])
        }
        path.addQuadCurve(to: p[p.count - 1], control: p[p.count - 2])
    }

    /// The area at a point of the drawing, or nil.
    public func area(at point: CGPoint, where wanted: (Int) -> Bool = { _ in true }) -> Int? {
        areas.indices.first { areas[$0].box.contains(point) && wanted($0) && areas[$0].path.contains(point) }
    }

    /// The nearest wanted area up to `reach` away, or nil: fingers are not exact.
    public func area(near point: CGPoint, reach: Double, where wanted: (Int) -> Bool) -> Int? {
        for far in [0, 0.35, 0.7, 1] {
            for i in 0..<(far == 0 ? 1 : 12) {
                let angle = Double(i) * .pi / 6
                if let found = area(at: CGPoint(x: point.x + cos(angle) * far * reach, y: point.y + sin(angle) * far * reach), where: wanted) { return found }
            }
        }
        return nil
    }
}
