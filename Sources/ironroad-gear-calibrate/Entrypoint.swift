import Foundation
import IronroadCalibration

/// Writes `GearPacingReport.render()` to a new file. Takes about half a minute
/// in a release build. Like `ironroad-activity-calibrate`, it only guards
/// against overwriting a file that is already there.
@main
enum GearCalibrationCommand {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let usage = "Usage: ironroad-gear-calibrate --output <new-file>"

        if arguments == ["--help"] {
            print("\(usage)\nWrites the gear-grade pacing report as Markdown. Refuses to overwrite an existing file.")
            return
        }
        guard arguments.count == 2, arguments[0] == "--output" else { fail(usage) }
        guard !FileManager.default.fileExists(atPath: arguments[1]) else {
            fail("Refusing to overwrite existing file at \(arguments[1])")
        }
        do {
            try GearPacingReport.render().write(toFile: arguments[1], atomically: true, encoding: .utf8)
        } catch {
            fail("Failed to generate the gear pacing report: \(error)")
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}
