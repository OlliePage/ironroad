import Foundation
import Testing

@testable import IronroadCore

@Suite("Lift record copy")
struct LiftRecordCopyTests {
    private func milestone(_ unit: LiftMilestoneUnit, _ threshold: Int) -> LiftMilestonePayload {
        LiftMilestonePayload(unit: unit, threshold: threshold, reachedAt: Date(timeIntervalSince1970: 0), workoutID: "w")
    }

    @Test("The count line and milestone lines read as the concept, without the banned words")
    func lines() {
        #expect(LiftRecordCopy.countLine(name: "Bench Press", count: 512) == "Your Bench Press count is: 512.")
        #expect(LiftRecordCopy.milestoneLine(name: "Bench Press", milestone(.repetitions, 20_000)) == "Milestone: 20,000 Bench Press reps!")
        #expect(LiftRecordCopy.milestoneLine(name: "Bench Press", milestone(.sessions, 500)) == "Milestone: your 500th Bench Press!")
        #expect(LiftRecordCopy.milestoneBannerBody(name: "Bench Press", milestone(.repetitions, 20_000)) == "Your 20,000th Bench Press rep.")
        #expect(LiftRecordCopy.milestoneListLabel(name: "Bench Press", milestone(.sessions, 100)) == "100th Bench Press")
    }

    @Test("Ordinals")
    func ordinals() {
        #expect([1, 2, 3, 4, 11, 12, 13, 21, 100, 1_000].map(LiftRecordCopy.ordinal)
                == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "100th", "1,000th"])
    }

    @Test("History status explains an incomplete count and is silent once complete")
    func historyStatus() {
        #expect(LiftRecordCopy.historyStatus(.init(state: .counting, workoutsCounted: 40, countedFrom: nil)) != nil)
        #expect(LiftRecordCopy.historyStatus(.init(state: .complete, workoutsCounted: 270, countedFrom: nil)) == nil)
    }

    @Test("A new best says how many, which figures and by how much, and every string is checked by the policy")
    func newBests() {
        let samples = LiftRecordCopy.sampleStrings()
        for (text, expected) in [
            (LiftRecordCopy.newBestHeading(1), "NEW BEST"),
            (LiftRecordCopy.newBestHeading(3), "3 NEW BESTS"),
            (LiftRecordCopy.newBestHint, "TAP A LIFT"),
            (LiftRecordCopy.newBestMeasure, "ESTIMATED ONE-REP MAX"),
            (LiftRecordCopy.newBestMark, "NEW BEST"),
            (LiftRecordCopy.newBestGain(kilograms: "6.7 kg"), "+6.7 kg"),
            (LiftRecordCopy.newBestEstimate(previous: "110 kg", new: "116.7 kg"),
             "Estimated one-rep max 110 kg → 116.7 kg"),
            (LiftRecordCopy.newBestLine(previous: "110", new: "116.7"),
             "New best · 110 → 116.7 kg estimated 1RM"),
        ] {
            #expect(text == expected)
            #expect(samples.contains(expected), "\(expected) is not in sampleStrings()")
        }
    }

    @Test("A lift's four records are named, sourced and dated in the agreed words")
    func records() {
        let kinds = LiftRecordKind.allCases
        #expect(kinds.map { LiftRecordCopy.recordKind($0, kilograms: "82.5 kg") }
            == ["Best one-rep max", "Best weight", "Most reps at 82.5 kg", "Biggest set"])
        #expect(kinds.map { LiftRecordCopy.recordSource($0, set: "80 kg × 9") } == ["An estimate, from 80 kg × 9", "80 kg × 9", nil, "80 kg × 9"])
        #expect(LiftRecordCopy.recordReached(gain: "2.7 kg", date: "3 Dec") == "+2.7 kg on 3 Dec")
        #expect(LiftRecordCopy.recordReached(gain: nil, date: "3 Dec") == "First set on 3 Dec")
        #expect(LiftRecordCopy.recordsHeading == "RECORDS" && LiftRecordCopy.recordsEmpty == "Records start the second time you do this.")
        #expect(["1", "2"].map(LiftRecordCopy.reps) == ["1 rep", "2 reps"])
        let samples = LiftRecordCopy.sampleStrings()
        for text in ["RECORDS", "Records start the second time you do this.", "Most reps at 82.5 kg", "An estimate, from 80 kg × 9", "First set on 3 Dec"] {
            #expect(samples.contains(text), "\(text) is not in sampleStrings()")
        }
    }

    @Test("Every sample passes the record tier and names no session or workout")
    func policy() {
        for text in LiftRecordCopy.sampleStrings() {
            #expect(DisplayCopyPolicy.violations(in: text, context: "skillRecords").isEmpty, "\(text)")
        }
        #expect(DisplayCopyPolicy.Contexts.tier(for: "skillRecords") == .record)
    }
}
