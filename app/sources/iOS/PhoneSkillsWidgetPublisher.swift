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
    private let appearanceCache: ReadSnapshotCache<SkillsWidgetPortrait>?
    private var savedAppearance: CachedReadSnapshot<SkillsWidgetPortrait>?
    private var barbellClearedAt = Date.distantPast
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
         appearanceCache: ReadSnapshotCache<SkillsWidgetPortrait>? = nil,
         activate: @escaping (SkillsWidgetStore, UUID) throws -> Void = { try $0.activate($1) },
         reload: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: SkillsWidgetContract.kind) }) {
        self.settings = settings
        self.skills = skills
        self.equipment = equipment
        self.bag = bag
        self.store = store
        self.appearanceCache = appearanceCache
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
            // Never reuse a prior widget generation or restore through an account change.
            savedAppearance = identity == nil ? (try? appearanceCache?.load(scope: current.scope)) : nil
            barbellClearedAt = .distantPast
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

    /// Keep a cold or superseded outfit distinct from an empty one. A cached
    /// Barbell is valid only for the very same observation of the player's bag.
    var portraitWorn: [WornSlot: ItemID]? {
        let current = ReadRequestIdentity.current(settings)
        guard settings.configuration != nil, current == identity,
              let read = skills.acceptedRead, read.identity == current,
              let outfit = read.outfitForDisplay(bag: bag?.wardrobeOutfit) else { return nil }
        if equipment.inventoryReady, let equipped = equipment.acceptedRead, equipped.identity == current {
            guard (try? ReadPayloadValidation.equipment(equipped.payload)) != nil else { return nil }
            let newer = (equipment.lastSuccessfulReadStartedAt ?? .distantPast) > barbellClearedAt
            return WornLoadout(equipment: newer ? equipped.payload : nil, bagWorn: outfit.worn)
                .bySlot.mapValues(\.itemID)
        }
        var worn = outfit.worn
        if let savedAppearance, savedAppearance.scope == current.scope, savedAppearance.observedAt == outfit.readAt,
           savedAppearance.value == .ironbound, worn[.weapon] == nil, worn[.shield] == nil {
            worn[.weapon] = ItemID(rawValue: EquipmentItemID.ironboundBarbell.rawValue)
        }
        return worn
    }

    private func widgetEquipment(for read: SkillGridAcceptedRead, current: ReadRequestIdentity) throws -> SkillsWidgetEquipment? {
        var portrait: SkillsWidgetEquipment?
        guard let outfit = read.outfitForDisplay(bag: bag?.wardrobeOutfit) else { return nil }
        var slots = Dictionary(uniqueKeysWithValues: outfit.worn.map { ($0.key.rawValue, $0.value.rawValue) })
        if equipment.inventoryReady, let equipped = equipment.acceptedRead, equipped.identity == current {
            try ReadPayloadValidation.equipment(equipped.payload)
            let currentEquipment = (equipment.lastSuccessfulReadStartedAt ?? .distantPast) > barbellClearedAt
            let loadout = WornLoadout(equipment: currentEquipment ? equipped.payload : nil, bagWorn: outfit.worn)
            let appearance: SkillsWidgetPortrait = loadout.wieldsIronboundBarbell ? .ironbound : .unarmed
            if let appearanceCache, savedAppearance?.savedAt != equipped.updatedAt || savedAppearance?.observedAt != outfit.readAt {
                // Only the resolved Barbell flag lives on the phone. No copies or workout IDs.
                do {
                    try appearanceCache.save(appearance, at: equipped.updatedAt, scope: current.scope, observedAt: outfit.readAt)
                    savedAppearance = .init(schemaVersion: 1, scope: current.scope, savedAt: equipped.updatedAt,
                                            value: appearance, observedAt: outfit.readAt)
                } catch {
                    savedAppearance = nil
                    try? appearanceCache.invalidate(scope: current.scope)
                }
            }
            portrait = .init(generation: generation, updatedAt: equipped.updatedAt, portrait: appearance)
        } else if let savedAppearance, savedAppearance.scope == current.scope, savedAppearance.observedAt == outfit.readAt {
            // Offline relaunch can restore only the exact outfit whose conflicts were resolved.
            portrait = .init(generation: generation, updatedAt: savedAppearance.savedAt, portrait: savedAppearance.value)
        }
        if portrait?.portrait == .ironbound { slots[WornSlot.weapon.rawValue] = EquipmentItemID.ironboundBarbell.rawValue }
        portrait?.slots = slots
        return portrait
    }

    func synchronize() {
        guard enabled else { return }
        let current = ReadRequestIdentity.current(settings)
        invalidate(current)
        guard settings.configuration != nil, let read = skills.acceptedRead, read.identity == current else { return }
        do {
            try ReadPayloadValidation.skills(read.payload)
            // The in-app portrait follows equipment even if the widget store is unavailable.
            if let outfit = read.outfitForDisplay(bag: bag?.wardrobeOutfit),
               outfit.worn[.weapon] != nil || outfit.worn[.shield] != nil {
                barbellClearedAt = max(barbellClearedAt, outfit.readAt)
            }
            guard durableGeneration == generation, let store else { return }
            let rows = read.payload.skills.compactMap { entry -> SkillsWidgetRow? in
                guard let skill = entry.resolvedSkill else { return nil }
                return .init(skill: skill, level: entry.level, progress: entry.progress, fading: entry.fading(at: read.updatedAt))
            }
            let portrait = try widgetEquipment(for: read, current: current)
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
