import CoreGraphics
import Foundation
import Testing
@testable import ColoringCore

/// Colour of a pixel of a picture.
private func colour(_ image: CGImage, _ x: Double, _ y: Double) -> (Int, Int, Int, Int) {
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: -x.rounded(.down), y: y.rounded(.down) + 1 - Double(image.height), width: Double(image.width), height: Double(image.height)))
    return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]), Int(pixel[3]))
}
private func isNear(_ a: (Int, Int, Int, Int), _ b: Colour) -> Bool { abs(a.0 - Int(b.red)) < 4 && abs(a.1 - Int(b.green)) < 4 && abs(a.2 - Int(b.blue)) < 4 && a.3 == 255 }

@Suite struct PageTests {
    @Test func everyAreaIsFoundAtItsNumber() throws {
        for entry in try Samples.entries() {
            let drawing = try Drawing(file: Samples.file(entry)), shapes = Shapes(drawing)
            for (i, area) in shapes.areas.enumerated() { #expect(shapes.area(at: CGPoint(x: area.labels[0].x, y: area.labels[0].y)) == i) }
            #expect(shapes.area(at: CGPoint(x: -5, y: 10)) == nil)
        }
    }

    @Test func aFingerThatMissesFindsTheNearestWantedArea() throws {
        let shapes = Shapes(try Samples.fox()), target = 5, box = shapes.areas[target].box
        let beside = CGPoint(x: box.minX - 12, y: shapes.areas[target].labels[0].y)
        #expect(shapes.area(near: beside, reach: 200) { $0 == target } == target)
        #expect(shapes.area(near: CGPoint(x: box.minX - 900, y: box.minY), reach: 20) { $0 == target } == nil)
    }

    @Test func thePageIsDrawnWithoutGapsAndInItsColours() async throws {
        let drawing = try Samples.fox(), shapes = Shapes(drawing), renderer = try #require(PageRenderer(shapes, largest: 2048))
        let all = drawing.areas.map { Optional(drawing.palette[$0.colour]) }, none = all.map { _ in Colour?.none }
        let blank = try #require(await renderer.page(none))
        #expect(blank.width == 2048 && isNear(colour(blank, 4, 4), .white))
        let whole = try #require(await renderer.page(all))
        for area in shapes.areas where area.labels[0].room > 12 { #expect(isNear(colour(whole, area.labels[0].x / 2, area.labels[0].y / 2), drawing.palette[area.colour])) }
        // One area at a time gives the same.
        _ = await renderer.page(none)
        let stepwise = try #require(await renderer.page(filling: drawing.areas.enumerated().map { ($0, drawing.palette[$1.colour]) }, outlined: true))
        for area in shapes.areas where area.labels[0].room > 12 { #expect(isNear(colour(stepwise, area.labels[0].x / 2, area.labels[0].y / 2), drawing.palette[area.colour])) }
        // Without outlines no white shines through between the areas: fill all with black.
        let black = Colour("#000000")!, dark = try #require(Draw.picture(shapes, all.map { _ in black }, largest: 1100, lined: false))
        for x in stride(from: 3.0, to: 1090, by: 7) { for y in stride(from: 3.0, to: 725, by: 5) { let c = colour(dark, x, y); #expect(c.0 < 12, "gap at \(x), \(y)") } }
        keep(whole, "fox-coloured"); keep(blank, "fox-blank")
    }

    @Test func theExactPageHasNumbersAndMarks() async throws {
        for (name, zoom, x, y) in [("whole", 0.25, 28.0, 66.0), ("near", 1.6, -2200, -1500)] {
            let drawing = try Drawing(file: Samples.file(#require(try Samples.entries().first))), shapes = Shapes(drawing), renderer = try #require(PageRenderer(shapes, largest: 1024))
            var colours = drawing.areas.map { _ in Colour?.none }
            for i in 0..<60 { colours[i] = drawing.palette[drawing.areas[i].colour] }
            let state = PageState(colours: colours, marked: 3, showsNumbers: true), begin = ContinuousClock.now
            let image = try #require(await renderer.exact(state, view: PageView(x: x, y: y, zoom: zoom), size: CGSize(width: 1112, height: 834), ratio: 2))
            print("exact \(name): \(shapes.areas.count) areas, \(ContinuousClock.now - begin)")
            #expect(image.width == 2224 && image.height == 1668)
            if name == "whole" { #expect(colour(image, 10, 10).3 == 0, "clear around the page") }
            keep(image, "exact-\(name)")
        }
    }

    @Test func theInkOfALineDrawingStaysOnTop() async throws {
        let drawing = try Treatment.lines(Samples.page()).drawing, shapes = Shapes(drawing), renderer = try #require(PageRenderer(shapes, largest: 2048))
        let red = Colour("#ff0000")!
        _ = await renderer.page(drawing.areas.map { _ in nil })
        let image = try #require(await renderer.page(filling: drawing.areas.indices.map { ($0, red) }, outlined: false))
        keep(image, "lines")
        // On the left wall of the house, and beside it.
        #expect(colour(image, 400 * 1.28, 640 * 1.28).0 < 60)
        #expect(isNear(colour(image, 440 * 1.28, 800 * 1.28), red))
    }
}
