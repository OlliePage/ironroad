#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Display fixtures only. No API, evidence, inventory or persistence dependency.
/// Relaunch reconstructs the explicitly requested beat; it never restores a real visit.
enum RoadwardenProofBeat: String, CaseIterable {
    case ordinary, interruption, arrival, challenge, board, progress, verified, stamp
    case casket, opening, lamp, cosmetic, farewell
    case returned = "return"
    case pending, quiet, recovery

    static let walkthrough: [Self] = [
        .ordinary, .interruption, .arrival, .challenge, .board, .progress,
        .verified, .stamp, .casket, .opening, .lamp, .cosmetic, .farewell, .returned
    ]

    var stage: RandomEventPresentationStage? {
        switch self {
        case .arrival: .arrival
        case .challenge: .challenge
        case .stamp: .stamp
        case .casket: .casket
        case .opening: .opening
        case .lamp: .lamp
        case .cosmetic: .cosmetic
        case .farewell: .farewell
        default: nil
        }
    }

    var isVerified: Bool {
        [.verified, .stamp, .casket, .opening, .lamp, .cosmetic, .farewell, .returned].contains(self)
    }
}

struct RoadwardenProofConfiguration {
    static let launchArgument = "--ironroad-roadwarden-proof"
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }
    let beat: RoadwardenProofBeat
    let grade: RandomEventLampGrade
    let reduceMotion: Bool
    let largestText: Bool
    // A fixed clock also fixes the departure copy in captures taken on later days.
    let now = Date(timeIntervalSince1970: 1_790_208_000)

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        func value(_ key: String) -> String? {
            arguments.first(where: { $0.hasPrefix(key + "=") }).map { String($0.dropFirst(key.count + 1)) }
        }
        beat = value("--roadwarden-beat").flatMap(RoadwardenProofBeat.init(rawValue:)) ?? .ordinary
        switch value("--roadwarden-grade") {
        case "lesser": grade = .lesser
        case "standard": grade = .standard
        case "radiant": grade = .radiant
        default: grade = .greater
        }
        reduceMotion = arguments.contains("--roadwarden-reduce-motion")
        largestText = arguments.contains("--roadwarden-largest-text")
    }

    func notice(for beat: RoadwardenProofBeat) -> RandomEventNotice {
        let pending = beat == .pending || beat == .recovery
        return RandomEventNotice(
            challenge: "Cover 8 km in one outing", lampGrade: grade,
            bestMetres: beat.isVerified || pending ? 8_400 : beat == .progress ? 4_600 : 0,
            targetMetres: 8_000, checking: pending, verified: beat.isVerified,
            cosmeticAwarded: beat.isVerified, cosmeticAlreadyOwned: false,
            departsAt: now.addingTimeInterval(7 * 86_400))
    }
}

struct RoadwardenProofState {
    var beat: RoadwardenProofBeat
    mutating func advance() {
        guard let index = RoadwardenProofBeat.walkthrough.firstIndex(of: beat),
              RoadwardenProofBeat.walkthrough.indices.contains(index + 1) else { return }
        beat = RoadwardenProofBeat.walkthrough[index + 1]
    }
    mutating func previous() {
        guard let index = RoadwardenProofBeat.walkthrough.firstIndex(of: beat), index > 0 else { return }
        beat = RoadwardenProofBeat.walkthrough[index - 1]
    }
    mutating func skip() {
        // Presentation-only routing; neither path can alter display proof facts.
        beat = beat.isVerified ? .returned : .board
    }
}

/// The supplied ordinary shell is inert. All encounter beats use the same
/// native views as a canonical visit. The footer is an explicit review control.
struct RoadwardenProof<Shell: View>: View {
    let configuration: RoadwardenProofConfiguration
    let shell: Shell
    @State private var state: RoadwardenProofState
    @Environment(\.dynamicTypeSize) private var systemTextSize

    init(configuration: RoadwardenProofConfiguration = .init(), @ViewBuilder shell: () -> Shell) {
        self.configuration = configuration
        self.shell = shell()
        _state = State(initialValue: RoadwardenProofState(beat: configuration.beat))
    }

    private var motionOverride: Bool? { configuration.reduceMotion ? true : nil }
    private var notice: RandomEventNotice { configuration.notice(for: state.beat) }

    var body: some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { controls }
            .environment(\.dynamicTypeSize, configuration.largestText ? .accessibility5 : systemTextSize)
            .preferredColorScheme(.dark)
            // Without a container boundary SwiftUI copies this identifier onto
            // every child, replacing the review buttons' own identifiers.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("roadwarden.proof.\(state.beat.rawValue)")
    }

    @ViewBuilder private var content: some View {
        if let stage = state.beat.stage {
            PhoneRandomEventEncounter(notice: notice, stage: stage,
                advance: { state.advance() }, skip: { state.skip() },
                reduceMotionOverride: motionOverride, referenceDate: configuration.now)
        } else if [.ordinary, .interruption, .returned].contains(state.beat) {
            shell
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .overlay(alignment: .top) {
                    if state.beat == .interruption {
                        PhoneRandomEventArrivalBanner()
                    }
                }
        } else {
            PhoneRandomEventBoard(notice: state.beat == .quiet ? nil : notice,
                continueAction: { state.advance() }, reduceMotionOverride: motionOverride,
                referenceDate: configuration.now)
        }
    }

    private var controls: some View {
        VStack(spacing: 2) {
            HStack(spacing: 12) {
                Button("Previous") { state.previous() }
                    .frame(minHeight: 44).accessibilityIdentifier("roadwarden.proof.previous")
                Spacer(minLength: 0)
                Menu {
                    ForEach(RoadwardenProofBeat.allCases, id: \.rawValue) { beat in
                        Button(beat.rawValue.capitalized) { state.beat = beat }
                    }
                } label: {
                    Text("Preview").frame(minHeight: 44)
                }.accessibilityIdentifier("roadwarden.proof.beats")
                Spacer(minLength: 0)
                Button("Next") { state.advance() }
                    .frame(minHeight: 44).accessibilityIdentifier("roadwarden.proof.next")
            }
            Text("Appearance only · \(state.beat.rawValue)").font(.caption2)
                .foregroundStyle(IronroadStyle.muted)
        }
        .font(.subheadline).padding(.horizontal, 16).padding(.bottom, 4)
        // Review controls stay compact; the production content above retains
        // the requested maximum Dynamic Type size without clamping.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(IronroadStyle.cream).background(IronroadStyle.background)
    }
}
#endif
