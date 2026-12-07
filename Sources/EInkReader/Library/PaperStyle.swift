import AppKit
import EInkKit
import SwiftUI

/// Colours and type of the windows around the panel, taken from the panel's own
/// paper and ink so the library feels like the same object. The colours follow
/// the window's appearance: light paper by day, the dark panel by night.
enum PaperStyle {
    static let paper = dynamic(\.paperColor)
    static let ink = dynamic(\.inkColor)
    static let secondaryInk = ink.opacity(0.6)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func body(_ size: CGFloat) -> Font { .system(size: size, design: .serif) }

    /// The faithful panel as it looks in `appearance`.
    static func panel(dark: Bool) -> PanelParameters {
        var parameters = PanelParameters.faithful
        parameters.isDark = dark
        return parameters
    }

    private static func dynamic(_ colour: KeyPath<PanelParameters, RGB> & Sendable) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let rgb = panel(dark: dark)[keyPath: colour]
            return NSColor(srgbRed: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: 1)
        })
    }
}
