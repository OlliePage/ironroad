import Foundation
import IronroadCalibration

/// Writes `GearPacingReport.render()` to a new file, or `EconomyReport.render()`
/// with `--economy`, or `CareerYearsReport.render()` with `--years`. Each takes
/// a minute or so in a release build, and `--years` prints where no file is
/// named. Like
/// `ironroad-activity-calibrate`, it only guards against overwriting a file that
/// is already there.
@main
enum GearCalibrationCommand {
    static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        let usage = "Usage: ironroad-gear-calibrate [--economy | --years] --output <new-file>, or ironroad-gear-calibrate --years"

        if arguments == ["--help"] {
            print("\(usage)\nWrites the gear-grade pacing report as Markdown, the economy rehearsal, or what whole players have after years of weeks. Refuses to overwrite an existing file.")
            return
        }
        let render: () throws -> String
        switch arguments.first {
        case "--economy": render = EconomyReport.render
        case "--years": render = { try CareerYearsReport.render() }
        default: render = GearPacingReport.render
        }
        if ["--economy", "--years"].contains(arguments.first) { arguments.removeFirst() }
        if arguments.isEmpty, CommandLine.arguments.last == "--years" {
            do { print(try render()) } catch { fail("Failed to generate the report: \(error)") }
            return
        }
        guard arguments.count == 2, arguments[0] == "--output" else { fail(usage) }
        guard !FileManager.default.fileExists(atPath: arguments[1]) else {
            fail("Refusing to overwrite existing file at \(arguments[1])")
        }
        do {
            try render().write(toFile: arguments[1], atomically: true, encoding: .utf8)
        } catch {
            fail("Failed to generate the report: \(error)")
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
