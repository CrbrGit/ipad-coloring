import CoreGraphics

/// A colour as in the files: "#rrggbb", lower case.
public struct Colour: Hashable, Sendable {
    public let red, green, blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) { (self.red, self.green, self.blue) = (red, green, blue) }

    public init?(_ text: String) {
        let digits = Array(text.utf8)
        guard digits.count == 7, digits[0] == UInt8(ascii: "#") else { return nil }
        var value = 0
        for digit in digits[1...] {
            switch digit {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): value = value * 16 + Int(digit - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"): value = value * 16 + Int(digit - UInt8(ascii: "a")) + 10
            default: return nil
            }
        }
        self.init(red: UInt8(value >> 16), green: UInt8(value >> 8 & 255), blue: UInt8(value & 255))
    }

    /// From hue in degrees, saturation and lightness in percent, as on the web.
    public init(hue h: Double, saturation s: Double, lightness l: Double) {
        let a = s / 100 * min(l, 100 - l) / 100
        let part = { (n: Double) in
            let q = (n + h / 30).truncatingRemainder(dividingBy: 12)
            return UInt8((255 * (l / 100 - a * max(-1, min(q - 3, 9 - q, 1)))).rounded(.toNearestOrAwayFromZero))
        }
        self.init(red: part(0), green: part(8), blue: part(4))
    }

    public static let white = Colour(red: 255, green: 255, blue: 255)

    public var hex: String {
        let digits = Array("0123456789abcdef")
        return "#" + [red, green, blue].flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }
    }

    /// Whether dark writing is readable on it.
    public var isLight: Bool { Double(red) * 0.3 + Double(green) * 0.59 + Double(blue) * 0.11 > 150 }

    public var cgColor: CGColor { CGColor(srgbRed: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: 1) }

    /// For free colouring, besides the drawing's own colours: greys, and seven shades each of ten hues.
    public static let standard: [Colour] = {
        let greys = ["#ffffff", "#d9d9de", "#a3a3ab", "#6b6b73", "#3a3a40", "#17171a"].compactMap { Colour($0) }
        let shades: [(Double, Double)] = [(92, 88), (90, 76), (88, 64), (84, 52), (80, 41), (72, 30), (62, 20)]
        return greys + [0, 22, 40, 52, 95, 150, 185, 215, 265, 325].flatMap { hue in
            shades.map { Colour(hue: hue, saturation: $0.0, lightness: $0.1) }
        }
    }()
}

extension Colour: Codable {
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let colour = Colour(text) else { throw NotADrawing("colour") }
        self = colour
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}
