import ColoringCore
import SwiftData
import SwiftUI

struct DrawingsView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SavedGame.updatedAt, order: .reverse) private var saved: [SavedGame]
    @Query private var finished: [FinishedDrawing]
    @State private var category: PictureCategory?
    @State private var today = Today()
    @State private var daily: CatalogPicture?
    @AppStorage(SettingKey.hidesFinished) private var hidesFinished = false
    private let library = PictureLibrary.shared

    /// Read here so that the page follows changes of the library.
    private var catalog: [CatalogPicture] {
        _ = library.revision
        return Catalog.shared.pictures
    }

    /// The known categories, the line drawings, then folders of the library with other names.
    private var categories: [PictureCategory] {
        let more = Set(catalog.map(\.category)).subtracting(PictureCategory.known)
        return PictureCategory.known + (catalog.contains { $0.level == 0 } ? [.lines] : []) + more.sorted { a, b in
            a.name.isEmpty || b.name.isEmpty ? !a.name.isEmpty : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        let catalog = catalog, done = Set(finished.map(\.picture)), games = Dictionary(uniqueKeysWithValues: saved.map { ($0.picture, $0) })
        let pictures = catalog.filter { (category == nil || (category == .lines ? $0.level == 0 : $0.category == category)) && !(hidesFinished && done.contains($0.id)) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let daily { DailyBanner(picture: daily) }
                    if !saved.isEmpty { continueRow }
                    if catalog.isEmpty { noPictures } else { categoryPicker }
                    if !done.isEmpty, !catalog.isEmpty {
                        Toggle("Hide finished drawings", isOn: $hidesFinished).fixedSize().accessibilityIdentifier("hide-finished")
                    }
                    if pictures.isEmpty, !catalog.isEmpty { Text("You have finished all of these.").foregroundStyle(.secondary) }
                    LazyVGrid(columns: pictureColumns, spacing: 24) {
                        ForEach(pictures) { picture in
                            PictureCard(title: picture.localizedTitle, detail: Level.name(picture.level), source: .library(picture.id), game: games[picture.id],
                                        isFinished: done.contains(picture.id), isAway: catalog.count > PictureLibrary.keepAll && !library.isStored(picture.id)) {
                                navigator.setup = PictureRef(id: picture.id)
                            }
                            .accessibilityIdentifier("picture-\(picture.id)")
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Drawings")
        }
        .onChange(of: scenePhase) {
            today = Today()
            if scenePhase == .active { plan() }
        }
        .onChange(of: today.dayNumber, initial: true) { plan() }
        .onChange(of: library.revision) {
            if let category, !categories.contains(category) { self.category = nil }
            plan()
        }
        .onChange(of: finished.count) { plan() }
        .onChange(of: saved.count) { plan() }
    }

    private var needs: PictureLibrary.Needs {
        PictureLibrary.Needs(games: Set(saved.map(\.picture)), finished: Set(finished.map(\.picture)), upcoming: Today.upcoming(), recent: RecentPictures.ids)
    }

    /// Chooses the picture of the day and brings the pictures on this iPad up to date, in the background.
    private func plan() {
        daily = today.picture(finished: Set(finished.map(\.picture)), stored: library.stored)
        let needs = needs
        Task(priority: .utility) { await library.update(needs) }
    }

    private var noPictures: some View {
        ContentUnavailableView {
            Label("Drawings", systemImage: "paintbrush")
        } description: {
            if !library.isUsed {
                Text("Turn your own pictures into drawings")
            } else if library.isIncomplete {
                Text("The pictures could not be fetched. Connect to the internet and try again.")
            } else {
                Text("Fetching the pictures…")
            }
        } actions: {
            if library.isUsed, library.isIncomplete {
                Button("Try Again") {
                    let needs = needs
                    Task { await library.retry(needs) }
                }
                .buttonStyle(.glassProminent).accessibilityIdentifier("try-again")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 360)
        .accessibilityIdentifier("no-pictures")
    }

    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Continue").font(.title2.bold())
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(saved) { item in
                        PictureCard(title: PictureTitle.of(item.picture), source: .library(item.picture), game: item) {
                            if let game = try? item.entry.game() { navigator.playing = PlayRequest(game: game) }
                        }
                        .frame(width: 220)
                        .accessibilityIdentifier("continue-\(item.picture)")
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    chip(Text("All"), symbol: "square.grid.2x2", value: nil)
                    ForEach(categories) { chip($0.title, symbol: $0.symbol, value: $0) }
                }
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func chip(_ title: Text, symbol: String, value: PictureCategory?) -> some View {
        let button = Button { withAnimation { category = value } } label: {
            Label { title } icon: { Image(systemName: symbol) }.padding(.horizontal, 4)
        }
        if category == value {
            button.buttonStyle(.glassProminent).accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.glass)
        }
    }
}

/// The current day in the user's calendar.
struct Today {
    let dayNumber: Int

    init(date: Date = .now, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        dayNumber = Daily.dayNumber(year: parts.year ?? 2001, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Days for which the pictures are chosen, and kept on the device, in advance.
    private static let ahead = 50

    private static func last(_ defaults: UserDefaults) -> DailyChoice? {
        defaults.data(forKey: SettingKey.daily).flatMap { try? JSONDecoder().decode(DailyChoice.self, from: $0) }
    }

    /// Ids of the picture chosen last and those planned after it.
    static func upcoming(defaults: UserDefaults = .standard) -> [String] { last(defaults).map { [$0.picture] + $0.queue } ?? [] }

    /// The picture of this day, or nil while there are no pictures. The first call of a day chooses it, if possible from `stored`.
    func picture(finished: Set<String>, stored: Set<String>, defaults: UserDefaults = .standard) -> CatalogPicture? {
        // Line drawings show no colours in the large picture at the top.
        let pictures = Catalog.shared.pictures.filter { $0.level > 0 }, last = Self.last(defaults)
        guard !pictures.isEmpty else { return nil }
        let choice = DailyChoice.plan(after: last, day: dayNumber, pictures: pictures.map(\.id), finished: finished, stored: stored,
                                      length: Self.ahead, seed: .random(in: .min ... .max))
        if choice != last { defaults.set(try? JSONEncoder().encode(choice), forKey: SettingKey.daily) }
        return pictures.first { $0.id == choice?.picture }
    }
}

private struct DailyBanner: View {
    let picture: CatalogPicture
    @Environment(Navigator.self) private var navigator
    @State private var large: (id: String, image: CGImage)?

    var body: some View {
        Button { navigator.setup = PictureRef(id: picture.id) } label: {
            Thumbnail(source: .library(picture.id))
                .overlay { if let large, large.id == picture.id { Image(decorative: large.image, scale: 1).resizable().scaledToFill() } }
                .frame(height: 260)
                .overlay { LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .bottomLeading, endPoint: .center) }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Drawing of the Day").font(.headline).foregroundStyle(.white.opacity(0.85))
                        Text(picture.localizedTitle).font(.largeTitle.bold()).foregroundStyle(.white).lineLimit(2)
                        Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(24)
                }
                .clipShape(.rect(cornerRadius: 24))
                // Clipping alone leaves the hidden part of the picture touchable, over what comes below.
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityIdentifier("daily")
        .task(id: picture.id) {
            // The large picture is drawn anew: the small one is not sharp enough for it.
            guard large?.id != picture.id, let drawing = await PictureLibrary.shared.drawing(picture.id) else { return }
            if let image = await Self.draw(drawing) { large = (picture.id, image) }
        }
    }

    @concurrent private nonisolated static func draw(_ drawing: Drawing) async -> CGImage? {
        await PageScreen.finished(Shapes(drawing), largest: 2200)
    }
}
