import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// What is seen is what was decided: nothing before its blow lands, nothing
/// that did not happen, and at the end the board the fight is on.
@Suite("How a fight plays out on the stage")
struct FightPassageTests {
    /// One play: the fight before it, after it, and what the stage makes of it.
    struct Played {
        let before: FightSession
        let after: FightSession
        let passage: FightPassage
        var events: [FightEvent] { Array(after.state.events.dropFirst(before.state.events.count)) }

        func has(_ matches: (FightEvent) -> Bool) -> Bool { events.contains(where: matches) }
    }

    /// Plays a fight out with whatever comes to hand, the same way for the same seed.
    private static func fight(_ species: SpeciesID, level: Int, seed: UInt64) throws -> [Played] {
        let bag = [ItemStack(itemID: "stew", quantity: 2), ItemStack(itemID: "strength_draught", quantity: 1)]
        var session = try FightSession(
            ticket: FightSessionTests.ticket(level: level, species: species, bag: bag, seed: seed), revealState: .encountered)
        var dice = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        func roll(_ sides: Int) -> Int {
            dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((dice >> 33) % UInt64(sides))
        }
        var played: [Played] = []
        while !session.isOver, played.count < 200 {
            let before = session
            let cards = (session.hand + session.bagCards).filter(\.isPlayable)
            let choice = roll(cards.count + 2)
            if choice < cards.count {
                try session.play(cards[choice].card.id)
            } else if choice == cards.count, session.canFlee, roll(2) == 0 {
                try session.flee()
            } else {
                try session.endTurn()
            }
            played.append(Played(before: before, after: session, passage: FightPassage(from: before, to: session)))
        }
        return played
    }

    /// Plays from many fights: weak and strong, against everything there is.
    private static let many = Result { try manyFights() }

    private static func manyFights() throws -> [Played] {
        var plays: [Played] = []
        var seed: UInt64 = 0
        for species in SpeciesRegistry.all {
            for level in [8, 35, 70] {
                for _ in 0..<4 {
                    seed += 1
                    plays += try fight(species.id, level: level, seed: seed)
                }
            }
        }
        return plays
    }

    /// Somebody fit enough to try it, turning and going at once.
    private static func flight(gotAway: Bool) throws -> FightPassage {
        for seed in UInt64(1)...400 {
            let before = try FightSession(ticket: FightSessionTests.ticket(level: 70, seed: seed), revealState: .encountered)
            var after = before
            try after.flee()
            let played = Played(before: before, after: after, passage: FightPassage(from: before, to: after))
            if gotAway ? after.outcome == .fled : played.has(struck(.enemy, hit: true)) && !after.isOver { return played.passage }
        }
        throw FightError.unfinished
    }

    /// The first play of them all that this is true of.
    private static func first(_ what: Comment, _ matches: (Played) -> Bool) throws -> Played {
        try #require(try many.get().first(where: matches), what)
    }

    private static func struck(_ actor: FightActor, hit: Bool) -> (FightEvent) -> Bool {
        { event in
            if case .attacked(actor, _, hit, _, _, _) = event { true } else { false }
        }
    }

    // MARK: Whatever happens

    @Test("Every play ends where the fight is, and no bar moves but as a blow lands on it")
    func honest() throws {
        for played in try Self.many.get() {
            let passage = played.passage, cues = passage.cues
            let first = try #require(cues.first), last = try #require(cues.last)
            #expect(first.at == 0)
            #expect(first.board.hitPoints == played.before.hitPoints.current)
            #expect(first.board.enemyHitPoints == played.before.enemyHitPoints.current)
            #expect(last.board == FightBoard(played.after))
            #expect(last.takesPlays == !played.after.isOver)
            #expect(last.at <= passage.seconds)

            for (one, next) in zip(cues, cues.dropFirst()) {
                #expect(one.at <= next.at)
                if next.board.enemyHitPoints < one.board.enemyHitPoints {
                    #expect(passage.splashes.contains { $0.over == .enemy && $0.at == next.at })
                }
                if next.board.hitPoints < one.board.hitPoints {
                    #expect(passage.splashes.contains { $0.over == .character && $0.at == next.at })
                }
            }
            // One number for each blow that was struck, and none for any that was not.
            let blows = played.events.filter { if case .attacked = $0 { true } else { false } }
            #expect(passage.splashes.count == blows.count)
        }
    }

