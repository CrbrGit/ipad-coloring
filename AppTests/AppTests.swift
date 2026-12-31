import AVFoundation
import ColoringCore
import CoreGraphics
import Foundation
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import Coloring

private final class Marker {}
/// The sample pictures, laid out like the server's library.
private nonisolated let samples = Bundle(for: Marker.self).url(forResource: "library", withExtension: nil)!
private let foxID = "p-357ffa9d8f9e551c"
private let fox = try! Drawing(file: Data(contentsOf: samples.appending(path: "drawings/p-357ffa9d8f9e551c-2.bin")))

@MainActor
private func makeStore() throws -> (Store, ModelContainer) {
    let container = try Store.makeContainer(.memory)
    return (Store(context: container.mainContext), container)
}

private func makeGame(_ picture: String = foxID, mode: Game.Mode = .numbers, filled: Int = 0) throws -> Game {
    var game = try Game(picture: picture, drawing: fox, mode: mode)
    for i in 0..<filled { if game.isFree { game.paint(i, .white) } else { game.fill(i, number: fox.areas[i].colour) } }
    return game
}

/// A simple photo: a sun over a hill.
private func testImage(width: Int = 900, height: Int = 600) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let w = Double(width), h = Double(height)
    context.setFillColor(CGColor(red: 0.5, green: 0.75, blue: 0.95, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: w, height: h))
    context.setFillColor(CGColor(red: 0.98, green: 0.8, blue: 0.2, alpha: 1))
    context.fillEllipse(in: CGRect(x: w * 0.6, y: h * 0.55, width: h * 0.3, height: h * 0.3))
    context.setFillColor(CGColor(red: 0.25, green: 0.6, blue: 0.3, alpha: 1))
    context.fillEllipse(in: CGRect(x: -w * 0.2, y: -h * 0.6, width: w * 1.1, height: h))
    return context.makeImage()!
}

@MainActor @Suite struct CalendarTests {
    @Test func todayFollowsTheLocalCalendar() throws {
        let moment = try Date("2028-02-29T23:30:00Z", strategy: .iso8601)
        let london = Today(date: moment, timeZone: try #require(TimeZone(identifier: "Europe/London")))
        let paris = Today(date: moment, timeZone: try #require(TimeZone(identifier: "Europe/Paris")))
        #expect(paris.dayNumber == london.dayNumber + 1)
        #expect(london.dayNumber == Daily.dayNumber(year: 2028, month: 2, day: 29))
    }
}

@MainActor @Suite struct StoreTests {
    @Test func savingTwiceKeepsOneGame() throws {
        let (store, container) = try makeStore()
        var game = try makeGame(filled: 3)
        try store.save(game, thumb: Data([1]))
        game.fill(3, number: fox.areas[3].colour)
        try store.save(game)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<SavedGame>()) == 1)
        let saved = try #require(store.savedGame(for: foxID))
        #expect(try saved.entry.game().steps == game.steps && saved.thumb == Data([1]) && saved.progress == game.progress)
    }

    @Test func finishingMovesTheDrawingToTheResults() throws {
        let (store, container) = try makeStore()
        // The context does not keep its container alive.
        defer { withExtendedLifetime(container) {} }
        let game = try makeGame(mode: .free, filled: 5)
        try store.save(game)
        try store.finish(game, thumb: nil)
        #expect(store.savedGame(for: foxID) == nil)
        let result = try #require(store.results(for: foxID).first)
        #expect(result.isFree && result.areas == fox.areas.count)
        #expect(try result.entry.game().history == game.history)
    }

