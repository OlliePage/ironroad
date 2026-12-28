import IronroadCore
import SwiftUI

/// The Watch's slotted launcher canvas.
/// Equal cells share complete faces and run to the screen's edges. The crown
/// turns the list, which opens with its middle cell in the middle.
struct WatchHoneycombCanvas<Content: View>: View {
    let geometry: WatchLauncherGeometry
    /// Turned all the way down, for a board's photograph.
    var opensAtFoot = false
    @ViewBuilder let content: Content
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack {
                    anchor(.home, geometry.point(for: .centre))
                    anchor(.foot, geometry.point(for: .secondaryBottom))
                    content
                }
                .frame(width: geometry.contentWidth, height: geometry.contentHeight)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(UnitPoint(x: 0.5, y: geometry.homeShare), for: .initialOffset)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .onAppear { centreLauncher(proxy) }
            .onChange(of: geometry.contentSize) { centreLauncher(proxy) }
            .onChange(of: scenePhase) {
                if scenePhase == .active { centreLauncher(proxy) }
            }
        }
    }

    private func anchor(_ place: WatchLauncherScrollAnchor, _ point: CGPoint) -> some View {
        Color.clear.frame(width: 1, height: 1).position(point).id(place).allowsHitTesting(false)
    }

    private func centreLauncher(_ proxy: ScrollViewProxy) {
        guard geometry.contentWidth > 0, geometry.contentHeight > 0 else { return }
        proxy.scrollTo(opensAtFoot ? WatchLauncherScrollAnchor.foot : .home,
                       anchor: UnitPoint(x: 0.5, y: (opensAtFoot ? geometry.footY : geometry.homeY) / geometry.size.height))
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
    case home, foot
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
    let titleY: CGFloat
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    /// Of the strip along the foot, over the cells.
    let statusHeight: CGFloat
    let statusY: CGFloat
    /// Where the middle cell stands as the launcher opens, and the last row with the list turned all the way down.
    let homeY: CGFloat
    let footY: CGFloat
    /// How much of the list's whole turn the opening one is.
    let homeShare: CGFloat
    private let mould: WatchHoneycombMetrics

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
        destinationIconSide = size.width * 30 / 208
        destinationLabelSize = 8.4 + 1.6 * sizeProgress
        centreWidth = CGFloat(mould.tileWidth)
        centreHeight = CGFloat(mould.tileHeight)
        avatarWidth = 22 + 6 * sizeProgress
        avatarHeight = 27 + 7 * sizeProgress
        eyebrowSize = 5.3 + 1.2 * sizeProgress
        levelSize = 19 + 4 * sizeProgress
        badgeSide = 17 + 3 * sizeProgress
        badgeX = destinationWidth * 0.70
        badgeY = destinationHeight * 0.36
        titleSize = 11 + 2 * sizeProgress
        titleX = size.width * 24 / 208
        titleY = size.width * 9 / 208
        contentWidth = CGFloat(mould.contentWidth)
        contentHeight = CGFloat(mould.contentHeight)
        homeY = CGFloat(mould.centreY - mould.homeOffset)
        footY = CGFloat(mould.footRest)
        homeShare = CGFloat(mould.homeOffset / max(1, mould.contentHeight - mould.viewportHeight))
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
