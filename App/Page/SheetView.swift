import ColoringCore
import UIKit

/// The page on the screen: drawing it, moving and zooming it, finding what was tapped. Knows nothing about storage or menus.
///
/// Two pictures are enough whatever the number of areas: the whole page, always there, and the last exact view, which moves along
/// until the next one is ready. While fingers move only one transform changes. All drawing happens away from the main thread.
final class SheetView: UIView {
    let shapes: Shapes
    /// How the page looks now.
    var state: () -> PageState = { PageState(colours: []) }
    /// A tap at a point of the drawing, with how far a finger may miss, and a finger held there.
    var onTap: (CGPoint, Double) -> Void = { _, _ in }
    var onHold: (CGPoint) -> Void = { _ in }
    /// What VoiceOver reads for the areas, in this order.
    var describedAreas: () -> [(area: Int, label: String)] = { [] }
    var reducesMotion = false
    /// The part of the screen that nothing covers.
    var freeArea = CGRect.zero { didSet { if freeArea != oldValue, messageHeight == nil { fit(animated: false) } } }

    /// Largest zoom compared with the whole page. The narrowest areas of a hard drawing then are about 2 cm wide.
    private static let closest = 14.0
    private static let hold = 0.48, spread = 0.3

    private let renderer: PageRenderer
    private let world = CALayer(), whole = CALayer(), exact = CALayer(), highlight = CAShapeLayer(), circles = [CAShapeLayer(), CAShapeLayer()]
    private(set) var view = PageView(x: 0, y: 0, zoom: 1)
    private var flight: (from: PageView, to: PageView, start: CFTimeInterval, time: Double)?
    private var pointer: (label: Shapes.Label, start: CFTimeInterval)?
    private var link: CADisplayLink?
    private var isLocked = false, isClosed = false, isSkipped = false
    private var laidOut = CGSize.zero
    /// Height of the message at the end, below the page.
    private var messageHeight: CGFloat?

    /// Colours that are spreading, or have spread and are not in the pictures yet.
    private final class Spread { let area: Int, before: Colour?, layer: CALayer; var isDone = false; init(_ area: Int, _ before: Colour?, _ layer: CALayer) { (self.area, self.before, self.layer) = (area, before, layer) } }
    private var spreads: [Spread] = []
    /// Areas whose colour the picture of the whole page still lacks.
    private var unpainted: [Int] = []
    private var isDirty = false, isRendering = false
    private var waiting: Task<Void, Never>?

