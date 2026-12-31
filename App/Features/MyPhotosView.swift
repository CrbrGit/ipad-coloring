import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct MyPhotosView: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.modelContext) private var context
    @Query(sort: \OwnPicture.addedAt, order: .reverse) private var pictures: [OwnPicture]
    @Query private var saved: [SavedGame]
    @Query private var finished: [FinishedDrawing]
    @State private var photo: PhotosPickerItem?
    @State private var choosesFile = false
    @State private var cropping: CropRequest?
    @State private var isLoading = false
    @State private var isDrawing = false
    @State private var failure: Failure?
    @State private var deleting: OwnPicture?
    @State private var isTargeted = false

    private enum Failure { case notReadable, notStored }

    var body: some View {
        let done = Set(finished.map(\.picture)), games = Dictionary(uniqueKeysWithValues: saved.map { ($0.picture, $0) })
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: pictureColumns, spacing: 24) {
                    ForEach(pictures) { picture in
                        PictureCard(title: picture.addedAt.formatted(date: .abbreviated, time: .omitted), source: .stored(key: picture.id), data: { picture.thumb },
                                    game: games[picture.id], isFinished: done.contains(picture.id)) {
                            navigator.setup = PictureRef(id: picture.id)
                        }
                        .accessibilityIdentifier("my-picture")
                        .overlay(alignment: .topLeading) {
                            Button("Delete", systemImage: "trash") { deleting = picture }
                                .labelStyle(.iconOnly).foregroundStyle(.white).frame(width: 44, height: 44).background(.black.opacity(0.55), in: .circle)
                                .buttonStyle(.plain).padding(6).accessibilityIdentifier("delete-picture")
                        }
                    }
                }
                .padding(24)
            }
            .overlay {
                if pictures.isEmpty {
                    ContentUnavailableView {
                        Label("Turn your own pictures into drawings", systemImage: "photo.badge.plus")
                    } description: {
                        Text("Choose a photo or a file, or drop a picture here. It stays on this iPad. Pictures with one clear subject work best.")
                    } actions: {
                        HStack {
                            PhotosPicker("Choose Photo", selection: $photo, matching: .images).buttonStyle(.glassProminent)
                            Button("Choose File") { choosesFile = true }.buttonStyle(.glass)
                        }
                        .controlSize(.large)
                    }
                }
            }
            .overlay {
                if isDrawing {
                    ProgressView("Drawing your picture…").controlSize(.large).padding(30).glassEffect(.regular, in: .rect(cornerRadius: 24)).accessibilityIdentifier("drawing")
                } else if isLoading { ProgressView().controlSize(.large) }
            }
            .overlay {
                if isTargeted { RoundedRectangle(cornerRadius: 24).strokeBorder(.tint, lineWidth: 4).padding(8) }
            }
            .navigationTitle("My Photos")
            .toolbar {
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose Photo", systemImage: "photo.badge.plus") }
                Button("Choose File", systemImage: "folder") { choosesFile = true }
            }
            .disabled(isDrawing)
        }
        .dropDestination(for: Data.self) { items, _ in
            guard let data = items.first, !isDrawing else { return false }
            prepare { data }
            return true
        } isTargeted: { isTargeted = $0 }
        .onChange(of: photo) {
            guard let item = photo else { return }
            photo = nil
            prepare { try await item.loadTransferable(type: Data.self) }
        }
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            prepare { try await FileAccess.read(url) }
        }
        .sheet(item: $cropping) { request in CropView(image: request.image) { draw($0) } }
        .alert("This picture could not be opened", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in } message: { failure in
            if failure == .notStored { Text("Check that this iPad has free storage.") }
        }
        .confirmationDialog("Delete this picture?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { picture in
            Button("Delete Picture", role: .destructive) { try? Store(context: context).delete(picture) }
        } message: { _ in
            Text("Its drawing in progress and finished drawings are removed too. The original photo is not touched.")
        }
        #if DEBUG
        .task {
            // The system's photo and file windows cannot be driven reliably by a test.
            if pictures.isEmpty, let path = LaunchOption.environment("OWN_PHOTO") { prepare { try await FileAccess.read(URL(filePath: path)) } }
        }
        #endif
    }

    private func prepare(_ load: @escaping () async throws -> Data?) {
        isLoading = true
        Task {
            defer { isLoading = false }
            // Large enough for the finest treatment of a part of it, small enough for the memory of an old iPad.
            guard let data = try? await load(), let image = await PictureFiles.decode(data, maxPixels: 4096), min(image.width, image.height) >= 200 else {
                failure = .notReadable
                return
            }
            cropping = CropRequest(image: image)
        }
    }

    private func draw(_ image: CGImage) {
        isDrawing = true
        Task {
            defer { isDrawing = false }
            guard let made = await PictureFiles.draw(image) else { failure = .notReadable; return }
            let picture = OwnPicture(level: made.drawing.level, drawing: made.drawing.file, thumb: made.thumb), id = picture.id
            do { try Store(context: context).add(picture) } catch { failure = .notStored; return }
            navigator.setup = PictureRef(id: id)
        }
    }
}

struct CropRequest: Identifiable {
    let id = UUID()
    let image: CGImage
}

nonisolated enum FileAccess {
    /// The content of a file the player chose in the system's window.
    @concurrent static func read(_ url: URL) async throws -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}
