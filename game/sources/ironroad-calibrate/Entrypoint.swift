import Foundation
import IronroadCalibration

@main
enum CalibrationCommand {
    static func main() {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            if arguments == ["--help"] {
                print("ironroad-calibrate --manifest <local-json> --output <new-local-directory>\nRun from the Ironroad repository. Offline only; existing output is never replaced. Open report.html for interactive curves.")
                return
            }
            guard arguments.count == 4, arguments[0] == "--manifest", arguments[2] == "--output" else {
                throw CalibrationError.invalid("Usage: ironroad-calibrate --manifest <local-json> --output <new-local-directory>")
            }
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            let git = Process()
            git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            git.arguments = ["rev-parse", "HEAD"]
            git.currentDirectoryURL = root
            let pipe = Pipe()
            git.standardOutput = pipe
            try git.run()
            let revisionData = pipe.fileHandleForReading.readDataToEndOfFile()
            git.waitUntilExit()
            guard git.terminationStatus == 0 else { throw CalibrationError.invalid("Run from the Ironroad repository root") }
            let revision = String(decoding: revisionData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            try CalibrationExecution.run(manifestURL: URL(fileURLWithPath: arguments[1]),
                outputURL: URL(fileURLWithPath: arguments[3]), repositoryRoot: root, sourceRevision: revision,
                progress: { message in try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8)) })
        } catch {
            try? FileHandle.standardError.write(contentsOf: Data("Calibration failed: \(error)\n".utf8))
            exit(1)
        }
    }
}
