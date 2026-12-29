import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// One player, an iPhone and an iPad, and a server that lets one of them keep
/// the Energy. Times are hours after 18:00 in London on Friday 20 November 2026.
@Suite("Energy on two devices")
@MainActor
struct PhoneEnergyOnTwoDevicesTests {
    @Test("A new iPad shows the iPhone's Energy and tells the server nothing")
    func aNewDeviceFollows() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(2, pair.iPad)
        #expect(pair.iPad.store.balance == 40)
        #expect(pair.iPad.store.followedAsOf == pair.time(1))
        #expect(pair.iPhone.store.followedAsOf == nil)
        #expect(await pair.server.devicesHeard == [pair.iPhone.store.deviceSnapshot.storeInstanceID])
        // It began today with another device's figure, not at 100 with a change.
        #expect(pair.iPad.store.recentRows.map(\.kind) == [.carriedOver])
        #expect(pair.iPad.store.recentEntries.isEmpty)
    }

    @Test("The iPad takes over once the iPhone has been quiet, and the iPhone then follows")
    func takingOver() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(8.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf != nil) // seven and a half hours
        await pair.at(15.5, pair.iPad)
        // Five points of rest and one standard night.
        #expect(pair.iPad.store.balance == 69)
        #expect(pair.iPad.store.followedAsOf == nil)
        await pair.at(15.6, pair.iPhone)
        #expect(pair.iPhone.store.balance == 69)
        #expect(pair.iPhone.store.followedAsOf == pair.time(15.5))
        let iPad = pair.iPad.store.deviceSnapshot.storeInstanceID
        #expect(await pair.server.devicesHeard.last == iPad)
        // The next workout costs the same on both.
        await pair.server.train("Run", endedAt: pair.time(17), cost: 20)
        await pair.at(17.1, pair.iPhone)
        await pair.at(17.1, pair.iPad)
        #expect(pair.iPhone.store.balance == 49 && pair.iPad.store.balance == 49)
        #expect(await pair.server.devicesHeard.last == iPad)
    }

    @Test("Only the device that keeps the Energy answers for a workout, from the figure it carried on")
    func onlyTheKeeperAnswers() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(2, pair.iPad)
        await pair.server.train("Push", endedAt: pair.time(4), cost: 20, asks: true)
        await pair.at(4.1, pair.iPad)
        #expect(pair.iPad.store.balance == 21) // one point of rest, then the workout
        #expect(await pair.server.answers.isEmpty)
        // The iPhone stays at home. By the morning the iPad may speak, for the
        // evening's workout too.
        await pair.at(15.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        await pair.server.train("Class", endedAt: pair.time(18), cost: 20, asks: true)
        await pair.at(18.1, pair.iPad)
        let answers = await pair.server.answers
        #expect(answers["Class"] == 49)
        #expect(answers["Push"] == 41)
    }

    @Test("A device without last night's sleep waits eight hours, then counts a standard night")
    func aDeviceWithoutTheNight() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.server.sayTheKeeperMeasuresSleep()
        await pair.at(8.9, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == pair.time(1))
        await pair.at(15.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(pair.iPad.store.balance == 69) // five points of rest and one standard night
    }

    @Test("Until then it says that the night isn't counted yet")
    func theNightIsMissing() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(6, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(6)))
        await pair.server.sayTheKeeperMeasuresSleep()
        await pair.at(13.5, pair.iPad) // half past seven in the morning
        #expect(pair.iPad.store.followedAsOf == pair.time(6))
        #expect(pair.iPad.store.followedNightIsMissing)
        #expect(pair.iPad.store.sleepTitle == "In your latest reading")
        // An iPhone in this position tells its Watch the same.
        #expect(pair.iPad.store.deviceSnapshot.sleepIsInLatestReading && !pair.iPhone.store.deviceSnapshot.sleepIsInLatestReading)
        #expect(pair.iPad.store.balance == 44) // rest only: it invents no night
        await pair.at(14.1, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil && !pair.iPad.store.followedNightIsMissing)
        #expect(pair.iPad.sleeps == [true])
    }

    @Test("A reading from just before 07:00 may already hold the night, so the iPad does not say it is missing")
    func anEarlyRiser() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(12.8, pair.iPhone) // ten to seven
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(12.8)))
        await pair.server.sayTheKeeperMeasuresSleep()
        await pair.at(13.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == pair.time(12.8))
        #expect(!pair.iPad.store.followedNightIsMissing)
    }

    @Test("A standard night already owed is counted when sleep is switched off again")
    func sleepSwitchedOffWithANightOwed() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.iPad.turnSleepOn(at: pair.time(0))
        await pair.at(0, pair.iPad)
        await pair.server.train("Legs", endedAt: pair.time(0.5), cost: 60)
        await pair.at(12.9, pair.iPad)
        #expect(pair.iPad.sleeps.isEmpty)
        // Still open at five past seven, with nothing to refresh it.
        pair.clock.value = pair.time(13.1)
        await pair.server.itIsNow(pair.time(13.1))
        await pair.iPad.store.setSleepRecoveryEnabled(false)?.value
        await pair.iPad.open()
        #expect(pair.iPad.sleeps == [true])
    }

    /// The iPhone measured a night once, and now reports each evening by itself
    /// from a drawer, with none.
    @Test("An iPhone in a drawer does not drain the iPad")
    func aDrawerDoesNotDrainTheIPad() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.iPhone.turnSleepOn(at: pair.time(0))
        try await pair.trainOnTheIPhone()
        pair.iPhone.nights.value = [pair.night(from: 5, to: 13)]
        await pair.at(14, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(14)))
        #expect(await pair.server.lastSleepSource == .measured)
        for evening in [25.0, 49, 73] {
            await pair.at(evening, pair.iPhone)
            try #require(await pair.server.uploads(atLeast: 1, from: pair.time(evening)))
            await pair.at(evening + 13, pair.iPad) // eight in the morning
            #expect(pair.iPad.store.followedAsOf == nil)
            #expect((pair.iPad.store.balance ?? 0) >= 90)
            try #require(await pair.server.uploads(atLeast: 1, from: pair.time(evening + 13)))
        }
    }

    @Test("On its own, a device with sleep on and nothing in Health counts standard nights until the first real one")
    func aloneWithNothingInHealth() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.iPad.turnSleepOn(at: pair.time(0))
        await pair.at(0, pair.iPad)
        await pair.server.train("Legs", endedAt: pair.time(0.5), cost: 60)
        await pair.at(1, pair.iPad)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(1)))
        #expect(await pair.server.lastSleepSource == .assumed)
        await pair.at(14, pair.iPad)
        #expect(pair.iPad.sleeps == [true])
        #expect(pair.iPad.store.sleepState == .enabledNoData)
        // The second night is real, but 07:00 came before Health showed it.
        pair.iPad.nights.value = [pair.night(from: 29, to: 36.5)]
        await pair.at(38, pair.iPad)
        #expect(pair.iPad.sleeps == [true, true])
        pair.iPad.nights.value.append(pair.night(from: 53, to: 60.5))
        await pair.at(62, pair.iPad)
        #expect(pair.iPad.sleeps == [true, true, false])
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(62)))
        #expect(await pair.server.lastSleepSource == .measured)
    }

    @Test("A device that is only behind catches up, and says nothing was changed for it")
    func beingBehindIsNotDisagreeing() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(2, pair.iPad)
        await pair.server.train("Run", endedAt: pair.time(5), cost: 20)
        await pair.at(9, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 2, from: pair.time(1)))
        await pair.at(9.1, pair.iPad)
        #expect(pair.iPad.store.balance == pair.iPhone.store.balance)
        #expect(pair.iPad.store.followedAsOf == pair.time(9))
        #expect(!pair.iPad.store.followedNightIsMissing)
        #expect(pair.iPad.store.recentRows.filter { $0.kind != .change }.map(\.kind) == [.carriedOver])
        #expect(pair.iPad.store.recentEntries.contains { $0.kind == .workout })
    }

    @Test("A workout that reaches the server late is counted once and changes nothing each time the page opens")
    func aLateWorkout() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.server.train("Late", endedAt: pair.time(0.9), cost: 20)
        for hour in [1.5, 1.6, 1.7] {
            await pair.at(hour, pair.iPad)
            #expect(pair.iPad.store.balance == 20)
            #expect(pair.iPad.store.recentRows.map(\.id).filter { $0 == "workout:Late" }.count == 1)
            #expect(pair.iPad.store.recentRows.filter { $0.kind != .change }.map(\.kind) == [.carriedOver])
        }
        await pair.at(2, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(2)))
        await pair.at(2.1, pair.iPad)
        #expect(pair.iPad.store.balance == pair.iPhone.store.balance)
        #expect(pair.iPad.store.followedAsOf == pair.time(2))
        #expect(pair.iPad.store.recentRows.filter { $0.kind != .change }.map(\.kind) == [.carriedOver])
    }

    @Test("If only that question fails, a device the server knows carries on as before")
    func oneFailedQuestion() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.server.answerReading(with: 503)
        await pair.server.train("Run", endedAt: pair.time(4), cost: 20, asks: true)
        await pair.at(4.1, pair.iPhone)
        #expect(await pair.server.answers["Run"] == 41)
        #expect(await pair.server.uploads(atLeast: 1, from: pair.time(4.1)))
    }

    @Test("A take-over the server refuses leaves the device following, not guessing")
    func aRefusedTakeOver() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.server.refuseTakeOvers(true)
        await pair.at(15.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == pair.time(1))
        #expect(await pair.server.devicesHeard.count == 1)
        #expect(pair.iPad.store.errorMessage == nil)
        await pair.server.refuseTakeOvers(false)
        await pair.at(15.6, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(pair.iPad.store.balance == 69)
    }

    @Test("Energy below zero carries over to a device that has never read the rules")
    func debtCarriesOver() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone(costs: [35, 35, 35, 35])
        await pair.at(2, pair.iPad)
        #expect(pair.iPad.store.balance == -25)
        #expect(pair.iPad.store.errorMessage == nil)
    }

    @Test("Until the server says what the player's Energy is, a new device shows none")
    func silentUntilTheServerAnswers() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.server.answerReading(with: 503)
        // Quiet for so long that an ordinary upload would be let in.
        await pair.at(40, pair.iPad)
        #expect(!pair.iPad.store.isKnown)
        #expect(await pair.server.devicesHeard.count == 1)
        await pair.server.answerReading(with: 200)
        await pair.at(40.1, pair.iPad)
        #expect(pair.iPad.store.isKnown)
        #expect(pair.iPad.store.errorMessage == nil)
        #expect(pair.iPad.store.recentRows.contains { $0.kind == .carriedOver })
        await pair.at(40.2, pair.iPhone)
        #expect(pair.iPhone.store.followedAsOf == pair.time(40.1))
        #expect(pair.iPhone.store.balance == pair.iPad.store.balance)
    }

    @Test("With a server from before keepers one device works as it always did, and a follower stays quiet")
    func anOlderServer() async throws {
        let pair = Pair()
        defer { pair.close() }
        await pair.server.answerReading(with: 404)
        try await pair.trainOnTheIPhone()
        #expect(await pair.server.devicesHeard.count == 1)
        await pair.server.answerReading(with: 200)
        await pair.at(2, pair.iPad)
        #expect(pair.iPad.store.followedAsOf != nil)
        await pair.server.answerReading(with: 404)
        await pair.at(20, pair.iPad)
        #expect(await pair.server.devicesHeard.count == 1)
    }

    @Test("A device with a night in Health takes over at once from one that only assumes them")
    func aDeviceThatMeasuresSleepTakesOver() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        try await pair.iPad.turnSleepOn(at: pair.time(1))
        await pair.at(2, pair.iPad)
        #expect(pair.iPad.store.followedAsOf != nil) // the switch is on, but Health holds nothing
        #expect(pair.iPad.store.sleepState == .enabledNoData)
        await pair.at(6, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(6)))
        pair.iPad.nights.value = [pair.night(from: 6.5, to: 12.5)]
        await pair.at(13, pair.iPad)
        #expect(pair.iPad.store.sleepState == .active)
        #expect(pair.iPad.store.followedAsOf != nil) // up for half an hour
        #expect(pair.iPad.sleeps == [true]) // what the iPhone will count this morning
        await pair.at(13.6, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(pair.iPad.sleeps == [false])
        await pair.at(13.7, pair.iPhone)
        #expect(pair.iPhone.store.balance == pair.iPad.store.balance)
        #expect(pair.iPhone.store.followedAsOf == pair.time(13.6))
    }

    /// The claim that fails may have reached the server or not.
    @Test("A night is still counted, and only once, when the first attempt to take over fails",
          arguments: [false, true], [false, true])
    func aTakeOverThatFailsOnce(reachedTheServer: Bool, theIPhoneMeasures: Bool) async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        if theIPhoneMeasures { await pair.server.sayTheKeeperMeasuresSleep() }
        try await pair.iPad.turnSleepOn(at: pair.time(1))
        await pair.at(2, pair.iPad)
        pair.iPad.nights.value = [pair.night(from: 5, to: 13)]
        await pair.server.loseUploads(true, storing: reachedTheServer)
        await pair.at(14.5, pair.iPad)
        #expect(await pair.server.devicesHeard.count == (reachedTheServer ? 2 : 1))
        // Not counted before the server agrees, and nothing else is lost. An
        // iPhone that measures nothing will count a standard night.
        #expect(pair.iPad.store.followedAsOf == pair.time(1))
        #expect(pair.iPad.store.balance == (theIPhoneMeasures ? 44 : 68))
        #expect(pair.iPad.sleeps == (theIPhoneMeasures ? [] : [true]))
        await pair.server.loseUploads(false)
        await pair.at(14.6, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(pair.iPad.sleeps == [false])
        let counted = pair.iPad.store.balance
        #expect(counted > 44)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(14.6)))
        await pair.at(14.7, pair.iPhone)
        #expect(pair.iPhone.store.balance == counted)
        #expect(pair.iPhone.store.followedAsOf == pair.time(14.6))
    }

    @Test("Sleep switched on after a take-over counts real nights from the second morning")
    func sleepSwitchedOnLater() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        await pair.at(15.5, pair.iPad) // the standard night of 07:00 counts
        #expect(pair.iPad.sleeps == [true])
        await pair.at(26, pair.iPad)
        await pair.iPad.store.setSleepRecoveryEnabled(true)?.value
        pair.iPad.nights.value = [pair.night(from: 29, to: 37.5)]
        // Before 07:00 nothing said that a night was on its way, so that
        // morning keeps its standard one.
        await pair.at(38, pair.iPad)
        #expect(pair.iPad.sleeps == [true, true])
        pair.iPad.nights.value.append(pair.night(from: 53, to: 61.5))
        await pair.at(62, pair.iPad)
        #expect(pair.iPad.sleeps == [true, true, false])
    }

    @Test("The device that kept the Energy answers for a workout only it can price, then follows")
    func theLastWordOfAnEarlierKeeper() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        // Opened in the middle of a class that began at 21:30.
        await pair.at(3.7, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(3.7)))
        await pair.server.train("Class", endedAt: pair.time(4), cost: 20, asks: true)
        await pair.at(15.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(await pair.server.answers.isEmpty) // it knows nothing from before 21:42
        await pair.server.train("Late", endedAt: pair.time(14.5), cost: 20, asks: true)
        // With no answer from the server the iPhone keeps what it knows.
        await pair.at(15.6, pair.iPhone)
        #expect(pair.iPhone.store.followedAsOf == nil)
        await pair.server.acceptAnswers()
        await pair.at(15.7, pair.iPhone)
        #expect(await pair.server.answers == ["Class": 41]) // the iPad can say more about the later one
        #expect(pair.iPhone.store.followedAsOf == pair.time(15.5))
        await pair.at(15.8, pair.iPad)
        #expect(await pair.server.answers["Late"] != nil)
        await pair.at(15.9, pair.iPhone)
        #expect(pair.iPhone.store.balance == pair.iPad.store.balance)
    }

    @Test("An account left while its file was looked for is not given the next account's Energy")
    func theAccountChangesWhileItsFileIsLookedFor() async throws {
        let pair = Pair(), lookingForAFile = Interruption(nil)
        let moved = Device(clock: pair.clock, server: pair.server, interruption: lookingForAFile)
        defer { pair.close(); moved.close() }
        try await pair.trainOnTheIPhone()
        let first = moved.connect(readKey: "first")
        lookingForAFile.value = { _ = moved.connect(readKey: "read") }
        await pair.at(2, moved)
        #expect(try await moved.hasNoFile(for: first))
        // The app opens its Energy again for every new connection.
        await pair.at(2, moved)
        #expect(moved.store.balance == 40)
    }

    // MARK: Nights nobody recorded. 07:00 falls at 13, 37, 61, 85 and 109 hours.

    @Test("Once 36 hours pass without a real night, standard ones count again")
    func standardNightsComeBack() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.at(37.5, pair.iPhone) // the Watch stayed on its charger
        #expect(pair.iPhone.sleeps == [false])
        #expect(pair.iPhone.store.sleepTitle == "Using Apple Health sleep")
        await pair.at(48.9, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false])
        let before = pair.iPhone.store.balance
        await pair.at(49, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true])
        #expect(pair.iPhone.store.balance == before + 24)
        #expect(pair.iPhone.store.sleepTitle == "No sleep recorded lately")
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(49)))
        #expect(await pair.server.lastSleepSource == .assumed)
        // From then on a night counts in the morning, as with sleep off, even
        // if Health can't be read just then.
        pair.iPhone.healthIsLocked.value = true
        await pair.at(61.1, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, true])
    }

    @Test("A missed night comes back even if the app stays shut until the next real one")
    func aMissedNightBetweenTwoRealOnes() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value.append(pair.night(from: 53, to: 61))
        await pair.at(62, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, false])
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(62)))
        #expect(await pair.server.lastSleepSource == .measured)
        // One more look changes nothing.
        let revision = pair.iPhone.store.deviceSnapshot.revision
        await pair.at(62.1, pair.iPhone)
        #expect(pair.iPhone.store.deviceSnapshot.revision == revision)
    }

    @Test("A real night takes the place of the standard one that stood in for it, however late")
    func aRealNightReplacesAStandardOne() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.at(61.1, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, true])
        pair.iPhone.nights.value.append(pair.night(from: 54, to: 60.9)) // the Watch sent it at 07:30
        await pair.at(61.5, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, false])
        #expect(pair.iPhone.store.sleepTitle == "Using Apple Health sleep")
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(61.5)))
        #expect(await pair.server.lastSleepSource == .measured)
        pair.iPhone.nights.value.append(pair.night(from: 29, to: 36.8)) // and Monday's a day late
        await pair.at(63, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, false, false])
        // Real nights count again, and the next missed one waits its 36 hours.
        await pair.at(85.5, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(33)) == [false, false])
        await pair.at(97, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(45)) == [false, true])
    }

    @Test("Yesterday's real night arriving late takes no standard night away from today")
    func aLateNightLeavesTheNextStandardOne() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.at(61.1, pair.iPhone)
        pair.iPhone.nights.value.append(pair.night(from: 29, to: 36.8))
        await pair.at(64, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, false, true])
        await pair.at(73, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(21)) == [false, true])
    }

    /// Up all of the second night, asleep from 12:30 to 17:30, then to bed at
    /// 22:00. Health's rules put both sleeps in one night's row.
    @Test("An afternoon's sleep stands for its own day, whether or not the app was open then", arguments: [false, true])
    func anAfternoonSleep(theAppIsOpened: Bool) async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value.append(pair.night(from: 42.5, to: 47.5))
        if theAppIsOpened { await pair.at(48, pair.iPhone) }
        pair.iPhone.nights.value.append(pair.night(from: 52, to: 60))
        await pair.at(62, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, false])
    }

    /// The first night ends at 11:00 here, so that the start of the third one
    /// comes just before the 36 hours are up.
    @Test("A look at a night still going on does not lose the missing one before it")
    func aNightStillGoingOn() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value.append(pair.night(from: 13, to: 17))
        await pair.at(17.5, pair.iPhone)
        pair.iPhone.nights.value.append(pair.night(from: 52, to: 52.7))
        await pair.at(52.9, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, false])
        pair.iPhone.nights.value.append(pair.night(from: 52.7, to: 61))
        await pair.at(62, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, false])
    }

    @Test("A workout on the morning after waits, then is answered with the standard night counted", arguments: [false, true])
    func aWorkoutAfterAMissedNight(aRealNightComesFirst: Bool) async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.server.train("Class", endedAt: pair.time(39), cost: 20, asks: true)
        await pair.at(39.1, pair.iPhone)
        #expect(await pair.server.answers["Class"] == nil)
        // Before the workout: without its cost, and without the point that
        // came back at 39, half an hour after it began.
        let rested = pair.iPhone.store.balance + 20 - 1
        if aRealNightComesFirst { pair.iPhone.nights.value.append(pair.night(from: 53, to: 61)) }
        await pair.at(aRealNightComesFirst ? 62 : 49, pair.iPhone)
        #expect(await pair.server.answers["Class"] == rested + 24)
    }

    /// Standard nights are back, the Watch is worn again, and its night is not
    /// in Health yet when the workout is over.
    @Test("An early workout waits until that evening for last night's sleep", arguments: [false, true])
    func anEarlyWorkoutInARunOfStandardNights(theNightArrives: Bool) async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.server.train("Early class", endedAt: pair.time(60.7), cost: 20, asks: true)
        await pair.at(61.2, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, true])
        #expect(await pair.server.answers["Early class"] == nil)
        if theNightArrives { pair.iPhone.nights.value.append(pair.night(from: 51.9, to: 59.9)) }
        await pair.at(theNightArrives ? 61.7 : 73, pair.iPhone)
        // 23, sixteen points of rest and the standard night of the day before.
        #expect(await pair.server.answers["Early class"] == 23 + 16 + 24 + (theNightArrives ? 24 : 0))
    }

    @Test("A nap the day before does not stand for the night that followed it", arguments: [false, true])
    func aWorkoutAfterANapAndAMissedNight(theNextNightIsSeenHalfway: Bool) async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value.append(pair.night(from: 19.5, to: 21.5))
        await pair.server.train("Class", endedAt: pair.time(39), cost: 20, asks: true)
        await pair.at(39.1, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, false])
        #expect(await pair.server.answers["Class"] == nil)
        let rested = pair.iPhone.store.balance + 20 - 1
        if theNextNightIsSeenHalfway {
            pair.iPhone.nights.value.append(pair.night(from: 52, to: 52.7))
            await pair.at(52.9, pair.iPhone)
            #expect(await pair.server.answers["Class"] == nil)
            pair.iPhone.nights.value.append(pair.night(from: 52.7, to: 61))
        }
        await pair.at(theNextNightIsSeenHalfway ? 62 : 57.5, pair.iPhone)
        #expect(await pair.server.answers["Class"] == rested + 24)
    }

    @Test("An early workout after a lie-in the day before waits for last night's sleep")
    func anEarlyWorkoutAfterALieIn() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value.append(pair.night(from: 13, to: 16.5)) // until 10:30
        await pair.server.train("Early class", endedAt: pair.time(36.6), cost: 20, asks: true)
        await pair.at(36.9, pair.iPhone)
        #expect(await pair.server.answers["Early class"] == nil)
        let rested = pair.iPhone.store.balance + 20
        pair.iPhone.nights.value.append(pair.night(from: 27.7, to: 35.7))
        await pair.at(37.2, pair.iPhone)
        #expect(await pair.server.answers["Early class"] == rested + 24)
    }

    /// Works nights, sleeps 09:00 to 15:30 and trains on the way home. Both
    /// days' sleep has a part in the row that ends at noon on the second day.
    @Test("A workout is answered with the sleep that came before it, whatever a later one does to the same row")
    func aDaySleeper() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value += [pair.night(from: 15, to: 17.5), pair.night(from: 17.5, to: 21.5)]
        await pair.server.train("Class", endedAt: pair.time(37.75), cost: 20, asks: true)
        await pair.at(38, pair.iPhone)
        #expect(await pair.server.answers["Class"] == nil)
        let rested = pair.iPhone.store.balance + 20
        pair.iPhone.nights.value += [pair.night(from: 39, to: 41.5), pair.night(from: 41.5, to: 45.5)]
        await pair.at(57.6, pair.iPhone)
        #expect(await pair.server.answers["Class"] == rested)
    }

    /// The app stays shut from a morning in a run of standard nights until
    /// after a nap, a night and a workout, so 07:00 counts before the nap is read.
    @Test("A standard night counted too soon does not answer a workout")
    func aStandardNightThatIsNotDueYet() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.server.train("More legs", endedAt: pair.time(50), cost: 35)
        await pair.at(61.5, pair.iPhone)
        pair.iPhone.nights.value.append(pair.night(from: 71, to: 72.6))
        await pair.server.train("Class", endedAt: pair.time(86.5), cost: 20, asks: true)
        await pair.at(87.2, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(70)) == [false, true])
        #expect(await pair.server.answers["Class"] == nil)
        let rested = pair.iPhone.store.balance + 20 - 1
        pair.iPhone.nights.value.append(pair.night(from: 100, to: 108.2)) // 35.6 hours after the nap
        await pair.at(120.3, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(70)) == [false, false])
        #expect(await pair.server.answers["Class"] == rested - 24)
    }

    @Test("A workout from before the first real night is answered once that night has come")
    func aWorkoutBeforeTheFirstRealNight() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.iPhone.turnSleepOn(at: pair.time(0))
        try await pair.trainOnTheIPhone(costs: [35, 35, 35])
        await pair.at(38, pair.iPhone)
        await pair.server.train("Class", endedAt: pair.time(39), cost: 20, asks: true)
        pair.iPhone.nights.value = [pair.night(from: 53, to: 60.9)]
        await pair.at(62, pair.iPhone)
        // Five below zero, twelve points of rest and two standard nights.
        #expect(await pair.server.answers["Class"] == -5 + 12 + 48)
    }

    /// Health's rules end each night's row at 12:00 UTC, which is 04:00 in Los
    /// Angeles. 07:00 there falls at 21, 45 and 69.
    @Test("A night that crosses the hour where rows end is still one night")
    func inLosAngeles() async throws {
        let pair = Pair(timeZone: "America/Los_Angeles")
        defer { pair.close() }
        try await pair.iPhone.turnSleepOn(at: pair.time(0), hasSeenRealNight: true)
        pair.iPhone.nights.value = [pair.night(from: 13, to: 17.8), pair.night(from: 17.8, to: 21)]
        await pair.at(22, pair.iPhone)
        pair.iPhone.nights.value.append(pair.night(from: 29.5, to: 31.5)) // an afternoon nap
        await pair.at(32, pair.iPhone)
        pair.iPhone.nights.value += [pair.night(from: 61, to: 62.5), pair.night(from: 62.5, to: 65.8),
                                     pair.night(from: 65.8, to: 69)]
        await pair.at(70, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(40)) == [true, false, false])
    }

    /// Build 3610 and earlier counted only real nights after the first.
    @Test("An update brings back the nights missing now, and leaves older ones as they were", arguments: [false, true])
    func afterAnUpdate(slept: Bool) async throws {
        let pair = Pair()
        defer { pair.close() }
        let nights = [pair.night(from: 5, to: 13)] + (slept ? [pair.night(from: 77, to: 85)] : [])
        var saved = RecoveryEnergyLocalDocument(activationAt: pair.time(0))
        saved.turnSleepRecoveryOn()
        saved.hasSeenRealNight = true
        saved.sleepAuthoritativeReadPending = false
        saved.healthKitAnchor = Data([UInt8(nights.count)])
        saved.sleepSamplesByID = Dictionary(uniqueKeysWithValues: nights.map { ($0.id, $0) })
        saved.events = SleepRecoveryReconciler.nights(from: nights).flatMap(\.events)
        try await pair.iPhone.save(saved)
        pair.iPhone.nights.value = nights
        await pair.at(86, pair.iPhone)
        #expect(pair.iPhone.sleeps(after: pair.time(30)) == (slept ? [false] : [true, true, true]))
    }

    @Test("A night is not first called missing while Health can't be read")
    func healthThatCannotBeRead() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.healthIsLocked.value = true
        await pair.at(62, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false])
        pair.iPhone.healthIsLocked.value = false
        pair.iPhone.nights.value += [pair.night(from: 29, to: 37), pair.night(from: 53, to: 61)]
        await pair.at(62.1, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, false, false])
    }

    @Test("Once sleep is switched off, the standard nights already counted stay for good")
    func switchingSleepOffKeepsThem() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.at(61.1, pair.iPhone)
        await pair.iPhone.store.setSleepRecoveryEnabled(false)?.value
        await pair.at(62, pair.iPhone)
        await pair.iPhone.store.setSleepRecoveryEnabled(true)?.value
        await pair.at(62.1, pair.iPhone)
        #expect(pair.iPhone.store.sleepTitle == "No sleep recorded lately")
        // A night one of them stood in for turns up after all.
        pair.iPhone.nights.value.append(pair.night(from: 29, to: 37))
        await pair.at(63, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true, true])
    }

    /// Ollie's iPhone, 29 December 2026: the shared keys had gone, and signing in left the message where it was.
    @Test("A device that isn't signed in says so, and stops once it is")
    func theMessageGoesWithSigningIn() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.trainOnTheIPhone()
        #expect(pair.iPhone.store.errorMessage == nil)
        await pair.server.refuseEverybody(true)
        await pair.at(2, pair.iPhone)
        #expect(pair.iPhone.store.errorMessage == "You're not signed in. Sign in with Apple in Settings → Connection.")
        // The owner's name for this device's files is the same before and after.
        await pair.server.refuseEverybody(false)
        await pair.at(2.1, pair.iPhone)
        #expect(pair.iPhone.store.errorMessage == nil)
    }

    @Test("Switching sleep off before the 36 hours are up loses no night")
    func switchingSleepOffTooEarly() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.server.train("Class", endedAt: pair.time(39), cost: 20, asks: true)
        await pair.at(39.1, pair.iPhone)
        let rested = pair.iPhone.store.balance + 20 - 1
        await pair.at(40, pair.iPhone)
        await pair.iPhone.store.setSleepRecoveryEnabled(false)?.value
        await pair.at(40.1, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true])
        #expect(await pair.server.answers["Class"] == rested + 24)
        await pair.iPhone.store.setSleepRecoveryEnabled(true)?.value
        await pair.at(50, pair.iPhone)
        #expect(pair.iPhone.sleeps == [false, true])
    }

    @Test("The other device shows the standard nights that came back, and expects the next")
    func theOtherDeviceFollowsThem() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.iPad.turnSleepOn(at: pair.time(0))
        try await pair.recordOneNightOnTheIPhone()
        await pair.at(49, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(49)))
        await pair.at(49.5, pair.iPad)
        #expect(pair.iPad.store.balance == pair.iPhone.store.balance)
        #expect(pair.iPad.store.sleepTitle == "No sleep recorded lately")
        #expect(pair.iPad.store.followedAsOf == pair.time(49) && !pair.iPad.store.followedNightIsMissing)
        await pair.at(54, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(54)))
        await pair.at(61.2, pair.iPad)
        await pair.at(61.2, pair.iPhone)
        #expect(pair.iPad.store.balance == pair.iPhone.store.balance)
        #expect(await pair.server.devicesHeard.count == 1)
    }

    @Test("An iPhone that has let go keeps a workout's question until its missing night is settled")
    func theQuestionOutlivesTheKeeping() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        await pair.server.train("Class", endedAt: pair.time(39), cost: 20, asks: true)
        await pair.at(40, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(40)))
        let rested = pair.iPhone.store.balance + 20 - 1
        await pair.server.acceptAnswers()
        await pair.at(48.5, pair.iPad) // eight and a half hours of silence
        try #require(await pair.server.devicesHeard.count == 2)
        await pair.at(48.7, pair.iPhone)
        #expect(await pair.server.answers["Class"] == nil && pair.iPhone.store.followedAsOf == nil)
        await pair.at(49.1, pair.iPhone)
        #expect(await pair.server.answers["Class"] == rested + 24)
        #expect(pair.iPhone.store.followedAsOf == pair.time(48.5))
        #expect(pair.iPhone.store.balance == pair.iPad.store.balance)
        // The night was counted only to answer with, so no row shows it.
        #expect(pair.iPhone.store.recentRows.allSatisfy { $0.kind != .updated && $0.entry?.isAssumedNight != true })
    }

    @Test("The start of the next night does not make it let go too early")
    func theQuestionOutlivesTheNextNightsStart() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        pair.iPhone.nights.value.append(pair.night(from: 13, to: 17)) // until 11:00
        await pair.server.train("Class", endedAt: pair.time(39), cost: 20, asks: true)
        await pair.at(40, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(40)))
        let rested = pair.iPhone.store.balance + 20 - 1
        await pair.server.acceptAnswers()
        await pair.at(48.5, pair.iPad)
        try #require(await pair.server.devicesHeard.count == 2)
        pair.iPhone.nights.value.append(pair.night(from: 52, to: 52.7))
        await pair.at(52.9, pair.iPhone)
        #expect(await pair.server.answers["Class"] == nil && pair.iPhone.store.followedAsOf == nil)
        pair.iPhone.nights.value.append(pair.night(from: 52.7, to: 61))
        await pair.at(62, pair.iPhone)
        #expect(await pair.server.answers["Class"] == rested + 24)
    }

    @Test("A device that takes over after the night was counted does not call it missing")
    func theNightIsInTheReading() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.recordOneNightOnTheIPhone()
        try await pair.iPad.turnSleepOn(at: pair.time(0))
        pair.iPad.nights.value = pair.iPhone.nights.value
        await pair.at(22.5, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(pair.iPad.store.sleepTitle == "Using Apple Health sleep")
    }

    @Test("A device that takes over with a real night counts the missing one before it")
    func takingOverDuringARun() async throws {
        let pair = Pair()
        defer { pair.close() }
        try await pair.iPad.turnSleepOn(at: pair.time(0))
        try await pair.recordOneNightOnTheIPhone()
        await pair.at(50, pair.iPhone)
        try #require(await pair.server.uploads(atLeast: 1, from: pair.time(50)))
        pair.iPad.nights.value = [pair.night(from: 76.5, to: 84.5)]
        await pair.at(86, pair.iPad)
        #expect(pair.iPad.store.followedAsOf == nil)
        #expect(pair.iPad.sleeps(after: pair.time(50)) == [true, false])
    }

    @Test("A Health read that failed is not reported by a device that has stopped reading Health")
    func aFailedReadDoesNotOutliveTheKeeping() throws {
        var document = RecoveryEnergyLocalDocument(activationAt: Clock.start)
        document.turnSleepRecoveryOn()
        document.lastSleepRefreshFailed = true
        let reading = RecoveryEnergyReadingPayload.Reading(
            snapshotID: "s", storeInstanceID: "iphone", energyRulesVersion: 3, balance: 40, asOf: Clock.start, workoutCursor: 0,
            passiveAnchor: Clock.start, sleepSource: .measured, timeZoneIdentifier: "Europe/London", costRevisionCursor: 0,
            receivedAt: Clock.start)
        let next = try document.carriedOver(from: reading, standing: .following, holdsFreshNight: false,
                                            schedule: document.schedule, timeZone: .gmt)
        #expect(!next.lastSleepRefreshFailed)
    }
}

