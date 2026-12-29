import AudioToolbox
import IronroadCore
import QuartzCore
import SwiftUI

/// Plays the world by itself and writes down how the phone bears it
/// (`qa-live-render-budget`). It is all a demo: no server is asked anything,
/// nothing is spent or won, and nothing of the player's is read.
@available(iOS 27.0, *)
@MainActor
@Observable
final class WorldRun {
    enum Step: Equatable {
        case preparing, playing
        /// Things only a person can do.
        case askingBattery, askingToLeave, askingLowPower
        case finished(WorldRunRecord, [URL])
        case failed(String)
    }

    let plan: WorldRunPlan
    private(set) var step = Step.preparing
    private(set) var part: WorldRunPlan.Part?
    private(set) var secondsLeft: Int
    /// One of these two is open while a part is played.
    private(set) var stage: VistaStage?
    private(set) var fight: PhoneFightCoordinator?
    private(set) var stop = 0
    private(set) var looks: TravellerLooks?
    private(set) var dress: TravellerDress?
    private(set) var isInFront = true

    @ObservationIgnored private var notes: WorldRunNotes?
    @ObservationIgnored private var kits: [Kit] = []
    @ObservationIgnored private var load: VistaLoad?
    @ObservationIgnored private var lastStop = 1
    @ObservationIgnored private var begunAt = 0.0
    @ObservationIgnored private var hasBeenSeen = false
    @ObservationIgnored private var worldPoints: [Int] = []
    @ObservationIgnored private var battery: WorldRunRecord.Battery?
    @ObservationIgnored private var isLeftOut = false
    @ObservationIgnored private var wentAway: Date?
    @ObservationIgnored private var cameBackAt: Double?

    private struct Kit: Sendable {
        let looks: TravellerLooks
        let dress: TravellerDress
        let notDrawn: [String]
    }

    /// As far as anybody can train.
    static let level = LevelCurve.maximumLevel

    init(plan: WorldRunPlan) {
        self.plan = plan
        secondsLeft = Int(plan.minutes * 60)
    }

    // MARK: From the screen

    func turn(to phase: ScenePhase) {
        isInFront = phase == .active
        if isInFront {
            guard let left = wentAway else { return }
            wentAway = nil
            let away = Date.now.timeIntervalSince(left)
            // A glance away is no test of coming back.
            guard step == .askingToLeave, away >= 5 else { return }
            cameBackAt = CACurrentMediaTime()
            notes?.returned(at: CACurrentMediaTime(), away: away)
            step = .playing
        } else {
            notes?.paused()
            if phase == .background, wentAway == nil {
                wentAway = .now
                notes?.left()
            }
        }
    }

    func show(size: CGSize) { worldPoints = [Int(size.width), Int(size.height)] }
    func memoryWarning() { notes?.memoryWarning() }
    func say(batteryAtEnd: Int) {
        battery?.atEnd = batteryAtEnd
        battery?.minutes = WorldRunPace.tidy((CACurrentMediaTime() - begunAt) / 60)
    }

    /// What is not done is not measured, and does not pass.
    func leaveOut() { isLeftOut = true }

    func drawn(_ isSeen: Bool) {
        guard isInFront else { return }
        if isSeen { hasBeenSeen = true }
        notes?.drawn(at: CACurrentMediaTime(), isSeen: isSeen)
    }

    // MARK: The run

    func play(batteryAtStart: Int) async {
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        do {
            guard let limits = WorldRunFiles.limits else { throw Fault.noLimits }
            try await prepare()
            battery = .init(atStart: batteryAtStart)
            step = .playing
            for part in plan.parts {
                try await play(part)
                try save(limits, isFinished: false)
            }

            ask(.askingBattery)
            try await play(plan.waiting(.waiting)) { [self] in battery?.atEnd != nil }
            ask(.askingToLeave)
            try await play(plan.waiting(.comingBack)) { [self] in cameBackAt.map { CACurrentMediaTime() - $0 >= 20 } ?? false }
            if !ProcessInfo.processInfo.isLowPowerModeEnabled {
                ask(.askingLowPower)
                try await play(plan.waiting(.waiting)) { ProcessInfo.processInfo.isLowPowerModeEnabled }
            }
            step = .playing
            if ProcessInfo.processInfo.isLowPowerModeEnabled {
                secondsLeft = Int(plan.minutes * 60) / plan.rounds
                for part in plan.lowPower { try await play(part) }
            }

            part = nil
            guard let (record, files) = try save(limits, isFinished: true) else { return }
            call()
            step = .finished(record, files)
        } catch is CancellationError {
        } catch {
            step = .failed("\(error)")
        }
    }

    enum Fault: Error { case noLimits }

    private func ask(_ question: Step) {
        isLeftOut = false
        step = question
        call()
    }

    /// The phone lies on a table by itself, so it calls out.
    private func call() { AudioServicesPlayAlertSound(1_007) }

