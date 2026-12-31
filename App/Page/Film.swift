import AVFoundation
import ColoringCore
import CoreTransferable
import UniformTypeIdentifiers

/// How a drawing was coloured in, as a film of 6 seconds to share.
nonisolated struct Film: Transferable {
    enum Failure: Error { case notMade }

    let entry: Backup.Entry
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .mpeg4Movie) { film in SentTransferredFile(try await film.make()) }
            .suggestedFileName { "\($0.name).mp4" }
    }

    /// At most 1920 by 1080, or upright. Both sides have to be even.
    static func size(_ width: Double, _ height: Double) -> (width: Int, height: Int) {
        let scale = min(1920 / max(width, height), 1080 / min(width, height))
        return (Int((width * scale / 2).rounded(.down)) * 2, Int((height * scale / 2).rounded(.down)) * 2)
    }

    @concurrent func make() async throws -> URL {
        let game = try entry.game(), shapes = Shapes(game.drawing), history = game.history
        let (width, height) = Self.size(shapes.size.width, shapes.size.height)
        guard let renderer = PageRenderer(shapes, largest: Double(max(width, height))), var picture = await renderer.page([]) else { throw Failure.notMade }
        let url = URL.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.notMade }
        writer.startSession(atSourceTime: .zero)
        // 30 pictures a second: five seconds of colouring, then the result.
        var next = 0
        for frame in 0..<180 {
            let until = min(history.count, Int((Double(frame) / 150 * Double(history.count)).rounded(.up)))
            if until > next, let later = await renderer.page(filling: history[next..<until].map { ($0.area, $0.colour) }, outlined: false) { picture = later }
            next = until
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? Failure.notMade }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard let pool = adaptor.pixelBufferPool, let buffer = Self.buffer(picture, width, height, pool),
                  adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)) else { throw writer.error ?? Failure.notMade }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 180, timescale: 30))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.notMade }
        return url
    }

    private static func buffer(_ picture: CGImage, _ width: Int, _ height: Int, _ pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}

/// The finished picture as a file to share or save.
nonisolated struct SharedPicture: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { $0.data }.suggestedFileName { "\($0.name).jpg" }
    }

    @concurrent static func make(_ shapes: Shapes, _ colours: [Colour?], name: String) async -> SharedPicture? {
        guard let picture = Draw.picture(shapes, colours, largest: 2400, lined: false), let data = await PictureFiles.jpeg(picture, quality: 0.92) else { return nil }
        return SharedPicture(data: data, name: name)
    }

    /// The title as a simple file name.
    @MainActor static func name(_ id: String) -> String {
        guard !PictureTitle.isOwn(id) else { return "coloring" }
        let plain = PictureTitle.of(id).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.isEmpty ? "coloring" : words.joined(separator: "-")
    }
}
