import IronroadCore
import SwiftUI

/// The list for now: TRAIN itself on iPhone, and the right-hand column of it on an iPad.
struct TrainChooser: View {
    let store: LiveWorkoutStore
    @Bindable var place: TrainPlace
    /// The week's own store, which reads the same routines with their XP. Nil where there is no forecast.
    let forecast: XPForecastPhoneStore?
    /// Nil on a server where only the ten exercises can be done.
    let model: ChooserModel?
    /// Beside the workout it is about, on an iPad.
    var isBeside = false
    /// In a column so narrow that the rows are closer.
    var isTight = false
    var hasHeader = false
    /// The ten exercises can be recorded on this device, and on this server.
    let records: Bool
    /// So can the guided stretches.
    let stretches: Bool
    let make: (() -> Void)?
    /// An empty workout, for a player with nothing to choose from.
    let startEmpty: (() -> Void)?
    let refresh: () -> Void
    let press: (ChooserModel) -> Void

    @Environment(\.shellLayout) private var shellLayout

    @State private var isFinding = false
    @State private var found: ChooserPick?

    /// There is one workout at a time, so none of the others is offered while one is going.
    private var hasExercises: Bool { store.workout == nil && (records || stretches || !store.exerciseList.exercises.isEmpty) }

    var body: some View {
        if let model {
            if model.groups.isEmpty, place.search.isEmpty, place.list == .routines || !hasExercises {
                VStack(alignment: .leading, spacing: shellLayout.chooserGap) {
                    if hasHeader { ChooserHeader(words: model.topLine, make: make) }
                    if hasExercises { ChooserSwitch(list: $place.list) }
                    ScrollView {
                        VStack(spacing: 12) {
                            if let startEmpty { EmptyWorkoutCard(sizes: .phone, start: startEmpty) }
                            NoRoutines(isHevys: store.home?.fetchedAt != nil)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                }
                .containerIdentifier("chooser")
            } else {
                ChooserScreen(model: model, look: look, search: $place.search, list: hasExercises ? $place.list : nil,
                              actions: actions(for: model)) { exercises }
                    .fullScreenCover(isPresented: $isFinding) { searchPage }
            }
        } else if hasExercises {
            exercises.contentMargins(.bottom, 0, for: .scrollContent).containerIdentifier("chooser")
        }
    }

    private func actions(for model: ChooserModel) -> ChooserActions {
        var actions = ChooserActions(
            tick: { place.ticked = ChooserModel.tick($0, in: model.ticked, way: .training) },
            open: { place.open($0, store) },
            press: { press(model) },
            refresh: refresh,
            isOpen: { place.isOpen(folder: $0, in: model, forecast) },
            toggle: { place.toggle(folder: $0, in: model, forecast) },
            make: make, back: nil, folders: ChooserFolders(store))
        if shellLayout.style == .phone {
            actions.find = {
                found = nil
                isFinding = true
            }
        }
        return actions
    }

    private var searchPage: some View {
        TrainRoutineSearch(store: store, place: place, forecast: forecast, look: look) { pick, folder in
            place.chooseFromSearch(pick, folder: folder)
            found = pick
        }
    }

    private var exercises: some View {
        VStack(spacing: 10) {
            ScrollView {
                ExercisesList(chosen: isBeside && !place.run.isStretching ? place.run.aim.kind : nil, isPlanned: { model?.planned($0) != nil },
                              isStretching: isBeside && place.run.isStretching, records: records, open: { kind in
                    let plan = model?.planned(kind)
                    if isBeside { place.run.choose(kind, plan: plan) } else { place.run.setUp(kind, plan: plan) }
                },
                              // Beside the list only where the page of an exercise is there too.
                              stretch: stretches ? { if isBeside, records { place.run.chooseStretches() } else { place.run.setUpStretches() } } : nil,
                              openAll: store.exerciseList.exercises.isEmpty ? nil : { place.isEveryExerciseOpen = true })
                    .padding(.bottom, isBeside ? 0 : 20)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            if isBeside, records {
                Button(WorkoutLogCopy.start, action: place.run.press)
                    .buttonStyle(TrainStartButtonStyle(height: 60, text: 26))
                    .accessibilityIdentifier("train.run.start")
            }
        }
    }

    private var look: ChooserLook {
        ChooserLook(hasHeader: hasHeader, hasPast: forecast?.pastSessions != nil, readAt: forecast?.library?.fetchedAt,
                    isRefreshing: store.isRefreshingRoutines, updateWords: store.updateWords, isBeside: isBeside, isTight: isTight, found: found)
    }
}

/// Keep the query here so cancelling leaves the original list, selection and scroll position alone.
private struct TrainRoutineSearch: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let forecast: XPForecastPhoneStore?
    let look: ChooserLook
    let choose: (ChooserPick, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.smithRoute) private var smithRoute
    @State private var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 8) {
            TrainListHeading(title: "All routines", identifier: "chooser.cancel") { dismiss() }
            TrainListField(search: $query, focus: $isSearching, prompt: ChooserCopy.search(withPast: look.hasPast), identifier: "chooser.search")
                .textInputAutocapitalization(.never)
            if let home = store.home {
                results(place.chooser(store, forecast, home, matching: query))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background { IronroadStyle.background.ignoresSafeArea() }
        .onAppear { isSearching = true }
    }

    private func results(_ model: ChooserModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ChooserNotices(model: model, look: look, search: query)
                ForEach(model.groups) { group in
                    if !group.title.isEmpty {
                        IronroadStyle.wordsText(group.title, size: 20).foregroundStyle(IronroadStyle.figure)
                            .padding(.top, 6)
                    }
                    if let empty = group.empty { XPForecastNoPastSessions(message: empty) }
                    ForEach(group.rows) { row in
                        ChooserRow(row: row, isTight: true, tick: {
                            choose(row.id, group.id)
                            dismiss()
                        }, open: {
                            dismiss()
                            place.open(row, store)
                        }, openSmith: {
                            dismiss()
                            smithRoute?.open()
                        })
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .scrollDismissesKeyboard(.immediately)
        .id(query)
    }
}

/// The player has none at all, which is not the same as none that a search found.
private struct NoRoutines: View {
    /// They have given Ironroad a Hevy, which has none either.
    let isHevys: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 12) {
            if isHevys { HevyMark() }
            Text(WorkoutLogCopy.noRoutines)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.cream)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .background { shape.fill(TrainPalette.card).overlay { shape.strokeBorder(TrainPalette.edge) } }
        .containerIdentifier("train.no-routines")
    }
}

extension ChooserModel {
    /// What START begins. Nil for a run or a swim, whose own page opens.
    var start: LiveWorkoutStore.Start? {
        guard canPress, startsExercise == nil else { return nil }
        if let startsPlan { return .plan(startsPlan) }
        return ticked.first.map(LiveWorkoutStore.Start.init)
    }

    /// The row that is ticked in TRAIN.
    var tickedRow: Row? { ticked.first.flatMap { pick in groups.lazy.flatMap(\.rows).first { $0.id == pick } } }
}

extension LiveWorkoutStore.Start {
    init(_ pick: ChooserPick) {
        self = switch pick {
        case .routine(let id): .routine(id)
        case .pastSession(let id): .pastSession(id)
        case .plan(let id): .plan(id)
        }
    }
}