    init?(shapes: Shapes, colours: [Colour?]) async {
        guard let renderer = PageRenderer(shapes, largest: 2048), let picture = await renderer.page(colours) else { return nil }
        (self.shapes, self.renderer) = (shapes, renderer)
        super.init(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        clipsToBounds = true
        isMultipleTouchEnabled = true
        world.anchorPoint = .zero
        whole.frame = CGRect(origin: .zero, size: shapes.size)
        whole.contents = picture
        whole.minificationFilter = .trilinear
        for part in [whole, exact, highlight] { world.addSublayer(part) }
        layer.addSublayer(world)
        highlight.fillColor = nil
        highlight.strokeColor = UIColor.systemBlue.cgColor
        for (circle, (colour, width)) in zip(circles, [(UIColor.white, 8.0), (UIColor(red: 1, green: 0.18, blue: 0.33, alpha: 1), 4.5)]) {
            circle.fillColor = nil
            circle.strokeColor = colour.cgColor
            circle.lineWidth = width
            circle.isHidden = true
            layer.addSublayer(circle)
        }
        addGestures()
    }
    required init?(coder: NSCoder) { nil }

    /// To be called when the page is left. The system keeps a running display link, and the link this view.
    func close() {
        isClosed = true
        waiting?.cancel()
        link?.invalidate()
        link = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        fit(animated: false)
    }

    // MARK: Where the page is

    private var free: CGRect {
        guard let messageHeight else { return freeArea.isEmpty ? bounds.insetBy(dx: 14, dy: 14) : freeArea }
        return CGRect(x: 14, y: 14, width: bounds.width - 28, height: max(100, bounds.height - 14 - messageHeight))
    }

    private var fitted: PageView {
        let free = free, zoom = max(1e-4, min(free.width / shapes.size.width, free.height / shapes.size.height))
        return PageView(x: free.midX - shapes.size.width * zoom / 2, y: free.midY - shapes.size.height * zoom / 2, zoom: zoom)
    }

    func fit(animated: Bool) {
        if animated { fly(to: fitted) } else { flight = nil; view = fitted; apply() }
    }

    /// Keeps the page in reach: whole when it is small, otherwise always in the middle of the screen.
    private func held(_ view: PageView) -> PageView {
        let free = free, smallest = fitted.zoom, zoom = min(max(view.zoom, smallest), smallest * Self.closest)
        func one(_ at: Double, _ size: Double, _ low: Double, _ high: Double) -> Double {
            let middle = (low + high) / 2
            return size <= high - low ? min(max(at, low), high - size) : min(max(at, middle - size), middle)
        }
        return PageView(x: one(view.x, shapes.size.width * zoom, free.minX, free.maxX), y: one(view.y, shapes.size.height * zoom, free.minY, free.maxY), zoom: zoom)
    }

    private func zoom(at point: CGPoint, to zoom: Double) {
        let smallest = fitted.zoom, zoom = min(max(zoom, smallest), smallest * Self.closest), part = zoom / view.zoom
        view = held(PageView(x: point.x - (point.x - view.x) * part, y: point.y - (point.y - view.y) * part, zoom: zoom))
        apply()
    }

    private func fly(to target: PageView, time: Double = 0.42) {
        let target = messageHeight == nil ? held(target) : target
        if reducesMotion { flight = nil; view = target; apply(); return }
        flight = (view, target, CACurrentMediaTime(), time)
        run()
    }

    /// Circles an area, after bringing it to the middle and near enough where needed.
    func show(_ area: Int) {
        let label = shapes.areas[area].labels[0], free = free, smallest = fitted.zoom
        let zoom = min(max(view.zoom, 24 / label.room, smallest), smallest * Self.closest), at = view.screen(CGPoint(x: label.x, y: label.y))
        // Already in view and large enough: the page stays where it is.
        if zoom > view.zoom || !free.insetBy(dx: 30, dy: 30).contains(at) {
            fly(to: PageView(x: free.midX - label.x * zoom, y: free.midY - label.y * zoom, zoom: zoom))
        }
        pointer = (label, CACurrentMediaTime() + (reducesMotion ? 0 : 0.3))
        run()
    }

    private func apply() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        world.setAffineTransform(view.transform)
        highlight.lineWidth = 3 / view.zoom
        placeCircles(CACurrentMediaTime())
        CATransaction.commit()
        // Not while it still moves: the exact view comes when the fingers rest.
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(self?.isMoving == true ? 160 : 70))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
    private var isMoving: Bool { flight != nil || gestureRecognizers?.contains { $0 is UIPanGestureRecognizer || $0 is UIPinchGestureRecognizer ? $0.state == .changed || $0.state == .began : false } == true }

    // MARK: Things that move by themselves

