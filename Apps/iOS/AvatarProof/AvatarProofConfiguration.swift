#if DEBUG
import Foundation
import IronroadCore

/// Sample values only. This type has no store, API client or gameplay mutation.
struct AvatarProofConfiguration: Equatable {
    enum Treatment: String, CaseIterable { case map = "Map", fight = "Fight" }
    enum Motion: String, CaseIterable { case idle = "Idle", walk = "Walk" }
    enum Preset: String, CaseIterable { case untrained = "Untrained", asymmetric = "Asymmetric", trained = "Trained" }

    var upper: Double = 0.5
    var lower: Double = 0.5
    var lean: Double = 0.5
    var armour = false
    var weapon = true
    var treatment: Treatment = .map
    var motion: Motion = .idle
    var paused = false
    var turned = false

    static let growthNames = [
        "ir_mass_upper", "ir_mass_lower", "ir_lean",
        "ir_mass_upper_x_lean", "ir_mass_lower_x_lean"
    ]

    static func displayed(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        // Round to the slider's per-mille input, then use the contract's floor.
        return AvatarChannels.display(Int((min(1, max(0, value)) * 1000).rounded()))
    }

    var growthWeights: [String: Float] {
        let u = Float(Self.displayed(upper)) / 1000
        let l = Float(Self.displayed(lower)) / 1000
        let d = Float(Self.displayed(lean)) / 1000
        return Dictionary(uniqueKeysWithValues: zip(Self.growthNames, [u, l, d, u * d, l * d]))
    }

    var appearanceKey: String {
        AppearanceKey.key(
            channels: AvatarChannels(
                massUpper: Self.displayed(upper), massLower: Self.displayed(lower),
                lean: Self.displayed(lean), bearing: 0, weathering: 0, prayer: 0
            ),
            worn: ["body": armour ? "cuirass_iron" : nil, "weapon": weapon ? "spear_ash" : nil],
            aura: 0
        )
    }

    mutating func apply(_ preset: Preset) {
        switch preset {
        case .untrained: upper = 0; lower = 0; lean = 0
        case .asymmetric: upper = 1; lower = 0; lean = 0.5
        case .trained: upper = 1; lower = 1; lean = 1
        }
    }

    func shouldAnimate(active: Bool) -> Bool {
        active && !paused
    }
}

enum DeveloperLaunchMode {
    static func isIsolated(_ arguments: [String]) -> Bool {
        arguments.contains("--ironroad-ui-smoke") || arguments.contains("--ironroad-avatar-proof")
            || arguments.contains("--ironroad-mindful-detail-proof")
            || arguments.contains("--ironroad-demo-workout-xp")
            || arguments.contains("--ironroad-visitor-qualification")
            || arguments.contains(RoadwardenProofConfiguration.launchArgument)
            || arguments.contains(EquipmentArtProof.launchArgument)
            || arguments.contains(EquipmentDiscoveryProof.launchArgument)
            || arguments.contains(PhoneBonusWeekendProof.launchArgument)
            || arguments.contains(PhoneCommonDropProof.launchArgument)
            || arguments.contains(FirstRunLaunchPolicy.forceArgument)
            || arguments.contains(PhoneNotificationRetryProof.launchArgument)
            || arguments.contains(PhoneBodyMassRefusedProof.launchArgument)
            || arguments.contains(PhonePauseCurtainProof.launchArgument)
            || arguments.contains(PhonePauseCurtainShellProof.launchArgument)
            || arguments.contains(ApprovedLiftArtworkProof.launchArgument)
            || arguments.contains(TrainFixture.stateArgument)
    }
    static var isIsolated: Bool { isIsolated(ProcessInfo.processInfo.arguments) }
}

/// Stands before `URLSession.shared` in an isolated launch, so that nothing
/// there reaches a server, whichever screen asks. The keys of such a launch are
/// made up: a real server's 401 to one of them signed the app out in the middle
/// of a screen test.
final class ShutServerDoor: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.scheme?.hasPrefix("http") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        print("Kept from a server: \(request.httpMethod ?? "GET") \(request.url?.path ?? "")")
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}
#endif
