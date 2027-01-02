import IronroadCore
import SwiftUI

/// One exercise before it starts: how far or how long, whoever runs beside you, and START.
/// On a wide iPad it stands beside the list, which has the button.
struct ExercisePage: View {
    @Binding var aim: RunAim
    /// What was done before, for its pace and its last time. Nil where that cannot be read.
    let runs: RunsToRace?
    /// Whether any of it can be raced: one that is measured, has a road and starts now.
    let hasGhosts: Bool
    /// Whose heart to race, where nothing will say how far.
    var hearts: HeartsToRace?
    /// Whether a heart moves the player where no steps are counted.
    var movesByHeart = false
    /// Before anything done on a machine, where the player may join one.
    var machine: MachineSession?
    /// What this device was not allowed, one line each.
    var refusals: [String] = []
    /// Whether this device is one that can say how far. Nil where it may be done with another.
    let measures: Bool?
    let isPad: Bool
    var isBeside = false
    /// History is open from the first, in this order (contract).
    var history: RunHistoryList.Order?
    /// So is the list of machines (contract).
    var findsMachine = false
    /// What it is for, over its name.
    var purpose: String = WorkoutLogCopy.trainNow
    /// What it would add to the week. Nil where it is done now.
    var worth: Worth?
    let button: String
    /// Something is being saved, and the button waits.
    var isBusy = false
    let press: () -> Void
    /// START's own question, with a machine near. Nil where nothing starts here.
    var question: Question?
    /// Takes it out of the week, for one that is planned.
    var remove: (() -> Void)?
    let back: () -> Void

    enum Worth: Equatable {
        case reading
        /// "≈ 3,070".
        case xp(String)
        /// Why there is none.
        case words(String)
    }

    struct Question {
        let isOpen: Bool, start: () -> Void, startFromWatch: (UUID) async -> Void, putAway: () -> Void
    }

    @Environment(LiveRun.self) private var live: LiveRun?
    @Environment(\.watchBeside) private var beside
    @State private var showsHistory = false
    @State private var isFindingMachine = false
    @Environment(\.workoutInstant) private var still
    @Environment(\.scenePhase) private var scenePhase

