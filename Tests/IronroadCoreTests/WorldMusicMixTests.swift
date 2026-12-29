import Testing

@testable import IronroadCore

@Suite("The world's music mix")
struct WorldMusicMixTests {
    private func gains(_ mix: WorldMusicMix) -> [Int] { WorldMusicLayer.allCases.map(mix.gain(of:)) }

    @Test("Each kind of training raises its own layer, and every layer keeps its floor")
    func layers() {
        let lifting = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) })
        #expect(gains(WorldMusicMix(levels: [:])) == [150, 150, 150, 150])
        #expect(gains(WorldMusicMix(levels: lifting))[1...] == [150, 150, 150])
        #expect(WorldMusicMix(levels: lifting).gain(of: .weight) > 900)
        #expect(gains(WorldMusicMix(levels: [.prayer: 99])) == [150, 1000, 150, 150])
        #expect(gains(WorldMusicMix(levels: [.endurance: 99, .conditioning: 50])) == [150, 150, 750, 150])
        #expect(gains(WorldMusicMix(levels: [.flexibility: 99])) == [150, 150, 150, 1000])
    }

    @Test("A gain outside its bounds, or left out, is brought inside them")
    func bounds() {
        #expect(gains(WorldMusicMix(gains: ["weight": 0, "drone": 4_000, "tempo": 640])) == [150, 1000, 640, 150])
        #expect(WorldMusicMix(gains: [:]) == WorldMusicMix(gains: ["air": 150]))
    }

    @Test("The faintest layer is still heard beside the fullest, and never as loud")
    func loudness() {
        let mix = WorldMusicMix(gains: ["weight": 1000])
        #expect(mix.loudness(of: .weight) == 1)
        #expect((0.38...0.39).contains(mix.loudness(of: .air)))
    }
}
