import IronroadCore
import SwiftUI

/// Settings on iPad: the list on the left, what is chosen in it on the right.
struct PadSettingsPage: View {
    /// The iPhone's screen, with every store it was given. It is drawn itself
    /// when the page is too narrow for two panes.
    let screen: SettingsScreen
    let form: SettingsForm
    /// Changes each time Settings is opened afresh.
    let presentation: UUID
    /// False while another tab is in front, when this page is only kept.
    let isActive: Bool
    @ObservedObject private var settings: ConnectionSettings

    init(screen: SettingsScreen, form: SettingsForm, presentation: UUID, isActive: Bool) {
        #if DEBUG
        self.screen = form.samples?.screen(in: screen, form: form) ?? screen
        #else
        self.screen = screen
        #endif
        self.form = form
        self.presentation = presentation
        self.isActive = isActive
        settings = screen.settings
    }

    var body: some View {
        GeometryReader { proxy in
            let list = screen.list
            if let layout = SettingsPadLayout(size: proxy.size, rows: list.sections.reduce(0) { $0 + $1.rows.count }) {
                PadSettingsPanes(screen: screen, form: form, list: list, layout: layout,
                                 // The shell fades the last of the page, which would eat the pane's own edge.
                                 height: max(0, proxy.size.height - ShellChrome.fadeHeight),
                                 shown: form.chosen ?? list.first(isConnected: settings.configuration != nil),
                                 isActive: isActive)
            } else {
                screen
            }
        }
        // Again whenever Notifications comes to the front, for the iPhone may have changed them.
        .task(id: "\(presentation)-\(settings.configurationVersion)-\(isActive && form.chosen == .notifications)") {
            #if DEBUG
            await form.samples?.start()
            #endif
            await screen.readAlerts()
        }
        // Both may have been changed on the player's iPhone.
        .task(id: isActive) {
            guard isActive else { return }
            await screen.fadingSpeedStore?.refresh()
            await screen.hevySwitch?.refresh()
            await screen.decayPauseStore?.refresh()
        }
        .padRefreshes(isActive) {
            await screen.readAlerts()
            await screen.fadingSpeedStore?.refresh()
            await screen.hevySwitch?.refresh()
            await screen.decayPauseStore?.refresh()
        }
        .onChange(of: isActive) { if !isActive { form.putAway() } }
        .transaction { $0.animation = nil }
    }
}

private struct PadSettingsPanes: View {
    let screen: SettingsScreen
    let form: SettingsForm
    let list: SettingsList
    let layout: SettingsPadLayout
    let height: CGFloat
    let shown: SettingsPage
    let isActive: Bool
    /// The foot of the chosen row, so the pane is tall enough to be joined to it.
    @State private var chosenFoot: CGFloat = 0

    /// The list's scroll covers the gap as well, or its edge would cut the
    /// neck between the chosen row and the pane.
    private var overlap: CGFloat { 2 * PadPanes.outlineWidth }

    var body: some View {
        HStack(alignment: .top, spacing: -overlap) {
            PadSettingsList(screen: screen, form: form, list: list, layout: layout, shown: shown,
                            choose: { form.chosen = $0 }, chosenFoot: $chosenFoot)
                .frame(width: layout.listWidth + layout.gap + overlap)
                .zIndex(1)
            PadSettingsDetail(screen: screen, form: form, page: shown, layout: layout,
                              least: min(height, max(0, chosenFoot + 14)), most: height)
                .frame(width: layout.paneWidth)
                // Each page starts at its own top, not where the last was scrolled to.
                .id(shown)
        }
        .coordinateSpace(.named(PadSettingsList.space))
        .padPageKeys(isActive) { shortcuts }
        .containerIdentifier("pad.settings")
    }

    @ViewBuilder
    private var shortcuts: some View {
        Button("") { move(-1) }.keyboardShortcut(.upArrow, modifiers: [])
        Button("") { move(1) }.keyboardShortcut(.downArrow, modifiers: [])
    }

    private func move(_ steps: Int) {
        if let page = list.page(steps, from: shown) { form.chosen = page }
    }
}

struct PadSettingsList: View {
    nonisolated static let space = "pad.settings"

