import Foundation

/// Everything one run found out, as it is written to its file. What a limit is
/// held against is in `measured`, by the limit's own name, and nowhere else;
/// the rest is there to say why.
struct WorldRunRecord: Codable, Sendable, Equatable {
    static let version = 1

    struct Device: Codable, Sendable, Equatable {
        /// Apple's own name for the hardware, such as `iPhone18,1`.
        let model: String
        /// "iPhone" or "iPad".
        let kind: String
        let system: String
        let isSimulator: Bool
        /// Built for finding faults, which is slower than what players get.
        let isDebugBuild: Bool
        let appVersion: String
        let revision: String
        let screenPoints: [Int]
        let pixelsPerPoint: Int
        let picturesPerSecond: Int
    }

    struct Scene: Codable, Sendable, Equatable {
        let region: String
        /// The picture itself, inside the game's frame.
        var worldPoints: [Int]
        /// The heaviest scene on the road, everything in view at once.
        let triangles: Int
        let draws: Int
        /// How many of the models this road asks for are in the app. The rest
        /// were stand-ins.
        let modelsReady: Int
        let modelsAsked: Int
        /// How far each stand-in was filled, from a plain block, 0, to the most
        /// its model may have, 1.
        let standInShare: Double
        let level: Int
        let kits: [[String]]
        /// Slots worn with nothing to draw for them yet.
        let kitNotDrawn: [String]
    }

    struct Part: Codable, Sendable, Equatable {
        let round: Int
        let place: WorldRunPlan.Place
        let light: WorldRunPlan.Light
        let purpose: WorldRunPlan.Purpose
        /// When it began, in seconds of the run.
        let at: Double
        var seconds: Double
        /// From nothing to the first picture anybody could see.
        var readySeconds: Double?
        var pace: WorldRunPace?
        var longestDarkMS: Double?
        var highestMemoryMB: Double?
        var memoryAtEndMB: Double?
        var heatAtEnd: Heat?
        var isLowPower: Bool
        /// How much of the time the road was drawn simpler than it can be, or
        /// stood still (`VistaEase`). Nil for a fight, which is always drawn whole.
        var simplerPercent: Double?
    }

    /// `ProcessInfo.ThermalState`, in its own order.
    enum Heat: Int, Codable, Sendable { case nominal, fair, serious, critical }

    struct Moment: Codable, Sendable, Equatable {
        let at: Double
        let heat: Heat
        let memoryMB: Double
        /// What the system says the app may still take; 0 where it does not say.
        let memoryLeftMB: Double
        /// To the nearest five in a hundred, which is all an app is told.
        let batteryPercent: Int?
        let isLowPower: Bool
        let brightnessPercent: Int
        /// How the road was drawn; nil in a fight.
        var ease: VistaEase?
    }

    struct Load: Codable, Sendable, Equatable {
        let name: String
        var times: Int
        var slowestMS: Double
        var totalMS: Double
    }

    /// As the person read it at the top of the screen.
    struct Battery: Codable, Sendable, Equatable {
        let atStart: Int
        var atEnd: Int?
        /// From the one to the other.
        var minutes: Double?
    }

    struct Absence: Codable, Sendable, Equatable {
        let awaySeconds: Double
        var firstPictureMS: Double?
    }

    var version = Self.version
    let began: Date
    let device: Device
    var scene: Scene
    /// False in the file a run keeps as it goes, which is all there is of one
    /// that the system ended.
    var isFinished = false
    /// Of the fifteen minutes, how many were played.
    var minutes = 0.0
    /// Somebody left the app during them, so the phone had a rest.
    var wasLeft = false
    var parts: [Part] = []
    var moments: [Moment] = []
    var loads: [Load] = []
    var faults: [String] = []
    var memoryWarnings = 0
    var battery: Battery?
    var absence: Absence?
    var measured: [String: Double] = [:]

    // MARK: The file

    static func read(_ data: Data) throws -> WorldRunRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WorldRunRecord.self, from: data)
    }

    func written() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// `world-run-iPhone18,1-20261229-0915`, in Greenwich's time.
    var fileName: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: began)
        func two(_ part: Int?) -> String { (part ?? 0) < 10 ? "0\(part ?? 0)" : "\(part ?? 0)" }
        return "world-run-\(device.model)-\(now.year ?? 0)\(two(now.month))\(two(now.day))-\(two(now.hour))\(two(now.minute))"
    }
}
