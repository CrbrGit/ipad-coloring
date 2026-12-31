import Foundation

// Drawings made of lines: a page of a colouring book, scanned or as a file. Its lines stay as they are and lie on top; the paper
// between them becomes the areas. They have no colours of their own, so they are for free colouring only.
extension Treatment {
    /// Lines need more pixels than colours. Smaller pictures have to be enlarged to this size, too.
    public static let longestLines = 2048
    private static let dark = 0.72, narrow = 3.0, mostAreas = 1500

    /// The light value that a tenth of the pixels reach.
    private static func bright(_ h: [UInt32]) -> Int {
        var left = Double(h.reduce(0, +)) * 0.1, v = 255
        while v > 1 { left -= Double(h[v]); if left <= 0 { break }; v -= 1 }
        return v
    }

    /// How light each pixel is compared with the paper around it: 1 is paper, 0 black. So shadows and yellow paper do not matter.
    private static func onPaper(_ picture: Pixels) -> [Float] {
        let (data, width, height) = (picture.data, picture.width, picture.height), block = (max(width, height) + 31) / 32
        let W = (width + block - 1) / block, H = (height + block - 1) / block
        var light = (0..<(width * height)).map { (i: Int) -> Float in
            let red = 0.3 * Double(data[4 * i]), green = 0.59 * Double(data[4 * i + 1]), blue = 0.11 * Double(data[4 * i + 2])
            return Float(red + green + blue)
        }
        // The light part of each block, and of the whole picture.
        var histograms = [[UInt32]](repeating: [UInt32](repeating: 0, count: 256), count: W * H), whole = [UInt32](repeating: 0, count: 256)
        for y in 0..<height {
            for x in 0..<width {
                let value = Int(light[y * width + x])
                histograms[y / block * W + x / block][value] += 1
                whole[value] += 1
            }
        }
        let least = max(20, Double(bright(whole)) * 0.6), own = histograms.map { max(least, Double(bright($0))) }
        // Large black parts are not paper: the lightest block near them counts.
        let paper = own.indices.map { n in
            let x = n % W, y = n / W
            var best = 0.0
            for v in max(0, y - 2)...min(H - 1, y + 2) { for u in max(0, x - 2)...min(W - 1, x + 2) { best = max(best, own[v * W + u]) } }
            return best
        }
        for y in 0..<height {
            let middleY: Double = (Double(y) + 0.5) / Double(block) - 0.5
            let v = max(0, min(Double(H - 1), middleY)), v0 = Int(v), v1 = min(H - 1, v0 + 1), fv = v - Double(v0)
            for x in 0..<width {
                let middleX: Double = (Double(x) + 0.5) / Double(block) - 0.5
                let u = max(0, min(Double(W - 1), middleX)), u0 = Int(u), u1 = min(W - 1, u0 + 1), fu = u - Double(u0)
                let upper: Double = paper[v0 * W + u0] * (1 - fu) + paper[v0 * W + u1] * fu
                let lower: Double = paper[v1 * W + u0] * (1 - fu) + paper[v1 * W + u1] * fu
                let here: Double = upper * (1 - fv) + lower * fv
                light[y * width + x] = Float(Double(light[y * width + x]) / here)
            }
        }
        return light
    }

