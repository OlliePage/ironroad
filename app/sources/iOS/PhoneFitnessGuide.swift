import IronroadCore
import SwiftUI

/// Ask for the card's actual height before deciding which side of the anchor fits.
struct PhoneGuidePlacement: Layout {
    let anchor: CGRect?
    let panel: CGRect
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let card = subviews.first else { return }
        let size = card.sizeThatFits(.init(width: min(panel.width, width), height: nil))
        let frame = FloatingResourcePosition.guideFrame(anchor: anchor, size: size, in: panel)
        card.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                   anchor: .topLeading, proposal: .init(frame.size))
    }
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
    @Environment(\.ownBody) private var traveller
    static let padWidth: CGFloat = 300
    let guide: FitnessLevelGuide
    var worn: [WornSlot: ItemID]?
    let dismiss: () -> Void
    @State private var showGear = true
    @Environment(\.shellLayout) private var shellLayout
    private var isPad: Bool { shellLayout.style == .pad }

    var body: some View {
        #if DEBUG
        // The offline journey borrows the Friends outfit. The Skills screen
        // starts at level one before the first read. Keep its body in both views.
        let sampleKit = FriendsSamples.asked?.traveller?.worn
        let traveller = self.traveller ?? sampleKit.map { _ in OwnBody(levels: [:]) }
        let worn = sampleKit ?? self.worn
        #endif
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                if let traveller, let worn {
                    EquippedPortrait(traveller: traveller, worn: worn, showGear: showGear)
                        .frame(width: isPad ? 108 : 92, height: isPad ? 140 : 116)
                }
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Image("EquipmentWeapon").resizable().interpolation(.none).scaledToFit()
                            .frame(width: 24, height: 24)
                        Text("\(guide.currentLevel)")
                        if let next = guide.nextLevel {
                            Text("→").font(IronroadStyle.gameFont(size: 17))
                            Text("\(next)")
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
                    if traveller != nil, worn?.isEmpty == false {
                        Button { showGear.toggle() } label: {
                            Text(showGear ? "Hide gear" : "Show gear")
                                .font(IronroadStyle.gameFont(size: 16)).underline()
                                .frame(minHeight: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.fitness.gear")
                    }
                }
                .padding(.top, 16)
                .frame(maxWidth: .infinity)
            }
            Divider().overlay(IronroadStyle.phoneBronze.opacity(0.5))
            if guide.nextLevel == nil {
                Text("Max level").font(IronroadStyle.gameFont(size: 17))
            } else if guide.routes.isEmpty {
                Text("Train several skills").font(IronroadStyle.gameFont(size: 17))
            } else {
                Text("Pick one")
                    .font(IronroadStyle.gameFont(size: isPad ? 16 : 14)).foregroundStyle(IronroadStyle.header)
                ViewThatFits(in: .horizontal) { routes(size: 18); routes(size: 16); routes(size: 14) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .frame(maxWidth: isPad ? Self.padWidth : 264)
        .overlay(alignment: .topTrailing) {
            Button(action: dismiss) {
                Text("×").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.header)
                    .frame(width: 38, height: 38).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.fitness.close")
        }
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
