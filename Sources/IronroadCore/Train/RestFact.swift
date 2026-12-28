/// One checked sentence to read during a rest.
public struct RestFact: Codable, Equatable, Sendable {
    public let id: String
    /// Nil suits any exercise.
    public let muscle: Skill?
    public let text: String

    public init(id: String, muscle: Skill?, text: String) {
        self.id = id
        self.muscle = muscle
        self.text = text
    }
}

public enum RestFacts {
    /// None until they have been checked at their sources (`sh-train-rest-facts`).
    public static let builtIn: [RestFact] = []
}
