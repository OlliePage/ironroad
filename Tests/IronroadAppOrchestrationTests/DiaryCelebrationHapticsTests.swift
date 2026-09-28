import Testing

@testable import IronroadAppOrchestration

@Suite("Diary celebration haptics")
struct DiaryCelebrationHapticsTests {

    @Test("A single task flutters three taps 60 ms apart at 0.4 / 0.7")
    func singleTaskFlutter() {
        let beats = DiaryCelebrationHaptics.taskBeats(rowIndex: 0, pageCount: 1, isLastOfSession: false)
        #expect(beats.map(\.atMS) == [0, 60, 120])
        #expect(beats.allSatisfy { $0.intensity == 0.4 && $0.sharpness == 0.7 })
    }

    @Test("Session pages flutter more taps as they escalate, and the last page adds the second-ring tap")
    func sessionEscalates() {
        let page1 = DiaryCelebrationHaptics.taskBeats(rowIndex: 0, pageCount: 3, isLastOfSession: false)
        let page2 = DiaryCelebrationHaptics.taskBeats(rowIndex: 1, pageCount: 3, isLastOfSession: false)
        let page3 = DiaryCelebrationHaptics.taskBeats(rowIndex: 2, pageCount: 3, isLastOfSession: true)
        #expect(page1.count == 3)
        #expect(page2.count == 4)
        #expect(page3.count == 5 + 1) // five flutter taps plus the second-ring tap
        #expect(page3.last?.intensity == 0.7)
        #expect(page3.last?.sharpness == 0.5)
    }

    @Test("A tier's beats include the coin thud, the strong success pair, and one tap per burst")
    func tierBeats() {
        let beats = DiaryCelebrationHaptics.tierBeats()
        #expect(beats.first?.atMS == 440)
        #expect(beats.contains { $0.atMS == 1_000 && $0.intensity == 1.0 })
        #expect(beats.contains { $0.atMS == 1_090 && $0.intensity == 0.7 && $0.sharpness == 0.9 })
        #expect(beats.filter { $0.atMS == 1_710 || $0.atMS == 1_760 || $0.atMS == 1_810 }.count == 3)
        #expect(beats.last?.atMS == 2_350)
    }

    @Test("Elite/diary beats hold the willow swell and finale rumble as continuous events")
    func eliteContinuousEvents() {
        let beats = DiaryCelebrationHaptics.eliteOrDiaryBeats()
        let willow = beats.first { $0.atMS == 1_450 }
        guard case .continuous(let duration) = willow?.kind else { Issue.record("expected a continuous willow swell"); return }
        #expect(duration == 400)
        let rumble = beats.first { $0.atMS == 2_300 && $0.kind != .transient }
        guard case .continuous(let rumbleDuration) = rumble?.kind else { Issue.record("expected a continuous finale rumble"); return }
        #expect(rumbleDuration == 900)
        // The rolling crackle: 13 scattered taps after the finale hit,
        // distinct from the two reward-landing taps at 2850 and 3000.
        let crackleTaps = beats.filter {
            $0.atMS > 2_300 && $0.atMS < 3_200 && $0.kind == .transient && $0.atMS != 2_850 && $0.atMS != 3_000
        }
        #expect(crackleTaps.count == 13)
    }

    @Test("Skipping cancels the rest of the pattern: beats before the elapsed time never fire again")
    func cancelOnSkip() {
        let beats = DiaryCelebrationHaptics.tierBeats()
        let remaining = DiaryCelebrationHaptics.remaining(beats, afterElapsedMS: 1_500)
        #expect(remaining.allSatisfy { $0.atMS >= 1_500 })
        #expect(!remaining.isEmpty)
        #expect(DiaryCelebrationHaptics.remaining(beats, afterElapsedMS: 10_000).isEmpty)
    }

    @Test("Reduce Motion plays exactly one success tap")
    func reduceMotionOneTap() {
        let beats = DiaryCelebrationHaptics.reduceMotionBeats()
        #expect(beats.count == 1)
        #expect(beats[0].atMS == 0)
    }

    @Test("Claim plays exactly one transient at 0.7 / 0.5")
    func claimBeat() {
        let beats = DiaryCelebrationHaptics.claimBeats()
        #expect(beats == [.init(atMS: 0, intensity: 0.7, sharpness: 0.5)])
    }
}
