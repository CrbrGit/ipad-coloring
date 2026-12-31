import ColoringCore
import SpriteKit
import SwiftData
import SwiftUI

/// Prepares the page, then shows it.
struct PageLoader: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(SettingKey.animations) private var animations = true
    @AppStorage(SettingKey.table) private var table = TableStyle.mist
    @State private var model: PageModel?
    @State private var failed = false

    var body: some View {
        ZStack {
            table.color.ignoresSafeArea()
            if let model {
                PageScreen(model: model)
            } else if failed {
                ContentUnavailableView {
                    Label("This picture could not be opened", systemImage: "photo.badge.exclamationmark")
                } actions: {
                    Button("Close") { dismiss() }.buttonStyle(.glassProminent)
                }
            }
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .task {
            guard model == nil else { return }
            model = await PageModel.make(game, store: Store(context: context), reducesMotion: !animations)
            failed = model == nil
        }
    }
}

struct PageScreen: View {
    @Bindable var model: PageModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingKey.showTimer) private var showsTimer = false
    @AppStorage(SettingKey.table) private var table = TableStyle.mist
    @AppStorage(SettingKey.sounds) private var sounds = true
    @AppStorage(SettingKey.animations) private var animations = true
    @State private var reference: CGImage?
    @State private var showsOptions = false
    @State private var isLeaving = false

    var body: some View {
        GeometryReader { proxy in
            let sides = controlsFitBeside(proxy.size)
            ZStack {
                SheetHolder(sheet: model.sheet).ignoresSafeArea()
                if let show = model.show { ShowView(show: show).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
                if model.isOver {
                    Color.clear.contentShape(.rect).ignoresSafeArea().onTapGesture { model.skip() }.accessibilityHidden(true)
                } else {
                    if let reference { ReferencePicture(image: reference, sides: sides) { self.reference = nil } }
                    VStack(spacing: 0) {
                        bar(sides: sides)
                        Spacer(minLength: 0)
                        PaletteView(model: model)
                    }
                    .disabled(isLeaving)
                }
                if let summary = model.summary {
                    FinishOverlay(summary: summary, shapes: model.shapes, makeRoom: { model.sheet.makeRoom($0 + proxy.safeAreaInsets.bottom) }) { dismiss() }
                }
            }
            .onChange(of: PageInsets(safe: proxy.safeAreaInsets, size: proxy.size, sides: sides), initial: true) { _, new in model.sheet.freeArea = new.free }
        }
        .environment(\.colorScheme, table.isLight ? .light : .dark)
        .onAppear {
            model.save()
            model.completeIfFull()
        }
        .onDisappear { model.close() }
        .onChange(of: scenePhase) {
            guard scenePhase != .active, !model.isOver else { return }
            model.save()
            Task { await model.saveWithThumb() }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled, !model.isOver {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { model.tick() }
            }
        }
        .alert("Your progress could not be saved", isPresented: $model.saveFailed) {} message: {
            Text("Check that this iPad has free storage.")
        }
    }

    /// Whether the page gets larger with the upper controls in columns beside it instead of in a row above.
    private func controlsFitBeside(_ size: CGSize) -> Bool {
        guard !model.game.isFree else { return false }
        func scale(_ sides: Bool) -> CGFloat {
            let free = PageInsets(safe: EdgeInsets(), size: size, sides: sides).free, page = model.shapes.size
            return min(free.width / page.width, free.height / page.height)
        }
        return scale(true) > scale(false)
    }

    private func leave() {
        isLeaving = true
        Task {
            await model.saveWithThumb()
            dismiss()
        }
    }

    private func bar(sides: Bool) -> some View {
        let group = sides ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return GlassEffectContainer(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                group {
                    Button("Back to Drawings", systemImage: "chevron.left", action: leave).accessibilityIdentifier("back")
                    Text(model.game.progress.percent).monospacedDigit().font(sides ? .footnote.bold() : .headline).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: sides ? 52 : 72, height: 44).glassEffect()
                        .accessibilityLabel(Text("Done")).accessibilityValue(Text(model.game.progress.percent)).accessibilityIdentifier("progress")
                    if showsTimer { ClockLabel(model: model, small: sides) }
                }
                Spacer()
                group {
                    if model.game.isFree {
                        Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.game.canUndo).accessibilityIdentifier("undo")
                        Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.game.canRedo).accessibilityIdentifier("redo")
                        Button("I'm done") { model.complete() }.buttonStyle(.glassProminent).disabled(model.game.filled == 0).accessibilityIdentifier("finish")
                    } else {
                        Button("Find an Area", systemImage: "magnifyingglass") { model.findArea() }.accessibilityIdentifier("hint")
                    }
                    // A line drawing has no colours to show.
                    if model.shapes.ink == nil {
                        Button("Show Finished Picture", systemImage: "photo") { toggleReference() }
                            .accessibilityAddTraits(reference != nil ? .isSelected : []).accessibilityIdentifier("show-picture")
                    }
                    Button("Options", systemImage: "slider.horizontal.3") { showsOptions = true }
                        .accessibilityIdentifier("options")
                        .popover(isPresented: $showsOptions) { options }
                    Button("Fit to Screen", systemImage: "arrow.up.left.and.arrow.down.right") { model.sheet.fit(animated: true) }.accessibilityIdentifier("fit")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .padding(.horizontal, sides ? 13 : 16)
        .padding(.top, 12)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Sounds", isOn: $sounds)
            Toggle("Animations", isOn: $animations).onChange(of: animations) { model.reducesMotion = !animations }
            Toggle("Show Timer", isOn: $showsTimer).accessibilityIdentifier("show-timer")
            TableChoice()
        }
        .padding(20)
        .frame(minWidth: 320)
    }

    private func toggleReference() {
        guard reference == nil else { reference = nil; return }
        let shapes = model.shapes
        Task { reference = await PageScreen.finished(shapes, largest: 1000) }
    }

    /// The drawing in its own colours.
    @concurrent nonisolated static func finished(_ shapes: Shapes, largest: Double, lined: Bool = false) async -> CGImage? {
        Draw.picture(shapes, shapes.areas.map { shapes.palette[$0.colour] }, largest: largest, lined: lined)
    }
}

