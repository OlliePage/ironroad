#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Acceptance fixture only. Real outcome/log screens and real OPEN/TAKE ALL;
/// replies and feedback are private to this fixture, never a server or ledger.
@MainActor
struct PhoneCommonDropProof: View {
    nonisolated static let launchArgument = "--ironroad-common-drop-proof"
    static var isRequested: Bool { CommandLine.arguments.contains(launchArgument) }
    @StateObject private var fixture = CommonDropProofFixture()
    @State private var presentsResult = false

    var body: some View {
        VStack(spacing: 18) {
            Text("Common drop proof")
                .font(IronroadStyle.gameFont(size: 26))
                .accessibilityIdentifier("phone.common-drop.proof.home")
            Button("Show workout") { presentsResult = true }
                .accessibilityIdentifier("phone.common-drop.proof.present")
            if !presentsResult { diagnostics }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(IronroadStyle.figure)
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $presentsResult) {
            Group {
                if fixture.mode.isLog {
                    // Initial lifecycle refresh calls only this injected
                    // history model. Lifts is constructed without loading;
                    // its separate network loader runs only on that tab.
                    PhoneAdventureLogScreen(settings: fixture.settings, unseenOutcomeCount: 0,
                        openOutcomeInbox: {}, viewModel: fixture.history, managesLifecycle: true,
                        dropOpened: {})
                } else {
                    PhoneWorkoutOutcomeScreen(detail: .canonical(fixture.outcome), inbox: fixture.inbox,
                        performStoredAction: { _ in }, openAdventureLog: {},
                        openSealedReward: { try await fixture.open($0) },
                        revealImmediately: true, settings: fixture.settings)
                }
            }
            // Reserve space: diagnostic controls must not cover TAKE ALL or
            // the production toast. They remain reachable inside the cover.
            .safeAreaInset(edge: .bottom, spacing: 0) { diagnostics }
            .environment(\.celebrationFeedback, fixture)
        }
    }

    private var diagnostics: some View {
        CommonDropProofDiagnostics(fixture: fixture)
    }
}

/// Presented content observes the fixture itself rather than a captured
/// diagnostic value from the covered home view.
@MainActor
private struct CommonDropProofDiagnostics: View {
    @ObservedObject var fixture: CommonDropProofFixture

    var body: some View {
        VStack(spacing: 4) {
            Text(verbatim: "opens=\(fixture.opens);completed=\(fixture.completed);sizes=\(fixture.sizes.joined(separator: ","));account=\(fixture.accountChanges);finishedAt=\(fixture.completedUptime)")
                .font(.system(size: 11, design: .monospaced))
                .accessibilityIdentifier("phone.common-drop.proof.feedback")
            if fixture.mode == .account {
                Button("Change account") { fixture.changeAccount() }
                    .accessibilityIdentifier("phone.common-drop.proof.account")
            }
            Text("cache=\(fixture.cacheRoot.path)")
                .font(.system(size: 8, design: .monospaced))
                .lineLimit(2)
                .accessibilityIdentifier("phone.common-drop.proof.cache")
            Text("defaults=\(fixture.defaultsDomain)")
                .font(.system(size: 8, design: .monospaced))
                .accessibilityIdentifier("phone.common-drop.proof.defaults")
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .foregroundStyle(IronroadStyle.figure)
        .background(IronroadStyle.phoneRail)
    }
}

private enum CommonDropProofMode: String {
    case common, mixed, unknown, clue, duplicate, background, account
    case failRetry = "fail-retry", logCommon = "log-common", logMixed = "log-mixed"
    var isLog: Bool { self == .logCommon || self == .logMixed }

    static var requested: Self {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--common-drop-mode"),
              arguments.indices.contains(index + 1) else { return .common }
        guard let mode = Self(rawValue: arguments[index + 1]) else {
            preconditionFailure("Unknown --common-drop-mode")
        }
        return mode
    }
}

@MainActor
private final class CommonDropProofFixture: ObservableObject, CelebrationFeedbackPlaying {
    static let workoutID = "common-drop-proof"
    let mode = CommonDropProofMode.requested
    let settings: ConnectionSettings
    let inbox: PhoneOutcomeInbox
    let cacheRoot: URL
    let defaultsDomain: String
    @Published private(set) var opens = 0
    @Published private(set) var completed = 0
    @Published private(set) var completedUptime: TimeInterval = 0
    @Published private(set) var sizes: [String] = []
    @Published private(set) var accountChanges = 0
    private var hasCredited = false