    @Test("A card is taken only while the move it answers is in sight")
    func hand() throws {
        for played in try Self.many.get() {
            for cue in played.passage.cues where cue.takesPlays { #expect(cue.board.intent != nil) }
            if played.has({ if case .turnEnded = $0 { true } else { false } }) {
                #expect(played.passage.cues.first?.takesPlays == false)
            }
            // Nobody is kept waiting for long: the hand is back in well under two seconds.
            if !played.after.isOver {
                let opens = try #require(played.passage.cues.first { $0.takesPlays }).at
                #expect(opens < 1.9, "\(played.events)")
            }
        }
    }

    @Test("Each thing on the stage does one thing at a time, and nothing jumps")
    func smooth() throws {
        func inOrder<Value>(_ track: FightTrack<Value>, within seconds: Double) -> Bool {
            zip(track.steps, track.steps.dropFirst()).allSatisfy { $0.ends <= $1.at + 1e-9 }
                && track.steps.allSatisfy { $0.at >= 0 && $0.over > 0 && $0.ends <= seconds + 1e-9 }
        }
        for played in try Self.many.get() {
            let passage = played.passage
            #expect(inOrder(passage.traveller, within: passage.seconds), "\(played.events)")
            #expect(inOrder(passage.posture, within: passage.seconds), "\(played.events)")
            #expect(inOrder(passage.opponent, within: passage.seconds), "\(played.events)")
            #expect(inOrder(passage.opponentPosture, within: passage.seconds), "\(played.events)")
            #expect(inOrder(passage.closeness, within: passage.seconds), "\(played.events)")
            #expect(passage.knocks.allSatisfy { max(abs($0.push.x), abs($0.push.y)) <= FightKnock.limit })
            var last = passage.moment(at: 0)
            var travelled = 0.0, faded = 0.0, closed = 0.0
            for step in 1...max(1, Int(passage.seconds * 60)) {
                let next = passage.moment(at: Double(step) / 60)
                travelled = max(travelled, abs(next.traveller.forward - last.traveller.forward),
                                abs(next.opponent.forward - last.opponent.forward))
                faded = max(faded, abs(next.opponent.opacity - last.opponent.opacity))
                closed = max(closed, abs(next.closeness - last.closeness))
                last = next
            }
            // In one frame of sixty. A blow goes in fast, and is still seen to go in.
            #expect(travelled < 0.14 && faded < 0.1 && closed < 0.01, "\(played.events)")
            // The fight goes on from both of them on their marks.
            if !played.after.isOver {
                let end = passage.moment(at: passage.seconds)
                #expect(end.traveller == FightPlace())
                #expect(end.bearing.to == .guarding && end.bearing.part == 1)
                #expect(end.opponent == FightPassage.stands(played.after.enemyPose))
                #expect(end.opponentBearing.to == FightPassage.holds(played.after.enemyPose) && end.opponentBearing.part == 1)
                #expect(end.closeness == 1 && end.splashes.isEmpty)
            }
        }
    }

    // MARK: Blows

    @Test("The traveller draws back, strikes, and the bar drops at that moment and not before")
    func blow() throws {
        let played = try Self.first("a hit that ends nothing") {
            $0.has(Self.struck(.character, hit: true)) && !$0.after.isOver && !$0.has { $0 == .staggered }
        }
        let passage = played.passage
        let lands = try #require(passage.splashes.first).at
        #expect([FightPassage.Blow.light.lands, FightPassage.Blow.heavy.lands].contains(lands))
        #expect(passage.posture.steps.map(\.value) == [.drawn, .struck, .guarding])
        #expect(passage.posture.steps[1].ends == lands)
        #expect(passage.moment(at: lands).traveller.forward == FightPassage.reach.traveller)

        let unhurt = played.before.enemyHitPoints.current
        #expect(passage.cues.filter { $0.at < lands }.allSatisfy { $0.board.enemyHitPoints == unhurt })
        #expect(passage.moment(at: lands - 0.01).splashes.isEmpty)
        #expect(passage.moment(at: lands - 0.01).nudge == .zero)
        #expect(passage.moment(at: lands - 0.01).opponent.forward == 0)

        // Thrown back along the blow, with the picture, and then on its mark again.
        #expect(passage.moment(at: lands + 0.1).opponent.forward < -0.05)
        #expect(passage.moment(at: lands + 0.04).nudge.x > 0)
        #expect(passage.moment(at: lands + 0.04).nudge.y < 0)
        // The next card need not wait for them to step back.
        #expect(passage.cues.first(where: \.takesPlays)?.at == lands)
    }

    @Test("A miss is stepped out of: no knock, and no bar moves")
    func miss() throws {
        let mine = try Self.first("a miss") { $0.has(Self.struck(.character, hit: false)) }.passage
        #expect(mine.splashes.map(\.text) == ["MISS"])
        #expect(mine.splashes.map(\.over) == [.enemy])
        #expect(mine.knocks.isEmpty)
        #expect(Set(mine.cues.map(\.board.enemyHitPoints)).count == 1)
        #expect(mine.moment(at: mine.splashes[0].at + 0.04).opponent.forward < -0.05)

        let theirs = try Self.first("a miss by the opponent") { $0.has(Self.struck(.enemy, hit: false)) }.passage
        #expect(theirs.splashes.map(\.text) == ["MISS"])
        #expect(theirs.knocks.isEmpty)
        #expect(!theirs.posture.steps.map(\.value).contains(.jolted))
        #expect(theirs.moment(at: theirs.splashes[0].at + 0.04).traveller.forward < -0.05)
    }

    @Test("A guard that takes the whole blow holds, and one that takes part of it does not")
    func guarded() throws {
        func meets(_ played: Played, whole: Bool) -> Bool {
            var blocked = false, damage = 0
            for event in played.events {
                if case .blocked = event { blocked = true }
                if case .attacked(.enemy, _, _, let points, _, _) = event { damage = points }
            }
            let ran = played.has { if case .ranAway = $0 { true } else { false } }
            return blocked && (damage == 0) == whole && !played.after.isOver && !ran
        }
        let held = try Self.first("a blow blocked") { meets($0, whole: true) }.passage
        #expect(held.posture.steps.map(\.value) == [.braced, .guarding])
        #expect(held.splashes[0].tone == .guarded && held.splashes[0].text.hasPrefix("BLOCKED "))
        #expect(!held.knocks.isEmpty)
        let broken = try Self.first("a guard broken") { meets($0, whole: false) }.passage
        #expect(broken.posture.steps.map(\.value) == [.braced, .jolted, .guarding])
        #expect(broken.splashes[0].text.contains("\n"))
        // The guard is raised by its own card, and is on the board at once.
        let raised = try Self.first("a guard raised") { $0.has { if case .blockRaised = $0 { true } else { false } } }.passage
        #expect(raised.posture.steps.first?.value == .braced)
        #expect(try #require(raised.cues.first(where: { $0.board.block > 0 })).at == 0)
    }

    @Test("An opponent that is staggered reels through its move, and strikes nothing")
    func reeling() throws {
        let played = try Self.first("a move lost") { $0.has { $0 == .reeled } }
        #expect(played.passage.splashes.isEmpty && played.passage.knocks.isEmpty)
        #expect(played.passage.opponent.steps.allSatisfy { $0.value.forward == 0 })
    }

    // MARK: One with a body

    @Test("With a body, an opponent shows what is coming, strikes as the traveller does, and is thrown back when it is struck")
    func opposite() throws {
        #expect(FightPassage.holds(.idle) == .guarding && FightPassage.holds(.windUp(.strike)) == .readied)
        #expect(FightPassage.holds(.windUp(.heavy)) == .drawn && FightPassage.holds(.staggered) == .jolted)

        // Drawn all the way back, and through to the traveller as the bar drops.
        let blow = try Self.first("its heavy blow, and nothing else") {
            $0.before.enemyPose == .windUp(.heavy)
                && $0.passage.splashes.map(\.over) == [.character] && $0.passage.splashes[0].hit && !$0.after.isOver
        }
        let bears = blow.passage
        let strikes = try #require(bears.opponentPosture.steps.first { $0.value == .struck })
        #expect(abs(strikes.ends - bears.splashes[0].at) < 1e-9)
        let drawn = bears.moment(at: strikes.at).opponentBearing
        #expect(drawn.from == .drawn && drawn.part == 0)

        // A creature's lighter move goes in from the drawing that gave it away,
        // and never by way of the heavier one's.
        let light = try Self.first("its light blow, and nothing else") {
            $0.before.enemyPose == .windUp(.strike)
                && $0.passage.splashes.map(\.over) == [.character] && $0.passage.splashes[0].hit && !$0.after.isOver
        }.passage
        let goesIn = try #require(light.opponentPosture.steps.firstIndex { $0.value == .struck })
        let way = [light.opponentPosture.first] + light.opponentPosture.steps[..<goesIn].map(\.value)
        #expect(way.allSatisfy { $0 == .readied })

        // Struck, it is thrown back, and is then as ready as it was.
        let hit = try Self.first("a blow that ends nothing") { played in
            played.has(Self.struck(.character, hit: true)) && !played.after.isOver && !played.has { $0 == .staggered }
                && FightPassage.holds(played.before.enemyPose) != .jolted
        }
        let was = FightPassage.holds(hit.before.enemyPose), lands = hit.passage.splashes[0].at
        #expect(hit.passage.moment(at: lands - 0.01).opponentBearing.to == was)
        #expect(hit.passage.opponentPosture.steps.map(\.value) == [.jolted, was])
        #expect(hit.passage.opponentPosture.steps.first?.at == lands)
    }

    // MARK: Endings

    @Test("Beaten, they go to their knees and to the ground and stay there, and what beat them cheers over them")
    func beaten() throws {
        let played = try Self.first("a knock-out") { $0.after.outcome == .knockedOut }
        let passage = played.passage
        let lands = try #require(passage.splashes.last).at
        #expect(passage.cues.filter { $0.at < lands }.allSatisfy { $0.board.hitPoints > 0 })
        #expect(try #require(passage.cues.first(where: { $0.board.hitPoints == 0 })).at == lands)

        let falls = passage.posture.steps.map(\.value).suffix(3)
        #expect(Array(falls) == [.jolted, .kneeling, .down])
        let lies = try #require(passage.posture.steps.last).ends
        // For a moment nobody moves. Then it comes and stands over them.
        let comes = try #require(passage.opponent.steps.first { $0.at >= lies })
        #expect(comes.at >= lies + FightPassage.stillness - 1e-9)
        #expect(comes.value.forward > 0.3)
        let leaps = passage.opponent.steps.filter { $0.at > comes.at && $0.value.lift > 0 }
        #expect(leaps.count == FightPassage.cheers)
        for step in stride(from: lies, through: passage.seconds, by: 0.05) {
            #expect(passage.moment(at: step).bearing.to == .down)
        }
        // One with a weapon has it up from the first cheer to the last.
        #expect(passage.moment(at: comes.at).opponentBearing.to != .raised)
        let cheering = passage.moment(at: try #require(leaps.first).ends).opponentBearing
        #expect(cheering.to == .raised && cheering.part == 1)
        #expect(passage.moment(at: passage.seconds).opponentBearing.to == .raised)
        // The last of it is held before anything covers it.
        #expect(passage.seconds >= (passage.opponent.steps.last?.ends ?? 0) + 0.5)
        #expect(passage.moment(at: passage.seconds).opponent.forward > 0.3)
        #expect(passage.cues.allSatisfy { !$0.takesPlays })
    }

    @Test("Beaten, an opponent is thrown back and is gone, and the traveller raises their weapon")
    func won() throws {
        func isWon(_ played: Played) -> Bool { if case .won? = played.after.outcome { true } else { false } }
        let passage = try Self.first("a win", isWon).passage
        let lands = try #require(passage.splashes.last).at
        #expect(passage.moment(at: lands).opponent.opacity > 0.5)
        let end = passage.moment(at: passage.seconds)
        #expect(end.opponent.opacity == 0 && end.bearing.to == .raised && end.bearing.part == 1)
        // One with a body goes to its knees and to the ground, and does not fade.
        #expect(passage.opponentPosture.steps.suffix(2).map(\.value) == [.kneeling, .down])
        #expect(end.opponentBearing.to == .down && end.opponentBearing.part == 1)
        #expect(try #require(passage.cues.first(where: { $0.board.enemyHitPoints == 0 })).at == lands)
        #expect(passage.cues.filter { $0.at >= lands }.allSatisfy { !$0.takesPlays })

        // A loss is as large a moment as a win, and longer.
        let wins = try Self.many.get().filter(isWon).map(\.passage.seconds)
        let losses = try Self.many.get().filter { $0.after.outcome == .knockedOut }.map(\.passage.seconds)
        #expect(try #require(losses.min()) > #require(wins.max()))
        #expect(try #require(losses.max()) < 7)
    }

    @Test("Got away, they turn and are out of the picture; caught, they are back in time for the blow")
    func fled() throws {
        let away = try Self.flight(gotAway: true)
        #expect(away.posture.steps.first?.value == .fleeing)
        #expect(FightMarks.feet(of: .character, forward: away.moment(at: away.seconds).traveller.forward).x < 0)
        #expect(away.splashes.isEmpty)

        let caught = try Self.flight(gotAway: false)
        #expect(caught.posture.steps.first?.value == .fleeing)
        let blow = try #require(caught.splashes.first).at
        #expect(caught.moment(at: blow - 0.01).bearing.to != .fleeing)
    }

    // MARK: Coming to it, and coming back to it

    @Test("A new fight begins with both of them coming to their marks, and one taken up again is simply there")
    func opening() throws {
        let fresh = try FightSession(ticket: FightSessionTests.ticket(level: 40), revealState: .encountered)
        let entrance = FightPassage(opening: fresh)
        #expect(entrance.seconds == FightPassage.entrance)
        #expect(entrance.moment(at: 0).opponent.opacity == 0)
        #expect(entrance.moment(at: 0).traveller.forward < 0)
        #expect(entrance.moment(at: entrance.seconds).traveller == FightPlace())
        #expect(entrance.cues == [FightPassage.Cue(at: 0, board: FightBoard(fresh), takesPlays: true)])

        for played in try Self.many.get() {
            let still = FightPassage(opening: played.after)
            #expect(still.seconds == 0 && still.splashes.isEmpty && still.knocks.isEmpty)
            #expect(still.cues == [FightPassage.Cue(at: 0, board: FightBoard(played.after), takesPlays: !played.after.isOver)])
            // The very picture that whoever watched it was left with.
            let seen = played.passage.moment(at: played.passage.seconds), found = still.moment(at: 0)
            #expect(found.traveller == seen.traveller && found.opponent == seen.opponent)
            #expect(abs(found.closeness - seen.closeness) < 1e-9)
            #expect(found.bearing.to == seen.bearing.to || played.after.outcome == .fled)
            #expect(found.opponentBearing.to == seen.opponentBearing.to)
        }
    }

    @Test("A card played on top of another goes on from where it cut in, and nothing lands twice")
    func cuttingIn() throws {
        let plays = try Self.many.get()
        let index = try #require(plays.indices.dropLast().first { index in
            plays[index].has(Self.struck(.character, hit: true)) && plays[index + 1].has(Self.struck(.character, hit: true))
                && plays[index + 1].before == plays[index].after
        })
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var reel = FightReel(opening: plays[index].before, at: start)
        reel.take(plays[index].after, at: start)
        let lands = try #require(reel.passage.splashes.first).at
        let cut = start.addingTimeInterval(lands + 0.15)
        let before = reel.moment(at: cut)
        #expect(before.traveller != FightPlace() && !before.splashes.isEmpty)
        reel.take(plays[index + 1].after, at: cut)
        let after = reel.moment(at: cut)
        #expect(after.traveller == before.traveller && after.opponent == before.opponent)
        #expect(after.leaving == FightMoment.Leaving(bearing: before.bearing, part: 0, opponentBearing: before.opponentBearing))
        // The number that was rising goes on rising.
        #expect(after.splashes.map(\.text) == before.splashes.map(\.text))
        #expect(reel.passage.cues[0].board.enemyHitPoints == plays[index].after.enemyHitPoints.current)
        #expect(reel.moment(at: cut.addingTimeInterval(FightPassage.cut + 0.01)).leaving == nil)
    }

