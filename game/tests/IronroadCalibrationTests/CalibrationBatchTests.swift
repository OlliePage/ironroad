import Foundation
import Testing
@testable import IronroadCalibration

struct CalibrationBatchTests {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    private func manifest(upperBound: Int = 7) throws -> CalibrationManifest {
        let data = try Data(contentsOf: root.appendingPathComponent("tools/qa/calibration/equipment-xp-v1.json"))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["seeds"] = ["lowerBound": 2, "upperBound": upperBound]
        object["horizonDays"] = 408
        object["checkpointDays"] = [7, 28, 84, 408]
        return try JSONDecoder().decode(CalibrationManifest.self, from: JSONSerialization.data(withJSONObject: object))
    }

    @Test func serialAndFourWorkersProduceIdenticalCareerBytes() throws {
        let m = try manifest()
        let candidate = try #require(m.candidates().first)
        for schedule in [m.schedules[0], m.schedules[2]] {
            let serial = try CalibrationBatch.run(manifest: m, candidate: candidate, schedule: schedule,
                repositoryRoot: root, workerCount: 1)
            let parallel = try CalibrationBatch.run(manifest: m, candidate: candidate, schedule: schedule,
                repositoryRoot: root, workerCount: 4)
            #expect(serial.map(\.seed) == [2, 3, 4, 5, 6])
            #expect(parallel.map(\.seed) == [2, 3, 4, 5, 6])
            #expect(try CalibrationEncoding.json(serial) == CalibrationEncoding.json(parallel))
        }
    }

    @Test func invalidWorkerCountsAndEmptySeedsFailClearly() throws {
        let m = try manifest()
        let candidate = try #require(m.candidates().first)
        for workers in [0, -1, 9] {
            #expect(throws: CalibrationError.self) {
                try CalibrationBatch.run(manifest: m, candidate: candidate, schedule: m.schedules[0],
                    repositoryRoot: root, workerCount: workers)
            }
        }
        let empty = try manifest(upperBound: 2)
        #expect(throws: CalibrationError.self) {
            try CalibrationBatch.run(manifest: empty, candidate: candidate, schedule: empty.schedules[0], repositoryRoot: root)
        }
    }

    @Test func failedCareersSelectLowestSeedDeterministically() throws {
        let m = try manifest()
        let candidate = try #require(m.candidates().first)
        let missing = root.appendingPathComponent("missing-calibration-fixtures")
        func failure(workers: Int) throws -> String {
            do {
                _ = try CalibrationBatch.run(manifest: m, candidate: candidate, schedule: m.schedules[2],
                    repositoryRoot: missing, workerCount: workers)
                Issue.record("Missing fixtures must fail the batch")
                return ""
            } catch { return String(describing: error) }
        }
        let serial = try failure(workers: 1)
        let parallel = try failure(workers: 4)
        #expect(serial == parallel)
        #expect(serial.contains("seed 2 failed"))
        #expect(serial.contains("mixed/primary"))
    }
}
