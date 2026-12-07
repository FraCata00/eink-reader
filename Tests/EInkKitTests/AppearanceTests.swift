import Foundation
import Testing
@testable import EInkKit

@Suite("Dark panel")
struct DarkPanelTests {
    func dark(_ base: PanelParameters = .faithful) -> PanelParameters {
        var p = base
        p.isDark = true
        return p
    }

    @Test("Dark mode inverts the panel: light ink on near-black paper")
    func inverted() {
        let p = dark()
        #expect(p.paperColor == RGB(r: 0.09, g: 0.09, b: 0.10))
        let luma = { (c: RGB) in 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
        #expect(luma(p.inkColor) > 0.7)
        #expect(luma(p.inkColor) - luma(p.paperColor) > 0.6)
    }

    @Test("In dark mode the paper tone warms the text, from neutral to warm")
    func toneWarmsText() {
        var p = dark()
        p.paperTone = 0
        #expect(p.inkColor == RGB(r: 0.80, g: 0.80, b: 0.79))
        p.paperTone = 1
        #expect(p.inkColor == RGB(r: 0.83, g: 0.79, b: 0.70))
    }

    @Test("Colour ends follow the dark colours, so the shader needs no change")
    func colourEnds() {
        let p = dark()
        #expect(PanelMath.colour(value: 0, noise: 0.5, parameters: p) == p.inkColor)
        #expect(PanelMath.colour(value: 1, noise: 0.5, parameters: p) == p.paperColor)
    }

    @Test("Light mode keeps the original colours")
    func lightUnchanged() {
        #expect(PanelParameters.faithful.isDark == false)
        #expect(PanelParameters.faithful.inkColor == RGB(r: 0.15, g: 0.15, b: 0.16))
    }

    @Test("Darkness is not saved with a custom panel: it comes from the appearance")
    func notEncoded() throws {
        let json = String(decoding: try JSONEncoder().encode(dark()), as: UTF8.self)
        #expect(!json.contains("isDark"))
        let back = try JSONDecoder().decode(PanelParameters.self, from: Data(json.utf8))
        #expect(back.isDark == false)
    }
}

@Suite("Appearance setting")
struct AppearanceSettingTests {
    @Test("New and older settings follow the system")
    func defaults() throws {
        #expect(ReaderSettings().appearance == .system)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"preset":"pronounced"}"#.utf8))
        #expect(old.appearance == .system)
    }

    @Test("The appearance survives a save")
    func roundTrip() throws {
        var s = ReaderSettings()
        s.appearance = .dark
        #expect(try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(s)).appearance == .dark)
    }

    @Test("The resolved panel is dark for Dark, light for Light, and follows the system otherwise")
    func resolved() {
        var s = ReaderSettings()
        s.appearance = .dark
        #expect(s.resolvedPanel(systemIsDark: false).isDark)
        s.appearance = .light
        #expect(!s.resolvedPanel(systemIsDark: true).isDark)
        s.appearance = .system
        #expect(s.resolvedPanel(systemIsDark: true).isDark)
        #expect(!s.resolvedPanel(systemIsDark: false).isDark)
        #expect(s.resolvedPanel(systemIsDark: true).grayLevels == s.panel.grayLevels)
    }

    @Test("Switching appearance only re-composites")
    func changeEffect() {
        let base = ReaderSettings()
        var dark = base
        dark.appearance = .dark
        #expect(dark.changeEffect(from: base) == .panelOnly)
    }

    @Test("A system switch matters only when following the system")
    func systemSwitch() {
        var s = ReaderSettings()
        s.appearance = .system
        #expect(s.changeEffect(from: s, systemWasDark: false, systemIsDark: true) == .panelOnly)
        s.appearance = .light
        #expect(s.changeEffect(from: s, systemWasDark: false, systemIsDark: true) == .none)
    }
}
