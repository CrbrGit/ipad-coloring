import Foundation

/// Everything the player created, as one file. The format of the web app, so that a player can move from one to the other.
public struct Backup: Sendable {
    public struct Settings: Codable, Equatable, Sendable {
        public var sounds = true, animations = true, showTimer = false, table = "mist", mode = Game.Mode.numbers

        public init() {}
        /// Keeps only usable values.
        public init(from decoder: any Decoder) throws {
            guard let values = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            sounds = (try? values.decode(Bool.self, forKey: .sounds)) ?? sounds
            animations = (try? values.decode(Bool.self, forKey: .animations)) ?? animations
            showTimer = (try? values.decode(Bool.self, forKey: .showTimer)) ?? showTimer
            table = (try? values.decode(String.self, forKey: .table)) ?? table
            mode = (try? values.decode(Game.Mode.self, forKey: .mode)) ?? mode
        }
    }

    /// A drawing, in progress or finished, as stored.
    public struct Entry: Sendable {
        public var picture: String, mode: Game.Mode, level: Int, areas: Int, steps: Data, hints: Int, seconds: Double
        public var drawing: Data, thumb: Data?
        public init(picture: String, mode: Game.Mode, level: Int, areas: Int, steps: Data, hints: Int, seconds: Double, drawing: Data, thumb: Data?) {
            (self.picture, self.mode, self.level, self.areas, self.steps, self.hints) = (picture, mode, level, areas, steps, hints)
            (self.seconds, self.drawing, self.thumb) = (seconds, drawing, thumb)
        }
        public init(_ game: Game, thumb: Data?) {
            self.init(picture: game.picture, mode: game.mode, level: game.drawing.level, areas: game.total, steps: game.stepsData, hints: game.hints,
                      seconds: game.seconds, drawing: game.drawing.file, thumb: thumb)
        }
        /// Brings it back to life. Throws when it is damaged.
        public func game() throws -> Game {
            try Game(picture: picture, drawing: Drawing(file: drawing), mode: mode, stepsData: steps, hints: hints, seconds: seconds)
        }
    }
    public struct InProgress: Sendable {
        public var entry: Entry, progress: Double, updatedAt: Date
        public init(entry: Entry, progress: Double, updatedAt: Date) { (self.entry, self.progress, self.updatedAt) = (entry, progress, updatedAt) }
    }
    public struct Finished: Sendable {
        public var entry: Entry, id: String, finishedAt: Date
        public init(entry: Entry, id: String, finishedAt: Date) { (self.entry, self.id, self.finishedAt) = (entry, id, finishedAt) }
    }
    public struct Photo: Sendable {
        /// Its drawing by level. The web app once made three for each picture.
        public var id: String, addedAt: Date, thumb: Data, drawings: [Int: Data]
        public init(id: String, addedAt: Date, thumb: Data, drawings: [Int: Data]) { (self.id, self.addedAt, self.thumb, self.drawings) = (id, addedAt, thumb, drawings) }
        /// The one to use.
        public var drawing: Data? { drawings[2] ?? drawings.min { $0.key < $1.key }?.value }
    }

    public enum Failure: Error { case notABackup }

    public var settings: Settings, games: [InProgress], finished: [Finished], photos: [Photo]
    public init(settings: Settings, games: [InProgress], finished: [Finished], photos: [Photo]) {
        (self.settings, self.games, self.finished, self.photos) = (settings, games, finished, photos)
    }

    // MARK: Writing

