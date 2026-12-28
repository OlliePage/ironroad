import IronroadCore
import SwiftUI

/// Before a run: which kind, how far or how long, and START. The runner waits
/// on the road where the ghosts to race will stand (`RunPick`).
struct TrainRunSetUp: View {
    @Binding var aim: RunAim
    /// What this device was not allowed, one line each.
    let refusals: [String]
    let isPad: Bool
    let start: () -> Void
    let close: () -> Void

    /// Whoever can be run with. Nil where there is no distance to race by.
    private let runs: RunsToRace?

    @State private var isChoosing: Bool
    private let history: RunHistoryList.Order?
    @State private var showsHistory: Bool
    @Environment(\.workoutMoment) private var moment

    init(aim: Binding<RunAim>, refusals: [String], isPad: Bool, runs: RunsToRace? = nil, history: RunHistoryList.Order? = nil, isChoosing: Bool = false, start: @escaping () -> Void,
         close: @escaping () -> Void) {
        self.runs = runs
        self.history = history
        _showsHistory = State(initialValue: history != nil)
        _aim = aim
        self.refusals = refusals
        self.isPad = isPad
        self.start = start
        self.close = close
        _isChoosing = State(initialValue: isChoosing)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: isPad ? 20 : 14) {
                heading
                TrainTargetPicker(aim: $aim, about: aim.about(runs?.usualPace), isPad: isPad)
            }
            .frame(maxWidth: isPad ? 620 : .infinity)
            .padding(.horizontal, 16)
            .padding(.top, isPad ? 24 : 0)
            if let runs {
                ScrollView {
                    TrainGhostPicker(runs: runs) { showsHistory = true }
                        .frame(maxWidth: isPad ? 620 : .infinity)
                        .padding(.horizontal, 16)
                        .padding(.top, isPad ? 24 : 15)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                RunRoad(metres: 0, ground: JourneyKit.kit(for: aim.kind.activity).ground)
                    .overlay(alignment: .top) { IronroadStyle.phoneBronze.frame(height: 4) }
                    .overlay(alignment: .bottom) { IronroadStyle.phoneBronze.frame(height: 4) }
                    .padding(.top, isPad ? 24 : 18)
            }
            VStack(spacing: 6) {
                ForEach(refusals, id: \.self) { line in
                    IronroadStyle.wordsText(line, size: isPad ? 20 : 17)
                        .font(IronroadStyle.gameFont(size: isPad ? 20 : 17))
                        .foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, refusals.isEmpty ? 0 : 12)
            Button(WorkoutLogCopy.start, action: start)
                .buttonStyle(TrainStartButtonStyle(height: isPad ? 72 : 60, text: isPad ? 30 : 24))
                .frame(maxWidth: isPad ? 620 : .infinity)
                .padding(.horizontal, 16)
                // Every row is on an iPhone's screen at once, with the medals under them.
                .padding(.top, isPad ? 20 : runs == nil ? 16 : 6)
                .padding(.bottom, isPad ? 24 : 4)
                .accessibilityIdentifier("train.run.start")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background.ignoresSafeArea())
        .overlayPreferenceValue(PanelAnchorKey.self) { anchors in panel(anchors?.button) }
        .overlay {
            if let runs, showsHistory { TrainRunHistoryPanel(runs: runs, order: history ?? .newest) { showsHistory = false } }
        }
        .onChange(of: aim.target, initial: true) { runs?.target = aim.target }
        .onChange(of: runs?.activity) { runs?.target = aim.target }
        .task(id: runs?.activity) { await runs?.refresh() }
        .containerIdentifier("train.run.setup")
    }

    /// The kind's name is the title, and what changes it.
    private var heading: some View {
        HStack(spacing: 0) {
            Button(action: close) {
                TrainChevron().stroke(IronroadStyle.figure, lineWidth: 2.5).frame(width: 18, height: 9).rotationEffect(.degrees(90))
                    .frame(width: 10)
                    .frame(width: 36, height: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.run.close")
            VStack(alignment: .leading, spacing: 1) {
                Text(RunCopy.trainNow).font(IronroadStyle.gameFont(size: isPad ? 20 : 17)).foregroundStyle(IronroadStyle.cream)
                Button { isChoosing.toggle() } label: {
                    HStack(spacing: 10) {
                        Text(RunCopy.name(aim.kind)).font(IronroadStyle.gameFont(size: isPad ? 42 : 30)).foregroundStyle(IronroadStyle.figure)
                            .fixedSize()
                        TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2.5).frame(width: 14, height: 8)
                    }
                    .frame(height: isPad ? 42 : 30)
                    // Easier to hit than its words are tall.
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -7)
                .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isChoosing ? PanelAnchors(button: $0) : nil }
                .accessibilityIdentifier("train.run.kind")
            }
            Spacer(minLength: 0)
        }
        .frame(height: isPad ? 63 : 48)
    }

    // MARK: - The kinds

    @ViewBuilder
    private func panel(_ anchor: Anchor<CGRect>?) -> some View {
        if isPad {
            if let anchor, isChoosing {
                GeometryReader { proxy in
                    Color.black.opacity(0.6).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { isChoosing = false }
                        .accessibilityIdentifier("train.panel.scrim")
                    PadPanelCard(anchor: proxy[anchor], page: proxy.size, size: CGSize(width: 320, height: CGFloat(RunAim.kinds.count) * 62 + 8), side: .above) { kinds }
                }
                .modifier(TapsOnceStill())
            }
        } else {
            FinishSheet(isOpen: isChoosing, putAway: { isChoosing = false }) { kinds }
        }
    }

    private var kinds: some View {
        VStack(spacing: 0) {
            ForEach(Array(RunAim.kinds.enumerated()), id: \.offset) { index, kind in
                Button {
                    aim.kind = kind
                    isChoosing = false
                } label: {
                    HStack {
                        Text(RunCopy.name(kind))
                            .font(IronroadStyle.gameFont(size: isPad ? 26 : 24))
                            .foregroundStyle(kind == aim.kind ? IronroadStyle.figure : IronroadStyle.cream)
                        Spacer(minLength: 0)
                        if kind == aim.kind {
                            TrainCheck().stroke(TrainPalette.good, lineWidth: 4).frame(width: 20, height: 14)
                        }
                    }
                    .frame(height: isPad ? 62 : 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { if index > 0 { TrainPalette.line.frame(height: 1) } }
                .accessibilityIdentifier("train.run.kind.\(index)")
            }
        }
        .padding(.horizontal, isPad ? 18 : 0)
        .padding(.top, isPad ? 4 : 10)
        .containerIdentifier("train.panel.run-kind")
    }
}
