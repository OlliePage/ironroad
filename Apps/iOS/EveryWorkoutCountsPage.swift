import IronroadCore
import SwiftUI

/// Settings › Every workout counts, from the board Choice: the last four
/// workouts from wherever they came, and the apps whose workouts pay. Switching
/// one off dims what it brought and takes nothing away.
struct EveryWorkoutCounts: View {
    let health: CardioAwardStore
    let hevy: PhoneHevySwitchStore?
    let log: PhoneAdventureLogViewModel?
    /// The two switches next to each other, where each has the room.
    var isWide = false
    /// False for a player who has no TRAIN to log in yet.
    var logsHere = true
    var now = Self.today

    static var today: Date {
        #if DEBUG
        if TrainFixture.board == .choice { return TrainFixture.instant }
        #endif
        return Date()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let log { WorkoutSourceList(log: log, health: health, hevy: hevy, now: now) }
            if logsHere {
                heading(WorkoutLogCopy.logHere, below: 28)
                WorkoutSourceCard(badge: .ironroad, name: "Ironroad", brings: WorkoutLogCopy.paysAsYouGo)
            }
            heading(WorkoutLogCopy.bringInTheRest, below: 18)
            let cards = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 10))
            cards {
                HealthWorkoutsCard(store: health)
                if let hevy { HevyWorkoutsCard(store: hevy, now: now) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .task { await hevy?.refresh() }
    }

    private func heading(_ name: String, below room: CGFloat) -> some View {
        Text(name)
            .font(IronroadStyle.gameFont(size: 26))
            .foregroundStyle(IronroadStyle.figure)
            .frame(height: 26)
            .padding(.top, room).padding(.bottom, 10)
    }
}

/// The last four workouts from every app in one list, the newest first.
private struct WorkoutSourceList: View {
    @ObservedObject var log: PhoneAdventureLogViewModel
    @ObservedObject var health: CardioAwardStore
    let hevy: PhoneHevySwitchStore?
    let now: Date

    var body: some View {
        if let hevy { Observed(hevy: hevy) { list(hevyIsOn: $0) } } else { list(hevyIsOn: nil) }
    }

    private struct Observed<Content: View>: View {
        @ObservedObject var hevy: PhoneHevySwitchStore
        @ViewBuilder let content: (Bool?) -> Content
        var body: some View { content(hevy.isOn) }
    }

    @ViewBuilder
    private func list(hevyIsOn: Bool?) -> some View {
        let rows = WorkoutSourceRow.latest(log.workouts, healthIsOn: health.enabled, hevyIsOn: hevyIsOn)
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(Color(hex: 0x33291B)).frame(height: 1) }
                    WorkoutSourceLine(row: row, now: now)
                }
            }
            .padding(2)
            .background(Color(hex: 0x1B160F))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x8B6A35), lineWidth: 2))
            .containerIdentifier("settings.sources.latest")
        }
    }
}

/// One workout of the list, and whether its app has been switched off since.
struct WorkoutSourceRow: Identifiable, Equatable {
    let workout: WorkoutSummaryPayload
    let isOff: Bool
    var id: String { workout.id }

    /// `hevyIsOn` is nil for a player with no switch for it, whose workouts are never dimmed.
    static func latest(_ workouts: [WorkoutSummaryPayload], healthIsOn: Bool, hevyIsOn: Bool?) -> [Self] {
        workouts.sorted { $0.endedAt > $1.endedAt }.prefix(4).map { workout in
            let isOff = switch workout.logBadge {
            case .health: !healthIsOn
            case .hevy: hevyIsOn == false
            case .ironroad, nil: false
            }
            return Self(workout: workout, isOff: isOff)
        }
    }
}

