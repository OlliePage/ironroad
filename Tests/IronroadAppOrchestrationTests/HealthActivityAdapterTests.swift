import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Apple Health activity adapter")
struct HealthActivityAdapterTests {
    private let end = Date(timeIntervalSince1970: 1_789_403_760)

    private func workout(
        _ activity: ActivityType?, metres: Double? = nil, watts: Double? = nil, beatsPerMinute: Double? = nil,
        activeSeconds: Double = 1_800, isIndoor: Bool = false, isFromWatch: Bool = false
    ) -> RecordedCardioWorkout {
        let start = end.addingTimeInterval(-1_800)
        let samples = beatsPerMinute.map { rate in
            stride(from: 5.0, to: 1_800, by: 5).map {
                HeartRateSample(at: start.addingTimeInterval($0), beatsPerMinute: rate)
            }
        } ?? []
        return RecordedCardioWorkout(
            id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", activity: .other, start: start, end: end,
            heartRateSamples: samples, activeEnergyKilocalories: nil, distanceMetres: metres,
            activityType: activity, activeSeconds: activeSeconds, averageWatts: watts,
            isIndoor: isIndoor, isFromWatch: isFromWatch)
    }

    private func outcome(
        _ workout: RecordedCardioWorkout, maximum: Double? = 190, resting: Double? = 50,
        version: ScoringVersion = .current, secondsAfterEnd: Double = 60, firstSeenAfterEnd: Double? = nil
    ) throws -> HealthActivityOutcome {
        try HealthActivityAdapter.outcome(
            for: workout, maximumHeartRate: maximum, restingHeartRate: resting, version: version,
            now: end.addingTimeInterval(secondsAfterEnd),
            firstSeenOverSyncAt: firstSeenAfterEnd.map { end.addingTimeInterval($0) })
    }

    private func submission(_ outcome: HealthActivityOutcome) -> HealthActivitySubmission? {
        if case .submit(let submission, _) = outcome { submission } else { nil }
    }

    /// The summary the app has sent since 2 October 2026, as `CardioAwardStore`
    /// then built it for itself.
    private func shipped(
        _ workout: RecordedCardioWorkout, resting: Double?, version: ScoringVersion
    ) throws -> HealthActivitySubmission {
        let activity = try #require(workout.activityType)
        let score = try ActivityScoring.score(
            ActivityEvidence(
                activity: activity, source: .health, activeSeconds: workout.activeSeconds,
                elapsedSeconds: workout.duration, distanceMetres: workout.scoredDistanceMetres,
                averageWatts: workout.averageWatts, heartRateSegments: CardioWorkoutScoring.segments(for: workout),
                heartRateReference: .init(
                    maximumHeartRate: 190, restingHeartRate: resting.flatMap { $0 < 190 ? $0 : nil })),
            version: version)
        return HealthActivitySubmission(
            submissionID: ActivityAwards.healthRecordID(workoutUUID: workout.id), workoutUUID: workout.id,
            sourceRevision: 1, activity: activity, startedAt: workout.start, endedAt: workout.end,
            activeSeconds: workout.activeSeconds, distanceMetres: workout.scoredDistanceMetres,
            averageWatts: workout.averageWatts, method: score.method,
            heartRateBaseXP: score.method == .heartRateFallback ? score.baseXP : nil, formulaVersion: version.id)
    }

    @Test("Every measure sends exactly what the shipped app sends")
    func everyMeasureSendsWhatTheShippedAppSends() throws {
        let measured: [(RecordedCardioWorkout, ActivityScoreMethod)] = [
            (workout(.walking, metres: 2_500, beatsPerMinute: 110), .performanceDistance),
            (workout(.cycling, metres: 9_000, watts: 160, isIndoor: true), .performancePower),
            (workout(.tennis, beatsPerMinute: 150), .heartRateFallback),
            (workout(.mixedCardio), .durationEstimate),
            (workout(.yoga, beatsPerMinute: 80), .flexibilityMinutes),
        ]
        for version in [ScoringVersion.v6, .current] {
            for (workout, method) in measured {
                // A resting rate at the maximum leaves no reserve, so the
                // version's assumed rate stands in for it, as today.
                for resting in [50, 190, nil] as [Double?] {
                    let sent = try #require(submission(try outcome(workout, resting: resting, version: version)))
                    let expected = try shipped(workout, resting: resting, version: version)
                    #expect(sent.method == method)
                    #expect((sent.heartRateBaseXP != nil) == (method == .heartRateFallback))
                    #expect(try APIJSONCoding.encode(sent) == APIJSONCoding.encode(expected))
                }
            }
        }
    }

