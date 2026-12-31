import Foundation

/// Why everybody's levels could not be read, or a name could not be kept.
enum FriendsProblem: Error, Equatable, CaseIterable { case noSignal, serverBusy, badName }

/// The words of the list of everybody who plays, and of the name they go by.
enum FriendsCopy {
    static let title = "Total level", you = "You"
    static let tryAgain = "TRY AGAIN"

    static let yourName = "Your name"
    /// All that anybody else sees, said wherever the name is asked for.
    static let whoSees = "Everybody who plays sees this name with your total level and skill levels. Sharing your worn gear is optional."
    static let save = "SAVE", notNow = "Not now", saved = "Saved"

    /// Over the list, of those who went past the player since they last opened it.
    static func passed(_ names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: "\(names[0]) passed you"
        case 2: "\(names[0]) and \(names[1]) passed you"
        default: "\(names[0]) and \(names.count - 1) others passed you"
        }
    }

    /// With that line, of a place lost since then: "3rd, was 2nd".
    static func fell(to place: Int, from was: Int) -> String { "\(ordinal(place)), was \(ordinal(was))" }

    private static func ordinal(_ place: Int) -> String {
        let ending = (11...13).contains(place % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][place % 10] ?? "th"
        return "\(place)\(ending)"
    }

    static func totalLevel(_ total: Int) -> String { "Total level: \(total)" }

    static func problem(_ problem: FriendsProblem) -> String {
        switch problem {
        case .noSignal: "That needs a signal."
        case .serverBusy: "Ironroad isn't answering."
        case .badName: "A name is one line of up to 40 letters with no @ in it."
        }
    }

    /// Over a list that could not be read again.
    static func old(_ problem: FriendsProblem) -> String { "\(Self.problem(problem)) This is the last list." }
}
