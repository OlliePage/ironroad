import IronroadCore
import SwiftUI
import UIKit

/// Enable only after an approved PersonalBestRosette asset is added and visually qualified.
enum PhoneNewBestPresentation {
    static let approvedArtworkAvailable = true

    static func evidence(in detail: WorkoutDetailPayload, for exercise: WorkoutExercisePayload) -> WorkoutNewBestPayload? {
        detail.presentableNewBest(forExercise: exercise.index)?.best
    }
}

/// One set in the existing workout link. The Log already has a rosette on its title.
struct WorkoutBestSetLine: View {
    let workout: WorkoutSummaryPayload
    let showsRosette: Bool

    var body: some View {
        if workout.detailsAvailable, workout.hasNewBest, workout.recoveryEnergyXP?.status != .pending,
           let best = workout.bestSet, best.isPresentationEligible {
            let title = best.exerciseTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            let metric = LiftRecordCopy.historySet(kilograms: KilogramCopy.liftedKilograms(best.weightKilograms),
                                                   loadKind: .load, reps: PhoneLogFormat.number(best.repetitions))
            HStack(spacing: 8) {
                if showsRosette { PhoneNewBestRosette(size: 24) }
                Text(title.flatMap { $0.isEmpty ? nil : $0 } ?? best.name)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                IronroadStyle.numberText(metric, size: 18)
                    .foregroundStyle(IronroadStyle.figure)
                    .fixedSize()
            }
        }
    }
}

struct PhoneNewBestRosette: View {
    var image: Image?
    var size: CGFloat = 24
    var body: some View {
        if let image {
            image.resizable().interpolation(.none).antialiased(false).scaledToFit()
                .frame(width: size, height: size)
                .accessibilityIdentifier("phone.personal-best.rosette")
        } else if PhoneNewBestPresentation.approvedArtworkAvailable {
            Image("PersonalBestRosette")
                .resizable().interpolation(.none).antialiased(false).scaledToFit()
                .frame(width: size, height: size)
                .accessibilityIdentifier("phone.personal-best.rosette")
        }
    }
}

struct PhoneNewBestEvidenceLine: View {
    let evidence: WorkoutNewBestPayload
    var candidateImage: Image?
    var body: some View {
        if evidence.isPresentationEligible && (PhoneNewBestPresentation.approvedArtworkAvailable || candidateImage != nil) {
            PhoneNewBestSentence(text: SkillLiftsPresentation.newBestLine(evidence), image: candidateImage)
        }
    }
}

/// The rosette and `SkillLiftsPresentation.newBestLine`, on an exercise and on
/// the entry that set the best in a lift's own history.
struct PhoneNewBestSentence: View {
    let text: String
    var image: Image?
    var size: CGFloat = 14
    var rosette: CGFloat = 24
    var body: some View {
        HStack(spacing: 5) {
            PhoneNewBestRosette(image: image, size: rosette)
            IronroadStyle.numberText(text, size: size)
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("phone.personal-best.evidence")
        }
    }
}

/// The lifts that set a new best, named near the top of a workout's page. Each
/// opens its exercise, where the set that made it is marked.
struct PhoneWorkoutNewBests: View {
    let detail: WorkoutDetailPayload
    /// Where the pages it opens sit in the shell stack.
    let depth: Int

    var body: some View {
        let bests = detail.presentableNewBests
        if !bests.isEmpty {
            let receipts = ActivityReceiptLookup.byExerciseIndex(in: detail)
            // Past three, one line each, so the XP stays within reach.
            let isCompact = bests.count > 3
            PhoneLogSectionTitle(title: LiftRecordCopy.newBestHeading(bests.count),
                                 detail: isCompact ? LiftRecordCopy.newBestMeasure : LiftRecordCopy.newBestHint)
            ForEach(bests) { item in
                PhoneLogLink(route: .exercise(workout: detail.id, item.exercise.index, under: nil), bestSet: item.set.index) {
                    PhoneExerciseDetailScreen(
                        exercise: item.exercise,
                        activityReceipt: receipts[item.exercise.index],
                        workout: detail,
                        depth: depth
                    )
                    .phoneShellNavigationDepth(depth)
                } label: {
                    PhoneNewBestCard(item: item, opensExercise: true, isCompact: isCompact)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.workout.new-best.\(item.exercise.index)")
            }
        }
    }
}

/// One new best: the lift, the set that made it and how much it added. The
/// exercise's and the set's own pages already name the lift above it.
struct PhoneNewBestCard: View {
    let item: PresentableNewBest
    var opensExercise = false
    var isCompact = false
    @Environment(\.logLook) private var look

    private var beforeAndAfter: String {
        LiftRecordCopy.newBestEstimate(
            previous: SkillLiftsPresentation.kilograms(item.best.previousEstimatedOneRepMaxKilograms),
            new: SkillLiftsPresentation.kilograms(item.best.estimatedOneRepMaxKilograms)
        )
    }

