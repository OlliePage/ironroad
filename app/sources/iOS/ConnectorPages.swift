import IronroadCore
import SwiftUI
import UIKit

// Settings › Connectors: everything that Ironroad is joined to, and a page for
// each. An iPhone shows them one over another, and an iPad beside the list.

extension Connector {
    /// The page that its row opens.
    var page: SettingsPage {
        switch self {
        case .apple: .connection
        case .health: .health
        case .hevy: .hevy
        case .watch: .watch
        }
    }

    var detail: String {
        switch self {
        case .apple: SettingsCopy.accountDetail
        case .health: SettingsCopy.healthDetail
        case .hevy: HevyConnectionCopy.counts
        case .watch: SettingsCopy.watchDetail
        }
    }
}

extension SettingsScreen {
    /// A connector whose part of the app is not running is left out.
    var connectors: [Connector] {
        Connector.allCases.filter { connector in
            switch connector {
            case .apple, .watch: true
            case .health: cardioStore != nil || energyStore != nil || prayerStore != nil
            case .hevy: hevySwitch != nil || hevyConnection != nil
            }
        }
    }

    /// What is on one of the pages in Connectors, on either device.
    @ViewBuilder
    func connectorPage(_ page: SettingsPage, form: SettingsForm, isWide: Bool, onConnected: @escaping () -> Void,
                       onSaved: @escaping () -> Void = {}) -> some View {
        switch page {
        case .connectors: ConnectorsPage(screen: self, form: form)
        case .connection: AccountPage(settings: settings, form: form, onConnected: onConnected, onSaved: onSaved)
        case .health: HealthPage(screen: self, form: form)
        case .hevy: HevyPage(screen: self)
        case .watch: WatchPage(settings: settings, heart: nearbyHeart)
        case .diagnostics: if let skillModel, let syncStatus { MissingPage(skills: skillModel, sync: syncStatus, health: cardioStore) }
        case .heartRates: if let cardioStore { HeartRatesPage(store: cardioStore, entry: form.cardio, isWide: isWide) }
        case .howItCounts: HowItCountsPage(screen: self)
        case .deleteHealth: DeleteHealthPage(screen: self)
        default: EmptyView()
        }
    }
}

// MARK: - The row and the list

/// The first row of Settings, which shows what is behind it.
struct ConnectorsRow: View {
    let connectors: [Connector]
    var isChosen = false
    var gap: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                IronroadStyle.wordsText(SettingsPage.connectors.title, size: 25).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(connectors, id: \.self) { ConnectorMark(connector: $0, size: gap > 0 ? 29 : 34) }
                PhoneLinkChevron().foregroundStyle(IronroadStyle.header).padding(.leading, 5)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(minHeight: 66)
            .background(Color(hex: 0x2B2417).opacity(0.94), in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0xC89A4A), lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 9)
        .padChosen(isChosen, joins: .trailing, gap: gap, cornerRadius: 9)
        .accessibilityIdentifier("phone.settings.connectors")
    }
}

private struct ConnectorsPage: View {
    @Environment(\.scenePhase) private var scenePhase
    let screen: SettingsScreen
    let form: SettingsForm
    @ObservedObject private var settings: ConnectionSettings

    init(screen: SettingsScreen, form: SettingsForm) {
        self.screen = screen
        self.form = form
        settings = screen.settings
    }

