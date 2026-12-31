import Testing
@testable import ColoringCore

@Suite struct TreatmentTests {
    @Test(arguments: [(640, 480, 14.0), (480, 1024, 14), (333, 251, 14), (640, 480, 120), (640, 480, 0)])
    func aMadeUpPhotoGivesTheSameAsTheWebApp(width: Int, height: Int, noise: Double) throws {
        let picture = Samples.photo(width, height, noise: noise), own = try Treatment.draw(picture), web = try WebTreatment().draw(picture)
        check(own.drawing)
        #expect(own.drawing == web.drawing)
        #expect(Treatment.miniature(own).data == web.small)
        #expect(own.drawing.width == width * 4 && own.drawing.height == height * 4 && own.drawing.areas.count >= 5)
    }

    /// Real photos and paintings, with hundreds of areas.
    @Test(arguments: try Samples.entries()) func aRealPictureGivesTheSameAsTheWebApp(entry: Samples.Entry) throws {
        let picture = try Samples.pixels(entry, longest: 1024), begin = ContinuousClock.now, own = try Treatment.draw(picture)
        print("\(entry.title["en"] ?? ""): \(own.drawing.areas.count) areas, \(own.drawing.palette.count) colours, \(ContinuousClock.now - begin)")
        check(own.drawing)
        #expect(own.drawing.areas.count > 50)
        #expect(try own.drawing == WebTreatment().draw(picture).drawing)
    }

    @Test func oneColourOnlyIsOneArea() throws {
        let drawing = try Treatment.draw(Pixels(data: [UInt8](repeating: 90, count: 200 * 200 * 4), width: 200, height: 200)).drawing
        check(drawing)
        #expect(drawing.areas.count == 1)
    }

    @Test func aPictureOfTheWrongSizeIsRefused() {
        #expect(throws: Treatment.Failure.self) { try Treatment.draw(Samples.photo(1100, 300)) }
        #expect(throws: Treatment.Failure.self) { try Treatment.draw(Samples.photo(300, 90)) }
    }

    @Test func theDifficultyFollowsFromTheColours() { #expect([1, 24, 25, 45, 46, 60].map(Drawing.level) == [1, 1, 2, 2, 3, 3]) }

    @Test func aLineDrawingIsRecognised() throws {
        let web = try WebTreatment()
        for (picture, expected) in [(Samples.page(), true), (Samples.photo(), false), (Samples.photo(noise: 0), false)] {
            #expect(Treatment.isLineDrawing(picture) == expected)
            #expect(try web.isLineDrawing(picture) == expected)
        }
    }

    @Test func aLineDrawingGivesTheSameAsInTheWebApp() throws {
        let picture = Samples.page(), own = try Treatment.lines(picture), web = try WebTreatment().lines(picture)
        check(own.drawing)
        #expect(own.drawing == web.drawing && own.small.data == web.small)
        // Wall, roof, two halves of the window, door, sun, seven boards of the fence, and the rest.
        #expect(own.drawing.areas.count == 14 && own.drawing.isLineDrawing)
        #expect(throws: NotADrawing.self) { try Game(picture: "x", drawing: own.drawing, mode: .numbers) }
        #expect(throws: Treatment.Failure.self) { try Treatment.lines(Pixels(data: [UInt8](repeating: 0, count: 400 * 300 * 4), width: 400, height: 300)) }
    }
}
