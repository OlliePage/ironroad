import SwiftUI

/// Tunable geometry, opacity, and timing for the phone shell overlay.
///
/// This lives outside the generic view because Swift does not permit stored
/// type properties on a generic type. Keeping the values here also gives the
/// root shell one source of truth for the map area hidden by an overlay.
enum PhoneShellOverlayLayout {
    static let mapStripHeight: CGFloat = 132
    static let dismissDragFraction: CGFloat = 1.0 / 3.0

    static let standardSurfaceOpacity = 0.97
    static let reducedTransparencySurfaceOpacity = 1.0
    static let standardScrimOpacity = 0.5
    static let reducedTransparencyScrimOpacity = 0.75
    static let presentedOpacity = 1.0
    static let hiddenOpacity = 0.0

    static let handleWidth: CGFloat = 44
    static let handleHeight: CGFloat = 5
    static let handleVerticalPadding: CGFloat = 8
    static let handleOpacity = 0.6

    static let bevelHeight: CGFloat = 2
    static let bevelOpacity = 0.82
    static let presentationAnimationDuration = 0.28

    static let panelContentSpacing: CGFloat = 0
    static let restingOffset: CGFloat = 0
    static let fullyObscuredBottomFraction = 1.0
    static let unobscuredBottomFraction = 0.0

    static func topInset(
        for coverage: ShellOverlayPresentation.Coverage
    ) -> CGFloat {
        coverage == .full ? restingOffset : mapStripHeight
    }

    static func panelHeight(
        viewportHeight: CGFloat,
        coverage: ShellOverlayPresentation.Coverage
    ) -> CGFloat {
        guard viewportHeight.isFinite, viewportHeight > restingOffset else {
            return restingOffset
        }
        return max(restingOffset, viewportHeight - topInset(for: coverage))
    }

    static func dismissDragThreshold(panelHeight: CGFloat) -> CGFloat {
        max(restingOffset, panelHeight) * dismissDragFraction
    }

    /// Fraction of the viewport hidden behind an overlay.
    ///
    /// The caller supplies zero when no overlay is open. A partial overlay
    /// leaves `mapStripHeight / viewportHeight` visible and obscures the rest;
    /// full coverage always obscures the complete viewport. Invalid viewport
    /// heights safely report no partial obstruction rather than producing a
    /// non-finite camera input.
    static func obscuredBottomFraction(
        for coverage: ShellOverlayPresentation.Coverage,
        viewportHeight: CGFloat
    ) -> Double {
        guard coverage != .full else {
            return fullyObscuredBottomFraction
        }
        guard viewportHeight.isFinite, viewportHeight > restingOffset else {
            return unobscuredBottomFraction
        }

        let visibleMapFraction = min(
            fullyObscuredBottomFraction,
            max(
                unobscuredBottomFraction,
                Double(mapStripHeight / viewportHeight)
            )
        )
        return fullyObscuredBottomFraction - visibleMapFraction
    }
}

/// A destination drawn over the persistent map.
///
/// At its first level the overlay deliberately stops short of the top of the
/// well, leaving a strip of live map above it. Pushed deeper, the overlay takes
/// the whole well and the map is genuinely hidden. Retained destinations can
/// remain mounted while `isPresented` hides them, preserving their view state.
struct PhoneShellOverlay<Content: View>: View {
    let coverage: ShellOverlayPresentation.Coverage
    let isPresented: Bool
    let onDismiss: () -> Void
    private let content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = PhoneShellOverlayLayout.restingOffset

    init(
        coverage: ShellOverlayPresentation.Coverage,
        isPresented: Bool = true,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.coverage = coverage
        self.isPresented = isPresented
        self.onDismiss = onDismiss
        self.content = content
    }

    /// A busy pixel-art map behind translucent chrome is a contrast hazard, so
    /// the surface is opaque whenever reduced transparency is enabled and
    /// heavily scrimmed even when it is not.
    private var surface: Color {
        IronroadStyle.background.opacity(
            reduceTransparency
                ? PhoneShellOverlayLayout.reducedTransparencySurfaceOpacity
                : PhoneShellOverlayLayout.standardSurfaceOpacity
        )
    }

    private var scrimOpacity: Double {
        reduceTransparency
            ? PhoneShellOverlayLayout.reducedTransparencyScrimOpacity
            : PhoneShellOverlayLayout.standardScrimOpacity
    }

    private var presentationAnimation: Animation? {
        reduceMotion
            ? nil
            : .easeInOut(
                duration: PhoneShellOverlayLayout.presentationAnimationDuration
            )
    }

    private var insertionTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .move(edge: .bottom).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { proxy in
            let panelHeight = PhoneShellOverlayLayout.panelHeight(
                viewportHeight: proxy.size.height,
                coverage: coverage
            )

            ZStack(alignment: .bottom) {
                if coverage == .partial {
                    Rectangle()
                        .fill(Color.black.opacity(scrimOpacity))
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onDismiss)
                        .accessibilityHidden(true)
                }

                panel(panelHeight: panelHeight)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .opacity(
            isPresented
                ? PhoneShellOverlayLayout.presentedOpacity
                : PhoneShellOverlayLayout.hiddenOpacity
        )
        .allowsHitTesting(isPresented)
        .accessibilityHidden(!isPresented)
        .animation(presentationAnimation, value: isPresented)
        .transition(insertionTransition)
    }

    private func panel(panelHeight: CGFloat) -> some View {
        VStack(spacing: PhoneShellOverlayLayout.panelContentSpacing) {
            if coverage == .partial {
                grabHandle
            }
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity)
        .frame(height: panelHeight, alignment: .top)
        .background(surface)
        .overlay(alignment: .top) {
            if coverage == .partial {
                Rectangle()
                    .fill(
                        IronroadStyle.skillBevel.opacity(
                            PhoneShellOverlayLayout.bevelOpacity
                        )
                    )
                    .frame(height: PhoneShellOverlayLayout.bevelHeight)
            }
        }
        .offset(y: panelOffset(panelHeight: panelHeight))
        .gesture(dismissDrag(panelHeight: panelHeight))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            isPresented ? "phone.shell.overlay" : "phone.shell.overlay.hidden"
        )
        .accessibilityAction(named: "Return to map", onDismiss)
    }

    private var grabHandle: some View {
        Capsule()
            .fill(
                IronroadStyle.muted.opacity(
                    PhoneShellOverlayLayout.handleOpacity
                )
            )
            .frame(
                width: PhoneShellOverlayLayout.handleWidth,
                height: PhoneShellOverlayLayout.handleHeight
            )
            .padding(
                .vertical,
                PhoneShellOverlayLayout.handleVerticalPadding
            )
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }

    private func panelOffset(panelHeight: CGFloat) -> CGFloat {
        let presentationOffset = isPresented || reduceMotion
            ? PhoneShellOverlayLayout.restingOffset
            : panelHeight
        return max(PhoneShellOverlayLayout.restingOffset, dragOffset)
            + presentationOffset
    }

    private func dismissDrag(panelHeight: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard value.translation.height
                        > PhoneShellOverlayLayout.restingOffset
                else {
                    return
                }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                let shouldDismiss = value.translation.height
                    > PhoneShellOverlayLayout.dismissDragThreshold(
                        panelHeight: panelHeight
                    )

                withAnimation(presentationAnimation) {
                    dragOffset = PhoneShellOverlayLayout.restingOffset
                }
                if shouldDismiss {
                    onDismiss()
                }
            }
    }
}
