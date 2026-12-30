import IronroadCore
import SwiftUI

struct PhoneBodyMassScreen: View {
    @ObservedObject var store: PhoneBodyMassStore
    var healthSync: BodyMassHealthSyncStore? = nil
    let refresh: () async -> Void
    /// The weight being typed, held by the root screen while Settings is open
    /// so that it survives the window changing shape.
    var entry: WeightEntry? = nil
    /// Nil where there is no server to ask for the weigh-ins it keeps.
    var settings: ConnectionSettings? = nil
    @State private var ownEntry = WeightEntry()

    var body: some View {
        PhoneSettingsPage(title: SettingsPage.bodyWeight.title, identifier: "phone.body-mass.screen") {
            PadSettingsBodyWeight(store: store, healthSync: healthSync, settings: settings, entry: entry ?? ownEntry,
                                  layout: .phone, touched: {}, refresh: refresh)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .accessibilityIdentifier("phone.body-mass.keyboard-done")
            }
        }
        .refreshable { await refresh() }
    }

    static func lastSaved(_ state: BodyMassStatePayload) -> String { "Last saved \(date(state.asOf))" }
    static func taken(_ weighIn: WeighInsPayload.WeighIn) -> String {
        "\(date(weighIn.measuredAt)) · \(weighIn.source == .healthKit ? WorkoutLogCopy.appleHealth : SettingsCopy.typedIn)"
    }
    static func measured(_ time: Date) -> String { "Measured \(date(time))" }
    static func lastUpdated(_ time: Date) -> String { "Last updated \(date(time))" }
    static func reading(_ request: BodyMassReadingRequest) -> String {
        "\(weight(request.kilograms)) · \(date(request.measuredAt))"
    }
    static func words(for error: BodyMassClientError) -> String {
        error == .transport ? SettingsCopy.unreachable : error.localizedDescription
    }

    static func sourceDescription(_ state: BodyMassStatePayload) -> String {
        if state.source == .configured { return "Server default" }
        if let latest = state.latest,
           latest.measuredAt <= state.asOf.addingTimeInterval(-state.windowDays * 86_400) {
            return "Using your last recorded weight."
        }
        return "7-day average"
    }

    static func weight(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...3)))) kg"
    }

    static func date(_ value: Date) -> String {
        value.formatted(date: .abbreviated, time: .shortened)
    }
}

enum PhoneBodyMassFormInput {
    static func kilograms(from text: String, locale: Locale) -> Double? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = input.components(separatedBy: locale.decimalSeparator ?? ".")
        guard (1...2).contains(components.count), components.allSatisfy({ part in
            !part.isEmpty && part.utf8.allSatisfy { (48...57).contains($0) }
        }), let value = Double(components.joined(separator: ".")), BodyMass.validate(kilograms: value) else { return nil }
        return value
    }
}
