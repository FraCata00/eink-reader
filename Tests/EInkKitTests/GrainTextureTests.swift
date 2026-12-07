import Testing
@testable import EInkKit

@Suite("Grain")
struct GrainTextureTests {
    @Test("The same seed gives the same texture")
    func sameSeedSameTexture() {
        #expect(GrainTexture.make(width: 32, height: 32, seed: 7) == GrainTexture.make(width: 32, height: 32, seed: 7))
    }

    @Test("Different seeds give different textures")
    func differentSeeds() {
        #expect(GrainTexture.make(width: 32, height: 32, seed: 7) != GrainTexture.make(width: 32, height: 32, seed: 8))
    }

    @Test("Grain is centred around mid gray")
    func centredAroundMidGray() {
        #expect(abs(GrainTexture.make(width: 128, height: 128, seed: 1).mean - 127.5) < 4)
    }
}