    /// The day the photographs are taken on, or now.
    static var today: Date {
        #if DEBUG
        if TrainFixture.board == .choice { return TrainFixture.instant }
        #endif
        return Date()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(screen.connectors, id: \.self) { connector in
                switch connector {
                case .apple: row(connector, account)
                case .health:
                    Following(screen.cardioStore) { cardio in
                        Following(screen.energyStore) { energy in
                            Following(screen.prayerStore) { prayer in
                                let isOn = cardio?.enabled == true || energy?.sleepSwitchIsOn == true || prayer?.isEnabled == true
                                row(connector, isOn ? .on : .off)
                            }
                        }
                    }
                case .hevy: hevy
                case .watch: row(connector, watch)
                }
            }
            if let log = screen.workoutHistory {
                Following(screen.cardioStore) { cardio in
                    Following(screen.hevySwitch) { hevy in
                        LatestIn(log: log, healthIsOn: cardio?.enabled ?? true, hevyIsOn: hevy?.isOn, now: Self.today)
                    }
                }
            }
            if screen.skillModel != nil, screen.syncStatus != nil {
                SettingsCard {
                    SettingsLinkRow(title: SettingsPage.diagnostics.rowTitle, detail: SettingsCopy.missingDetail,
                                    symbol: SettingsPage.diagnostics.symbol, identifier: "phone.settings.workout-diagnostics", height: 56) {
                        form.chosen = .diagnostics
                    }
                }
                .padding(.top, 8)
            }
        }
        .task(id: "\(settings.configurationVersion) \(scenePhase == .active)") {
            await screen.hevyConnection?.refresh()
            await screen.hevySwitch?.refresh()
        }
    }

    private func row(_ connector: Connector, _ state: ConnectorState?, detail: String? = nil) -> some View {
        ConnectorRow(connector: connector, detail: detail ?? connector.detail, state: state) { form.chosen = connector.page }
    }

    private var account: ConnectorState {
        if form.endedWorld != nil || settings.configuration == nil { return .offered(SettingsCopy.signIn) }
        return .standing(settings.isSignedIn ? SettingsCopy.signedIn : SettingsCopy.connected, isGood: true)
    }

    /// Only an iPhone knows the Watch. Nil before it has said.
    private var watch: ConnectorState? {
        settings.watchPresence.map { $0.isPaired ? .on : .standing(SettingsCopy.notPaired, isGood: false) }
    }

    private var hevy: some View {
        Following(screen.hevyConnection) { key in
            Following(screen.hevySwitch) { own in
                switch key?.state {
                case .notConnected: row(.hevy, .offered(SettingsCopy.connect), detail: HevyConnectionCopy.everyLift)
                case .refused: row(.hevy, .offered(SettingsCopy.connect), detail: HevyConnectionCopy.wantsNewKey)
                case .connected, .server: row(.hevy, own?.isOn == false ? .off : .on)
                // Read with a key of the server's own, or it has not said.
                case nil: row(.hevy, own?.isOn.map { $0 ? .on : .off })
                }
            }
        }
    }
}

private enum ConnectorState {
    case standing(String, isGood: Bool)
    /// Not joined yet: the row ends in a button.
    case offered(String)

    static let on = standing(SettingsCopy.on, isGood: true), off = standing(SettingsCopy.off, isGood: false)
}

private struct ConnectorRow: View {
    let connector: Connector
    let detail: String
    let state: ConnectorState?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ConnectorMark(connector: connector, size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    IronroadStyle.wordsText(connector.page.title, size: 23).foregroundStyle(IronroadStyle.cream)
                    IronroadStyle.wordsText(detail, size: 17).foregroundStyle(IronroadStyle.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                switch state {
                case .standing(let words, let isGood):
                    IronroadStyle.wordsText(words, size: 18).foregroundStyle(isGood ? Color(hex: 0x4CE887) : IronroadStyle.muted).fixedSize()
                    chevron
                case .offered(let words):
                    IronroadStyle.wordsText(words, size: 19).foregroundStyle(Color(hex: 0x1A150D)).fixedSize()
                        .padding(.vertical, 9).padding(.horizontal, 11)
                        .background(IronroadStyle.figure, in: RoundedRectangle(cornerRadius: 5))
                case nil: chevron
                }
            }
            .padding(.vertical, 9).padding(.leading, 11).padding(.trailing, 13)
            .frame(minHeight: 70)
            .background(Color(hex: 0x1C1810).opacity(0.92), in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(SettingsDivider.bronze.opacity(0.62), lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 9)
        .accessibilityIdentifier("phone.settings.\(connector.page.rawValue)")
    }

    private var chevron: some View { PhoneLinkChevron().foregroundStyle(IronroadStyle.header) }
}

/// The newest workouts that came from outside, so the player sees them arrive.
private struct LatestIn: View {
    @ObservedObject var log: PhoneAdventureLogViewModel
    let healthIsOn: Bool
    let hevyIsOn: Bool?
    let now: Date

    var body: some View {
        let rows = WorkoutSourceRow.latest(log.workouts, healthIsOn: healthIsOn, hevyIsOn: hevyIsOn)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SettingsHeading(SettingsCopy.latestIn)
                SettingsCard { ForEach(rows) { WorkoutSourceLine(row: $0, now: now) } }
                    .containerIdentifier("settings.sources.latest")
            }
        }
    }
}

