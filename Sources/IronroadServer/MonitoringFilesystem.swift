import Foundation

/// Real disk measurements for `GET /health/report`'s `filesystemUse` and
/// `archiveCount` signals, both named because the runbook already tells an
/// operator to read them by hand
/// (`docs/operations/production-runbook.md` §*Capacity thresholds*):
/// `filesystemUse` is `df -h`'s own percentage, `archiveCount` a count in
/// place of `du -sh`'s size. `SQLiteMonitoringStore` takes both as injected
/// closures precisely so no test needs a real volume — this lives beside the
/// rest of the monitoring types (fixer pass M4: moved out of the executable
/// target so it can be tested directly, without a running process), keeping
/// `Entrypoint.swift`'s own edit to two one-line call sites.
public enum MonitoringFilesystem {
    public enum MeasurementError: Error, CustomStringConvertible {
        case filesystemAttributesUnavailable(path: String)

        public var description: String {
            switch self {
            case .filesystemAttributesUnavailable(let path):
                "Could not read filesystem attributes for '\(path)'."
            }
        }
    }

    /// Percentage used of the volume holding `databasePath`, via
    /// `FileManager.attributesOfFileSystem(forPath:)` — the same volume the
    /// runbook's `df -h /data` reads by hand.
    public static func usePercent(forDatabasePath databasePath: String) throws -> Double {
        let directory = (databasePath as NSString).deletingLastPathComponent
        let path = directory.isEmpty ? "." : directory
        let attributes = try FileManager.default.attributesOfFileSystem(forPath: path)
        guard let size = (attributes[.systemSize] as? NSNumber)?.doubleValue, size > 0,
              let free = (attributes[.systemFreeSize] as? NSNumber)?.doubleValue,
              free.isFinite, free >= 0
        else {
            throw MeasurementError.filesystemAttributesUnavailable(path: path)
        }
        return (1 - (free / size)) * 100
    }

    /// Files directly under `archiveDirectory` — the runbook's own
    /// `du -sh .../webhook-archive`, as a count rather than a size. A
    /// directory that does not exist yet (a fresh deployment before the
    /// first webhook body is archived) reports zero rather than an error:
    /// that is an empty volume, not a broken one.
    public static func archiveFileCount(in archiveDirectory: URL) throws -> Int {
        guard FileManager.default.fileExists(atPath: archiveDirectory.path) else { return 0 }
        return try FileManager.default.contentsOfDirectory(atPath: archiveDirectory.path).count
    }
}
