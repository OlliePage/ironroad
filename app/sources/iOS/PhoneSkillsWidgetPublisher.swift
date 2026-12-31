import Combine
import Foundation
import IronroadCore
import WidgetKit

/// The phone is the sole writer. The extension receives no URL, credential,
/// raw Health sample or request capability.
@MainActor
final class PhoneSkillsWidgetPublisher: ObservableObject {
    @Published private(set) var errorMessage: String?
    private let settings: ConnectionSettings
    private let skills: SkillGridViewModel
    private let equipment: PhoneEquipmentViewModel
    private let bag: PhoneBagStore?
    private let store: SkillsWidgetStore?
    private let reload: () -> Void
    private let activate: (SkillsWidgetStore, UUID) throws -> Void
    private var durableGeneration: UUID?
    private let enabled: Bool
    private var identity: ReadRequestIdentity?
    private var generation = UUID()
    private var observations: Set<AnyCancellable> = []
    private var pending: Task<Void, Never>?
    private var previous: SkillsWidgetSnapshot?
    private var holding: [HoldingWorkout] = []

    init(settings: ConnectionSettings, skills: SkillGridViewModel, equipment: PhoneEquipmentViewModel,
         bag: PhoneBagStore? = nil, store: SkillsWidgetStore? = .shared(), enabled: Bool = true,
         activate: @escaping (SkillsWidgetStore, UUID) throws -> Void = { try $0.activate($1) },
         reload: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: SkillsWidgetContract.kind) }) {
        self.settings = settings
        self.skills = skills
        self.equipment = equipment
        self.bag = bag
        self.store = store
        self.enabled = enabled
        self.reload = reload
        self.activate = activate
        guard enabled else { return }
        settings.$configurationVersion.dropFirst().sink { [weak self] version in
            guard let self else { return }
            // Revoke synchronously: @Published has not assigned the version yet.
            self.invalidate(.current(settings, version: version))
            self.schedule()
        }.store(in: &observations)
        settings.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        skills.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        bag?.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        equipment.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &observations)
        synchronize()
    }

    private func schedule() {
        guard pending == nil else { return }
        pending = Task { @MainActor [weak self] in
            guard let self else { return }
            self.pending = nil
            self.synchronize()
        }
    }

    private func invalidate(_ current: ReadRequestIdentity) {
        if current != identity {
            identity = current
            generation = UUID()
            durableGeneration = nil
            previous = nil
            holding = []
        }
        guard durableGeneration != generation else { return }
        do {
            guard let store else { throw CocoaError(.fileNoSuchFile) }
            // Remove the old authority before attempting the replacement. A
            // failed activation must not keep the previous account readable.
            try store.revoke()
            try activate(store, generation)
            durableGeneration = generation
            errorMessage = nil
        } catch { errorMessage = "Widget sharing is unavailable." }
        reload()
    }

    /// What Home last read of the player's own workouts.
    func share(holding: [HoldingWorkout]) {
        self.holding = holding
        schedule()
    }

    func synchronize() {
        guard enabled else { return }
        let current = ReadRequestIdentity.current(settings)
        invalidate(current)
        guard durableGeneration == generation, let store, settings.configuration != nil,
              let read = skills.acceptedRead, read.identity == current else { return }
        do {
            try ReadPayloadValidation.skills(read.payload)
            let rows = read.payload.skills.compactMap { entry -> SkillsWidgetRow? in
                guard let skill = entry.resolvedSkill else { return nil }
                return .init(skill: skill, level: entry.level, progress: entry.progress, fading: entry.fading(at: read.updatedAt))
            }
            var portrait: SkillsWidgetEquipment?
            if equipment.inventoryReady, let equipped = equipment.acceptedRead, equipped.identity == current {
                try ReadPayloadValidation.equipment(equipped.payload)
                // Match PhoneEquipmentScreen, including its conflict rules.
                // Never publish ownership, spare copies or inventory stacks.
                let loadout = WornLoadout(equipment: equipped.payload, bagWorn: bag?.worn ?? [:])
                let slots = Dictionary(uniqueKeysWithValues: loadout.bySlot.map { ($0.key.rawValue, $0.value.itemID.rawValue) })
                portrait = .init(generation: generation, updatedAt: equipped.updatedAt,
                                 portrait: loadout.wieldsIronboundBarbell ? .ironbound : .unarmed, slots: slots)
            }
            let fading = Dictionary(rows.compactMap { row in row.fading.map { (row.skill, $0) } }, uniquingKeysWith: { first, _ in first })
            let best = HoldingWorkout.ranked(holding, fading: fading).first
            let snapshot = SkillsWidgetSnapshot(generation: generation, updatedAt: read.updatedAt,
                totalLevel: HeadlineNumbers.totalLevel(levelsBySkill: Dictionary(uniqueKeysWithValues: rows.map { ($0.skill, $0.level) })), skills: rows, equipment: portrait,
                holding: best.map { .init(title: $0.title, count: $0.holds(fading).count) })
            guard snapshot.isValid, snapshot != previous,
                  current == .current(settings), skills.acceptedRead?.identity == current else { return }
            try store.save(snapshot)
            previous = snapshot
            errorMessage = nil
            reload()
        } catch { errorMessage = "Widget sharing is unavailable." }
    }
}

/// A widget link opens a destination; it is never the tab's toggle gesture.
/// The injected cleanup only dismisses local presentation, not gameplay state.
@MainActor
enum PhoneSkillsWidgetRoute {
    @discardableResult
    static func open(_ url: URL, shell: inout ShellOverlayPresentation,
                     dismissPresentations: () -> Void) -> Bool {
        guard SkillsWidgetContract.accepts(url) else { return false }
        dismissPresentations()
        if shell.openDestination != .skills { shell.select(.skills) }
        return true
    }
}
