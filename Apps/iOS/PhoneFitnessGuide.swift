import IronroadCore
import SwiftUI

struct PhoneFitnessGuideSize: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

struct PhoneFitnessAnchors: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func fitnessAnchor(_ name: String) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: PhoneFitnessAnchors.self,
                    value: [name: proxy.frame(in: .named("phone.shell"))])
            }
        }
    }
}

struct PhoneFitnessGuide: View {
    static let padWidth: CGFloat = 300
    let guide: FitnessLevelGuide
    let openWiki: () -> Void
    // The shell draws this over its pages, outside what tells them their
    // layout. No iPhone is regular both ways, and every window with the rail is.
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.verticalSizeClass) private var down
    private var isPad: Bool { across == .regular && down == .regular }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                    .frame(width: 30, height: 37)
                VStack(alignment: .leading, spacing: 2) {
                    Text(guide.nextLevel == nil ? "POWER LEVEL" : "NEXT POWER LEVEL")
                        .font(IronroadStyle.gameFont(size: isPad ? 15 : 12)).foregroundStyle(IronroadStyle.header)
                    HStack(spacing: 10) {
                        Text("\(guide.currentLevel)").foregroundStyle(IronroadStyle.muted)
                        if let next = guide.nextLevel {
                            Text("→").font(IronroadStyle.gameFont(size: 17))
                            Text("\(next)")
                        }
                    }
                    .font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
                }
            }
            Divider().overlay(IronroadStyle.phoneBronze.opacity(0.5))
            if guide.nextLevel == nil {
                Text("You have reached the highest Power level.")
                    .font(IronroadStyle.gameFont(size: isPad ? 17 : 15))
            } else if guide.routes.isEmpty {
                Text("Train several skills together to reach your next Power level.")
                    .font(IronroadStyle.gameFont(size: isPad ? 17 : 15))
            } else {
                Text("Suggested routes · choose any one")
                    .font(IronroadStyle.gameFont(size: isPad ? 15 : 13)).foregroundStyle(IronroadStyle.muted)
                ViewThatFits(in: .horizontal) { routes(size: 18); routes(size: 16); routes(size: 14) }
            }
            if isPad { Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.4)).frame(height: 1) }
            Button(action: openWiki) {
                HStack(spacing: 7) {
                    PhoneWikiIcon().frame(width: 22, height: 20)
                    Text("All routes & how it works").font(IronroadStyle.gameFont(size: isPad ? 16 : 14))
                }.frame(maxWidth: .infinity, minHeight: isPad ? 44 : 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(IronroadStyle.header)
            .accessibilityIdentifier("phone.fitness.read-guide")
        }
        .padding(.horizontal, 16).padding(.top, 13).padding(.bottom, 6)
        .frame(width: isPad ? Self.padWidth : 264)
        .background {
            Rectangle().fill(LinearGradient(colors: [Color(red: 0.235, green: 0.25, blue: 0.19),
                Color(red: 0.145, green: 0.17, blue: 0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { Rectangle().stroke(IronroadStyle.phoneBronze, lineWidth: 1) }
                .overlay { Rectangle().stroke(.black.opacity(0.7), lineWidth: 1).padding(2) }
                .overlay {
                    VStack {
                        HStack { rivet; Spacer(); rivet }
                        Spacer()
                        HStack { rivet; Spacer(); rivet }
                    }.padding(5)
                }
                .shadow(color: .black.opacity(0.65), radius: 9, y: 5)
        }
        .containerIdentifier("phone.fitness.guide")
    }

    /// A long name beside a large figure needs a smaller size to stay on one line.
    private func routes(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(guide.routes.prefix(3)) { route in
                HStack(spacing: 8) {
                    SkillIcon(skill: route.skill).frame(width: 25, height: 25)
                    Text(route.skill.displayName).foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 3)
                    IronroadStyle.numberText("\(XPFormat.whole(route.xpNeeded)) XP", size: isPad ? 15 : 12).foregroundStyle(IronroadStyle.muted)
                    Text("+\(route.gain)").foregroundStyle(IronroadStyle.figure)
                    Text(route.gain == 1 ? "level" : "levels")
                        .font(IronroadStyle.gameFont(size: isPad ? 15 : 12)).foregroundStyle(IronroadStyle.muted)
                }
                .lineLimit(1)
                .font(IronroadStyle.gameFont(size: size)).frame(minHeight: 27)
                .accessibilityIdentifier("phone.fitness.route.\(route.skill.rawValue)")
            }
        }
    }

    private var rivet: some View {
        Rectangle().fill(IronroadStyle.phoneBronze).frame(width: 3, height: 3)
    }
}

/// Code-native version of the book used in the approved Wiki tab mockup.
struct PhoneWikiIcon: View {
    var body: some View {
        Canvas { context, size in
            let sx = size.width / 32, sy = size.height / 32
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                context.fill(Path(CGRect(x: x*sx, y: y*sy, width: w*sx, height: h*sy)), with: .color(color))
            }
            rect(2, 6, 28, 21, Color(red: 0.08, green: 0.085, blue: 0.055))
            rect(3, 8, 26, 17, Color(red: 0.44, green: 0.32, blue: 0.21))
            rect(5, 6, 9, 16, Color(red: 0.82, green: 0.72, blue: 0.47))
            rect(18, 6, 10, 16, Color(red: 0.82, green: 0.72, blue: 0.47))
            rect(6, 7, 6, 13, Color(red: 0.94, green: 0.85, blue: 0.61))
            rect(20, 7, 7, 13, Color(red: 0.94, green: 0.85, blue: 0.61))
            rect(12, 9, 3, 15, Color(red: 0.82, green: 0.72, blue: 0.47))
            rect(17, 9, 3, 15, Color(red: 0.82, green: 0.72, blue: 0.47))
            for y in [11.0, 14.0, 17.0] {
                rect(7, y, 5, 1, Color(red: 0.57, green: 0.47, blue: 0.27))
                rect(21, y, 5, 1, Color(red: 0.57, green: 0.47, blue: 0.27))
            }
            rect(19, 8, 2, 15, Color(red: 0.56, green: 0.22, blue: 0.16))
        }
    }
}
