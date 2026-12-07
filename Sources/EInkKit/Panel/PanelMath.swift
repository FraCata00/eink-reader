/// The per-pixel formulas of the panel, on tones in 0…1.
///
/// This is the single definition: the Metal shader in `EInkRender` mirrors it
/// line by line, and `PanelRendererTests` checks that the two agree.
public enum PanelMath {
    /// Half an 8-bit step: anything smaller is the same tone.
    public static let changeThreshold: Float = 1.0 / 512.0

    public static func isChanged(previousTarget: Float, newTarget: Float) -> Bool {
        abs(previousTarget - newTarget) > changeThreshold
    }

    /// The ghost a pixel carries after a partial refresh. A pixel the refresh does
    /// not drive keeps its ghost untouched, as on a real panel.
    public static func residueAfterPartial(
        residue: Float, previousTarget: Float, newTarget: Float, parameters: PanelParameters
    ) -> Float {
        guard isChanged(previousTarget: previousTarget, newTarget: newTarget) else { return residue }
        let next = parameters.ghostDecay * residue + parameters.ghostStrength * (previousTarget - newTarget)
        return min(max(next, -parameters.ghostCap), parameters.ghostCap)
    }

    public static func shown(target: Float, residue: Float) -> Float {
        min(max(target + residue, 0), 1)
    }

    public static func frameValue(
        _ frame: RefreshFrame, previousShown: Float, target: Float, newResidue: Float, changed: Bool
    ) -> Float {
        switch frame {
        case .flickerInverse:
            changed ? mix(previousShown, 1 - target, 0.5) : previousShown
        case .approach:
            changed ? mix(previousShown, target, 0.6) : previousShown
        case .settled:
            shown(target: target, residue: newResidue)
        case .solidBlack:
            0
        case .solidWhite:
            1
        }
    }

    /// The colour of a tone on paper, with `noise` (0…1) from the grain texture.
    public static func colour(value: Float, noise: Float, parameters: PanelParameters) -> RGB {
        let ink = parameters.inkColor
        let paper = parameters.paperColor
        let grain = parameters.grain * (noise - 0.5)
        func channel(_ i: Float, _ p: Float) -> Float { min(max(mix(i, p, value) + grain, 0), 1) }
        return RGB(r: channel(ink.r, paper.r), g: channel(ink.g, paper.g), b: channel(ink.b, paper.b))
    }

    /// `a·(1 − t) + b·t`, the same form as Metal's `mix`, exact at both ends.
    @inline(__always)
    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a * (1 - t) + b * t }
}
