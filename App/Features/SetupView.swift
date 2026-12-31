import ColoringCore
import SwiftData
import SwiftUI

/// Shows how difficult a picture is and lets the player choose how to colour it.
struct SetupView: View {
    let picture: PictureRef

    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(SettingKey.mode) private var mode = Game.Mode.numbers
    @State private var drawing: Drawing?
    @State private var image: CGImage?
    @State private var unavailable = false
    @State private var confirmsRestart = false

    private var saved: SavedGame? { Store(context: context).savedGame(for: picture.id) }
    /// A line drawing: nothing to choose, always free.
    private var isLines: Bool { drawing?.isLineDrawing == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    preview
                    if let drawing {
                        amount(drawing).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).accessibilityIdentifier("amount")
                        if !isLines {
                            Picker("How to colour", selection: $mode) {
                                Text("By numbers").tag(Game.Mode.numbers)
                                Text("Free choice of colours").tag(Game.Mode.free)
                            }
                            .pickerStyle(.segmented).accessibilityIdentifier("mode")
                        }
                    }
                    if let credited = Catalog.shared.picture(picture.id), credited.author ?? credited.license ?? credited.source != nil {
                        DisclosureGroup("About this picture") {
                            VStack(alignment: .leading, spacing: 4) {
                                Text([credited.author, credited.license].compactMap(\.self).joined(separator: " · "))
                                if let source = credited.source { Text(source).textSelection(.enabled) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("about")
                    }
                }
                .padding(24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .safeAreaBar(edge: .bottom) { buttons }
            .navigationTitle(PictureTitle.of(picture.id))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task {
            guard drawing == nil else { return }
            var found: Drawing?
            if PictureTitle.isOwn(picture.id) {
                found = Store(context: context).ownPicture(picture.id).flatMap { try? Drawing(file: $0.drawing) }
            } else {
                found = await PictureLibrary.shared.drawing(picture.id)
            }
            // Without the picture's drawing, one in progress still goes on.
            found = found ?? saved.flatMap { try? Drawing(file: $0.drawing) }
            guard let found else { unavailable = true; return }
            RecentPictures.add(picture.id)
            drawing = found
            image = await Self.halves(found)
        }
    }

    @concurrent private nonisolated static func halves(_ drawing: Drawing) async -> CGImage? { Draw.halves(Shapes(drawing), largest: 1120) }

    private var preview: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(decorative: image, scale: 1).resizable()
            } else if unavailable {
                Text("This picture is not saved on this device yet. Connect to the internet and try again.")
                    .font(.headline).multilineTextAlignment(.center).padding(16).accessibilityIdentifier("unavailable")
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .aspectRatio(drawing.map { Double($0.width) / Double($0.height) } ?? 4 / 3, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 10))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .frame(maxHeight: isLines ? 460 : 300)
        .accessibilityHidden(!unavailable)
    }

    private func amount(_ drawing: Drawing) -> Text {
        let level = Text(Level.name(drawing.level)).bold().foregroundStyle(.primary), count = drawing.areas.count
        let areas = isLines || mode == .free ? Text("\(count) areas, in any colours you like") : Text("\(count) areas in \(String(drawing.palette.count)) colours")
        return Text("\(level) · \(areas)")
    }

    private var buttons: some View {
        HStack(spacing: 14) {
            if let saved {
                Button { if let game = try? saved.entry.game() { open(game) } } label: {
                    Text("Continue (\(saved.progress.percent))").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).accessibilityIdentifier("continue")
                Button { confirmsRestart = true } label: { Text("Start Over").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass).accessibilityIdentifier("new")
                    .confirmationDialog("Start over?", isPresented: $confirmsRestart, titleVisibility: .visible) {
                        Button("Start Over", role: .destructive, action: start)
                    } message: {
                        Text("What you have coloured in this picture so far will be lost.")
                    }
            } else {
                Button(action: start) { Text("Start").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).accessibilityIdentifier("start")
            }
        }
        .controlSize(.extraLarge)
        .disabled(drawing == nil)
        .frame(maxWidth: 520)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    private func start() {
        guard let drawing, var game = try? Game(picture: picture.id, drawing: drawing, mode: isLines ? .free : mode) else { return }
        if LaunchOption.nearlyDone.isSet {
            for (i, area) in drawing.areas.enumerated().dropFirst(3) {
                if game.isFree { game.paint(i, drawing.palette[area.colour]) } else { game.fill(i, number: area.colour) }
            }
        }
        open(game)
    }

    private func open(_ game: Game) {
        dismiss()
        navigator.playing = PlayRequest(game: game)
    }
}
