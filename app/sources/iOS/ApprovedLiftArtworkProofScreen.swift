#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Request fixtures in the shipping workout, Log and skill screens; no replica UI.
struct ApprovedLiftArtworkProofScreen: View {
    let entry: ApprovedLiftArtworkProof.Entry
    @StateObject private var settings: ConnectionSettings
    @StateObject private var grid: SkillGridViewModel
    @StateObject private var lifts: PhoneLogLiftsViewModel
    @StateObject private var pause: PhoneDecayPauseStore
    @State private var selectedLift: LiftRecordPayload?

    init(entry: ApprovedLiftArtworkProof.Entry) {
        self.entry = entry
        precondition(ApprovedLiftArtworkProof.surface == "workout" || entry.skill != nil,
            "Only Wrist Roller, Seated Calf Raise and Calf Press have a lifting-list skill")
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: "selected-lift-art-proof")!,
            activatesConnectivity: false, loadsStoredValues: false,
            bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        // Fictional read configuration satisfies the normal read-scope guard.
        // It is never saved; every configured read below is injected.
        settings.serverURLString = "https://selected-art.invalid"
        settings.readKey = "selected-art-fixture-only"
        _settings = StateObject(wrappedValue: settings)
        _grid = StateObject(wrappedValue: SkillGridViewModel.preview())
        _lifts = StateObject(wrappedValue: PhoneLogLiftsViewModel(settings: settings,
            initialPayloads: entry.skill == nil ? [] : [ApprovedLiftArtworkProof.lifts(entry)]))
        _pause = StateObject(wrappedValue: PhoneDecayPauseStore(settings: settings, clientProvider: { nil }))
    }

    var body: some View {
        NavigationStack {
            if ApprovedLiftArtworkProof.surface == "workout" {
                PhoneWorkoutDetailScreen(summary: ApprovedLiftArtworkProof.summary(entry),
                    settings: settings, xpFinalizationRevision: 0,
                    detailRequest: { [entry] _, _, _ in ApprovedLiftArtworkProof.workout(entry) })
            } else if ApprovedLiftArtworkProof.surface == "skill", let skill = entry.skill,
                      let snapshot = grid.snapshots.first(where: { $0.skill == skill }) {
                PhoneSkillDetailScreen(snapshot: snapshot, skillGridViewModel: grid,
                    settings: settings, refreshSkills: {},
                    ledgerRequest: { requested in
                        .init(skill: requested.rawValue, displayName: requested.displayName,
                            activeEffects: [], entries: [], hasMore: false)
                    },
                    liftsRequest: { [entry] _, _, _ in ApprovedLiftArtworkProof.lifts(entry) },
                    decayPauseStore: pause)
            } else {
                ZStack {
                    PhoneDestinationBackground()
                    List {
                        PhoneLogLiftsSection(model: lifts, openLift: { selectedLift = $0 })
                            .padding(16)
                    }
                }
                .navigationDestination(isPresented: Binding(
                    get: { selectedLift != nil }, set: { if !$0 { selectedLift = nil } }
                )) {
                    if let selectedLift {
                        PhoneLiftRecordScreen(record: selectedLift, skill: selectedLift.skill,
                            reviewHistory: ApprovedLiftArtworkProof.sessions(entry))
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.isPhoneShellOverlay, true)
        .environmentObject(settings)
    }
}
#endif
