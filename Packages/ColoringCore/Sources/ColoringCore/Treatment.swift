import Foundation

/// A picture as plain pixels: red, green, blue and one unused value for each.
public struct Pixels: Sendable {
    public let data: [UInt8]
    public let width: Int
    public let height: Int
    public init(data: [UInt8], width: Int, height: Int) {
        precondition(data.count == width * height * 4)
        (self.data, self.width, self.height) = (data, width, height)
    }
}

/// Turns a photo into a drawing. A port of `site/js/treatment.js` of the web app, step by step and number by number: the tests compare both.
/// JavaScript inside an app runs without its fast compiler and took far too long.
public enum Treatment {
    /// The picture is worked on at this size.
    public static let longest = 1024
    static let units = 4.0
    /// How much the photo is evened out first.
    private static let sigma = 7.0
    /// Most colours, how different they are at least, for how many places each should be used, most areas, half the width of the narrowest
    /// area, how similar neighbours are joined in any case, steps of rounding and smoothing of the outlines.
    private static let colours = 60, different = 8.5, uses = 4, most = 1200, narrowest = 3.0, similar = 5.0, steps = 2, soft = 1.1

    public enum Failure: Error { case size, noAreas }

    /// The drawing, and its colour number per pixel.
    public struct Result: Sendable {
        public let drawing: Drawing
        let flat: [Int32]
        let width: Int, height: Int
    }

