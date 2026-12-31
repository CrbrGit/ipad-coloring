import CoreGraphics
import Foundation
import ImageIO
import JavaScriptCore
import Testing
@testable import ColoringCore

enum Samples {
    static let folder = Bundle.module.resourceURL!.appending(path: "Resources")

    struct Entry: Decodable { let id: String, level: Int, areas: Int, title: [String: String], author: String?, license: String?, source: String? }
    private struct List: Decodable { let pictures: [Entry] }

    static func entries() throws -> [Entry] {
        try JSONDecoder().decode(List.self, from: Data(contentsOf: folder.appending(path: "library/catalog.json"))).pictures
    }
    static func file(_ entry: Entry) throws -> Data { try Data(contentsOf: folder.appending(path: "library/drawings/\(entry.id)-\(entry.level).bin")) }

    /// A drawing with 137 areas.
    static func fox() throws -> Drawing { try Drawing(file: file(#require(try entries().first { $0.title["en"] == "Red Fox" }))) }

    /// The small picture of an entry, as if it were a photo.
    static func pixels(_ entry: Entry, longest: Int) throws -> Pixels {
        let url = folder.appending(path: "library/thumbs/\(entry.id).jpg")
        let image = try #require(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let scale = Double(longest) / Double(max(image.width, image.height)), width = Int(Double(image.width) * scale), height = Int(Double(image.height) * scale)
        var data = [UInt8](repeating: 255, count: width * height * 4)
        data.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return Pixels(data: data, width: width, height: height)
    }

    /// A made-up landscape: sky with a sun, hills, a lake, and noise as a camera adds it. As in the web app's tests.
    static func photo(_ width: Int = 640, _ height: Int = 480, noise: Double = 14) -> Pixels {
        var data = [UInt8](repeating: 0, count: width * height * 4), seed: Int32 = 1
        func rough() -> Double {
            seed = seed &* 1_103_515_245 &+ 12345
            return (Double(UInt32(bitPattern: seed) >> 16 & 255) / 255 - 0.5) * noise
        }
        let w = Double(width), h = Double(height)
        for y in 0..<height {
            for x in 0..<width {
                let dx = Double(x), dy = Double(y)
                let hill = h * (0.55 + 0.1 * sin(dx / 70)), lake = hypot((dx - w * 0.6) / 1.8, dy - h * 0.85) < h * 0.1, sun = hypot(dx - w * 0.2, dy - h * 0.2) < h * 0.09
                let c: [Double] = sun ? [250, 210, 60] : dy < hill ? [110 + dy / 3, 170, 235] : lake ? [50, 90, 170] : ((x >> 6) + (y >> 6)) & 1 == 1 ? [70, 130, 50] : [130, 160, 70]
                for j in 0..<3 { data[(y * width + x) * 4 + j] = UInt8(max(0, min(255, c[j] + rough()))) }
            }
        }
        return Pixels(data: data, width: width, height: height)
    }

    /// A made-up page of a colouring book: a house, a sun and a fence, with a gap of two pixels in one line, on slightly shaded paper.
    static func page(_ width: Int = 1600, _ height: Int = 1200) -> Pixels {
        var black = [Bool](repeating: false, count: width * height)
        func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
            let n = Int(hypot(x1 - x0, y1 - y0).rounded(.up)), r = 3
            for i in 0...n {
                for v in -r...r {
                    for u in -r...r where u * u + v * v <= r * r {
                        let x = Int(roundUp(x0 + (x1 - x0) * Double(i) / Double(n))) + u, y = Int(roundUp(y0 + (y1 - y0) * Double(i) / Double(n))) + v
                        if x >= 0, y >= 0, x < width, y < height { black[y * width + x] = true }
                    }
                }
            }
        }
        func path(_ p: Double...) { for i in stride(from: 2, to: p.count, by: 2) { line(p[i - 2], p[i - 1], p[i], p[i + 1]) } }
        path(400, 1000, 400, 500, 1000, 500, 1000, 1000, 400, 1000)
        path(400, 500, 700, 250, 1000, 500)
        path(480, 600, 640, 600, 640, 760, 480, 760, 480, 600)
        path(560, 600, 560, 760)
        path(760, 1000, 760, 700, 900, 700, 900, 1000)
        let at = { (i: Int) in (1300 + 120 * cos(Double(i) * .pi / 24), 250 + 120 * sin(Double(i) * .pi / 24)) }
        for i in 0..<48 { line(at(i).0, at(i).1, at(i + 1).0, at(i + 1).1) }
        for x in stride(from: 1060.0, to: 1560, by: 80) { path(x, 1000, x, 800, x + 50, 800, x + 50, 1000, x, 1000) }
        // The gap, in the wall of the house.
        for y in 880..<882 { for x in 990..<1010 { black[y * width + x] = false } }
        var data = [UInt8](repeating: 0, count: width * height * 4)
        for i in black.indices {
            let paper = 250 - 60 * Double(i % width) / Double(width)
            for (j, v) in (black[i] ? [30, 30, 34] : [paper, paper - 2, paper - 6]).enumerated() { data[4 * i + j] = UInt8(v) }
        }
        return Pixels(data: data, width: width, height: height)
    }
}

/// The web app's own code, which the Swift version has to agree with.
struct WebTreatment {
    private let context = JSContext()!

    init() throws {
        let code = try String(contentsOf: Samples.folder.appending(path: "treatment.js"), encoding: .utf8).replacingOccurrences(of: "\nexport ", with: "\n")
        context.exceptionHandler = { _, error in Issue.record("JavaScript: \(error?.toString() ?? "?")") }
        context.evaluateScript(code)
    }

    private func call(_ script: String, _ picture: Pixels) throws -> String {
        var error: JSValueRef?
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: picture.data.count, alignment: 8)
        picture.data.withUnsafeBytes { bytes.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        let array = JSObjectMakeTypedArrayWithBytesNoCopy(context.jsGlobalContextRef, kJSTypedArrayTypeUint8Array, bytes, picture.data.count, { bytes, _ in bytes?.deallocate() }, nil, &error)
        context.setObject(JSValue(jsValueRef: array, in: context), forKeyedSubscript: "data" as NSString)
        return try #require(context.evaluateScript("(({data, width, height}) => { \(script) })({data, width: \(picture.width), height: \(picture.height)})")?.toString())
    }

    private struct Answer: Decodable { let drawing: DrawingFile, small: String }
    /// Goes the way of a file, as in the app.
    struct DrawingFile: Decodable {
        let drawing: Drawing
        init(from decoder: any Decoder) throws { drawing = try Drawing(file: Zlib.pack(JSONEncoder().encode(Any_(from: decoder)))) }
    }

    func draw(_ picture: Pixels) throws -> (drawing: Drawing, small: [UInt8]) {
        try read(call("const r = new Treatment({data, width, height}).draw(); return JSON.stringify({drawing: r.drawing, small: Array.from(miniature(r, width, height).data).join()});", picture))
    }
    func lines(_ picture: Pixels) throws -> (drawing: Drawing, small: [UInt8]) {
        try read(call("const r = lineDrawing({data, width, height}); return JSON.stringify({drawing: r.drawing, small: Array.from(r.small.data).join()});", picture))
    }
    func isLineDrawing(_ picture: Pixels) throws -> Bool { try call("return String(isLineDrawing({data, width, height}));", picture) == "true" }

    private func read(_ text: String) throws -> (drawing: Drawing, small: [UInt8]) {
        let answer = try JSONDecoder().decode(Answer.self, from: Data(text.utf8))
        return (answer.drawing.drawing, answer.small.split(separator: ",").compactMap { UInt8($0) })
    }
}

/// Any JSON, to pass it on.
private struct Any_: Codable {
    private indirect enum Value { case null, number(Double), text(String), list([Any_]), object([String: Any_]) }
    private let value: Value
    init(from decoder: any Decoder) throws {
        if let object = try? [String: Any_](from: decoder) { value = .object(object); return }
        if let list = try? [Any_](from: decoder) { value = .list(list); return }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() { value = .null } else if let number = try? single.decode(Double.self) { value = .number(number) } else { value = .text(try single.decode(String.self)) }
    }
    func encode(to encoder: any Encoder) throws {
        var single = encoder.singleValueContainer()
        switch value {
        case .null: try single.encodeNil()
        case .number(let n): try n == n.rounded() ? single.encode(Int(n)) : single.encode(n)
        case .text(let t): try single.encode(t)
        case .list(let l): try single.encode(l)
        case .object(let o): try single.encode(o)
        }
    }
}

/// Whether a drawing is complete and correct: closed rings, no gaps, numbers inside their areas.
func check(_ drawing: Drawing) {
    func points(_ n: Int) -> [Point] {
        let line = drawing.lines[n < 0 ? ~n : n]
        var x = 0, y = 0
        let result = stride(from: 0, to: line.count, by: 2).map { x += line[$0]; y += line[$0 + 1]; return Point(x: Double(x), y: Double(y)) }
        return n < 0 ? result.reversed() : result
    }
    func inside(_ rings: [[Point]], _ x: Double, _ y: Double) -> Bool {
        rings.reduce(false) { odd, ring in
            ring.indices.reduce(odd) { odd, i in
                let a = ring[i], b = ring[i == 0 ? ring.count - 1 : i - 1]
                return (a.y > y) != (b.y > y) && x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x ? !odd : odd
            }
        }
    }
    var covered = 0.0, outside = 0, broken = 0, seen: [Int: Int] = [:]
    for area in drawing.areas {
        let shapes = area.rings.map { ring in
            for (i, n) in ring.enumerated() {
                seen[n, default: 0] += 1
                if points(n).last != points(ring[(i + 1) % ring.count]).first { broken += 1 }
            }
            return ring.flatMap(points)
        }
        for ring in shapes { for i in ring.indices { let a = ring[i], b = ring[(i + 1) % ring.count]; covered += (a.x * b.y - b.x * a.y) / 2 } }
        for i in stride(from: 0, to: area.labels.count, by: 3) where !inside(shapes, Double(area.labels[i]), Double(area.labels[i + 1])) { outside += 1 }
    }
    #expect(broken == 0, "each line begins where the one before ends")
    #expect(outside == 0, "every number lies in its area")
    #expect(seen.values.allSatisfy { $0 == 1 }, "each side of a line belongs to one area")
    #expect(abs(covered).rounded() == Double(drawing.width * drawing.height), "the areas cover the page without gaps")
    #expect(Set(drawing.areas.map(\.colour)).count == drawing.palette.count && Set(drawing.palette).count == drawing.palette.count, "every colour is needed, none is there twice")
}

/// Keeps a picture to look at, when the environment variable SHOTS names a folder.
func keep(_ image: CGImage?, _ name: String) {
    guard let image, let folder = ProcessInfo.processInfo.environment["SHOTS"],
          let destination = CGImageDestinationCreateWithURL(URL(filePath: folder).appending(path: "\(name).png") as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}