    /// Tells a line drawing from a photo or painting: much empty paper, some dark lines, hardly any colour or even grey.
    public static func isLineDrawing(_ picture: Pixels) -> Bool {
        let (data, width, height) = (picture.data, picture.width, picture.height), light = onPaper(picture), count = Double(width * height)
        let whitest = (0..<3).map { j in
            var h = [UInt32](repeating: 0, count: 256)
            for i in stride(from: j, to: data.count, by: 4) { h[Int(data[i])] += 1 }
            return Double(bright(h))
        }
        var paper = 0.0, dark = 0.0, colour = 0.0, grey = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x, l = Double(light[i])
                let r = Double(data[4 * i]) / whitest[0], g = Double(data[4 * i + 1]) / whitest[1], b = Double(data[4 * i + 2]) / whitest[2]
                if l > 0.85 { paper += 1 } else if l < 0.5 { dark += 1 }
                if max(r, g, b) - min(r, g, b) > 0.2 { colour += 1 }
                if l > 0.3, l < 0.85, x + 2 < width, y + 2 < height, abs(l - Double(light[i + 2])) < 0.06, abs(l - Double(light[i + 2 * width])) < 0.06 { grey += 1 }
            }
        }
        return paper / count > 0.55 && dark / count > 0.005 && dark / count < 0.35 && colour / count < 0.02 && grey / count < 0.01
    }

    /// Points near both ends of each long straight part: drawn as curves, its corners would otherwise be rounded far too much.
    private static func firm(_ line: [Point]) -> [Point] {
        let near = 2 * units
        return line.indices.flatMap { i -> [Point] in
            let p = line[i]
            if i == 0 { return [p] }
            let q = line[i - 1], length = hypotenuse(p.x - q.x, p.y - q.y), part = near / length
            if length < 3 * near { return [p] }
            return [Point(x: roundUp(q.x + (p.x - q.x) * part), y: roundUp(q.y + (p.y - q.y) * part)),
                    Point(x: roundUp(p.x + (q.x - p.x) * part), y: roundUp(p.y + (q.y - p.y) * part)), p]
        }
    }

    /// Turns a line drawing into areas and ink, and a picture a quarter as large.
    public static func lines(_ picture: Pixels) throws -> (drawing: Drawing, small: Pixels) {
        let width = picture.width, height = picture.height, count = width * height
        guard max(width, height) <= longestLines, min(width, height) >= 100 else { throw Failure.size }
        let light = onPaper(picture)
        var ink = light.map { Int32(Double($0) < dark ? 1 : 0) }
        // Dust.
        let spots = connected(ink, width, height)
        var size = [Int](repeating: 0, count: spots.count)
        for a in spots.areas { size[Int(a)] += 1 }
        for i in 0..<count where ink[i] == 1 && size[Int(spots.areas[i])] < 10 { ink[i] = 0 }
        // Slightly thicker lines close the small gaps in them. What is left of the paper are the areas, without those too narrow to colour.
        var wall = ink
        for i in 0..<count where ink[i] == 1 {
            let x = i % width
            if x > 0 { wall[i - 1] = 1 }
            if x < width - 1 { wall[i + 1] = 1 }
            if i >= width { wall[i - width] = 1 }
            if i < count - width { wall[i + width] = 1 }
        }
        let parts = connected(wall, width, height), deep = depths(parts.areas, width, height)
        var deepest = [Int32](repeating: 0, count: parts.count), isPaper = [Bool](repeating: false, count: parts.count)
        for i in 0..<count { let a = Int(parts.areas[i]); deepest[a] = max(deepest[a], deep[i]); isPaper[a] = wall[i] == 0 }
        let kept = deepest.indices.filter { isPaper[$0] && Double(deepest[$0]) / 3 >= narrow }.sorted { (deepest[$1], $0) < (deepest[$0], $1) }.prefix(mostAreas)
        if kept.isEmpty { throw Failure.noAreas }
        var name = [Int32](repeating: -1, count: parts.count)
        for (n, a) in kept.enumerated() { name[a] = Int32(n) }
        // They grow over the paper and then below the lines until they meet.
        var areas = [Int32](repeating: -1, count: count), queue = [Int32](repeating: 0, count: count), end = 0
        for i in 0..<count where name[Int(parts.areas[i])] >= 0 { areas[i] = name[Int(parts.areas[i])]; queue[end] = Int32(i); end += 1 }
        func beside(_ i: Int) -> [Int] { let x = i % width; return [x > 0 ? i - 1 : -1, x < width - 1 ? i + 1 : -1, i - width, i + width] }
        for over in [false, true] {
            var at = 0
            while at < end {
                let i = Int(queue[at])
                at += 1
                for j in beside(i) where j >= 0 && j < count && areas[j] < 0 && (over || ink[j] == 0) {
                    areas[j] = areas[i]
                    queue[end] = Int32(j)
                    end += 1
                    // A strip or speck of paper on the other side of a line belongs to one area as a whole.
                    guard over, ink[j] == 0 else { continue }
                    var k = end - 1
                    while k < end {
                        for q in beside(Int(queue[k])) where q >= 0 && q < count && areas[q] < 0 && ink[q] == 0 { areas[q] = areas[i]; queue[end] = Int32(q); end += 1 }
                        k += 1
                    }
                }
            }
        }
        func firmed(_ lines: [Outline]) -> [Outline] { lines.map { var line = $0; line.line = firm(line.line); return line } }
        let lines = firmed(outlines(areas, width, height, 0.8)), around = ColoringCore.rings(lines, kept.count), labels = places(areas, kept.count, width, height)
        let edges = firmed(outlines(ink, width, height, 0.8))
        let drawn = ColoringCore.rings(edges, 2)[1].map { ring in
            ring.enumerated().flatMap { i, n in
                let line = n < 0 ? edges[~n].line.reversed() : edges[n].line
                return i == 0 ? line : Array(line.dropFirst())
            }
        }.filter { $0.count > 3 }
        let drawing = try Drawing(level: 0, width: width * 4, height: height * 4, palette: [.white], lines: lines.map { stepwise($0.line) },
                                  areas: kept.indices.map { Drawing.Area(colour: 0, rings: around[$0], labels: labels[$0]) }, ink: drawn.map(stepwise))
        let w = width / 4, h = height / 4
        var small = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                var sum = 0.0
                for v in 0..<4 { for u in 0..<4 { sum += max(0, min(1, (Double(light[(4 * y + v) * width + 4 * x + u]) - 0.15) / 0.7)) } }
                for j in 0..<3 { small[(y * w + x) * 4 + j] = clamped(sum / 16 * 255) }
            }
        }
        return (drawing, Pixels(data: small, width: w, height: h))
    }
}
