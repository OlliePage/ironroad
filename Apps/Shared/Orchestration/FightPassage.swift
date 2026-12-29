import Foundation
import IronroadCore

/// How the stage plays out one play that has already been decided.
///
/// It reads the fight's own events, in their order, and nothing else: it rolls
/// nothing, knows nothing of what is to come, and cannot change what happened.
/// Played, cut short or never seen, a passage ends on the board the fight is on.
///
/// Creatures have no attack animations (decision 36): one comes forward to
/// strike, is thrown back when it is struck, and fades when it is beaten. The
/// traveller has a body, and does all of it. So does the one they were.
struct FightPassage: Sendable, Equatable {
    /// From this time the plates say this, until the next.
    struct Cue: Sendable, Equatable {
        let at: Double
        let board: FightBoard
        /// Whether a card may be played. Never before the move it answers can be seen.
        let takesPlays: Bool
    }

    private(set) var cues: [Cue] = []
    /// When everything is still again. Of a fight that is over, when the page
    /// that says what came of it may be shown, and not before.
    private(set) var seconds = 0.0
    private(set) var splashes: [FightSplashWords] = []
    private(set) var knocks: [FightKnock] = []
    private(set) var traveller: FightTrack<FightPlace>
    private(set) var posture: FightTrack<FightPosture>
    private(set) var opponent: FightTrack<FightPlace>
    /// What an opponent with a body does with it. Of a creature it says which
    /// drawing to show (`CreatureDrawing`).
    private(set) var opponentPosture: FightTrack<FightPosture>
    private(set) var closeness: FightTrack<Double>

    private let species: Species
    private let hitPoints: Int
    /// The heavier of the traveller's own two attacks.
    private let heavyMove: String?
    /// The moment this one cut into.
    private let leaving: FightMoment?
    private var board: FightBoard
    /// When the next thing may begin.
    private var now = 0.0

    // MARK: Timings

    /// How long each part of a blow takes. Everything is in seconds.
    struct Blow: Sendable, Equatable {
        /// Drawing back, where a player sees it coming.
        let ready: Double
        /// Going in. It ends as the blow lands.
        let approach: Double
        /// Both of them stopped dead on the blow.
        let held: Double
        /// Back to their own mark.
        let back: Double

        static let light = Blow(ready: 0.16, approach: 0.14, held: 0.06, back: 0.26)
        static let heavy = Blow(ready: 0.26, approach: 0.18, held: 0.12, back: 0.32)

        var lands: Double { ready + approach }
    }

    static let entrance = 0.6
    /// Something eaten, drunk or prayed, and time to see what it did.
    static let gesture = 0.24
    static let settle = 0.2
    /// How long a play that cuts in takes to leave what it cut into.
    static let cut = 0.12
    /// How far towards the other fighter a blow is struck from.
    static let reach = (traveller: 0.5, opponent: 0.45)

    // MARK: What it is made from

    /// The stage as a fight comes up. A fresh one begins with the two of them
    /// coming to their marks. One taken up again is simply there: nothing that
    /// has been played is played again.
    init(opening session: FightSession) {
        self.init(from: FightBoard(session), at: session, leaving: nil)
        guard session.state.plays.isEmpty, !session.isOver else {
            rest(session.outcome)
            cue(takesPlays: !session.isOver)
            return
        }
        let stands = opponent.first
        traveller = FightTrack(FightPlace(forward: -0.55))
        opponent = FightTrack(FightPlace(forward: -0.3, opacity: 0))
        traveller.go(to: FightPlace(), at: 0, over: Self.entrance, .settling)
        opponent.go(to: stands, at: 0, over: Self.entrance, .settling)
        opponentPosture = FightTrack(.guarding)
        opponentPosture.go(to: Self.holds(board.enemyPose), at: 0, over: Self.entrance, .settling)
        // What it is about to do is in sight at once, so a card may be too.
        cue(takesPlays: true)
        now = Self.entrance
        seconds = now
    }