// MARK: - The two devices

@MainActor
private struct Pair {
    let clock = Clock()
    let server = TwoDeviceEnergyServer()
    let iPhone: Device
    let iPad: Device

    init(timeZone: String = "Europe/London") {
        iPhone = Device(clock: clock, server: server, timeZone: timeZone)
        iPad = Device(clock: clock, server: server, timeZone: timeZone)
    }

    func time(_ hours: Double) -> Date { Clock.start.addingTimeInterval(hours * 3_600) }

    /// Opens a device, or pulls to refresh on it.
    func at(_ hours: Double, _ device: Device) async {
        clock.value = time(hours)
        await server.itIsNow(clock.value)
        await device.open()
    }

    /// The iPhone's ledger begins at 100 at 18:00 and spends `costs` by 18:30.
    func trainOnTheIPhone(costs: [Int] = [30, 30]) async throws {
        await at(0, iPhone)
        for (index, cost) in costs.enumerated() {
            await server.train("Legs \(index)", endedAt: time(0.5).addingTimeInterval(Double(index)), cost: cost)
        }
        await at(1, iPhone)
        try #require(await server.uploads(atLeast: 1, from: time(1)))
    }

    /// Sleep is on, real nights count already, and Health holds the first
    /// one, 23:00 to 07:00. The balance is then 23.
    func recordOneNightOnTheIPhone() async throws {
        try await iPhone.turnSleepOn(at: time(0), hasSeenRealNight: true)
        try await trainOnTheIPhone(costs: [35, 35, 35])
        iPhone.nights.value = [night(from: 5, to: 13)]
        await at(14, iPhone)
        try #require(iPhone.sleeps == [false])
        try #require(await server.uploads(atLeast: 1, from: time(14)))
    }

