import Foundation
import Testing

@testable import IronroadCore

struct RookVoiceTests {
    private static let tune = [5, 5, 5, 5, 4], full = [5, 5, 5, 5, 5]

    /// Use the real invitation, log and scoring path. Only alter the independent
    /// encounter draws and Rook's preselected sets, never the outcome.
    private func bench(day: Int = 0, ago: Int = 7, load: Double = 80,
                       history: [Int] = Self.tune, rival: [Int] = Self.tune,
                       draw: UInt8 = 0, template: String = "79D0BB3A") -> LiveWorkout {
        let now = Date(timeIntervalSince1970: 1_798_394_400 + Double(day * 86_400))
        let last = now.addingTimeInterval(-Double(ago * 86_400))
        let figures = TrainExerciseFigures(
            templateID: template, title: "Bench Press", entryKind: .weighted,
            shares: [.init(skill: Skill.chest.rawValue, share: 1)],
            rollingBest: .init(exerciseID: template, peak: 100, referenceValue: 100, lastObservation: last),
            lastSets: history.map { LoggedSet(kind: "normal", weightKilograms: load, repetitions: $0) },
            lastDoneAt: last)
        let sets = Self.full.map { LoggedSet(kind: "normal", weightKilograms: load, repetitions: $0) }
        var bytes = UUID().uuid
        bytes.12 = draw
        bytes.13 = draw
        bytes.15 = 1
        var workout = LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "routine", title: "Private title",
            exercises: [.init(templateID: template, title: "Bench Press", notes: "Private note",
                              supersetID: nil, restSeconds: nil, targets: sets)],
            figures: .init(player: TrainPlayerFigures(
                schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 80, energyMultiplier: 0.75,
                trainingMultiplier: 1.5, comebackMultiplier: nil, drinkMultiplier: 1.1, totalsBefore: []),
                           exercises: [figures]), lastXP: nil), id: UUID(uuid: bytes), at: now)
        workout.rookLifts = Dictionary(uniqueKeysWithValues: zip(workout.blocks[0].rows, rival).map { row, reps in
            (row.id.uuidString, RookLift(kilograms: load, reps: reps))
        })
        workout.offerRookMatch()
        return workout
    }

    private func finish(_ draft: LiveWorkout, counts: [Int] = Self.full) throws -> WorkoutFinishSummary {
        var workout = draft
        workout.acceptRookMatch()
        for (index, reps) in counts.enumerated() {
            try workout.log(.repetitions(reps), at: workout.startedAt.addingTimeInterval(Double(index + 1) * 90))
        }
        return WorkoutFinishSummary(workout, finishedAt: workout.startedAt.addingTimeInterval(500))
    }

    private func restored(_ voice: RookVoice) throws -> RookVoice {
        let data = try JSONEncoder().encode(voice)
        #expect(!String(decoding: data, as: UTF8.self).contains("Private"))
        return try JSONDecoder().decode(RookVoice.self, from: data)
    }

    @Test("A run of saved workout wins gets a callback that follows the next result")
    func weather() throws {
        var voice = RookVoice()
        for day in 0..<3 {
            let draft = bench(day: day, history: Self.full)
            _ = voice.afterForge(try finish(draft))
        }
        for (theirs, ours, clue) in [(Self.tune, Self.full, "asking"), (Self.full, Self.tune, "news"), (Self.full, Self.full, "draw")] {
            var fresh = try restored(voice)
            let next = bench(day: 5, history: Self.full, rival: theirs)
            let offer = fresh.offer(for: next)
            #expect(offer?.detail.contains("weather") == true)
            fresh = try restored(fresh)
            let result = fresh.afterForge(try finish(next, counts: ours))
            #expect(result?.headline.contains(clue) == true)
            #expect(result?.replies.isEmpty == true)
            let later = fresh.offer(for: bench(day: 8, history: Self.full))
            #expect(later?.detail.contains("weather") != true)
        }
    }

    @Test("A later settlement on another device ends the local run of wins")
    func newerBook() throws {
        var voice = RookVoice()
        for day in 0..<3 { _ = voice.afterForge(try finish(bench(day: day, history: Self.full))) }
        var workout = bench(day: 5, history: Self.full)
        let settings = RivalSettings(state: .active)
        let payload = TrainStartPayload(schemaVersion: 1, routineID: "routine", title: workout.title,
            exercises: [.init(templateID: workout.blocks[0].templateID, title: "Bench Press", notes: nil,
                              supersetID: nil, restSeconds: nil, targets: workout.blocks[0].rows.map(\.set))],
            figures: workout.figures, lastXP: nil)
        let match = try #require(RivalMatch(payload, settings: settings))
        workout.join(match)
        var profile = RivalProfile(settings: settings, weekStart: workout.startedAt, trainingDays: [], meetingsThisWeek: 1)
        profile.match = match
        profile.keepsakes = RookCollection(owned: [.missingPage], visitorWins: 2, scores: [
            .init(mode: .practice, playedAt: workout.startedAt - 3600, player: 5, rival: 12, outcome: .lost)
        ])
        let offer = voice.offer(for: workout, profile: profile)
        #expect(offer?.headline.hasPrefix("My win") == true)
    }

    @Test("The sign being painted comes before an older five by five encore")
    func finishTheCurrentStory() throws {
        var voice = RookVoice()
        let original = bench()
        _ = voice.offer(for: original)
        let result = voice.afterForge(try finish(original))
        voice.reply(.hum, to: try #require(result))
        _ = voice.afterForge(try finish(bench(day: 2, load: 85, history: Self.full)))
        let rematch = bench(day: 4, history: Self.full, rival: Self.full)
        let offer = voice.offer(for: rematch)
        #expect(offer?.headline.hasPrefix("Your win") == true)
        let payoff = voice.afterForge(try finish(rematch))
        #expect(payoff?.detail.contains("painter") == true)
    }

    @Test("The inn sign follows the previous bout, changes with the rematch and pays off just once")
    func innSign() throws {
        let bouts = [
            (you: Self.full, rival: Self.tune, opening: "Your win", result: "Your name"),
            (you: Self.tune, rival: Self.full, opening: "My win", result: "My name"),
            (you: Self.full, rival: Self.full, opening: "That draw", result: "A draw")
        ]
        for (index, first) in bouts.enumerated() {
            var voice = RookVoice()
            let previous = bench(history: Self.full, rival: first.rival)
            _ = voice.afterForge(try finish(previous, counts: first.you))
            voice = try restored(voice)
            let second = bouts[(index + 1) % bouts.count]
            let rematch = bench(day: 2, history: Self.full, rival: second.rival)
            let opener = voice.offer(for: rematch)
            #expect(opener?.headline.hasPrefix(first.opening) == true && opener?.replies.isEmpty == true)
            let saved = try finish(rematch, counts: second.you)
            let outcome = voice.afterForge(saved)
            #expect(outcome?.headline.hasPrefix(second.result) == true && outcome?.replies.isEmpty == true)
            voice = try restored(voice)
            let replay = voice.afterForge(saved)
            #expect(replay == outcome)
            let quiet = voice.offer(for: bench(day: 3, history: Self.full, draw: 255))
            #expect(quiet == nil)
            let next = bench(day: 4, history: Self.full)
            let payoff = voice.offer(for: next)
            #expect(payoff?.detail.contains("blackboard") == true)
            voice = try restored(voice)
            let reopened = voice.offer(for: next)
            let later = voice.offer(for: bench(day: 5, history: Self.full))
            #expect(reopened == payoff && later?.detail.contains("blackboard") != true)
        }
    }

    @Test("Unattributed old visits and another rival cannot supply a sign or a punchline")
    func isolatedSigns() throws {
        let old = Data(#"{"visits":[{"id":"old","started":0,"finished":true}]}"#.utf8)
        var voice = try JSONDecoder().decode(RookVoice.self, from: old)
        #expect(voice.lastWorkoutID == "old")
        let opener = voice.offer(for: bench(history: Self.full))
        #expect(opener?.headline.contains("win") != true)
        _ = voice.afterForge(try finish(bench(day: 1, history: Self.full)))
        let discarded = voice.offer(for: bench(day: 2, history: Self.full))
        #expect(discarded?.headline.hasPrefix("Your win") == true)
        let withoutResult = voice.offer(for: bench(day: 3, history: Self.full))
        #expect(withoutResult?.detail.contains("blackboard") != true)

        var workout = bench(day: 4, history: Self.full)
        let settings = RivalSettings(state: .active, name: "Slate")
        let payload = TrainStartPayload(schemaVersion: 1, routineID: "routine", title: workout.title,
            exercises: [.init(templateID: workout.blocks[0].templateID, title: "Bench Press", notes: nil,
                              supersetID: nil, restSeconds: nil, targets: workout.blocks[0].rows.map(\.set))],
            figures: workout.figures, lastXP: nil)
        let match = try #require(RivalMatch(payload, settings: settings))
        workout.join(match)
        var profile = RivalProfile(settings: settings, weekStart: workout.startedAt, trainingDays: [], meetingsThisWeek: 1)
        profile.match = match
        let now = workout.startedAt
        let scores: [RookScorebookEntry] = [
            .init(mode: .practice, playedAt: now + 1, player: 10, rival: 50, outcome: .lost),
            .init(mode: .run, playedAt: now - 10, player: 20, rival: 15, outcome: .lost),
            .init(mode: .practice, playedAt: now - 300, player: 84, rival: 84, outcome: .draw)
        ]
        profile.keepsakes = RookCollection(owned: [.missingPage], visitorWins: 2, scores: scores)
        var stranger = try restored(voice)
        let unknown = stranger.offer(for: workout)
        #expect(unknown?.headline.contains("win") != true)
        let page = voice.offer(for: workout, profile: profile)
        #expect(page?.headline.hasPrefix("That draw") == true)
    }

    @Test("One better set remembers the player's actual lift, even after the draft is gone")
    func improvedLift() throws {
        let summary = try finish(bench(load: 82.5, rival: Self.full))
        let saved = try JSONDecoder().decode(WorkoutFinishSummary.self, from: JSONEncoder().encode(summary))
        let lift = try #require(saved.improvedLift)
        #expect(lift.templateID == "79D0BB3A" && lift.title == "Bench Press")
        #expect(lift.sets == 5 && lift.reps == 5 && lift.kilograms == 82.5 && lift.gain == "+1 rep")

        let previous = bench(history: [5, 5, 5, 4, 4])
        let mixed = try finish(previous, counts: [5, 5, 5, 4, 5])
        #expect(mixed.improvedLift?.sets == 1)
        #expect(try finish(previous).improvedLift == nil)
        #expect(try finish(bench(), counts: [4, 5, 5, 5, 5]).improvedLift == nil)
    }

    @Test("A saved improvement earns a star, then the next visit pays it off without a reply")
    func rememberedStar() throws {
        var voice = RookVoice()
        let first = bench(load: 82.5, draw: 112)
        _ = voice.offer(for: first)
        let saved = try finish(first)
        let revealed = voice.afterForge(saved)
        let result = try #require(revealed)
        #expect(result.headline == "82.5 kg × 5." && result.detail.contains("star") && result.replies.isEmpty)
        voice = try restored(voice)
        let replay = voice.afterForge(saved)
        #expect(replay == result)

        let later = bench(day: 7, load: 82.5, history: Self.full)
        let invited = voice.offer(for: later)
        let offer = try #require(invited)
        #expect(offer.headline.contains("82.5 kg × 5") && offer.detail.contains("spider") && offer.replies.isEmpty)
        voice = try restored(voice)
        let reopened = voice.offer(for: later)
        let another = voice.offer(for: bench(day: 8, ago: 8, load: 82.5, history: Self.full))
        #expect(reopened == offer && another?.detail.contains("spider") != true)
    }

    @Test("A wager preview before the warm-up recalls the first agreed working set without revealing a roll")
    func starBeforeWarmUp() throws {
        var voice = RookVoice()
        _ = voice.afterForge(try finish(bench(draw: 112)))
        var next = bench(day: 7, history: Self.full)
        let warm = LoggedSet(kind: "warmup", weightKilograms: 20, repetitions: 5)
        next.blocks[0].rows.insert(.init(id: UUID(), target: warm, set: warm), at: 0)
        let payload = TrainStartPayload(schemaVersion: 1, routineID: "routine", title: next.title,
            exercises: [.init(templateID: next.blocks[0].templateID, title: "Bench Press", notes: nil,
                              supersetID: nil, restSeconds: nil, targets: next.blocks[0].rows.map(\.set))],
            figures: next.figures, lastXP: nil)
        let match = try #require(RivalMatch(payload, settings: RivalSettings(state: .active)))
        next.join(match)
        let ordinary = voice.offer(for: next)
        #expect(ordinary == nil)
        let offer = voice.offer(for: next, previewWager: true)
        #expect(offer?.headline.contains("80 kg × 5") == true && offer?.detail.contains("spider") == true)
        #expect(next.current?.row == next.blocks[0].rows.first?.id && next.rookScore() == nil)
        next.trainSolo()
        let withdrawn = voice.offer(for: next, previewWager: true)
        #expect(withdrawn == nil)
    }

    @Test("No star carries across players, unverified results or mismatched lift history")
    func withheldStar() throws {
        let first = bench(draw: 112)
        let saved = try finish(first)
        let later = bench(day: 7, history: Self.full)
        var voice = RookVoice()
        _ = voice.offer(for: first)
        let pending = WorkoutFinishSummary(workoutID: saved.workoutID, title: saved.title, minutes: saved.minutes,
            sets: saved.sets, lastXP: nil, setsBeaten: 1, skills: saved.skills, hasDistance: false,
            rook: saved.rook, rookStory: saved.rookStory, rookWagerID: "unsettled", improvedLift: saved.improvedLift)
        let invalid = voice.afterForge(pending)
        #expect(invalid == nil && voice.lastWorkoutID == nil)
        var other = try restored(voice)
        _ = voice.afterForge(saved)
        let separate = other.offer(for: later)
        #expect(separate?.detail.contains("spider") != true)
        for changed in [bench(day: 7, load: 85, history: Self.full),
                        bench(day: 7, history: Self.full, template: "another-lift"),
                        bench(day: 7, ago: 8, history: Self.full),
                        bench(day: 7, history: [4, 4, 4, 4, 4]),
                        bench(day: 7, history: Self.full, draw: 255)] {
            var copy = try restored(voice)
            let offer = copy.offer(for: changed)
            #expect(offer?.detail.contains("spider") != true)
        }
    }

    @Test("A real five-by-five turns his joke around, and only this player can answer it")
    func payback() throws {
        var a = RookVoice()
        let start = bench()
        let opener = a.offer(for: start)
        #expect(opener?.headline == "Five, five, five, five… four.")
        a = try restored(a)
        let reopened = a.offer(for: start)
        #expect(reopened == opener)
        let summary = try finish(start)
        let line = a.afterForge(summary)
        let joke = try #require(line)
        #expect(joke.replies == [.spare, .hum])
        #expect(!joke.text.contains("Kinetic"))
        var b = try restored(RookVoice())
        let foreign = b.reply(.hum, to: joke)
        let invalid = a.reply(.sing, to: joke)
        let answered = a.reply(.hum, to: joke)
        let duplicate = a.reply(.spare, to: joke)
        #expect(!foreign && !invalid && answered && !duplicate)
        a = try restored(a)
        #expect(a.lastWorkoutID == summary.workoutID && a.lastReply == .hum)
        #expect(b.lastWorkoutID == nil && b.lastReply == nil)
        let replay = a.afterForge(summary)
        #expect(replay?.text == joke.text && replay?.replies.isEmpty == true)
        let later = bench(day: 6, history: Self.full, rival: Self.full)
        let known = a.offer(for: later)
        let stranger = b.offer(for: later)
        #expect(known?.headline == "I heard you humming." && known != stranger)
    }

    @Test("A later five-by-five at the same weight earns the encore once, with the chosen callback")
    func reunion() throws {
        for reply in [RookReply.hum, .spare] {
            var voice = RookVoice()
            let start = bench()
            _ = voice.offer(for: start)
            let line = voice.afterForge(try finish(start))
            voice.reply(reply, to: try #require(line))
            voice = try restored(voice)
            let heavier = voice.afterForge(try finish(bench(day: 2, load: 82.5, rival: Self.full)))
            #expect(heavier?.benchKilograms == nil)
            let finished = try finish(bench(day: 6, rival: Self.full))
            let encore = voice.afterForge(finished)
            #expect(encore?.daysSincePayback == 6)
            #expect(encore?.isStoryResult == true)
            #expect(encore?.benchKilograms == 80 && encore?.replies == [.wellPlayed, .sing])
            #expect(encore?.headline.hasPrefix(reply == .hum ? "I’ve changed" : "Remember") == true)
            voice.reply(.wellPlayed, to: try #require(encore))
            voice = try restored(voice)
            let replay = voice.afterForge(finished)
            #expect(replay?.daysSincePayback == 6 && replay?.replies == [])
            let again = voice.afterForge(try finish(bench(day: 9, rival: Self.full)))
            #expect(again?.benchKilograms == nil)
        }
    }

    @Test("Only recent matching history qualifies, and quiet visits stay quiet across a relaunch")
    func eligibility() throws {
        for draft in [bench(ago: 11), bench(ago: -1), bench(history: Self.full), bench(template: "another-lift")] {
            var voice = RookVoice()
            let opener = voice.offer(for: draft)
            #expect(opener?.headline != "Five, five, five, five… four.")
        }
        var voice = RookVoice()
        let quiet = bench(draw: 255)
        let first = voice.offer(for: quiet)
        voice = try restored(voice)
        let second = voice.offer(for: quiet)
        let result = voice.afterForge(try finish(quiet))
        #expect(first == nil && second == nil && result == nil)
    }

    @Test("A draw, an unfinished workout or a repeated invitation cannot force the punchline")
    func noManufacturedMiss() throws {
        for counts in [Self.tune, Array(Self.full.prefix(4))] {
            var voice = RookVoice()
            let draft = bench()
            let offer = voice.offer(for: draft)
            let line = voice.afterForge(try finish(draft, counts: counts))
            #expect(line?.replies.isEmpty != false)
            let again = voice.offer(for: bench(day: 7))
            #expect(again?.headline != offer?.headline)
        }
    }
}
