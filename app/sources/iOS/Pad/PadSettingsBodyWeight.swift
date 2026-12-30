import IronroadCore
import SwiftUI

/// Body weight, on iPhone and iPad: where it stands, where it comes from, and a place to
/// record another reading, with a month standing open beside it where there is room.
struct PadSettingsBodyWeight: View {
    @ObservedObject var store: PhoneBodyMassStore
    let healthSync: BodyMassHealthSyncStore?
    /// Nil where there is no server to ask for the weigh-ins it keeps.
    let settings: ConnectionSettings?
    @Bindable var entry: WeightEntry
    let layout: SettingsPadLayout
    /// Something was typed or picked, so this page is now the player's own choice.
    let touched: () -> Void
    let refresh: () async -> Void
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    private typealias Words = PhoneBodyMassScreen

    var body: some View {
        if store.pending != nil || store.storageErrorMessage != nil
            || store.lastConfirmedReading != nil || store.writeError != nil {
            result
        }
        HStack(alignment: .top, spacing: 14) {
            average
            latest
        }
        .fixedSize(horizontal: false, vertical: true)
        if let healthSync { PadWeighInsCard(store: healthSync, spacing: layout.isLow ? 8 : 12) }
        recordCard
        if let settings { WeighInList(settings: settings, weights: store, deleted: refresh).padSettingsCard(padding: layout.panePadding) }
        readStatus
            .task { await refresh() }
            .onChange(of: store.connectionIdentity) { entry.reset() }
            // The page stays open here after a reading is taken, so the next
            // one starts from an empty box and the time it then is.
            .onChange(of: store.lastConfirmedReading, initial: true) { _, confirmed in entry.wasConfirmed(confirmed?.readingID) }
    }

    private var figureSize: CGFloat { layout.paneWidth >= 480 && !layout.isLow ? 40 : 32 }

    private var resultSpacing: CGFloat { layout.isLow ? 3 : 6 }