    @Test("The reel plays each play once; what nobody saw is not played at all")
    func reel() throws {
        var plays: [Played] = []
        for seed in UInt64(1)...50 where plays.count < 4 { plays = try Self.fight("anvil", level: 35, seed: seed) }
        try #require(plays.count >= 4)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var reel = FightReel(opening: plays[0].before, at: start)
        reel.take(plays[0].before, at: start.addingTimeInterval(1))
        #expect(reel.number == 0 && reel.began == start)
        reel.take(plays[0].after, at: start.addingTimeInterval(2))
        #expect(reel.number == 1 && reel.session == plays[0].after)
        #expect(reel.passage == plays[0].passage)
        // Two plays on at once.
        reel.take(plays[2].after, at: start.addingTimeInterval(9))
        #expect(reel.number == 2 && reel.passage == FightPassage(opening: plays[2].after))
        // Put down in the middle of it, and taken up a day later: it is over.
        reel.take(plays[3].after, at: start.addingTimeInterval(20))
        let end = reel.passage.moment(at: reel.passage.seconds)
        #expect(reel.moment(at: start.addingTimeInterval(86_400)) == end)
        // Another fight altogether.
        let other = try FightSession(ticket: FightSessionTests.ticket(level: 40, seed: 99), revealState: .encountered)
        reel.take(other, at: start.addingTimeInterval(30))
        #expect(reel.number == 4 && reel.passage == FightPassage(opening: other))
    }

