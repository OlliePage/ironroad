import SwiftUI

/// One tab, drawn the same on the iPhone's two bars and the iPad's rail.
private struct PhoneShellTabButton: View {
    let item: ShellDestination
    let isSelected: Bool
    let iconSize: CGFloat
    let titleSize: CGFloat
    let height: CGFloat
    /// The bronze line that parts this tab from the one before it, or none on the first.
    let divider: Alignment?
    let isLocked: Bool
    let showsVisitor: Bool
    let unseenOutcomeCount: Int
    /// Train stands on a riveted stone of its own, so the eye
    /// goes to it first (Ollie, 30 Dec 2026).
    var standsOnStone = false
    let select: (ShellDestination) -> Void

    var body: some View {
        Button { select(item) } label: {
            VStack(spacing: 0) {
                PhoneNavigationIcon(assetName: item.navigationAssetName, size: iconSize)
                    .shadow(color: .black.opacity(standsOnStone ? 0.5 : 0), radius: 1.5, y: 2)
                    .overlay(alignment: .topTrailing) {
                        if unseenOutcomeCount > 0, item == .home || item == .adventureLog {
                            PhoneOutcomeCountBadge(count: unseenOutcomeCount).offset(x: 7, y: -2)
                        } else if item == .quests && showsVisitor {
                            Circle().fill(Color(hex: 0x429DFF))
                                .frame(width: 9, height: 9)
                                .overlay(Circle().stroke(IronroadStyle.background, lineWidth: 2))
                                .offset(x: 4, y: -2)
                                .accessibilityIdentifier("phone.navigation.quests.visitor-dot")
                        }
                    }
                Text(item.compactTitle)
                    .font(IronroadStyle.gameFont(size: titleSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .shadow(color: IronroadStyle.background.opacity(standsOnStone ? 0.8 : 0), radius: 0, x: 1, y: 1)
            }
            .foregroundStyle(isSelected ? IronroadStyle.figure : standsOnStone ? IronroadStyle.cream : IronroadStyle.muted)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
            .background {
                Rectangle().fill(isSelected ? IronroadStyle.phoneBronze.opacity(0.22) : Color.clear)
                if standsOnStone {
                    // Drawn for an iPhone 17 Pro: the corners keep their shape on a wider or narrower one.
                    Image(isSelected ? "TrainTabStoneOpen" : "TrainTabStone")
                        .resizable(capInsets: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
                        .interpolation(.none)
                        .padding(.leading, 1).padding(.vertical, 1)
                }
            }
            .overlay(alignment: divider ?? .leading) {
                if let divider {
                    let bronze = Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.65))
                    if divider == .leading { bronze.frame(width: 1) } else { bronze.frame(height: 1) }
                }
            }
            // Lit at the press, not slowly with the button's own fade.
            .animation(nil, value: isSelected)
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .saturation(isLocked ? 0 : 1)
        .opacity(isLocked ? 0.4 : 1)
        .frame(maxWidth: .infinity)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: PhoneShellTabFrames.self,
                    value: [item: proxy.frame(in: .named("phone.shell"))])
            }
        }
        .accessibilityIdentifier("phone.navigation.\(item.accessibilityIDComponent)")
    }
}

/// Only the stone continues behind the system controls. The tab buttons, their
/// measured frames and the page animations stay inside the safe area.
struct PhoneFrameEdges: View {
    let insets: EdgeInsets
    let inFight: Bool

    var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                if insets.top > 0 {
                    stone(height: insets.top, top: true)
                        .offset(y: -insets.top)
                }
            }
            .overlay(alignment: .bottom) {
                if insets.bottom > 0 {
                    stone(height: insets.bottom, top: false)
                        .offset(y: insets.bottom)
                }
            }
            .allowsHitTesting(false)
    }

    private func stone(height: CGFloat, top: Bool) -> some View {
        Color.clear
            .frame(height: height)
            .stoneSurface(top && inFight ? IronroadStyle.background : IronroadStyle.frame,
                          border: .clear, cornerRadius: 0, seed: top ? 9_801 : 9_802)
            .overlay {
                LinearGradient(colors: [.black.opacity(0.55), .clear],
                               startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            }
    }
}

