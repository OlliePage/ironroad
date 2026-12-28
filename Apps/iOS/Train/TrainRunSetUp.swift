import IronroadCore
import SwiftUI

/// Before a run: how far, which kind, and START. The runner waits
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
    /// Before a row, where machines are offered.
    private let machine: MachineSession?

    @State private var isChoosing: Bool
    @State private var isFindingMachine = false
    private let history: RunHistoryList.Order?
    @State private var showsHistory: Bool
    @Environment(\.workoutMoment) private var moment

    init(aim: Binding<RunAim>, refusals: [String], isPad: Bool, runs: RunsToRace? = nil, machine: MachineSession? = nil, history: RunHistoryList.Order? = nil, isChoosing: Bool = false, start: @escaping () -> Void,
         close: @escaping () -> Void) {
        self.runs = runs
        self.machine = machine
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
            VStack(spacing: isPad ? 14 : 4) {
                heading
                distance
                if let machine {
                    TrainMachineLine(session: machine, isPad: isPad) { isFindingMachine = true }
                        .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isFindingMachine ? PanelAnchors(button: $0) : nil }
                        .padding(.top, isPad ? 6 : 8)
                }
            }
            .frame(maxWidth: isPad ? 620 : .infinity)
            .padding(.horizontal, 16)
            .padding(.top, isPad ? 24 : 6)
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
                // Every row and the medals under them are on an iPhone's screen at once.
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
        .onChange(of: aim.plannedMetres, initial: true) { runs?.plannedMetres = aim.plannedMetres }
        .onChange(of: runs?.activity) { runs?.plannedMetres = aim.plannedMetres }
        .task(id: runs?.activity) { await runs?.refresh() }
        .onChange(of: isFindingMachine) { _, isOpen in if isOpen { machine?.open(for: .rowing) } else { machine?.close() } }
        .onChange(of: aim.kind) { isFindingMachine = false }
        .containerIdentifier("train.run.setup")
    }

    private var heading: some View {
        HStack(spacing: 0) {
            Button(action: close) {
                TrainChevron().stroke(IronroadStyle.cream, lineWidth: 2.5).frame(width: 16, height: 8)
                    .frame(width: 36, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.run.close")
            Text(RunCopy.howFar)
                .font(IronroadStyle.gameFont(size: isPad ? 36 : 30))
                .foregroundStyle(IronroadStyle.figure)
            Spacer(minLength: 8)
            Button { isChoosing.toggle() } label: {
                HStack(spacing: 8) {
                    Text(RunCopy.name(aim.kind)).font(IronroadStyle.gameFont(size: isPad ? 26 : 22))
                    TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2).frame(width: 12, height: 7)
                }
                .foregroundStyle(IronroadStyle.cream)
                .padding(.horizontal, 12)
                .frame(height: isPad ? 48 : 38)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 8)
                    shape.fill(TrainPalette.quiet).overlay { shape.strokeBorder(TrainPalette.quietEdge) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isChoosing ? PanelAnchors(button: $0) : nil }
            .accessibilityIdentifier("train.run.kind")
        }
        .frame(height: isPad ? 52 : 40)
    }

    private var distance: some View {
        HStack(spacing: 8) {
            step("−", by: -1, id: "train.run.nearer").opacity(aim.canGoNearer ? 1 : 0.35).disabled(!aim.canGoNearer)
            Text(aim.words)
                .font(IronroadStyle.gameFont(size: isPad ? 64 : aim.plannedMetres == nil ? 38 : 52))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("train.run.how-far")
            step("+", by: 1, id: "train.run.further").opacity(aim.canGoFurther ? 1 : 0.35).disabled(!aim.canGoFurther)
        }
        .frame(height: isPad ? 64 : 46)
    }

    private func step(_ words: String, by: Int, id: String) -> some View {
        Button(words) { aim.step(by) }
            .buttonStyle(TrainQuietButtonStyle(width: isPad ? 100 : 74, height: isPad ? 64 : 46, text: isPad ? 36 : 28))
            .frame(width: isPad ? 100 : 74)
            // Held, it goes on by itself: 42 is a long way from 5.
            .buttonRepeatBehavior(.enabled)
            .accessibilityIdentifier(id)
    }

    // MARK: - The kinds

    @ViewBuilder
    private func panel(_ anchor: Anchor<CGRect>?) -> some View {
        if isPad {
            if let anchor, isChoosing || isFindingMachine {
                GeometryReader { proxy in
                    Color.black.opacity(0.6).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { putAway() }
                        .accessibilityIdentifier("train.panel.scrim")
                    if isChoosing {
                        PadPanelCard(anchor: proxy[anchor], page: proxy.size, size: CGSize(width: 320, height: CGFloat(RunAim.kinds.count) * 62 + 8), side: .above) { kinds }
                    } else if let machine {
                        let size = CGSize(width: min(420, proxy.size.width - 16), height: min(MachineListPanel.height, proxy.size.height - 16))
                        PadPanelCard(anchor: proxy[anchor], page: proxy.size, size: size, side: .above) {
                            MachineListPanel(session: machine, width: size.width, done: putAway)
                        }
                    }
                }
                .modifier(TapsOnceStill())
            }
        } else {
            ZStack {
                FinishSheet(isOpen: isChoosing, putAway: putAway) { kinds }
                if let machine {
                    FinishSheet(isOpen: isFindingMachine, putAway: putAway) { MachineListPanel(session: machine, done: putAway) }
                }
            }
        }
    }

    private func putAway() { (isChoosing, isFindingMachine) = (false, false) }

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