    /// What has happened between two times the same fight was looked at.
    init(from before: FightSession, to after: FightSession, leaving: FightMoment? = nil) {
        self.init(from: FightBoard(before), at: after, leaving: leaving)
        let events = Array(after.state.events.dropFirst(before.state.events.count))
        var shown = 0
        cue(takesPlays: !events.contains(where: Self.closesTheHand))
        while shown < events.count {
            let event = events[shown]
            shown += 1
            // What a guard took, and whether it staggered, belong to the blow they follow.
            var absorbed: Int?
            var staggers = false
            if case .attacked = event {
                if shown < events.count, case .blocked(let points) = events[shown] {
                    absorbed = points
                    shown += 1
                }
                if shown < events.count, events[shown] == .staggered {
                    staggers = true
                    shown += 1
                }
            }
            line = FightCopy.tellLine(for: Array(events[..<shown]), species: species)
            let ends = shown < events.count ? Self.isEnding(events[shown]) : false
            play(event, absorbed: absorbed, staggers: staggers, ends: ends)
        }
        // Whatever was shown on the way, this is where the fight is.
        now = max(now, splashes.map { $0.at + FightSplashWords.lasts }.max() ?? 0)
        arrive()
        seconds = now
    }

    private init(from board: FightBoard, at session: FightSession, leaving: FightMoment?) {
        self.session = session
        self.board = board
        self.leaving = leaving
        species = session.species
        hitPoints = session.hitPoints.maximum
        let moves = session.state.attackMoves
        let heaviest = moves.map(\.power).max()
        heavyMove = moves.contains { $0.power != heaviest } ? moves.first { $0.power == heaviest }?.name : nil
        line = board.line
        traveller = FightTrack(FightPlace())
        posture = FightTrack(.guarding)
        opponent = FightTrack(Self.stands(board.enemyPose))
        opponentPosture = FightTrack(Self.holds(board.enemyPose))
        closeness = FightTrack(1)
        // A number that has just come off somebody goes on rising.
        if let leaving { splashes = leaving.splashes.map { $0.landing(at: $0.at - leaving.seconds) } }
    }

    /// Where the fight is once all of this has been shown.
    private let session: FightSession
    /// The line that goes under the stage with whatever is being played.
    private var line: String

    private static func isEnding(_ event: FightEvent) -> Bool {
        if case .ended = event { true } else { false }
    }

    /// Whether the stage is busy with this from the start, so that a card
    /// played on top of it would hide what it did.
    private static func closesTheHand(_ event: FightEvent) -> Bool {
        switch event {
        case .attacked, .turnEnded, .ranAway, .ended: true
        default: false
        }
    }

    /// How an opponent waits on its mark, by what it is about to do. A creature
    /// with a drawing for each thing it does shows it by those instead.
    static func stands(_ pose: FightSession.EnemyPose) -> FightPlace {
        let pose = FightSession.StagePose.placeholder(for: pose)
        return FightPlace(lean: pose.leanDegrees, scale: pose.scale, opacity: pose.opacity)
    }

    /// The same, for one with a body: the heavy blow is seen coming from the
    /// weapon over the shoulder.
    static func holds(_ pose: FightSession.EnemyPose) -> FightPosture {
        switch pose {
        case .idle: .guarding
        case .windUp(.strike): .readied
        case .windUp(.heavy): .drawn
        case .staggered: .jolted
        }
    }

    /// Nothing is said twice: somebody already so goes on being so.
    private mutating func opponentHolds(_ posture: FightPosture, at time: Double, over: Double, _ ease: FightEase = .smooth) {
        if opponentPosture.last != posture { opponentPosture.go(to: posture, at: time, over: over, ease) }
    }

    private mutating func cue(at time: Double? = nil, takesPlays: Bool) {
        cues.append(Cue(at: time ?? now, board: board, takesPlays: takesPlays))
    }

    /// Says what has just been seen. Nothing else changes the line, so it never
    /// gives a blow away before it lands.
    private mutating func say() {
        if !line.isEmpty { board.line = line }
    }

    /// The plates say what the fight says, and a card may be played if it goes on.
    private mutating func arrive() {
        board = FightBoard(session)
        cue(takesPlays: !session.isOver)
    }

    // MARK: One event at a time

