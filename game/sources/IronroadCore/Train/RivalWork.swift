import Foundation

extension ExerciseAttributionTable {
    /// The same defaults used at the HevyKit boundary.
    public static let primaryShare = 1.0
    public static let secondaryShare = 0.33

    func shares(for id: String) -> [LiftingXP.Attribution] {
        guard let roles = roles(for: id) else { return [] }
        return Skill.allCases.compactMap { skill in
            roles[skill].map { .init(skill: skill, share: $0 == .main ? Self.primaryShare : Self.secondaryShare) }
        }
    }
}

/// Decisions about training stop at the evidence boundary. Scoring, level
/// gains and the quality of a draw are all left to the ordinary player rules.
struct RivalWork {
    let title: String
    let minutes: Int
    let cardio: ActivityEvidence?
    let lifts: [String: [RookLift]]?
    let lines: [String]

    init?(slot: RivalSlot, levels: [Skill: Int], energy: Int, lastMinutes: Int,
          last: [String: RookLift], shared: [String: [RookLift]]?) {
        var effort = slot.performance
        let takeItEasy = energy < 80 || lastMinutes >= 60 || slot.sleep < 6
        let challenge = takeItEasy ? -1 : slot.challenge
        if let shared, !shared.isEmpty {
            var usable: [String: [RookLift]] = [:]
            var left = LoggedWorkoutLimits.sets
            for id in shared.keys.sorted().prefix(LoggedWorkoutLimits.exercises) {
                guard let rows = shared[id], !ExerciseAttributionTable.builtIn.shares(for: id).isEmpty else { continue }
                let valid = rows.prefix(min(LoggedWorkoutLimits.setsPerExercise, left)).filter {
                    (0.5...LoggedWorkoutLimits.kilograms).contains($0.kilograms)
                        && (1...LoggedWorkoutLimits.repetitions).contains($0.reps)
                }
                guard !valid.isEmpty else { continue }
                usable[id] = valid
                left -= valid.count
            }
            guard !usable.isEmpty else { return nil }
            self.init(title: "Training together", sets: usable)
        } else if let plan = slot.plan, let activity = plan.activity {
            let ability = Double(levels[.endurance] ?? 1)
            let target = 20 + min(40, Int(ability)) + 5 * challenge
            let minutes = effort.draw() < 0.12 ? max(2, target / 2) : target
            let seconds = Double(minutes * 60)
            let pace = (0.92 + effort.draw() * 0.16) * (1 + min(ability, 80) / 180)
            let metres = (seconds * (activity == .cycling ? 4.3 : activity == .rowing ? 2.8 : 2.1) * pace).rounded()
            let watts = activity == .cycling ? (110 * pace).rounded() : nil
            let evidence = ActivityEvidence(activity: activity, source: .hevy, activeSeconds: seconds,
                                            elapsedSeconds: seconds, distanceMetres: metres,
                                            averageWatts: watts, plannedSeconds: Double(target * 60))
            self.init(title: plan.title, minutes: minutes, evidence: evidence)
        } else if let plan = slot.plan, let routine = StarterRoutines.all.first(where: { $0.title == plan.title }) {
            var sets = [String: [RookLift]]()
            for exercise in routine.exercises {
                let id = exercise.templateID
                let roles = ExerciseAttributionTable.builtIn.roles(for: id) ?? [:]
                let level = roles.filter { $0.value == .main }.keys.compactMap { levels[$0] }.max() ?? 1
                let start = Self.openingLoad(for: id, level: level)
                let increment = start >= 15 ? 2.5 : 0.5
                let weight = last[id].map { prior in
                    let earnedStep = prior.reps >= 8 && !takeItEasy && effort.draw() < 0.65
                    return min(3 * start, prior.kilograms + (earnedStep ? increment : 0))
                } ?? start
                let count = max(1, min(level < 5 ? 2 : 4, exercise.sets + challenge))
                for _ in 0..<count {
                    let reps = effort.draw() < 0.16 ? 5 + Int(effort.draw() * 3) : 8
                    sets[id, default: []].append(.init(kilograms: weight, reps: reps))
                    if reps < 8 { break }
                }
                if effort.draw() < 0.06 { break }
            }
            self.init(title: plan.title, sets: sets)
        } else {
            return nil
        }
    }

    static func openingLoad(for id: String, level: Int) -> Double {
        let barbell = CanonicalLiftMovements.entry(for: id)?.movement.mark == "BB"
        let base = barbell ? 15.0 : 5.0
        return (base * (1 + Double(level - 1) / 25) * 2).rounded() / 2
    }

    private init(title: String, minutes: Int, evidence: ActivityEvidence) {
        self.title = title
        self.minutes = minutes
        cardio = evidence
        lifts = nil
        let metres = Int(evidence.distanceMetres ?? 0)
        let target = Int((evidence.plannedSeconds ?? 0) / 60)
        lines = ["\(metres) m · \(minutes) min", "Target · \(target) min"]
    }

    private init(title: String, sets: [String: [RookLift]]) {
        self.title = title
        lifts = sets
        cardio = nil
        minutes = min(180, 5 + sets.values.reduce(0) { $0 + $1.count } * 4)
        lines = sets.keys.sorted().map { id in
            let name = CanonicalLiftMovements.entry(for: id)?.capturedTitle ?? "Lift"
            let rows = (sets[id] ?? []).map { row in
                let kg = String(format: "%g", row.kilograms)
                return "\(kg) kg × \(row.reps)"
            }
            return name + " · " + rows.joined(separator: ", ")
        }
    }

    var exercises: [LiftingXP.Exercise] {
        guard let lifts else { return [] }
        return lifts.keys.sorted().map { id in
            let inputs = (lifts[id] ?? []).map {
                LiftingXP.Set(weightKilograms: $0.kilograms, repetitions: Double($0.reps), kind: .normal)
            }
            return .init(id: id, sets: inputs, attribution: ExerciseAttributionTable.builtIn.shares(for: id))
        }
    }

    func modifiers(exercises: [LiftingXP.Exercise], worn: [WornSlot: ItemID], levels: [Skill: Int],
                   version: ScoringVersion) -> (values: [String: [Skill: Double]], used: [ItemID]) {
        let bars = exercises.map(\.id).filter { CanonicalLiftMovements.entry(for: $0)?.movement.mark == "BB" }
        let chest = bars.filter { ExerciseAttributionTable.builtIn.roles(for: $0)?[.chest] == .main }
        let boosts = worn.values.compactMap { EquipmentItemID(rawValue: $0.rawValue) }
            .flatMap { EquipmentCatalog.item($0).xpBoosts } + Barbells.boosts(worn: worn, levelsBySkill: levels)
        let equipment = EquipmentXPModifier.modifiers(
            boosts: boosts, taggedExerciseIDs: ["barbell": Set(chest), Barbells.exerciseTag: Set(bars)])
        let outfit = OutfitLadder.live.wornPieces(worn, levelsBySkill: levels)
        var used = outfit.map(\.itemID)
        if !equipment.isEmpty, let weapon = worn[.weapon] { used.append(weapon) }
        let values = OutfitAtIngest.modifiers(worn: outfit, exercises: exercises, over: equipment, version: version)
        return (values, used)
    }
}