    public static func draw(_ picture: Pixels) throws -> Result {
        let width = picture.width, height = picture.height, count = width * height
        guard max(width, height) <= longest, min(width, height) >= 100 else { throw Failure.size }
        // Points per pixel when the whole page is shown on an iPad held sideways. Upright pictures are shown smaller.
        let shown = min(1000 / Double(width), 666 / Double(height)), radius = narrowest * max(1, 1 / shown).squareRoot()
        let own = Lab(picture), lab = own.smoothed(width, height, sigma)
        var random = Mulberry(seed: 13)
        // Strong colours are picked more often: the small red bird matters more than its share of the picture.
        var points: [LabColour] = [], weights: [Double] = []
        for _ in 0..<max(9000, colours * 100) {
            let c = lab[Int(random.next() * Double(count))]
            points.append(c)
            weights.append(1 + hypotenuse(c.y, c.z) / 18)
        }
        let first = palette(points, weights, Int(roundUp(Double(colours) * 1.3)), &random)
        var map = [Int32](repeating: 0, count: count)
        for i in 0..<count { map[i] = Int32(closest(lab[i], first)) }
        map = rounded(map, width, height, radius: 2, times: 2)
        var result = joined(connected(map, width, height), lab, width, most: most, radius: radius, similar: similar)
        // Rounding may cut an area at a narrow place, so what is too small afterwards is joined again.
        result = joined(connected(rounded(result.areas, width, height, radius: 1, times: steps), width, height), lab, width, most: most, radius: radius, similar: similar)

        let plain = palette(result.colours, result.sizes.map { $0.squareRoot() }, colours, &random), chosen = result.colours.map { closest($0, plain) }
        var shares = plain.map { _ in 0.0 }
        for (a, c) in chosen.enumerated() { shares[c] += result.sizes[a] }
        let final = friendly(plain, shares), hexes = final.map(colour)
        var into = Array(final.indices)
        // Where two colours meet: how long, and how sharp the photo is there. A white sail before a pale sky has to stay apart from it.
        let k = final.count
        var long = [Double](repeating: 0, count: k * k), sharp = long
        func meet(_ i: Int, _ j: Int, _ p: Int, _ q: Int) {
            let a = chosen[Int(result.areas[i])], b = chosen[Int(result.areas[j])]
            if a == b { return }
            let d = apart(own[p], own[q]).squareRoot()
            for n in [a * k + b, b * k + a] { long[n] += 1; sharp[n] += d }
        }
        for y in 3..<(height - 4) {
            for x in 3..<(width - 4) {
                let i = y * width + x
                if result.areas[i] != result.areas[i + 1] { meet(i, i + 1, i - 2, i + 3) }
                if result.areas[i] != result.areas[i + width] { meet(i, i + width, i - 2 * width, i + 3 * width) }
            }
        }
        func between(_ i: Int, _ j: Int) -> Double {
            let n = i * k + j
            return apart(final[i], final[j]) * (long[n] > 80 && sharp[n] / long[n] > 7.5 ? 4 : 1)
        }
        func merge(_ from: Int, _ to: Int) {
            for i in into.indices where into[i] == from { into[i] = to }
            shares[to] += shares[from]
            for c in 0..<k where c != to {
                long[to * k + c] += long[from * k + c]; long[c * k + to] = long[to * k + c]
                sharp[to * k + c] += sharp[from * k + c]; sharp[c * k + to] = sharp[to * k + c]
            }
        }
        // Two shades nobody can tell apart become one, the more common of them.
        while true {
            var pair: (Int, Int)?, distance = different * different
            for i in 0..<k where into[i] == i {
                for j in 0..<i where into[j] == j {
                    let d = hexes[i] == hexes[j] ? 0 : between(i, j)
                    if d < distance { distance = d; pair = shares[i] > shares[j] ? (j, i) : (i, j) }
                }
            }
            guard let pair else { break }
            merge(pair.0, pair.1)
        }
        // A colour for only a few places becomes the nearest other one, unless it is really different: the one red boat stays red.
        while true {
            var times = final.map { _ in 0 }
            for c in chosen { times[into[c]] += 1 }
            var pair: (Int, Int)?, lowest = Double.infinity
            for i in 0..<k where into[i] == i && times[i] > 0 && times[i] < uses {
                let limit = 16 + 10 / Double(times[i])
                var best = -1, distance = limit * limit
                for j in 0..<k where j != i && into[j] == j && times[j] > 0 {
                    let d = between(i, j)
                    if d < distance { distance = d; best = j }
                }
                if best >= 0, distance < lowest { lowest = distance; pair = (i, best) }
            }
            guard let pair else { break }
            if shares[pair.0] > shares[pair.1] { merge(pair.1, pair.0) } else { merge(pair.0, pair.1) }
        }
        var flat = result.areas.map { Int32(into[chosen[Int($0)]]) }
        // Neighbours of the same colour are one area now.
        let (areas, total) = connected(flat, width, height)
        var used: [Int] = [], number = [Int32](repeating: -1, count: k)
        for c in flat where number[Int(c)] < 0 { number[Int(c)] = 0; used.append(Int(c)) }
        let order = sorted(used.map { final[$0] }).map { used[$0] }
        for (i, c) in order.enumerated() { number[c] = Int32(i) }
        for i in 0..<count { flat[i] = number[Int(flat[i])] }

        let lines = outlines(areas, width, height, soft), around = rings(lines, total), labels = places(areas, total, width, height)
        var colourOf = [Int](repeating: 0, count: total)
        for i in 0..<count { colourOf[Int(areas[i])] = Int(flat[i]) }
        let drawing = try Drawing(level: Drawing.level(colours: order.count), width: width * 4, height: height * 4, palette: order.map { hexes[$0] },
                                  lines: lines.map { stepwise($0.line) },
                                  areas: (0..<total).map { Drawing.Area(colour: colourOf[$0], rings: around[$0], labels: labels[$0]) })
        return Result(drawing: drawing, flat: flat, width: width, height: height)
    }

    /// The coloured drawing as a small picture, half as large as the photo.
    public static func miniature(_ result: Result) -> Pixels {
        let w = result.width / 2, h = result.height / 2, width = result.width, flat = result.flat, palette = result.drawing.palette
        var data = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = 2 * y * width + 2 * x, four = [flat[i], flat[i + 1], flat[i + width], flat[i + width + 1]].map { palette[Int($0)] }
                let shade = four.allSatisfy { $0 == four[0] } ? 1 : 0.62
                for (j, part) in [\Colour.red, \.green, \.blue].enumerated() {
                    data[(y * w + x) * 4 + j] = clamped(Double(four.reduce(0) { $0 + Int($1[keyPath: part]) }) / 4 * shade)
                }
            }
        }
        return Pixels(data: data, width: w, height: h)
    }
}

// MARK: - Numbers as in JavaScript

/// Numbers that look random but are always the same (mulberry32).
struct Mulberry {
    private var seed: UInt32
    init(seed: UInt32) { self.seed = seed }
    mutating func next() -> Double {
        seed = seed &+ 0x6d2b79f5
        var t = (seed ^ seed >> 15) &* (1 | seed)
        t = (t &+ (t ^ t >> 7) &* (61 | t)) ^ t
        return Double(t ^ t >> 14) / 4294967296
    }
}