    private mutating func play(_ event: FightEvent, absorbed: Int?, staggers: Bool, ends: Bool) {
        switch event {
        case .attacked(let actor, let move, let hit, let damage, let critical, let effectiveness):
            let splash = FightSplashWords(
                over: actor == .character ? .enemy : .character, at: 0, hit: hit, damage: damage, critical: critical,
                effectiveness: effectiveness, absorbed: absorbed)
            switch actor {
            case .character:
                strike(move, splash, hit: hit, damage: damage, critical: critical, staggers: staggers, wins: ends)
            case .enemy:
                bear(move, splash, hit: hit, damage: damage, critical: critical, absorbed: absorbed ?? 0,
                     staggers: staggers, falls: ends)
            }
        case .negated(let move):
            bear(move, nil, hit: false, damage: 0, critical: false, absorbed: 0, staggers: false, falls: false)
        case .blockRaised(let points):
            posture.go(to: .braced, at: now, over: 0.16, .settling)
            board.block = points
            say()
            cue(takesPlays: true)
            posture.go(to: .guarding, at: now + 0.3, over: 0.18)
            now += 0.48
        case .ate(_, let healed), .redeemed(let healed), .secondWind(let healed):
            board.hitPoints += healed
            changed()
        case .drank, .prayerLit, .tempered, .caughtBreath, .quickened:
            changed()
        case .prayerSnuffed, .prayersFaded:
            // Said, but nothing waits for it.
            say()
            cue(takesPlays: cues.last?.takesPlays ?? false)
        case .reeled:
            // The move it had no footing to make.
            board.intent = nil
            cue(takesPlays: false)
            var sways = Self.stands(.staggered)
            sways.lean = 5
            opponent.go(to: sways, at: now, over: 0.22)
            opponent.go(to: Self.stands(.idle), at: now + 0.22, over: 0.24)
            opponentHolds(.guarding, at: now + 0.22, over: 0.24)
            board.enemyPose = .idle
            now += 0.46
            say()
            cue(takesPlays: false)
        case .ranAway(let success, _):
            flee(success)
        case .turnEnded:
            cue(takesPlays: false)
        case .turnStarted:
            // The new move is in sight from here, so a card can answer it.
            arrive()
            opponent.go(to: Self.stands(board.enemyPose), at: now, over: Self.settle)
            opponentHolds(Self.holds(board.enemyPose), at: now, over: Self.settle)
            now += Self.settle
        case .ended(.won):
            win()
        case .ended(.knockedOut):
            lose()
        case .ended(.fled), .staggered, .blocked, .staminaRegained, .tell, .played, .chiDrained, .chiSpent, .buffExpired:
            break
        }
    }

    /// Nothing moves for it: a bar goes up, or a line is read.
    private mutating func changed() {
        say()
        cue(takesPlays: cues.last?.takesPlays ?? false)
        now += Self.gesture
    }

    /// The traveller's blow.
    private mutating func strike(
        _ move: String, _ splash: FightSplashWords, hit: Bool, damage: Int, critical: Bool, staggers: Bool, wins: Bool
    ) {
        let blow = move == heavyMove ? Blow.heavy : .light
        let lands = now + blow.lands
        let held = blow.held + (critical ? 0.06 : 0) + (wins ? 0.12 : 0)
        posture.go(to: .drawn, at: now, over: blow.ready)
        posture.go(to: .struck, at: now + blow.ready, over: blow.approach, .gathering)
        posture.go(to: .guarding, at: lands + held, over: blow.back)
        traveller.go(to: FightPlace(forward: -0.04), at: now, over: blow.ready)
        traveller.go(to: FightPlace(forward: Self.reach.traveller), at: now + blow.ready, over: blow.approach, .gathering)
        traveller.go(to: FightPlace(), at: lands + held, over: blow.back)

        // Even the quickest blow is seen to land before anybody recovers from it.
        let free = max(lands + held, lands + 0.1)
        let stood = opponent.last
        let share = Self.share(damage, of: species.hitPoints)
        var thrown = stood
        // It steps back from a miss, and is thrown back by a hit.
        thrown.forward = hit ? -0.06 - 0.08 * share : -0.07
        thrown.lean = stood.lean + (hit ? 8 + 6 * share : 3)
        opponent.go(to: thrown, at: hit ? lands : lands - 0.06, over: 0.1, .settling)
        let heldWas = opponentPosture.last
        if hit { opponentHolds(.jolted, at: lands, over: 0.08, .settling) }

        board.enemyHitPoints = max(0, board.enemyHitPoints - damage)
        if wins { board.intent = nil }
        land(splash, at: lands, knock: hit ? SIMD2(0.8, -0.6) * Self.force(share, critical) : nil)
        say()
        // The next card may follow as soon as this one has landed.
        cue(at: lands, takesPlays: !wins)
        now = free
        if staggers {
            board.enemyPose = .staggered
            board.intent = .staggered
            cue(takesPlays: !wins)
        }
        if !wins {
            opponent.go(to: staggers ? Self.stands(.staggered) : stood, at: now, over: 0.3)
            opponentHolds(staggers ? .jolted : heldWas, at: now, over: 0.3)
        }
        now = lands + held + max(blow.back, 0.34)
    }

