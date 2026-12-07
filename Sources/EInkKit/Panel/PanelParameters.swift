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
    /// Inverted panel, as in the dark mode of real e-readers: tone 0 shows as
    /// light ink, tone 1 as near-black paper. Comes from the appearance setting
    /// and is never saved with a custom panel.
    public var isDark = false

    private enum CodingKeys: String, CodingKey {
        case grayLevels, pixelScale, ghostStrength, ghostDecay, ghostCap, fullRefreshInterval, paperTone, grain
    }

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

    private static let lightInk = RGB(r: 0.15, g: 0.15, b: 0.16)
    private static let darkPaper = RGB(r: 0.09, g: 0.09, b: 0.10)
    private static let neutralDarkInk = RGB(r: 0.80, g: 0.80, b: 0.79)
    private static let warmDarkInk = RGB(r: 0.83, g: 0.79, b: 0.70)

    /// The colour of tone 1. In light mode the tone slider warms it; in dark
    /// mode it is a fixed near-black, since a dimmed panel is never fully black.
    public var paperColor: RGB {
        isDark ? Self.darkPaper : Self.blend(Self.neutralPaper, Self.warmPaper, paperTone)
    }

    /// The colour of tone 0. In light mode never pure black: e-ink pigment
    /// reflects some light. In dark mode the tone slider warms the text instead
    /// of the paper, like the warm front light of an e-reader.
    public var inkColor: RGB {
        isDark ? Self.blend(Self.neutralDarkInk, Self.warmDarkInk, paperTone) : Self.lightInk
    }

    /// Written as a weighted sum rather than a + (b − a)·t so both ends of the
    /// slider land exactly on the reference colours.
    private static func blend(_ a: RGB, _ b: RGB, _ t: Float) -> RGB {
        RGB(r: a.r * (1 - t) + b.r * t, g: a.g * (1 - t) + b.g * t, b: a.b * (1 - t) + b.b * t)
    }
}
