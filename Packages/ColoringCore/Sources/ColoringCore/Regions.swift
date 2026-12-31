import Foundation

// Areas of a picture, as one number per pixel. The second half of `site/js/treatment.js`.

/// Gives every pixel at a border the value most common around it, several times: outlines get rounder, crumbs vanish.
func rounded(_ map: [Int32], _ width: Int, _ height: Int, radius: Int, times: Int) -> [Int32] {
    var around: [(Int, Int)] = []
    for y in -radius...radius { for x in -radius...radius where x * x + y * y <= radius * radius + 1 { around.append((x, y)) } }
    var counts = [Int32](repeating: 0, count: Int(map.max() ?? 0) + 1), map = map
    for _ in 0..<times {
        var now = map
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x, own = map[i]
                guard (x > 0 && map[i - 1] != own) || (x < width - 1 && map[i + 1] != own) || (y > 0 && map[i - width] != own) || (y < height - 1 && map[i + width] != own) else { continue }
                var best = own, most: Int32 = 0
                for (u, v) in around {
                    let xx = x + u, yy = y + v
                    if xx < 0 || yy < 0 || xx >= width || yy >= height { continue }
                    let value = map[yy * width + xx], n = counts[Int(value)] + 1
                    counts[Int(value)] = n
                    if n > most || (n == most && value == own) { most = n; best = value }
                }
                for (u, v) in around {
                    let xx = x + u, yy = y + v
                    if xx >= 0, yy >= 0, xx < width, yy < height { counts[Int(map[yy * width + xx])] = 0 }
                }
                now[i] = best
            }
        }
        map = now
    }
    return map
}

/// Numbers the connected areas of equal value.
func connected(_ map: [Int32], _ width: Int, _ height: Int) -> (areas: [Int32], count: Int) {
    var areas = [Int32](repeating: -1, count: map.count), stack = [Int32](repeating: 0, count: map.count), count: Int32 = 0
    for start in map.indices where areas[start] < 0 {
        let value = map[start]
        var top = 1
        stack[0] = Int32(start)
        areas[start] = count
        while top > 0 {
            top -= 1
            let i = Int(stack[top]), x = i % width
            if x > 0, areas[i - 1] < 0, map[i - 1] == value { areas[i - 1] = count; stack[top] = Int32(i - 1); top += 1 }
            if x < width - 1, areas[i + 1] < 0, map[i + 1] == value { areas[i + 1] = count; stack[top] = Int32(i + 1); top += 1 }
            if i >= width, areas[i - width] < 0, map[i - width] == value { areas[i - width] = count; stack[top] = Int32(i - width); top += 1 }
            if i < map.count - width, areas[i + width] < 0, map[i + width] == value { areas[i + width] = count; stack[top] = Int32(i + width); top += 1 }
        }
        count += 1
    }
    return (areas, Int(count))
}

/// Distance of every pixel to the next other area or the edge of the picture, in thirds of a pixel.
func depths(_ areas: [Int32], _ width: Int, _ height: Int) -> [Int32] {
    var d = [Int32](repeating: 1 << 28, count: areas.count)
    for y in 0..<height {
        for x in 0..<width {
            let i = y * width + x, a = areas[i]
            if x == 0 || y == 0 || x == width - 1 || y == height - 1 || areas[i - 1] != a || areas[i + 1] != a || areas[i - width] != a || areas[i + width] != a {
                d[i] = 2
            } else {
                d[i] = min(d[i - 1] + 3, d[i - width] + 3, d[i - width - 1] + 4, d[i - width + 1] + 4)
            }
        }
    }
    for y in stride(from: height - 2, to: 0, by: -1) {
        for x in stride(from: width - 2, to: 0, by: -1) {
            let i = y * width + x
            d[i] = min(min(d[i], d[i + 1] + 3), d[i + width] + 3, d[i + width + 1] + 4, d[i + width - 1] + 4)
        }
    }
    return d
}

/// The neighbours of an area and how long the common border is, in the order in which they were added, like a JavaScript `Map`.
private struct Neighbours {
    private(set) var entries: [(area: Int32, length: Int32)] = []
    private var gone = 0
    private var places: [Int32: Int]?