    @discardableResult
    private func save(_ limits: WorldRunLimits, isFinished: Bool) throws -> (WorldRunRecord, [URL])? {
        guard var notes else { return nil }
        if let battery { notes.battery(battery) }
        notes.sized(worldPoints)
        let record = notes.summed(highestMemoryMB: WorldRunPhone.memory().highest, isFinished: isFinished)
        return (record, try WorldRunFiles.save(record, limits))
    }

    /// Weighs the road and picks the kit. Nothing here is timed, and what it
    /// read is let go of, so that the first road is as slow as a player's.
    private func prepare() async throws {
        let register = VistaMeshLoader().register
        let level = Self.level
        let (weight, kits) = try await Task.detached(priority: .userInitiated) { () async throws -> (WorldRunWeight, [Kit]) in
            let weight = try await VistaWorld(region: .lowlands).weighed(register)
            let wardrobe = try TravellerFigure.readWardrobe()
            let channels = AvatarChannels(levels: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }))
            let kits = ["plate", "leather"].map { set -> Kit in
                let kit = wardrobe.fullKit(set)
                return Kit(
                    looks: TravellerLooks(channels: channels, equipped: kit.map(\.id)),
                    dress: wardrobe.dress(channels: channels, equipped: kit), notDrawn: wardrobe.notDrawn(kit))
            }
            return (weight, kits)
        }.value
        self.kits = kits
        load = weight.load
        lastStop = weight.lastStop
        begunAt = CACurrentMediaTime()
        notes = WorldRunNotes(
            WorldRunRecord(
                began: .now, device: WorldRunPhone.device,
                scene: .init(
                    region: WorldRegion.lowlands.name, worldPoints: worldPoints, triangles: weight.cost.triangles, draws: weight.cost.draws,
                    modelsReady: weight.modelsReady, modelsAsked: weight.modelsAsked, standInShare: weight.load.share, level: Self.level,
                    kits: kits.map { $0.looks.equipped.map(\.rawValue) }, kitNotDrawn: Set(kits.flatMap(\.notDrawn)).sorted())),
            at: begunAt, highestMemoryMB: WorldRunPhone.memory().highest)
    }

    private func play(_ part: WorldRunPlan.Part, until isDone: (() -> Bool)? = nil) async throws {
        let first = WorldRunPlan.firstStop(part.light, of: lastStop, legs: plan.legs)
        // Another kit each round, as changing it makes the traveller anew.
        let kit = kits[part.round % kits.count]
        (looks, dress, stop) = (kit.looks, kit.dress, first)
        hasBeenSeen = false
        notes?.begin(part, at: CACurrentMediaTime(), isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        switch part.place {
        case .road: stage = road(part.light, from: first)
        case .fight: fight = .demo(species: "anvil")
        }
        self.part = part
        defer { (stage, fight) = (nil, nil) }

        var (played, stood) = (0.0, 0.0)
        var last = CACurrentMediaTime()
        var (nextMoment, nextPlay) = (last, last + 2)
        let left = secondsLeft
        while !(isDone.map { $0() || isLeftOut } ?? (played >= part.seconds ?? 0)) {
            try await Task.sleep(for: .milliseconds(100))
            let now = CACurrentMediaTime()
            let passed = min(now - last, 0.5)
            last = now
            guard isInFront else { continue }
            played += passed
            if part.seconds != nil, secondsLeft != max(0, left - Int(played)) { secondsLeft = max(0, left - Int(played)) }
            if let stage {
                stood = hasBeenSeen && stage.hasArrived(at: stop) ? stood + passed : 0
                if stood >= 1 {
                    stop = WorldRunPlan.stop(after: stop, first: first, last: lastStop)
                    stood = 0
                }
            } else if now >= nextPlay {
                nextPlay = now + fightOn()
            }
            if now >= nextMoment {
                notes?.note(WorldRunPhone.moment(at: now - begunAt))
                nextMoment = now + 1
            }
        }
        for fault in [stage?.fault].compactMap(\.self) + (stage?.modelFaults ?? []) { notes?.fault(fault) }
        notes?.end(at: CACurrentMediaTime(), played: played)
    }

    private func road(_ light: WorldRunPlan.Light, from stop: Int) -> VistaStage {
        let hour = light.hour(in: .lowlands)
        let stage = VistaStage(stop: stop, load: load) { hour }
        stage.onDrawn = { [weak self] in self?.drawn($0) }
        stage.onReady = { [weak self] in self?.notes?.ready($0, seconds: $1) }
        return stage
    }

    /// Plays the next card, and answers how long it takes to be seen.
    private func fightOn() -> Double {
        guard let fight, !fight.isPlayingOut else { return 0.5 }
        guard case .fighting(let before) = fight.phase else {
            // The next one takes a moment to stand there, which is not a late picture.
            notes?.paused()
            self.fight = .demo(species: "anvil")
            return 2
        }
        if let card = before.hand.first(where: \.isPlayable) { fight.play(card.id) }
        if fight.session == before { fight.endTurn() }
        guard let after = fight.session else { return 1 }
        return FightPassage(from: before, to: after).seconds + 0.4
    }
}
