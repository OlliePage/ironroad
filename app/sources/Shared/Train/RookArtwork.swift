import IronroadCore
import SwiftUI

/// Row markers and invitations stay legible even when the rival wears a full helm.
struct RookPortrait: View {
    let size: CGFloat

    var body: some View {
        RookExpression(mood: .smug, size: size)
    }
}

/// A visitor wears today's outfit. A workout remembers the rival at the
/// meeting. An absent snapshot and an empty loadout mean different things.
struct RookStoryScene: View {
    enum Moment {
        case visit(RookVisit.Scene)
        case workout(RookLine.Scene)

        var setting: String {
            switch self {
            case .visit(let scene): scene.artworkName
            case .workout(.offer): RookVisit.Scene.yard.artworkName
            case .workout(.payback): "VisitorRookForge"
            case .workout(.encore): RookVisit.Scene.inn.artworkName
            }
        }

        var expression: RookMood {
            switch self {
            case .visit(.road), .workout(.offer): .smug
            case .visit(.yard): .neutral
            case .visit(.inn), .workout(.encore): .amused
            case .workout(.payback): .frustrated
            }
        }

        /// The race flags are high in the mountains. The other settings
        /// centre their props around the middle of the picture. Keep floor
        /// beneath the actor even when the notice is only a shallow strip.
        func backgroundCentre(in room: CGSize) -> CGPoint {
            let side = max(room.width, room.height)
            if case .visit(.road) = self {
                let top = max((side - room.height) * 0.16, side * 0.64 - room.height)
                return CGPoint(x: side / 2 - (side - room.width) * 0.72, y: side / 2 - top)
            }
            let top = max((side - room.height) * 0.46, side * 0.70 - room.height)
            return CGPoint(x: room.width / 2, y: side / 2 - top)
        }
    }

    let moment: Moment
    let rival: OwnBody?
    var showsVisitor = true

    var body: some View {
        GeometryReader { room in
            let width = room.size.width, height = room.size.height
            let side = max(width, height)
            Image(ironroad: moment.setting).resizable().interpolation(.high)
                .frame(width: side, height: side)
                .position(moment.backgroundCentre(in: room.size))
            if showsVisitor {
                if let rival {
                    let portrait = EquippedPortrait(traveller: rival, rival: true)
                    let standing = min(height * 0.94, width * 0.96 / portrait.subject.standingAspect)
                    portrait.grounded()
                        .frame(width: width, height: standing)
                        .position(x: width / 2, y: height * 0.97 - standing / 2)
                } else {
                    RookExpression(mood: moment.expression, size: min(width, height) * 0.56)
                        .shadow(color: .black.opacity(0.65), radius: 5, y: 4)
                        .position(x: width / 2, y: height / 2)
                }
            }
        }
        .clipped()
    }
}

/// The clock and the speech stay where they were. Fit the whole rival into
/// the road between them, with the same changing light as the player's rest.
struct RookRestScene: View {
    let rival: OwnBody
    let light: Double
    let above: CGFloat
    let below: CGFloat

    var body: some View {
        GeometryReader { room in
            let width = room.size.width, height = room.size.height
            #if os(watchOS)
            let wide = false
            #else
            let wide = width > height
            #endif
            RestValley(road: wide ? "RestRoadWide" : "RestRoadTall", light: light)
                .aspectRatio(wide ? 3 / 2.0 : 2 / 3.0, contentMode: .fill)
                .frame(width: width, height: height)
            let ground = min(height - below, height * 0.92)
            let standing = max(0, min(ground - above, width))
            EquippedPortrait(traveller: rival, rival: true)
                .grounded()
                .colorMultiply(RestPortrait.sunlight(light))
                .frame(width: width, height: standing)
                .position(x: width / 2, y: ground - standing / 2)
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

extension EquippedPortrait {
    func grounded() -> some View {
        background { PortraitLight(subject: subject) }
    }
}

private extension PortraitSubject {
    /// Front painting, then the three canvas widths in PortraitGear.
    var standingAspect: CGFloat {
        guard !worn.isEmpty else { return 312 / 488 }
        guard let weapon = worn[.weapon] else { return 1104 / 1610 }
        return (ItemCatalog.isTwoHanded(weapon) ? 1280 : 1440) / 1610
    }
}

/// The light and the soles travel with the painting when a narrow window fits
/// it by width. A two-handed grip puts the traveller left of the weapon.
private struct PortraitLight: View {
    let subject: PortraitSubject

    var body: some View {
        GeometryReader { room in
            let plain = subject.worn.isEmpty
            let weapon = subject.worn[.weapon]
            let two = weapon.map(ItemCatalog.isTwoHanded) == true
            let height = min(room.size.height, room.size.width / subject.standingAspect)
            let centre = room.size.width / 2 - (two ? height * 0.065 : 0)
            let ground = room.size.height / 2 + height * (plain ? 0.474 : 0.464)
            let stance = height * (two ? 0.182 : plain ? 0.116 : 0.14)
            let light = centre - height * 0.035

            EllipticalGradient(colors: [IronroadStyle.cream.opacity(0.2), .clear])
                .frame(width: min(light * 2, height * 0.94), height: height * 0.82)
                .position(x: light, y: room.size.height / 2 - height * 0.08)
            EllipticalGradient(colors: [IronroadStyle.cream.opacity(0.24), .clear])
                .frame(width: min(centre * 2, height * 0.95), height: height * 0.12)
                .position(x: centre, y: ground - height * 0.035)
            ForEach([-1, 1], id: \.self) { side in
                let backFoot = two && side < 0
                EllipticalGradient(colors: [.black.opacity(0.9), .black.opacity(0.53), .clear])
                    .frame(width: height * 0.245, height: height * (backFoot ? 0.066 : 0.046))
                    .position(x: centre + CGFloat(side) * stance + height * 0.01,
                              y: ground - (backFoot ? height * 0.026 : 0))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Three square portraits across, two down. Crop each expression from hair
/// to chin so no dialogue badge implies a different shirt or neck piece.
struct RookExpression: View {
    let mood: RookMood
    let size: CGFloat

    var body: some View {
        let tile: (CGFloat, CGFloat) = switch mood {
        case .neutral: (0, 0)
        case .smug: (1, 0)
        case .impressed: (2, 0)
        case .amused: (0, 1)
        case .frustrated: (1, 1)
        case .defeated: (2, 1)
        }
        let side = size * 1.32
        Image(ironroad: "RookExpressions")
            .resizable().interpolation(.high)
            .frame(width: side * 3, height: side * 2)
            .offset(x: side * (1 - tile.0), y: side * (0.61 - tile.1))
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(Color(hex: 0xD6AC75), lineWidth: max(1, size / 38)) }
    }
}
