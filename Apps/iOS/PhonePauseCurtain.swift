import Foundation
import SwiftUI

/// Presentation only. The owner changes `animationID` after a confirmed user
/// mutation; refreshes, cached state and expiry must not create a new token.
/// Keep this view mounted so a confirmed Resume can finish opening the panels.
struct PhonePauseCurtain: View {
    let isClosed: Bool
    let animationID: UUID?
    let allowsMotion: Bool
    let title: String
    let pauseDescription: String
    let isSaving: Bool
    let errorMessage: String?
    let onResume: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var lastAnimationID: UUID?
    @State private var isRendered: Bool
    @State private var leadingProgress: CGFloat
    @State private var trailingProgress: CGFloat
    @State private var tagOpacity: Double

    init(
        isClosed: Bool,
        animationID: UUID? = nil,
        allowsMotion: Bool = true,
        title: String = "Your place is kept",
        pauseDescription: String,
        isSaving: Bool = false,
        errorMessage: String? = nil,
        onResume: @escaping () -> Void
    ) {
        self.isClosed = isClosed
        self.animationID = animationID
        self.allowsMotion = allowsMotion
        self.title = title
        self.pauseDescription = pauseDescription
        self.isSaving = isSaving
        self.errorMessage = errorMessage
        self.onResume = onResume
        _lastAnimationID = State(initialValue: animationID)
        _isRendered = State(initialValue: isClosed)
        _leadingProgress = State(initialValue: isClosed ? 0 : 1)
        _trailingProgress = State(initialValue: isClosed ? 0 : 1)
        _tagOpacity = State(initialValue: isClosed ? 1 : 0)
    }

    private struct TransitionRequest: Equatable {
        let isClosed: Bool
        let animationID: UUID?
        let motionAllowed: Bool
    }

    private var request: TransitionRequest {
        .init(isClosed: isClosed, animationID: animationID,
              motionAllowed: allowsMotion && !reduceMotion && !lowPower && scenePhase == .active)
    }

