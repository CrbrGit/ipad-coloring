import Foundation

public struct NotADrawing: Error, CustomStringConvertible {
    let what: String
    init(_ what: String) { self.what = what }
    public var description: String { "Not a drawing: \(what)" }
}

/// A page to colour in, as the server's library and the web app make it. Coordinates are quarters of a pixel of the original picture.
public struct Drawing: Sendable {
    public struct Area: Hashable, Sendable {
        /// Index in the palette.
        public let colour: Int
        /// Closed rings of lines; `n` is a line forwards, `~n` line n backwards.
        public let rings: [[Int]]
        /// Places for the number: x, y, room around it.
        public let labels: [Int]

        public init(colour: Int, rings: [[Int]], labels: [Int]) { (self.colour, self.rings, self.labels) = (colour, rings, labels) }

        /// Room at the widest place.
        public var room: Int { labels[2] }
    }

    /// 0 for a line drawing, else 1 to 3 by the number of colours.
    public let level: Int
    public let width: Int
    public let height: Int
    public let palette: [Colour]
    /// Each as its first point and then the steps to the next ones.
    public let lines: [[Int]]
    public let areas: [Area]
    /// The black of a line drawing, as closed lines; nil for others.
    public let ink: [[Int]]?
    /// The drawing as a file: JSON, compressed with zlib. Kept, so that it never has to be made again.
    public let file: Data

    public var isLineDrawing: Bool { level == 0 }

    /// Reads a file, which may be damaged or from anywhere. Throws when it is not usable.
    public init(file: Data) throws { self.init(try JSONDecoder().decode(Plain.self, from: Zlib.unpack(file)).checked(), file: file) }

    init(level: Int, width: Int, height: Int, palette: [Colour], lines: [[Int]], areas: [Area], ink: [[Int]]? = nil) throws {
        let plain = try Plain(format: 1, level: level, width: width, height: height, palette: palette, lines: lines, areas: areas, ink: ink).checked()
        self.init(plain, file: try Zlib.pack(JSONEncoder().encode(plain)))
    }

    private init(_ plain: Plain, file: Data) {
        (level, width, height, palette) = (plain.level, plain.width, plain.height, plain.palette)
        (lines, areas, ink) = (plain.lines, plain.areas, plain.ink)
        self.file = file
    }

    /// Easy, medium or hard, announced by the number of colours.
    public static func level(colours: Int) -> Int { colours < 25 ? 1 : colours <= 45 ? 2 : 3 }
}

extension Drawing: Equatable {
    public static func == (a: Drawing, b: Drawing) -> Bool {
        (a.level, a.width, a.height) == (b.level, b.width, b.height) && a.palette == b.palette && a.lines == b.lines && a.areas == b.areas && a.ink == b.ink
    }
}

private struct Plain: Codable {
    let format: Int, level: Int, width: Int, height: Int
    let palette: [Colour]
    let lines: [[Int]]
    let areas: [Drawing.Area]
    let ink: [[Int]]?

    func checked() throws -> Plain {
        func need(_ condition: Bool, _ what: String) throws { if !condition { throw NotADrawing(what) } }
        let sides = 100...8192, isLine = { (line: [Int]) in
            line.count >= 4 && line.count.isMultiple(of: 2) && line.count < 200_000 && line.allSatisfy { (-8192...8192).contains($0) }
        }
        try need(format == 1 && (ink == nil ? 1...3 : 0...0).contains(level) && sides.contains(width) && sides.contains(height), "head")
        try need((1...255).contains(palette.count), "palette")
        try need(lines.count < 20_000 && lines.allSatisfy(isLine), "lines")
        if let ink { try need(ink.count < 50_000 && ink.allSatisfy(isLine), "ink") }
        try need((1...5000).contains(areas.count), "areas")
        let numbers = -lines.count..<lines.count
        for area in areas {
            try need(palette.indices.contains(area.colour), "colour")
            try need(!area.rings.isEmpty && area.rings.allSatisfy { !$0.isEmpty && $0.allSatisfy(numbers.contains) }, "ring")
            try need(area.labels.count >= 3 && area.labels.count.isMultiple(of: 3) && area.labels.allSatisfy { (0...8192).contains($0) }, "label")
        }
        return self
    }
}

extension Drawing.Area: Codable {
    public init(from decoder: any Decoder) throws {
        var values = try decoder.unkeyedContainer()
        try self.init(colour: values.decode(Int.self), rings: values.decode([[Int]].self), labels: values.decode([Int].self))
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.unkeyedContainer()
        try values.encode(colour)
        try values.encode(rings)
        try values.encode(labels)
    }
}
