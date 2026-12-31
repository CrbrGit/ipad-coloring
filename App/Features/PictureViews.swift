import ColoringCore
import SwiftUI

/// A small picture, decoded when it is first seen. `data` gives one that is stored with something the player created.
struct Thumbnail: View {
    let source: Thumbnails.Source
    var data: () -> Data? = { nil }
    @State private var loaded: (source: Thumbnails.Source, image: CGImage)?

    var body: some View {
        Color.secondary.opacity(0.15)
            .overlay {
                if let image = (loaded?.source == source ? loaded?.image : nil) ?? Thumbnails.shared.cached(source) ?? loaded?.image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: source) { if let image = await Thumbnails.shared.image(source, data: data) { loaded = (source, image) } }
    }
}

extension SavedGame {
    var thumbSource: Thumbnails.Source { .stored(key: "game \(picture) \(updatedAt.timeIntervalSince1970)") }
}

struct PictureCard: View {
    let title: String
    var detail: LocalizedStringResource?
    /// What it could become. Shown faintly until there is something of the player's own.
    let source: Thumbnails.Source
    var data: () -> Data? = { nil }
    var game: SavedGame?
    var isFinished = false
    /// Not on this iPad yet.
    var isAway = false
    let action: () -> Void

    var body: some View {
        let own = game.flatMap { $0.thumb == nil ? nil : $0 }
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if let own { Thumbnail(source: own.thumbSource) { own.thumb } } else {
                        Thumbnail(source: source, data: data).opacity(isFinished ? 1 : 0.5).background(.white)
                    }
                }
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay(alignment: .bottom) {
                    if let game { ProgressView(value: game.progress).tint(.white).padding(12).background(.black.opacity(0.45)) }
                }
                .clipShape(.rect(cornerRadius: 16))
                .overlay(alignment: .topTrailing) { badge }
                .padding(.bottom, 4)
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [title, detail.map { String(localized: $0) }].compactMap(\.self).joined(separator: ", ")))
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }

    @ViewBuilder private var badge: some View {
        if isFinished {
            Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, .green).padding(10)
        } else if isAway {
            Image(systemName: "icloud.and.arrow.down").font(.subheadline.bold()).foregroundStyle(.white)
                .padding(7).background(.black.opacity(0.5), in: .circle).padding(10)
        }
    }

    private var value: Text {
        if let game { return Text("In progress, \(game.progress.percent)") }
        if isFinished { return Text("Finished") }
        return isAway ? Text("Loads when opened") : Text(verbatim: "")
    }
}

let pictureColumns = [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 20, alignment: .top)]
