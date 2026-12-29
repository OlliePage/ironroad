import Foundation

/// Which Hevy library exercises a diary task reads. The strength standards'
/// matcher shape with an exact-title list added, because several diary
/// movements are best named outright ("Dumbbell Row", "Pistol Squat").
///
/// A title in `exactTitles` matches on its own. Any other title must satisfy
/// `anyOf` (when not empty), every `allOf`, and none of `noneOf`; a matcher
/// with neither `anyOf` nor `allOf` matches no other title unless
/// `anyTitle` says every title of the right type counts. The type must be in
/// `types`, the primary muscle group must be allowed, and a custom template
/// never matches: the diaries read Hevy's library, not what someone typed.
///
/// Moved into its own file (pl-content-pipeline, Task 4): the named
/// movements themselves (`.bench`, `.squat`, …) now come from the content
/// file's `movement` table (`DiaryCatalogue.builtIn.movements`), but the
/// matcher shape they build is unchanged.
public struct DiaryLiftMatcher: Sendable, Equatable {
    public let id: String
    /// Captured movement identity for strict standards; ordinary diary matchers stay title-based.
    public let canonicalMovementKey: String?
    public let anyOf: [String]
    public let allOf: [String]
    public let noneOf: [String]
    public let exactTitles: [String]
    public let anyTitle: Bool
    public let types: Set<String>
    public let primaryMuscleGroups: Set<String>?
    public let excludedPrimaryMuscleGroups: Set<String>

    public init(
        id: String,
        canonicalMovementKey: String? = nil,
        anyOf: [String] = [],
        allOf: [String] = [],
        noneOf: [String] = [],
        exactTitles: [String] = [],
        anyTitle: Bool = false,
        types: Set<String>,
        primaryMuscleGroups: Set<String>? = nil,
        excludedPrimaryMuscleGroups: Set<String> = []
    ) {
        self.id = id
        self.canonicalMovementKey = canonicalMovementKey
        self.anyOf = anyOf.map { $0.lowercased() }
        self.allOf = allOf.map { $0.lowercased() }
        self.noneOf = noneOf.map { $0.lowercased() }
        self.exactTitles = exactTitles.map { $0.lowercased() }
        self.anyTitle = anyTitle
        self.types = types
        self.primaryMuscleGroups = primaryMuscleGroups
        self.excludedPrimaryMuscleGroups = excludedPrimaryMuscleGroups
    }

    public func matches(title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool, templateID: String? = nil) -> Bool {
        guard !isCustom, let type, types.contains(type) else { return false }
        if let allowed = primaryMuscleGroups {
            guard let primaryMuscleGroup, allowed.contains(primaryMuscleGroup) else { return false }
        }
        if let primaryMuscleGroup, excludedPrimaryMuscleGroups.contains(primaryMuscleGroup) { return false }
        let captured = canonicalMovementKey == nil ? nil : templateID.flatMap(CanonicalLiftMovements.entry(for:))
        if let captured, captured.movement.key != canonicalMovementKey { return false }
        let lowered = (captured?.capturedTitle ?? title).lowercased()
        if exactTitles.contains(lowered) { return true }
        if anyTitle { return !noneOf.contains { lowered.contains($0) } }
        guard !anyOf.isEmpty || !allOf.isEmpty else { return false }
        if !anyOf.isEmpty, !anyOf.contains(where: { lowered.contains($0) }) { return false }
        guard allOf.allSatisfy({ lowered.contains($0) }) else { return false }
        return !noneOf.contains { lowered.contains($0) }
    }

    public func matches(_ set: DiarySetEvidence) -> Bool {
        matches(title: set.title, type: set.templateType,
                primaryMuscleGroup: set.primaryMuscleGroup, isCustom: set.isCustom, templateID: set.templateID)
    }

    /// A known variant of this exact standard movement, excluded solely by
    /// its equipment. Unknown/custom titles cannot establish a near miss.
    func excludesStandardEquipment(_ set: DiarySetEvidence) -> Bool {
        guard let key = canonicalMovementKey, allOf.contains("barbell"),
              !set.isCustom, let type = set.templateType, types.contains(type),
              let templateID = set.templateID, let captured = CanonicalLiftMovements.entry(for: templateID),
              captured.movement.key == key, captured.movement.mark != "BB" else { return false }
        if let allowed = primaryMuscleGroups {
            guard let primary = set.primaryMuscleGroup, allowed.contains(primary) else { return false }
        }
        if let primary = set.primaryMuscleGroup, excludedPrimaryMuscleGroups.contains(primary) { return false }
        return true
    }
}