/// Space that the controls leave for the page.
private struct PageInsets: Equatable {
    var safe: EdgeInsets
    /// Without the safe edges.
    var size: CGSize
    var sides: Bool

    /// In the coordinates of the whole screen.
    var free: CGRect {
        let side: CGFloat = sides ? 80 : 14, top: CGFloat = sides ? 12 : 70, bottom = PaletteView.height + 10
        return CGRect(x: safe.leading + side, y: safe.top + top, width: max(1, size.width - 2 * side), height: max(1, size.height - top - bottom))
    }
}

private struct SheetHolder: UIViewRepresentable {
    let sheet: SheetView
    func makeUIView(context: Context) -> SheetView { sheet }
    func updateUIView(_ view: SheetView, context: Context) {}
}

/// The show, over everything.
private struct ShowView: View {
    let show: Celebration
    @State private var scene: SKScene?

    var body: some View {
        GeometryReader { proxy in
            ZStack { if let scene { SpriteView(scene: scene, preferredFramesPerSecond: 60, options: [.allowsTransparency]) } }
                .onAppear {
                    let scene = SKScene(size: proxy.size)
                    scene.scaleMode = .resizeFill
                    scene.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                    scene.backgroundColor = .clear
                    scene.addChild(show.make(size: proxy.size))
                    self.scene = scene
                }
        }
    }
}

private struct ClockLabel: View {
    let model: PageModel
    let small: Bool

    var body: some View {
        Text(TimeText.clock(model.seconds)).monospacedDigit().font(small ? .footnote.bold() : .headline).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, small ? 4 : 16).frame(width: small ? 52 : nil, height: 44).glassEffect()
            .accessibilityLabel(Text("Time spent"))
            .accessibilityValue(Text(TimeText.clock(model.seconds)))
            .accessibilityIdentifier("time")
    }
}

