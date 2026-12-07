import Testing
import EInkTestSupport
@testable import EInkKit

@Suite("Panel maths")
struct PanelMathTests {
    @Test("Residue accumulates across turns and stops at the cap")
    func residueAccumulatesAndCaps() {
        let p = PanelParameters.faithful
        var r: Float = 0
        for _ in 0..<20 {
            r = PanelMath.residueAfterPartial(residue: r, previousTarget: 0, newTarget: 1, parameters: p)
        }
        #expect(r < 0 && r >= -p.ghostCap)
        #expect(PanelMath.residueAfterPartial(residue: 0, previousTarget: 0, newTarget: 1, parameters: p) ≈ -0.06)
    }

    @Test("A pixel that is not driven keeps its ghost")
    func unchangedPixelKeepsItsGhost() {
        #expect(PanelMath.residueAfterPartial(residue: 0.05, previousTarget: 0.5, newTarget: 0.5, parameters: .faithful) == 0.05)
    }

    @Test("The flicker moves toward the inverse only where the page changes")
    func flickerGoesTowardInverseOnlyWhereChanged() {
        #expect(PanelMath.frameValue(.flickerInverse, previousShown: 1, target: 0, newResidue: 0, changed: true) == 1)
        #expect(PanelMath.frameValue(.flickerInverse, previousShown: 0, target: 1, newResidue: 0, changed: true) == 0)
        #expect(PanelMath.frameValue(.flickerInverse, previousShown: 0.2, target: 0.2, newResidue: 0, changed: false) == 0.2)
        #expect(PanelMath.frameValue(.approach, previousShown: 0.3, target: 1, newResidue: 0, changed: false) == 0.3)
        #expect(PanelMath.frameValue(.approach, previousShown: 0, target: 1, newResidue: 0, changed: true) ≈ 0.6)
    }

    @Test("Settled frames show the target plus its ghost, clamped")
    func settledFrame() {
        #expect(PanelMath.frameValue(.settled, previousShown: 0, target: 1, newResidue: 0.1, changed: true) == 1)
        #expect(PanelMath.frameValue(.settled, previousShown: 0, target: 1, newResidue: -0.1, changed: true) ≈ 0.9)
        #expect(PanelMath.frameValue(.solidBlack, previousShown: 0.5, target: 1, newResidue: 0, changed: true) == 0)
        #expect(PanelMath.frameValue(.solidWhite, previousShown: 0.5, target: 0, newResidue: 0, changed: true) == 1)
    }

    @Test("Colour ends are ink and paper")
    func colourEndsAreInkAndPaper() {
        let p = PanelParameters.faithful
        #expect(PanelMath.colour(value: 0, noise: 0.5, parameters: p) == p.inkColor)
        #expect(PanelMath.colour(value: 1, noise: 0.5, parameters: p) == p.paperColor)
    }

    @Test("Paper tone moves from neutral to warm")
    func paperTone() {
        var p = PanelParameters.faithful
        p.paperTone = 0
        #expect(p.paperColor == RGB(r: 0.93, g: 0.93, b: 0.92))
        p.paperTone = 1
        #expect(p.paperColor == RGB(r: 0.94, g: 0.91, b: 0.84))
    }
}

@Suite("Refresh timing")
struct RefreshTimingTests {
    private func total(_ kind: RefreshKind) -> Duration { kind.frames.map(\.hold).reduce(.zero, +) }

    @Test("A partial refresh plays for 150–250 ms and a full one for 400–600 ms, as the spec says")
    func timingsWithinSpec() {
        #expect(total(.partial) >= .milliseconds(150) && total(.partial) <= .milliseconds(250))
        #expect(total(.full) >= .milliseconds(400) && total(.full) <= .milliseconds(600))
    }
}

@Suite("Refresh scheduler")
struct RefreshSchedulerTests {
    @Test("A full refresh every sixth turn, on demand and after a reset")
    func schedulerFullEverySixth() {
        var s = RefreshScheduler(interval: 6)
        let kinds = (0..<14).map { _ in s.next() }
        #expect(kinds == [.full] + Array(repeating: .partial, count: 6) + [.full] + Array(repeating: .partial, count: 6))
        #expect(s.next(forceFull: true) == .full)
        #expect(s.next() == .partial)
        s.reset()
        #expect(s.next() == .full)
    }
}

@Suite("Turn queue")
struct TurnQueueTests {
    @Test("Holding the key queues exactly one turn")
    func holdingTheKeyQueuesExactlyOneTurn() {
        var q = TurnQueue()
        #expect(q.request(.forward) == .forward)
        for _ in 0..<30 { #expect(q.request(.forward) == nil) }
        #expect(q.animationFinished() == .forward)
        #expect(q.isAnimating)
        #expect(q.animationFinished() == nil)
        #expect(!q.isAnimating)
    }

    @Test("A later request replaces the pending one")
    func laterRequestReplacesPendingOne() {
        var q = TurnQueue()
        _ = q.request(.forward)
        _ = q.request(.forward)
        _ = q.request(.backward)
        #expect(q.animationFinished() == .backward)
    }
}

@Suite("Panel model")
struct PanelModelTests {
    @Test("A full refresh clears the ghosting")
    func fullRefreshClearsGhosting() {
        var m = PanelModel(width: 2, height: 1, parameters: .faithful)
        _ = m.refresh(to: GrayImage(width: 2, height: 1, pixels: [0, 255]), kind: .full)
        let partial = m.refresh(to: GrayImage(width: 2, height: 1, pixels: [255, 255]), kind: .partial)
        #expect(partial.count == 3)
        #expect(partial.last! ≈ [0.94, 1])
        let full = m.refresh(to: GrayImage(width: 2, height: 1, pixels: [255, 255]), kind: .full)
        #expect(full.map(\.first!) == [0, 1, 1])
    }

    @Test("The panel starts white, so the first flicker starts from paper")
    func startsWhite() {
        var m = PanelModel(width: 1, height: 1, parameters: .faithful)
        let frames = m.refresh(to: GrayImage(width: 1, height: 1, pixels: [0]), kind: .partial)
        #expect(frames[0] ≈ [1])          // mix(1, 1 − 0, 0.5)
        #expect(frames[1] ≈ [0.4])        // mix(1, 0, 0.6)
    }
}