/// One workout from another app, and whether that app has been switched off since.
struct WorkoutSourceRow: Identifiable, Equatable {
    let workout: WorkoutSummaryPayload
    let isOff: Bool
    var id: String { workout.id }

    /// `hevyIsOn` is nil for a player with no switch for it, whose workouts are never dimmed.
    static func latest(_ workouts: [WorkoutSummaryPayload], healthIsOn: Bool, hevyIsOn: Bool?) -> [Self] {
        let fromOutside = workouts.filter { $0.logBadge == .health || $0.logBadge == .hevy }
        return fromOutside.sorted { $0.endedAt > $1.endedAt }.prefix(4).map {
            Self(workout: $0, isOff: $0.logBadge == .health ? !healthIsOn : hevyIsOn == false)
        }
    }
}

private struct WorkoutSourceLine: View {
    let row: WorkoutSourceRow
    let now: Date
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(spacing: 8) {
            // A size down on an iPad would be half as large, and there the larger one still fits the row.
            TrainExerciseArt(templateID: row.workout.pictureTemplateID, staysInside: displayScale > 2).frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                IronroadStyle.wordsText(row.workout.title, size: 22).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText(WorkoutLogCopy.dayDone(row.workout.endedAt, now: now), size: 17).foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            IronroadStyle.numberText(XPFormat.whole(row.workout.totalXPIncludingMuscleMemory), size: 22)
                .foregroundStyle(IronroadStyle.figure).fixedSize()
            if let badge = row.workout.importMark() { LogBadgeMark(badge: badge, size: 30) }
        }
        .padding(.leading, 5).padding(.trailing, 12).padding(.vertical, 4)
        .frame(minHeight: 54)
        .opacity(row.isOff ? 0.22 : 1)
        .containerIdentifier("settings.sources.workout.\(row.isOff ? "off" : "on")")
    }
}

/// The head of a connector's page: its mark, and what it is for.
struct ConnectorIntro: View {
    let connector: Connector
    let words: String
    var identifier = ""

    var body: some View {
        HStack(spacing: 14) {
            ConnectorMark(connector: connector, size: 56)
            PadSettingsWords(words, size: 19).accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }
}

/// Opens this app's own page in the system's Settings.
struct SystemSettingsLink: View {
    var words = SettingsCopy.reviewHealthAccess
    @Environment(\.openURL) private var openURL

    var body: some View {
        PadSettingsLink(words: words) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}

// MARK: - Apple Health

private struct HealthPage: View {
    let screen: SettingsScreen
    let form: SettingsForm

    var body: some View {
        ConnectorIntro(connector: .health, words: SettingsCopy.healthIntro)
        SettingsCard {
            if let store = screen.cardioStore { HealthWorkoutsRow(store: store) }
            if let store = screen.energyStore { HealthSleepRow(store: store) }
            if let store = screen.prayerStore { HealthMindfulRow(store: store) }
        }
        // On an iPad, whose own Health has only what iCloud brings it.
        Following(screen.cardioStore) { cardio in
            Following(screen.energyStore) { energy in
                if let note = cardio?.healthSourceNote ?? energy?.healthSourceNote {
                    PadSettingsWords(note, size: 17, colour: IronroadStyle.muted).padding(.horizontal, 4)
                }
            }
        }
        Following(screen.cardioStore) { cardio in
            SettingsCard {
                if cardio?.enabled == true { link(.heartRates, detail: SettingsCopy.heartRatesDetail) }
                link(.howItCounts)
                link(.deleteHealth)
            }
        }
    }

    private func link(_ page: SettingsPage, detail: String? = nil) -> some View {
        SettingsLinkRow(title: page.rowTitle, detail: detail, symbol: page.symbol, identifier: "phone.settings.\(page.rawValue)",
                        height: detail == nil ? 50 : 56) { form.chosen = page }
    }
}

private struct HealthWorkoutsRow: View {
    @ObservedObject var store: CardioAwardStore

    private var detail: String {
        switch store.state {
        case .needsAttention, .unavailable: store.state.title
        default: store.enabled ? WorkoutLogCopy.healthBrings : WorkoutLogCopy.healthIsOff
        }
    }

