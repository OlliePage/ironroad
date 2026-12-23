import IronroadCore
import SwiftUI

struct PhoneBodyMassScreen: View {
    @ObservedObject var store: PhoneBodyMassStore
    var healthSync: BodyMassHealthSyncStore? = nil
    let refresh: () async -> Void
    @Environment(\.locale) private var locale
    @FocusState private var weightFocused: Bool
    @State private var kilogramsText = ""
    @State private var measuredAt = Date()

    var body: some View {
        PhoneSettingsPage(title: "Body weight", identifier: "phone.body-mass.screen") {
            if store.pending != nil || store.storageErrorMessage != nil
                || store.lastConfirmedReading != nil || store.writeError != nil {
                resultSection
            }
            currentStateSection
            if let state = store.snapshot { latestSection(state) }
            if let healthSync { SettingsBodyMassHealthSyncSection(store: healthSync) }
            entrySection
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
            kilogramsText = ""
            measuredAt = Date()
            weightFocused = false
        }
    }

    private var currentStateSection: some View {
        Section("Current average") {
            VStack(alignment: .leading, spacing: 6) {
                if let state = store.snapshot {
                    Text(weight(state.averageKilograms))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(IronroadStyle.cream)
                        .accessibilityIdentifier("phone.body-mass.average")
                    Text(sourceDescription(state))
                        .font(.subheadline)
                    Text("Last saved \(date(state.asOf))")
                        .font(.caption)
                        .foregroundStyle(IronroadStyle.muted)
                } else {
                    Text("Waiting for your recorded weight.")
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .listRowBackground(IronroadStyle.inset)
        }
    }

    private func latestSection(_ state: BodyMassStatePayload) -> some View {
        Section("Latest measurement") {
            VStack(alignment: .leading, spacing: 5) {
                if let latest = state.latest {
                    Text(weight(latest.kilograms))
                        .font(.headline)
                        .accessibilityIdentifier("phone.body-mass.latest")
                    Text("Measured \(date(latest.measuredAt))")
                        .font(.caption)
                        .foregroundStyle(IronroadStyle.muted)
                } else {
                    Text("No measurement used yet.")
                        .foregroundStyle(IronroadStyle.muted)
                }
            }
            .listRowBackground(IronroadStyle.inset)
        }
    }

    private var entrySection: some View {
        Section {
            LabeledContent("Weight (kg)") {
                TextField("e.g. 82.4", text: $kilogramsText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($weightFocused)
                    .accessibilityIdentifier("phone.body-mass.kilograms")
                    .disabled(store.pending != nil)
            }
            .phoneKeyboardField("phone.body-mass.kilograms")
            DatePicker("Measured at", selection: $measuredAt, in: ...Date(),
                       displayedComponents: [.date, .hourAndMinute])
                .accessibilityIdentifier("phone.body-mass.measured-at")
                .disabled(store.pending != nil)
            Button("Record weight") {
                guard let kilograms = PhoneBodyMassFormInput.kilograms(from: kilogramsText, locale: locale) else { return }
                // Capture before scheduling. A queued action from a departing
                // form must not use another connection's active credentials.
                let submission = store.submissionIdentity
                let measurementDate = measuredAt
                weightFocused = false
                Task { await store.save(kilograms: kilograms, measuredAt: measurementDate, submission: submission) }
            }
            .disabled(!store.canStartReading || PhoneBodyMassFormInput.kilograms(from: kilogramsText, locale: locale) == nil)
            .accessibilityIdentifier("phone.body-mass.save")
        } header: {
            Text("Record a measurement")
        } footer: {
            Text("Enter 40–250 kg. Recorded measurements help calculate workout XP.")
        }
        .listRowBackground(IronroadStyle.inset)
    }

    private var resultSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if store.lastConfirmedReading != nil {
                    Text("Weight recorded.")
                        .font(.headline)
                        .accessibilityIdentifier("phone.body-mass.save-status")
                }
                if let pending = store.pending {
                    if !store.pendingIsConfirmed {
                        Text("Waiting for confirmation")
                            .font(.headline)
                        Text("\(weight(pending.request.kilograms)) · \(date(pending.request.measuredAt))")
                            .font(.subheadline)
                        if store.storageErrorMessage == nil {
                            Text("Retry keeps this same measurement.")
                                .font(.footnote)
                                .foregroundStyle(IronroadStyle.muted)
                        }
                    }
                    if store.isSaving { ProgressView("Sending reading…") }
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
                    Button("Retry") { Task { await refresh() } }
                        .buttonStyle(.borderless)
                        .disabled(!store.isActive)
                        .accessibilityIdentifier("phone.body-mass.retry")
                }
                if store.canDiscardRejectedReading {
                    Button("Discard pending attempt") { store.discardRejectedReading() }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("phone.body-mass.discard")
                    Text("This removes the retry on this phone. It does not delete a recorded measurement.")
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
                    Text("Last updated \(date(updated))")
                }
                if store.isLastKnown { Text("Showing saved values.") }
                if store.isLoading { ProgressView("Updating…") }
                if let error = store.readError {
                    Text(error == .transport ? "Couldn't reach the server. Try again later." : error.localizedDescription)
                }
                if let error = store.cacheErrorMessage { Text(error) }
                if store.readError != nil, store.pending == nil, store.storageErrorMessage == nil {
                    Button("Retry") { Task { await refresh() } }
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

    private func sourceDescription(_ state: BodyMassStatePayload) -> String {
        if state.source == .configured { return "Server default" }
        if let latest = state.latest,
           latest.measuredAt <= state.asOf.addingTimeInterval(-state.windowDays * 86_400) {
            return "Using your last recorded weight."
        }
        return "7-day average"
    }

    private func weight(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...3)))) kg"
    }

    private func date(_ value: Date) -> String {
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
