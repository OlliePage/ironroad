import Foundation
import IronroadCore

/// What the player's levels have made of the traveller's body, each from 0 to 1.
///
/// Taken from the displayed channels (§9.2), so two players with the same
/// appearance key stand in the same body.
struct TravellerBuild: Sendable, Hashable {
    let upper: Double
    let lower: Double
    let lean: Double
    let bearing: Double
    let weathering: Double

    init(_ channels: AvatarChannels) {
        func part(_ channel: Int) -> Double { Double(AvatarChannels.display(channel)) / 1_000 }
        upper = part(channels.massUpper)
        lower = part(channels.massLower)
        lean = part(channels.lean)
        bearing = part(channels.bearing)
        weathering = part(channels.weathering)
    }

    /// How much of each way of growing the body has, of those a mesh carries (§3.4.3).
    func growth(of keys: some Collection<String>) -> [String: Double] {
        // A mesh with a halfway shape goes by way of it.
        func mass(_ key: String, _ part: Double) -> [String: Double] {
            keys.contains(key + "_h") ? [key + "_h": 1 - abs(2 * part - 1), key: max(0, 2 * part - 1)] : [key: part]
        }
        let all: [[String: Double]] = [
            mass("ir_mass_upper", upper), mass("ir_mass_lower", lower),
            ["ir_lean": lean, "ir_mass_upper_x_lean": upper * lean, "ir_mass_lower_x_lean": lower * lean],
        ]
        return all.joined().reduce(into: [:]) { grown, key in if keys.contains(key.key) { grown[key.key] = key.value } }
    }

    /// The skin, paler or darker by how much weather it has seen, and darker
    /// again where that has marked it (§3.7). A picture of it has its own colour,
    /// unweathered, so only what the weather has done is laid over that.
    func skin(marked: Bool, under picture: Data? = nil) -> TravellerModel.Material {
        let fresh = SIMD3<Double>(0.82, 0.65, 0.55), worn = SIMD3<Double>(0.62, 0.45, 0.35)
        let weathered: SIMD3<Double> = fresh + (worn - fresh) * weathering
        let colour: SIMD3<Double> = picture == nil ? weathered : weathered / fresh
        return TravellerModel.Material(
            name: marked ? "skin_marked" : "skin", colour: SIMD3<Float>(colour * (marked ? 0.94 : 1)),
            metallic: 0, roughness: marked ? 0.9 : 0.85, picture: picture)
    }

    /// How heavy and how light the walk is (§8.3).
    var gait: (heavy: Double, light: Double) {
        let heavy = (6 * upper + 4 * lower) / 10
        return (heavy, lean * (1 - heavy))
    }

    /// What the body adds to every movement: a stoop that good bearing takes
    /// away (§8.5), and limbs held clear of the muscle beneath them (§8.6).
    func carriage(of joint: String) -> TravellerTurn {
        let across = SIMD3(1.0, 0, 0), up = SIMD3(0, 1.0, 0), ahead = SIMD3(0, 0, 1.0)
        let stoop = 1 - bearing
        return switch joint {
        case "spine_01": TravellerTurn(about: across, degrees: 4 * stoop)
        case "spine_02": TravellerTurn(about: across, degrees: 3 * stoop)
        case "spine_03": TravellerTurn(about: across, degrees: 2 * stoop)
        case "neck": TravellerTurn(about: across, degrees: -3 * stoop)
        case "head": TravellerTurn(about: across, degrees: -4 * stoop)
        case "shoulder_L": TravellerTurn(about: up, degrees: -6 * stoop)
        case "shoulder_R": TravellerTurn(about: up, degrees: 6 * stoop)
        case "upper_arm_L": TravellerTurn(about: ahead, degrees: 10 * upper)
        case "upper_arm_R": TravellerTurn(about: ahead, degrees: -10 * upper)
        case "upper_leg_L": TravellerTurn(about: ahead, degrees: 4 * lower)
        case "upper_leg_R": TravellerTurn(about: ahead, degrees: -4 * lower)
        default: .straight
        }
    }
}