    private func place(_ area: Int32) -> Int? {
        if let places { return places[area] }
        return entries.firstIndex { $0.area == area }
    }
    mutating func add(_ area: Int32, _ length: Int32) {
        if let i = place(area) { entries[i].length += length; return }
        entries.append((area, length))
        if places != nil { places![area] = entries.count - 1 } else if entries.count > 24 { index() }
    }
    mutating func remove(_ area: Int32) {
        guard let i = place(area) else { return }
        // Left as a gap, since moving the others takes long in a large area.
        entries[i].area = -1
        entries[i].length = 0
        places?[area] = nil
        gone += 1
        if gone > 12, gone * 2 > entries.count {
            entries.removeAll { $0.area < 0 }
            gone = 0
            if places != nil { index() }
        }
    }
    private mutating func index() {
        var places: [Int32: Int] = [:]
        for (i, entry) in entries.enumerated() where entry.area >= 0 { places[entry.area] = i }
        self.places = places
    }
    mutating func clear() { self = Neighbours() }
}

private struct Heap {
    struct Item { var key: Double, a: Int, best: Int, version: Int, small: Bool }
    private var h: [Item] = []
    mutating func push(_ item: Item) {
        h.append(item)
        var i = h.count - 1
        while i > 0 {
            let up = (i - 1) >> 1
            if h[up].key <= item.key { break }
            h[i] = h[up]
            i = up
        }
        h[i] = item
    }
    mutating func pop() -> Item? {
        guard let first = h.first else { return nil }
        let last = h.removeLast()
        if !h.isEmpty {
            var i = 0
            while true {
                var down = 2 * i + 1
                if down >= h.count { break }
                if down + 1 < h.count, h[down + 1].key < h[down].key { down += 1 }
                if h[down].key >= last.key { break }
                h[i] = h[down]
                i = down
            }
            h[i] = last
        }
        return first
    }
}

/// Joins areas with their most similar neighbour: all that are too small, then the least important ones until few enough are left.
func joined(_ start: (areas: [Int32], count: Int), _ lab: Lab, _ width: Int, most: Int, radius usual: Double, similar: Double)
    -> (areas: [Int32], colours: [LabColour], sizes: [Double]) {
    let (areas, count) = start
    var size = [Double](repeating: 0, count: count), colour = [LabColour](repeating: .zero, count: count), next = [Neighbours](repeating: Neighbours(), count: count)
    for i in areas.indices { let a = Int(areas[i]); size[a] += 1; colour[a] += lab[i] }
    for a in 0..<count { colour[a] /= size[a] }
    func touch(_ a: Int32, _ b: Int32) { if a != b { next[Int(a)].add(b, 1); next[Int(b)].add(a, 1) } }
    for i in areas.indices {
        if (i + 1) % width != 0 { touch(areas[i], areas[i + 1]) }
        if i + width < areas.count { touch(areas[i], areas[i + width]) }
    }

    // How wide each area is at its widest place, before anything is joined. Joining only makes it wider.
    var deepest = [Double](repeating: 0, count: count)
    let d = depths(areas, width, areas.count / width)
    for i in areas.indices where Double(d[i]) > deepest[Int(areas[i])] { deepest[Int(areas[i])] = Double(d[i]) }
    var parent = Array(0..<count), version = [Int](repeating: 0, count: count), gone = [Bool](repeating: false, count: count), heap = Heap()
    func rate(_ a: Int) {
        var border = 0.0, best = -1, distance = Double.infinity
        for entry in next[a].entries { border += Double(entry.length) }
        for (b, n) in next[a].entries where b >= 0 {
            let e = apart(colour[a], colour[Int(b)]).squareRoot() - 0.15 * min(40, 100 * Double(n) / border)
            if e < distance { distance = e; best = Int(b) }
        }
        if best < 0 { return }
        // What stands out, like an eye, may be smaller than a faint shade.
        let seen = apart(colour[a], colour[best]).squareRoot(), radius = usual * max(0.8, min(1.5, 1.75 - seen / 20)), smallest = (2 * radius) * (2 * radius) * 1.3
        let small = size[a] < smallest || (deepest[a] / 3 < radius && size[a] / border < radius * 0.8)
        let key = small ? size[a] * 1e-7 : 1 + (seen + 4) * min(size[a], size[best]).squareRoot()
        heap.push(.init(key: key, a: a, best: best, version: version[a], small: small))
    }
    for a in 0..<count { rate(a) }
    var left = count
    while let item = heap.pop() {
        let a = item.a, best = item.best
        if gone[a] || item.version != version[a] { continue }
        if gone[best] { version[a] += 1; rate(a); continue }
        if !item.small, left <= most, apart(colour[a], colour[best]) > similar { continue }
        let (from, to) = size[a] > size[best] ? (best, a) : (a, best), sum = size[from] + size[to]
        colour[to] = (colour[from] * size[from] + colour[to] * size[to]) / sum
        size[to] = sum
        deepest[to] = max(deepest[to], deepest[from])
        let entries = next[from].entries
        next[from].clear()
        for (b, n) in entries where b >= 0 {
            next[Int(b)].remove(Int32(from))
            if Int(b) != to { next[to].add(b, n); next[Int(b)].add(Int32(to), n) }
        }
        gone[from] = true
        parent[from] = to
        left -= 1
        version[to] += 1
        rate(to)
    }
    var names = [Int32](repeating: -1, count: count), roots: [Int] = []
    let result = areas.map { area -> Int32 in
        var r = Int(area)
        while parent[r] != r { r = parent[r] }
        if names[r] < 0 { names[r] = Int32(roots.count); roots.append(r) }
        return names[r]
    }
    return (result, roots.map { colour[$0] }, roots.map { size[$0] })
}