struct PhoneFrameNavigationBar: View {
    enum Edge { case top, bottom }
    let items: [ShellDestination]
    let selected: ShellDestination?
    let select: (ShellDestination) -> Void
    let edge: Edge
    let unseenOutcomeCount: Int
    var mapLocked = false
    var hasActiveVisitor = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                PhoneShellTabButton(
                    item: item, isSelected: selected == item,
                    iconSize: edge == .top ? 38 : 50, titleSize: edge == .top ? 12 : 13,
                    height: edge == .top ? PhoneShellOverlayLayout.topRailHeight : PhoneShellOverlayLayout.bottomRailHeight,
                    divider: item == items.first ? nil : .leading,
                    isLocked: mapLocked && item == .map, showsVisitor: hasActiveVisitor,
                    unseenOutcomeCount: unseenOutcomeCount, standsOnStone: item == .train, select: select)
            }
        }
        .padding(.horizontal, PhoneShellOverlayLayout.sideRailWidth)
        .stoneSurface(IronroadStyle.frame, border: .clear, cornerRadius: 0,
                      seed: edge == .top ? 9_801 : 9_802)
        .overlay(alignment: edge == .top ? .bottom : .top) {
            Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.8)).frame(height: 1)
        }
    }
}

/// The iPad's tabs: one stone column, the iPhone's top row at the head of it
/// and its bottom row at the foot. Train stands larger in the space between
/// the two (Ollie, 30 Dec 2026).
struct PhoneShellRail: View {
    let groups: [[ShellDestination]]
    let layout: ShellLayout
    let selected: ShellDestination?
    let select: (ShellDestination) -> Void
    var mapLocked = false
    var hasActiveVisitor = false

    var body: some View {
        Group {
            if layout.railScrolls {
                ScrollView { tabs }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            } else {
                tabs
            }
        }
        .frame(width: ShellLayout.railWidth)
        .frame(maxHeight: .infinity)
        .stoneSurface(IronroadStyle.frame, border: .clear, cornerRadius: 0, seed: 9_801)
        .overlay {
            Rectangle().strokeBorder(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .containerIdentifier("phone.navigation.rail")
    }

    private var tabs: some View {
        let hasTrain = groups.contains([.train])
        let columns = groups.filter { $0 != [.train] }
        return VStack(spacing: 0) {
            ForEach(columns.indices, id: \.self) { index in
                if index > 0 { gap(hasTrain: hasTrain) }
                ForEach(columns[index]) { item in
                    PhoneShellTabButton(
                        item: item, isSelected: selected == item, iconSize: 46, titleSize: 13,
                        height: layout.railTabHeight, divider: item == columns[index].first ? nil : .top,
                        isLocked: mapLocked && item == .map, showsVisitor: hasActiveVisitor,
                        unseenOutcomeCount: 0, select: select)
                }
            }
            if columns.count == 1 { Spacer(minLength: 0) }
        }
    }

    private func gap(hasTrain: Bool) -> some View {
        let line = Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.65)).frame(height: 1)
        return Rectangle().fill(IronroadStyle.inset.opacity(0.22))
            .frame(minHeight: hasTrain ? ShellLayout.railTrainHeight : 0, maxHeight: .infinity)
            .overlay {
                if hasTrain {
                    PhoneShellTabButton(
                        item: .train, isSelected: selected == .train, iconSize: 64, titleSize: 16,
                        height: ShellLayout.railTrainHeight, divider: nil, isLocked: false, showsVisitor: false,
                        unseenOutcomeCount: 0, standsOnStone: true, select: select)
                        .padding(.horizontal, 2)
                }
            }
            .overlay(alignment: .top) { line }
            .overlay(alignment: .bottom) { line }
    }
}

