import EInkKit
import SwiftUI

/// Colours and type of the windows around the panel, taken from the panel's own
/// paper and ink so the library feels like the same object.
enum PaperStyle {
    static let paper = color(PanelParameters.faithful.paperColor)
    static let ink = color(PanelParameters.faithful.inkColor)
    static let secondaryInk = ink.opacity(0.6)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func body(_ size: CGFloat) -> Font { .system(size: size, design: .serif) }

    private static func color(_ rgb: RGB) -> Color {
        Color(.sRGB, red: Double(rgb.r), green: Double(rgb.g), blue: Double(rgb.b))
    }
}
