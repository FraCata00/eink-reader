import CoreGraphics

/// The panel's size and layout in panel pixels for a given window.
public struct PageGeometry: Sendable, Equatable, Hashable {
    public let panelWidth: Int
    public let panelHeight: Int
    public let contentRect: CGRect
    public let statusRect: CGRect
    public let panelPixelsPerPoint: CGFloat

    /// Height of the status band, in points.
    public static let statusBandPoints: CGFloat = 28

    /// `maxContentWidth`, in points, keeps lines to a readable length on wide
    /// windows: a real e-reader is narrow, and a 3440-pixel line is not a page.
    public init(viewSize: CGSize, backingScale: CGFloat, pixelScale: Int, margin: Double, maxContentWidth: Double? = nil) {
        let ppp = backingScale / CGFloat(max(pixelScale, 1))
        panelPixelsPerPoint = ppp
        panelWidth = max(1, Int((viewSize.width * ppp).rounded(.down)))
        panelHeight = max(1, Int((viewSize.height * ppp).rounded(.down)))
        let band = (Self.statusBandPoints * ppp).rounded()
        let inset = (CGFloat(margin) * ppp).rounded()
        let width = CGFloat(panelWidth)
        let height = CGFloat(panelHeight)
        statusRect = CGRect(x: 0, y: height - band, width: width, height: band)
        var contentWidth = max(1, width - 2 * inset)
        if let maxContentWidth {
            contentWidth = min(contentWidth, (CGFloat(maxContentWidth) * ppp).rounded())
        }
        contentRect = CGRect(
            x: ((width - contentWidth) / 2).rounded(.down), y: inset,
            width: contentWidth,
            height: max(1, height - inset - band))
    }

    public static func == (lhs: PageGeometry, rhs: PageGeometry) -> Bool {
        lhs.panelWidth == rhs.panelWidth && lhs.panelHeight == rhs.panelHeight
            && lhs.contentRect == rhs.contentRect && lhs.panelPixelsPerPoint == rhs.panelPixelsPerPoint
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(panelWidth)
        hasher.combine(panelHeight)
        hasher.combine(contentRect.width)
        hasher.combine(contentRect.height)
        hasher.combine(panelPixelsPerPoint)
    }
}
