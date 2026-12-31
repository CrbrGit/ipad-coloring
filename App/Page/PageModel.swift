import ColoringCore
import SwiftUI

/// Connects the rules, the page and the controls around it: one drawing, from the first colour to the congratulations.
@Observable
final class PageModel {
    let shapes: Shapes
    @ObservationIgnored let sheet: SheetView
    private(set) var game: Game
    /// Apart from the game, so that a tick redraws only the clock and not the menus next to it.
    private(set) var seconds: Double
    /// The chosen number, or the chosen colour of free colouring, where nil is the eraser.
    private(set) var number = 0
    private(set) var colour: Colour?
    /// A colour that belongs to the area just tapped. Changes with each tap.
    private(set) var nudge: (pot: PotID, turn: Int)?
    /// The palette moves to this pot.
    private(set) var focus: (pot: PotID, turn: Int)?
    /// Colours used up. Their pots show a tick for a moment, then go.
    private(set) var gone: Set<Int> = []
    private(set) var isOver = false
    private(set) var show: Celebration?
    private(set) var summary: FinishSummary?
    var saveFailed = false

    @ObservationIgnored private let store: Store
    @ObservationIgnored var reducesMotion: Bool { didSet { sheet.reducesMotion = reducesMotion } }
    @ObservationIgnored private var hasWarned = false
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var isSkipped = false
    @ObservationIgnored private var began: ContinuousClock.Instant?
    @ObservationIgnored private var pause: Task<Void, Never>?

    enum PotID: Hashable { case number(Int), eraser, mixed, colour(Colour) }

    static func make(_ game: Game, store: Store, reducesMotion: Bool) async -> PageModel? {
        let shapes = await shapes(of: game.drawing)
        guard let sheet = await SheetView(shapes: shapes, colours: game.colours) else { return nil }
        return PageModel(game, sheet, store, reducesMotion)
    }
    @concurrent private nonisolated static func shapes(of drawing: Drawing) async -> Shapes { Shapes(drawing) }

    private init(_ game: Game, _ sheet: SheetView, _ store: Store, _ reducesMotion: Bool) {
        (self.game, self.sheet, self.store, self.reducesMotion) = (game, sheet, store, reducesMotion)
        (shapes, seconds) = (sheet.shapes, game.seconds)
        if game.isFree { colour = Colour.standard[9] } else { number = game.nextColour() ?? 0 }
        gone = Set(game.left.indices.filter { !game.isFree && game.left[$0] == 0 })
        sheet.reducesMotion = reducesMotion
        sheet.state = { [unowned self] in PageState(colours: self.game.colours, marked: isOver || self.game.isFree ? nil : number, showsNumbers: !self.game.isFree && !isOver, isDone: isOver) }
        sheet.onTap = { [unowned self] in tap($0, reach: $1) }
        sheet.onHold = { [unowned self] in hold($0) }
        sheet.describedAreas = { [unowned self] in describedAreas }
        sheet.refresh()
    }

    // MARK: Colours

    var pot: PotID { game.isFree ? colour.map { isMixed ? .mixed : .colour($0) } ?? .eraser : .number(number) }
    private(set) var isMixed = false
    /// The part of a colour's areas that is done.
    func part(_ number: Int) -> Double { 1 - Double(game.left[number]) / Double(game.sizes[number]) }
    /// The drawing's own colours for free colouring, in addition to the standard ones. A line drawing has none.
    @ObservationIgnored private(set) lazy var ownColours: [Colour] = {
        var seen = Set(Colour.standard)
        return shapes.ink == nil ? game.drawing.palette.filter { seen.insert($0).inserted } : []
    }()

    func pick(number: Int) {
        self.number = number
        focus = (.number(number), (focus?.turn ?? 0) + 1)
        sheet.refresh()
    }
    func pick(_ colour: Colour?, mixed: Bool = false) {
        self.colour = colour
        // One found with a long press may be none of the pots.
        isMixed = mixed || colour.map { !Colour.standard.contains($0) && !ownColours.contains($0) } == true
        if isMixed, let colour { mixedColour = colour }
        focus = (pot, (focus?.turn ?? 0) + 1)
    }
    /// What the pot for any other colour holds.
    private(set) var mixedColour = Colour(red: 0xFF, green: 0x6A, blue: 0x3D)

    // MARK: Fingers

