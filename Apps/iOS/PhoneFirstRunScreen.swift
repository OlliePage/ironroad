import IronroadCore
import SwiftUI

struct PhoneFirstRunPresentation {
    var isPresented: Bool
    var startingStep: FirstRunStep

    static func launch(defaults: UserDefaults, isConnected: Bool, arguments: [String]) -> PhoneFirstRunPresentation {
        switch FirstRunLaunchPolicy.shouldPresent(
            completedVersion: defaults.integer(forKey: FirstRunLaunchPolicy.completedKey),
            isConnected: isConnected, arguments: arguments) {
        case .present: return .init(isPresented: true, startingStep: .welcome)
        case .skip: return .init(isPresented: false, startingStep: .welcome)
        case .markCompletedAndSkip:
            finish(defaults: defaults)
            return .init(isPresented: false, startingStep: .welcome)
        }
    }

    static func finish(defaults: UserDefaults) {
        defaults.set(FirstRunLaunchPolicy.currentVersion, forKey: FirstRunLaunchPolicy.completedKey)
    }
}

private struct OpenConnectWelcomeKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

private struct OpenWelcomeKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    /// Opens the welcome at its Connect plate (used by the shared
    /// "not connected" prompt).
    var openConnectWelcome: @MainActor @Sendable () -> Void {
        get { self[OpenConnectWelcomeKey.self] }
        set { self[OpenConnectWelcomeKey.self] = newValue }
    }

    /// Opens the welcome from its first plate (Settings → "Show the welcome again").
    var openWelcome: @MainActor @Sendable () -> Void {
        get { self[OpenWelcomeKey.self] }
        set { self[OpenWelcomeKey.self] = newValue }
    }
}

