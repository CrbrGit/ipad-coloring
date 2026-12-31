import CoreGraphics
import CoreText
import Foundation

/// Where the page is on the screen: unit 0,0 of the drawing is at x, y; `zoom` is screen points per unit.
public struct PageView: Hashable, Sendable {
    public var x, y, zoom: Double
    public init(x: Double, y: Double, zoom: Double) { (self.x, self.y, self.zoom) = (x, y, zoom) }

    public func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: x + point.x * zoom, y: y + point.y * zoom) }
    public func unit(_ point: CGPoint) -> CGPoint { CGPoint(x: (point.x - x) / zoom, y: (point.y - y) / zoom) }
    public var transform: CGAffineTransform { CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: x, ty: y) }
}

/// How the page looks at one moment.
public struct PageState: Sendable {
    public var colours: [Colour?]
    /// Number whose unfilled areas are marked, or nil.
    public var marked: Int?
    public var showsNumbers: Bool
    /// The finished picture has no outlines any more, but ink stays.
    public var isDone: Bool

    public init(colours: [Colour?], marked: Int? = nil, showsNumbers: Bool = false, isDone: Bool = false) {
        (self.colours, self.marked, self.showsNumbers, self.isDone) = (colours, marked, showsNumbers, isDone)
    }
}

/// Draws on bitmaps, one thing after the other and never on the main thread. Keeps one picture of the whole page, which grows with the colours.
public actor PageRenderer {
    public nonisolated let shapes: Shapes
    private let whole: CGContext
    private let scale: Double

    /// `largest` is the longest side of the whole page, in pixels.
    public init?(_ shapes: Shapes, largest: Double) {
        scale = largest / max(shapes.size.width, shapes.size.height)
        guard let whole = Draw.context(width: Int((shapes.size.width * scale).rounded()), height: Int((shapes.size.height * scale).rounded())) else { return nil }
        (self.shapes, self.whole) = (shapes, whole)
        whole.scaleBy(x: scale, y: scale)
    }

    /// The whole page with these colours and its outlines.
    public func page(_ colours: [Colour?]) -> CGImage? {
        Draw.page(shapes, colours, in: whole, scale: scale, lined: true)
        return whole.makeImage()
    }

    /// The whole page after areas got other colours; nil erases. `outlined` draws their outlines again.
    public func page(filling areas: [(area: Int, colour: Colour?)], outlined: Bool) -> CGImage? {
        for (index, colour) in areas {
            let area = shapes.areas[index]
            Draw.fill(area, colour ?? .white, in: whole, line: (outlined ? 0.8 : 1.4) / scale)
            if outlined || shapes.ink != nil { outline(area) }
        }
        return whole.makeImage()
    }

    private func outline(_ area: Shapes.Area) {
        if shapes.ink != nil {
            // The ink of this part again, since the colour also covered half of the lines around the area.
            whole.saveGState()
            whole.clip(to: area.box.insetBy(dx: -2 / scale, dy: -2 / scale))
            Draw.outlines(shapes, in: whole, width: 0)
            whole.restoreGState()
        } else {
            whole.setStrokeColor(Draw.line)
            whole.setLineWidth(1.2 / scale)
            whole.addPath(area.path)
            whole.strokePath()
        }
    }

    /// The visible part exactly as on the screen, with numbers. Clear around the page. `ratio` is pixels per point.
    public func exact(_ state: PageState, view: PageView, size: CGSize, ratio: Double) -> CGImage? {
        guard let context = Draw.context(width: Int((size.width * ratio).rounded()), height: Int((size.height * ratio).rounded()), clear: true) else { return nil }
        Draw.exact(shapes, state, view: view, size: size, ratio: ratio, in: context)
        return context.makeImage()
    }
}

public enum Draw {
    static let line = CGColor(srgbRed: 60 / 255, green: 64 / 255, blue: 72 / 255, alpha: 0.62)
    public static let ink = CGColor(srgbRed: 27 / 255, green: 27 / 255, blue: 31 / 255, alpha: 1)

