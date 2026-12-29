import Foundation
import Testing
@testable import IronroadCore

@Suite("What an activity's receipt prints")
struct ActivityReceiptWorkingTests {

    private func facts(_ sample: ActivityAwardSample) throws -> [String] {
        try sample.receipt().facts.map { "\($0.label): \($0.value)" }
    }

    private func printed(_ lines: [ActivityXPWorking.Line]) -> [String] {
        lines.map { line in line.xp.map { "\(line.text) = \($0)" } ?? line.text }
    }

    // MARK: - What was measured

    @Test func aRideShowsItsTimeDistanceAndSpeed() throws {
        #expect(try facts(.fastRide) == ["Time: 15:00", "Distance: 15.32 km", "Average speed: 61.3 km/h"])
        #expect(try facts(.referenceRide) == ["Time: 15:00", "Distance: 6.25 km", "Average speed: 25 km/h"])
    }

    @Test func eachActivityReadsItsPaceTheWayItIsUsuallyGiven() throws {
        func sample(_ activity: ActivityType, _ seconds: Double, _ metres: Double) -> ActivityAwardSample {
            ActivityAwardSample(activity: activity, active: seconds, metres: metres, levels: [:])
        }
        #expect(try facts(sample(.running, 1_650, 5_000)) == ["Time: 27:30", "Distance: 5 km", "Average pace: 5:30 per km"])
        #expect(try facts(sample(.walking, 2_000, 2_800)) == ["Time: 33:20", "Distance: 2.8 km", "Average pace: 11:54 per km"])
        #expect(try facts(sample(.walking, 600, 750)) == ["Time: 10:00", "Distance: 750 m", "Average pace: 13:20 per km"])
        #expect(try facts(sample(.hiking, 11_100, 15_000)) == ["Time: 3:05:00", "Distance: 15 km", "Average pace: 12:20 per km"])
        #expect(try facts(sample(.rowing, 300, 1_000)) == ["Time: 5:00", "Distance: 1,000 m", "Average pace: 2:30 per 500 m"])
        #expect(try facts(sample(.swimming, 900, 750)) == ["Time: 15:00", "Distance: 750 m", "Average pace: 2:00 per 100 m"])
        #expect(try facts(sample(.elliptical, 1_200, 3_000)) == ["Time: 20:00", "Distance: 3 km"])
    }

    @Test func powerIsShownWhenItWasRecorded() throws {
        let ride = ActivityAwardSample(activity: .cycling, active: 900, watts: 187.4, levels: [:])
        #expect(try facts(ride) == ["Time: 15:00", "Average power: 187 W"])
    }

    /// Health's own duration leaves pauses out, so a long stop shows here and
    /// nowhere else on the receipt.
    @Test func theWholeOutingIsNamedOnceItRunsAMinutePastTheMovingTime() throws {
        var ride = ActivityAwardSample.referenceRide
        ride.elapsed = 1_500
        #expect(try facts(ride) == ["Time: 15:00", "Total time: 25:00", "Distance: 6.25 km", "Average speed: 25 km/h"])
        ride.elapsed = 959
        #expect(try facts(ride).contains { $0.hasPrefix("Total time") } == false)
        ride.elapsed = 960
        #expect(try facts(ride).contains("Total time: 16:00"))
    }

    @Test func anActivityWithNoMovingTimeShowsItsWholeTime() throws {
        let walk = ActivityAwardSample(activity: .walking, elapsed: 1_800, levels: [:])
        #expect(try facts(walk) == ["Time: 30:00"])
    }

