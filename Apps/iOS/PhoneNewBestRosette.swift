import IronroadCore
import SwiftUI
import UIKit

/// Enable only after an approved PersonalBestRosette asset is added and visually qualified.
enum PhoneNewBestPresentation {
    static let approvedArtworkAvailable = true

    static func evidence(in detail: WorkoutDetailPayload, for exercise: WorkoutExercisePayload) -> WorkoutNewBestPayload? {
        guard detail.detailsAvailable, detail.frozenOriginal != true, detail.sourceRemoved != true else { return nil }
        return detail.newBests?.first { evidence in
            evidence.isPresentationEligible && evidence.exerciseIndex == exercise.index
                && evidence.templateID == exercise.templateID
                && exercise.sets.contains { set in
                    set.index == evidence.setIndex && set.isScored && set.type != "warmup"
                        && set.weightKilograms == evidence.weightKilograms && set.repetitions == evidence.repetitions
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
            HStack(spacing: 5) {
                PhoneNewBestRosette(image: candidateImage)
                IronroadStyle.numberText("New best · \(estimate(evidence.previousEstimatedOneRepMaxKilograms)) → \(estimate(evidence.estimatedOneRepMaxKilograms)) kg estimated 1RM", size: 11)
                    .foregroundStyle(IronroadStyle.header)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.personal-best.evidence")
            }
        }
    }
    private func estimate(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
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
        history = defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(PersonalBestSheenHistory.self, from: $0) }
            ?? PersonalBestSheenHistory()
    }
    func claim(workoutID: String, hasNewBest: Bool = true, accountScope: String) -> Bool {
        guard history.claim(workoutID: workoutID, hasNewBest: hasNewBest, accountScope: accountScope) else { return false }
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: key) }
        return true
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
