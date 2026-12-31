import SwiftUI

struct Milestone: Identifiable {
    let id: String
    let title: LocalizedStringResource
    let symbol: String
    let isReached: Bool
}

/// Computed from the finished drawings on this device; nothing extra is recorded.
struct Statistics {
    let drawings: Int
    let areas: Int
    let seconds: Double
    let milestones: [Milestone]

    init(_ finished: [FinishedDrawing]) {
        drawings = finished.count
        areas = finished.reduce(0) { $0 + $1.areas }
        seconds = finished.reduce(0) { $0 + $1.seconds }
        milestones = [
            Milestone(id: "first", title: "First drawing", symbol: "1.circle.fill", isReached: drawings >= 1),
            Milestone(id: "ten", title: "10 drawings", symbol: "10.circle.fill", isReached: drawings >= 10),
            Milestone(id: "fifty", title: "50 drawings", symbol: "50.circle.fill", isReached: drawings >= 50),
            Milestone(id: "thousand", title: "1,000 areas coloured", symbol: "paintbrush.fill", isReached: areas >= 1_000),
            Milestone(id: "tenThousand", title: "10,000 areas coloured", symbol: "paintbrush.pointed.fill", isReached: areas >= 10_000),
            Milestone(id: "hard", title: "A hard drawing", symbol: "mountain.2.fill", isReached: finished.contains { $0.level == 3 && !$0.isFree }),
            Milestone(id: "noHints", title: "100 areas without a hint", symbol: "brain.head.profile.fill",
                      isReached: finished.contains { !$0.isFree && $0.areas >= 100 && $0.hints == 0 }),
            Milestone(id: "free", title: "A drawing in your own colours", symbol: "paintpalette.fill", isReached: finished.contains(where: \.isFree)),
        ]
    }
}

struct StatisticsPanel: View {
    let statistics: Statistics

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 36) {
                figure(statistics.drawings.formatted(), "Drawings finished")
                figure(statistics.areas.formatted(), "Areas coloured")
                figure(Duration.seconds(statistics.seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow)), "Time spent")
            }
            Text("Milestones").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading, spacing: 12) {
                ForEach(statistics.milestones) { milestone in
                    Label { Text(milestone.title) } icon: {
                        Image(systemName: milestone.symbol).foregroundStyle(milestone.isReached ? .orange : .secondary)
                    }
                    .opacity(milestone.isReached ? 1 : 0.45)
                    .accessibilityValue(milestone.isReached ? Text("Reached") : Text("Not reached yet"))
                }
            }
            .font(.subheadline)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 20))
    }

    private func figure(_ value: String, _ label: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
