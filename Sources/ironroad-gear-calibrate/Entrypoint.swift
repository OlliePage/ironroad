import Foundation
import IronroadCalibration

/// Writes `GearPacingReport.render()` to a new file, or `EconomyReport.render()`
/// with `--economy`. Each takes about a minute in a release build. Like
/// `ironroad-activity-calibrate`, it only guards against overwriting a file that
/// is already there.
@main
enum GearCalibrationCommand {
    static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        let usage = "Usage: ironroad-gear-calibrate [--economy] --output <new-file>"

        if arguments == ["--help"] {
            print("\(usage)\nWrites the gear-grade pacing report as Markdown, or the economy rehearsal. Refuses to overwrite an existing file.")
            return
        }
        let economy = arguments.first == "--economy"
        if economy { arguments.removeFirst() }
        guard arguments.count == 2, arguments[0] == "--output" else { fail(usage) }
        guard !FileManager.default.fileExists(atPath: arguments[1]) else {
            fail("Refusing to overwrite existing file at \(arguments[1])")
        }
        do {
            try (economy ? EconomyReport.render() : GearPacingReport.render()).write(toFile: arguments[1], atomically: true, encoding: .utf8)
        } catch {
            fail("Failed to generate the report: \(error)")
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
