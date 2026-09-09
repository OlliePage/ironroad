import IronroadCore
import SwiftUI

/// The Watch's slotted launcher canvas.
/// Equal cells share complete faces. Native two-axis panning keeps generous
/// targets, and the named centre anchor restores the launch position on return.
struct WatchHoneycombCanvas<Content: View>: View {
    let geometry: WatchLauncherGeometry
    var showsCentreControl = false
    @ViewBuilder let content: Content
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAwayFromHome = false

    var body: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView([.horizontal, .vertical]) {
                    ZStack {
                        Color.clear
                            .frame(width: 1, height: 1)
                            .background {
                                GeometryReader { anchor in
                                    Color.clear.preference(key: WatchHoneycombHomeLocation.self,
                                        value: anchor.frame(in: .named("watch.honeycomb.viewport")))
                                }
                            }
                            .position(geometry.point(for: .centre))
                            .id(WatchLauncherScrollAnchor.home)
                            .allowsHitTesting(false)
                        content
                    }
                    .frame(width: geometry.contentWidth, height: geometry.contentHeight)
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.center, for: .initialOffset)
                .frame(width: geometry.viewportWidth, height: geometry.viewportHeight)
                .coordinateSpace(name: "watch.honeycomb.viewport")
                .clipped()
                .position(x: geometry.centreX, y: geometry.viewportY)
                .accessibilityLabel("Navigation grid")
                .onAppear { centreLauncher(proxy) }
                .onChange(of: geometry.contentSize) { centreLauncher(proxy) }
                .onChange(of: scenePhase) {
                    if scenePhase == .active { centreLauncher(proxy) }
                }
                .onPreferenceChange(WatchHoneycombHomeLocation.self) { frame in
                    guard let frame, geometry.viewportWidth > 0, geometry.viewportHeight > 0 else { return }
                    isAwayFromHome = abs(frame.midX - geometry.viewportWidth / 2) > 12
                        || abs(frame.midY - geometry.viewportHeight / 2) > 12
                }
                if showsCentreControl && isAwayFromHome {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                            centreLauncher(proxy)
                        }
                    } label: {
                        Image(systemName: "scope")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(WatchWorkoutStyle.gold)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(WatchWorkoutStyle.panel))
                            .overlay(Circle().stroke(WatchWorkoutStyle.bronze, lineWidth: 1))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Centre honeycomb")
                    .accessibilityHint("Returns the Home tile to the middle")
                    .accessibilityIdentifier("watch.navigation.recentre")
                    .position(x: max(22, geometry.size.width - 27),
                              y: max(22, geometry.viewportY + geometry.viewportHeight / 2 - 24))
                }
            }
        }
    }

    private func centreLauncher(_ proxy: ScrollViewProxy) {
        guard geometry.contentWidth > 0, geometry.contentHeight > 0 else { return }
        proxy.scrollTo(WatchLauncherScrollAnchor.home, anchor: .center)
    }
}

private struct WatchHoneycombHomeLocation: PreferenceKey {
    static var defaultValue: CGRect? { nil }
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

struct WatchLauncherButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.91

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .brightness(configuration.isPressed ? 0.08 : 0)
            .animation(
                .easeOut(duration: 0.11),
                value: configuration.isPressed
            )
    }
}

private enum WatchLauncherScrollAnchor: Hashable {
    case home
}

/// A fitted regular point-top hexagon. Its apothem drives the path so all six
/// faces stay exactly equal even if a caller supplies an imperfect frame.
struct WatchLauncherHexagon: InsettableShape {
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rootThree = CGFloat(HoneycombMould.rootThree)
        let baseApothem = min(
            rect.width / 2,
            rect.height * rootThree / 4
        )
        let apothem = max(0, baseApothem - insetAmount)
        let points = HoneycombMould.vertices(
            forWidth: Double(apothem * 2)
        )
        guard let first = points.first else { return Path() }

        var path = Path()
        path.move(to: translated(first, in: rect))
        for point in points.dropFirst() {
            path.addLine(to: translated(point, in: rect))
        }
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> WatchLauncherHexagon {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    private func translated(
        _ point: HoneycombMould.Point,
        in rect: CGRect
    ) -> CGPoint {
        CGPoint(
            x: rect.midX + CGFloat(point.x),
            y: rect.midY + CGFloat(point.y)
        )
    }
}

struct WatchLauncherGeometry {
    typealias Position = WatchHoneycombMetrics.Position

    let size: CGSize
    let destinationWidth: CGFloat
    let destinationHeight: CGFloat
    let destinationIconSide: CGFloat
    let destinationLabelSize: CGFloat
    let centreWidth: CGFloat
    let centreHeight: CGFloat
    let avatarWidth: CGFloat
    let avatarHeight: CGFloat
    let eyebrowSize: CGFloat
    let levelSize: CGFloat
    let badgeSide: CGFloat
    let badgeX: CGFloat
    let badgeY: CGFloat
    let titleSize: CGFloat
    let titleX: CGFloat
    let headerY: CGFloat
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat
    let viewportY: CGFloat
    let statusWidth: CGFloat
    let statusHeight: CGFloat
    let statusY: CGFloat
    private let mould: WatchHoneycombMetrics

    var centreX: CGFloat { size.width / 2 }
    var contentSize: CGSize {
        CGSize(width: contentWidth, height: contentHeight)
    }

    init(size: CGSize, includesSecondaryCells: Bool = false) {
        self.size = size
        let sizeProgress = min(1, max(0, (size.width - 162) / 46))
        let mould = WatchHoneycombMetrics(
            canvasWidth: Double(size.width),
            canvasHeight: Double(size.height),
            includesSecondaryCells: includesSecondaryCells
        )
        self.mould = mould
        destinationWidth = CGFloat(mould.tileWidth)
        destinationHeight = CGFloat(mould.tileHeight)
        destinationIconSide = destinationWidth * 0.53
        destinationLabelSize = 7.6 + 1.6 * sizeProgress
        centreWidth = CGFloat(mould.tileWidth)
        centreHeight = CGFloat(mould.tileHeight)
        avatarWidth = 22 + 6 * sizeProgress
        avatarHeight = 27 + 7 * sizeProgress
        eyebrowSize = 5.3 + 1.2 * sizeProgress
        levelSize = 19 + 4 * sizeProgress
        badgeSide = 17 + 3 * sizeProgress
        badgeX = destinationWidth * 0.70
        badgeY = destinationHeight * 0.36
        titleSize = 11 + 2.5 * sizeProgress
        titleX = max(33, size.width * 0.19)
        headerY = 15.5 + 4.5 * sizeProgress
        contentWidth = CGFloat(mould.contentWidth)
        contentHeight = CGFloat(mould.contentHeight)
        viewportWidth = CGFloat(mould.viewportWidth)
        viewportHeight = CGFloat(mould.viewportHeight)
        viewportY = CGFloat(mould.viewportTop) + viewportHeight / 2
        statusWidth = max(0, min(184, size.width - 24))
        statusHeight = CGFloat(mould.statusHeight)
        statusY = CGFloat(mould.statusTop) + statusHeight / 2
    }

    func point(for position: Position) -> CGPoint {
        let offset = mould.offset(for: position)
        return CGPoint(
            x: CGFloat(mould.centreX + offset.x),
            y: CGFloat(mould.centreY + offset.y)
        )
    }
}