    /// The weights under the two labels stay level: one line each, or in the
    /// narrowest pane, where the longer needs a second, room for two in both.
    @ViewBuilder
    private func resultLabel(_ words: String) -> some View {
        if layout.paneWidth < 340 {
            PadSettingsLabel(words).frame(minHeight: 36, alignment: .bottomLeading)
        } else {
            PadSettingsLabel(words).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var average: some View {
        VStack(alignment: .leading, spacing: resultSpacing) {
            resultLabel(SettingsCopy.currentAverage)
            if let state = store.snapshot {
                PadSettingsWords(Words.weight(state.averageKilograms), size: figureSize, colour: IronroadStyle.figure)
                    .accessibilityIdentifier("phone.body-mass.average")
                PadSettingsWords(Words.sourceDescription(state))
                PadSettingsWords(Words.lastSaved(state), size: PadPanes.Size.caption, colour: IronroadStyle.muted)
            } else {
                PadSettingsWords(SettingsCopy.waitingForWeight, colour: IronroadStyle.muted)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padSettingsCard(padding: layout.panePadding)
    }

    @ViewBuilder
    private var latest: some View {
        if let state = store.snapshot {
            VStack(alignment: .leading, spacing: resultSpacing) {
                resultLabel(SettingsCopy.latestMeasurement)
                if let latest = state.latest {
                    PadSettingsWords(Words.weight(latest.kilograms), size: figureSize, colour: IronroadStyle.figure)
                        .accessibilityIdentifier("phone.body-mass.latest")
                    Spacer(minLength: 0)
                    PadSettingsWords(Words.measured(latest.measuredAt), size: PadPanes.Size.caption, colour: IronroadStyle.muted)
                } else {
                    PadSettingsWords(SettingsCopy.noMeasurement, colour: IronroadStyle.muted)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padSettingsCard(padding: layout.panePadding)
        }
    }

    // MARK: Recording a measurement

    private var showsMonth: Bool { layout.showsMonth || entry.showsMonth }
    private var hasMonthBeside: Bool { layout.showsMonth && layout.paneWidth >= SettingsPadLayout.monthBeside }

    @ViewBuilder
    private var recordCard: some View {
        Group {
            if hasMonthBeside {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        PadSettingsLabel(SettingsCopy.recordMeasurement)
                        PadSettingsWords(SettingsCopy.weightField)
                        weightField
                        PadSettingsWords(SettingsCopy.measuredAt).padding(.top, 4)
                        chips
                        Spacer(minLength: 12)
                        recordButton
                        rule
                    }
                    .frame(width: 284)
                    Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.5)).frame(width: 1)
                    month
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    PadSettingsLabel(SettingsCopy.recordMeasurement)
                    if layout.isLow, layout.hasTwoColumns {
                        // One line, so the button under it is in view without scrolling.
                        HStack(spacing: 10) {
                            name(SettingsCopy.weightField)
                            weightField.frame(minWidth: 90)
                            name(SettingsCopy.measuredAt).padding(.leading, 6)
                            chips
                        }
                    } else {
                        HStack(spacing: 14) {
                            name(SettingsCopy.weightField)
                            Spacer(minLength: 0)
                            weightField.frame(maxWidth: 210)
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 14) {
                                name(SettingsCopy.measuredAt)
                                Spacer(minLength: 0)
                                chips
                            }
                            VStack(alignment: .leading, spacing: 8) { name(SettingsCopy.measuredAt); chips }
                        }
                    }
                    if showsMonth {
                        PadSettingsLine()
                        month
                    }
                    recordButton
                    rule
                }
            }
        }
        .padSettingsCard(padding: layout.panePadding, fills: showsMonth)
        .disabled(store.pending != nil)
    }

    private func name(_ words: String) -> some View {
        IronroadStyle.numberText(words, size: PadPanes.Size.body).foregroundStyle(IronroadStyle.cream).fixedSize()
    }

    private var weightField: some View {
        TextField("", text: $entry.kilogramsText)
            .keyboardType(.decimalPad)
            .submitLabel(.done)
            .onSubmit(record)
            .padSettingsField(hint: SettingsCopy.weightExample, isEmpty: entry.kilogramsText.isEmpty)
            .accessibilityIdentifier("phone.body-mass.kilograms")
            .phoneKeyboardField("phone.body-mass.kilograms")
            .onChange(of: entry.kilogramsText) { _, text in if !text.isEmpty { touched() } }
    }

    private var chips: some View {
        // Until a time is picked it is the time now, and says so.
        TimelineView(.everyMinute) { context in
            let measuredAt = entry.measuredAt(now: context.date)
            HStack(spacing: 8) {
                Button { entry.showsMonth.toggle(); touched() } label: {
                    chip(measuredAt.formatted(date: .abbreviated, time: .omitted)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                // The month already stands open under it.
                .allowsHitTesting(!layout.showsMonth)
                .accessibilityIdentifier("pad.settings.weight.date")
                chip(measuredAt.formatted(date: .omitted, time: .shortened))
                    .overlay { clock(measuredAt) }
                    .padHover(cornerRadius: 5)
            }
            .fixedSize()
        }
    }

    private func chip(_ words: String) -> some View {
        IronroadStyle.numberText(words, size: PadPanes.Size.body)
            .foregroundStyle(IronroadStyle.cream)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.phoneBronze, lineWidth: 1)
                .allowsHitTesting(false))
    }

    /// The system's own time picker, which can be typed into as well as
    /// turned. It draws itself in the system's font, so the chip under it is
    /// what is seen and it only takes the touch.
    private func clock(_ measuredAt: Date) -> some View {
        DatePicker(SettingsCopy.measuredAt,
                   selection: Binding(get: { measuredAt }, set: { entry.pick($0); touched() }),
                   in: ...Date(), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
            .scaleEffect(x: 1.2, y: 1.3)
            .opacity(0.02)
            .accessibilityIdentifier("phone.body-mass.measured-at")
    }

    private var month: some View {
        PadMonthCalendar(chosen: entry.measuredAt(now: Date()), month: $entry.month) { day in
            entry.pick(MonthGrid.moment(on: day, at: entry.measuredAt(now: Date()), latest: Date(), calendar: calendar))
            touched()
        }
    }

    private var recordButton: some View {
        Button(SettingsCopy.recordWeight, action: record)
            .buttonStyle(SettingsButtonStyle())
            .disabled(!store.canStartReading || kilograms == nil)
            .accessibilityIdentifier("phone.body-mass.save")
    }

    private var rule: some View {
        PadSettingsWords(SettingsCopy.weightRule, size: PadPanes.Size.caption, colour: IronroadStyle.muted)
    }

    private var kilograms: Double? { PhoneBodyMassFormInput.kilograms(from: entry.kilogramsText, locale: locale) }

    private func record() {
        guard store.canStartReading, let kilograms else { return }
        // Capture before scheduling. A queued action from a departing
        // form must not use another connection's active credentials.
        let submission = store.submissionIdentity
        let measuredAt = entry.measuredAt(now: Date())
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let id = BodyMassReadings.newReadingID()
        entry.sentReadingID = id
        Task { await store.save(kilograms: kilograms, measuredAt: measuredAt, submission: submission, readingID: id) }
    }

    // MARK: What became of it

    private var result: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.lastConfirmedReading != nil {
                PadSettingsWords(SettingsCopy.weightRecorded, size: PadPanes.Size.button, colour: IronroadStyle.progress)
                    .accessibilityIdentifier("phone.body-mass.save-status")
            }
            if let pending = store.pending {
                if !store.pendingIsConfirmed {
                    PadSettingsWords(SettingsCopy.waitingForConfirmation, size: PadPanes.Size.button)
                    PadSettingsWords(Words.reading(pending.request))
                    if store.storageErrorMessage == nil {
                        PadSettingsWords(SettingsCopy.retryKeeps, size: PadPanes.Size.small, colour: IronroadStyle.muted)
                    }
                }
                if store.isSaving { PadSettingsWords(SettingsCopy.sendingReading, colour: IronroadStyle.muted) }
            }
            if let error = store.writeError { PadSettingsWords(error.localizedDescription) }
            if let error = store.storageErrorMessage { PadSettingsWords(error) }
            HStack(spacing: 10) {
                if (store.pending != nil || store.storageErrorMessage != nil), !store.isSaving {
                    Button(SettingsCopy.retry) { Task { await refresh() } }
                        .buttonStyle(SettingsButtonStyle())
                        .disabled(!store.isActive)
                        .accessibilityIdentifier("phone.body-mass.retry")
                }
                if store.canDiscardRejectedReading {
                    Button(SettingsCopy.discard) { store.discardRejectedReading() }
                        .buttonStyle(SettingsButtonStyle(weight: .quiet))
                        .accessibilityIdentifier("phone.body-mass.discard")
                }
            }
            if store.canDiscardRejectedReading {
                PadSettingsWords(SettingsCopy.discardExplained(on: DeviceWords.plainKind),
                                 size: PadPanes.Size.caption, colour: IronroadStyle.muted)
            }
        }
        .padSettingsCard()
        .containerIdentifier("phone.body-mass.pending")
    }

