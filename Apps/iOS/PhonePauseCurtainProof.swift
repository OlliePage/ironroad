#if DEBUG
import Foundation
import SwiftUI

/// Isolated native display fixture. It creates no store, client or persistence.
/// --pause-curtain-sequence: open at launch, close at 2s, open at 6s, close at 10s.
/// Without the sequence flag it starts closed, with no entry animation.
struct PhonePauseCurtainProof: View {
    static let launchArgument = "--ironroad-pause-curtain-proof"
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }

    @State private var isClosed: Bool
    @State private var animationID: UUID?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var selectedDestination: ShellDestination?
    @State private var worldTaps = 0
    @State private var reversalComplete = false
    private let arguments = ProcessInfo.processInfo.arguments

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        _isClosed = State(initialValue: !arguments.contains("--pause-curtain-sequence")
                         && !arguments.contains("--pause-curtain-open"))
        _isSaving = State(initialValue: arguments.contains("--pause-curtain-saving"))
        _errorMessage = State(initialValue: arguments.contains("--pause-curtain-error")
            ? "Could not confirm. Try again." : nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            rail(ShellDestination.topRow, iconSize: 34)
            GeometryReader { geometry in
                ZStack {
                    Image("WorldClosedGate")
                        .resizable().interpolation(.none).scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    if arguments.contains("--pause-curtain-interaction-test") {
                        Button {
                            worldTaps += 1
                        } label: {
                            Text(worldTaps == 0 ? "The world waits" : "World taps: \(worldTaps)")
                                .font(IronroadStyle.gameFont(size: 22))
                                .padding(14)
                                .foregroundStyle(IronroadStyle.cream)
                                .background(IronroadStyle.phoneRail.opacity(0.9))
                        }
                        .position(x: geometry.size.width * 0.5, y: geometry.size.height * 0.9)
                        .accessibilityIdentifier("pause-curtain.proof.world")
                    }

                    PhonePauseCurtain(
                        isClosed: isClosed, animationID: animationID,
                        isWorldVisible: selectedDestination == nil,
                        title: arguments.contains("--pause-curtain-error") ? "Pause status unconfirmed" : "Your place is kept",
                        pauseDescription: arguments.contains("--pause-curtain-error")
                            ? "Last known: until 30 September."
                            : "Until 30 September",
                        isSaving: isSaving, errorMessage: errorMessage,
                        onResume: { setClosed(false) }
                    )

                    if let selectedDestination {
                        VStack(spacing: 20) {
                            Text(selectedDestination.title)
                                .font(IronroadStyle.gameFont(size: 28))
                            Text("Display fixture")
                                .font(IronroadStyle.gameFont(size: 18))
                            Button { self.selectedDestination = nil } label: {
                                Text("Close").frame(minHeight: 44).contentShape(Rectangle())
                            }
                        }
                        .padding(30)
                        .foregroundStyle(IronroadStyle.cream)
                        .stoneSurface(IronroadStyle.frame, cornerRadius: 2, seed: 814)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay {
                    Rectangle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            rail(ShellDestination.tabs(inFight: false, showsTrain: false).bottom, iconSize: 42)
            proofControls
        }
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
        .task {
            if arguments.contains("--pause-curtain-reversal") {
                do {
                    try await Task.sleep(for: .seconds(1))
                    setClosed(false)
                    try await Task.sleep(for: .milliseconds(650))
                    setClosed(true)
                    try await Task.sleep(for: .seconds(2.8))
                    reversalComplete = true
                } catch { }
                return
            }
            guard arguments.contains("--pause-curtain-sequence") else { return }
            do {
                try await Task.sleep(for: .seconds(2))
                setClosed(true)
                try await Task.sleep(for: .seconds(4))
                setClosed(false)
                try await Task.sleep(for: .seconds(4))
                setClosed(true)
            } catch { }
        }
    }

    private func setClosed(_ value: Bool) {
        guard !isSaving, isClosed != value else { return }
        isClosed = value
        animationID = UUID()
    }

    private func rail(_ destinations: [ShellDestination], iconSize: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(destinations) { destination in
                Button {
                    selectedDestination = selectedDestination == destination ? nil : destination
                } label: {
                    VStack(spacing: 2) {
                        Group {
                            if destination == .wiki { PhoneWikiIcon() }
                            else { Image(destination.navigationAssetName).resizable().interpolation(.none).scaledToFit() }
                        }
                        .frame(width: iconSize, height: iconSize)
                        Text(destination.compactTitle)
                            .font(IronroadStyle.gameFont(size: 12))
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: iconSize + 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pause-curtain.proof.nav.\(destination.rawValue)")
            }
        }
        .foregroundStyle(IronroadStyle.muted)
        .stoneSurface(IronroadStyle.frame, cornerRadius: 0, seed: 9_801)
        .overlay(alignment: .bottom) {
            Rectangle().fill(IronroadStyle.phoneBronze).frame(height: 1)
        }
    }

    private var proofControls: some View {
        HStack(spacing: 16) {
            Text("PAUSE DISPLAY FIXTURE")
                .font(.system(size: 10, weight: .semibold))
            if arguments.contains("--pause-curtain-interaction-test") {
                Text("World taps: \(worldTaps)")
                    .font(.system(size: 10))
                    .accessibilityIdentifier("pause-curtain.proof.tap-count")
            }
            if reversalComplete {
                Text("Reversal complete")
                    .accessibilityIdentifier("pause-curtain.proof.reversal-complete")
            }
            Spacer(minLength: 0)
            Button { setClosed(!isClosed) } label: {
                Text(isClosed ? "Open" : "Close").frame(minHeight: 44).contentShape(Rectangle())
            }
                .disabled(isSaving)
                .accessibilityIdentifier("pause-curtain.proof.toggle")
        }
        .font(.system(size: 13))
        .foregroundStyle(IronroadStyle.cream)
        .padding(.horizontal, 12)
        .background(IronroadStyle.phoneRail)
    }
}
#endif