    @Test func everythingIsThereAfterOpeningAgain() throws {
        let folder = URL.temporaryDirectory.appending(path: "store-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "data.store"), game = try makeGame(filled: 7)
        do {
            let container = try Store.makeContainer(.file(file))
            try Store(context: container.mainContext).save(game)
            try Store(context: container.mainContext).finish(try makeGame("p-1", filled: 2), thumb: nil)
        }
        let container = try Store.makeContainer(.file(file)), store = Store(context: container.mainContext)
        #expect(try store.savedGame(for: foxID)?.entry.game().steps == game.steps)
        #expect(store.results(for: "p-1").count == 1)
    }

    @Test func deletingAnOwnPictureRemovesItsDrawings() throws {
        let (store, container) = try makeStore()
        defer { withExtendedLifetime(container) {} }
        let picture = OwnPicture(level: 2, drawing: fox.file, thumb: Data([1])), id = picture.id
        #expect(PictureTitle.isOwn(id))
        try store.add(picture)
        try store.save(try makeGame(id))
        try store.finish(try makeGame(id), thumb: nil)
        try store.save(try makeGame(id))
        try store.save(try makeGame())
        try store.delete(picture)
        #expect(store.ownPicture(id) == nil && store.savedGame(for: id) == nil && store.results(for: id).isEmpty && store.savedGame(for: foxID) != nil)
    }

    @Test func aBackupMovesEverythingAndKeepsWhatIsLater() throws {
        let (old, oldContainer) = try makeStore(), (new, newContainer) = try makeStore()
        defer { withExtendedLifetime((oldContainer, newContainer)) {} }
        let picture = OwnPicture(level: 2, drawing: fox.file, thumb: Data([0xFF, 0xD8, 0xFF])), id = picture.id
        try old.add(picture)
        try old.save(try makeGame(id, mode: .free, filled: 4))
        try old.save(try makeGame(filled: 2))
        try old.finish(try makeGame("p-1", filled: 9), thumb: nil)
        var settings = Backup.Settings()
        settings.table = "oak"
        let backup = try Backup(file: old.backup(settings).file())
        #expect(backup.settings == settings)
        // Later than the one in the backup, so it stays.
        try new.save(try makeGame(filled: 6))
        for _ in 0..<2 {
            try new.merge(backup)
            #expect(new.savedGame(for: foxID)?.progress == (try makeGame(filled: 6)).progress)
            #expect(try new.savedGame(for: id)?.entry.game().steps.count == 4)
            #expect(new.results(for: "p-1").count == 1 && new.ownPicture(id)?.drawing == fox.file)
        }
        // The other way round the later one replaces the earlier.
        try old.merge(try Backup(file: new.backup(settings).file()))
        #expect(old.savedGame(for: foxID)?.progress == (try makeGame(filled: 6)).progress)
    }

    @Test func settingsAreKeptAndUnknownOnesIgnored() throws {
        let name = "settings-tests-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(Backup.Settings.current(defaults) == Backup.Settings() && !Backup.Settings().showTimer)
        var settings = Backup.Settings()
        (settings.table, settings.mode, settings.sounds, settings.animations, settings.showTimer) = ("navy", .free, false, false, true)
        settings.apply(to: defaults)
        #expect(Backup.Settings.current(defaults) == settings)
        settings.table = "plaid"
        settings.apply(to: defaults)
        #expect(Backup.Settings.current(defaults).table == "navy")
    }

    @Test func milestones() throws {
        var hinted = try makeGame(filled: fox.areas.count)
        _ = hinted.hint(0)
        #expect(Statistics([FinishedDrawing(Backup.Entry(hinted, thumb: nil))]).milestones.filter(\.isReached).map(\.id).contains("first"))
        let results = [try makeGame(filled: 1), try makeGame(mode: .free, filled: 1)].map { FinishedDrawing(Backup.Entry($0, thumb: nil)) }
        #expect(Set(Statistics(results).milestones.filter(\.isReached).map(\.id)) == ["first", "noHints", "free"])
    }
}

@Suite struct CropTests {
    @Test(arguments: [0.5, 0.75, 1.0, 4.0 / 3, 2.0], [1.0, 2.5, 5.0])
    func staysInsideThePicture(aspect: Double, zoom: Double) {
        let size = CGSize(width: 3000, height: 2000)
        for centre in [CGPoint(x: -1, y: -1), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 3, y: 0.1)] {
            let r = CropState(zoom: zoom, centre: centre).rect(imageSize: size, aspect: aspect)
            #expect(r.minX >= 0 && r.minY >= 0 && r.maxX <= 3000.001 && r.maxY <= 2000.001)
            #expect(abs(r.width / r.height - aspect) < 1e-6)
        }
    }
}

