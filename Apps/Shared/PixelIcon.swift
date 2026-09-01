import FitnessXPCore
import SwiftUI

struct PixelIcon: View {
    let rows: [String]

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            let pixel = min(size.width, size.height) / 12

            for (y, row) in rows.enumerated() {
                for (x, symbol) in row.enumerated() {
                    guard let colour = PixelPalette.colour(for: symbol) else { continue }
                    context.fill(
                        Path(
                            CGRect(
                                x: CGFloat(x) * pixel,
                                y: CGFloat(y) * pixel,
                                width: pixel,
                                height: pixel
                            )
                        ),
                        with: .color(colour)
                    )
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private enum PixelPalette {
    static func colour(for symbol: Character) -> Color? {
        switch symbol {
        case "k": Color(red: 0.09, green: 0.07, blue: 0.05)
        case "t": Color(red: 0.91, green: 0.71, blue: 0.46)
        case "T": Color(red: 0.75, green: 0.54, blue: 0.31)
        case "b": Color(red: 0.61, green: 0.42, blue: 0.20)
        case "B": Color(red: 0.43, green: 0.29, blue: 0.13)
        case "r": Color(red: 0.85, green: 0.26, blue: 0.23)
        case "o": Color(red: 0.91, green: 0.48, blue: 0.17)
        case "y": Color(red: 1.0, green: 0.85, blue: 0.28)
        case "w": .white
        default: nil
        }
    }
}

extension Skill {
    var designSeed: UInt64 {
        UInt64(Self.allCases.firstIndex(of: self) ?? 0)
    }

    var pixelRows: [String] {
        let torso = [
            "....kkkk....", "...kttttk...", "....kkkk....", "..kkttttkk..",
            ".kttttttttk.", ".ktkttttktk.", ".ktkttttktk.", ".kkkttttkkk.",
            "...kttttk...", "...kttttk...", "...kkkkkk...", "............"
        ]
        let legs = [
            "..kkkkkkkk..", ".kttttttttk.", ".kttttttttk.", ".kttkkkkttk.",
            ".kttk..kttk.", ".kttk..kttk.", ".kttk..kttk.", "..ktk..ktk..",
            "..ktk..ktk..", "..ktk..ktk..", "..kkk..kkk..", "............"
        ]

        func replacing(_ base: [String], _ edits: [Int: String]) -> [String] {
            base.enumerated().map { edits[$0.offset] ?? $0.element }
        }

        switch self {
        case .chest:
            return replacing(torso, [4: ".ktrrrrrrtk.", 5: ".ktkrrrrktk."])
        case .back:
            return replacing(torso, [4: ".krrrrrrrrk.", 5: ".ktkrrrrktk.", 6: ".ktktrrtktk."])
        case .shoulders:
            return replacing(torso, [4: ".krrttttrrk."])
        case .biceps:
            return replacing(torso, [5: ".krkttttkrk."])
        case .triceps:
            return replacing(torso, [6: ".krkttttkrk."])
        case .forearms:
            return replacing(torso, [7: ".krkttttkrk."])
        case .quads:
            return replacing(legs, [
                3: ".krrkkkkrrk.", 4: ".krrk..krrk.",
                5: ".krrk..krrk.", 6: ".krrk..krrk."
            ])
        case .hamstrings:
            return replacing(legs, [4: ".krrk..krrk.", 5: ".krrk..krrk.", 6: ".krrk..krrk."])
        case .glutes:
            return replacing(legs, [1: ".krrrrrrrrk.", 2: ".krrrrrrrrk."])
        case .calves:
            return replacing(legs, [7: "..krk..krk..", 8: "..krk..krk..", 9: "..krk..krk.."])
        case .core:
            return replacing(torso, [6: ".ktkrrrrktk.", 7: ".kkkrrrrkkk."])
        case .endurance:
            return [
                "..kkk..kkk..", ".krrrkkrrrk.", "krrwwrrrrrrk", "krrrrrrrrrrk",
                "krrrrrrrrrrk", ".krrrrrrrrk.", "..krrrrrrk..", "...krrrrk...",
                "....krrk....", ".....kk.....", "............", "............"
            ]
        case .conditioning:
            return [
                ".....kk.....", "....kook....", "....kook....", "...koyyok...",
                "..koyyyyok..", "..koyyyyok..", ".koyyyyyyok.", ".koyyyyyyok.",
                "..koyyyyok..", "...kkkkkk...", "............", "............"
            ]
        case .flexibility:
            return [
                "............", ".....kkk....", "....kttk....", ".....kk.....",
                "....kttk....", "....kttk....", "...kttttk...", "..kttkkttk..",
                ".kttk..kttk.", "kttk....kttk", "kkk......kkk", "............"
            ]
        case .prayer:
            return [
                ".....kk.....", "....kyyk....", "....kyyk....", "...kyyyyk...",
                ".kkyywwyykk.", "kyyywwwwyyyk", "kyyywwwwyyyk", ".kkyywwyykk.",
                "...kyyyyk...", "....kyyk....", "....kyyk....", ".....kk....."
            ]
        }
    }
}

enum InterfacePixelArt {
    static let fist = [
        "............", "..kk.kk.kk..", ".kttkttkttk.", ".kttttttttk.",
        "kTttttttttk.", "kTttttttttk.", "kTtttttttk..", ".kTttttttk..",
        "..kTttttk...", "...kkkkk....", "............", "............"
    ]

    static let pack = [
        "............", "....kkkk....", "...kbbbbk...", "..kkkkkkkk..",
        ".kBbbbbbbBk.", ".kbbbbbbbbk.", ".kbkkkkkkbk.", ".kbbbbbbbbk.",
        ".kBbbbbbbBk.", "..kkkkkkkk..", "............", "............"
    ]

    static let pet = [
        "............", "............", "....kkkk....", "..kkooookk..",
        ".kooooooook.", ".kowooowook.", ".kooooooook.", "..koooooook.",
        "...kkkkkkk..", "............", "............", "............"
    ]
}

struct StackedLevel: View {
    let level: Int
    let size: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: proxy.size.width * 0.42, y: 0))
                    path.addLine(to: CGPoint(x: proxy.size.width * 0.58, y: proxy.size.height))
                }
                .stroke(.black.opacity(0.55), lineWidth: 2)

                Text(level, format: .number)
                    .position(x: proxy.size.width * 0.27, y: proxy.size.height * 0.24)

                Text(PreviewSkillState.skillCap, format: .number)
                    .position(x: proxy.size.width * 0.74, y: proxy.size.height * 0.75)
            }
            .font(FitnessXPStyle.gameFont(size: size))
            .foregroundStyle(FitnessXPStyle.figure)
            .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .accessibilityHidden(true)
    }
}