    func night(from: Double, to: Double) -> SleepRecoverySample {
        .init(id: "night \(from)", start: time(from), end: time(to), value: .asleep, stage: .core, sourceKey: "watch",
              isUserEntered: false, hasSleepStage: true, isAppleWatchSource: true)
    }

    func close() {
        iPhone.close()
        iPad.close()
    }
}

@MainActor
private struct Device {
    let store: RecoveryEnergyStore
    /// What Health on this device holds, oldest first.
    let nights = Box<[SleepRecoverySample]>([])
    let healthIsLocked = Box(false)
    private let settings: ConnectionSettings
    private let persistence: RecoveryEnergyPersistence
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    init(clock: Clock, server: TwoDeviceEnergyServer, interruption: Interruption = .init(nil),
         timeZone: String = "Europe/London") {
        let defaults = UserDefaults(suiteName: "energy-pair-" + UUID().uuidString)!
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                      bundledCredentials: { _ in nil })
        settings.serverURLString = "https://energy.invalid"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        persistence = RecoveryEnergyPersistence(fileManager: InterruptedFiles(interruption), rootOverride: directory)
        let nights = nights
        let healthIsLocked = healthIsLocked
        store = RecoveryEnergyStore(settings: settings, persistence: persistence, now: { clock.value },
            apiTransport: { try await server.send($0) }, timeZone: { TimeZone(identifier: timeZone)! },
            preferences: defaults, sleepAccessWasRequested: { true }, requestSleepAccess: {},
            readSleep: { anchor, since in
                if healthIsLocked.value { throw CocoaError(.fileReadNoPermission) }
                let held = nights.value
                return .init(addedSamples: held.dropFirst(anchor.map { Int($0[0]) } ?? 0).filter { $0.end > since },
                             deletedSampleIDs: [], anchorData: Data([UInt8(held.count)]))
            })
    }

    /// Each night on this device's Energy page, true for a standard one. The
    /// page holds the newest 20 rows, about two and a half days.
    var sleeps: [Bool] { sleeps(after: .distantPast) }

    func sleeps(after instant: Date) -> [Bool] {
        store.recentEntries.filter { $0.kind == .sleep && $0.effectiveAt > instant }
            .sorted { $0.effectiveAt < $1.effectiveAt }.map(\.isAssumedNight)
    }

    func open() async { await store.start() }

    /// The name of the account that this key opens.
    func connect(readKey: String) -> String {
        settings.readKey = readKey
        return settings.accountScope
    }

    func hasNoFile(for scope: String) async throws -> Bool {
        if case .missing = try await persistence.load(scope: scope) { true } else { false }
    }

    /// A file that has sleep on, as a device would have after the switch.
    func turnSleepOn(at instant: Date, hasSeenRealNight: Bool? = nil) async throws {
        var document = RecoveryEnergyLocalDocument(activationAt: instant)
        document.turnSleepRecoveryOn()
        document.hasSeenRealNight = hasSeenRealNight
        try await save(document)
    }

    func save(_ document: RecoveryEnergyLocalDocument) async throws {
        try await persistence.save(document, scope: RecoveryEnergyScopeIdentity.make(
            baseURL: settings.cacheBaseURL, readKey: settings.readKey))
    }

    func close() {
        store.suspend()
        try? FileManager.default.removeItem(at: directory)
    }
}

