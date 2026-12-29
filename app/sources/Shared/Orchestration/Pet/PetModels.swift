import IronroadCore

/// The pets that have a model of their own to walk the road with.
///
/// There are fifteen, one for each skill, and each is to be its own creature. A
/// pet that is not in this list is not seen on the road at all: no block, badge
/// or picture stands in for it.
enum PetModels {
    struct Approved: Sendable, Equatable {
        /// `<file>.glb`, from `design/assets/pets`.
        let file: String
        /// The row of `docs/art/decision-log.md` that let it in.
        let decision: String
    }

    static let approved: [Skill: Approved] = [
        // First versions. Without its line a pet is not on the road.
        .endurance: Approved(file: "fox", decision: "AD-063"),
        .flexibility: Approved(file: "deer", decision: "AD-064"),
        .conditioning: Approved(file: "tortoise", decision: "AD-065"),
    ]

    /// By file, what an animal does that the others do not.
    static let manners: [String: PetManner] = [
        "deer": PetManner(kind: .hoofed, stretches: true),
        "tortoise": PetManner(kind: .shelled, strides: 1.5),
    ]
}
