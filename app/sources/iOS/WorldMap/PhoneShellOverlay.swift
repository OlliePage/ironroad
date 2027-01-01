import SwiftUI

/// One set of dimensions for the rails, attached chrome, and reveal timing.
enum PhoneShellOverlayLayout {
    static let sideRailWidth = ShellLayout.sideRailWidth
    static let topRailHeight = ShellLayout.topRailHeight
    static let bottomRailHeight = ShellLayout.bottomRailHeight
    static let panelInset: CGFloat = 4
    static let verticalInset: CGFloat = 8
    static let contentPadding: CGFloat = 12
    /// The floating bar of levels rests on the foot of the well, so it covers
    /// this much of the foot of every page.
    static let resourceHeight = ShellLayout.resourceHeight
    static let resourceOverlap = resourceHeight - verticalInset - contentPadding
    static let cornerRadius: CGFloat = 14
    static let neckWidth: CGFloat = 36
    static let surfaceOpacity = 0.68
    /// An iPad's page is three times as wide, so more of the gate shows through it.
    static let padSurfaceOpacity = 0.80
    /// Ollie turned down a page that opened in 0.24 s as a flash (8 Sep 2026)
    /// and chose this one, the stone drawer (28 Dec 2026).
    static let opening = Animation.spring(duration: 0.46, bounce: 0.15)
    /// An iPad's page ends a point from the window's edge, with no room to run past it.
    static let padOpening = Animation.spring(duration: 0.46, bounce: 0)
    static let shutting = Animation.timingCurve(0.4, 0.1, 0.7, 1, duration: 0.3)
    static let crossing = Animation.timingCurve(0.2, 0.75, 0.25, 1, duration: 0.23)
    /// The wall behind darkens as the page covers it, and lightens as it leaves.
    static let dimming = Animation.easeOut(duration: 0.3)
    static let outlineColour = Color(red: 0.77, green: 0.68, blue: 0.41)

    static func wellFrame(in size: CGSize, inFight: Bool) -> CGRect {
        ShellLayout.make(size: size, inFight: inFight).well
    }
}

/// A short pixel-stepped edge lets a partially scrolled heading disappear
/// into the panel, rather than being sawn off by its final pixel row.
struct PhonePanelViewportFade: View {
    @Environment(\.shellPageFades) private var fades

    var body: some View {
        VStack(spacing: 0) {
            Color.black
            ForEach(ShellChrome.fadeBandOpacities.indices, id: \.self) { index in
                Color.black.opacity(fades ? ShellChrome.fadeBandOpacities[index] : 1)
                    .frame(height: ShellChrome.fadeBandHeight)
            }
        }
    }
}

