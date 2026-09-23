import Foundation

/// A fixed, clearly sample-only book for screenshots and review builds: a
/// lifter a few weeks into Ironroad, judged by the real judge, so every
/// progress line on the review screens is one the judge actually writes.
/// Never shown against a real server.
public enum DiarySamples {

    public static func review(now: Date) -> DiariesPayload {
        let day: TimeInterval = 86_400
        func at(_ daysAgo: Double) -> Date { now.addingTimeInterval(-daysAgo * day) }

        var sets: [DiarySetEvidence] = []
        func lift(_ workout: String, _ daysAgo: Double, _ exercise: Int, _ title: String, _ type: String,
                  _ primary: String, kg: Double? = nil, reps: Double? = nil, seconds: Double? = nil, count: Int = 1) {
            for index in 0..<count {
                sets.append(DiarySetEvidence(
                    workoutID: workout, startedAt: at(daysAgo).addingTimeInterval(-4_200), occurredAt: at(daysAgo),
                    exerciseIndex: exercise, setIndex: index, templateID: "sample-\(title)", title: title,
                    templateType: type, primaryMuscleGroup: primary, isCustom: false, setType: "normal",
                    weightKilograms: kg, repetitions: reps, durationSeconds: seconds, distanceMetres: nil))
            }
        }

        lift("sample-1", 20, 0, "Bench Press (Barbell)", "weight_reps", "chest", kg: 80, reps: 5, count: 3)
        lift("sample-1", 20, 1, "Squat (Barbell)", "weight_reps", "quadriceps", kg: 100, reps: 5, count: 3)
        lift("sample-1", 20, 2, "Deadlift (Barbell)", "weight_reps", "glutes", kg: 140, reps: 5, count: 2)
        lift("sample-1", 20, 3, "Overhead Press (Barbell)", "weight_reps", "shoulders", kg: 50, reps: 5, count: 3)
        lift("sample-1", 20, 4, "Bent Over Row (Barbell)", "weight_reps", "upper_back", kg: 70, reps: 8, count: 3)

        lift("sample-2", 13, 0, "Bench Press (Barbell)", "weight_reps", "chest", kg: 85, reps: 5, count: 3)
        lift("sample-2", 13, 1, "Incline Bench Press (Barbell)", "weight_reps", "chest", kg: 60, reps: 8, count: 3)
        lift("sample-2", 13, 2, "Pull Up", "reps_only", "lats", reps: 12)
        lift("sample-2", 13, 3, "Chest Dip", "reps_only", "chest", reps: 15)
        lift("sample-2", 13, 4, "Push Up", "reps_only", "chest", reps: 30)
        lift("sample-2", 13, 5, "Dead Hang", "duration", "upper_back", seconds: 45)
        lift("sample-2", 13, 6, "Bench Press (Dumbbell)", "weight_reps", "chest", kg: 30, reps: 8, count: 3)
        lift("sample-2", 13, 7, "Dumbbell Row", "weight_reps", "lats", kg: 32, reps: 10, count: 2)
        lift("sample-2", 13, 8, "Bulgarian Split Squat (Dumbbell)", "weight_reps", "quadriceps", kg: 16, reps: 8, count: 2)

        lift("sample-3", 6, 0, "Squat (Barbell)", "weight_reps", "quadriceps", kg: 110, reps: 5, count: 3)
        lift("sample-3", 6, 1, "Deadlift (Barbell)", "weight_reps", "glutes", kg: 160, reps: 3, count: 2)
        lift("sample-3", 6, 2, "Front Squat", "weight_reps", "quadriceps", kg: 80, reps: 5, count: 3)
        lift("sample-3", 6, 3, "Romanian Deadlift (Barbell)", "weight_reps", "hamstrings", kg: 100, reps: 8, count: 3)
        lift("sample-3", 6, 4, "Pull Up", "reps_only", "lats", reps: 10)
        lift("sample-3", 6, 5, "Handstand Hold", "duration", "full_body", seconds: 8)
        lift("sample-3", 6, 6, "L-Sit Hold", "duration", "abdominals", seconds: 12)
        lift("sample-3", 6, 7, "Hanging Leg Raise", "reps_only", "abdominals", reps: 10)

        lift("sample-4", 1, 0, "Bench Press (Barbell)", "weight_reps", "chest", kg: 90, reps: 5, count: 3)
        lift("sample-4", 1, 1, "Overhead Press (Barbell)", "weight_reps", "shoulders", kg: 55, reps: 5, count: 3)
        lift("sample-4", 1, 2, "Chin Up", "reps_only", "lats", reps: 8)
        lift("sample-4", 1, 3, "Shoulder Press (Dumbbell)", "weight_reps", "shoulders", kg: 20, reps: 8, count: 3)
        lift("sample-4", 1, 4, "Seated Overhead Press (Dumbbell)", "weight_reps", "shoulders", kg: 18, reps: 10)

        func outing(_ id: String, _ kind: DiaryOutingKind, _ daysAgo: Double, minutes: Double,
                    metres: Double? = nil, ascent: Double? = nil) -> DiaryOutingEvidence {
            DiaryOutingEvidence(id: id, source: .health, kind: kind,
                                startedAt: at(daysAgo).addingTimeInterval(-minutes * 60), endedAt: at(daysAgo),
                                durationSeconds: minutes * 60, distanceMetres: metres, ascentMetres: ascent)
        }
        let outings = [
            outing("sample-run-1", .running, 18, minutes: 27 + 40.0 / 60, metres: 5_100, ascent: 35),
            outing("sample-walk-1", .walking, 12, minutes: 125, metres: 10_400, ascent: 180),
            outing("sample-run-2", .running, 9, minutes: 41, metres: 7_200, ascent: 60),
            outing("sample-row-1", .rowing, 5, minutes: 8 + 10.0 / 60, metres: 2_000),
            outing("sample-yoga-1", .yoga, 16, minutes: 20),
            outing("sample-stretch-1", .stretching, 9, minutes: 15),
            outing("sample-yoga-2", .yoga, 2, minutes: 25)
        ]

        let evidence = DiaryEvidence(
            sets: sets, healthOutings: outings,
            bodyMass: { _ in BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured) },
            now: now)
        let standings = DiaryJudge.evaluate(evidence)
        let done = standings.compactMap { standing in
            standing.completion.map { (standing.taskID, $0) }
        }.sorted { $0.1.occurredAt < $1.1.occurredAt }
        let unseen = Set(done.suffix(3).map(\.0))
        let completions = done.map { taskID, completion in
            DiaryBook.StoredCompletion(taskID: taskID, completedAt: completion.occurredAt, summary: completion.summary,
                                       seenAt: unseen.contains(taskID) ? nil : completion.occurredAt)
        }
        return DiaryBook.payload(
            standings: standings, completions: completions,
            claims: [DiaryBook.StoredClaim(diary: "barbell", tier: .easy, claimedAt: at(10))],
            evidenceSince: at(20))
    }
}