    // MARK: The picture

    @Test("The traveller is near and to the left; the opponent is further away, up and to the right")
    func marks() {
        let near = FightMarks.feet(of: .character, forward: 0), far = FightMarks.feet(of: .enemy, forward: 0)
        #expect(near == FightMarks.traveller && far == FightMarks.opponent)
        #expect(near.x < 0.4 && far.x > 0.6)
        #expect(near.y > far.y)
        // Neither stands in front of the other, or out of the picture.
        #expect(near.y - FightMarks.travellerHeight > 0 && far.y - FightMarks.opponentBox.y > 0)
        #expect(far.x + FightMarks.opponentBox.x / 2 < 1 && far.x - FightMarks.opponentBox.x / 2 > near.x)
        let half = FightMarks.feet(of: .enemy, forward: 0.5)
        #expect(abs(half.x - (near.x + far.x) / 2) < 1e-9)
        // One as tall as the traveller is smaller there, and as large beside them.
        #expect(FightMarks.opponentHeight < FightMarks.travellerHeight && far.y - FightMarks.opponentHeight > 0)
        #expect(FightMarks.nearness(forward: 0) == 1)
        #expect(abs(FightMarks.opponentHeight * FightMarks.nearness(forward: 1) - FightMarks.travellerHeight) < 1e-9)
    }

