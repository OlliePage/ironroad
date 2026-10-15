import Combine
import Foundation
import IronroadCore
import WidgetKit

@MainActor
final class WatchComplicationPublisher {
    private let settings: ConnectionSettings
    private let skills: SkillGridViewModel
    private let character: WatchScopedRead<WatchCharacterPayload>?
    private let save: (WatchComplicationContext?) -> Bool
    private let reload: (String) -> Void
    private var observations: Set<AnyCancellable> = []
    private var pending: Task<Void, Never>?
    private var identity: ReadRequestIdentity?
    private var generation = UUID()
    private var previous: WatchComplicationContext?
    private var hasPublished = false
    private var lastReload: [String: Date] = [:]
    /// An unchanged value with a newer timestamp still reloads, at most this
    /// often, so the stale-reading clock can clear.
    private let timestampRenewalInterval: TimeInterval = 900

    init(settings: ConnectionSettings, skills: SkillGridViewModel,
         character: WatchScopedRead<WatchCharacterPayload>? = nil,
         save: @escaping (WatchComplicationContext?) -> Bool = { WatchComplicationStore().save($0) },
         reload: @escaping (String) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0) }) {
        self.settings = settings
        self.skills = skills
        self.character = character
        self.save = save
        self.reload = reload
        settings.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        skills.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        character?.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        synchronize()
    }

    private func schedule() {
        guard pending == nil else { return }
        // @Published emits before mutation. Read all related values together
        // on the next actor turn, after scope invalidation/reset has finished.
        pending = Task { @MainActor [weak self] in
            guard let self else { return }
            self.pending = nil
            self.synchronize()
        }
    }

    func synchronize(now: Date = Date()) {
        let current = ReadRequestIdentity.current(settings)
        if current != identity { identity = current; generation = UUID() }
        var context: WatchComplicationContext?
        if let configuration = settings.configuration {
            var readings: [WatchComplicationMetric: WatchComplicationReading] = [:]
            var skillLevels: WatchSkillLevels?
            if skills.hasLoadedOnce, let date = skills.lastSuccessfulUpdate {
                readings[.fitness] = .headline(skills.headline, at: date)
                if let wallet = skills.kinetics {
                    readings[.kinetics] = .init(value: wallet.balance, progress: wallet.progress, updatedAt: date)
                }
                let levels = WatchSkillLevels(levels: skills.snapshots.map {
                    .init(skill: $0.skill, level: $0.level, progress: $0.progress)
                }, updatedAt: date)
                // An invalid item is refused whole, so never let the skill
                // levels stop Power, Energy and Kinetics from publishing.
                if levels.isValid { skillLevels = levels }
            }
            let energy = settings.recoveryEnergySnapshot
            if energy.storeInstanceID != "uninitialised", (try? energy.validated()) != nil {
                readings[.energy] = .init(value: Int64(energy.balance),
                    progress: Double(min(max(energy.balance, 0), 100)) / 100,
                    updatedAt: energy.refreshedAt)
            }
            context = .init(generation: generation, scope: current.scope,
                serverURL: configuration.url, readKey: configuration.key, readings: readings,
                skillLevels: skillLevels,
                character: character?.value.flatMap { WatchComplicationContext.validCharacter($0) ? $0 : nil })
        }
        guard !hasPublished || context != previous else { return }
        guard save(context) else { return }
        let reconnected = !hasPublished || previous?.generation != context?.generation
        func reloadIfNeeded(_ kind: String, changed: Bool, renewed: Bool) {
            guard reconnected || changed
                || (renewed && now.timeIntervalSince(lastReload[kind] ?? .distantPast) >= timestampRenewalInterval)
            else { return }
            reload(kind)
            lastReload[kind] = now
        }
        for metric in WatchComplicationMetric.allCases {
            let before = previous?.readings[metric]
            let after = context?.readings[metric]
            reloadIfNeeded(metric.kind, changed: before?.value != after?.value || before?.progress != after?.progress,
                           renewed: after != before)
        }
        let resourceChanged = WatchComplicationMetric.allCases.contains { metric in
            previous?.readings[metric]?.value != context?.readings[metric]?.value
                || previous?.readings[metric]?.progress != context?.readings[metric]?.progress
        } || previous?.character?.currentHitPoints != context?.character?.currentHitPoints
            || previous?.character?.maximumHitPoints != context?.character?.maximumHitPoints
        reloadIfNeeded(WatchSkillComplicationChoice.kind,
                       changed: previous?.skillLevels?.levels != context?.skillLevels?.levels || resourceChanged,
                       renewed: previous?.skillLevels != context?.skillLevels
                           || previous?.readings != context?.readings || previous?.character != context?.character)
        previous = context
        hasPublished = true
    }
}