private final class Box<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// One thing to do on the main actor in the middle of the next look for a file.
private typealias Interruption = Box<(@MainActor @Sendable () -> Void)?>

private final class InterruptedFiles: FileManager {
    private let interruption: Interruption

    init(_ interruption: Interruption) {
        self.interruption = interruption
        super.init()
    }

    override func fileExists(atPath path: String) -> Bool {
        if let action = interruption.value {
            interruption.value = nil
            DispatchQueue.main.sync { MainActor.assumeIsolated(action) }
        }
        return super.fileExists(atPath: path)
    }
}

private final class Clock: @unchecked Sendable {
    static let start = Date(timeIntervalSince1970: 1_795_197_600)
    private let box = Box(start)
    var value: Date {
        get { box.value }
        set { box.value = newValue }
    }
}

/// The server's keeper rule over HTTP, for one player.
private actor TwoDeviceEnergyServer {
    private struct Row { var payload: RecoveryEnergySnapshotUploadPayload; let receivedAt: Date }
    private var rows: [Row] = []
    private var debits: [RecoveryEnergyWorkoutDebitPayload] = []
    private var questions: [RecoveryEnergyXPChallengePayload] = []
    private var now = Clock.start
    private var readingStatus = 200
    private var refusesTakeOvers = false
    private var knowsNobody = false
    private var losesUploads = false
    private var storesLostUploads = false
    private var acceptsAnswers = false
    private(set) var answers: [String: Int] = [:]
    private let epochs: [RecoveryEnergyRulesEpoch] = [
        .init(schemaVersion: 2, effectiveFrom: Date(timeIntervalSince1970: 1_791_720_000)),
        .init(schemaVersion: 3, effectiveFrom: Date(timeIntervalSince1970: 1_791_975_600)),
    ]

    /// Every ledger a reading was kept from, in the order they were heard.
    var devicesHeard: [String] {
        rows.map(\.payload.storeInstanceID).reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
    var lastSleepSource: RecoveryEnergySnapshotUploadPayload.SleepSource? { rows.last?.payload.sleepSource }
    func itIsNow(_ date: Date) { now = date }
    func answerReading(with status: Int) { readingStatus = status }
    func refuseEverybody(_ refuses: Bool) { knowsNobody = refuses }
    func refuseTakeOvers(_ refuses: Bool) { refusesTakeOvers = refuses }
    func loseUploads(_ loses: Bool, storing: Bool = false) { losesUploads = loses; storesLostUploads = storing }
    /// Until then every answer about a workout gets a 503.
    func acceptAnswers() { acceptsAnswers = true; answers = [:] }

    func train(_ id: String, endedAt end: Date, cost: Int, asks: Bool = false) {
        let started = end.addingTimeInterval(-1_800)
        debits.append(.init(sequence: Int64(debits.count + 1), workoutID: id, startedAt: started, occurredAt: end,
                            title: id, cost: cost, formulaVersion: 1))
        if asks {
            questions.append(.init(workoutID: id, challenge: UUID().uuidString.lowercased(),
                debitSequence: Int64(debits.count), requiredDebitCursor: Int64(debits.count), energyRulesVersion: 3,
                startedAt: started, deadlineAt: end.addingTimeInterval(86_400)))
        }
    }

    /// Waits for an upload stating `asOf`: the store sends them on its own time.
    func uploads(atLeast count: Int, from asOf: Date) async -> Bool {
        for _ in 0..<2_000 {
            if rows.filter({ $0.payload.asOf >= asOf }).count >= count { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    /// The same readings, from an iPhone with Sleep recovery on.
    func sayTheKeeperMeasuresSleep() {
        rows = rows.map { row in
            let old = row.payload
            return Row(payload: .init(snapshotID: old.snapshotID, storeInstanceID: old.storeInstanceID,
                ledgerRevision: old.ledgerRevision, energyRulesVersion: old.energyRulesVersion, balance: old.balance,
                asOf: old.asOf, workoutCursor: old.workoutCursor, passiveAnchor: old.passiveAnchor,
                sleepSource: .measured, timeZoneIdentifier: old.timeZoneIdentifier,
                costRevisionCursor: old.costRevisionCursor), receivedAt: row.receivedAt)
        }
    }

    private func store(_ payload: RecoveryEnergySnapshotUploadPayload) -> Bool {
        if let keeper = rows.last, keeper.payload.storeInstanceID != payload.storeInstanceID {
            let silence = now.timeIntervalSince(keeper.receivedAt)
            if let continues = payload.continuesSnapshotID {
                guard !refusesTakeOvers, continues == keeper.payload.snapshotID, payload.asOf > keeper.payload.asOf,
                      RecoveryEnergyKeeping.mayTakeOver(claimant: payload.sleepSource, keeper: keeper.payload.sleepSource,
                                                        keeperSilentFor: silence) else { return false }
            } else if silence < RecoveryEnergyKeeping.longSilence {
                return false
            }
        }
        rows.append(.init(payload: payload, receivedAt: now))
        return true
    }

    private var reading: RecoveryEnergyReadingPayload {
        guard let row = rows.last else { return .init(keeper: nil, reading: nil) }
        let kept = row.payload
        return .init(
            keeper: .init(storeInstanceID: kept.storeInstanceID, sleepSource: kept.sleepSource, heardFromAt: row.receivedAt),
            reading: .init(snapshotID: kept.snapshotID, storeInstanceID: kept.storeInstanceID,
                energyRulesVersion: kept.energyRulesVersion, balance: kept.balance, asOf: kept.asOf,
                workoutCursor: kept.workoutCursor, passiveAnchor: kept.passiveAnchor, sleepSource: kept.sleepSource,
                timeZoneIdentifier: kept.timeZoneIdentifier, costRevisionCursor: kept.costRevisionCursor,
                receivedAt: row.receivedAt))
    }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        func answer(_ data: Data = Data(), _ status: Int = 200) -> (Data, URLResponse) {
            (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if knowsNobody { return answer(Data(), 401) }
        let after = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "after" }?.value.flatMap(Int64.init) ?? 0
        switch url.lastPathComponent {
        case "reading":
            return readingStatus == 200 ? answer(try APIJSONCoding.encode(reading)) : answer(Data(), readingStatus)
        case "workout-debits":
            let page = debits.filter { $0.sequence > after }
            return answer(try JSONEncoder().encode(RecoveryEnergyWorkoutDebitPagePayload(
                debits: page, nextCursor: page.last?.sequence ?? after, hasMore: false, energyRulesEpochs: epochs)))
        case "workout-cost-revisions":
            return answer(try JSONEncoder().encode(RecoveryEnergyWorkoutCostRevisionPagePayload(
                revisions: [], nextCursor: after, hasMore: false)))
        case "xp-challenges":
            return answer(try JSONEncoder().encode(RecoveryEnergyXPChallengeListPayload(challenges: questions)))
        case "xp-finalisation":
            let body = try JSONDecoder().decode(RecoveryEnergyXPAttestationPayload.self, from: #require(request.httpBody))
            answers[body.workoutID] = body.preWorkoutBalance
            guard acceptsAnswers else { return answer(Data(), 503) }
            questions.removeAll { $0.workoutID == body.workoutID }
            let rules = try #require(RecoveryEnergyXPRules.supported(formulaVersion: body.formulaVersion))
            let tier = RecoveryEnergyXPCalculator.tier(for: try #require(body.preWorkoutBalance), rules: rules)
            let multiplier = RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules)
            return answer(try JSONEncoder().encode(RecoveryEnergyXPOutcomePayload(
                status: .applied, preWorkoutBalance: body.preWorkoutBalance, tier: tier, multiplier: multiplier,
                formulaVersion: body.formulaVersion, baseXP: 100, awardedXP: multiplier.applying(to: 100))))
        default:
            let payload = try APIJSONCoding.decode(RecoveryEnergySnapshotUploadPayload.self, from: #require(request.httpBody))
            if losesUploads {
                if storesLostUploads { _ = store(payload) }
                return answer(Data(), 503)
            }
            guard store(payload) else {
                return answer(Data(#"{"error":{"code":"energy_kept_elsewhere","message":"Another device keeps it."}}"#.utf8), 409)
            }
            return answer(try APIJSONCoding.encode(RecoveryEnergySnapshotReceiptPayload(
                snapshotID: payload.snapshotID, disposition: .stored, receivedAt: now)))
        }
    }
}