    /// A bitmap in the screen's own format, with y going down.
    static func context(width: Int, height: Int, clear: Bool = false) -> CGContext? {
        let alpha: CGImageAlphaInfo = clear ? .premultipliedFirst : .noneSkipFirst
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: 1, y: -1)
        context.setLineJoin(.round)
        return context
    }

    /// A picture of the drawing as large as wanted: a colour or nil per area, and its outlines if `lined`.
    public static func picture(_ shapes: Shapes, _ colours: [Colour?], largest: Double, lined: Bool) -> CGImage? {
        let scale = largest / max(shapes.size.width, shapes.size.height)
        guard let context = context(width: Int((shapes.size.width * scale).rounded()), height: Int((shapes.size.height * scale).rounded())) else { return nil }
        context.scaleBy(x: scale, y: scale)
        page(shapes, colours, in: context, scale: scale, lined: lined)
        return context.makeImage()
    }

    static func page(_ shapes: Shapes, _ colours: [Colour?], in context: CGContext, scale: Double, lined: Bool) {
        context.setFillColor(Colour.white.cgColor)
        // A little more, for the last row of pixels when the size was rounded up.
        context.fill(CGRect(origin: .zero, size: shapes.size).insetBy(dx: -1 / scale, dy: -1 / scale))
        for (area, colour) in zip(shapes.areas, colours) { if let colour { fill(area, colour, in: context, line: 1.4 / scale) } }
        if lined || shapes.ink != nil { outlines(shapes, in: context, width: 1.2 / scale) }
    }

    /// Fills one area. With a line of about one pixel neighbours overlap a little, which hides the gaps between them.
    static func fill(_ area: Shapes.Area, _ colour: Colour, in context: CGContext, line: Double) {
        let colour = colour.cgColor
        context.setFillColor(colour)
        context.setStrokeColor(colour)
        context.setLineWidth(line)
        context.addPath(area.path)
        context.drawPath(using: .fillStroke)
    }

    /// The outlines of all areas, or the ink of a line drawing.
    static func outlines(_ shapes: Shapes, in context: CGContext, width: Double) {
        if let ink = shapes.ink {
            context.setFillColor(Self.ink)
            context.addPath(ink)
            context.fillPath(using: .evenOdd)
        } else {
            context.setStrokeColor(line)
            context.setLineWidth(width)
            context.addPath(shapes.lines)
            context.strokePath()
        }
    }

    static func exact(_ shapes: Shapes, _ state: PageState, view: PageView, size: CGSize, ratio: Double, in context: CGContext) {
        let scale = view.zoom * ratio, screen = CGRect(origin: .zero, size: size)
        let visible = shapes.areas.indices.filter { shapes.areas[$0].box.applying(view.transform).intersects(screen) }
        context.saveGState()
        context.scaleBy(x: ratio, y: ratio)
        context.concatenate(view.transform)
        context.setFillColor(Colour.white.cgColor)
        context.fill(CGRect(origin: .zero, size: shapes.size))
        for i in visible { if let colour = state.colours[i] { fill(shapes.areas[i], colour, in: context, line: (state.isDone ? 1.4 : 0.8) / scale) } }
        if let marked = state.marked, let squares {
            let wanted = visible.filter { state.colours[$0] == nil && shapes.areas[$0].colour == marked }
            if !wanted.isEmpty {
                context.saveGState()
                for i in wanted { context.addPath(shapes.areas[i].path) }
                context.clip()
                // Ten points on the screen, whatever the zoom.
                context.concatenate(view.transform.inverted())
                context.draw(squares, in: CGRect(x: 0, y: 0, width: 10, height: 10), byTiling: true)
                context.restoreGState()
            }
        }
        if !state.isDone || shapes.ink != nil { outlines(shapes, in: context, width: 1.15 / view.zoom) }
        context.restoreGState()
        guard state.showsNumbers else { return }
        for i in visible where state.colours[i] == nil {
            let area = shapes.areas[i], isMarked = area.colour == state.marked, number = Number(area.colour + 1, strong: isMarked)
            for label in area.labels {
                let height = min(24, label.room * view.zoom * number.share)
                // Too small to read until the player zooms in.
                guard height >= 7 else { continue }
                let place = view.screen(CGPoint(x: label.x, y: label.y))
                if screen.insetBy(dx: -30, dy: -30).contains(place) { number.draw(in: context, at: place, height: height, ratio: ratio) }
            }
        }
    }

    /// Small squares for the areas of the chosen colour.
    private static let squares: CGImage? = {
        guard let context = context(width: 20, height: 20) else { return nil }
        context.setFillColor(CGColor(srgbRed: 238 / 255, green: 241 / 255, blue: 246 / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        context.setFillColor(CGColor(srgbRed: 195 / 255, green: 204 / 255, blue: 218 / 255, alpha: 1))
        context.fill([CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 10, y: 10, width: 10, height: 10)])
        return context.makeImage()
    }()

    /// One number in the system's font.
    private struct Number {
        private static let size = 24.0
        nonisolated(unsafe) private static let fonts = [0.23, 0.4].map { weight in
            let plain = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let traits = [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight]] as CFDictionary
            return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(plain), traits), size, nil)
        }
        private static let colours = [CGColor(srgbRed: 86 / 255, green: 92 / 255, blue: 104 / 255, alpha: 1), CGColor(srgbRed: 16 / 255, green: 19 / 255, blue: 26 / 255, alpha: 1)]

        private let line: CTLine
        private let middle: CGPoint
        /// Height of the writing compared with the room it has.
        let share: Double

        init(_ number: Int, strong: Bool) {
            let text = String(number), font = Self.fonts[strong ? 1 : 0]
            let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: Self.colours[strong ? 1 : 0]] as CFDictionary
            line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes)!)
            middle = CGPoint(x: CTLineGetTypographicBounds(line, nil, nil, nil) / 2, y: CTFontGetCapHeight(font) / 2)
            share = [1.4, 1.15, 0.9][min(text.count, 3) - 1]
        }

        func draw(in context: CGContext, at place: CGPoint, height: Double, ratio: Double) {
            context.saveGState()
            context.translateBy(x: place.x * ratio, y: place.y * ratio)
            // Letters stand upright where y goes up.
            context.scaleBy(x: height / Self.size * ratio, y: -height / Self.size * ratio)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: -middle.x, y: -middle.y)
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}

extension Draw {
    /// One half of the drawing as it begins, the other as it ends.
    public static func halves(_ shapes: Shapes, largest: Double) -> CGImage? {
        let scale = largest / max(shapes.size.width, shapes.size.height), (w, h) = (shapes.size.width, shapes.size.height)
        guard let context = context(width: Int((w * scale).rounded()), height: Int((h * scale).rounded())) else { return nil }
        context.scaleBy(x: scale, y: scale)
        page(shapes, shapes.areas.map { shapes.palette[$0.colour] }, in: context, scale: scale, lined: true)
        let half = w / 2, lean = h * 0.08
        context.addLines(between: [.zero, CGPoint(x: half + lean, y: 0), CGPoint(x: half - lean, y: h), CGPoint(x: 0, y: h)])
        context.clip()
        page(shapes, [], in: context, scale: scale, lined: true)
        return context.makeImage()
    }
}