/// The stepped brass smile shared by the top row, the rail and the pause curtain.
struct PhoneFriendsIcon: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 40
            context.translateBy(x: (size.width - 40 * scale) / 2, y: (size.height - 40 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            func shape(_ corners: [(CGFloat, CGFloat)]) -> Path {
                Path { path in
                    path.addLines(corners.map { CGPoint(x: $0.0, y: $0.1) })
                    path.closeSubpath()
                }
            }
            let face = shape([(14,3),(26,3),(26,5),(31,5),(31,9),(35,9),(35,14),(37,14),
                              (37,26),(35,26),(35,31),(31,31),(31,35),(26,35),(26,37),(14,37),
                              (14,35),(9,35),(9,31),(5,31),(5,26),(3,26),(3,14),(5,14),(5,9),(9,9),(9,5),(14,5)])
            let gold = Gradient(stops: [.init(color: Color(hex: 0xFFF4BA), location: 0),
                                        .init(color: Color(hex: 0xECBF62), location: 0.43),
                                        .init(color: Color(hex: 0x9C5727), location: 1)])
            context.fill(face, with: .linearGradient(gold, startPoint: CGPoint(x: 3, y: 3), endPoint: CGPoint(x: 15, y: 37)))
            context.stroke(face, with: .color(Color(hex: 0x1B130D)), lineWidth: 2)
            let shine = Path { path in
                path.addLines([CGPoint(x: 10, y: 11), CGPoint(x: 10, y: 8), CGPoint(x: 15, y: 8),
                               CGPoint(x: 15, y: 6), CGPoint(x: 23, y: 6)])
                path.addLines([CGPoint(x: 7, y: 17), CGPoint(x: 7, y: 13)])
            }
            context.stroke(shine, with: .color(Color(hex: 0xFFF5C8)), lineWidth: 2)
            var smile = shape([(10,23),(14,23),(14,26),(17,26),(17,27),(23,27),(23,26),(26,26),
                               (26,23),(30,23),(30,27),(27,27),(27,30),(23,30),(23,31),(17,31),
                               (17,30),(13,30),(13,27),(10,27)])
            for x: CGFloat in [12, 24] { smile.addRect(CGRect(x: x, y: 14, width: 4, height: 6)) }
            context.fill(smile, with: .color(Color(hex: 0x392213)))
        }
    }
}

private struct PhoneNavigationIcon: View {
    let assetName: String
    let size: CGFloat

    var body: some View {
        Group {
        if assetName == "NavFriends" {
            PhoneFriendsIcon()
        } else {
            Image(assetName)
            .resizable()
            .renderingMode(.original)
            .interpolation(.none)
            .antialiased(false)
            .scaledToFit()
        }
        }
            .frame(width: size, height: size)
    }
}

/// The shut gate across the whole of an iPad's window, under the status bar and
/// behind the rail: the painting, with its own stones carried on either side.
/// Beside the rail the gate stands in the middle of what that leaves, so an
/// upright window hides neither a banner nor a torch behind the tabs.
struct PadGateBackdrop: View {
    private static let painting = CGSize(width: 1_598, height: 1_200)
    /// The keyhole's place across the painting, whose left wall is the wider.
    private static let keyhole: CGFloat = 0.541
    let isDimmed: Bool
    /// The rail stands over its left edge, so the gate is centred on what is left.
    var isBesideRail = false

    var body: some View {
        GeometryReader { proxy in
            let window = proxy.size
            let scale = max(window.width / Self.painting.width, window.height / Self.painting.height)
            let width = Self.painting.width * scale
            let covered = isBesideRail ? ShellLayout.outerMargin + ShellLayout.railWidth : 0
            let middle = (covered + window.width) / 2
            Image("WorldClosedGateWide")
                .resizable()
                .interpolation(.none)
                .frame(width: width, height: Self.painting.height * scale)
                .offset(x: min(0, max(window.width - width, middle - width * Self.keyhole)))
                .frame(width: window.width, height: window.height, alignment: .topLeading)
                .clipped()
        }
        .overlay {
            Color.black.opacity(isDimmed ? 0.3 : 0).animation(PhoneShellOverlayLayout.dimming, value: isDimmed)
        }
        .allowsHitTesting(false)
        .accessibilityIdentifier("phone.world.closed-gate")
    }
}

extension View {
    /// The strip of the window a banner or toast may use: the iPhone's width
    /// less `sides`, or the iPad's page, clear of the rail. `outside` is the
    /// shell's own margin, for something laid over the shell and not in it.
    func shellNotice(_ layout: ShellLayout, sides: CGFloat, outside: CGFloat = 0) -> some View {
        let isPad = layout.style == .pad
        return padding(.leading, isPad ? layout.panel.minX + outside : sides)
            .padding(.trailing, isPad ? layout.well.maxX - layout.panel.maxX + outside : sides)
    }

    /// Where it stands in that strip on iPad: a banner at the right, under the
    /// bell it belongs to, and a toast in the middle, as wide as its words.
    func shellNoticePlace(_ layout: ShellLayout, isToast: Bool) -> some View {
        let isPad = layout.style == .pad
        return frame(maxWidth: isPad ? layout.notice.width : nil)
            .frame(maxWidth: isPad ? .infinity : nil, alignment: isToast ? .center : .trailing)
            .padding(.trailing, isPad && !isToast ? layout.panel.maxX - layout.notice.maxX : 0)
    }
}