/// The pots of paint below the page.
private struct PaletteView: View {
    static let height: CGFloat = 92
    let model: PageModel
    @AppStorage(SettingKey.animations) private var animations = true
    @State private var isMixing = false

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 15) {
                    if model.game.isFree { free } else {
                        ForEach(model.game.drawing.palette.indices.filter { !model.gone.contains($0) }, id: \.self) { n in
                            numbered(n).id(PageModel.PotID.number(n)).transition(.scale.combined(with: .opacity))
                        }
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: Self.height)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.center, for: .alignment)
            .onChange(of: model.focus?.turn) { move(reader, to: model.focus?.pot) }
            .onChange(of: model.nudge?.turn) { move(reader, to: model.nudge?.pot) }
            .onAppear { if !model.game.isFree { reader.scrollTo(model.pot, anchor: .center) } }
        }
        .frame(height: Self.height)
        .background(.white.opacity(0.92), ignoresSafeAreaEdges: [.horizontal, .bottom])
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Colours"))
        .sensoryFeedback(.selection, trigger: model.game.filled)
    }

    private func move(_ reader: ScrollViewProxy, to pot: PageModel.PotID?) {
        guard let pot else { return }
        withAnimation(animations ? .easeInOut(duration: 0.35) : nil) { reader.scrollTo(pot, anchor: .center) }
    }

    private func numbered(_ n: Int) -> some View {
        let part = model.part(n), colour = model.game.drawing.palette[n], isNudged = model.nudge?.pot == .number(n)
        return Button { model.pick(number: n) } label: {
            Pot(colour: colour, part: part, isChosen: model.number == n) {
                if part == 1 { Image(systemName: "checkmark") } else { Text(verbatim: "\(n + 1)") }
            }
        }
        .buttonStyle(.plain)
        .disabled(part == 1)
        .modifier(Nudge(turn: isNudged && animations ? model.nudge?.turn ?? 0 : 0))
        .accessibilityLabel(Text("Colour \(n + 1), \(part.percent) done"))
        .accessibilityAddTraits(model.number == n ? .isSelected : [])
        .accessibilityIdentifier("pot-\(n)")
    }

    @ViewBuilder private var free: some View {
        Button { model.pick(nil) } label: {
            Pot(colour: .white, isChosen: model.pot == .eraser) { Image(systemName: "eraser") }
        }
        .buttonStyle(.plain).id(PageModel.PotID.eraser)
        .accessibilityLabel(Text("Eraser")).accessibilityAddTraits(model.pot == .eraser ? .isSelected : []).accessibilityIdentifier("eraser")
        Button {
            model.pick(model.mixedColour, mixed: true)
            isMixing = true
        } label: {
            Pot(colour: model.mixedColour, isChosen: model.pot == .mixed) { Image(systemName: "paintpalette") }
        }
        .buttonStyle(.plain).id(PageModel.PotID.mixed)
        .accessibilityLabel(Text("Choose any colour")).accessibilityAddTraits(model.pot == .mixed ? .isSelected : []).accessibilityIdentifier("any-colour")
        .popover(isPresented: $isMixing) {
            ColourPicker(colour: model.mixedColour) { model.pick($0, mixed: true) }.frame(width: 380, height: 600)
        }
        row(Colour.standard)
        if !model.ownColours.isEmpty {
            Rectangle().fill(.black.opacity(0.2)).frame(width: 1, height: 44)
            row(model.ownColours)
        }
    }

    private func row(_ colours: [Colour]) -> some View {
        ForEach(colours, id: \.self) { colour in
            let isChosen = model.pot == .colour(colour)
            Button { model.pick(colour) } label: { Pot(colour: colour, isChosen: isChosen) { EmptyView() } }
                .buttonStyle(.plain).id(PageModel.PotID.colour(colour))
                .accessibilityLabel(Text(UIColor(cgColor: colour.cgColor).accessibilityName))
                .accessibilityAddTraits(isChosen ? .isSelected : []).accessibilityIdentifier("colour-\(colour.hex.dropFirst())")
        }
    }
}