    @Test("What comes off a fighter says what was done, in the words the fight has always used")
    func words() {
        func splash(_ hit: Bool, _ damage: Int, _ critical: Bool, _ type: TypeChart.Effectiveness?, _ absorbed: Int?) -> FightSplashWords {
            FightSplashWords(over: .enemy, at: 1, hit: hit, damage: damage, critical: critical, effectiveness: type, absorbed: absorbed)
        }
        #expect(splash(false, 0, false, nil, nil).text == "MISS")
        #expect(splash(true, 12, false, nil, nil).text == "12")
        #expect(splash(true, 12, true, .superEffective, nil).text == "12 CRIT\nSUPER EFFECTIVE")
        #expect(splash(true, 3, false, .notVeryEffective, nil).text == "3\nNOT VERY EFFECTIVE")
        #expect(splash(true, 0, false, nil, 9).text == "BLOCKED 9")
        #expect(splash(true, 4, true, nil, 9).text == "BLOCKED 9\n4")
        let twelve = splash(true, 12, false, nil, nil)
        #expect(twelve.opacity(at: 0.9) == 0 && twelve.opacity(at: 1) == 1 && twelve.opacity(at: 2) == 0)
        #expect(twelve.rise(at: 1) == 0 && twelve.rise(at: 1.8) > twelve.rise(at: 1.2))
    }

    @Test("The plaque has a name once it is learned, and the line under the stage says what it means")
    func plaque() throws {
        #expect(FightCopy.intentText(for: .unknown(kind: .heavy, tell: "It rears up.")).plaque == "Heavy attack")
        #expect(FightCopy.intentText(for: .revealed(kind: .heavy, move: "Hammerfall", gloss: "Big.", tell: nil)).plaque == "Hammerfall")
        #expect(FightCopy.intentText(for: .staggered).plaque == "Staggered")
        for played in try Self.many.get() where !played.after.isOver {
            let board = FightBoard(played.after)
            guard case .revealed(_, _, let gloss, let tell?)? = board.intent, played.after.tellLine == tell else { continue }
            #expect(board.line == tell + " " + gloss)
        }
    }
}
