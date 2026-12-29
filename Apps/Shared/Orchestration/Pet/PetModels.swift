import IronroadCore

/// The pets that have a model of their own to walk the road with.
///
/// There are fifteen, one for each skill, and each is to be its own creature. A
/// pet that is not in this list is not seen on the road at all: no block, badge
/// or picture stands in for it.
enum PetModels {
    struct Approved: Sendable, Equatable {
        /// `<file>.glb`, from `assets/pets`.
        let file: String
        /// The row of `docs/art/decision-log.md` that let it in.
        let decision: String
    }

    static let approved: [Skill: Approved] = [
        // A first version. Without this line the road has no pet.
        .endurance: Approved(file: "fox", decision: "AD-063"),
    ]
}
