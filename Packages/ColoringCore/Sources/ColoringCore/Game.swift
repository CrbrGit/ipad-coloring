import Foundation

/// One drawing being coloured in: the rules, without anything about screen or storage. The same as `site/js/game.js` of the web app.
public struct Game: Sendable {
    /// By numbers, where each area has its colour, or free.
    public enum Mode: String, Codable, Sendable { case numbers, free }

    public struct Step: Hashable, Sendable {
        public let area: Int
        /// nil after erasing.
        public let colour: Colour?
    }

    public let picture: String
    public let mode: Mode
    public let drawing: Drawing
    public private(set) var steps: [Step] = []
    public private(set) var hints = 0
    public var seconds = 0.0
    /// The colour of each area so far.
    public private(set) var colours: [Colour?]
    /// Areas still to fill, and all areas, for each colour of the palette.
    public private(set) var left: [Int]
    public let sizes: [Int]
    private var undone: [Step] = []

    public init(picture: String, drawing: Drawing, mode: Mode) throws {
        guard !picture.isEmpty, !drawing.isLineDrawing || mode == .free else { throw NotADrawing("game") }
        (self.picture, self.drawing, self.mode) = (picture, drawing, mode)
        var sizes = drawing.palette.map { _ in 0 }
        for area in drawing.areas { sizes[area.colour] += 1 }
        (self.sizes, left) = (sizes, sizes)
        colours = drawing.areas.map { _ in nil }
    }

    /// Continues from what `stepsData` gave: plays all steps again. Throws when they do not follow the rules.
    public init(picture: String, drawing: Drawing, mode: Mode, stepsData: Data, hints: Int, seconds: Double) throws {
        try self.init(picture: picture, drawing: drawing, mode: mode)
        guard (0...1_000_000).contains(hints), seconds.isFinite, seconds >= 0 else { throw NotADrawing("progress") }
        let areas = drawing.areas
        switch mode {
        case .numbers:
            let numbers = try JSONDecoder().decode([Int].self, from: stepsData)
            for area in numbers { guard areas.indices.contains(area), fill(area, number: areas[area].colour) else { throw NotADrawing("step") } }
        case .free:
            let painted = try JSONDecoder().decode([Step].self, from: stepsData)
            guard painted.count < 200_000 else { throw NotADrawing("progress") }
            for step in painted { guard areas.indices.contains(step.area) else { throw NotADrawing("step") }; paint(step.area, step.colour) }
        }
        (self.hints, self.seconds) = (hints, seconds)
    }

    /// The steps as in the web app's backup: areas, or areas with colours.
    public var stepsData: Data {
        // Cannot fail with these values.
        (try? isFree ? JSONEncoder().encode(steps) : JSONEncoder().encode(steps.map(\.area))) ?? Data("[]".utf8)
    }

    public var isFree: Bool { mode == .free }
    public var total: Int { colours.count }
    public var filled: Int { colours.count { $0 != nil } }
    public var progress: Double { Double(filled) / Double(total) }
    /// Free colouring is complete when the player says so.
    public var isComplete: Bool { !isFree && left.allSatisfy { $0 == 0 } }
    public var canUndo: Bool { isFree && !steps.isEmpty }
    public var canRedo: Bool { !undone.isEmpty }

    // MARK: By numbers

    /// Fills an area with the palette's colour of this number. Returns whether that was right and new.
    @discardableResult
    public mutating func fill(_ area: Int, number: Int) -> Bool {
        guard !isFree, colours.indices.contains(area), colours[area] == nil, drawing.areas[area].colour == number else { return false }
        let colour = drawing.palette[number]
        colours[area] = colour
        left[number] -= 1
        steps.append(Step(area: area, colour: colour))
        return true
    }

    /// The next colour with something left to do after `number`, or nil.
    public func nextColour(after number: Int = -1) -> Int? {
        let n = left.count
        return (1...n).lazy.map { (number + $0 + n) % n }.first { left[$0] > 0 }
    }

    /// The unfilled areas of a colour, the smallest first, since those are the hardest to find.
    public func remaining(_ number: Int) -> [Int] {
        drawing.areas.indices.filter { drawing.areas[$0].colour == number && colours[$0] == nil }
            .sorted { (drawing.areas[$0].room, $0) < (drawing.areas[$1].room, $1) }
    }

    /// The smallest unfilled area of this colour. Counts as a hint.
    public mutating func hint(_ number: Int) -> Int? {
        let best = remaining(number).first
        if best != nil { hints += 1 }
        return best
    }

    // MARK: Free

    @discardableResult
    public mutating func paint(_ area: Int, _ colour: Colour?) -> Bool {
        guard isFree, colours.indices.contains(area), colours[area] != colour else { return false }
        steps.append(Step(area: area, colour: colour))
        colours[area] = colour
        undone = []
        return true
    }

    /// Takes back the last step. Returns the area that changed, or nil.
    public mutating func undo() -> Int? {
        guard isFree, let step = steps.popLast() else { return nil }
        undone.append(step)
        colours[step.area] = steps.last { $0.area == step.area }?.colour
        return step.area
    }

    public mutating func redo() -> Int? {
        guard let step = undone.popLast() else { return nil }
        steps.append(step)
        colours[step.area] = step.colour
        return step.area
    }

    /// The filled areas with their final colours, in the order in which they got them: for the replay.
    public var history: [Filled] {
        var seen = Set<Int>()
        return steps.reversed().compactMap { step in
            guard seen.insert(step.area).inserted, let colour = colours[step.area] else { return nil }
            return Filled(area: step.area, colour: colour)
        }.reversed()
    }
}

/// An area with its colour.
public struct Filled: Hashable, Sendable {
    public let area: Int
    public let colour: Colour
    public init(area: Int, colour: Colour) { (self.area, self.colour) = (area, colour) }
}

extension Game.Step: Codable {
    public init(from decoder: any Decoder) throws {
        var values = try decoder.unkeyedContainer()
        area = try values.decode(Int.self)
        colour = try values.decodeNil() ? nil : values.decode(Colour.self)
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.unkeyedContainer()
        try values.encode(area)
        if let colour { try values.encode(colour) } else { try values.encodeNil() }
    }
}
