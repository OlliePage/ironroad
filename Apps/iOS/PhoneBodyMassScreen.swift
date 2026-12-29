import IronroadCore
import SwiftUI

struct PhoneBodyMassScreen: View {
    @ObservedObject var store: PhoneBodyMassStore
    var healthSync: BodyMassHealthSyncStore? = nil
    let refresh: () async -> Void
    @Environment(\.locale) private var locale
    @FocusState private var weightFocused: Bool
    /// The weight being typed, held by the root screen while Settings is open
    /// so that it survives the window changing shape.
    var entry: WeightEntry? = nil
    /// Nil where there is no server to ask for the weigh-ins it keeps.
    var settings: ConnectionSettings? = nil
    @State private var ownEntry = WeightEntry()
    private var form: WeightEntry { entry ?? ownEntry }

    var body: some View {
        PhoneSettingsPage(title: SettingsPage.bodyWeight.title, identifier: "phone.body-mass.screen") {
            if store.pending != nil || store.storageErrorMessage != nil
                || store.lastConfirmedReading != nil || store.writeError != nil {
                resultSection
            }
            currentStateSection
            if let state = store.snapshot { latestSection(state) }
            if let healthSync { SettingsBodyMassHealthSyncSection(store: healthSync) }
            entrySection
            if let settings {
                Section { WeighInList(settings: settings, weights: store, deleted: refresh) }
                    .listRowBackground(IronroadStyle.inset)
            }
            readStatusSection
        }
        .scrollContentBackground(.hidden)
        .background { PhoneDestinationBackground() }
        .tint(IronroadStyle.figure)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { weightFocused = false }
                    .accessibilityIdentifier("phone.body-mass.keyboard-done")
            }
        }
        .task { await refresh() }
        .refreshable { await refresh() }
        .onChange(of: store.connectionIdentity) { _, _ in
            form.reset()
            weightFocused = false
        }
    }

    private var currentStateSection: some View {
        Section(SettingsCopy.currentAverage) {
            VStack(alignment: .leading, spacing: 6) {
                if let state = store.snapshot {
                    Text(Self.weight(state.averageKilograms))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.body-mass.average")
                    Text(Self.sourceDescription(state))
                        .font(.subheadline)
                    Text(Self.lastSaved(state))
                        .font(.caption)
                        .foregroundStyle(IronroadStyle.muted)
                } else {
                    Text(SettingsCopy.waitingForWeight)
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .listRowBackground(IronroadStyle.inset)
        }
    }

    private func latestSection(_ state: BodyMassStatePayload) -> some View {
        Section(SettingsCopy.latestMeasurement) {
            VStack(alignment: .leading, spacing: 5) {
                if let latest = state.latest {
                    Text(Self.weight(latest.kilograms))
                        .font(.headline)
                        .accessibilityIdentifier("phone.body-mass.latest")
                    Text(Self.measured(latest.measuredAt))
                        .font(.caption)
                        .foregroundStyle(IronroadStyle.muted)
                } else {
                    Text(SettingsCopy.noMeasurement)
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .listRowBackground(IronroadStyle.inset)
        }
    }

    @ViewBuilder
    private var entrySection: some View {
        @Bindable var form = form
        Section {
            LabeledContent(SettingsCopy.weightField) {
                TextField(SettingsCopy.weightExample, text: $form.kilogramsText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($weightFocused)
                    .accessibilityIdentifier("phone.body-mass.kilograms")
                    .disabled(store.pending != nil)
            }
            .phoneKeyboardField("phone.body-mass.kilograms")
            DatePicker(SettingsCopy.measuredAt, selection: $form.phoneMeasuredAt, in: ...Date(),
                       displayedComponents: [.date, .hourAndMinute])
                .accessibilityIdentifier("phone.body-mass.measured-at")
                .disabled(store.pending != nil)
            Button(SettingsCopy.recordWeight) {
                guard let kilograms = PhoneBodyMassFormInput.kilograms(from: form.kilogramsText, locale: locale) else { return }
                // Capture before scheduling. A queued action from a departing
                // form must not use another connection's active credentials.
                let submission = store.submissionIdentity
                let measurementDate = form.phoneMeasuredAt
                weightFocused = false
                Task { await store.save(kilograms: kilograms, measuredAt: measurementDate, submission: submission) }
            }
            .disabled(!store.canStartReading || PhoneBodyMassFormInput.kilograms(from: form.kilogramsText, locale: locale) == nil)
            .settingsRowButton()
            .accessibilityIdentifier("phone.body-mass.save")
        } header: {
            Text(SettingsCopy.recordMeasurement)
        } footer: {
            Text(SettingsCopy.weightRule)
        }
        .listRowBackground(IronroadStyle.inset)
    }

    private var resultSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if store.lastConfirmedReading != nil {
                    Text(SettingsCopy.weightRecorded)
                        .font(.headline)
                        .accessibilityIdentifier("phone.body-mass.save-status")
                }
                if let pending = store.pending {
                    if !store.pendingIsConfirmed {
                        Text(SettingsCopy.waitingForConfirmation)
                            .font(.headline)
                        Text(Self.reading(pending.request))
                            .font(.subheadline)
                        if store.storageErrorMessage == nil {
                            Text(SettingsCopy.retryKeeps)
                                .font(.footnote)
                                .foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    if store.isSaving { ProgressView(SettingsCopy.sendingReading) }
                }
                if let error = store.writeError {
                    Text(error.localizedDescription)
                        .font(.footnote)
                }
                if let error = store.storageErrorMessage {
                    Text(error).font(.footnote)
                }
                if (store.pending != nil || store.storageErrorMessage != nil), !store.isSaving {
                    // Two buttons in one list row: without a style of their
                    // own, a touch on either presses both.
                    Button(SettingsCopy.retry) { Task { await refresh() } }
                        .settingsRowButton()
                        .disabled(!store.isActive)
                        .accessibilityIdentifier("phone.body-mass.retry")
                }
                if store.canDiscardRejectedReading {
                    Button(SettingsCopy.discard) { store.discardRejectedReading() }
                        .settingsRowButton(.quiet)
                        .accessibilityIdentifier("phone.body-mass.discard")
                    Text(SettingsCopy.discardExplained(on: DeviceWords.plainKind))
                        .font(.caption)
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .containerIdentifier("phone.body-mass.pending")
            .listRowBackground(IronroadStyle.inset)
        }
    }

    private var readStatusSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 5) {
                if let updated = store.lastSuccessfulUpdate {
                    Text(Self.lastUpdated(updated))
                }
                if store.isLastKnown { Text(SettingsCopy.showingSaved) }
                if store.isLoading { ProgressView(SettingsCopy.updating) }
                if let error = store.readError {
                    Text(Self.words(for: error))
                }
                if let error = store.cacheErrorMessage { Text(error) }
                if store.readError != nil, store.pending == nil, store.storageErrorMessage == nil {
                    Button(SettingsCopy.retry) { Task { await refresh() } }
                        .settingsRowButton(.quiet)
                        .disabled(!store.isActive)
                        .accessibilityIdentifier("phone.body-mass.retry")
                }
            }
            .font(.footnote)
            .foregroundStyle(IronroadStyle.muted)
            .accessibilityIdentifier("phone.body-mass.read-status")
            .listRowBackground(IronroadStyle.inset)
        }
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
