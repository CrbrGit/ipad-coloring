import Foundation
import SwiftUI
import Synchronization

/// One of the categories the app knows, or another folder of the server's library under its own name.
nonisolated struct PictureCategory: Hashable, Identifiable, Codable {
    let name: String
    var id: String { name }

    static let nature = Self(name: "nature"), animals = Self(name: "animals"), cities = Self(name: "cities")
    static let art = Self(name: "art"), space = Self(name: "space"), food = Self(name: "food")
    static let known = [nature, animals, cities, art, space, food]
    /// All line drawings, whatever their folder. No folder can have this name.
    static let lines = Self(name: "*lines")

    init(name: String) { self.name = name }
    init(from decoder: any Decoder) throws { name = String(try decoder.singleValueContainer().decode(String.self).prefix(40)) }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }

    var title: Text {
        switch self {
        case .nature: Text("Nature")
        case .animals: Text("Animals")
        case .cities: Text("Cities")
        case .art: Text("Art")
        case .space: Text("Space")
        case .food: Text("Food")
        case .lines: Text("Line Drawings")
        default: name.isEmpty ? Text("Other") : Text(verbatim: name)
        }
    }

    var symbol: String {
        switch self {
        case .nature: "leaf"
        case .animals: "bird"
        case .cities: "building.2"
        case .art: "paintpalette"
        case .space: "moon.stars"
        case .food: "fork.knife"
        case .lines: "pencil.and.outline"
        default: "folder"
        }
    }
}

nonisolated struct CatalogPicture: Codable, Identifiable, Hashable {
    let id: String
    let version: String
    let category: PictureCategory
    let title: [String: String]
    /// 0 for a line drawing, else 1 to 3 by the number of colours.
    let level: Int
    var author: String?
    var source: String?
    var license: String?
    /// No longer offered, but still needed for a drawing in progress or a result.
    var gone: Bool?

    init(id: String, version: String, category: PictureCategory, title: [String: String], level: Int, author: String? = nil, source: String? = nil, license: String? = nil) {
        (self.id, self.version, self.category, self.title, self.level) = (id, version, category, title, level)
        (self.author, self.source, self.license) = (author, source, license)
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let text = { (key: CodingKeys, most: Int) in (try? values.decode(String.self, forKey: key)).map { String($0.prefix(most)) } }
        id = try values.decode(String.self, forKey: .id)
        version = try values.decode(String.self, forKey: .version)
        level = try values.decode(Int.self, forKey: .level)
        category = (try? values.decode(PictureCategory.self, forKey: .category)) ?? PictureCategory(name: "")
        title = ((try? values.decode([String: String].self, forKey: .title)) ?? [:]).mapValues { String($0.prefix(120)) }
        (author, source, license) = (text(.author, 300), text(.source, 300), text(.license, 300))
        gone = (try? values.decode(Bool.self, forKey: .gone)) == true ? true : nil
    }

    var isUsable: Bool { id.wholeMatch(of: /p-[0-9a-f]{16}/) != nil && version.wholeMatch(of: /[0-9a-f]{10}/) != nil && (0...3).contains(level) }

    var leaving: Self {
        var copy = self
        copy.gone = true
        return copy
    }

    /// In the language the app is running in, else English.
    var localizedTitle: String {
        let language = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
        return title[language] ?? title["en"] ?? String(localized: "Picture")
    }
}

/// The pictures of the server's library, as far as this iPad knows them.
nonisolated struct Catalog {
    /// Everything to choose from.
    let pictures: [CatalogPicture]
    /// Also those no longer offered.
    let all: [CatalogPicture]
    private let byID: [String: CatalogPicture]

    private init(_ all: [CatalogPicture]) {
        self.all = all
        pictures = all.filter { $0.gone != true }
        byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
    }

    private static let current = Mutex(Catalog([]))
    static var shared: Catalog { current.withLock { $0 } }

    static func offer(_ pictures: [CatalogPicture]) {
        let catalog = Catalog(pictures)
        current.withLock { $0 = catalog }
    }

    func picture(_ id: String) -> CatalogPicture? { byID[id] }
}

enum PictureTitle {
    static func isOwn(_ id: String) -> Bool { id.hasPrefix("my-") }
    static func of(_ id: String) -> String {
        if isOwn(id) { return String(localized: "My picture") }
        return Catalog.shared.picture(id)?.localizedTitle ?? String(localized: "Picture")
    }
}

/// Pictures opened lately, latest first. They stay on the device for a while.
enum RecentPictures {
    static var ids: [String] { UserDefaults.standard.stringArray(forKey: SettingKey.recent) ?? [] }
    static func add(_ id: String) {
        UserDefaults.standard.set(Array(([id] + ids.filter { $0 != id }).prefix(30)), forKey: SettingKey.recent)
    }
}