    @Test("The phone's own reading travels with the summary, for the saved record")
    func theScoreTravelsWithTheSummary() throws {
        guard case .submit(let sent, let score) = try outcome(workout(.walking, metres: 2_500)) else {
            Issue.record("not sent"); return
        }
        #expect(score.method == sent.method && score.baseXP > 0)
        #expect(score.skillShares.max { $0.value < $1.value }?.key == .endurance)
    }

    @Test("Only an outing heart rate would measure needs a maximum")
    func onlyHeartRateNeedsAMaximum() throws {
        for workout in [
            workout(.walking, metres: 2_500, beatsPerMinute: 110), workout(.cycling, watts: 160, beatsPerMinute: 130),
            workout(.yoga, beatsPerMinute: 80), workout(.mixedCardio),
        ] {
            let unknown = try outcome(workout, maximum: nil)
            #expect(submission(unknown) != nil)
            #expect(try unknown == outcome(workout))
        }
        let tennis = workout(.tennis, beatsPerMinute: 150)
        for seconds in [60.0, 90_000] {
            #expect(try outcome(tennis, maximum: nil, secondsAfterEnd: seconds) == .needsMaximumHeartRate)
        }
        #expect(submission(try outcome(tennis))?.method == .heartRateFallback)
    }

    @Test("A Watch workout known only by its length waits an hour for its heart rate")
    func aWatchWorkoutKnownOnlyByItsLengthWaitsAnHour() throws {
        for maximum in [190, nil] as [Double?] {
            for workout in [workout(.tennis, isFromWatch: true),
                            workout(.cycling, metres: 9_000, isIndoor: true, isFromWatch: true)] {
                for seconds in [-30.0, 0, 3_599] {
                    #expect(try outcome(workout, maximum: maximum, secondsAfterEnd: seconds) == .waitForHeartRate)
                }
                let sent = submission(try outcome(workout, maximum: maximum, secondsAfterEnd: 3_600))
                #expect(sent?.method == .durationEstimate)
            }
        }
    }

    @Test("An iPad waits twelve hours from first seeing a workout, however old it is and whatever recorded it")
    func anIPadWaitsFromFirstSight() throws {
        let firstSeen: [Double] = [-600, 0, 9 * 86_400]
        for workout in [workout(.tennis, isFromWatch: true), workout(.tennis)] {
            for seen in firstSeen {
                let opens = max(seen, 0) + 43_200
                #expect(try outcome(workout, secondsAfterEnd: opens - 1, firstSeenAfterEnd: seen) == .waitForHeartRate)
                #expect(submission(try outcome(workout, secondsAfterEnd: opens, firstSeenAfterEnd: seen))?.method == .durationEstimate)
            }
        }
        for workout in [workout(.walking, metres: 2_500), workout(.cycling, watts: 160), workout(.yoga),
                        workout(.tennis, beatsPerMinute: 150)] {
            #expect(submission(try outcome(workout, secondsAfterEnd: 60, firstSeenAfterEnd: 0)) != nil)
        }
    }

    @Test("Nothing else waits")
    func nothingElseWaits() throws {
        for workout in [
            workout(.tennis), workout(.walking, metres: 2_500, isFromWatch: true),
            workout(.cycling, watts: 160, isFromWatch: true), workout(.yoga, isFromWatch: true),
            workout(.tennis, beatsPerMinute: 150, isFromWatch: true),
        ] {
            #expect(submission(try outcome(workout, secondsAfterEnd: 0)) != nil)
        }
    }

