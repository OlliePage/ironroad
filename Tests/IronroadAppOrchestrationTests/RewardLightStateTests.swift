import Testing

@testable import IronroadAppOrchestration

@Suite("Reward light state")
struct RewardLightStateTests {

    @Test("A sealed container shows no light regardless of elapsed time")
    func sealedIsDark() {
        #expect(RewardLightState.stage(isOpen: false, elapsedMS: 5_000) == .sealed)
    }

    @Test("An opening container is lit, then settles once the rise has finished")
    func opensThenSettles() {
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 0) == .lit)
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 500) == .lit)
        #expect(RewardLightState.stage(isOpen: true, elapsedMS: 1_200) == .settled)
    }

    @Test("Contents rise partway through the open animation, not at the same instant as the glow")
    func contentsRiseAfterGlow() {
        #expect(!RewardLightState.contentsHaveRisen(elapsedMS: 0))
        #expect(RewardLightState.contentsHaveRisen(elapsedMS: 300))
    }
}