struct Point: Equatable { var x, y: Double }
/// A line between two areas, -1 for outside. `start` and `end` name its ends.
struct Outline { let left: Int, right: Int, start: Int, end: Int; var line: [Point] }

/// The outlines as lines shared by two areas each, so that neighbours always fit together exactly.
func outlines(_ areas: [Int32], _ width: Int, _ height: Int, _ soft: Double) -> [Outline] {
    let W = width + 1
    func at(_ x: Int, _ y: Int) -> Int { x < 0 || y < 0 || x >= width || y >= height ? -1 : Int(areas[y * width + x]) }
    // From each corner of a pixel, bits for the directions in which a border runs: right 1, down 2, left 4, up 8.
    var ways = [UInt8](repeating: 0, count: W * (height + 1))
    for y in 0...height {
        for x in 0...width {
            let i = y * W + x
            if x < width, at(x, y - 1) != at(x, y) { ways[i] |= 1; ways[i + 1] |= 4 }
            if y < height, at(x - 1, y) != at(x, y) { ways[i] |= 2; ways[i + W] |= 8 }
        }
    }
    func step(_ way: UInt8) -> Int { way == 1 ? 1 : way == 2 ? W : way == 4 ? -1 : -W }
    func back(_ way: UInt8) -> UInt8 { way < 4 ? way << 2 : way >> 2 }
    func isNode(_ i: Int) -> Bool {
        let x = i % W, y = i / W
        return (x == 0 || x == width) && (y == 0 || y == height) || ways[i].nonzeroBitCount != 2
    }
    var used = [UInt8](repeating: 0, count: ways.count), lines: [(left: Int, right: Int, points: [Int])] = []
    func follow(_ start: Int, _ first: UInt8) {
        var points = [start], i = start, way = first
        let x = start % W, y = start / W
        // Left and right of the first step.
        let (left, right) = way == 1 ? (at(x, y - 1), at(x, y)) : way == 4 ? (at(x - 1, y), at(x - 1, y - 1)) : way == 2 ? (at(x, y), at(x - 1, y)) : (at(x - 1, y - 1), at(x, y - 1))
        while true {
            used[i] |= way
            i += step(way)
            used[i] |= back(way)
            points.append(i)
            if i == start || isNode(i) { break }
            way = ways[i] & ~back(way)
        }
        lines.append((left, right, points))
    }
    for i in ways.indices where ways[i] != 0 && isNode(i) {
        for way: UInt8 in [1, 2, 4, 8] where ways[i] & way != 0 && used[i] & way == 0 { follow(i, way) }
    }
    for i in ways.indices where ways[i] != 0 && used[i] == 0 { follow(i, ways[i] & (0 &- ways[i])) }
    return lines.map { left, right, points in
        var line = points.map { Point(x: Double($0 % W), y: Double($0 / W)) }
        if left < 0 || right < 0 { line = [line[0], line[line.count - 1]] } else { line = simplified(softened(line, soft, fixed: isNode(points[0])), 0.3) }
        return Outline(left: left, right: right, start: points[0], end: points[points.count - 1],
                       line: line.map { Point(x: roundUp($0.x * Treatment.units), y: roundUp($0.y * Treatment.units)) })
    }
}

/// Takes the steps of the pixels out of a line. Its ends stay, except in a closed one that touches no other line.
private func softened(_ line: [Point], _ sigma: Double, fixed: Bool) -> [Point] {
    let n = line.count - 1, closed = !fixed && line[0] == line[n], reach = Int((sigma * 2.5).rounded(.up))
    if n < 2 { return line }
    return (0...n).map { i in
        let span = closed ? min(reach, n >> 1) : min(reach, i, n - i)
        var x = 0.0, y = 0.0, sum = 0.0
        for j in -span...span {
            let p = line[closed ? (i + j + n) % n : i + j], w = exp(Double(-j * j) / (2 * sigma * sigma))
            x += p.x * w
            y += p.y * w
            sum += w
        }
        return Point(x: x / sum, y: y / sum)
    }
}

