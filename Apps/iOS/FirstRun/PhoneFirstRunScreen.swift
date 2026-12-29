import IronroadCore
import SwiftUI

/// What the player has done on the screens so far. It is held above them, so
/// turning an iPad or resizing its window undoes none of it.
struct FirstRunProgress {
    var lift = FirstRunLift()
    var hasSlept = false
    /// What the player has typed, or nil until they do.
    var name: String?
    var hasMetName = false
    var weight = FirstRunWeight()
    var health = FirstRunHealthChoice(canWrite: true)
    var hevy: FirstRunHevyConnection?
}

/// The first run (`sh-welcome-frames`, `sh-onboarding`): full-screen pictures,
/// one idea each. The rules for what comes next are in `FirstRunFlow` and the
/// words in `FirstRunCopy`; this only draws them.
struct PhoneFirstRunScreen: View {
    private let services: FirstRunServices
    /// Also given why the server would not let the player in, if it said.
    private let onFinish: (FirstRunEnding, String?) -> Void

    @State private var flow: FirstRunFlow
    @State private var words: [String]
    @State private var progress: FirstRunProgress
    @State private var refusal: String?
    /// Which side of the iPad's width the window was last on, as the shell remembers it.
    @State private var style: ShellLayout.Style?

    init(startingAt step: FirstRunStep = .gate, isTourOnly: Bool = false, isReturning: Bool = false, progress: FirstRunProgress = .init(),
         services: FirstRunServices, onFinish: @escaping (FirstRunEnding, String?) -> Void) {
        self.services = services
        self.onFinish = onFinish
        _flow = State(initialValue: FirstRunFlow(startingAt: step, isTourOnly: isTourOnly, isReturning: isReturning))
        _words = State(initialValue: services.waitingWords() ?? [])
        _progress = State(initialValue: progress)
    }

    var body: some View {
        GeometryReader { proxy in
            let edges = proxy.safeAreaInsets
            let arrangement = FirstRunArrangement.make(size: proxy.size, top: edges.top, leading: edges.leading,
                                                       bottom: edges.bottom, trailing: edges.trailing, previous: style)
            ZStack {
                page.id(flow.step).transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .firstRunStage(arrangement, step: flow.step)
            .environment(\.firstRunIsShort, proxy.size.height < 700)
            .environment(\.firstRunArrangement, arrangement)
            .onChange(of: arrangement.style, initial: true) { _, new in style = new }
        }
        .background { backdrop }
        .containerIdentifier("phone.firstRun.\(flow.step.rawValue)")
        .animation(.easeOut(duration: 0.2), value: flow.step)
        .onChange(of: flow.ending) { _, ending in if let ending { onFinish(ending, refusal) } }
    }

    private func next() { flow.next(services.facts()) }

    @ViewBuilder private var backdrop: some View {
        switch flow.step {
        case .gate: FirstRunGate(dim: 0, shade: 0.47)
        case .signIn: FirstRunGate(dim: 0.5, shade: 0.51)
        case .waiting: FirstRunGate(dim: 0.35, shade: 0)
        case .loot:
            RadialGradient(colors: [Color(hex: 0x4A3310), IronroadStyle.background],
                           center: .init(x: 0.5, y: 0.58), startRadius: 0, endRadius: 330)
                .ignoresSafeArea()
        default: IronroadStyle.background.ignoresSafeArea()
        }
    }

    @ViewBuilder private var page: some View {
        switch flow.step {
        case .gate: FirstRunGatePage(next: next)
        case .levelUp: FirstRunLiftPage(lift: $progress.lift, next: next)
        case .loot: FirstRunLootPage(next: next)
        case .rest: FirstRunRestPage(hasSlept: $progress.hasSlept, next: next)
        case .signIn: FirstRunSignInPage(privacyPolicy: services.privacyPolicy, signIn: signIn, useCode: { flow.leaveForConnection() })
        case .waiting: FirstRunWaitingPage(words: words, signIn: signIn, useCode: { flow.leaveForConnection() })
        case .name:
            FirstRunNamePage(typed: $progress.name, suggested: services.suggestedName(), save: services.saveName) {
                progress.hasMetName = true
                next()
            }
        case .weight:
            FirstRunWeightPage(weight: $progress.weight, isFirst: !progress.hasMetName, save: services.saveWeight, next: next)
        case .hevy:
            FirstRunHevyPage(connection: progress.hevy, connect: connectHevy,
                refused: { flow.refuseHevyKey() }, noPro: { flow.lacksHevyPro() }, next: next)
        case .hevyRefused: FirstRunKeyRefusedPage(noPro: { flow.lacksHevyPro() }, next: next)
        case .noHevyPro: FirstRunNoProPage(back: { flow.returnToHevy() }, next: next)
        case .health: FirstRunHealthPage(choice: $progress.health, turnOn: services.turnOnHealth, next: next)
        case .alerts: FirstRunAlertsPage(turnOn: services.turnOnAlerts, next: next)
        case .firstSession: FirstRunSessionPage(session: services.session(), next: next)
        }
    }

    /// Asks Apple, and says what went wrong when something did.
    private func signIn() async -> String? {
        switch await services.signIn() {
        case .letIn:
            next()
            return nil
        case .waiting(let given):
            words = given
            flow.wait()
            return nil
        case .turnedAway(let message):
            refusal = message
            flow.leaveForConnection()
            return nil
        case .cancelled: return nil
        case .failed(let message): return message
        }
    }

    private func connectHevy(_ dropped: String?) async -> String? {
        guard let key = dropped ?? services.copiedKey() else {
            flow.refuseHevyKey()
            return nil
        }
        switch await services.connectHevy(key) {
        case .connected(let connection):
            progress.hevy = connection
            return nil
        case .refused:
            flow.refuseHevyKey()
            return nil
        case .failed(let message): return message
        }
    }
}
