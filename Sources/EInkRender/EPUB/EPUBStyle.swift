import CoreGraphics
import EInkKit

/// The stylesheet that turns a chapter into pages and applies the reader's
/// typography over the publisher's.
enum EPUBStyle {
    private static let sansFamilies: Set<String> = ["Avenir Next", "Helvetica Neue"]

    /// "New York" is not exposed to CSS by name; WebKit reaches it as `ui-serif`.
    static func cssFontFamily(_ family: String) -> String {
        if family == "New York" { return "ui-serif, serif" }
        let fallback = sansFamilies.contains(family) ? "sans-serif" : "serif"
        return "\"\(family)\", \(fallback)"
    }

    /// "21", not "21.0": CSS accepts both, but readable output is easier to debug.
    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    static func css(pageSize: CGSize, typography: Typography) -> String {
        let width = Int(pageSize.width.rounded(.down))
        let height = Int(pageSize.height.rounded(.down))
        let t = typography.clamped()
        return """
        html {
          height: \(height)px !important; width: \(width)px !important;
          margin: 0 !important; padding: 0 !important;
          column-width: \(width)px !important; column-gap: 0 !important; column-fill: auto !important;
          overflow: hidden !important;
          -webkit-text-size-adjust: none !important;
        }
        body { margin: 0 !important; padding: 0 !important; font-size: \(number(t.fontSize))px !important; }
        body, body * { font-family: \(cssFontFamily(t.fontFamily)) !important; line-height: \(number(t.lineHeight)) !important; }
        pre, code, kbd, samp, pre *, code * { font-family: ui-monospace, Menlo, monospace !important; }
        * { color: #000 !important; background: transparent !important; border-color: #000 !important; }
        img, svg, video { max-width: 100% !important; max-height: \(height)px !important; object-fit: contain; break-inside: avoid; }
        p { orphans: 2; widows: 2; }
        h1, h2, h3, h4 { break-after: avoid; }
        """
    }
}
