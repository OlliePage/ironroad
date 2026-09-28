import Testing

@testable import IronroadAppOrchestration

@Suite("Reward light state")
struct RewardLightStateTests {

    @Test("A sealed container shows no light regardless of elapsed time")
    func sealedIsDark() {
        #expect(RewardLightState.stage(isOpen: false, elapsedMS: 5_000, reduceMotion: false) == .sealed)
    }

    @Test("An opening container is lit, then settles once the rise has finished")
    func opensThenSettles() {
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 0, reduceMotion: false) == .lit)
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 500, reduceMotion: false) == .lit)
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 1_200, reduceMotion: false) == .settled)
    }

    @Test("Reduce Motion shows a static gold glow immediately, never the rising column")
    func reduceMotionIsStatic() {
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 0, reduceMotion: true) == .settled)
        #expect(RewardLightState.contentsHaveRisen(elapsedMS: 0, reduceMotion: true))
    }

    @Test("Contents rise partway through the open animation, not at the same instant as the glow")
    func contentsRiseAfterGlow() {
        #expect(!RewardLightState.contentsHaveRisen(elapsedMS: 0, reduceMotion: false))
        #expect(RewardLightState.contentsHaveRisen(elapsedMS: 300, reduceMotion: false))
    }
}