struct PhoneShellTabFrames: PreferenceKey {
    static let defaultValue: [ShellDestination: CGRect] = [:]
    static func reduce(
        value: inout [ShellDestination: CGRect],
        nextValue: () -> [ShellDestination: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct ShellOpenDestinationKey: EnvironmentKey {
    static let defaultValue: ShellDestination? = nil
}

private struct ShellPageFadesKey: EnvironmentKey {
    static let defaultValue = true
}

private struct ShellLayoutEnvironmentKey: EnvironmentKey {
    static let defaultValue = ShellLayout.make(size: CGSize(width: 388, height: 756), inFight: false)
}

extension EnvironmentValues {
    /// The page in front. The others stay loaded behind it, and must not hear
    /// the keyboard from there.
    var shellOpenDestination: ShellDestination? {
        get { self[ShellOpenDestinationKey.self] }
        set { self[ShellOpenDestinationKey.self] = newValue }
    }

    /// Off for a page that has a foot of its own, where nothing runs on under it.
    fileprivate var shellPageFades: Bool {
        get { self[ShellPageFadesKey.self] }
        set { self[ShellPageFadesKey.self] = newValue }
    }

    /// The frame the shell is drawn in, for a page that has to know whether it
    /// stands beside the iPad's rail. How many panes a page shows is its own
    /// measured width's business, not this value's.
    var shellLayout: ShellLayout {
        get { self[ShellLayoutEnvironmentKey.self] }
        set { self[ShellLayoutEnvironmentKey.self] = newValue }
    }
}

private struct PhoneShellOverlayEnvironmentKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isPhoneShellOverlay: Bool {
        get { self[PhoneShellOverlayEnvironmentKey.self] }
        set { self[PhoneShellOverlayEnvironmentKey.self] = newValue }
    }
}

/// Standalone detail presentations retain their own background. Inside the
/// shell, the shared translucent surface remains behind every navigation level.
struct PhoneDestinationBackground: View {
    @Environment(\.isPhoneShellOverlay) private var isOverlay
    var body: some View {
        (isOverlay ? Color.clear : IronroadStyle.background).ignoresSafeArea()
    }
}

struct PhonePanelCell: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(red: 0.16, green: 0.18, blue: 0.145)
                        .opacity(0.30))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(IronroadStyle.muted.opacity(0.5), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

/// The outline is continuous through the clicked tab and its broad neck.
/// Mirroring the path produces precisely the same shape for the lower rail,
/// and turning it on its side the same shape for the iPad's.
struct PhoneConnectedPanelShape: Shape {
    var source: CGRect
    var panel: CGRect
    var edge: ShellEdge
    /// How far the neck has grown to its full width.
    var neck: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let tab = asFromTop(source, in: rect), box = asFromTop(panel, in: rect)
        guard tab.width > 0, box.width > 0, box.height > 0 else { return Path() }
        let r = min(PhoneShellOverlayLayout.cornerRadius, box.height / 2)
        let t: CGFloat = 11
        let halfNeck = max(3, PhoneShellOverlayLayout.neckWidth / 2 * min(1, neck))
        let leftNeck = tab.midX - halfNeck
        let rightNeck = tab.midX + halfNeck
        var p = Path()
        p.move(to: CGPoint(x: tab.minX + t, y: tab.minY))
        p.addLine(to: CGPoint(x: tab.maxX - t, y: tab.minY))
        p.addQuadCurve(to: CGPoint(x: tab.maxX, y: tab.minY + t), control: CGPoint(x: tab.maxX, y: tab.minY))
        p.addLine(to: CGPoint(x: tab.maxX, y: tab.maxY - t))
        p.addQuadCurve(to: CGPoint(x: tab.maxX - t, y: tab.maxY), control: CGPoint(x: tab.maxX, y: tab.maxY))
        p.addLine(to: CGPoint(x: rightNeck + 3, y: tab.maxY))
        p.addQuadCurve(to: CGPoint(x: rightNeck, y: tab.maxY + 3), control: CGPoint(x: rightNeck, y: tab.maxY))
        p.addLine(to: CGPoint(x: rightNeck, y: box.minY - 3))
        p.addQuadCurve(to: CGPoint(x: rightNeck + 3, y: box.minY), control: CGPoint(x: rightNeck, y: box.minY))
        p.addLine(to: CGPoint(x: box.maxX - r, y: box.minY))
        p.addQuadCurve(to: CGPoint(x: box.maxX, y: box.minY + r), control: CGPoint(x: box.maxX, y: box.minY))
        p.addLine(to: CGPoint(x: box.maxX, y: box.maxY - r))
        p.addQuadCurve(to: CGPoint(x: box.maxX - r, y: box.maxY), control: CGPoint(x: box.maxX, y: box.maxY))
        p.addLine(to: CGPoint(x: box.minX + r, y: box.maxY))
        p.addQuadCurve(to: CGPoint(x: box.minX, y: box.maxY - r), control: CGPoint(x: box.minX, y: box.maxY))
        p.addLine(to: CGPoint(x: box.minX, y: box.minY + r))
        p.addQuadCurve(to: CGPoint(x: box.minX + r, y: box.minY), control: CGPoint(x: box.minX, y: box.minY))
        p.addLine(to: CGPoint(x: leftNeck - 3, y: box.minY))
        p.addQuadCurve(to: CGPoint(x: leftNeck, y: box.minY - 3), control: CGPoint(x: leftNeck, y: box.minY))
        p.addLine(to: CGPoint(x: leftNeck, y: tab.maxY + 3))
        p.addQuadCurve(to: CGPoint(x: leftNeck - 3, y: tab.maxY), control: CGPoint(x: leftNeck, y: tab.maxY))
        p.addLine(to: CGPoint(x: tab.minX + t, y: tab.maxY))
        p.addQuadCurve(to: CGPoint(x: tab.minX, y: tab.maxY - t), control: CGPoint(x: tab.minX, y: tab.maxY))
        p.addLine(to: CGPoint(x: tab.minX, y: tab.minY + t))
        p.addQuadCurve(to: CGPoint(x: tab.minX + t, y: tab.minY), control: CGPoint(x: tab.minX, y: tab.minY))
        p.closeSubpath()
        return switch edge {
        case .top: p
        case .bottom: p.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.height))
        case .leading: p.applying(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
        }
    }

