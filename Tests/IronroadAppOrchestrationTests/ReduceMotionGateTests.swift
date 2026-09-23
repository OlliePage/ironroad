import Foundation
import Testing

/// Rule M of docs/superpowers/specs/2026-09-23-accessibility-design.md: on the
/// grid, Energy, fight and road surfaces, every animation starts through the
/// `motion` environment value (`Apps/Shared/MotionGate.swift`), so Reduce
/// Motion cannot be forgotten by a new view. A source check, because it runs
/// in the ordinary Swift gate with no simulator.
@Suite("Reduce Motion gate")
struct ReduceMotionGateTests {
    /// Whole folders, so a new file in one is scanned without being listed.
    static let coveredPaths = [
        "Apps/iOS/PhoneSkillGridScreen.swift",
        "Apps/watchOS/WatchSkillGridScreen.swift",
        "Apps/iOS/PhoneEnergyCard.swift",
        "Apps/iOS/PhoneEnergyDetailScreen.swift",
        "Apps/Shared/RecoveryEnergyPresentation.swift",
        "Apps/watchOS/WatchEnergyDetailScreen.swift",
        "Apps/watchOS/WatchResourceIsland.swift",
        "Apps/iOS/Fight",
        "Apps/iOS/WorldMap",
        "Apps/Shared/Avatar"
    ]

    static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func coveredFiles() throws -> [(path: String, source: String)] {
        let manager = FileManager.default
        var files: [String] = []
        for path in coveredPaths {
            let url = repositoryRoot.appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                throw MissingPath(path: path)
            }
            guard isDirectory.boolValue else { files.append(path); continue }
            let enumerator = manager.enumerator(atPath: url.path)
            while let relative = enumerator?.nextObject() as? String {
                if relative.hasSuffix(".swift") { files.append(path + "/" + relative) }
            }
        }
        return try files.sorted().map {
            ($0, try String(contentsOf: repositoryRoot.appendingPathComponent($0), encoding: .utf8))
        }
    }

    struct MissingPath: Error, CustomStringConvertible {
        let path: String
        var description: String { "covered path \(path) is missing; update ReduceMotionGateTests.coveredPaths" }
    }

    @Test("Every motion call on a covered surface goes through the motion gate")
    func everyMotionSiteIsGated() throws {
        var ungated: [String] = []
        var sites = 0
        for file in try Self.coveredFiles() {
            for site in MotionSiteScanner.sites(in: file.source) {
                sites += 1
                if let reason = site.exemption { print("motion-exempt \(file.path):\(site.line): \(reason)") }
                if !MotionSiteScanner.isGated(site) {
                    ungated.append("\(file.path):\(site.line): \(site.call)\(site.arguments))")
                }
            }
        }
        #expect(sites > 0, "the scan found no motion calls at all, so it proved nothing")
        #expect(ungated.isEmpty, "ungated motion:\n\(ungated.joined(separator: "\n"))")
    }

    @Test("No covered view reads the system Reduce Motion flag itself")
    func noDirectFlagReads() throws {
        let direct = try Self.coveredFiles().filter {
            MotionSiteScanner.readsSystemFlag($0.source)
        }.map(\.path)
        #expect(direct.isEmpty, "read `\\.motion` instead: \(direct)")
    }

    @Test("The scan reaches the fight stage and the avatar marker")
    func scanReachesKnownSites() throws {
        let files = try Self.coveredFiles()
        func calls(in path: String) -> [String] {
            files.first { $0.path == path }.map { MotionSiteScanner.sites(in: $0.source).map(\.call) } ?? []
        }
        #expect(calls(in: "Apps/iOS/Fight/FightStageView.swift").contains(".animation("))
        #expect(calls(in: "Apps/iOS/WorldMap/WorldMapAvatarMarker.swift").contains("TimelineView("))
        #expect(calls(in: "Apps/iOS/WorldMap/WorldMapAvatarMarker.swift").contains("animator.play("))
    }

    // MARK: The scanner, proved on sources written to catch it out

    @Test("An animation that ignores Reduce Motion is reported with its line")
    func ungatedIsReported() {
        let source = """
        struct Pulse: View {
            var body: some View {
                Circle()
                    .animation(.easeOut.repeatForever(), value: beat)
            }
        }
        """
        let sites = MotionSiteScanner.sites(in: source)
        #expect(sites.map(\.line) == [4])
        #expect(sites.map(MotionSiteScanner.isGated) == [false])
    }

    @Test("Calls through the gate, explicit stillness and fades pass")
    func gatedPasses() {
        let source = """
        view.animation(motion.animation(.easeOut(duration: 0.25)), value: count)
        withAnimation(
            motion.animation(.snappy, reduced: .easeInOut(duration: 0.1))
        ) { open = true }
        view.animation(nil, value: displayed)
        view.transition(.opacity)
        text.contentTransition(.identity)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motion.isReduced)) { _ in }
        animator.play(clip: clip, reduceMotion: motion.isReduced)
        """
        let sites = MotionSiteScanner.sites(in: source)
        #expect(sites.count == 8)
        #expect(sites.allSatisfy(MotionSiteScanner.isGated))
    }

    @Test("Comments and strings are not code, and a slide is not a fade")
    func commentsStringsAndSlides() {
        let source = """
        // .animation(.easeOut, value: x)
        /* withAnimation(.spring) { } */
        let label = "withAnimation(.spring) \\(count) .animation(.easeOut)"
        view.transition(.move(edge: .top))
        view.contentTransition(.numericText())
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in }
        """
        let sites = MotionSiteScanner.sites(in: source)
        #expect(sites.map(\.line) == [4, 5, 6])
        #expect(!sites.contains(where: MotionSiteScanner.isGated))
    }

    @Test("A named exemption passes, and an empty one does not")
    func exemptions() {
        let source = """
        view.animation(.linear, value: x) // motion-exempt: the progress bar fills, it does not travel
        view.animation(.linear, value: y) // motion-exempt:
        """
        let sites = MotionSiteScanner.sites(in: source)
        #expect(sites.map(MotionSiteScanner.isGated) == [true, false])
    }

    @Test("A direct read of the system flag is found; writing it in a preview is not a read")
    func systemFlagReads() {
        #expect(MotionSiteScanner.readsSystemFlag("@Environment(\\.accessibilityReduceMotion) private var reduceMotion"))
        #expect(!MotionSiteScanner.readsSystemFlag(".environment(\\.accessibilityReduceMotion, true)"))
        #expect(!MotionSiteScanner.readsSystemFlag("// @Environment(\\.accessibilityReduceMotion)"))
    }
}