    var body: some View {
        HStack(alignment: isCompact ? .center : .top, spacing: 11) {
            PhoneNewBestRosette(size: isCompact ? 24 : 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(opensExercise ? item.exercise.title : LiftRecordCopy.newBestMark)
                        .font(IronroadStyle.gameFont(size: 19))
                        .lineLimit(2)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    IronroadStyle.numberText(
                        LiftRecordCopy.newBestGain(kilograms: SkillLiftsPresentation.kilograms(item.gainKilograms)), size: 19
                    )
                    .foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)
                    .fixedSize()
                    if opensExercise { PhoneLinkChevron().foregroundStyle(look.isPad ? IronroadStyle.cream : IronroadStyle.header) }
                }
                if !isCompact {
                    IronroadStyle.numberText(PhoneLogFormat.primaryMetric(item.set), size: look.size(15, 16))
                        .foregroundStyle(IronroadStyle.muted)
                    IronroadStyle.numberText(beforeAndAfter, size: look.size(14, 15))
                        .foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isCompact ? 8 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5,
                      seed: UInt64(3_410 + max(0, item.exercise.index)))
        .contentShape(Rectangle())
    }
}

@MainActor final class PhonePersonalBestSheenStore {
    static let shared = PhonePersonalBestSheenStore()
    private let key: String
    private let defaults: UserDefaults
    private var history: PersonalBestSheenHistory
    init(defaults: UserDefaults = .standard, key: String = "ironroad.personal-best.sheen-history.v1") {
        self.defaults = defaults
        self.key = key
        history = Self.kept(in: defaults, key)
    }
    func claim(workoutID: String, hasNewBest: Bool = true, accountScope: String) -> Bool {
        guard history.claim(workoutID: workoutID, hasNewBest: hasNewBest, accountScope: accountScope) else { return false }
        // Read again, or a player who was cleared off this device would be written back.
        history = Self.kept(in: defaults, key)
        _ = history.claim(workoutID: workoutID, hasNewBest: hasNewBest, accountScope: accountScope)
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: key) }
        return true
    }
    private static func kept(in defaults: UserDefaults, _ key: String) -> PersonalBestSheenHistory {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(PersonalBestSheenHistory.self, from: $0) } ?? PersonalBestSheenHistory()
    }
}

struct PhonePersonalBestSheen: ViewModifier {
    let workoutID: String
    let hasNewBest: Bool
    let accountScope: String
    var store: PhonePersonalBestSheenStore = .shared
    struct Identity: Hashable {
        let account: String
        let workout: String
        let hasNewBest: Bool
    }
    var taskIdentity: Identity { .init(account: accountScope, workout: workoutID, hasNewBest: hasNewBest) }
    @State private var position: CGFloat = -1
    @State private var active = false
    @State private var presentationToken: UUID?

    func body(content: Content) -> some View {
        content.overlay {
            if active {
                GeometryReader { geometry in
                    Rectangle()
                        .fill(LinearGradient(colors: [.clear, .white.opacity(0.24), .clear], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geometry.size.width * 0.25, height: geometry.size.height * 2)
                        .rotationEffect(.degrees(18))
                        .blur(radius: 4)
                        .offset(x: position * geometry.size.width, y: -geometry.size.height / 2)
                }
                .clipped()
                .allowsHitTesting(false)
            }
        }
        .task(id: taskIdentity) {
            let token = UUID()
            presentationToken = token
            active = false
            position = -1
            defer {
                if presentationToken == token {
                    active = false
                    presentationToken = nil
                }
            }
            guard !Task.isCancelled, PhoneNewBestPresentation.approvedArtworkAvailable, hasNewBest,
                  store.claim(workoutID: workoutID, accountScope: accountScope) else { return }
            active = true
            withAnimation(.easeInOut(duration: 1.1)) { position = 1.2 }
            try? await Task.sleep(for: .seconds(1.1))
        }
    }
}

#if DEBUG
/// The candidate remains an external file injected only into this isolated review route.
struct PhoneNewBestCandidateProofScreen: View {
    private var candidate: UIImage? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--new-best-candidate-path"),
              arguments.indices.contains(index + 1) else { return nil }
        return UIImage(contentsOfFile: arguments[index + 1])
    }
    private let evidence = WorkoutNewBestPayload(key: "bench", name: "Bench Press", skill: .chest,
        templateID: "bench", exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 5,
        previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("EXTERNAL ROSETTE PREVIEW")
                .font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.header)
            if let candidate {
                HStack(spacing: 48) {
                    VStack(spacing: 12) {
                        PhoneNewBestRosette(image: Image(uiImage: candidate), size: 24)
                        IronroadStyle.numberText("24 pt", size: 12)
                    }
                    VStack(spacing: 12) {
                        PhoneNewBestRosette(image: Image(uiImage: candidate), size: 32)
                        IronroadStyle.numberText("32 pt", size: 12)
                    }
                }
                PhoneNewBestEvidenceLine(evidence: evidence, candidateImage: Image(uiImage: candidate))
                    .padding(12).background(IronroadStyle.phoneRail)
                Text("External preview only. The Log uses the approved bundled artwork.")
                    .font(IronroadStyle.gameFont(size: 12)).foregroundStyle(IronroadStyle.muted)
            } else {
                Text("External candidate image was not injected.")
                    .font(IronroadStyle.gameFont(size: 12))
            }
            Spacer()
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(IronroadStyle.phoneRail).preferredColorScheme(.dark)
    }
}
#endif