    /// Where `frame` would be if its tab stood above the page.
    private func asFromTop(_ frame: CGRect, in rect: CGRect) -> CGRect {
        switch edge {
        case .top: frame
        case .bottom: CGRect(x: frame.minX, y: rect.height - frame.maxY, width: frame.width, height: frame.height)
        case .leading: CGRect(x: frame.minY, y: frame.minX, width: frame.height, height: frame.width)
        }
    }
}

/// Where an open page is on its way out from behind the bar its tab stands on,
/// or on its way straight from one tab to another.
struct PhoneShellDrawer: Equatable {
    /// A page shut away lies this far past the bar, so its shadow is hidden too.
    static let clearance: CGFloat = 6
    /// How far a page drifts as it takes the place of another.
    static let drift: CGFloat = 14

    let panel: CGRect
    /// The bar's edge that the page comes out from.
    let bar: CGFloat
    let edge: ShellEdge

    init(layout: ShellLayout, edge: ShellEdge) {
        panel = layout.panel
        self.edge = edge
        bar = switch edge {
        case .top: layout.well.minY
        case .bottom: layout.well.maxY
        case .leading: layout.rail?.maxX ?? layout.well.minX
        }
    }

    /// From its open place to its shut one, wholly behind the bar.
    var away: CGSize {
        switch edge {
        case .top: CGSize(width: 0, height: bar - panel.maxY - Self.clearance)
        case .bottom: CGSize(width: 0, height: bar - panel.minY + Self.clearance)
        case .leading: CGSize(width: bar - panel.maxX - Self.clearance, height: 0)
        }
    }

    /// `reveal` runs a little past 1 as the page settles.
    func offset(at reveal: CGFloat) -> CGSize {
        CGSize(width: away.width * (1 - reveal), height: away.height * (1 - reveal))
    }
}

/// Going straight from one tab to another. Each crossing adds one to `count`,
/// and is under way while the count drawn on screen still climbs to it.
struct PhoneShellCrossing: Equatable {
    var count: CGFloat = 0
    var from = CGRect.zero
    var fromEdge = ShellEdge.top
    /// The page being left, or nil if both tabs open the same one.
    var leaving: ShellDestination?
    /// Towards the pressed tab, along the bars or up and down the iPad's rail.
    var drift = CGSize.zero

    /// 0 as this crossing starts, 1 at rest. One pressed part-way through
    /// another waits at 0 for the count to pass it, so nothing blinks.
    func progress(at drawn: CGFloat) -> CGFloat { 1 - min(1, max(0, count - drawn)) }
}

