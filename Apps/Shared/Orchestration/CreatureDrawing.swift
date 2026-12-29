/// Which of a creature's drawings is on the stage.
///
/// Its plain one is `Species.art`, and shows it on guard. Each of the others has
/// what it is doing after that name: `species_fell_wolf_drawn` is the wolf about
/// to pounce. `tools/world/ironroad_creatures` draws them.
enum CreatureDrawing {
    /// The best drawing there is of a creature doing this, or nil for one that
    /// nobody has drawn.
    static func name(of art: String, _ posture: FightPosture, isDrawn: (String) -> Bool) -> String? {
        guard isDrawn(art) else { return nil }
        guard let what = suffix(for: posture) else { return art }
        let name = art + "_" + what
        return isDrawn(name) ? name : art
    }

    /// Whether a creature's own drawings show what it does. One with a single
    /// drawing leans, grows and fades instead.
    static func isPosed(_ art: String, isDrawn: (String) -> Bool) -> Bool {
        isDrawn(art) && isDrawn(art + "_drawn")
    }

    private static func suffix(for posture: FightPosture) -> String? {
        switch posture {
        case .readied: "readied"
        case .drawn: "drawn"
        case .struck: "struck"
        case .jolted, .kneeling: "jolted"
        case .down: "down"
        case .raised: "raised"
        case .guarding, .braced, .fleeing, .fleeingOn: nil
        }
    }
}

extension FightPlace {
    /// Where a creature stands whose drawings show what it does. It is larger as
    /// it comes nearer, swells a little with each cry over somebody it has
    /// beaten, and lies where it falls.
    func posed(_ posture: FightPosture) -> FightPlace {
        var place = FightPlace(forward: forward)
        place.scale = FightMarks.nearness(forward: forward) * (1 + max(0, lift) / 2)
        // It is seen to arrive. After that nothing makes it fade.
        switch posture {
        case .guarding, .readied, .drawn: place.opacity = opacity
        default: break
        }
        return place
    }
}