    var body: some View {
        SettingsSwitchRow(title: SettingsCopy.workouts, detail: detail, symbol: "figure.run", problem: store.errorMessage,
                          identifier: "phone.settings.cardio.toggle", height: 62,
                          isOn: Binding(get: { store.enabled }, set: { on in Task { await store.setEnabled(on) } }))
    }
}

private struct HealthSleepRow: View {
    @ObservedObject var store: RecoveryEnergyStore

    var body: some View {
        SettingsSwitchRow(title: SettingsCopy.sleep, detail: store.sleepSwitchDetail, symbol: "moon", problem: store.errorMessage,
                          identifier: "phone.settings.sleep.toggle", height: 62,
                          isOn: Binding(get: { store.sleepSwitchIsOn }, set: { store.setSleepRecoveryEnabled($0) }))
            .disabled(!store.sleepSettingIsLoaded || store.sleepChangeIsPending)
    }
}

private struct HealthMindfulRow: View {
    @ObservedObject var store: PrayerAwardStore

    var body: some View {
        SettingsSwitchRow(title: SettingsCopy.mindfulMinutes, detail: store.isEnabled ? SettingsCopy.mindfulOn : SettingsCopy.mindfulOff,
                          symbol: "sparkles", problem: store.lastError, identifier: "phone.settings.prayer.toggle", height: 62,
                          isOn: Binding(get: { store.isEnabled }, set: { on in
                              Task { if on { await store.enable() } else { await store.disable() } }
                          }))
    }
}

struct HeartRatesPage: View {
    @ObservedObject var store: CardioAwardStore
    @Bindable var entry: HeartRateEntry
    var isWide = false

    var body: some View {
        let sideBySide = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 14))
        sideBySide {
            HeartRateCard(
                title: SettingsCopy.maximumHeartRate, standing: Self.maximum(store),
                field: SettingsCopy.maximumField, reset: SettingsCopy.maximumReset,
                isManual: store.maximumHeartRateSource == .manual, identifier: "phone.settings.cardio.maximum",
                typed: $entry.maximum) { await store.setMaximumHeartRateOverride($0) }
            HeartRateCard(
                title: SettingsCopy.restingHeartRate, standing: Self.resting(store),
                field: SettingsCopy.restingField, reset: SettingsCopy.restingReset,
                isManual: store.restingHeartRateSource == .manual, identifier: "phone.settings.cardio.resting",
                typed: $entry.resting) { await store.setRestingHeartRateOverride($0) }
        }
        .fixedSize(horizontal: false, vertical: true)
        PadSettingsWords(SettingsCopy.howEffortIsMeasured, size: 17, colour: IronroadStyle.muted).padding(.horizontal, 4)
    }

    private static func maximum(_ store: CardioAwardStore) -> String {
        guard let maximum = store.maximumHeartRate else { return "Not read yet" }
        let figure = "\(Int(maximum.rounded())) bpm"
        guard let source = store.maximumHeartRateSource else { return figure }
        return "\(figure), \(source.title)"
    }

    private static func resting(_ store: CardioAwardStore) -> String {
        guard let resting = store.restingHeartRate else { return "Not read yet" }
        let figure = "\(Int(resting.rounded())) bpm"
        guard let source = store.restingHeartRateSource else { return figure }
        return "\(figure), \(source.title)"
    }
}

private struct HeartRateCard: View {
    let title: String
    let standing: String
    let field: String
    let reset: String
    let isManual: Bool
    let identifier: String
    @Binding var typed: String
    let apply: (Double?) async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PadSettingsLabel(title)
            PadSettingsWords(standing).accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                TextField("", text: $typed)
                    .keyboardType(.numberPad)
                    .submitLabel(.done)
                    .onSubmit(use)
                    .padSettingsField(hint: field, isEmpty: typed.isEmpty)
                    .accessibilityIdentifier("\(identifier)-entry")
                    .phoneKeyboardField("\(identifier)-entry")
                Button(SettingsCopy.use, action: use)
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .frame(width: 64)
                    .disabled(Double(typed) == nil)
                    .accessibilityIdentifier("\(identifier)-use")
            }
            if isManual {
                PadSettingsLink(words: reset) {
                    typed = ""
                    Task { await apply(nil) }
                }
                .accessibilityIdentifier("\(identifier)-reset")
                .padding(.vertical, -8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .settingsSurface()
    }

    private func use() {
        guard let rate = Double(typed) else { return }
        Task { await apply(rate) }
    }
}