    /// The opponent's blow, or what a Stone Skin leaves of it.
    private mutating func bear(
        _ move: String, _ splash: FightSplashWords?, hit: Bool, damage: Int, critical: Bool, absorbed: Int,
        staggers: Bool, falls: Bool
    ) {
        let blow = species.moves.indices.contains(species.heaviestMoveIndex)
            && species.moves[species.heaviestMoveIndex].name == move ? Blow.heavy : .light
        let lands = now + blow.lands
        let held = blow.held + (critical ? 0.06 : 0) + (falls ? 0.12 : 0)
        let stopped = splash == nil || absorbed > 0
        board.intent = nil
        cue(takesPlays: false)

        var ready = opponent.last
        ready.forward = -0.05
        ready.lean += 5
        let striking = FightPlace(forward: Self.reach.opponent, lean: -9, scale: 1.06)
        opponent.go(to: ready, at: now, over: blow.ready)
        opponent.go(to: striking, at: now + blow.ready, over: blow.approach, .gathering)
        opponent.go(to: Self.stands(staggers ? .staggered : .idle), at: lands + held, over: blow.back)
        // A body draws its weapon right back for any blow. A creature's drawings
        // belong each to one move, so it strikes from the one that gave it away.
        let isLight = session.formerSelf == nil && blow == .light
        opponentHolds(isLight ? .readied : .drawn, at: now, over: blow.ready)
        opponentHolds(.struck, at: now + blow.ready, over: blow.approach, .gathering)
        opponentHolds(staggers ? .jolted : .guarding, at: lands + held, over: blow.back)

        if board.block > 0 || splash == nil { posture.go(to: .braced, at: now, over: blow.ready) }
        let share = Self.share(damage, of: hitPoints)
        if !hit, !stopped {
            // They are not there when it comes down.
            traveller.go(to: FightPlace(forward: -0.12), at: lands - 0.08, over: 0.12, .settling)
        } else {
            if damage > 0 { posture.go(to: .jolted, at: lands, over: 0.08, .settling) }
            traveller.go(to: FightPlace(forward: damage > 0 ? -0.05 - 0.07 * share : -0.03), at: lands, over: 0.1, .settling)
        }

        board.hitPoints = max(0, board.hitPoints - damage)
        // A guard is spent on the blow it met.
        board.block = 0
        board.enemyPose = staggers ? .staggered : .idle
        let force = damage > 0 ? Self.force(share, critical) : 0.008
        land(splash, at: lands, knock: hit || stopped ? SIMD2(-0.8, 0.6) * force : nil)
        say()
        cue(at: lands, takesPlays: false)
        if !falls {
            let free = max(lands + held, lands + 0.1)
            if posture.last != .guarding { posture.go(to: .guarding, at: free, over: 0.3) }
            traveller.go(to: FightPlace(), at: free, over: 0.3)
        }
        now = lands + held + max(blow.back, 0.34)
    }

    private mutating func land(_ splash: FightSplashWords?, at time: Double, knock: SIMD2<Double>?) {
        if let splash { splashes.append(splash.landing(at: time)) }
        if let knock { knocks.append(FightKnock(at: time, push: knock)) }
    }

    private static func share(_ damage: Int, of hitPoints: Int) -> Double {
        min(1, Double(damage) / Double(max(1, hitPoints)))
    }

    private static func force(_ share: Double, _ critical: Bool) -> Double {
        min(FightKnock.limit, (0.008 + 0.05 * share) * (critical ? 1.4 : 1))
    }

