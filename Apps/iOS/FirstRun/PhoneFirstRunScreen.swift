import IronroadCore
import SwiftUI

/// The first run (`sh-welcome-frames`, `sh-onboarding`): full-screen pictures,
/// one idea each. The rules for what comes next are in `FirstRunFlow` and the
/// words in `FirstRunCopy`; this only draws them.
struct PhoneFirstRunScreen: View {
    private let services: FirstRunServices
    private let onFinish: () -> Void

    @State private var flow: FirstRunFlow
    @State private var words: [String]
    @State private var hevy: FirstRunHevyConnection?

    init(startingAt step: FirstRunStep = .gate, isTourOnly: Bool = false,
         services: FirstRunServices, onFinish: @escaping () -> Void) {
        self.services = services
        self.onFinish = onFinish
        _flow = State(initialValue: FirstRunFlow(startingAt: step, isTourOnly: isTourOnly))
        _words = State(initialValue: services.waitingWords() ?? [])
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                page.id(flow.step).transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.firstRunIsShort, proxy.size.height < 700)
        }
        .background { backdrop }
        .containerIdentifier("phone.firstRun.\(flow.step.rawValue)")
        .animation(.easeOut(duration: 0.2), value: flow.step)
        .onChange(of: flow.isFinished) { _, finished in if finished { onFinish() } }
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
        case .levelUp: FirstRunLiftPage(next: next)
        case .loot: FirstRunLootPage(next: next)
        case .rest: FirstRunRestPage(next: next)
        case .signIn: FirstRunSignInPage(privacyPolicy: services.privacyPolicy, signIn: signIn)
        case .waiting: FirstRunWaitingPage(words: words, signIn: signIn)
        case .weight: FirstRunWeightPage(save: services.saveWeight, next: next)
        case .hevy:
            FirstRunHevyPage(connection: hevy, connect: connectHevy,
                refused: { flow.refuseHevyKey() }, noPro: { flow.lacksHevyPro() }, next: next)
        case .hevyRefused: FirstRunKeyRefusedPage(noPro: { flow.lacksHevyPro() }, next: next)
        case .noHevyPro: FirstRunNoProPage(back: { flow.returnToHevy() }, next: next)
        case .health: FirstRunHealthPage(turnOn: services.turnOnHealth, next: next)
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
        case .cancelled: return nil
        case .failed(let message): return message
        }
    }

    private func connectHevy() async -> String? {
        guard let key = services.copiedKey() else {
            flow.refuseHevyKey()
            return nil
        }
        switch await services.connectHevy(key) {
        case .connected(let connection):
            hevy = connection
            return nil
        case .refused:
            flow.refuseHevyKey()
            return nil
        case .failed(let message): return message
        }
    }
}
