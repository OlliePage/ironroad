import IronroadCore
import SwiftUI

/// Static, no-network review harness for the Log tab's Lifts list and a
/// lift's record page (it-diaries-polish, spec §4's own pattern): launched
/// with `--ironroad-diaries-review-lifts`, seeds `PhoneLogLiftsViewModel`
/// straight from `DiarySamples.reviewLifts` and `PhoneDiaryStore` from
/// `DiarySamples.review` — the same fixed sample the diaries review harness
/// uses, so the marked row and its "Counts towards" list are ones the real
/// judge and `DiaryAdvancement` actually produced. `xcrun simctl io <udid>
/// screenshot` alone captures both states — no simulator interaction
/// needed.
///
/// `IRONROAD_LIFTS_REVIEW_PUSH_KEY`, when set, pushes straight to that
/// lift's record page (its `LiftRecordPayload.key`) so a screenshot can
/// show "Counts towards" with no tap.
struct PhoneLogLiftsReviewScreen: View {
    @StateObject private var settings: ConnectionSettings
    @StateObject private var model: PhoneLogLiftsViewModel
    @StateObject private var diaries: PhoneDiaryStore
    @State private var path: [String] = []

    private var pushKey: String? {
        ProcessInfo.processInfo.environment["IRONROAD_LIFTS_REVIEW_PUSH_KEY"]
    }

    init() {
        let settings = ConnectionSettings.preview()
        _settings = StateObject(wrappedValue: settings)
        _model = StateObject(wrappedValue: PhoneLogLiftsViewModel(
            settings: settings, initialPayloads: DiarySamples.reviewLifts(now: Date())))
        _diaries = StateObject(wrappedValue: PhoneDiaryStore(
            settings: settings, initialBook: DiarySamples.review(now: Date())))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                PhoneDestinationBackground()
                ScrollView {
                    PhoneLogLiftsSection(model: model, diaries: diaries)
                        .padding(16)
                }
            }
            .navigationDestination(for: String.self) { key in
                if let lift = LogLiftsPresentation.merge(model.payloads).first(where: { $0.key == key }) {
                    PhoneLiftRecordScreen(record: lift, skill: lift.skill, diaries: diaries)
                }
            }
        }
        .preferredColorScheme(.dark)
        // `PhoneLiftRecordScreen` reads `ConnectionSettings` from the
        // environment (sh-lift-history's own lift-sessions fetch) — this
        // harness has no live server, so `loadHistory()` simply fails
        // closed (`historyFailed`) rather than the screen crashing for
        // want of an environment object.
        .environmentObject(settings)
        .onAppear {
            guard path.isEmpty, let pushKey else { return }
            path = [pushKey]
        }
    }
}