    @Test func missingOrUnreadableMeasurementsAreLeftOut() throws {
        func receipt(_ measurements: ActivityMeasurementsPayload?) -> ActivityReceiptPayload {
            ActivityReceiptPayload(
                activityID: "activity-health-a", activity: .cycling, title: "Cycling", method: .performanceDistance,
                explanation: "", evidenceLabel: "Measured", speedFactor: nil, credited: [], sources: [], sourcesLine: "",
                revisions: [], question: nil, settled: true, finds: [], measurements: measurements)
        }
        func measured(active: Double?, metres: Double?, watts: Double?) -> ActivityMeasurementsPayload {
            ActivityMeasurementsPayload(startedAt: nil, endedAt: ActivityAwardSample.endedAt, activeSeconds: active,
                                        elapsedSeconds: nil, distanceMetres: metres, averageWatts: watts)
        }
        #expect(receipt(nil).facts.isEmpty)
        #expect(receipt(nil).factsLine == nil)
        #expect(receipt(measured(active: 0, metres: -4, watts: .infinity)).facts.isEmpty)
        #expect(receipt(measured(active: .greatestFiniteMagnitude, metres: 6_250, watts: 0)).facts.map(\.kind) == [.distance])
        #expect(receipt(measured(active: 900, metres: nil, watts: nil)).factsLine == "15:00")
    }

    @Test func theWatchGetsTheSameFactsOnOneLine() throws {
        #expect(try ActivityAwardSample.fastRide.receipt().factsLine == "15:00 · 15.32 km · 61.3 km/h")
        var ride = ActivityAwardSample.fastRide
        ride.elapsed = 1_500
        #expect(try ride.receipt().factsLine == "15:00 · 15.32 km · 61.3 km/h")
    }

    // MARK: - What each skill received

    @Test func theSkillRowsAreTheTilesWithTheirMuscleMemoryNamed() throws {
        let sample = ActivityAwardSample.fastRide
        let receipt = try sample.receipt()
        let rows = receipt.credits(bonus: sample.bonus)
        #expect(rows.map(\.displayName) == ["Quads", "Glutes", "Endurance"])
        #expect(rows.map { XPFormat.whole($0.xp) } == ["10,010", "11,905", "16,544"])
        #expect(rows.map(\.muscleMemoryXP) == [0, 0, 277])
        #expect(rows.map(\.xp) == WorkoutSkillTileFigure.figures(attributions: receipt.credited, bonus: sample.bonus).map(\.attribution.xp))
    }

    @Test func underAHevyExerciseTheRowsStayEarnedOnly() throws {
        let receipt = try ActivityAwardSample.fastRide.receipt()
        let rows = receipt.credits(bonus: nil)
        #expect(rows.map { XPFormat.whole($0.xp) } == ["10,010", "11,905", "16,267"])
        #expect(rows.allSatisfy { $0.muscleMemoryXP == 0 })
    }

    // MARK: - How it was worked out

