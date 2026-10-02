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

    @Test("A task's flutter lands on the pop from the row's box, not at the start of the page")
    func taskFlutterOnPop() {
        let pop = DiaryCelebrationTaskTimeline(isLaterPage: false).pop
        let beats = DiaryCelebrationHaptics.taskBeats(rowIndex: 0, pageCount: 1, isLastOfSession: false, startMS: pop)
        #expect(beats.map(\.atMS) == [pop, pop + 60, pop + 120])
    }

    @Test("A tier's beats follow the paced timeline: thud, strong success with the first burst, a tap per burst, the chest")
    func tierBeats() {
        let timeline = DiaryCelebrationHeroTimeline(isBig: false, chatCharacters: 84)
        let beats = DiaryCelebrationHaptics.tierBeats(timeline)
        #expect(beats.first?.atMS == timeline.crestLands)
        #expect(beats.contains { $0.atMS == timeline.complete && $0.intensity == 1.0 })
        #expect(beats.contains { $0.atMS == timeline.complete + 90 && $0.intensity == 0.7 && $0.sharpness == 0.9 })
        let crackle = timeline.bursts[3]
        #expect(beats.filter { [crackle + 60, crackle + 110, crackle + 160].contains($0.atMS) }.count == 3)
        #expect(beats.last?.atMS == timeline.reward)
    }

    @Test("The paced hero never overlaps its text blocks: headline, then chat, then last task, then chest, then buttons")
    func pacedHeroOrder() {
        for timeline in [DiaryCelebrationHeroTimeline(isBig: false, chatCharacters: 84),
                         DiaryCelebrationHeroTimeline(isBig: true, chatCharacters: 88, secondLineCharacters: 48)] {
            #expect(timeline.headline > timeline.bursts.last!)
            #expect(timeline.chat >= timeline.headline + 250)
            #expect(timeline.detail > timeline.chatEnds)
            #expect(timeline.reward > timeline.detail)
            #expect(timeline.actions > timeline.reward)
            if timeline.isBig { #expect(timeline.headline > timeline.finale) }
        }
        #expect((5_000...5_600).contains(DiaryCelebrationHeroTimeline(isBig: false, chatCharacters: 84).settled))
        #expect((6_200...6_800).contains(DiaryCelebrationHeroTimeline(isBig: true, chatCharacters: 88,
                                                                          secondLineCharacters: 48).settled))
    }

    @Test("Elite/diary beats hold the willow swell and finale rumble as continuous events")
    func eliteContinuousEvents() {
        let timeline = DiaryCelebrationHeroTimeline(isBig: true, chatCharacters: 88, secondLineCharacters: 48)
        let beats = DiaryCelebrationHaptics.eliteOrDiaryBeats(timeline)
        let willow = beats.first { $0.atMS == timeline.bursts[3] }
        guard case .continuous(let duration) = willow?.kind else { Issue.record("expected a continuous willow swell"); return }
        #expect(duration == 640)
        let rumble = beats.first { $0.atMS == timeline.finale && $0.kind != .transient }
        guard case .continuous(let rumbleDuration) = rumble?.kind else { Issue.record("expected a continuous finale rumble"); return }
        #expect(rumbleDuration == 1_400)
        // The rolling crackle: 13 scattered taps after the finale hit.
        let crackleTaps = beats.filter {
            $0.atMS > timeline.finale && $0.atMS <= timeline.finale + 1_410 && $0.kind == .transient
        }
        #expect(crackleTaps.count == 13)
    }

    @Test("Opening the chest taps once for the lid and once per reward landing")
    func chestOpen() {
        let beats = DiaryCelebrationHaptics.chestOpenBeats(landingsMS: [1_300, 2_000])
        #expect(beats.map(\.atMS) == [0, 1_300, 2_000])
        #expect(beats.dropFirst().allSatisfy { $0.intensity == 0.4 })
    }

    @Test("Skipping cancels the rest of the pattern: beats before the elapsed time never fire again")
    func cancelOnSkip() {
        let beats = DiaryCelebrationHaptics.tierBeats()
        let remaining = DiaryCelebrationHaptics.remaining(beats, afterElapsedMS: 2_000)
        #expect(remaining.allSatisfy { $0.atMS >= 2_000 })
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