    var body: some View {
        // Keep a stable task host even when there are no rendered panels.
        ZStack {
            if isRendered {
                GeometryReader { geometry in
                    ZStack {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { /* Block taps on the covered world. */ }
                            .accessibilityHidden(true)
                        HStack(spacing: 1.5) {
                            VelvetPanel(progress: leadingProgress, selvedgeVariation: 1)
                            VelvetPanel(progress: trailingProgress, selvedgeVariation: 0.72)
                                .scaleEffect(x: -1, y: 1)
                        }
                        .accessibilityHidden(true)

                        ScrollView(.vertical) {
                            pauseTag
                                .frame(maxWidth: 236)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 28)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: geometry.size.height)
                        }
                        .scrollIndicators(.hidden)
                        .opacity(tagOpacity)
                        .allowsHitTesting(isClosed && tagOpacity > 0.9)
                        .accessibilityHidden(!isClosed || tagOpacity < 0.9)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("phone.pause-curtain")
            }
        }
        .allowsHitTesting(isRendered)
        .task(id: request) { await updatePresentation(request) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private var pauseTag: some View {
        VStack(spacing: 10) {
            HStack {
                eyelet
                Spacer()
                eyelet
            }
            .accessibilityHidden(true)

            Text(title)
                .font(IronroadStyle.gameFont(size: 22))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Text(pauseDescription)
                .font(IronroadStyle.gameFont(size: 17))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let errorMessage {
                Text(errorMessage)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(Color(red: 0.46, green: 0.08, blue: 0.06))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.pause-curtain.error")
            }

            Button(action: onResume) {
                Text(isSaving ? "Resuming…" : "Resume")
                    .font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, 12)
                    .background {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(IronroadStyle.phoneRail.gradient)
                            .overlay {
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(IronroadStyle.phoneBronze, lineWidth: 1)
                            }
                    }
            }
            .buttonStyle(.plain)
            .disabled(isSaving)
            .opacity(isSaving ? 0.65 : 1)
            .accessibilityLabel(isSaving ? "Resuming" : "Resume")
            .accessibilityHint("Ends your skill decay pause")
            .accessibilityIdentifier("phone.pause-curtain.resume")
        }
        .foregroundStyle(IronroadStyle.darkLabel)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [IronroadStyle.cream, Color(red: 0.81, green: 0.75, blue: 0.61)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    Canvas { context, size in
                        var weave = Path()
                        stride(from: CGFloat(0), to: size.height, by: 3).forEach { y in
                            weave.move(to: CGPoint(x: 0, y: y))
                            weave.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        context.stroke(weave, with: .color(.brown.opacity(0.06)), lineWidth: 0.5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 2).inset(by: 7)
                        .stroke(IronroadStyle.phoneBronze.opacity(0.65),
                                style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 5)
        }
    }

    private var eyelet: some View {
        Circle().fill(IronroadStyle.phoneRail)
            .overlay { Circle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
            .frame(width: 7, height: 7)
    }

    @MainActor private func updatePresentation(_ next: TransitionRequest) async {
        let hasNewEvent = next.animationID != nil && next.animationID != lastAnimationID
        lastAnimationID = next.animationID
        guard hasNewEvent, next.motionAllowed else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                isRendered = next.isClosed
                leadingProgress = next.isClosed ? 0 : 1
                trailingProgress = next.isClosed ? 0 : 1
                tagOpacity = next.isClosed ? 1 : 0
            }
            return
        }

        isRendered = true
        // Mount the open panels before closing, so their first rendered frame
        // has its own identity rather than appearing already at the destination.
        do { try await Task.sleep(for: .milliseconds(20)) }
        catch { return }
        let duration = next.isClosed ? 0.74 : 0.94
        let glide = Animation.timingCurve(0.33, 0.02, 0.18, 1, duration: duration)
        if !next.isClosed {
            withAnimation(.easeOut(duration: 0.14)) { tagOpacity = 0 }
        }
        withAnimation(glide) { leadingProgress = next.isClosed ? 0 : 1 }
        do {
            try await Task.sleep(for: .milliseconds(60))
            withAnimation(glide) { trailingProgress = next.isClosed ? 0 : 1 }
            if next.isClosed {
                try await Task.sleep(for: .milliseconds(500))
                withAnimation(.easeOut(duration: 0.24)) { tagOpacity = 1 }
                try await Task.sleep(for: .milliseconds(240))
            } else {
                try await Task.sleep(for: .milliseconds(940))
                guard !Task.isCancelled else { return }
                // There is no residual transparent overlay or backing plate.
                isRendered = false
            }
        } catch { /* The replacement task settles to the latest authority. */ }
    }
}

/// A compressed hanging panel, not a rigid sheet translating across the map.
/// The bowed inner edge and increasing fold shadows give the gathering weight.
private struct VelvetPanel: View {
    let progress: CGFloat
    let selvedgeVariation: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Image("PauseCurtainVelvet")
                .resizable()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .overlay {
                    HStack(spacing: 0) {
                        ForEach(0..<7) { _ in
                            LinearGradient(colors: [.black.opacity(0.38 * Double(progress)), .clear,
                                                    .white.opacity(0.06 * Double(progress)), .black.opacity(0.2 * Double(progress))],
                                           startPoint: .leading, endPoint: .trailing)
                        }
                    }
                }
                .overlay(alignment: .trailing) {
                    LinearGradient(colors: [.clear, .black.opacity(0.35)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                }
                .clipShape(HangingVelvetEdge(progress: progress, variation: selvedgeVariation))
                .shadow(color: .black.opacity(0.42), radius: 2, x: 1, y: 1)
                .scaleEffect(x: 1 - 0.96 * progress, y: 1, anchor: .leading)
                .offset(x: -geometry.size.width * 0.08 * progress)
        }
    }
}

private struct HangingVelvetEdge: Shape {
    var progress: CGFloat
    let variation: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let pull = sin(progress * .pi) * rect.width * 0.18
        // A small, unequal resting bow on each hem leaves actual air between
        // the cloth panels. The world shows through; there is no painted seam.
        let rest = (1 - progress) * variation
        func point(_ inset: CGFloat, _ y: CGFloat, _ gathering: CGFloat) -> CGPoint {
            CGPoint(x: rect.width - inset * rest - pull * gathering, y: rect.height * y)
        }
        var path = Path()
        path.move(to: .zero)
        path.addLine(to: point(0.7, 0, 0))
        path.addCurve(to: point(2.8, 0.3, 0.65),
                      control1: point(1.3, 0.1, 0.3),
                      control2: point(3.8, 0.2, 0.55))
        path.addCurve(to: point(1.1, 0.59, 0.82),
                      control1: point(2.7, 0.4, 0.8),
                      control2: point(0.5, 0.5, 0.85))
        path.addCurve(to: point(1.8, 1, 0.35),
                      control1: point(3.6, 0.74, 0.8),
                      control2: point(3.8, 0.88, 0.6))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}