    @Test func aFastRideIsWorkedOutToItsHeadlineTotal() throws {
        let sample = ActivityAwardSample.fastRide
        let working = try #require(try sample.receipt().working(bonus: sample.bonus))
        #expect(printed(working.steps) == [
            "15.32 km at the 25 km/h reference takes 36.76 minutes",
            "36.76 minutes at 210 XP a minute = 7719",
            "Full speed bonus for 37.5 km/h or faster, × 1.5 = 11578"
        ])
        #expect(printed(working.credits) == [
            "Endurance: all of it, × 1.405 for level 21 = 16267",
            "Endurance: muscle memory = 277",
            "Quads: 33% (3,821 XP), × 2.62 for level 42 = 10010",
            "Glutes: 33% (3,821 XP), × 3.116 for level 48 = 11905"
        ])
        #expect(working.total == 38_459)
        #expect(working.credits.compactMap(\.xp).reduce(0, +) == 38_459)
        #expect(working.notes == [
            "Levels are the ones you held just before this activity.",
            "Energy does not change XP from Apple Health.",
            "Figures here are rounded, so they can differ slightly from the rows above or from working it out by hand."
        ])
    }

    @Test func aGearLedRideIsWorkedOutToItsHeadlineTotalToo() throws {
        var sample = ActivityAwardSample.fastRide
        sample.version = .v9
        let working = try #require(try sample.receipt().working(bonus: sample.bonus))
        #expect(printed(working.credits) == [
            "Endurance: all of it, × 1.405 for level 21 = 16267",
            "Endurance: muscle memory = 277",
            "Quads: 8.3% (955 XP), × 1.72 for level 42 = 1643",
            "Glutes: 8.3% (955 XP), × 1.94 for level 48 = 1853"
        ])
        #expect(working.credits.compactMap(\.xp).reduce(0, +) == working.total)
    }

    @Test func gearWornThatDayIsAStepOfItsOwn() throws {
        var sample = ActivityAwardSample.fastRide
        sample.version = .v9
        sample.gear = [.endurance: 1.2055313936640002] // all five Fellrunner pieces
        let working = try #require(try sample.receipt().working(bonus: sample.bonus))
        #expect(printed(working.credits) == [
            "Endurance: all of it, × 1.206 for your gear, × 1.405 for level 21 = 19611",
            "Endurance: muscle memory = 277",
            "Quads: 8.3% (955 XP), × 1.72 for level 42 = 1643",
            "Glutes: 8.3% (955 XP), × 1.94 for level 48 = 1853"
        ])
        #expect(working.credits.compactMap(\.xp).reduce(0, +) == working.total)
        #expect(working.notes == [
            "Levels are the ones you held just before this activity.",
            "Gear counts as you wore it when this activity arrived.",
            "Energy does not change XP from Apple Health.",
            "Figures here are rounded, so they can differ slightly from the rows above or from working it out by hand."
        ])
    }

    /// An app from before the gear reads everything but the gear.
    @Test func anAppThatDoesNotKnowTheGearHidesTheSum() throws {
        var sample = ActivityAwardSample.fastRide
        sample.version = .v9
        sample.gear = [.endurance: 1.2]
        let basis = try #require(try sample.basis())
        #expect(basis.multipliesOut)
        #expect(basis.skills.map { $0.gearMultiplier != nil } == [true, false, false])
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(basis)) as? [String: Any])
        var skills = try #require(json["skills"] as? [[String: Any]])
        skills[0].removeValue(forKey: "gearMultiplier")
        json["skills"] = skills
        let old = try JSONDecoder().decode(ActivityXPBasisPayload.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!old.multipliesOut)
    }

    @Test func aMuscleCatchingUpHasItsBonusNamed() throws {
        let sample = ActivityAwardSample.behind(version: .v9)
        let working = try #require(try sample.receipt().working(bonus: sample.bonus))
        #expect(printed(working.credits) == [
            "Endurance: all of it, × 1.405 for level 21 = 16267",
            "Endurance: muscle memory = 277",
            "Quads: 8.3% (955 XP), × 1.118 for level 17, × 1.701 neglect bonus = 1816",
            "Glutes: 8.3% (955 XP), × 2.02 for level 50 = 1930"
        ])
        #expect(working.credits.compactMap(\.xp).reduce(0, +) == working.total)
        #expect(working.notes == [
            "Levels are the ones you held just before this activity.",
            "A muscle more than 10 levels below your lifting average earns a neglect bonus until it closes the gap.",
            "Energy does not change XP from Apple Health.",
            "Figures here are rounded, so they can differ slightly from the rows above or from working it out by hand."
        ])
    }

    @Test func underAHevyExerciseTheSumLeavesMuscleMemoryOut() throws {
        let working = try #require(try ActivityAwardSample.fastRide.receipt().working(bonus: nil))
        #expect(!working.credits.contains { $0.text.contains("muscle memory") })
        #expect(working.total == 38_182)
        #expect(working.credits.compactMap(\.xp).reduce(0, +) == 38_182)
    }

    @Test func aRideAtTheReferenceNeedsNoSpeedLine() throws {
        let working = try #require(try ActivityAwardSample.referenceRide.receipt().working(bonus: []))
        #expect(printed(working.steps) == [
            "6.25 km at the 25 km/h reference takes 15 minutes", "15 minutes at 210 XP a minute = 3150"
        ])
    }

    private func lastStep(_ sample: ActivityAwardSample) throws -> String? {
        try printed(#require(try sample.receipt().working(bonus: [])).steps).last
    }

    @Test func goingFasterOrSlowerThanTheReferenceIsNamedInTheActivitysOwnUnits() throws {
        func ride(_ metres: Double) -> ActivityAwardSample {
            ActivityAwardSample(activity: .cycling, active: 900, metres: metres, levels: [:])
        }
        // 28.32 km/h: 16.992 minutes × 210 × 1.1328.
        #expect(try lastStep(ride(7_080)) == "Speed bonus for averaging 28.3 km/h, × 1.133 = 4042")
        #expect(try lastStep(ride(5_000)) == "Averaging 20 km/h, slower than the reference, × 0.8 = 2016")
        #expect(try lastStep(ride(1_000)) == "Lowest rate, for 10 km/h or slower, × 0.4 = 202")
        let run = ActivityAwardSample(activity: .running, active: 1_200, metres: 6_000, levels: [:])
        #expect(try lastStep(run) == "Full speed bonus for 4:00 per km or faster, × 1.5 = 11340")
        let walk = ActivityAwardSample(activity: .walking, active: 2_000, metres: 2_800, levels: [:])
        #expect(try printed(#require(try walk.receipt().working(bonus: [])).steps) == [
            "2.8 km at the 10:43 per km reference takes 30 minutes", "30 minutes at 70 XP a minute = 2100",
            "Averaging 11:54 per km, slower than the reference, × 0.9 = 1890"
        ])
    }

    @Test func aPowerScoredRideIsWorkedOutFromItsWatts() throws {
        func ride(_ watts: Double) -> ActivityAwardSample {
            ActivityAwardSample(activity: .cycling, active: 900, watts: watts, levels: [:])
        }
        #expect(try printed(#require(try ride(187).receipt().working(bonus: [])).steps) == [
            "15 minutes at 140 XP a minute = 2100", "187 W against the 150 W reference, × 1.158 = 2433"
        ])
        #expect(try lastStep(ride(700)) == "Full power bonus for 506 W or more, × 2.25 = 4725")
        #expect(try lastStep(ride(5)) == "Lowest rate, for 10 W or less, × 0.16 = 336")
        #expect(try lastStep(ride(150)) == "15 minutes at 140 XP a minute = 2100")
    }

    @Test func anActivityWithoutPaceSaysWhatItWasScoredFrom() throws {
        let walk = ActivityAwardSample(activity: .walking, active: 2_000, levels: [:])
        #expect(try printed(#require(try walk.receipt().working(bonus: [])).steps) == [
            "33.33 minutes at 70 XP a minute = 2333", "Estimated from time alone, so 50% counts = 1167"
        ])
        let tennis = ActivityAwardSample(activity: .tennis, active: 1_800, heartRateBaseXP: 2_000, levels: [.conditioning: 60])
        let tennisWorking = try #require(try tennis.receipt().working(bonus: []))
        #expect(printed(tennisWorking.steps) == ["Scored from heart rate in Apple Health = 2000"])
        #expect(printed(tennisWorking.credits) == ["Conditioning: all of it, × 4.306 for level 60 = 8612"])
        let pilates = ActivityAwardSample(activity: .pilates, active: 1_800, levels: [.core: 40, .flexibility: 10])
        let pilatesWorking = try #require(try pilates.receipt().working(bonus: []))
        #expect(printed(pilatesWorking.steps) == ["Minutes practised, on the Flexibility curve = 2040"])
        #expect(printed(pilatesWorking.credits) == [
            "Core: 50% (1,020 XP), × 2.469 for level 40 = 2518", "Flexibility: 50% (1,020 XP), × 1.092 for level 10 = 1114"
        ])
    }

    @Test func aBonusWeekendAndEnergyAreTheirOwnSteps() throws {
        var row = ActivityAwardSample(activity: .rowing, source: .hevy, active: 300, metres: 1_000, levels: [:])
        row.weekend = 1.5
        row.energy = 0.75
        let working = try #require(try row.receipt().working(bonus: nil))
        #expect(printed(working.steps) == [
            "1,000 m at the 2:30 per 500 m reference takes 5 minutes", "5 minutes at 140 XP a minute = 700",
            "Bonus weekend, × 1.5 = 1050", "Energy multiplier, × 0.75 = 788"
        ])
        #expect(!working.notes.contains("Energy does not change XP from Apple Health."))
    }

    @Test func aComebackIsAStepBetweenTheWeekendAndEnergy() throws {
        var row = ActivityAwardSample(activity: .rowing, source: .hevy, active: 300, metres: 1_000, levels: [:])
        row.weekend = 1.5
        row.comeback = 2
        row.energy = 0.75
        #expect(try printed(#require(try row.receipt().working(bonus: nil)).steps) == [
            "1,000 m at the 2:30 per 500 m reference takes 5 minutes", "5 minutes at 140 XP a minute = 700",
            "Bonus weekend, × 1.5 = 1050", "Comeback bonus, × 2 = 2100", "Energy multiplier, × 0.75 = 1575"
        ])
    }

    /// Each skill's share is a share of the doubled XP the steps come to.
    @Test func aDoubledRideIsWorkedOutToItsHeadlineTotal() throws {
        var ride = ActivityAwardSample.referenceRide
        ride.comeback = 2
        let working = try #require(try ride.receipt().working(bonus: []))
        #expect(printed(working.steps) == [
            "6.25 km at the 25 km/h reference takes 15 minutes", "15 minutes at 210 XP a minute = 3150", "Comeback bonus, × 2 = 6300"
        ])
        #expect(printed(working.credits) == [
            "Endurance: all of it, × 1.405 for level 21 = 8851",
            "Quads: 33% (2,079 XP), × 2.62 for level 42 = 5447",
            "Glutes: 33% (2,079 XP), × 3.116 for level 48 = 6477"
        ])
        #expect(working.total == 20_775)
    }

    @Test func aSingleMinuteIsNotAPlural() throws {
        let minute = ActivityAwardSample(activity: .walking, active: 60, levels: [:])
        #expect(try printed(#require(try minute.receipt().working(bonus: [])).steps).first == "1 minute at 70 XP a minute = 70")
    }

    @Test func theLinesAlwaysAddUpToTheTotalTheScreenShows() throws {
        for step in 0..<400 {
            var ride = ActivityAwardSample.fastRide
            ride.metres = 1_200 + Double(step) * 37.77
            ride.levels = [.endurance: 1 + step % 99, .quads: 1 + (step * 7) % 99, .glutes: 1 + (step * 13) % 99]
            ride.muscleMemory = [.endurance: Double(step) * 0.77, .glutes: Double(step % 9) * 1.13]
            ride.comeback = step % 2 == 0 ? nil : 2
            let receipt = try ride.receipt()
            let working = try #require(try ride.receipt().working(bonus: ride.bonus), "step \(step)")
            let headline = receipt.credited.reduce(0) { $0 + $1.xp }
                + WorkoutSkillTileFigure.bonusXP(attributions: receipt.credited, bonus: ride.bonus)
            #expect(working.credits.compactMap(\.xp).reduce(0, +) == working.total, "step \(step)")
            #expect(XPFormat.whole(working.total) == XPFormat.whole(headline), "step \(step)")
            for row in receipt.credits(bonus: ride.bonus) {
                #expect(row.muscleMemoryXP >= 0)
                #expect(Double(row.muscleMemoryXP) <= row.xp.rounded(.toNearestOrEven), "step \(step) \(row.skill)")
            }
        }
    }

    // MARK: - No sum rather than a wrong one

    @Test func aReceiptWhoseRowsTheSumDoesNotExplainShowsNoSum() throws {
        let sample = ActivityAwardSample.fastRide
        let receipt = try sample.receipt()
        #expect(receipt.working(bonus: sample.bonus) != nil)
        #expect(try sample.receipt(withBasis: false).working(bonus: sample.bonus) == nil)
        #expect(receipt.working(bonus: [.init(skill: .endurance, xp: 300)]) == nil, "muscle memory the sum does not hold")
        #expect(receipt.working(bonus: []) == nil, "tiles without the muscle memory the sum holds")

        func crediting(_ credited: [WorkoutXPAttributionPayload]) -> ActivityReceiptPayload {
            ActivityReceiptPayload(
                activityID: receipt.activityID, activity: receipt.activity, title: receipt.title, method: receipt.method,
                explanation: receipt.explanation, evidenceLabel: receipt.evidenceLabel, speedFactor: receipt.speedFactor,
                credited: credited, sources: receipt.sources, sourcesLine: receipt.sourcesLine, revisions: [],
                question: nil, settled: true, finds: [], measurements: receipt.measurements, basis: receipt.basis)
        }
        #expect(crediting(receipt.credited).working(bonus: sample.bonus) != nil)
        #expect(crediting(receipt.credited.map { .init(skill: $0.skill, displayName: $0.displayName, xp: $0.xp + 1) })
            .working(bonus: sample.bonus) == nil)
        #expect(crediting(Array(receipt.credited.dropLast())).working(bonus: sample.bonus) == nil)
        #expect(crediting(receipt.credited + [.init(skill: .back, xp: 3)]).working(bonus: sample.bonus) == nil)
    }

    /// A newer server may multiply by something this app has no line for. The
    /// lines it can show would then fall short of the row, so it shows none.
    @Test func aStepThisAppCannotShowHidesTheSum() throws {
        let receipt = try ActivityAwardSample.fastRide.receipt()
        let basis = try #require(receipt.basis)
        func paying(_ extra: Double, pace: Double? = 1.5) -> ActivityReceiptPayload {
            ActivityReceiptPayload(
                activityID: receipt.activityID, activity: receipt.activity, title: receipt.title, method: receipt.method,
                explanation: "", evidenceLabel: "", speedFactor: nil,
                credited: receipt.credited.map { .init(skill: $0.skill, displayName: $0.displayName, xp: $0.xp * extra) },
                sources: receipt.sources, sourcesLine: "", revisions: [], question: nil, settled: true, finds: [],
                measurements: receipt.measurements,
                basis: ActivityXPBasisPayload(
                    scoringVersion: 8, minuteXP: basis.minuteXP,
                    referenceSpeedMetresPerSecond: basis.referenceSpeedMetresPerSecond, referenceWatts: nil,
                    creditedMinutes: basis.creditedMinutes, measuredPaceFactor: basis.measuredPaceFactor, paceFactor: pace,
                    estimateShare: nil, baseXP: basis.baseXP, weekendMultiplier: 1, energyMultiplier: 1,
                    skills: basis.skills.map { line in
                        .init(skill: line.skill, share: line.share, baseXP: line.baseXP, levelBefore: line.levelBefore,
                              levelMultiplier: line.levelMultiplier, earnedXP: line.earnedXP * extra, muscleMemoryXP: 0)
                    }))
        }
        #expect(paying(1).working(bonus: nil) != nil)
        #expect(paying(1.1).working(bonus: nil) == nil, "each skill earned more than its line says")
        #expect(paying(1, pace: 1.4).working(bonus: nil) == nil, "the minutes do not come to the base")
    }

    /// The comeback doubles the whole ride, so it is a step before the skills
    /// are paid. Catching up belongs to one skill, so it stays on its line.
    @Test func aComebackAndCatchingUpAreNamedApart() throws {
        var ride = ActivityAwardSample.behind(version: .v9)
        ride.comeback = 2
        let working = try #require(try ride.receipt().working(bonus: ride.bonus))
        #expect(printed(working.steps).contains { $0.hasPrefix("Comeback bonus, × 2") })
        #expect(printed(working.credits).contains("Quads: 8.3% (1,910 XP), × 1.118 for level 17, × 1.701 neglect bonus = 3633"))
    }

    /// An app from before the neglect bonus reads everything but the bonus.
    @Test func anAppThatDoesNotKnowTheNeglectBonusHidesTheSum() throws {
        let sample = ActivityAwardSample.behind(version: .v9)
        let sent = try JSONEncoder().encode(sample.receipt())
        #expect(try JSONDecoder().decode(ActivityReceiptPayload.self, from: sent).working(bonus: sample.bonus) != nil)
        let text = String(decoding: sent, as: UTF8.self)
        #expect(text.contains("\"neglectMultiplier\""))
        let older = Data(text.replacingOccurrences(of: "\"neglectMultiplier\"", with: "\"unknownToThisApp\"").utf8)
        let receipt = try JSONDecoder().decode(ActivityReceiptPayload.self, from: older)
        #expect(receipt.basis?.skills.count == 3)
        #expect(receipt.working(bonus: sample.bonus) == nil)
    }

    /// An app installed before the comeback had a line does not know the factor
    /// the server now sends. The figures it can show fall short of the rows, so
    /// it goes on showing the activity with no sum.
    @Test func anAppThatDoesNotKnowTheComebackShowsNoSum() throws {
        var ride = ActivityAwardSample.fastRide
        ride.comeback = 2
        let receipt = try ride.receipt()
        #expect(receipt.working(bonus: ride.bonus) != nil)

        var sent = try #require(try JSONSerialization.jsonObject(with: APIJSONCoding.encode(receipt)) as? [String: Any])
        var basis = try #require(sent["basis"] as? [String: Any])
        #expect(basis.removeValue(forKey: "comebackMultiplier") != nil)
        sent["basis"] = basis
        let older = try APIJSONCoding.decode(ActivityReceiptPayload.self, from: JSONSerialization.data(withJSONObject: sent))
        #expect(older.basis != nil)
        #expect(older.working(bonus: ride.bonus) == nil)
        #expect(older.facts == receipt.facts)
        #expect(older.credits(bonus: ride.bonus) == receipt.credits(bonus: ride.bonus))
    }

    /// Every line a receipt can print is held to the rules its fixed strings
    /// are, and a line of its own never repeats the explanation's phrase.
    @Test func everyLineKeepsToTheAppsOwnWords() throws {
        var bonusRow = ActivityAwardSample(activity: .rowing, source: .hevy, active: 290, metres: 1_000, levels: [.back: 12])
        bonusRow.weekend = 1.5
        bonusRow.comeback = 2
        bonusRow.energy = 1.1
        let samples: [ActivityAwardSample] = [
            .fastRide, .referenceRide, bonusRow, .behind(version: .v9),
            .init(activity: .cycling, active: 900, elapsed: 1_800, watts: 187, levels: [.quads: 60]),
            .init(activity: .cycling, active: 900, watts: 900, levels: [:]),
            .init(activity: .cycling, active: 900, watts: 4, levels: [:]),
            .init(activity: .running, active: 1_700, metres: 5_000, levels: [.hamstrings: 33]),
            .init(activity: .swimming, active: 1_200, metres: 400, levels: [:]),
            .init(activity: .hiking, active: 9_000, metres: 9_000, levels: [:]),
            .init(activity: .golf, active: 9_000, metres: 9_000, levels: [:]),
            .init(activity: .tennis, active: 1_800, heartRateBaseXP: 2_000, levels: [:]),
            .init(activity: .yoga, active: 1_800, levels: [:]), .init(activity: .pilates, active: 1_800, levels: [:])
        ]
        for sample in samples {
            let receipt = try sample.receipt()
            let working = try #require(receipt.working(bonus: sample.bonus), "\(sample.activity)")
            let lines = receipt.facts.flatMap { [$0.label, $0.value] }
                + (working.steps + working.credits).map(\.text) + working.notes
            for line in lines {
                #expect(DisplayCopyPolicy.violations(in: line, context: "activities").isEmpty, "\(line)")
                #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
                #expect(!line.contains("reference pace"), "\(line)")
            }
        }
    }
}
