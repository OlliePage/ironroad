import Combine
import Foundation
import IronroadCore
import WidgetKit

@MainActor
final class WatchComplicationPublisher {
    private let settings: ConnectionSettings
    private let skills: SkillGridViewModel
    private let save: (WatchComplicationContext?) -> Bool
    private let reload: (WatchComplicationMetric) -> Void
    private var observations: Set<AnyCancellable> = []
    private var pending: Task<Void, Never>?
    private var identity: ReadRequestIdentity?
    private var generation = UUID()
    private var previous: WatchComplicationContext?
    private var hasPublished = false
    private var lastReload: [WatchComplicationMetric: Date] = [:]

    init(settings: ConnectionSettings, skills: SkillGridViewModel,
         save: @escaping (WatchComplicationContext?) -> Bool = { WatchComplicationStore().save($0) },
         reload: @escaping (WatchComplicationMetric) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0.kind) }) {
        self.settings = settings
        self.skills = skills
        self.save = save
        self.reload = reload
        settings.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        skills.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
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
            if skills.hasLoadedOnce, let date = skills.lastSuccessfulUpdate {
                readings[.fitness] = .init(value: Int64(skills.fitnessLevel),
                    progress: Double(skills.fitnessLevel) / 99, updatedAt: date)
                if let wallet = skills.kinetics {
                    readings[.kinetics] = .init(value: wallet.balance, progress: wallet.progress, updatedAt: date)
                }
            }
            let energy = settings.recoveryEnergySnapshot
            if energy.storeInstanceID != "uninitialised", (try? energy.validated()) != nil {
                readings[.energy] = .init(value: Int64(energy.balance), progress: Double(energy.balance) / 100,
                    updatedAt: energy.refreshedAt)
            }
            context = .init(generation: generation, scope: current.scope,
                serverURL: configuration.url, readKey: configuration.key, readings: readings)
        }
        guard !hasPublished || context != previous else { return }
        guard save(context) else { return }
        for metric in WatchComplicationMetric.allCases {
            let before = previous?.readings[metric]
            let after = context?.readings[metric]
            if !hasPublished || previous?.generation != context?.generation || before?.value != after?.value
                || before?.progress != after?.progress
                || (after != before && now.timeIntervalSince(lastReload[metric] ?? .distantPast) >= 900) {
                reload(metric)
                lastReload[metric] = now
            }
        }
        previous = context
        hasPublished = true
    }
}
