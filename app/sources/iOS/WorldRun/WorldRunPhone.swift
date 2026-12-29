import IronroadCore
import os
import UIKit

/// What this phone says of itself.
@MainActor
enum WorldRunPhone {
    private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    static var device: WorldRunRecord.Device {
        let (build, screen, device) = (AppBuildInfo.current, Self.screen, UIDevice.current)
        #if targetEnvironment(simulator)
            let isSimulator = true
        #else
            let isSimulator = false
        #endif
        #if DEBUG
            let isDebugBuild = true
        #else
            let isDebugBuild = false
        #endif
        return .init(
            model: DeviceWords.model, kind: DeviceWords.kind, system: "\(device.systemName) \(device.systemVersion)",
            isSimulator: isSimulator, isDebugBuild: isDebugBuild, appVersion: build.versionLabel, revision: build.sourceLabel,
            screenPoints: screen.map { [Int($0.bounds.width), Int($0.bounds.height)] } ?? [], pixelsPerPoint: Int(screen?.scale ?? 0),
            picturesPerSecond: screen?.maximumFramesPerSecond ?? 0)
    }

    static func moment(at seconds: Double, ease: VistaEase?) -> WorldRunRecord.Moment {
        let level = UIDevice.current.batteryLevel
        return .init(
            at: WorldRunPace.tidy(seconds),
            heat: .init(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .critical,
            memoryMB: WorldRunPace.tidy(memory().now), memoryLeftMB: WorldRunPace.tidy(Double(os_proc_available_memory()) / 1_000_000),
            batteryPercent: level < 0 ? nil : Int((level * 100).rounded()),
            isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            brightnessPercent: Int(((screen?.brightness ?? 0) * 100).rounded()), ease: ease)
    }

    /// Megabytes the app has of its own, which is what the system's limit is on,
    /// and the most it has ever had since it opened. Nought where it cannot be read.
    static func memory() -> (now: Double, highest: Double) {
        var info = task_vm_info_data_t()
        let size = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        var count = mach_msg_type_number_t(size)
        let answer = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: size) { numbers in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), numbers, &count)
            }
        }
        guard answer == KERN_SUCCESS else { return (0, 0) }
        return (Double(info.phys_footprint) / 1_000_000, Double(info.ledger_phys_footprint_peak) / 1_000_000)
    }

    /// On a cable the battery says nothing, and charging warms the phone.
    static var isCharging: Bool { [.charging, .full].contains(UIDevice.current.batteryState) }
}

/// Where the results are kept, for the person to send.
enum WorldRunFiles {
    static var limits: WorldRunLimits? {
        Bundle.main.url(forResource: "world-run-limits", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(WorldRunLimits.self, from: $0) }
    }

    private static var folder: URL { .cachesDirectory.appending(path: "WorldRuns", directoryHint: .isDirectory) }

    /// The numbers and the page. The same run writes over its own.
    @discardableResult
    static func save(_ record: WorldRunRecord, _ limits: WorldRunLimits) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let numbers = folder.appending(path: record.fileName + ".json")
        let page = folder.appending(path: record.fileName + ".html")
        try record.written().write(to: numbers, options: .atomic)
        try Data(WorldRunPage.html(record, limits).utf8).write(to: page, options: .atomic)
        return [numbers, page]
    }

    /// The last run made here, finished or not.
    static var last: (record: WorldRunRecord, files: [URL])? {
        let made = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let runs = made.filter { $0.pathExtension == "json" }.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? WorldRunRecord.read($0) }.map { ($0, file) }
        }
        return runs.max { $0.0.began < $1.0.began }.map { record, file in
            (record, [file, file.deletingPathExtension().appendingPathExtension("html")])
        }
    }
}
