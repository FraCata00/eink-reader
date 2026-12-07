public struct Typography: Codable, Sendable, Equatable, Hashable {
    public var fontFamily: String = "Iowan Old Style"
    /// Points; in the web view one CSS pixel is one point.
    public var fontSize: Double = 19
    /// Multiple of the font size.
    public var lineHeight: Double = 1.5
    /// Points, on every side of the text.
    public var margin: Double = 48

    public init(fontFamily: String = "Iowan Old Style", fontSize: Double = 19, lineHeight: Double = 1.5, margin: Double = 48) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.margin = margin
    }

    /// Families that ship with macOS, so nothing has to be bundled.
    public static let fontFamilies = ["Iowan Old Style", "New York", "Georgia", "Palatino", "Charter", "Avenir Next", "Helvetica Neue"]
    public static let fontSizeRange: ClosedRange<Double> = 12...32
    public static let lineHeightRange: ClosedRange<Double> = 1.2...2.0
    public static let marginRange: ClosedRange<Double> = 16...96

    public func clamped() -> Typography {
        func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        return Typography(
            fontFamily: fontFamily,
            fontSize: clamp(fontSize, Self.fontSizeRange),
            lineHeight: clamp(lineHeight, Self.lineHeightRange),
            margin: clamp(margin, Self.marginRange))
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Typography()
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? d.fontFamily
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight) ?? d.lineHeight
        margin = try c.decodeIfPresent(Double.self, forKey: .margin) ?? d.margin
    }
}