/// The system's own colour picker. The one of SwiftUI would show a small circle of its own instead of the pot.
private struct ColourPicker: UIViewControllerRepresentable {
    let colour: Colour
    let pick: (Colour) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(pick) }
    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(cgColor: colour.cgColor)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        private let pick: (Colour) -> Void
        init(_ pick: @escaping (Colour) -> Void) { self.pick = pick }
        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            if let colour = Colour(color) { pick(colour) }
        }
    }
}

extension Colour {
    /// The nearest one of the web's colours.
    init?(_ color: UIColor) {
        guard let plain = color.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil), let parts = plain.components, parts.count >= 3 else { return nil }
        let part = { (i: Int) in UInt8((min(max(parts[i], 0), 1) * 255).rounded()) }
        self.init(red: part(0), green: part(1), blue: part(2))
    }
}

/// A pot of paint. The ring around it shows how much of its colour is done.
private struct Pot<Content: View>: View {
    let colour: Colour
    var part = 0.0
    let isChosen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Circle().fill(isChosen ? Color(red: 0, green: 0.41, blue: 0.84) : .black.opacity(0.13))
            Circle().inset(by: 3.75).trim(from: 0, to: part).stroke(Color(red: 0.16, green: 0.62, blue: 0.28), lineWidth: 7.5).rotationEffect(.degrees(-90))
            Circle().fill(.white).padding(7.5)
            Circle().fill(Color(cgColor: colour.cgColor)).padding(10)
            if colour.isLight { Circle().strokeBorder(.black.opacity(0.18)).padding(9) }
            content.font(.system(size: 19, weight: .bold)).foregroundStyle(colour.isLight ? Color(red: 0.1, green: 0.12, blue: 0.14) : .white)
        }
        .frame(width: 60, height: 60)
        .scaleEffect(isChosen ? 1.18 : 1)
        .animation(.easeOut(duration: 0.15), value: isChosen)
        .contentShape(.circle)
    }
}

/// Two small jumps each time `turn` changes.
private struct Nudge: ViewModifier {
    let turn: Int
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: turn) { view, y in view.offset(y: y) } keyframes: { _ in
            // Also runs when another pot is nudged next; then without moving.
            let height = turn == 0 ? 0.0 : 1.0
            CubicKeyframe(-14 * height, duration: 0.125)
            CubicKeyframe(0, duration: 0.125)
            CubicKeyframe(-7 * height, duration: 0.125)
            CubicKeyframe(0, duration: 0.125)
        }
    }
}

/// The finished picture in a small window that can be dragged and enlarged.
private struct ReferencePicture: View {
    let image: CGImage
    let sides: Bool
    let close: () -> Void
    @State private var offset = CGSize.zero
    @GestureState private var dragging = CGSize.zero
    @State private var isLarge = false

    var body: some View {
        Image(image, scale: 1, label: Text("Finished picture")).resizable().scaledToFit()
            .clipShape(.rect(cornerRadius: 12))
            .frame(maxWidth: isLarge ? 620 : 260, maxHeight: isLarge ? 520 : 240)
            .shadow(radius: 12)
            .overlay(alignment: .topTrailing) {
                Button("Hide Picture", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly).buttonStyle(.glass).padding(8)
            }
            .onTapGesture { withAnimation(.snappy) { isLarge.toggle() } }
            .offset(x: offset.width + dragging.width, y: offset.height + dragging.height)
            .gesture(DragGesture(coordinateSpace: .global)
                .updating($dragging) { value, state, _ in state = value.translation }
                .onEnded { offset.width += $0.translation.width; offset.height += $0.translation.height })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, sides ? 14 : 76).padding(.trailing, sides ? 84 : 16)
    }
}