    let screen: SettingsScreen
    let form: SettingsForm
    let list: SettingsList
    let layout: SettingsPadLayout
    let shown: SettingsPage
    let choose: (SettingsPage) -> Void
    @Binding var chosenFoot: CGFloat
    @Environment(\.openWelcome) private var openWelcome

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    NotSentYetNotice(isPad: true)
                    ForEach(list.sections) { section in
                        IronroadStyle.numberText(section.title, size: PadPanes.Size.body)
                            .foregroundStyle(IronroadStyle.header)
                            .padding(.horizontal, 4)
                            .frame(height: 24).padding(.bottom, 8)
                        VStack(spacing: 0) {
                            ForEach(section.rows, id: \.self) { row in
                                if row != section.rows.first { PadSettingsLine() }
                                rowView(row)
                                    // A little over the row's own height, or the list would
                                    // stop with it in the fade at the page's foot.
                                    .background { Color.clear.padding(.vertical, -24).id(row) }
                            }
                        }
                        .padSettingsStone()
                        .padding(.bottom, 14)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        IronroadStyle.numberText("IRONROAD", size: 17)
                        IronroadStyle.numberText(AppBuildInfo.current.releaseLabel, size: PadPanes.Size.small)
                        IronroadStyle.numberText(AppBuildInfo.current.buildLabel, size: PadPanes.Size.caption)
                        IronroadStyle.wordsText(SettingsCopy.fontCredit, size: PadPanes.Size.caption)
                    }
                    .foregroundStyle(IronroadStyle.muted)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { form.tapBuildNumber() }
                    .accessibilityIdentifier("phone.settings.app-version")
                    if let note = form.developerNote {
                        PadSettingsWords(note, size: PadPanes.Size.small, colour: IronroadStyle.muted).padding(.horizontal, 4)
                    }
                    #if DEBUG
                    VStack(spacing: 0) { rowView(.page(.avatarLab)) }
                        .padSettingsStone().padding(.top, 14)
                    #endif
                }
                .frame(width: layout.listWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("phone.settings.screen")
            // Opening on a row far down puts it well inside the list. After that
            // the list moves only for a row the arrow keys took out of sight.
            .onAppear { scroll.scrollTo(SettingsRow.page(shown), anchor: .center) }
            .onChange(of: shown) { _, page in scroll.scrollTo(SettingsRow.page(page)) }
        }
    }

    @ViewBuilder
    private func rowView(_ row: SettingsRow) -> some View {
        switch row {
        case .page(let page):
            Group {
                switch page {
                case .sleep: if let store = screen.energyStore { PadSleepRow(store: store, row: base(page)) }
                case .mindfulness: if let store = screen.prayerStore { PadMindfulnessRow(store: store, row: base(page)) }
                case .fadingSpeed:
                    if let store = screen.fadingSpeedStore {
                        SettingsFadingSpeedRow(store: store) { detail in
                            var row = base(page)
                            row.detail = detail
                            return row
                        }
                    }
                case .decay: if let store = screen.decayPauseStore { PadDecayRow(store: store, row: base(page)) }
                default: base(page)
                }
            }
            .onGeometryChange(for: CGFloat?.self) { [shown] in
                page == shown ? $0.frame(in: .named(Self.space)).maxY : nil
            } action: { foot in
                if let foot { chosenFoot = foot }
            }
            .zIndex(page == shown ? 1 : 0)
        case .sound: PadSoundRow(settings: screen.settings, height: layout.rowHeight)
        case .lockScreenPanel:
            if let panel = screen.lockScreenPanel { SettingsLockScreenPanelRow(panel: panel, padHeight: layout.rowHeight) }
        // The iPhone's switches. An iPad has no Watch and cannot vibrate, so its list never holds them.
        case .padHeart, .vibration: EmptyView()
        case .welcome:
            PadSettingsRow(title: SettingsCopy.welcomeTitle, detail: SettingsCopy.welcomeDetail, symbol: "play",
                           height: layout.rowHeight, open: { openWelcome() })
                .accessibilityIdentifier("phone.settings.welcome")
        }
    }

    private func base(_ page: SettingsPage) -> PadSettingsRow {
        #if DEBUG
        let detail = page == .avatarLab ? SettingsScreen.avatarLabDetail : screen.detail(of: page)
        #else
        let detail = screen.detail(of: page)
        #endif
        return PadSettingsRow(title: page.title, detail: detail, symbol: page.symbol, height: layout.rowHeight,
                              identifier: (page.isPhonePage ? "phone.settings." : "pad.settings.") + page.rawValue,
                              isChosen: page == shown, gap: layout.gap, open: { choose(page) })
    }
}