/// From a file to a drawing, on the simulator's own decoders.
@MainActor @Suite struct OwnPictureTests {
    @Test(arguments: [UTType.jpeg, .png, .heic]) func aPhotoBecomesADrawing(type: UTType) async throws {
        let file = try #require(PictureFiles.encode(testImage(), type, quality: 0.9))
        // Several at once: decoding must not take the threads that everything else needs.
        let tasks = (0..<8).map { _ in Task.detached { await PictureFiles.decode(file, maxPixels: 4096) } }
        var images: [CGImage] = []
        for task in tasks { if let image = await task.value { images.append(image) } }
        #expect(images.count == 8 && images.allSatisfy { $0.width == 900 && $0.height == 600 })
        let made = try #require(await PictureFiles.draw(images[0]))
        #expect((1...3).contains(made.drawing.level) && made.drawing.areas.count >= 3 && made.thumb.starts(with: [0xFF, 0xD8]))
        #expect(try Drawing(file: made.drawing.file) == made.drawing)
    }

    @Test func aRealPictureBecomesADrawing() async throws {
        let file = try Data(contentsOf: samples.appending(path: "thumbs/p-b09076dcb03dbea6.jpg"))
        let image = try #require(await PictureFiles.decode(file, maxPixels: 4096)), made = try #require(await PictureFiles.draw(image))
        #expect(made.drawing.areas.count > 50 && made.drawing.palette.count > 10)
    }

    @Test func filesThatAreNoPicturesAreRefused() async {
        #expect(await PictureFiles.decode(Data("<html>".utf8), maxPixels: 100) == nil)
        #expect(await PictureFiles.decode(Data(), maxPixels: 100) == nil)
    }
}

