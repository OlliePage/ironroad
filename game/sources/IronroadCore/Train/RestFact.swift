import Foundation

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
    /// The `rest_fact` rows of the content file, in its order, as compiled into
    /// this build. Only that key is read out of the compiled copy.
    public static let builtIn: [RestFact] = {
        struct Compiled: Decodable { let restFacts: [RestFactRow] }
        guard let compiled = try? JSONDecoder().decode(Compiled.self, from: Data(BuiltInContent.json.utf8)) else {
            preconditionFailure("RestFacts.builtIn: BuiltInContent.json failed to decode")
        }
        return compiled.restFacts.map { RestFact(id: $0.id, muscle: $0.muscle.flatMap(Skill.init(rawValue:)), text: $0.text) }
    }()
}