    private var readStatus: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let updated = store.lastSuccessfulUpdate { status(Words.lastUpdated(updated)) }
            if store.isLastKnown { status(SettingsCopy.showingSaved) }
            if store.isLoading { status(SettingsCopy.updating) }
            if let error = store.readError { status(Words.words(for: error)) }
            if let error = store.cacheErrorMessage { status(error) }
            if store.readError != nil, store.pending == nil, store.storageErrorMessage == nil {
                Button(SettingsCopy.retry) { Task { await refresh() } }
                    .buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .frame(width: 120)
                    .disabled(!store.isActive)
                    .accessibilityIdentifier("phone.body-mass.retry")
            }
        }
        .accessibilityIdentifier("phone.body-mass.read-status")
    }

    private func status(_ words: String) -> some View {
        PadSettingsWords(words, size: PadPanes.Size.caption, colour: IronroadStyle.muted)
    }
}

private struct PadWeighInsCard: View {
    @ObservedObject var store: BodyMassHealthSyncStore
    let spacing: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            PadSettingsLabel(SettingsCopy.fromAppleHealth)
            WeighInsSwitchRow(store: store)
            if store.enabled, let recordedAt = store.lastRecordedAt, let kilograms = store.lastRecordedKilograms {
                PadSettingsLine()
                PadSettingsFact(name: SettingsCopy.lastSynced,
                                value: "\(PhoneBodyMassScreen.weight(kilograms)) · \(PhoneBodyMassScreen.date(recordedAt))")
                    .padding(.vertical, -10)
                    .accessibilityIdentifier("phone.settings.body-mass-health.last-synced")
            }
            if store.enabled, store.pendingSampleCount > 0 {
                PadSettingsWords(SettingsCopy.weighInsWaiting(store.pendingSampleCount),
                                 size: PadPanes.Size.caption, colour: IronroadStyle.muted)
                    .accessibilityIdentifier("phone.settings.body-mass-health.pending")
            }
            PadSettingsWords(SettingsCopy.weighInRule, size: PadPanes.Size.small, colour: IronroadStyle.muted)
            if let error = store.errorMessage { PadSettingsWords(error, colour: IronroadStyle.decayText) }
        }
        .padSettingsCard()
    }
}