/// The page as the player uses it, without fingers.
@MainActor @Suite(.serialized) struct PageTests {
    private func open(_ game: Game) async throws -> (PageModel, Store, ModelContainer) {
        let (store, container) = try makeStore()
        let model = try #require(await PageModel.make(game, store: store, reducesMotion: true))
        model.sheet.frame = CGRect(x: 0, y: 0, width: 1112, height: 834)
        model.sheet.layoutIfNeeded()
        return (model, store, container)
    }
    private func tap(_ model: PageModel, _ area: Int) {
        let label = model.shapes.areas[area].labels[0]
        model.sheet.onTap(CGPoint(x: label.x, y: label.y), 0)
    }
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
        return condition()
    }

    @Test func allAreasByNumbersThenTheResult() async throws {
        let (model, store, container) = try await open(try makeGame())
        defer { withExtendedLifetime(container) {}; model.close() }
        var used = 0
        while let area = model.game.remaining(model.number).first {
            tap(model, area)
            used += 1
        }
        #expect(used == fox.areas.count && model.game.isComplete)
        #expect(await eventually { model.summary != nil })
        #expect(model.isOver && model.summary?.areas == used && model.summary?.hints == 0)
        #expect(store.savedGame(for: foxID) == nil && store.results(for: foxID).first?.thumb != nil)
    }

    @Test func aWrongAreaPointsAtItsColour() async throws {
        let (model, _, container) = try await open(try makeGame())
        defer { withExtendedLifetime(container) {}; model.close() }
        let other = try #require(fox.areas.indices.first { fox.areas[$0].colour != model.number })
        tap(model, other)
        #expect(model.game.filled == 0 && model.nudge?.pot == .number(fox.areas[other].colour))
        // A finger held there takes the colour.
        let label = model.shapes.areas[other].labels[0]
        model.sheet.onHold(CGPoint(x: label.x, y: label.y))
        #expect(model.number == fox.areas[other].colour)
        tap(model, other)
        #expect(model.game.filled == 1)
    }

    @Test func freeColoursUndoAndEraser() async throws {
        let (model, store, container) = try await open(try makeGame(mode: .free))
        defer { withExtendedLifetime(container) {}; model.close() }
        #expect(model.colour == Colour.standard[9] && !model.game.canUndo)
        tap(model, 0)
        let green = try #require(Colour("#12ab56"))
        model.pick(green, mixed: true)
        #expect(model.pot == .mixed && model.mixedColour == green)
        tap(model, 1)
        #expect(model.game.colours[0] == Colour.standard[9] && model.game.colours[1] == green)
        model.undo()
        #expect(model.game.colours[1] == nil && model.game.canRedo)
        model.redo()
        model.pick(nil)
        tap(model, 0)
        #expect(model.game.colours[0] == nil && model.game.colours[1] == green)
        #expect(try store.savedGame(for: foxID)?.entry.game().steps == model.game.steps, "saved after each step")
    }

    @Test func theHintShowsAnAreaOfTheChosenColourInTheFreePart() async throws {
        let (model, _, container) = try await open(try makeGame())
        defer { withExtendedLifetime(container) {}; model.close() }
        let area = try #require(model.game.remaining(model.number).first), label = model.shapes.areas[area].labels[0]
        model.findArea()
        #expect(model.game.hints == 1)
        let at = model.sheet.view.screen(CGPoint(x: label.x, y: label.y))
        #expect(model.sheet.bounds.contains(at) && label.room * model.sheet.view.zoom > 20)
        #expect(model.sheet.accessibilityElements?.count == model.game.remaining(model.number).count)
        model.sheet.fit(animated: false)
        #expect(model.sheet.view.zoom < 1)
    }

    /// The app may be closed after the last area but before the result is recorded.
    @Test func reopeningACompletedDrawingFinishesIt() async throws {
        let (model, store, container) = try await open(try makeGame(filled: fox.areas.count))
        defer { withExtendedLifetime(container) {}; model.close() }
        model.completeIfFull()
        #expect(await eventually { model.summary != nil })
        #expect(store.results(for: foxID).count == 1)
    }

    @Test func theFilmShowsTheColouring() async throws {
        let film = Film(entry: Backup.Entry(try makeGame(filled: fox.areas.count), thumb: nil), name: "fox"), url = try await film.make()
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url), track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize), seconds = try await asset.load(.duration).seconds
        #expect(abs(seconds - 6) < 0.05 && max(size.width, size.height) <= 1920 && min(size.width, size.height) <= 1080 && min(size.width, size.height) > 700)
        #expect(Film.size(3000, 1000) == (1920, 640) && Film.size(1000, 1500) == (1080, 1620))
    }

    @Test func fileNamesAreSimple() async throws {
        #expect(SharedPicture.name("my-1") == "coloring")
        let shared = try #require(await SharedPicture.make(Shapes(fox), try makeGame().colours, name: "fox"))
        let image = try #require(await PictureFiles.decode(shared.data, maxPixels: 4000))
        #expect(max(image.width, image.height) == 2400)
    }
}

