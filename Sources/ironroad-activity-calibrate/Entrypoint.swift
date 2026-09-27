import Foundation
import IronroadCalibration

/// Writes `ActivityCalibrationReport.render()` to a new file. Deliberately
/// thin, unlike `ironroad-calibrate`: this report takes no manifest and
/// touches no provenance-fingerprinted inputs, because it has none — every
/// fixture and constant it prints lives in `ActivityCalibrationReport`
/// itself, so the only thing worth guarding here is not clobbering a file
/// that is already there.
@main
enum ActivityCalibrationCommand {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let usage = "Usage: ironroad-activity-calibrate --output <new-file>"

        if arguments == ["--help"] {
            print("\(usage)\nWrites the Phase 1 activity-scoring calibration report as Markdown. Refuses to overwrite an existing file.")
            return
        }

        guard arguments.count == 2, arguments[0] == "--output" else {
            writeError(usage)
            exit(1)
        }

        let outputPath = arguments[1]
        guard !FileManager.default.fileExists(atPath: outputPath) else {
            writeError("Refusing to overwrite existing file at \(outputPath)")
            exit(1)
        }

        do {
            let report = try ActivityCalibrationReport.render()
            try report.write(toFile: outputPath, atomically: true, encoding: .utf8)
        } catch {
            writeError("Failed to generate the activity calibration report: \(error)")
            exit(1)
        }
    }

    private static func writeError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