/// The page's stone and its gold frame, whole at every moment, with the shadow
/// its leading edge throws on the wall. The slide is animated here and the neck
/// in the outline within: values animated together take one timing, and the frame
/// would run ahead of the page's words when a tab is pressed part-way.
private struct PhoneDrawerSurface: View, Animatable {
    var reveal: CGFloat
    let crossed: CGFloat
    let drawer: PhoneShellDrawer
    let source: CGRect
    let tabEdge: ShellEdge
    let crossing: PhoneShellCrossing
    let opacity: Double

    nonisolated var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        let offset = drawer.offset(at: reveal)
        let box = drawer.panel.offsetBy(dx: offset.width, dy: offset.height)
        let shut = min(1, max(0, 1 - reveal))
        ZStack(alignment: .topLeading) {
            shadow(of: box).opacity(min(1, shut * 5))
            PhoneDrawerOutline(crossed: crossed, box: box, shut: shut, slideEdge: drawer.edge, source: source,
                               tabEdge: tabEdge, crossing: crossing, opacity: opacity)
        }
    }

    private func shadow(of box: CGRect) -> some View {
        let depth: CGFloat = 26, colours = [Color.black.opacity(0.6), .clear]
        let (frame, start, end): (CGRect, UnitPoint, UnitPoint) = switch drawer.edge {
        case .top: (CGRect(x: box.minX, y: box.maxY, width: box.width, height: depth), .top, .bottom)
        case .bottom: (CGRect(x: box.minX, y: box.minY - depth, width: box.width, height: depth), .bottom, .top)
        case .leading: (CGRect(x: box.maxX, y: box.minY, width: depth, height: box.height), .leading, .trailing)
        }
        return LinearGradient(colors: colours, startPoint: start, endPoint: end)
            .frame(width: max(0, frame.width), height: max(0, frame.height))
            .position(x: frame.midX, y: frame.midY)
    }
}

/// The stone and its gold line, with the neck that joins them to the open tab.
private struct PhoneDrawerOutline: View, Animatable {
    /// A page this near its place is close enough to its bar for a neck to join them.
    private static let arrived: CGFloat = 0.02

    var crossed: CGFloat
    let box: CGRect
    let shut: CGFloat
    let slideEdge: ShellEdge
    let source: CGRect
    let tabEdge: ShellEdge
    let crossing: PhoneShellCrossing
    let opacity: Double

    nonisolated var animatableData: CGFloat {
        get { crossed }
        set { crossed = newValue }
    }

    var body: some View {
        // Moving drawers darken to at least 90% opacity. Opaque stone stays opaque.
        let fillOpacity = opacity + max(0, 0.9 - opacity) * min(1, shut * 2.5)
        ZStack(alignment: .topLeading) {
            outline
                .fill(Color(red: 0.094, green: 0.125, blue: 0.098).opacity(fillOpacity))
            outline
                .stroke(PhoneShellOverlayLayout.outlineColour, lineWidth: 1.5)
        }
    }

    private var outline: PhoneConnectedPanelShape {
        let progress = crossing.progress(at: crossed)
        if slideEdge != tabEdge, shut >= Self.arrived {
            // Still coming from the other bar. A neck to the pressed tab would be a
            // long line across the wall, so the page keeps one hidden behind that bar.
            let hidden = CGRect(x: box.midX - 20, y: slideEdge == .top ? box.minY - 40 : box.maxY, width: 40, height: 40)
            return PhoneConnectedPanelShape(source: hidden, panel: box, edge: slideEdge, neck: 0)
        }
        let grown = slideEdge == tabEdge ? 1 : 1 - shut / Self.arrived
        let slides = crossing.fromEdge == tabEdge
        return PhoneConnectedPanelShape(source: slides ? between(crossing.from, source, progress) : source,
                                        panel: box, edge: tabEdge, neck: (slides ? 1 : progress) * grown)
    }

