import Foundation
import Testing

/// Source scan over the apps (audit findings F25 and F41): a routine title is
/// the player's own words and is shown in its own case, and a game-font title
/// carries a line limit so it cannot run to three lines.
///
/// For each `Text(` the scan takes the whole view expression with
/// `SwiftCallChain` (the balanced argument list and the `.modifier(…)` chain
/// that follows, over as many lines as it takes), reading code only, with
/// comments and string contents masked by `SwiftLiteralMask`. It fails on:
///
/// - `.uppercased()` applied to a routine title (`workout.title`,
///   `workoutTitle`, `routine.title`, `parentWorkoutTitle`, any `.title`);
/// - an uppercased `Text` in the game face with no `.lineLimit(` of its own;
/// - a `Text` of a routine title in the game face with no `.lineLimit(`,
///   uppercased or not.
///
/// A limit or font set on a parent container is outside the expression and is
/// not seen, so such a site needs a limit on the `Text` itself. A deliberate
/// exception goes in `allowed`, keyed by the line's own text with a reason, one
/// entry per occurrence. The list may only shrink: an entry that no longer
/// matches a site fails the test, so a fixed site is struck off.
@Suite("Routine title case scan")
struct RoutineTitleCaseScanTests {
    struct Allowed {
        let path: String
        let line: String
        let reason: String
    }

    struct Finding: Equatable {
        let path: String
        let line: String
        let number: Int
        let rule: String
    }

    static let allowed: [Allowed] = [
        Allowed(
            path: "Apps/iOS/PhoneActivityReceiptView.swift",
            line: "Text(receipt.title.uppercased())",
            reason: "receipt.title is a fixed activity name (ActivityDisplayCopy.title), never a routine title"),
        Allowed(
            path: "Apps/watchOS/WatchActivityReceiptView.swift",
            line: "Text(receipt.title.uppercased())",
            reason: "receipt.title is a fixed activity name (ActivityDisplayCopy.title), never a routine title"),
        Allowed(
            path: "Apps/iOS/PhoneAdventureLogScreen.swift",
            line: "Text(exercise.title.uppercased())",
            reason: "exercise.title is an exercise name from the Hevy template, not a routine"),
        Allowed(
            path: "Apps/iOS/PhoneSkillDetailScreen.swift",
            line: "Text(effect.title.uppercased())",
            reason: "effect.title is fixed effect copy, not a routine title"),
        Allowed(
            path: "Apps/iOS/PhoneSkillDetailScreen.swift",
            line: "Text(exercise.title.uppercased())",
            reason: "exercise.title is an exercise name from the Hevy template, not a routine"),
        Allowed(
            path: "Apps/watchOS/WatchSkillGridScreen.swift",
            line: "IronroadStyle.numberText(exercise.title.uppercased(), size: 12)",
            reason: "exercise.title is an exercise name, not a routine"),
        Allowed(
            path: "Apps/iOS/WorldMap/PhoneShellOverlay.swift",
            line: #"Text(custom?.text ?? displayed?.title.uppercased() ?? "")"#,
            reason: "the world destination title is fixed copy; a page's own title comes in its own case"),
        Allowed(
            path: "Apps/iOS/Train/LiveWorkoutBar.swift",
            line: "Text(block?.title ?? workout.title)",
            reason: "names wrap and are never cut in Train, and the bar grows with them (design/contract/train)"),
        Allowed(
            path: "Apps/iOS/Train/WorkoutFirstLook.swift",
            line: "Text(workout.title)",
            reason: "names wrap and are never cut in Train (design/contract/train)"),
        Allowed(
            path: "Apps/iOS/PhoneHomeScreen.swift",
            line: "Text(workout.title)",
            reason: "Home shows the latest workout's whole title beside its XP, on as many lines as it needs (audit F17)"),
        Allowed(
            path: "Apps/iOS/Pad/PadHomeCards.swift",
            line: "Text(workout.title).font(IronroadStyle.gameFont(size: 20))",
            reason: "as on the iPhone's Home: the latest workout's whole title (audit F17)"),
        Allowed(
            path: "Apps/iOS/Pad/PadLogParts.swift",
            line: "Text(workout.title)",
            reason: "a long name wraps in the Log's row and is never cut (design/contract/train, LogRowIronroad)"),
        Allowed(
            path: "Apps/iOS/PhoneAdventureLogScreen.swift",
            line: "Text(workout.title)",
            reason: "a long name wraps beside the XP and the badge and is never cut (design/contract/train, LogRowIronroad)"),
        Allowed(
            path: "Apps/iOS/PhoneAdventureLogScreen.swift",
            line: "Text(title.uppercased())",
            reason: "no line of the workout page's heading is cut (design/contract/train, LogDetailIronroad)"),
    ]

