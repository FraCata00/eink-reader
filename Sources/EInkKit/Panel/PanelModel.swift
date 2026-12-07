/// A CPU implementation of the whole panel: the reference the GPU renderer is
/// tested against, and the readable statement of what a refresh does.
public struct PanelModel: Sendable {
    public let width: Int
    public let height: Int
    public var parameters: PanelParameters
    public private(set) var target: [Float]
    public private(set) var residue: [Float]

    /// The panel starts as blank paper.
    public init(width: Int, height: Int, parameters: PanelParameters) {
        self.width = width
        self.height = height
        self.parameters = parameters
        target = [Float](repeating: 1, count: width * height)
        residue = [Float](repeating: 0, count: width * height)
    }

    /// Shows `page` and returns the tones of every frame of `kind`.
    public mutating func refresh(to page: GrayImage, kind: RefreshKind) -> [[Float]] {
        precondition(page.width == width && page.height == height, "page size must match the panel")
        let newTarget = page.pixels.map { Float($0) / 255 }
        var newResidue = [Float](repeating: 0, count: newTarget.count)
        var changed = [Bool](repeating: true, count: newTarget.count)
        for i in newTarget.indices {
            changed[i] = PanelMath.isChanged(previousTarget: target[i], newTarget: newTarget[i])
            if kind == .partial {
                newResidue[i] = PanelMath.residueAfterPartial(
                    residue: residue[i], previousTarget: target[i], newTarget: newTarget[i], parameters: parameters)
            }
        }
        let frames = kind.frames.map { step in
            newTarget.indices.map { i in
                PanelMath.frameValue(
                    step.frame,
                    previousShown: PanelMath.shown(target: target[i], residue: residue[i]),
                    target: newTarget[i],
                    newResidue: newResidue[i],
                    changed: changed[i])
            }
        }
        target = newTarget
        residue = newResidue
        return frames
    }
}
