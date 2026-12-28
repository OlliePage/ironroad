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
    static let presentationAnimationDuration = 0.45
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

    func path(in rect: CGRect) -> Path {
        let tab = asFromTop(source, in: rect), box = asFromTop(panel, in: rect)
        guard tab.width > 0, box.width > 0, box.height > 0 else { return Path() }
        let r = min(PhoneShellOverlayLayout.cornerRadius, box.height / 2)
        let t: CGFloat = 11
        let leftNeck = tab.midX - PhoneShellOverlayLayout.neckWidth / 2
        let rightNeck = tab.midX + PhoneShellOverlayLayout.neckWidth / 2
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

/// Reveal the surface from the source rectangle without scaling its contents.
private struct PhonePanelReveal: Shape {
    var progress: CGFloat
    let source: CGRect
    let panel: CGRect
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let full = source.union(panel).insetBy(dx: -2, dy: -2)
        let p = min(1, max(0, progress))
        return Path(CGRect(
            x: source.minX + (full.minX - source.minX) * p,
            y: source.minY + (full.minY - source.minY) * p,
            width: source.width + (full.width - source.width) * p,
            height: source.height + (full.height - source.height) * p
        ))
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
    let onDismiss: () -> Void
    let didDismiss: (ShellDestination) -> Void
    /// What a wide page keeps beside its title, such as the Log's three-way switch.
    @ViewBuilder let accessory: (ShellDestination) -> Accessory
    /// What stands at the far end of the title's line, at any width.
    @ViewBuilder let trailing: (ShellDestination) -> Trailing
    @ViewBuilder let content: (ShellDestination?) -> Content

    @State private var displayed: ShellDestination?
    @State private var reveal: CGFloat = 0
    @State private var transitionID = 0

    private var wellFrame: CGRect { layout.well }
    private var panelFrame: CGRect { layout.panel }
    private var surfaceOpacity: Double {
        layout.style == .pad ? PhoneShellOverlayLayout.padSurfaceOpacity : PhoneShellOverlayLayout.surfaceOpacity
    }
    private var source: CGRect { displayed.flatMap { tabFrames[$0] } ?? .zero }
    private var animation: Animation {
        .timingCurve(0.4, 0, 0.2, 1, duration: PhoneShellOverlayLayout.presentationAnimationDuration)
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
                    let outline = PhoneConnectedPanelShape(source: source, panel: panelFrame,
                                                           edge: layout.sourceEdge(for: displayed))
                    outline
                        .fill(Color(red: 0.094, green: 0.125, blue: 0.098).opacity(surfaceOpacity))
                        .overlay {
                            outline
                                .stroke(PhoneShellOverlayLayout.outlineColour, lineWidth: 1.5)
                        }
                        .allowsHitTesting(false)
                }

                // TRAIN is full from its title to the figures, so its boards draw it nearer the title,
                // and on an iPhone the title nearer the frame.
                let isTrain = displayed == .train, isTrainOnPhone = isTrain && layout.style == .phone
                VStack(spacing: isTrainOnPhone ? 9 : isTrain ? 4 : 8) {
                    HStack {
                        let custom = displayed.flatMap(title)
                        let words = PhoneShellTitleWords(title: custom, name: displayed?.title.uppercased() ?? "", layout: layout)
                        if let custom, custom.clockFrom != nil || custom.note != nil {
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
                    .frame(height: isTrainOnPhone ? 36 : layout.titleHeight)
                    content(displayed)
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
                .position(x: panelFrame.midX, y: panelFrame.midY)
            }
            .mask(PhonePanelReveal(progress: reveal, source: source, panel: panelFrame))
            .opacity(displayed == nil ? 0 : 1)
            .allowsHitTesting(destination != nil)
        }
        .onChange(of: destination, initial: true) { _, new in
            transitionID += 1
            let run = transitionID
            if let new {
                displayed = new
                withAnimation(animation) { reveal = 1 }
            } else if let closing = displayed {
                withAnimation(animation, completionCriteria: .removed) {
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
}