/// `Math.round`.
func roundUp(_ value: Double) -> Double { (value + 0.5).rounded(.down) }
/// As a `Uint8ClampedArray` stores it.
func clamped(_ value: Double) -> UInt8 { UInt8(max(0, min(255, value)).rounded(.toNearestOrEven)) }
/// `Math.hypot` as browsers calculate it, with a correction for rounding.
func hypotenuse(_ a: Double, _ b: Double) -> Double {
    let a = abs(a), b = abs(b), most = max(a, b)
    if most == 0 { return 0 }
    var sum = 0.0, rest = 0.0
    for value in [a, b] {
        let part = value / most, summand = part * part - rest, preliminary = sum + summand
        rest = (preliminary - sum) - summand
        sum = preliminary
    }
    return sum.squareRoot() * most
}

// MARK: - Colours

/// Colours as people see them: x lightness, y green to red, z blue to yellow. Distances then match what the eye notices.
typealias LabColour = SIMD3<Double>

struct Lab {
    var l, a, b: [Float]

    subscript(i: Int) -> LabColour { LabColour(Double(l[i]), Double(a[i]), Double(b[i])) }

    init(_ picture: Pixels) {
        let count = picture.width * picture.height, data = picture.data
        let linear = (0..<256).map { (i: Int) -> Float in
            let v = Double(i) / 255
            return Float(v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
        }
        func root(_ v: Double) -> Double { v > 0.008856 ? cbrt(v) : 7.787 * v + 16.0 / 116 }
        l = [Float](repeating: 0, count: count)
        (a, b) = (l, l)
        for i in 0..<count {
            let r = Double(linear[Int(data[4 * i])]), g = Double(linear[Int(data[4 * i + 1])]), b = Double(linear[Int(data[4 * i + 2])])
            let x = root((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.9505), y = root(0.2126 * r + 0.7152 * g + 0.0722 * b), z = root((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.089)
            l[i] = Float(116 * y - 16)
            a[i] = Float(500 * (x - y))
            self.b[i] = Float(200 * (y - z))
        }
    }

    private init(l: [Float], a: [Float], b: [Float]) { (self.l, self.a, self.b) = (l, a, b) }

    /// Evens out texture but keeps edges: neighbours further and further away count, if their colour is similar.
    func smoothed(_ width: Int, _ height: Int, _ sigma: Double) -> Lab {
        let kernel = [1.0 / 16, 1.0 / 4, 3.0 / 8, 1.0 / 4, 1.0 / 16], most = 9 * sigma * sigma, factor = 1023 / most
        let table = (0..<1024).map { Double(Float(exp(-(Double($0) / 1024) * 4.5))) }
        var from = self, to = self
        for step in [1, 2, 4, 8] {
            from.l.withUnsafeBufferPointer { L in from.a.withUnsafeBufferPointer { A in from.b.withUnsafeBufferPointer { B in
                to.l.withUnsafeMutableBufferPointer { l2 in to.a.withUnsafeMutableBufferPointer { a2 in to.b.withUnsafeMutableBufferPointer { b2 in
                    for y in 0..<height {
                        for x in 0..<width {
                            let i = y * width + x, l = Double(L[i]), a = Double(A[i]), b = Double(B[i])
                            var sl = 0.0, sa = 0.0, sb = 0.0, sum = 0.0
                            for v in -2...2 {
                                let yy = y + v * step
                                if yy < 0 || yy >= height { continue }
                                let row = yy * width, kv = kernel[v + 2]
                                for u in -2...2 {
                                    let xx = x + u * step
                                    if xx < 0 || xx >= width { continue }
                                    let j = row + xx, lj = Double(L[j]), aj = Double(A[j]), bj = Double(B[j])
                                    let dl = lj - l, da = aj - a, db = bj - b, d = dl * dl + da * da + db * db
                                    if d >= most { continue }
                                    let w = kv * kernel[u + 2] * table[Int(d * factor)]
                                    sl += w * lj; sa += w * aj; sb += w * bj; sum += w
                                }
                            }
                            l2[i] = Float(sl / sum); a2[i] = Float(sa / sum); b2[i] = Float(sb / sum)
                        }
                    }
                } } }
            } } }
            swap(&from, &to)
        }
        return from
    }
}

func colour(_ c: LabColour) -> Colour {
    let y = (c.x + 16) / 116, x = y + c.y / 500, z = y - c.z / 200
    func cube(_ v: Double) -> Double { let c = v * (v * v); return c > 0.008856 ? c : (v - 16.0 / 116) / 7.787 }
    let X = 0.9505 * cube(x), Y = cube(y), Z = 1.089 * cube(z)
    func part(_ v: Double) -> UInt8 {
        let c = min(1, max(0, v)), s = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        return UInt8(roundUp(s * 255))
    }
    return Colour(red: part(3.2406 * X - 1.5372 * Y - 0.4986 * Z), green: part(-0.9689 * X + 1.8758 * Y + 0.0415 * Z), blue: part(0.0557 * X - 0.204 * Y + 1.057 * Z))
}

/// Lightness counts a little less than colour: a shadow on a wall is still the wall.
@inline(__always) func apart(_ p: LabColour, _ q: LabColour) -> Double {
    let l = (p.x - q.x) * 0.7, a = (p.y - q.y) * 1.25, b = (p.z - q.z) * 1.25
    return l * l + a * a + b * b
}

func closest(_ p: LabColour, _ centres: [LabColour]) -> Int {
    var best = 0, distance = Double.infinity
    for c in centres.indices {
        let d = apart(p, centres[c])
        if d < distance { distance = d; best = c }
    }
    return best
}

/// The `k` colours that describe weighted `points` best.
func palette(_ points: [LabColour], _ weights: [Double], _ k: Int, _ random: inout Mulberry) -> [LabColour] {
    let total = weights.reduce(0, +)
    var centres: [LabColour] = [], near = [Double](repeating: .infinity, count: points.count)
    var at = random.next() * total, first = 0
    while first < points.count - 1 { at -= weights[first]; if at <= 0 { break }; first += 1 }
    centres.append(points[first])
    while centres.count < k {
        var sum = 0.0
        for i in points.indices { near[i] = min(near[i], apart(points[i], centres[centres.count - 1])); sum += near[i] * weights[i] }
        if sum < 1e-6 { break }
        var left = random.next() * sum, i = 0
        while i < points.count - 1 { left -= near[i] * weights[i]; if left <= 0 { break }; i += 1 }
        centres.append(points[i])
    }
    for _ in 0..<25 {
        var sums = centres.map { _ in SIMD4<Double>() }
        for i in points.indices {
            let w = weights[i], p = points[i]
            sums[closest(p, centres)] += SIMD4(p.x * w, p.y * w, p.z * w, w)
        }
        var moved = 0.0
        for (c, s) in sums.enumerated() where s.w != 0 {
            let now = LabColour(s.x / s.w, s.y / s.w, s.z / s.w)
            moved = max(moved, apart(now, centres[c]))
            centres[c] = now
        }
        if moved < 0.05 { break }
    }
    return centres
}

/// Orders colours so that similar ones are next to each other, from the lightest.
func sorted(_ colours: [LabColour]) -> [Int] {
    var left = Array(colours.indices), order: [Int] = []
    var at = left.dropFirst().reduce(0) { colours[$1].x > colours[$0].x ? $1 : $0 }
    while true {
        order.append(at)
        left.removeAll { $0 == at }
        guard let first = left.first else { return order }
        let from = colours[at]
        at = left.dropFirst().reduce(first) { apart(from, colours[$1]) < apart(from, colours[$0]) ? $1 : $0 }
    }
}

/// Makes dull and dark pictures friendlier: uses the whole range from dark to light and slightly stronger colours.
func friendly(_ colours: [LabColour], _ sizes: [Double]) -> [LabColour] {
    let order = colours.indices.sorted { (colours[$0].x, $0) < (colours[$1].x, $1) }, all = sizes.reduce(0, +)
    func at(_ part: Double) -> Double {
        var sum = 0.0
        for i in order { sum += sizes[i]; if sum >= part * all { return colours[i].x } }
        return 100
    }
    let low = at(0.03), high = max(at(0.97), low + 20), bottom = min(max(low, 17), 35), top = max(high, 88), gain = min(1.5, (top - bottom) / (high - low))
    let middle = at(0.5) < 40 ? 0.82 : 1
    return colours.map { c in
        let t = max(0, min(1.1, (c.x - low) * gain / (top - bottom)))
        return LabColour(min(98, bottom + pow(t, middle) * (top - bottom)), c.y * 1.18, c.z * 1.18)
    }
}
