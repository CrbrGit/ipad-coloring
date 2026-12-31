import ColoringCore
import SwiftUI

/// Opens drawings from anywhere in the app.
@Observable
final class Navigator {
    var setup: PictureRef?
    var playing: PlayRequest?
}

struct PictureRef: Identifiable, Hashable { let id: String }

struct PlayRequest: Identifiable {
    let id = UUID()
    let game: Game
}

struct RootView: View {
    @State private var navigator = Navigator()

    var body: some View {
        TabView {
            Tab("Drawings", systemImage: "paintbrush") { DrawingsView() }
            Tab("My Photos", systemImage: "photo.on.rectangle") { MyPhotosView() }
            Tab("Finished", systemImage: "trophy") { FinishedView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(navigator)
        .sheet(item: $navigator.setup) { SetupView(picture: $0).environment(navigator) }
        .fullScreenCover(item: $navigator.playing) { PageLoader(game: $0.game) }
    }
}
