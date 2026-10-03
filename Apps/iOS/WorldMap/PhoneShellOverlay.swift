import SwiftUI

/// One set of dimensions for the rails, attached chrome, and reveal timing.
enum PhoneShellOverlayLayout {
    static let sideRailWidth: CGFloat = 4
    static let topRailHeight: CGFloat = 79
    static let bottomRailHeight: CGFloat = 85
    static let panelInset: CGFloat = 4
    static let verticalInset: CGFloat = 8
    static let contentPadding: CGFloat = 12
    static let cornerRadius: CGFloat = 14
    static let neckWidth: CGFloat = 36
    static let surfaceOpacity = 0.68
    static let presentationAnimationDuration = 0.45
    static let reducedMotionDuration = 0.20

    static func wellFrame(in size: CGSize, inFight: Bool) -> CGRect {
        let top = inFight ? 0 : topRailHeight
        return CGRect(
            x: sideRailWidth, y: top, width: max(0, size.width - 2 * sideRailWidth),
            height: max(0, size.height - top - bottomRailHeight)
        )
    }
}

/// The shell's one chrome contract (audit root R5). Every destination reads
/// what the resource capsule shows, and the room it takes, from this value;
/// no destination decides its own capsule.
struct ShellChrome: Equatable {
    /// The capsule's facts, in display order.
    enum Fact: String, CaseIterable, Sendable {
        case hitpoints, powerLevel, energy, kinetics
    }

    enum Capsule: Equatable {
        case hidden
        /// Nothing is connected, so no fact can be true yet: one plain label
        /// in place of a row of dashes.
        case notConnected
        case facts([Fact])
    }

    static let capsuleHeight: CGFloat = 52
    static let notConnectedLabel = "NOT CONNECTED YET"
    /// A connected fact the server has not answered yet (13 Sep design).
    static let unreadValue = "—"

    /// Ollie's standing rulings of 13 September 2026, the only places the
    /// capsule differs (`docs/product/2026-09-13-fitness-wiki.md`): Skills has
    /// no capsule, so its grid takes that room, and Equipment never shows
    /// Power level. Any further exception needs his ruling, not a local rule.
    static let omittedFacts: [ShellDestination: Set<Fact>] = [
        .skills: Set(Fact.allCases),
        .wornEquipment: [.powerLevel],
    ]

    let capsule: Capsule

    init(destination: ShellDestination?, inFight: Bool, isConnected: Bool) {
        let facts = Self.facts(for: destination)
        if inFight || facts.isEmpty {
            capsule = .hidden
        } else if !isConnected {
            capsule = .notConnected
        } else {
            capsule = .facts(facts)
        }
    }

    /// Height the panel gives up so the capsule never overlaps its content.
    var reservedHeight: CGFloat { capsule == .hidden ? 0 : Self.capsuleHeight }

    /// The panel's viewport fades out over its last few points instead of
    /// cutting a heading in half: stepped bands, not a smooth ramp, to match
    /// the pixel frame.
    static let fadeBandHeight: CGFloat = 4
    static let fadeBandOpacities: [Double] = [0.8, 0.55, 0.3, 0.1]
    static var fadeHeight: CGFloat { fadeBandHeight * CGFloat(fadeBandOpacities.count) }

    /// How far the panel's viewport fades at its bottom edge. The fight's Bag
    /// is a single horizontal strip with nothing below to fade into.
    static func viewportFade(for destination: ShellDestination?) -> CGFloat {
        destination == .bag ? 0 : fadeHeight
    }

    static func facts(for destination: ShellDestination?) -> [Fact] {
        let omitted = destination.flatMap { omittedFacts[$0] } ?? []
        return Fact.allCases.filter { !omitted.contains($0) }
    }

    /// The text one connected fact shows. `nil` inputs are facts the server
    /// has not answered yet.
    static func reading(_ fact: Fact, hitPoints: Int?, powerLevel: Int,
                        energyBalance: Int?, kinetics: Int64?) -> String {
        switch fact {
        case .hitpoints: hitPoints.map(String.init) ?? unreadValue
        case .powerLevel: String(powerLevel)
        case .energy: energyBalance.map(String.init) ?? unreadValue
        case .kinetics: kinetics.map(InventoryQuantity.text) ?? unreadValue
        }
    }
}

