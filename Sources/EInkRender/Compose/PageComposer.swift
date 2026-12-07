import CoreGraphics
import EInkKit

/// Builds the full panel image for one page: content, status line, overlays.
public enum PageComposer {
    static let statusGray: CGFloat = 0x40 / 255

    public static func compose(content: CGImage?, geometry: PageGeometry, status: StatusInfo?, overlay: OverlayContent?) -> GrayImage {
        let canvas = GrayCanvas(width: geometry.panelWidth, height: geometry.panelHeight)
        let ppp = geometry.panelPixelsPerPoint
        if let content { canvas.draw(content, fittedIn: geometry.contentRect) }
        if let status { drawStatus(status, on: canvas, geometry: geometry) }
        switch overlay {
        case .controls(let title)?:
            drawControls(title: title, on: canvas, geometry: geometry)
        case .contents(let entries, let page, let selected, let current)?:
            drawContents(entries, page: page, selected: selected, current: current, on: canvas, geometry: geometry)
        case .message(let title, let detail)?:
            canvas.fill(CGRect(x: 0, y: 0, width: geometry.panelWidth, height: geometry.panelHeight), gray: 1)
            let middle = CGFloat(geometry.panelHeight) * 0.45
            let width = CGFloat(geometry.panelWidth)
            canvas.text(title, font: Fonts.serif(22 * ppp, weight: .semibold), gray: 0, in: CGRect(x: 0, y: middle - 30 * ppp, width: width, height: 30 * ppp), alignment: .center, maxWidth: width * 0.8)
            canvas.text(detail, font: Fonts.serif(15 * ppp), gray: statusGray, in: CGRect(x: 0, y: middle + 6 * ppp, width: width, height: 24 * ppp), alignment: .center, maxWidth: width * 0.8)
        case nil:
            break
        }
        return canvas.image()
    }

    private static func drawStatus(_ status: StatusInfo, on canvas: GrayCanvas, geometry: PageGeometry) {
        let font = Fonts.serif(11 * geometry.panelPixelsPerPoint)
        let band = geometry.statusRect
        let content = geometry.contentRect
        let row = CGRect(x: content.minX, y: band.minY, width: content.width, height: band.height)
        if let chapter = status.chapterTitle {
            canvas.text(chapter, font: font, gray: statusGray, in: row, alignment: .left, maxWidth: row.width * 0.6)
        }
        canvas.text(StatusLine.trailing(status), font: font, gray: statusGray, in: row, alignment: .right)
    }

    private static let controlLabels: [ControlAction: String] = [
        .library: "Library", .contents: "Contents", .fullRefresh: "Refresh", .settings: "Settings",
    ]

    private static func drawControls(title: String, on canvas: GrayCanvas, geometry: PageGeometry) {
        let ppp = geometry.panelPixelsPerPoint
        let layout = ControlsLayout(geometry: geometry)
        let rule = max(2, (1 * ppp).rounded())
        // The book title sits on a strip under the buttons, so the bar itself is
        // nothing but targets.
        let strip = CGRect(x: 0, y: layout.barRect.maxY, width: layout.barRect.width, height: (26 * ppp).rounded())
        canvas.fill(layout.barRect.union(strip), gray: 1)
        canvas.fill(CGRect(x: 0, y: layout.barRect.maxY - rule, width: layout.barRect.width, height: rule), gray: 0)
        canvas.fill(CGRect(x: 0, y: strip.maxY - rule / 2, width: strip.width, height: rule / 2), gray: 0.5)
        let font = Fonts.serif(15 * ppp, weight: .medium)
        for (index, button) in layout.buttons.enumerated() {
            canvas.text(controlLabels[button.action] ?? "", font: font, gray: 0, in: button.rect, alignment: .center)
            if index > 0 {
                canvas.fill(CGRect(x: button.rect.minX, y: button.rect.minY + button.rect.height * 0.25, width: max(1, ppp.rounded()), height: button.rect.height * 0.5), gray: 0.5)
            }
        }
        canvas.text(title, font: Fonts.serif(12 * ppp), gray: statusGray, in: strip, alignment: .center, maxWidth: strip.width * 0.8)
    }

    private static func drawContents(
        _ entries: [FlatTOCEntry], page: Int, selected: Int?, current: Int?, on canvas: GrayCanvas, geometry: PageGeometry
    ) {
        let ppp = geometry.panelPixelsPerPoint
        let layout = ContentsLayout(geometry: geometry, entryCount: entries.count)
        canvas.fill(CGRect(x: 0, y: 0, width: geometry.panelWidth, height: geometry.panelHeight), gray: 1)
        let content = geometry.contentRect
        let header = CGRect(x: content.minX, y: content.minY, width: content.width, height: layout.rowsOrigin.y - content.minY)
        canvas.text("Contents", font: Fonts.serif(22 * ppp, weight: .semibold), gray: 0, in: header)
        if layout.pageCount > 1 {
            canvas.text("\(page + 1) / \(layout.pageCount)", font: Fonts.serif(11 * ppp), gray: statusGray, in: header, alignment: .right)
        }
        canvas.fill(CGRect(x: content.minX, y: layout.rowsOrigin.y - max(1, ppp.rounded()) - 4 * ppp, width: content.width, height: max(1, ppp.rounded())), gray: 0)

        guard !entries.isEmpty else {
            canvas.text("This book has no table of contents.", font: Fonts.serif(15 * ppp), gray: statusGray, in: CGRect(x: content.minX, y: layout.rowsOrigin.y, width: content.width, height: layout.rowHeight), alignment: .center)
            return
        }
        let font = Fonts.serif(15 * ppp)
        let padding = 12 * ppp
        for index in layout.rows(onPage: page) {
            let entry = entries[index]
            let row = layout.rowRect(index)
            let isSelected = index == selected
            if isSelected { canvas.fill(row, gray: 0) }
            let indent = padding + CGFloat(entry.depth) * 24 * ppp
            let marker = index == current ? "▸ " : ""
            let textRect = CGRect(x: row.minX + indent, y: row.minY, width: row.width - indent - padding, height: row.height)
            canvas.text(marker + entry.title, font: font, gray: isSelected ? 1 : 0, in: textRect)
        }
    }
}
