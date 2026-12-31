import ColoringCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(SettingKey.sounds) private var sounds = true
    @AppStorage(SettingKey.animations) private var animations = true
    @AppStorage(SettingKey.showTimer) private var showsTimer = false
    @State private var file: BackupFile?
    @State private var isPreparing = false
    @State private var isSaving = false
    @State private var choosesBackup = false
    @State private var backup: Backup?
    @State private var note: LocalizedStringResource?
    private let library = PictureLibrary.shared

    private var status: Text {
        _ = library.revision
        let all = Catalog.shared.pictures, here = all.filter { library.isStored($0.id) }.count, ready = Text("Ready to play without internet")
        if let progress = library.progress { return Text("Saving drawings for offline use: \(progress.percent)") }
        if library.isIncomplete { return Text("Not all drawings are saved yet. Open the app again when online.") }
        let others = Text("\(here) of \(all.count) drawings are on this device, the others load when you open them.")
        return here == all.count ? ready : Text("\(ready). \(others)")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Colouring") {
                    Toggle("Sounds", isOn: $sounds)
                    Toggle("Animations", isOn: $animations)
                    Toggle("Show Timer", isOn: $showsTimer)
                    LabeledContent("Background") { TableChoice() }
                }
                if library.isUsed { Section("Offline") { status.accessibilityIdentifier("offline-status") } }
                Section("Backup") {
                    Text("A backup holds your drawings, finished or not, and your own pictures.")
                    HStack(spacing: 14) {
                        Button(isPreparing ? "Preparing…" : "Create Backup", action: createBackup).disabled(isPreparing).accessibilityIdentifier("create-backup")
                        Button("Restore Backup") { choosesBackup = true }.accessibilityIdentifier("restore-backup")
                    }
                    .buttonStyle(.bordered)
                }
                Section {
                    Text("Author, source and licence of a picture are shown before you start colouring it, under “About this picture”.")
                    Text("NASA pictures are used under NASA's media guidelines. NASA does not endorse this app.")
                } header: {
                    Text("Picture Credits")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if library.isUsed {
                            Text("No ads, no purchases, no tracking. The app only connects to GitHub, to fetch pictures; your pictures and drawings stay on this iPad.")
                        } else {
                            Text("No ads, no purchases, no tracking. The app never connects to the internet; your pictures and drawings stay on this iPad.")
                        }
                        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String { Text("Version \(version)") }
                    }
                }
            }
            .navigationTitle("Settings")
        }
        .fileExporter(isPresented: $isSaving, document: file, contentType: .json, defaultFilename: Self.fileName) { _ in file = nil }
        .fileImporter(isPresented: $choosesBackup, allowedContentTypes: [.json]) { result in if let url = try? result.get() { read(url) } }
        .confirmationDialog("Add this backup to what is on this device?", isPresented: Binding { backup != nil } set: { if !$0 { backup = nil } }, titleVisibility: .visible, presenting: backup) { backup in
            Button("Restore") { restore(backup) }
        } message: { backup in
            Text("\(backup.games.count) in progress, \(backup.finished.count) finished, \(backup.photos.count) own pictures")
        }
        .alert(note.map { Text($0) } ?? Text(verbatim: ""), isPresented: Binding { note != nil } set: { if !$0 { note = nil } }) {}
    }

    /// Like that of the web app.
    private static var fileName: String { "coloring-\(Date.now.formatted(.iso8601.year().month().day()))" }

    private func createBackup() {
        isPreparing = true
        Task {
            defer { isPreparing = false }
            do {
                file = BackupFile(data: try await Self.write(Store(context: context).backup(.current())))
                isSaving = true
            } catch { note = "Your data could not be read" }
        }
    }
    @concurrent private nonisolated static func write(_ backup: Backup) async throws -> Data { try backup.file() }
    @concurrent private nonisolated static func check(_ url: URL) async throws -> Backup { try await Backup(file: FileAccess.read(url)) }

    private func read(_ url: URL) {
        Task {
            do { backup = try await Self.check(url) } catch { note = "This file is not a usable backup" }
        }
    }

    private func restore(_ backup: Backup) {
        do {
            try Store(context: context).merge(backup)
            backup.settings.apply()
            note = "The backup was restored."
        } catch { note = "Your progress could not be saved" }
    }
}

private nonisolated struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
