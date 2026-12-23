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
        // "Full Body A" is a name; the "A" of "Upper - A" is not, nor the "5x5" of
        // "Strength - 5x5".
        let last = result.components(separatedBy: " - ").last ?? result
        let title = (last.filter(\.isLetter).count < 3 ? result : last)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? "Workout" : title
    }
}
