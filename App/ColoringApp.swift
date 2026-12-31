import SwiftData
import SwiftUI

@main
struct ColoringApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = try Store.makeContainer(LaunchOption.keepsData.isSet ? .file(LaunchOption.dataFile) : LaunchOption.uiTesting.isSet ? .memory : .standard)
        } catch {
            fatalError("Cannot open the local database: \(error)")
        }
        Sounds.prepare()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

/// Switches used by the automated tests only.
nonisolated enum LaunchOption: String {
    /// Keeps the database in memory and never uses the network.
    case uiTesting = "-ui-testing"
    /// With `uiTesting`: keeps the database in a file for the next launch.
    case keepsData = "-keeps-data"
    /// Opens drawings with all but three areas filled.
    case nearlyDone = "-nearly-done"

    var isSet: Bool { ProcessInfo.processInfo.arguments.contains(rawValue) }

    static var dataFile: URL { URL.temporaryDirectory.appending(path: "ui-testing-\(environment("STORE") ?? "data").store") }
    /// Where the tests keep the pictures they play with; the app itself holds none.
    static func environment(_ name: String) -> String? { ProcessInfo.processInfo.environment["COLORING_\(name)"] }
}