/// Finds the calls that start motion in Swift source. Comments and string
/// contents are blanked first, keeping every line break, so a call is reported
/// on the line it appears.
enum MotionSiteScanner {
    static let motionCalls = [
        ".animation(", "withAnimation(", ".transition(", ".contentTransition(", "TimelineView(",
        ".phaseAnimator(", ".keyframeAnimator(", "PhaseAnimator(", "KeyframeAnimator(",
        ".symbolEffect(", "animator.play("
    ]
    static let exemptionMarker = "// motion-exempt:"

    struct Site: Equatable {
        let line: Int
        let call: String
        let arguments: String
        /// The reason after `// motion-exempt:` on the call's line, when given.
        let exemption: String?
    }

    static func isGated(_ site: Site) -> Bool {
        if let reason = site.exemption, !reason.isEmpty { return true }
        let arguments = site.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
        if arguments.range(of: #"\bmotion\."#, options: .regularExpression) != nil { return true }
        if (site.call == ".animation(" || site.call == "withAnimation("), arguments.hasPrefix("nil") { return true }
        if site.call == ".transition(", arguments == ".opacity" { return true }
        if site.call == ".contentTransition(", arguments == ".identity" { return true }
        return false
    }

    static func readsSystemFlag(_ source: String) -> Bool {
        String(code(source)).contains(#"Environment(\.accessibilityReduceMotion)"#)
    }

    static func sites(in source: String) -> [Site] {
        let blanked = code(source)
        let text = String(blanked)
        let rawLines = source.components(separatedBy: "\n")
        var lineStarts = [0]
        for (offset, character) in blanked.enumerated() where character == "\n" { lineStarts.append(offset + 1) }
        var found: [(offset: Int, site: Site)] = []
        for call in motionCalls {
            var searchFrom = text.startIndex
            while let range = text.range(of: call, range: searchFrom..<text.endIndex) {
                searchFrom = range.upperBound
                let offset = text.distance(from: text.startIndex, to: range.lowerBound)
                // `withAnimation(` inside `fooWithAnimation(` is someone else's function.
                if call.first?.isLetter == true, offset > 0 {
                    let previous = blanked[offset - 1]
                    if previous.isLetter || previous.isNumber || previous == "_" { continue }
                }
                // `motion.animation(…)` is the gate itself, not a call past it.
                if call.first == ".", offset >= 6, String(blanked[(offset - 6)..<offset]) == "motion",
                   offset == 6 || !(blanked[offset - 7].isLetter || blanked[offset - 7].isNumber || blanked[offset - 7] == "_") {
                    continue
                }
                let open = offset + call.count - 1
                let arguments = String(blanked[(open + 1)..<closingParenthesis(in: blanked, openingAt: open)])
                let line = lineStarts.lastIndex { $0 <= offset }.map { $0 + 1 } ?? 1
                let raw = rawLines[line - 1]
                let exemption = raw.range(of: exemptionMarker).map {
                    String(raw[$0.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
                found.append((offset, Site(line: line, call: call, arguments: arguments, exemption: exemption)))
            }
        }
        return found.sorted { $0.offset < $1.offset }.map(\.site)
    }

    private static func closingParenthesis(in characters: [Character], openingAt open: Int) -> Int {
        var depth = 0
        for index in open..<characters.count {
            if characters[index] == "(" { depth += 1 }
            if characters[index] == ")" {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return characters.count
    }

    private enum Mode {
        case code(interpolationDepth: Int?)
        case string(multiline: Bool)
        case lineComment
        case blockComment(depth: Int)
    }

    /// The source with comments and string contents replaced by spaces.
    /// Interpolated expressions stay code, because they are.
    static func code(_ source: String) -> [Character] { scan(source).code }

    /// The contents of every string literal outside comments, each
    /// interpolation and escape replaced by a space.
    static func literals(_ source: String) -> [String] { scan(source).literals }

    static func scan(_ source: String) -> (code: [Character], literals: [String]) {
        let characters = Array(source)
        var output: [Character] = []
        output.reserveCapacity(characters.count)
        var modes: [Mode] = [.code(interpolationDepth: nil)]
        var index = 0
        var literals: [String] = []
        // One buffer per open literal: a literal inside an interpolation nests.
        var open: [String] = []
        // Compared in place: allocating a slice per character made the scan
        // of the covered views take seconds.
        func starts(_ text: StaticString) -> Bool {
            var offset = index
            for byte in UnsafeBufferPointer(start: text.utf8Start, count: text.utf8CodeUnitCount) {
                guard offset < characters.count, characters[offset].asciiValue == byte else { return false }
                offset += 1
            }
            return true
        }
        func emit(_ count: Int, blank: Bool) {
            for offset in 0..<count where index + offset < characters.count {
                let character = characters[index + offset]
                output.append(blank && character != "\n" ? " " : character)
            }
            index += count
        }
        while index < characters.count {
            switch modes[modes.count - 1] {
            case .code(let interpolationDepth):
                if starts("//") { modes.append(.lineComment); emit(2, blank: true) }
                else if starts("/*") { modes.append(.blockComment(depth: 1)); emit(2, blank: true) }
                else if starts("\"\"\"") { modes.append(.string(multiline: true)); open.append(""); emit(3, blank: true) }
                else if starts("\"") { modes.append(.string(multiline: false)); open.append(""); emit(1, blank: true) }
                else if let depth = interpolationDepth, starts("(") {
                    modes[modes.count - 1] = .code(interpolationDepth: depth + 1); emit(1, blank: false)
                } else if let depth = interpolationDepth, starts(")") {
                    if depth == 0 { modes.removeLast(); emit(1, blank: true) }
                    else { modes[modes.count - 1] = .code(interpolationDepth: depth - 1); emit(1, blank: false) }
                } else { emit(1, blank: false) }
            case .string(let multiline):
                if starts("\\(") { open[open.count - 1] += " "; modes.append(.code(interpolationDepth: 0)); emit(2, blank: true) }
                else if starts("\\") { open[open.count - 1] += " "; emit(2, blank: true) }
                else if multiline && starts("\"\"\"") || !multiline && (starts("\"") || starts("\n")) {
                    modes.removeLast()
                    literals.append(open.removeLast())
                    emit(multiline ? 3 : 1, blank: true)
                } else { open[open.count - 1].append(characters[index]); emit(1, blank: true) }
            case .lineComment:
                if starts("\n") { modes.removeLast() }
                emit(1, blank: true)
            case .blockComment(let depth):
                if starts("/*") { modes[modes.count - 1] = .blockComment(depth: depth + 1); emit(2, blank: true) }
                else if starts("*/") {
                    if depth == 1 { modes.removeLast() } else { modes[modes.count - 1] = .blockComment(depth: depth - 1) }
                    emit(2, blank: true)
                } else { emit(1, blank: true) }
            }
        }
        return (output, literals)
    }
}
