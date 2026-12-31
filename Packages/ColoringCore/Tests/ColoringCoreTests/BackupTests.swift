import Foundation
import Testing
@testable import ColoringCore

@Suite struct BackupTests {
    /// Written by the web app's own `backup.js`: see scripts/web_backup.mjs.
    private let web = try! Data(contentsOf: Samples.folder.appending(path: "web-backup.json"))

    @Test func aBackupOfTheWebAppIsRead() throws {
        let backup = try Backup(file: web)
        #expect(backup.settings.table == "sage" && backup.settings.mode == .free && !backup.settings.sounds && backup.settings.animations && backup.settings.showTimer)
        #expect(backup.games.count == 2 && backup.finished.count == 1 && backup.photos.count == 1)
        let numbers = try backup.games[0].entry.game(), free = try backup.games[1].entry.game()
        #expect(numbers.steps.map(\.area) == [0, 1, 2, 3, 4] && numbers.hints == 2 && numbers.seconds == 61 && numbers.mode == .numbers)
        #expect(free.steps.count == 3 && free.colours[0] == Colour("#12ab56") && free.colours[1] == nil)
        #expect(backup.games[0].updatedAt == Date(timeIntervalSince1970: 1_798_700_000.123))
        #expect(try backup.finished[0].entry.game().isComplete && backup.finished[0].id == "11111111-2222-4333-8444-555555555555")
        #expect(backup.photos[0].id.hasPrefix("my-") && backup.photos[0].drawing != nil)
    }

    @Test func whatIsWrittenIsReadUnchanged() throws {
        let one = try Backup(file: web), file = try one.file(), two = try Backup(file: file)
        #expect(two.settings == one.settings && two.games.map(\.updatedAt) == one.games.map(\.updatedAt) && two.games.map(\.progress) == one.games.map(\.progress))
        #expect(try two.games.map { try $0.entry.game().steps } == one.games.map { try $0.entry.game().steps })
        #expect(two.finished.map(\.entry.drawing) == one.finished.map(\.entry.drawing) && two.photos.map(\.drawings) == one.photos.map(\.drawings) && two.photos.map(\.thumb) == one.photos.map(\.thumb))
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] { try file.write(to: URL(filePath: folder).appending(path: "ipad-backup.json")) }
    }

    @Test func damagedPartsAreLeftOutAndForeignFilesRefused() throws {
        for text in ["", "{}", "[]", #"{"format":"jigsaw-backup","version":1,"games":[],"finished":[],"photos":[]}"#, #"{"format":"coloring-backup","version":2,"games":[],"finished":[],"photos":[]}"#] {
            #expect(throws: Backup.Failure.self) { try Backup(file: Data(text.utf8)) }
        }
        var content = try #require(try JSONSerialization.jsonObject(with: web) as? [String: Any]), games = try #require(content["games"] as? [[String: Any]])
        games[0]["steps"] = [0, 0]
        games.append(["picture": "../evil"])
        content["games"] = games
        content["photos"] = [["id": "p-1"], 5]
        content["settings"] = ["table": 7, "mode": "other", "sounds": false, "animations": false]
        let backup = try Backup(file: JSONSerialization.data(withJSONObject: content))
        #expect(backup.games.count == 1 && backup.finished.count == 1 && backup.photos.isEmpty)
        #expect(backup.settings.table == "mist" && backup.settings.mode == .numbers && !backup.settings.sounds && !backup.settings.animations)
    }
}
