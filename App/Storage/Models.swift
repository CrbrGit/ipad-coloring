import ColoringCore
import Foundation
import SwiftData

// Drawings are kept with everything that needs them, compressed, about 20 KB each. So neither a drawing in progress nor a
// result ever depends on the server or on a later version of the same picture.

/// A drawing in progress. There is at most one per picture.
@Model
final class SavedGame {
    @Attribute(.unique) var picture: String
    var mode: String
    var level: Int
    var areas: Int
    var steps: Data
    var hints: Int
    var seconds: Double
    @Attribute(.externalStorage) var drawing: Data
    /// A small picture of how far it is.
    @Attribute(.externalStorage) var thumb: Data?
    var progress: Double
    var updatedAt: Date

    init(_ entry: Backup.Entry, progress: Double, updatedAt: Date = .now) {
        (picture, mode, level, areas, steps) = (entry.picture, entry.mode.rawValue, entry.level, entry.areas, entry.steps)
        (hints, seconds, drawing, thumb) = (entry.hints, entry.seconds, entry.drawing, entry.thumb)
        (self.progress, self.updatedAt) = (progress, updatedAt)
    }

    var entry: Backup.Entry {
        Backup.Entry(picture: picture, mode: Game.Mode(rawValue: mode) ?? .numbers, level: level, areas: areas, steps: steps, hints: hints, seconds: seconds, drawing: drawing, thumb: thumb)
    }
}

@Model
final class FinishedDrawing {
    @Attribute(.unique) var id: String
    var picture: String
    var mode: String
    var level: Int
    var areas: Int
    var steps: Data
    var hints: Int
    var seconds: Double
    @Attribute(.externalStorage) var drawing: Data
    @Attribute(.externalStorage) var thumb: Data?
    var finishedAt: Date

    init(_ entry: Backup.Entry, id: String = UUID().uuidString.lowercased(), finishedAt: Date = .now) {
        (picture, mode, level, areas, steps) = (entry.picture, entry.mode.rawValue, entry.level, entry.areas, entry.steps)
        (hints, seconds, drawing, thumb) = (entry.hints, entry.seconds, entry.drawing, entry.thumb)
        (self.id, self.finishedAt) = (id, finishedAt)
    }

    var isFree: Bool { mode == Game.Mode.free.rawValue }
    var entry: Backup.Entry {
        Backup.Entry(picture: picture, mode: Game.Mode(rawValue: mode) ?? .numbers, level: level, areas: areas, steps: steps, hints: hints, seconds: seconds, drawing: drawing, thumb: thumb)
    }
}

/// An own picture, kept as its drawing. The photo itself is not kept.
@Model
final class OwnPicture {
    @Attribute(.unique) var id: String
    var addedAt: Date
    var level: Int
    @Attribute(.externalStorage) var drawing: Data
    @Attribute(.externalStorage) var thumb: Data

    init(id: String = "my-\(UUID().uuidString.lowercased())", addedAt: Date = .now, level: Int, drawing: Data, thumb: Data) {
        (self.id, self.addedAt, self.level, self.drawing, self.thumb) = (id, addedAt, level, drawing, thumb)
    }
}

/// All reading and writing of the local database.
@MainActor
struct Store {
    enum Place { case standard, memory, file(URL) }

    let context: ModelContext

    static func makeContainer(_ place: Place) throws -> ModelContainer {
        let schema = Schema([SavedGame.self, FinishedDrawing.self, OwnPicture.self])
        let configuration = switch place {
        case .standard: ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        case .memory: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .file(let url): ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }

    func savedGame(for picture: String) -> SavedGame? {
        var request = FetchDescriptor<SavedGame>(predicate: #Predicate { $0.picture == picture })
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// `thumb` is a small picture of how far it is. Without one the earlier one stays.
    func save(_ game: Game, thumb: Data? = nil) throws {
        if let saved = savedGame(for: game.picture) {
            (saved.mode, saved.level, saved.areas) = (game.mode.rawValue, game.drawing.level, game.total)
            (saved.steps, saved.hints, saved.seconds, saved.progress) = (game.stepsData, game.hints, game.seconds, game.progress)
            if saved.drawing != game.drawing.file { saved.drawing = game.drawing.file }
            if let thumb { saved.thumb = thumb }
            saved.updatedAt = .now
        } else {
            context.insert(SavedGame(Backup.Entry(game, thumb: thumb), progress: game.progress))
        }
        try context.save()
    }

    /// Records the result and removes the drawing in progress.
    func finish(_ game: Game, thumb: Data?) throws {
        context.insert(FinishedDrawing(Backup.Entry(game, thumb: thumb)))
        if let saved = savedGame(for: game.picture) { context.delete(saved) }
        try context.save()
    }

    func results(for picture: String) -> [FinishedDrawing] {
        (try? context.fetch(FetchDescriptor<FinishedDrawing>(predicate: #Predicate { $0.picture == picture }))) ?? []
    }

    func ownPicture(_ id: String) -> OwnPicture? {
        var request = FetchDescriptor<OwnPicture>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    func add(_ picture: OwnPicture) throws {
        context.insert(picture)
        try context.save()
    }

    /// Also removes everything that needs the picture to be shown.
    func delete(_ picture: OwnPicture) throws {
        let id = picture.id
        if let saved = savedGame(for: id) { context.delete(saved) }
        results(for: id).forEach(context.delete)
        context.delete(picture)
        try context.save()
    }

    func delete(_ result: FinishedDrawing) throws {
        context.delete(result)
        try context.save()
    }

    // MARK: Backup

    func backup(_ settings: Backup.Settings) throws -> Backup {
        Backup(settings: settings,
               games: try context.fetch(FetchDescriptor<SavedGame>()).map { .init(entry: $0.entry, progress: $0.progress, updatedAt: $0.updatedAt) },
               finished: try context.fetch(FetchDescriptor<FinishedDrawing>()).map { .init(entry: $0.entry, id: $0.id, finishedAt: $0.finishedAt) },
               photos: try context.fetch(FetchDescriptor<OwnPicture>()).map { .init(id: $0.id, addedAt: $0.addedAt, thumb: $0.thumb, drawings: [$0.level: $0.drawing]) })
    }

    /// Adds a backup to what is there; for the same picture the later version stays. All of it is stored, or nothing.
    func merge(_ backup: Backup) throws {
        do {
            for game in backup.games {
                if let own = savedGame(for: game.entry.picture) {
                    guard own.updatedAt < game.updatedAt else { continue }
                    let entry = game.entry
                    (own.mode, own.level, own.areas, own.steps) = (entry.mode.rawValue, entry.level, entry.areas, entry.steps)
                    (own.hints, own.seconds, own.drawing, own.thumb) = (entry.hints, entry.seconds, entry.drawing, entry.thumb)
                    (own.progress, own.updatedAt) = (game.progress, game.updatedAt)
                } else { context.insert(SavedGame(game.entry, progress: game.progress, updatedAt: game.updatedAt)) }
            }
            let results = Set(try context.fetch(FetchDescriptor<FinishedDrawing>()).map(\.id)), pictures = Set(try context.fetch(FetchDescriptor<OwnPicture>()).map(\.id))
            for item in backup.finished where !results.contains(item.id) { context.insert(FinishedDrawing(item.entry, id: item.id, finishedAt: item.finishedAt)) }
            for photo in backup.photos where !pictures.contains(photo.id) {
                guard let file = photo.drawing, let drawing = try? Drawing(file: file) else { continue }
                context.insert(OwnPicture(id: photo.id, addedAt: photo.addedAt, level: drawing.level, drawing: file, thumb: photo.thumb))
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
