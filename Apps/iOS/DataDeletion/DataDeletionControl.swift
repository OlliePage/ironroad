import IronroadCore
import SwiftUI

/// Deletes one kind of what the server keeps, on the page of Settings it belongs
/// to. The question opens in its place.
struct DataDeletionControl: View {
    @StateObject private var store: DataDeletionStore
    private let kind: PlayerDataKind
    private let deleted: () async -> Void

    init(_ kind: PlayerDataKind, settings: ConnectionSettings, deleted: @escaping () async -> Void) {
        _store = StateObject(wrappedValue: DataDeletionStore(settings: settings))
        self.kind = kind
        self.deleted = deleted
    }

    var body: some View { DataDeletionQuestion(store: store, target: .all(kind), deleted: deleted) }
}

/// Only for a player whose Hevy this server reads, or has read.
struct HevyDataDeletion: View {
    @ObservedObject var hevy: PhoneHevySwitchStore
    let settings: ConnectionSettings
    let deleted: () async -> Void

    var body: some View {
        if hevy.isOn != nil || hevy.keepsHevys { DataDeletionControl(.hevy, settings: settings, deleted: deleted) }
    }
}

struct DataDeletionQuestion: View {
    @ObservedObject var store: DataDeletionStore
    let target: PlayerDataTarget
    let deleted: () async -> Void

    private var stage: DataDeletionStore.Stage { store.target == target ? store.stage : .closed }
    private var identifier: String { "settings.data.\(target.kind.rawValue)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.target == target, let problem = store.problem {
                PadSettingsWords(problem, colour: IronroadStyle.decayText).accessibilityIdentifier("\(identifier).problem")
            }
            switch stage {
            case .closed:
                PadSettingsLink(words: DataDeletionCopy.open(target.kind)) { Task { await store.ask(target) } }
                    .disabled(store.isBusy)
                    .accessibilityIdentifier("\(identifier).open")
            case .asking: PadSettingsWords(DataDeletionCopy.workingItOut, colour: IronroadStyle.muted)
            case .question(let answer): question(answer)
            case .deleting: PadSettingsWords(DataDeletionCopy.deleting, colour: IronroadStyle.muted)
            case .done(let answer):
                PadSettingsWords(DataDeletionCopy.done(answer)).accessibilityIdentifier("\(identifier).done")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func question(_ answer: PlayerDataDeletionPayload) -> some View {
        ForEach(DataDeletionCopy.question(target, answer), id: \.self) { PadSettingsWords($0) }
        Button(DataDeletionCopy.confirm(answer)) { Task { if await store.delete() { await deleted() } } }
            .buttonStyle(SettingsButtonStyle())
            .accessibilityIdentifier("\(identifier).confirm")
        Button(DataDeletionCopy.keep(answer)) { store.keep() }
            .buttonStyle(SettingsButtonStyle(weight: .quiet))
            .accessibilityIdentifier("\(identifier).keep")
    }
}

/// Every weigh-in the server keeps, the newest first, each to be deleted on its
/// own, and all of them under the last. A wrong one is put right by deleting it
/// and recording it again.
struct WeighInList: View {
    @StateObject private var store: DataDeletionStore
    @ObservedObject private var weights: PhoneBodyMassStore
    private let deleted: () async -> Void
    @State private var shown = 5

    init(settings: ConnectionSettings, weights: PhoneBodyMassStore, deleted: @escaping () async -> Void) {
        _store = StateObject(wrappedValue: DataDeletionStore(settings: settings))
        self.weights = weights
        self.deleted = deleted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PadSettingsLabel(DataDeletionCopy.weighIns)
            // What was just deleted has no row left to say so.
            if case .weighIn = store.target, case .done(let answer) = store.stage {
                PadSettingsWords(DataDeletionCopy.done(answer)).padding(.top, 10)
                    .accessibilityIdentifier("settings.data.weight.done")
            }
            if !store.weighIns.isEmpty {
                PadSettingsWords(DataDeletionCopy.wrongWeighIn, colour: IronroadStyle.muted).padding(.vertical, 10)
            }
            ForEach(store.weighIns.prefix(shown)) { weighIn in
                PadSettingsLine()
                row(weighIn)
            }
            if store.weighIns.count > shown {
                PadSettingsLine()
                PadSettingsLink(words: DataDeletionCopy.showMore) { shown += 20 }
                    .accessibilityIdentifier("settings.data.weight.more")
            }
            PadSettingsLine()
            DataDeletionQuestion(store: store, target: .all(.weight), deleted: deleted).padding(.top, 6)
        }
        .task(id: weights.mutationRevision) { await store.loadWeighIns() }
    }

    @ViewBuilder
    private func row(_ weighIn: WeighInsPayload.WeighIn) -> some View {
        let target = PlayerDataTarget.weighIn(weighIn.readingID)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                PadSettingsWords(PhoneBodyMassScreen.weight(weighIn.kilograms))
                PadSettingsWords(PhoneBodyMassScreen.taken(weighIn), size: PadPanes.Size.caption, colour: IronroadStyle.muted)
            }
            Spacer(minLength: 0)
            if store.target != target || store.stage == .closed {
                PadSettingsLink(words: DataDeletionCopy.deleteOne) { Task { await store.ask(target) } }
                    .disabled(store.isBusy)
                    .accessibilityIdentifier("settings.data.weight.delete")
            }
        }
        .padding(.vertical, 8)
        if store.target == target {
            if store.stage != .closed {
                DataDeletionQuestion(store: store, target: target, deleted: deleted).padding(.bottom, 12)
            } else if let problem = store.problem {
                PadSettingsWords(problem, colour: IronroadStyle.decayText).padding(.bottom, 12)
            }
        }
    }
}