    // MARK: Getting away

    private mutating func flee(_ success: Bool) {
        board.intent = success ? nil : board.intent
        cue(takesPlays: false)
        posture.go(to: .fleeing, at: now, over: 0.18)
        guard success else {
            // Turned to go, and has to turn back to what is coming.
            traveller.go(to: FightPlace(forward: -0.12), at: now, over: 0.2)
            posture.go(to: .guarding, at: now + 0.24, over: 0.18)
            traveller.go(to: FightPlace(), at: now + 0.24, over: 0.18)
            say()
            cue(at: now + 0.24, takesPlays: false)
            now += 0.42
            return
        }
        for stride in 0..<5 {
            let next: FightPosture = stride.isMultiple(of: 2) ? .fleeingOn : .fleeing
            posture.go(to: next, at: now + 0.18 + 0.14 * Double(stride), over: 0.14)
        }
        traveller.go(to: Self.gone, at: now + 0.18, over: 0.7, .gathering)
        // There is nobody left to strike.
        opponent.go(to: Self.stands(.idle), at: now + 0.3, over: 0.4)
        opponentHolds(.guarding, at: now + 0.3, over: 0.4)
        say()
        cue(at: now + 0.5, takesPlays: false)
        now += 1.1
    }

    // MARK: How it ends

    /// Out of the picture, the way they came.
    private static let gone = FightPlace(forward: -0.95)
    private static let fallen = FightPlace(forward: 0.1)
    private static let beaten = FightPlace(forward: -0.16, lift: -0.02, lean: 18, opacity: 0)
    /// Standing over whoever they beat.
    private static let overThem = FightPlace(forward: 0.42, lean: -3, scale: 1.05)

    /// How long a beaten traveller lies there before anybody moves, and how long
    /// the last picture of either ending is held.
    static let stillness = 0.5
    static let held = (won: 1.1, lost: 0.6)
    static let cheers = 3

    /// The opponent is thrown back and is gone, and the traveller stands over the
    /// place. One with a body goes down as the traveller does, and stays there.
    private mutating func win() {
        let falls = opponent.steps.last?.ends ?? now
        opponent.go(to: Self.beaten, at: falls, over: 0.7, .gathering)
        let kneels = max(falls, opponentPosture.steps.last?.ends ?? 0)
        opponentHolds(.kneeling, at: kneels, over: 0.34, .gathering)
        opponentHolds(.down, at: kneels + 0.46, over: 0.34, .gathering)
        let raises = max(now, falls + 0.45)
        posture.go(to: .raised, at: raises, over: 0.35, .settling)
        closeness.go(to: 1.05, at: raises, over: 0.9)
        say()
        cue(at: raises, takesPlays: false)
        now = raises + 0.35 + Self.held.won
    }

    /// To their knees, then to the ground, and they stay there. What beat them
    /// comes and stands over them, and enjoys it (Ollie, 29 December 2026).
    private mutating func lose() {
        let kneels = max(now, posture.steps.last?.ends ?? 0) + 0.1
        posture.go(to: .kneeling, at: kneels, over: 0.4, .gathering)
        let topples = kneels + 0.4 + 0.25
        posture.go(to: .down, at: topples, over: 0.36, .gathering)
        traveller.go(to: Self.fallen, at: topples, over: 0.36, .gathering)
        let lies = topples + 0.36
        knocks.append(FightKnock(at: kneels + 0.4, push: SIMD2(0, 0.007)))
        knocks.append(FightKnock(at: lies, push: SIMD2(0, 0.014)))

        say()
        cue(at: lies, takesPlays: false)

        let comes = lies + Self.stillness
        closeness.go(to: 1.1, at: comes, over: 1.2)
        opponent.go(to: Self.overThem, at: comes, over: 0.6)
        var time = comes + 0.6 + 0.1
        // Its weapon goes up with the first of its cheers, and stays up.
        opponentHolds(.raised, at: time, over: 0.17, .settling)
        for cheer in 0..<Self.cheers {
            var up = Self.overThem
            up.lift = 0.06
            up.lean = cheer.isMultiple(of: 2) ? -8 : 6
            up.scale = 1.1
            opponent.go(to: up, at: time, over: 0.17, .settling)
            opponent.go(to: Self.overThem, at: time + 0.17, over: 0.17, .gathering)
            knocks.append(FightKnock(at: time + 0.34, push: SIMD2(0, 0.008)))
            time += 0.42
        }
        now = time + Self.held.lost
    }

