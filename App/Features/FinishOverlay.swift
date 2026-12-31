import ColoringCore
import SwiftUI

struct FinishSummary {
    let picture: String
    let colours: [Colour?]
    let areas: Int
    let seconds: Double
    /// nil after free colouring.
    let hints: Int?
    let message: LocalizedStringResource
    let detail: LocalizedStringResource
    let celebration: Celebration

    private static let messages: [LocalizedStringResource] = [
        "Beautifully done!", "What a picture!", "Congratulations!", "A masterpiece!", "What lovely colours!", "You have an artist's hand!",
        "Patience pays off!", "Picture perfect!", "Bravo!", "You did it!", "Magnificent!", "Simply wonderful!",
    ]

    init(_ game: Game, _ celebration: Celebration) {
        self.celebration = celebration
        (picture, colours, areas, seconds) = (game.picture, game.colours, game.filled, game.seconds)
        hints = game.isFree ? nil : game.hints
        message = Self.messages.randomElement() ?? "Congratulations!"
        detail = game.isFree ? "A picture in your very own colours."
            : game.hints == 0 && game.total >= 100 ? "\(game.total) areas without a single hint. Impressive!"
            : game.total >= 300 ? "All \(game.total) areas! That takes real patience." : "You coloured all \(game.total) areas."
    }
}

struct FinishOverlay: View {
    let summary: FinishSummary
    let shapes: Shapes
    /// Told the height this message covers at the bottom.
    let makeRoom: (CGFloat) -> Void
    let done: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @AppStorage(SettingKey.showTimer) private var showsTimer = false
    @State private var arrived = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 26) { symbol; praise; figures; buttons }
            VStack(spacing: 14) {
                HStack(spacing: 20) { symbol; praise }
                HStack(spacing: 26) { figures; buttons }
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 16)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { makeRoom($0 + 24) }
        .padding(.horizontal, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear {
            titleFocused = true
            arrived = true
        }
    }

    private var symbol: some View {
        Text(verbatim: summary.celebration.symbol).font(.system(size: 54))
            .scaleEffect(arrived || reducesMotion ? 1 : 0.1)
            .rotationEffect(.degrees(arrived || reducesMotion ? 0 : -40))
            .animation(.bouncy(duration: 0.9, extraBounce: 0.25).delay(0.25), value: arrived)
            .accessibilityHidden(true)
    }

    private var praise: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summary.message).font(.system(.title, design: .rounded, weight: .heavy))
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("finish-message")
            Text(summary.detail).font(.body)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(idealWidth: 340, maxWidth: 380, alignment: .leading)
    }

    private var figures: some View {
        HStack(spacing: 20) {
            Figure(value: summary.areas.formatted(), label: "Areas")
            if showsTimer { Figure(value: TimeText.clock(summary.seconds), label: "Time") }
            if let hints = summary.hints { Figure(value: hints.formatted(), label: "Hints") }
        }
        .fixedSize()
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            SharePictureButton(picture: summary.picture, shapes: shapes, colours: summary.colours).buttonStyle(.glass)
            Button("Done", action: done).buttonStyle(.glassProminent).accessibilityIdentifier("done")
        }
        .controlSize(.large)
        .fixedSize()
    }
}

struct Figure: View {
    let value: String
    let label: LocalizedStringResource

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Hands the picture to the system's share window. The app itself sends nothing.
struct SharePictureButton: View {
    let picture: String
    let shapes: Shapes
    let colours: [Colour?]
    @State private var file: SharedPicture?

    var body: some View {
        Group {
            if let file {
                ShareLink(item: file, preview: SharePreview(PictureTitle.of(picture))) { label }
            } else {
                Button {} label: { label }.disabled(true)
            }
        }
        .accessibilityIdentifier("share")
        .task { file = await SharedPicture.make(shapes, colours, name: SharedPicture.name(picture)) }
    }

    private var label: some View { Label("Share", systemImage: "square.and.arrow.up") }
}