/// The first-run welcome (spec §1): one stone-and-bronze plate per step over
/// the closed gate, drawn with the same card, bevel and button styles as the
/// diary celebration so it looks like the rest of the shipped app.
struct PhoneFirstRunScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: PhoneNotificationCoordinator
    private let cardioStore: CardioAwardStore
    private let prayerStore: PrayerAwardStore
    private let energyStore: RecoveryEnergyStore
    private let bodyMassSync: BodyMassHealthSyncStore
    private let onFinish: () -> Void

    @State private var flow: FirstRunFlow
    @State private var code = ""
    @State private var outcome: SetupCodeConnectOutcome?
    @State private var hevyConfigured: Bool?
    @State private var showsNoCode = false
    @State private var healthChoice = FirstRunHealthChoice(canWrite: false)
    @State private var isAskingHealth = false
    @FocusState private var codeFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(startingAt step: FirstRunStep, settings: ConnectionSettings,
         notifications: PhoneNotificationCoordinator, cardioStore: CardioAwardStore,
         prayerStore: PrayerAwardStore, energyStore: RecoveryEnergyStore,
         bodyMassSync: BodyMassHealthSyncStore, onFinish: @escaping () -> Void) {
        self.settings = settings
        self.notifications = notifications
        self.cardioStore = cardioStore
        self.prayerStore = prayerStore
        self.energyStore = energyStore
        self.bodyMassSync = bodyMassSync
        self.onFinish = onFinish
        _flow = State(initialValue: FirstRunFlow(startingAt: step))
    }

    private var connectedSummary: (summary: String, canWrite: Bool)? {
        if case .connected(let summary, let canWrite) = outcome { return (summary, canWrite) }
        return nil
    }

    private var isConnected: Bool { connectedSummary != nil || settings.configuration != nil }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        plate
                        pips
                    }
                    .padding(.horizontal, 16).padding(.vertical, 24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background {
            // A background never takes part in layout, so the filled image
            // cannot widen the plate beyond the screen.
            GeometryReader { proxy in
                Image("WorldClosedGate")
                    .resizable().interpolation(.none).scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .overlay(Color.black.opacity(0.55))
            }
            .background(IronroadStyle.background)
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
        .accessibilityAddTraits(.isModal)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: flow.step)
    }

    private var plate: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch flow.step {
            case .welcome: welcomePlate
            case .connect: connectPlate
            case .alerts: alertsPlate
            case .health: healthPlate
            case .ready: readyPlate
            }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CelebrationPalette.card)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(CelebrationPalette.bronze, lineWidth: 2))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .background(RoundedRectangle(cornerRadius: 8).fill(CelebrationPalette.outerRing).padding(-2))
        .shadow(color: .black.opacity(0.65), radius: 20, y: 14)
        .id(flow.step)
        .transition(reduceMotion ? .identity : .opacity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.firstRun.\(identifier(for: flow.step))")
    }

    private func identifier(for step: FirstRunStep) -> String {
        switch step {
        case .welcome: "welcome"
        case .connect: "connect"
        case .alerts: "alerts"
        case .health: "health"
        case .ready: "ready"
        }
    }

    // MARK: Plates

    private var welcomePlate: some View {
        Group {
            title(FirstRunCopy.welcomeTitle)
            body(FirstRunCopy.welcomeBody)
            primary(FirstRunCopy.welcomeAction) { advance() }
        }
    }

    @ViewBuilder private var connectPlate: some View {
        title(FirstRunCopy.connectTitle)
        if showsNoCode {
            body(FirstRunCopy.noCodeBody)
            primary(FirstRunCopy.continueAction) { advance(connected: false) }
        } else if let connected = connectedSummary {
            Text(connected.summary)
                .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.progress)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phone.firstRun.result")
            if let hevyConfigured {
                body(hevyConfigured ? FirstRunCopy.hevyLinked : FirstRunCopy.hevyMissing)
            }
            if !connected.canWrite { body(FirstRunCopy.readOnlyCode) }
            primary(FirstRunCopy.continueAction) { advance(connected: true) }
        } else {
            body(FirstRunCopy.connectBody)
            TextField(FirstRunCopy.connectFieldPlaceholder, text: $code)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.cream)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($codeFocused)
                .onSubmit { connect() }
                .padding(10)
                .background(IronroadStyle.inset)
                .overlay(Rectangle().strokeBorder(CelebrationPalette.shade, lineWidth: 2))
                .accessibilityIdentifier("phone.firstRun.code")
            if case .failed(let message) = outcome {
                Text(message)
                    .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.decayText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.firstRun.error")
            }
            PasteButton(payloadType: String.self) { strings in
                code = strings.first ?? ""
                connect()
            }
            .labelStyle(.titleOnly)
            .buttonBorderShape(.roundedRectangle(radius: 4))
            .tint(CelebrationPalette.selected)
            .accessibilityLabel(FirstRunCopy.connectPaste)
            .accessibilityIdentifier("phone.firstRun.primary")
            secondary(FirstRunCopy.connectNoCode) { showsNoCode = true }
        }
    }

    private var alertsPlate: some View {
        Group {
            title(FirstRunCopy.alertsTitle)
            body(FirstRunCopy.alertsBody)
            primary(FirstRunCopy.alertsAllow) {
                Task {
                    await notifications.requestPermissionFromUser()
                    advance()
                }
            }
            secondary(FirstRunCopy.notNow) { advance() }
        }
    }

    private var healthPlate: some View {
        Group {
            title(FirstRunCopy.healthTitle)
            body(FirstRunCopy.healthBody)
            healthRow(.activity, FirstRunCopy.healthActivity, id: "activity")
            healthRow(.mindful, FirstRunCopy.healthMindful, id: "mindful")
            healthRow(.sleep, FirstRunCopy.healthSleep, id: "sleep")
            healthRow(.weighIns, FirstRunCopy.healthWeighIns, id: "weigh-ins")
            primary(FirstRunCopy.healthAsk) { askHealth() }
                .disabled(isAskingHealth)
            secondary(FirstRunCopy.notNow) { advance() }
        }
        .onAppear { healthChoice = FirstRunHealthChoice(canWrite: canWrite) }
    }

    private var canWrite: Bool { connectedSummary?.canWrite ?? (settings.writeConfiguration != nil) }

    private func healthRow(_ source: FirstRunHealthSource, _ label: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(
                get: { healthChoice.chosen.contains(source) },
                set: { healthChoice.set(source, on: $0) }
            )) {
                Text(label).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(IronroadStyle.progress)
            .disabled(!healthChoice.isAvailable(source))
            .accessibilityIdentifier("phone.firstRun.health.\(id)")
            if !healthChoice.isAvailable(source) {
                Text(FirstRunCopy.healthNeedsFullCode)
                    .font(IronroadStyle.gameFont(size: 13)).foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private var readyPlate: some View {
        Group {
            title(FirstRunCopy.readyTitle)
            body(FirstRunCopy.readyBody)
            primary(FirstRunCopy.readyAction) { onFinish() }
        }
    }

    // MARK: Pieces

    private func title(_ text: String) -> some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: 22)).tracking(1)
            .foregroundStyle(CelebrationPalette.gold)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func body(_ text: String) -> some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: 15))
            .foregroundStyle(IronroadStyle.cream)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func primary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label).multilineTextAlignment(.center) }
            .buttonStyle(CelebrationButtonStyle(kind: .primary, big: true))
            .accessibilityIdentifier("phone.firstRun.primary")
    }

    private func secondary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label).multilineTextAlignment(.center) }
            .buttonStyle(CelebrationButtonStyle(kind: .quiet))
            .accessibilityIdentifier("phone.firstRun.secondary")
    }

    private var pips: some View {
        HStack(spacing: 8) {
            ForEach(Array(FirstRunStep.allCases.enumerated()), id: \.offset) { index, _ in
                Rectangle()
                    .fill(index == flow.pipIndex ? IronroadStyle.progress : CelebrationPalette.empty)
                    .frame(width: 10, height: 10)
                    .overlay(Rectangle().strokeBorder(CelebrationPalette.bronze, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(flow.pipIndex + 1) of \(FirstRunStep.allCases.count)")
    }

    // MARK: Actions

    private func advance(connected: Bool? = nil) {
        flow.advance(connected: connected ?? isConnected,
                     alertsUndecided: notifications.authorizationState == .notDetermined)
        if flow.step != .connect { codeFocused = false }
    }

    /// One Apple sheet for everything chosen, then each store is switched on
    /// in the order Settings would, so none asks again.
    private func askHealth() {
        isAskingHealth = true
        let chosen = healthChoice.orderedChosen
        Task {
            try? await HealthKitFirstRunAuthorizer.requestRead(for: chosen)
            for source in chosen {
                switch source {
                case .activity: await cardioStore.setEnabled(true)
                case .mindful: await prayerStore.enable()
                case .sleep: await energyStore.setSleepRecoveryEnabled(true)
                case .weighIns: await bodyMassSync.setEnabled(true)
                }
            }
            isAskingHealth = false
            advance()
        }
    }

    private func connect() {
        let result = SetupCodeConnector.connect(code, settings: settings)
        outcome = result
        guard case .connected = result else { return }
        code = ""
        codeFocused = false
        Task { await readHevyStatus() }
    }

    /// The same status read the Settings diagnostics make; nothing is shown
    /// when it fails, because a missing line is better than a wrong one.
    private func readHevyStatus() async {
        guard let configuration = settings.configuration else { return }
        do {
            let status = try await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key).workoutSync()
            hevyConfigured = status.configured
        } catch {
            hevyConfigured = nil
        }
    }
}