    private func between(_ old: CGRect, _ new: CGRect, _ progress: CGFloat) -> CGRect {
        guard progress < 1, !old.isEmpty else { return new }
        return CGRect(x: old.minX + (new.minX - old.minX) * progress, y: old.minY + (new.minY - old.minY) * progress,
                      width: old.width + (new.width - old.width) * progress, height: old.height + (new.height - old.height) * progress)
    }
}

/// Carries the page's words with its stone. It moves only what is drawn:
/// a page that measured itself on the way would lay itself out at every frame.
private struct PhoneDrawerSlide: GeometryEffect {
    var reveal: CGFloat
    let away: CGSize

    var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: away.width * (1 - reveal), y: away.height * (1 - reveal)))
    }
}

/// One page of those kept behind the open tab: the one in front, the one it
/// has just taken the place of, or one out of sight.
struct PhonePageTurn: ViewModifier, Animatable {
    private var crossed: CGFloat
    private let crossing: PhoneShellCrossing
    private let isInFront: Bool
    private let isLeaving: Bool

    init(page: ShellDestination, displayed: ShellDestination?, crossing: PhoneShellCrossing) {
        crossed = crossing.count
        self.crossing = crossing
        isInFront = page == displayed
        isLeaving = !isInFront && page == crossing.leaving
    }

    nonisolated var animatableData: CGFloat {
        get { crossed }
        set { crossed = newValue }
    }

    func body(content: Content) -> some View {
        let progress = crossing.leaving == nil ? 1 : crossing.progress(at: crossed)
        // The old page has gone by a little before half-way, as the new one comes up.
        let opacity = isInFront ? (progress - 0.3) / 0.7 : isLeaving ? 1 - progress / 0.45 : 0
        let left = isInFront ? 1 - progress : isLeaving ? -progress : 0
        content
            .opacity(min(1, max(0, opacity)))
            .transformEffect(CGAffineTransform(translationX: crossing.drift.width * left, y: crossing.drift.height * left))
            // Each frame is worked out here. Animated again, the fade would trail
            // the motion: the new page would flash up whole, and only then dim.
            .animation(nil, value: crossing)
    }
}

/// The title changes with its page.
private struct PhoneTitleTurn: ViewModifier, Animatable {
    var crossed: CGFloat
    let crossing: PhoneShellCrossing

    nonisolated var animatableData: CGFloat {
        get { crossed }
        set { crossed = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(crossing.leaving == nil ? 1 : crossing.progress(at: crossed))
            .animation(nil, value: crossing)
    }
}

/// What stands at the head of a page when it is not the page's own name.
struct PhoneShellTitle {
    let text: String
    /// A workout's title has the time it has gone on beside it.
    var clockFrom: Date?
    /// Or words of its own, once the time stands still.
    var note: String?
    var size: CGFloat?
    var colour = IronroadStyle.figure
    /// Or a title of the page's own, as a routine's is, whose name is typed there.
    var field: AnyView?
    /// The page has a first line of its own, and starts where this one would.
    var isLeftOut = false
}

/// The words of a page's title. A page's own name is short. A routine's may not
/// be, and is never cut: it takes a second line, and then smaller letters.
private struct PhoneShellTitleWords: View {
    let title: PhoneShellTitle?
    let name: String
    let layout: ShellLayout

    /// Drawn anew at each size, because a scale factor would leave the commas large.
    private static let sizes: [CGFloat] = [1, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4]