    private final class Ticker: NSObject {
        weak var sheet: SheetView?
        init(_ sheet: SheetView) { self.sheet = sheet }
        @objc func tick() { sheet?.tick() }
    }
    private func run() {
        guard link == nil, !isClosed else { return }
        link = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick))
        link?.add(to: .main, forMode: .common)
    }

    private func tick() {
        let now = CACurrentMediaTime()
        if let flight {
            let t = min(max((now - flight.start) / flight.time, 0), 1), k = t * t * (3 - 2 * t), (from, to) = (flight.from, flight.to)
            // The zoom grows evenly to the eye, and the middle of the screen moves along with it.
            let zoom = from.zoom * pow(to.zoom / from.zoom, k), part = abs(to.zoom - from.zoom) < 1e-6 ? k : (zoom - from.zoom) / (to.zoom - from.zoom)
            view = PageView(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part, zoom: zoom)
            if t == 1 { view = to; self.flight = nil }
            apply()
        } else if pointer != nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            placeCircles(now)
            CATransaction.commit()
        }
        if flight == nil, pointer == nil {
            link?.invalidate()
            link = nil
        }
    }

    private func placeCircles(_ now: CFTimeInterval) {
        let t = pointer.map { now - $0.start } ?? -1
        if t > 2.4 { pointer = nil }
        for circle in circles {
            guard let label = pointer?.label, t > 0 else { circle.isHidden = true; continue }
            let radius = max(26, label.room * view.zoom * 1.25) * (reducesMotion ? 1 : 1 + 0.12 * sin(t * 8)), at = view.screen(CGPoint(x: label.x, y: label.y))
            circle.isHidden = false
            circle.opacity = Float(min(1, (2.4 - t) * 2))
            circle.path = CGPath(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
    }

    // MARK: Fingers

    private func addGestures() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned)), pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped)), hold = UILongPressGestureRecognizer(target: self, action: #selector(held(by:)))
        pan.maximumNumberOfTouches = 2
        pan.allowedScrollTypesMask = .all
        hold.minimumPressDuration = Self.hold
        for gesture in [pan, pinch, tap, hold] { gesture.delegate = self; addGestureRecognizer(gesture) }
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered)))
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        let moved = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        guard !isLocked else { return }
        flight = nil
        view = held(PageView(x: view.x + moved.x, y: view.y + moved.y, zoom: view.zoom))
        apply()
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        defer { gesture.scale = 1 }
        guard !isLocked, gesture.state == .changed else { return }
        flight = nil
        zoom(at: gesture.location(in: self), to: view.zoom * gesture.scale)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard !isLocked else { return }
        onTap(view.unit(gesture.location(in: self)), 16 / view.zoom)
    }

    @objc private func held(by gesture: UILongPressGestureRecognizer) {
        guard !isLocked, gesture.state == .began else { return }
        onHold(view.unit(gesture.location(in: self)))
    }

    /// Shows the area below a pencil or pointer that does not touch.
    @objc private func hovered(_ gesture: UIHoverGestureRecognizer) {
        let isOver = !isLocked && (gesture.state == .began || gesture.state == .changed)
        let area = isOver ? shapes.area(at: view.unit(gesture.location(in: self))) : nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        highlight.path = area.map { shapes.areas[$0].path }
        CATransaction.commit()
    }

    // MARK: Drawing

    /// Call after an area got another colour than `before`. With a point, the colour spreads from there.
    func filled(_ area: Int, before: Colour?, from point: CGPoint? = nil) {
        unpainted.append(area)
        guard let point, !reducesMotion else {
            for spread in spreads where spread.area == area { spread.layer.removeFromSuperlayer() }
            spreads.removeAll { $0.area == area }
            refresh()
            return
        }
        let spread = Spread(area, before, spreadingLayer(area, state().colours[area] ?? .white, from: point))
        world.addSublayer(spread.layer)
        spreads.append(spread)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.spread))
            spread.isDone = true
            self?.refresh()
        }
    }

    private func spreadingLayer(_ index: Int, _ colour: Colour, from point: CGPoint) -> CALayer {
        // In points of the screen as it is now, so that it is sharp.
        var scale = CGAffineTransform(scaleX: view.zoom, y: view.zoom)
        let area = shapes.areas[index], box = area.box, holder = CALayer(), mask = CAShapeLayer(), circle = CAShapeLayer()
        holder.anchorPoint = .zero
        holder.setAffineTransform(scale.inverted())
        mask.path = area.path.copy(using: &scale)
        holder.mask = mask
        let far = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)]
            .map { hypot($0.x - point.x, $0.y - point.y) }.max() ?? 0
        let radius = far * view.zoom
        circle.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
        circle.fillColor = colour.cgColor
        circle.position = point.applying(scale)
        holder.addSublayer(circle)
        if let ink = shapes.ink {
            // Colour in motion must not hide the ink.
            let lines = CAShapeLayer()
            lines.path = ink.copy(using: &scale)
            lines.fillRule = .evenOdd
            lines.fillColor = Draw.ink
            holder.addSublayer(lines)
        }
        let growing = CABasicAnimation(keyPath: "transform.scale")
        growing.fromValue = 0.01
        growing.toValue = 1
        growing.duration = Self.spread
        growing.timingFunction = CAMediaTimingFunction(name: .easeOut)
        circle.add(growing, forKey: nil)
        return holder
    }

    /// Draws the view again as it should be now. Call when something other than the view changed, such as the chosen colour.
    func refresh() {
        isDirty = true
        guard !isRendering, !isClosed, !isLocked else { return }
        isRendering = true
        Task {
            while isDirty, !isClosed, !isLocked {
                isDirty = false
                await render()
            }
            isRendering = false
        }
    }

    private func render() async {
        guard bounds.width > 0, bounds.height > 0 else { return }
        var state = state()
        let view = view, size = bounds.size, running = spreads.filter { !$0.isDone }, done = spreads.filter(\.isDone)
        // Those whose colour is just spreading are drawn as before; it lies over them.
        for spread in running.reversed() { state.colours[spread.area] = spread.before }
        let waiting = Set(running.map(\.area)), ready = Set(unpainted).subtracting(waiting)
        unpainted.removeAll(where: ready.contains)
        var page: CGImage?
        if !ready.isEmpty { page = await renderer.page(filling: ready.sorted().map { ($0, state.colours[$0]) }, outlined: !state.isDone) }
        let picture = await renderer.exact(state, view: view, size: size, ratio: min(2, max(1, traitCollection.displayScale)))
        guard !isClosed, !isLocked else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let page { whole.contents = page }
        if let picture {
            exact.contents = picture
            exact.frame = CGRect(origin: view.unit(.zero), size: CGSize(width: size.width / view.zoom, height: size.height / view.zoom))
            exact.isHidden = false
        }
        for spread in done { spread.layer.removeFromSuperlayer() }
        CATransaction.commit()
        spreads.removeAll { spread in done.contains { $0 === spread } }
    }

    // MARK: The end

    /// Colours the whole drawing once more in a few seconds, in the order the player did. Ends early after `skip()`.
    func replay(_ history: [Filled], seconds: Double) async {
        isLocked = true
        messageHeight = 14
        pointer = nil
        waiting?.cancel()
        let blank = await renderer.page([])
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        exact.isHidden = true
        highlight.path = nil
        for spread in spreads { spread.layer.removeFromSuperlayer() }
        whole.contents = blank
        CATransaction.commit()
        (spreads, unpainted) = ([], [])
        fly(to: fitted, time: 0.7)
        if seconds > 0 { try? await Task.sleep(for: .milliseconds(500)) }
        await renderer.replay(history, seconds: seconds, isSkipped: { self.isSkipped || self.isClosed }) { picture in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.whole.contents = picture
            CATransaction.commit()
        }
        isLocked = false
        refresh()
        isUserInteractionEnabled = false
    }

    func skip() { isSkipped = true }

    /// Leaves room for a message of this height at the bottom, and keeps the whole page visible above it.
    func makeRoom(_ height: CGFloat) {
        messageHeight = height
        fly(to: fitted)
    }

    // MARK: VoiceOver, and the tests

    private final class AreaElement: UIAccessibilityElement {
        let area: Int
        init(_ sheet: SheetView, _ area: Int) {
            self.area = area
            super.init(accessibilityContainer: sheet)
            accessibilityTraits = .button
            accessibilityIdentifier = "area-\(area)"
        }
        private var sheet: SheetView? { accessibilityContainer as? SheetView }
        override var accessibilityFrame: CGRect {
            get {
                guard let sheet else { return .zero }
                let label = sheet.shapes.areas[area].labels[0], at = sheet.view.screen(CGPoint(x: label.x, y: label.y)), side = max(16, label.room * sheet.view.zoom * 1.4)
                return UIAccessibility.convertToScreenCoordinates(CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side), in: sheet)
            }
            set {}
        }
        override func accessibilityActivate() -> Bool {
            guard let sheet, !sheet.isLocked else { return false }
            let label = sheet.shapes.areas[area].labels[0]
            sheet.onTap(CGPoint(x: label.x, y: label.y), 0)
            return true
        }
    }
    private var elements: [Int: AreaElement] = [:]

    override var isAccessibilityElement: Bool { get { false } set {} }
    override var accessibilityElements: [Any]? {
        get {
            describedAreas().map { area, label in
                let element = elements[area] ?? AreaElement(self, area)
                elements[area] = element
                element.accessibilityLabel = label
                return element
            }
        }
        set {}
    }
}

extension SheetView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (gesture is UIPanGestureRecognizer && other is UIPinchGestureRecognizer) || (gesture is UIPinchGestureRecognizer && other is UIPanGestureRecognizer)
    }
}

extension PageRenderer {
    /// Paints the areas of `history` in this time, as often as there is time for a new picture. The page must be blank.
    @MainActor func replay(_ history: [Filled], seconds: Double, isSkipped: () -> Bool = { false }, show: (CGImage) -> Void) async {
        let start = ContinuousClock.now
        var next = 0
        while next < history.count, !Task.isCancelled {
            let part = seconds > 0 && !isSkipped() ? min(1, (ContinuousClock.now - start) / .seconds(seconds)) : 1
            let until = Int((part * Double(history.count)).rounded(.up))
            if until > next {
                if let picture = await page(filling: history[next..<until].map { ($0.area, $0.colour) }, outlined: false) { show(picture) }
                next = until
            }
            if next < history.count { try? await Task.sleep(for: .milliseconds(12)) }
        }
    }
}