/// The mask for `ShellChrome`'s viewport fade. Scroll content gets the same
/// bottom margin, so a screen's final row can always scroll clear of it.
struct PhonePanelViewportFade: View {
    var body: some View {
        VStack(spacing: 0) {
            Color.black
            ForEach(ShellChrome.fadeBandOpacities.indices, id: \.self) { index in
                Color.black.opacity(ShellChrome.fadeBandOpacities[index])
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(red: 0.16, green: 0.18, blue: 0.145)
                        .opacity(reduceTransparency ? 1 : 0.30))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(IronroadStyle.muted.opacity(0.5), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

/// The outline is continuous through the clicked tab and its broad neck.
/// Mirroring the path produces precisely the same shape for the lower rail.
struct PhoneConnectedPanelShape: Shape {
    var source: CGRect
    var panel: CGRect
    var fromTop: Bool

    func path(in rect: CGRect) -> Path {
        let tab = fromTop ? source : CGRect(
            x: source.minX, y: rect.height - source.maxY,
            width: source.width, height: source.height
        )
        let box = fromTop ? panel : CGRect(
            x: panel.minX, y: rect.height - panel.maxY,
            width: panel.width, height: panel.height
        )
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
        return fromTop ? p : p.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.height))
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

struct PhoneShellOverlay<Content: View>: View {
    let destination: ShellDestination?
    let tabFrames: [ShellDestination: CGRect]
    let wellFrame: CGRect
    let onDismiss: () -> Void
    let didDismiss: (ShellDestination) -> Void
    /// The keyboard's top edge in the shell's coordinates, or `nil` while it
    /// is down. The shell ignores the keyboard so the rails and the panel
    /// keep their frames; only the panel's content makes room for it.
    let keyboardTop: CGFloat?
    @ViewBuilder let content: (ShellDestination?) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var displayed: ShellDestination?
    @State private var reveal: CGFloat = 0
    @State private var transitionID = 0

    private var panelFrame: CGRect {
        wellFrame.insetBy(dx: PhoneShellOverlayLayout.panelInset, dy: PhoneShellOverlayLayout.verticalInset)
    }
    private var source: CGRect { displayed.flatMap { tabFrames[$0] } ?? .zero }
    /// How much of the content area the keyboard covers. The content's
    /// scroll views take it as a bottom inset, so the focused field can sit
    /// above the keyboard instead of the whole panel being squashed.
    private var keyboardOverlap: CGFloat {
        guard let keyboardTop else { return 0 }
        return max(0, panelFrame.maxY - PhoneShellOverlayLayout.contentPadding - keyboardTop)
    }
    private var viewportFade: CGFloat { ShellChrome.viewportFade(for: displayed) }
    private var animation: Animation {
        reduceMotion
            ? .easeInOut(duration: PhoneShellOverlayLayout.reducedMotionDuration)
            : .timingCurve(0.4, 0, 0.2, 1, duration: PhoneShellOverlayLayout.presentationAnimationDuration)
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
                .accessibilityHidden(true)

            ZStack(alignment: .topLeading) {
                if let displayed {
                    PhoneConnectedPanelShape(source: source, panel: panelFrame, fromTop: displayed.opensFromTop)
                        .fill(Color(red: 0.094, green: 0.125, blue: 0.098)
                            .opacity(reduceTransparency ? 1 : PhoneShellOverlayLayout.surfaceOpacity))
                        .overlay {
                            PhoneConnectedPanelShape(source: source, panel: panelFrame, fromTop: displayed.opensFromTop)
                                .stroke(Color(red: 0.77, green: 0.68, blue: 0.41), lineWidth: 1.5)
                        }
                        .allowsHitTesting(false)
                }

                VStack(spacing: 8) {
                    HStack {
                        Text(displayed?.title.uppercased() ?? "")
                            .font(IronroadStyle.gameFont(size: 23))
                            .foregroundStyle(IronroadStyle.figure)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)

                    }
                    .frame(height: 44)
                    content(displayed)
                        .safeAreaPadding(.bottom, keyboardOverlap)
                        .contentMargins(.bottom, viewportFade, for: .scrollContent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .mask {
                            if viewportFade > 0 { PhonePanelViewportFade() } else { Color.black }
                        }
                        .environment(\.isPhoneShellOverlay, true)
                }
                .padding(PhoneShellOverlayLayout.contentPadding)
                .frame(width: max(0, panelFrame.width), height: max(0, panelFrame.height))
                .clipped()
                .contentShape(Rectangle())
                .position(x: panelFrame.midX, y: panelFrame.midY)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(displayed == nil ? "phone.shell.overlay.hidden" : "phone.shell.overlay")
                .accessibilityAction(.escape, onDismiss)
            }
            .mask(PhonePanelReveal(progress: reduceMotion ? 1 : reveal, source: source, panel: panelFrame))
            .opacity(displayed == nil ? 0 : reduceMotion ? Double(reveal) : 1)
            .allowsHitTesting(destination != nil)
            .accessibilityHidden(destination == nil)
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