/// A row of the list. Its words choose it; a switch at its end works by
/// itself and leaves what is open where it is.
struct PadSettingsRow: View {
    struct Switch {
        let isOn: Binding<Bool>
        var isDisabled = false
        let identifier: String
    }

    let title: String
    var detail: String
    let symbol: String
    let height: CGFloat
    var identifier: String?
    var isChosen = false
    var gap = PadPanes.gap
    /// What went wrong with the switch, where the finger just was.
    var error: String?
    var control: Switch?
    let open: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            if let open {
                Button(action: open) { label }
                    .buttonStyle(.plain)
                    .padHover()
                    .accessibilityIdentifier(identifier ?? "")
            } else {
                label
            }
            if let control {
                Toggle(isOn: control.isOn) {}
                    .toggleStyle(PadSettingsSwitchStyle()).fixedSize()
                    .disabled(control.isDisabled)
                    .accessibilityIdentifier(control.identifier)
                    .padding(.trailing, 14)
            }
        }
        .background(isChosen ? Color(red: 0.14, green: 0.16, blue: 0.12) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .padChosen(isChosen, joins: .trailing, gap: gap)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsPreferenceLabel(title: title, detail: detail, icon: symbol,
                                    titleColour: isChosen ? IronroadStyle.figure : IronroadStyle.cream)
            if let error {
                PadSettingsWords(error, size: PadPanes.Size.caption, colour: IronroadStyle.decayText)
                    .padding(.leading, 42)
            }
        }
        .padding(.leading, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct PadSleepRow: View {
    @ObservedObject var store: RecoveryEnergyStore
    var row: PadSettingsRow

    var body: some View {
        var row = row
        row.detail = store.sleepSwitchDetail
        row.error = store.errorMessage
        row.control = .init(isOn: Binding(get: { store.sleepSwitchIsOn }, set: { store.setSleepRecoveryEnabled($0) }),
                            isDisabled: !store.sleepSettingIsLoaded || store.sleepChangeIsPending,
                            identifier: "phone.settings.sleep.toggle")
        return row
    }
}

private struct PadMindfulnessRow: View {
    @ObservedObject var store: PrayerAwardStore
    var row: PadSettingsRow

    var body: some View {
        var row = row
        row.detail = SettingsCopy.mindfulnessDetail
        row.error = store.lastError
        row.control = .init(isOn: Binding(get: { store.isEnabled }, set: { on in
            Task { if on { await store.enable() } else { await store.disable() } }
        }), identifier: "phone.settings.prayer.toggle")
        return row
    }
}

private struct PadDecayRow: View {
    @ObservedObject var store: PhoneDecayPauseStore
    var row: PadSettingsRow

    var body: some View {
        var row = row
        row.detail = SettingsDecayPauseSection.allowance(store.snapshot)
        row.error = store.errorMessage
        row.control = .init(isOn: Binding(get: { store.snapshot?.active != nil }, set: { paused in
            Task { if paused { await store.start() } else { await store.end() } }
        }), isDisabled: store.isSaving, identifier: "phone.settings.decay.toggle")
        return row
    }
}

private struct PadSoundRow: View {
    @ObservedObject var settings: ConnectionSettings
    let height: CGFloat

    var body: some View {
        PadSettingsRow(title: DiaryCopy.celebrationSoundsSetting, detail: DiaryCopy.celebrationSoundsSettingSubtitle,
                       symbol: "sparkles", height: height,
                       control: .init(isOn: Binding(get: { settings.soundsEnabled }, set: settings.setSoundsEnabled),
                                      identifier: "phone.settings.celebration-sounds"),
                       open: nil)
    }
}
