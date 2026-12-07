public struct RGB: Codable, Sendable, Equatable {
    public var r: Float
    public var g: Float
    public var b: Float

    public init(r: Float, g: Float, b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }
}

/// Everything that makes the simulated panel look the way it does.
public struct PanelParameters: Codable, Sendable, Equatable {
    public var grayLevels: GrayLevels
    /// Device pixels per panel pixel along each axis: 1 or 2.
    public var pixelScale: Int
    /// How much of the previous page a driven pixel keeps, per partial refresh.
    public var ghostStrength: Float
    /// How much of an existing ghost survives when the pixel is driven again.
    public var ghostDecay: Float
    /// The largest ghost a pixel can carry, either way.
    public var ghostCap: Float
    /// Partial refreshes between two full ones.
    public var fullRefreshInterval: Int
    /// 0 is neutral paper, 1 is warm paper.
    public var paperTone: Float
    /// Amplitude of the static grain, 0…1 of the tone range.
    public var grain: Float

    public init(
        grayLevels: GrayLevels, pixelScale: Int, ghostStrength: Float, ghostDecay: Float,
        ghostCap: Float, fullRefreshInterval: Int, paperTone: Float, grain: Float
    ) {
        self.grayLevels = grayLevels
        self.pixelScale = pixelScale
        self.ghostStrength = ghostStrength
        self.ghostDecay = ghostDecay
        self.ghostCap = ghostCap
        self.fullRefreshInterval = fullRefreshInterval
        self.paperTone = paperTone
        self.grain = grain
    }

    /// A 16-gray panel at full resolution: crisp text, grain in images.
    public static let faithful = PanelParameters(
        grayLevels: .sixteen, pixelScale: 1, ghostStrength: 0.06, ghostDecay: 0.85,
        ghostCap: 0.12, fullRefreshInterval: 6, paperTone: 0.6, grain: 0.025)

    /// Four grays on coarse pixels, so the dithering shows everywhere.
    public static let pronounced = PanelParameters(
        grayLevels: .four, pixelScale: 2, ghostStrength: 0.10, ghostDecay: 0.90,
        ghostCap: 0.20, fullRefreshInterval: 6, paperTone: 0.6, grain: 0.045)

    public static let pronouncedOneBit: PanelParameters = {
        var parameters = PanelParameters.pronounced
        parameters.grayLevels = .two
        return parameters
    }()

    private static let neutralPaper = RGB(r: 0.93, g: 0.93, b: 0.92)
    private static let warmPaper = RGB(r: 0.94, g: 0.91, b: 0.84)

    public var paperColor: RGB {
        // Written as a weighted sum rather than a + (b − a)·t so both ends of the
        // slider land exactly on the reference colours.
        let t = paperTone
        let a = Self.neutralPaper
        let b = Self.warmPaper
        return RGB(r: a.r * (1 - t) + b.r * t, g: a.g * (1 - t) + b.g * t, b: a.b * (1 - t) + b.b * t)
    }

    /// Never pure black: e-ink pigment reflects some light.
    public var inkColor: RGB { RGB(r: 0.15, g: 0.15, b: 0.16) }
}
