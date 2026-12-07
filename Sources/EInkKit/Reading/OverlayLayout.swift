import CoreGraphics

public enum ControlAction: Sendable, CaseIterable, Equatable {
    case library
    case contents
    case fullRefresh
    case settings
}

/// The control bar across the top of the panel.
public struct ControlsLayout: Sendable {
    public static let barPoints: CGFloat = 44

    public let barRect: CGRect
    public let buttons: [(action: ControlAction, rect: CGRect)]

    public init(geometry: PageGeometry) {
        let height = (Self.barPoints * geometry.panelPixelsPerPoint).rounded()
        let width = CGFloat(geometry.panelWidth)
        barRect = CGRect(x: 0, y: 0, width: width, height: height)
        let actions = ControlAction.allCases
        let buttonWidth = width / CGFloat(actions.count)
        buttons = actions.enumerated().map { index, action in
            (action, CGRect(x: CGFloat(index) * buttonWidth, y: 0, width: buttonWidth, height: height))
        }
    }

    public func action(at point: CGPoint) -> ControlAction? {
        buttons.first { $0.rect.contains(point) }?.action
    }
}

/// The contents sheet: a header, then pages of fixed-height rows. It pages
/// instead of scrolling, as an e-reader's menus do.
public struct ContentsLayout: Sendable {
    public static let headerPoints: CGFloat = 56
    public static let rowPoints: CGFloat = 30

    public let entryCount: Int
    public let rowHeight: CGFloat
    public let rowsPerPage: Int
    /// Where the first row starts.
    public let rowsOrigin: CGPoint
    public let rowWidth: CGFloat

    public init(geometry: PageGeometry, entryCount: Int) {
        let ppp = geometry.panelPixelsPerPoint
        self.entryCount = entryCount
        rowHeight = (Self.rowPoints * ppp).rounded()
        let header = (Self.headerPoints * ppp).rounded()
        let content = geometry.contentRect
        rowsOrigin = CGPoint(x: content.minX, y: content.minY + header)
        rowWidth = content.width
        rowsPerPage = max(1, Int(((content.height - header) / rowHeight).rounded(.down)))
    }

    public var pageCount: Int { max(1, (entryCount + rowsPerPage - 1) / rowsPerPage) }

    public func rows(onPage page: Int) -> Range<Int> {
        let start = min(page * rowsPerPage, entryCount)
        return start..<min(start + rowsPerPage, entryCount)
    }

    public func rowRect(_ index: Int) -> CGRect {
        let row = index % rowsPerPage
        return CGRect(x: rowsOrigin.x, y: rowsOrigin.y + CGFloat(row) * rowHeight, width: rowWidth, height: rowHeight)
    }

    public func entryIndex(at point: CGPoint, page: Int) -> Int? {
        guard point.y >= rowsOrigin.y, point.x >= rowsOrigin.x, point.x < rowsOrigin.x + rowWidth else { return nil }
        let row = Int(((point.y - rowsOrigin.y) / rowHeight).rounded(.down))
        guard row < rowsPerPage else { return nil }
        let index = page * rowsPerPage + row
        return rows(onPage: page).contains(index) ? index : nil
    }

    public func page(containing index: Int) -> Int {
        max(0, index) / rowsPerPage
    }
}