/// Beside the weight that is typed, never in place of it: either adds a reading to the same week.
private struct WeighInsSwitchRow: View {
    @ObservedObject var store: BodyMassHealthSyncStore

    var body: some View {
        SettingsSwitchRow(title: SettingsCopy.weighIns, detail: store.state.title, symbol: "scalemass",
                          identifier: "phone.settings.body-mass-health.toggle",
                          isOn: Binding(get: { store.enabled }, set: { on in Task { await store.setEnabled(on) } }))
    }
}

/// A month that stands open on the page. Days to come cannot be chosen.
struct PadMonthCalendar: View {
    let chosen: Date
    /// Nil shows the chosen day's own month.
    @Binding var month: Date?
    let pick: (Date) -> Void
    @Environment(\.calendar) private var calendar

    var body: some View {
        let now = Date()
        let grid = MonthGrid(containing: month ?? chosen, calendar: calendar)
        VStack(spacing: 3) {
            HStack(spacing: 0) {
                IronroadStyle.numberText(grid.month.formatted(.dateTime.month(.wide).year()), size: PadPanes.Size.button)
                    .foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 0)
                turn(-1, from: grid.month, latest: now)
                turn(1, from: grid.month, latest: now)
            }
            .frame(height: 44)
            HStack(spacing: 0) {
                ForEach(grid.weekdays, id: \.self) {
                    IronroadStyle.numberText($0, size: PadPanes.Size.caption)
                        .foregroundStyle(IronroadStyle.header).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<6, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { day in
                        cell(grid.weeks.indices.contains(week) ? grid.weeks[week][day] : nil, latest: now)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(minHeight: isBlank(week, in: grid) ? 0 : 46, maxHeight: isBlank(week, in: grid) ? 0 : 72)
            }
        }
        .accessibilityIdentifier("pad.settings.weight.month")
    }

    /// Few months run into a sixth week. The other rows share its room then.
    private func isBlank(_ week: Int, in grid: MonthGrid) -> Bool { week >= grid.weeks.count }

    @ViewBuilder
    private func cell(_ day: Date?, latest: Date) -> some View {
        if let day {
            let isChosen = calendar.isDate(day, inSameDayAs: chosen)
            let canChoose = day <= latest
            Button { pick(day) } label: {
                IronroadStyle.numberText("\(calendar.component(.day, from: day))", size: PadPanes.Size.body)
                    .foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream.opacity(canChoose ? 1 : 0.3))
                    .frame(maxWidth: 48, maxHeight: 48)
                    .background(isChosen ? IronroadStyle.phoneSelectedTile : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5)
                        .stroke(isChosen ? Color(hex: 0xA67C45) : .clear, lineWidth: 1).allowsHitTesting(false))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 5)
            .disabled(!canChoose)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func turn(_ steps: Int, from shown: Date, latest: Date) -> some View {
        let other = MonthGrid.month(steps, from: shown, latest: latest, calendar: calendar)
        Button { month = other } label: {
            PadSettingsChevron(turns: steps < 0 ? 180 : 0)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 5)
        .opacity(other == nil ? 0.35 : 1)
        .disabled(other == nil)
    }
}

struct PadSettingsChevron: View {
    var turns: Double = 0
    var body: some View {
        PhoneLinkChevron().foregroundStyle(IronroadStyle.muted).rotationEffect(.degrees(turns))
    }
}