    private var ghosts: RunsToRace? { hasGhosts ? runs : nil }
    /// On an iPhone the six rows, the pace under one of them and the medals all stand over START
    /// without scrolling. That takes every gap here: 778 points on an iPhone 17 Pro, 4 of them spare.
    /// A machine's line takes more than there is, so under one they scroll instead (board `MachineJoined`).
    private var isClose: Bool { ghosts != nil && machine == nil && !isPad }
    /// It has to be carried for that, so it is said beside whoever is raced as well.
    private var countsSteps: Bool {
        guard let machine = aim.kind.machine else { return false }
        return measures == true && aim.kind.countsSteps && self.machine?.isHeld(for: machine) != true
    }
    private var own: [RunHistoryItem] { runs.map { ExercisePageCopy.own(aim.kind, in: $0.runs) } ?? [] }
    /// The last time is all there is to go by before there are two.
    private var about: String? { aim.about(GhostChoices.usual(own) ?? own.first?.secondsPerKilometre) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: isPad ? 16 : isClose ? 4 : 10) {
                heading
                TrainTargetPicker(aim: $aim, about: about, isPad: isPad, isClose: isClose)
                if let machine, let kind = aim.kind.machine {
                    TrainMachineLine(session: machine, kind: kind, isPad: isPad, isListOpen: isFindingMachine) { isFindingMachine = true }
                        .anchorPreference(key: PanelAnchorKey.self, value: .bounds) { isFindingMachine ? PanelAnchors(button: $0) : nil }
                }
            }
            .modifier(ExerciseColumn(isPad: isPad))
            .padding(.top, isPad ? 20 : isClose ? 0 : 2)
            if let ghosts {
                ScrollView {
                    TrainGhostPicker(runs: ghosts, about: isClose ? about : nil, isClose: isClose, keepsPlace: refusals.isEmpty) { showsHistory = true }
                        .modifier(ExerciseColumn(isPad: isPad))
                        .padding(.top, isPad ? 24 : isClose ? 8 : 12)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else if let hearts {
                ScrollView {
                    HeartPicker(hearts: hearts, plannedSeconds: aim.target.seconds) { showsHistory = true }
                        .modifier(ExerciseColumn(isPad: isPad))
                        .padding(.top, isPad ? 24 : 12)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                picture.modifier(ExerciseColumn(isPad: isPad)).padding(.top, isPad ? 24 : 16)
            }
            lines.modifier(ExerciseColumn(isPad: isPad))
            if let worth { figure(worth).padding(.top, 10) }
            if isBeside {
                Spacer().frame(height: 24)
            } else {
                Button(button, action: press)
                    .buttonStyle(TrainStartButtonStyle(height: isPad ? 72 : 60, text: isPad ? 30 : 24))
                    .opacity(isBusy ? 0.45 : 1)
                    .disabled(isBusy)
                    .modifier(ExerciseColumn(isPad: isPad))
                    .padding(.top, isPad ? 20 : ghosts == nil ? 16 : 6)
                    .padding(.bottom, isPad ? 24 : isClose ? 2 : 4)
                    .accessibilityIdentifier("train.run.start")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlayPreferenceValue(PanelAnchorKey.self) { anchors in machines(anchors?.button) }
        .overlay {
            if let question, let machine {
                FinishSheet(isOpen: question.isOpen, width: isPad ? 520 : nil, putAway: question.putAway) {
                    // Beside the list it ends at its own panel's edge, with no foot of the screen under it.
                    MachineStartQuestion(session: machine, start: question.start).padding(.bottom, isBeside ? 12 : 0)
                }
            }
        }
        .overlay {
            if let ghosts, showsHistory { TrainRunHistoryPanel(runs: ghosts, order: history ?? .newest) { showsHistory = false } }
        }
        .overlay {
            if let hearts {
                FinishSheet(isOpen: showsHistory, width: isPad ? 620 : nil, putAway: { showsHistory = false }) {
                    HeartHistory(hearts: hearts) { showsHistory = false }
                }
            }
        }
        .onChange(of: aim) { live?.cancelRowOffer() }
        .onChange(of: runs?.ghost) { live?.cancelRowOffer() }
        .onChange(of: machine?.isJoined) { live?.cancelRowOffer() }
        .onDisappear { live?.cancelRowOffer() }
        .onAppear { if history != nil { showsHistory = true } }
        .onChange(of: machine != nil, initial: true) { if findsMachine, $1 { isFindingMachine = true } }
        .onChange(of: aim, initial: true) { if let runs { (runs.target, runs.isIndoor) = (aim.target, aim.kind.isIndoor) } }
        .task(id: runs?.activity) { await runs?.refresh() }
        .task(id: hearts?.activity) { await hearts?.refresh() }
        // It looks for as long as the page is in sight. Apple's own question over it does not count as out of sight.
        .onChange(of: scenePhase == .background || machine == nil ? nil : aim.kind.machine, initial: true) { _, kind in
            if let kind { machine?.look(for: kind) } else { machine?.stopLooking() }
        }
        .onDisappear { machine?.stopLooking() }
        .onChange(of: isFindingMachine) { _, isOpen in
            if isOpen, let kind = aim.kind.machine { machine?.open(for: kind) } else { machine?.close() }
        }
        .onChange(of: aim.kind) { isFindingMachine = false }
        .containerIdentifier("train.run.setup")
    }

    /// Pairing can finish after the rower connects, without an observable change.
    /// If the link then goes away, leave the invitation here to be cancelled.
    private func watchStart(_ live: LiveRun, _ beside: WatchBeside, _ metres: Double) -> some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            if live.offeredRow != nil || beside.canOfferRow {
                Button {
                    if live.offeredRow != nil { return live.cancelRowOffer() }
                    guard beside.canOfferRow, machine?.isJoined == true else { return }
                    let recorder: BesideRow.Recorder? = switch UIDevice.current.userInterfaceIdiom {
                    case .pad: .pad
                    case .phone: .phone
                    default: nil
                    }
                    live.offerRow(metres: metres, ghost: runs?.ghost, recorder: recorder) { id in
                        guard machine?.isJoined == true, let question else { live.cancelRowOffer(); return }
                        await question.startFromWatch(id)
                    }
                } label: {
                    Text(live.offeredRow == nil ? "Start on Watch" : "Cancel Watch start")
                        .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.figure)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("train.row.watch.start")
            }
        }
        .onAppear { beside.setUp(true, forRow: true) }
        .onDisappear { beside.setUp(false, forRow: true) }
    }

    private var heading: some View {
        HStack(spacing: 6) {
            if !isBeside { RoutineBackButton(action: back, identifier: "train.run.close") }
            VStack(alignment: .leading, spacing: 0) {
                if !isBeside {
                    Text(purpose).font(IronroadStyle.gameFont(size: isPad ? 22 : 18)).foregroundStyle(IronroadStyle.cream)
                }
                Text(aim.kind.name).font(IronroadStyle.gameFont(size: isPad ? 40 : 30)).foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("train.run.kind")
            }
            .lineLimit(1)
            .fixedSize()
            Spacer(minLength: 0)
            if question != nil || button == WorkoutLogCopy.start {
                if let live, let beside, let metres = aim.target.metres, aim.kind.activity == .rowing,
                   machine?.isJoined == true, question != nil {
                    watchStart(live, beside, metres)
                } else { WatchReadyNotice() }
            }
            if let remove {
                Button(action: remove) {
                    Text(ChooserCopy.remove).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.decayText)
                        .frame(minWidth: 60, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .accessibilityIdentifier("train.run.remove")
            }
        }
        .frame(minHeight: 50)
    }

    /// Its line is there from the first, so that nothing moves when the figure is in.
    private func figure(_ worth: Worth) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            switch worth {
            case .reading: EmptyView()
            case .xp(let words):
                IronroadStyle.numberText(words, size: 30).foregroundStyle(IronroadStyle.progress).accessibilityIdentifier("train.run.worth")
                Text("XP").font(IronroadStyle.font(.label, size: 15)).tracking(1.2).foregroundStyle(IronroadStyle.progress)
            case .words(let note):
                Text(note).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.muted).lineLimit(1)
            }
        }
        .frame(height: 34)
    }

    /// The list of machines nearby.
    @ViewBuilder
    private func machines(_ anchor: Anchor<CGRect>?) -> some View {
        let putAway = { isFindingMachine = false }
        if !isPad {
            if let machine { FinishSheet(isOpen: isFindingMachine, putAway: putAway) { MachineListPanel(session: machine, done: putAway) } }
        } else if let anchor, let machine, isFindingMachine {
            GeometryReader { proxy in
                // On an iPad on its side there is less room under the button than the list would take.
                let button = proxy[anchor], room = max(button.minY, proxy.size.height - button.maxY) - 24
                let size = CGSize(width: min(420, proxy.size.width - 16), height: min(MachineListPanel.height, room))
                Color.black.opacity(0.6).ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: putAway)
                    .accessibilityIdentifier("train.panel.scrim")
                PadPanelCard(anchor: button, page: proxy.size, size: size, side: .above) {
                    MachineListPanel(session: machine, width: size.width, done: putAway)
                }
            }
            .modifier(TapsOnceStill())
        }
    }

    /// As large as whole art pixels allow.
    private var picture: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return TrainExerciseArt(templateID: aim.kind.pictureTemplateID, staysInside: true)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { shape.fill(TrainPalette.row).overlay { shape.strokeBorder(TrainPalette.edge) } }
            .accessibilityIdentifier("train.run.picture")
    }

    private var lines: some View {
        VStack(spacing: 6) {
            if ghosts == nil, hearts == nil {
                if let last = own.first {
                    line(ExercisePageCopy.lastTime(last, kind: aim.kind, now: still ?? .now, calendar: .current), IronroadStyle.muted)
                        .accessibilityIdentifier("train.run.last-time")
                }
            }
            if hearts == nil, ghosts == nil || countsSteps, let measures {
                line(ExercisePageCopy.measuring(aim.kind, on: DeviceWords.kind, measures: measures, byHeart: movesByHeart), IronroadStyle.cream)
            }
            ForEach(refusals, id: \.self) { line($0, IronroadStyle.muted, size: isPad ? 22 : 17) }
        }
        .padding(.top, ghosts != nil && refusals.isEmpty && !countsSteps ? 0 : 12)
    }

    private func line(_ words: String, _ colour: Color, size: CGFloat? = nil) -> some View {
        let size = size ?? (isPad ? 22 : 19)
        return IronroadStyle.wordsText(words, size: size)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension ExercisePage {
    /// To do now, from what is open on TRAIN.
    init(desk: RunDesk, source: any RunSource, isPad: Bool, isBeside: Bool = false) {
        self.init(aim: Binding(get: { desk.aim }, set: { desk.aim = $0 }), runs: desk.runs, hasGhosts: desk.hasGhosts, hearts: desk.hearts,
                  movesByHeart: source.movesByHeart, machine: desk.machine,
                  refusals: source.refusals(for: desk.aim.kind), measures: source.canMeasure(desk.aim.kind), isPad: isPad, isBeside: isBeside,
                  history: desk.history, findsMachine: desk.findsMachine, button: WorkoutLogCopy.start, press: desk.press,
                  question: .init(isOpen: desk.asksMachine, start: desk.start, startFromWatch: desk.startFromWatch, putAway: desk.putQuestionAway), back: desk.close)
    }
}

private struct ExerciseColumn: ViewModifier {
    let isPad: Bool

    func body(content: Content) -> some View { content.frame(maxWidth: isPad ? 620 : .infinity).padding(.horizontal, 16) }
}
