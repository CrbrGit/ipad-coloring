import ColoringCore
import SwiftData
import SwiftUI

struct FinishedView: View {
    @Query(sort: \FinishedDrawing.finishedAt, order: .reverse) private var finished: [FinishedDrawing]
    @State private var selected: FinishedDrawing?

    var body: some View {
        NavigationStack {
            ScrollView {
                if !finished.isEmpty {
                    VStack(alignment: .leading, spacing: 28) {
                        StatisticsPanel(statistics: Statistics(finished))
                        LazyVGrid(columns: pictureColumns, spacing: 24) {
                            ForEach(finished) { item in
                                Button { selected = item } label: { FinishedCard(item: item) }
                                    .buttonStyle(.plain)
                                    .hoverEffect(.lift)
                                    .accessibilityIdentifier("finished-\(item.picture)")
                            }
                        }
                    }
                    .padding(24)
                }
            }
            .overlay {
                if finished.isEmpty {
                    ContentUnavailableView("No finished drawings yet", systemImage: "trophy", description: Text("Every drawing you complete is kept here."))
                }
            }
            .navigationTitle("Finished")
        }
        .sheet(item: $selected) { FinishedDetail(item: $0).presentationSizing(.page) }
    }
}

private struct FinishedCard: View {
    let item: FinishedDrawing

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumbnail(source: .stored(key: "done \(item.id)")) { item.thumb }
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 16))
            Text(PictureTitle.of(item.picture)).font(.subheadline.weight(.medium)).lineLimit(1)
            HStack(spacing: 4) {
                Text(Level.name(item.level))
                Text(verbatim: "·")
                Text("\(item.areas) areas")
                Text(verbatim: "·")
                Text(item.finishedAt, format: .dateTime.day().month())
            }
            .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct FinishedDetail: View {
    let item: FinishedDrawing
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(Navigator.self) private var navigator
    @State private var made: Made?
    @State private var image: CGImage?
    @State private var watching: Task<Void, Never>?
    @State private var confirmsDelete = false

    /// The drawing brought back to life.
    private struct Made { let game: Game, renderer: PageRenderer }

    /// A drawing of an own picture that was deleted elsewhere cannot be started again.
    private var canPlayAgain: Bool { !PictureTitle.isOwn(item.picture) || Store(context: context).ownPicture(item.picture) != nil }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ZStack {
                    if let image {
                        Image(image, scale: 1, label: Text(PictureTitle.of(item.picture))).resizable().scaledToFit()
                            .clipShape(.rect(cornerRadius: 10)).shadow(radius: 10)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 14) {
                    Button("Watch Again", systemImage: "play.fill", action: watch).buttonStyle(.glassProminent).accessibilityIdentifier("watch")
                    if let made {
                        SharePictureButton(picture: item.picture, shapes: made.renderer.shapes, colours: made.game.colours).buttonStyle(.glass)
                        ShareLink(item: Film(entry: item.entry, name: SharedPicture.name(item.picture)), preview: SharePreview(PictureTitle.of(item.picture))) {
                            Label("Share as Film", systemImage: "film")
                        }
                        .buttonStyle(.glass).accessibilityIdentifier("share-film")
                    }
                }
                .controlSize(.large).disabled(made == nil)
                Form {
                    LabeledContent("Finished", value: item.finishedAt.formatted(date: .long, time: .shortened))
                    LabeledContent("Difficulty") { Text(Level.name(item.level)) }
                    LabeledContent("How to colour") { Text(item.isFree ? "Free choice of colours" : "By numbers") }
                    LabeledContent("Areas", value: item.areas.formatted())
                    LabeledContent("Time", value: TimeText.clock(item.seconds))
                }
                .frame(height: 310)
            }
            .padding()
            .navigationTitle(PictureTitle.of(item.picture))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                        .accessibilityIdentifier("delete-finished")
                        .confirmationDialog("Remove this drawing?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) {
                                try? Store(context: context).delete(item)
                                dismiss()
                            }
                        }
                    if canPlayAgain {
                        Button("Colour Again", systemImage: "arrow.counterclockwise") {
                            dismiss()
                            navigator.setup = PictureRef(id: item.picture)
                        }
                        .accessibilityIdentifier("again")
                    }
                }
            }
        }
        .task {
            guard made == nil, let new = await Self.revive(item.entry) else { return }
            made = new.made
            image = new.image
        }
        .onDisappear { watching?.cancel() }
    }

    @concurrent private nonisolated static func revive(_ entry: Backup.Entry) async -> (made: Made, image: CGImage)? {
        guard let game = try? entry.game() else { return nil }
        let shapes = Shapes(game.drawing)
        guard let renderer = PageRenderer(shapes, largest: 1400), let image = Draw.picture(shapes, game.colours, largest: 1400, lined: false) else { return nil }
        return (Made(game: game, renderer: renderer), image)
    }

    private func watch() {
        guard let made else { return }
        let before = watching
        before?.cancel()
        watching = Task {
            await before?.value
            guard !Task.isCancelled else { return }
            image = await made.renderer.page([])
            await made.renderer.replay(made.game.history, seconds: 6) { image = $0 }
        }
    }
}