    public func file() throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "format": "coloring-backup", "version": 1, "settings": JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)),
            "games": games.map { try Self.plain($0.entry, ["progress": $0.progress, "updatedAt": Self.milliseconds($0.updatedAt)]) },
            "finished": finished.map { try Self.plain($0.entry, ["id": $0.id, "finishedAt": Self.milliseconds($0.finishedAt)]) },
            "photos": photos.map { photo in
                ["id": photo.id, "addedAt": Self.milliseconds(photo.addedAt), "thumb": photo.thumb.base64EncodedString(),
                 "drawings": Dictionary(uniqueKeysWithValues: photo.drawings.map { (String($0), $1.base64EncodedString()) })] as [String: Any]
            },
        ])
    }

    private static func milliseconds(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }

    private static func plain(_ entry: Entry, _ more: [String: Any]) throws -> [String: Any] {
        let record: [String: Any] = [
            "picture": entry.picture, "mode": entry.mode.rawValue, "level": entry.level, "areas": entry.areas, "hints": entry.hints, "seconds": entry.seconds,
            "steps": try JSONSerialization.jsonObject(with: entry.steps), "drawing": entry.drawing.base64EncodedString(), "thumb": entry.thumb?.base64EncodedString() ?? NSNull(),
        ]
        return record.merging(more) { $1 }
    }

    // MARK: Reading

    /// Reads a file and keeps only what is usable: all steps are played again. Throws when it is no backup at all.
    public init(file: Data) throws {
        guard let content = try? JSONSerialization.jsonObject(with: file) as? [String: Any], content["format"] as? String == "coloring-backup", content["version"] as? Int == 1,
              let games = content["games"] as? [Any], let finished = content["finished"] as? [Any], let photos = content["photos"] as? [Any] else { throw Failure.notABackup }
        self.games = games.compactMap { record in
            guard let record = record as? [String: Any], let date = Self.date(record["updatedAt"]), let (entry, game) = Self.checked(record) else { return nil }
            return InProgress(entry: entry, progress: game.progress, updatedAt: date)
        }
        self.finished = finished.compactMap { record in
            guard let record = record as? [String: Any], let date = Self.date(record["finishedAt"]), let id = Self.name(record["id"]), let (entry, _) = Self.checked(record) else { return nil }
            return Finished(entry: entry, id: id, finishedAt: date)
        }
        self.photos = photos.compactMap { record in
            guard let record = record as? [String: Any], let date = Self.date(record["addedAt"]), let id = Self.name(record["id"]), id.hasPrefix("my-"),
                  let thumb = Self.jpeg(record["thumb"]), let files = record["drawings"] as? [String: Any] else { return nil }
            var drawings: [Int: Data] = [:]
            for level in 0...3 {
                guard let text = files[String(level)] as? String else { continue }
                guard let file = Data(base64Encoded: text), (try? Drawing(file: file)) != nil else { return nil }
                drawings[level] = file
            }
            return drawings.isEmpty ? nil : Photo(id: id, addedAt: date, thumb: thumb, drawings: drawings)
        }
        let settings = content["settings"].flatMap { $0 as? [String: Any] } ?? [:]
        self.settings = (try? JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: settings))) ?? Settings()
    }

    private static func date(_ value: Any?) -> Date? {
        guard let value = value as? Double, value >= 0, value < 1e14 else { return nil }
        return Date(timeIntervalSince1970: value / 1000)
    }
    private static func name(_ value: Any?) -> String? { (value as? String).flatMap { $0.wholeMatch(of: /[a-z0-9-]{1,80}/) == nil ? nil : $0 } }
    private static func jpeg(_ value: Any?) -> Data? { (value as? String).flatMap { Data(base64Encoded: $0) }.flatMap { $0.starts(with: [0xFF, 0xD8]) ? $0 : nil } }

    private static func checked(_ record: [String: Any]) -> (Entry, Game)? {
        guard let picture = name(record["picture"]), let mode = (record["mode"] as? String).flatMap(Game.Mode.init), let steps = record["steps"] as? [Any],
              let data = try? JSONSerialization.data(withJSONObject: steps), let hints = record["hints"] as? Int, let seconds = record["seconds"] as? Double,
              let file = (record["drawing"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let game = try? Game(picture: picture, drawing: Drawing(file: file), mode: mode, stepsData: data, hints: hints, seconds: seconds) else { return nil }
        return (Entry(game, thumb: jpeg(record["thumb"])), game)
    }
}
