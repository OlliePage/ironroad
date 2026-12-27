import Foundation
import IronroadCore
import SwiftUI

/// What the pages of a Health award say your server was sent. Anything in
/// `DerivedAwardRequest` that says something about the player belongs here.
enum HealthAwardCopy {
    static func credited(_ kind: HealthAwardKind) -> String {
        switch kind {
        case .mindfulSession:
            "Credited from a mindful session recorded in Apple Health. Your server gets its ID, start and finish times, the minutes credited and the XP, but not which app recorded it."
        case .mobilitySession:
            "Credited from a mobility session recorded in Apple Health. Your server gets its ID, start and finish times, the minutes credited and the XP, but not which app recorded it."
        case .recordedWorkout:
            "Scored from the heart rate of a workout recorded in Apple Health. The readings were never sent."
        }
    }

    static let mindfulRecord = mindfulRecord(on: DeviceWords.kind)

    static func mindfulRecord(on device: String) -> String {
        "Read from Apple Health on this \(device). The app and device that recorded it stay here. Your server gets the ID, the start and finish times, the minutes credited and the XP."
    }
}

/// The server receipt remains useful even when this device no longer has the
/// original Health record. Opening this page sends the server nothing.
struct PhoneMindfulAwardDetailScreen: View {
    let entry: SkillLedgerEntryPayload
    @ObservedObject var settings: ConnectionSettings
    let sourceConfigurationVersion: Int
    /// On iPad it unfolds inside the history's own list, which scrolls it.
    let isUnderItsRow: Bool
    @AppStorage("ironroad.prayerAwardsEnabled") private var healthEnabled = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var detail: MindfulHealthDetail?
    @State private var message = "Reading the original Health record…"
    @State private var generation = 0
    @Environment(\.shellLayout) private var shellLayout
    private var isPad: Bool { shellLayout.style == .pad }

    init(entry: SkillLedgerEntryPayload, settings: ConnectionSettings,
         sourceConfigurationVersion: Int, healthPreferences: UserDefaults = .standard, isUnderItsRow: Bool = false) {
        self.entry = entry
        self.settings = settings
        self.sourceConfigurationVersion = sourceConfigurationVersion
        self.isUnderItsRow = isUnderItsRow
        _healthEnabled = AppStorage(wrappedValue: false, "ironroad.prayerAwardsEnabled",
                                    store: healthPreferences)
    }

    private var requestKey: String {
        "\(settings.configurationVersion):\(healthEnabled):\(scenePhase == .active)"
    }

    var body: some View {
        Group { if isUnderItsRow { record } else { page } }
            .task(id: requestKey) { await load() }
            .onDisappear { generation &+= 1; detail = nil }
    }

