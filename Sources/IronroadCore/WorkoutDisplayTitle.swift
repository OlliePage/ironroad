import Foundation

public enum WorkoutDisplayTitle {
    /// Display only: the Log and persisted debit retain the source's title.
    public static func make(_ raw: String) -> String {
        var stack: [Character] = []
        var result = ""
        for character in raw {
            if character == "(" || character == "[" { stack.append(character); continue }
            if (character == ")" && stack.last == "(") || (character == "]" && stack.last == "[") {
                stack.removeLast(); continue
            }
            if stack.isEmpty { result.append(character) }
        }
        let title = (result.components(separatedBy: " - ").last ?? result)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? "Workout" : title
    }
}