    var body: some View {
        if let title {
            ViewThatFits(in: .vertical) {
                ForEach(Self.sizes, id: \.self) { scale in
                    IronroadStyle.wordsText(title.text, size: ((title.size ?? layout.titleSize) * scale).rounded())
                        .lineLimit(scale == Self.sizes.last ? 3 : nil)
                }
            }
            .foregroundStyle(title.colour)
        } else {
            Text(name)
                .font(IronroadStyle.gameFont(size: layout.titleSize))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(layout.style == .phone ? 1 : 0.7)
        }
    }
}

struct PhoneShellOverlay<Content: View, Accessory: View, Trailing: View>: View {
    let destination: ShellDestination?
    let tabFrames: [ShellDestination: CGRect]
    let layout: ShellLayout
    /// The page's title, or nil for its own name in capitals.
    let title: (ShellDestination) -> PhoneShellTitle?
    /// Off for a page with a foot of its own, where nothing runs on under it.
    let footFades: Bool
    /// The page a tab opens. Two of the iPad's tabs share one.
    let page: (ShellDestination) -> ShellDestination
    let onDismiss: () -> Void
    let didDismiss: (ShellDestination) -> Void
    /// What a wide page keeps beside its title, such as the Log's three-way switch.
    @ViewBuilder let accessory: (ShellDestination) -> Accessory
    /// What stands at the far end of the title's line, at any width.
    @ViewBuilder let trailing: (ShellDestination) -> Trailing
    /// Each page kept here wears a `PhonePageTurn`.
    @ViewBuilder let content: (ShellDestination?, PhoneShellCrossing) -> Content

    @State private var displayed: ShellDestination?
    @State private var reveal: CGFloat = 0
    @State private var transitionID = 0
    @State private var crossing = PhoneShellCrossing()
    /// The bar the page slides from. A tab on the other bar, pressed while a
    /// page is shutting, must not throw it across the screen.
    @State private var slideEdge = ShellEdge.top