    private var record: some View {
        VStack(alignment: .leading, spacing: isPad ? 12 : 16) {
            if settings.configurationVersion == sourceConfigurationVersion {
                panel("AWARD RECEIPT") {
                    fact("Prayer XP awarded", XPFormat.whole(entry.xp))
                    fact("Occurred", date(entry.occurredAt))
                    fact("Award ID", entry.workoutID)
                    note("This is the XP recorded by Ironroad. The original session duration can differ from credited time because of overlaps, sleep and daily limits.")
                }
                panel("ORIGINAL HEALTH RECORD") {
                    if healthEnabled, let detail {
                        fact("Source app", detail.sourceName)
                        fact("Source bundle", detail.sourceBundle)
                        fact("Started", date(detail.start))
                        fact("Ended", date(detail.end))
                        fact("Duration", duration(detail.end.timeIntervalSince(detail.start)))
                        fact("Health sample ID", detail.sampleID)
                        if let device = detail.device { fact("Device", device) }
                        note(HealthAwardCopy.mindfulRecord)
                    } else if isPad {
                        note(unavailable).accessibilityIdentifier("phone.mindful.health-unavailable")
                    } else {
                        Text(unavailable)
                            .accessibilityIdentifier("phone.mindful.health-unavailable")
                            .font(.system(size: 13)).foregroundStyle(IronroadStyle.muted)
                    }
                }
            } else {
                Text("The connection changed. Return to training history to open an award from the current account.")
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
    }

    private var page: some View {
        ZStack {
            PhoneDestinationBackground()
            ScrollView {
                record.frame(maxWidth: 560).padding(14)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Mindful session")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
        .refreshable { await load() }
    }

    private func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.figure)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .modifier(MindfulPanel(isPad: isPad))
    }

    private var unavailable: String {
        healthEnabled ? message : "Mindful minutes are disabled. Enable them in Settings to inspect the original Health record."
    }

    @ViewBuilder
    private func note(_ text: String) -> some View {
        if isPad {
            Text(text).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
        } else {
            Text(text)
                .font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
        }
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String) -> some View {
        if isPad {
            VStack(alignment: .leading, spacing: 5) {
                IronroadStyle.numberText(label.uppercased(), size: 15).tracking(1).foregroundStyle(IronroadStyle.header)
                    .lineLimit(1)
                IronroadStyle.numberText(value, size: 16).foregroundStyle(IronroadStyle.cream)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        } else { phoneFact(label, value) }
    }

    private func phoneFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 10, weight: .heavy)).foregroundStyle(IronroadStyle.header)
            Text(value).font(.system(size: 14, weight: .medium)).foregroundStyle(IronroadStyle.cream)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func date(_ value: Date) -> String {
        value.formatted(.dateTime.day().month(.abbreviated).year().hour().minute().second().timeZone())
    }

    private func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "Unavailable" }
        let minutes = floor(seconds / 60)
        let remainder = seconds.truncatingRemainder(dividingBy: 60)
        return "\(minutes.formatted(.number.precision(.fractionLength(0)))) min \(remainder.formatted(.number.precision(.fractionLength(0...2)))) sec"
    }

    @MainActor
    private func load() async {
        generation &+= 1
        let ticket = generation
        detail = nil
        guard settings.configurationVersion == sourceConfigurationVersion,
              settings.configuration != nil, healthEnabled, scenePhase == .active else { return }
        let identity = ReadRequestIdentity.current(settings)
        // Same canonical persistence scope as PrayerAwardStore; never search
        // other accounts for a legacy mapping.
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        func isCurrent() -> Bool {
            !Task.isCancelled && generation == ticket && healthEnabled && scenePhase == .active
                && identity == ReadRequestIdentity.current(settings)
                && settings.configurationVersion == sourceConfigurationVersion
        }
        message = "Reading the original Health record…"
        do {
            let persistence = PrayerAwardPersistence()
            let loaded = try await persistence.readForInspection(scope: scope)
            guard isCurrent() else { return }
            guard let document = loaded, document.enabled else {
                message = "The local Health connection or identity record is unavailable. Your saved award receipt is shown above."
                return
            }
            guard let sampleID = MindfulAwardIdentity.sampleID(
                awardID: entry.workoutID, creditedSessions: document.creditedSessions
            ) else {
                message = "This older award has no exact Health record link on this \(DeviceWords.kind). Your saved award receipt is shown above."
                return
            }
            let result = try await HealthKitMindfulClient.shared.detail(sampleID: sampleID)
            guard isCurrent() else { return }
            let latest = try await persistence.readForInspection(scope: scope)
            guard isCurrent() else { return }
            guard latest?.enabled == true else {
                message = "Mindful minutes are disabled for this connection. Your saved award receipt is shown above."
                return
            }
            detail = result
            message = "The original record is unavailable. It may have been removed, be on another device, or Health read access may be disabled. Your saved award receipt is shown above."
        } catch {
            guard isCurrent() else { return }
            message = "The original Health record could not be read. Check Health access in Settings and try again. Your saved award receipt is shown above."
        }
    }
}

private struct MindfulPanel: ViewModifier {
    let isPad: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isPad {
            content.padSkillsCard()
        } else {
            content.stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze,
                                 cornerRadius: 4, seed: 2_930)
        }
    }
}