    /// Named game-face markers; the house styles (PC1) are `gameFont` underneath.
    private static let faceMarkers = ["gameFont", "IronroadStyle.font(", ".ironroadText("]

    private static let routineTitleArgument = try! NSRegularExpression(
        pattern: #"\b(workout\.title|workoutTitle|routine\.title|parentWorkoutTitle)\b"#)
    private static let uppercasedTitle = try! NSRegularExpression(
        pattern: #"\.title\??\s*\.uppercased\(\)|\b(workoutTitle|routineTitle|parentWorkoutTitle)\??\s*\.uppercased\(\)"#)

    static func findings(in source: String, path: String) -> [Finding] {
        let lines = source.components(separatedBy: "\n")
        func finding(_ number: Int, _ rule: String) -> Finding {
            Finding(path: path, line: lines[number - 1].trimmingCharacters(in: .whitespaces), number: number, rule: rule)
        }
        var found: [Finding] = []

        let masked = String(decoding: SwiftLiteralMask.mask(source), as: UTF8.self)
        let nsMasked = masked as NSString
        for match in uppercasedTitle.matches(in: masked, range: NSRange(location: 0, length: nsMasked.length)) {
            let number = nsMasked.substring(to: match.range.location).filter { $0 == "\n" }.count + 1
            found.append(finding(number, "a routine title is uppercased"))
        }

        for text in SwiftCallChain.calls(named: "Text", in: source) {
            let inGameFace = faceMarkers.contains { text.expression.contains($0) }
            guard inGameFace, !text.hasModifier("lineLimit") else { continue }
            let uppercased = text.arguments.contains(".uppercased()")
                || text.modifiers.contains { $0.name == "textCase" && $0.arguments.contains("uppercase") }
            let argument = text.arguments as NSString
            let namesRoutineTitle = routineTitleArgument.firstMatch(
                in: text.arguments, range: NSRange(location: 0, length: argument.length)) != nil
            if uppercased {
                found.append(finding(text.line, "an uppercased game-font Text has no line limit"))
            } else if namesRoutineTitle {
                found.append(finding(text.line, "a routine title in the game font has no line limit"))
            }
        }
        return found
    }

    /// The findings with allowlisted ones removed, and the allowlist entries
    /// that matched nothing.
    static func check(_ found: [Finding], allowing entries: [Allowed]) -> (unlisted: [Finding], stale: [Allowed]) {
        var unlisted = found
        var stale: [Allowed] = []
        for entry in entries {
            if let index = unlisted.firstIndex(where: { $0.path == entry.path && $0.line == entry.line }) {
                unlisted.remove(at: index)
            } else {
                stale.append(entry)
            }
        }
        return (unlisted, stale)
    }

    @Test("a routine title keeps its case and a game-font title has a line limit, or is allowlisted")
    func titlesKeepCaseAndAreLimited() throws {
        var found: [Finding] = []
        var texts = 0
        for directory in ["Apps/iOS", "Apps/watchOS"] {
            for file in try SwiftLiteralMask.swiftFiles(under: directory) {
                found += Self.findings(in: file.source, path: file.path)
                texts += SwiftCallChain.calls(named: "Text", in: file.source).count
            }
        }
        #expect(texts >= 200, "scan found only \(texts) Text views; did the apps move?")
        let result = Self.check(found, allowing: Self.allowed)
        #expect(result.unlisted.isEmpty, """
            Show a routine title in its own case and give a game-font title a .lineLimit(1...2), \
            or allowlist the line with a reason:
            \(result.unlisted.map { "\($0.path):\($0.number): \($0.rule): \($0.line)" }.joined(separator: "\n"))
            """)
        #expect(result.stale.isEmpty, """
            These allowlist entries no longer match a site; remove them:
            \(result.stale.map { "\($0.path): \($0.line)" }.joined(separator: "\n"))
            """)
    }

    @Test("the scan flags the audited faults, multi-line ones included, and passes their fixes")
    func scanCatchesTheAuditedFaults() {
        func rules(_ source: String) -> [String] { Self.findings(in: source, path: "f.swift").map(\.rule) }

        // F41: the Log receipt's routine title, before.
        let routine = """
            Text(workout.title.uppercased())
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.figure)
            """
        #expect(rules(routine).count == 2, "uppercase on a routine title, and no limit")
        // The argument on its own lines, which a one-line scan cannot see.
        let multiLine = """
            Text(
                parentWorkoutTitle
                    .uppercased()
            )
            .font(IronroadStyle.gameFont(size: 20))
            """
        #expect(rules(multiLine).count == 2)
        // Mixed case but still a routine title with no limit.
        #expect(rules("Text(workout.title)\n    .font(IronroadStyle.gameFont(size: 20))")
            == ["a routine title in the game font has no line limit"])
        // Uppercased by textCase, an interpolation, or a named house style.
        #expect(rules("Text(name)\n    .font(IronroadStyle.gameFont(size: 9))\n    .textCase(.uppercase)").count == 1)
        #expect(rules(#"Text("\(skill.displayName.uppercased()) XP").font(IronroadStyle.gameFont(size: 22))"#).count == 1)
        #expect(rules("Text(kind.uppercased()).ironroadText(.label)").count == 1)
        // A modifier with arguments over several lines does not end the chain early.
        let longChain = """
            Text(name.uppercased())
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(
                    isActive
                        ? IronroadStyle.figure
                        : IronroadStyle.muted
                )
            Text(other)
            """
        #expect(rules(longChain).count == 1)

        let fine = [
            routine.replacingOccurrences(of: "workout.title.uppercased()", with: "name.uppercased()") + "\n    .lineLimit(2)",
            "Text(workout.title)\n    .font(IronroadStyle.gameFont(size: 20))\n    .lineLimit(2)",
            "Text(name.uppercased())\n    .font(.system(size: 9, weight: .heavy))",
            "Text(workout.title)\n    .font(.body)",
            // A limit after a comment in the chain still counts; a limit in a comment does not.
            "Text(name.uppercased())\n    .font(IronroadStyle.gameFont(size: 19))\n    // why\n    .lineLimit(1)",
            // Comments and string contents are not code.
            "// Text(workout.title.uppercased()).font(IronroadStyle.gameFont(size: 9))",
            #"let note = "workout.title.uppercased() is banned""#,
            "/* Text(name.uppercased()).font(IronroadStyle.gameFont(size: 9)) */",
            // Another view's name is not `Text(`.
            "RichText(name.uppercased()).font(IronroadStyle.gameFont(size: 9))",
        ]
        for source in fine {
            #expect(rules(source).isEmpty, "wrongly flagged:\n\(source)")
        }
        #expect(rules("Text(name.uppercased())\n    .font(IronroadStyle.gameFont(size: 9))\n    // .lineLimit(1)").count == 1,
                "a limit written in a comment is not a limit")
    }

    @Test("an allowlist entry exempts its own line and nothing else, and goes stale when the site is fixed")
    func allowlistIsByLineContent() {
        let source = "Text(kind.uppercased())\n    .font(IronroadStyle.gameFont(size: 9))\nText(other.uppercased())\n    .font(IronroadStyle.gameFont(size: 9))"
        let found = Self.findings(in: source, path: "f.swift")
        #expect(found.count == 2)
        let entry = Allowed(path: "f.swift", line: "Text(kind.uppercased())", reason: "fixture")
        let result = Self.check(found, allowing: [entry])
        #expect(result.unlisted.map(\.line) == ["Text(other.uppercased())"])
        #expect(result.stale.isEmpty)
        let fixed = Self.check(Self.findings(in: "Text(kind.uppercased())\n    .font(.body)", path: "f.swift"), allowing: [entry])
        #expect(fixed.stale.count == 1)
    }
}