/// Leaves out points that hardly matter (Douglas and Peucker).
private func simplified(_ line: [Point], _ tolerance: Double) -> [Point] {
    let n = line.count - 1
    var keep = [Bool](repeating: false, count: line.count), parts: [(Int, Int)] = []
    keep[0] = true
    keep[n] = true
    if line[0] == line[n], n > 3 {
        let a = Int(roundUp(Double(n) / 3)), b = Int(roundUp(Double(2 * n) / 3))
        keep[a] = true
        keep[b] = true
        parts = [(0, a), (a, b), (b, n)]
    } else { parts = [(0, n)] }
    while let (from, to) = parts.popLast() {
        let x0 = line[from].x, y0 = line[from].y, dx = line[to].x - x0, dy = line[to].y - y0, length = hypotenuse(dx, dy)
        var most = tolerance, at = -1, i = from + 1
        while i < to {
            let px = line[i].x - x0, py = line[i].y - y0, d = length < 1e-6 ? hypotenuse(px, py) : abs(px * dy - py * dx) / length
            if d > most { most = d; at = i }
            i += 1
        }
        if at > 0 { keep[at] = true; parts += [(from, at), (at, to)] }
    }
    return zip(line, keep).filter(\.1).map(\.0)
}

/// A line as its first point and then the steps to the next ones.
func stepwise(_ line: [Point]) -> [Int] {
    line.indices.flatMap { i in i == 0 ? [Int(line[0].x), Int(line[0].y)] : [Int(line[i].x - line[i - 1].x), Int(line[i].y - line[i - 1].y)] }
}

/// For each area the closed lines around it, as numbers of `lines`; ~n is line n backwards. The area is always on the right.
func rings(_ lines: [Outline], _ count: Int) -> [[[Int]]] {
    var mine = [[(n: Int, start: Int, end: Int)]](repeating: [], count: count)
    for (n, line) in lines.enumerated() {
        if line.right >= 0 { mine[line.right].append((n, line.start, line.end)) }
        if line.left >= 0 { mine[line.left].append((~n, line.end, line.start)) }
    }
    return mine.map { parts in
        var from: [Int: [Int]] = [:], used = [Bool](repeating: false, count: parts.count), result: [[Int]] = []
        for (i, part) in parts.enumerated() { from[part.start, default: []].append(i) }
        for first in parts.indices where !used[first] {
            var ring: [Int] = [], p: Int? = first
            while let i = p, !used[i] {
                used[i] = true
                ring.append(parts[i].n)
                p = from[parts[i].end]?.first { !used[$0] }
            }
            result.append(ring)
        }
        return result
    }
}

/// Where each area's number goes: its widest place, in a large winding area also others far from it. As x, y, room in units.
func places(_ areas: [Int32], _ count: Int, _ width: Int, _ height: Int) -> [[Int]] {
    let d = depths(areas, width, height)
    var ridges = [[Int]](repeating: [], count: count)
    // Only where no neighbour is further inside.
    for y in 0..<height {
        for x in 0..<width {
            let i = y * width + x
            if (x > 0 && d[i - 1] > d[i]) || (x < width - 1 && d[i + 1] > d[i]) || (y > 0 && d[i - width] > d[i]) || (y < height - 1 && d[i + width] > d[i]) { continue }
            ridges[Int(areas[i])].append(i)
        }
    }
    return ridges.map { ridge in
        let ridge = ridge.sorted { (d[$1], $0) < (d[$0], $1) }
        var found: [(x: Double, y: Double, r: Double)] = []
        for i in ridge {
            let deep = Double(d[i])
            if found.count == 4 || deep < Double(d[ridge[0]]) * 0.5 || (!found.isEmpty && deep < 24) { break }
            let x = Double(i % width), y = Double(i / width)
            if found.allSatisfy({ hypotenuse($0.x - x, $0.y - y) > 230 }) { found.append((x, y, deep / 3)) }
        }
        let u = Treatment.units
        return found.flatMap { [Int(roundUp(($0.x + 0.5) * u)), Int(roundUp(($0.y + 0.5) * u)), Int(max(1, roundUp($0.r * u)))] }
    }
}