private struct HowItCountsPage: View {
    let screen: SettingsScreen

    var body: some View {
        if let store = screen.cardioStore { WorkoutsCount(store: store) }
        Following(screen.energyStore) { store in
            if let store {
                CountCard(SettingsCopy.sleep) {
                    PadSettingsWords(SettingsCopy.sleepRestores)
                    PadSettingsWords(store.sleepDetail, size: 17, colour: IronroadStyle.muted)
                }
            }
        }
        Following(screen.prayerStore) { store in
            if let store {
                CountCard(SettingsCopy.mindfulMinutes) {
                    PadSettingsWords(SettingsCopy.prayerRule)
                    if store.isEnabled {
                        SettingsDivider()
                        PadSettingsFact(name: SettingsCopy.today, value: Self.today(store.todayCreditedMinutes)).padding(.vertical, -13)
                            .accessibilityIdentifier("phone.settings.prayer.today")
                        if let last = store.lastAward {
                            PadSettingsFact(name: SettingsCopy.lastRecorded, value: Self.earned(last)).padding(.vertical, -13)
                                .accessibilityIdentifier("phone.settings.prayer.last")
                        }
                        if HealthKitSleepClient.isRecoveryEnabledInPreferences {
                            PadSettingsWords(SettingsCopy.asleepNotCredited, size: 17, colour: IronroadStyle.muted)
                                .accessibilityIdentifier("phone.settings.prayer.sleep-note")
                        }
                    }
                }
            }
        }
    }

    private static func earned(_ last: PrayerAwardRecordedSummary) -> String {
        "\(Skill.prayer.displayName) +\(XPFormat.whole(last.xp)) base XP · \(minutes(last.sessionMinutes)) min"
    }

    private static func today(_ credited: Double) -> String {
        "\(minutes(credited)) of \(minutes(dailyCeilingMinutes)) minutes credited"
    }

    /// The most minutes a day can ever show as credited: the full-rate cap
    /// plus half of the half-rate minutes (75 under v5).
    private static var dailyCeilingMinutes: Double {
        let constants = ScoringVersion.current.cardio
        return constants.prayerDailyMinuteCap + constants.prayerHalfRateMinutes / 2
    }

    private static func minutes(_ value: Double) -> String { "\(Int(value.rounded()))" }
}

/// How a workout from Apple Health counts, and what the last one came to.
struct WorkoutsCount: View {
    @ObservedObject var store: CardioAwardStore

    var body: some View {
        CountCard(SettingsCopy.workouts) {
            PadSettingsWords(SettingsCopy.howWorkoutsEarn)
            if store.enabled, let last = store.lastRecordedAward {
                SettingsDivider()
                PadSettingsFact(name: SettingsCopy.lastRecorded, value: Self.earned(last)).padding(.vertical, -13)
                    .accessibilityIdentifier("phone.settings.cardio.last")
                if let detail = Self.detail(for: last) {
                    PadSettingsWords(detail, size: PadPanes.Size.caption, colour: IronroadStyle.muted)
                        .accessibilityIdentifier("phone.settings.cardio.last-detail")
                }
            }
            SettingsDivider()
            PadSettingsWords(store.state.detail, size: 17, colour: IronroadStyle.muted)
        }
    }

    private static func earned(_ last: CardioAwardRecordedSummary) -> String {
        "\(last.skill.displayName) +\(XPFormat.whole(last.xp)) base XP"
    }

