import IronroadCore
import SwiftUI

/// The way in to the check on the race by heart rate, which no page shows: a build from
/// TestFlight takes no launch arguments, so it is a link, `ironroad://heart-races`, as the
/// world's own run has (`WorldRunDoor`). It goes once the race has been tried at a gym.
@MainActor @Observable
final class HeartFairnessDoor {
    static let shared = HeartFairnessDoor()

    var isOpen = CommandLine.arguments.contains("--ironroad-heart-races")

    func open(_ url: URL) -> Bool {
        guard Self.accepts(url) else { return false }
        isOpen = true
        return true
    }

    nonisolated static func accepts(_ url: URL) -> Bool { url.scheme == "ironroad" && url.host() == "heart-races" }
}

struct HeartFairnessCover: ViewModifier {
    let run: LiveRun?
    private var door: HeartFairnessDoor { .shared }

    func body(content: Content) -> some View {
        content.overlay {
            if door.isOpen {
                HeartFairnessScreen(reference: run?.heartReference) { door.isOpen = false }
                    .background(IronroadStyle.background.ignoresSafeArea())
                    .contentShape(Rectangle())
            }
        }
    }
}

/// The player's last ten rides on a gym bike, each raced against every one before it.
/// They know which of them felt the same, and nothing here is kept or sent.
private struct HeartFairnessScreen: View {
    let reference: CardioXP.HeartRateReference?
    let close: () -> Void

    @State private var rides: [HeartFairness.Ride]?
    @State private var table: HeartFairness?
    private static let most = 10

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                words("Heart races", size: 28)
                words("Your last gym bike rides, each raced against the ones before it. Rides that felt the same should be a tie.")
                if reference == nil {
                    words("Your highest heart rate is not known yet.")
                } else if let rides, let table {
                    if rides.count < 2 {
                        words("Apple Health has \(rides.count == 1 ? "one ride" : "no rides") with enough heart rate to race. It takes two.")
                    } else {
                        list(rides)
                        words("\(table.ties) of \(table.races.count) are ties")
                        ForEach(table.races, id: \.key) { race($0) }
                    }
                } else {
                    ProgressView().tint(IronroadStyle.cream).frame(maxWidth: .infinity)
                }
                Button("CLOSE", action: close).buttonStyle(SettingsButtonStyle(weight: .quiet))
                    .accessibilityIdentifier("phone.heart-races.close")
            }
            .frame(maxWidth: 560)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .containerIdentifier("phone.heart-races.screen")
        .task { await read() }
    }

    private func read() async {
        guard let reference else { return }
        let found = await HealthKitWorkoutClient.shared.gymBikeRides(most: Self.most, before: .now)
        let constants = ScoringVersion.current.cardio
        table = await Task.detached { HeartFairness(found, reference: reference, constants: constants, activity: .cycling) }.value
        rides = found
    }

    private func list(_ rides: [HeartFairness.Ride]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rides) { ride in
                row(day(ride.startedAt), "\(RaceWords.time(ride.trace.raceSeconds)), heart \(Int((ride.trace.averageBeats ?? 0).rounded()))", IronroadStyle.cream)
            }
        }
    }

    private func race(_ race: HeartFairness.Race) -> some View {
        let result = race.result, percent = String(format: "%.1f%%", abs(race.share) * 100)
        let who = result.isTie ? "tie" : result.ghostWon ? "\(day(race.earlier)) harder" : "\(day(race.later)) harder"
        return row("\(day(race.later)) and \(day(race.earlier))", "\(RaceWords.time(abs(result.gapSeconds))), \(percent), \(who)",
                   result.isTie ? IronroadStyle.muted : IronroadStyle.figure)
    }

    private func row(_ name: String, _ said: String, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            words(name, size: 17)
            IronroadStyle.wordsText(said, size: 17).foregroundStyle(colour).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func day(_ date: Date) -> String { RaceWords.shortDay(date, calendar: .current) }

    private func words(_ words: String, size: CGFloat = 18) -> some View {
        IronroadStyle.wordsText(words, size: size).foregroundStyle(IronroadStyle.cream).fixedSize(horizontal: false, vertical: true)
    }
}

private extension HeartFairness.Race {
    var key: String { "\(later.timeIntervalSince1970)-\(earlier.timeIntervalSince1970)" }
}