    @Test("What the scorer refuses is not sent, and is not kept waiting for heart rate")
    func whatTheScorerRefusesIsNotSent() throws {
        for workout in [
            workout(nil, metres: 2_500), workout(.tennis, activeSeconds: 0, isFromWatch: true),
            workout(.walking, metres: 60_000, isFromWatch: true), workout(.walking, metres: 2_500, activeSeconds: 1_801.5),
        ] {
            for maximum in [190, nil] as [Double?] {
                #expect(try outcome(workout, maximum: maximum) == .cannotBeScored)
            }
        }
    }

    @Test("Active time a rounding past the window is cut back to it")
    func activeTimeARoundingPastTheWindowIsCutBack() throws {
        let whole = try #require(submission(try outcome(workout(.walking, metres: 2_500))))
        for seconds in [1_800.0002, 1_801] {
            #expect(submission(try outcome(workout(.walking, metres: 2_500, activeSeconds: seconds))) == whole)
        }
    }

    @Test("The server takes every outing the adapter sends, whatever lies below its milliseconds")
    func theServerTakesEveryOutingTheAdapterSends() throws {
        for step in 0..<100 {
            let start = end.addingTimeInterval(-1_800 + Double(step / 10) / 10_000)
            let finish = end.addingTimeInterval(Double(step % 10) / 10_000)
            let walk = RecordedCardioWorkout(
                id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", activity: .walking, start: start, end: finish,
                heartRateSamples: [], activeEnergyKilocalories: nil, distanceMetres: 2_500, activityType: .walking,
                activeSeconds: finish.timeIntervalSince(start) + 0.0002)
            let sent = try #require(submission(try outcome(walk)))
            let received = try APIJSONCoding.decode(
                HealthActivitySubmission.self, from: APIJSONCoding.encode(sent))
            let record = try HealthActivities.validate(received, now: end.addingTimeInterval(60))
            #expect(try ActivityScoring.score(record.evidence(), version: .current).method == .performanceDistance)
        }
    }

    /// The check the server made until it allowed for a rounding, on the
    /// summary exactly as it arrives. An app can meet a server that still
    /// makes it, and there a refusal costs the outing its XP.
    @Test("No outing is sent longer than its own start and end, and one that already fitted is sent as before")
    func noOutingIsSentLongerThanItsOwnTimes() throws {
        var cutBack = 0
        for step in 0..<100 {
            let start = end.addingTimeInterval(-1_800 + Double(step / 10) / 10_000)
            let finish = end.addingTimeInterval(Double(step % 10) / 10_000)
            let samples = stride(from: 5.0, to: 1_800, by: 5).map {
                HeartRateSample(at: start.addingTimeInterval($0), beatsPerMinute: 150)
            }
            for (activity, metres, watts) in [
                (.walking, 2_500, nil), (.cycling, nil, 160), (.tennis, nil, nil), (.yoga, nil, nil),
            ] as [(ActivityType, Double?, Double?)] {
                let outing = RecordedCardioWorkout(
                    id: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", activity: .other, start: start, end: finish,
                    heartRateSamples: samples, activeEnergyKilocalories: nil, distanceMetres: metres,
                    activityType: activity, activeSeconds: finish.timeIntervalSince(start), averageWatts: watts)
                let sent = try APIJSONCoding.encode(try #require(submission(try outcome(outing))))
                let before = try shipped(outing, resting: 50, version: .current)
                let received = try APIJSONCoding.decode(HealthActivitySubmission.self, from: sent)
                let window = received.endedAt.timeIntervalSince(received.startedAt)
                let active = try #require(received.activeSeconds)
                #expect(active <= window)
                if outing.duration <= window {
                    #expect(try sent == APIJSONCoding.encode(before))
                } else {
                    cutBack += 1
                    // A thousandth of a second, and nothing else.
                    #expect(window - active < 0.0011)
                    #expect(received.method == before.method && received.heartRateBaseXP == before.heartRateBaseXP)
                }
            }
        }
        #expect((120...280).contains(cutBack))
    }
}

@Suite("A second try for a refused outing")
struct HealthActivitySecondTryTests {
    private let id = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
    private let whole = 1_789_400_000.0