    /// How the last award was reached: minutes that scored, points, the
    /// median against the maximum, and the minutes in each band, so the
    /// figure can be checked against what Fitness showed for the same
    /// workout.
    private static func detail(for award: CardioAwardRecordedSummary) -> String? {
        // The kilocalorie fallback has no bands, no median and zero points;
        // a "0 points" line under a real award would only mislead.
        guard let points = award.points, let minutes = award.scoredMinutes,
              award.medianIntensityPercent != nil
        else { return nil }
        var parts = [
            "\(Int(minutes.rounded())) min scored",
            "\(Int(points.rounded())) points"
        ]
        if let median = award.medianIntensityPercent, let maximum = award.maximumHeartRate {
            if award.intensityBasis == .reserve, let resting = award.restingHeartRate {
                parts.append(
                    "median \(Int(median.rounded()))% of reserve (rest \(Int(resting.rounded())), max \(Int(maximum.rounded())) bpm)"
                )
            } else {
                parts.append("median \(Int(median.rounded()))% of \(Int(maximum.rounded())) bpm")
            }
        }
        if let bands = award.bandMinutes {
            let minutesByBand = [bands.band1, bands.band2, bands.band3, bands.band4, bands.band5]
                .map { String(Int($0.rounded())) }
                .joined(separator: " / ")
            parts.append("bands 1 to 5: \(minutesByBand) min")
            if bands.belowBands >= 0.5 {
                parts.append("\(Int(bands.belowBands.rounded())) min below band 1")
            }
        }
        return parts.joined(separator: " · ")
    }
}

private struct CountCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PadSettingsWords(title, size: 22, colour: IronroadStyle.figure)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .settingsSurface()
    }
}

private struct DeleteHealthPage: View {
    let screen: SettingsScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([PlayerDataKind.healthWorkouts, .energy, .mindfulness], id: \.self) {
                DataDeletionControl($0, settings: screen.settings, deleted: screen.refreshWorkoutProgress)
            }
            HiddenWorkoutsDeletion(settings: screen.settings)
        }
        .padding(14)
        .settingsSurface()
    }
}

// MARK: - Apple Watch

private struct WatchPage: View {
    @ObservedObject var settings: ConnectionSettings
    let heart: NearbyHeart?
    @Environment(\.watchGrantKeeper) private var keeper

    var body: some View {
        ConnectorIntro(connector: .watch, words: settings.watchPresence?.isPaired == false ? SettingsCopy.watchNotPaired : SettingsCopy.watchIntro)
        if let keeper { SettingsWatchChangesRow(keeper: keeper) }
        if UIDevice.current.userInterfaceIdiom == .pad {
            PadSettingsWords(SettingsCopy.watchOnIPhone, size: 17, colour: IronroadStyle.muted).padding(.horizontal, 4)
        }
        if heart?.isRefused == true {
            VStack(alignment: .leading, spacing: 4) {
                PadSettingsWords(WorkoutLogCopy.bluetoothOff, colour: IronroadStyle.decayText)
                SystemSettingsLink(words: SettingsCopy.openSystemSettings)
            }
            .padding(.horizontal, 4)
        }
    }
}

// MARK: - Something missing?

/// When each connector last brought something, for a workout that has not come.
private struct MissingPage: View {
    @ObservedObject var skills: SkillGridViewModel
    let sync: PhoneWorkoutSyncStatusViewModel
    let health: CardioAwardStore?

    var body: some View {
        PhoneReadStatusView(lastSuccessfulUpdate: skills.lastSuccessfulUpdate, isLoading: skills.isLoading,
                            errorMessage: skills.errorMessage, cacheErrorMessage: skills.cacheErrorMessage)
        Following(health) { health in if let health { healthCard(health) } }
        PhoneWorkoutSyncStatusView(viewModel: sync)
        TrialRecordRow()
    }

    private func healthCard(_ store: CardioAwardStore) -> some View {
        SourceStatusCard(badge: .health, title: WorkoutLogCopy.appleHealth) {
            PadSettingsWords(store.state.title)
            if let last = store.lastRecordedAward {
                SourceStatusFact(name: "Last workout", value: PhoneWorkoutSyncStatusView.formatted(last.occurredAt))
            }
            if store.pendingWorkoutCount > 0 { SourceStatusFact(name: SettingsCopy.waiting, value: "\(store.pendingWorkoutCount)") }
            SystemSettingsLink().padding(.vertical, -8).accessibilityIdentifier("phone.settings.health-access")
        }
    }
}

struct SourceStatusCard<Content: View>: View {
    let badge: LogBadge
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LogBadgeMark(badge: badge, size: 30)
                PadSettingsWords(title, size: 22, colour: IronroadStyle.figure)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .settingsSurface()
    }
}

struct SourceStatusFact: View {
    let name: String
    let value: String
    var body: some View { PadSettingsFact(name: name, value: value).padding(.vertical, -10) }
}
