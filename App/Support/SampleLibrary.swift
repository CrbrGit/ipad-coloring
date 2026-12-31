#if DEBUG
import Foundation

/// Puts the pictures of the automated tests in the place of the server's library. They come with the tests; not part of a release.
nonisolated enum SampleLibrary {
    /// `folder` is laid out like the library on the server. Without one the library stays empty.
    static func install(in files: LibraryFiles, from folder: String? = LaunchOption.environment("SAMPLES")) {
        do {
            try? FileManager.default.removeItem(at: files.folder)
            guard let folder else { return }
            let source = URL(filePath: folder, directoryHint: .isDirectory)
            try files.prepare()
            let pictures = try LibraryList.decode(Data(contentsOf: source.appending(path: "catalog.json")))
            for picture in pictures {
                try FileManager.default.copyItem(at: source.appending(path: "drawings/\(picture.id)-\(picture.level).bin"), to: files.url(.drawings, picture))
                try FileManager.default.copyItem(at: source.appending(path: "thumbs/\(picture.id).jpg"), to: files.url(.thumbs, picture))
            }
            try files.write(pictures)
        } catch {
            assertionFailure("No sample pictures: \(error)")
        }
    }
}
#endif