/// Answers the app's requests inside the tests: path to status and content.
nonisolated final class StubServer: URLProtocol, @unchecked Sendable {
    static let answers = Mutex<[String: (Int, Data)]>([:])
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, (status, data) = Self.answers.withLock { $0[url.path] } ?? (404, Data())
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Pictures from the server. One after the other, since they change the catalog everything shares.
@MainActor @Suite(.serialized) final class LibraryTests {
    private let files = LibraryFiles(folder: URL.temporaryDirectory.appending(path: "library-\(UUID().uuidString)"))
    private let base = URL(string: "https://library.invalid/coloring/library/")!

    init() { StubServer.answers.withLock { $0 = [:] } }
    isolated deinit {
        Catalog.offer([])
        try? FileManager.default.removeItem(at: files.folder)
    }

    /// As after a new start of the app.
    private func open() -> PictureLibrary {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubServer.self]
        return PictureLibrary(base: base, files: files, client: LibraryClient(base: base, configuration: configuration))
    }

    private func id(_ n: Int) -> String { "p-" + String(repeating: "0", count: 16 - String(n).count) + String(n) }

    private func serve(_ numbers: [Int], extra: String = "") throws {
        let jpeg = try #require(PictureFiles.encode(testImage(width: 60, height: 40), .jpeg, quality: 0.8))
        let entries = numbers.map { #"{"id":"\#(id($0))","version":"0123456789","category":"Family","title":{"en":"Picture \#($0)"},"level":2,"areas":106}"# }
        let list = Data(#"{"format":1,"pictures":[\#((entries + (extra.isEmpty ? [] : [extra])).joined(separator: ","))]}"#.utf8)
        StubServer.answers.withLock { answers in
            answers = ["/coloring/library/catalog.json": (200, list)]
            for number in numbers {
                answers["/coloring/library/drawings/\(id(number))-2.bin"] = (200, fox.file)
                answers["/coloring/library/thumbs/\(id(number)).jpg"] = (200, jpeg)
            }
        }
    }

    private func answerList(_ status: Int, _ text: String) {
        StubServer.answers.withLock { $0["/coloring/library/catalog.json"] = (status, Data(text.utf8)) }
    }

    private var offered: Set<String> { Set(Catalog.shared.pictures.map(\.id)) }

    @Test func theChoiceIsStoredUntilTheNextDay() throws {
        let name = "today-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let day = Date(timeIntervalSince1970: 1_798_632_000), all = (1...20).map {
            CatalogPicture(id: id($0), version: "0123456789", category: .nature, title: [:], level: 1)
        }
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults) == nil, "no pictures yet")
        // Line drawings are never the drawing of the day.
        Catalog.offer(all + [CatalogPicture(id: id(21), version: "0123456789", category: .nature, title: [:], level: 0)])
        let first = try #require(Today(date: day, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults))
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [first.id], stored: [], defaults: defaults)?.id == first.id)
        var seen: Set = [first.id]
        for later in 1..<all.count {
            let next = try #require(Today(date: day + Double(later) * 86_400, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults))
            seen.insert(next.id)
        }
        #expect(seen == Set(all.map(\.id)))
        // An empty list for a while must not forget what was shown.
        let before = Today.upcoming(defaults: defaults)
        Catalog.offer([])
        #expect(Today(date: day, timeZone: .gmt).picture(finished: [], stored: [], defaults: defaults) == nil && Today.upcoming(defaults: defaults) == before)
    }

    @Test func newPicturesArriveAndRemovedOnesLeave() async throws {
        // Unusable entries are left out, the others still count.
        try serve([1, 2, 3], extra: #"{"id":"../evil","version":"0123456789","category":"x","title":{},"level":1},{"id":5}"#)
        let library = open()
        #expect(offered.isEmpty)
        await library.update(.init())
        #expect(offered == [id(1), id(2), id(3)] && library.stored == offered && library.revision == 1 && !library.isIncomplete && library.progress == nil)
        let first = try #require(Catalog.shared.picture(id(1)))
        #expect(first.localizedTitle == "Picture 1" && first.category == PictureCategory(name: "Family"))
        #expect(files.has(.drawings, first) && files.has(.thumbs, first))
        #expect(await library.drawing(id(1)) == fox)

        // 1 is being coloured, 2 is not. Both leave the server, 4 comes.
        try serve([3, 4])
        let later = open()
        #expect(offered == [id(1), id(2), id(3)], "known at once, before the server is asked")
        await later.update(.init(games: [id(1)]))
        #expect(offered == [id(3), id(4)] && later.isStored(id(1)))
        #expect(files.has(.drawings, first) && files.has(.thumbs, first) && Catalog.shared.picture(id(1))?.localizedTitle == "Picture 1")
        #expect(Catalog.shared.picture(id(2)) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.folder.appending(path: "drawings").path).count == 3)
    }

    @Test func ofManyOnlyTheNextOnesAreKept() async throws {
        let all = Array(1...(PictureLibrary.keepAll + 50))
        try serve(all)
        let library = open()
        await library.update(.init(games: [id(1)], upcoming: [id(2), id(3)], recent: [id(3), id(4)]))
        #expect(library.stored == [id(1), id(2), id(3), id(4)])
        #expect(all.allSatisfy { files.has(.thumbs, Catalog.shared.picture(id($0))!) })
        #expect(!library.isStored(id(9)))
        #expect(await library.ensure(id(9)))
        #expect(library.isStored(id(9)))
        await library.update(.init(upcoming: [id(2)], recent: [id(9)]))
        #expect(library.stored == [id(2), id(9)])
    }

    @Test func uselessAnswersChangeNothing() async throws {
        try serve([1, 2])
        await open().update(.init())
        let before = Catalog.shared.all
        for (status, text) in [(200, "<html>"), (200, #"{"format":2,"pictures":[]}"#), (404, ""), (429, ""), (503, "")] {
            answerList(status, text)
            let library = open()
            await library.update(.init())
            #expect(Catalog.shared.all == before && library.stored == [id(1), id(2)] && library.revision == 0 && library.isIncomplete)
        }
        // An error page instead of a drawing is not stored.
        try serve([1, 2, 3])
        StubServer.answers.withLock { $0["/coloring/library/drawings/\(id(3))-2.bin"] = (200, Data("<html>".utf8)) }
        let library = open()
        await library.update(.init())
        #expect(offered.count == 3 && library.stored == [id(1), id(2)] && library.isIncomplete)
        #expect(await !library.ensure(id(3)))
        // Nor is a file that is far too large.
        StubServer.answers.withLock { $0["/coloring/library/drawings/\(id(3))-2.bin"] = (200, fox.file + Data(count: 1_000_000)) }
        #expect(await !library.ensure(id(3)))
        StubServer.answers.withLock { $0["/coloring/library/drawings/\(id(3))-2.bin"] = (200, fox.file) }
        #expect(await library.ensure(id(3)))
    }

    @Test func tryingAgainAsksAtOnce() async throws {
        let library = open()
        await library.update(.init())
        #expect(library.isIncomplete && offered.isEmpty)
        try serve([1])
        await library.retry(.init())
        #expect(!library.isIncomplete && offered == [id(1)])
    }

    /// A server that takes connections but never says anything, and one that does not run at all.
    @Test(arguments: [true, false]) func aServerThatIsDownIsGivenUpSoon(answersCalls: Bool) async throws {
        try serve([1])
        await open().update(.init())
        try files.write(Catalog.shared.all + [CatalogPicture(id: id(2), version: "0123456789", category: .nature, title: [:], level: 2)])

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isOpen = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, size) == 0 && getsockname(listener, $0, &size) == 0 }
        }
        #expect(isOpen && (!answersCalls || listen(listener, 5) == 0))

        let down = try #require(URL(string: "https://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/"))
        let library = PictureLibrary(base: down, files: files, client: LibraryClient(base: down, patience: 1))
        #expect(offered == [id(1), id(2)] && library.isStored(id(1)), "everything known is there without waiting")
        let begin = ContinuousClock.now
        await library.update(.init())
        #expect(await !library.ensure(id(2)))
        #expect(await library.ensure(id(1)), "what is stored needs no server")
        #expect(ContinuousClock.now - begin < .seconds(6))
        #expect(offered == [id(1), id(2)] && library.stored == [id(1)] && library.revision == 0)
    }

    @Test func aBuildWithoutAddressStaysOffline() async {
        let library = PictureLibrary(base: nil, files: files)
        await library.update(.init())
        #expect(!library.isUsed && !FileManager.default.fileExists(atPath: files.folder.path))
    }

    /// What the UI tests play with.
    @Test func samplePicturesAreUsable() {
        SampleLibrary.install(in: files, from: samples.path)
        let library = PictureLibrary(base: nil, files: files)
        #expect(offered.count == 8 && library.stored == offered)
    }
}