    /// A fight that was already over when the stage came up.
    private mutating func rest(_ outcome: FightOutcome?) {
        switch outcome {
        case .won?:
            opponent = FightTrack(Self.beaten)
            opponentPosture = FightTrack(.down)
            posture = FightTrack(.raised)
            closeness = FightTrack(1.05)
        case .knockedOut?:
            opponent = FightTrack(Self.overThem)
            opponentPosture = FightTrack(.raised)
            posture = FightTrack(.down)
            traveller = FightTrack(Self.fallen)
            closeness = FightTrack(1.1)
        case .fled?:
            traveller = FightTrack(Self.gone)
            posture = FightTrack(.fleeing)
        case nil:
            break
        }
    }

    // MARK: Any one time

    /// What is on the stage so many seconds in. Before the beginning is the
    /// beginning, and after the end is the end.
    func moment(at time: Double) -> FightMoment {
        let time = min(max(time, 0), seconds)
        let place = traveller.span(at: time), foe = opponent.span(at: time)
        let stance = posture.span(at: time), close = closeness.span(at: time)
        let theirs = opponentPosture.span(at: time)
        var stands = place.from.towards(place.to, place.part)
        var faces = foe.from.towards(foe.to, foe.part)
        var closeness = close.from + (close.to - close.from) * close.part
        var nudge = knocks.reduce(SIMD2<Double>.zero) { $0 + $1.nudge(at: time) }
        var cutting: FightMoment.Leaving?
        if let leaving, time < Self.cut {
            let part = FightEase.smooth.along(time / Self.cut)
            stands = leaving.traveller.towards(stands, part)
            faces = leaving.opponent.towards(faces, part)
            closeness = leaving.closeness + (closeness - leaving.closeness) * part
            nudge += leaving.nudge * (1 - part)
            cutting = FightMoment.Leaving(bearing: leaving.bearing, part: part, opponentBearing: leaving.opponentBearing)
        }
        return FightMoment(
            seconds: time, traveller: stands,
            bearing: FightMoment.Bearing(from: stance.from, to: stance.to, part: stance.part), leaving: cutting,
            opponent: faces, nudge: nudge, closeness: closeness,
            splashes: splashes.filter { $0.opacity(at: time) > 0.01 },
            opponentBearing: FightMoment.Bearing(from: theirs.from, to: theirs.to, part: theirs.part))
    }
}

/// The passage on the stage, and when it began: the one clock of a fight.
///
/// It runs by the time of day, so a phone put down in the middle of a passage
/// comes back to where the fight is and not to where the picture stopped.
struct FightReel: Sendable, Equatable {
    private(set) var passage: FightPassage
    private(set) var began: Date
    /// Another for each passage, so that whoever follows one knows to start again.
    private(set) var number = 0
    /// Where the fight is, whatever has been shown of it.
    private(set) var session: FightSession

    init(opening session: FightSession, at now: Date) {
        passage = FightPassage(opening: session)
        began = now
        self.session = session
    }

    /// The fight has gone further on. A passage still playing gives way to the
    /// new one, which starts from where the fight was and not from what was
    /// still on its way: nothing lands twice.
    mutating func take(_ session: FightSession, at now: Date) {
        guard session != self.session else { return }
        // Another fight, or one that has gone on by more than a play: nobody saw
        // it happen, so the stage is simply where the fight is.
        guard session.fightID == self.session.fightID,
              session.state.plays.count == self.session.state.plays.count + 1,
              session.state.plays.starts(with: self.session.state.plays) else {
            let next = number + 1
            self = FightReel(opening: session, at: now)
            number = next
            return
        }
        let leaving = now.timeIntervalSince(began) < passage.seconds ? moment(at: now) : nil
        passage = FightPassage(from: self.session, to: session, leaving: leaving)
        began = now
        number += 1
        self.session = session
    }

    func moment(at now: Date) -> FightMoment { passage.moment(at: now.timeIntervalSince(began)) }
}