    init() {
        // Preview-equivalent settings, but with an injected memory Keychain
        // writer so actual save/configurationVersion rotation is testable.
        // The UUID defaults domain contains fictional values only; it belongs
        // to the disposable simulator profile, never standard/personal state.
        let domain = "Ironroad.CommonDropProof." + UUID().uuidString
        defaultsDomain = domain
        let defaults = UserDefaults(suiteName: domain)!
        let fixtureSettings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        precondition(fixtureSettings.save(serverURLString: "https://common-drop-proof.invalid",
            readKey: "fictional-common-drop-read", appWriteKey: "fictional-common-drop-write",
            notificationWriteKey: "", accountTag: nil, appleUserID: nil))
        settings = fixtureSettings
        inbox = PhoneOutcomeInbox()
        // No source-time allocation. At runtime only the real history cache
        // writes here. Its exact UUID path is exposed above for provenance.
        // Retain while model callbacks may still hold it; the owning lifecycle
        // deletes the entire owned simulator profile on every terminal path.
        cacheRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CommonDropProof-" + UUID().uuidString, isDirectory: true)
    }

    var outcome: WorkoutOutcomePayload {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let reward = WorkoutOutcomeReward.sealed(dropID: Self.workoutID, clueCasket: mode == .clue)
        let facts = WorkoutOutcomePresentationFacts(workoutTitle: "Common drop workout", totalXP: 0,
            skillAwards: [], reward: reward)
        let presentation = try! WorkoutOutcomePresenter.make(facts: facts,
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV1()).presentation
        let value = WorkoutOutcomePayload(id: "evt_00000000000000000000000000000313",
            source: .hevy, sourceWorkoutID: Self.workoutID, workoutID: Self.workoutID,
            workoutTitle: "Common drop workout", occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil,
                multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: 0, totalLevelBefore: Skill.allCases.count, totalLevelAfter: Skill.allCases.count,
            skillAwards: [], reward: reward, presentation: presentation, seenAt: date)
        // Fail loudly on fixture drift rather than exercising an invalid
        // payload through a privileged test-only rendering path.
        return try! value.validated()
    }

    private var items: [SessionDropItemPayload] {
        var items: [SessionDropItemPayload] = [
            .init(itemID: "fragment_iron_frame", quantity: 1),
            .init(itemID: "fragment_ash_icons", quantity: 2),
            .init(itemID: "fragment_moor_palette", quantity: 3),
            .init(itemID: "lamp_lesser", quantity: 2),
            .init(itemID: "stack_pin_dirk", quantity: 1)
        ]
        if mode == .mixed || mode == .logMixed { items.append(.init(itemID: "lamp_standard", quantity: 1)) }
        if mode == .unknown { items.append(.init(itemID: "future_find", quantity: 1)) }
        return items
    }

    func open(_ workoutID: String) async throws -> OpenDropsResponse {
        precondition(workoutID == Self.workoutID)
        opens += 1
        let attempt = opens
        // Completion is visible even when cancellation or a thrown response
        // is the terminal result. UI tests need no arbitrary post-reply sleep.
        defer { completedUptime = ProcessInfo.processInfo.systemUptime; completed += 1 }
        try await Task.sleep(for: .seconds(mode == .background || mode == .account ? 4 : 2))
        if mode == .failRetry, attempt == 1 {
            // Model the server having committed before the transport failed;
            // the next actual OPEN must return an idempotent duplicate.
            hasCredited = true
            throw URLError(.networkConnectionLost)
        }
        let duplicate = mode == .duplicate || hasCredited
        hasCredited = true
        return .init(workoutID: workoutID, items: items, opened: true, duplicate: duplicate,
                     newItemIDs: duplicate ? [] : items.map(\.itemID))
    }

    func celebrate(_ size: CelebrationSize) {
        switch size {
        case .small: sizes.append("small")
        case .medium: sizes.append("medium")
        case .large: sizes.append("large")
        }
    }

    func changeAccount() {
        precondition(settings.save(serverURLString: "https://common-drop-proof.invalid",
            readKey: "fictional-replacement-read", appWriteKey: "fictional-replacement-write",
            notificationWriteKey: "", accountTag: nil, appleUserID: nil))
        // Re-evaluate the wrapper like the real settings-observing root;
        // the production screen owns configuration dismissal and suppression.
        accountChanges += 1
    }

    lazy var history: PhoneAdventureLogViewModel = {
        let ended = Date(timeIntervalSince1970: 1_800_000_000)
        let workouts = WorkoutListPayload(workouts: [
            .init(id: Self.workoutID, title: "Common drop workout",
                startedAt: ended.addingTimeInterval(-600), endedAt: ended,
                exerciseCount: 1, attributions: [], detailsAvailable: false)
        ])
        return PhoneAdventureLogViewModel(settings: settings, cache: .history(rootURL: cacheRoot),
            request: { _, _ in workouts }, removeRequest: { _, _, _, _ in },
            dropsRequest: { [weak self] _, _ in
                guard let self else { throw CancellationError() }
                return await self.listing()
            }, openDropRequest: { [weak self] _, _, _, workoutID in
                guard let self else { throw CancellationError() }
                return try await self.open(workoutID)
            })
    }()

    private func listing() -> SessionDropsPayload {
        .init(bundles: [.init(workoutID: Self.workoutID,
            occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
            state: hasCredited ? .opened : .unopened,
            items: items)], fragmentSets: [])
    }
}
#endif