    private var wellFrame: CGRect { layout.well }
    private var panelFrame: CGRect { layout.panel }
    private var surfaceOpacity: Double {
        // Keep the map traveller and the camp's gold rule out of the portraits,
        // skill tiles and equipment captions, right to the edge of the drawer.
        if displayed == .friends || displayed == .skills { return 1 }
        return layout.style == .pad ? PhoneShellOverlayLayout.padSurfaceOpacity : PhoneShellOverlayLayout.surfaceOpacity
    }
    private var source: CGRect { displayed.flatMap { tabFrames[$0] } ?? .zero }
    private var drawer: PhoneShellDrawer {
        PhoneShellDrawer(layout: layout, edge: slideEdge)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Consume world touches for the whole lifetime of the animation.
            Color.clear
                .frame(width: wellFrame.width, height: wellFrame.height)
                .contentShape(Rectangle())
                .onTapGesture { }
                .position(x: wellFrame.midX, y: wellFrame.midY)
                .allowsHitTesting(displayed != nil)

            ZStack(alignment: .topLeading) {
                if let displayed {
                    PhoneDrawerSurface(reveal: reveal, crossed: crossing.count, drawer: drawer, source: source,
                                       tabEdge: layout.sourceEdge(for: displayed), crossing: crossing, opacity: surfaceOpacity)
                        .allowsHitTesting(false)
                }

                // TRAIN is full from its title to the figures, so its boards draw it nearer the title.
                // On an iPhone the title is the first line of its list, as the list has its own for a day of the week.
                let isTrain = displayed == .train, isTrainOnPhone = isTrain && layout.style == .phone
                let isLeftOut = displayed.flatMap(title)?.isLeftOut == true
                VStack(spacing: isLeftOut ? 0 : isTrainOnPhone ? layout.chooserGap : isTrain ? 4 : 8) {
                    HStack {
                        let custom = displayed.flatMap(title)
                        let words = PhoneShellTitleWords(title: custom, name: displayed?.title.uppercased() ?? "", layout: layout)
                        if let field = custom?.field {
                            field.layoutPriority(1)
                        } else if let custom, custom.clockFrom != nil || custom.note != nil {
                            let clock = Group {
                                if let note = custom.note {
                                    IronroadStyle.wordsText(note, size: 26)
                                } else if let clockFrom = custom.clockFrom {
                                    WorkoutClock(startedAt: clockFrom)
                                }
                            }
                            .foregroundStyle(IronroadStyle.muted).fixedSize()
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 14) {
                                    words.fixedSize()
                                    clock.font(IronroadStyle.gameFont(size: 26))
                                }
                                // Beside a long name the clock would take the room the name needs.
                                VStack(alignment: .leading, spacing: 0) {
                                    words
                                    clock.font(IronroadStyle.gameFont(size: 17))
                                }
                            }
                            .layoutPriority(1)
                        } else {
                            words.layoutPriority(1)
                        }
                        if layout.titleHoldsSwitch, let displayed {
                            accessory(displayed).padding(.leading, 14)
                        }
                        Spacer(minLength: 8)
                        if let displayed { trailing(displayed) }
                    }
                    .padding(.trailing, layout.titleTrailingInset(on: displayed))
                    .frame(height: isLeftOut ? 0 : isTrainOnPhone ? layout.chooserLine : layout.titleHeight)
                    .modifier(PhoneTitleTurn(crossed: crossing.count, crossing: crossing))
                    content(displayed, crossing)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .environment(\.isPhoneShellOverlay, true)
                        .environment(\.shellOpenDestination, destination)
                        .contentMargins(.bottom, displayed == .bag ? 0 : layout.pageBottomMargin,
                                        for: .scrollContent)
                        .mask {
                            if displayed == .bag { Rectangle() }
                            else { PhonePanelViewportFade() }
                        }
                        .environment(\.shellPageFades, footFades)
                        // On a wide iPad its boards start the page's rows a little left of the title.
                        .padding(.leading, isTrain ? min(0, ShellLayout.padTrainInset - layout.contentPadding) : 0)
                }
                .padding(.top, layout.titleTopPadding)
                .padding([.horizontal, .bottom], layout.contentPadding)
                .frame(width: max(0, panelFrame.width), height: max(0, panelFrame.height))
                .clipped()
                .contentShape(Rectangle())
                .containerIdentifier(displayed == nil ? "phone.shell.overlay.hidden" : "phone.shell.overlay")
                .modifier(PhoneDrawerSlide(reveal: reveal, away: drawer.away).ignoredByLayout())
                .position(x: panelFrame.midX, y: panelFrame.midY)
            }
            .opacity(displayed == nil ? 0 : 1)
            .allowsHitTesting(destination != nil)
        }
        .onChange(of: destination, initial: true) { _, new in
            transitionID += 1
            let run = transitionID
            if let new {
                let old = displayed
                if old == nil { slideEdge = layout.sourceEdge(for: new) }
                displayed = new
                withAnimation(layout.style == .pad ? PhoneShellOverlayLayout.padOpening : PhoneShellOverlayLayout.opening) { reveal = 1 }
                if let old, old != new { cross(from: old, to: new) }
            } else if let closing = displayed {
                slideEdge = layout.sourceEdge(for: closing)
                withAnimation(PhoneShellOverlayLayout.shutting, completionCriteria: .removed) {
                    reveal = 0
                } completion: {
                    // A rapid second tap can reverse this close; its old
                    // completion must never hide the newly opened panel.
                    guard run == transitionID, destination == nil else { return }
                    displayed = nil
                    didDismiss(closing)
                }
            }
        }
    }

    /// The frame stays where it is: only its neck moves, and the page in it changes.
    private func cross(from old: ShellDestination, to new: ShellDestination) {
        guard let from = tabFrames[old], let to = tabFrames[new] else { return }
        crossing.from = from
        crossing.fromEdge = layout.sourceEdge(for: old)
        // Inventory and Equipment are one page on iPad, which must not blink.
        crossing.leaving = page(old) == page(new) ? nil : page(old)
        let drift = PhoneShellDrawer.drift
        crossing.drift = layout.style == .pad
            ? CGSize(width: 0, height: to.midY < from.midY ? -drift : drift)
            : CGSize(width: to.midX < from.midX ? -drift : drift, height: 0)
        withAnimation(PhoneShellOverlayLayout.crossing) { crossing.count += 1 }
    }
}
