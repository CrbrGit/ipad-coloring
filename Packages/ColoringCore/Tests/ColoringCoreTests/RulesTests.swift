import CoreGraphics
import Foundation
import Testing
@testable import ColoringCore

private func again(_ game: Game) throws -> Game {
    try Game(picture: game.picture, drawing: Drawing(file: game.drawing.file), mode: game.mode, stepsData: game.stepsData, hints: game.hints, seconds: game.seconds)
}

/// `#expect` cannot take calls that change something.
private func expect(_ value: Bool, _ comment: Comment? = nil, at place: SourceLocation = #_sourceLocation) { #expect(value, comment, sourceLocation: place) }

@Suite struct GameTests {
    private let drawing: Drawing
    init() throws { drawing = try Samples.fox() }

    @Test func byNumbersOnlyTheRightColourFillsUntilAllAreDone() throws {
        var game = try Game(picture: "p-1", drawing: drawing, mode: .numbers)
        let first = drawing.areas[0].colour
        expect(!game.fill(0, number: (first + 1) % drawing.palette.count) && game.filled == 0)
        expect(game.fill(0, number: first) && !game.fill(0, number: first) && !game.fill(9999, number: 0) && !game.paint(1, .white))
        #expect(try again(game).colours == game.colours && game.colours[0] == drawing.palette[first])
        var number = game.nextColour()
        while let colour = number {
            expect(!game.isComplete)
            var room = 0
            while let area = game.hint(colour) {
                expect(drawing.areas[area].room >= room, "the smallest first")
                room = drawing.areas[area].room
                expect(game.fill(area, number: colour))
            }
            number = game.nextColour(after: colour)
        }
        expect(game.isComplete && game.progress == 1 && game.hints == drawing.areas.count - 1 && game.history.count == drawing.areas.count)
        #expect(try again(game).isComplete)
    }

    @Test func freePaintRepaintEraseUndoRedo() throws {
        let red = Colour("#ff0000")!, green = Colour("#00ff00")!, blue = Colour("#0000ff")!
        var game = try Game(picture: "p-1", drawing: drawing, mode: .free)
        expect(game.paint(0, red) && game.paint(1, green) && game.paint(0, blue) && !game.paint(0, blue))
        expect(game.history == [Filled(area: 1, colour: green), Filled(area: 0, colour: blue)])
        expect(game.undo() == 0 && game.colours[0] == red)
        expect(game.redo() == 0 && game.colours[0] == blue)
        expect(game.paint(1, nil) && game.history == [Filled(area: 0, colour: blue)])
        expect(String(decoding: game.stepsData, as: UTF8.self) == ##"[[0,"#ff0000"],[1,"#00ff00"],[0,"#0000ff"],[1,null]]"##, "as the web app writes it")
        #expect(try again(game).colours == game.colours)
        expect(game.undo() == 1 && game.colours[1] == green)
        expect(game.paint(2, red) && game.redo() == nil, "a new step ends what could be redone")
        expect(!game.isComplete)
        while game.undo() != nil {}
        expect(game.filled == 0 && !game.canUndo)
    }

    @Test(arguments: ["[0,0]", "[99999]", "[-1]", "{}", #"["0"]"#]) func impossibleStepsAreRefused(steps: String) {
        #expect(throws: (any Error).self) { try Game(picture: "p", drawing: drawing, mode: .numbers, stepsData: Data(steps.utf8), hints: 0, seconds: 0) }
    }
    @Test(arguments: [#"[[0,"red"]]"#, ##"[[99999,"#000000"]]"##, "[3]"]) func impossibleFreeStepsAreRefused(steps: String) {
        #expect(throws: (any Error).self) { try Game(picture: "p", drawing: drawing, mode: .free, stepsData: Data(steps.utf8), hints: 0, seconds: 0) }
    }
    @Test func impossibleProgressIsRefused() {
        for (picture, hints, seconds) in [("", 0, 0.0), ("p", -1, 0), ("p", 0, -1), ("p", 0, .nan)] {
            #expect(throws: (any Error).self) { try Game(picture: picture, drawing: drawing, mode: .numbers, stepsData: Data("[]".utf8), hints: hints, seconds: seconds) }
        }
    }
}

@Suite struct DrawingTests {
    @Test func everySampleIsComplete() throws {
        let entries = try Samples.entries()
        #expect(entries.count == 8)
        for entry in entries {
            #expect(entry.title["en"] != nil && entry.title["fr"] != nil && entry.author != nil && entry.license == "CC0" && entry.source != nil)
            let drawing = try Drawing(file: Samples.file(entry))
            check(drawing)
            #expect(drawing.level == entry.level && drawing.areas.count == entry.areas)
            // Written by this app and read again.
            let copy = try Drawing(level: drawing.level, width: drawing.width, height: drawing.height, palette: drawing.palette, lines: drawing.lines, areas: drawing.areas)
            #expect(try Drawing(file: copy.file) == drawing)
        }
    }

    @Test func damagedOrForeignFilesAreRefused() throws {
        let good = ##"{"format":1,"level":1,"width":400,"height":400,"palette":["#ffffff"],"lines":[[0,0,400,0,0,400,-400,0,0,-400]],"areas":[[0,[[0]],[200,200,200]]]}"##
        #expect(try Drawing(file: Zlib.pack(Data(good.utf8))).areas.count == 1)
        for (part, bad) in [(#""format":1"#, #""format":2"#), ("#ffffff", "javascript:"), ("#ffffff", "#FFFFFF"), (#""width":400"#, #""width":1000000000"#), (#""level":1"#, #""level":0"#),
                            ("[0,0,400,0,0,400,-400,0,0,-400]", "[1]"), ("[[0]]", "[[9]]"), ("[[0]]", "[]"), ("[200,200,200]", "[]"), ("[0,[[0]]", "[5,[[0]]"), ("400}", "")] where good.contains(part) {
            #expect(throws: (any Error).self, "\(bad)") { try Drawing(file: Zlib.pack(Data(good.replacingOccurrences(of: part, with: bad).utf8))) }
        }
        var file = try Zlib.pack(Data(good.utf8))
        #expect(throws: (any Error).self) { try Drawing(file: file.dropLast(9)) }
        file[20] ^= 0x55
        #expect(throws: (any Error).self) { try Drawing(file: file) }
        for junk in [Data(), Data(count: 100), Data("<html>not found</html>".utf8)] { #expect(throws: (any Error).self) { try Drawing(file: junk) } }
    }

    @Test func aFileThatWouldFillTheMemoryIsRefused() throws {
        let bomb = try Zlib.pack(Data(count: Zlib.largest + 1_000_000))
        #expect(bomb.count < 200_000)
        #expect(throws: (any Error).self) { try Zlib.unpack(bomb) }
    }

    @Test func colours() {
        #expect(Colour("#0a10ff")?.hex == "#0a10ff" && Colour("#0A10FF") == nil && Colour("0a10ff") == nil && Colour("#0a10f") == nil)
        #expect(Colour.standard.count == 76 && Set(Colour.standard).count == 76 && Colour.standard[9].hex == "#eb1e1e")
    }
}

@Suite struct DailyTests {
    @Test func staysPrefersNewPicturesAndIsPlannedAhead() throws {
        let pictures = (0..<20).map { "p-\($0)" }
        let one = try #require(DailyChoice.plan(after: nil, day: 10, pictures: pictures, finished: [], stored: [], length: 50, seed: 1))
        #expect(one.queue.count == 19)
        #expect(DailyChoice.plan(after: one, day: 10, pictures: pictures + ["new"], finished: [], stored: [], length: 50, seed: 2)?.picture == one.picture)
        #expect(DailyChoice.plan(after: one, day: 11, pictures: pictures + ["new"], finished: [], stored: [], length: 50, seed: 2)?.picture == "new")
        let planned = one.queue[3]
        #expect(DailyChoice.plan(after: one, day: 11, pictures: pictures, finished: [], stored: [planned], length: 50, seed: 2)?.picture == planned)
    }
}