    private func tap(_ point: CGPoint, reach: Double) {
        guard !isOver else { return }
        if game.isFree {
            guard let area = shapes.area(at: point) else { return }
            let before = game.colours[area]
            guard game.paint(area, colour) else { return }
            sheet.filled(area, before: before, from: point)
            save()
            return
        }
        guard let area = shapes.area(near: point, reach: reach, where: { game.colours[$0] == nil && shapes.areas[$0].colour == number }) else {
            // Another colour's area: point at that colour instead of doing nothing.
            if let other = shapes.area(at: point), game.colours[other] == nil { nudge = (.number(shapes.areas[other].colour), (nudge?.turn ?? 0) + 1) }
            return
        }
        game.fill(area, number: number)
        sheet.filled(area, before: nil, from: point)
        let used = number
        if game.isComplete {
            save()
            Task {
                try? await Task.sleep(for: .milliseconds(420))
                complete()
            }
        } else {
            if game.left[used] == 0 {
                Sounds.play(.snap)
                if let next = game.nextColour(after: used) { pick(number: next) }
                Task {
                    try? await Task.sleep(for: .milliseconds(800))
                    withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.4)) { _ = gone.insert(used) }
                }
            }
            save()
        }
    }

    private func hold(_ point: CGPoint) {
        guard !isOver, let area = shapes.area(at: point) else { return }
        if game.isFree { if let colour = game.colours[area] { pick(colour) } } else if game.colours[area] == nil { pick(number: shapes.areas[area].colour) }
    }

    /// For VoiceOver: the areas left of the chosen colour, in the order of the hints, or all when free.
    private var describedAreas: [(area: Int, label: String)] {
        guard !isOver else { return [] }
        if game.isFree { return shapes.areas.indices.map { ($0, String(localized: "Area \($0 + 1)")) } }
        return game.remaining(number).map { ($0, String(localized: "Area of colour \(number + 1)")) }
    }

    // MARK: Buttons

    func findArea() {
        guard !isOver, let area = game.hint(number) else { return }
        sheet.show(area)
        save()
    }

    func undo() {
        let before = game.colours
        if let area = game.undo() { sheet.filled(area, before: before[area]); save() }
    }
    func redo() {
        let before = game.colours
        if let area = game.redo() { sheet.filled(area, before: before[area]); save() }
    }

    // MARK: Time and storage

    func tick() { if !isOver { seconds += 1 } }

    private func stored(_ work: () throws -> Void) {
        do { try work() } catch {
            if !hasWarned { (hasWarned, saveFailed) = (true, true) }
        }
    }

    func save(thumb: Data? = nil) {
        guard !isOver else { return }
        if game.seconds != seconds { game.seconds = seconds }
        stored { try store.save(game, thumb: thumb) }
    }

    /// Saves with the small picture that the first page shows.
    func saveWithThumb() async {
        let thumb = await Self.thumb(shapes, game.colours, isDone: false)
        if !isClosed { save(thumb: thumb) }
    }

    @concurrent private nonisolated static func thumb(_ shapes: Shapes, _ colours: [Colour?], isDone: Bool) async -> Data? {
        guard let picture = Draw.picture(shapes, colours, largest: 480, lined: !isDone) else { return nil }
        return await PictureFiles.jpeg(picture, quality: isDone ? 0.78 : 0.75)
    }

    /// To be called when the page is left.
    func close() {
        isClosed = true
        pause?.cancel()
        sheet.close()
    }

    // MARK: The end

    /// On opening, in case the app was closed right after the last area.
    func completeIfFull() { if game.isComplete { complete() } }

    func complete() {
        guard !isOver, !isClosed, game.isFree ? game.filled > 0 : game.isComplete else { return }
        save()
        isOver = true
        began = .now
        Task { await celebrate() }
    }

    private func celebrate() async {
        // Kept at once: closing the app during the celebration loses nothing.
        let thumb = await Self.thumb(shapes, game.colours, isDone: true)
        stored { try store.finish(game, thumb: thumb) }
        let show = Celebration.next()
        await sheet.replay(game.history, seconds: reducesMotion ? 0 : 4.5)
        guard !isClosed else { return }
        Sounds.play(.finish)
        if !reducesMotion {
            self.show = show
            // The finished picture and the show alone for a moment.
            let pause = Task { _ = try? await Task.sleep(for: .seconds(3.5)) }
            self.pause = pause
            if isSkipped { pause.cancel() }
            await pause.value
        }
        guard !isClosed else { return }
        withAnimation(.easeOut(duration: 0.4)) { summary = FinishSummary(game, show) }
    }

    /// A tap during the celebration.
    func skip() {
        guard isOver, let began, .now - began > .milliseconds(800) else { return }
        isSkipped = true
        sheet.skip()
        pause?.cancel()
    }
}