    private func walk(from start: Double, to end: Double, activeSeconds: Double?) -> RecordedCardioWorkout {
        RecordedCardioWorkout(
            id: id, activity: .walking, start: Date(timeIntervalSince1970: start),
            end: Date(timeIntervalSince1970: end), heartRateSamples: [], activeEnergyKilocalories: nil,
            distanceMetres: 2_500, activityType: .walking, activeSeconds: activeSeconds)
    }

    private func isDue(
        savedAwardID: String?, isSkipped: Bool = true,
        note: String? = HealthActivitySecondTry.refusalNote, hadSecondTry: Bool? = nil
    ) -> Bool {
        HealthActivitySecondTry.isDue(
            savedAwardID: savedAwardID, workoutID: id, isSkipped: isSkipped, note: note, hadSecondTry: hadSecondTry)
    }

    @Test("A refused activity is due once, and a second refusal stays refused")
    func aRefusedActivityIsDueOnce() {
        #expect(isDue(savedAwardID: "health-" + id))
        #expect(isDue(savedAwardID: "health-" + id, hadSecondTry: false))
        #expect(!isDue(savedAwardID: "health-" + id, hadSecondTry: true))
    }

    @Test("Nothing skipped for another reason, and nothing not refused, is due")
    func nothingElseIsDue() {
        for note in [
            nil, "Removed from Apple Health before it was scored.", "No longer readable from Apple Health.",
            "No heart-rate or energy data arrived for this workout.", "This workout couldn't be scored.",
            "Already recorded by the server with a different figure.",
        ] {
            #expect(!isDue(savedAwardID: "health-" + id, note: note))
        }
        #expect(!isDue(savedAwardID: "health-" + id, isSkipped: false))
        // The older award, another workout's id, and none at all.
        for saved in ["derived-" + id, "health-11111111-1111-1111-1111-111111111111", id, nil] {
            #expect(!isDue(savedAwardID: saved))
        }
    }

    @Test("Only a rounding between the times sent and the active time is this fault")
    func onlyARoundingIsThisFault() {
        let fault = walk(from: whole + 0.0001, to: whole + 1_800.0004, activeSeconds: 1_800.0003)
        #expect(HealthActivitySecondTry.wasRefusedForRounding(fault))
        for other in [
            walk(from: whole, to: whole + 1_800, activeSeconds: 1_800),
            walk(from: whole + 0.0001, to: whole + 1_800.0004, activeSeconds: 1_700),
            walk(from: whole + 0.0001, to: whole + 1_800.0004, activeSeconds: nil),
            walk(from: whole, to: whole + 1_800, activeSeconds: 1_801.5),
            walk(from: .infinity, to: whole, activeSeconds: 1_800),
        ] {
            #expect(!HealthActivitySecondTry.wasRefusedForRounding(other))
        }
    }

    /// The check the server made until it allowed for a rounding, on the
    /// times exactly as they arrived.
    @Test("It finds every outing the server refused, and any server takes them all now")
    func itFindsEveryOutingTheServerRefused() throws {
        var refused = 0
        for step in 0..<100 {
            let start = whole + Double(step / 10) / 10_000, end = whole + 1_800 + Double(step % 10) / 10_000
            let window = Date(timeIntervalSince1970: end).timeIntervalSince(Date(timeIntervalSince1970: start))
            let walk = walk(from: start, to: end, activeSeconds: window)
            guard case .submit(let sent, _) = try HealthActivityAdapter.outcome(
                for: walk, maximumHeartRate: nil, restingHeartRate: nil, version: .current,
                now: Date(timeIntervalSince1970: end))
            else { Issue.record("not sent"); return }
            let received = try APIJSONCoding.decode(HealthActivitySubmission.self, from: APIJSONCoding.encode(sent))
            let windowAsSent = received.endedAt.timeIntervalSince(received.startedAt)
            // The app that was refused sent the active time whole.
            let wasRefused = window > windowAsSent
            #expect(HealthActivitySecondTry.wasRefusedForRounding(walk) == wasRefused)
            refused += wasRefused ? 1 : 0
            // Its one second try is not wasted on a server that still checks so.
            #expect(try #require(received.activeSeconds) <= windowAsSent)
            _ = try HealthActivities.validate(received, now: Date(timeIntervalSince1970: end))
        }
        #expect((30...70).contains(refused))
    }
}
