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

    /// None yet. The fox is made (`docs/character/pet-rig.md`), and waits for
    /// somebody other than its maker to agree to it and say whose it is.
    static let approved: [Skill: Approved] = [:]
}