private struct WorkoutSourceLine: View {
    let row: WorkoutSourceRow
    let now: Date
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        HStack(spacing: 10) {
            // A size down on an iPad would be half as large, and there the larger one still fits the row.
            TrainExerciseArt(templateID: row.workout.pictureTemplateID, staysInside: displayScale > 2).frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 0) {
                IronroadStyle.wordsText(row.workout.title, size: 24).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.numberText(WorkoutLogCopy.dayDone(row.workout.endedAt, now: now), size: 17)
                    .foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            IronroadStyle.numberText(XPFormat.whole(row.workout.totalXPIncludingMuscleMemory), size: 24)
                .foregroundStyle(IronroadStyle.figure)
                .fixedSize()
            if let badge = row.workout.logBadge { LogBadgeMark(badge: badge, size: 34) }
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
        .frame(minHeight: 65)
        .opacity(row.isOff ? 0.22 : 1)
        .animation(.easeInOut(duration: 0.25), value: row.isOff)
        .containerIdentifier("settings.sources.workout.\(row.isOff ? "off" : "on")")
    }
}

private struct HealthWorkoutsCard: View {
    @ObservedObject var store: CardioAwardStore

    private var brings: String {
        switch store.state {
        case .needsAttention, .unavailable: store.state.title
        default: store.enabled ? WorkoutLogCopy.healthBrings : WorkoutLogCopy.healthIsOff
        }
    }

    var body: some View {
        WorkoutSourceCard(badge: .health, name: WorkoutLogCopy.appleHealth, brings: brings, identifier: "phone.settings.cardio.toggle",
                          isOn: Binding(get: { store.enabled }, set: { on in Task { await store.setEnabled(on) } }))
    }
}

private struct HevyWorkoutsCard: View {
    @ObservedObject var store: PhoneHevySwitchStore
    let now: Date
    /// For as long as this page is open.
    @State private var cameBackOn = false

    private func brings(isOn: Bool) -> String {
        if !isOn { return WorkoutLogCopy.hevyIsOff(since: store.offSince, now: now) }
        return cameBackOn ? WorkoutLogCopy.hevyCameBackOn : WorkoutLogCopy.hevyBrings
    }

    var body: some View {
        if let isOn = store.isOn {
            WorkoutSourceCard(badge: .hevy, name: "Hevy", brings: brings(isOn: isOn), problem: store.errorMessage,
                              identifier: "phone.settings.hevy.toggle",
                              isOn: Binding(get: { store.isOn ?? isOn }, set: { on in
                                  Task { if await store.set(on) { cameBackOn = on } }
                              }))
        }
    }
}

/// An app and what it brings, with a switch where it can be left out.
private struct WorkoutSourceCard: View {
    let badge: LogBadge
    let name: String
    let brings: String
    var problem: String?
    var identifier = ""
    var isOn: Binding<Bool>?

    var body: some View {
        let isOurs = badge == .ironroad
        Group {
            if let isOn {
                Toggle(isOn: isOn) { label }
                    .toggleStyle(WorkoutSourceSwitchStyle())
                    .accessibilityIdentifier(identifier)
            } else {
                label
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 78, maxHeight: .infinity, alignment: .leading)
        .background(Color(hex: isOurs ? 0x2B2417 : 0x231D14), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color(hex: isOurs ? 0xC89A4A : 0x4A3D2A), lineWidth: isOurs ? 2 : 1).allowsHitTesting(false))
    }

    private var label: some View {
        HStack(spacing: 14) {
            LogBadgeMark(badge: badge, size: 50)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText(brings, size: 17).foregroundStyle(IronroadStyle.muted)
                if let problem {
                    IronroadStyle.wordsText(problem, size: 17).foregroundStyle(IronroadStyle.decayText)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The boards' switch: green when it is on, near black when it is off, its knob
/// sliding from end to end.
struct WorkoutSourceSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        HStack(spacing: 14) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            Button { configuration.isOn.toggle() } label: {
                RoundedRectangle(cornerRadius: 17)
                    .fill(Color(hex: isOn ? 0x2F8F56 : 0x1A150D))
                    .strokeBorder(Color(hex: 0x6D5A38), lineWidth: 2)
                    .overlay(alignment: .leading) {
                        Circle().fill(IronroadStyle.cream).frame(width: 24, height: 24).offset(x: isOn ? 28 : 4)
                    }
                    .frame(width: 56, height: 32)
                    .animation(.easeInOut(duration: 0.2), value: isOn)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover(cornerRadius: 22)
        }
    }
}
