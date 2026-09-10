import SwiftUI

/// One set of dimensions for the rails, attached chrome, and reveal timing.
enum PhoneShellOverlayLayout {
    static let sideRailWidth: CGFloat = 4
    static let topRailHeight: CGFloat = 79
    static let bottomRailHeight: CGFloat = 85
    static let panelInset: CGFloat = 4
    static let verticalInset: CGFloat = 8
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
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 19, weight: .medium))
                                .frame(width: 44, height: 44)
                                .background(IronroadStyle.frame, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(IronroadStyle.muted.opacity(0.6)))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityLabel("Close \(displayed?.title ?? "panel")")
                        .accessibilityIdentifier("phone.shell.close")
                        .keyboardShortcut(.cancelAction)
                    }
                    .frame(height: 44)
                    content(displayed)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .environment(\.isPhoneShellOverlay, true)
                }
                .padding(12)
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
